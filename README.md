<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/simeon-dark.png">
    <img src=".github/simeon-light.png" alt="Simeon" width="611">
  </picture>
</h1>

Simeon is a study partner. He turns a Canvas course into a plan you can follow to the exam:
- a day-by-day plan up to the exam date
- past-paper questions with model answers and marking points, so you can mark yourself
- a formula sheet and a timed mock exam
- sometimes worked examples, or one method per question type

Simeon is the squirrel. He runs across the loading screen, sits above your plans, and wanders
along the bottom of the window when you've been still for a while.

**Most students don't need this repository.** Install Simeon from [getsimeon.com](https://getsimeon.com):
it's free, and it updates itself. The downloads are under
[Releases](https://github.com/samueltruscott/getsimeon/releases/latest), and the rest is the source, for anyone
who wants to read it, check it, or build it themselves. The source is updated with each release.

**The code is open source, but not open to contributions.** Simeon is made by one person, so there are no issues or
pull requests here: see [CONTRIBUTING.md](CONTRIBUTING.md). Found a bug? Write to bug@getsimeon.com.

## Why the source is open

Simeon reads your courses and keeps your progress, so you should be able to check what he does
with them. Everything here can be checked:

- **Your progress stays on your computer**, in the browser's `localStorage`
  (`src/build_app.py`, `simeon_v1`).
- **Plans are built with your own Claude or ChatGPT subscription**, on your Mac or PC
  (`local/`, `desktop/`). No course material goes to us.
- **The Canvas export only reads.** Every request goes through one function, three at a time,
  backing off when Canvas asks (`local/mac-app/Resources/canvas/mapper.js`).
- **The phone link is end-to-end encrypted.** The page seals your progress before it leaves; the
  server holds ciphertext it can't read (`docs/features.md`, *On your iPad & phone*).
- **Counts are anonymous.** A new install is counted once, as a bare total. Everything else (builds,
  days opened) is counted only if you said yes. None of it carries an ID, a name, a course, a plan or
  progress (`docs/features.md`, *Anonymous counts*).

## What's in here

```
local/               the Simeon Mac app (SwiftUI) and its engine (Python), which reads a course export
desktop/             the Windows app (Tauri); it runs on a Mac too, as a test copy
src/                 the study page: src/build_app.py builds Simeon.html from it
src/subjects/        plans, one folder each; _template/ is a complete example, and there are no real ones
.claude/skills/      how Claude Code builds a plan: /build-subject and the rest
tests/               node suites (no dependencies) and local/tests (Python)
docs/                features.md: how each feature works
```

Not in here: getsimeon.com and its server (the phone link's box, the counts, payments), the
Chrome extension, and the brand (see [TRADEMARK.md](TRADEMARK.md)).

## Building it

```bash
python3 src/build_app.py --subjects none   # → Simeon.html, an empty Simeon
node tests/test_empty.js                   # it works with no plans, and with the template
cd local/mac-app && ./build.sh release     # the Mac app (Xcode command line tools; uv python install 3.13)
cd desktop && npm install && npx tauri dev   # the Windows app, from source (Rust; see desktop/README.md)
```

A copy you build yourself never offers updates and isn't signed: macOS asks you to allow it
the first time (System Settings → Privacy & Security → **Open Anyway**).

The rest of `tests/` runs the same way. `test_backup.js` and `test_board.js` need a plan of your own built first.

`src/README.md` explains how the page is built; `src/subjects/README.md` covers every field a plan has.

## Your course material

The plans you build hold your school's material: past papers, solutions and slides. They're
for your own revision. **Never commit a plan to a public fork**. `.gitignore` keeps `*.pdf`, `*.docx` and a plan's library out, but a plan's
questions are Python and JSON: check `git status` before you push.

## Licence

Copyright © 2026 Samuel Truscott. Simeon's code is under the [GNU Affero General Public License v3.0](LICENSE). You can read it,
change it and run it. If you share a changed copy, or run one as a service for others, you
share its source under the same licence.

The name **Simeon**, Simeon the squirrel as he's drawn here and the films are not covered by that licence: see
[TRADEMARK.md](TRADEMARK.md). A fork is welcome; give it its own name. What others made, and their licences, is in
[THIRD-PARTY.md](THIRD-PARTY.md).

Security: [SECURITY.md](SECURITY.md).
