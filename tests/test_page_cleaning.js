// What comes into the study page is cleaned, and its rough edges (review of 8 Dec 2026, groups 8 and 10), each checked on
// pages built from today's src/ with the example plan (src/subjects/_template), so it runs on any copy:
//   - progress from the phone link, the recovery code or a backup is cleaned before it's merged: nothing in it can be markup
//     on the page (C-1), and a student's own progress comes through it unchanged
//   - clean_plan cleans the numbers, `kind`, `made` and every other value the page puts inside its own code; the page
//     makes plan numbers numbers itself, and the notes' flags and the What's new / Missing buttons take nothing raw
//     (A2-1, S1-1, A5-2, B-4)
//   - a plan's own text can't fill in the build's placeholders (__PAGEKEY__, __PDFJS__) (A1-1, B-3), and a plan built on
//     this Mac is cleaned as a recovered one is (S1-6)
//   - toasts show over the home screen; white text sits on the darker fill (A1-2, A1-3)
//   - a start-up error lifts the cover and offers the export (A6-2); the Desk follows the other tab (A6-1); a cheat sheet's
//     line survives clicking in and out (A4-2); unticked days and an undone "Use this time" stay so (A2-3); the streak
//     keeps its past when days off change (A3-1); "Statistics I" isn't taken for Statistics II (A3-2)
//   - own times over 14 hours a day don't wipe Your time (H-2)
//   - the demo's phone starts tucked where there's no room for it (P-1), miniSimeon doesn't take the keyboard (P-2), the
//     demo's chat chips are answered (P-3), the phone page with no link goes somewhere (P-5)
//   - the game tells the app a paused run isn't a run, so the report shows (O-1)
// SIMEON_SRC=<a src folder> builds the pages from another copy of src/ (an older one, to see the checks fail there).
const fs = require('fs'), os = require('os'), path = require('path'), { execFileSync } = require('child_process');
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + String(d).slice(0, 300) : ''}`); };

const ROOT = path.join(__dirname, '..'), SRC = process.env.SIMEON_SRC || path.join(ROOT, 'src');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-clean-'));
const dataDir = path.join(tmp, 'data');
function build(args, out, src = SRC){
  execFileSync('python3', [path.join(src, 'build_app.py'), ...args, '--out', out], { stdio: 'ignore', cwd: src, env: { ...process.env, SIMEON_DATA_DIR: dataDir } });
  return fs.readFileSync(out, 'utf8');
}
const mainJs = html => { const i = html.lastIndexOf('<script>\n', html.indexOf('const PAGE_KEY')); return html.slice(i + 9).match(/^([\s\S]*)<\/script>/)[1]; };
const page = build(['--subjects', '_template'], path.join(tmp, 'Simeon.html'));
const js = mainJs(page);

const NEW = ['progressClean', 'recMergeExtras', 'extrasMerge', 'planNums', 'bootFail', 'dpState', 'cheatMend', 'ownSet', 'fitUndo', 'chatSync', 'chatIdea'];
function boot(o = {}){
  const els = {}, made = [], store = o.store || {};
  const mk = id => { const cls = new Set(); const e = { id, textContent: '', value: '', dataset: {}, style: {}, children: [],
    classList: { add: c => cls.add(c), remove: c => cls.delete(c), toggle(c, on){ (on === undefined ? !cls.has(c) : on) ? cls.add(c) : cls.delete(c); }, contains: c => cls.has(c) },
    addEventListener(){}, appendChild(c){ made.push(c); }, insertBefore(c){ made.push(c); }, removeChild(){}, remove(){}, click(){}, focus(){},
    setAttribute(k, v){ this['@' + k] = v; }, getAttribute: k => null, querySelectorAll: () => [], querySelector: () => null, _cls: cls };
    let html = ''; Object.defineProperty(e, 'innerHTML', { get: () => html, set: v => { if(o.throwOn === id) throw new Error('drawing failed'); html = v; } });
    return e; };
  const env = {
    document: { body: mk('body'), documentElement: mk('html'), getElementById: id => id === 'bootErr' ? (made.find(e => e.id === id) || null) : (els[id] = els[id] || mk(id)),
      querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, removeEventListener(){}, createElement: () => mk('x'), activeElement: null },
    window: { scrollTo(){}, addEventListener(){}, postMessage(){}, innerWidth: o.width || 1280, innerHeight: 800, matchMedia: q => ({ matches: !!o.touch && /coarse/.test(q) }) },
    location: { protocol: 'file:', href: 'file:///x/Simeon.html', pathname: o.path || '/x/Simeon.html', hostname: o.host || '', hash: '', search: '', reload(){} },
    history: { pushState(){}, replaceState(){} }, navigator: { onLine: true, language: 'en' },
    localStorage: { getItem: k => k in store ? store[k] : null, setItem: (k, v) => { store[k] = v; }, removeItem: k => { delete store[k]; } },
    confirm: m => { (boot.asked = boot.asked || []).push(m); return o.yes ? o.yes(m) : false; }, alert(){}, console: { error(){}, log(){}, warn(){} },
    requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0, clearTimeout(){}, clearInterval(){},
    fetch: async () => { throw new Error('no network in the test'); },
    MutationObserver: function(){ this.observe = () => {}; }, matchMedia: q => ({ matches: !!o.touch && /coarse/.test(q) }),
  };
  const names = Object.keys(env);
  const A = new Function(...names, (o.js || js) + `
    return { S: () => S, DATA, CS, C, save, progressOut, progressMerge, seasonLastLine, sittingsOf, qPast, notesBody, cheatEdit, cheatHTML,
      cheatState, manualSet, isDone, timeOf, timeShareTake, ownMins, seasonMatch, seasonAdd, setSeasonD: v => { SEASOND = v; }, seasonOf, streakNow, isoNow, isoOf,
      ${NEW.map(n => `${n}: typeof ${n} === 'function' ? ${n} : null`).join(', ')} };`)(...names.map(n => env[n]));
  A.els = els; A.made = made; A.store = store;
  return A;
}
const canon = o => JSON.stringify(o, (k, v) => v && typeof v === 'object' && !Array.isArray(v) ? Object.keys(v).sort().reduce((a, x) => (a[x] = v[x], a), {}) : v);

// ---------------------------------------------------------------- C-1: progress from outside, cleaned
console.log('Progress from the phone link, the recovery code or a backup (C-1):');
{
  const A = boot(), c = A.C(), q = c.questions[0];
  const evil = '<img src=x onerror=alert(PAGE_KEY)>';
  const got = A.progressMerge({ courses: { [c.id]: {
    sittings: [{ at: '2026-01-01T00:00:00Z', done: evil, total: 1, got: 1, of: 2, marks: { [q.id]: [evil, '<b>2</b>'] } }],
    results: { [q.id]: { done: true, at: '9999-01-01T00:00:00Z', hit: '<i>1</i>', tot: 2, hits: [true, false] } },
    notes: [{ id: 'n1"><img src=x onerror=alert(1)>', text: 't', msgs: [] }, { id: 'n2', text: 'kept', msgs: [{ q: 'why?', a: 'because' }] }],
  } } });
  const last = A.sittingsOf(c.id).slice(-1)[0];
  ok('the merge goes through', got);
  ok('a sitting\'s numbers come in as numbers: the home screen\'s "Last time" holds no markup', last && !/[<>]/.test(A.seasonLastLine(last)), last && A.seasonLastLine(last));
  ok('…nor a question\'s "Last time"', !/<img|<b>/.test(A.qPast(q)), A.qPast(q));
  const r = A.CS().results[q.id];
  ok('a mark stamped years ahead is stamped no later than tomorrow (it can\'t beat every later mark for good)', r && Date.parse(r.at) <= Date.now() + 864e5 + 6e4, r && r.at);
  ok('…and its numbers are numbers', r && typeof r.hit !== 'string', r && JSON.stringify(r));
  const ids = (A.CS().notes || []).map(n => n.id);
  ok('a highlight whose id is markup is left out; a plain one comes in', ids.indexOf('n2') >= 0 && !ids.some(i => /</.test(String(i))), JSON.stringify(ids));

  // a student's own progress comes through the cleaning as it was
  if(!A.progressClean) ok('progressClean exists', false);
  else {
    const B = A.CS(), at = new Date(Date.now() - 3600e3).toISOString();
    B.results[c.questions[1].id] = { done: true, hits: [true, false, true], hit: 2, tot: 3, at, photo: false, typed: 'a < b & "c"', how: 'typed', line: 'first',
      why: [null, 'know', null], whyM: 'because', one: 'one line', mixWrong: 'NPV', early: true, spent: 120, via: 'Claude' };
    B.cards['k1'] = { k: 1, n: 3, t: Date.now() - 5000, s: 2.5, d: 4.1, last: Date.now() - 5000, due: '2026-12-20', first: '2026-12-01' };
    B.caseSeen = { '0_0': true }; B.rd = { r1: { s: 2, at } };
    B.mock = { start: Date.now() - 7200e3, end: Date.now() - 3600e3 };
    const out = A.progressOut(), cleaned = A.progressClean(JSON.parse(JSON.stringify(out)));
    const strip = x => { const y = JSON.parse(JSON.stringify(x)); Object.values(y.courses).forEach(b => { Object.keys(b).forEach(k => { if(b[k] === undefined) delete b[k]; }); }); return y; };
    ok('a student\'s own progress comes through the cleaning unchanged', canon(strip(cleaned).courses[c.id].results) === canon(out.courses[c.id].results)
       && canon(cleaned.courses[c.id].cards) === canon(out.courses[c.id].cards) && canon(cleaned.courses[c.id].mock) === canon(out.courses[c.id].mock)
       && canon(cleaned.courses[c.id].notes) === canon(out.courses[c.id].notes) && canon(cleaned.courses[c.id].sittings) === canon(out.courses[c.id].sittings),
       canon(cleaned.courses[c.id]).slice(0, 300));
  }
}
{
  // the recovery code's restore: chats, the cheat sheet, plan changes and looks from the box
  const A = boot(), id = A.C().id;
  if(!A.recMergeExtras) ok('recMergeExtras exists', false);
  else {
    delete A.CS().cheat; delete A.CS().chats;
    A.recMergeExtras({ courses: { [id]: {
      cheat: { sheet: { title: 'x', at: '2026-12-01T00:00:00Z', sections: [] }, opts: { font: 'x" onmouseover="alert(1)', cols: '3 evil', size: 'xs' } },
      chats: [{ id: "c1'),alert(1)//", t: [] }, { id: 'c2', t: [{ q: 'hi', a: 'there' }], demo: true, x: 'NaN' }] } },
      look: { [id]: { n: 'Mine', c: 2 }, 'x"y': { n: 'bad' } } });
    const ch = A.CS().cheat, chats = A.CS().chats || [];
    ok('a cheat sheet from the box: its settings (they go into its classes) are only what the page offers', ch && ch.opts.font === 'simeon' && typeof ch.opts.cols === 'number', ch && JSON.stringify(ch.opts));
    ok('a chat whose id is code is left out; a plain one comes in, not as the demo\'s example', chats.length === 1 && chats[0].id === 'c2' && !chats[0].demo && typeof chats[0].x === 'number', JSON.stringify(chats));
    ok('a look under an id that isn\'t one is left out', !A.S().look['x"y'] && A.S().look[id] && A.S().look[id].n === 'Mine', JSON.stringify(A.S().look));
  }
}

// ---------------------------------------------------------------- A2-1, S1-1, A5-2, B-4: what reaches the page's own code
console.log('\nValues a plan puts inside the page\'s own code (A2-1, S1-1, A5-2, B-4):');
{
  const plan = { id: 'x', title: 'T __PAGEKEY__', missing: { made: "';alert(1);//", items: [] }, history: [{ version: '1);alert(1);//' }, { version: '2' }],
    plan: [{ day: '1});alert(1);({', title: 'd' }], notes: { sections: [{ flags: [{ kind: 'x" onmouseover="alert(1)', text: 'a' }] }] },
    questions: [{ id: 'q1', day: '3', marks: '4', prompt: "<img src=x onerror=alert(1)><img style='max-width:100%' alt='a\"b' src='data:image/png;base64,AAAA'> S&P 500 <ol type=\"a\"><li>i</li></ol>" }],
    topics: { open: 'Open economy' }, sneaky: JSON.parse('{"__proto__": {"polluted": 1}}') };
  const py = `import json,sys; sys.path.insert(0, ${JSON.stringify(SRC)}); import import_plan as m; print(json.dumps(m.clean_plan(json.load(sys.stdin))))`;
  const out = JSON.parse(execFileSync('python3', ['-I', '-c', py], { input: JSON.stringify(plan) }).toString());
  ok('missing.made: plain characters only', !/['();]/.test(out.missing.made), out.missing.made);
  ok('a version that isn\'t a number is left out; one written as text becomes a number', out.history[0].version === undefined && out.history[1].version === 2, JSON.stringify(out.history));
  ok('a day that isn\'t a number is left out', out.plan[0].day === undefined, JSON.stringify(out.plan[0]));
  ok('a note flag\'s kind: plain characters only', !/["= ]/.test(out.notes.sections[0].flags[0].kind), out.notes.sections[0].flags[0].kind);
  ok('a question\'s day and marks as numbers', out.questions[0].day === 3 && out.questions[0].marks === 4, JSON.stringify(out.questions[0]));
  ok('a topic called "open" keeps its name (a map of names isn\'t numbers)', out.topics.open === 'Open economy');
  ok('no __proto__ key at any level', !/__proto__/.test(JSON.stringify(out)));
  const p = out.questions[0].prompt;
  ok('an image with a handler goes; a figure carried in the plan stays, its alt text quoted', !/onerror|src="x"/.test(p) && /<img style="max-width:100%" alt="a&quot;b" src="data:image\/png;base64,AAAA">/.test(p), p);
  ok('a bare & stays one ("S&P 500", not "S&P; 500"), and a list keeps its numbering', /S&amp;P 500/.test(p) && !/&P;/.test(p) && /<ol type="a">/.test(p), p);
}
{
  const A = boot();
  const html = A.notesBody({ body: '- a\n- b', flags: [{ kind: 'x" onmouseover="alert(1)', text: 'a' }, { kind: 'exam', text: 'b' }] });
  ok('the notes: a flag\'s kind that isn\'t one of the page\'s adds nothing to the line', !/onmouseover/.test(html) && /class="nf nf-exam"/.test(html), html);
  if(!A.planNums) ok('planNums exists', false);
  else {
    const c = A.planNums({ plan: [{ day: '1});alert(1);({' }, { day: '2' }], history: [{ version: '7' }], topics: { day: 'Day trading' } });
    ok('the page makes a plan\'s numbers numbers itself, and leaves out what isn\'t one', c.plan[0].day === undefined && c.plan[1].day === 2 && c.history[0].version === 7 && c.topics.day === 'Day trading', JSON.stringify(c));
  }
  const src = js;
  ok('What\'s new\'s Got it takes a number, Missing\'s Hide a quoted string', /seenUpdate\(\$\{\+u\.version \|\| 0\}\)/.test(src) && /missingSeen=\$\{jsq\(/.test(src));
}

// ---------------------------------------------------------------- A1-1, B-3, S1-6: the build
console.log('\nThe build: placeholders and plans built on this Mac (A1-1, B-3, S1-6):');
{
  const src2 = path.join(tmp, 'src');
  fs.cpSync(SRC, src2, { recursive: true, filter: f => !/__pycache__|\.versions/.test(f) });
  const subj = path.join(src2, 'subjects');
  for(const d of fs.readdirSync(subj)) if(fs.statSync(path.join(subj, d)).isDirectory() && !['_template', '_lib'].includes(d)) fs.rmSync(path.join(subj, d), { recursive: true });
  fs.cpSync(path.join(subj, '_template'), path.join(subj, 'evil'), { recursive: true });
  fs.appendFileSync(path.join(subj, 'evil', '__init__.py'), `
SUBJECT["id"] = "evil"
SUBJECT["title"] = "Evil __PAGEKEY__ __PDFJS__ __DEMO__"
SUBJECT["questions"] = [dict(q) for q in SUBJECT["questions"]]
SUBJECT["questions"][0]["prompt"] = SUBJECT["questions"][0]["prompt"] + "<img src=x onerror=alert(1)><script>alert(2)</script>"
`);
  const html = build(['--subjects', 'evil'], path.join(tmp, 'evil.html'), src2);
  const ejs = mainJs(html);
  let parses = true; try{ new Function(ejs); }catch(e){ parses = e.message; }
  ok('a plan with __PDFJS__ in its title still gives a page whose script runs', parses === true, parses);
  const key = (() => { try{ return fs.readFileSync(path.join(dataDir, 'page.key'), 'utf8').trim(); }catch(e){ return ''; } })()
    || (html.match(/const PAGE_KEY = "([^"]*)"/) || [])[1] || '';
  const dataTxt = (ejs.match(/const DATA = (.*);\n/) || [])[1] || '';
  ok('…its title as written: no placeholder in it filled in', /Evil __PAGEKEY__ __PDFJS__ __DEMO__/.test(dataTxt), dataTxt.slice(0, 200));
  ok('…and the page key nowhere in the plans', key.length > 10 && dataTxt.indexOf(key) < 0);
  ok('a plan built here is cleaned as a recovered one is: no handler, no script in its text', !/onerror|<script/i.test(dataTxt.replace(/<\\\//g, '</')));
}

// ---------------------------------------------------------------- A1-2, A1-3: toasts and contrast
console.log('\nToasts and contrast (A1-2, A1-3):');
{
  const z = re => +((page.match(re) || [])[1] || 0);
  const toast = z(/#toast\{[^}]*?z-index:(\d+)/), gate = z(/#gate\{position:fixed;inset:0;z-index:(\d+)/), sheet = z(/\.phSheet,body\.phone #opts\.phSheet\{[^}]*?z-index:(\d+)/);
  ok('a toast shows over the home screen, and over the phone\'s sheets', toast > gate && toast > sheet, `toast ${toast}, gate ${gate}, sheet ${sheet}`);
  const rule = sel => (page.match(new RegExp(sel.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\{[^}]*\\}')) || [''])[0];
  const white = ['.bdDo', '.tlD.exam', '.whyRow button.on', '.cvMove', '.gAva.lit .gStk', '.fixGo', '.bdLink:hover'];
  const bad = white.filter(s => /background:var\(--accent\)|background:var\(--hov-a\)/.test(rule(s)));
  ok('white text sits on the darker fill, not the accent (1.8:1 with Graphite in Dark)', !bad.length, bad.join(', '));
  ok('…and on a darker green where the green carries white text', !/background:var\(--green\)/.test(rule('.day.done .dnum')), rule('.day.done .dnum'));
}

// ---------------------------------------------------------------- A6-2: a start-up error
console.log('\nRough edges (A6-2, A6-1, A4-2, A2-3, A3-1, A3-2, H-2):');
{
  let A = null, threw = '';
  try{ A = boot({ throwOn: 'gateIn' }); }catch(e){ threw = e.message; }
  ok('an error drawing the first screen doesn\'t stop the start-up', !threw, threw);
  ok('…the cover lifts, and a card offers the export', A && A.els.boot && A.els.boot._cls.has('out') && A.made.some(e => e.id === 'bootErr' && /expJSON\(\)/.test(e.innerHTML)));
}
{
  const A = boot(), id = A.C().id;
  if(!A.chatSync) ok('chatSync exists', false);
  else {
    A.chatSync(JSON.stringify({ courses: { [id]: { canvas: { notes: [{ id: 'n1', text: 'from the other tab' }] } } } }));
    ok('the Desk follows the other tab\'s save (this tab\'s next save doesn\'t put its own back)', ((A.CS().canvas || {}).notes || []).some(n => n.id === 'n1'));
  }
}
{
  const A = boot();
  const st = A.cheatState(); st.sheet = { title: 'Sheet', at: new Date().toISOString(), plain: 1, sections: [{ h: 'H', items: [{ k: 'K', v: "Newton's law" }] }] };
  const el = { innerHTML: 'don&#39;t &amp; a &lt; b <b>x</b>', textContent: "don't & a < b x" };
  A.cheatEdit(0, 0, 'v', el); A.cheatEdit(0, 0, 'v', el); A.cheatEdit(0, 0, 'v', el);
  const v = st.sheet.sections[0].items[0].v, shown = A.cheatHTML(st.sheet, st.opts, false);
  ok('a cheat-sheet line clicked in and out: kept as its text', v === "don't & a < b <b>x</b>", v);
  ok('…and drawn once escaped, however often (no "don&amp;#39;t")', /don&#39;t &amp; a &lt; b <b>x<\/b>/.test(shown) && !/&amp;#39;|&amp;amp;/.test(shown), (shown.match(/<span[^>]*>[^]*?<\/span>/) || [''])[0]);
  const st2 = A.cheatState(A.C().id); st2.sheet = { title: 'Old', sections: [{ h: 'H', items: [{ k: 'K', v: 'don&amp;#39;t &amp;amp; go' }] }] };
  A.cheatState(A.C().id);
  ok('a sheet already spoilt by the old double escaping is mended once', st2.sheet.sections[0].items[0].v === "don't & go", st2.sheet.sections[0].items[0].v);
}
{
  const A = boot(), c = A.C(), d = c.plan[0].day;
  A.manualSet(d, true);
  const copy = JSON.parse(JSON.stringify(A.progressOut()));      // the Mac's own last upload, still in the phone's box
  A.manualSet(d, false);
  A.progressMerge(copy);
  ok('a "done before Simeon" day unticked stays unticked after a sync', !c.questions.filter(q => q.day === d).some(q => A.isDone(q.id)));
}
{
  const A = boot();
  if(!A.fitUndo) ok('fitUndo exists', false);
  else {
    delete A.S().time;
    const t = new Date(Date.now() - 1000).toISOString();
    A.CS().fitUndo = { timeSet: true, log: [] }; A.S().time = { hours: 3, weekend: null, off: [], at: t };
    const copy = JSON.parse(JSON.stringify(A.progressOut()));
    A.fitUndo(); A.progressMerge(copy);
    ok('Undo of "Use this time", with no time set before, stays undone after a sync', !A.timeOf() || !!A.S().time.none, JSON.stringify(A.S().time));
  }
}
{
  const A = boot(), today = A.isoNow();
  // three weeks studied on weekdays, weekends off
  A.S().dayLog = {};
  for(let i = 21; i >= 1; i--){ const t = new Date(today + 'T12:00:00'); t.setDate(t.getDate() - i); const w = t.getDay(); if(w !== 0 && w !== 6) A.S().dayLog[A.isoOf(t)] = { n: 3, c: 0, m: 60 }; }
  A.S().freeze = { grant: [] };
  A.S().time = { hours: 2, weekend: null, off: [0, 6], at: new Date().toISOString() };
  const before = A.streakNow().days;
  A.S().time = { hours: 2, weekend: null, off: [], at: new Date().toISOString() };
  const after = A.streakNow().days;
  ok('the streak keeps its past when days off change', before > 5 && after >= before, `${before} → ${after}`);
}
{
  const A = boot(), c = A.C(), name = c.subject + ' II';
  ok('"Statistics I" isn\'t taken for Statistics II', A.seasonMatch('Statistics I', [{ subject: 'Statistics II', code: 'ST2', title: 'Statistics II' }], true) === null);
  const exam = new Date(Date.now() + 40 * 864e5).toISOString().slice(0, 10), had = A.seasonOf().exams.length;
  boot.asked = [];
  A.setSeasonD({ name, date: exam }); A.seasonAdd();
  ok('adding an exam only like a plan\'s name asks first; Cancel adds it as an exam of its own', boot.asked.length === 1 && A.seasonOf().exams.length === had + 1, `${boot.asked.length} asked, ${A.seasonOf().exams.length} exams`);
}
{
  const A = boot(), base = A.DATA.courses[0];
  if(!A.ownSet) ok('ownSet exists', false);
  else {
    for(let i = 1; i < 4; i++) A.DATA.courses.push(Object.assign({}, base, { id: base.id + i }));
    A.S().time = { hours: 2, weekend: 3, off: [0], at: new Date().toISOString() };
    let err = '';
    try{ A.DATA.courses.forEach(c => A.ownSet(c.id, 240)); }catch(e){ err = e.message; }
    const t = err ? null : A.timeOf();
    ok('own times adding up to more than 14 hours a day don\'t wipe Your time (its weekend and days off stay)', t && t.hours <= 14 && t.weekend === 3 && t.off.join() === '0', JSON.stringify(A.S().time));
    const sum = () => A.DATA.courses.reduce((a, c) => a + A.ownMins(c), 0);
    ok('…and the page cuts them back to 14 hours, so the Mac\'s slider is never asked for more', sum() <= 14 * 60, sum());
    A.DATA.courses.forEach(c => { delete A.S().courses[c.id].goal; });
    A.timeShareTake({ at: Date.now() + 60000, own: Object.fromEntries(A.DATA.courses.map(c => [c.id, 240])) });
    ok('own times from an app adding up to more than 14 hours are cut back too, the last given first (H-2)',
       sum() === 14 * 60 && A.ownMins(A.DATA.courses[0]) === 240 && A.ownMins(A.DATA.courses[3]) === 120, A.DATA.courses.map(c => A.ownMins(c)).join());
    ok('…and Your time is still a time', !!A.timeOf() && A.timeOf().hours <= 14, JSON.stringify(A.S().time));
  }
}

// ---------------------------------------------------------------- P-1, P-2, P-3, P-5: the demo and the phone page
console.log('\nThe demo and the phone page (P-1, P-2, P-3, P-5):');
{
  const demo = mainJs(build(['--subjects', '_template', '--demo'], path.join(tmp, 'demo.html')));
  const D = boot({ js: demo, width: 1280, host: 'getsimeon.com', path: '/demo' }), W = boot({ js: demo, width: 1800, host: 'getsimeon.com', path: '/demo' });
  if(!D.dpState) ok('dpState exists', false);
  else {
    ok('the demo\'s phone starts tucked at the side in a window with no room beside the page', D.dpState().tucked === true);
    ok('…and beside the page in a wide one', W.dpState().tucked === false);
    D.S().dphone = { side: 'right', place: 0.5, tucked: false };
    ok('…once brought out by hand, it stays out', D.dpState().tucked === false);
  }
  ok('on a touch screen (an iPad) there\'s no phone in the tablet', /\|\| dpTouch\(\)\) return;/.test(demo));
  ok('miniSimeon opening by himself doesn\'t take the keyboard, and only waves where he\'d cover the Today card', /function miniAuto[^]*?if\(!dpRoom\(\)\)[^]*?miniOpen\(true\)/.test(demo) && /const f = !quiet &&/.test(demo));
  ok('the demo\'s chat chips are answered by miniSimeon, not left in a greyed-out box', /function chatIdea\(b\)\{[^]*?onDemo\(\)[^]*?miniAsk\(b\.textContent\)/.test(demo));

  const phone = mainJs(build(['--phone', '--subjects', 'none'], path.join(tmp, 'phone.html')));
  const P = boot({ js: phone, path: '/phone' });
  const gate = P.els.gateIn ? P.els.gateIn.innerHTML : '';
  ok('the phone page with no link: Mac or Windows, and somewhere to go', /Mac or Windows/.test(gate) && /href="\/demo"/.test(gate) && /href="\/"/.test(gate), gate.slice(0, 200));
}

// ---------------------------------------------------------------- O-1: the game
console.log('\nThe game (O-1):');
{
  const run = fs.readFileSync(path.join(ROOT, 'game', 'run.html'), 'utf8');
  ok('a paused run isn\'t a run in progress: the finished plan\'s report shows', /const playing = mode === "run";/.test(run) && !/mode === "run" \|\| mode === "paused"/.test(run));
  ok('…and the Windows copy is the same game', fs.readFileSync(path.join(ROOT, 'desktop', 'ui', 'run-game.html'), 'utf8') === run);
}

fs.rmSync(tmp, { recursive: true, force: true });
console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
