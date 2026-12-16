// The public demo looks lived in, with miniSimeon on its edge: built with --demo, a first visit is given a week of marks behind it (most tried
// first, a few mistakes with their causes, one topic you can explain; a streak with a
// day off let off, mixed marks, a goal), the exam is always a few weeks ahead, and a returning visitor's own saves are
// left alone. A normal build never does any of it.
require('./sandbox');   // SIMEON_DATA_DIR in a temp folder: no build here touches the real Simeon folder
require('./clock').pinDay(14);   // whatever the date, an afternoon: never late evening, across midnight or a clock change (M-4)
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const ROOT = path.join(__dirname, '..');
const subject = (JSON.parse(fs.readFileSync(path.join(ROOT, 'src', 'deploy.json'), 'utf8')).demo || [])[0];
if(!subject || !fs.existsSync(path.join(ROOT, 'src', 'subjects', subject))){ require('./skip')('no demo plan in this copy'); }
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-demo-'));
const build = demo => { const out = path.join(tmp, demo ? 'demo.html' : 'plain.html');
  execFileSync('python3', [path.join(ROOT, 'src', 'build_app.py'), '--subjects', subject, '--out', out, ...(demo ? ['--demo'] : [])], {stdio: 'ignore'});
  return fs.readFileSync(out, 'utf8').match(/<script>\n([\s\S]*)<\/script>/)[1]; };

function load(js, store, search, width){
  const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
    classList:{ add(){}, remove(){}, toggle(){}, contains: () => false }, addEventListener(){}, appendChild(){}, insertBefore(){}, parentNode: null,
    setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector: () => search || width ? mk('q') : null, getContext: () => ({ clearRect(){}, fillRect(){} }), getBoundingClientRect: () => ({top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0}) });
  const els = {};
  const env = {
    document: { body: mk('body'), documentElement: mk('html'), getElementById: id => id === 'boot' ? null : (els[id] = els[id] || mk(id)),
      querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
    window: { scrollTo(){}, addEventListener(){}, postMessage(){}, innerWidth: width || 1280, innerHeight: 800 },
    location: { protocol:'https:', href:'https://getsimeon.com/demo#/', hostname:'getsimeon.com', pathname:'/demo', search: search || '', hash:'', reload(){} },
    history: { pushState(){}, replaceState(){} },
    localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
    sessionStorage: { getItem: () => null, setItem(){}, removeItem(){} },
    confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0,
    matchMedia: () => ({ matches: false }), MutationObserver: function(){ this.observe = () => {}; }, fetch: async () => { throw new Error('no network'); },
  };
  const names = Object.keys(env);
  return new Function(...names, js + `
    return { doc: document, goalRun, S: () => S, C, CS, save, miniAuto, tourStart, TOUR, gated: () => gated, streakOf, studyLog, sinceExport, timeOf, isoNow, examDateOf, miniToday, miniGeo, miniPaint, miniQuick, todayDay, goalLog, streakRule, MINI, PHONE, KEY, dpGeo, dpMake, DP, progressMerge, DEMO_FRAME };`)(...names.map(n => env[n]));
}

const demo = build(true), plain = build(false);

// ---- a first visit to the demo ----
let store = {};
let A = load(demo, store);
const c = A.C(), R = A.CS().results, marked = Object.keys(R);
ok('the first visit is given marks', marked.length > 5, marked.length);
ok('…on the plan\'s first seven days', marked.every(id => c.plan.slice(0, 7).some(p => p.day === c.questions.find(q => q.id === id).day)));
const todays = marked.filter(id => new Date(R[id].at).toDateString() === new Date().toDateString());
ok('…one of them today, the seventh day\'s, a quarter of an hour on it', todays.length === 1 && c.questions.find(q => q.id === todays[0]).day === c.plan[6].day && R[todays[0]].spent === 675, todays.length);
const log = A.studyLog(c), dates = {}; Object.keys(log).forEach(d => dates[d] = log[d].n);
const k = A.streakOf(dates, A.isoNow(), A.streakRule());
ok('a seven-day streak, the day off kept as a freeze, today in it', k.days === 7 && k.today, JSON.stringify(k));
const hits = marked.map(id => R[id].hit / R[id].tot);
ok('the marks are mixed', Math.min(...hits) < 0.7 && Math.max(...hits) >= 0.7);
ok('most of them timed', marked.filter(id => R[id].spent >= 20).length > marked.length / 2);
ok('most tried first, with a line; a few looked first', (() => { const t = marked.filter(id => R[id].how === 'line' && R[id].line).length,
  n = marked.filter(id => R[id].how === 'none').length; return t > marked.length / 2 && n > 0 && t + n === marked.length; })());
ok('a few missed points have a cause, so Your mistakes shows', marked.some(id => Array.isArray(R[id].why) && R[id].why.some(Boolean)));
ok('…a didn\'t know it among them', marked.some(id => (R[id].why || []).includes('know')));
ok('one topic tested with Simeon: Can explain it shows', (() => { const ex = A.CS().ex || {}, t = Object.keys(ex)[0];
  return t && ex[t].v === 'yes' && (c.topics || {})[t] !== undefined; })());
ok('the demo plan has kinds, so What this exam rewards shows', c.questions.filter(q => q.year !== 'Practice').every(q => q.kind));
ok('a goal in whole hours that the plan fits in (never Doesn\'t fit)', (() => { const t = A.timeOf(), g = A.goalRun();
  return t && Number.isInteger(t.hours) && g.ps.every(p => p.state !== 'short' && p.state !== 'nodays'); })(), JSON.stringify(A.timeOf()));
ok('focus blocks', A.S().pomCount > 0);
ok('no nudge to back up a week that isn\'t theirs', A.sinceExport() === 0, A.sinceExport());
const away = Math.round((new Date(A.examDateOf(c) + 'T12:00:00') - new Date(A.isoNow() + 'T12:00:00')) / 864e5);
ok('the exam is weeks ahead', away >= 14, away);
ok('…on a weekday', [1, 2, 3, 4, 5].indexOf(new Date(A.examDateOf(c) + 'T12:00:00').getDay()) >= 0);
ok('…and the plan\'s line about it says the same day', typeof c.exam !== 'string' || !/\b\d{1,2} [A-Z][a-z]{2}\b/.test(c.exam)
  || c.exam.indexOf(new Date(A.examDateOf(c) + 'T12:00:00').toLocaleDateString('en-GB', {weekday: 'short', day: 'numeric', month: 'short'}).replace(',', '')) >= 0, c.exam);

// ---- miniSimeon, on the window's edge ----
const mk = A.miniToday(), day = c.plan[6].day, qs7 = c.questions.filter(q => q.day === day);
ok('miniSimeon counts today: one of the seventh day\'s done', mk.done === 1 && mk.of === qs7.length, `${mk.done} of ${mk.of}`);
ok('…and the streak', mk.streak === 7, mk.streak);
const g = A.miniGeo(450);
ok('his tab is on the left edge (the phone has the right), 62% of the way up', !g.right && g.tab.x === 0 && Math.abs((g.tab.y + g.tab.h / 2) - 0.38 * 800) < 1, JSON.stringify(g.tab));
ok('…and his card opens from it, against the same edge', g.card.x === 0 && g.card.y <= g.tab.y && g.card.y + g.card.h >= g.tab.y + g.tab.h);
{ const side = A.doc.getElementById('side'), was = side.getBoundingClientRect;
  side.getBoundingClientRect = () => ({left: 0, right: 235, width: 235, top: 0, bottom: 800, height: 800});
  const gs = A.miniGeo(450);
  ok('with the sidebar there, his tab rests against its edge, not over its icons; the card still opens from the window\'s edge (P-2)', gs.tab.x === 235 && gs.card.x === 0, JSON.stringify(gs.tab));
  A.S().dphone = {side: 'left', place: 1, tucked: true};
  const dl = A.dpGeo();
  ok('…and the phone tucked on his side stays clear of him', Math.abs(dl.x + 417 * dl.k - (235 + 46 + 8) - 44) < 0.01, JSON.stringify(dl));
  delete A.S().dphone;
  side.getBoundingClientRect = () => ({left: -240, right: -6, width: 234, top: 0, bottom: 800, height: 800});
  ok('…a sidebar slid out of view counts for nothing', A.miniGeo(450).tab.x === 0);
  side.getBoundingClientRect = was; }
A.S().mini = {side: 'right', place: 0.95};
const gl = A.miniGeo(450);
ok('dragged to the right near the top: there, and the card kept on the window', gl.right && gl.tab.x + gl.tab.w === 1280 && gl.card.x + gl.card.w === 1280 && gl.card.y >= 14 && gl.tab.y >= 14, JSON.stringify(gl.tab));
delete A.S().mini;
ok('a page with no real window to draw on is left alone', (A.miniPaint(), !A.MINI.el));

ok('a quarter of an hour of the goal today', Math.round((A.goalLog(c)[A.isoNow()] || {}).m) === 15, JSON.stringify(A.goalLog(c)[A.isoNow()]));
ok('today is the seventh day, not a finished one', A.todayDay() === c.plan[6].day, A.todayDay());

// ---- Ask Simeon, on miniSimeon's card ----
A.MINI.k = A.miniToday();
const ans = q => A.miniQuick(q);
let r = ans('What should I do today?');
ok('"what should I do today": today\'s day, what\'s left, a button to it', /day 7/.test(r.html) && /2 of 3/.test(r.html) && r.links[0] && r.links[0].page === 'day' && r.links[0].ctx.day === c.plan[6].day, r.html);
r = ans('open day 3');
ok('a day by number', r.links[0] && r.links[0].ctx.day === 3 && r.html.indexOf(c.plan[2].title.slice(0, 10)) >= 0);
r = ans('How am I doing?');
ok('progress, and the weakest topic to practise', r.links[0].page === 'prog' && (r.links.length === 1 || r.links[1].page === 'practice'), r.html);
r = ans('the formula sheet');
ok('the formula sheet', r.links[0] && r.links[0].page === 'ref');
r = ans('what is the meaning of life');
ok('anything else: it\'s a demo, and where to get Simeon', /demo/.test(r.html) && /#download/.test(r.html) && !r.links.length);

// ---- the phone, floating over the page ----
ok('in a window with no room beside the page (1280) the phone starts tucked at the side, over nothing', A.dpGeo().x === 1280 - 44, A.dpGeo().x);
A.S().dphone = {side: 'right', place: 0.5, tucked: false};
const dg = A.dpGeo();
ok('the phone: on the right, miniSimeon on the left, scaled to fit the window\'s height', Math.abs(dg.x + dg.w - (1280 - 20)) < 0.01 && dg.h <= 800 - 64 - 20 + 0.01 && dg.k < 1 && dg.y >= 64, JSON.stringify(dg));
A.S().dphone = {side: 'right', place: 0.5, tucked: true};
const dt = A.dpGeo();
ok('…tucked to the right: its edge still showing', dt.x === 1280 - 44, dt.x);
A.S().mini = {side: 'right'};
ok('…and beside miniSimeon\'s tab when he\'s been moved to its side', A.dpGeo().x === 1280 - (46 + 8) - 44, A.dpGeo().x);
delete A.S().mini;
A.S().dphone = {side: 'left', place: 1, tucked: true};
const dtl = A.dpGeo();
ok('…tucked to the left: its edge showing there, beside miniSimeon', Math.abs(dtl.x + 417 * dtl.k - (46 + 8) - 44) < 0.01 && Math.abs(dtl.y + dtl.h - 780) < 0.01, JSON.stringify(dtl));
delete A.S().dphone;
ok('a page with no real window to draw on gets no phone', (A.dpMake(), !A.DP.el));
ok('the page itself isn\'t the phone', !A.PHONE && A.KEY === 'simeon_v1');
const pair = store.simeon_demo_pair && JSON.parse(store.simeon_demo_pair);
ok('the page\'s marks are left for the phone', pair && Object.keys(pair.courses[c.id].results).length === marked.length);
const P = load(demo, store, '?phone');
ok('?phone is the phone page, keeping its progress apart from a real phone\'s', P.PHONE && P.KEY === 'simeon_demophone_v1' && store.simeon_demophone_v1 && !store.simeon_phone_v1);
ok('…given the same week', Object.keys(P.CS().results).length === marked.length);
const q1 = c.questions.find(q => !A.CS().results[q.id]);
P.CS().results[q1.id] = {done: true, hits: [true], hit: 1, tot: 1, at: new Date().toISOString()}; P.save();
ok('a mark on the phone comes to the page', A.progressMerge(JSON.parse(store.simeon_demo_pair)) && !!A.CS().results[q1.id]);
ok('…once', !A.progressMerge(JSON.parse(store.simeon_demo_pair)));
P.dpMake();
ok('the phone has no phone of its own, nor miniSimeon', !P.DP.el && !P.MINI.el);
P.miniAuto();
ok('…and miniSimeon doesn\'t open on it', !P.MINI.open);

// ---- the demo opened on a phone ----
const M = load(demo, {}, '', 390);
ok('on a phone the demo is the phone page, given the same week', M.PHONE && !M.DEMO_FRAME && M.KEY === 'simeon_demophone_v1' && Object.keys(M.CS().results).length === marked.length);
M.dpMake(); M.miniAuto();
ok('…with no phone over it, nor miniSimeon', !M.DP.el && !M.MINI.el && !M.MINI.open);
ok('a phone-sized window on a normal build is still the Mac\'s page', !load(plain, {}, '', 390).PHONE);

// ---- an earlier visit today had fixed today as day 1 ----
store = {}; A = load(plain, store); A.S().course = c.id; A.CS().today = {date: A.isoNow(), day: c.plan[0].day}; A.save();
A = load(demo, store);
ok('a day fixed earlier today isn\'t kept: today is the seventh', A.todayDay() === c.plan[6].day, A.todayDay());

// ---- coming back ----
A.save();
const first = marked[0];
delete A.CS().results[first]; A.save();
A = load(demo, store);
ok('a returning visitor isn\'t given the week again', !A.CS().results[first] && Object.keys(A.CS().results).length === marked.length - 1);

// ---- a visitor who has saves of their own (an older visit) ----
store = {}; A = load(plain, store); const own = A.C().id; A.S().course = own;
A.CS().results[c.questions[0].id] = {done: true, hits: [true], hit: 1, tot: 1, at: new Date().toISOString()}; A.save();
// the demo knows its plan by deploy.json's label, not the plan's own id: an older visit to it saved under that
Object.keys(store).forEach(k => { store[k] = store[k].split(JSON.stringify(own)).join(JSON.stringify(c.id)); });
A = load(demo, store);
ok('their own marks are kept, nothing added', Object.keys(A.CS().results).length === 1);

// ---- anywhere but the demo ----
store = {}; A = load(plain, store);
A.miniPaint();
ok('a normal build has no miniSimeon', !A.MINI.el && !A.MINI.k);
A.dpMake();
ok('…nor the phone, nor anything left for one', !A.DP.el && !store.simeon_demo_pair);
ok('a normal build is given nothing', Object.keys((A.S().courses[c.id] || {}).results || {}).length === 0 && !A.S().demoSeeded);
ok('…and keeps the plan\'s own exam', A.examDateOf(A.C()) === A.C().examDate , A.examDateOf(A.C()));

fs.rmSync(tmp, {recursive: true, force: true});
console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
