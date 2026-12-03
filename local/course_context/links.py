"""Embedding-based 'related notes': cosine similarity over item summaries."""

from __future__ import annotations

import numpy as np

from .config import Config
from .ingest import Course, Item
from .model import LLM


def _embed_text(item: Item) -> str:
    parts = [item.title, item.summary]
    if item.key_concepts:
        parts.append(", ".join(item.key_concepts))
    return "\n".join(p for p in parts if p).strip()


def build_related(llm: LLM, course: Course, config: Config, *, log=print, progress=None) -> None:
    top_k = config.get("related", "top_k", default=5)
    min_sim = config.get("related", "min_similarity", default=0.55)

    targets = [it for it in course.items if it.is_content and _embed_text(it)]
    if len(targets) < 2:
        return

    vecs = []
    keep = []
    total = len(targets)
    for i, it in enumerate(targets, 1):
        log(f"  [{i}/{total}] embed: {it.rel_path}")
        try:
            v = llm.embed(_embed_text(it))
        except Exception:
            v = []
        if v:
            vecs.append(np.asarray(v, dtype=np.float32))
            keep.append(it)
        if progress:
            progress(i, total)

    if len(keep) < 2:
        return

    mat = np.vstack(vecs)
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    norms[norms == 0] = 1.0
    mat = mat / norms
    sims = mat @ mat.T
    np.fill_diagonal(sims, -1.0)

    for i, it in enumerate(keep):
        order = np.argsort(-sims[i])
        related = []
        for j in order[: top_k * 2]:
            if sims[i, j] < min_sim:
                break
            related.append(keep[j].id)
            if len(related) >= top_k:
                break
        it.related = related
