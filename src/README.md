# Simeon — source

The app is **Simeon**, a single self-contained file: `../Simeon.html`.
Subjects live inside it. Each carries its own question bank, study plan, formula sheet and
mock exam, keeps its own progress under `S.courses[<id>]`, and can add its own sections.
These files regenerate it.

**Each subject is a folder in `subjects/`**, which `build_app.py` finds by itself.
`subjects/README.md` documents every field, and `subjects/_template/` is a complete working
example. The `/build-subject` skill (`../.claude/skills/build-subject/`) has Claude Code
make a new subject from a Canvas export.

This copy has no subjects yet: each one you build gets a folder here, beside the template.

Nothing in the app is hardcoded to a course. The sidebar is built from `navItems()`,
which is core sections plus the course's `extras`; the dashboard blurb, plan advice,
mock, exam pace and provenance wording all come from the course dict. `tests/test_app.js`
renders every view of every course and fails if one course's wording appears in another's.

Every launch runs: **boot screen** (empty, Simeon runs across it) → **subject picker**
(one card per course) → **the app**. The picker lives in `#gate`, built by `vHome()`;
`gated` is true while it is up, and `openGate()` / `closeGate()` move between them.
The sidebar's home icon and the *Switch subject* link under the course chip both reopen it.

Simeon appears in four places. His still frames (idleA, idleB, runA, runB in `simeon_frames.json`) are 26×16; his
run cycle (`simeon_run.json`, five frames) is 31×19, and the walker and the loading screen draw every frame in that
run's box, the still ones placed in it on the same feet (`sqBoxed` in `squirrel.py`). `blit()` draws one frame at any
scale; `spriteCanvas()` sizes a canvas for it.

| Where | Frames | Motion |
|---|---|---|
| Boot screen (`#bootCan`) | the run cycle (`simeon_run.json`) | runs across, ~1.5 s, then the screen lifts |
| Over the picker title (`#gateSq`) | idleA, idleB to blink | bobs — CSS `sqBob`, stepped so it stays on the pixel grid |
| Sidebar brand (`#brandSq`) | idleA | still |
| In the app (`#sqLayer`) | the still frames and the run cycle | his own behaviour, in `squirrel.py` |

What he *says* is split the same way. `squirrel.py` holds only lines about studying,
which every course gets; anything about the material comes from the course's `lines`
dict — keyed by view name, `topics` (hints for the question type on screen: a question
page, or Practice filtered to that topic), `day1`…`dayN` (the plan day being viewed),
plus a `general` list for any page. Hints matching the screen are picked about two times
in three. Reference-page boxes
come from `refCards`, the answer heading's provenance from `answerSource`. The wide-screen
message panel mixes universal messages with the course's `motivation` list, and shows a
countdown when the course sets `examDate` (and optionally `examName`). `test_squirrel.js`
checks each course says its own things and never the other's.

| File | Purpose |
|---|---|
| `build_app.py` | The whole app — HTML, CSS and JS — plus the subjects it finds in `subjects/`. `--subjects a,b` (or `none`) builds only those; `--out` writes elsewhere |
| `subjects/` | The subjects, one folder each; `_lib/mathfmt.py` turns plain maths into HTML for any of them |
| `squirrel.py` | Simeon — sprite palette, CSS and behaviour, injected into the app |
| `simeon_frames.json` | His four animation frames (26x16), traced from the reference PNG |
| `props.json` | Sprite props. Only the acorn (7x8) is used; the tree (26x30) is kept here but retired |
| `make_icon.py` | Builds the app icons — white tile and grey Dock tile (1024 PNG + .icns each) — the tab icon (all of Simeon at his own pixel size, 32 px, on a clear background), the iOS home-screen icon, `../og.png` for link previews, the Chrome extension's icons in `../extension/icons`, and the Mac app's icon and sprite frames in `../local/mac-app` |
| `favicon.txt` | Base64 tab icon (all of Simeon, 32 px, clear background), injected into the app at build time |
| `touchicon.txt` | Base64 iOS home-screen icon (180 px, opaque — iOS turns transparency black; white, lit from above, Simeon on a soft shadow), injected at build time |
| `touchicon-dark.txt` | The same for a phone in dark mode: near-black, lit from above. Only the phone page has it, chosen when Simeon is added |
| `make_app_bundle.py` | Wraps the built page in `../Simeon.app`, a macOS launcher. `ICON_SOURCE` picks which icon the Dock shows |

The subject picker's **From Canvas** card talks to the Chrome extension in `../extension`
through window messages (`canvasAsk`, `canvasOnMessage` in `build_app.py`). The page never
calls Canvas itself. `<meta name="simeon-app">` is what the extension's bridge looks for.
See `../extension/README.md`.

The suites in `../tests` are:
- `test_subjects.js`: every subject against the rules in `subjects/README.md`. It never names a subject, so it works in any copy.
- `test_empty.js`: Simeon with no subjects, with some, and the template subject.
- `test_app.js`: renders every view and question, and checks mark totals and mock ordering.
- `test_squirrel.js`: Simeon hides while you work, roams safely, and speaks in context.
- `test_persistence.js`: 10 days of use with a browser quit and reboot between each, plus blocked, full, lying and corrupt storage.
- `test_extension.js`: the extension's folder.
- `test_extension_e2e.js`: the extension in headless Chrome against a fake Canvas.

## Rebuild

```bash
python3 make_icon.py        # icons -> ../assets, and refreshes favicon.txt + touchicon.txt + touchicon-dark.txt
python3 build_app.py        # -> ../Simeon.html
python3 make_app_bundle.py  # -> ../Simeon.app

cd ../tests
node test_subjects.js && node test_empty.js && node test_app.js
node test_persistence.js && node test_squirrel.js
```

## Adding a subject

Copy `subjects/_template/` to `subjects/<id>/` and fill it in, following `subjects/README.md`.
Or have Claude Code do the whole thing from a Canvas export with `/build-subject`, either in
Claude Code or through the Simeon Mac app. `node ../tests/test_subjects.js` says when it's right.

To give a subject a section of its own (a Worked Examples page, say), write a `vX()`
view in `build_app.py`, register it in the `V` map inside `render()`, and list it in that
subject's `extras`. Subjects that don't declare it never see the tab.
