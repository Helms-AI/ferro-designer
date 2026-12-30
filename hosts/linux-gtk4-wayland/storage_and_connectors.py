"""Linux storage providers (8 backends; macOS iCloud excluded), PKCE S256, secret redaction & DLQ."""

from __future__ import annotations

import base64
import hashlib
import re
import secrets
from dataclasses import dataclass
from typing import List, Tuple


@dataclass(frozen=True)
class StorageBackend:
    provider_id: str
    name: str
    protocol: str
    requires_network: bool


@dataclass(frozen=True)
class DeadLetterItem:
    op_id: str
    provider_id: str
    reason: str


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
    """Strip bearer tokens, API keys, and OAuth tokens before logging."""
    out = re.sub(r"Bearer\s+[^\s\"',;&}\])]+", "Bearer [REDACTED]", text)
    out = re.sub(r"oauth_token=[^\s\"',;&}\])]+", "oauth_token=[REDACTED]", out)
    out = re.sub(r"(?:sk-|ghp_|gho_)[A-Za-z0-9_\-]+", "[REDACTED]", out)
    return out


class DeadLetterQueue:
    def __init__(self) -> None:
        self._items: List[DeadLetterItem] = []

    def enqueue(self, op_id: str, provider_id: str, reason: str) -> None:
        self._items.append(DeadLetterItem(op_id, provider_id, redact_secrets(reason)))

    def __len__(self) -> int:
        return len(self._items)

    def retry_all(self) -> int:
        count = len(self._items)
        self._items.clear()
        return count
