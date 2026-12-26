# Simeon for Windows (and the Mac): the desktop app

The Simeon app rebuilt with [Tauri](https://tauri.app), so one codebase runs on Windows and macOS. The plan
is a private note. **This is the app students get on Windows**, since
v2026.10.15.2 (15 October 2026), in every release made with `tools/release/release.sh` (not `--mac-only`). On a
Mac it runs only as a test copy (`try-on-mac.sh`): the Swift app in `local/mac-app/` is the one students get
there, and nothing here changes it.

Everything else is shared, unchanged: the study page (`Simeon.html`, `src/build_app.py`), the engine
(`local/course_context`), the skills (`.claude/skills`), `mapper.js` and the website. This is only the app.

## How it fits together

```
ui/                    the window: plain HTML, CSS and JS, no build step
  app.js               every screen (home, build / update / flashcards, Canvas, Settings, the bar along the bottom)
  bridge.js            the way to the Rust core; opened in a browser, a stand-in with made-up answers
  simeon-sprite.js     Simeon's frames, from src/simeon_frames.json (make_ui_assets.py)
  icons.js             the line drawings both windows use
  minisimeon.html/.css/.js   miniSimeon's window: the tab, the card, the drag, the springs
  minisimeon-logic.js  what it shows and where it goes (EdgeTabLogic.swift), tested by tests/test_minisimeon.js
src-tauri/             the Rust core
  src/assistant.rs     Claude Code / Codex: finding them, signing in, their arguments (Assistant.swift)
  src/jobs.rs          building, updating, flashcards in the background; checkpoints, reports (BuildRunner.swift)
  src/server.rs        the loopback server on 127.0.0.1:8765 the study page talks to (AskServer.swift)
  src/prompts.rs       what Ask Simeon tells the assistant: the Mac app's words, tested to stay so
  src/canvas.rs        a course from Canvas in a window of its own, running mapper.js (CanvasExport.swift)
  src/minisimeon.rs    miniSimeon, on the side of the screen: its window, the screens' work areas (EdgeTab.swift)
  src/backups.rs       progress backups, today.json (Backups.swift, Today.swift)
  src/engine.rs        Simeon's Python: the venv (its packages installed again before a job whenever local/requirements.txt changes: .venv/requirements.installed), rebuilding Simeon.html, deleting a plan
  src/plans.rs         the plans in src/subjects, their reports.md
  src/prefs.rs         the look and voice shared with the page (Prefs)
  src/awake.rs         keeping the computer awake during a job
  src/store.rs         settings.json and the app's own folder; finding the Simeon folder
  src/lang.rs          English, Swedish, Dutch
  src/install.rs       Install and sign in, with no PowerShell or Terminal window (InstallRun.swift)
  src/checks.rs        Check everything, under AI connection (Checks.swift)
  src/setup.rs         setting up Simeon's folder on a computer without the Mac installer
  src/proc.rs          running other programs with a PATH that finds them, no console window flashing up
  src/updates.rs       updating itself (Updates.swift)
  src/counts.rs        anonymous counts, only if the student says yes (Counts.swift)
  src/reminders.rs     study reminders, sent for the page (Reminders.swift)
  src/time_share.rs, season_share.rs, remind_share.rs   your time, this exam season and reminders' settings,
                       kept by the app too (TimeShare, SeasonShare, RemindShare in Today.swift)
  src/desk.rs          the Desk's files, kept in the plan's folder too (Desk.swift)
  src/imports.rs       plans back from a recovery code (Imports.swift)
  src/versions.rs      a plan's versions, the app's half (Versions.swift)
  src/library.rs       a plan's course library, searched for Ask Simeon (CourseIndex.swift)
  scripts/canvas-bridge.js   mapper.js's chrome.* stand-in, through Tauri
  capabilities/        what each window may call: the app's window everything, Canvas only canvas_message,
                       miniSimeon today, its own window and a few of its settings
```

The app's own data is in `%APPDATA%\Simeon` on Windows and `~/Library/Application Support/Simeon` on a Mac
(where the Swift app keeps its backups too: the same layout, so either reads the other's).

## Running it

Needs Rust (`rustup`) and Node.js (for the Tauri command line, `npm install` here once).

```bash
cd desktop && npm install
npx tauri dev                                   # the app, from source
cd src-tauri && cargo test                      # the core's tests (and node tests/test_minisimeon.js)
python3 -m http.server 8792 --directory desktop/ui   # just the screens, in a browser, with made-up data
                                                     # (minisimeon.html: miniSimeon, the viewport as the screen)
python3 desktop/make_ui_assets.py               # after Simeon's sprite changes
```

**On a Mac with the real Simeon too:** `desktop/try-on-mac.sh` builds it and opens it as a test copy that
touches nothing of the real one: its plans in `~/Simeon Test` (a copy of yours, the first time; `--fresh`
starts it again), its settings and backups in `~/Library/Application Support/Simeon Test`, port 8775, its study
page's progress under `simeon_test_v1` (the page is built with `SIMEON_TEST_COPY` and `SIMEON_ASK_PORT`), and
no anonymous counts. Its window says "Simeon (test copy)". Only the Desk's PDFs share the browser's storage.
A Mac build never claims `simeon://` (`tauri.macos.conf.json` empties the scheme): on a Mac those links are the
real Mac app's, and a test build that claimed them could be opened by the study page's Build, without its test
settings, and fail on port 8765.

`npx tauri dev` uses port 8765 like the Mac app: quit the Mac app first, or set `SIMEON_ASK_PORT`.
`SIMEON_DATA_DIR` moves the app's own folder (for trying it without touching real backups), and
`SIMEON_TEST_CANVAS=example.com` opens the Canvas window on any https site and logs what it says (it should
say `ready`, and answer the courses question with "Sign in to Canvas"). The window starts hidden and is shown after 20 seconds there,
as it is whenever Canvas doesn't say who you are.

`.github/workflows/desktop.yml` builds and tests it on Windows and macOS on GitHub, and keeps the Windows
installer as a download for two weeks (Actions → Desktop app). It runs on a push that touches `desktop/` or
the engine, or by hand.

## Kept in step with the Mac app

- **Prompts.** `prompts.rs` is AskServer.swift's words. `cargo test` fails when either side changes alone
  (`same_as_the_mac`): change both.
- **Assistant flags** (`assistant.rs`) are Assistant.swift's.
- **miniSimeon**'s settings and defaults are EdgeTabLogic.swift's: `test_minisimeon.js` reads the Mac's.
- **Words on screen** are written `tr("English", "Svenska", "Nederlands")` where they're used, as everywhere else.

## Where it's got to

Done (Phase 3 of the plan, and the start of 4):
- the home screen: hello, today's widgets from the study page, the streak, the chat line (off until it's turned on in Settings → General), Get the most out of Simeon
  the first-run screen
- Build a plan, Update a plan, Make flashcards: a card at a time, an Overview, then in the background with the
  bar along the bottom (clock-driven, steps, details, Stop), the report, Open my study plan
- Continue building after usage runs out (checkpoints in `.simeon-tmp/builds/<id>`, kept across quitting)
- the loopback server: /health, /ask, /chat (with files, learn mode, graphs), cheat sheets, marking photos and
  typed answers, /backup, /prefs, /profile, /delete
- Settings: Your time, General, How Simeon looks, miniSimeon, AI connection (Install and sign in, Recheck, the command
  to copy), Canvas, Reminders & backups, Privacy, Advanced (`settingsSections` in `ui/app.js`)
- Canvas export in its own window, with mapper.js unchanged (checked on a Mac against a test site; not yet
  against a real Canvas)
- keeping awake while a job runs; Claude Code found wherever it's installed, the Claude app's own copy included
- the walk-through on a fresh install, one screen with two steps as the Mac's (Getting started brings it back)
- restoring plans from a recovery code, through src/import_plan.py, with the progress handed over to the page
  (plans aren't shared any more, since October 2026: an older shared page that asks is told so, /import's 410)

Also done: closing the window while a job runs (or with reminders on) keeps Simeon in the tray (the menu bar
on a Mac) and the job going; Tell a friend (the link to getsimeon.com), simeon:// links, one app at a time on Windows, study reminders, the profile photo, the
missing-files card after a build, miniSimeon on the side of the screen (with it on, closing the window keeps
Simeon in the tray), opening at login, anonymous counts (the Mac app's opt-in and words; they say Windows or Mac,
`p` in api/count.js).

**Updates** (`updates.rs`): as the Mac app's, without asking. It looks when it opens and every 15 minutes,
downloads quietly, and installs on quitting or after 10 minutes in the background with nothing running; Settings
→ General has Check for Updates…. Only what's signed with the owner's key goes in (`~/.tauri/simeon.key`,
public half in `tauri.conf.json`). A Windows release is part of `tools/release/release.sh`: GitHub builds the
installer unsigned from what's pushed (`.github/workflows/desktop.yml`, its `release` job), and the owner's Mac
signs it for the updater and writes `latest.json` (`tools/release/sign_windows.sh`). The key is never on GitHub
and the repository holds no signing secrets, so someone who got into the account couldn't sign an update.
A debug build or the test copy never updates.

Not yet:
- **Lecture by lecture** and **making a course library**: the Mac app's builds only (a library made on a Mac is
  still searched here, `library.rs`).
- **reminders after quitting**: they come while Simeon is running (in the tray counts), not once he's quit.
- **code signing** (Authenticode): a certificate has to be bought. Until then the installer is signed only for
  Simeon's own updater, and Windows may warn about an unknown publisher the first time it's run.

WINDOWS.md has how the build procedure runs on Windows, and what to try on a real one after a change to the
installer.
