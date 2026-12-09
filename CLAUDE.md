# Simeon — context for Claude

Simeon is a study partner: one self-contained HTML page (`Simeon.html`, built by
`src/build_app.py`) with a pixel-art squirrel. Each **subject** is a course prepared for
its exam:
- a day-by-day plan to the exam date
- past-paper questions with model answers and marking points, to self-mark
- a formula sheet
- a timed mock
- sometimes worked examples or one method per question type

Progress lives in the browser's `localStorage`. The only server parts are on getsimeon.com (`api/`): the encrypted box
for the phone link and recovery codes (`box.js`, ciphertext only) and the anonymous counts (`count.js`).

**How each feature works is in `docs/features.md`**, a section per feature. Read the one you're changing, not all of them:
What the export is missing · Working in the background · While you wait · Today, and hello · Your streak · Building a plan, one card at a time · Reports · Updating a plan · On your iPad & phone · Why there's no sharing · Ask Simeon · Simeon in the corner · miniSimeon · A cheat sheet · Your notes on a question · Where a number comes from · Marking a photo, or a typed answer · If your laptop breaks · A day is a day · How the day runs · How Simeon looks and sounds · This exam season · Your goal · In your calendar · The sidebar · More room · Motion · The Mac app's Settings · Settings' search · Midnight · Your plans, your way · The Desk · Backups · Before the first plan · Getting started · Ollama, on the student's own computer · Training off · Names out · Extra checks · Lecture by lecture · The course library · What the export carries · When something's wrong · Codex and a ChatGPT plan's limits · The three apps · Releases and updates · All updates · Intel Macs · The disk image · Anonymous counts · Readings · The demo · Help · Flashcards · A summary, for the day before · The day's recap · Understanding, not recall · Windows (and one app for both) · Simeon in Claude (the MCP server).

## Building a subject

The usual job here is turning a Canvas course into a new subject. Use the
**`/build-subject`** skill (`.claude/skills/build-subject/SKILL.md`), which walks the whole
pipeline. The pieces it uses:

- `local/`: the Simeon Mac app. It runs Claude Code or ChatGPT Codex — whichever the student's own
  subscription is, chosen under Settings → AI connection. Getting either onto the Mac is one button,
  **Install and sign in** (`InstallGuide.swift`): Terminal runs the official installer, then the
  sign-in, with the same command there to copy and every button to press spelled out. Its engine turns an export into
  readable notes; the no-AI stages (`--stages ingest,extract,write`) extract every PDF,
  slide deck and doc to text.
- `src/subjects/`: one folder per subject. **`src/subjects/README.md` is the reference for
  every field**, and `src/subjects/_template/` is a complete example to copy.
- `tests/test_subjects.js`: checks every subject against those rules. A subject is done
  when this passes.
- **Complete and checked, not just well-formed.** A build writes, in its work folder, `papers.json` (step 2: every
  past paper and every question in it), `checks.py`/`checks.json` (step 5: each answer with working recomputed),
  and before it ends runs `python -m course_context check-plan <id> --work <folder>` (`local/course_context/plancheck.py`):
  every past paper in the export inventoried, every past-paper question in the plan or left out with a reason, every
  answer checked (a figure checks.py computed found in the answer), every figure in a question found in its paper's own
  text. Its summary line goes in the report. The apps don't take the assistant's word for it: once it finishes they run
  `course_context verify-plan` themselves (the plan builds, `test_subjects.js`, check-plan), keep the result in
  `src/subjects/<id>/build/`, and show "Built, N things not checked" with Continue when anything's left. Then `course_context traces` saves, beside the plan, how
  each figure was worked out (`traces.json`, display only, kept only where it matches a figure the answer shows). The engine as it was before this is the git tag
  `engine-2026-10-15-before-checks`.

**Your notes** are optional too. When a build brings in the student's own notes (a
Google Doc downloaded as Word with **Tab: All Tabs**, or as Markdown), it runs **`/build-subject-with-notes`**
(`.claude/skills/build-subject-with-notes/SKILL.md`) instead. That skill is /build-subject
plus one step:
- it reads the notes with `course_context notes`
- it weights the plan with them
- it saves them as `notes.json` in the subject's folder

The notes never override the course material. Plans without notes build exactly as before.


## Don't break these

- **Storage keys.** Progress is under `simeon_v1`. Never rename a storage key without a move that copies, checks, then
  removes (`moveOldKey`, `Backups.renamed`). Never change a subject's `id`: progress is keyed on it.
- **The release key.** `tools/release/simeon-release.pub` is built into every installed copy: never make a new one. No
  signing key ever goes on GitHub. The signed message is `Simeon.zip|<tag>|<SHA-256>` for both Macs' zips.
- **The code-signing certificate.** Releases are code-signed as `Simeon Release Signing` (self-signed, in the release Mac's
  keychain). Never make a second one or delete it: students' Macs would ask for
  Calendar, Documents and the rest again.
- **Two copies that must match.** The Swift and Rust prompts (`AskServer.swift` and `desktop/`; `cargo test` fails when one
  changes alone), and `BuildRunner.extraChecksLine` with `jobs::EXTRA_CHECKS_LINE`. Change both.
- **A recovered plan is untrusted.** Recovered plans go through `clean_plan`; the page's `esc` escapes quotes and
  free text in an `onclick` goes through `jsq`. Only the student's own page has `PAGE_KEY`; never give it to the phone or the demo.
- **Privacy.** Counts never carry an ID, a name, a course, a plan or progress, and only the apps (the Mac's and Windows',
  if the student said yes) and the install command send them, never the study page. Any new count
  goes on the privacy page's list (three languages) and help's `counts` article. The phone box holds only ciphertext.
- **Updates.** The Mac app updates itself and the check can't be switched off; a copy without `RELEASE` (the repo's) never offers one.
- **Every feature change** updates its section in `docs/features.md`.

## Releasing

Releases are built and signed by the maintainer; this repository can't publish one. A copy built from it has no `RELEASE` file, so it never offers an update.

## Layout

```
Simeon.html          the built app (don't edit — rebuild; not in git: each computer builds its own, with its own plans);
                     index.html beside it only sends old links (calendars, reminders) on to it
src/build_app.py     the app itself: HTML, CSS and JS in one template; finds subjects/
src/subjects/        the subjects (content), one folder each
src/squirrel.py      Simeon's behaviour and sprite (his run cycle: src/simeon_run.json, from brand/sprites/)
src/make_icon.py     every icon, from src/simeon_frames.json
local/               the Simeon Mac app: Python engine + SwiftUI app; mac-app/MCP/ is simeon-mcp, Simeon inside Claude
desktop/             the app for Windows (Tauri; it runs on a Mac too, as a test copy): desktop/README.md
tests/               node suites (no dependencies) + local/tests (Python)
assets/              the app's icons, made by src/make_icon.py
tools/               release/simeon-release.pub (checks a release), i18n/ (the tr() checks)
docs/                features.md: how each feature works; canvas-export.md: how a course comes out of Canvas
game/                Simeon runs, the browser game (game/make_run.py → game/run.html)
```

## Commands

```bash
python3 src/build_app.py                      # → Simeon.html (all subjects)
python3 src/build_app.py --subjects <id>      # just one; --subjects none for an empty Simeon
node tests/test_subjects.js                   # every subject is valid
node tests/test_ask.js                        # Ask Simeon, the page's half
node tests/test_canvas.js                     # the Desk, the page's half
node tests/test_language.js                   # every page in English and Swedish
node tests/test_backup.js                     # backups to the Mac app, the page's half
node tests/test_theme.js                      # Auto, Light or Dark, and older saves
python3 tests/test_import.py                  # plans back from a recovery code, and no sharing
node tests/test_empty.js                      # the app with no subjects
python3 tests/test_versions.py                # saving, updating and restoring a plan's versions
python3 src/make_app_bundle.py                # → Simeon.app (macOS launcher)
```

This copy started with no subjects, so it leaves out the suites that need one to test
(`test_app.js`, `test_squirrel.js`, `test_persistence.js`, `test_math.js`). Once a subject is
built, `test_subjects.js` checks it.

## Working norms

- **Nothing in the app is specific to one subject.** Anything course-specific goes in that
  subject's folder: wording, hints, reference boxes, plan style. The tests fail if one
  subject's wording appears in another's pages.
- **Verify every number.** Compute every numeric answer (Python, sympy). Official solution
  sheets contain slips: correct them and say so in the question's `note`.
- **PDF maths extracts badly.** When formulas matter, render the pages to images (PyMuPDF
  `page.get_pixmap`) and read those instead of trusting the text.
- **Course material is the school's.** Past papers, solutions and slides are for the owner's
  own revision:
  - keep subjects out of anything public
  - never write solutions for graded work that is still open
- **Don't touch other subjects** when adding one, and don't change a subject's `id`
  (saved progress is keyed on it).
- **Simeon is in English, Swedish and Dutch.** Every line the app or the study page shows is
  written as `tr("English", "Svenska", "Nederlands")` where it's used (`Language.swift` in the Mac app,
  `tr()` in `build_app.py`), with the words in `site/sv.py`'s and `site/nl.py`'s glossaries. Auto follows the
  Mac's or browser's language. `local/mac-app/tests/check_language.py` and
  `tests/test_language.js` fail on a line with no Swedish or Dutch; `python3 tools/i18n/trcalls.py stats`
  lists any `tr()` still without Dutch. What the assistants are told stays
  English; a new plan is written in the student's language (`lang: "sv"` or `"nl"`), and a plan's own
  content is never translated.
- **The brand sheet follows the product.** When a colour, typeface, component or the voice changes, update
  `brand/sheet/page.html` and `brand/README.md`, run `python3 brand/sheet/make_sheet.py`, and republish it.
- **Commit finished changes and push them, main included, without asking.** Releasing is still the owner's call.

