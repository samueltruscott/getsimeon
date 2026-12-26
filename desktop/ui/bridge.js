// The window's way to the Rust core. Inside the app: Tauri's invoke and events. Opened as a plain
// page in a browser (to look at the screens), a stand-in with made-up answers, so every screen
// can be seen and tested without the app.
(function () {
  const T = window.__TAURI__;
  if (T && T.core) {
    window.simeon = {
      call: (cmd, args) => T.core.invoke(cmd, args || {}),
      on: (name, fn) => T.event.listen(name, e => fn(e.payload)),
      real: true,
    };
    return;
  }
  // ?theme=light|dark, ?counts=yes, ?screen=build…: for screenshots of the stand-in
  const Q = new URLSearchParams(location.search);
  const settings = { assistant: "claude", counts: Q.get("counts") || undefined };
  if (Q.get("terms") === "yes") { settings.aiTermsAccepted = "2026-10-16"; settings["trainingOffConfirmed.claude"] = "2026-10-16" }
  let job = Q.get("job") === "running"
    ? { running: true, kind: "build", step: 3, of: 8, stepLabel: "Finding the past papers", log: ["Ready — Opus 5.5", "== Reading the course"], estimate: 1800, started: Date.now() - 300000, canContinue: false }
    : Q.get("job") === "done" ? { running: false, kind: "build", report: "Your plan covers all 14 lectures and the five past papers.\nTwo readings were behind a login: add them under Your own files.", plan: "fin101", log: [] }
    : { running: false, kind: "", step: 0, of: 8, log: [], estimate: 2700, started: 0, canContinue: false };
  const listeners = {};
  const fire = (n, v) => (listeners[n] || []).forEach(f => f(v));
  const plans = [
    { id: "fin101", name: "Example Accounting Course", code: "", title: "Example Accounting Course", deck: 0, days: 14, exam: "",
      topics: ["Liquidity & budgets", "Working capital & CCC", "Profitability & DuPont", "Leverage & financial risk", "Growth & financing", "Reading the reports",
               "Untaxed reserves", "Acquisitions & PPA", "Consolidation adjustments", "Goodwill: IFRS vs K3", "GHG emissions & scopes", "Sustainability reporting & targets"],
      tags: [] },
  ];
  // the Mac app's screenshot example (site/shots/mac-welcome), so the two can be laid side by side
  const iso = n => { const d = new Date(); d.setDate(d.getDate() + n); return new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10) };
  const today = {
    date: iso(0), layout: null,
    dates: { [iso(0)]: 3, [iso(-1)]: 4, [iso(-2)]: 2, [iso(-3)]: 5, [iso(-4)]: 1 },
    plans: [
      { id: "fin101", name: "Example Accounting Course", title: "", colour: "#3E6FD8", icon: "coins", unit: "Day", days: 14, exam: iso(12),
        today: { day: 2, title: "The monthly liquidity budget", total: 6, done: 2, mins: 40 }, next: { day: 3, title: "Working capital", total: 5, done: 0, mins: 35 }, studied: 2, finished: false },
    ],
    // This exam season (the page's seasonSummaryOut), and when it last changed there
    season: [{ id: "fin101", name: "Example Accounting Course", colour: "#3E6FD8", date: iso(12), plan: true, state: "", mins: 40, own: 0 },
             { id: "xlaw", name: "Business Law 1", colour: "", date: iso(14), plan: false, state: "", mins: 0 }],
    seasonAt: 1, time: { hours: 3, assumed: false, each: 1.5, at: 1, weekend: null, off: [0], away: [iso(5), iso(6)], starts: {}, aims: { fin101: "good" } },
    // Past exams (the page's seasonPastOut)
    seasonPast: [{ id: "mac201", name: "Macroeconomics", date: iso(-20), finished: false, done: 31, total: 40 }],
  };
  // your time, study reminders and Put a day back, as the app keeps them (time_share, remind_share, backups), for the preview
  let timeShare = { at: 0, own: {} };
  let remindShare = Q.get("remind") === "none" ? { at: 0, remind: {} } : { at: 1, remind: { on: true, via: "app", times: ["18:00"], pause: "", say: { step: true, left: true, exam: true } } };
  let restoreAsk = null;
  // the season as set up on the home screen (season_share), kept here for the preview
  let seasonShare = Q.get("today") === "0" ? { at: 0, exams: [], done: {} } : { at: 0, exams: [{ id: "xlaw", name: "Business Law 1", date: iso(14) }], done: {} };
  const answers = {
    app_info: () => ({ lang: settings.language && settings.language !== "auto" ? settings.language : (navigator.language || "en").slice(0, 2), platform: "preview", root: "/Users/you/Simeon", release: null, assistant: settings.assistant,
      serverError: null, answered: 0, name: "Alex", prefs: { at: 0, theme: Q.get("theme") || "auto" }, settings, port: 8765,
      counts: { ask: !settings.counts, on: settings.counts === "yes", can: true } }),
    counts_choose: a => { settings.counts = a.yes ? "yes" : "no" },
    connection: () => ({ assistant: settings.assistant, name: settings.assistant === "codex" ? "ChatGPT Codex" : "Claude Code",
      account: settings.assistant === "codex" ? "ChatGPT" : "Claude", path: settings.assistant === "codex" || Q.get("conn") === "none" ? null : "/Users/you/.local/bin/claude",
      version: "2.1.300", signedIn: Q.get("signedin") !== "0", installCommand: "irm https://claude.ai/install.ps1 | iex; claude auth login",
      signInHint: "Sign in with your Claude account (Pro or Max) and press Authorize.",
      models: [{ id: "claude-opus-5-5", name: "Opus 5.5", about: "the most careful reader" }, { id: "claude-sonnet-5-5", name: "Sonnet 5.5", about: "faster, usually enough" }], everyday: "" }),
    set_setting: a => { settings[a.key] = a.value },
    set_pref: () => true,
    season_share: () => seasonShare,
    season_base: () => seasonShare.exams,
    delete_plan: a => { seasonShare = Object.assign({}, seasonShare, { at: Math.max(Date.now(), (a.pageAt || 0) + 1), gone: (seasonShare.gone || []).concat([a.plan]) }) },
    set_season_share: a => { const d = Object.assign({}, seasonShare.dates || {}, a.dates || {});
      seasonShare = { at: Math.max(Date.now(), (a.pageAt || 0) + 1), exams: a.exams || seasonShare.exams, done: Object.assign({}, seasonShare.done, a.done || {}), dates: d,
        names: Object.assign({}, seasonShare.names || {}, (a.plans || {}).names || {}), hide: Object.assign({}, seasonShare.hide || {}, (a.plans || {}).hide || {}), gone: seasonShare.gone || [],
        ...(a.build ? { build: a.build } : {}), ...(a.bring ? { bring: a.bring } : {}) }; return true },
    time_share: () => timeShare,
    set_time_share: a => { timeShare = Object.assign({}, timeShare, { at: Date.now(), own: a.own }); if (a.hours != null) timeShare.hours = a.hours; else delete timeShare.hours; return true },
    set_time_all: a => { const t = a.time; timeShare = { at: Date.now(), own: t.own || {}, weekend: t.weekend == null ? -1 : t.weekend, off: t.off, away: t.away, starts: t.starts, aims: t.aims };
      if (t.hours != null) timeShare.hours = t.hours; return true },
    remind_share: () => remindShare,
    set_remind_share: a => { remindShare = { at: Date.now(), remind: a.remind }; return true },
    restore_state: () => ({ days: [0, -1, -2, -3].map(iso), ask: restoreAsk, done: null }),
    restore_ask: a => { restoreAsk = a.day ? { day: a.day, at: Date.now() } : null; return true },
    list_plans: () => Q.get("plans") === "0" ? [] : plans,
    today: () => Q.get("plans") === "0" || Q.get("today") === "0" ? null : today,     // today=0: a plan just built, the page never opened
    plan_missing: () => ({ items: [{ what: "Reading list, week 3", why: "restricted" }, { what: "Exam 2023 (on the course website)", why: "elsewhere" }] }),
    newest_export: () => "/Users/you/Downloads/Simeon - Example Accounting Course.zip",
    pick_file: () => "/Users/you/Downloads/Simeon - Corporate Finance.zip",
    pick_folder: () => "/Users/you/Documents/Finance papers",
    pick_files: () => ["/Users/you/Downloads/Exam 2023.pdf", "/Users/you/Downloads/Exam 2023 solutions.pdf"],
    folders_of: a => a.paths.map(p => !/\.[a-z0-9]+$/i.test(p)),
    job_state: () => job,
    job_estimate: () => 2700,
    checkpoint: () => null,
    forget_build: () => null,
    // the system's own dialog, in a browser: the browser's, with the first button as OK and the last as Cancel
    ask_choice: a => (window.confirm(a.title + "\n\n" + a.message) ? 0 : a.buttons.length - 1),
    cancel_job: () => { job = { ...job, running: false, error: "Stopped." }; fire("job", job) },
    pause_job: () => { job = { ...job, running: false, paused: true, canContinue: job.kind === "build", canContinueUpdate: job.kind === "plan_update" }; fire("job", job) },
    start_job: a => {
      job = { running: true, kind: a.req.kind, assistant: settings.assistant, step: 0, of: 8, stepLabel: "", log: ["Starting Claude Code…"], report: null, error: null, paused: false,
        started: Date.now(), estimate: 40, plan: a.req.plan || "", canContinue: false, stoppedForUsage: false, resets: "", signedOut: false };
      const steps = ["Reading the course", "Extracting the files", "Finding the past papers", "Designing the plan", "Writing the questions", "Checking every answer", "Building Simeon", "Checking the plan"];
      let n = 0;
      const tick = setInterval(() => {
        if (!job.running) return clearInterval(tick);
        if (n < steps.length) { job = { ...job, step: n + 1, stepLabel: steps[n], log: [...job.log, "== " + steps[n]] }; n++; }
        else { clearInterval(tick); job = { ...job, running: false, report: "Your plan covers all 14 lectures and the five past papers.\nTwo readings were behind a login: add them under Your own files.", plan: "fin101" }; }
        fire("job", job);
      }, 1200);
      return job;
    },
    canvas_open: a => { setTimeout(() => fire("canvas", { phase: "ready" }), 600); return a.host.replace(/^https?:\/\//, "").split("/")[0] },
    canvas_ask: a => {
      // a student with a lot of courses, and mapper.js's own progress lines (extension/mapper.js)
      if (a.msg.type === "SIMEON_COURSES") return { ok: true, courses: ["Corporate Finance", "Macroeconomics", "Accounting II", "Statistics", "Business Law", "Marketing",
        "Organisation", "Econometrics", "Microeconomics", "Management Control", "Swedish for Economists", "Thesis Seminar"].map((name, i) => ({ id: String(i + 1), name, term: "Autumn 2026" })) };
      const say = [{ step: "course" }, { step: "load", name: "Corporate Finance" }, { step: "pages", n: 40 }, { step: "topics", n: 12 }, { step: "notes" },
        { step: "files", done: 0, total: 61, size: "84 MB" }, ...[10, 25, 40, 55, 61].map(n => ({ step: "files", done: n, total: 61 })), { step: "zip" }];
      say.forEach((t, i) => setTimeout(() => fire("canvas", Object.assign({ phase: "exporting" }, t)), 700 * (i + 1)));
      setTimeout(() => fire("canvas", { phase: "done", path: "/Users/you/Downloads/Simeon - Corporate Finance.zip" }), 700 * (say.length + 1));
      return { ok: true };
    },
    setup_state: () => Q.get("setup") ? { root: null, canSetUp: true, python: Q.get("setup") !== "nopython", ready: false } : { root: "/Users/you/Simeon", canSetUp: false, python: true, ready: true },
    setup_first: async () => {
      for (const [ph, t] of [["downloading", "Downloading Simeon…"], ["unpacking", "Unpacking…"], ["python", "Setting up Simeon's Python (a few minutes, once)…"], ["page", "Making your study page…"]]) {
        fire("setup", { phase: ph, text: t }); await new Promise(r => setTimeout(r, 700));
        if (ph === "python" && Q.get("setup") === "nopython") throw "No Python found. Install Python 3 first.";
      }
      return "/Users/you/Simeon";
    },
    setup_install_python: () => null,
    update_status: () => ({ version: "2026.1015.2", enabled: true, checked: true, newest: null, error: null }),
    update_check: () => null, update_install: () => false,
    set_photo: () => null, photo: () => null,
    import_restore: () => 2, import_dismiss: () => null,
    open_study: () => null, open_url: a => window.open(a.url), install_assistant: () => null, sign_in: () => null, install_status: () => ({ stage: "" }), install_do: () => null, ready_assistant: () => ({ ready: false, pick: "" }), school_search: () => [{ name: "Stockholm School of Economics", domain: "sse.instructure.com" }], prepare_engine: () => null,
    login_item: () => !!settings.login, set_login_item: a => { settings.login = a.on },
    mini_peek: () => null, mini_reset: () => { for (const k of Object.keys(settings)) if (k.startsWith("edge") && k !== "edgeOn") delete settings[k] },
    home_ask: a => "Start with today's day of **Corporate Finance**: bonds and yields, about 70 minutes. [[open:fin101/dash]]",
  };
  window.simeon = {
    call: async (cmd, args) => { await new Promise(r => setTimeout(r, 120)); const f = answers[cmd]; if (!f) throw "no " + cmd; return f(args || {}) },
    on: (name, fn) => { (listeners[name] = listeners[name] || []).push(fn) },
    real: false,
  };
})();
