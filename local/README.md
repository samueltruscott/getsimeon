# Simeon — the Mac app

Turns a Canvas course export into a richer, AI-ready **Obsidian vault**. It runs entirely
on this Mac, using a local model through [Ollama](https://ollama.com).

This is the middle step of building a Simeon subject:

**Canvas → Simeon extension (a zip in Downloads) → the Simeon Mac app (a vault) → Claude builds the subject**

The extension's export is Obsidian-shaped already, but it has three gaps:
- the real content is locked inside `.pptx` / `.pdf` / `.docx` / `.xlsx` files
- the links only follow Canvas's folders
- nothing summarises the course

The Simeon Mac app fills them:

1. **Pulls the text out** of every slide deck, reading and document, into companion notes.
2. **Summarises, tags and cross-links** everything with a local model:
   - `Concepts/` hub notes, each listing every file on one idea
   - "Related" links between notes, found with embeddings
3. **Writes a course briefing**: `Course Context.md`, plus a short `_ai/COURSE_CONTEXT.md` to hand to any AI.
4. **Makes the vault explain itself** to an AI. Every vault gets:
   - `AGENTS.md` / `CLAUDE.md` orientation files
   - the [kepano/obsidian-skills](https://github.com/kepano/obsidian-skills) in `.claude/skills/`

   Switch the skills off with `vault.include_obsidian_skills` in `config.yaml`.

The export is never modified; each course gets a fresh vault in `out/`.

This is a copy of **SuperCanvas Local** (in `~/Claude Code/Local LLM to Analyse PDF's and so
on.`, left exactly as it was), rebuilt as part of Simeon. The copy changes:
- Simeon's name, icon, colours and type
- it takes the Simeon extension's `.zip` directly
- it recognises "Simeon - " exports
- it writes `.simeon_manifest.json`, and still understands vaults the original built

## Setup

The Mac app carries its own Python and makes `local/.venv` from it (see
[`mac-app/README.md`](mac-app/README.md)), so nothing here is needed to use the app. To run the
engine yourself, or to develop it, make a venv of your own; the app leaves it alone:

```bash
cd local
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt

# local models (set in config.yaml)
ollama pull qwen2.5:7b-instruct   # or llama3.2:3b, faster on 8 GB of RAM
ollama pull nomic-embed-text      # embeddings for the "Related" links
```

Ollama has to be running (open the Ollama app, or `ollama serve`).

## Usage

**The app:** `cd mac-app && ./build.sh`, then open `mac-app/build/Simeon.app`
(see [`mac-app/README.md`](mac-app/README.md)). Its two cards split it:
- **Local model** runs this engine and builds a vault.
- **Claude Code** skips the vault and has Claude Code build a Simeon subject straight from the export, with the `/build-subject` skill.

**The command line:**

```bash
cd local
.venv/bin/python -m course_context check                  # is Ollama ready?
.venv/bin/python -m course_context build "~/Downloads/Simeon - BE601 Data Analytics I.zip" -o ./out
.venv/bin/python -m course_context build "<zip or folder>" --model llama3.2:3b --limit 10   # quick try
```

A full course takes around half an hour on an 8 GB Mac. Everything the models produce is
cached in `.cache/`, so a rebuild is nearly instant.

| Flag | Purpose |
|------|---------|
| `--model` / `--embed-model` | other models for this run |
| `--stages ingest,extract,write` | run part of the pipeline (these three need no Ollama) |
| `--limit N` | only enrich the first N items |
| `--dry-run` | everything except writing the vault |
| `--vision` | also read diagram-heavy slide pages with a vision model (experimental) |
| `--vision-model TAG` | `moondream`, `gemma4:e2b`, `gemma4:31b-cloud` |
| `--vision-pages N` | max visual pages per file |

### Reading slides visually (experimental)

`--vision` sends **only the visually rich PDF pages** to a vision model:
- diagrams and charts
- equations
- handwriting

PyMuPDF picks those pages out. The results are merged into each slide's summary and
concepts, and into a `## Visual notes` section. It's off by default; the settings are under
`vision:` in `config.yaml`. On 8 GB of RAM, start with `moondream`.

## Pipeline

`ingest → extract → visuals → enrich → concepts → related → context → write`

`/build-subject` runs only `ingest,extract,visuals,write`, with no model: the text of every
file, plus the pages whose meaning is in a picture.

**`extract`** keeps a file's text whole up to 400,000 characters (`extract.max_chars`, as the course library). A longer
one is cut at the last page, slide or sheet that fits, never mid-page: its note gets `truncated: true` and a line saying
which pages are there, and the log says `extract[ok, cut: pages 1–118 of 240]`. A spreadsheet keeps 200 rows a sheet
and says how many more there were. The Ollama stages cut their own input (`enrich.max_input_chars`).

**`visuals`** finds the pages text extraction can't read: graphs, diagrams, charts, scans,
handwritten working. What it keeps:
- a small JPEG of each in `_visuals/`, and `_visuals/VISUALS.md` listing them, most visual first
- a mark on each of those pages in the companion notes

What it leaves out:
- a picture the course repeats (a logo, a cover photo, a divider's background)
- anything past the cap: 15 pages a file, 120 a course (`--visual-pages N` changes the course cap)

Past papers and solutions (by `course.json`'s `kind`, else by name: `course_context/kinds.py`) are
pictured in full, up to 200 pages a course (`visuals.max_paper_pages`), on top of that cap. They're
listed first in `VISUALS.md`, and a scan's note says its pages are pictured.

**`_ai/UNREAD.md`** lists what couldn't be read as text: scans (with how many pages are pictured),
files that failed (an old `.ppt` or `.xls`, a damaged or password-protected file), files of a kind the
engine doesn't read (a `.heic` photo), and files cut short. It's a list, not a gate, and isn't written
when everything read. Plain text (`.txt`, `.csv`, `.tsv`, `.tex`) is read as it is, and on a Mac `.doc`,
`.rtf` and `.odt` go through macOS's `textutil`.

The skill takes a light look at up to about 15 of them. Ticking **The slides are
image-heavy** under Advanced in the Mac app makes it look at them all.

The extractor also reads PowerPoint text inside grouped shapes, and writes out each
chart's numbers.

**Your notes** (beta) have their own command, used only by `/build-subject-with-notes`:

```bash
.venv/bin/python -m course_context notes "Finance notes.docx" -o /tmp/notes
```

It reads the student's Google Doc, downloaded as Word, Markdown, text or PDF. It splits
the Doc into a section per lecture or tab, marks what they flagged (exam, unsure,
highlighted), and writes `notes.draft.json` and `NOTES.md`. The engine as it was before
notes is tagged `engine-backup-before-notes`.

**What changed in a course** has its own command too, for updating a plan
(`/update-subject`) and for recording what a new one was built from (`/build-subject`):

```bash
.venv/bin/python -m course_context diff "<newer export>" --against ../src/subjects/<id>/source.json -o /tmp/changes
```

It compares two exports of the same course by a fingerprint of each file, so the older
export needn't be kept: `source.json` is the record of it. It writes `source.json` for the
newer one, `changes.json`, and `CHANGES.md`, which lists what was added, changed, removed
and renamed. The one line an export writes differently every time, the Course Index's
date, doesn't count as a change. `--against` takes an older export too, and without it
every file is new. Before this, the repo is tagged `backup-before-plan-updates`.

**The engine before all this** is tagged `engine-backup-2026-09-22`. To go back to it,
engine and skill together:

```bash
git checkout engine-backup-2026-09-22 -- local/course_context .claude/skills/build-subject
```

## Tests

```bash
cd local && .venv/bin/python -m unittest tests/test_engine.py tests/test_visuals.py tests/test_notes.py tests/test_changes.py
```

The tests build from a zip shaped like the extension's, and from a folder, without Ollama.
They also check that a rebuild keeps files you added, and that a broken zip gives a clear error.

## What stays out of git

`.venv/`, `.cache/` and the build folders are made on this Mac. **`out/` is never committed**:
the vaults hold the course's own slides, readings and exams.
