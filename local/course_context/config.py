"""Load and represent configuration (config.yaml + CLI overrides)."""

from __future__ import annotations

import copy
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import yaml

DEFAULTS: dict[str, Any] = {
    "models": {
        "text": "qwen2.5:7b-instruct",
        "embed": "nomic-embed-text",
        "text_options": {"temperature": 0.2, "num_ctx": 8192},
    },
    "ollama_host": "http://localhost:11434",
    "output_dir": "./out",
    "extract": {"max_chars": 400_000},   # as library.DOC_CHARS; the Ollama stages cut their own input
    "enrich": {"max_input_chars": 12000},
    "concepts": {"min_items": 2, "max_concepts": 60, "separate_admin": True},
    "related": {"top_k": 5, "min_similarity": 0.55},
    "vault": {"include_obsidian_skills": True},
    "vision": {
        "enabled": False,            # opt-in; CLI --vision also enables it
        "model": "moondream",        # pilot default (fits 8GB); try gemma4:e2b / gemma4:31b-cloud
        "max_pages_per_file": 3,     # cap visual pages sent per file
        "dpi": 110,                  # render resolution (lower = smaller images, less RAM/time)
        "min_text_chars": 240,       # a page with less text than this counts as "visual"
        "keep_alive": 0,             # unload the model between calls to ease 8GB pressure
        "temperature": 0.2,
        "prompt": (
            "Describe this lecture slide for a study note: capture any diagrams, charts, "
            "equations, figures, and handwritten annotations. Be concise and factual."
        ),
    },
    "stages": ["ingest", "extract", "enrich", "concepts", "related", "context", "write"],
}


def _deep_merge(base: dict, override: dict) -> dict:
    out = copy.deepcopy(base)
    for k, v in (override or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = v
    return out


@dataclass
class Config:
    data: dict[str, Any] = field(default_factory=dict)

    @classmethod
    def load(cls, path: str | Path | None) -> "Config":
        merged = copy.deepcopy(DEFAULTS)
        if path:
            p = Path(path)
            if p.exists():
                with open(p, "r", encoding="utf-8") as f:
                    merged = _deep_merge(merged, yaml.safe_load(f) or {})
        return cls(merged)

    # convenience accessors -------------------------------------------------
    @property
    def text_model(self) -> str:
        return self.data["models"]["text"]

    @property
    def embed_model(self) -> str:
        return self.data["models"]["embed"]

    @property
    def text_options(self) -> dict:
        return self.data["models"].get("text_options", {})

    @property
    def host(self) -> str:
        return self.data["ollama_host"]

    def get(self, *keys, default=None):
        node = self.data
        for k in keys:
            if not isinstance(node, dict) or k not in node:
                return default
            node = node[k]
        return node
