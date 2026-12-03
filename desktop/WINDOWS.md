# Windows: what's done, and what to check on a real one

Simeon has been on Windows since v2026.10.15.2 (15 October 2026, in beta; CHANGELOG.md has what each release
brought and fixed there). GitHub's Windows runner (`.github/workflows/desktop.yml`) runs the tests and builds
the installer. This was written before that first release: how the build procedure runs on Windows still
holds, and the list at the end is what to try on a real Windows (or a virtual machine: UTM, VMware Fusion)
after a change to the installer or to how a build is started.

## How the build procedure runs on Windows

The skills (`.claude/skills/*/SKILL.md`) are one text for both. They say `local/.venv/bin/python`, which
on Windows would be `local\.venv\Scripts\python.exe`. Rather than two versions of every skill:

- **`local\.venv\bin` is made a junction to `Scripts`** (`engine.rs`, `ensure_venv`). Git Bash (which Claude
  Code uses on Windows) and PowerShell (which Codex uses) both run `local/.venv/bin/python` from it.
- **`PYTHONUTF8=1`** for every Python the app or a build starts: Windows' Python otherwise reads text files
  as the old Windows code page, and course material is full of å, é and ö.
- **A build is told it's on Windows** (`jobs.rs`, `WINDOWS_LINE`): forward slashes, the work folder rather
  than /tmp, UTF-8.
- **Node.js**: the build's checks run `node tests/test_subjects.js`. On a Mac without Node, `tools/nodeshim`
  stands in (macOS's own JavaScript). Windows has nothing like it, so the installer brings Node
  (`resources/node/node.exe`, put on the PATH last by `proc.rs`; downloaded and checked against nodejs.org's
  checksum in `desktop.yml`).
- **Python**: the same, `resources/python/` (python-build-standalone, pinned with its checksum in `desktop.yml`'s release job), for
  a computer without one; a Python already on the computer is used first.
- **LibreOffice**, for slides as pictures: `visuals.py` now looks in `C:\Program Files\LibreOffice` too.

## Install and sign in

- **Claude Code**: Git for Windows first (winget), then `irm https://claude.ai/install.ps1 | iex`, then
  `claude auth login`. In PowerShell, opened by the app, saying what's happening in the student's language.
- **Codex**: Node.js first (winget), then `npm install -g @openai/codex`, then `codex login`. Check whether
  OpenAI has a proper Windows installer by then: npm is the step most likely to go wrong.
- The Claude app's own copy of Claude Code is found too (`%APPDATA%\Claude\claude-code\<version>\claude.exe`:
  a guess at where it keeps it on Windows, to check).

## To check on a real Windows, in this order

1. The app opens; the loopback server answers `http://127.0.0.1:8765/health`; Windows Defender's firewall
   doesn't ask (it shouldn't, for 127.0.0.1 only).
2. Install and sign in, for both assistants, from a fresh Windows user.
3. A build from a real export with each assistant: the venv and its junction, the procedure's commands in Git
   Bash and in PowerShell, long paths from Canvas (over 260 characters), file names Windows refuses (`:` `?`),
   `\r\n` in the JSON and Markdown it writes. Then `test_subjects.js` and `check-plan` pass.
4. The study page opens at the plan in Edge and in Chrome (`open.html`, the hop that keeps the `#`).
5. Ask Simeon from the page; a cheat sheet; marking a photo.
6. The Canvas window on a real Canvas: signing in (the school's own sign-in page, often on another address),
   the course list, an export with files, the zip in Downloads. Open Canvas once gave a white window
   (October 2026): `canvas_open` was a synchronous command, which deadlocks WebView2; it's async now.
   Check the page loads, and that Open Canvas a second time replaces the window. Once signed in, the Canvas
   window should go out of sight and Simeon come forward with the courses; closing it (×) mid-export only hides
   it, and the course keeps coming; it closes itself once the zip is saved. Compare an export's time with the
   Mac's: canvas.log, beside the app's settings, has each step with the time since the start.
7. Keeping awake during a build; Stop; usage running out, then Continue building; closing the window mid-build
   (Simeon goes to the tray and the build carries on; pressing him brings it back).
8. miniSimeon (Settings → Appearance): the tab is clear around its shape (WebView2 transparency), over every app,
   on every virtual desktop, not in Alt+Tab; clicking it opens the card without the app you're in losing its look
   for long, Escape and › give that app the keyboard back, a click in another app shuts it; it stays clear of the
   taskbar wherever that is; dragging across two screens with different scaling lands it on the right edge; over a
   full-screen video it steps aside; with it on, closing the window leaves Simeon in the tray; Open Simeon when
   you log in starts him at login.
9. The installer: SmartScreen's warning without code signing (expect it), and with.
