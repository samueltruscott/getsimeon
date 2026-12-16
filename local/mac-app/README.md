# Simeon — the macOS app

A native SwiftUI front end over the `course_context` Python engine next door, in Simeon's
style:
- the same colours as the study app, in light and dark
- Futura, which is what Simeon shows on this Mac
- terracotta step numbers and buttons
- Simeon himself over the title

Pick the zip the Simeon Chrome extension saved (or an unzipped folder), choose a model,
watch the progress, and open the finished Obsidian vault. Appearance (Auto / Light / Dark)
is in **Settings**. The **ⓘ** by the title explains what it does, and the **DEV** badge
marks it as in development.

## Two ways to build

The two cards at the top split the app:

- **Claude Code** builds a **Simeon subject**. It runs the `/build-subject` skill, unattended, in
  the Simeon folder, on the student's own Claude account:
  `claude -p … --output-format stream-json --permission-mode acceptEdits`, limited to the tools the skill needs.
  - Step 2 passes on the exam date and any notes. Claude can't ask questions here, so it
    assumes instead and lists its assumptions.
  - The skill prints `SIMEON STEP n/8 — …` lines, and those drive the progress bar.
  - Claude's closing report is shown at the end, with an **Open Simeon** button.
- **Local model** builds a **course notebook** (an Obsidian vault) with Ollama. It's the original
  pipeline, and nothing leaves the Mac.

**Open Simeon in Chrome** sits at the bottom of the window, whichever side is chosen. Chrome is
how Simeon is meant to be used for now — it's where the Canvas export extension lives — so the
button opens `Simeon.html` there, falling back to the default browser only if Chrome is missing.
It's greyed out until the Simeon folder actually holds an `Simeon.html`; that path is in Settings.

Claude Code is found in this order:
1. the path set in Settings
2. a terminal install (`~/.local/bin/claude` and the usual places)
3. the copy the Claude desktop app keeps

Run by itself, the desktop app's copy needs its own sign-in, once. The pill in the top right
shows the status (`claude auth status`), and **Install and sign in** (`InstallGuide.swift`, `InstallRun.swift`) runs the
official installer and then the sign-in inside Simeon, with Terminal only as the fallback.

The app never imports Python. It runs `python -m course_context build --progress json …`
and reads the line-by-line JSON progress, so the engine and the window stay separate.

## Build (no Homebrew or Xcode project needed)

```bash
cd local/mac-app
./build.sh            # debug → build/Simeon.app
./build.sh release    # optimised
```

`build.sh` does five things:
1. runs `swift build`
2. wraps the binary into `build/Simeon.app`
3. writes the Info.plist (bundle id `com.sam.simeon.folderbuilder`)
4. puts the engine's own Python inside it (below)
5. signs it: ad-hoc, or with the certificate `make-signing-cert.sh` makes, so it launches on Apple Silicon

### The engine's Python, inside the app

So the app runs on a Mac with no Python set up, it carries its own:
`Contents/Resources/python`, about 220 MB (sympy, which the build checks algebra with, since 19 Nov 2026).
- `bundle-python.sh` makes it. It starts from a standalone Python, the kind `uv python install 3.13` puts in `~/.local/share/uv/python/` (or set `SIMEON_PYTHON_RUNTIME`).
- It installs `../requirements.txt` into it and trims what the engine never uses. `sympy/testing` stays: sympy imports it. Before keeping it, the script imports every library and has sympy differentiate and solve once.
- It keeps the result in `.python/` and only remakes it when the requirements or the script change.
- With no standalone Python there, the app is built without it, as before. `SIMEON_NO_PYTHON=1 ./build.sh` skips it on purpose.

At launch, the app makes `local/.venv` a venv on that Python (`BundledPython` in
`Models.swift`), so everything that looks there finds it: the engine runner, the
flashcards' plan list, and Claude Code or ChatGPT Codex following the skills.
- **A `.venv` of your own is never touched.** Only a venv the app made carries the `.simeon-bundled` marker, and only that one gets remade: when the app moves, or is updated.
- **Python writes nothing inside the signed app.** Its caches are compiled at build time, and a `sitecustomize.py` stops it writing new ones.

### Alternative: Xcode project via XcodeGen
`project.yml` works with [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`xcodegen generate` → open `CourseContext.xcodeproj`). It isn't required.

## First run

1. The engine runs on the app's own Python (above), or on `local/.venv` if you made one
   (see `../README.md`). The Local model card also needs **Ollama running** with the models pulled.
2. Open `build/Simeon.app`. The pill in the top right shows whether Ollama is ready.
   If it isn't, the pill lists the problems and offers "Open Ollama" and "Copy pull command".
3. Choose the course export, pick a model, click **Build Vault**, then **Open Vault** when
   it's done.

The engine's location defaults to `local/` in this repo. The app finds it from where it
was built, so it follows the repo if the repo moves. The interpreter and folders can be
changed in **Settings → Advanced** (Simeon folder, Python, working dir) and the Local model card's
**Output settings** (Save vaults to), and persist via `@AppStorage`.

## Files

The sources are all in `Sources/` (about sixty files, one per part of the app). A few to start from:

| File | Role |
|------|------|
| `Sources/CourseContextApp.swift` | `@main` app entry (hidden title bar, default size) |
| `Sources/ContentView.swift` | the window: home, build, Settings' panes, progress, log, popovers |
| `Sources/Theme.swift` | Simeon's palette and type, card and button styles |
| `Sources/SimeonSprite.swift` | Simeon, drawn pixel by pixel. **Generated** by `src/make_icon.py` |
| `Sources/Assistant.swift` | Claude Code or ChatGPT Codex: finding it, its sign-in, running it and reading its output |
| `Sources/BuildRunner.swift` | runs `/build-subject` (or hands Codex the skill) and turns its steps into progress |
| `Sources/InstallGuide.swift` / `InstallRun.swift` | Install and sign in |
| `Sources/EngineRunner.swift` | runs the local build, parses its JSON progress |
| `Sources/OllamaStatus.swift` | preflight via `check --json` + `models --json` |
| `Sources/Models.swift` | decoded events, defaults, short-command runner |
| `Sources/SettingsSearch.swift` / `Settings.swift` | Settings' sections (`SettingsTab`), its sidebar and search |
| `Package.swift` / `build.sh` | SwiftPM build and `.app` assembly |
| `project.yml` | optional XcodeGen spec |

## Tests

```bash
./tests/run.sh    # the Claude Code runner against a stand-in claude: no account, no cost
```

It checks:
- the exact command the app sends: skill, export, exam date, notes, model and tool limits
- that it runs unattended, in the Simeon folder, with a PATH that has node and python3
- that the progress bar follows the skill's steps
- that the report comes through
- that a signed-out Claude Code counts as a failure

## Which assistant

**Settings → AI connection**: **Claude Code** or **ChatGPT Codex**. Everyone brings their own
subscription — Claude Code runs on a Claude account, ChatGPT Codex on a ChatGPT one — and the
choice covers both jobs the app does, building a plan and answering a question.

Connecting is in the same place as choosing, under the picker: a status dot, **Install and sign in**
(or **Sign in…** when the CLI is there but signed out) and a recheck button. Install and sign in runs
the official installer inside Simeon, then the CLI's own login, which finishes in the browser, once;
Terminal, with the same command to copy, is only the fallback. The pill on the build screen says the same thing for when you are
already on that screen, and the welcome screen shows a line only when something is
actually wrong, so there is nothing to read when it is all working.

Everything that differs between them is in `Sources/Assistant.swift`, and nothing else in
the app knows there is a choice. Both are local programs that take a prompt and hand back
text; that is the whole of what the rest of the code depends on. Three differences are
worth knowing:

- **Claude Code loads the procedure; ChatGPT Codex is handed it.** `/build-subject` is a Claude
  Code skill. ChatGPT Codex has no such thing, so `BuildRunner.prompt` reads
  `.claude/skills/build-subject/SKILL.md` off disk, strips the front matter, and puts it
  in the prompt. One procedure, in one file, either way.
- **Claude Code can stream JSON; ChatGPT Codex prints plain lines.** Both are made to print
  `SIMEON STEP n/8 — …`, and that is what drives the progress bar. The plain parser is
  deliberately not a parse of anyone's event schema: a printed line is the one thing about
  a CLI that doesn't change shape between releases.
- **Claude Code denies tools by name; ChatGPT Codex has a sandbox.** For an ask, Claude Code is
  told it may not read anything at all. ChatGPT Codex's tightest setting is `--sandbox read-only`,
  and read-only still means read — so an ask runs in an empty temporary folder
  (`AskServer.askDir`) rather than in the Simeon folder, which is what makes that
  difference not matter.

**What has actually been run.** The Claude Code path is the one that has been used in
anger. The ChatGPT Codex path was built and tested against `tests/fake-codex` — the plumbing is
exercised end to end, including a real ask over the loopback port — but **no real `codex`
binary was available on the machine it was written on**, so its flag spelling has never
been confirmed against the CLI itself. If the first ChatGPT Codex run fails on an argument, that
is why: check `codex exec --help` and fix `Assistant.swift`, which is the only place the
flags appear.

For the same reason Simeon does not pass ChatGPT Codex a `--model` or a reasoning effort. A model
name that turns out to be wrong fails a build twenty minutes in, so ChatGPT Codex is left on
whatever its own `~/.codex/config.toml` says and the app tells you so. `buildArguments`
already knows how to send both; `Assistant.models` and `Assistant.offersEffort` are the
two lines to change once there is something true to put in them.

The sign-in check is deliberately forgiving on the same grounds: a CLI that doesn't
recognise the question is reported as "can't tell", never as "signed out", so a good
install is never shown a red light over a question its version doesn't answer.

`tests/run.sh` drives both, through `fake-claude` and `fake-codex`, including a real ask
over the loopback port with each. No subscription needed, and no network.

## Update a plan

The third card on the welcome screen. A plan built early in a course only knows the course
as it was then; this brings it up to date with a newer export (`Sources/Versions.swift`).
1. **Which plan?** It shows the version it's at. **All versions** lists every one, with **Restore** on the ones saved.
2. **Get the latest from Canvas**: the same Canvas sheet as a build, with the plan's own course already picked (from its `source.json`). Or choose an export. Or **Skip**, for an update that's only the student's own files, words or aim.
3. **Anything to know?** Optional.
4. **Update Plan.** The app saves this version (`src/versions.py snapshot`), then runs the `/update-subject` skill on its own runner.

The skill compares the export with the one the plan was built from, and adds only what's
new. It keeps every question id, so the student's marks stay, and records the new version
in the plan's `history.json`. Simeon shows that as **What's new** on the dashboard.

**Restore** puts a saved version back, after saving the current one, then rebuilds
`Simeon.html`.

## Make flashcards

The third card on the welcome screen. Flashcards are optional and belong to a plan, so the
screen asks, in order: **which plan** (listed through `src/subjects`' own loader, so it is
exactly what Simeon shows), **what from** — the plan itself, or the course export —
**which topics**, and **anything else**, in the student's own words. Then it runs the
`/make-flashcards` skill on the same assistant as a plan, with its own runner and
progress bar, and the plan gets a `flashcards.json`.

From the plan, the topics are the plan's own and appear at once. From an export there is
a first pass — **Find the topics** — that reads the export and writes a list, which comes
back as checkboxes. That list is written to `.simeon-tmp/` inside the Simeon folder (git
ignores it) and removed after: an unattended assistant may only write where it works, so
a temp file anywhere else would simply never appear.

`Flashcards.swift` holds the app's half — the plan list, the two prompts, reading the
topics back. `tests/run.sh` covers it, including the first pass end to end through both
`fake-claude` and `fake-codex`.

## Ask Simeon

Highlight anything in Simeon in the browser, press **Ask Simeon**, and the answer comes
back through whichever assistant is set under Connection, in his bubble, beside what was highlighted. It is for the
small questions — why a step works, what a line of working is doing — not for building
anything.

The bubble stays. The highlight is kept on the page, the exchange is kept with it, and a
follow-up goes into the same thread — a margin note, the way a comment works on a shared
document. Click a highlight to read it again or add to it; **Delete** takes it and its
highlight away. Notes live in the course's own bucket in `localStorage`, so they travel
with progress through the same backup, and they are painted and readable with this app
shut — only asking something new needs the port open.

Where a note sits is remembered as the screen it was made on and which copy of the words
it was made over, not as a position in the page, because the page is rebuilt from data on
every render. Finding the words again ignores whitespace on both sides: a selection
reports a space between two table cells where the DOM has no character at all.

The page is a static file with no server, so it cannot reach Claude on its own. While the
**Answer questions from Simeon in the browser** setting is on, `AskServer.swift` listens
on `127.0.0.1:8765` and answers one thing: a question, with the card it came from and
anything already said in that thread as context, run through the chosen assistant with
**nothing allowed to touch the machine** and no session kept. The thread is sent each time rather than held here —
nothing about a question outlives the request.

Answering is **off until switched on**, because a port that runs Claude Code deserves a
decision rather than a default. The same port also takes study reminders (below), which
are on by default, so the app may be listening with answering off: then `/ask` is refused
(403), and `/health` says which of the two is on. Four things guard it while it is open:

- it is bound to the loopback address, so nothing off this Mac can reach it;
- it answers only when asked for by its own address (`Host` is `127.0.0.1:8765` or
  `localhost:8765`): a website whose name has been pointed at 127.0.0.1 still asks for its
  own name, and is turned away;
- it answers only pages whose `Origin` is one of Simeon's own — a local copy (`null`) or a
  local preview on 8731. The page sends an `X-Simeon` header, which forces the browser to
  ask permission first, so another site's script cannot call it without that origin check
  running;
- beyond `/health`, it does nothing without the key that header carries (`PageKey.swift`:
  made by the app, written into the student's own page when it is built), whatever the
  origin, or none. Any website can send the `null` origin, and a browser's plain GET sends
  no origin at all.

That is not a sandbox. Anything already running as you on this Mac can reach a loopback
port; the origin check is a browser rule, not an operating-system one. Switch it off when
it is not wanted.

`tests/run.sh` starts the real server against `fake-claude` and makes the calls the page
makes, including the ones another site would make. It takes a free port through
`SIMEON_ASK_PORT`, so it can run while the app itself holds 8765. The page's half —
what it sends, and how a saved note finds its words again after a render — is
`node tests/test_ask.js` at the top of the repo.

## Study reminders

Set up on Simeon's page: each plan's **Settings** page, **Study reminders**. The student
picks the times (several a day if they like), the days of the week or every few days, a
plan's own times or none for it, what the reminder says, a pause, and whether they come
from this app, from the browser, or both.

The page works out every reminder for the next 60 days (at most 60 of them, as macOS
keeps 64 waiting for an app): each plan's next unfinished step, the questions left in it,
the days to its exam. It posts the finished list to `/reminders` whenever it changes:
when Simeon opens, when a setting changes, when a question is finished (so a plan
studied today stops reminding). `Reminders.swift` replaces what was waiting with it, as
macOS notifications, which macOS delivers with the app shut. Pressing one opens the copy
of Simeon that set them up. `/reminders/test` shows one straight away.

**Send study reminders for Simeon** in the app's Settings is on by default, and says how
many are waiting and when the next is. Switching it off clears them.

The app never asks for notifications at launch: asked before there is anything to be
reminded of, most people say no, and macOS only asks once. Instead, when a first plan
finishes building, the app offers them under the report (**Remind me** or **Not now**,
offered once). Only **Remind me** brings up macOS's question; allowed, the next `/health`
tells the page to turn reminders on (`turnOnReminders`, once), and Simeon opens at that
plan's reminder settings. A student who said Not now can still turn them on in the page,
and macOS asks then. The browser's own notifications are the
page's alone: they need the page's permission, and come only while Simeon is open in a tab.

## Two engines, one of them hidden

The app is Claude Code's now. **Local model** — the original Ollama pipeline, which builds
a course notebook rather than a Simeon subject — is still all there, but the only way in is
the checkbox at the foot of Settings. Turn it on and the builder switches to it, with a line
across the top saying so and a **Use Claude Code** button back out, so it is never something
you end up stuck in.

## Easy and Advanced

The Claude Code side opens in **Easy**: pick the course, press Build Subject. Two steps,
and everything else is Claude Code's own defaults, which are the right answer nearly always.

**Advanced** opens the rest — the exam date, a note to Claude, and `--model` and `--effort`
overrides, each with a line saying what the choice costs. It also shows the exact command
the app is about to run, which is the quickest way to see what any of it actually does.

Both overrides are omitted entirely when left on "Claude Code's default", so the app never
silently pins a model or an effort level; `tests/run.sh` checks that.

## The Canvas export

Step 1 can fetch a course itself, with no Chrome extension involved. **Get one from
Canvas** opens a sheet with a `WKWebView`: you sign in through your university's usual
page — SSO, MFA, whatever it is — and the session is kept on disk, so it is asked for
once, not every time.

Past the sign-in, the work is the extension's. `extension/mapper.js` is injected into
that web view and run unmodified, so there is one copy of the export logic and it cannot
drift. `Resources/canvas-bridge.js` is the whole adapter: mapper.js expects a
`chrome.runtime` to carry messages and a browser that saves a file when an `<a download>`
is clicked, and neither exists here. The bridge fakes the first and catches the second,
handing the zip to the app in 3 MB slices. It runs in an isolated content world, so its
overrides are invisible to Canvas's own scripts.

The zip lands in **Documents → Simeon, under the same name the extension used** (one per
course: getting it again replaces the older export), so everything downstream —
`/build-subject` included — sees exactly what it always saw. The sheet then
fills step 1 in with it.

`build.sh` copies `canvas-bridge.js`, `extension/mapper.js` and `extension/lib/jszip.min.js`
into the bundle. **The Chrome extension still works and is still in the repo** — this is a
second way in, not a replacement. `tests/run.sh` checks the plumbing against a blank page
standing in for Canvas: no account, no network.

## simeon://

The app registers the `simeon` URL scheme (`CFBundleURLTypes`, written by `build.sh`), so
Simeon's own page in the browser can hand off to it: **Open the app** under "Missing a
course?" goes to `simeon://build`, which launches the app and takes it to the builder.
Anything else on the scheme just brings it forward.

macOS learns about it when it next sees the bundle. If a fresh build is not picked up:

```bash
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f "local/mac-app/build/Simeon.app"
```

A page has no way to ask whether the app is installed, so the line beside the button says
what nothing happening means.

## "would like to access files in your Documents folder"

macOS asks this because the Simeon repo — the app, the engine, `Simeon.html` — lives under
`~/Documents`, and it remembers your answer against the app's **code signature**.

`build.sh` signs ad-hoc (`--sign -`) when there is nothing better, and an ad-hoc signature
carries no identity: macOS can only tie the grant to the exact bytes of the binary, so the
next build is a different app as far as it is concerned, and it asks again.

Fix it once:

```bash
cd local/mac-app && ./make-signing-cert.sh && ./build.sh
```

That makes a self-signed code-signing certificate in your login keychain (it asks for your
login password), and `build.sh` uses it from then on. Every build carries the same identity,
so the dialog appears once more and then stops. `SIMEON_SIGN_ID` overrides the name if you
already have an identity you would rather use. To undo it:
`security delete-certificate -c "Simeon Local Signing"`.

Releases are signed with a different one, **Simeon Release Signing**, made once on the release Mac
(`./make-signing-cert.sh "Simeon Release Signing"`, which keeps a copy for `--import` elsewhere) and never
replaced; a release won't build without it. Where it's there, test builds use it too. See **Signing** in
`docs/features.md`.

The certificate is local and self-signed: it is not an Apple Developer ID, it goes nowhere,
and it says nothing about the app to anyone else. It only stops macOS treating each build as
a stranger.

The script calls `/usr/bin/openssl` by name on purpose. A Homebrew or Anaconda OpenSSL 3
earlier on `PATH` writes the certificate bundle with algorithms Apple's Security framework
will not read, and the import fails with *"MAC verification failed during PKCS12 import
(wrong password?)"* — which is about the format, not the password.

## App icon

`Resources/AppIcon.icns` is all of Simeon on the dark Dock tile — the same icon as
Simeon.app, because both are Simeon. `AppIcon-acorn.icns` is the variant with his acorn at
his feet, which used to tell the two apart: it is still written beside it, and `build.sh`
will use it if you copy it over `AppIcon.icns`.

Both are written by `src/make_icon.py`, along with every other Simeon icon. To change one,
change `make_icon.py`, run it, then rebuild.
