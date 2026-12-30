"""Headless unit tests for the Linux GTK4/Wayland parity host helpers."""

from __future__ import annotations

import base64
import hashlib
import os
import sys
import unittest

HOST_DIR = os.path.dirname(os.path.abspath(__file__))
if HOST_DIR not in sys.path:
    sys.path.insert(0, HOST_DIR)

from ferro_core_bridge import FerroCoreBridge, ordered_provider_groups
from storage_and_connectors import (
    DeadLetterQueue,
    create_pkce_pair,
    linux_storage_providers,
    redact_secrets,
)


class LinuxParityHostTests(unittest.TestCase):
    def test_provider_ordering_alphabetical_and_latest_first(self) -> None:
        groups = ordered_provider_groups()
        self.assertEqual([g.provider for g in groups], ["Anthropic", "Google", "Local (Ollama)", "OpenAI"])
        openai = next(g for g in groups if g.provider == "OpenAI")
        self.assertEqual(openai.models[0].model_id, "gpt-6.3-astra")
        self.assertEqual(openai.models[1].model_id, "gpt-6.2-astra")

    def test_eight_linux_storage_providers_omit_icloud(self) -> None:
        providers = linux_storage_providers()
        ids = {p.provider_id for p in providers}
        self.assertEqual(len(providers), 8)
        self.assertNotIn("icloud", ids)
        self.assertIn("local-vault", ids)
        self.assertIn("s3-compatible", ids)

    def test_pkce_s256_and_secret_redaction(self) -> None:
        verifier, challenge = create_pkce_pair()
        expected = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode("ascii")
        self.assertEqual(challenge, expected)

        dirty = "hdr=Bearer tok999 key=sk-ant-secret gh=ghp_123456 oauth_token=abc"
        clean = redact_secrets(dirty)
        self.assertNotIn("tok999", clean)
        self.assertNotIn("sk-ant-secret", clean)
        self.assertNotIn("ghp_123456", clean)
        self.assertIn("[REDACTED]", clean)

    def test_dlq_enqueue_and_retry(self) -> None:
        dlq = DeadLetterQueue()
        dlq.enqueue("op-1", "s3-compatible", "timeout Bearer secret123")
        self.assertEqual(len(dlq), 1)
        self.assertEqual(dlq.retry_all(), 1)
        self.assertEqual(len(dlq), 0)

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
