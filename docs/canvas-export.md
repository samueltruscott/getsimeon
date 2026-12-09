# How Simeon gets a course from Canvas

Simeon never scrapes Canvas's web pages and never sees a password. He reads a course through
**Canvas's own REST API** (`/api/v1/…`), from inside a signed-in Canvas tab, as the student. The
result is one zip, `Simeon - <course>.zip`: the course as Markdown notes plus its files, with
`course.json` describing it as data. Everything a plan is built from starts there.

There is **one copy of the export logic**, `extension/mapper.js`. Three hosts run it unchanged:

| Host | Where mapper.js runs | Adapter | Zip lands in |
|---|---|---|---|
| Chrome extension (`extension/`, not released) | a content script in a real Canvas tab | `bridge.js` + `background.js` | Downloads |
| Mac app (`local/mac-app/`) | a `WKWebView` signed in to Canvas | `Resources/canvas-bridge.js` + `CanvasExport.swift` | Application Support → Simeon → Courses |
| Windows/desktop app (`desktop/`) | a Tauri Canvas window (WebView2) | `src-tauri/scripts/canvas-bridge.js` + `src-tauri/src/canvas.rs` | Documents\Simeon |

The Mac app copies `mapper.js` and `lib/jszip.min.js` (JSZip 3.10.1) from `extension/` into its bundle at build time
(`local/mac-app/build.sh`). Windows reads them at run time from the Simeon folder (`extension/`, or
`local/mac-app/Resources/canvas/` in the copy handed out: `scripts` in `canvas.rs`). Either way a change to the
export is made once.

---

## 1. Why it runs inside Canvas

Canvas only answers someone signed in, and its API is same-origin to the Canvas site. Two limits
shape everything:

- Simeon's page (`Simeon.html`, a `file://` page, or getsimeon.com) is another origin with none of
  the student's Canvas cookies. It can't call Canvas.
- A `file://` page can't message an extension directly at all.

So the export runs **on Canvas's own origin**, with the session the student already has (or signs
in to once in the app's web view: SSO, MFA, whatever the school uses). Every API call is a plain
`fetch(url, { credentials: 'include' })`. There are no API tokens, no developer keys, no OAuth app.

**Auth is only the session cookie.** Nothing about it is stored by Simeon. In the apps, the web
view's own data store keeps the session between launches (`websiteDataStore = .default()` on the
Mac), the same as a browser would.

---

## 2. The message chain

### Chrome extension

```
Simeon page ──postMessage──▶ bridge.js ──runtime message──▶ background.js
(file://, Simeon.app or                                         │ finds a Canvas tab, or opens
 getsimeon.com)                                                 ▼ one in the background
                                                 mapper.js in the Canvas tab
            ◀── bridge.js ◀── background.js ◀──── SIMEON_EVENT: progress … done | error
                                                 zip ──▶ Downloads (blob + <a download>)
```

- **`bridge.js`** is matched on `file:///*` and `https://getsimeon.com/*`, but does nothing unless
  the page has `<meta name="simeon-app">` (every local file matches `file:///*`). It forwards
  `{ simeon: 'page', type: 'hello' | 'courses' | 'export' | 'open-canvas' }` to the service worker
  and posts replies and events back with `window.postMessage`.
- **`background.js`** finds a Canvas tab (`*://*.instructure.com/*`, preferring the last host seen,
  stored as `canvasHost`; `sse.instructure.com` until then). It pings it (`SIMEON_PING`) every
  500 ms for up to ~20 s. A tab opened before the extension was installed never got the content
  script, so after two failed pings on a loaded Canvas tab it injects `jszip.min.js` + `mapper.js`
  with `chrome.scripting`. `mapper.js` guards with `window.__simeonMapper` so it never runs twice.
  - `quiet` (the home screen's first look) never opens a tab and gives up after ~4 s.
  - If Canvas never answers, it's nearly always the school's sign-in page: the tab is brought to
    the front and the error carries `login: true`.
- **`mapper.js`** answers three messages:
  - `SIMEON_PING` → `{ ok, host }`
  - `SIMEON_COURSES` → checks `/api/v1/users/self` (401 = signed out), then lists courses
  - `SIMEON_EXPORT` → replies `{ ok, started }` **at once**, then reports through `SIMEON_EVENT`
    messages (`progress`, `done`, `error`) addressed to the Simeon tab that asked (`replyTo`).
    A `progress` event carries English `text` and, beside it, the same as data: `step` (`course`, `load`,
    `modules`, `pages`, `topics`, `replies`, `resolve`, `notes`, `nofiles`, `files`, `external`, `zip`,
    `save`) with `n`, `done`/`total`/`failed`, `size` or `name`. An `error` (and a failed `SIMEON_COURSES`
    or `SIMEON_EXPORT` answer) carries a `code`: `login`, `course` (with Canvas's `status`), `nocourse`,
    `notcourse`. Each app words them in the student's language (the page's `canvasSays`, the Mac's
    `CanvasExporter.says`, Windows' `exportSays`, which also works the bar out from `step`/`done`/`total`);
    the English `text` is for the extension's popup and anything without a code.

Nothing waits on one long-lived message: a course with its files takes minutes, longer than the
MV3 service worker's idle timeout. Each event wakes the worker again.

### The apps

The apps have no extension, so their `canvas-bridge.js` stands in for the two things a content
script expects:

1. **`window.chrome.runtime`** (and a no-op `chrome.storage.local`). `sendMessage` of a
   `SIMEON_EVENT` is posted to the app; a `FETCH_EXTERNAL` is handed to the app and answered later
   through `window.__simeonReply(id, resp)`. The app asks mapper.js things through
   `window.__simeonAsk(msg)`, which calls mapper.js's listener exactly as Chrome would.
2. **A browser that saves `<a download>`.** The bridge wraps `URL.createObjectURL` to remember blobs
   it made, and `HTMLAnchorElement.prototype.click` to catch a click on one of those with
   `download` set. The zip's bytes then go to the app as base64 in **3 MB slices** (`zipStart`,
   `zipChunk`…, `zipEnd`); the app reassembles them (`ZipInbox`) and writes the file atomically.
   Any other click on the page behaves normally.

On the Mac, the scripts are evaluated in an **isolated content world** (`WKContentWorld "simeon"`),
so none of these overrides are visible to Canvas's own scripts. Each ends on `;0;` because
`evaluateJavaScript` on macOS 14 traps when a script's last value is `undefined`.

The Mac web view loads `https://<host>/`, and on every finished navigation that is back on the
Canvas host it re-injects (a new page is a new JS world) and lists the courses. Sign-in pop-ups
("Sign in with Microsoft") are loaded in the same view. `inactiveSchedulingPolicy = .none` keeps
the export at full speed after its sheet closes and the web view is off screen (`CanvasJob`).

Windows adds two things (`canvas.rs`):

- **Canvas file downloads go through the app.** `/files/:id/download` redirects to Amazon S3, and
  WebView2 (Chromium) blocks the page from reading that cross-origin response. The bridge wraps
  `window.fetch` for same-host `GET …/files/:id/download` only; the app fetches it with the
  window's own Canvas cookies **sent to the Canvas host only**, follows up to 8 HTTPS redirects
  without them, and streams the bytes back in 6 MB pieces (`__simeonPart`). Status and
  `X-Rate-Limit-Remaining` are passed through, so mapper.js's back-off still works.
- WebView2's background throttling is switched off (`BROWSER_ARGS`), and closing the Canvas
  window mid-export only hides it. Each progress line is logged with its time in `canvas.log`.

The Mac's WebKit doesn't enforce that cross-origin block, and the extension has
`host_permissions: ["<all_urls>"]`, so neither needs this.

---

## 3. Being polite to Canvas: `cfetch`

Every request mapper.js makes goes through `cfetch` (`mapper.js:18`):

- **At most 3 requests in flight** across the whole export (`CANVAS_AT_ONCE`). A slot is handed
  straight to the next waiter on release. `pMap` (the parallel loops below) also uses 3.
- **Backs off when Canvas says so.** A `429`, or a `403` whose body says "rate limit", waits
  1 s, 2 s, 4 s, 8 s, 16 s (capped at 30 s) and tries again, up to 5 retries.
- **Watches the budget.** When `X-Rate-Limit-Remaining` drops below 150 it pauses 1 s, below 50
  it pauses 3 s, before carrying on.
- **Read-only.** Every call is a `GET`. Nothing is posted, submitted or changed on Canvas.

`fetchAll(path)` follows Canvas's pagination: it requests `per_page=100` and keeps following the
`Link: <…>; rel="next"` header until there is none. A non-OK page ends the list quietly (so a
403'd endpoint yields `[]`, not a failure).

---

## 4. The course list

```
GET /api/v1/users/self                                   (401 → "Sign in to Canvas")
GET /api/v1/courses?enrollment_type=student&state[]=available&include[]=term&per_page=100
GET /api/v1/calendar_events?context_codes[]=course_:id…&type=event&start_date=…&end_date=…   (ten courses at a time)
```

Each course becomes `{ id, name, code, term, termEnd, exam }`. Canvas returns one entry per enrollment, so the
term (dropped when it is "Default Term") tells the same course apart across semesters. `termEnd` is the term's (or
course's) end date; `exam` is the course's next exam on its own calendar (`nextExams`: calendar events from today on,
ten courses a request, titles such as exam, tenta, tentamen, resit; `''` when none or the calendar can't be read). The
list is sorted by `byExam`: nearest exam first, then courses whose term hasn't ended (soonest first), then the rest in
Canvas's order.

---

## 5. The export, step by step (`generateMap`)

### 5.1 The course and its lists

```
GET /api/v1/courses/:id?include[]=syllabus_body&include[]=term&include[]=teachers
```

Then, all at once (still three on the wire at a time), each falling back to `[]`:

| Endpoint | Used for |
|---|---|
| `/courses/:id/modules?include[]=items` | modules and their items, in order |
| `/courses/:id/assignments` | assignments, descriptions, attachments, rubrics |
| `/courses/:id/pages` | the page list (often **404**: see 5.2) |
| `/courses/:id/discussion_topics` | discussions |
| `/courses/:id/discussion_topics?only_announcements=true` | announcements |
| `/courses/:id/files` | the file list (often **403**: see 5.4) |
| `/courses/:id/folders` | folder paths (only when files are included) |
| `/courses/:id/assignment_groups?include[]=assignments` | `Grading.md` |
| `/calendar_events?context_codes[]=course_:id&type=event&all_events=true` | `Calendar.md` |
| `/courses/:id/users?enrollment_type[]=teacher&enrollment_type[]=ta` | who's staff, for names out |

The last three were added in October 2026 and are not yet confirmed against SSE's live Canvas;
each fails quietly to nothing (see `extension/CLAUDE.md`).

### 5.2 Pages, even when the Pages tab is off

Many instructors disable the Pages tab, so the list 404s, but each page is still readable by its
slug. The set of slugs is the **union** of the page list and every module item of type `Page`
(its `page_url`). Each is fetched with `GET /courses/:id/pages/:slug`.

### 5.3 Discussions and announcements

- Announcements are removed from the discussion list by id.
- A topic listed with an empty `message` is fetched again on its own
  (`/discussion_topics/:topic`), which also brings its attachments.
- Every topic's replies come from `/discussion_topics/:topic/view`: the whole entry tree, with
  nested `replies`, plus a `participants` array, in one call.

### 5.4 Finding every file

Instructors often disable the Files tab (`/files` → 403), so slides live elsewhere. File ids are
**gathered from every source and unioned** in `fileById`:

1. **The Files API**, when it answers.
2. **Module items** of type `File` (`content_id`).
3. **Attachments** on assignments, discussions, announcements, and on individual replies in the
   view tree (`entry.attachment` / `entry.attachments`).
4. **Links in HTML.** `extractFileRefs(html)` reads every body: the syllabus, assignment
   descriptions, pages, discussion and announcement messages, every reply, and each module item's
   `external_url`.
   - A DOM pass over `a[href]`, `a[data-api-endpoint]`, `img`, `source`, `iframe`, `embed` and
     `object[data]` matches `/courses/<c>/files/<id>` and `/files/<id>`.
   - A regex pass catches plain-text URLs the DOM walk missed.
   - It returns `{ id, courseId, name }`, not just the id: **the origin course and the link text
     matter**, because instructors paste pages from older course instances, so a link can point at
     a file in another course.

Each id still without metadata is resolved, in order:

1. `/courses/<origin course>/files/:id` (from the scraped link, when it's another course)
2. `/courses/<this course>/files/:id`
3. `/files/:id`

If none answers, the student has no access (the file lives in a course they aren't in). It's kept
as a **`restricted`** stub with the scraped name and origin course, and listed in
`Files Index.md` with an "open in Canvas" link rather than dropped. Nothing can download these,
not even the student clicking the link.

### 5.5 Downloading files (only with *include files*; the apps always include them)

Each non-restricted file is fetched by trying, in order, until one is OK:

1. `file.url` (the signed CDN link from the metadata)
2. `/courses/<origin course>/files/:id/download?download_frd=1`
3. `/courses/<this course>/files/:id/download?download_frd=1`
4. `/files/:id/download?download_frd=1`

Those redirect to S3/CloudFront, which is why the extension needs `<all_urls>`; without it they
fail silently. Each downloaded file gets a SHA-256 (`crypto.subtle`) for `course.json`.

Its path in the zip mirrors Canvas's folders: `/folders` gives `full_name`
(`"course files/Lectures/Week 1"`), the `course files/` root is stripped, and the file goes under
`Files/Lectures/Week 1/…`.

### 5.6 Files hosted off Canvas

Pages often link straight to publisher and library PDFs. `extractExternalFiles(html)` collects
absolute `http(s)` links that aren't on `instructure.com`, aren't Canvas file links, and either
end in a document extension (`pdf`, `docx`, `pptx`, `xlsx`, `csv`, `zip`, `epub`, `txt`, `rtf`,
`od*`…) or carry a `download` attribute.

The Canvas page can't fetch these (CORS), so each goes out as `FETCH_EXTERNAL`:

- the extension's service worker, the Mac app (`URLSession`, `httpShouldHandleCookies = false`)
  or the Windows app (`fetch_external`) fetches it **with no cookies**, so the student's session
  never reaches a third-party site
- each is capped at **40 MB**; bigger ones stay a link
- they land in `Files/External/`, named from the URL or the content type, de-duplicated with
  ` (n)`, and are listed in `Files/External Files.md`

### 5.7 Names out

Always on from the apps (they no longer send `keepNames` in `SIMEON_EXPORT`; it's still read, for developers). With names out:

- staff are the union of the course's `teachers` and the `/users` teacher/TA list (`TEACHERS`)
- a reply by staff is written **The lecturer**; anyone else is **Student A, B, …**, lettered per
  thread so a conversation still reads
- `course.json` has `teacher_count`, not names
- every name seen goes in `_names.json` (`{ lecturers, students }`) at the zip's root. The engine
  (`local/course_context/names.py`) replaces those names in every text before any AI stage, then
  deletes the file.

With names kept, the author's name is written, marked **(teacher)** for staff.

### 5.8 Building the zip

HTML bodies become Markdown with a small DOM walker (`htmlToMd`: headings, lists, tables, code,
links, images; scripts and styles dropped). Each note starts with YAML frontmatter (`type`,
`course`, `url`, dates, `tags`) that the engine reads.

```
Simeon - <course>/
  Course Index.md        type: index — every module, assignment, page, topic; links to the rest
  Map.md                 a Mermaid diagram of the modules (first 6 items of each)
  Syllabus.md
  Calendar.md            exams first (exam/tenta/resit/midterm…), then sessions; rooms merged
  Grading.md             assignment groups, with weights when the course applies them
  Modules/NN - <name>.md items in order, as [[wiki links]] to the notes below
  Assignments/<name>.md  points, due date, submission types, description, Rubric section
  Pages/<title>.md
  Discussions/<title>.md replies as nested blockquotes
  Announcements/<title>.md
  Files/…                the downloaded files, in Canvas's folders
  Files/Files Index.md   every file: name, type, size, local link / Canvas link / restricted
  Files/External/…       off-Canvas files
  Files/External Files.md
  course.json            the course as data (below)
  _names.json            names out only; deleted by the engine
```

The zip is made with JSZip (`DEFLATE`, level 6) as a **blob** and handed over with
`URL.createObjectURL` + an `<a download>` click. Not base64 through `chrome.downloads`: message
passing caps at about 64 MB, and a blob handles multi-GB courses.

### 5.9 `course.json`

Written while exporting, so a build doesn't have to work the course out from file names (`v: 1`):

- `course`: id, name, code, term, start and end
- `modules`: each in order, with `unlock_at` and its items' titles and types
- `files`: for each, its path in the zip (or `null`), Canvas id, **module and position** (from a
  module `File` item, or else from the page, assignment or discussion it was linked from, when
  that is in a module), dates, size, SHA-256, `restricted`, and a guessed **`kind`**: `info`,
  `solutions`, `exam`, `seminar`, `case`, `reading`, `assignment`, `lecture` or `other`, from the
  name, then the path, then the module name (English, Swedish and Dutch words)
- `duplicate_of`: the same bytes seen earlier
- `older_version_of`: the same name stem without version marks ("v2", "final", "updated"…), the
  annotated copy first, then the newest
- `solution_pairs`: each exam or seminar file matched to its solutions by name
- `calendar`, `grading`, and `teachers` or `teacher_count`

`kind`, `duplicate_of`, `older_version_of` and `solution_pairs` are guesses, and the file says so.

---

## 6. What happens to the zip next

The apps keep it, one per course under the extension's name (a new export replaces the old): the Mac in
`~/Library/Application Support/Simeon/Courses` (`CanvasExporter.folder`; older copies used Documents → Simeon, where
those exports stay), Windows in Documents\Simeon. The engine's first stage, `course_context` `ingest`
(`local/course_context/ingest.py`), walks the unzipped folder: every `.md` becomes an item typed
from its frontmatter (or its top folder), PDFs and Office files become binary items for
`extract`, and `Course Index.md` and `Modules/` give the hierarchy. When a plan is updated,
`changes.py` compares a new export with the one the plan was built from (ignoring
`course.json`'s export time).

---

## 7. Diagnostics

Every export logs structured objects in the Canvas tab's console (DevTools on the Canvas tab for
the extension; `canvas.log` on Windows has the progress lines):

| Log | What it says |
|---|---|
| `Simeon pages:` | slugs from the list vs. from modules |
| `Simeon discussion replies:` | topics that had replies |
| `Simeon data:` | counts of modules, assignments, pages, discussions, announcements |
| `Simeon file discovery: {…}` | files per source, scraped refs per body type, cross-course refs, restricted, external, total |
| `Simeon download summary:` | ok / failed / restricted |
| `Simeon external download summary:` | ok / failed |
| `Simeon course data:` | grading groups, calendar events, teachers, rubrics, fingerprinted files (`'failed'` when an endpoint gave nothing) |

When files go missing, start with `Simeon file discovery`. All zeros usually means the material
is in an external tool (Panopto, SCORM…) the Canvas API doesn't expose. A per-file
`Simeon file <id> HTTP <status> from <url>` warning shows which download route failed.

---

## 8. Tests

```bash
node tests/test_extension.js        # the extension folder: manifest, scope, the bridge's guard
node tests/test_extension_e2e.js    # the real extension in headless Chrome against a fake Canvas
bash local/mac-app/tests/run.sh     # includes test_canvas_bridge.swift: the Mac bridge on a blank page
```

The end-to-end test loads the extension over the DevTools pipe (`Extensions.loadUnpacked`),
serves a fake Canvas and the Simeon page over local HTTPS, and covers a Canvas tab opened before
the extension, no Canvas tab at all, and a signed-out Canvas.

## Where to change things

- What's fetched or how it's written: `extension/mapper.js` (all three hosts pick it up).
- How the page reaches Canvas: `bridge.js` / `background.js` (Chrome), `CanvasExport.swift` +
  `Resources/canvas-bridge.js` (Mac), `canvas.rs` + `scripts/canvas-bridge.js` (Windows).
- Canvas behaviour learned the hard way: `extension/CLAUDE.md`. Verify against the live Canvas
  before relying on a new endpoint; API behaviour differs per course.
