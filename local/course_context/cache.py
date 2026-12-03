"""Tiny on-disk JSON cache for LLM outputs.

Keyed on (model, kind, payload) so re-runs are near-free and swapping a model
only invalidates that model's entries. Stored under <project>/.cache/.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from .utils import sha256


class Cache:
    def __init__(self, root: str | Path = ".cache"):
        self.root = Path(root)
        self.root.mkdir(parents=True, exist_ok=True)

    def _path(self, model: str, kind: str, payload: str) -> Path:
        key = sha256(f"{model}\x1f{kind}\x1f{payload}")
        return self.root / f"{key}.json"

    def get(self, model: str, kind: str, payload: str) -> Any | None:
        p = self._path(model, kind, payload)
        if p.exists():
            try:
                return json.loads(p.read_text(encoding="utf-8"))["value"]
            except Exception:
                return None
        return None

    def set(self, model: str, kind: str, payload: str, value: Any) -> None:
        p = self._path(model, kind, payload)
        p.write_text(
            json.dumps({"model": model, "kind": kind, "value": value}, ensure_ascii=False),
            encoding="utf-8",
        )
