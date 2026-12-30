"""Linux GTK4/Wayland stdio NDJSON & Unix domain socket bridge to ferro-designer-core."""

from __future__ import annotations

import json
import os
import re
import subprocess
from dataclasses import dataclass
from typing import Any, Dict, List, Optional

IPC_SOCKET_NAME = "ferro-designer.sock"


@dataclass(frozen=True)
class ModelEntry:
    model_id: str
    label: str
    tag: str


@dataclass(frozen=True)
class ProviderGroup:
    provider: str
    harness: str
    models: List[ModelEntry]


def _version_key(label: str) -> float:
    match = re.search(r"(\d+(?:\.\d+)?)", label)
    return float(match.group(1)) if match else -1.0


def ordered_provider_groups() -> List[ProviderGroup]:
    """Providers sorted alphabetically, latest model versions first inside each provider."""
    raw = [
        ProviderGroup(
            provider="OpenAI",
            harness="Codex",
            models=[
                ModelEntry("gpt-6.2-astra", "GPT-6.2 Astra", ""),
                ModelEntry("gpt-6.3-astra", "GPT-6.3 Astra", "Latest"),
                ModelEntry("gpt-6.1-terra", "GPT-6.1 Terra", ""),
            ],
        ),
        ProviderGroup(
            provider="Anthropic",
            harness="Claude Code",
            models=[
                ModelEntry("claude-haiku", "Claude Haiku", "Fast"),
                ModelEntry("claude-opus", "Claude Opus", "Latest"),
                ModelEntry("claude-sonnet", "Claude Sonnet", ""),
            ],
        ),
        ProviderGroup(
            provider="Local (Ollama)",
            harness="Ollama",
            models=[
                ModelEntry("qwen2.5:7b", "qwen2.5:7b", ""),
                ModelEntry("qwen3.8:27b-mlx", "qwen3.8:27b-mlx", "Latest"),
            ],
        ),
        ProviderGroup(
            provider="Google",
            harness="Gemini / Nano Banana",
            models=[
                ModelEntry("nano-banana-pbr", "Nano Banana 2D/PBR", "Art"),
                ModelEntry("gemini-pro-latest", "Gemini Pro", "Latest"),
            ],
        ),
    ]
    out: List[ProviderGroup] = []
    for grp in sorted(raw, key=lambda g: g.provider.lower()):
        models = sorted(
            grp.models,
            key=lambda m: (_version_key(m.label), 1 if m.tag == "Latest" else 0, m.label.lower()),
            reverse=True,
        )
        out.append(ProviderGroup(provider=grp.provider, harness=grp.harness, models=models))
    return out


class FerroCoreBridge:
    def __init__(self, binary_path: Optional[str] = None) -> None:
        self.binary_path = binary_path or os.environ.get("FERRO_DESIGNER_CORE_BIN")
        self._proc: Optional[subprocess.Popen[str]] = None

    def start(self) -> Optional[Dict[str, Any]]:
        if not self.binary_path or not os.path.isfile(self.binary_path):
            return None
        self._proc = subprocess.Popen(
            [self.binary_path, "--stdio"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        assert self._proc.stdout is not None
        line = self._proc.stdout.readline().strip()
        return json.loads(line) if line else None

    def send(self, payload: Dict[str, str]) -> Optional[Dict[str, Any]]:
        if not self._proc or not self._proc.stdin or not self._proc.stdout:
            return None
        self._proc.stdin.write(json.dumps(payload) + "\n")
        self._proc.stdin.flush()
        line = self._proc.stdout.readline().strip()
        return json.loads(line) if line else None

    def stop(self) -> None:
        if not self._proc:
            return
        try:
            if self._proc.stdin:
                self._proc.stdin.write(json.dumps({"op": "quit"}) + "\n")
                self._proc.stdin.flush()
        except OSError:
            pass
        self._proc.wait(timeout=5)
        for stream in (self._proc.stdin, self._proc.stdout, self._proc.stderr):
            if stream:
                stream.close()
        self._proc = None
