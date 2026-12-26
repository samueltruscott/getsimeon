# Changelog

What changed in each release of Simeon, newest first: the notes as published on GitHub (samueltruscott/getsimeon).
From v2026.10.13.5 on, each release's notes; before that, Simeon wasn't released on GitHub yet, so the weeks before are summed up at the end.

## v2026.12.26 (26 December 2026)

**Getting started is one screen, two steps.** On the Mac and on Windows, connect your AI and turn training off, then log in to Canvas and choose your course. Press Build my plan and Simeon gets the course and starts building by himself. Your name, your hours and your exam season can wait until you come back.

**Add a plan you have to your exam season.** When you set up This exam season in the app, any plan that isn't on it yet is listed there, including the one Simeon has just built. Press Add and it's on, with its exam date if it has one.

**While your first plan is being built, the home screen says so.** In place of Build a plan, it tells you the plan is on its way, and you can put your exams in meanwhile.

**A cleaner home screen on Windows.** The "What do you want to do today?" line is off to start with, as on the Mac. Turn it on in Settings → General, Chat with Simeon on the home screen.

**Simeon sets himself up on Windows.** The first time he opens, he starts downloading what he needs straight away, with no button to press first.

## v2026.12.23 (23 December 2026)

**Always Claude's newest Sonnet, on the Mac.** Simeon now checks which models your Claude Code has each time he starts a plan, an update, flashcards or a summary. When Claude Code gets a newer Sonnet, like Sonnet 5.6, the next job uses it straight away, even if Simeon has been open for days. There's nothing to choose, and a model you've picked in Advanced is still the one used there.

**Fixed: an older Sonnet when Claude Code couldn't be read.** If Simeon couldn't tell which models your copy of Claude Code has, he used Sonnet 5.5. Now he asks Claude Code for its newest Sonnet instead.

## v2026.12.21 (21 December 2026)

**Simeon's got his Christmas hat on.** Until 31 December, Simeon wears a Santa hat wherever you see him: on your study page, as he runs about, in the Mac app, in the menu bar, on Windows, and on his Dock icon while Simeon is open. On 1 January it comes off by itself, with no update needed.

**Fixed: the Intel version on a newer Mac.** If you'd installed the Intel version of Simeon on a Mac with Apple silicon, its updates kept bringing the Intel version, which runs more slowly there and which macOS will soon stop opening. The next update now moves you to the version made for your Mac, and everything else stays as it was.

## v2026.12.19 (19 December 2026)

**It's snowing.** From now until 6 January, snow falls softly behind your cards in the Mac app, under a warm glow at the top of the window. Most flakes are tiny, and now and then a proper snowflake turns as it drifts past. It stops while Simeon isn't in front, so it costs your Mac nothing, and with Reduce Motion on it stays still. If you'd rather study without it, Settings → How Simeon looks → Snow turns it off.

**Merry Christmas, from Simeon and Sam.** Thank you for studying with us this term. Simeon has hidden a few acorns for the holidays and says you've earned a day off, maybe two, before the exams. Rest, eat too much, and we'll be right here when you're back. 🎄🐿️

## v2026.12.16.2 (16 December 2026)

**Clearer when sync pauses.** If iPad and phone sync and recovery codes ever have to take a break, Simeon now simply says the server has reached its limit for now. Everything you do stays safe on your computer and catches up by itself.

## v2026.12.16 (16 December 2026)

**New: Solid.** Under Settings → How Simeon looks → Finish there's now a fourth choice, Solid. The cards are solid on a plain background, and only what floats over them is glass: the buttons in the corner, menus, Options and the box you type to Simeon in. In the app and on your study page, they change together. Glass is still where Simeon starts.

## v2026.12.15 (15 December 2026)

**Fixed: Simeon crashing as an update began.** Updating a plan could close Simeon a few seconds in, while the update carried on unseen; opened again, Continue then ran the same update a second time beside it. Simeon now stops an update left running like that when it opens, so Continue carries on from where it got to, and the window copes better with a lot of output at once.

**Fixed: "The file claude doesn't exist."** When the Claude app updates, it replaces its copy of Claude Code. Simeon now looks for the new one before each build, update or question, instead of stopping.

## v2026.12.09 (9 December 2026)

**Simeon checks every plan himself.** When Claude or ChatGPT says a plan is finished, Simeon now checks it before calling it ready: that it opens, that every past paper in your course is in it (or left out with a reason), and that every answer with figures was worked out again. If something's left, you can still study from the plan, and the card says **Built, N things not checked** with what they are. Press **Continue building** and only those are fixed.

**Plans with Ollama, in small steps.** With Ollama, Simeon now builds a plan one short, checked step at a time: one question's answer, the arithmetic behind it, one day. The model is given the room it needs, and Simeon tells you honestly before you build if your model or computer is on the small side for plans.

**Stopping a build is safe.** Quitting Simeon mid-build asks first, then pauses, so nothing is lost, and closing the window no longer stops him. A half-built plan waits for you even after a restart; **Start over** and **Throw it away** ask first and put it in the Bin, and an update that's thrown away puts your plan back as it was. A build that runs far longer than usual pauses by itself to save your usage.

**Your private files stay private.** While a plan is built, the assistant can't read your passwords and keychains, your browsers' data, Mail or Messages, or Simeon's own backups. On a Mac, Claude Code has no internet for what it runs and can't touch Simeon's own program files; if anything ever changes them, Simeon stops and tells you.

**Nothing lost when you move your progress.** Import, export, restore, sync with your phone and **Put a day back** now always keep whatever is newer, including ticks you took off and things you deleted. After an import, **Undo the import** puts everything back as it was.

**Courses come out of Canvas whole.** Two files with the same name in a course no longer overwrite each other, and if part of a course doesn't download, Simeon tells you exactly what's missing and builds from the rest. Long notes are read in full, and a course's examples or schedule are no longer mistaken for past papers.

**Every message in your language.** Every error the app or your study page shows, and every step of getting a course from Canvas, is now in Swedish and Dutch too.

**Fixed: a few rough edges.** A number like 0,125 is read as a decimal. Updating Simeon never touches your own files in the Simeon folder, and if an update stops partway, Simeon opens again and says why. Your own study times are held to 14 hours a day.

**Fixed on Windows.** **Update** no longer gets stuck on Canvas, **Put a day back** no longer opens an empty screen, and Escape can't skip first-time setup. Settings and backups can't be damaged by two saves at once.

## v2026.12.07.2 (7 December 2026)

**A Fix button when Simeon can't answer.** If a question on your study page fails, in Ask Simeon, the chat or the Desk, there's now a **Fix** beside the error. Simeon checks every part of the connection, just like Check everything under Settings → AI connection. If it all works, he asks your question again by himself. If something doesn't, it tells you what, with a button that sorts it out in the Simeon app.

**Fewer "gave nothing back" errors.** When your assistant gives back nothing, or won't start, Simeon now looks for it again and asks once more by himself before telling you something went wrong. That usually happens just after Claude Code or Codex updates itself.

## v2026.12.07 (7 December 2026)

**Fixed: your phone waiting for ever.** If your Mac's study page had no plans in it, linking your phone used to leave it stuck on "Bringing your plans over…". Your Mac no longer sends an empty list, and your phone now says it hasn't been given any plans yet and asks you to open Simeon on your Mac.

**Fixed: Simeon runs on Windows.** The game you play while a plan builds is now the same on Windows as on a Mac. A clock can't catch you by the tip of Simeon's tail any more, and every flying one is either a clear jump or goes right over him.

## v2026.12.06 (6 December 2026)

**Update a plan in one press.** Update a plan now has two halves. Each plan has its own row saying when it last came from Canvas. Press **Update** and Simeon gets that course again, reads only what's new or changed, and adds it, and your progress stays. **Change** is for everything else, a step at a time: what to cover, anything to know, and your own files.

**Grey glass.** Under Settings → How Simeon looks → Finish there's now a third choice, Grey glass. It's the same glass with no colour in it, smoky and grey, and only the filled buttons keep your accent. In the app and on your study page.

**A report that's easy to read.** The report after a build or an update now has space between its lines, and its key points ("Still missing:", "Assumptions:" and anything in bold) show in your accent colour. A stray "SIMEON STEP" line no longer appears in it.

## v2026.12.03.2 (3 December 2026)

**Fixed: the little calendar.** Once your exam season is in your calendar, the button that says so on your study page shows its icon at full size again. It had been squashed to about half.

## v2026.12.03 (3 December 2026)

**Rename an exam in the app.** In the Mac app, open Edit on This exam season and press an exam's name to change it, whether or not it has a plan yet. Your study page picks up the new name the next time it opens.

**Hide or delete one too.** Every exam there now has a ×. One you've only written down goes straight away. One with a plan asks first: Hide takes it off your home screen and keeps the plan and your marks, with Undo, and Delete the plan removes it and all your progress on it, which can't be undone. Past exams can be deleted there as well.

**This exam season on glass.** The window where you edit your exams now matches the rest of the Mac app, with glass cards over the same soft glow.

## v2026.12.02.3 (2 December 2026)

**Your time, in the app.** Settings → Your time is now right in the Simeon app, first in Settings: your hours a day, the days you study, weekend hours, days you can't study, and what each plan covers and when it starts. On a Mac it also keeps Simeon in your Calendar. Your study page picks up what you changed the next time it opens.

**Study reminders, in the app.** Set when Simeon reminds you to study under Settings → Reminders & backups: the times, the days, how they reach you, and a pause. Once your study page has opened, they're there to change.

**Past exams and Bring back.** This exam season in the app now lists your past exams. Bring one back with a new date, starting clean or keeping your marks, and finish a plan that has no exam date with Finish.

**Put a day back.** Under Settings → Reminders & backups, pick one of the days Simeon saved and your study page opens and puts that day's progress back, keeping anything newer.

## v2026.12.02.2 (2 December 2026)

**Set yours.** Until you've set your own time a day, This exam season now says Set yours under the hours instead of a line saying they're Simeon's guess. Once you've set it, it says Change, as before. On your study page and in the app.

## v2026.12.02 (2 December 2026)

**Set up your exam season in the app.** Edit on This exam season (and Set up this exam season) now opens right in the Simeon app: change an exam's date, add an exam, take one off, or build its plan. The app keeps the list too, so it's there with your study page closed, and your study page picks up what you changed the next time it opens. A date you move for a plan can still be undone on the study page, under Settings → Changes to this plan.

**Build carries the exam's name.** Pressing Build beside an exam in the app now says "Let's build" with that exam's name, and the plan that comes back takes the exam's place on the list, with its name and date, just as it does from your study page.

## v2026.12.01.3 (1 December 2026)

**How the day runs, on every plan.** Each day's page now sets the day out with start times: getting set up, the readings, the questions in sittings of about 50 minutes with a break between them, and going back over what you got wrong. It's worked out from the day's questions at your pace, so it gets shorter as you get quicker. Plans built in blocks keep the timetable they were built with.

**Fixed: Simeon runs.** While a plan builds, Simeon's own tail no longer counts as an obstacle, and anything flying is now either a clear jump or passes right over him.

## v2026.12.01.2 (1 December 2026)

**Build knows which exam.** Press Build beside an exam in This exam season and Simeon opens saying which one it's for ("Let's build …"), so you never have to remember which you pressed. On Mac and Windows.

**Fixed: your exams stay on the list.** Pressing Build on an exam in This exam season could empty the list and rename an older plan after that exam. Now only the plan you actually build takes the exam's place, and the rest stay where you wrote them.

## v2026.12.01 (1 December 2026)

**Pause a build.** Need to go while a plan is building or updating? Press Pause: Simeon stops at once and keeps everything done so far. Press Continue building (or Continue updating) whenever you like, even after quitting the app, and he carries on from the last step he finished. On Mac and Windows.

## v2026.11.30.3 (30 November 2026)

**Names out, always.** Simeon now always keeps your classmates' and lecturers' names out of what it reads from your course: classmates become "a student", staff "the lecturer". Keep names out of my course is no longer a setting, on Mac or Windows, because there was no reason to turn it off.

## v2026.11.30.2 (30 November 2026)

**Settings, tidied up.** Each part of Settings is now a few cards, with a switch, menu or button beside each setting and the explanation behind the ⓘ, so there's far less small text to read.

**Studying, in the app.** A new Studying section has your focus and break timer, Simeon along the bottom of your study page and when he comes out, motivational messages and tips. Change one in the app or on your study page and the other shows it within a couple of seconds.

**Your iPad & phone, in the app.** A new iPad & phone section has your phone link and your recovery code, with their QR codes, while your study page is open.

**Backups are always on.** Simeon now always backs up your progress on your Mac: there's nothing to switch on, and Reminders & backups shows when the last one was.

**Ask Simeon moved.** Answer questions from Simeon in the browser is now under AI connection, beside the assistant that answers them.

**No Canvas? Use a folder.** Canvas has its own section, with a note for courses outside Canvas: put the slides, notes and past papers in one folder and choose it when you build a plan.

**Fewer questions from your Mac.** Simeon no longer asks to open Documents or Downloads: courses from Canvas are kept in Simeon's own folder, and files you pick are copied in first. After this update, your Mac may ask for Calendar and the rest one last time; from then on, updates won't ask again.

**On Windows too.** Backups are always on, Canvas has its own section with the note for courses outside Canvas, and Answer questions from Simeon in the browser is under AI connection. Every setting now goes between your browsers and the Simeon app, your iPad and phone keep up with what your computer sends, and Settings is tidied up as on the Mac.


## v2026.11.30 (30 November 2026)

**Your iPad and phone keep up.** What your Mac sends now shows straight away, even with Simeon left open on the home screen. Before, a phone left open could keep showing exams you'd already built plans for, or your old hours, until you opened it again.

**Exam dates reach your phone.** Changes you make to a plan on your Mac, like a new exam date, a different start or days skipped, now come over to your iPad and phone too. A plan whose date you set on the Mac no longer says No date yet there.

**This exam season, tidier on a phone.** On your iPad and phone, This exam season is laid out as on the Mac app's home screen: one line for each plan, with its time today and how long to go, so it takes far less room.

## v2026.11.28 (28 November 2026)

**Your settings, everywhere.** Every setting now goes between your browsers and the Simeon app, not only your marks: your calendar, reminders, language, side bar, timers, and each plan's What to cover. Whichever you changed last wins.

**One calendar, on everywhere.** Turn on the Simeon calendar in one browser and it's on in all of them, and in the app's window too: no more Add to your calendar over a calendar that's already there.

**A tick when it's in your calendar.** Once your calendar has the season, This exam season shows a little calendar with a tick. Add to your calendar, or Calendar out of date, still shows when it's needed.

## v2026.11.27 (27 November 2026)

**Your progress, in the app too.** The Simeon app now keeps your progress too, and it and your browser keep each other up to date whenever they can. The Mac app's home screen is always current: a plan just built or updated, a new day, or hours you change there show up even with no tab of Simeon open.

**Two tabs, no lost marks.** Two tabs of Simeon no longer save over each other's marks. A mark made in one tab shows in the other straight away, and the newest mark wins.

**Weekends and days off are back.** Your hours shows weekends and days off again: a chip for each weekday, lit on the days you study (Monday to Friday to start with), and the weekend's hours, saved as you press them. They reach the Simeon calendar by themselves.

**Your calendar, always up to date.** This exam season's Add to your calendar stays in plain sight until your calendar has the season, and the Simeon calendar keeps up all the time.

**Plans in blocks count.** Simeon's guess at your hours counts every plan, including plans built in blocks: 1.5 hours a day each. A plan in blocks now shows its time today and has its own slider under Per course.

**The full plan by default.** What to cover marks the full plan as the default, when building or updating a plan and on the study page.

**The walkthrough, only once.** The plan's walkthrough starts by itself only the first time you use Simeon. To see it again, press the round ? beside Options.

**Settings tidied up.** The iPad & phone link and the recovery code are one card, Your devices, with one Sync now. On your Mac is now called miniSimeon & menu bar (miniSimeon on Windows), and Home screen is Simeon home screen, with a checkbox for each thing on it.

**Fixed: the course map's lines.** On the glass look, the course map's lines between a topic and its questions had disappeared. They show again.

**Fixed: no early Step 8/8.** Building with ChatGPT Codex could flash "Step 8/8" for a moment at the start.

## v2026.11.26.3 (26 November 2026)

**A plan takes its exam's place.** Build on an exam you wrote down, and the plan it makes takes that exam's place, under the name you gave it and with its date, instead of leaving the old line and adding another.

**Codex tries again by himself.** With ChatGPT Codex, if its sandbox refuses a build before anything is written ("this session is read-only"), Simeon now starts the same build again by himself, once, instead of leaving you to press Build again.

**Fixed: Canvas sign-in.** Signing in to Canvas could say Load failed even though it worked. Simeon now only listens to the last page of the sign-in, and a failure never wipes the course list.

## v2026.11.26.2 (26 November 2026)

**A simpler exam season.** The box for typing to Simeon is gone. Write down an exam with + Add an exam, which is always at the bottom of the list, and press Build when you're ready to make its plan.

**Fixed: exams in a narrow window.** In a narrow window, an exam's name could be squeezed to one letter per line, with the date on top of it. The list now fits whatever width it has, and exams with no plan yet keep their name, date and Build on one line.

## v2026.11.26 (26 November 2026)

**Claude Code and Codex, kept up to date.** Simeon now keeps Claude Code and ChatGPT Codex up to date for you: once a day, when the app opens, he updates them quietly in the background, never while he's building a plan.

**Too old? Updated and started again.** If a build or an update stops because Claude Code or Codex is too old for its model, Simeon updates it and starts the same job again by himself, instead of stopping with an error.

**A steadier choice of model.** Simeon picks the everyday model (Sonnet for Claude, the Sol models for ChatGPT) more carefully, so a new version of Codex or Claude Code no longer trips him up. If your plan can't use a model, he moves on to the next one and remembers.

**Fixed: "model is not supported" with Codex.** With ChatGPT Codex, a build or update could stop straight away with "model is not supported when using Codex with a ChatGPT account", when the Codex app on the same Mac was newer than the one Simeon uses.

## v2026.11.25.2 (25 November 2026)

**The right hello.** Simeon no longer says Good morning in the afternoon: the home screen keeps up with the time, even with a plan building.

**When a build goes wrong, it can say why.** The Mac app now keeps a log of each job, everything its assistant said, beside your backups, so a build that stopped can still be looked into. Help's Simeon had to stop says where to find it.

## v2026.11.25 (25 November 2026)

**Test from the start.** On a new install, questions open in Test, and if you switch to Learn, Simeon remembers it.

## v2026.11.24.3 (24 November 2026)

**Simeon runs, on glass.** The game you can play while a plan is built is on glass now: the card's glass shows through behind it, and its night falls as a tint over the glass. On Matte it looks as it did.

## v2026.11.24.2 (24 November 2026)

**No Canvas flash after signing in.** When you sign in to Canvas for the first time on a Mac, Canvas now disappears as soon as you're signed in, and Simeon goes straight to your course list instead of showing Canvas's own pages while it loads.

## v2026.11.24 (24 November 2026)

**Straight past your school's sign-in.** If your school's sign-in page only sends you back to Canvas, From Canvas no longer flashes it up. It only appears if you actually need to sign in.

## v2026.11.23.3 (23 November 2026)

**Plans build again on every Mac.** On some Macs a new plan stopped before it began, saying Claude Code needed approval to run Simeon's Python. Simeon now allows it however it's written, so the build carries on by itself.

**Straight to your courses.** From Canvas now opens Canvas out of sight, behind a spinner, and only shows it when you need to sign in. If you're already signed in, you go straight to your course list.

**Your time a day, on one line.** In This exam season, the big time a day (like 4¼) no longer breaks over two lines.

**A tidier walk-through.** The Log in to Canvas step no longer asks "Anything to focus on?", since you haven't picked a course yet.

## v2026.11.23.2 (23 November 2026)

**Your time, at a glance.** This exam season now shows your time a day as one big number, with your plans beside it. The sliders are out of the way until you press the number; press it again (Done) to put them away.

## v2026.11.23 (23 November 2026)

**Your time, as sliders.** Time a day is now a slider at the head of This exam season, shared by your plans, with a slider for each course under Per course. Drag one to give that course its own time; Auto gives it back and 0 pauses it. A course that doesn't fit says what it needs a day, with Give it or Or cover less. Each plan's Today has its own slider too, and the Mac app's home screen has the same ones.

**There's always a time.** Until you set your own, Simeon assumes 1.5 hours a day for each plan, so your schedule always runs. Settings calls it Simeon's guess, and Back to 1.5 h a plan undoes your own.

**Quieter when it's fine.** A plan that fits no longer says so. Only one that doesn't fit speaks up, and a tight plan only in its last week ("don't skip a day").

**Fewer time controls.** Left out and Start from are gone: a paused plan shows Paused, and a later start shows as Not before, with Start now. Your aim, when building a plan, is now under Advanced; otherwise Simeon builds the full plan and Make it fit covers less later.

**Today and This exam season** are two cards again on the home screen: Today first, with this exam season under it.

**The last week, by question type.** New plans label each past-paper question by its type. From a week before the exam, Today lists the kinds of question your past papers ask, the commonest first, with Practise for each; two days before, just the top three.

**Answers checked properly.** Simeon now carries sympy, so a build recomputes algebra and calculus answers instead of checking them by hand.

**Updates that got nowhere say so.** An update that ends without changing the plan no longer says it's up to date: it says it didn't update the plan and offers Continue updating. Updates also work when Simeon is pointed at a different Simeon folder.

## v2026.11.19 (19 November 2026)

**Install and sign in, with no Terminal.** Simeon now runs the official Claude Code or Codex installer itself, then opens the sign-in in your browser and waits for you. You see how the install is going where the button was, with Open the sign-in page again, a box for Claude's code, and Stop. If something goes wrong: Try again, What happened, or Do it in Terminal, the old way. Windows the same.

**A smoother walk-through.** What AI do you have access to? shows Claude, ChatGPT and Ollama by their icons, and if one is already installed and signed in, Simeon picks it and skips the page. Once you're signed in it asks you to turn training off right there, so your first plan has nothing left to ask. Log in to Canvas finds your school by name, and your courses are listed nearest exam first, with that exam date becoming the plan's. Set up Ollama no longer needs Terminal either. Windows the same.

**What the export is missing, without the noise.** Files Canvas locks from you are no longer listed as missing, including in plans built before. Missing past papers, solutions, readings, the textbook and failed downloads are still listed.

**A tidier sidebar.** Collapsed, the sidebar no longer leaves a gap under your plan's name or pushes Progress and Settings off the bottom, and nothing jumps as it opens. The Simeon app link is now a plain row at the bottom of it.

## v2026.11.13 (13 November 2026)

**Simeon in glass.** On macOS 26 and later the Mac app's cards, buttons, bars, Settings and sheets are glass over a soft glow of your accent colour, and the study page and phone page match it. Prefer the flat look? Settings → How Simeon looks → Finish: Matte.

**A shorter start.** The walk-through is now three steps: hello, What AI do you have access to?, and Log in to Canvas. Install and sign in is one button, and once you're signed in it moves on by itself. Log in to Canvas asks your school's Canvas address and, optionally, what the plan should focus on; pick a course and the plan starts building straight away. Windows the same.

**Reminders for all your plans.** With more than one plan, a reminder covers them together, nearest exam first. Reminders no longer come twice from the app and the browser, aren't wiped by Simeon opened in another browser, and tapping a Mac reminder for one plan opens that plan's Today. On Windows, reminders now come while Simeon is open.

**Your calendar keeps up.** When a plan changes, Simeon says your calendar file is out of date. Beside the Mac app, a calendar called Simeon in Calendar is kept the same as the plan. Each block's notes now say which day it is, its questions and marks, and what to read.

**Better plans from harder courses.** Scanned past papers and solutions are read page by page, long files are kept whole, and anything Simeon couldn't read is listed so the build looks at it. An update that stops part-way carries on where it left off.

**Safer on your computer.** The apps' local connection now answers only Simeon's own page, so no website can read your name, photo or progress from it.

## v2026.11.10.4 (10 November 2026)

**No more out-of-date tabs.** A Simeon tab you had open before an update, or before a plan was built, now notices. In the background it reloads by itself (unless you're typing or timing a question); otherwise a bar asks you to Reload. Your progress is saved as you go, so nothing is lost.

**Two computers, one recovery code.** A plan copied onto your second computer is no longer offered back as a "newer version". On Windows, this release also brings Update it here, Sync now and Restore from another device.

## v2026.11.10.3 (10 November 2026)

**An updated plan reaches your other Mac.** With the same recovery code on two Macs, a plan you update on one now shows on the other with both versions, how many days and when each changed. Update it here brings the newer one over, keeping that Mac's version so you can go back to it, and your progress stays.

**Sync now, and Restore from another device.** Under If your laptop breaks, Sync now syncs straight away instead of waiting. If this Mac already has its own recovery code, Restore from another device joins another Mac's code: its progress joins yours, and its plans are offered here.

## v2026.11.10.2 (10 November 2026)

**Try it first.** Before you reveal an answer, there's a line for your approach, even a guess. Once the answer shows, what you said sits above the model answer, so you can see how close you were. It's optional: you can always reveal straight away.

**Why you missed a point.** When you mark yourself, each point you missed can get a reason: Slip, Didn't know it, Misread it or Wrong method. Progress now has Your mistakes, by cause and topic, and the day before the exam the Summary page shows them first. Didn't know it puts the topic at the top of your weak list and offers Teach me how to do it.

**What this exam rewards.** Every question in a new plan now says what kind it is (recall, apply, explain, compare, evaluate or an essay). Your plan's page and Progress show how the past papers' marks split between them, how you're doing on each, and tapping one takes you to those questions. Update a plan to give an older one its kinds.

**Test me on this.** On a topic, a plan day or a reading, Simeon can test you instead of teaching you: one question at a time, in your own words, with a new example to check it isn't just memorised. It ends with Can explain it, Nearly or Not yet, and what still seems thin.

**Can explain it.** Topics you've explained to Simeon show it on Progress and the course map. After three weeks without practice it asks you to check it again.

**Say what you think first.** Asking about a question you haven't revealed yet, you can write what you think so far, and Simeon starts with what's right in it, then what's missing.

**Same idea, new numbers.** New plans come with a few twin questions: the same idea as a past-paper one, with new figures. A few days after you get the original right, its twin comes up, and Simeon tells you if the method stuck or only the answer.

**A small step after each answer.** Depending on the question: put it on a flashcard, say why this method, sum it up in one sentence, or mark it against the points. Practice also has a Mixed set: five questions from days you've finished, topic hidden, so you pick the method yourself.

**A link to an earlier day.** Under Done for today, you can note how today connects to something you did before. It shows on that day and on the course map, and Simeon's recap counts how many questions you tried before looking.

## v2026.11.10 (10 November 2026)

**Restoring from a recovery code works again.** Putting your plans back on a new computer, or bringing another computer's plans onto this one, no longer stops with "Simeon couldn't be rebuilt with it". Any plan that had been updated used to trip it up.

**Your flashcards keep their topics.** Flashcards restored from a recovery code lost their topics, so no card showed under any topic. A restored plan now brings them back as they were, and plans you've already restored get their topics back by themselves once you update.

**Simeon always asks.** When you restore, the Mac app's "Put your plans back?" question used to get stuck behind Settings or another window that was open. Now it always comes to the front.

## v2026.11.09 (9 November 2026)

**Search Settings.** There's a search line at the top of Settings. Type what you're after in your own words and it takes you straight to the setting and lights it up, with suggestions and your recent searches below it.

**Your time, in one place.** Settings → Your time now holds your hours, days away, what each plan covers, your calendar and your reminders. You can mark dates you can't study (or just tell Simeon), and they stay even if you change your hours. Reminders follow your schedule, and Simeon in Claude sees two weeks of it.

**Today and your exams, as one card.** Today's strip and This exam season sit together on the home screen, with Tell Simeon under Edit. The strip shows your nearest exam, skipping any plan with no time today. New to the season? Set up this exam season opens it with the cursor ready in Tell Simeon.

**Courses still being taught.** A plan for a course that hasn't finished yet paces itself to the next lecture, not the exam. What's there comes first, and the days after stay free until an update brings more.

**What to cover, in plain words.** When you build a plan you choose The essentials, The full plan or Everything, named by what's in them rather than a grade. The full plan is picked to start with.

**Tidier Settings.** Settings is shorter and says what each thing is for, a button is orange only when it's the one thing left to do, and Your hours only asks about weekends if you study at weekends.

**On Windows.** Every version of a plan is kept to go back to, and a plan is saved before each update, as on the Mac. Simeon tells you when a job is done. The Desk keeps your files in the plan's folder and turns Word, RTF, OpenDocument and text files into PDFs. Windows also gets Simeon runs, All updates and What's new, today in the tray, a low-battery warning and Email Simeon, and the installer now brings its own Python.

**Fixed on Windows.** The update check no longer hangs on a stalled connection, and the AI connection check always gives an answer instead of getting stuck on Checking.

## v2026.11.03 (3 November 2026)

**This exam season.** Your home screen now has one list of the exams you have coming up, nearest first, with each date, how far you've got and whether it fits your time. Write down an exam before it has a plan, and build the plan when you're ready. The rest is under **Edit**.

**Tell Simeon.** Type what's going on under the list: "stats moved to the 14th", "I can do 3 hours on weekdays", "my retake is on 10 August". He shows what he'd change, and nothing happens until you press Apply.

**Your days are planned from your time.** Set your hours once and Simeon shares them between your exams, spreading each plan out up to its exam. Miss a day and the days ahead grow a little. Move an exam and the schedule follows, with no rebuild.

**Finish and bring back.** A plan moves to Past exams when its date has passed, or when you press Finish. Bring one back for a retake with a new date: it starts clean, and your old marks are kept to look back at.

**One calendar file.** With your hours set, Add to your calendar puts all your exams and study blocks in one file. Make it fit now opens right under the plan's row.

**New plans fit your time.** A build or an update now gets the hours you have in total before the exam, and an exam with no plan yet holds its share of your time. Time estimates now count marking and reading.

**A tidier home screen.** The Mac and Windows apps show your season on their home screen, and the Get the most out of Simeon cards are gone: it's all under Do more.

## v2026.11.02.5 (2 November 2026)

**One pop-up before Simeon reads your course.** The terms and turning off training are now asked together, and the job waits until you say training is off or cancel. Open the setting no longer lets a job start on its own. If you pressed Not now before, you'll be asked once more. With Ollama there's nothing to turn off.

**miniSimeon opens on the first press, on the Mac.** The first press on the tab used to go on bringing its window forward. It now opens the card. The card's ⋯ button also shows again on macOS 27.

**On Windows too.** Reports are now in plain words: what's covered, what's missing and what was assumed. The job's log stays out of the way unless you Alt-click for it. A plan you hide is hidden on your phone too, and back again, with the newest change winning.

**Fixed on Windows.** Your answer about training couldn't be saved, which could stop your first plan from starting.

## v2026.11.02.4 (2 November 2026)

**A new icon on the Mac.** On macOS 26 and later, the Mac app's icon follows light and dark by itself: Simeon on a white tile in light mode and a near-black one in dark mode. Older Macs get a dark icon in the same new style.

## v2026.11.02.3 (2 November 2026)

**Hidden plans stay hidden on your phone, on the Mac.** A plan you hide on your Mac is now hidden on your phone too, including ones you hid before this update, and hiding or showing one on your phone carries back to your Mac. If the two differ, the newest change wins.

## v2026.11.02.2 (2 November 2026)

**One way for every job, on the Mac.** Building or updating a plan, or making flashcards or a summary, now looks the same: while it runs, one card with Stop and the game; when it's done, a big tick, Open, and the report. The steps and the log stay out of the way, and if a job fails the log is there to help.

**Reports in plain words.** A report now says what's covered, what's missing and what was assumed, without tools, tests or file names unless one of them changes what you can trust.

**Advanced stays out of the way.** If Advanced was on when you quit the Mac app, it's off and hidden the next time you open it.

**Simeon runs keeps going.** The game no longer stops at the first Deadline, from 300 points.

**Your picture, tidied up.** Today's ring now sits true round your picture and the streak badge sits under it, not on your face. On a phone, Simeon, the gear and your picture go along the top, with the hello on its own line below.

**Your name and photo reach your phone sooner.** A new name or photo now gets there within a minute, even if the app started after the page was opened.

## v2026.11.02 (2 November 2026)

**One thing to do, at the top of the home screen.** The two boxes and the widgets are gone: a single strip now shows the first plan you haven't finished today, with Continue, and today's hours are a ring round your picture, in each plan's colour. The home screen is wider too, with plans three across.

**Questions start in Test.** A question now opens with the answer hidden. Everyone moves to Test once with this update; if you prefer Learn, press the switch and it stays on Learn.

**Your plans look the same everywhere.** A plan's name, colour, icon and place now sync both ways between your computer, your phone, other browsers and other computers, and the newest change wins. A phone left open picks up changed plans when you come back to it.

**You, on your phone.** Your name and picture now reach the hello on your phone, encrypted like everything else in the phone link. The phone gets a small copy of the picture, and it goes when the link goes. It's never in a recovery code.

**Your progress and streak, with fewer words.** Freezes are snowflakes (press them for the rule), the next milestone has a bar, and the heatmap fills the page with smaller, softer squares.

**Anonymous counts.** Once a week, the app now also says on how many days it was opened the week before (1, 2-3 or 4-7), and the week and month opens say which app and assistant. As before, there's no ID, name, course, plan or progress in them, and the privacy page lists them all.

## v2026.11.01.2 (1 November 2026)

**Clear a plan's progress.** In Settings → Your plans, Clear progress starts a plan again from nothing done: your marks, flashcard reviews, mock and readings go, on your phone and other Macs too. Your notes, chats and cheat sheet stay, and so does your streak.

**Settings, all in one place.** The gear on the home screen opens one Settings page for all of Simeon, with Your plans first: every plan, each with its own name, dates, reminders and the rest.

**Your streak, on your picture.** The streak is now a small badge on your picture, orange once you've studied today. Press your picture for Your progress and streak.

**On Windows too.** The reworked streak with freezes and the heatmap, dropping files on a box, notes from any file, lighter plan updates, the Settings sidebar and the cleaner home screen are now on Windows as well.

## v2026.11.01 (1 November 2026)

**Your streak, reworked.** One streak everywhere: a day counts when you study, answer questions or review cards, and a day off in your time never breaks it. Miss a day and a freeze covers it (you earn one every 7 days and can hold two). Milestones at 3, 7, 14, 30 days and more, with a picture to share that shows nothing from your course.

**You, your own page.** The home screen's You page shows your streak, a heatmap of the days you've studied, this week, your time and every plan's aim. Your goal is set here now, and plans whose exam has passed fold into one line.

**Drop files on a box.** When building or updating a plan, the course export, your own files and your notes each have a box with a plus: click it to choose, or drag files onto it. Your own files now takes loose files as well as folders, as many as you like.

**Your notes, any file.** The notes box takes any file now, Anki decks too. A scan or photo of handwritten notes is read properly instead of being skipped (several pages work best as one PDF).

**Updating a plan, lighter.** You can skip getting the latest from Canvas when the update is only your files, words or aim. A plan built without a goal shows one line with Add a goal instead of the whole aim card.

**While you wait.** A build or update now folds into one card, with a tick when it's ready and Simeon runs underneath to play. The game pauses when you look away and never cuts a run short.

**Building another plan starts afresh.** A new course clears the last build's report, exam and words, and the ready card has Build another. Reports on plans you've made each get a green tick.

These are on the Mac; Windows gets them in a later release.

## v2026.10.31 (31 October 2026)

**Settings, easier to find your way around.** Settings now has a sidebar with plain names, as in System Settings: General, How Simeon looks, Home screen, On your Mac, AI connection, Canvas & browser, Reminders & backups and Privacy, each with a line saying what it's for.

**A cleaner home screen.** The footer is gone. Support Simeon and Help are now under Do more, and in the menu bar.

**Building a plan, simpler.** The Advanced options (the model and the heavier settings) are tucked away: ⌥-click the mode switch to show them.

## v2026.10.29 (29 October 2026)

**A shorter start.** On the Mac, the first time you open Simeon is now three quick steps: say hello and tell him your name, pick the assistant you pay for (Claude Code, ChatGPT Codex or Ollama) and connect it right there, then choose your first course.

**Getting started, on the home screen.** Until your first plan is built, the home screen shows what's left to do, with Build a plan as the one button to press, and Try the example to look around a finished plan first.

**A calmer home screen.** On the Mac, the row of buttons is down to three: New plan (an orange Build a plan when no exam is coming up), My plans, and Do more, which holds flashcards, summaries, updating a plan, Simeon in Claude and Tell a friend. Settings is now the cog beside your photo.

**On Windows too.** The shorter start, Getting started on the home screen, and the calmer home screen with Do more are now on Windows as well.

**Windows shows its version properly.** Settings and the installer now say v2026.10.29, with its dots, instead of 2026.1029.0.


## v2026.10.28 (28 October 2026)

**Your day, summed up.** Press Done for today and Simeon sums up your day: the questions you did and your marks, the minutes against your goal, your streak, your best topic and the one worth another look, and what's on tomorrow. Simeon adds a line of his own about your day, and hops for joy the first time you see it each day (not with Reduce Motion on). It works on your phone too.

**Flashcards: Spaced repetition.** A new way through your cards, beside marking them and Just practise: each day it shows only the cards you're about to forget, using FSRS, the same scheduler Anki uses. Press Again to see a card later in the same sitting, or Good to see it again when it's due, never after the day before your exam. 20 new cards a day, with More new cards for more.

**Flashcards, tidied.** On a computer, the four ways through your cards (Mark them, Spaced repetition, Just practise, See them all) are now one switch on their own row, above the topics.

**miniSimeon** no longer shows a faint box around his card on a white background.

## v2026.10.27 (27 October 2026)

**A summary, for the day before.** Simeon can now write your whole course on a few pages: each topic's gist, its formulas, how to answer its questions and where marks get lost, with the lines to remember at the top. Make one from Summary on the home screen (or File → Make a Summary… on the Mac), and tell it what to focus on if you like. It prints, puts the topics your marks are lowest on first, and opens Today the day before your exam.

**Links open at the right page.** On the Mac, a day from the menu bar, miniSimeon or a reminder now opens Simeon at that day, not at its start.

**Test mode** no longer suggests drawing one course's diagrams when it asks you to write on paper.

## v2026.10.26 (26 October 2026)

**Names stay out of your course.** Before Claude or ChatGPT reads your course, Simeon now takes out the names in it: your classmates become "a student" and your teachers "the lecturer", along with emails and profile links. It's on by default, under Settings → Connection → Keep names out of my course.

**A note on training.** The first time you build a plan with an assistant, Simeon suggests turning off the setting that lets it train on your chats, with a button that opens it. Every button carries on with your plan. If you want nothing to leave your computer at all, Ollama is the most private choice.

**Sharing plans is gone.** A plan is built from your school's course material, so it stays yours. Tell a friend about Simeon takes its place, so they can build their own.

**Building a plan is quicker.** Quick asks only for the course and what to focus on, then Build my plan. Every plan now runs on Claude's newest Sonnet, which goes much further on your subscription's limits. The options that use a lot more (Opus, extra effort, Extra checks, Lecture by lecture) are marked in red under Advanced, and switch off again after each plan.

**Two Macs, one recovery code.** Use the same code on two Macs and each one takes in the marks and plans from the other, with the newest mark winning. Plans from your other Mac are offered for you to add.

**Your pace is fairer.** A quick look at an answer, in under a quarter of the question's time, no longer counts as a timed attempt, so it doesn't pull your pace down.

**On Windows:** miniSimeon, the tab on the side of your screen, and Get the most out of Simeon on the home screen, both as on the Mac.

## v2026.10.21.3 (21 October 2026)

**Simeon in the menu bar.** Simeon now sits at the top of your screen: click him for today's plans (one click from each day), Ask Simeon, his window, building or updating a plan, miniSimeon and Quit. While he's there, closing Simeon's window keeps him running. Turn him off in Settings → Home & miniSimeon.

**Ask Simeon on miniSimeon works.** Pressing it turns the buttons into a line to type in, and Simeon answers right there in the card, with buttons that take you where you need to go. Before, with no plans yet, it only opened the home screen.

## v2026.10.21.2 (21 October 2026)

**Settings, tidied.** Settings now has tabs that each hold one kind of thing: General (language, updates, reminders, backups, opening at login), Appearance (only how Simeon looks), Home & miniSimeon (the home screen's chat line and tips, and the tab on the side of your screen, now called miniSimeon), and Connection (your assistant, Simeon in Claude, Canvas).

**Get the most out of Simeon** sits neatly under your widgets again: when you had no exam in the next two months, the cards behind it stretched to fill the home screen.

## v2026.10.21 (21 October 2026)

**Simeon on the side of your screen.** Turn on a small tab on the edge of your screen with Simeon in it, over every app. Click it and it opens into today: your hello and streak, your goal, and each plan one click from its day. Drag it anywhere and it snaps to the nearer edge. Choose its colour, size and what it shows under Settings → Appearance.

**Get the most out of Simeon.** Under your widgets on the home screen is a deck of cards, each one a thing Simeon can do, with a button that takes you there. In the last week before an exam, the mock and the formula sheet come first. Its ✕ hides it, and Settings → Appearance brings it back.

**Marks from Claude count in Simeon.** When Claude or Codex quizzes you with Simeon and marks your answer, the mark is now kept in Simeon, as if you'd ticked the points yourself. It counts towards your progress and weakest topics, and the question says "marked in Claude".

**Claude's app keeps up.** Simeon in Claude's own app now gets every update of Simeon by itself, including the questions about your course. If you added it before this release, press Add to Claude once more in Settings → Connection.

## v2026.10.20.5 (20 October 2026)

**A cleaner home screen.** The chat line on Simeon's home screen is now off unless you want it. Turn it on under Settings → Appearance → Chat with Simeon on the home screen.

**Straight to the right place.** If you ask Simeon something before you've connected Claude or ChatGPT, or press Open Settings on the sign-in note, Settings now opens on Connection.

## v2026.10.20.4 (20 October 2026)

**Your version, at the top of All updates.** Simeon → All Updates… now starts with the version you're using, marked Installed, and everything that came in it. Every other update is listed below.

## v2026.10.20.3 (20 October 2026)

**See what's in your version.** All updates (Simeon → All Updates…, or Settings → General) now opens on Your version: the update you're using, with everything that came in it. Every other update is listed below.

**A calmer Simeon on the page.** He now waits 2 minutes of stillness before he comes out, instead of 20 seconds. You can still change it under Settings → Focus & Simeon.

**Press S and he stays.** Call Simeon with S and he stays out for a little while, even when you move the mouse to look at him.

## v2026.10.20.2 (20 October 2026)

**Set a goal (new).** Tell Simeon what you're aiming for (just pass, a good grade or the top grade) and how much time you have: hours a day, at weekends, and days off. Find it under Set a goal on Today, or Settings → This plan. Simeon tells you whether the rest of the plan fits before the exam, and what to do if it doesn't. It's optional and comes with you to your phone.

**One goal across all your courses.** Set your time once and every plan shares it, nearest exam first. Each plan says when it would be done, or how far short it falls with the others taking their share. Today shows a ring for the time you've studied against your hours, this week as seven dots, and a streak that a day off never breaks. Your hours today is on the home screen too, with each plan's share.

**Make it fit.** When a plan doesn't fit your time, its goal card suggests a change based on your aim: for just pass it leaves out the lightest days, and for the top grade it suggests the time you'd need. Nothing changes until you press Apply, and Undo puts everything back. The mock, today's day and any day you've started always stay.

**Your time in your calendar.** With a goal set, study blocks go on the days you have hours, shared between your plans, and none go on a day off. Let Simeon fit them in now works for daily plans too, and on Windows as well.

**Your aim when you build a plan.** Building or updating a plan has a new optional card for your aim, with room for a line in your own words. Simeon sizes the plan's days to the time you have before the exam and weights them by your aim.

## v2026.10.20 (20 October 2026)

**Flashcards on your phone.** One card fills the screen: tap to turn it over, then Still learning or Know it, or swipe to grade.

**Just practise.** A new way through your flashcards: the cards come round and round, shuffled, with nothing marked. Next and Back, a count of the cards you've seen, and on the phone Skip, Next and a swipe either way.

**A calmer Simeon.** Today shows your day at a glance, with rings for questions done and your average self-mark. Study pages open with a ring for how far you are and list their questions as rows. Progress shows four rings and a tile per topic, grouped by how it's going. Settings show one section at a time, with switches, and the long explanations folded away.

**Hide the tips.** Once you know your way around, turn off every how-to-use line under Options or Settings → Appearance.

**Ask Simeon reads better.** Answers are laid out for a chat bubble, with sources at the end of their sentence. The corner chat has the same + menu as the board, to add images or files and to reference the course.

**Tidier pages.** The cheat sheet maker is in three groups (What goes on it, How it looks, Anything else). The Course map comes last, Reference is in two columns, and the Desk stays bare until you add a file. A hidden plan is deleted with the same bin as a chat.

## v2026.10.19.7 (19 October 2026)

**Reference the course works for every plan.** A second plan of a course (like a one-day plan beside the full one) couldn't find its course library, so Ask Simeon answered from the plan alone. It now looks in the course as it should.

**A bin to delete a chat.** The × is now a bin: press it and the lid opens, with a ring counting down four seconds; press it again to delete. Nothing around it moves. Reference the course is now a switch in the + menu.

**Pictures and Word documents on the Desk.** Add photos, screenshots and .doc or .docx files as well as PDFs. Word documents can be highlighted and searched like any PDF; ask about a picture with Ask about this page.

**Your Desk files are kept safe.** While the Simeon app is open, every file you add to the Desk is copied into the plan's own folder, and comes back from there if your browser ever loses it.

**More on the Desk.** Type a question when you highlight something, or just press Ask Simeon. Double-click a PDF's name to rename it, and search finds it by its new name. Everything on the Desk is deleted with the same bin, with no pop-up.

## v2026.10.19.6 (19 October 2026)

**Pictures in Ask Simeon.** Use + beside your question to add an image, PDF or note, or paste an image straight into the box. Check the preview before sending. Reference the course is now in the same menu.

**A second click to delete a chat.** The little × becomes a tick: press it again to delete, or click away to keep the chat.

**Reference your course.** Build or update a plan with a course library to let Ask Simeon look in your slides, readings and scanned pages, and show where its answer came from. The library stays on your computer and can also be browsed as linked notes.

## v2026.10.19.5 (19 October 2026)

**The redo list, in a row.** A question you open from a repair day's **Redo list** now keeps you in the list: **Save score** and the arrows take you to the next question on it, Back returns to the list, and the path at the top says where you are. Before, it sent you off to the day the question came from.

**All updates.** **Simeon → All Updates…** (and **All updates** in Settings → General) shows everything that's changed in Simeon, newest first, searchable, with the version you have marked.

## v2026.10.19.4 (19 October 2026)

**Simeon inside Claude and Codex (new).** Turn on **Settings → Connection → Use Simeon inside Claude and Codex**, then ask your own Claude or Codex things like "quiz me on today's Simeon questions" or "what's my weakest topic?". It answers from your plans and progress, holds the model answer back until you've tried, and everything stays on your Mac. For the Claude app, **Add to Claude** adds Simeon to its connectors. Off by default; turning it off takes it all out again.

**Your notes on a question.** Every question now has a **Your notes** box under it: a trick, where you went wrong, a page to look at. It saves as you type, comes with you to your phone, and Practice tags the questions you've written on.

**Where does a number come from?** Tap a number in a model answer and it lights up in the question and wherever else it's used in the working. Plans built or updated from now on also show how each figure was worked out, with its inputs lit up and the formula it uses. Turn it off under **Options → Number traces**.

**Ask Simeon's answers open at the start.** After you highlight something and ask, the answer now opens at its beginning, with your question just above it, instead of at its end.

**Privacy and terms, brought up to date**, in all three languages, and easier to find: **Help → Privacy and Terms**, and a link in Settings → General.

This release is for the Mac; Windows gets it in its next release.

## v2026.10.19.3 (19 October 2026)

**Highlight to ask, clearer.** Highlight text in your plan and a little box now appears under it straight away: press **Ask Simeon** or Enter to ask about it as it is, or type in the box to add your own question first. Copying still works as before.

**Clicking away no longer loses your question.** Click away while Simeon is answering and the highlight stays; when his answer is in, it pulses until you open it.

This release is for the Mac; Windows gets it in its next release.

## v2026.10.19.2 (19 October 2026)

**Got a plan from a friend? It's now right up front.** A new Simeon offers **Add a plan a friend sent** beside **Build your first plan**, so a friend who got Simeon from your shared file finds their plan's way in straight away. With plans of your own, it's **Friend's plan** on the home screen, and **+ Add a friend's plan** beside "Pick a plan" on your study page. Dropping the file on Simeon's window still works too.

**Settings → Advanced is tidier:** the old "Build with a local model instead" switch is gone. It made a course notebook rather than a plan; for a model on your own Mac, choose **Ollama** under Settings → Connection, which makes real plans.

This release is for the Mac; Windows gets it in its next release.

## v2026.10.19 (19 October 2026)

**Your plan in your calendar, at the right times.** A plan set out by time of day (Monday morning, Monday afternoon…) now goes into your calendar as **the blocks, at their times**: each on its day before the exam, at the time it says, for as long as the plan gives it. Before, it spread them one a day over the next week.

**Let Simeon fit them in.** With the Mac app open, your Claude or ChatGPT makes it a day you can keep: breaks, meals, sleep and a calm exam morning, around anything you tell it ("I start at 10, gym 17–18", or "squeeze it all into tomorrow"). It says what it shortened or left out, Simeon checks the times before using them, and the button then reads **Download Simeon's fitted times**, with the plan's own times beside it.

**Sharing a plan you added from a friend works.** It used to stop with "no such subject folder".

**Model and effort**, in Advanced, no longer runs wider than the window when the model names are long.

This release is for the Mac; Windows gets it in its next release.

## v2026.10.18.9 (18 October 2026)

**Read the course lecture by lecture (new, in Advanced).** For Build and Update a plan: Simeon reads each lecture, seminar, assignment and reading on its own, writes a card for it, maps the course's concepts by how often the past papers test them, and designs the plan from that. Time goes where the marks are, model answers use your lecturer's own terms and methods, and each day's reading points to the exact slides. Past papers are still read in full. It helps most on big courses, and uses about the same usage, often less. The ⓘ beside it says more.

**Getting a course from Canvas brings more.** The exam's date from the course calendar, how the grade is made up, each assignment's rubric, and which replies in discussions are from the course's teachers. Simeon also sorts the files (lectures, seminars, assignments, past papers, solutions, readings, company reports and data), pairs each past paper and seminar with its solutions, and spots duplicates and a lecture's copy "with notes", so a build starts knowing the course instead of guessing from file names.

**Update a plan sees exactly what changed**, file by file, from a fingerprint of each one.

This release is for the Mac; Windows gets it in its next release.

## v2026.10.18.8 (18 October 2026)

**Less to read.** Simeon's pages and the Mac app now keep their explanations short: each page leads with one line and its button, and the rest is a click away.

On a plan's Today, the day is one line (questions, time, key ones), with the reading and checkpoint under What's in it; falling behind is one sentence, with How to catch up folded beneath it. Practice shows its first five topics and one tag a question.

In the Mac app, longer descriptions sit behind a small ⓘ, in Settings and on Build, Update a plan and Make flashcards.

Prefer everything spelled out? Choose **Descriptions: Full** in Settings → Appearance (on the page, also in the Options menu). The page and the app keep the same choice.

A question with a mark saved without a score no longer shows "NaN%".

This release is for the Mac; Windows gets it in its next release.

## v2026.10.18.7 (18 October 2026)

Your plans in your order everywhere: drag them into place on your phone (Edit, then the handle beside each plan), and the Simeon app's lists of plans follow the order you set on the study page.

On your phone, Edit on the plan list opens over it, with Done at the top and a switch to show or hide each plan, and Help opens inside Simeon and leads back to your plans.

These changes are for the Mac and the phone; Windows gets them in the next Windows release.

## v2026.10.18.6 (18 October 2026)

The download for Mac installs even when another Simeon disk is already open (it showed "Couldn't download Simeon" before, on Intel Macs especially).

On a touch screen, buttons, switches and the × that hides a plan are bigger and easier to hit, and your plans' names, colours and order now show on your phone as they do on your Mac.

These changes are for the Mac; Windows gets them in the next Windows release.

## v2026.10.18.5 (18 October 2026)

Simeon on your phone: once you've marked a few questions, Today offers to put your plans on your phone, so you can take your revision anywhere. Scan a code, there's nothing to install, it works offline, and what you mark on either one syncs to the other.

Phone sync and recovery codes are back and sturdier: they now live somewhere new, a box you haven't used for 120 days is cleared away, and your Mac fills an emptied box in again by itself, so your phone and your recovery code always have your plans.

## v2026.10.18.4 (18 October 2026)

Windows catches up with the Mac: an updated plan says so ("v2 · updated 18 Oct") when you pick it and on its card; updating a plan you added from a friend works; courses you get from Canvas are kept in Documents › Simeon instead of Downloads; and the boxes where you tell Simeon more grow as you write.

On the study page, on both Macs and Windows: pop-ups always stay inside the window, and at a bigger or smaller text size the sidebar fits the window exactly.

Simeon also runs on Intel Macs with macOS 14 or newer: the install line picks the right version by itself, or use "Intel Mac? Download the Intel version" on getsimeon.com.

## v2026.10.18.3 (18 October 2026)

Simeon runs on Intel Macs now. If your Mac has an Intel processor and macOS 14 or newer (most from 2018 on), the install line picks the Intel version by itself, or download it from the homepage: "Intel Mac? Download the Intel version".

On the study page, pop-ups (a plan's colour, icon and name, the plan switcher, Share and Options) always stay inside the window, opening above their button when there's no room below.

At a bigger or smaller text size, the sidebar fits the window exactly, so its foot (Progress, Settings) is never cut off.

These changes are for the Mac; Windows gets the study page fixes in the next Windows release.

## v2026.10.18.2 (18 October 2026)

An updated plan says so: "v2 · updated 18 Oct" beside it when you pick a plan to update or make flashcards for, and on its card on the study page.

Updating a plan you added from a friend works now (it stopped before starting), and choosing one no longer jumps back to your first plan.

Courses you get from Canvas are kept in Documents › Simeon instead of Downloads, so you have them for building again or updating later. Getting a course again replaces its older copy.

The boxes where you tell Simeon more (what to focus on, anything to know, anything else for flashcards) start three lines tall and grow as you write.

These changes are for the Mac; Windows gets them in the next Windows release.

## v2026.10.18 (18 October 2026)

Extra checks, under Advanced when you build or update a plan: once the plan is written, a second helper solves every question again without seeing the answers, and another reviews the plan as a strict examiner would. What they find is fixed and listed in the report. It takes about a third longer and uses more of your Claude or ChatGPT usage.

Update a plan has Easy and Advanced, like building one, so you can pick the model and effort for an update too.

On Update a plan, Pull the latest version from Canvas is now the step's main button.

## v2026.10.17.2 (17 October 2026)

Something not working? Settings → Connection has Check everything. Simeon checks each part in turn (that Claude Code, ChatGPT Codex or Ollama is installed, starts and is signed in, that your computer reaches it, that it answers a real test question, that his Python works and there's room on the disk, and on Windows, Git) and says how to fix anything that isn't right, with a button that does it.

Have the Claude or ChatGPT app, but not Claude Code or Codex? Simeon now says they're different: the apps are for chatting, and Install and sign in adds what he needs, on the same subscription at no extra cost.

If a build stops because the internet dropped, the service was busy, the disk is full or a file couldn't be opened, Simeon says so and what to do, instead of only an error.

## v2026.10.17 (17 October 2026)

The walk-through when you first open Simeon is shorter: how to study with him is now one page, with Ask Simeon for when you're stuck, so you get to connecting and your first plan sooner.

On Windows, a new install is counted once, as the Mac's install command already does: that it was a new install and which version, and nothing about you or your computer. The privacy page says so.

## v2026.10.16.2 (16 October 2026)

Ollama is a third choice beside Claude Code and ChatGPT Codex, under Settings → Connection: the AI runs on your own computer and your course isn't sent anywhere. If Ollama isn't set up, Simeon shows how, with one button to install it, and suggests a model that fits your computer's memory. It's slower and less sure than Claude or ChatGPT, so it suits smaller courses.

Before your first plan, Simeon says plainly what building one means: where your course goes, that it's your school's, that AI can be wrong, and that your school's rules on AI are yours to follow. Press I understand once and it won't ask again.

Updates are signed. Simeon checks every update was made by us before installing it, on the Mac and on Windows, and won't install one that wasn't.

Safer all round: only your own study page can use the Simeon app's helper (not any website you have open), a plan shared by a friend can't carry anything that runs, and on Windows the Canvas window only talks to Simeon while it's on your school's Canvas.

On the Mac, Auto light or dark now follows the Mac as soon as it changes.

## v2026.10.16 (16 October 2026)

You can rename a plan: press its bubble on the plan picker and type a name at the top, or use Settings → This plan. Only the name changes: its days and your progress stay. The Mac and Windows apps use the new name too, and an empty name puts the course's own back.

Stop asks first, so a build isn't stopped by a slip of the mouse: it says what's kept, with Keep going beside it.

On Windows, your study page is in Simeon's own font instead of Century Gothic.

## v2026.10.15.7 (15 October 2026)

Once you've signed in to Claude Code or ChatGPT Codex from Terminal or PowerShell, Simeon comes back to the front by himself, already connected: no Recheck to press. On the Mac too.

A ChatGPT Codex you've just installed offers its models to pick from straight away, instead of only Default.

On Windows, ChatGPT Codex can build plans: before, its sandbox let it read nothing. If it still can't, Simeon says so, and Continue building runs it without that sandbox.

On Windows, once Python is installed, setting Simeon up carries on by itself, and his window comes back to the front.

On Windows, Install and sign in goes grey once pressed, so it can't open a second PowerShell window.

On Windows, after you get a course from Canvas and press Build a plan from it, the next step is open with its Continue button.

## v2026.10.15.6 (15 October 2026)

On Windows, getting a course from Canvas now brings its files too: before, every file failed and only the pages came down.

On Windows, building a plan no longer stops at the first step waiting for permission to read the course, and ChatGPT Codex can build plans (it couldn't before). If Claude Code or Codex says nothing for a while, Simeon tells you what to do instead of looking stuck.

On Windows, once you've signed in to Claude Code or ChatGPT Codex, Simeon notices by himself: no Recheck to press, and a build that stopped for the sign-in carries on.

On Windows, Simeon's window grows and shrinks with everything in it, so nothing is cut off and there are no extra scrollbars. It can't be made bigger or smaller than he's designed for.

On Windows, choosing a profile photo works, and a picture that can't be read says so. The chat box no longer cuts off its first letter.

On the Mac, nothing changes.

## v2026.10.15.5 (15 October 2026)

On Windows, getting a course from Canvas is easier to follow and harder to stop by accident:

Once you've signed in, the Canvas window gets out of the way and Simeon comes forward with your courses. Closing the Canvas window no longer stops the course coming down; it closes by itself when the course is saved.

Your courses are in a dropdown, with Get this course right beside it, however many you have.

While the course comes down, Simeon runs beside a progress bar, with how long it's been going. Windows no longer slows the export down while its window is out of sight.

On the Mac, nothing changes.

## v2026.10.15.4 (15 October 2026)

On Windows, Open Canvas shows your school's Canvas to sign in to, instead of a blank white window.

On Windows, a course exported from Canvas and unzipped lines up with its zip, so updating a plan no longer shows every file as moved.

On the Mac, nothing changes.

## v2026.10.15.3 (15 October 2026)

On Windows, Simeon now finds Python as soon as you've installed it, so setting him up carries on when you press Carry on. If Python still can't be found, he says why, and offers python.org as another way to get it.

The walk-through's Back button on Windows is the right size again.

On the Mac, nothing changes.

## v2026.10.15.2 (15 October 2026)

Simeon is now on Windows too, in beta. On a Windows computer, download him from getsimeon.com: he sets himself up, keeps himself up to date, and builds plans with Claude Code or ChatGPT Codex just as on a Mac.

On the Mac, nothing changes: a few small fixes under the hood.

## v2026.10.15 (15 October 2026)

Every plan now proves it's complete and right. While building, Simeon lists every past paper and every question in it, puts all of them in your plan (or tells you which he left out and why, if the days can't hold them), recomputes every answer with working, and checks each question's figures against the paper itself. The report at the end says so in one line, like "Past papers: 4; their questions in the plan: 92 of 92; answers checked by computation: 56 of 56."

Questions keep their tables and statements whole, as the paper has them, and never show a figure you're meant to work out yourself.

With ChatGPT Codex, a long build now keeps its full train of thought for longer, so nothing is lost partway through a big course.

## v2026.10.14.5 (14 October 2026)

Building a plan with ChatGPT Codex is now lighter on your ChatGPT usage limits, which matters most on a school account. Codex sums up its work as a long build goes on, instead of rereading everything at every step, and reads the course a part at a time. Your plans are made the same way, and every number is still checked.

## v2026.10.14.4 (14 October 2026)

Changing your cheat sheet is now a conversation. Ask Simeon for a change and he replies saying exactly what he changed, the changed lines are highlighted on the sheet, and each reply has Undo this. You can ask him questions about it too, like what he'd cut. Earlier versions keeps the sheet as it was before each change, to go back to.

In Test mode, the clock can start by itself as each question opens: tick Start the clock by itself under it. A small Pause and Undo sit beside the clock, and Undo puts it back to the full time.

With ChatGPT Codex, a build uses ChatGPT's everyday model unless you pick another (GPT-6.1-Sol today): smart, and easy on your usage. And the report at the end of a build is Codex's own summary, not the last command it ran.

## v2026.10.14.3 (14 October 2026)

Simeon asks once whether he may send a few anonymous totals, like "a Mac opened Simeon today" or "a plan got built", to help make him better. Only Sam sees them. Never your name, your course, your plans or your progress, and nothing that tells your Mac from anyone else's. Say no and nothing is sent; change your mind any time in Settings → General. The full list is on getsimeon.com/privacy.

Phone sync and recovery codes now say plainly when they're taking a short break, and catch up by themselves when they're back.

## v2026.10.14.2 (14 October 2026)

Your backups are easier to find. In ~/Library/Application Support/Simeon/Backups, your progress is now in a folder called Progress (the latest, and a copy for each of the last two weeks), and shared plans in Shared plans.

Your progress moves across by itself the first time this version opens: nothing to do, and nothing is lost. If the browser has no room to move it yet, Simeon carries on where it was and moves it next time.

## v2026.10.14 (14 October 2026)

Simeon now comes as a disk image too. Open it and drag Simeon into Applications, like any app. The first time you open him, he sets himself up in your home folder and offers to stay in your Dock.

Building a plan now works on a Mac without Node.js, which most Macs don't have. If a build used to stop at its last step, try it again.

Share a plan with your class in one tap: Share this plan is on each plan's Today page. A shared plan opened on Windows or a phone now says where its progress is kept, with Export my progress, and reminds you once a week to save a copy.

Help is one click away: Help → Simeon Help in the app (⌘?), Help at the foot of the home screen, and a Help card in each plan's Settings, in English, Swedish or Dutch.

## v2026.10.13.10 (13 October 2026)

Courses built on readings. When a course's exam is on a stack of articles, Simeon now reads them one at a time and writes a card for each: the argument in one line, a summary, its key concepts, and how it connects to the others. Your plan goes theme by theme, with a few readings a day and a quick look back at earlier ones, so nothing from the first week is forgotten by the exam.

A new Readings page lists every article by theme, with search, and lets you mark each one as read or as something you can explain. Each reading has its own page with the questions on it, and each day shows what to read.

Open questions. For exams that ask you to explain, compare or write an essay, questions now say when there's more than one good answer, and the marking points are what a strong answer covers. Type your answer and Simeon marks it, giving credit for any well-argued answer in your own words.

While Simeon builds or updates a plan, he keeps your Mac awake: just don't close the lid. If your battery is low he'll ask you to plug in, since a big course can take a while. If the Mac sleeps anyway, he says so and Continue building picks up where he stopped.

## v2026.10.13.9 (13 October 2026)

Fixed: with the newest version of ChatGPT Codex, building a plan stopped straight away with "Simeon had to stop" (an unexpected argument, '--ask-for-approval'), and Ask Simeon didn't answer. Codex changed how it takes that setting; Simeon now passes it the way every version accepts. Press Try again and your plan builds, with everything you entered still there.

## v2026.10.13.8 (13 October 2026)

Simeon now keeps himself up to date without asking. There's no Update now button any more: when a new version is out, he installs it when you quit him, or after he's been in the background for a while with nothing running. Your plans and progress always stay.

He also checks for new versions much more often: when he opens, whenever you come back to him, and every 15 minutes while he's open.

## v2026.10.13.7 (13 October 2026)

A calmer study page. The sidebar is in two sections, Study and Ask and look up, with Progress and Settings at the foot: one line a page, a count of the questions you've still to do, and one soft highlight for where you are. Click your plan's name at the top to switch to another plan. The dashboard is now Today, and leads with today's day.

Simeon's chat, your way. Press the layout button you're already in to minimise the chat into its bar, and it grows back out when you open it. Beside the page, drag its edge to make it wider. Drag Simeon's bar anywhere, or flick it to a side and he tucks into the corner.

Everything moves more naturally: drags and the chat follow your hand, glide to a stop and can be caught mid-way, and buttons give a little the moment you press them.

Settings in the Mac app now has tabs (General, Appearance, Connection, Advanced) and opens with ⌘, from anywhere. Update a plan and Make flashcards say clearly when there's no plan yet, and buttons you can't press yet are grey.

Formulas written in words now show properly in the Math view, like current assets over current liabilities.

## v2026.10.13.6 (13 October 2026)

More room to study. The sidebar in your study plans can now collapse to a slim row of icons: press the new button under Home. Hover over it and the whole sidebar slides out over the page; press the button again to keep it open.

Move Simeon's answers out of the way. When you highlight a line and ask, drag the answer by its top line to wherever you like, and resize it by its corner. It stays where you put it.

Fixed: after opening Simeon's chat in a new tab (or reloading with it open), you couldn't type in it until you closed and reopened it.

## v2026.10.13.5 (13 October 2026)

Your plan in your calendar. In a plan's Settings, download it for Apple, Google or Outlook Calendar, with only as much as you want: just the exam, one line a day (all-day, shown as free, so it never blocks your time), or study blocks at a time you choose. No alerts unless you ask for them, and each day links back to Simeon.

Type your answer. Beside Mark a photo of my answer there's now Type my answer: write it in, and Simeon ticks the marking points it shows. Check his ticks and save your score as always; what you typed is kept with it.

The walk-through for new students now shows the home screen, your streak, the calendar and making Simeon yours, and asks what Simeon should call you.


## Before releases: 6–13 October 2026

**Building a plan, one card at a time.** The Mac app walks you through it (your course, the exam, what to focus on, your own files, then an Overview), and the same for Update a plan and Make flashcards. If a build stops because your usage ran out, nothing is lost: **Continue building** carries on from where it got to.

**A cheat sheet** made from your course (1 to 6 pages, your topics, your own words), editable line by line, changed by asking, printed on A4 or downloaded for Word.

**Teach me how to do it**: Simeon teaches what a question needs and takes you through it a step at a time, without giving the answer away. **Ask Simeon about a whole question** opens a chat beside it.

**Today and your streak.** Simeon says hello by name, shows each plan with an exam coming up, and counts your streak of study days. **Type my answer** sits beside Mark a photo, and your plan can go **in your calendar**.

**Make Simeon yours**: an accent colour, the font (including an easy-to-read one), text size and line spacing, a cheeky voice for Simeon, and **Midnight**, a black theme.

**Done for today**, a timeline of **Your days**, tips to catch up after a missed day, and an optional question timer that learns your own pace.

**Maths that looks like maths**, and Ask Simeon can now **draw graphs and diagrams** in its answers. **Delete a plan** (asked first), **Report a bug** in one click, and Simeon in **Dutch** as well as Swedish and English. Updating Simeon became one click, or none.

## Before releases: 29 September – 5 October 2026

**Simeon in Swedish**: the Mac app and the study page, with plans written in your language.

**The Mac app updates itself**, and keeps a **backup of your progress** on your Mac, offered back if your browser is ever cleared.

**Add a friend's shared plan** to your own Simeon. **A walk-through** the first time the app opens, and a first look round each plan.

**Simeon in the corner** of every page: a chat that can change your plan when you ask (the exam moved, start from today, a topic first).

**Mark a photo of your handwritten answer**: Simeon ticks the marking points it shows. **If your laptop breaks**: a recovery code to get everything back on a new Mac.

**Your own files**: as many folders as you like, read as part of the course. What the Canvas export was **missing** is listed, with a way to add it. Each plan gets **its own colour and icon**, in the order you drag them. Everything Simeon does now runs in the background.

## Before releases: 22–28 September 2026

**On your phone**: your plans and progress, encrypted, synced to your phone with a QR code. **Share a plan** with a friend as one file that opens in any browser.

**Ask Simeon** got a board of little chats about the course, and **the Desk**: your own PDFs on a big board, to highlight and ask about.

**Study reminders**, sent by the Mac app. **Update a plan** brings a plan up to date with its Canvas course and keeps every version. **Your notes**: build a plan with your own Google Doc notes and see them in Simeon. **The course map**: every plan as a graph of topics, days and questions.

Builds now look at the pictures in your slides, and the Mac app carries its own Python, so there's nothing to set up. A one-line install at getsimeon.com, and Simeon's privacy and terms page.

## Before releases: 16–21 September 2026

**The Simeon Mac app**: get a course from Canvas and build a plan with your own **Claude Code or ChatGPT Codex**, with Easy and Advanced. Plans became folders anyone's Simeon can build.

**Ask Simeon**: highlight something and he explains it, keeping the thread beside the page.

**Flashcards**, made from your plan, studied in Simeon and exported to Anki. **The Math switch** sets fractions, roots and powers properly. Plans can be hidden, every page has its own address (Back and Forward work), and the timer, Math and theme moved behind an Options corner.

**Methods**: one method per kind of question, with worked examples.

## Before releases: August – mid-September 2026

**The beginning.** Simeon started as one study page for one course: a day-by-day plan to the exam, past-paper questions with model answers and marking points to tick off, a formula sheet and a timed mock, with Simeon the squirrel keeping you company. It worked on phones from the start, gained a Learn and Test switch, worked examples, and things for Simeon to say about each course.
