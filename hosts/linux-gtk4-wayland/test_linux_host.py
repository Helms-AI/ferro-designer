"""Headless unit tests for the Linux GTK4/Wayland parity host live helpers."""

from __future__ import annotations

import base64
import hashlib
import json
import os
import pathlib
import sys
import tempfile
import unittest

HOST_DIR = os.path.dirname(os.path.abspath(__file__))
if HOST_DIR not in sys.path:
    sys.path.insert(0, HOST_DIR)

from ferro_core_bridge import FerroCoreBridge, discover_provider_groups
from storage_and_connectors import (
    DeadLetterQueue,
    create_pkce_pair,
    linux_storage_providers,
    redact_secrets,
)


class LinuxParityHostTests(unittest.TestCase):
    def test_live_harness_discovery_alphabetical_and_latest_first(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            models_dir = root / "models-v1"
            models_dir.mkdir(parents=True)
            (models_dir / "old.json").write_text(
                json.dumps(
                    {
                        "timestamp": 100,
                        "result": {
                            "source": "codex.debug.models",
                            "status": "reported",
                            "models": [{"id": "gpt-6.1-terra"}],
                        },
                    }
                ),
                encoding="utf-8",
            )
            (models_dir / "new.json").write_text(
                json.dumps(
                    {
                        "timestamp": 200,
                        "result": {
                            "source": "codex.debug.models",
                            "status": "reported",
                            "models": [{"id": "gpt-6.2-astra"}, {"id": "gpt-6.3-astra"}],
                        },
                    }
                ),
                encoding="utf-8",
            )
            (models_dir / "claude.json").write_text(
                json.dumps(
                    {
                        "timestamp": 250,
                        "result": {
                            "source": "claude.initialize",
                            "status": "reported",
                            "models": [{"id": "default", "resolvedId": "claude-opus-5-6"}],
                        },
                    }
                ),
                encoding="utf-8",
            )
            groups = discover_provider_groups(config_root=root, probe_ollama=False)
            self.assertEqual([g.provider for g in groups], ["Anthropic", "OpenAI"])
            openai = next(g for g in groups if g.provider == "OpenAI")
            self.assertEqual(openai.models[0].model_id, "gpt-6.3-astra")
            self.assertEqual(openai.models[1].model_id, "gpt-6.2-astra")
            self.assertEqual(groups[0].models[0].model_id, "claude-opus-5-6")

    def test_eight_linux_storage_providers_omit_icloud(self) -> None:
        providers = linux_storage_providers()
        ids = {p.provider_id for p in providers}
        self.assertEqual(len(providers), 8)
        self.assertNotIn("icloud", ids)
        self.assertIn("local-vault", ids)
        self.assertIn("s3-compatible", ids)

    def test_pkce_s256_and_expanded_secret_redaction(self) -> None:
        verifier, challenge = create_pkce_pair()
        expected = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode("ascii")
        self.assertEqual(challenge, expected)

        dirty = (
            "hdr=Bearer tok999 Basic dXNlcjpw key=sk-ant-secret gh=ghp_123456 "
            "pat=github_pat_zzz fig=figd_abc aws=AKIAIOSFODNN7EXAMPLE "
            "url=https://alice:s3cr3t@example.com/repo access_token=at9 client_secret=cs9"
        )
        clean = redact_secrets(dirty)
        for leak in ["tok999", "dXNlcjpw", "sk-ant-secret", "ghp_123456", "github_pat_zzz", "figd_abc", "AKIAIOSFODNN7EXAMPLE", "s3cr3t", "at9", "cs9"]:
            self.assertNotIn(leak, clean)
        self.assertIn("[REDACTED]", clean)

    def test_persisted_dlq_partial_retry(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            dlq_path = pathlib.Path(tmp) / "dlq.json"
            dlq = DeadLetterQueue(path=dlq_path)
            dlq.enqueue("op-ok", "local-vault", "temp")
            dlq.enqueue("op-fail", "s3-compatible", "timeout Bearer secret123")
            self.assertEqual(len(dlq), 2)
            # Fail-closed with no handler keeps both items and increments attempt_count.
            self.assertEqual(dlq.retry_all(), 0)
            self.assertEqual(len(dlq), 2)
            # Partial retry drops only succeeding items and persists remaining.
            succeeded = dlq.retry_all(lambda item: item.op_id == "op-ok")
            self.assertEqual(succeeded, 1)
            reloaded = DeadLetterQueue(path=dlq_path)
            self.assertEqual(len(reloaded), 1)
            self.assertEqual(reloaded.items()[0].op_id, "op-fail")
            self.assertEqual(reloaded.items()[0].attempt_count, 3)
            self.assertNotIn("secret123", reloaded.items()[0].reason)

    def test_stdio_bridge_roundtrip_when_core_present(self) -> None:
        core = os.environ.get("FERRO_DESIGNER_CORE_BIN")
        if not core or not os.path.isfile(core):
            return
        bridge = FerroCoreBridge(core)
        first = bridge.start()
        self.assertIsNotNone(first)
        assert first is not None
        self.assertEqual(first.get("kind"), "render_state")
        nxt = bridge.send({"op": "nav", "screen": "design-system"})
        self.assertIsNotNone(nxt)
        assert nxt is not None
        self.assertEqual(nxt.get("screen"), "design-system")
        bridge.stop()


if __name__ == "__main__":
    unittest.main()
