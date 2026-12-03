"""Aggregate item concepts into concept (Map-of-Content) notes.

A concept that appears across >= min_items items becomes `Concepts/<Concept>.md`
that links every item touching it — the conceptual cross-link layer SuperCanvas
lacks. Each contributing item gets back-links to its concept notes.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

import numpy as np

from .config import Config
from .ingest import Course, Item
from .utils import normalize_concept_key, safe_filename

# Concepts that are really course administration / exam logistics rather than
# subject matter. Kept (a student may want them) but separated from the topic
# layer so the concept graph reads as pure subject matter. Override via
# config `concepts.admin_keywords`.
DEFAULT_ADMIN_KEYWORDS = [
    # exam & assessment logistics
    "exam", "exams", "examination", "midterm", "re-exam", "resit",
    "exam preparation", "exam registration", "exam logistics",
    "closed-book", "open-book", "multiple-choice",
    # registration / scheduling / grading admin
    "registration", "register", "enrol", "enrolment", "enrollment",
    "deadline", "deadlines", "schedule", "timetable", "grade", "grading",
    "grade scale", "attendance", "submission",
    # platforms & policies
    "digiexam", "mylab", "platform", "syllabus", "plagiarism",
    "academic integrity", "ai policy", "copyright", "office hours",
    "special needs", "wellbeing", "ambassador", "account confirmation",
    "course information", "course deadline", "group assignment rules",
    "logistics",
]


def _is_admin_concept(title: str, keywords) -> bool:
    """True if a concept name is course-admin/logistics rather than subject matter."""
    t = title.lower()
    for kw in keywords:
        kw = kw.lower()
        if " " in kw or "-" in kw:
            if kw in t:
                return True
        elif re.search(rf"\b{re.escape(kw)}\b", t):
            return True
    return False


@dataclass
class Concept:
    title: str                    # display title (most common variant)
    key: str                      # normalised merge key
    rel_path: str                 # vault path of the concept note (no extension)
    item_ids: list = field(default_factory=list)
    variants: set = field(default_factory=set)
    is_admin: bool = False         # course logistics vs. subject matter


def build_concepts(course: Course, config: Config, llm=None) -> list[Concept]:
    min_items = config.get("concepts", "min_items", default=2)
    max_concepts = config.get("concepts", "max_concepts", default=60)

    groups: dict[str, Concept] = {}
    variant_counts: dict[str, dict[str, int]] = {}
    for item in course.items:
        if not item.is_content:
            continue
        for raw in item.key_concepts:
            key = normalize_concept_key(raw)
            if not key:
                continue
            c = groups.get(key)
            if c is None:
                c = Concept(title=raw, key=key, rel_path="")
                groups[key] = c
                variant_counts[key] = {}
            if item.id not in c.item_ids:
                c.item_ids.append(item.id)
            c.variants.add(raw)
            variant_counts[key][raw] = variant_counts[key].get(raw, 0) + 1

    # second pass: merge semantically-equivalent concepts via embeddings
    if llm is not None:
        _merge_similar(groups, variant_counts, config, llm)

    admin_keywords = config.get("concepts", "admin_keywords", default=DEFAULT_ADMIN_KEYWORDS)
    separate_admin = config.get("concepts", "separate_admin", default=True)

    # keep concepts shared by >= min_items; set display title + admin flag
    concepts = [c for c in groups.values() if len(c.item_ids) >= min_items]
    for c in concepts:
        c.title = max(variant_counts[c.key].items(), key=lambda kv: kv[1])[0]
        c.is_admin = separate_admin and _is_admin_concept(c.title, admin_keywords)
    # subject matter first (so it fills the cap), then admin; most-connected within each
    concepts.sort(key=lambda c: (c.is_admin, -len(c.item_ids), c.key))
    concepts = concepts[:max_concepts]

    used_names: set[str] = set()
    by_id = course.by_id()
    for c in concepts:
        fname = safe_filename(c.title)
        base = fname
        n = 2
        while fname.lower() in used_names:
            fname = f"{base} ({n})"
            n += 1
        used_names.add(fname.lower())
        c.rel_path = f"Concepts/{fname}"
        # back-link concept onto each contributing item
        for iid in c.item_ids:
            it = by_id.get(iid)
            if it is not None:
                it.concept_links.append(c.rel_path)

    return concepts


def _merge_similar(groups, variant_counts, config, llm) -> None:
    """Greedily merge concept groups whose names are near-synonyms (embeddings)."""
    thresh = config.get("concepts", "merge_similarity", default=0.82)
    keys = list(groups.keys())
    vecs: dict[str, np.ndarray] = {}
    for k in keys:
        rep = max(variant_counts[k].items(), key=lambda kv: kv[1])[0]
        try:
            v = llm.embed(rep)
        except Exception:
            v = None
        if v:
            arr = np.asarray(v, dtype=np.float32)
            n = np.linalg.norm(arr) or 1.0
            vecs[k] = arr / n
    keys = [k for k in keys if k in vecs]
    if len(keys) < 2:
        return

    parent = {k: k for k in keys}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for i in range(len(keys)):
        for j in range(i + 1, len(keys)):
            a, b = keys[i], keys[j]
            if float(vecs[a] @ vecs[b]) >= thresh:
                ra, rb = find(a), find(b)
                if ra != rb:
                    big, small = (ra, rb) if len(groups[ra].item_ids) >= len(groups[rb].item_ids) else (rb, ra)
                    parent[small] = big

    for k in keys:
        r = find(k)
        if r == k:
            continue
        root, child = groups[r], groups[k]
        for iid in child.item_ids:
            if iid not in root.item_ids:
                root.item_ids.append(iid)
        root.variants |= child.variants
        for var, cnt in variant_counts[k].items():
            variant_counts[r][var] = variant_counts[r].get(var, 0) + cnt
        del groups[k]
