"""Small shared helpers: hashing, slugs, wikilinks, text cleanup."""

from __future__ import annotations

import hashlib
import re

# Characters Obsidian disallows in note/file names.
_ILLEGAL = re.compile(r'[\\/:*?"<>|#^\[\]]')
_WS = re.compile(r"\s+")


def read_text_any(path) -> str:
    """A text file as text: UTF-8 (a BOM dropped), else Windows' own encoding (cp1252), as an older Swedish .txt or
    .csv is often saved, so å, ä and ö come through instead of "\ufffd"."""
    from pathlib import Path
    data = Path(path).read_bytes()
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        return data.decode("cp1252", errors="replace")


def linked(path, root) -> bool:
    """Is this path, or a folder it's in below `root`, a symlink? A shortcut out of a course folder is never read."""
    from pathlib import Path
    path, root = Path(path), Path(root)
    while path != root and path != path.parent:
        if path.is_symlink():
            return True
        path = path.parent
    return False


def sha256(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8", "ignore")).hexdigest()


def collapse_ws(text: str) -> str:
    """Collapse runs of whitespace; keep paragraph breaks readable."""
    if not text:
        return ""
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    # Collapse 3+ newlines to 2, and trailing spaces on lines.
    text = re.sub(r"[ \t]+\n", "\n", text)
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


def truncate(text: str, max_chars: int) -> str:
    if text is None:
        return ""
    if len(text) <= max_chars:
        return text
    return text[:max_chars].rsplit(" ", 1)[0] + " …[truncated]"


def safe_filename(name: str) -> str:
    """Make a string safe to use as an Obsidian note/file name."""
    name = _ILLEGAL.sub("-", name)
    name = _WS.sub(" ", name).strip(" .-")
    return name or "untitled"


def wikilink(target: str, alias: str | None = None) -> str:
    """A path-relative wikilink. `target` is the vault-relative path WITHOUT .md.

    Using the full relative path makes links unambiguous even when two notes
    share a basename (SuperCanvas has several 'Question' discussions).
    """
    target = target.replace("\\", "/")
    if alias and alias != target.rsplit("/", 1)[-1]:
        return f"[[{target}|{alias}]]"
    return f"[[{target}]]"


def tag_slug(text: str) -> str:
    """Turn a phrase into a safe Obsidian #tag fragment (lowercase-hyphen).

    Obsidian tags may not start with a number, so leading digits/hyphens are
    stripped (e.g. "401k Plans" -> "k-plans", "2024 Review" -> "review").
    """
    text = text.lower().strip()
    text = re.sub(r"[^a-z0-9]+", "-", text).strip("-")
    text = re.sub(r"^[0-9-]+", "", text)   # tag cannot start with a number
    return text


def title_case_concept(text: str) -> str:
    """Normalise a concept phrase for display as a note title."""
    text = _WS.sub(" ", text).strip().strip(".,;:")
    # Keep existing capitalisation for short acronyms (e.g. NPV, IRR, CAPM).
    words = []
    for w in text.split(" "):
        if w.isupper() and len(w) <= 5:
            words.append(w)
        else:
            words.append(w[:1].upper() + w[1:])
    return " ".join(words)


# Trailing filler words that don't change which concept is meant.
_FILLER = {
    "calculation", "calculations", "model", "models", "formula", "formulas",
    "method", "methods", "rule", "rules", "analysis", "concept", "concepts",
}


def normalize_concept_key(text: str) -> str:
    """Key used to merge concept variants (case/plural/punctuation insensitive)."""
    key = text.lower().strip().strip(".,;:")
    key = re.sub(r"\s*\([^)]*\)", " ", key)        # drop "(NPV)" / "(annotated)"
    key = _WS.sub(" ", key).strip()
    words = key.split(" ")
    while len(words) > 1 and words[-1] in _FILLER:  # drop trailing "... calculations"
        words.pop()
    key = " ".join(words)
    # naive singularisation to merge 'cash flows' / 'cash flow'
    if key.endswith("ies") and len(key) > 4:
        key = key[:-3] + "y"
    elif key.endswith("ses") and len(key) > 4:
        key = key[:-2]
    elif key.endswith("s") and not key.endswith("ss") and len(key) > 3:
        key = key[:-1]
    return key
