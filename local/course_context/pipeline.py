"""Pipeline orchestration shared by the CLI and the macOS app front-end.

`run_build` drives the full ingest→…→write pipeline and reports everything through
a single `on_event(dict)` sink. The CLI renders those events as plain text or as
line-delimited JSON (`--progress json`); the SwiftUI app parses the JSON stream.
"""

from __future__ import annotations

import time
from pathlib import Path
from typing import Callable

from .cache import Cache
from .concepts import build_concepts
from .config import Config
from .context import build_ai_context, build_primer
from .enrich import enrich_all
from .extractors import extract_all
from .ingest import ingest
from .links import build_related
from .model import LLM
from . import names
from .utils import safe_filename
from .vault import write_vault

# Canonical stage order used for progress numbering.
STAGE_ORDER = ["ingest", "extract", "visuals", "vision", "enrich", "concepts", "related",
               "context", "write"]

Event = dict
OnEvent = Callable[[Event], None]


def run_build(
    source: str,
    out_dir: str,
    cfg: Config,
    stages: list[str],
    *,
    on_event: OnEvent | None = None,
    cache_dir: str = ".cache",
    limit: int | None = None,
    dry_run: bool = False,
    keep_names: bool = False,
) -> int:
    """Run the pipeline. Returns a process-style exit code (0 ok, 2 not-ready)."""
    emit: OnEvent = on_event or (lambda ev: None)

    def log(msg: str) -> None:
        emit({"type": "log", "line": msg})

    cache = Cache(cache_dir)
    llm = LLM(cfg, cache)

    if {"enrich", "related", "context"} & set(stages):
        problems = llm.check()
        if problems:
            for p in problems:
                log(f"Ollama not ready: {p}")
            emit({"type": "error", "message": "Ollama not ready: " + "; ".join(problems)})
            return 2

    if "vision" in stages:
        vmodel = cfg.get("vision", "model", default="moondream")
        if not vmodel.endswith("-cloud") and not llm.has_model(vmodel):
            # Hard gate, same as text/embed models: a missing vision model must
            # fail fast, not produce a vault full of "(vision failed: …)" notes.
            msg = f"vision model '{vmodel}' not pulled — run: ollama pull {vmodel}"
            log(msg)
            emit({"type": "error", "message": msg})
            return 2

    active = [s for s in STAGE_ORDER if s in stages]
    total_stages = len(active)
    _idx = {"n": 0}

    def stage(name: str) -> None:
        _idx["n"] += 1
        emit({"type": "stage", "name": name, "index": _idx["n"], "count": total_stages})

    def prog(name: str):
        return lambda done, total: emit(
            {"type": "progress", "stage": name, "done": done, "total": total}
        )

    t0 = time.time()

    if "ingest" in stages:
        stage("ingest")
    log(f"ingest: {source}")
    course = ingest(source)
    log(f"{course.name}: {len(course.items)} items "
        f"({sum(it.is_binary for it in course.items)} binaries, "
        f"{sum(it.is_note for it in course.items)} notes)")

    if "extract" in stages:
        stage("extract")
        extract_all(course, cfg, log=log, progress=prog("extract"))

    # Names out (names.py), unless the student keeps them: before any AI stage, and in what's written.
    # The course's own text, so a lecturer's surname it uses as a word (price, bond) stays where it's one.
    scrub = None if keep_names else names.Scrubber(
        *names.load(course.source_root), corpus="\n".join(it.text for it in course.items if it.text))
    if scrub:
        names.scrub_course(course, scrub)

    if "visuals" in stages:
        stage("visuals")
        from .visuals import find_visuals
        find_visuals(course, cfg, log=log, progress=prog("visuals"))

    if "vision" in stages:
        stage("vision")
        from .vision import build_backend, run_vision
        backend = build_backend(cfg, llm.client, cache)
        run_vision(course, backend, cfg, log=log, progress=prog("vision"))

    if "enrich" in stages:
        stage("enrich")
        enrich_all(llm, course, cfg, log=log, limit=limit, progress=prog("enrich"))

    concepts = []
    if "concepts" in stages:
        stage("concepts")
        concepts = build_concepts(course, cfg, llm)
        log(f"{len(concepts)} concept notes")

    if "related" in stages:
        stage("related")
        build_related(llm, course, cfg, log=log, progress=prog("related"))

    primer, ai_context = "", ""
    if "context" in stages:
        stage("context")
        ctx_prog = prog("context")
        primer = build_primer(llm, course, concepts)   # the slow LLM call
        ctx_prog(1, 2)
        ai_context = build_ai_context(course, concepts)
        ctx_prog(2, 2)

    out_path = ""
    if "write" in stages:
        stage("write")
        if dry_run:
            log("write (dry-run: skipped)")
        else:
            try:
                out_path = str(write_vault(course, concepts, primer, ai_context, out_dir, cfg, log=log))
            except Exception as e:  # noqa: BLE001 - said in words, and no names left behind
                # a half-written folder (disk full, a file that wouldn't copy) still has the export's list of names
                # and notes not yet scrubbed: take them out of what's there before saying what went wrong
                partial = Path(out_dir).expanduser().resolve() / safe_filename(course.name)
                if scrub and partial.is_dir():
                    names.scrub_tree(partial, scrub)
                log(f"write failed: {type(e).__name__}: {e}")
                emit({"type": "error", "message": f"The course's notes couldn't be written: {e}"})
                return 1
            if scrub:
                n = names.scrub_tree(out_path, scrub)
                log(f"names out: {n} file(s) had names, emails or profile links taken out")
            log(f"vault written: {out_path}")

    emit({"type": "done", "output": out_path, "seconds": round(time.time() - t0, 1)})
    return 0
