"""Ollama wrapper: JSON generation, free-form generation, and embeddings.

All calls are cached on (model, kind, payload). Network/JSON failures are
surfaced as exceptions the pipeline can choose to tolerate per item.
"""

from __future__ import annotations

import json
from typing import Any

import ollama

from .cache import Cache
from .config import Config


class LLM:
    def __init__(self, config: Config, cache: Cache):
        self.cfg = config
        self.cache = cache
        self.client = ollama.Client(host=config.host)
        self.text_model = config.text_model
        self.embed_model = config.embed_model
        self.options = dict(config.text_options)

    # -- generation ---------------------------------------------------------
    def generate(self, prompt: str, *, system: str = "", as_json: bool = False) -> str:
        kind = "gen-json" if as_json else "gen"
        payload = f"{system}\x1f{prompt}\x1f{json.dumps(self.options, sort_keys=True)}"
        cached = self.cache.get(self.text_model, kind, payload)
        if cached is not None:
            return cached

        resp = self.client.generate(
            model=self.text_model,
            prompt=prompt,
            system=system or None,
            format="json" if as_json else "",
            options=self.options,
        )
        text = resp.get("response", "")
        self.cache.set(self.text_model, kind, payload, text)
        return text

    def generate_json(self, prompt: str, *, system: str = "") -> dict[str, Any]:
        raw = self.generate(prompt, system=system, as_json=True)
        return _parse_json(raw)

    # -- embeddings ---------------------------------------------------------
    def embed(self, text: str) -> list[float]:
        payload = text
        cached = self.cache.get(self.embed_model, "embed", payload)
        if cached is not None:
            return cached
        resp = self.client.embeddings(model=self.embed_model, prompt=text)
        vec = list(resp.get("embedding", []))
        self.cache.set(self.embed_model, "embed", payload, vec)
        return vec

    # -- health -------------------------------------------------------------
    def has_model(self, name: str) -> bool:
        """True if `name` (or its base tag) is available locally in Ollama."""
        try:
            tags = self.client.list()
            available = {m.get("model") or m.get("name") for m in tags.get("models", [])}
            available |= {a.split(":")[0] for a in available if a}
            return name in available or name.split(":")[0] in available
        except Exception:
            return False

    def check(self) -> list[str]:
        """Return a list of problems (empty == healthy)."""
        problems = []
        try:
            tags = self.client.list()
            available = {m.get("model") or m.get("name") for m in tags.get("models", [])}
            available |= {a.split(":")[0] for a in available if a}
            for label, model in (("text", self.text_model), ("embed", self.embed_model)):
                base = model.split(":")[0]
                if model not in available and base not in available:
                    problems.append(
                        f"{label} model '{model}' not pulled — run: ollama pull {model}"
                    )
        except Exception as e:  # noqa: BLE001
            problems.append(
                f"cannot reach Ollama at {self.cfg.host} ({e}). Is `ollama serve` running?"
            )
        return problems


def _parse_json(raw: str) -> dict[str, Any]:
    raw = (raw or "").strip()
    if not raw:
        return {}
    try:
        return json.loads(raw)
    except Exception:
        pass
    # Fallback for chatty outputs: parse the FIRST complete JSON object and
    # ignore any trailing prose (raw_decode stops at the object's real end,
    # unlike a greedy first-{ … last-} regex).
    start = raw.find("{")
    if start != -1:
        try:
            obj, _end = json.JSONDecoder().raw_decode(raw[start:])
            if isinstance(obj, dict):
                return obj
        except Exception:
            pass
    return {}
