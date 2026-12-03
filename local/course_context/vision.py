"""Optional vision-enrichment stage: read visually-rich slide pages with a VLM.

Pluggable backend (Ollama) — swap the model tag to use a tiny local VLM
(`moondream` / `llava`), local Gemma 4 (`gemma4:e2b`), or cloud Gemma 4
(`gemma4:31b-cloud`). Only pages with embedded images or sparse text are sent,
so the cost stays bounded on low-RAM machines. Results cache on the image bytes,
so re-runs and backend comparisons are cheap.
"""

from __future__ import annotations

import hashlib
from typing import Protocol, runtime_checkable

from .cache import Cache
from .config import Config
from .ingest import Course
from .utils import collapse_ws, sha256

# The vision prompt lives in config.py DEFAULTS (overridable via config.yaml) —
# single source of truth; Config.load always merges DEFAULTS so it is present.


@runtime_checkable
class VisionBackend(Protocol):
    name: str
    def describe(self, image: bytes, prompt: str) -> str: ...


class OllamaVisionBackend:
    """Describe an image via any Ollama multimodal model (local or cloud)."""

    def __init__(self, client, cache: Cache, model: str,
                 options: dict | None = None, keep_alive=0):
        self.client = client
        self.cache = cache
        self.model = model
        self.name = model
        self.options = dict(options or {})
        self.keep_alive = keep_alive

    def describe(self, image: bytes, prompt: str) -> str:
        payload = f"{prompt}\x1f{hashlib.sha256(image).hexdigest()}"
        cached = self.cache.get(self.model, "vision", payload)
        if cached is not None:
            return cached
        resp = self.client.generate(
            model=self.model,
            prompt=prompt,
            images=[image],
            options=self.options,
            keep_alive=self.keep_alive,
        )
        text = collapse_ws(resp.get("response", ""))
        self.cache.set(self.model, "vision", payload, text)
        return text


def build_backend(cfg: Config, client, cache: Cache) -> OllamaVisionBackend:
    return OllamaVisionBackend(
        client=client,
        cache=cache,
        model=cfg.get("vision", "model", default="moondream"),
        options={"temperature": cfg.get("vision", "temperature", default=0.2)},
        keep_alive=cfg.get("vision", "keep_alive", default=0),
    )


def select_visual_pages(pdf_path: str, cfg: Config) -> list[tuple[int, bytes]]:
    """Render only the visually-rich pages of a PDF to PNG bytes.

    A page qualifies if it has embedded images OR little selectable text
    (diagram/figure/handwritten slides). Capped at `max_pages_per_file`.
    """
    import fitz  # PyMuPDF — already a dependency (see extractors._pdf)

    min_text = cfg.get("vision", "min_text_chars", default=240)
    max_pages = cfg.get("vision", "max_pages_per_file", default=3)
    dpi = cfg.get("vision", "dpi", default=110)

    pages: list[tuple[int, bytes]] = []
    with fitz.open(pdf_path) as doc:
        for i, page in enumerate(doc, 1):
            text = page.get_text("text")
            visual = bool(page.get_images()) or len(text.strip()) < min_text
            if not visual:
                continue
            pix = page.get_pixmap(dpi=dpi)
            pages.append((i, pix.tobytes("png")))
            if len(pages) >= max_pages:
                break
    return pages


def run_vision(course: Course, backend: VisionBackend, cfg: Config,
               *, log=print, progress=None) -> None:
    """Populate `item.visual_notes` for PDF slide files (PPTX out of scope)."""
    prompt = cfg.get("vision", "prompt", default="Describe this lecture slide.")
    targets = [it for it in course.items
               if it.is_binary and it.ext == ".pdf" and it.is_content]
    total = len(targets)
    for idx, item in enumerate(targets, 1):
        try:
            pages = select_visual_pages(item.source_path, cfg)
        except Exception as e:  # noqa: BLE001 - never abort the run
            log(f"  [{idx}/{total}] vision skip {item.rel_path}: {type(e).__name__}")
            if progress:
                progress(idx, total)
            continue

        notes = []
        for pageno, image in pages:
            try:
                desc = backend.describe(image, prompt).strip()
            except Exception as e:  # noqa: BLE001
                desc = f"(vision failed: {type(e).__name__})"
            if desc:
                notes.append(f"### Page {pageno} (visual)\n{desc}")
        if notes:
            item.visual_notes = "\n\n".join(notes)
            item.content_hash = sha256(item.text + item.visual_notes)
        log(f"  [{idx}/{total}] vision: {item.rel_path} ({len(pages)} page(s))")
        if progress:
            progress(idx, total)
