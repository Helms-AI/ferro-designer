"""Linux storage providers (8 backends; macOS iCloud excluded), PKCE S256, secret redaction & persisted DLQ."""

from __future__ import annotations

import base64
import hashlib
import json
import pathlib
import re
import secrets
from dataclasses import asdict, dataclass
from typing import Callable, List, Optional, Tuple


@dataclass(frozen=True)
class StorageBackend:
    provider_id: str
    name: str
    protocol: str
    requires_network: bool


@dataclass
class DeadLetterItem:
    op_id: str
    provider_id: str
    reason: str
    attempt_count: int = 1


def linux_storage_providers() -> List[StorageBackend]:
    """Return 8 Linux storage backends (omitting macOS-only iCloud Drive)."""
    return [
        StorageBackend("local-vault", "Local Vault", "filesystem", False),
        StorageBackend("git", "Git / GitHub", "git_https", True),
        StorageBackend("google-drive", "Google Drive", "oauth_pkce", True),
        StorageBackend("onedrive", "OneDrive", "oauth_pkce", True),
        StorageBackend("dropbox", "Dropbox", "oauth_pkce", True),
        StorageBackend("box", "Box", "oauth_pkce", True),
        StorageBackend("nextcloud-webdav", "Nextcloud / WebDAV", "webdav_https", True),
        StorageBackend("s3-compatible", "S3-Compatible", "s3_api", True),
    ]


def create_pkce_pair() -> Tuple[str, str]:
    """Generate RFC 7636 S256 verifier and challenge pair."""
    verifier = base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b"=").decode("ascii")
    digest = hashlib.sha256(verifier.encode("utf-8")).digest()
    challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
    return verifier, challenge


def redact_secrets(text: str) -> str:
    """Strip bearer/basic tokens, URL credentials, API keys, and OAuth secrets before logging."""
    out = re.sub(r"https?://[^/\s:@]+:[^/\s@]+@", "https://[REDACTED]@", text, flags=re.IGNORECASE)
    out = re.sub(r"(?i)\bBearer\s+[^\s\"',;&}\])]+", "Bearer [REDACTED]", out)
    out = re.sub(r"(?i)\bBasic\s+[A-Za-z0-9+/=]{6,}", "Basic [REDACTED]", out)
    out = re.sub(
        r"(?i)\b(oauth_token|access_token|refresh_token|api_key|client_secret)=[^\s\"',;&}\])]+",
        r"\1=[REDACTED]",
        out,
    )
    out = re.sub(
        r"\b(?:sk-[A-Za-z0-9_\-]+|ghp_[A-Za-z0-9_]+|gho_[A-Za-z0-9_]+|ghu_[A-Za-z0-9_]+|ghs_[A-Za-z0-9_]+|ghr_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|figd_[A-Za-z0-9_\-]+|AKIA[0-9A-Z]{16})\b",
        "[REDACTED]",
        out,
    )
    return out


class DeadLetterQueue:
    """Persisted dead-letter queue that only drops items whose retry handler succeeds."""

    def __init__(self, path: Optional[pathlib.Path] = None) -> None:
        self._path = path
        self._items: List[DeadLetterItem] = []
        if self._path and self._path.is_file():
            self._load()

    def _load(self) -> None:
        assert self._path is not None
        try:
            raw = json.loads(self._path.read_text(encoding="utf-8"))
            if isinstance(raw, list):
                self._items = [
                    DeadLetterItem(
                        op_id=str(e["op_id"]),
                        provider_id=str(e["provider_id"]),
                        reason=redact_secrets(str(e.get("reason", ""))),
                        attempt_count=int(e.get("attempt_count", 1)),
                    )
                    for e in raw
                    if isinstance(e, dict) and "op_id" in e and "provider_id" in e
                ]
        except (OSError, ValueError):
            self._items = []

    def _save(self) -> None:
        if not self._path:
            return
        self._path.parent.mkdir(parents=True, exist_ok=True)
        self._path.write_text(json.dumps([asdict(i) for i in self._items], indent=2), encoding="utf-8")

    def enqueue(self, op_id: str, provider_id: str, reason: str) -> None:
        self._items.append(DeadLetterItem(op_id, provider_id, redact_secrets(reason), attempt_count=1))
        self._save()

    def items(self) -> List[DeadLetterItem]:
        return list(self._items)

    def __len__(self) -> int:
        return len(self._items)

    def retry_all(self, handler: Optional[Callable[[DeadLetterItem], bool]] = None) -> int:
        if handler is None:
            # Fail-closed: never silently drop queued failures without a real delivery handler.
            for item in self._items:
                item.attempt_count += 1
            self._save()
            return 0
        succeeded = 0
        remaining: List[DeadLetterItem] = []
        for item in self._items:
            if handler(item):
                succeeded += 1
            else:
                item.attempt_count += 1
                remaining.append(item)
        self._items = remaining
        self._save()
        return succeeded
