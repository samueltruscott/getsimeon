# Subjects

Every subject in Simeon is one folder here. `build_app.py` finds them all, so **adding a
subject is adding a folder**, and removing one is deleting its folder.

```
subjects/
  _template/     a complete, tiny, working subject — copy it to start (never shown in Simeon)
  _lib/          helpers subjects can share (mathfmt: maths notation → HTML)
  <id>/ …        real subjects: __init__.py, plus whatever files they need beside it
```

A subject folder's `__init__.py` defines two things:

```python
ORDER = 40            # where its card sits on the home screen (lower comes first)
SUBJECT = dict(...)   # everything the app shows, described below
```

Keep big content (the question bank, a long plan) in files beside it, such as
`questions.py`, `plan.py` or `worked.py`, and import them with relative imports
(`from .questions import Q`).

**Check your work.** Run `python3 src/build_app.py`, then `node tests/test_subjects.js`. That
file checks every rule on this page for every subject, and never names one, so it works
in any copy of Simeon. `python3 src/build_app.py --subjects <folder>` builds one subject
on its own; `--out <file>` writes somewhere other than `Simeon.html`.

---

## The subject

### Required

| Key | What it is |
|---|---|
| `id` | Unique lowercase slug, e.g. `"be602"`. Progress is saved under it, so **never change it** once in use |
| `code` | Course code shown on cards, e.g. `"BE602"` |
| `subject` | The big name on the home-screen card and sidebar, e.g. `"Data Analytics II"` |
| `title` | Full course title |
| `exam` | Short line under the name, e.g. `"Final exam · 12 Jan"` |
| `questions` | The question bank — list of questions (below) |
| `plan` | The study plan — list of steps (below) |
| `formulas` | The Reference page: `[(section, [(label, formula), …]), …]`, all plain text |
| `topics` | `{tag: label}`. Every question's (and worked example's) tags must be declared here |
| `blurb` | Dashboard subtitle: what this subject is and where its material came from |
| `planBlurb` | Plan page subtitle: why the plan is in this order |
| `practiceBlurb` | Practice page subtitle |
| `refBlurb` | Reference page subtitle |
| `fallBehind` | The "If you fall behind" note under the plan: what to protect, what to cut |
| `highlightTitle`, `highlights` | The two cards at the foot of the dashboard (below) |

### Optional

| Key | What it does |
|---|---|
| `school`, `director`, `years` | Stored for reference, not shown on the page; `school` goes into what Ask Simeon is told about the course |
| `minsPerMark` | Exam pace: minutes per mark, for Test mode's timer (default 3.2) |
| `srcStyle` | `"plain"` shows provenance as `"<year> · <num>"`. Leave it out for past papers, which then read `"<year> exam · Part <part> · <num>"` |
| `lang` | `"sv"` for a plan written in Swedish, `"nl"` for one in Dutch (its steps, answers, blurbs and Simeon's lines). Simeon's own buttons follow the student's language setting; a plan's own motivational and Simeon lines only show when the page is in the plan's language. Leave it out for English |
| `answerSource` | Shown by the model answer, e.g. `"worked in full and checked against the official solutions"` |
| `mock` | The timed mock exam (below) |
| `extras` | Extra sidebar sections: `[dict(v="worked", label="Methods", sub="One per question type")]`. `"worked"` needs `worked`. |
| `worked` | Worked examples or methods (below), shown by the `"worked"` extra |
| `workedTitle`, `workedBlurb`, `workedIntro` | That section's heading, subtitle, and an HTML intro box |
| `refCards` | Boxes under the formula sheet: `dict(tone="red"\|"gold", title=…, items=[…])` or `body="…"` instead of items. Plain text: no HTML (it shows as tags); a paragraph each goes in `items` |
| `lines` | What Simeon the squirrel says (below) |
| `motivation` | This subject's messages for the wide-screen card, ≤ 110 characters each, and not copied from another subject |
| `examDate`, `examName` | `"YYYY-MM-DD"` and e.g. `"the final"` — adds a countdown to the message card and exam-eve messages |
| `examTime` | The exam's start time, e.g. `"09:00"`: only passed on when Simeon is asked to fit the calendar's study blocks to the day. No skill writes it; leave it out unless you know it |
| `unit`, `planName`, `planSub` | Plan in blocks instead of days: `unit="Block"`, `planName="Weekend Plan"`, `planSub="Saturday & Sunday"` |

## A plan step

```python
dict(day=1, title="Present value", reading="Lecture 1 slides. Seminar 1.",
     focus="What this step is for.", checkpoint="What you can do once it's done.")
```

- `day` is numbered 1, 2, 3 … in order, even when the unit is blocks.
- Every step needs at least one question, except the mock's step, which can borrow its paper from other steps.
- **Optional:** `group` (a heading over consecutive steps, e.g. `"Saturday 19 September"`), `when`
  (`"Saturday morning"`), `hours` (`3.5`), `agenda` (`[(minutes, "what to do"), …]` adding up to
  `hours × 60`), `end` (the line at the finishing time), and `redo=True`. A step without an `agenda` gets one worked out by the page from its readings and questions, so
  write one only when the step's shape matters (a block plan, a timed day). `redo=True` makes a repair step that lists
  earlier questions marked under 70%. Only repair steps may come after the mock.

## A question

```python
dict(id="EX-1", year="Seminar 1", part="A", num="Q1", marks=4, topics=["pv"], day=1,
     prompt="What is €1,000 in 3 years worth today, at 5%?",               # HTML
     answer="<div class='eq'>PV = 1000 / 1.05^3 = 863.84</div>It is worth <b>€863.84</b>.",   # HTML
     points=["Discounted for 3 periods", "PV = €863.84"],                  # plain text
     note="Why this one matters, or a slip in the official solution.",     # plain text, or None
     kind="apply")                                                        # what the question asks for (below)
```

- `id` is unique within the subject. `year` and `num` are provenance: say honestly where it came from.
  If you wrote a practice question yourself, `year="Practice"`.
- **Its kind.** Every past-paper question has a `kind`, from the verb the paper uses and what its marks are for.
  Simeon shows the past papers' marks by kind (**What this exam rewards**, on the plan and Progress) and Practice
  can be filtered by it:

  | `kind` | The paper says |
  |---|---|
  | `recall` | state, define, list, name |
  | `apply` | calculate, find, solve, prepare, apply |
  | `explain` | explain, why, show that, derive |
  | `compare` | compare, distinguish, contrast |
  | `evaluate` | evaluate, discuss, assess, to what extent |
  | `essay` | an open essay |

  A question with parts takes the kind its marks are mostly for. `year="Practice"` questions may have one or not.
  `test_subjects.js` fails a plan that gives kinds to some past-paper questions and not to others, and
  `check-plan` fails a new build with a past-paper question that has none. An older plan without kinds still
  works: the card just isn't shown.
- **Same idea, new numbers (twins).** A twin is a question of its own with the same principle as a past-paper
  question, in different figures or a different case: `year="Variant"`, `twin="EX-1"` (the original's id), its own
  `id`, `num`, `prompt`, `answer`, `points`, `marks`, `topics` and `day` (the original's). The loader keeps twins
  apart (`twins` beside `questions`), so they're never on a day, in the mock, in Practice's count or in **What this exam
  rewards**. A few days after the student scores 70% or more on the original, Simeon offers its twin (the redo list,
  Practice); the original right and the twin wrong tells them the answer stuck and the method didn't.
  - Only for `apply`, `explain` and `compare` questions, at most one twin a question, and only one twin per question
    type in the plan (one per kind of calculation or argument), so there are few.
  - A twin's answer is checked by `checks.py` like any other, and `check-plan` fails a twin whose `twin` isn't a
    question of the plan. `test_subjects.js` checks the same, and that no twin is in the mock.
  - `_template/questions.py` has one (`EX-1v`).
- `marks` is a positive number. `points` are the marking points the student ticks: short, checkable, 3–8 of them.
- `part` groups questions in the mock (`mock.parts`), and shows in non-plain provenance.
- **HTML fields** (`prompt`, `answer`) go in raw:
  - `<b>`, `<i>`, `<br>`, `<sup>`, `<sub>`
  - lists and tables
  - `<div class='eq'>` for a block of working (monospace, keeps line breaks)
  - a literal `<` must be written `&lt;`
- **Tables are tables.** Anything with rows and columns (a cash budget, a balance sheet, an
  income statement, journal entries with Dr/Cr, a T-account, a schedule, a comparison) goes in
  `<table class='dt'>`, with `<th>` headings and one figure per cell; numbers as the course writes
  them (`−175,000`, `(4,500)`). A T-account is a two-column table, Debit | Credit. Never a table as
  text: no Markdown pipes (`| a | b |`), no columns lined up with spaces, no ASCII lines. The page
  turns the odd one it finds into a table, but a plan should never rely on that.
- **Every calculation can be done on a Casio fx-82EX**, the calculator students sit the exam
  with. It has powers, roots, logs, fractions and a table mode, and no equation solver, no
  NPV, IRR or TVM keys, no matrices. So working never says "solve numerically", "use a financial
  calculator" or "in Excel": an IRR, a yield to maturity or any rate with no formula is found by
  pricing at **two trial rates either side, then interpolating** (and a check where it matters),
  each step written out with its numbers; an equation is solved by algebra, the quadratic formula
  or, failing those, the same trial-and-interpolate. `tests/test_subjects.js` fails working that
  leans on a solver.
- **It's a study page, not code.** No Markdown in any field (`**bold**`, `# heading`, `` `code` ``,
  `- ` bullets): HTML fields use `<b>` and `<ul>`, plain fields stay plain words. No `<pre>` or
  `<code>`. `<div class='eq'>` is only for a few lines of working, one step a line.
  `tests/test_subjects.js` fails a plan with any of these.
- **No LaTeX, anywhere.** Not `\frac{a}{b}`, `$x^2$`, `\(…\)` or `\alpha`: the page can't show it,
  and the student sees the backslashes. Write the symbols themselves (α, β, σ, π, Σ, √, ≤, ≥, ≠, ×,
  −, ⇒) and maths as it is written by hand. `tests/test_subjects.js` fails a plan with LaTeX.
- **Maths in running text** (a marking point, a sentence of an answer, a title): `<sup>` and `<sub>`
  in HTML fields; in plain fields write `x^2`, `K^(1−α)`, `g_Y`, `C_{n+1}`, `sqrt(x)`, `<=`, and the
  page sets them as x², K¹⁻ᵅ, g_Y lowered, √x and ≤ (the Math switch, `mathInline`). A formula of its
  own goes in `<div class='eq'>`, one step a line, where it is typeset in full.
- **Plain fields** (`points`, `note`, titles) are escaped by the app, so they can't contain HTML.
- **Write maths plainly and the app will set it.** The Math switch at the top of the page turns
  every `<div class='eq'>` block and every formula on the Reference page into typeset maths:
  `a / b` is stacked, `√x` gets a bar over it, `x^2` and `C_n` are raised and lowered, and a lone
  letter becomes an italic variable. Bracket a whole numerator or denominator — `(2 − √x) / (2x)` —
  and the brackets disappear into the fraction. Nothing is needed to opt in.
  - A block whose **columns are lined up with spaces** (a sign table, a cash-flow schedule) is left
    in monospace, so those keep working: two or more lines with a gap of two or more spaces inside
    them. Write equations with single spaces and they will be set as maths.
  - `tests/test_math.js` checks this over every block in every subject.
- For maths-heavy text, `_lib/mathfmt.fields(list)` turns `x^2`, `f′ₓ` etc. into proper sub/superscripts in
  the HTML fields and cleans the plain ones.

## The mock

```python
mock=dict(day=5, hours=2, title="Mock — the 2024 paper",
          blurb="One sitting, calculator only. Mark it honestly afterwards.",
          order=["E5-Q1", "E5-Q2"],                          # question ids, in paper order
          parts=[dict(part="A", label="Questions 1–5", time="~2 h")])
```

- `day` is normally the last step, or the last before repair steps.
- Every id in `order` must be a real question, and every part must have at least one question with that `part`.
- Hold the most recent or most realistic paper back for it. Don't practise it beforehand.

## A worked example or method

```python
dict(id="m1", set="Q1", num="Method", title="Sets and Venn diagrams", topics=["sets"],
     prompt="What the question looks like, and an example.",    # HTML
     method="<ol><li>Step one…</li></ol>",                        # HTML
     working=["Step-by-step working…", "…"],                      # HTML, one entry per step
     answer="The final answer.",                                  # HTML
     trap="Where marks get lost.")                                # HTML, optional
```

`set` groups them into filter chips (e.g. an assignment or a question type).

## Highlights (the dashboard's two cards)

```python
dict(badge="6/6 years", title="Methods", body="…", view="worked", action="See the methods")
dict(badge="Sunday", title="The mock", body="…", days=[4, 5, 6], view="day", open=5, action="Open the mock")
```

- `view` is a sidebar page (`"practice"`, `"worked"`, `"plan"`, `"ref"` …) or `"day"`.
- `day` or `days` adds that step's marks and a progress bar. With `view="day"`, `open` (or the first of `days`) is the step it opens.

## What Simeon says (`lines`)

```python
lines=dict(general=["…"],                       # anywhere
           practice=["…"], ref=["…"], plan=["…"], worked=["…"], prog=["…"],   # on that page
           topics=dict(pv=["…"]),                # on a question (or a Practice filter) with that tag
           day1=["…"], day2=["…"])               # on that plan step
```

Every line must be ≤ 90 characters, the size of his speech bubble. He says hints that match
the screen about two times in three, so topic lines are worth writing: one real tip per
line, in his voice (short, dry, practical).

## Readings (optional, `readings`)

A course built on articles (an exam on forty of them, say) keeps a card for each in `readings`,
usually in `readings.py` beside the other files. `/build-subject` writes them an article at a time
when `python -m course_context readings` says the course is reading-heavy. A subject without them is
unchanged. With them, Simeon gets a **Readings** page (by theme, with search, and where the student
is with each: not read, read, can explain it), a page for each reading, each day's readings on its
step, the readings on the **Course map**, and the cards in what **Ask Simeon** is told.

```python
dict(id="jensen-meckling-1976",            # unique slug; never changed: progress hangs on it
     title="Theory of the Firm", authors="Michael Jensen and William Meckling", year=1976,
     topics=["agency"], day=3,               # declared topics (themes); the plan step it's read on
     core=True, pages=56, minutes=90,        # optional: extra reading when core=False
     claim="Ownership and control split, and the gap costs something: agency costs.",   # plain, ≤ 300
     summary="<p><b>Question:</b> …</p><p><b>Argument:</b> …</p>",                     # HTML
     concepts=["agency cost", "monitoring"],                  # optional, plain, ≤ 80 each
     limits="…",                                              # optional, plain
     links=[dict(id="fama-1980", how="answers it: markets discipline managers")],   # optional, other readings
     file="Files/Readings/Jensen Meckling 1976.pdf")         # optional: the course file
```

**Questions on readings.** A question can name the readings it draws on (`readings=["…"]`), say
what kind it is (`kind`, as for any question: `"recall"`, `"apply"`, `"explain"`, `"compare"`, `"evaluate"` or `"essay"`), and be **open**
(`open=True`): more than one good answer. Then the model answer is one strong answer, and the
marking points are what a strong answer covers, each a point that can be made in many wordings. The
page says so on the question, and Simeon marks a typed or photographed answer against the points,
crediting any equally sound argument.

`src/subjects/_template/readings.py` is a complete example. `test_subjects.js` checks them.

## Flashcards (optional, `flashcards.json`)

A subject can have a deck of flashcards: a `flashcards.json` beside its other files. It
is written by **`/make-flashcards`** (the skill, or **Make flashcards** in the Mac app),
not by hand, and a subject without it is unchanged. With it, Simeon gets a **Flashcards**
page: flip a card, say whether you knew it, and export the deck to Anki.

```json
{
  "made": "2026-09-21",                  // YYYY-MM-DD
  "from": "plan",                        // "plan" — from this subject; "export" — from the course export
  "instructions": "…",                   // optional: what the student asked for
  "topics": ["Present value", "…"],      // the deck's sections, in order
  "cards": [
    {"id": "fc-001",                     // unique, never reused: progress and Anki updates hang on it
     "topic": "Present value",           // one of `topics`
     "front": "…", "back": "…",          // the same inline HTML as questions (b, i, sup, sub, br)
     "source": "Lecture 1",              // optional: where it came from
     "tags": ["formula"]}                // optional: extra Anki tags, no spaces
  ]
}
```

- A formula goes in `<div class='eq'>…</div>`, exactly as in a question's answer, so the
  **Math** switch typesets it. Anywhere else, maths is left as typed.
- One fact per card. Fronts ≤ 200 characters, backs ≤ 600 — `test_subjects.js` enforces
  both, because a card you can't answer in one breath isn't a flashcard.
- No two cards with the same front.
- Every number checked, as everywhere else in a subject.
- The Anki export keys each card on its id, so re-importing an updated deck updates the
  cards already in Anki instead of adding a second copy. Change an id and Anki sees a
  new card.

`src/subjects/_template/flashcards.json` is a complete example.

## A summary (optional, `summary.json`)

A subject can have a summary of the whole course, for the day before the exam: a
`summary.json` beside its other files. It is written by **`/make-summary`** (the skill, or
**Make a summary** in the Mac app), not by hand, and a subject without it is unchanged. With
it, Simeon gets a **Summary** page, and on the day before the exam Today opens with it.

```json
{
  "made": "2026-10-27",                  // YYYY-MM-DD
  "from": "plan",                        // "plan" — from this subject; "export" — from the course export
  "instructions": "…",                   // optional: what the student asked to focus on, in their words
  "top": ["…", "…", "…"],                // 1–5 lines: if you only remember these
  "topics": [                            // the course's topics, in the order it teaches them
    {"name": "Present value",            // short, as the course names it; none twice
     "tag": "pv",                        // optional: the plan's own topic key, so your marks can point at it
     "gist": "…",                        // one to three sentences: what the topic is about
     "points": ["…"],                    // 2–8 key ideas, one each
     "formulas": ["<div class='eq'>…</div>"],   // optional: the formulas to have ready
     "methods": [{"type": "…", "how": "…"}],    // optional: a question type the papers ask, and how to answer it
     "traps": ["…"],                     // optional: the mistakes that cost marks
     "source": "Lectures 1–2"}           // optional: where it's taught
  ],
  "lastDay": ["…"]                       // optional: what to do the day before (and the morning of) the exam
}
```

- Every text is the same inline HTML as questions (b, i, sup, sub, br); a formula goes in
  `<div class='eq'>…</div>`, so the **Math** switch typesets it.
- It is a summary, read in an evening: `gist` ≤ 400 characters, each point, trap and line of
  `top` or `lastDay` ≤ 300, each method's `how` ≤ 500, and no more than 20 topics —
  `test_subjects.js` enforces them.
- `tag`, where given, is one of the subject's `topics` keys.
- Every number checked, as everywhere else in a subject.

`src/subjects/_template/summary.json` is a complete example.

## Your notes (optional, `notes.json`)

A subject built with the student's own notes (**`/build-subject-with-notes`**, or **Your
notes** on the Mac app's build page) keeps them in a `notes.json` beside its other files.
A subject without it is unchanged. With it, Simeon gets:
- a **Your notes** page
- a link from each day to the notes that cover it
- the notes on the **Course map**
- the notes on a question's topics or a day, handed to **Ask Simeon**

```json
{
  "made": "2026-09-22",                   // YYYY-MM-DD
  "source": "Finance notes.docx",         // the file they came from
  "sections": [
    {"id": "n-01",                        // unique, a slug
     "title": "Lecture 1 – Present value",  // ≤ 120 characters
     "topics": ["pv"],                    // this subject's topic tags it covers (or none)
     "days": [1],                         // the plan steps that teach it (or none)
     "body": "…",                         // plain text, ≤ 30,000 characters: "- " bullets, "## " sub-headings
     "flags": [{"kind": "exam", "text": "…"}]}   // exam | confused | highlight, one line each (≤ 300)
  ]
}
```

- **Getting the notes out of Google Docs:** File → Download → **Microsoft Word (.docx)**, with
  **Tab** set to **All Tabs**. Left on Current Tab, only the open tab downloads.
- The bodies are the student's own words, kept as they wrote them.
- `python -m course_context notes <file> -o <dir>` (in `local/`) makes the draft this is
  built from, with no AI.
- `src/subjects/_template/notes.json` is a complete example.
- The notes end up in `Simeon.html` with the rest of the subject. Anywhere a plan goes, its
  notes go too.

## The aim it was built for (optional, `goal.json`)

When the Mac app builds or updates a plan, it saves the aim the student chose as `goal.json` beside the plan's files:
`{"aim": "pass" | "good" | "top", "say": "their words", "at": "<ISO time>"}`. `subjects/__init__.py` carries it as
`buildGoal`; the page saves it into the plan's progress once, unless the student has set an aim there since. A file
with any other `aim`, or no `at`, is ignored. Without the file, nothing changes.

## Where a number comes from (optional, `traces.json`)

Written by `python -m course_context traces <id> --work <folder>` at the end of a build: for each question id, how
the model answer's figures were worked out (`{"v": 1, "questions": {"<qid>": [{"v": value, "f": formula, "in": [{"k", "v", "on"}], "src": source}]}}`),
kept only where a figure matches one the answer shows. Display only: it never changes a question, answer or marking
point. `subjects/__init__.py` carries it as `traces`; see **Where a number comes from** in `docs/features.md`.

## Versions (`history.json`, `source.json`)

A plan is built once and can then be **updated** as the course goes on, with the
`/update-subject` skill (or **Update a plan** in the Mac app). `src/versions.py` keeps track,
and writes two files beside the subject's own. Neither is written by hand.

- **`history.json`**: one entry per version, the plan's log. Simeon carries it, and shows
  the latest update on the dashboard as **What's new**, with its new steps and questions
  marked "new".
  ```json
  {"versions": [
    {"version": 1, "date": "2026-09-01", "kind": "build", "export": "Simeon - BE602 ….zip",
     "summary": "Lectures 1–4", "totals": {"questions": 40, "days": 12}},
    {"version": 2, "date": "2026-10-15", "kind": "update", "summary": "Lectures 5–8, the 2025 paper",
     "added": {"questions": ["E25-Q1"], "days": [9, 10]}, "changed": {"questions": ["E24-Q3"]},
     "removed": {"questions": []}, "totals": {"questions": 52, "days": 14}}]}
  ```
  `kind` is `build`, `update` or `restore` (a restore carries `restored`: the version it
  went back to). A plan built before the history began gets a first entry dated `null`.
- **`source.json`**: the export the plan now reflects — its Canvas course and a fingerprint
  of each file in it, not the files. The next update compares a newer export with it
  (`python -m course_context diff`) to find what's new.

Before a plan changes, `versions.py snapshot` copies its folder to
`src/subjects/.versions/<id>/v<N>/`, and `versions.py restore <id> <N>` puts one back.
That folder is never loaded as a subject, and git ignores it.

An update never changes the subject's `id` or a question's `id`, and doesn't delete
questions, so saved progress stays where it is. `test_subjects.js` checks `history.json`.

## A course still being taught (`ongoing`)

Set it when the export shows teaching still to come, so the plan holds only part of the course: sessions or lectures in
the course's schedule with no material yet, later handouts in `missing.json`. Not for a finished course that's just missing
some files. While it's there, with Your time set, Simeon doesn't spread the plan out to the exam: what's here is done before
the next lecture, and the days after stay free until an update adds more.

```python
'ongoing': {'still': 'Sessions 2–9',                       # what's still to be taught, plain text, ≤ 120 characters
            'dates': ['2026-11-10', '2026-11-17']}         # optional: the teaching dates still to come, as the course gives them
```

Leave out `dates` unless the course gives them: Simeon then aims a week or so ahead. Past the last date it paces to the
exam again. Take `ongoing` out when the last of the teaching is in the plan. `test_subjects.js` checks it.

## Question types (`labels.json`)

Written by the build (step 6) beside the subject's files, from the questions it has just written. The study page arranges
the last week before the exam by it, with no AI: past papers by question type, the kind the papers ask most first, and in
the last two days only the three commonest; Practice filters by it. Optional: a plan without one works as before.

```json
{
  "types": {"poverty_measures": "Calculate and compare poverty measures"},
  "qtype": {"S25-3": "poverty_measures"},
  "needs": {"poverty_traps": ["poverty_measures"]}
}
```

- `types`: 1 to 20 (a build writes 3 to 12), a slug of letters, digits, `_` and `-`, and a name of at most 80 characters,
  as the exam asks it. Every type is used.
- `qtype`: every question with marks has one, twins too; only the plan's own question ids.
- `needs`: a topic tag and the topic tags to understand first, only the plan's own, with no loops.

How often a type comes up isn't written: the page counts the past papers (`year`) its questions are on.

## What the export is missing (`missing.json`)

Material the course names but the Canvas export doesn't have: files that failed to
download, papers and solutions "on the course website", readings and the textbook. Not
Canvas files the student can't open either: those aren't theirs to find, so they're left out
(and the apps leave out any an older build listed). A build writes it when there is anything; an update takes out what has
since turned up. Simeon shows it on the plan's dashboard, and the Mac app after a build,
with how to add them (one folder, **Update a plan**, **Your own files**).

```json
{"made": "2026-10-04",
 "items": [
   {"what": "Exam 2023 with solutions",                       // what it is, ≤ 160 characters
    "where": "Announcement, 12 Sep: \"on the course website\"",  // where the course names it, ≤ 200
    "kind": "paper",       // paper | solutions | reading | slides | other
    "why": "elsewhere"}    // failed | elsewhere | named
 ]}
```

`why`: **failed** (it wouldn't
download), **elsewhere** (a link to another site, or "on the course website"), **named**
(mentioned, with no file or link at all, like a textbook chapter). `test_subjects.js` checks it.

## A friend's plan, from before (`shared.json`)

Plans aren't shared any more: each is built from the student's own course (docs/features.md, Why there's no
sharing). A plan added from a friend's file before October 2026 stays as it was: `subject.json` (the plan),
loaded by a three-line `__init__.py`, and `shared.json` (who it came from), which the page no longer shows.
Updating it from the student's own export removes `shared.json`.

## Copyright

A subject is built from a course's own material: past papers, solutions, slides.
That belongs to the school and its publishers, and is for your own revision only:
- keep subjects private
- don't put a copy of Simeon with real subjects anywhere public
- for graded work that's still open, list the task and leave the solution out
