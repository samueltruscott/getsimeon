# How Simeon's features work

The detail behind each feature: what it does, where its code is, and what it keeps in step with.
CLAUDE.md lists these and holds the rules; read the section here for the feature you're working on.
When a feature changes, change its section here (and its help article, in all three languages).

**What the export is missing.** A build notes what the course names but the export doesn't
have (files that failed to download, papers "on the course website", readings, the textbook) in the plan's
`missing.json`. Canvas files the student can't open either aren't listed: they aren't the student's to find, and
listing them only misled (an older build's `restricted` items are left out where the list is read: `subjects/__init__.py`,
`Missing.read` in `Versions.swift`, `plans::missing` in `desktop/`). The Mac app shows it when the build is done and Simeon on the dashboard, both
suggesting the student come back and update the plan with those files under **Your own files**
(one or more folders, which a build or an update reads as part of the course). Hidden on the dashboard, the card moves to
Settings → Your plans, with Show on the dashboard.

**Working in the background.** Getting a course from Canvas, building or updating a plan and
making flashcards all run in the background (`BackgroundWork.swift`): a bar pops up along the
bottom of the window on every screen (but the job's own, which has its card: **While you wait**, below), Simeon running in it, with a bar that follows the time the job usually takes (`JobClock.swift`, learned from the last few
runs, never the job's own uneven steps), a line saying the student can carry on, and a warning
saying he keeps the Mac awake (idle sleep is held off) as long as the lid stays open. On battery under a third, it says to plug
in (`BackgroundWork.batteryLow`); if the lid closes and the job stops, it says the Mac went to sleep and offers Continue building
(`BuildRunner.sleptMessage`). The Canvas export
carries on after its sheet closes (`CanvasJob`). An export that came but not whole (a list cut short, files that wouldn't
download: mapper.js's `export_problems` in `course.json`) is still used, and the app says what's missing, read back from the
saved zip's `course.json`: a card where it was started on the Mac (`ExportProblems`, `CanvasJob.missing`), a note on the Canvas
screen and a toast on Windows (`canvas::export_problems`, `exportMissing`), worded the same in three languages. Both apps' canvas
bridges pass on everything mapper.js says (its `step`, numbers and `code`, worded in the app; a done's `problems`). The sheet opens small, Canvas loading out of sight behind a spinner;
Canvas itself is shown only when it sends the student to sign in (`CanvasSheet`, `.signIn`), so someone already signed in goes
straight to the course list. The school's sign-in counts only if it's still there 3 seconds later (`CanvasExporter.bounce`): Canvas
forgets the student when the app quits, so most launches bounce through the school's page and straight back. Once a real sign-in
lands back on Canvas (any page not under `/login`), Canvas goes out of sight again at once (`webView(_:didCommit:)`), so its dashboard
never shows while the courses are asked for. Signing in ends on a few pages in a row, and each one asks for the courses: only the newest page's answer counts, and a question cut off by the next page (WebKit's "Load failed") or a redirect that cancels a page is never shown as a failure (`CanvasExporter.asking`, `navigationFailed`; on Windows `loadCourses` waits 2.5 seconds for another page to ask before saying it failed). On Windows the Canvas
window is made hidden the same way (`canvas::open`): it comes out when a page off Canvas stays (the school's sign-in, `BOUNCE`), and goes again as soon as sign-in comes back to Canvas, when mapper.js says signed out (`sign_in_again`), or after 20 seconds without an answer. The home screen asks **What do you want to do
today?** (`HomeChat.swift`): plain requests are answered at once, the rest by Claude Code or ChatGPT Codex
(as Ask Simeon is, no tools), told every plan's days, topics and pages. Its buttons reach anywhere:
the Mac app's screens, and any page of any plan in the browser (`#/<plan>/<page>[/<day or topic>]`).

**Documents, Downloads and Desktop.** macOS asks before an app may touch Documents, Downloads, Desktop, iCloud Drive or
another disk, and remembers the answer against the app's signature. The Mac app was signed ad-hoc (no Developer ID), so every update
looked like a new app and asked again (for Calendar too); releases are now signed with one fixed certificate (**Signing**, under
Releases and updates), but these folders still aren't opened by Simeon itself. So Simeon never opens a path there by itself: a course got from Canvas is saved in
`~/Library/Application Support/Simeon/Courses` (`CanvasExporter.folder`; Documents → Simeon before, where older exports stay
for the student to pick), the file pickers only *start* in Downloads (a picker never asks), and whatever a build or update is
given from those folders (the export, the notes, a folder of the student's own files) is first copied by Simeon, which the pick
or drop allows, into `Application Support/Simeon/Picked` (`Protected.copyIn`, a clone on APFS; a month on, old copies go), so
Claude Code or Codex reads the copy and never asks. `~/Simeon` itself is safe from the prompt but an update replaces it, so
nothing is kept there. A copy run from a repo inside Documents (the developer's) still asks: the fix there is a fixed signing
identity (`make-signing-cert.sh`).

**While you wait.** While a plan is built or updated, or flashcards or a summary made, the screen is the same two things (`jobPanel` in `ContentView.swift`): one card (`WaitCard` in
`WhileYouWait.swift`) with Simeon running, what was chosen in a line (the course and exam, or the plan), Stop (asked first), the bar and the time left,
the job's own step, and a line about the lid. The steps and the mode switch aren't shown, and neither is the bar along the bottom (`waitCardShown`), so nothing's said twice. Under the card is **Simeon runs** (`PlayWhileYouWait`), the browser game,
from a copy in the app's Resources (`build.sh` copies `game/run.html` in as `run-game.html`, so it plays offline and nothing is
loaded from the web), with no heading of its own: the page says how to play. The page's `?app=1` drops its heading and caption, takes the card's colour (`bg`), the app's theme and
language, draws at 640 × 230 whatever the width, never takes the keys until it's clicked, and pauses on blur (the website's too).
It's on glass, as the rest of Simeon is (**On glass**, below): with `&glass=1` (`Look.glass`) the page draws nothing behind
the game, so the card's own glass shows through it (a cut-out in an obstacle is a hole, the hairlines are translucent,
and the game's night is a rounded tint over the glass, deep enough for its words to read); matte, and on Windows, which
sends no `glass`, it's the card's solid colour as before. The website's page (getsimeon.com/game/run.html) is always on
glass: the study page's backdrop, and the game in a glass card whose tint and glow follow it from day to night.
It posts `{playing}` to the `simeon` message handler: true only while a run is going, not while it's paused (looking away pauses it), so a plan that finishes while the student is elsewhere shows its report at once. When the job finishes the card turns to a big tick, with Open and Build another (or Update another, Make more, Make another) beside it and the report under it: that's all there is on the screen, but for what the export is missing and the reminder offer. With a run on, the game stays and the report waits, so nothing moves under it, and a line over the game says it's ready; once the run ends the game goes (`gameOn`: 2.5 s later, so its last words can be read). Build another unfolds the steps again.
**Activity**, the job's log, is hidden: ⌥-click on the job's card shows it for the session (`logOffered`; Alt-click on the Windows bar), and it's there in Advanced and when a job has failed (`activityShown`). Reports are for students: what's covered, what's missing, what was assumed; no tools, tests or file names unless a problem with one changes what to trust (`Reports.promptLine`, `jobs::REPORT_LINE`, the same words). The Windows app has only its bar along the bottom, no game yet. The Mac app has no Simeon wandering along the window's bottom edge any more: the card's and the game's are enough. An obstacle's age counts from its frame's own time (`born`), so one with two frames, the Deadline, can't ask for a frame before its first (`tests/test_run.js`).

**Today, and hello.** With plans, the home screen is focused and up to 1080 wide (`#gateIn:has(.subjWrap)`): Simeon beside his hello, **one strip** (the plan with the nearest exam still waiting today, by the summary's `layout`, which all three follow, with the one orange button, Continue; `TodayStrip`; an order or hidden plans saved in `S.home` by an older copy are ignored, and a plan is hidden with Your plans, `S.hidden`, which also takes it off the schedule), the chat line (only with Settings → Simeon home screen → Chat with
Simeon on the home screen, `homeChatOn`, off by default; its "sign in" note's Open Settings goes to Connection), the
This exam season's card (`SeasonCard`, `seasonCard` on Windows, from the summary's `season`), then one row: New plan (Build a plan, filled, when there's no strip, so there's
always one thing to press first), My plans and **Do more** (`DoMore` in `TodayViews.swift`: a popover of what isn't today's
study, each with a line: flashcards, a summary, Update, Simeon in Claude, Tell a friend, Getting started, Support Simeon
(Buy Me a Coffee) and Help). There's no footer: Report a bug is in the Help menu and the menu-bar menu, Support Simeon in the
Help menu too. Settings is a cog beside the student's photo, top right. Before there are plans it's the first-run screen:
the welcome, **Getting started** as a list of three (`StartStep`: Meet Simeon, ticked; Connect, ticked once the assistant is
ready, else a button to Settings → AI connection; Build your first plan, the one orange button) and Look around first, which
opens the demo (getsimeon.com/demo). Windows has the same (`app.js`: `doMore`, `firstRun`), its Do more without Simeon in Claude but with Report a bug (it has no menu bar), and Privacy and terms in Settings → General; its foot shows only a server error (`serverNote`). The home screen greets the student by the hour and by name ("Good morning, Sam!",
then how many plans are waiting) and shows the strip for the plans with an exam in the next 60 days, in the student's order (the summary's `layout`):
the day it's on, what's left of it, how many more plans today, the countdown; pressing it opens that day. Today's hours are a ring round the student's picture (`HoursRing` in `TodayViews.swift`, `hoursRing` in `desktop/ui/app.js`). The page works
it out (`todaySummary`, with the dates studied on, for a streak) and sends it with each backup (`/backup`'s
`today`), which the app keeps as `today.json` beside the backups (`Today.swift`, `TodayViews.swift`). **With no tab
open, the app works it out itself** (`PageSummary.swift`): it opens the study page out of sight, in a WKWebView whose storage
is thrown away after, with its own copy of the progress (`Backups`, `simeon_v1`) put in before the page starts, and the page
(`SUMMARY_ONLY`, set by that view only) makes every request fail at once, draws, and hands back `todaySummary()` by
`webkit.messageHandlers.simeonSummary` (`summaryHandOver`; "" if the progress it was given didn't load, so an empty page never
stands in for the student's). It's done when the summary is behind: none yet though there are plans, from a page made more
than 30 s before the `Simeon.html` on disk (the summary's `built`, the page's `PAGE_BUILT`), or from another day
(`PageSummary.behind`). That's looked at on coming back to the app, every minute, and after every job (`summaryCheck`, which
also reads the plans again when the page on disk has changed, so a plan built from a terminal reaches the app's lists too).
A page and day are tried once; with backups off it only fills in a home screen with nothing yet. A summary a tab older than
the page on disk sends with its backup isn't kept (`AskServer.olderThanPage`): the app works it out from that backup
instead, so a tab not yet reloaded can't take a new plan off the home screen. `tests/test_backup.js`, `test_ask_server.swift`. The study
page's plan picker is up to 1080 wide once there are plans (`#gateIn:has(.subjWrap)`), its plans three across as room allows, with the same strip (`todayStrip`: Done for today when none's left) and ring (`youRing`, the summary's `goal`, each plan's colour; none on a day off or with Your hours hidden; the minutes are in the picture's tooltip and on You). Otherwise it matches too (`homeHello` with Simeon beside it, all on one line and centred on it, then the gear for Settings and your picture with the streak on it as a badge; on a phone, 560 wide or less, Simeon, the gear and the picture go along the top with the words under them, on their own width, `youChip`: the flame and the days, orange once you've studied today, none at 0; your initial, or a figure, without a photo; `todayStrip` with Continue), above Pick a plan. The page has no streak widget: the streak is the badge on your picture, and the rest of it
(below, **Your streak**) is on **Your progress and streak**, which your picture or Your hours opens. The Mac and Windows apps
have the same badge is on their round (`StreakBadge` in `TodayViews.swift`, `streakBadge` in `app.js`). The Mac app's
round opens a popover with **Your progress and streak** first, then the name and photo (`ProfileEditor`); Windows' opens Your progress and
streak (its name and photo are in Settings → General). The layout has no `streak`. The name and photo are the student's own, set from
the round button at the top right (`ProfileEditor`): kept on the computer, and given to Simeon's own pages for their
hello as JSON (`GET /profile`), never as an image another site could show. With a phone link they go to the phone too, sealed (**On your iPad & phone**).

**Your streak.** One streak, everywhere (`streakOf` on the page, `Profile.streak` in `Today.swift`, `MiniLogic.streakOf` in
`desktop/ui/minisimeon-logic.js`, which `app.js` and miniSimeon use): days in a row studied, a question marked or a flashcard reviewed, in
any plan. Today not yet studied leaves it going. A day off in your time (`rule.off`) never breaks it. A missed day uses a **freeze**: one is
earned for every 7 days studied, two held at most (`STREAK_FREEZE_EVERY`, `STREAK_FREEZE_MAX`), none used while there's no streak. It's
worked out from the dates alone, from the first day studied forward, so the three count it the same from the summary's `dates` and `rule`
(`streakRule`: your days off, and `grant`). Freezes replaced the old rule (one missed day a week let off, without saying so): the first load
after, `freezeOf` keeps the days that rule let off in the streak as it stood (`streakLetOff`) as **freezes given** (`S.freeze.grant`), so no
streak dropped. The dates come from a **day log** of its own, `S.dayLog` (`{date: {n, c, m}}`: questions, cards, minutes, `dayLog`), worked
out again from every plan's marks and card reviews when they change (a signature of their counts and newest times), each number only ever
growing, so a plan deleted or hidden keeps its days. It travels with the progress (`progressOut`, `progressMerge`: each number the larger,
the grants together; `S.days` is an old field `migrate` drops, hence the name). The summary sends `dates` (`studiedDates`), `rule` and `heat`.
Days off apply to the streak's past too, so changing them (or Remove, back to Simeon's guess) would turn an old day off into a missed day:
`streakRule` keeps the days off it last saw (`S.freeze.off`), and when they change, the days of the streak as it stood that were off then
and not studied become freezes given, so the streak stays what it was, in all three apps.
**Your progress and streak** (called You in the code: `#/you`, `vYou`; `GATEV` on the gate, its own history entry, `openYou`, `youBack`; the Windows app opens `#/you/you`, which the
page takes the same way unless a plan is called `you`) is the home screen's own page, 760 wide against the home screen's 1080 (520 before there are plans), and short on words: the streak, Share, two
tiles (the freezes as two snowflakes with the next one in so many days, pressing them says how they work, `ysWhy`; the next milestone with a bar from the last one), the **heatmap**, this week (`goalVisual(true)`: its key a tooltip, nothing said until your hours are hit), and Your goal (below). The heatmap (`heatHTML`, `heatLevels`):
a square a day, Monday to Sunday down and the weeks across, from the first day studied or as many weeks as fill the card at about 24px a square (`heatFit`: 12 at least, painted again when a resize changes it; 53 at most) to this week, or to
the week of an exam within ten weeks; squares sized to fill the card (`--hm`, in `cqw`), scrolled to the newest. How bright: with your time set,
against it (some, half your hours, your hours, half as much again; a day off studied counts as your hours); without, by questions and cards
in quarters of the student's own days. A frozen day is ice blue, a day off in your time dashed, each exam a dot in its plan's colour; pressing
a day says it (`heatSay`; nothing's said until then), and the key's tooltip says what brighter means with your time set. The summary still sends the last twelve weeks as `heat` (`heatOut`: `"1"`-`"4"`, `"f"` a freeze), for older apps' streak
widget. Your picture by the hello, Your hours, or the apps' round opens Your progress and streak (the Mac app: `openSimeon(hash: "#/you")`; Windows:
`open_study` with `you`). **Milestones** (`milestoneMaybe`, `milestoneShow`): at 3, 7, 14, 30, 50, 100, 150, 200 and 365 days, the first time
the day's study is seen (after the recap's hop, or on the home screen), a screen of its own: Simeon hopping, the number, this week with a star
on the day of the next milestone, his line (kind or cheeky), **Share milestone** and Continue; once for each milestone of each streak
(`S.streakSeen`, by the streak's first day), never in the demo or during the walk-through; Reduce Motion keeps him still. **Share**
(`shareStreak`, `streakCard`) draws a picture in a canvas, 1080 square or 1080×1920 for a story: Simeon, the streak, the last twenty weeks, this
week's hours (`streakWeekMins`) and freezes, getsimeon.com. Nothing from a course (no plan's name, subject or mark), so it stays inside Why
there's no sharing. On a phone, the share sheet with the picture (`navigator.share({files})`); on a computer, a menu (`streakMenu`): Copy
image, Save image, Save for a story, Copy link. No count. Tests: `tests/test_backup.js` (the rule), `test_goal.js` (You and your goal),
`test_demo.js`, `test_ask_server.swift`, `desktop/tests/test_minisimeon.js`.

**Building a plan, one card at a time** (`BuildFlow.swift`, a private note): the build screen has three modes,
**Quick · Step by step · Advanced** (`modeSwitch`; `buildQuick` and `claudeAdvanced` in the app's defaults). **Quick**, the
default, is `BuildStep.steps(quick: true)`: the course, then the Overview at once (a course chosen opens it, `fitFlow`),
where the focus box sits above Build my plan with a line saying what Simeon picked. **Step by step** opens one card at a
time (course, exam, focus, own files and notes; **Advanced** adds your aim, pictures, and the model and effort with Extra
checks and Lecture by lecture), folds each finished one to a line with Change, and ends on an Overview with Build my plan.
Switching modes keeps the place, except that a card new to the mode and before the furthest one reached opens, with the
ones after it waiting (`Flow.fit(from:to:)`): a course chosen in Quick, then Step by step, opens Your exam rather than an
Overview with every card ticked though never seen; Step by step's Overview, then Advanced, opens Your aim (since November 2026 only in Advanced: SIMPLER-TIME-PLAN.md).
**The usage guard.** A friend's whole allowance went on one build (October 2026): Opus, chosen in Advanced, had stayed on
for every later job. Measured from the build transcripts: the same course took 15.8M tokens on Opus and 5–7M on Sonnet; a
readings course on Opus 26.7M; a job's six helpers 5.7M on top of its own 3.5M. So: out of Advanced every job (build, update,
flashcards) runs on the **everyday model** (`buildModel`): Claude's newest Sonnet, from the ids in Claude Code itself
(`Assistant.claudeEveryday`, `claude_everyday` in `desktop/`; the `sonnet` alias with no list, or one that can't be read; looked at again as each job starts, `jobModel` and `Assistant.claudeJobModel`, since Claude Code may have updated while Simeon stayed open: a version not read yet runs on the alias, its newest Sonnet, while its list is read in the background), never Claude Code's own
default, which on a Max plan is Opus; Codex's everyday model (`codexEveryday`, `codex_everyday`), chosen so a new Codex needs no change here: its list in its own ranking (`priority`, 1 what its picker recommends; ones with an `upgrade`, retiring, last), then the best-ranked one it calls its everyday or go-to model and not legacy or previous; else the newest of the family picked last time (`codexEverydayFamily`, the Sol line, from the id: `codexFamily`); else Codex's own default; Ollama's from Settings. Codex's list (`~/.codex/models_cache.json`) is shared by every Codex on the Mac, and the Codex app's newer copy writes models an older CLI can't use, so it's read only when the copy Simeon runs wrote it (`client_version`, `codexCacheIsFor`; `codex debug models` otherwise). When a job stops because the assistant is too old for its model (Codex's `model_not_found`, `Assistant.modelRefused`; Claude Code's "or newer is required", `tooOld`), Simeon mends it himself (`Assistant.canHeal`, `BuildRunner.heal`; `can_heal` and `finish` in `desktop/`'s jobs.rs): `codex update` or `claude update`, then the same job again on the same model. If the version didn't change, Codex's model is remembered and skipped (`refusedModels.codex`) and the job goes again on the next everyday model or Codex's default; Claude Code (which also says when a model "may not exist or you may not have access") on the next Sonnet that copy knows, or the `sonnet` alias. A refused model is per assistant (`refusedModels.<assistant>`, `refuse`) and forgotten whenever the assistant updates (`forgetRefused`, `forget_refused`). The Claude Code inside the Claude app isn't updated (only the app's update changes it): it goes straight to that. Once a job; a second time the error shows, with **Update the Claude app**. And so it rarely comes to that, Simeon keeps the assistant up to date by himself: once a day, when the app opens, `codex update` or `claude update` in the background (`Assistant.dueForUpdate`/`keepCurrent`, `keepAssistantCurrent`; `keep_current` in `desktop/`), never while a job runs, then its version and models are read again. Not the Claude app's copy, not Ollama. Effort is the assistant's default
(`buildEffort`). In Advanced, Opus and Fable (`heavyModel`), Extra or Max effort (`heavyEffort`), Extra checks and Lecture by
lecture carry a red **Heavy on usage** tag (`Theme.bad`, the brand's red), and the Overview of a build or an update shows a red
line naming each one on (`heavyWarningText`). A finished build or update turns Advanced, Extra checks and Lecture by lecture
off (`heavyOff`); the model and effort picked stay saved, used only in Advanced. **Advanced is hidden** until ⌥-click on any segment of the mode switch (`offerAdvanced`, `advancedOffered`, for the session; Alt-click in the Windows app, `S.advancedOffered`), which brings it in and turns it on, as ⌥-click does for Settings' Advanced tab: the model and the heavy options are only for someone who goes looking. Left on when the app was quit, it's off and hidden again at the next launch (`heavyOff`, on appearing, unless this session's ⌥-click brought it). The Windows app has the model rule and the red
warnings; Quick is Mac only for now. When
it's done the card with the tick has Open my study plan (the new plan's
dashboard), Build another and the report (**While you wait**). **If it stops partway** (most often the student's usage running out) nothing is lost: each
build works in `.simeon-tmp/builds/<id>` and the procedure keeps `PROGRESS.md` and its drafts there after
every step; the app keeps what it was asked (`Checkpoint.swift`, across quitting) and says when usage comes
back, and **Continue building** runs it again told to read the checkpoint and carry on. **Ready is the app's call, not
the assistant's** (since December 2026; the review's X1-1, X2-1, X3-2). A clean exit only ends the assistant's part. On a
Mac a build that wrote no plan was already an error, kept to continue; Windows now does the same (`finish` in `jobs.rs`).
Then, before the work folder is cleared, the app runs `python -m course_context verify-plan <id> --work <folder>
--export <export>` (`local/course_context/verify.py`) with the assistant's PATH: it builds the one plan into a page of its
own, runs `tests/test_subjects.js` on it, and runs `check-plan`, and prints `SIMEON CHECK {ok, things, summary,
problems, tests, built}`. It keeps the record beside the plan, in `src/subjects/<id>/build/` (`check.json`, `check.md`,
`tests.txt`, and the work folder's `papers.json`, `checks.json` and `traces_raw.json`; out of git and of versions). Nothing
to fix: **Your plan is ready**, as before. Anything: the plan is kept and can be opened and studied, but the card says
**Built, N things not checked** with the problems, the checkpoint stays, and **Continue** gives the assistant the list
to fix; the check runs again when it ends. An update is checked the same way. The report the assistant is asked for
(`Reports.promptLine`, `jobs::REPORT_LINE`) now ends with check-plan's summary line instead of leaving checks out. **One
plan that won't load can't hide the rest**: `subjects.load` of every plan skips a folder that won't import (a build stopped
while writing it), names it on stderr and in `subjects.SKIPPED`; one asked for by name still fails loudly. **Pausing a build.** A build or an
update has **Pause** where the other jobs have Stop (on its card and the bar, `PauseButton`, `BackgroundWork.Kind.pauses`; on
Windows the bar's Pause link, `pause_job`): no question first, since nothing is lost. It stops the assistant at once
(`BuildRunner.pause`, `jobs::pause`), and what ends it is a pause, not an error: no "Simeon had to stop", no Dock bounce
(`BackgroundWork.end(paused:)`), the checkpoint marked `paused` and the half-built card saying where it got to
(`ContentView.pausedLine`; on Windows the bar's "Your plan is paused"). Continue carries on from the last step it finished; the
step it was in begins again (the continuing prompt, `workLine` and `jobs::work_line`, says it may have been paused, to check any
draft from that step before using it, and, with no `PROGRESS.md` yet, to begin at the first step with what's in the folder). An
update paused before its first step can still be continued (`UpdateCheckpoint.canContinue`). The counts send it as a stop
(`r=stopped`), nothing new. **Update a plan** and **Make flashcards** go the same way (`Flow` in
the same file): their own steps, an Overview, and when done the same card with the tick.
**Dropping files.** Wherever a build or an update takes files there is a **drop zone**: a dashed box with a plus, clicked to
choose or dragged onto from Finder or Explorer, lit while files are over it (`DropZone.swift`: `DropZone`, and `fileDrop` on a
row already chosen; `dropZone` and `dropTo` in `desktop/ui/app.js`, from Tauri's `tauri://drag-*` events, to the zone under the
pointer or the only one showing). The course export (a .zip or its folder; anything else is refused, with a line saying so),
**Your own files** (files and folders, as many as you like, mixed) and, on a Mac, **Your notes** (one file of any kind: `Drops.notes` refuses only a folder.
`course_context notes` reads .docx, Markdown, PDF, HTML, any plain text and Anki decks, `.apkg`, old or zstd-compressed, a
section per deck, flagged by the cards' tags; the exam and unsure flags, and plain text's lecture headings, are read in English,
Swedish and Dutch ("kommer på tentan", "snap ik niet", "Föreläsning 3", "Hoorcollege 2"); anything else, or a file with no text in it (a scan, photos), exits 3 and /build-subject-with-notes reads it itself,
looking at the pages). The builds read folders, so loose files are copied, at the start, into one folder of their own
(`OwnFiles.folders`, `jobs::own_folders`: `Simeon/Your files/<hash>` in the app's data folder, the same folder for the same
files, two of one name kept as "name 2", copies over a month old cleared); folders are passed as they are.

**Reports.** Every job ends with a short report (at most six lines); the window shows its
first lines, and keeps the whole of it with the plan, as `reports.md` in the plan's folder
(`Reports.swift`). It's laid out to read (`ReportText` in `Theme.swift`, from `Reports.lines`): a gap between
paragraphs, a heading or a line's opening label ("Still missing:", "Assumptions:") and its **bold** emphasised as the
study page does (the accent colour in Simeon's font, which never goes bold; a real bold in the others), points in a
list hung on their marker, and the build's own "SIMEON STEP" line left out, on screen and in `reports.md`. The next **Update a plan** of that plan is handed the last one, to look
again at whatever it said was missing or assumed. The build screen lists them under its steps, **Reports on plans you've made**
(`earlierReports`, from `Reports.kept`: every plan's last report, newest first), each with a green tick, its last report a click
away, Open the plan, and its `reports.md` in Finder. A finished build doesn't linger into the next: choosing another course clears
its report, exam, focus and files (`flowRestart(keepCourse:)`), and so does coming back to the build screen once its bar is put
away; another plan picked to update clears that update's report. The ready card has Build another (Update another) beside Open.

**A moved exam and a newer date.** An exam moved in chat keeps the course's date it replaced (`adj.examOf`). If an update then brings a different date, the course wins on the next load (`adjSettle`): it's listed under Changes to this plan with a toast, and Undo keeps the student's own date.

**Stopping, and half-built plans** (review 2026-12-08, group 4). A build remembers which plan folders were in
`src/subjects` when it began (`before` in its checkpoint, `BuildCheckpoint.before`, `jobs::Checkpoint::before`), so the plan it
made is the new folder, not whichever folder changed last (`Reports.built`, `plans::built`; the page writing to another plan
meanwhile, the Desk say, can't be taken for it). Continued, it's told that folder (`BuildRunner.resumePlanLine`,
`jobs::resume_plan_line`) so it doesn't start a second plan beside it. **Start over**, **Throw it away** and starting a new
build or update over a half-done one all ask first (`ContentView.askThrowAway`, `askReplace`; on Windows `ask_choice`, from
`app.js`): a build's half-written plan folder goes to the Bin with its work folder (`BuildCheckpoint.throwAway`,
`jobs::throw_away_build`), and an update's plan goes back to the copy saved when it began (`UpdateCheckpoint.savedVersion`,
`versions.py revert`, which records no new version when nothing was recorded since). One that finished with things to fix is
kept as it is. A job has a **time limit**, three times its usual length and never under two hours (`BuildRunner.limit`,
`jobs::limit`): past it, it's paused like Pause, its checkpoint kept, and says why; past its estimate by ten minutes the bar says
"Taking longer than usual" instead of "Nearly there". **Stop** and Pause end what the job started too (Python, node), then force
it 5 seconds later (`BuildRunner.cancel`, `server::kill`; Windows' `taskkill /T` already did). **Quitting** mid-job asks (Pause
and quit, or Keep working) and pauses it, so the checkpoint is written (`applicationShouldTerminate`, `lib.rs` `quit`); closing
the window keeps the job running behind it on both. The step reached is saved as each step starts, so a crash still continues
from there.

**What a job may run** (review group 5). No `python3`, `python` or `node` with any arguments: Simeon's own Python by its
path (`pythonRules`) and three tests by name (`Assistant.nodeRules`, `assistant::NODE_RULES`). Claude Code gets
`--settings` (`Assistant.claudeSettings`, `assistant::claude_settings`): on a Mac its sandbox is on, so every command runs
fenced into the Simeon folder and the folders it was given, with no network and no way out, and Simeon's own program files
(`Assistant.protectedPaths`, `assistant::PROTECTED`: the engine, its venv, `build_app.py`, `versions.py`, `import_plan.py`, the
plans' loader, `tools/`, `tests/`, `.claude/`) are denied to Write, Edit and every command. Claude Code has no sandbox on
Windows: there only the deny rules. Codex on a Mac runs `workspace-write` with its network off said outright
(`sandbox_workspace_write.network_access=false`); Codex on Windows runs `danger-full-access` (its Windows sandbox refused every
command on new PCs), which is the gap left. **What a job may not read**, on a Mac (`Assistant.readDenied`): the keychains,
`~/.ssh` and other credentials (`.gnupg`, `.aws`, `.config/gh`, `.codex`, `.netrc`), Mail, Messages, cookies, every browser's data
(where the page keeps progress and the recovery code), and Simeon's own Backups, Imports, Marks and `profile.png`. Claude Code is
told twice, `sandbox.filesystem.denyRead` for commands and `Read(//path)` deny rules for its Read tool; Codex gets a permission
profile (`-c default_permissions="simeon"`, `permissions.simeon.filesystem`: `/` readable, those paths `deny`, `:workspace_roots`
and `:tmpdir` writable), checked with Codex 0.172's `codex sandbox`, not yet in a real build. Not on the list: `page-key` and the
study page, which a build itself builds and tests (`build_app.py` embeds the key), and the Courses and Picked folders it reads.
On Windows (`assistant::read_denied`, `windows_read_denied`: the same keys, Windows' saved credentials and the DPAPI keys
under `Microsoft\Credentials` and `Microsoft\Protect`, and each browser's profile folder) Claude Code gets only the `Read(//c/…)`
rules, which hold its file tools and not a command (it has no sandbox on native Windows; Anthropic's docs say commands run
unsandboxed). Codex there stays `danger-full-access`: of its Windows sandboxes, `unelevated` is the one that refused every command
on new PCs and can't deny reads, `elevated` needs an administrator's setup, and `mxc` only runs on the newest Windows 11 builds and
is off by default in the CLI. Unverified on a PC.
Behind all of them, the app fingerprints those files (SHA-256) before and after
every job (`CodeGuard`, `jobs::fingerprint`): changed, the job stops there, nothing of it is checked or rebuilt, and no job
starts until Simeon is installed again (`codeChanged`). The skills write the single-plan page into the work folder (the sandbox
has no `/tmp`) and loop three rounds at most on a failing test or check. **Check everything** asks the assistant's own help
whether it still knows every switch a build gives it (`Assistant.missingFlags`, `assistant::missing_flags`): a daily update
that renamed one would otherwise fail every build.

**Updating a plan.** Canvas keeps changing after a plan is built: new lectures, a past
paper, a moved exam. **`/update-subject <id> <newer export>`**
(`.claude/skills/update-subject/SKILL.md`, or **Update a plan** in the apps):
- compares the newer export with the plan's `source.json`
- reads only what's new or changed, and adds it to the plan
- keeps every `id`, so the student's progress stays

**Update and Change** (since December 2026). Update a plan has two halves, a switch at its top (`updateTabs`, both apps).
**Update** is one press, built around Canvas: a row per plan (`quickUpdateList`/`quickRow` on the Mac, `quickUpdateView` on
Windows; the plan This exam season's Update picked comes first), with **Update** and **Change** beside its name and, under it,
when it last came from Canvas. Pressing Update (`quickUpdate`) takes the plan's saved aim and words as
they are, opens Canvas on the plan's own course (`source.json`'s `canvas`) and gets it at once (`CanvasExporter.auto` on the
Mac, `S.canvas.auto` in `loadCourses` on Windows: no Get this course to press; the Mac's sheet is only a spinner, Getting the
latest from Canvas…, unless Canvas wants a sign-in), and when the export is in (`updateOnArrival`) the update starts by itself,
after the AI terms if they're still to be asked. A plan with no record of its course opens the course list once; the export
records it. **Anything to know? (optional)**, a link under each row, opens the box for words and Your own files; closed, nothing
waits on it, and pressing Update on another plan forgets what was typed for the first. **Change** is the step-by-step cards as
before, reordered: Which plan, What to cover (the aim), Anything to know, The latest from Canvas (optional), Overview
(`UpdateStep`, `steps(f)`); Change on a row opens them at What to cover. `simeon://update?aim=` (a new aim on the page) and
`simeon://library` open Change; a plain `simeon://update?plan=` opens Update with that row first, one press away: a link never
starts an update by itself.

**Nothing is looked up on Canvas before Update is pressed.** For a while (December 2026) the rows said what had changed on
Canvas since each export, asked out of sight (`SIMEON_CHANGES`); it was taken out because Canvas's sign-in lasts only until
the app quits, and SSE's sign-in page waits for a click, so after a restart every line said to sign in. A row now says only
when the plan last came from Canvas (`source.json`'s `made`), or that it isn't linked to a course yet. The Canvas window's
sign-in line no longer says it's only once.

Change's **The latest from Canvas** has a **Skip**: an update with no new export is only the student's own files,
what they say under Anything to know, or a changed aim. The prompt says `No new export` (`Versions.noExportLine`,
`jobs::NO_EXPORT_LINE`), the skill's **No new export** section skips the diff, and the version is recorded with no
`--source`, so `source.json` stays the export the plan last saw. Update my plan waits until there's something to do;
the course library still needs an export.

`src/versions.py` saves each version first (`src/subjects/.versions/`, not in git) and
logs it in the plan's `history.json`, which Simeon shows as **What's new**. A new build is
version 1. Since December 2026 (the review's X2-8, B-1, B-2): `record --kind update` refuses an update that removes or
renames a question id, records nothing and names them (progress is kept against each id; `--allow-removed` for one that
really must go); a saved copy is never overwritten: "already saved" means every file's bytes match (`.files.json`), and a
plan changed since its version's copy (an update stopped halfway and tried again) is kept beside it as `v<N>-<time>`,
so the copy from before the update stays the one Restore gives back; and a restore never removes what was made beside
the plan since (`KEEP`: `flashcards.json`, `summary.json`, `goal.json`, `reports.md`, the library, the Desk, `build/`).

**Continue updating** (since November 2026). An update gets a work folder of its own, as a build does:
`.simeon-tmp/updates/<plan>-<time>` (`UpdateCheckpoint` in `Checkpoint.swift`, UserDefaults `pendingUpdate`;
`jobs::update_checkpoint`, store `pendingUpdate`, on Windows), named in the prompt by `Versions.updateWorkLine` /
`jobs::UPDATE_WORK_LINE`. The skill keeps `PROGRESS.md` there after every step (update-subject's **Keep a checkpoint**).
When an update stops partway (usage, sleep, Stop), the checkpoint keeps what it was asked (plan, export, words, files, the
last report, the goal) and how far it got; **Continue updating** runs it again with `UPDATE_RESUME_LINE`: read the
checkpoint, carry on, and skip step 1, since the version was saved when the update began (the app doesn't snapshot again
either). A finished update, **Start over** or **Throw it away** removes the folder; the last two ask first and put the plan back as it was before the update. A half-done update waits as a card on
Update a plan (Mac) or Home (Windows, `forget_update`), even after quitting; one update is kept at a time, like a build.
A job outlives a Simeon that crashes: the assistant runs on, unwatched, and Continue would start the same update again beside it.
So each job's process is listed while it runs (`LeftOverJobs`, UserDefaults `runningJobs`), and at launch one whose Simeon has gone
(its parent is launchd, and it is still the same program) is stopped with what it started; its checkpoint stays for Continue.
The window hears the job's output once per chunk read, not once per line (`BuildRunner.consume`).
An update that ends without an error but got nowhere (its plan's folder unchanged since it began, apart from the app's own
`goal.json` and `reports.md`, and no `changes/` in its work folder, so no comparison either) isn't shown as done: as a build
with no plan written, its last message becomes the error, "finished without updating the plan. It said:", and the checkpoint
stays for **Continue updating** (`Reports.updateGotAnywhere` on the Mac, `plans::update_got_anywhere` on Windows, from
the run's own start, since its checkpoint keeps no time). Every job links the engine (`simeon-engine.pth`) into
the `local/.venv` of the Simeon folder it runs in, at launch and in `BuildRunner.run`, not only Settings' Working dir: Simeon
pointed at a Simeon folder other than its own otherwise ran a build whose `-m course_context` found nothing. Windows
links it too, in `engine::ensure_venv` (`link_engine`: `Lib\site-packages` there), before every job; it never had,
so its updates and builds stopped at their first `-m course_context` the same way.

**On your iPad & phone.** Settings → **Your devices** offers **On your iPad & phone** (and the Mac app's Settings → **iPad & phone**,
below): the page encrypts its plans
and progress in the browser (AES-GCM, key made on the device), uploads only ciphertext to
`api/box.js` on getsimeon.com (Upstash Redis, beside the counts; a box expires 120 days after its last write, and the first write of each day keeps all of it: the plans, the progress and the name, `renew`, marked done for the day by `box:<id>:renewed`). Nobody can use up the database's allowance for everyone: progress has a size of its own (1.5 MB, the plans 4 MB), writes are paced per box, a box read far more often than three devices syncing (`READS_PER_HOUR`) is slowed down, and new boxes have a ceiling per address and one for the whole day (`NEW_BOXES_ALL_DAY`), and shows a QR code whose link carries the key
after `#`. `getsimeon.com/phone` (`site/phone.html`, `build_app.py --phone`) opens it, works
offline, and syncs progress both ways, question by question (newest mark wins). What's ticked (cases, shocks, exercises)
and the highlights' notes carry when each last changed (`progStamp`: `seenAt`, `noteAt`, and `noteGone` for a deleted note,
worked out on save and before each merge from what changed since), so an untick or a deletion stays and an answered highlight
replaces its older copy by id; before, ticks only came in and notes were matched by their whole text, so with a phone linked an
unticked case was ticked again, a deleted highlight came back, and every answer left a copy (`migrate` keeps one of each, `notesOnce`). Names, colours, icons, the order of
plans and which are hidden go both ways with it, and the plans themselves from the Mac: each progress it sends says which plans are current (`plansV`, a hash), so
a phone left open fetches them when it comes back only if they changed (`phonePlansIn`), staying on its page. A page with no plans in it (an empty build, or one opened before its plans were in) never sends an empty list: it keeps announcing the plans last sent, so the phone keeps them; before, it sent none, and the phone sat on Bringing your plans over… with no error. If what a phone gets still has no plans, it says so (Your Mac hasn't shared any plans yet) instead. Whatever a round brings in is drawn at once (`mergedPaint`): a plan's page, and the home screen too (`repaintGate`), which before was drawn again only for a plan's look, so a phone left open on it kept showing an exam list or hours long since changed until it was opened again; while the student types in a box on the home screen it waits for them to leave it (`gateTyping`, `GATE_STALE`, `gateCatchUp` on focusout). Test: `tests/test_merged_paint.js`. A plan's changes (Settings → Changes to this plan: `adj` and `adjLog`, an exam moved, a start, days skipped, a focus) go with the progress too, the newer set winning whole (`adjAt`, stamped by `adjTouch` on every change; a save from before is dated by its list's newest entry, `adjStamp`), cleaned on arrival (`adjClean`, `adjLogClean`): before, they stayed on the Mac, so an exam date set there showed No date yet on the phone. Test: `tests/test_plan_changes_sync.js`. The name and photo for the phone's hello
have the box's own part, `me`, written only by the computer (`profileOut`, each round the app can say what they are, so a closed app leaves the phone's copy alone; `profileWatch` asks the app every minute, so one that started after the page, or a new name or photo, goes on without waiting for a mark), announced as `meV` in the
progress and taken in by `phoneMeIn`: the name and a 160 px JPEG (`photoSmall`, or no photo if that fails; the original stays), cleaned on arrival (`meClean`), kept in the phone's `S.me`, gone when the phone forgets the link or finds the box gone, and not in a recovery code. Only the Mac
starts or stops a link. It's laid out as a phone's app (`body.phone`, `phonePaint`): a bar along the top (back, or the
plan to switch; the page's title once its big one scrolls under; Options) and tabs along the bottom in a frosted pill
(Today, Plan, Practice, Flashcards or Reference, More), with menus as sheets dragged down to close (`phSheet`). Its home screen's This exam season is laid out as the Mac app's (`TodayViews.swift`): the hours as one figure, then a line a plan, its name and time today, with only how long to go on the right; no date or bar (`body.phone .ssList`). It's only
the plan and its questions for when the laptop's at home: no Ask Simeon, chat or Desk, since nothing on a phone can answer.
An iPad scans the same code and gets the same page, its column at most 720 wide. Opened with no link, it says how to set it up from Simeon on a Mac or Windows PC, with links to getsimeon.com and the demo. The words say "iPad & phone" everywhere a student reads them, and "this device" on the device itself (it can't tell which it is); the names underneath stay `phone` (`simeon_phone_v1`, `/phone`, `body.phone`, help's `#phone`), so nothing saved and no old link breaks.
Edge to edge under the notch (`viewport-fit=cover`, safe areas), no tap flash, hover only for a mouse (`hoverGate`), 16px boxes.
**Its icon** follows the phone's mode as far as a web app can. iOS keeps the icon it finds when Simeon is added to the Home Screen and never asks again, so
`PHONE_HEAD` points the page's `apple-touch-icon` at the white tile (`touch_icon`) or, in dark mode, the near-black one lit from above (`touch_icon_dark`) until then; the white one is lit from above too, with Simeon on a soft shadow, so he sits with iOS's own icons: a later change of mode
leaves the icon as it is, unless Simeon is removed and added again. Android reads one icon from the manifest, but launchers with themed icons can recolour `site/icon-mono-*.png`
(`mono_icon`, `"purpose": "monochrome"`) to match the phone. No platform lets a web app give a pair that switches by itself; the manifest's `user_preferences` proposal may one day.

**Why there's no sharing.** A plan is built from the student's own course (its slides, past papers and solutions are the
school's and their authors'), which is theirs for their own revision, not to hand on: private study, not distribution. So
nothing makes a plan into a file for someone else any more (`build_app.py --share`, Share a plan, Add a friend's plan and the
shared copy's page all went in October 2026, with the `plan_shared` and `plan_added` counts; `api/count.js` still accepts those
two from older copies). In their place, **Tell a friend about Simeon**: Today's glance card (`dashShare`, the page's own share
sheet, `shareSimeon('site')`), the app's home row, **Share → Tell a Friend about Simeon…** in the menu bar (`Links.shareSimeon`),
and the Windows app's Do more: only getsimeon.com (in the student's language), never anything from the course.
- A plan added from a friend before stays, with its progress (`shared.json`, which the page no longer shows; the tests use
  `c.shared` to let such a copy share its original's wording). An old shared file still opens in a browser; its **Add to my
  Simeon** gets a 410 from `/import` ("Simeon doesn't add shared plans any more"), shown as it is. An older page's
  `simeon://share` opens Tell a friend.
- A recovered plan (`import_plan.py restore`) still comes back through `clean_plan`: its HTML keeps only what plans are
  written in (bold, lists, tables, `<div class='eq'>`, http links, a figure carried in the plan as a `data:image`), with no
  scripts, event handlers or styles beyond a plain one, and ids, topic tags, `kind` and `made` keep only plain characters. The
  numbers the page puts inside its own code (`day`, `days`, `open`, `version`, `marks`, `hours`, `minutes`) become numbers or
  are left out, and no key is `__proto__`. Since December 2026 every plan built on this Mac is cleaned the same way as it goes
  into the page (`_PAGE_DATA` in `build_app.py`: its text comes from course files and an assistant), and the plans go into the
  template last, so no placeholder in a plan's text (`__PAGEKEY__`, `__PDFJS__`) is ever filled in. The page checks again
  (`planNums`, the phone's plans too). The page's `esc` escapes quotes too, so no plan's words can end an attribute, and
  free text inside an `onclick` goes through `jsq`. Tests: `tests/test_import.py`, `tests/test_page_cleaning.js`.
- Progress that comes in from outside (the phone link's box, the recovery code's, Simeon in Claude, another tab, a backup) is
  cleaned before it's merged (`progressClean`, run by `progressMerge`): every part gets its type and a size, ids are plain,
  and no time is later than tomorrow. Chats and a cheat sheet from the box or a backup go through `chatClean` and
  `cheatClean`.

**Ask Simeon** comes two ways, both through the Mac app's loopback server
(`AskServer.swift`, the student's own Claude Code or ChatGPT Codex, with no tools):
- Only the student's own page gets in: beyond `/health` and `/import` (which the app asks about first), the
  helper wants the key the app keeps in its data folder (`page-key`, `PageKey.swift`, `server::page_key`), which
  `build_app.py` writes into the page it builds (`_page_key`, `PAGE_KEY`, sent as `X-Simeon`). Any website can
  send the "null" origin a page from disk has, so the origin alone proves nothing; and a request with no origin
  at all (a browser's plain GET, as a website whose name is pointed at 127.0.0.1 makes) needs the key just the
  same, and has to ask for the helper by its own address (`AskServer.ours`, `server::ours`: Host is
  `127.0.0.1:<port>` or `localhost:<port>`, or the request is turned away). A shared copy, the phone and
  the demo get no key; a page built before there was one is built again when the app opens.
- Highlight text on any page to ask about it (`/ask`): a little box comes up under it at once (`askOffer`, not focused, so copying still works), to
  type more of the question into or just press Ask Simeon or Enter. Clicked away while it's answering, the note stays (`ASK.asking`) and pulses
  until opened (`unseen`). The answer is a bubble under the highlight,
  resized by its corner (the size is kept), with **bold** and numbered steps (`richBlocks`, shared with the board's answers).
- The **Ask Simeon** page is a board of little chats about the course (`/chat`). The page
  sends a brief of the whole plan, and answers link back into it with `[[q:ID]]`,
  `[[day:N]]`, `[[topic:TAG]]` or `[[page:ref]]`. Questions that aren't about studying come
  back as `OFF-TOPIC`, and the page says to ask ChatGPT or Claude instead.
  The cards are chats (`bdCard`, and the Desk's `cvCard`): the question a filled bubble on the right (`.bdQ`, like the corner chat's
  `.cbQ`), the answer a bordered one on the left (`.bdA`). The prompt (`chatPrompt`, both apps) lays answers out for a narrow
  bubble: the answer first, paragraphs of one to three sentences, a `- `/`1. ` list for several parts, a formula on its own line,
  bold once or twice, no headings or tables, and the plan's tags together on the last line, which `bdRich` turns into a row of
  buttons under the answer (`.bdLinks`); tags inside a sentence stay inline.
  Its + menu adds images or files through the same attachment path as the corner chat; images can also be pasted,
  and files dropped onto the input. Selected images have a thumbnail and can be removed before sending. Up to four
  files go with the new question; only their names are saved. Board and corner drafts are separate and clear when
  switching plans. Chat deletion takes two clicks on its bin (`BIN`, `bdConfirmDelete`): the first opens the lid, turns it red and runs a ring round
  it for the four seconds there are to click again (clicking away or Escape shuts it); the second shuts the lid and the card shrinks
  away (a row in the corner's list folds up). The button stays 26 px square throughout, so nothing moves. In the + menu, Reference
  the course is a row with a switch (`refSw`); the + turns accent-coloured on hover.
- **Reference the course** (`refChip`, off by default, kept per plan in `CS().ref`): a row with a switch in the + menu (`chatAddMenu`), on the board and in the
  corner chat alike, only with an app whose `/health` says `reference` and a plan with a course library (`c.library`, from
  `_with_library` in `src/subjects/__init__.py`: only that it has one, never the library itself). On, `/chat` gets `reference`
  and the plan's id (found as `Reports.folder` finds it, since an id can differ from its folder: `be702b-2` lives in `be702b_2`); the app searches the library itself (`AskServer.courseLookup`, `CourseIndex.swift`; `library::lookup` on
  Windows), up to eight passages and 12,000 characters, solutions files left out, and puts them in the prompt under
  `courseNote` before the question; it asks for each source as a short note at the end of the sentence it backs, one a sentence at
  most, and the lecturer or a date only when asked. Still one call with no tools, so it costs a lookup, not a conversation. The reply's `sources`
  (file and page) show under the answer, **Looked up in …** (`refSources`), and the wait says he's looking in the course
  (`refWait`). Off, nothing changes. A plan with none shows **Make a course library…**, `simeon://library?plan=<id>`: the app's
  Update with **Only make the course library** ticked.
- An answer can draw a **graph** or a **diagram**: the assistant writes a ```graph or ```diagram
  block of JSON (`AskServer.graphNote`: axes and formulas in x, points or bars; boxes and arrows),
  and the page draws it as SVG (`graphHTML`, `diagramHTML`). Nothing in it is run: formulas go
  through `graphFn`, which only knows arithmetic. Pages say `graphs: true`, so older ones aren't told.

**Simeon in the corner.** Every page of a plan has a chat with Simeon (`chatPaint` in
`build_app.py`): floating (dragged, resized), beside the page, or a tab of its own
(`#/<plan>/chat`); shut, it's a bar along the bottom, **Ask Simeon something…**. Pressing the layout that's showing again (or ×, or Escape) minimises it into that bar, and it opens out of it (`chatMinimise`, `chatGenie`). Beside the page, it's as wide as its left edge is dragged (320 px to 60% of the window, `chatUI().dockW`). The bar is dragged by Simeon to wherever it's left, and pushed to a side it tucks into that corner as just him, round, a click to open (`chatFabDragStart`, `chatUI().fab`). It's the Ask Simeon board's chats as bubbles, grouped by day, kept in step
between tabs. A question can bring files (the + menu's Add images or files, or dropped on it): a photo goes as a JPEG, a PDF as its text read by
PDF.js (or pictures of its first pages, for a scan), a note as text; they go with that one question to `/chat`
(`AskServer.attachments`) and only their names are kept. A chat can be **about** something (`chatAbout`, `/chat`'s `about`): **Ask Simeon about
this question** on a question opens the chat beside it about the whole question (its model answer and
marking points only once revealed); a highlight too long for a note (over 1,200 characters, or over an
existing note) offers the same; and a highlight's note has **Pop out**, which carries its conversation on
as a chat beside the page. What a chat is about shows only as a chip just above its box (`chatAboutChip`, like a file): its name
opens the question, and × takes it off. **Teach me how to do it** on a question is learn mode: the chat opens beside it and asks at once,
Simeon has the model answer only to keep his hints right (`LEARN_RULES`, `/chat`'s `learn`, `AskServer.learnNote`),
teaches what the question needs first and then takes them through it a step at a time without giving it away;
a learn chat holds 12 questions and keeps 10 turns of the lesson. His answers can offer changes to the plan as `[[do:key=value]]` buttons (the exam
moved, date it from today, leave a day out, a topic first, the theme): nothing changes until
one is pressed, every change is kept in `CS().adj` with an Undo under Settings (where **When you start** dates Day 1 directly, and says whether the last day comes before the exam; plans set out by time of day aren't dated), and the plan,
today, the countdown and reminders read them (`examDateOf`, `skipped`, `dayDate`).

**A cheat sheet.** For an exam that allows one, the **Cheat sheet** page (`vCheat`, kept in `CS().cheat`)
makes it from the plan: the student picks, in three groups (*What goes on it*: presets and topics as tick chips; *How it looks*:
pages (1–6), columns, text size and the font, Simeon's own Futura by default, plain or serif; *Anything else*: the focus, in their own words); the page sends the plan's brief, formula sheet, reminders and notes to `/ask` (`kind: "cheatsheet"`,
`AskServer.cheatPrompt`, up to 10 minutes), which answers with JSON the page lays out in columns. Any line can be
edited in place; changes are asked for as a conversation (`cheatTalkHTML`, `CS().cheat.talk`): Simeon's reply says what he
changed (`/ask`'s `reply`, told the talk so far), the page counts the lines and highlights them (`cheatDiff`), each reply has
Undo, and the version before each change is kept (`cheatKeep`, the last 12, `cheatRestore`). It prints (the button, or ⌘P on the page) as A4 alone,
with Simeon and "Made with Simeon" in each page's bottom margin. **Download for Word** saves it as a .docx (`cheatDocx`, a zip the page writes itself) to edit in Word, Pages or Google Docs: same columns, font and headings. Other tabs take it as soon as it's saved (`chatSync`), so none saves over it, and two browsers keep the newer (`backupTake`).
A line is kept as its text, with only its few tags (b, i, sup, sub, br) as tags, and escaped when it's drawn (`cheatRead`, `cheatHTML`); clicking into a line and out again saves nothing. Before December 2026 an edited line was kept escaped and escaped again, so each click in and out turned "don't" into "don&#39;t" and worse: a sheet saved then is mended once when it's opened (`cheatMend`, marked `sheet.plain`).

**Your notes on a question.** Under every question, above the way on, a box of the student's own (`qNoteBox`, kept in
`CS().qn` as `{t, at}`), saved as it's typed; it travels with the marks (`progressOut`, `progressMerge`: newest wins, an emptied one
stays emptied), and Practice tags questions with one. `tests/test_qnotes.js`.

**Where a number comes from.** In a shown model answer, every number worth tapping is a span (`numTag`, after `mathify`):
tapped, the same number lights up in the question (`numRanges`, a CSS highlight) and elsewhere in the working, with a label to go there
or ask Simeon (`numShow`, `numAsk`). Numbers are compared as numbers however written (`numNorm`: thin spaces, thousands commas, a
decimal comma, `0,125` as a decimal, and with both `.` and `,` the last as the decimal point, `numSep`, which the engine's `traces._separators` must match: `test_numbers.js` compares them); single digits and lone years aren't tagged (`numWorth`). `tests/test_numbers.js`.
With **traces** (a plan's `traces.json`, display only): the build's `checks.py` records each figure as it recomputes it
(`course_context.traces.Traces.add`: value, formula, inputs, source), and `python -m course_context traces <id> --work` keeps only
those whose result is a figure the answer shows (to its rounding), matching each input to where the question or answer shows it
(`on`); an update keeps the others while their figures are still there. Tapped, such a number shows its calculation, lights its
inputs, and names its formula. Never edits a plan; `test_subjects.js` fails on a trace that isn't a figure its answer shows.
`local/tests/test_traces.py`. On unless turned off in the Options menu, under Maths: **Number traces** (`S.numTrace`, `numTraceOn`);
off, no number is tagged.

**Marking a photo, or a typed answer.** On a question, **Mark a photo of my answer** sends a photo of the handwritten
answer to `/ask` (`kind: "grade"`) with the model answer and marking points; Simeon ticks the
points it shows, and the student checks them and saves the score. **Type my answer** does the same with an answer typed
on the page (`typedBox`, `gradeTyped`, `/ask`'s `typed`), for courses answered in words; what was typed is saved with the score.

**If your laptop breaks.** Settings → **Your devices** → **If your laptop breaks** makes a recovery code (24
characters, with a QR to photograph). The box's id and key are derived from it (PBKDF2), so the
plans and progress are kept encrypted in the same box as the phone link. On a new Mac, **Restore
from a recovery code** on the home screen merges the progress and hands the plans to the app
(`POST /restore`, `import_plan.py restore`), which asks first. The same code on two Macs keeps them in step
(`recSync`): each Mac tags what it keeps with its own id (`S.recover.dev`) and takes in only what another Mac kept
(`progressMerge`, newest mark wins), so on a Mac on its own its copy coming back changes nothing (a reset question stays
reset). It puts its own back only when the content differs from what's kept (`canon`, keys in order), so two Macs open
together don't take turns sending it. The plans kept are this Mac's plus those another Mac lists (`from`) that this one
hasn't and didn't delete, so neither drops the other's, and this Mac's own kept plans that its page hasn't, unless deleted here
(`REC.mine`, `S.gone`): before, a page that came up without its plans (an empty or partial rebuild, a lost plans folder) put
its shorter list in the box, and the code then brought back progress with no plans; Settings offers **Add them here**
(`recAddMissing`, `POST /restore`). A plan both have is told apart by when it changed: each build stamps every plan with its
folder's newest file time (`changed`, `subjects.changed`, leaving out the course library and the Desk), and the box says whose
copy each plan is (`by`). Another Mac's copy that's newer is kept in the box as it is (this Mac doesn't put its older one over it)
and offered under Settings with both versions' days and dates (`recIsNewer`, `recNewerList`); **Update it here** (`recUpdate`)
sends it to `POST /restore` marked `"update": true`, the app says it's a newer version in its ask, and `import_plan.py restore`
saves the plan here as a version (`versions.py snapshot`), replaces it (the library and Desk stay), and sets its files' times to
the `changed` it came with, so it's no newer here than where it came from. A Mac's own copy coming back is never offered, so a
version gone back to on purpose stays. **Sync now** runs a round at once. The phone link and the recovery code are one card on the computer, **Your devices** (`devicesCard`), one part each, but stay two keys to two boxes: stopping a phone mustn't end the backup, and a lost phone mustn't cost the recovery code. Its one **Sync now** (`devSync`) runs the phone's round, then the recovery's, one after the other so their merges never cross; Settings' search finds each part by its heading. **Restore from another device** (`recFromOther`), on a
Mac already keeping a code, takes another device's code: its progress is merged, its plans offered, this Mac keeps its own device
id (`S.recover.dev`) and syncs with that box from then on. It runs when the page opens, every half hour while studying, when the tab is put
away, and on coming back to a tab left open.

**A day is a day.** The plan goes a day at a time by the computer's clock (`todayDay`, `CS().today`):
finish today's and the dashboard says **Done for today**, with the next day for tomorrow unless the
student presses Keep going. Under it, **Your days** is a timeline from the first day studied to the
exam: what was done each date (from each mark's time, `studyLog`), today, and a day a day from there.
Plans in blocks keep going by `currentDay`.
**How the day runs** (`agendaCard`, `dayAgenda`): every day's page has a timetable with start times. A step with its own
`agenda` (blocks, time-boxed plans) shows that, as written. Any other step gets one worked out on the page, never saved: 5 minutes
to set up, its core readings (by their `minutes`), its questions in sittings of up to about 55 minutes (`setMins` each: your pace,
or exam pace until `paceSamples` has a few, marking included) with a 10-minute break between sittings, extra readings, and 10
minutes going back over what went wrong against the checkpoint; rows rounded to 5 minutes. Not for the mock's day, a repair step
(`redo`), or a day under 30 minutes. A line under the heading says it was worked out, and at which pace. `tests/test_day_agenda.js`.
Miss a day and a **catch-up** card says what to do (today's first, the key questions, and when the plan
outruns the exam, the lightest days to double up on, or ask Simeon). A question opens in Test unless the student chose Learn (`S.mode`, kept in the save). Saves from when Learn was the default moved to Test once (`modeV`, in `migrate`); pressing the switch sets `modeV`, so a choice made since stays. Timing a question is optional
(Start timing, or the space bar; in Test mode the clock can start by itself as a question opens, `S.autoTime`,
with a small Pause and an Undo back to the full time, `qtUndo`); the seconds go in the result as `spent`, and **your pace** (minutes
a mark, per topic, `paceFor`) times the days, the buttons and the dashboard instead of exam pace. A timed answer counts
towards the pace only if it took a quarter of the question's exam time or more, and 20 s (`paceOk`, read when the pace is worked
out, so older quick reveals drop out too): an answer revealed after a glance would drag the pace down.
A repair day's **Redo list** (`redoCard`) is a run of its own, like the mock: its buttons (`goRedo`) open a question with
`redo` (the day) and `run` (the list's ids, as it stood then, so a redo that now scores 70% doesn't drop out mid-run) in its
ctx, and `qRun` makes Back, the counter, the arrows, Save score's next question and the path follow that list, not the
question's own day.

**The day's recap.** Under **Done for today** (`doneTodayCard`), the day summed up (`recapOf`, `recapHTML`): the questions
marked today and their marks (only ones marked, not ticked off; `r.at` today), the minutes (`goalLog`) against your hours if
there's a goal, the streak (`streakOf`), the best topic today (70% or more) and the one worth another look (under 60%), and
tomorrow's day with its minutes. All from the page's own saves, so it works without AI and on the phone. Simeon's line under it
is the page's own (`recapLine`, kind or cheeky, the biggest thing first: the plan finished, a streak milestone, a weak topic, your
hours, a high score) until, with the app open and saying `recap` at `/health`, he writes his own: `/ask` kind `recap` with the day
as text (`recapFacts`: what was finished, each question's topics and marks, the student's notes on them, minutes, streak, tomorrow,
days to the exam), the language and the voice. The prompt is `recapPrompt` in AskServer.swift and `recap_prompt` in prompts.rs
(`cargo test` holds them together). It's asked once a day per plan, and again only if the language changes, and kept in
`CS().recap` ({date, shown, line, lang}). The first time the card is drawn on a date (`recapAfter`) Simeon hops, eyes shut
(`#rcSq.hop`), and acorns and bits in the plan's colour burst from behind him (`recapBurst`), more on a big day (a streak of
3, 7, 14, 30, 50, 100, 150, 200 or 365 days, `RECAP_STREAKS`; your hours hit; the whole plan done). Reduce Motion keeps him still. Then,
on a milestone, the milestone screen (Your streak, below). It counts as `f_ask`:
no new count. `tests/test_recap.js`. Two more things are under it (Understanding, not recall, below): **Tried first**, of today's
marks that say how they were tried (`r.how`; older ones don't count), and a box, **Link it to an earlier day** (`linkBox`).
`recapFacts` tells Simeon both, and the misreads; `recapLine` has a line for many peeks and one for misreads.

**Understanding, not recall** (a private note, all four phases). Simeon's own checks reward working it out, not
recognising a model answer. Nothing locks: every step can be skipped. The page never calls it "deep learning", and never labels
a student; it looks at what they did. Phases 1, 2 and 4 are the page's own saves, no AI, the same on the phone; Test me and
say-what-you-think (phase 3) need the app, and the phone shows what they saved. Every field is inside the subject's progress
under `simeon_v1` and travels with the marks (`progressOut` / `progressMerge`). No new counts. `tests/test_understanding.js`
(the page), `prompts.rs`'s tests (the twin prompts), `test_subjects.js` and `test_plancheck.py` (twins).
- **Try first.** In test mode, above **I have finished — reveal answer**, one optional line, **Your approach, in a line**
  (`tryLineBox`, `ctx.line`, at most 200 characters). After the reveal it's shown above the model answer (**You said:**).
  Revealing with no line and nothing typed, the confirm adds once that even a guess helps (`triedSomething`); it still reveals.
  Study mode keeps the answer shown, with **Try it first** (`ctx.tryFirst`), which puts that question in test mode.
  `finishQ` saves `r.how` (`triedHow`: `typed` or `photo` when Simeon marked it, `line`, or `none`) and `r.line` (only when
  there is one). Old results without `how` load as before and aren't counted.
- **Why a point was missed.** Under each unticked marking point, four buttons (`whyRow`, `WHY_KEYS`): **Slip**, **Didn't know
  it**, **Misread it**, **Wrong method** (`slip`, `know`, `read`, `method`), one tap or none (`whySet`, `ctx.why`). Saved as
  `r.why`, an array the length of the points, `null` where none was given (a ticked point's is dropped); not saved when none
  is given. It's part of the result, so it merges as the result does (the newest mark). **Didn't know it** offers **Teach me how
  to do it** (Learn mode) with the app open; **Wrong method** offers the plan's method for a question on that topic (`methodFor`,
  `worked` sharing a topic) when there is one. Progress has **Your mistakes** (`mistakesOf`, `mistakesCard`): missed points by
  cause and topic, newest first, each opening its question. A topic with a "didn't know it" goes to the top of Below 70%,
  whatever its average (`knowTopics`); slips don't count against a topic. The day before the exam and on the day
  (`dayBeforeNow`), the Summary page puts Your mistakes first, before the summary or the offer to make one.
- **A link to an earlier day.** Under Done for today, an optional line (`linkBox`, `linkType`): how today connects to something
  done before. Kept per plan day in `CS().links` (`{day: {t, at}}`, at most 200 characters), carried and merged newest-first
  (a key that isn't a day number is ignored), and shown on the day's page (**Your link**) and in the course map's tooltip for
  that day. Clearing progress keeps it, as it keeps notes.
- **Every question has a kind.** `kind` is `recall`, `apply`, `explain`, `compare`, `evaluate` or `essay`, set by the build from
  the verb the paper uses (`papers.json`'s `verb`, build-subject step 4). `test_subjects.js` accepts the six and fails a plan that
  gives kinds to some past-paper questions and not others; `check-plan` (`plancheck.py`) fails a build whose past-paper
  questions lack one (an update: only its new ones), and its summary says how many have one. `/update-subject` gives an older
  plan's questions kinds, reading only the questions. The question page shows the kind as a badge (`qKindLabel`), and Practice
  gets a chip per kind (status `k-<kind>`) when the plan has more than one.
- **What this exam rewards** (`rewardsOf`, `rewardsCard`), on the plan's page and Progress: the past papers' marks (never
  `year` Practice or Variant) by kind, as shares that add up to 100 (rounded down, the biggest remainders getting what's left),
  with the number of papers, a line chosen by the biggest share (`rewardsWhy`: "Most of the marks are for…" at half or more,
  "The biggest share…" under), and the student's own self-mark by kind. A kind opens Practice filtered to it. Hidden on a plan
  without kinds. The demo's plan has kinds, and its lived-in week some tried-first lines and a few mistakes.
- **Test me on this** (phase 3; `testMe`, `testMeBtn`), on a Progress topic tile (there a dumbbell in the tile's corner, `DUMBBELL_ICON`, shown while the tile is under the pointer or has focus, and always where nothing hovers: the words once a tile were too many), the Practice page filtered to one topic (where
  a Course map topic opens), a plan day and a reading: Ask Simeon opens a chat that examines rather than teaches. The chat is
  about the topic (`about.test`, `about.tags`, `about.what`): `TEST_RULES` and, for Simeon only, the plan's days on it and up
  to four of its questions with their model answers (a reading: its claim, summary, concepts and limits). `/chat` gets
  `"test": true`, and the app adds `testNote` (AskServer.swift) / `TEST_NOTE` (prompts.rs), the same words, which `cargo test`
  holds together; learn mode wins if both are set. One question at a time, their own words first, jargon only once used on
  an example, the same structure in a new case, the smallest hint after a mistake. A test chat keeps 12 questions
  (`TEST_TURNS`) and the app sends it the last 10 turns, as learn mode. It ends with a last line, `VERDICT: yes|nearly|not | what's
  thin`: `testVerdict` reads it (bold or a dash are fine; anything else on the last line, or another word, is nothing), and
  `testKeep` takes it off the answer, keeps it on the message (`m.verdict`, shown as a card, `verdictCard`) and saves it on
  each of the chat's topics (`exSet`). A reading tested to yes is also marked **Can explain it** on the Readings page.
- **Say what you think first** (phase 3). A chat about a question whose answer isn't shown yet (`qAskAbout`, `about.think`)
  has an optional field over the box, **What I think so far** (`chatThinkHTML`, at most 1,000 characters). Filled, it's kept on
  the turn (`m.think`, shown over the question as **You think:**) and sent as `/chat`'s `think`: the app puts `thinkLine` /
  `THINK_LINE` and their words just before the question, so the answer starts with what's right in it, then what's missing.
  An app that doesn't say `think` in `/health` gets it at the start of the question instead.
- **Can explain it, for every topic** (phase 3). `CS().ex`, `{topic: {v: "yes" | "nearly" | "not", thin, at, src}}`
  (`src` `test` or `typed`), carried and merged newest-first (only the three verdicts, nothing from before a clearing; clearing
  progress clears it). Set only by a Test me verdict, or by a typed answer to an `explain` or `compare` question that Simeon
  marked with every point and the student kept every tick (`finishQ`): the student can't tick it, unlike a reading, because
  the point is evidence. `exState`: a yes is fresh until three weeks (`EX_FADE_DAYS`) pass with no practice on the topic (its
  newest mark, twins included, or the verdict itself), then shows as **Check it again**. Progress's topic tiles show it
  (`exMark`: **Can explain it**, **Check it again**, **Nearly**, **Not yet**, with what's thin on hover); the Course map
  draws a green ring round the topic (dashed once it wants checking) and says it in the tooltip. The demo's strongest topic
  has one.
- **Same idea, new numbers** (phase 4; twins). A twin is a question of its own in the subject's bank with `year="Variant"` and
  `twin` (the original's id), written by the build for apply, explain and compare questions, at most one a question type
  (src/subjects/README.md). The loader (`_with_twins` in `src/subjects/__init__.py`) keeps twins apart as `c.twins`, so
  they're never on a day, in the mock, in a count or in What this exam rewards; `byId` finds them. `twinState`: due
  (`twinsDue`) three days (`TWIN_WAIT_DAYS`) after the original's latest mark of 70% or more while the twin isn't done; then
  it's in the redo list (its own part, **Same idea, new numbers**, in the redo run) and at the top of Practice (`twinsCard`).
  On a twin, once its answer shows, `twinNote`: the original right and this one under 70% says the answer stuck and the method
  didn't, yet, and offers Teach me how to do it; both right says so, and the topic shows **Solid** on Progress (it counts
  toward Can explain it, but doesn't set it). A twin goes back to Practice. `test_subjects.js` checks each twin names a real
  question, an apply/explain/compare one, one twin a question, never in the mock; `check-plan` fails a twin of nothing or of
  the wrong kind and holds twins' answers to checks.py; `import_plan` cleans `twin` as an id.
- **The strategy that fits the question** (phase 4; `stratBox`). Once the answer shows (never in the mock), one small prompt by
  `kind`: `recall`, **Put it on a card** (the flashcards, on the topic's deck topic when one matches; only with a deck);
  `apply`, **Why this method?** (a line, `r.whyM`); `explain` and `compare`, **Now in one sentence** (`r.one`); `evaluate`
  and `essay`, **Mark it against the points first**, pointing at the ticks and at typed or photo marking. Each line is at most
  200 characters, saved only for its kind, and travels with the mark.
- **A mixed set** (phase 4; `mixCard`, `mixStart`, `MIX`). On Practice with no filter, once there are three or more questions on
  finished days (`mixPool`: every question of the day done, days left out not counted): five at most, drawn at random, none
  twice. Each shows **topic hidden** in place of its topics and kind, and with two or more methods in the plan (`worked` with
  topics) it starts with **Which method does this need?** (`mixPickBox`): right is a method sharing a topic with the question.
  A wrong pick says so and is saved with the mark as `r.mixWrong` (the method's name), which Your mistakes lists as Wrong
  method (`mistakesOf`, `i: -1`). The set lasts the visit (`ctx.mix`, `MIX`), and Back goes to Practice.

**The Mac app's icon** follows the Mac's light or dark mode by itself on macOS 26 and later: `Resources/AppIcon.icon` (`write_mac_icon`: Simeon as a layer over a white and a near-black tile, on macOS's own shadow, no translucency or highlight), which `build.sh` compiles with Xcode's `actool` into `Assets.car` and names in `CFBundleIconName`. Before macOS 26, and in the disk image, there's `AppIcon.icns` (`mac_icon`, dark). A release stops without `Assets.car` (`make_distributable`); a build of your own only says so. The extension, the browser launcher and Windows have their own icons.

**How Simeon looks and sounds.** Settings → How Simeon looks on the page, and the Mac app's Settings: the theme, an
**accent** (Simeon orange, blue, green, purple, pink, graphite: `body.acc-*`, `Theme.accents`), the **font** (Simeon's
Futura, plain, easy to read (Verdana), serif: `--ui`, `Theme.font`; never Futura Bold, so in Simeon's own font the strongest weight is 500 (`--bold`) and bold words stand out by colour (`--em`, `Theme.md`), while the other fonts keep their own bold), the **text size** (A− to A++) and, on the page,
**line spacing**; **descriptions**, short or full (`S.ap.words`, the app's `descriptions`: short folds a page's explanations under About / What's in it, or behind ⓘ in the app, `Explain` in Theme.swift; also in the page's Options menu; errors, fixes and consent always in full); **Simeon's voice**, kind or cheeky (`cheeky()`, `Prefs.cheeky`: his hello, the streak's line,
reminders' titles, and a few notes of his own, `MOTI_CHEEKY`). The page and the app keep each other's:
`S.ap` and the app's settings with when they changed, the newer winning (`GET/POST /prefs`, `apSync`, `Prefs`). **Studying**
goes with them (the app's Settings → Studying, the page's Focus and Simeon): the focus and break minutes, Simeon along the bottom
and when he comes out, motivational messages and tips (`pom`, `brk`, `squirrel`, `sqWait`, `moti`, `tips` in `Prefs.keys`, as
strings; `apStudyIn` takes them on the page, `apTouch` stamps a change there). So a change shows on the other side within a couple
of seconds, the page asks every two seconds while it's in sight (`apTick`, `AP_EVERY`), and coming back to it asks at once; it
doesn't redraw Settings under someone typing in a box.

**On glass.** On macOS 26 and later the Mac app is drawn in Liquid Glass (`Glass.swift`). Cards, the home screen's
buttons, the way back, the gear, the work bar and Settings' sidebar are glass (`.panel()`, `.glassOnly()`), over
`Backdrop`: the background with the accent glowing from the top left and gold from the bottom right, in the window
and in every sheet. A filled button is glass tinted with the accent (`.pill()`, `PrimaryButtonStyle`); anything
inside a glass card is a tint on that glass, never glass on glass (the `onGlass` environment value says where you
are). Corners are rounder there (`Theme.radius`), fields and drop zones are wells (`Theme.inset`), and switches and
checkboxes take the accent. **Glass, Grey glass, Solid or Matte** is the student's choice: Settings → How Simeon looks → Finish (the
`look` setting: glass, which a Mac starts on; grey, the same glass over a backdrop of light and shade with no colour in
it and a smoky grey tint on every panel without a tint of its own (`Look.grey`, `Look.tint`), so only the filled buttons
keep the accent; solid, content solid and chrome glass: `Backdrop` is the plain background, a `.panel()` is Simeon's card colour with a faint rim and no glass, and what's in it draws as inside glass (`onGlass`, so quiet buttons are lifts and only the filled ones glass), unless it floats (`.panel(floating: true)`, the work bar), which with `.glassOnly()` (the gear, the way back) and `.pill()` stays glass (`Look.solid`); or matte, everything flat as it was before glass), found in Settings' search as `finish`, and the window redraws when it changes. It shows only where there's glass to choose
(`Look.available`): on macOS 14 and 15 `Look.glass` is false, everything is flat, and there's no Finish.
**The study page and the phone page are on glass too**, in any browser (`body.glass`, the styles under "On glass" in
`build_app.py`): the same backdrop (`--backdrop`, fixed behind the page, the home screen and the boot screen), a card
a tint of that glass with a lit top edge (`--g-card`, `--g-edge`; no blur, since only the glow is behind it and a
page of blurred cards scrolls badly), and frosting (`--g-float`, `--g-blur`) only on what floats over the page: menus,
Options, the Learn/Test switch, Simeon in the corner, the sidebar as a rail, the phone's bar and tabs. The sidebar is
a rounded panel clear of the window's edge, buttons are pills, a choice of a few is a well with a pill in it, hairlines
are translucent (`--line`, `--line2`), and inside a card `--bg` is a well, so nothing there is glass on glass. A field is a well with a rim (a rule with no weight, `:where`, reaches the ones nothing else styles),
a search line is a pill, and Settings' own search is glass on the backdrop; the toast is a frosted pill. Simeon's
speech bubble stays as it is: pixel art, like him. The
course map and the Desk's two boards are one frosted sheet each, their own controls frosted over them; a card on a
board moves and zooms with it, so it's nearly solid (`--g-solid`) rather than frosted, and the map's links, drawn on a
canvas, take the muted text colour (`--mut`; matte keeps `--line2`), since a translucent hairline under the links' own alpha all but vanished. Ask Simeon is frosted
as a floating panel, a panel of its own clear of the window's edge when docked, and a card as a page; the tour's card
and the ask about a selection are frosted with a rim, and on glass the tour's card has no arrow. A
phone's sheets stay solid, only rounder. Grey glass is `body.glass.grey`: the same rules, the glows (`--glow-a`, `--glow-b`)
white and black instead of the accent and gold. Solid is `body.glass.solid`, the look of the Claude app's own: no backdrop (`--backdrop:none`), a card the panel colour (`--g-card:var(--panel)`, `--shadow:none`, no lit edge, a faint `--line` border), a Settings card a group with a hairline between its rows, the map and the Desk solid sheets, Ask Simeon solid when docked or a page; and glass, with its own rim and drop since nothing glows behind it, only on what floats: menus, Options, the corner's buttons, the home screen's gear and picture (round), Learn/Test (the chosen one a lifted pill), Ask Simeon floating and its box (a glass pill), the tour, the toast, the phone's bars (the chosen tab a glass capsule). It's the same choice: `S.ap.look` (glass unless matte; grey adds `grey`, solid adds `solid`), Finish in Settings →
How Simeon looks and in Options (which is where a phone has it), sent with the other prefs (`look` in `Prefs.keys`),
so the page and the Mac app change together; a Mac without glass keeps the page's choice and sends it back, the
Windows app leaves it alone, and a phone has its own. Matte removes `body.glass` and every rule with it. A computer
set to reduce transparency gets the frosting as a plain panel, and a printed page has no glass. miniSimeon keeps the colour the student chose. The screenshot hook (`ShotHook`) redraws the window's layers, which have no glass in them: for a
picture of the glass, capture the window itself (`screencapture -l <window id>`).

**His Christmas hat** (`src/simeon_hat.json`). From 1 to 31 December, by the computer's own calendar, Simeon wears a Santa hat everywhere he's drawn, and on 1 January it's off again by itself, with nothing to release. The hat is drawn once, around his ear, and `squirrel.wear` puts it on each of his frames by finding that ear (the topmost B in the head's columns), so the run cycle's bobbing head keeps it on. The pages (the study page, the phone page, the demo, the homepage in three languages, and Windows' `simeon-sprite.js`) carry the hatted frames beside the usual ones, and `squirrel.hat_js` swaps them in place at load in December, so everything that draws him wears it; the study page and the site's pages redraw their tab icon from it too. The Mac app's `SimeonSprite` has them as `hatGrids` and draws `today` (`hatOn`); `ChristmasHat.swift` puts `AppIcon-hat-light/dark.png` (from `make_icon.py`, the two tiles, by the Mac's appearance; dark before macOS 26) on the Dock icon while the app runs, puts the hat on the menu bar's Simeon, and takes both off when the day changes. Finder, Launchpad and a phone's Home Screen icon keep the usual one. There's no switch.

**Snow at Christmas** (`Snow.swift`, the Mac app only). From 1 December to 6 January (`Season.christmas`, by the Mac's calendar), `Backdrop` draws a warm red glow at the top (`WinterGlow`; not on Grey glass, which has no colour) and snow over it (`Snowfall`): 160 flakes from a fixed seed, most soft dots, about one in eight a six-armed crystal that turns, each falling at its own speed and swaying, as many as the window has room for (one per 7,000 pt²). It's part of the backdrop, so it falls behind the cards, in every window and sheet that has one, on every finish. A `Canvas` in a `TimelineView` at 30 frames a second while Simeon is the app in front; otherwise, and with Reduce Motion, one still frame (not the timeline's `paused`, which drew nothing when the window opened behind another). Settings → How Simeon looks → **Snow** (`snow`, on unless switched off; the row and its search entry only in the season) turns it off. Not on the study page or the phone. The homepage (`site/home.py`, its last script) has the same snow and glow from 1 to 31 December, by the visitor's calendar: the same seed and numbers, behind the cards as in the app: one layer under the whole page and one inside each coloured block (`.hc`, with the glow, and `.endc`, each `isolation: isolate`), all drawing the same flakes at the same places on the screen; no pointer events, one still frame with Reduce Motion.

**Simeon along the bottom** (`src/squirrel.py`): hidden while a focus block, a timed question or the mock runs (`sqBusy`), and
not on the home screen, which has its own; he comes out after `S.sqWait` seconds of stillness (Settings → Focus & Simeon, 2 minutes
by default, `SQ_IDLE`). **S** calls him (`sqSummon`, not while typing in a box), and once called he stays out for `SQ_CALLED`
(20 s) whatever the mouse does, so moving it to look at him doesn't send him back.

**This exam season** (`seasonHTML`, a private note) is on the home screen under the hello and today: every plan still to come (`seasonPlans`: shown, no date or one not yet passed) and the exams written down before they have a plan (`S.season`: `{exams: [{id, name, date}], at}`, travelling with the marks, the newest list winning), the nearest first (`seasonRows`). At first a row is only its name, date, progress and state, and pressing it opens the plan, with Build or Make it fit when they're the next thing to do. An aim the student has changed from the one the plan was built for (`aimWaits`: against `buildGoal`, or with none the aim it had before, `goal.base`, so an aim that was never touched says nothing) says it takes effect at the next update, with Update beside it, whose link carries it (`simeon://update?plan=&aim=`, so the app's update counts it as something to do). **Edit** (`seasonEdit`, `SEASONE`) shows the rest: Each row has its date in an input (`seasonDate`, on blur: a plan's through `adjApply`, so it can be undone), its countdown, a progress bar, its state from `goalRun` (`seasonState`) with Make it fit when short, Open and Update (`simeon://update?plan=<id>`). An exam with no plan has Build (`simeon://build?exam=<date>&name=<its name>`, which fills in the date and puts "Let's build <name>" at the top of the app's Build, `seasonExamNote` on the Mac, `forExam` on Windows, so it's clear which course to pick) and ×. A plan matching a written-down name takes over from it on the next load (`seasonLink`, `seasonMatch`), and writing down a plan you already have just changes its date. **Past exams** (`seasonPast`, `seasonPastHTML`: shown under Edit's Add an exam form, and after Finish or Bring back; folded where the season is read-only) holds plans whose date has passed, by themselves, and undated ones ended with **Finish** (`seasonFinish`, `S.season.done`), which leaves `goalIn` and Today but not the plans grid; hidden plans are listed too, since an old plan is often hidden. **Bring back** (`seasonBring`) takes a new date, required if the old one has passed, and by default a clean start: the marks go into `CS().sittings` as `{at, exam, done, total, got, of, marks: {id: [hit, tot]}}`, the last five, carried and merged by `at`, then `wipeProgress` clears the plan as Clear progress does (days studied, notes and chats stay). The plan's row shows `seasonLastLine` and a question `qPast`. Unticking Start clean keeps the marks. An exam written down that matches a past plan offers Bring back instead of Build. Set a goal (`homeGoalPh`) sits at its foot. The phone and the demo can read it, not change it (`cardsMakeable`). **Build** on a written-down exam (`seasonBuild`) keeps which exam it was for and the plans there were (`S.season.wait`); the app builds under its own name, so the next new plan takes that exam's place in `seasonLink` (the name written down, through `S.look[id].n`, and its date), and a build that never comes stops being waited for after two days (`SEASON_WAIT`). Only a plan built on or after that day can take an exam over, by Build or by name (`seasonNewSince`: the first entry of the plan's history, a dated build, against the day Build was pressed or the day the exam was written down, the exam's `at`): a plan that was already there never does, even one the page that pressed Build didn't know of. Without that, opening another copy of the page with more plans once renamed an old plan after the exam and emptied the list. While it waits, that exam isn't matched by name (an older plan of the same course would take it); other exams still are. No box to type to Simeon in any more: the exams go in with **+ Add an exam** (`seasonOpen`, always at the foot, Edit or not), a name and a date if known, and each gets Build when the student is ready. The rows follow the list's own width (a container query on `.ssList`), so beside the hours or in a narrow window they stack instead of squeezing the name to nothing. Today's strip has its own card above it, headed **Today** (`todayCard` on the page and in the Windows app, `TodayCard` on the Mac), with This exam season (or Set up this exam season) under it. The apps' home screens show the rows (`seasonSummaryOut`, the summary's `season`; `SeasonCard`, `seasonCard`). **The apps set the season up themselves**: their Edit, **Set up this exam season** (`SeasonSetupCard`, `seasonSetup`, also on the screen before the first plan; with nothing else to press first it's the orange button) and Do more's This exam season open a sheet in the app (`SeasonSheet` in `TodayViews.swift`, `seasonSheet` in the Windows app's `app.js`): each exam's date, Build and × on an exam written down, and Add an exam (a name that's a plan already there moves its date instead, `SeasonShare.match`/`seasonMatch`, as `seasonAdd`); Past exams, Finish and Bring back stay on the page (its line opens `#/season`, Add an exam open, `SEASONF`). **The app keeps the season too** (`SeasonShare` in `Today.swift`, `season_share.rs`; GET/POST `/season`, `/health`'s `seasonShare`), the way it keeps your time: `{at (ms), exams, done}`, the page's `S.season`, the newer side winning. The page sends its own after any save that changed `S.season` (`seasonSent` in `save`, `seasonSend`) and takes the app's when it finds the app, on coming back to the tab and every half minute in view (`seasonSync` in `backupTick`; `seasonShareTake`); the page out of sight is given it (`__simeonSeasonShare`, taken in `summaryHandOver`, then `seasonLink`), so the summary follows with no tab open. What the app sends can carry what it did to plans: `dates` (`{id: date}`, put in through `adjApply`, so Settings → Changes to this plan can undo it; a passed date, a deleted plan or the same date is left) and `build` (`{id, at, had}`: Build pressed in the app for an exam written down, which becomes `S.season.wait`, so the plan that comes back takes that exam's place as from the page's Build; one for an exam no longer listed waits for nothing). Each stays in what the app sends only until the page has taken it (the summary's `seasonAt` caught up), so an old date never comes back over one changed on the page since. Until the page has taken a change, the apps' home screens show it on top of the summary (`SeasonShare.rows`, `seasonRowsList`: the summary's plans with the dates moved there, and the exams as kept there). A change is made to the freshest list there is: the app's, or the page's as last backed up if newer (`SeasonShare.base`, `season_base`). `S.season` also still travels with the marks between browsers (`progressMerge`, the newest `at` winning). The summary carries `seasonAt` (`seasonShareAt`, the season's `at` in ms). Build from the app's season carries the exam's name to Build too (`seasonExam`, Windows' `forExam`), as the page's link does. Tests: `test_goal.js` (the page's half), `test_ask_server.swift` (the Mac's `/season` and `SeasonShare.rows`), `season_share.rs`'s own. **Past exams, Finish and Bring back are in the apps' sheet too** (the Mac's, so far): the summary carries `seasonPast` (`seasonPastOut`: id, name, date, finished by hand, questions done of all), the sheet lists them folded with Bring back (a date, Start clean), and a plan row with no date has Finish. Finish adds to `done`; Bring back is `bring: {id, date, clean}` in what the app sends, which the page does as `seasonBring` would (only for a plan in `seasonPast`, with a date unless the old one hasn't passed). Out of sight the page gives the summary its own season time from before taking the app's (`SEASON_SYNC.own`), so the app keeps sending a date, a Build or a Bring back until a page of the student's own has taken it. **Names, Hide and Delete are in the apps' sheet** (both apps): pressing a name (it has a pencil) changes it, kept on Enter or leaving it, Esc not. × takes a written-down exam off at once; on a plan it asks under the row, **Hide** (with Undo) or **Delete the plan**, and on a past exam only Delete. What the app sends carries `names` (`{id: name}`), `hide` (`{id: true or false}`) and `gone` (`[id]`), checked and held like `dates`, and `seasonPlansTake` puts them in on the page: the name as `planRename` does, hidden as `hidePlan` does, and a deleted plan's progress forgotten (`planForget`, shared with `planDelete`), with the page opened again if it was the open one. Delete moves the plan's folder to the Bin and builds the page first (`Imports.delete`, `engine::delete_plan`), so `gone` is only sent once it worked. With the page closed nothing works the summary out again on Windows, so `todayHere` puts the three on it there; the Mac's page out of sight does it. The Mac's sheet is glass cards on `Backdrop`, as the others.
Adding an exam whose name is a plan's (its subject, code or title) moves that plan's exam; one only like a plan's name ("Statistics I" and Statistics II, "Finance" and Corporate Finance) asks first, and Cancel adds it as an exam of its own (`seasonMatch` with `exact`, `seasonAdd`).

**Settings → Your time in the Mac app** (`YourTimeSettings` in `TimeSettings.swift`, the `time` tab, first; the sidebar's old link to the page is gone, and its search finds `time.hours`, `time.days`, `time.away`, `time.cover`, `time.calendar` here). It changes the rest of Your time through `/time` (`TimeShare`), which now carries, besides `hours` and `own`: `weekend` (hours, or none: -1 in the app's defaults, since they can't keep a null), `off` (weekdays, 0 Sunday), `away` (dates from today on; the ones behind stay on the page), `starts` (each plan's "not before", put in through `adjApply`, "" starting it now) and `aims` (pass, good or top). The page sends them all (`timeShareOut`, also in the summary's `time`, and each season row's `start`) and takes each one only when it's there (`timeShareTake`), so the home screen's sliders (`TimeShare.set(hours:own:)`, which keeps the rest as it was) never clear them; `timeTouched` now also runs when the days away or a start change. `TimeShare.now` is the newer of the app's and the summary's, for the screen. **In your calendar** there is `CalendarSetting`: Keep it up to date in Calendar asks macOS here (`CalendarSync.askAccess`), then sets `CalendarSync.on`, which every page follows, and has the page out of sight hand over the list at once; Remove it from Calendar as on the page. **Study reminders** (`RemindersSettings`, under Settings → Reminders & backups) set the reminders' own settings through `/remind` (`RemindShare`; `/health`'s `remindShare`): `{at, remind}`, `remind` the page's `remG` (on, via, times, days, repeat, every, from, pause, together, sound, skipDone, stopAfterExam, say), `at` its `S.setAt.remind`, the newer winning; the page sends after a save that stamped it (`remindSent`), and settings never stamped go once as `at` 1, so they reach an app that has none and lose to any real change. Until the app has heard from a page it shows nothing to change, only Open study page, so a default there never undoes a choice made on the page. The page out of sight takes them (`__simeonRemindShare`) and hands back the reminders it worked out (`summaryHandOver`'s `reminders`, as `remSend` would post, never into `today.json`), which `PageSummary` schedules. Each plan's own times stay on the page. **Put a day back** (`PutBackSetting`) lists `Backups.days`; choosing one keeps the ask (`RestoreAsk`, `/backup/ask`, `/health`'s `restoreAsk`) and opens the study page, which fetches that day's copy (`GET /backup?key=&day=`, `Backups.load(key:day:)`), puts it back as Restore… does (`backupRestore`: merged, anything newer kept) and says done (`POST /backup/asked`, only for that ask). A page looks for an ask when it finds the app and every half minute in view (`backupAskedByApp`). The phone link and recovery code stay as they were (Settings → iPad & phone, with a page open: their keys are the page's). **The Windows app** has the same, apart from the calendar (it has the calendar file only, on the page): Settings → Your time is the `time` tab, first (`timeSettings` in `desktop/ui/app.js`; `timeAll` is `TimeShare.now`), sending the whole of it through the `set_time_all` command (`time_share::set_all`); `time_share::clean` keeps `weekend` (-1 for none), `off`, `away`, `starts` and `aims` as `TimeShare.take` does, and `time_share::set` (the sliders) keeps them. Study reminders (`remindSettings`, under Reminders & backups) go through `remind_share.rs` (`/remind`, `/health`'s `remindShare`), held until a page has reported (`at` > 0); with no page out of sight, a change there reaches the page the next time it opens, and the screen says so. The season sheet has Past exams with Bring back and Finish (`seasonPastHTML`; `season_share::set`'s `bring` and `finished`, `bring` kept only while pending, as `build`). Put a day back (`putBack`) lists `backups::days` and keeps the ask in `backups.rs` (`ask_for`, `/backup/ask`, `/backup/asked` clearing only the matching `at`, `GET /backup?key=&day=` through `load_day`, `/health`'s `restoreAsk`), then opens the study page. Rust tests in `time_share.rs`, `season_share.rs`, `remind_share.rs` and `backups.rs`; `desktop/ui/bridge.js` stands in for all of it. Tests: `test_goal.js` (the rest of your time, Past exams, Bring back), `test_reminders.js` (`/remind`), `test_backup.js` (Put back), `test_ask_server.swift` (all three on the Mac's side). **This exam season** is first in Do more.

**Your goal** (`timeSet`, `goalDash`, `goalRun`): **there's always a time** (a private note, `backup-before-simpler-time` is the tag before it). Until the student sets theirs, `timeOf` returns `timeAssumed()`: `TIME_EACH` (1.5 h) a day for each plan in `goalIn`, plans in blocks too (at least one, at most 14 h), `assumed: true`, worked out each time and never saved, so `S.time` stays as the student left it and `{none, hide}` from an older save just means the assumed time; `timeIsSet` tells the two apart. On it no plan is said to fit or be tight (`goalSays`, `seasonState` return nothing), and a shortfall names the assumed time and asks for the real one first; the grey Set a goal (`homeGoalPh`) no longer shows; Settings' card calls it Simeon's guess, and Remove became **Back to 1.5 h a plan**. A build or update is never sized to it (`goalBudgetOut` sends `time: null` while it's assumed): it builds the whole plan, and the page arranges it. A plan in blocks shares your hours like any other (the guess counts it, Per course has its slider, its row says its time today), but it isn't dated: it's off the dated schedule, as a plan left out is, so that's when a start date, its own calendar and the reminder rule's own days apply.
**Sliders** (`timeSliderHTML` on This exam season, hidden until the student presses **the big figure** beside the plans, `seasonHoursHTML`, `TSSHOW`: their time a day, "4¼ h a day", and under it **Set yours** until the student has set their time (no line saying it's Simeon's guess: the link says so), then Shared by your plans and **Change**; `SeasonCard.bigHours` on the Mac, `bigHours` on Windows, the same, opening `TimeSliders`/`timeSliders` under the rows; `ownRow` on a plan's Today, in `goalDash`, whose title is now Your time): **Time a day** sets `S.time.hours` (`tsTotalSet`; quarter hours now, `timeClean`), never below the plans' own times. **Per course** (`timePlans`, folded, `TSOPEN`) has a slider each: a plan's **own time** (`CS().goal.mins`, 15 minutes to `OWN_MAX` 4 h, `ownClean`, kept by every rewrite of the goal and carried with the marks) is taken off the top of each study day, in proportion on a weekend or day off (`ownOn`), in `goalRun` (before the nearest-first run) and `goalMix` (the own plans' days first, then `goalMixShared` mixes the rest in what they leave, `taken(i)`); time an own plan doesn't need that day goes back to the rest. An Auto plan's slider sits lighter at today's share. **Auto** (`ownAuto`) shares your time again; **0 pauses** (`ownSet` with 0: left out, aim kept). Own times past your time raise it (with a toast); on Simeon's guess the guess grows instead (`timeAssumed`: 1.5 h for each Auto plan plus the own times). **It needs … a day** (`ownNeed`: the smallest own time, by 15 minutes, that fits it without making another plan stop fitting, through `goalRun(false, over, fitOnly)`) with **Give it**; with none up to 4 h, it says so, with Make it fit. **The apps' home screens** (`TimeSliders` in `TodayViews.swift`, `timeSliders` in the Windows app's `app.js`) have the same sliders for the plans in the season: a change is kept by the app (`TimeShare` in `Today.swift`, `time_share.rs`; GET/POST `/time`, `/health`'s `time`) and shown at once, and the page takes it when it's next open or shown (`timeSync`, `timeShareTake`: the newer `at` wins, like `/prefs`; `S.timeShareAt`, bumped by every change here, `timeTouched`, which also sends this page's to the app). The summary carries `time` ({hours, assumed, each, at}) and each season row's `own`, and says no fits or tight on the guess. **Quiet when it's fine**: a plan that fits or is tight says nothing on its row, on the apps' home screens or in Sharing your time (`seasonState`, `seasonSummaryOut`, `goalWord`); on its Today a fit says nothing, and a tight one only in the last week before its exam ("don't skip a day"). A course that doesn't fit has Give it and **Or cover less** (`seasonFit`, Make it fit) beside its need. **Fewer controls** (step 4): Settings' What to cover has no Left out and no Start from any more (a paused plan shows **Paused**, pressed to bring it back; a start shows as "Not before …" with **Start now**, `timeStart`); the season's × and its Left out chips are gone (0 on a course's slider pauses it, and Per course lists paused plans at 0); and the build's Your aim card is only in Advanced, on the Mac and Windows (`BuildStep.steps`, the Windows app's `steps`). One name: Your time (the plan's card, the edge tab's and miniSimeon's Your time today, the help article). **Question types** (step 5; measured on BE712 with Codex: a separate pass over the finished plan cost 8.5% of the build's tokens, so the build now writes them itself, step 6): `labels.json` beside the plan (`{types, qtype, needs}`, `src/subjects/README.md`; loaded by `_with_labels`, carried by a recovery code, checked by `test_subjects.js`, kept current by /update-subject). `labelsOf` cleans it (twins may be labelled), `typeRank` orders the types by how many past papers (`year`, not Practice or Variant) ask them, and `lastWeekCard` on a plan's Today, 3 to 7 days before the exam, lists them with what's left and Practise (Practice's `t-<type>` chip); 2 days before, only the three commonest; `typeFirst` names a topic to go over first from `needs` when nothing on it is done. The day before and the day itself keep the summary's card. It lives in **Settings → Your time** (`#/settings/time`, `openTime`), not inside a plan: every setting about time in one place, the first section of Settings. You (`vYou`) only shows how the week went, with Your time → to it; with no plans yet, when Settings can't open, the form is on You (`youGoal`). It's in two parts. **Your time** (`S.time`, `timeOf`: hours a
day, at weekends or the same, days off) is the student's, set once and shared by every plan; each plan keeps only its **aim**
(`CS().goal`, `aimOf`: `pass`, `good` or `top`, shown as the essentials, the full plan and everything, and a line in their words; the full plan until set, `{none}` to leave the
plan out). Your time has your hours (`timeCard`; **Days you study**, `timeDaysRow`/`timeDaysSet`, sit on the card itself and save at once, a chip per weekday, lit on the days you study (as in the form behind Change; `S.time.off` keeps the ones that aren't lit, since lit-for-off read as the days you study and set a whole week off), setting your time the first time (`goalNew`) starts at Monday to Friday lit and the weekend off, and the weekend's hours unless both weekend days are off, so they're never only behind Change), the **days you can't study** (`S.away`, `awayOf`, `timeAwayAdd`: apart from your hours, so they stay when those are removed, and travel with the marks; no study on them, and like a day off they don't break a streak, `streakOf` and its copies in `Today.swift` and `minisimeon-logic.js`), what each plan covers with its words (`timeAimsCard`, `youAim`, `goalWords`), the one calendar file (`seasonCalHTML`) and study reminders (`remCard`). The season keeps the exams themselves: dates, Build, Update, Finish, and × on an exam written down.
The grey **Set a goal** (`homeGoalPh`) that once sat at the foot of This exam season no longer shows, since there is always a time.
`goalNew` opens the form in Settings → Your time (`goalForm`, a draft in `GOALD` until Save). Its At weekends line only shows while a weekend day is still on: with Sat and Sun both off there are no weekend hours, and saving clears them. A plan's Today shows its card only
with your time set and the plan in it (`goalDash`: the ring, the week, `goalBody` with Make it fit, and **Your time →**). With your time set and the plan in it (`onSchedule`), the schedule dates the plan, and a start (`adj.start`, What to cover's Start from, `timeStart`) means **not before** (`notBefore`, in `goalRun` and `goalMix`: nothing for it until then, though what it'll need counts against the exams after it); `startCard` and the plan's own calendar go, coming back if the plan leaves the schedule. **Reminders** follow it (`remShare`): the schedule chooses the days, the reminder rule only the times, none on a date away; only the next `REM_NAMED_DAYS` name the work, because the schedule is worked out only while the page is open. There's one switch, the page's Remind me to study: the apps' own are gone, and one that was off tells the page once (`turnOffReminders`). Only a page that gave the app its reminders takes them away (`appHas`, in `remSend`): the same Simeon opened in a second browser, with reminders never switched on there, sends nothing rather than an empty list. Marks merged in from the phone or Simeon in Claude work the list out again (`progressMerge`). The app keeps `REM_MAX` (60) waiting, so one for each plan lasts only while every time in the next `REM_SURE_DAYS` (14) still gets one: a time whose plans don't all fit shares a reminder, and the last one lined up says so when there would have been more ("Open Simeon and they carry on"). A shared reminder (`remTogether`) gives two plans their whole lines; more get short ones (no day's title), the nearest exam first, four at most and "and N more plans". Sent from **Both**, the browser stays quiet when the app has the reminder (`remAppHasIt`: the Mac app always, the app for Windows if it answers then), so none comes twice. The page knows the app for Windows by `/health`'s `app: "desktop"` (`REM.desktop`): it says reminders come while the app is open, and offers no sound to choose. Pressing a Mac reminder for one plan opens that plan's Today (`Reminders.pageURL`); when macOS won't show them the app answers `why: "notifications"` and the page says so in its own language. **Simeon in Claude's `today`** reads two weeks of the schedule from the page's summary (`schedule`: `{on, days}`), saying when it was worked out if that wasn't today, and when it no longer covers today. The apps' Settings have **Your time** at the top of their sidebars, opening `#/settings/time`.
**A course still being taught** (`ongoing` in the plan, `src/subjects/README.md`; `ongoingOf`, `ongoingBy`) is set by a build or an update that sees teaching still to come, since the plan then holds only part of the course and spreading it out to the exam would leave each new lecture until just before it. `goalMix` paces such a plan to its next teaching date, or with no dates a Monday, at least three days on (never past the exam), so it's done before more comes and the days after stay free; nearly caught up it finishes rather than taking half an hour every few days, and it counts half when a day has to be shared, since an exam is the real deadline. Whether everything fits before an exam is checked as before. The state says **Still being taught** or **Caught up** (`seasonState`), and `goalSays`, Your days and the recap say what to do next. Past the last date listed, or with `ongoing` taken out by the update that brings in the last of the teaching, it's a plan like any other. For a plan left out, nothing changes: a day a day never spread out anyway.
Plans' own times add up to 14 hours a day at most (`ownSet`): past that, the plan being set is cut back, and a toast says so. Own times an app sends (`timeShareTake`) are held to the same 14 hours, the last plan it changed cut back first. Before, the page's time a day went over 14 hours, which isn't a time, and the student's whole Your time (hours, weekend, days off) was wiped.

`goalRun` runs the days forward from today for every plan in it (`goalIn`: not hidden or left out, the exam after today, or
none): each day's minutes (`goalDayMins`, today's less what's already studied) go to the plan whose exam comes first that still
needs time, at your pace (`goalNeed`, by `dayLeftMins`, the one estimate of a day that Today, your goal, Make it fit and the calendar all read: its open questions at `myMins`, else exam pace, plus a third for marking (`withMarking`, as a build sizes a day), its core readings not read yet, and whatever else its `hours` allow for; time already studied, `goalLog`, counts marking the same way). That order is the
best there is for one person and several deadlines, so a plan that falls short in it can't fit any other way, and it stays the check of whether a plan fits. **The days themselves mix** (`goalMix`, whose `days` and `split` `goalRun` returns): each day gives every plan the floor it must have for everything to still fit (each exam checked against the study time left before it), then each plan its pace, the minutes a day that end it at its exam (what's left over the study days to it, today's studying counted, or half an hour every few days when that's under 20 minutes), so the mock and last days fall where they should and a day can be shorter than your hours; a missed day just raises the paces. When paces ask for more than the day holds they're shared in proportion (a plan that can't fit claims no floor and counts half, so it can't take time from those that can), at most three plans a day and no slice under 20 minutes unless a floor needs it; undated plans get what the dated ones leave. A timed mock is one sitting in Your days and the calendar (`calSittings`). `test_goal.js` checks over 400 generated cases that whatever fits nearest-first fits mixed. Fits, tight and the room to spare are at your full hours, from the nearest-first run. **Today reads it** (`schedToday`): a day finished with 15 minutes or more still to give moves on to the next (`todayDay`), the home strip leads with the nearest exam given time today (`sched` in `todaySummary`, `tdWaits`), and a plan given time counts even with its exam beyond `TODAY_DAYS`, Your days and study blocks show its dates (`calShare`), and the catch-up card stops counting days of plan against days to the exam. For a plan left out, a day is still a day. Each plan gets a
state (`goalSays`): **fits** (done with study days to spare), **tight** (in the last 15% of its days), **doesn't fit** by how much,
with what to do by its aim: another plan with an exam first taking the time; how much more a day all the plans before its exam
need; for the essentials the key questions (a second run, `goalRun(true)`, where those plans do only their key questions, says whether
that makes it fit); for everything nothing left out. Undated plans go after the dated ones and say when they'd be done. The
same run gives **today's split** (`goalSplitLine`: "Still today: about 1 h 20 Macro, 40 min Finance"), and the card lists the
plans sharing your time, each in a word. **Ask Simeon what to do first** types every plan's aim and shortfall into the chat
(`goalAskText`).
**Make it fit** (`fitPropose`, `fitHTML`, no AI) opens on This exam season, under the plan's row (`seasonFit`), from the season, the plan's Today or You: a plan whose state is short gets a Make it fit button on its card (`goalBody`, so
Today's and Settings'), which shows a proposal (`FIT`, in memory until Apply or Cancel). By the aim: the essentials leaves out the lightest
days by time (`fitDays`: minutes at your pace, or `hours` for a day without questions), reading-only days and days without key
questions (`q.note`) before the rest; the full plan only days without key questions, lightest first (doubling days up isn't offered:
the run counts minutes, and two days done together take as long as apart); everything leaves nothing out and offers the time that
makes every plan fit (`fitTimes`: half an hour more a day at a time, or the weekends raised, each checked; Use this time sets `S.time`).
Each day added is re-checked with `goalRun` (`fitTry` changes the skip list or your time for a moment and puts it back exactly), so the
proposal says the outcome ("Leave out Day 6 and Day 9 → fits, done 2 study days before the exam"); when everything allowed isn't
enough it says so and offers the time instead, or that not even 14 hours a day would do. Never left out: the mock day, today's day
(`todayDay`) and any day with a result on one of its questions. Apply (`fitApply`) leaves days out through `adjApply("skip")`, each
with its `adjLog` line, so ids and progress are untouched and each day's Bring it back still works; `CS().fitUndo` keeps the skip
list and `S.time` from before (a second Apply keeps the first's), so **Undo** on the card (`fitUndo`) puts both back exactly after a
reload too (your time dated now, so it reaches the phone as the newest); Keep it drops the snapshot.
Above it (on You, and on a plan's Today), a **ring** of today's minutes against your time, in a part for each plan in its colour
(`goalToday`, `goalVisual`, `goalRing`; Day off on one), **this week** as seven dots (hit your hours, some, none, a dash for a day off,
dashed to come) and how many days your hours were hit this week (`hits`). There's no second streak: your hours make a day brighter on the
heatmap, and the summary's `goal.streak` is the one streak. The minutes are
`goalLog`'s: a question marked that day counts the time it was timed for (`spent`), else its time at your pace, and a line under the
ring says how many were timed. **Your hours today** is the ring round the student's picture (shown once your time is set, hidden under Settings → Your time, `ringFlip`, kept as `goal` in `S.home.hide`; the picture opens You; `youRing`, the summary's `goal` from `goalSummaryOut`, and the apps' `HoursRing` in `TodayViews.swift` and
`hoursRing` in `desktop/ui/app.js`): each plan's minutes against your hours, in its colour; today starts at 0
when the summary is from an earlier date.
Your time and each aim travel with the progress (`progressOut`, `progressMerge`: newest `at` wins, cleaned by `timeClean` and
`goalClean`; removed stays removed). An earlier goal that carried its own hours gives them to your time once. The run also keeps
every date's minutes for each plan (`goalRun().days`: `{iso, full, mins}`), which the calendar's study blocks use (In your calendar,
below). `tests/test_goal.js` checks it.
**Builds and updates use it** (all optional: with no aim chosen and no time set, the prompt is exactly as before). The build's and
the update's **Your aim** card (after Focus, after Anything to know; `aimContent` in `ContentView.swift`, `aimBody` in
`desktop/ui/app.js`), titled **What to cover**, picks the essentials, the full plan or everything, and a line in their words. The names say what's in the plan, not a grade, so nobody picks the top one just because it's the top. The full plan shows as chosen from the start, labelled "(default)" so nobody stops to weigh the three, while the aim stays empty until they press one, so a plan built without choosing is exactly the plan it always was; there's no way back to none, and no Skip. What the assistants are told stays just pass, a good grade and the top grade. An update's is
filled from the plan's saved aim; a plan with none gets one line instead (`addAimRow`, `openAim` on Windows: nothing chosen, so the full plan, the time the
days are sized to if set, and **Choose**, which opens the card). It shows your time read-only, with where to change it, and this course's minutes a study day before
its exam; with no time set it says the plan will be sized to a normal study day. Those numbers come from the page: each backup's
summary carries `budget` (`goalBudgetOut`: your time, each plan's aim and `need`, its `total` and `days` from `goalRoom`, and `held`). `goalRoom` runs the days forward: exams nearer than this one, plans and those written down with no plan yet (`seasonHeld`: each holds what the middle plan needs, or 20 hours), take what they need first, and this one has everything after. The
app reads it from `today.json` (`Goals` in `BuildFlow.swift`; `jobs::budget` on Windows). A plan not built yet has no page data, so its
time is estimated there (`Goals.estimate`, `jobs::estimate_room`), the held exams counted, and the card and the prompt say it's an estimate.
`BuildRunner.goalLine` and `jobs::goal_line` (the same words; `cargo test` checks them) hand the aim, the words, your time and the
total to `/build-subject`, `/build-subject-with-notes` and `/update-subject`, whose **Your goal** section keeps the whole plan within it (a day is a chunk of work, about 2–3 hours, and the schedule puts it on dates) and weights the plan by the aim (just pass: key questions first, fewer extras; top: the full bank and a second mock); the course
still decides what's in it. The build keeps the goal in `PROGRESS.md` and the app in its checkpoint, so Continue building has it.
Once built (or before an update runs), the app writes the aim as `goal.json` beside the plan (`Goals.write`, `jobs::write_goal`) and
the page is made again; `subjects/__init__.py` carries it as `buildGoal` (never into a shared copy), and on the next load the page saves
it into the plan's progress (`goalFromBuild`) unless the student has set an aim there since (newer `at` wins).

**In your calendar.** Settings → Your plans → In your calendar downloads the plan as a calendar file (`icsMake`,
`calCard`, kept in `CS().cal`), made on the page. So as not to clutter a calendar, the student picks what goes in: just the exam,
one all-day line a day shown as free (the default), or study blocks at a time they choose, as long as the day takes at their
pace or a set length. Reminders only if asked. The days are the plan's dates (When you start), or, undated, the days left from a
date they pick. A plan set out by time of day (`when`, not datable) offers the blocks at their times instead (`calTimes`, style
`times`): each on its weekday, the last on or before the exam and each earlier on or before the next, at the time its words say
(`CAL_PARTS`, or a clock time in them), for `hours` (else its questions' time), never overlapping. **Let Simeon fit them in**
(`calFit`, `/ask` kind `calendar`, `AskServer.calendarPrompt`, offered when `/health` says `calendar`) asks the
assistant to fit them to a livable day and to what the student types; the answer is checked (every block placed or `skip`ped, none
overlapping, in the past or after the exam, 15 min to 5 h; a refusal says which and what Simeon said); the student's words win
over the plan's days, and the download then reads Download Simeon's fitted times, beside the plan's own (`calDownload(true)`) and kept in `CS().cal.fit`, with Back to the plan's times (`calFitUndo`). Each event links back to its day and keeps its UID.
**With your time** (Your goal set, and this plan in the season), the plan has no calendar card of its own, and **Settings → Your time → In your calendar** (`seasonCalHTML`, `seasonIcs`, kept in `S.seasonCal`; This exam season's Add to your calendar goes there: it's at the season's foot until the calendar has the season, then a little calendar with a tick, round, saying In your calendar, and Calendar out of date when it falls behind) makes one file: every exam with a date, and the schedule's blocks (`seasonBlocks`, from `calShare`), each date's in a row from the time chosen, the nearest exam first. Their UIDs are `simeon-<id>-time-<date>` and `simeon-<id>-exam`, so a new file updates what it can. A plan set out by time of day keeps its own card and times, so the season's file has only its exam. Each date's blocks end on five-minute marks (18:00–19:20, never 19:22). The file and the Mac's Calendar read one list, `seasonEvents`. **What an event says** (`calNotes`, the plan's own file too): the title is the plan, the day and its title; the notes open with one line of what it is (which day of how many, its questions and marks, or for the mock that it's timed and how long), then what it's for, what to read, what you can do by the end, anything that follows in the same sitting, and the day of the exam. An exam's notes (`calExamNotes`) give the course, the plan's own line about the exam and how big the plan is. Only what the plan itself says goes in, nothing that changes from day to day (no days left, no progress), so an event's version moves only when the plan does. The link back is the event's own link field; the file also ends the notes with it, for calendars that show no link, and Calendar's copy doesn't (`seasonEvents(o, false)`). **The file has versions**: every event carries `SEQUENCE` and `LAST-MODIFIED`, and a download is remembered (`S.seasonCalSent`: `{at, v, ev: {id: [mark, version, date]}}`, `calMark` a short hash of what the event says), so an event's version goes up only when it changed (`seasonCalVersions`) and the page knows when the calendar is behind (`seasonCalDiff`: changed, new, no longer in the plan; dates already past count for nothing). The card then says **Your calendar is out of date** with those counts and offers **Download version N**, and the season's button reads Calendar out of date. A file can't take an event out of a calendar, so the ones that have gone are the student's to remove, which the card says. **Kept up to date in Calendar** (the Mac app only, offered when `/health` says `calendarSync`; `CALSYNC`, `calSyncSend`, kept as `S.seasonCal.sync`): the page posts the whole list to `/calendar` after any save that changed it and once each time it opens, and `CalendarSync.swift` (EventKit, full access asked once, `NSCalendarsFullAccessUsageDescription`) makes a calendar called Simeon say exactly that: it finds the calendar it made, by the identifier it kept (`simeonCalendarID`, `CalendarSync.pick`), else makes one where the student's new events go (so it reaches the phone), then iCloud, then on the Mac only. It never takes over a calendar it didn't make, whatever it's called: one the student made for the downloaded file, or anyone's own calendar named Simeon, is theirs and left alone (so a student who imported the file has it twice until they delete their own copy). `CalendarSync.plan` adds, changes in place and removes; anything in that calendar from today on that isn't in the list goes, what's past is left, and nothing already right is touched. Which of Calendar's events is which is kept in the app's defaults (`simeonCalendarEvents`); lost, the calendar is simply rebuilt. A no from macOS comes back as 403 `why: denied` and the page says where to allow it. **One answer for every browser**: each browser keeps its own settings, so the app keeps whether the calendar is on (`CalendarSync.on`, `simeonCalendarOn`: on with each sync, off with `/calendar/stop` or Remove; a copy without the flag counts a calendar it made as on), says so in `/health`'s `calendarOn`, and every page follows it (`calSyncFollow`, either way, but not mid-send or with an error showing), as does the page out of sight (`__simeonCalendarOn`). So a browser never told says In your calendar, not Add to your calendar. Stop updating it leaves the calendar; Remove it from Calendar (`/calendar/remove`) deletes it. Once it's off (Stop updating it, Remove, or the app's own switch), the app refuses a list (409, `why: "off"`) unless it carries `turnOn: true`, which the page sends only when the switch or Try again is pressed in it (`calSyncSend(true)`); a tab that hadn't heard turns its own switch off instead, so the calendar never switches itself back on. Windows keeps no calendar of its own. No assistant is involved, and nothing leaves the Mac except through the student's own calendar account. **All the time**: an open tab also looks every five minutes and on coming back to it (`calSyncSend` sends only a changed list), and with no tab open the app's page out of sight (`PageSummary.swift`, under Today, and hello) adds the list to what it hands back (`summaryHandOver`'s `calendarSync`, taken off before `today.json`) and puts it in the calendar (`PageSummary.calendar`, only once macOS has said yes, never asked from out of sight), so a new day, a plan built or updated reaches Calendar while the app is running. Hours moved on the app's home screen go too: the page out of sight is given `TimeShare` (`__simeonTimeShare`) and takes it if newer, as `timeSync` would, and moving them (`TimeShare.set`, `movedHere` two seconds after the sliders stop) has it work the day and the calendar out again at once. Progress made elsewhere with no tab open waits for the next of those. The Windows app has the file only. `local/mac-app/tests/test_calendar_sync.swift` checks the list and the plan without opening Calendar. Blocks sized to your time are no longer fitted by the assistant; `calendarPrompt`'s **Their time** section and `THEIR_TIME_LINE` have no caller now, and Let Simeon fit them in is for time-of-day plans. `tests/test_calendar.js` checks the file and the fit.

**The sidebar** is in sections, as a Mac app's (`navGroups`): Study (Today, the plan, Practice with the questions still
to do, the course's own pages, Flashcards), Ask and look up (Ask Simeon, the Desk, Reference, the cheat sheet,
the course map), and Progress and Settings at its foot. One line a page, what each is on hover, and one soft highlight for where you
are. The plan box is the switcher (`chipMenu`: the other plans, and All plans…). Today (the dashboard) leads with one row
(`.dashTop`): today's day, and beside it the plan at a glance (`dashGlance`): two rings (`pRing`: questions done, average
self-mark), marks practised and focus blocks in one line under them, and Tell a friend about Simeon as a quiet link. On a phone the two
stack. Then catching up, your days, and How to use this, one quiet folded line (`details.quietMore.howTo`).
**Tips** (`S.ap.tips`, on or off; Options and Settings → How Simeon looks) hides every how-to-use line when off: How to use
this, each page's How it works (`pgIntro`'s `.pgMore`) and `.tipLine`, by a `noTips` class on the body. It is sent with
the Studying prefs (`tips` in `Prefs.keys`), so the Mac app's switch and the page's follow each other.
The other study pages share that shape: a head with the title on the left and a ring on the right (`pgHead`: the plan's days
finished, a day's questions done, Practice's questions done, methods worked through, cards known); filter chips in a bare row
(`.chipRow`), not a card; questions as one list of rows, each opening the question (`qList`, `qCard`), with a quiet Start. The
plan's days are compact rows with a small ring each and If you fall behind folded away; a day's tracker (`dayTracker`) sits
inside its card under the reading and checkpoint; Methods' advice is a line (`.tipLine`); Export to Anki is under the cards.
**Progress** (`vProg`) is four rings (`ringCell`: questions done, average self-mark, days finished, topics at 70% or more) with
marks and focus blocks under them, then a tile per topic (`.topicTile`, its average as a ring, gold under 70%), grouped Below
70%, 70% or more and Not tried yet; a tile opens Practice on that topic. Between the rings and the tiles: What this exam
rewards and Your mistakes (Understanding, not recall, above). Then Your pace.
**Settings** (`vSettings`) is one page for all of Simeon, not a plan's: the gear by your picture on the home screen opens it
(`setChip`, `openSettings`, with `ctx.home` so its back button says Home), and so does a plan's sidebar (back to that plan). It has
the window to itself (`body.setPage` hides the plan's sidebar; not on the phone), and its path is Simeon › Settings. Its first
group is **Your time**; the next, **Your plans** (`plansSet`, still `set-plan`), is every plan as a pill (hidden ones dimmed) and the picked one's head (Open it,
Show me round, Hide from / Show on the home screen) over its own cards: name, goal, start, calendar, changes, missing readings, its
reminders (`remPlanCard`: like the others, its own times, or none; the times for every plan stay in Study reminders), what you'd
done before, Clear progress, Delete. Picking a plan (`setPlan`) makes it the open one (`S.course`), as the plan box does, so those cards are unchanged.
It lists its groups on the left (`.setSide`, an icon each, `SET_ICON`) and shows one (`ctx.sec`,
`setSec`); every group is on the page, hidden, so a link to a card shows its group first (`setReveal`: the phone, reminders).
A setting is a row (`setRow`: label and a short line, control on the right; `tgl` is the on/off switch). Longer explanations
fold away (How dates work, Adding it to your calendar, Storage details, a plan's own words and later start under What to cover, what reminders say and when they stop); Erase all progress is a red link at the foot of Backup, and a plan's Clear progress and Delete share one card.
Settings is quiet, and a button is orange only when it's the one thing left to do on the page (`.ib.pri.now`: Set your time, Save my time, Make a recovery code, Update a plan, Export progress when saving has stopped). Its other segmented controls, buttons and notes are neutral (`.setMain .seg`, `.setMain .ib.pri:not(.now)`, `.setMain
.note`); the accent is only for what's on (a switch, the place in the list) and the warning that the plan runs past the exam (`.note.warn`).
The Ask and look up pages open with one line, how they work folded under it (`pgIntro`). Ask Simeon with the app not
answering is one card in the middle of the board (`bdOffline`, after the first `askProbe`, `ASK.probed`) with Check again,
and no box or zoom behind it. The Desk shows only its drop card until something is on it. Reference's sections are chips in
a bare row and cards in two columns on a wide window (`.refGrid`). The cheat sheet's ticks and choices are neutral, its one
orange the Make button. The course map's switches are quiet chips with the legend's dots; the legend shows only By progress,
and the corner has zoom and Fit (arrow keys still move it). Pages fade in (`pageIn`).

**More room.** The sidebar collapses to a rail of the pages' icons (its button under Home, `sideToggle`, `S.sideMin`),
opening over the page while the pointer's on it; wide screens only. The rail is the open sidebar clipped (its parts keep
the open width, the labels fade), so nothing moves as it opens; the plan box keeps its name and line to one line each for the same reason. A highlight's answer bubble is dragged by its top line
(`askDragStart`, staying where it's dropped) and resized by its corner.

**Motion.** What can be dragged or interrupted moves on a spring (`spring`, Apple's response and damping), not a
fixed-length transition: from where it is on screen, carrying the speed it was let go at, and it can be turned round
mid-flight. A throw lands where it would carry (`motionProject`), past a limit things give a little and spring back
(`rubberband`), and pressed buttons give at once (`:active`, `PressStyle` in the app). What it shows is saved first; a
spring ends within 1.5 s whatever happens (frames or not), and Reduce Motion skips it. `tests/test_motion.js`.

**miniSimeon.** A tab on the screen's edge with Simeon in it, called miniSimeon wherever a student reads about it, over every app and Space, that opens into
today (`EdgeTab.swift`; what doesn't draw is `EdgeTabLogic.swift`, tested in `test_build_runner.swift`). Off until it's turned
on, in Settings → miniSimeon & menu bar (`EdgeTabSettings`), where everything about it is chosen (but opening at login, under General, `LoginItemSetting`): each setting is a `UserDefaults` key in
`EdgeTabPrefs`, with its default there. At first it's pitch black with today's ring round Simeon and no dot; the colours are pitch
black, white, off white and Dark's grey, with Auto and the accents behind More. It's an `NSPanel` that never takes the app's focus (`.nonactivatingPanel`, `.floating`,
on every Space; over full-screen apps only if chosen). Open, the window grows at once, clear, to the card's size, and only the
shape inside springs from the tab to the card, Simeon moving into its header and each part rising after the last (`Rise`); shut,
the window goes back to the tab's size so it never covers the app behind. Reduce Motion fades instead. The first press counts even though the panel isn't the active window (`EdgeHost`'s `acceptsFirstMouse`). A click elsewhere (a
global and a local mouse monitor), Escape (`cancelOperation`) or its › shuts it. Dragged more than 4 pt it's a drag, and let
go it snaps to the nearer edge of the screen it's on (`EdgeTabLogic.snap`), kept as side, height and screen. The card reads
`today.json` (`TodayStore`), the same as the home screen's strip: the plans in the student's order with their names,
each row opening `#/<plan>/day/<n>` through `SimeonPage.open`. **Ask Simeon** on the card doesn't leave it: its outline grows
into a chat bar (`EdgeCard.chatBar`, a `matchedGeometryEffect` with the pill) and the card to the size's full height (`EdgeTab.refit`).
It's the home screen's chat: `HomeChat.ask` (in `AskServer.swift`, so the tests can build `HomeChat.swift` alone) answers plain
requests at once and sends the rest to the assistant, with the plans and assistant ContentView keeps in `HomeChat.plans`/`bin`/`who`
(`CardChat`). The answer replaces the plan rows; a button posts `HomeChat.go` for the window's `homeGo` and puts the card away.
Escape or × goes back to the buttons, and while typing, a card opened by hover stays when the pointer leaves. The peek (`nudgeDue`) is once a day, from 16:00, with nothing
studied. With the tab on, closing Simeon's window tucks it away instead (`EdgeWindowCloser`, in front of SwiftUI's delegate),
out of the Dock: the window's state, the listener the page sends `today` to among it, carries on, and the tab with it.
`EdgeTab.showMain` brings it back, from the tab, the menus, a reopen, or a plan sent to the app.
**Simeon in the menu bar** (`StatusMenu.swift`, on by default, `EdgeTabPrefs.menuBar`, the checkbox under miniSimeon's in Settings →
miniSimeon & menu bar) is an `NSStatusItem` with his `idleA` frame as a template image (fur solid, belly at 45%, eye and nose cut out; the
grids are read from `SimeonSprite.grids`, which `make_icon.py --sprite` writes). Its menu is made each time it opens
(`menuNeedsUpdate`): today's count and a row per plan to its day, Open Simeon, Ask Simeon (miniSimeon's card straight into its chat
bar when the tab is on, else the window), Simeon's window, Build/Update/Make flashcards (`MenuAction`, after `showMain`), show or hide
miniSimeon, Settings, Report a bug, Quit. While it's on, closing the window tucks it away just as with the tab (`EdgeWindowCloser`).

**miniSimeon on Windows** (the desktop app, `desktop/`): the same tab, with the Mac's settings and defaults, in Settings →
miniSimeon (miniSimeon & menu bar when it runs on a Mac), each a key in its `settings.json` named as the Mac's UserDefaults
keys (`edgeOn`, `edgeColour`…; `set_setting` takes only what each may be, `minisimeon::valid`); Open Simeon when you log
in is under General (the autostart plugin: Windows' Run key). Its window is `minisimeon` (`minisimeon.rs`, `ui/minisimeon.*`):
clear, undecorated, always on top, out of the taskbar and Alt+Tab (`WS_EX_TOOLWINDOW`, so on every virtual desktop), and
not focusable until it's opened (Tauri's `.focusable(false)`, then `set_focusable`); opened, it takes the keyboard for Escape, and shut by Escape or › it
hands it back to the window that had it. A click in another app takes the keyboard from it, and that shuts it. The open is
the Mac's: the window grows at once to the card's size (`mini_frame`, one `SetWindowPos`; the shapes are hidden for the frame
it takes), and only the shape springs (`spring` in `minisimeon.js`: response and damping as the Mac's; `prefers-reduced-motion`,
which follows Windows' animation effects, fades). Coordinates are the screen's work area, so it stays clear of the
taskbar; the screen it's on is kept by name (`edgeScreen`). What doesn't draw is `ui/minisimeon-logic.js`, `EdgeTabLogic`'s
rules, tested by `desktop/tests/test_minisimeon.js` (which reads the Mac's defaults, so the two can't drift; cargo test runs
it). Over a full-screen app (`SHQueryUserNotificationState`) it steps aside and lets clicks through unless chosen. With it on,
closing Simeon's window hides it to the tray, the server with it; ⋯ has Simeon's window and Quit. The card's ⋯ menu opens
inside the card, so a card with the buttons is at least 214 pt tall. `SIMEON_SHOT_SCREEN=edge` opens the card a moment after
launch, as the Mac's.

**The Mac app's Settings** is a sheet with a sidebar, as in System Settings (`settingsSheet`; the sections are `SettingsTab`, in `SettingsSearch.swift`, and
the sidebar `SettingsSidebar` in `Settings.swift`), opened from the home screen or ⌘, on any screen. Each section has a
plain name, and its title in the pane has a line under it saying what it's for (`SettingsTab.header`): **General** (language,
opening at login, updates), **How Simeon looks** (only how Simeon looks, shared with the page through `Prefs`), **Simeon home screen**
(a checkbox for each thing on it, all on but the chat line: today's strip `homeTodayOn`, This exam season or its setup card `homeSeasonOn`, the streak badge on the picture `homeStreakOn`, the row of New plan, My plans and Do more `homeButtonsOn`, the chat line `homeChatOn`; each is still reachable with it off: My plans and the File menu, Do more, the streak still counted; the hours ring stays the page's, Settings → Your hours, `S.home.hide`), **miniSimeon & menu bar** (`EdgeTabSettings`), **Studying** (the study page's focus timer, Simeon along its bottom, its messages and tips, shared
with it through `Prefs`), **iPad & phone** (`DevicesSettings`, below), **AI connection** (the
assistant, a program of your own when it isn't found, Check everything, the study page's Ask answered through it, Simeon in Claude),
**Canvas** (the school's Canvas, and a card for a course that isn't on Canvas: everything in one folder, chosen on the build
screen's Course card), **Reminders & backups** (backups are always on: no switch since November 2026), **Privacy** (the counts), and **Advanced** (the Simeon folder, Python, the
working dir), there only in a copy without `RELEASE` or after ⌥-click on any section (`SettingsTab.shown`, `advancedShown`, for
the session). Section ids are what links name (`.settings("connection")`), so the old ones (general, appearance, home,
connection) still open where they did; miniSimeon's is `desktop`. The sheet is the window's own width (620), so it never hangs
over its sides; a long Swedish or Dutch name shrinks a little rather than being cut. The Windows app's Settings (`settings()`
and `settingsSections()` in `desktop/ui/app.js`) has the same sections but Studying, iPad & phone (those are on its study page) and Simeon home screen, miniSimeon for miniSimeon & menu bar (Windows has no menu bar; its tray menu has no setting); its Canvas address is shown
there and changed from the Canvas screen, where it's checked. The menus' and miniSimeon's way in is `MenuAction.miniSimeon`,
which opens miniSimeon & menu bar. Update a plan and Make flashcards with no plans show one screen saying to build one first
(`noPlansCard`); a disabled button is grey; the app's text fields are its own (`simeonField`); corners come from
`Theme.radius`. For screenshots, `SIMEON_SHOT_SCREEN` (build, update, cards, settings-<tab>, edge: miniSimeon's card open) and `SIMEON_SHOT_STEP` (a
walk-through page) open the test copy where it's wanted.

**How Settings looks.** Each section is one or more rounded cards of rows (`SettingsCard`, a hairline between rows), each row a
name with its control at the right (`SettingLine`: a switch, a menu, a few segments, a button). What a setting does is behind the
ⓘ beside its name, never a line under it; the only line under a row is something happening (the last backup, a problem, how
reminders stand). Choices of more than three go in a menu.

**iPad & phone in the Mac app.** The phone link and the recovery code are the page's: their keys are in its storage, and only it
seals and opens the box. So an open page tells the app how they stand every couple of seconds (`POST /devices`, `devTell`,
`devState`: on or not, the status line and its tone, and, when on, the link's address and the code, which the app keeps only in
memory, `PageDevices`, checked on arrival), and the app's buttons are answered as `do` (`devicesNext`): `linkStart`, `linkStop`,
`recStart`, `recStop` or `sync`, done on the page as if pressed there (`devDo`; the app asks "are you sure?" first, so the page
doesn't). The app draws the QR codes itself (`PageDevices.qr`). With no page heard from in 75 s (a tab out of sight is slowed to about once a minute) it says they live in the study
page and opens it at `#/settings/safe`. Only an app whose status says `devices` (the Mac's, not yet Windows').

**Settings' search.** A line at the top of Settings' list, in all three apps, with a list that drops from it, as in System Settings: before anything's typed, Suggestions and Recents (the last four opened); typed, what matches (every word in a setting's name, or starting a word in what's said about it; capitals and accents don't count; twelve at most). Arrow keys, Return and Esc work (Esc clears, then leaves); choosing one opens its section, scrolls to it and lights it up for a moment. **The study page** has no list of settings to keep up: every group is on the page, so `setFindScan` reads each card's heading, row and fold, with its line and the choices in its control; `setAlso` adds words a student might use that a row doesn't, and `setFindMatch` chooses and orders. It only finds what's drawn right now, and `setFindAfter` keeps a search going through a `render()`. Recents are `S.setRecent`, by name, so one from another language just isn't offered. **The Windows app** does the same from each section's own HTML (`settingsBody`, `settingFinds`, `sfPaint`), with Recents in `localStorage` (`simeon_settings_recent`) and what's on the study page opening it there. **The Mac app's** Settings are SwiftUI views with nothing to read, so what can be found is written out in `SettingsSearch.all` (`SettingsSearch.swift`, a pure file the tests compile, with `SettingsTab`): **a new row goes there, with `.settingSpot(id)` on the row**, the way search lands on it (`settingsHit`). It lists what's on the study page too (`studyRows`), opened at `#/settings/<section>`; Recents are ids in `settingsRecent`. A sheet gives its first field the focus by itself, so the list opens only once the line is pressed, typed in or ⌘F asks (`asked`), never just by opening Settings.

**Midnight.** Besides Auto, Light and Dark, the study page's theme and the Mac app's Appearance have
Midnight: Dark on pitch black (`body.midnight` only changes the background, cards and lines; `Theme.midnight`
in the app). The orange, Simeon and a plan's colours are Dark's.

**Your plans, your way.** Each plan on the home screen has a coloured bubble with an icon, chosen
by pressing it, and the plans are in the order they're dragged into (`S.look`, `S.order`).
A plan can be **renamed** (the picker's name field, or Settings → Your plans, `planRename`): the name is kept in `S.look[id].n`
and takes the place of the course's own (`c.subject`, the own kept as `c._subject`) everywhere on the page; the day's
summary sends it to the apps (`names` in today.json), which put it over their lists of plans. Empty puts the own back.
Names, colours, icons and order travel with the progress (`progressOut`), so to the phone, other browsers (the backups) and other Macs (the
recovery code), from any of them: `lookMerge` keeps the newest per plan (`S.look[id].at`, and `S.orderAt` for the order; one with no time only fills a gap). Which plans are hidden travels the same way (`S.hidden`, the newest whole list by `S.hiddenAt`, an empty one too); with no time on either side, from before it had one, the phone takes the Mac's list if there is one, and nothing else changes.
A plan can be hidden (the × on its card) or **deleted** (Settings → Your plans, or the bin on a hidden
card). Settings asks with a dialog; the card's bin is Ask Simeon's (`planBin` → `binConfirm`):
pressed once it arms for four seconds, saying the progress goes too, pressed again the card goes out (`bdGo`) and the plan is
deleted, the card put back if it can't be. While the hidden ones are out, **Done** floats over the bottom of the window
(`.gDoneBar`, sticky), and **Add a friend's plan** is a quiet link beside **Missing a course?**. Then the Mac app moves the plan's folder to
the Bin and rebuilds Simeon (`POST /delete`, `Imports.delete`, `import_plan.py where`; put back if the
rebuild fails). Its progress is forgotten, and `S.gone` keeps another device's copy from merging back.
A plan's progress can be **cleared** without deleting it (Settings → Your plans, `clearCard` → `planClear`, with a dialog;
not in the demo): `wipeProgress` empties its marks, flashcard reviews, mock, readings and what's ticked, and keeps what the
student wrote (question notes, Ask Simeon's notes and chats, the cheat sheet), its goal and the days studied. `wiped` is
when, and travels with the progress: in `progressMerge` the newer clearing wins and clears the other side too, and nothing
from before it comes back (a mark or reading by its `at`, a card by its `t`, the mock by its times; ticks, which have no
time, only from a side that knew of the clearing). So an older phone, Mac or backup can't put the marks back.
The same course can be built again beside an existing plan (with another model, say): the new one gets
its own folder and `id` (`be702b`, …), and a second plan that kept the first's `id` goes by its folder's
name rather than stopping Simeon from building.

**The Desk** (Simeon Canvas until it was renamed; its code is still `vCanvas` in
`build_app.py`, and its saved data `canvas`) is a board per plan for the student's own PDFs:
- PDF.js (`src/vendor/pdfjs/`, Apache 2.0) is built into the page gzipped as inert data, and
  only unpacked when the Desk opens. Its worker runs as a classic script, because Chrome
  won't start a module worker from a `file://` page.
- Only the pages on screen are drawn, within a pixel budget. The PDFs live in IndexedDB
  (`simeon-canvas`), and the board itself in `CS().canvas`.
- Highlighting a line asks `/ask` with the document, page, the text around it and the plan
  brief; the answer is a card pinned beside it. It also has Ask about this page,
  flashcards from a page, "In your plan" (word matching, no assistant), search, notes,
  areas and arrows. A scanned page goes to `/ask` as a PNG.
- The selection bar (`cvSelectionUp`) has the four highlight colours, then a line to type a question on, as the pages'
  highlight-to-ask has (Enter, or **Ask Simeon** alone for the highlight as it is; a letter typed with a selection up
  starts the line). Clicking into it keeps the selection (`CV.sel`).
- A PDF's name can be changed on the Desk by double-clicking it (`cvRename`): kept as `label`, shown by `cvTitle`; the
  file keeps its own `name`, which is what `/ask` is told.
- It takes pictures and documents as well as PDFs (`cvImport`, `cvKind`). A picture becomes a one-page PDF in the page
  (`cvImagePdf`, `cvJpegPdf`: a JPEG at most 2400 px, the longer side A4's), so it reads as a scanned page. A `.doc`, `.docx`,
  `.rtf`, `.odt`, `.txt` or `.md` goes to the app (`POST /desk/convert`). On a Mac, `Desk.pdf`: `NSAttributedString` reads it and
  it's printed to A4 pages, so it can be highlighted and searched; tables come through as lines. On Windows, `desk.rs` runs
  `local/course_context/deskpdf.py` (python-docx and PyMuPDF's `Story`, no Office): the same A4 pages and lines, without the document's
  pictures, and not the old binary `.doc`, which is asked for as `.docx`. Without the app, the Desk
  says documents need it. `/health` says `desk` and `deskDocs`.
- **Kept in the plan's folder** (`Desk.swift`, the app open): each file goes to `POST /desk/keep` once (`kept` on the item),
  as `src/subjects/<plan>/desk/<file>.pdf` and, for a picture or document, the original in `desk/originals/` under its own
  name; `desk.json` says which is which. Folder 0700, files 0600, in `.gitignore`, left out of versions (`versions.py`'s
  `DESK`). A file the browser has lost comes back from `GET /desk/file` (`cvRestore`, run by `cvSync` when the Desk opens
  and when the app turns up); one taken off the board goes with `POST /desk/drop`. Requests to `/desk/` may be up to 96 MB
  (`maxDesk`); everything else stays at 16. Both apps have it (`Desk.swift`, `desk.rs`).
- Everything on it is removed with the same bin as a chat (`cvBin` → `binConfirm`): two clicks, no dialog; for a PDF,
  the armed bin's title says how many chats go with it.

**Backups.** The app keeps its own copy of the page's progress beside the browser's, and the two keep each other up to date
whenever both are there (`POST /backup` in, `GET /backup` out); `Backups.swift` (`backups.rs` on Windows) keeps the latest and one a day for two weeks in
`~/Library/Application Support/Simeon/Backups` (not the Simeon folder: updates replace it), a folder per page
named for it (`Progress/Latest.json`, `Shared plans/`). A round (`backupSend`) takes in the app's copy first if anyone else wrote it
(`backupTake`, newest mark wins), then writes only if something changed on either side (`BACKUP.last`). Rounds run two seconds after the
last save (a burst is one; a round asked for sooner isn't put off by a save, `BACKUP.soon`), at once when the tab is put away or closed,
on coming back to it, and every two minutes in view (`backupTick`, `BACKUP_EVERY`). An app that isn't open, or stopped answering, is looked
for every half minute (`BACKUP_LOOK`), and the first round runs as soon as it's found; the app's other syncs (marks, profile, looks, time)
run once each time it's found, not every look. A page that opened with nothing saved is filled from the app's copy by itself (`backupRestore(st, true)`,
merging anything marked here meanwhile) and sends nothing before, so an empty browser never overwrites a good copy. **Erase all progress**
(`eraseAll`) sends the empty copy without taking the app's back in (`BACKUP.erase`); the copies by day stay, for Restore…. **Settings go too** (`settingsMerge`, `settingsStamp`): the rest of the page's settings, the ones without a merge of their own (`SET_TOP`: the calendar and what was downloaded, reminders, language, math, mode, Simeon and his lines, timers, miniSimeon's place, the side bar, the tour, home, the chat's layout, the map, …; `SET_PLAN`, a plan's own: what to cover, its calendar, its reminders, its tour), each keep when they last changed (`S.setAt`, a plan's `b.setAt`), stamped on save when the value changed since it was last saved or taken in, and the newer side's wins when the app's copy or another tab's is taken in. From nothing to something isn't stamped (it's often the page filling in a default), and a side with nothing takes the other's. Kept to this browser: the plan open now, the phone link, the recovery code; looks and your time have their own (`/prefs`, `/time`). Another browser
still holding the erased marks would bring them back on its next round. The page's progress is kept under `simeon_v1`; until
October 2026 it was an older key (`OLD_KEYS` in build_app.py; Simeon began as one course's trainer), which the page moves across once
(`moveOldKey`: copied and checked before the old one goes; with no room, it carries on under the old key) and merges
in if an older tab saved there since (`oldKeyMerge`). The app takes the old key as the new (`Backups.renamed`) and
moves older backups into the named folders (`Backups.moveOld`). Never rename a storage key without a move like this. A
page that opened with nothing saved offers the app's backup and sends nothing until that's
answered, so an empty browser never overwrites a good backup; putting it back merges. Progress is one save for every plan (Settings says so). Two browsers on one Mac
back up to the same place, so before each backup the page merges in whatever another one wrote since
(`backupTake`: newest mark wins, chats by id). Two tabs in one browser share the save but each holds its own copy in
memory, and a save writes the whole of it; so another tab's save is merged in when it happens (the `storage` event:
`tabProgress`, the phone's `progressMerge` with the plans deleted there, `S.gone`, staying deleted, beside `chatSync`
for chats, changes to the plan and the cheat sheet), and again just before each save if the one on disk isn't the one
this tab last read or wrote (`TAB_RAW`, for an event missed). Before this, a tab left open saved its older copy over
marks made in another. `tests/test_persistence.js`, two tabs.
**Export and Import progress.** Export progress saves the whole of the page's save as a file, but not what belongs to this
browser alone (`LOCAL_ONLY`: the phone link's key, the recovery code, which browser, the phone's name and photo), so a file
sent to someone doesn't open the student's boxes. Import progress checks the file is a Simeon progress file (`importCheck`:
an object with `courses`, or an older one with `results` at the top; anything else, "That isn't a Simeon progress file"),
asks with the file's date and how much is in it and here, keeps a copy of this browser as it was (`KEY + "_before_import"`,
until the next import or 30 days; **Undo the import** beside it puts it back), then merges it as Restore… does: every mark
keeps its newest, and this browser's link and code stay. An older file with keys in it is read without them. Before, the file
replaced everything without asking. **Restore…** and **Put a day back** (`backupRestore`) merge the whole of this browser as it
was back in: the marks (`progressMerge`), Ask Simeon's chats and the cheat sheet (`extrasMerge`, one edited since kept), the
Desk's cards, notes and PDFs the copy hasn't, the settings (`settingsMerge`), the plans deleted here, and the phone link and
recovery code as they are. Before, only the marks came across. **Not saving.** A save the browser refused is tried again on a
later save, at most every 30 seconds (`HEALTH.retry`, `SAVE_RETRY`), and the warning goes once one works; a save that couldn't
be read at load is never written over. `tests/test_sync_safety.js`.

**Before the first plan.** Before a job reads a course (building, updating, flashcards, a summary), both apps say
plainly what that means in one pop-up, **Before Simeon reads your course** (`AITerms.swift`, `aiTermsSheet` in desktop/):
the course goes to Anthropic or OpenAI, training should be off first (**Training off**, below), it isn't the student's to
share, AI can be wrong, and the school's rules are theirs to follow. The button is **I understand, and training is off**
(**I understand** with Ollama). It asks until that's been pressed for this `version` and, away from Ollama, this
assistant. The privacy page's terms say the same (section 4).

**Getting started.** A fresh install opens the Mac app on a walk through Simeon
(`Onboarding.swift`): three short steps, each with one thing to do, and bars at the foot for how far through:
- hello: what he does, in a sentence; Get started
- **What AI do you have access to?**: Claude Code, ChatGPT Codex or Ollama as three tiles, each its app's own icon
  (`Resources/assistants/`, taken from the apps; the name is the tooltip and what VoiceOver reads) over whose plan it goes
  with, whether it's ready, and one button, Install and sign in (`InstallGuide(compact: true)`, the steps and the command
  folded under Other ways) or Sign in. Later skips it. While hello shows, `pickFirst` asks each assistant (the chosen one
  first): one already installed and signed in is picked, and Get started goes past this page to Canvas, which then says
  "Claude Code is ready" with Change; with none ready, the one whose chat app is here is picked (Codex only when the ChatGPT
  app is and Claude's isn't). Once it's ready, the AI terms (`AITerms.points`, the same words as the pop-up) are asked here
  as a card, **I understand, and training is off**: signed in just now, the training switch opens in the browser they
  signed in with. Understood (`AITerms.understood`), it moves on by itself, and the first build has nothing left to ask.
- **Log in to Canvas**: the school, by name (`SchoolPicker`): Stockholm School of Economics to start with, as Simeon starts
  there (`canvasSchool`, its name, a tab and its host, so a name is only shown for the host it was picked for). Change
  searches Canvas's own public list of schools (`canvas.instructure.com/api/v1/accounts/search?name=`, no sign-in, only the
  name typed; on the privacy page), and a school picked fills in `canvasHost`; Type its Canvas address is still there
  (typed down to the host by `OnboardingView.host`). No focus box here: no plan has been picked yet, so there's nothing
  to focus (it's on the build screen, for later plans). Log in to Canvas closes the walk-through on the build screen with
  the Canvas sign-in open on it, and when that export arrives the
  build starts by itself (`buildOnArrival`): no Build my plan to press, though the AI terms are still asked first, and
  without a connected assistant it waits on the overview. A closed sheet or a failed export drops it. Not now goes home.

**Install and sign in, with no Terminal** (November 2026). The button runs the official installer inside Simeon
(`InstallRun.swift`; `install.rs` in desktop/): `curl -fsSL https://claude.ai/install.sh | bash` or Codex's install.sh with
`CODEX_NON_INTERACTIVE=1` (on Windows, PowerShell run hidden: Git or Node.js through winget first, then `install.ps1` or
npm), into ~/.local/bin, no password. Then the sign-in, `claude auth login` or `codex login`, run the same way: it opens the
browser and waits on a localhost port for the student to approve. In place of the button, `InstallProgress` (`installProgress`
in `app.js`, which asks `install_status` every second) shows the installer's latest line, then "Now sign in, in your browser",
with Open the sign-in page again and Stop. Claude's printed sign-in page shows a code to paste back instead of returning by
itself, so once that's been opened Simeon offers a box for the code, written to the sign-in's stdin. `SignInWatch` (`watchSignIn`)
notices when it's done, stops the sign-in and moves on. If either part fails: Try again, What happened (everything it printed),
or Do it in Terminal, the old way (`openInstallInTerminal`, `openSignInInTerminal`; `install_do` "terminal"), which Other ways
still offers to copy. **Set up Ollama** works the same way (`InstallRun.ollamaScript`; `install.rs`'s `ollama_command`):
Codex if it isn't here, Ollama itself from ollama.com (`Ollama-darwin.zip` into /Applications, or ~/Applications when that
can't be written to; curl leaves no quarantine flag, so there's no Gatekeeper prompt; winget on Windows), opened in the
background, then the model that fits, each step a line in `InstallProgress`. The old Terminal script is the fallback
(`openOllamaSetupInTerminal`).

**The course list, nearest exam first** (November 2026). `SIMEON_COURSES` in `mapper.js` also reads each course's calendar
from today on (`nextExams`: ten courses a request, titles as `calendarMd` reads them: exam, tenta, tentamen, resit…) and
sorts the list (`byExam`): nearest exam first, then courses whose term hasn't ended, then the rest. Each course's label
says its exam ("· exam 14 Jan"), the first is picked and the sheet says why, and the export hands the date on
(`CanvasJob.onDone`'s third value; `pickedExam` on Windows): the build's exam date, unless one was already given. Without
one, the build still reads the date from the course as before.

The student's name isn't asked for here (November 2026): the home screen's round Profile button takes it.
Windows has the same three (`obPages`, `welcome` in `app.js`; its Canvas screen asks for the address, and Log in to
Canvas opens it; signing in on the second page moves on, `watchSignIn`; and
`buildOnArrival()` starts the build when the export is done).

How to study with a plan isn't in it any more: the plan's own walkthrough and the home's tips say that once there is one.

**The plan's walkthrough** (`tourSteps`, `tourMaybe`) starts by itself only once: the first plan ever opened on this
copy (`S.tourDone`). Later plans don't start it or ask (November 2026: being asked on every new plan got annoying).
The round **?** beside Options (`#tourBtn`, `tourAgain()`, not on the phone) brings the whole tour back from any page,
as does Settings → Your plans → Show me round.

A copy that already has plans skips it (an update, or the owner's). **Help → Getting Started
with Simeon** brings it back. Keep it in step with the homepage when either changes.

**Ollama, on the student's own computer.** A third choice under Settings → AI connection (`Assistant.ollama`,
`Assistant::Ollama`): Codex run on a local model (`--oss --local-provider ollama`), with no ChatGPT account. Only models
that fit the computer's memory less 3 GB are offered or run (`ollamaBudget`: a 9.6 GB model froze an 8 GB Mac), gpt-oss:20b
where there's 16 GB, else Llama 3.2; a model that can't think is told not to (`model_reasoning_effort="none"`). Codex runs
with its own folder, never signed in (`CODEX_HOME`, `ollamaCodexHome`): a Codex signed in to ChatGPT talks to chatgpt.com
even with a local model (seen), one never signed in talks only to Ollama. Set up Ollama (`openOllamaSetup`,
`ollama_setup_script`) installs Codex and Ollama and pulls a model that fits; `OllamaGuide` says what to expect.
Settings → AI connection calls it the most private choice ("your course stays on this Mac"), and help's `connect`, `training`
and `privacy` articles say why: with Ollama no AI company sees the course, so nothing is used for training. It's offered,
not pushed: Claude and Codex stay first because their plans are better.

**Its room, set every time.** Ollama gives a model 4k tokens unless told otherwise (`OLLAMA_CONTEXT_LENGTH`: 4k under 24 GB of
VRAM), and drops what doesn't fit from the front: a build's prompt lost the procedure itself (review 8 Dec 2026, X1-5). Codex
never passes `num_ctx` (Codex 0.172 has no such word), so every Ollama job Codex runs (Ask, update, flashcards, summary) runs on
a copy of the model with its context written in: `<repo>:<tag>-simeon16k`, made once with `/api/create` (`from` the model,
`parameters.num_ctx`; no weights copied) and never offered in a model list, with `-c model_context_window=N` and
`-c model_auto_compact_token_limit=N×3/4` for Codex (`Assistant.ollamaContext`, `ollama_context` in `desktop/`, the same sum):
the model's own limit (`<arch>.context_length` in `/api/show`'s `model_info`) and half of what the memory has left once the model
and 2 GB are taken, at what its cache costs a token (2 × layers × KV heads × head size × 2 bytes, half for gpt-oss's sliding
window): 64k, 32k or 16k where they fit, else 8k. A stepped build asks Ollama itself, with `options.num_ctx`.

**Said plainly before a build.** With a small model (under 12 GB on disk, about 20B parameters or fewer) or a small computer
(under 32 GB of memory: 31 GiB in the code, `Assistant.ollamaSmall` and `ollama_small_warnings`, because Windows reports a
little less than what's fitted), the build screen and Settings → AI connection say that a plan built this way will have more parts
Simeon couldn't check and take much longer, and that a larger model on a computer with much more memory does better. It's
allowed, never blocked.

**A build in small steps** (`course_context build-steps`, `local/course_context/steps.py`). On Ollama, the model isn't handed
build-subject's 45 KB and left to walk it: Simeon drives, and the model answers one short job at a time, each with only the
material it needs. The apps start the engine as the job (same folder, PATH, fingerprint of Simeon's own files, time limit,
Pause, checkpoint and `verify-plan` after) instead of `codex exec`, and read its `SIMEON STEP n/8` lines as they read an
assistant's. 1, no AI: every file extracted to text, the export recorded. 2: the past papers found by code (check-plan's own
`_export_papers`), each paper's text split into questions where it allows (`split_questions`: "Question 2", "Q2", "Uppgift 2", "Vraag 2",
"2." only when it's the next number, "2.1", "(b)" in lower case so multiple choice stays whole, marks as "(4 marks)", "(4p)" or
"[4]"; a part keeps its question's lead-in), then a job a paper to check and complete that list (`papers.json`), one for the exam's length, one for
the topics. 3, code: papers oldest first however they're dated (2023-01-12, 220825, "hösten 2023"); the mock is the most recent paper (with only one, it's practised instead); with a total time, the oldest
papers are left out first, never the two most recent, each with why. 4: a job a question (its words in the paper, its official
solution's, the topics). 5: a job a question with figures: the arithmetic behind each figure (`{"name", "expr"}`), worked out by
Simeon (`arith.py`: numbers, + − × ÷, powers and a Casio's functions, never the model's code) and found in the answer
(traces.py's own `_find`); a figure typed in, or arithmetic that never uses the question's own figures, isn't a check. That writes
`checks.json`, `traces_raw.json` and a `checks.py` that works them out again. 6: the days by code at the student's hours (2.5 h
by default), sorted by topic, then a job a day for its headings, one for the formula sheet and one for the plan's own words; then
`src/subjects/<id>/` and `versions.py record`. 7: `build_app.py`, `test_subjects.js` and check-plan, one more round for a question
they name (told what they said; one already given its three rounds isn't asked again), then `traces`. 8: the report. Every job's answer is checked by code (the same rules as check-plan and
`test_subjects.js`: figures as the paper prints them, none given away, kinds, 3 to 8 points, no LaTeX, Markdown or solver); one
that fails goes back with the exact list, three rounds at most, then is kept as it is and written to `steps/unchecked.json`, which
`verify-plan` counts in **Built, N things not checked**. **Continue** then passes `--again`: only the jobs that failed are asked
again. Each finished job is saved (`steps/items/<job>--<hash of what it was asked>.json`, written whole or not at all), so a stop at any moment carries on from the last one; Ollama not running, or
the model dying twice in a row, stops the build (exit 3) with the reason. A room under 6k tokens, or a course with no past paper to
build from, is said before anything is asked (exit 4). The model never gets a tool: text in, one JSON object
out, over Ollama's own API on 127.0.0.1, so Codex's sandbox and deny rules have nothing to fence; the fingerprint and time limit
still wrap the whole job. Each job may take 15 minutes (`--step-timeout`; past it, that round is lost), the whole build the app's
limit. **One source of truth:** each job's rules are build-subject's own, the blocks SKILL.md marks `<!-- steps:<name> -->`, read
from it every time; `local/tests/test_steps.py` fails when a block is gone, copied into the engine, or a step's own words grow past
what an 8k model can hold. Not stepped (they need the whole procedure, a bigger model, or more of the course at once): twins,
question types (`labels.json`), methods, Extra checks, Lecture by lecture, the course library, notes and own files, a
reading-heavy course's cards; the report says so. Updates, flashcards and summaries on Ollama still run through Codex as one job,
with their room set. `--runner command` (the prompt on stdin, the reply on stdout or in `{out}`) is how the tests' stand-ins
answer, and how Codex runs it: `codex exec - --sandbox read-only -o {out}` with no tools to use, `--ctx 128000`. **The switch:**
on Ollama a build always steps; on Codex only with the hidden setting `steppedBuildCodex` (Mac, `defaults write`) or
`stepped_build_codex` (Windows' store), off by default; Claude never (`Assistant.steppedBuild`, `Assistant::stepped_build`). The
apps pass `--work` (the checkpoint's folder), `--exam-date`, `--say` (the goal's words and the build notes), `--lang`/`--ui`,
`--hours-per-day`/`--total-hours` (from the goal), the runner, `--again` on a Continue with problems, and `-o`; the time it takes
is learned apart, as "build_steps". With no Ollama model that fits, the build doesn't start and says why. Every Codex job on
Ollama also caps a tool's output at a quarter of the room (`tool_output_token_limit`, at most 6000).

**Training off.** Anthropic and OpenAI train on consumer chats unless the student turns it off (Claude: Settings → Privacy →
Help improve Claude; ChatGPT: Settings → Data controls → Improve the model for everyone). **Before Simeon reads your
course** says so and asks them to turn it off first, once per assistant (`AITerms.ensure`; the Windows app's `aiTermsSheet`).
**Open the setting** opens the company's settings page and leaves the pop-up where it is, so the job waits until **I
understand, and training is off**, or until **Cancel**. The setting can't be seen, so that button is the student's word.
Kept locally only, never counted or sent: `trainingOffConfirmed.<assistant>` (a date). Older copies' `trainingAsked.<assistant>`
is no longer read: someone who pressed Not now is asked once more. Settings → AI connection shows it ("Training: you
turned it off on …" or "Training: not turned off yet", with **How…** to see the pop-up again). Ollama skips it. Check the two paths and links against the
live sites before a release: they've moved before. Help: `training`; the homepage FAQ, Will my course be used to train AI?

**Names out.** Always on (`Names.swift`, `jobs::names_line`). Until November 2026 it was a switch, **Keep names out of my
course**; no student had reason to turn it off, so it went. An older copy's `keepNames` default is no longer read.
- The Canvas export (`mapper.js`; the apps never send `keepNames` in `SIMEON_EXPORT`) writes reply authors as **The lecturer** (anyone in
  `TEACHERS`) or **Student A, B…**, lettered per thread; `course.json` has `teacher_count`, not names; and every name it saw
  goes in `_names.json` at the export's root.
- The engine (`course_context/names.py`) replaces those names (and "Surname, First", and a lecturer's surname alone of four
  letters or more), email addresses, Canvas profile links and an academic title before a name ("Dr Smith", "Prof. Jansen";
  never Mr or Ms, an exam question's characters) in every item's text before any AI stage, then in every text file of the
  vault, and deletes `_names.json`. The course library (`library.py`) and the student's notes (`course_context notes`, no
  list: emails, links and titles) do the same. `--keep-names` on build, notes and library turns it off, for developers only: nothing in the apps passes it.
- Every job's prompt says to name no one (`Names.outLine`, `jobs::NAMES_OUT_LINE`); the two apps' lines are checked against
  each other by `cargo test`.
- Limits: a page kept as a picture isn't edited, and a name the export never saw gets through unless a title is before it.
  A lecturer's surname standing alone stays where it's likely a word (since November 2026): in a compound (Black-Scholes,
  Price–earnings), before a word that makes it a thing (Taylor rule, Berg AB; `names._THING`, three languages), or when the
  course's own text uses it in lower case (`Scrubber(corpus=…)`: price, bond). Their full name, email, profile link and title
  with it always come out.
  Plans built before keep what they say until updated. Tests: `local/tests/test_names.py`. Help: `names`.

**Extra checks** (Advanced, on Build and Update a plan; `BuildRunner.extraChecksLine`, `jobs::EXTRA_CHECKS_LINE`, kept in the
checkpoint for Continue building): the skill's **Extra checks** section, after step 6. A fresh helper solves every question again
from `blind.json` (the questions without their answers) and the differences are settled from the paper; a second reviews the plan
as a strict examiner (`review.md`). Counts in `extra_checks.json` and the report. Codex and Ollama, without a helper tool, do both
as separate passes and say so. Longer, and much more of the student's usage: each helper starts fresh and reads the past papers
again, and runs on the build's model (Opus with Opus). Marked red (see the usage guard, above).

**Lecture by lecture** (Advanced, new, opt-in; `BuildRunner.lecturesLine`, `lectureByLecture`, kept in the checkpoint): the
skill's **Lecture by lecture** section. Each teaching file is read on its own into a card (`cards/`: what it teaches with its slides,
definitions, methods, notation), then `concepts.json` maps the concepts by how the past papers weigh them, and the plan is designed from
the cards and the map; past papers are still read in full. It was meant to use about the same as a plain build, since a long build
stops re-sending everything it read, but its helpers each start fresh: in one measured job they used more than the rest of it
together, so it's marked red as heavy. Mac only for now.

**The course library** (optional, per plan; `local/course_context/library.py`). **Made on a Mac only**: the Windows app has no Make a course library (its build and update send no library line); a plan whose library was made on a Mac still uses it there (`reference`), and a `simeon://library` link says libraries are made in Simeon on a Mac (help's reference-course says so too). **Make a course library**, a checkbox on the
build's Your own files card and on an update's (`courseLibraryRow`, `keepLibrary`), puts `BuildRunner.courseLibraryLine` in the
prompt; an update of a plan that has one always does (`CourseLibrary.exists`); **Only make the course library** sends
`libraryOnlyLine` alone, and the skill leaves the plan as it is (update-subject's Library only). Libraries are made on the Mac only: Windows' `/health` says `reference` only for a plan that has one (`library::any`), and a `simeon://library` link there says libraries are made in Simeon on a Mac. Then, last, the skill's Course
library section: a card for every lecture, seminar and reading (the Lecture by lecture format, kept short; a lecture-by-lecture
build has them already), `concepts.json`, then `course_context library "<export>" --plan <id> --work "<work folder>"` (no AI),
which lists the pictured pages with no description; the assistant looks at each and writes `pictures.json`, and the same line
again takes them in. It writes `src/subjects/<id>/library/` (0600, folder 0700; in `.gitignore`, left out of versions by
`versions.py`'s `LIBRARY`, and never in a shared plan, the phone or the recovery box, which carry the built page only):
`library.json` (every file of the export with its kind and module, its whole text in passages cut at its own pages and slides,
a pictured page's description in its page's place so a search finds a diagram as it finds a slide; the modules; the cards and
concepts, never `papers.json`), `about.json`, `pages/*.jpg` (the visuals stage's picks, its caps: 15 a file, 120 a course; past papers and solutions, by
`course.json`'s kind or their name (`kinds.paper_like`), are pictured in full, up to 200 pages, on top of that and listed first), and
the same as linked notes, so the folder opens as an Obsidian vault: `Course.md`, `Files/` (a note per file: card, pictures and
their descriptions, text by page) and `Concepts/` (a note per concept, linked to every file that teaches or mentions it). A
rebuild keeps the earlier cards, concepts and descriptions for whatever the new work folder doesn't replace, and anything the
student added to the folder, inside `Files/` and `Concepts/` too: only the notes it made last time are replaced (their list is
`.simeon-notes.json`). It's not the page's **Course map** (`vMap`), which draws the plan's own topics. A build's own
companion notes keep the same 400,000 characters a file (`extract.max_chars`); a longer file is cut at a page, never
mid-page, and its note says `truncated: true` and which pages it holds (`extractors.cut_at_unit`). What a build couldn't
read as text (a scan, an old `.ppt`, a `.heic` photo, a file cut short) is listed in the work folder's `_ai/UNREAD.md`
(`vault._write_unread`), which build-subject's step 1 has the assistant open first; plain text is read as it is, and on a
Mac `.doc`, `.rtf` and `.odt` through `textutil`.

**What the export carries** (since October 2026): besides the notes and files, `course.json` (modules in order, each file's module,
dates, SHA-256 and a guessed kind, duplicates and older versions, exams and seminars paired with their solutions, the calendar, the grading, the
teachers), `Calendar.md`, `Grading.md`, each assignment's **Rubric**, and replies by the course's staff marked **(teacher)**. The skills
read them (build-subject step 1); `changes.py` ignores `course.json`'s `exported_at`.

**When something's wrong.** Settings → AI connection has **Check everything** (`Checks.swift`, `checks.rs`): installed, starts,
knows every switch a build gives it, signed in (Ollama: running), the internet reaches the company, a real one-line test question answered, Simeon's Python, room on
the disk, and on Windows Git for Claude Code; each failure says what to do with a button that does it. Where the assistant isn't
found but the Claude or ChatGPT chat app is (`Assistant.chatApp`, `assistant::chat_app`), the install guide says they're different.
The same checks run from the study page: a question that failed in the app (a 5xx: the Ask bubble, the board's chat, the Desk) gets
a **Fix** beside its error (`fixBtn` in `build_app.py`), which POSTs `/fix` (`AskServer`, `server.rs`; `/health` says `fix`).
All fine: the question is asked again by itself (only its own `askAgain`/`bdRetry`/`cvRetry`). Something wrong: the first failing
check, its fix, and its button, which POSTs `/fix/act` and does it in the app, brought forward at Settings → AI connection.
Before any of that, an ask that came back empty or wouldn't start finds the assistant afresh and asks once more
(`AskServer.worthAgain`, and the same in `server.rs`'s `ask`): a copy updated or moved since it was found.
A job that stops on a known problem (no internet, the service busy, disk full, Git missing, a file it couldn't open, Ollama not
running) says what to do above what it said (`BuildRunner.fixFor`, `assistant::fix_for`). Codex's sandbox refusing a build before it has written anything ("This session is read-only, and policy rejected …", `Assistant.sandboxBlocked`; it happened on a Mac's first build, and the same job again went through) starts the job again by itself, once, on the Mac (`BuildRunner.wroteSince`: no subject folder changed since it started); on Windows a build runs without Codex's sandbox at all, as Claude Code does there. Everything a job's assistant says,
its command first, goes to `job.log` beside the backups (`JobLog` in `BuildRunner.swift`, `jobs.rs`), started again with each
job: the window keeps only the last lines, and none once closed, so a job that went wrong on another computer can still say why.
On the page, an error while the first screen draws (an odd saved value, a plan the page can't read) never leaves the start-up cover over a blank page: the cover lifts and a card says Simeon couldn't open properly, with **Export progress** and **Try again** (`bootFail`).

**Codex and a ChatGPT plan's limits.** An agent sends its whole conversation again at every step, so a long
build pays for what it has read many times over (a test build grew to 220k tokens and sent 6 million, half of it command
output, a quarter what it wrote, 15% pictures). So Codex jobs are summed up past 160k tokens (a safety net near the end of a big course, not mid-build, where it could
lose detail) and keep at most 6k of a
command's output (`Assistant.codexCompactAt`, `codexOutputCap`, `-c` settings), and are told to read in parts and keep the
detail in the work folder's files (`codexLightLine`). Claude Code jobs are unchanged.

**The three apps.** Every release carries all three, made and published by **`tools/release/release.sh <notes.md>`**
(`--mac-only` keeps Windows as it is, carrying its files over; `--windows-only` then builds Windows into that same
release, its files replaced and its notes added to the release's), which checks every file downloads before it says done:

| App | Built by | Files | Updates itself from |
|---|---|---|---|
| Mac, Apple silicon (M1 on) | `make_distributable.py --zip` (`build.sh`) | `Simeon.zip` + `.sig`, `Simeon.dmg` | `Simeon.zip` (`Updates.zipName`) |
| Mac, Intel (2018 on, macOS 14) | the same run (`make_intel`, `SIMEON_ARCH=x86_64`) | `Simeon-Intel.zip` + `.sig`, `Simeon-Intel.dmg` | `Simeon-Intel.zip` |
| Windows (beta) | GitHub Actions (`desktop.yml`), signed on the Mac (`sign_windows.sh`) | `Simeon_<tag without v>_x64-setup.exe` + `.sig`, `latest.json`, `Simeon-Windows-Setup.exe` | `latest.json` (Tauri's updater) |

The install line (`site/install.sh`) picks the Mac zip from the hardware; the homepage links both disk images and the Windows
installer. It installs one release, not `releases/latest`: `PIN_TAG`, with each zip's SHA-256 (`PIN_SHA256_ARM`,
`PIN_SHA256_INTEL`), which `release.sh` writes and commits once GitHub's digest of each zip agrees with the one made here. The
download is checked before anything is unzipped (`shasum -a 256`; a mismatch stops with nothing installed, and Terminal says
"✓ Checked: this is the Simeon getsimeon.com released." when it matches). Until that commit is pushed, the line still installs the
release before, checked. With `SIMEON_ZIP_URL` set (the Mac app's update, which has checked the zip's signature already; the
disk image's own zip; the tests) it checks only a `SIMEON_ZIP_SHA256` it's given. The homepage's install box says so in plain
words ("Checks he's the real Simeon before installing anything. No password."), and its *Read it first* opens help's
`install-line` article (what the line does, step by step), which links the script itself. The counts say which app (`p`: `mac`, `mac-intel`, `win`). The study page, skills and engine are the same in all three.
Windows's version is the updater's (`release_json.py`: v2026.10.28 is 2026.1028.0, so releases stay in order), but the student
sees the tag: the installer is named with it and Settings shows it (`updates::shown`).

**A tab from before an update.** The page carries when it was built (`PAGE_BUILT`), and the app's `/health` says when its
`Simeon.html` was last written and where (`page`, `pagePath`: `AskServer.pageOnDisk`, the desktop app's `page_at`), only to a request with the page's key: the path holds
the account name, and `/health` answers any origin, so without the key it says neither, nor hands out its one-time flags (review I-5). A tab of that
same file built 30 s or more before it (`pageIsNewer`) is out of date: checked 20 s after opening, on every visibility change and
every 5 minutes (`pageCheck`). Put away, it reloads by itself unless something's typed (`pageTyped`) or a question's timer is
running (`pageBusy`); otherwise a bar asks (`pageBar`), and **Reload** saves first. Progress is saved as it's made, so a reload
loses none of it. Another copy of Simeon elsewhere on disk is never this one. `tests/test_recover.js`.

**Signing.** macOS remembers what a student allowed (Calendar, Documents and the rest) against the app's code signature. An
ad-hoc signature is only the exact bytes, so each update was a new app and asked again. So both Macs' apps are signed with one
self-signed certificate, **Simeon Release Signing**, the same for every release: no Developer ID, but an update satisfies the
last one's designated requirement (`identifier … and certificate root = H"…"`), and macOS asks once. `local/mac-app/make-signing-cert.sh
"Simeon Release Signing"` made it, once, in the release Mac's login keychain, with a password-protected backup. `make_distributable.py` builds with `SIMEON_RELEASE_SIGNING=1`,
and `build.sh` then stops without it and checks the signature; `release.sh` checks for it before building and checks both zips'
apps after. Like the release key, it's never replaced: a new one makes every student's Mac ask once more. On a Mac that has it,
test builds are signed with it too, so the test build and the installed copy are one app to macOS. The disk image's small
installer app stays ad-hoc: it asks for nothing.

**Releases and updates.** `make_distributable.py --zip` builds `~/Desktop/Simeon Releases/Simeon.zip` (and `Simeon.dmg`, below) and
writes `RELEASE` into it: the tag to publish it under on GitHub (`v2026.10.01`, `.2` for a
second that day, worked out from the releases already there), printed at the end. The Mac app
(`Updates.swift`) compares its `RELEASE` with GitHub's latest release, when it opens, whenever it comes to the front and
every 15 minutes while open, and updates itself without asking (`Updates.ask` is false: no Update now button, no What's new
window after): on quitting (not reopened), or after 10 minutes in the background with nothing running (`Updates.quietAfter`;
reopened behind the other windows, `SIMEON_OPEN_QUIET`), with `Updates.installQuietly` (the install command in the background;
Terminal is the fallback if it stops). Updates aren't optional: the check can't be switched off. Simeon → Check for Updates…
and Settings still show what's new, on request. Set `Updates.ask` to true to bring the button and the window back. Installing to
~/Simeon also moves older copies of the app to the Trash (never one in a git checkout, or a Simeon
folder with plans in it, which it names instead; one it can't move is named and left, and never stops the update), and the
~/Applications shortcut carries a version. **What an install or update touches.** `install.sh` updates a folder only if it is
recognisably Simeon (`is_simeon`: `local/mac-app` and `src/build_app.py` or `VERSION`); anything else called ~/Simeon is left
exactly as it is and the install stops before downloading, saying so (an empty one, only Finder's `.DS_Store`, is used). It
never runs `rsync --delete`: each install writes `.simeon-files`, the list of every file the release unpacked, and an update
deletes only files on the old list that the new release lacks. Anything else (a student's own file, even in `_template`) stays
where it is, and it says how many; plans, `Simeon.html`, `local/.venv` and caches are never looked at. A Simeon from before
the list existed has what it can't tell apart moved to the Trash, in one "Simeon update <date>" folder, never deleted.
On Windows the app updates ~/Simeon itself (`setup.rs`, `put_in`) by the same rules and the same `.simeon-files`, with the
Recycle Bin for the Trash. It puts a release in only when it is newer than `RELEASE` (never back to an older one), waits
for no job to be running and holds off a new one while the files go in (`PUTTING_IN`), stops at the first file that won't
unpack or copy, and writes `RELEASE` last: a copy that stopped partway keeps the old tag, so the next check tries again.
If an update stops after closing Simeon, the script's EXIT trap says it stopped (with the line) and opens him again
(`open -g`, unless `SIMEON_NO_OPEN`). `tests/test_install.js` runs all of it in a home folder of its own. A copy without
`RELEASE` (the repo's) never offers one. **Signed releases.** Every `Simeon.zip` is signed on the owner's Mac with the release key (Ed25519, only in the
login Keychain, "Simeon release key"; `tools/release/release_key.mjs`, which `make_distributable.py --zip` runs and
which writes `Simeon.zip.sig` beside it). What's signed is `Simeon.zip|<tag>|<SHA-256>`. The Mac app downloads a newer
release's zip and `.sig`, checks them (`ReleaseSignature.swift`, `Updates.prepare`) and runs the install script from
inside the checked zip, never the website's; the Windows app checks the zip before setting up or refreshing the Simeon
folder (`setup::signed`). What that does and doesn't protect: an *installed* copy only accepts a release signed with this
key, so someone who got into the GitHub or Vercel account couldn't push their code to it through an update. A *first*
install trusts GitHub and getsimeon.com (Vercel). The curl line (and re-running it in Terminal) checks the zip against the
SHA-256 pinned in `install.sh`, so a zip changed on GitHub alone isn't installed; but `install.sh` itself comes from Vercel,
so someone in that account could change the check with it (the Mac's own LibreSSL can't verify Ed25519, so the line can't
check the signature). The disk image downloaded from the homepage is checked by neither. The Windows installer is
built on GitHub's runners from the private repository and signed on the Mac without being inspected, so push access to that
repository or a compromised GitHub action could get a validly signed Windows update. `ReleaseSignature.valid` is tested
(`local/mac-app/tests/test_build_runner.swift`, with keys made in the test and a signature from `release_key.mjs`). A release without `Simeon.zip.sig` isn't offered. The Windows installer is built unsigned on
GitHub and signed for its updater on the Mac (`tools/release/sign_windows.sh`, with `~/.tauri/simeon.key` and its
password from the Keychain), so no signing key is ever on GitHub. The public key is `tools/release/simeon-release.pub`,
built into both apps: never make a new one (every installed copy trusts this one). **release.sh's guards.** Before building it
runs the fast suites and stops on a failure (`SIMEON_SKIP_TESTS=1` skips them). Every release that builds the Macs carries the
previous release's Windows files over (a full one too, until its own are signed), so `releases/latest` never lacks the
homepage's Windows download or `latest.json` while Windows builds or if its build fails; the new files then replace them
(`--clobber`, then the older installer is deleted). It waits for the run its own dispatch started (the first created after it),
never just the latest, and `sign_windows.sh` signs only `Simeon_<tag without v>_x64-setup.exe`, the same file as
`Simeon-Windows-Setup.exe`, so an older run's installer can't go out as this release. Write release notes with one line per paragraph:
GitHub and the app both show a hand-wrapped line as broken. Each release's notes also go at the top of `CHANGELOG.md`, under its tag and date.

**The open source.** The apps' source is at github.com/samueltruscott/getsimeon, under the AGPL-3.0, updated with each release.
`tools/opensource/make_public.py` makes it in `public-draft/` from the last commit: the clean copy (`make_distributable.py`) and
`desktop/`, with the files in `tools/opensource/files/` on top, and it stops on a plan, a key or a personal detail.
The private parts are taken out in `make_distributable.py` itself (`clean_private`, `PRIVATE_TESTS`), so the released zip
students download carries no more than the open source: no film skill or `launch.json`, no suites for the server, site or
extension, CLAUDE.md without the films and releasing, no paths into the owner's private folder, and a `deploy.json` that doesn't name the
demo's course or the real names it hides. The copy is checked (`problems`: plans, course files, keys, personal details)
before it's zipped, and `tests/test_public.py` makes one and checks each of these.
A new folder is private until it's listed: only what's on `PUBLIC` in `src/make_distributable.py` goes in the released zip or the
open source (the Windows app's folders are `ADD` in `make_public.py`), and a run says what it kept private for not being there.
A new folder the app needs has to be added to it; `tests/test_public.py` checks the list.
The logo at the top of its README is `tools/opensource/make_logo.py`'s, one for GitHub's light mode and one for dark.
`tools/opensource/publish.py` pushes its files as one commit on top of what's there, with GitHub's no-reply address; `release.sh`
runs it just before it makes the release. The website, its server, the extension and the brand aren't in it. Issues and pull
requests are off: bugs go to bug@getsimeon.com. The homepage says so under Yours, links it in the footer (Source
code), and under Install Simeon suggests giving your AI the link to check it for anything malicious; help's `open-source` article says what's there and what isn't.

**All updates.** Simeon → All Updates… (under Check for Updates), and All updates beside Check now in Settings → General: every
entry of the Simeon folder's `CHANGELOG.md`, newest first, searchable, with the installed tag's entry pinned first as "v2026.10.20.3 (Installed)", notes and all, while nothing is
searched for (a search lists every match, with You have this on the installed tag) (`Changelog.swift`). release.sh puts a release's notes
into `CHANGELOG.md` before it builds (`SIMEON_TAG`), so each zip carries its own; a copy whose changelog lacks them (v2026.10.20.3 and before)
takes them from its release on GitHub. Read
on the Mac, so it works offline. The changelog holds every release's notes (release.sh adds each at the top) and, at the end, the weeks
before releases summed up.

**Intel Macs.** Each release also has `Simeon-Intel.zip` (+ `.sig`) and `Simeon-Intel.dmg`: the same Simeon with the app
and its Python built for Intel (macOS 14, so about 2018 on). `make_distributable.py --zip` makes them (`make_intel`) when the
Intel python-build-standalone is in `~/.local/share/uv/python/cpython-3.13.5-macos-x86_64-none`; `SIMEON_ARCH=x86_64` builds
it (`build.sh`, `bundle-python.sh`, which fetches the Intel wheels of the same pins with this Mac's Python, into
`.python-x86_64`). `site/install.sh` picks the zip from the hardware (`hw.optional.arm64`, not uname, which Rosetta changes) and
`Updates.zipName` the same way (`sysctlbyname`), so the Intel copy on an Apple silicon Mac (a hand download, run under
Rosetta, which macOS 28 drops: macOS 27 warns "App Update Required") updates to `Simeon.zip` at the next release. The signed message is still "Simeon.zip|tag|sha", so both apps' checks
hold. Upload all three with every release. The Intel app is built where the Apple-silicon one was, so `make_intel` moves that one
aside first and puts it back after: left there (until December 2026), the release folder's own copy, the owner's Desktop Simeon, ran
under Rosetta after every release, and crashed there.

**The disk image.** `Simeon.dmg` (attached to each release beside the zip; the homepage's download) opens to the familiar
window: Simeon, an arrow, Applications (`make_dmg`, laid out by dmgbuild in `.simeon-tmp/dmgvenv`, background
`local/mac-app/dmg/background.html`). Its Simeon.app (`com.getsimeon.dmg`) is a way in, `local/mac-app/dmg/launcher.sh`:
the first time it sets ~/Simeon up from the zip it carries with `install.sh` (`SIMEON_FROM_DMG`), then opens him; after
that it just opens him, so updates never break it. After the first setup it asks once whether to keep Simeon in the
Dock (the real app in ~/Simeon, so there's one squirrel there, not two). `install.sh` makes no ~/Applications shortcut
beside it, and registers the real app with Spotlight and Launchpad straight away. (The tests install with `SIMEON_NO_REGISTER=1`, which `register()` in `install.sh` takes as leave macOS alone: they install into a folder that's gone a moment later.)

**Anonymous counts.** Only if the student says yes (asked once, at the top of the Mac app's home screen,
`countsCard`; Settings → Privacy after that, in both apps), the Mac app sends anonymous totals (`Counts.swift`): a Mac opened
Simeon today/this week/this month (with the assistant, language, macOS and release), the first steps (walk-through,
connected, first plan, held on the Mac until the answer and forgotten on a no), each job's start, end (rough duration)
or stop (why), features used (at most once a day each), app updates (plans shared and added are no longer sent: sharing went in October 2026, and `count.js` still takes them only from older copies). Never an ID, a name, a
course, a plan or progress; only the apps send (the Mac's and, the same way, Windows'; not the study page, the phone or shared files), and never a copy
without RELEASE. `api/count.js` turns away anything not on its lists and keeps only totals by day, in Redis (Upstash,
from Vercel's Storage tab), one HINCRBY each. A day takes 20,000 counts from the apps (`PER_DAY`) and 5,000 poster scans (`QR_PER_DAY`, `api/qr.js`), each counted apart so neither uses up the other's; and past 1,500 different entries in a day (`FIELDS_PER_DAY`) it keeps counting the plain names and leaves the categories out, so made-up versions or poster codes can't fill the database; a day past its cap is remembered by the function (`OVER`), so a loop on `/api/count` or `/qr` then costs the shared Redis no command at all; `site/install.sh` counts new installs only, for the install command and the disk image alike (its launcher runs that script). `python3 site/stats.py`
reads them, with a table by calendar week: `open_week` is sent once per calendar week, so only inside one is its sum a count of computers. Once a week (on the first open of a new week) each app also sends `active_week` with the app (`p`), assistant (`a`) and a band `d` for how many days of the week just ended it was opened (`1`, `2-3`, `4-7`; kept as a list of dates on the computer, never sent), and `open_week`/`open_month` carry `p` and `a`: those are distinct computers, where `open` is a computer-day. "Somewhat active" is `d=2-3` or more. Any new count goes on the privacy page's list (three languages) and in help's `counts` article.

**Readings.** A course built on articles (an exam on 40 of them) is too much for one build to hold at once. Step 1 of
/build-subject runs `python -m course_context readings` (`local/course_context/readings.py`, no AI), which finds the
articles and says whether the course is reading-heavy; if it is, the build reads them an article at a time (a batch each to
a helper, Task/Agent, when it can), writes a card for each, then designs from the cards: themes as topics, a day per theme,
reviews of earlier cards, and open questions (`open=True`: the model answer is one strong answer, the points what a strong
answer covers; Simeon marks typed or photographed answers crediting any equally sound argument). The plan's `readings`
give the study page a **Readings** page (`vReadings`: by theme, search, not read / read / can explain it in `CS().rd`, which
syncs like marks), a page per reading (`vReading`), each day's readings, readings on the Course map and in Ask Simeon's
brief, and on the phone a Readings tab. `src/subjects/README.md` (Readings) has the fields; `_template/readings.py` is an example.

**The demo.** getsimeon.com/demo (`site/app.html`, built by `build_site.py` with `build_app.py --demo` from the plans
`src/deploy.json` names) looks lived in, in that build only (`__DEMO__`, `DEMO_DONE`). Its plan's exam is always a few weeks
from today, on a weekday, with the plan's own line about the exam (`c.exam`) saying the same day, so the streak, the goal
and Today's strip shows. A first visit with nothing saved (`S.demoSeeded`) is given a week behind it: the plan's first six
days marked over the last seven dates (one day off, which the streak lets off) and one of the seventh's marked earlier today (a
quarter of an hour on it, so today's goal is begun), mixed marks so Progress has topics on both sides
of 70%, most of them timed a little slower than exam pace, as the goal the fewest whole hours a day the plan fits in (`goalRun`, so it never says Doesn't fit; two as it stands) and some focus blocks; counted as
exported, so it asks for no backup, and a day fixed as today on an earlier visit that day is let go (it would now be a finished
one). A visitor with saves of their own is left alone. **miniSimeon** is there too (`miniPaint`, demo build only), on the window's edge since a page can't
reach the screen's: the Windows app's (`desktop/ui/minisimeon.*`) look and sizes, pitch black with today's ring on the tab, a click
opening it on a spring into today's card (the hello with the streak, your goal's ring, a row per plan opening its day, Open
Simeon, Ask Simeon, ⋯ with Move to the left and Hide for the visit) and a line that the real one sits over every app, with Get
Simeon. He starts on the left (the phone has the right) and opens by himself once, three seconds after the home screen shows
(`miniAuto`), going back to his tab when a plan opens. **Ask Simeon** turns the buttons into a line to type in, with three suggestions, and the card grows to its full height
(`miniBar`, `miniFit`): the demo has no assistant, so it answers the plain requests as the app's `HomeChat.quick` does (`miniQuick`:
today, a day by number, progress with the weakest topic, the formula sheet, the Desk, the course map, flashcards, a topic by name),
each with a button to its page, and says it's a demo for the rest, with Get Simeon. × or Escape goes back to the buttons.
Dragged, it goes to the nearer side at the height let go (`S.mini`). Not on a phone (under 700 px), nor while a timed
question, a focus block or the mock runs.
**The phone** floats over the demo too, as a video does in picture in picture (`dpMake`, demo build only): an iPhone at its own
size (393 × 852, scaled down only to fit the window's height), with the Dynamic Island, a status bar with the time and a home
bar, and under it a label, Simeon on your iPad & phone. Its screen is the phone page itself: the demo again at `?phone` in a frame
(`DEMO_PHONE`, so `PHONE` there), given an iPhone's safe areas as `--sat`/`--sab`, under its own key (`simeon_demophone_v1`,
never a real phone's `simeon_phone_v1` on the same site), seeded with the same week. Marks made on either show on the other
(`demoPair`: each saves its progress as `simeon_demo_pair`, the other merges it, newest mark winning, as the real phone syncs),
and it turns light or dark with the page. It starts on the right, below the page's corner. Dragged by its frame or label, it goes to the nearer side at the height let go,
clear of miniSimeon's tab; thrown more than a third past an edge, or with the label's big Hide button, it tucks in there with 44 px still showing, and a
click or a drag brings it back (`S.dphone`). Not under 700 px: there the demo **is** the phone page, full screen (`DEMO_PHONE`
without `DEMO_FRAME`, decided as the page loads), with the top bar and the pill of tabs, under the same key and given the same week,
the phone's own safe areas (`viewport-fit=cover`, on the demo build too) and nothing that's only for the frame (its fixed safe areas,
hidden scroll bars, the theme sent from the page round it), since the Mac's layout squeezed onto a phone looked wrong.
**The walkthrough** isn't started in the demo, only offered: the first time a plan opens, a card at the foot of the page asks
Want a walkthrough?, with No thanks and Show me round, and nothing dimmed or held up (`TOUR.soft`). `tests/test_demo.js`.
Its phone (`dpMake`) sits beside the page only in a window wide enough for it (`DP_ROOM`, 1680); anywhere narrower it starts tucked at the side, and its page loads only when it's first brought out (`dpLoad`). On a touch screen there's none. miniSimeon opens by himself only in such a wide window, without taking the keyboard; in a narrower one his tab waves instead (`miniAuto`, `#mini.hello`). On the left his tab rests against the sidebar's edge rather than over its icons (`miniInset`, followed again when the sidebar folds), and the phone tucked on his side keeps clear of it; his card still opens from the window's edge. Ask Simeon's suggestion chips are answered by miniSimeon (`chatIdea`), since the demo's chat can't reach a Mac.

**Help.** getsimeon.com/help (`site/help.py`, built by `build_site.py` into `site/help.html`) explains every feature,
in sections, with search and a link to each article (`#<id>`). It's opened from the Mac app's Help menu (⌘?) and home
screen foot, the study page's Settings, and the phone's More, each in its own language: Swedish and Dutch are
`site/help_sv.py` and `help_nl.py` (/sv/help, /nl/help), the same article ids. **When a feature changes, change its
article too, in all three.**

**Flashcards** are optional, per subject: a `flashcards.json` in its folder, made with the
**`/make-flashcards`** skill (`.claude/skills/make-flashcards/SKILL.md`) — from the plan, or
from the course export, for chosen topics and the student's own instructions. They give
the plan a Flashcards page and an export to Anki. `test_subjects.js` checks them too.
On the phone the page is its own (`cardsPhone`): the topic a menu, the round a bar with Still learning and Know counts, one
card filling the screen (tap to turn it over), and two big buttons pinned above the tab bar (`.fpBtns`): Show answer, then
Still learning and Know it. Swiping the card grades it (`fpSwipe`: right Know it, left Still learning; it leans and stamps as
it goes, `fpGrade` throws it off). Two answers, not Anki's four: Simeon keeps known or not, and the ones not known come
round first, so Again, Hard, Good and Easy would do what two do.
**Spaced repetition** (`ctx.srs`, `srsMode`) is the third way through, beside marking them and Just practise, and only one
is on at a time. Its round (`srsQueue`) is today's cards: those due (or due in the next 20 minutes, as Anki), soonest first,
then new ones in the deck's order, 20 a day counted by each card's `first` date (`srsMoreNew` adds 20 more). The scheduler is
FSRS-6 by the open-spaced-repetition project, the one Anki uses, written from its published formulas with its default
parameters (`FSRS_W`, `fsrsNext`), not taken from Anki's code: Anki is AGPL, FSRS's formulas and its MIT reference code are not.
Still two grades, Again (1) and Good (3): Again brings the card back ten minutes on, in the same sitting; Good sets it due at the
start of the day its interval ends (90% retention, so the interval is the stability), never later than the day before the
exam (`srsDue`). The buttons say when each would bring it back (`srsWhen`). The schedule is kept beside `k`, `n` and `t` in
`CS().cards[id]` (`s`, `d`, `last`, `due`, `first`), so it syncs with the rest under the same key; marking a card in the other
mode keeps it. The page and help credit FSRS and Anki. `tests/test_srs.js` checks the formulas and the mode.
**Just practise** (`ctx.free`, `cardMode`) is the other way through: the filtered cards shuffled, and when they run out
shuffled again (`cardNext`, never the same card twice in a row), with no end and no grades, so nothing in `CS().cards`
changes. Next and Back (→ and ←, Space to turn over then on) and a count of the cards seen; on the phone
(`cardsPhoneFree`) Skip or Show answer, then Next, and a swipe either way is on to the next.

**A summary, for the day before.** Optional, per subject, as flashcards are: a `summary.json` in its folder, made with
the **`/make-summary`** skill (`.claude/skills/make-summary/SKILL.md`) from the plan or the course export, and loaded by
`_with_summary` (format in `src/subjects/README.md`, under **A summary**). It is the whole course in its own order, read in
an evening: each topic's gist, 2–8 points, formulas, `methods` (a question type the papers ask and how to answer it) and
`traps`, with 1–5 lines to remember at the top (`top`) and, optionally, what to do the day before (`lastDay`).
`test_subjects.js` holds it to the lengths and checks the page shows every topic. A topic's `tag` is the plan's own topic key,
so the **Summary** page (`vSummary`) can put the ones the student's self-marks are under 70% on first (`summaryWeak`), each
with Practise it; the page prints (the sidebar and buttons left off, `.smNoPrint`). On the day before the exam, and on the day,
Today opens with a card (`dayBeforeCard`, from `examDateOf`): Read the summary, or, without one, Make a summary.
**Anything to focus on?** is optional and in the student's own words, as a build's focus is: in the Mac app it's the third
of four steps (plan, what from, focus, overview: `SummaryStep`, `summaryScreen`, on a runner of its own, `digest`, job
`summary`), passed on as `From the student:` (`Flashcards.summaryPrompt`, `jobs::summary_prompt` on Windows); on the page,
**Add something to focus on** opens a box and **Make a summary in the Simeon app** sends it with the plan
(`simeon://summary?plan=<id>&focus=<text>`, `openSummaryMaker`), opening the app on that step with the words in it. It
never leaves a topic out: it says where the words go. Made in the app, so not on the phone or the demo
(`summaryMakeable`); a recovery code carries it back (`OWN_FILES`). Counted as `summary_start`, `_done`, `_fail`.

**Windows (and one app for both).** `desktop/` is the Simeon app rebuilt with Tauri (Rust core, web screens),
so it runs on Windows as well as macOS: the plan is a private note,
where it's got to is `desktop/README.md`, and what to try on a real Windows is `desktop/WINDOWS.md`. It is the app
students get on Windows (since v2026.10.15.2); the Swift app stays the Mac's. Windows has the Mac's Desk (`desk.rs`, documents by `deskpdf.py`), a plan's versions (`versions.rs`, All versions on Update a plan's first card, saved first as on a Mac), a notification when a job's done, the low-battery line on the job's bar, Simeon runs (`ui/run-game.html`, `make_ui_assets.py`'s copy of the game, in `#gamebar` so the bar redrawing never restarts a run), All updates and What's new once after an update (from the Simeon folder's CHANGELOG.md), Show Simeon's folder and Email Simeon in Do more, and the tray's whole menu with today's plans (`tray_today`, from the window's `MiniLogic`). Its installer brings Python as well as Node.js. Every command has to be listed in `build.rs` and allowed in `capabilities/default.json`, or it compiles and is refused when run. Its Ask Simeon prompts are AskServer.swift's words, and
`cargo test` (in `desktop/src-tauri`) fails when one side changes without the other: change both.

**Simeon in Claude (the MCP server).** `simeon-mcp` (`local/mac-app/MCP/main.swift`, built by `build.sh` beside the app
in `Contents/MacOS`) is a Model Context Protocol server: the student's own Claude Desktop, Claude Code or Codex starts it
and talks to it over stdin and stdout, so no port opens. It only reads what Simeon already keeps on the Mac:
`plans.json` (every plan as plain text, written beside the page key by `build_app.py`'s `_plans_json` whenever the
student's own page is built, 0600; never for a shared copy, the phone or the demo, nor from a git worktree without its own `SIMEON_DATA_DIR` (`_worktree`: its `.git` is a file; it doesn't make a page key there either; `tests/test_worktree_build.py`)), the page's latest progress backup
(`Backups/Progress/Latest.json`: only marks, days left out and a moved exam are read, never the recovery code) and
`today.json` (the day each plan is on, as the page worked it out; `every` has all plans in play, not only the home
screen's). Its tools: `my_plans`, `today`, `quiz_me` (a question **without** its model answer or marking points),
`reveal` (them, once the student has tried), `save_mark`, `weakest_topics`, `formula_sheet`, `open_in_simeon` (a `#/<plan>/<page>`
link). **The one thing it writes is a mark** (`save_mark`: the numbers of the marking points the student got, as `reveal`
lists them, and their answer if typed): a file each in `Marks/` in the data folder (0600, named by its id, with the plan, the
question, `hits`, `at` and `via`: Claude, Codex or ChatGPT, from initialize's `clientInfo`), so the server writing one and the
app taking another never meet. simeon-mcp counts the ones waiting at once (`Progress.takeQueued`, newest `at` winning). The app
hands them to the student's own page (`ChatMarks.swift`: `/health`'s `marks`, `GET /marks`, `POST /marks` with the ids taken,
page key required; a file that isn't a mark is let go); the page (`chatMarksTake`, as it opens and whenever it comes back into
view) keeps only a question it has with as many points, takes them through `progressMerge` as another device's marks are
(newest mark wins), and tells the app which it took: those it merged, and those that can never apply (not a mark, a plan deleted here, a month old). A mark for a plan or question this page doesn't have (a tab from before an update) stays in the app for a page that has it. The question shows **marked in Claude**. The tool's annotation
says it writes (`readOnlyHint` false); every other tool's says it only reads. **The course itself, optional and off until turned on:** under the switch, **Let them read your course too**
(`SimeonInClaudeCard`, `SimeonInClaude.setCourseLibrary`) writes `course-tools.on` in the data folder, and simeon-mcp then
offers six more tools over the plans' **course libraries** (see The course library; without the file it lists only the eight
above, and its instructions don't mention them). Off takes the tools away; the libraries stay with their plans, for Ask Simeon.
The tools (`MCP/CourseLibrary.swift`, reading through `Sources/CourseIndex.swift`, a link in `MCP/` so both targets compile the
one file): `course_overview`, `course_files`, `search_course` (BM25 over the passages, cited by file and page; **solutions
files left out** unless `include_solutions`, so a search on a quiz's topic can't give the answer away), `read_course` (a file
from a page on, its card first), `course_concept` (the concept's entry, the cards' definitions, and passages that mention it)
and `look_at_page` (a pictured page's JPEG as an MCP image, `takeCourseImages`, with what the build saw on it). The libraries
are found beside the page `plans.json` names (`simeonRoot`); a plan without one gets a line on how to make one. What the assistants are told stays English; a plan's own text is never translated. The app rebuilds a page that
has no `plans.json` yet, once (`pageKeyCheck`). For Claude Desktop, `build.sh` also makes `build/Simeon.mcpb`
(`local/mac-app/mcpb/make_mcpb.py`): a Desktop Extension (MCPB manifest 0.3, a binary server, macOS only) with the
white-tile icon (`Resources/MCPIcon.png`, from `src/make_icon.py`), so Simeon sits in Claude's list of connectors with
his face; its tool list is asked of the built server, so it can't drift. `npx @anthropic-ai/mcpb validate` passes it.
Double-clicked, Claude Desktop installs it. Claude Desktop runs the copy of
simeon-mcp packed into the `.mcpb` when it was installed, which no update reaches, so each copy **hands over** as it starts:
the app writes where its own simeon-mcp is into `simeon-mcp.path` in the data folder (`SimeonInClaude.pointAtServer`, on
install and every `inClaudeRefresh`; removed when turned off), and a simeon-mcp that isn't that one `execv`s it
(`SIMEON_MCP_HANDOFF` stops a loop; if it can't, it answers itself). An extension installed before this (v2026.10.21) has
the old copy and no handover, so it needs Add to Claude once more. The skill that goes with it, `local/mac-app/MCP/SKILL.md` (when to reach
for Simeon even unnamed, how to run a quiz and mark it point by point, the guardrails), goes into the app as
`Resources/simeon-skill/SKILL.md`, for the Settings button to copy into `~/.agents/skills/simeon` (Codex) and
`~/.claude/skills/simeon` (Claude Code), as Goldfish does; `test_mcp.py` checks it names every tool. **Settings → AI connection → Use Simeon inside Claude and Codex** (`SimeonInClaude.swift`, its card
`SimeonInClaudeCard.swift`; off until turned on) sets it all up: `claude mcp add --scope user` and `codex mcp add` when
those commands are there, else the same entries written into `~/.claude.json` and `~/.codex/config.toml` (the rest of
each file untouched); the skill into `~/.claude/skills/simeon` and `~/.agents/skills/simeon` for whichever assistant
the Mac has; for Claude's own app, **Add to Claude** opens the `Simeon.mcpb` the app carries (the student presses
Install) and **Show the skill** puts `Simeon skill.zip` in Application Support → Simeon (not Downloads: see **Documents, Downloads and Desktop**) and shows it in Finder, to upload under Settings → Capabilities → Skills
(`build.sh` makes both). Off takes out the entries and our skill folders (never a `simeon` skill that isn't ours); the
Claude app's extension is removed there. While it's on, each launch points the entries at this copy again and brings
the skill up to date (`inClaudeRefresh`). Help's `in-claude` article and a bullet under The Simeon app on the privacy
page, in three languages. `tests/test_in_claude.swift` (in `run.sh`) runs on and off in a home of its own. Next, from the plan
(a private note): one-click setup in Settings, help and privacy, then marking from the
chat. `local/mac-app/tests/test_mcp.py` (in `run.sh`) runs the real server against the template plan.
