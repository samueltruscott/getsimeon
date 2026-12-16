// Every subject in the built app, checked against the rules in src/subjects/README.md.
// It never names a subject, so it holds for any copy of Simeon with any subjects — it's
// what /build-subject runs to know a new subject is right. Run after `python3 src/build_app.py`.
// `node test_subjects.js <page.html>` checks another build instead of ../Simeon.html.
const fs = require('fs'), path = require('path');
// the kinds of question (q.kind): from the verb the paper uses and what the marks are for (src/subjects/README.md)
const KINDS = ['recall', 'apply', 'explain', 'compare', 'evaluate', 'essay'];
const html = fs.readFileSync(process.argv[2] || (() => {
  // node: today's page or a loud stop if it's stale (tests/page.js). Simeon's stand-in for node (tools/nodeshim) has no
  // require of files: there, the page beside the tests, as the skills build it just before.
  try { return require('./page')(); } catch (e) { return path.join(__dirname, '..', 'Simeon.html'); }
})(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];

let fails = 0, passes = 0;
const problems = [];
const ok = (label, cond, detail) => {
  if (cond) { passes++; return; }
  fails++; problems.push(`  FAIL  ${label}${detail ? '  → ' + detail : ''}`);
};

// ---- boot the app with just enough DOM ----
const mk = () => ({ textContent: '', innerHTML: '', value: '', style: {}, dataset: {}, files: [], checked: false,
  classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
  addEventListener() {}, appendChild() {}, click() {}, querySelectorAll: () => [], querySelector: () => null });
const els = {};
const sandbox = {
  localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
  document: { body: { classList: { toggle() {}, add() {}, remove() {} } },
    getElementById: id => (els[id] = els[id] || mk()), querySelectorAll: () => [], querySelector: () => null,
    addEventListener() {}, createElement: () => mk() },
  window: { scrollTo() {}, addEventListener() {}, postMessage() {} },
  location: { protocol: 'file:', href: 'file:///x/Simeon.html' },
  navigator: { userAgent: 'Chrome/126' },
  setInterval: () => 0, setTimeout: () => 0, clearTimeout() {}, confirm: () => false,
  AudioContext: function () {}, Blob: function () {}, URL: { createObjectURL: () => 'x' },
  FileReader: function () {}, console,
};
const A = new Function(...Object.keys(sandbox), js + `
  ;return { DATA, openCourse, C, CS, S, navItems, vDash, vPlan, vDay, vQ, vPractice, vRef, vProg, vWorked,
            vCards, vSummary, esc, vCheat, vMap, vSettings, vBoard, vCanvas, cvParseCards, cvPages, bdRich, bdBrief, bdExample, vNotes, vReadings, vReading, courseGraph, ankiText, motiPool, cheatDocx, crc32, setCtx: (v, c) => { view = v; ctx = c || {}; } };`)(...Object.values(sandbox));

const courses = A.DATA.courses;
// 77: skipped, not passed (tests/skip.js; written out here for tools/nodeshim, which has no require of files)
if (!courses.length) { console.log('SKIPPED: no subjects in this build'); process.exit(77); }

const str = v => typeof v === 'string' && v.trim().length > 0;
const REQUIRED = ['id', 'code', 'subject', 'title', 'exam', 'blurb', 'planBlurb', 'practiceBlurb', 'refBlurb',
                  'fallBehind', 'highlightTitle'];
const ids = courses.map(c => c.id);
ok('subject ids are unique', new Set(ids).size === ids.length, ids.join(', '));
const allMotivation = {};
courses.forEach(c => { allMotivation[c.id] = c.motivation || []; });
const sharedIds = new Set(courses.filter(c => c.shared).map(c => c.id));

for (const c of courses) {
  const tag = `${c.subject || c.id}:`;
  const before = fails;

  // ---- the basics ----
  ok(`${tag} id is a lowercase slug`, /^[a-z0-9][a-z0-9-]*$/.test(c.id || ''), c.id);
  REQUIRED.forEach(k => ok(`${tag} has ${k}`, str(c[k])));
  ok(`${tag} has a plan`, Array.isArray(c.plan) && c.plan.length > 0);
  ok(`${tag} has questions`, Array.isArray(c.questions) && c.questions.length > 0);
  ok(`${tag} says its language as en, sv or nl, if at all`, c.lang === undefined || ['en', 'sv', 'nl'].includes(c.lang));
  ok(`${tag} has topics`, c.topics && typeof c.topics === 'object' && Object.keys(c.topics).length > 0);
  ok(`${tag} has a formula sheet`, Array.isArray(c.formulas) && c.formulas.length > 0
     && c.formulas.every(s => Array.isArray(s) && str(s[0]) && Array.isArray(s[1])
        && s[1].every(r => Array.isArray(r) && r.length === 2 && str(r[0]) && str(r[1]))));
  ok(`${tag} highlights are a list`, Array.isArray(c.highlights));
  if (c.examDate) ok(`${tag} examDate is YYYY-MM-DD`, /^\d{4}-\d{2}-\d{2}$/.test(c.examDate), c.examDate);
  if (c.minsPerMark !== undefined) ok(`${tag} minsPerMark is a positive number`, c.minsPerMark > 0);
  if (!Array.isArray(c.plan) || !Array.isArray(c.questions)) continue;

  // ---- the plan ----
  ok(`${tag} plan steps are numbered 1…${c.plan.length} in order`, c.plan.every((p, i) => p.day === i + 1),
     c.plan.map(p => p.day).join(','));
  c.plan.forEach(p => ['title', 'reading', 'focus', 'checkpoint'].forEach(k =>
    ok(`${tag} step ${p.day} has ${k}`, str(p[k]))));
  c.plan.filter(p => p.agenda).forEach(p => ok(`${tag} step ${p.day}'s agenda adds up to its hours`,
    p.hours > 0 && p.agenda.reduce((a, [m]) => a + m, 0) === p.hours * 60));

  // ---- questions ----
  const qids = c.questions.map(q => q.id);
  ok(`${tag} question ids are unique`, new Set(qids).size === qids.length,
     qids.filter((v, i, a) => a.indexOf(v) !== i).join(', '));
  const topics = c.topics || {};
  c.questions.forEach(q => {
    const qt = `${tag} ${q.id}`;
    ok(`${qt} has prompt, answer and provenance`, str(q.prompt) && str(q.answer) && q.year !== undefined && str(String(q.num)));
    ok(`${qt} has positive marks`, typeof q.marks === 'number' && q.marks > 0, String(q.marks));
    ok(`${qt} has marking points`, Array.isArray(q.points) && q.points.length > 0 && q.points.every(str));
    ok(`${qt} has declared topics`, Array.isArray(q.topics) && q.topics.length > 0 && q.topics.every(t => topics[t]),
       (q.topics || []).filter(t => !topics[t]).join(', '));
    ok(`${qt} sits on a plan step`, q.day >= 1 && q.day <= c.plan.length, String(q.day));
  });
  // It reads as a study page, not as code: what an assistant writes out of habit shows up raw
  const looks = [], walk = (v, at) => {
    if (typeof v === 'string') {
      const t = v.replace(/<div class=.eq.>[\s\S]*?<\/div>/g, '');      // working keeps its own symbols
      [['a Markdown table', /^\s*\|.*\|\s*$|\|\s*:?-{3,}/m], ['Markdown bold', /\*\*[^*\n]+\*\*/],
       ['a Markdown heading', /(^|<br>|\n)#{1,4} \S/], ['code formatting', /`[^`\n]+`|<pre|<code/],
       ['box-drawing characters', /[┌┐└┘├┤┬┴┼─│═║]/]].forEach(([what, re]) => {
        if (re.test(t)) looks.push(`${what} in ${at}`);
      });
      // LaTeX never shows as maths here, in working or out of it: the page sets plain maths itself
      if (/\\(?:d?frac|sqrt|cdot|times|sum|prod|int|alpha|beta|gamma|delta|sigma|mu|lambda|theta|pi|left|right|leq?|geq?|neq|infty|partial|text|mathrm|ln|log|approx)\b|\$\$|\\\(|\\\[|\\begin\{|\$(?!\s)[^$\n]{0,40}[\\^_{}][^$\n]{0,40}(?<!\s)\$/.test(v))
        looks.push(`LaTeX in ${at}`);
    } else if (Array.isArray(v)) v.forEach((x, i) => walk(x, `${at}[${i}]`));
    else if (v && typeof v === 'object') Object.keys(v).forEach(k => walk(v[k], at ? `${at}.${k}` : k));
  };
  walk({ questions: c.questions, plan: c.plan, worked: c.worked, refCards: c.refCards, blurb: c.blurb, formulas: c.formulas, readings: c.readings }, '');
  ok(`${tag} reads as a study page, not code (tables as <table>, no Markdown, no LaTeX)`, !looks.length, looks.slice(0, 4).join('; '));
  // …and every calculation can be done on the exam's calculator (a Casio fx-82EX: no solver,
  // no NPV/IRR keys): a rate with no formula is two trial rates and an interpolation
  const solver = [], hunt = (v, at) => {
    if (typeof v === 'string') {
      const m = v.match(/(?:found|solved|computed) numerically|(?:use|using|with|on) an? (?:financial|graphing|programmable) calculator|=\s*(?:IRR|XIRR|RATE|NPV)\(|goal ?seek|\bsolver\b|by iteration/i);
      if (m) solver.push(`"${m[0]}" in ${at}`);
    } else if (Array.isArray(v)) v.forEach((x, i) => hunt(x, `${at}[${i}]`));
    else if (v && typeof v === 'object') Object.keys(v).forEach(k => hunt(v[k], at ? `${at}.${k}` : k));
  };
  hunt({ questions: c.questions, worked: c.worked, formulas: c.formulas }, '');
  ok(`${tag} every calculation can be done on a Casio fx-82EX (no solver, no Excel)`, !solver.length, solver.slice(0, 3).join('; '));
  // (the mock's step may borrow its paper from earlier steps)
  const empty = c.plan.filter(p => !c.questions.some(q => q.day === p.day) && !(c.mock && c.mock.day === p.day));
  ok(`${tag} every plan step has questions (or is the mock)`, empty.length === 0, empty.map(p => p.day).join(','));

  // ---- it renders: every view, step and question, in both modes ----
  A.openCourse(c.id);
  A.CS().results = {};
  const render = (label, fn) => {
    let out = ''; try { out = fn(); } catch (e) { ok(`${tag} ${label} renders`, false, e.message); return; }
    ok(`${tag} ${label} renders`, typeof out === 'string' && out.length > 200 && !/\bundefined\b|\bNaN\b/.test(out),
       /\bundefined\b|\bNaN\b/.test(out) ? 'contains undefined/NaN' : out.length + ' chars');
  };
  const V = { dash: A.vDash, plan: A.vPlan, practice: A.vPractice, ref: A.vRef, prog: A.vProg,
              worked: A.vWorked, cards: A.vCards, summary: A.vSummary, cheat: A.vCheat, notes: A.vNotes, readings: A.vReadings, map: A.vMap, board: A.vBoard, canvas: A.vCanvas, settings: A.vSettings };
  const nav = A.navItems().map(n => n.v);
  nav.forEach(v => { A.setCtx(v, {}); render(`the ${v} page`, V[v] || (() => { throw new Error('no such view'); })); });
  c.plan.forEach(p => { A.setCtx('day', { day: p.day }); render(`plan step ${p.day}`, A.vDay); });
  (c.readings || []).forEach(r => { A.setCtx('reading', { id: r.id }); render(`the reading ${r.id}`, A.vReading); });
  if (c.readings) {
    const g = A.courseGraph(c);
    ok(`${tag} every reading is on the course map`, c.readings.every(r => g.nodes.some(n => n.id === 'r:' + r.id)));
  }
  // ---- Ask Simeon's board: what he is told, and what his links can open ----
  {
    const q0 = c.questions[0], brief = A.bdBrief(c, q0.num + ' ' + (c.topics[q0.topics[0]] || ''));
    ok(`${tag} the board's brief names every question and step`, c.questions.every(q => brief.includes(q.id + ' | '))
       && c.plan.every(p => brief.includes('\n' + p.day + '. ')), brief.length + ' chars');
    ok(`${tag} …fits what the Mac app sends on`, brief.length <= 90000, brief.length + ' chars');
    const t0 = q0.topics[0];
    const rich = A.bdRich(`Try [[q:${q0.id}]] then [[day:${c.plan[0].day}]], [[topic:${t0}]] and [[page:ref]]. Not [[q:nope]] or [[day:999]].`, c);
    ok(`${tag} Desk opens empty, with a way to add a PDF`, /Drop a PDF, picture or document here/.test(A.vCanvas()) && /cvPick\(\)/.test(A.vCanvas()));
    const ex = A.bdRich(A.bdExample().t[0].a, c);
    ok(`${tag} the public demo's example chat links into this plan`, (ex.match(/class="bdLink"/g) || []).length >= 2
       && ex.includes("bdGo('day'") && !ex.includes('[['), ex.slice(0, 120));
    ok(`${tag} his links become buttons for what the plan has`, (rich.match(/class="bdLink"/g) || []).length === 4
       && rich.includes(`bdGo('q','${q0.id}')`) && !rich.includes('nope') && !rich.includes('999') && !rich.includes('[['), rich.slice(0, 160));
  }
  for (const mode of ['learn', 'test']) {
    A.S.mode = mode;
    c.questions.forEach(q => { A.setCtx('q', { id: q.id }); render(`${q.id} (${mode})`, A.vQ); });
  }
  A.S.mode = 'learn';

  // ---- extra sections ----
  (c.extras || []).forEach(x => {
    ok(`${tag} extra section "${x.v}" is one the app has`, ['worked'].includes(x.v), x.v);
    if (x.v === 'worked') ok(`${tag} the worked section has items`, Array.isArray(c.worked) && c.worked.length > 0);
  });
  if (c.worked) {
    const wids = c.worked.map(w => w.id);
    ok(`${tag} worked ids are unique`, new Set(wids).size === wids.length);
    c.worked.forEach(w => ok(`${tag} worked ${w.id} is complete`,
      str(w.title) && str(w.set) && str(w.prompt) && str(w.method) && Array.isArray(w.working) && w.working.length > 0
      && str(w.answer) && Array.isArray(w.topics) && w.topics.every(t => topics[t])));
  }

  // ---- the mock ----
  if (c.mock) {
    const M = c.mock;
    const byId = Object.fromEntries(c.questions.map(q => [q.id, q]));
    ok(`${tag} mock is on a plan step`, M.day >= 1 && M.day <= c.plan.length, String(M.day));
    ok(`${tag} mock order names real questions`, Array.isArray(M.order) && M.order.length > 0 && M.order.every(id => byId[id]),
       (M.order || []).filter(id => !byId[id]).join(', '));
    ok(`${tag} mock has title, blurb, hours and parts`, str(M.title) && str(M.blurb) && M.hours > 0
       && Array.isArray(M.parts) && M.parts.length > 0);
    (M.parts || []).forEach(pt => ok(`${tag} mock part ${pt.part} has questions`,
      (M.order || []).some(id => byId[id] && byId[id].part === pt.part)));
    ok(`${tag} only repair steps come after the mock`, c.plan.slice(M.day).every(p => p.redo));
  }

  // ---- highlights, reference cards ----
  (c.highlights || []).forEach((h, i) => {
    ok(`${tag} highlight ${i + 1} is complete`, str(h.badge) && str(h.title) && str(h.body) && str(h.action));
    ok(`${tag} highlight ${i + 1} opens a real page`, h.view === 'day' || nav.includes(h.view), h.view);
    const ds = h.days || (h.day ? [h.day] : []);
    ok(`${tag} highlight ${i + 1} points at real plan steps`, ds.every(d => d >= 1 && d <= c.plan.length));
  });
  (c.refCards || []).forEach((k, i) => ok(`${tag} reference card ${i + 1} is complete`,
    ['gold', 'red'].includes(k.tone) && str(k.title) && (str(k.body) || (Array.isArray(k.items) && k.items.length))));
  // the page escapes a card's words, so a tag in them shows as "<p>" on the Reference page: paragraphs go in items
  (c.refCards || []).forEach((k, i) => ok(`${tag} reference card ${i + 1} is plain text, not HTML`,
    ![k.title, k.body, ...(k.items || [])].some(t => /<\/?[a-z][^>]*>/i.test(String(t || '')))));

  // ---- Simeon's lines and the motivational messages ----
  const L = c.lines || {};
  const allLines = Object.entries(L).flatMap(([k, v]) => k === 'topics' ? Object.values(v).flat() : v);
  ok(`${tag} Simeon's lines fit his speech bubble (90 characters)`, allLines.every(l => str(l) && l.length <= 90),
     allLines.filter(l => l.length > 90).join(' | '));
  if (L.topics) ok(`${tag} Simeon's topic lines are for declared topics`, Object.keys(L.topics).every(t => topics[t]));
  Object.keys(L).filter(k => /^day\d+$/.test(k)).forEach(k =>
    ok(`${tag} Simeon's ${k} lines are for a real plan step`, +k.slice(3) <= c.plan.length));
  const own = c.motivation || [];
  ok(`${tag} motivational messages fit the card (110 characters)`, own.every(m => str(m) && m.length <= 110),
     own.filter(m => m.length > 110).join(' | '));
  // A plan a friend shared is a copy of theirs, often of a course here already: its words are theirs too.
  const theirs = Object.entries(allMotivation).filter(([id]) => id !== c.id && !sharedIds.has(id)).flatMap(([, v]) => v);
  if (!c.shared) ok(`${tag} motivational messages are its own`, !own.some(m => theirs.includes(m)));

  // ---- where the model answers' numbers come from (optional, traces.json, by course_context traces) ----
  // Display only, so it may never name a question that isn't there or a figure an answer doesn't show.
  const T = c.traces;
  if (T) {
    const num = raw => { let x = String(raw).replace(/\u2212/g, '-').replace(/[ \u00a0\u202f\u2009]/g, '');
      const commas = (x.match(/,/g) || []).length;
      x = (x.includes('.') || commas > 1 || /,\d{3}$/.test(x)) ? x.replace(/,/g, '') : x.replace(',', '.');
      const n = parseFloat(x); return isFinite(n) ? String(n) : ''; };
    const RE = /(?<![\w.,\/])[-\u2212]?\d{1,3}(?:[ \u00a0\u202f\u2009]\d{3})+(?:[.,]\d+)?(?![\w])|(?<![\w.,\/])[-\u2212]?\d+(?:[.,]\d+)?(?![\w])/g;
    const figs = html => new Set((String(html || '').replace(/<[^>]+>/g, ' ').match(RE) || []).map(num));
    const byQ = Object.fromEntries([...c.questions, ...(c.twins || [])].map(q => [q.id, q]));
    const bad = [], unknown = [];
    Object.entries(T).forEach(([id, list]) => {
      const q = byQ[id]; if (!q) { unknown.push(id); return; }
      const inAns = figs(q.answer);
      (Array.isArray(list) ? list : []).forEach(t => {
        if (!t || !str(t.v) || !inAns.has(num(t.v)) || typeof t.f !== 'string' || !Array.isArray(t.in)
            || !t.in.every(i => i && str(i.k) && str(i.v) && typeof i.on === 'boolean')) bad.push(`${id}: ${t && t.v}`);
      });
    });
    ok(`${tag} number traces are only for questions in the plan`, unknown.length === 0, unknown.slice(0, 5).join(', '));
    ok(`${tag} every number trace is a figure its model answer shows, with its working`, bad.length === 0, bad.slice(0, 5).join(' | '));
  }

  // ---- question types (optional): labels.json, what the page arranges the last week by ----
  const LB = c.labels;
  if (LB) {
    const types = LB.types || {}, qtype = LB.qtype || {}, needs = LB.needs || {}, ids = new Set(c.questions.concat(c.twins || []).map(q => q.id));   // twins may be labelled too
    ok(`${tag} labels: 1 to 20 question types, each with a name`, Object.keys(types).length >= 1 && Object.keys(types).length <= 20
       && Object.entries(types).every(([k, v]) => /^[A-Za-z0-9_-]{1,40}$/.test(k) && typeof v === 'string' && v.trim() && v.length <= 80));
    ok(`${tag} labels: every question with marks has a type, every type is used`, c.questions.filter(q => q.marks > 0 && !q.twin).every(q => types[qtype[q.id]])
       && Object.keys(types).every(t => Object.values(qtype).includes(t)), c.questions.filter(q => q.marks > 0 && !q.twin && !types[qtype[q.id]]).map(q => q.id).slice(0, 5).join(', '));
    ok(`${tag} labels: only the plan's own questions`, Object.keys(qtype).every(id => ids.has(id)), Object.keys(qtype).filter(id => !ids.has(id)).slice(0, 5).join(', '));
    const loop = t => { const seen = new Set(), walk = x => (needs[x] || []).some(y => y === t || (!seen.has(y) && (seen.add(y), walk(y)))); return walk(t); };
    ok(`${tag} labels: needs uses the plan's topics, with no loops`, Object.entries(needs).every(([t, a]) => c.topics[t] && Array.isArray(a) && a.every(x => c.topics[x]))
       && !Object.keys(needs).some(loop));
  }

  // ---- flashcards (optional) ----
  const F = c.flashcards;
  if (F) {
    const cards = Array.isArray(F.cards) ? F.cards : [];
    ok(`${tag} flashcards say when they were made`, /^\d{4}-\d{2}-\d{2}$/.test(F.made || ''), F.made);
    ok(`${tag} flashcards say what they came from`, F.from === 'plan' || F.from === 'export', F.from);
    ok(`${tag} flashcards have topics, none twice`, Array.isArray(F.topics) && F.topics.length > 0
       && F.topics.every(str) && new Set(F.topics).size === F.topics.length);
    ok(`${tag} flashcards have cards`, cards.length > 0);
    const cids = cards.map(k => k.id);
    ok(`${tag} flashcard ids are unique slugs`, new Set(cids).size === cids.length
       && cids.every(i => /^[a-z0-9][a-z0-9-]*$/.test(i || '')),
       cids.filter((i, n) => cids.indexOf(i) !== n || !/^[a-z0-9][a-z0-9-]*$/.test(i || '')).join(', '));
    const plain = h => String(h || '').replace(/<[^>]+>/g, '').trim();
    const bad = cards.filter(k => !str(k.front) || !str(k.back) || !(F.topics || []).includes(k.topic));
    ok(`${tag} every flashcard has a front, a back and one of the deck's topics`, bad.length === 0,
       bad.map(k => k.id).join(', '));
    const long = cards.filter(k => plain(k.front).length > 200 || plain(k.back).length > 600);
    ok(`${tag} flashcards hold one fact each (front ≤ 200, back ≤ 600 characters)`, long.length === 0,
       long.map(k => k.id).join(', '));
    const fronts = cards.map(k => plain(k.front).toLowerCase());
    ok(`${tag} no two flashcards ask the same thing`, new Set(fronts).size === fronts.length,
       cards.filter((k, n) => fronts.indexOf(fronts[n]) !== n).map(k => k.id).join(', '));
    ok(`${tag} flashcard tags have no spaces`, cards.every(k => !k.tags
       || (Array.isArray(k.tags) && k.tags.every(t => str(t) && !/\s/.test(t)))));
    ok(`${tag} every topic has at least one card`, (F.topics || []).every(t => cards.some(k => k.topic === t)),
       (F.topics || []).filter(t => !cards.some(k => k.topic === t)).join(', '));
    let anki = ''; try { anki = A.ankiText(c); } catch (e) { anki = ''; }
    ok(`${tag} flashcards export to Anki, one line per card`,
       anki.split('\n').filter(l => l && !l.startsWith('#')).length === cards.length);
  }

  // ---- a summary of the whole course (optional) ----
  const Y = c.summary;
  if (Y) {
    const plain = h => String(h || '').replace(/<[^>]+>/g, '').trim();
    const lines = (a, max) => Array.isArray(a) && a.every(x => str(x) && plain(x).length <= max);
    const T = Array.isArray(Y.topics) ? Y.topics : [];
    ok(`${tag} the summary says when it was made`, /^\d{4}-\d{2}-\d{2}$/.test(Y.made || ''), Y.made);
    ok(`${tag} the summary says what it came from`, Y.from === 'plan' || Y.from === 'export', Y.from);
    ok(`${tag} the summary's instructions, if any, are text`, Y.instructions === undefined || typeof Y.instructions === 'string');
    ok(`${tag} the summary has 1–5 lines to remember, each ≤ 300 characters`,
       lines(Y.top, 300) && Y.top.length >= 1 && Y.top.length <= 5);
    ok(`${tag} the summary has 1–20 topics, none twice`, T.length >= 1 && T.length <= 20
       && T.every(t => t && str(t.name)) && new Set(T.map(t => t.name)).size === T.length,
       T.map(t => t && t.name).join(', '));
    const badT = T.filter(t => !t || !str(t.gist) || plain(t.gist).length > 400
      || !lines(t.points, 300) || t.points.length < 2 || t.points.length > 8);
    ok(`${tag} every summary topic has a gist (≤ 400) and 2–8 points (each ≤ 300)`, badT.length === 0,
       badT.map(t => t && t.name).join(', '));
    const badX = T.filter(t => t && ((t.formulas !== undefined && !lines(t.formulas, 600))
      || (t.traps !== undefined && !lines(t.traps, 300))
      || (t.methods !== undefined && !(Array.isArray(t.methods) && t.methods.every(m => m && str(m.type) && str(m.how) && plain(m.how).length <= 500)))
      || (t.source !== undefined && !str(t.source))));
    ok(`${tag} summary formulas, methods (how ≤ 500), traps (≤ 300) and sources are well formed`, badX.length === 0,
       badX.map(t => t.name).join(', '));
    const badTag = T.filter(t => t && t.tag !== undefined && !(c.topics || {})[t.tag]);
    ok(`${tag} a summary topic's tag is one of the plan's topics`, badTag.length === 0, badTag.map(t => t.tag).join(', '));
    ok(`${tag} the summary's day-before lines, if any, are ≤ 300 characters`, Y.lastDay === undefined || lines(Y.lastDay, 300));
    A.openCourse(c.id); A.setCtx('summary');
    let page = ''; try { page = A.vSummary(); } catch (e) { page = 'THREW ' + e.message; }
    ok(`${tag} the Summary page shows every topic`, T.every(t => t && page.includes(A.esc(t.name))), page.slice(0, 80));
  }

  // ---- your own notes (optional) ----
  const N = c.notes;
  if (N) {
    const secs = Array.isArray(N.sections) ? N.sections : [];
    ok(`${tag} notes say when they were brought in, and from what`,
       /^\d{4}-\d{2}-\d{2}$/.test(N.made || '') && str(N.source), `${N.made} ${N.source}`);
    ok(`${tag} notes have sections`, secs.length > 0);
    const nids = secs.map(x => x.id);
    ok(`${tag} note section ids are unique slugs`, new Set(nids).size === nids.length
       && nids.every(i => /^[a-z0-9][a-z0-9-]*$/.test(i || '')), nids.join(', '));
    const badN = secs.filter(x => !str(x.title) || x.title.length > 120 || !str(x.body) || x.body.length > 30000);
    ok(`${tag} every note section has a title (≤ 120) and a body (≤ 30,000 characters)`, badN.length === 0,
       badN.map(x => x.id).join(', '));
    const days = new Set(c.plan.map(p => p.day));
    const loose = secs.filter(x => !(x.topics || []).every(t => t in c.topics) || !(x.days || []).every(d => days.has(d)));
    ok(`${tag} notes point only at this subject's topics and days`, loose.length === 0, loose.map(x => x.id).join(', '));
    const flagBad = secs.filter(x => !(x.flags || []).every(f => ['exam', 'confused', 'highlight'].includes(f.kind)
       && str(f.text) && f.text.length <= 300));
    ok(`${tag} note flags are exam, confused or highlight, each one short line`, flagBad.length === 0,
       flagBad.map(x => x.id).join(', '));
    ok(`${tag} note bodies are plain text, not HTML`, secs.every(x => !/<\/?[a-z][^>]*>/i.test(x.body || '')));
  }

  // ---- still being taught (optional) ----
  if (c.ongoing !== undefined) {
    const G = c.ongoing || {}, gd = G.dates === undefined ? [] : G.dates;
    ok(`${tag} ongoing says what's still to be taught, plain text (≤ 120)`, typeof G.still === 'string' && G.still.length > 0 && G.still.length <= 120 && !/<\/?[a-z][^>]*>/i.test(G.still), G.still);
    ok(`${tag} ongoing's dates are YYYY-MM-DD, in order`, Array.isArray(gd) && gd.every(d => /^\d{4}-\d{2}-\d{2}$/.test(d)) && gd.join() === [...gd].sort().join(), String(gd));
  }

  // ---- what its Canvas export was missing (optional) ----
  const MS = c.missing;
  if (MS) {
    const items = Array.isArray(MS.items) ? MS.items : [];
    ok(`${tag} missing says when, and lists something`, /^\d{4}-\d{2}-\d{2}$/.test(MS.made || '') && items.length > 0,
       `${MS.made} · ${items.length}`);
    const badM = items.filter(x => !str(x.what) || x.what.length > 160 || !str(x.where) || x.where.length > 200
       || !['paper', 'solutions', 'reading', 'slides', 'other'].includes(x.kind)
       || !['restricted', 'failed', 'elsewhere', 'named'].includes(x.why));
    ok(`${tag} every missing item says what (≤ 160), where (≤ 200), its kind and why`, badM.length === 0,
       badM.map(x => x.what).join(' | ').slice(0, 200));
    ok(`${tag} missing items are plain text`, items.every(x => !/<\/?[a-z][^>]*>/i.test((x.what || '') + (x.where || ''))));
  }

  // ---- its readings (optional: a course built on articles, read an article at a time) ----
  const RD = c.readings;
  if (RD !== undefined) {
    ok(`${tag} readings are a list of cards`, Array.isArray(RD) && RD.length > 0);
    const rds = Array.isArray(RD) ? RD : [], rids = rds.map(r => r.id);
    ok(`${tag} reading ids are unique slugs`, new Set(rids).size === rids.length && rids.every(x => /^[a-z0-9][a-z0-9-]{0,59}$/.test(x || '')),
       rids.filter((v, i, a) => a.indexOf(v) !== i || !/^[a-z0-9][a-z0-9-]{0,59}$/.test(v || '')).join(', '));
    const plainT = v => typeof v === 'string' && !/<\/?[a-z][^>]*>/i.test(v);
    const badR = rds.filter(r => !(str(r.title) && r.title.length <= 200 && plainT(r.title) && str(r.authors) && plainT(r.authors)
       && str(r.claim) && r.claim.length <= 300 && plainT(r.claim) && str(r.summary)
       && Array.isArray(r.topics) && r.topics.length > 0 && r.topics.every(t => topics[t])
       && r.day >= 1 && r.day <= c.plan.length));
    ok(`${tag} every reading has a title, authors, a one-line claim (≤ 300), a summary, declared topics and the day it's read`,
       badR.length === 0, badR.map(r => r.id).join(', ').slice(0, 200));
    const badExtra = rds.filter(r => (r.concepts !== undefined && !(Array.isArray(r.concepts) && r.concepts.every(x => str(x) && x.length <= 80 && plainT(x))))
       || (r.links !== undefined && !(Array.isArray(r.links) && r.links.every(l => rids.includes(l.id) && l.id !== r.id && str(l.how) && l.how.length <= 140 && plainT(l.how))))
       || (r.pages !== undefined && !(r.pages > 0)) || (r.minutes !== undefined && !(r.minutes > 0)));
    ok(`${tag} readings' concepts are short, and their links go to other readings, each saying how`, badExtra.length === 0,
       badExtra.map(r => r.id).join(', ').slice(0, 200));
  }
  // questions on readings, and open questions (more than one good answer)
  const rset = new Set((Array.isArray(c.readings) ? c.readings : []).map(r => r.id));
  const badQR = c.questions.filter(q => (q.readings !== undefined && !(Array.isArray(q.readings) && q.readings.length > 0 && q.readings.every(x => rset.has(x))))
     || (q.kind !== undefined && !KINDS.includes(q.kind)) || (q.open !== undefined && typeof q.open !== 'boolean'));
  ok(`${tag} a question's readings are this plan's, its kind is recall, apply, explain, compare, evaluate or essay, and open is true or false`,
     badQR.length === 0, badQR.map(q => q.id).join(', ').slice(0, 200));
  // a plan that gives kinds gives one to every past-paper question (not its own Practice or Variant ones): What this
  // exam rewards is worked out from them, and a past paper with questions missing would skew it
  if (c.questions.some(q => q.kind !== undefined)) {
    const noKind = c.questions.filter(q => q.kind === undefined && !/^(practice|variant)$/i.test(String(q.year || '').trim()));
    ok(`${tag} a plan with kinds gives every past-paper question one`, noKind.length === 0, noKind.map(q => q.id).join(', ').slice(0, 200));
  }

  // ---- twins: the same idea with new numbers (optional; src/subjects/README.md, "Same idea, new numbers") ----
  // the loader keeps them apart (c.twins): each names a real question of the plan, apply, explain or compare, at most
  // one twin a question; never in the mock; a question of its own (prompt, answer, points, marks, topics), year "Variant"
  const TW = c.twins;
  if (TW !== undefined) {
    ok(`${tag} twins are a list`, Array.isArray(TW));
    const tws = Array.isArray(TW) ? TW : [], qset = Object.fromEntries(c.questions.map(q => [q.id, q]));
    const tids = tws.map(t => t.id);
    ok(`${tag} twin ids are unique, and not a question's`, new Set(tids).size === tids.length && tids.every(x => !qset[x]),
       tids.filter((v, i, a) => a.indexOf(v) !== i || qset[v]).join(', '));
    const badT = tws.filter(t => !(str(t.prompt) && str(t.answer) && typeof t.marks === 'number' && t.marks > 0
       && Array.isArray(t.points) && t.points.length > 0 && t.points.every(str)
       && Array.isArray(t.topics) && t.topics.length > 0 && t.topics.every(x => topics[x])
       && /^variant$/i.test(String(t.year || '').trim()) && str(String(t.num || ''))));
    ok(`${tag} every twin is a question of its own: prompt, answer, points, marks, topics, year "Variant"`, badT.length === 0, badT.map(t => t.id).join(', ').slice(0, 200));
    const noOrig = tws.filter(t => !qset[t.twin]);
    ok(`${tag} every twin names a real question`, noOrig.length === 0, noOrig.map(t => `${t.id} → ${t.twin}`).join(', ').slice(0, 200));
    const wrongKind = tws.filter(t => qset[t.twin] && qset[t.twin].kind !== undefined && !['apply', 'explain', 'compare'].includes(qset[t.twin].kind));
    ok(`${tag} twins are only for apply, explain and compare questions`, wrongKind.length === 0, wrongKind.map(t => t.id).join(', ').slice(0, 200));
    const twice = tws.map(t => t.twin).filter((v, i, a) => a.indexOf(v) !== i);
    ok(`${tag} at most one twin a question`, twice.length === 0, twice.join(', '));
    const inMock = tws.filter(t => c.mock && (c.mock.order || []).includes(t.id));
    ok(`${tag} a twin is never in the mock`, inMock.length === 0, inMock.map(t => t.id).join(', '));
  }

  // ---- its versions (optional: plans built or updated since Simeon kept a history) ----
  const H = c.history;
  if (H) {
    ok(`${tag} history is a list of versions`, Array.isArray(H) && H.length > 0);
    const vs = (Array.isArray(H) ? H : []).map(e => e.version);
    ok(`${tag} versions count up`, vs.every((v, i) => Number.isInteger(v) && v > 0 && (i === 0 || v > vs[i - 1])), vs.join(', '));
    const kinds = (H || []).filter(e => !['build', 'update', 'restore'].includes(e.kind) ||
      !(e.date === null || /^\d{4}-\d{2}-\d{2}$/.test(e.date || '')));
    ok(`${tag} each version says what it was (build, update, restore) and when`, kinds.length === 0,
       kinds.map(e => e.version).join(', '));
    const lists = (H || []).filter(e => ['added', 'changed', 'removed'].some(k => e[k] &&
      Object.values(e[k]).some(v => !Array.isArray(v))));
    ok(`${tag} what each version added, changed and removed is lists`, lists.length === 0, lists.map(e => e.version).join(', '));
    const last = (H || [])[H.length - 1] || {};
    if (last.kind === 'update') {
      A.openCourse(c.id); A.setCtx('dash');
      let dash = ''; try { dash = A.vDash(); } catch (e) { dash = 'THREW ' + e.message; }
      ok(`${tag} the dashboard says what the latest update brought`, /What's new/.test(dash), dash.slice(0, 80));
    }
  }

  console.log(`  ${fails === before ? 'PASS' : 'FAIL'}  ${c.subject} (${c.code}) — ${c.questions.length} questions, `
    + `${c.plan.length} ${(c.unit || 'day').toLowerCase()}s${c.mock ? ', a mock' : ''}`
    + `${F ? ', ' + (F.cards || []).length + ' flashcards' : ''}`
    + `${Y ? ', a summary of ' + (Y.topics || []).length + ' topics' : ''}`
    + `${N ? ', notes in ' + (N.sections || []).length + ' sections' : ''}`
    + `${H ? ', version ' + H[H.length - 1].version : ''}`);
}

// The cheat sheet as a Word document: a real zip, its sheet's lines and tags as Word's own
{
  const sh = { title: 'Finance & <you>', sections: [{ h: 'NPV', items: [{ k: 'Rule', v: 'Take it if <b>NPV</b> &gt; 0; r<sub>f</sub>, x<sup>2</sup><br>next' }] }] };
  const z = A.cheatDocx(sh, { cols: 2, font: 'serif', size: 's' });
  const text = Buffer.from(z).toString('latin1');
  ok('cheat sheet .docx: crc32 is the standard one', A.crc32(Buffer.from('123456789')) === 0xcbf43926);
  ok('…a zip, with the parts Word needs', text.startsWith('PK\x03\x04') && ['[Content_Types].xml', 'word/document.xml', 'word/styles.xml', 'word/footer1.xml', '_rels/.rels'].every(n => text.includes(n)));
  const runs = text.split('<w:r>').slice(1), run = t => runs.find(r => r.includes(`>${t}</w:t>`)) || '';
  ok('…the text escaped, the tags as Word\'s', /Finance &amp; &lt;you&gt;/.test(text) && /<w:b\/>/.test(run('NPV')) && /A33F1D/.test(run('NPV'))
     && /subscript/.test(run('f')) && /superscript/.test(run('2')) && /<w:br\/>/.test(text) && !/<w:b\/>/.test(run('next'))
     && /> &gt; 0; r/.test(text) && !/&amp;gt;/.test(text), runs.length);
  ok('…each run in Word\'s order: font, bold, italic, colour, size, then raised or lowered',
     runs.filter(r => r.includes('<w:rPr>')).every(r => /<w:rPr><w:rFonts[^>]*\/>(<w:b\/>)?(<w:i\/>)?<w:color[^>]*\/><w:sz [^>]*\/><w:szCs[^>]*\/>(<w:vertAlign[^>]*\/>)?<\/w:rPr>/.test(r)));
  ok('…in its columns and font', /<w:cols w:num="2"/.test(text) && /w:ascii="Georgia"/.test(text));
  if (process.env.DOCX_OUT) fs.writeFileSync(process.env.DOCX_OUT, Buffer.from(z));
}

if (problems.length) console.log('\n' + problems.join('\n'));
console.log(`\n${passes} checks passed, ${fails} failed.`);
console.log(fails === 0 ? 'ALL SUBJECTS VALID' : fails + ' FAILURE(S)');
process.exit(fails === 0 ? 0 : 1);
