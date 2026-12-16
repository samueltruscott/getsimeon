"""Command-line entry point.

    python -m course_context build "<course folder or export .zip>" -o ./out
    python -m course_context build "<folder>" --progress json   # JSONL stream for the GUI
    python -m course_context check [--json]    # verify Ollama + models are ready
    python -m course_context models [--json]   # list installed Ollama models
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
import zipfile
from pathlib import Path

from . import __version__
from .cache import Cache
from .config import Config
from .model import LLM
from .pipeline import run_build


def _emit_plain(ev: dict) -> None:
    t = ev.get("type")
    if t == "stage":
        print(f"== [{ev['index']}/{ev['count']}] {ev['name']}", flush=True)
    elif t == "log":
        print(f"   {ev['line']}", flush=True)
    elif t == "done":
        # (the "vault written: …" log event has already printed the path)
        print(f"Done in {ev['seconds']}s", flush=True)
    elif t == "error":
        print(f"ERROR: {ev['message']}", flush=True)
    # progress events are intentionally silent in plain mode


def _emit_json(ev: dict) -> None:
    print(json.dumps(ev, ensure_ascii=False), flush=True)


def _apply_model_overrides(cfg: Config, args) -> None:
    if getattr(args, "model", None):
        cfg.data["models"]["text"] = args.model
    if getattr(args, "embed_model", None):
        cfg.data["models"]["embed"] = args.embed_model


def cmd_build(args) -> int:
    cfg = Config.load(args.config)
    _apply_model_overrides(cfg, args)
    out_dir = args.output or cfg.get("output_dir", default="./out")
    stages = (args.stages.split(",") if args.stages else cfg.get("stages")) or []
    stages = [s.strip() for s in stages if s.strip()]

    # Optional vision stage (off unless --vision or config vision.enabled).
    if args.vision_model:
        cfg.data.setdefault("vision", {})["model"] = args.vision_model
    if args.visual_pages:
        cfg.data.setdefault("visuals", {})["max_pages_total"] = args.visual_pages
    if args.vision_pages:
        cfg.data.setdefault("vision", {})["max_pages_per_file"] = args.vision_pages
    vision_on = args.vision or cfg.get("vision", "enabled", default=False)
    if vision_on and "vision" not in stages:
        stages.append("vision")   # run_build orders stages by STAGE_ORDER

    on_event = _emit_json if args.progress == "json" else _emit_plain
    build = lambda source: run_build(
        source, out_dir, cfg, stages,
        on_event=on_event, cache_dir=args.cache, limit=args.limit, dry_run=args.dry_run,
        keep_names=args.keep_names,
    )
    if not str(args.source).lower().endswith(".zip"):
        return build(args.source)
    # The Simeon extension saves a course as "Simeon - <course>.zip" holding one folder.
    # Unpack it somewhere temporary; the vault gets its own copy of everything.
    with tempfile.TemporaryDirectory(prefix="simeon-local-") as tmp:
        try:
            with zipfile.ZipFile(Path(args.source).expanduser()) as z:
                z.extractall(tmp)   # extractall drops absolute paths and ".." parts
        except (OSError, zipfile.BadZipFile) as e:
            on_event({"type": "error", "message": f"Couldn't open the zip: {e}"})
            return 2
        entries = [p for p in Path(tmp).iterdir() if p.name not in ("__MACOSX", ".DS_Store")]
        root = entries[0] if len(entries) == 1 and entries[0].is_dir() else Path(tmp)
        on_event({"type": "log", "line": f"unzipped {Path(args.source).name}"})
        return build(root)


def cmd_check(args) -> int:
    cfg = Config.load(args.config)
    _apply_model_overrides(cfg, args)
    problems = LLM(cfg, Cache(args.cache)).check()
    if args.json:
        print(json.dumps({
            "ok": not problems,
            "problems": problems,
            "text_model": cfg.text_model,
            "embed_model": cfg.embed_model,
        }), flush=True)
        return 0 if not problems else 2
    if problems:
        print("Not ready:", flush=True)
        for p in problems:
            print(f"  - {p}", flush=True)
        return 2
    print(f"OK — Ollama reachable; models '{cfg.text_model}' and "
          f"'{cfg.embed_model}' available.", flush=True)
    return 0


def cmd_notes(args) -> int:
    """Your own notes (a Google Doc download) into sections, for /build-subject-with-notes."""
    from .notes import NeedsReading, write_notes
    try:
        notes = write_notes(args.file, args.output)
    except NeedsReading as e:
        print(str(e), flush=True)
        return 3
    except (ValueError, FileNotFoundError) as e:
        print(str(e), flush=True)
        return 2
    if not args.keep_names:
        # the notes have no list of names: emails, profile links and "Dr X" come out
        from .names import Scrubber
        try:
            own = Path(args.file).read_text(encoding="utf-8", errors="replace")
        except OSError:
            own = ""
        scrub = Scrubber(corpus=own)
        for f in ("notes.draft.json", "NOTES.md"):
            p = Path(args.output) / f
            if p.exists():
                p.write_text(scrub(p.read_text(encoding="utf-8")), encoding="utf-8")
    st = notes["stats"]
    print(f"notes: {st['sections']} sections, {st['characters']:,} characters — "
          f"{st['exam']} flagged for the exam, {st['confused']} unsure, {st['highlight']} highlighted",
          flush=True)
    for s in notes["sections"]:
        print(f"  {s['id']}  {s['title']}", flush=True)
    print(f"wrote {args.output}/notes.draft.json and NOTES.md", flush=True)
    return 0


def cmd_check_plan(args) -> int:
    """A built plan against the course: every past-paper question in, every answer's numbers checked, figures as set."""
    from .plancheck import run
    return run(args.subject, args.work, args.export)


def cmd_verify_plan(args) -> int:
    """The app's own check once a build or update has finished: the plan builds, Simeon's tests, check-plan."""
    from .verify import run
    return run(args.subject, args.work, args.export)


def cmd_traces(args) -> int:
    """Where a model answer's numbers come from: checks.py's traces, kept only where they match the plan."""
    from .traces import run
    return run(args.subject, args.work)


def cmd_readings(args) -> int:
    """The course's articles, for a reading-heavy build: readings.json and READINGS.md."""
    from .readings import write_readings
    r = write_readings(args.dir)
    print(f"readings: {len(r['articles'])} articles, {r['pages']} pages, in {len(r['batches'])} batches — "
          + ("reading-heavy: build it an article at a time" if r["heavy"] else "not reading-heavy"), flush=True)
    for a in r["articles"]:
        print(f"  {a['id']}  {a['pages']}p  {a['title']}", flush=True)
    print(f"wrote {args.dir}/readings.json and READINGS.md", flush=True)
    return 0


def cmd_diff(args) -> int:
    """What changed in the course since the plan's record of it, for /update-subject."""
    from .changes import write_changes
    try:
        ch = write_changes(args.source, args.output, against=args.against)
    except (ValueError, FileNotFoundError) as e:
        print(str(e), flush=True)
        return 2
    if ch["baseline"]:
        print(f"diff: {len(ch['added'])} added, {len(ch['changed'])} changed, {len(ch['removed'])} removed, "
              f"{len(ch['moved'])} moved, {ch['unchanged']} the same", flush=True)
    else:
        print(f"diff: no earlier record — {len(ch['added'])} files, all listed as new", flush=True)
    if ch.get("other_course"):
        print("diff: the two exports are of different Canvas courses", flush=True)
    print(f"wrote {args.output}/source.json, changes.json and CHANGES.md", flush=True)
    return 0


def cmd_library(args) -> int:
    """The course library: the course's own text, organised, kept in the plan's folder for Ask Simeon's Reference the
    course and the assistant's course tools (library.py). No AI."""
    from .library import build_library
    try:
        out, n = build_library(args.source, args.plan, work=args.work, root=args.root, keep_names=args.keep_names,
                               log=lambda line: print(line, flush=True))
    except ValueError as e:
        print(f"ERROR: {e}", flush=True)
        return 2
    print(f"Course library for {args.plan}: {n['documents']} files, {n['passages']} passages, {n['notes']} notes, "
          f"{n['pictures']} page pictures ({n['described']} described), {n['cards']} cards, {n['concepts']} concepts "
          f"({n['size_kb']} KB) → {out.parent}", flush=True)
    if n["undescribed"]:
        print(f"Pictured pages with no description yet ({len(n['undescribed'])}): look at each and say what it shows in "
              f"pictures.json in the work folder, then run this again.", flush=True)
        for line in n["undescribed"]:
            print(f"  {line}", flush=True)
    if n["uncarded"]:
        print(f"Teaching files with no card yet ({len(n['uncarded'])}):", flush=True)
        for f in n["uncarded"]:
            print(f"  {f}", flush=True)
    return 0


def is_derived_model(name: str) -> bool:
    """One of Simeon's own copies of a model with a longer context (`gpt-oss:20b-simeon64k`): never offered as a model
    of its own (Assistant.ollamaIsDerived, assistant::ollama_is_derived)."""
    return ":" in name and "-simeon" in name.split(":", 1)[1]


def cmd_models(args) -> int:
    """List installed Ollama models (for the app's model dropdown), without Simeon's own copies of them."""
    cfg = Config.load(args.config)
    names: list[str] = []
    error = ""
    try:
        resp = LLM(cfg, Cache(args.cache)).client.list()
        for m in resp.get("models", []):
            name = m.get("model") or m.get("name")
            if name and not is_derived_model(name):
                names.append(name)
    except Exception as e:  # noqa: BLE001
        error = str(e)
    names = sorted(set(names))
    if args.json:
        print(json.dumps({"models": names, "error": error}), flush=True)
    else:
        if error:
            print(f"Could not reach Ollama: {error}", flush=True)
            return 2
        for n in names:
            print(n, flush=True)
    return 0 if not error else 2


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="course_context",
        description="Turn a Canvas course export into an enriched Obsidian vault.",
    )
    p.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    sub = p.add_subparsers(dest="command", required=True)

    b = sub.add_parser("build", help="build an enriched vault from a course folder")
    b.add_argument("source", help="the course export: a folder, or the Simeon extension's .zip")
    b.add_argument("-o", "--output", help="output directory (default: config output_dir)")
    b.add_argument("-c", "--config", default="config.yaml", help="path to config.yaml")
    b.add_argument("--cache", default=".cache", help="cache directory")
    b.add_argument("--model", help="override text model (e.g. llama3.2:3b)")
    b.add_argument("--embed-model", help="override embedding model")
    b.add_argument("--stages", help="comma-separated subset of stages to run")
    b.add_argument("--limit", type=int, help="only enrich the first N items (fast test)")
    b.add_argument("--dry-run", action="store_true", help="run pipeline but don't write vault")
    b.add_argument("--progress", choices=["plain", "json"], default="plain",
                   help="output format: human text (default) or one JSON object per line")
    b.add_argument("--keep-names", action="store_true",
                   help="leave people's names in (by default classmates become 'a student' and staff 'the lecturer')")
    b.add_argument("--vision", action="store_true",
                   help="read visually-rich slide pages with a vision model (VLM)")
    b.add_argument("--vision-model",
                   help="vision model tag (e.g. moondream, gemma4:e2b, gemma4:31b-cloud)")
    b.add_argument("--vision-pages", type=int, help="max visual pages per file")
    b.add_argument("--visual-pages", type=int,
                   help="visuals stage: most pages to picture, course-wide (default 120)")
    b.set_defaults(func=cmd_build)

    c = sub.add_parser("check", help="verify Ollama + models are ready")
    c.add_argument("-c", "--config", default="config.yaml")
    c.add_argument("--cache", default=".cache")
    c.add_argument("--model")
    c.add_argument("--embed-model")
    c.add_argument("--json", action="store_true", help="emit a JSON status object")
    c.set_defaults(func=cmd_check)

    m = sub.add_parser("models", help="list installed Ollama models")
    m.add_argument("-c", "--config", default="config.yaml")
    m.add_argument("--cache", default=".cache")
    m.add_argument("--json", action="store_true", help="emit a JSON list")
    m.set_defaults(func=cmd_models)

    n = sub.add_parser("notes", help="read your own notes (a Google Doc download, an Anki deck, any text) into sections")
    n.add_argument("file", help="the notes: .docx, .md, .txt, .pdf or .html")
    n.add_argument("-o", "--output", required=True, help="where notes.draft.json and NOTES.md go")
    n.add_argument("--keep-names", action="store_true", help="leave names, emails and titles as written")
    n.set_defaults(func=cmd_notes)

    d = sub.add_parser("diff", help="what changed in a course since the plan's record of it")
    d.add_argument("source", help="the new export: zip or folder")
    d.add_argument("--against", help="the plan's source.json, or an older export (zip or folder)")
    d.add_argument("-o", "--output", required=True, help="where source.json, changes.json and CHANGES.md go")
    d.set_defaults(func=cmd_diff)

    ck = sub.add_parser("check-plan", help="a built plan against the course: coverage, checked numbers, figures as set")
    ck.add_argument("subject", help="the plan's id, e.g. be302")
    ck.add_argument("--work", required=True, help="the build's work folder (papers.json, checks.json, the extracted papers)")
    ck.add_argument("--export", help="the course export (folder or zip), to count its past papers from its own course.json")
    ck.set_defaults(func=cmd_check_plan)
    vp = sub.add_parser("verify-plan", help="the app's check once a build ends: the plan builds, its tests, check-plan; kept beside it")
    vp.add_argument("subject", help="the plan's id, e.g. be302")
    vp.add_argument("--work", required=True, help="the build's work folder")
    vp.add_argument("--export", help="the course export (folder or zip)")
    vp.set_defaults(func=cmd_verify_plan)
    tr = sub.add_parser("traces", help="where a model answer's numbers come from, from checks.py, beside the plan")
    tr.add_argument("subject", help="the plan's id, e.g. be302")
    tr.add_argument("--work", required=True, help="the build's work folder, with checks.py's traces_raw.json")
    tr.set_defaults(func=cmd_traces)
    r = sub.add_parser("readings", help="the course's articles, for a reading-heavy build")
    r.add_argument("dir", help="the scratch folder a build extracted the course into")
    r.set_defaults(func=cmd_readings)
    from . import steps
    steps.add_parser(sub)
    lb = sub.add_parser("library", help="the course library, in the plan's folder, for Ask Simeon and the course tools (no AI)")
    lb.add_argument("source", help="the course export: a folder, or the Simeon extension's .zip")
    lb.add_argument("--plan", required=True, help="the plan's id, e.g. be302")
    lb.add_argument("--work", help="the build's work folder: its cards, concepts.json and pictures.json")
    lb.add_argument("--keep-names", action="store_true", help="leave people's names in, as a build with --keep-names does")
    lb.add_argument("--root", help="the Simeon folder (default: the one this engine is in)")
    lb.set_defaults(func=cmd_library)
    return p


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return args.func(args)
    except KeyboardInterrupt:
        print("\nInterrupted.", flush=True)
        return 130


if __name__ == "__main__":
    sys.exit(main())
