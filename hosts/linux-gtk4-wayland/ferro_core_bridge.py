"""Linux GTK4/Wayland live harness discovery & stdio NDJSON bridge to ferro-designer-core."""

from __future__ import annotations

import json
import os
import pathlib
import re
import subprocess
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

IPC_SOCKET_NAME = "ferro-designer.sock"


@dataclass(frozen=True)
class ModelEntry:
    model_id: str
    label: str
    tag: str
    harness_id: str


@dataclass(frozen=True)
class ProviderGroup:
    provider: str
    harness: str
    models: List[ModelEntry]


def _version_key(label: str) -> float:
    match = re.search(r"(\d+(?:\.\d+)?)", label)
    return float(match.group(1)) if match else -1.0


def _source_to_provider(source: str) -> Optional[Tuple[str, str, str]]:
    if source.startswith("claude"):
        return ("Anthropic", "Claude Code", "claude")
    if source.startswith("codex"):
        return ("OpenAI", "Codex", "codex")
    if source.startswith("gemini"):
        return ("Google", "Gemini CLI", "gemini-cli")
    if source.startswith("ollama"):
        return ("Local (Ollama)", "Ollama", "ollama")
    return None


def _humanize_label(model_id: str, resolved_id: Optional[str]) -> str:
    if ":" in model_id:
        return model_id
    base = resolved_id or model_id
    if base.lower().startswith("gpt-"):
        return (
            base.replace("gpt-", "GPT-")
            .replace("-astra", " Astra")
            .replace("-sol", " Sol")
            .replace("-terra", " Terra")
        )
    if base.lower().startswith("claude-"):
        return " ".join(part.capitalize() for part in base.split("-"))
    return base


def _fetch_ollama_tags(base_url: str) -> List[ModelEntry]:
    url = base_url.rstrip("/") + "/api/tags"
    req = urllib.request.Request(url, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=2.0) as resp:
            if resp.status < 200 or resp.status >= 300:
                return []
            payload = json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, ValueError, OSError):
        return []
    raw_models = payload.get("models")
    if not isinstance(raw_models, list):
        return []
    entries: List[ModelEntry] = []
    for item in raw_models:
        if isinstance(item, dict) and isinstance(item.get("name"), str) and item["name"]:
            name = item["name"]
            entries.append(ModelEntry(name, name, "Fast" if "fast" in name else "", "ollama"))
    return entries


def discover_provider_groups(
    config_root: Optional[pathlib.Path] = None,
    ollama_host: Optional[str] = None,
    probe_ollama: bool = True,
) -> List[ProviderGroup]:
    """Read live ~/.config/harness-detection/ (never tokens/keys/env) + Ollama /api/tags.

    Returns providers sorted alphabetically and models sorted latest-version-first.
    """
    root = config_root or (pathlib.Path.home() / ".config" / "harness-detection")
    models_dir = root / "models-v1"
    best_by_source: Dict[str, Tuple[float, List[ModelEntry]]] = {}

    if models_dir.is_dir():
        for path in sorted(models_dir.glob("*.json")):
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            result = data.get("result")
            if not isinstance(result, dict) or result.get("status") != "reported":
                continue
            source = result.get("source")
            raw_models = result.get("models")
            if not isinstance(source, str) or not isinstance(raw_models, list):
                continue
            mapped = _source_to_provider(source)
            if mapped is None:
                continue
            ts = float(data.get("timestamp", 0) or 0)
            if source in best_by_source and best_by_source[source][0] >= ts:
                continue
            entries: List[ModelEntry] = []
            for entry in raw_models:
                if not isinstance(entry, dict):
                    continue
                mid = entry.get("id")
                if not isinstance(mid, str) or not mid:
                    continue
                resolved = entry.get("resolvedId") if isinstance(entry.get("resolvedId"), str) else None
                eff_id = resolved if mid == "default" and resolved else mid
                tag = "Default" if mid == "default" else ("Fast" if ("fast" in mid or "haiku" in mid) else "")
                entries.append(ModelEntry(eff_id, _humanize_label(eff_id, resolved), tag, mapped[2]))
            best_by_source[source] = (ts, entries)

    grouped: Dict[str, ProviderGroup] = {}
    for source, (_ts, entries) in best_by_source.items():
        if not entries:
            continue
        mapped = _source_to_provider(source)
        if mapped is None:
            continue
        provider, harness, _hid = mapped
        existing = grouped.get(provider)
        seen = {m.model_id for m in existing.models} if existing else set()
        merged = list(existing.models) if existing else []
        for entry in entries:
            if entry.model_id not in seen:
                seen.add(entry.model_id)
                merged.append(entry)
        grouped[provider] = ProviderGroup(provider=provider, harness=harness, models=merged)

    if probe_ollama:
        host = ollama_host or os.environ.get("OLLAMA_HOST") or "http://127.0.0.1:11434"
        if not host.startswith(("http://", "https://")):
            host = "http://" + host
        live_models = _fetch_ollama_tags(host)
        if live_models:
            existing = grouped.get("Local (Ollama)")
            seen = {m.model_id for m in live_models}
            merged = list(live_models)
            if existing:
                for entry in existing.models:
                    if entry.model_id not in seen:
                        seen.add(entry.model_id)
                        merged.append(entry)
            grouped["Local (Ollama)"] = ProviderGroup(provider="Local (Ollama)", harness="Ollama", models=merged)

    out: List[ProviderGroup] = []
    for grp in sorted(grouped.values(), key=lambda g: g.provider.lower()):
        models = sorted(
            grp.models,
            key=lambda m: (_version_key(m.label), 1 if m.tag == "Default" else 0, m.label.lower()),
            reverse=True,
        )
        out.append(ProviderGroup(provider=grp.provider, harness=grp.harness, models=models))
    return out


class FerroCoreBridge:
    def __init__(self, binary_path: Optional[str] = None, data_dir: Optional[str] = None) -> None:
        self.binary_path = binary_path or os.environ.get("FERRO_DESIGNER_CORE_BIN")
        self.data_dir = data_dir or os.environ.get("FERRO_DESIGNER_DATA_DIR")
        self._proc: Optional[subprocess.Popen[str]] = None

    def start(self) -> Optional[Dict[str, Any]]:
        if not self.binary_path or not os.path.isfile(self.binary_path):
            return None
        args = [self.binary_path, "--stdio"]
        if self.data_dir:
            args.extend(["--data-dir", self.data_dir])
        # Send stderr to DEVNULL to prevent 64 KiB pipe buffer deadlocks.
        self._proc = subprocess.Popen(
            args,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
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
        for stream in (self._proc.stdin, self._proc.stdout):
            if stream:
                stream.close()
        self._proc = None
