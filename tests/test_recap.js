// The day's recap: under Done for today, what was marked today and how it went, the minutes, the streak, the best topic
// and the one to look at again, and tomorrow's, all from the page's own saves. A line from Simeon: the page's own, in his
// voice, or his own words from the Mac app (/ask, kind "recap"), asked once a day and kept. Simeon hops the first time.
const fs = require('fs');
require('./clock').pinDay(14);      // whatever the date, an afternoon: never across midnight (review M-4)
const html = fs.readFileSync(require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const store = {};
const mk = id => { const cls = new Set(); return { id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
  classList:{ add: c => cls.add(c), remove: c => cls.delete(c), toggle(){}, contains: c => cls.has(c) }, addEventListener(){}, appendChild(){},
  setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null,
  getContext: () => ({ clearRect(){}, fillRect(){} }) }; };
const els = {};
let reduce = false, fetchImpl = async () => { throw new Error('no network'); };
const env = {
  document: { body: mk('body'), documentElement: mk('html'), getElementById: id => id === 'boot' ? null : (els[id] = els[id] || mk(id)),
    querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
  window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
  location: { protocol:'file:', href:'file:///Users/me/Simeon/Simeon.html#/x', hostname:'', hash:'', reload(){} },
  history: { pushState(){}, replaceState(){} },
  localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
  confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0,
  matchMedia: () => ({ matches: reduce }),
  fetch: (...a) => fetchImpl(...a),
};
const names = Object.keys(env);
const A = new Function(...names, js + `
  return { S: () => S, DATA: () => DATA, C, CS, ASK: () => ASK, todayDay, doneForToday, dashToday, doneTodayCard, recapOf, recapLine,
    recapHTML, recapFacts, recapAfter, recapAsk, isoNow, ungate: () => { gated = false; }, setLang: l => { S.lang = l; langApply(); } };`)(...names.map(n => env[n]));

const plan = A.DATA().courses.find(c => !c.unit && c.plan.length > 1 && c.questions.filter(q => q.day === c.plan[0].day).length >= 2);
if(!plan){ require('./skip')('no plan with two questions on its first day in this copy'); }
A.S().course = plan.id;
// Out of the time schedule: on it, a day done with time still left today moves straight on to the next (todayDay), and
// how much time is left depends on how near the plan's exam is: from mid-January 2027 this failed on its own (review M-3).
A.CS().goal = { none: true, at: 'test' };
const d1 = plan.plan[0].day, qs = plan.questions.filter(q => q.day === d1);
const b = A.CS();
const now = new Date().toISOString();

// ---- before the day is done: no recap ----
b.today = { date: A.isoNow(), day: d1 };
ok('no recap while today\'s day is still to do', !A.doneForToday());

// ---- the day done: the first question well, the rest badly ----
qs.forEach((q, i) => { b.results[q.id] = { done: true, at: now, hit: i === 0 ? q.points.length : 0, tot: q.points.length || 1 }; });
ok('today\'s day is done', A.doneForToday());
const r = A.recapOf(d1);
const got = qs.reduce((a, q) => a + b.results[q.id].hit, 0), of = qs.reduce((a, q) => a + b.results[q.id].tot, 0);
ok('it counts today\'s questions', r.n === qs.length, r.n);
ok('…and the marks, as a percentage', r.got === got && r.of === of && r.pct === Math.round(100 * got / of), `${r.got}/${r.of} ${r.pct}%`);
ok('the streak counts today', r.streak >= 1);
ok('tomorrow is the next day of the plan', r.next && r.next.day === plan.plan.find(p => p.day > d1).day);
ok('the plan isn\'t finished', !r.finished);
ok('a question ticked off without marking doesn\'t count', (() => { const q = plan.questions.find(x => x.day !== d1);
  b.results[q.id] = { done: true, manual: true, at: now }; const n = A.recapOf(d1).n; delete b.results[q.id]; return n === qs.length; })());
ok('one marked yesterday doesn\'t either', (() => { const q = plan.questions.find(x => x.day !== d1), y = new Date(Date.now() - 864e5 * 2).toISOString();
  b.results[q.id] = { done: true, at: y, hit: 1, tot: 1 }; const n = A.recapOf(d1).n; delete b.results[q.id]; return n === qs.length; })());

// ---- the card ----
const card = A.doneTodayCard(d1);
ok('Done for today still says so', /That's today's done\./.test(card) && /Done for today/.test(card));
ok('…with Simeon in it', /id="rcSq"/.test(card));
ok('…the numbers', /class="rcStats"/.test(card) && card.includes(`${r.pct}%`) && card.includes(`${r.got} of ${r.of} marks`));
ok('…a line from Simeon', /id="rcLine"/.test(card));
ok('…and tomorrow', /<b>Tomorrow<\/b>/.test(card));
ok('…and the acorns\' place', /id="rcBurst"/.test(card));
// a topic's name is the plan's words: escaped
const was = Object.assign({}, plan.topics);
Object.keys(plan.topics).forEach(k => { plan.topics[k] = '<img src=x onerror=alert(1)>'; });
const bad = A.doneTodayCard(d1);
ok('a topic\'s name is escaped', !bad.includes('<img src=x') && bad.includes('&lt;img'));
Object.assign(plan.topics, was);

// ---- his line, from the page ----
const weakR = Object.assign({}, r, { finished: false, milestone: false, goalHit: false, weak: { name: 'Annuities', pct: 20 } });
ok('a weak topic is named, kindly', /Annuities cost you marks/.test(A.recapLine(weakR)));
A.S().ap = { voice: 'cheeky' };
ok('…and cheekily, in the cheeky voice', /Annuities got you today/.test(A.recapLine(weakR)));
A.S().ap = {};
ok('a milestone streak comes first', /7 days in a row/.test(A.recapLine(Object.assign({}, weakR, { milestone: true, streak: 7 }))));
ok('the whole plan done, before anything', /whole plan/.test(A.recapLine(Object.assign({}, weakR, { finished: true, milestone: true }))));
ok('an ordinary day still gets a line', A.recapLine(Object.assign({}, weakR, { weak: null, pct: 50 })).length > 10);
A.setLang('sv');
ok('in Swedish too', /kostade poäng/.test(A.recapLine(weakR)));
A.setLang('nl');
ok('…and Dutch', /kostte je punten/.test(A.recapLine(weakR)));
A.setLang('en');

// ---- what Simeon is told ----
b.qn = b.qn || {}; b.qn[qs[1].id] = { t: 'I mixed up the rates again' };
const facts = A.recapFacts(A.recapOf(d1));
ok('Simeon is told what was finished, the marks and tomorrow', /Finished today:/.test(facts) && /Questions marked today:/.test(facts) && /Tomorrow:/.test(facts));
ok('…and the student\'s own note on a question', facts.includes('I mixed up the rates again'));
ok('…but no plan ids or keys', !facts.includes(plan.id) && !/PAGE_KEY|simeon_v1/.test(facts));

// ---- the first time today: the hop, once, and not behind the plan picker ----
delete b.recap;
A.recapAfter();
ok('not while the plan picker is over it', !els.rcSq.classList.contains('hop') && !b.recap.shown);
A.ungate();
A.recapAfter();
ok('Simeon hops the first time it\'s shown today', els.rcSq.classList.contains('hop'));
ok('…and that\'s remembered', b.recap && b.recap.shown && b.recap.date === A.isoNow());
els.rcSq.classList.remove('hop');
A.recapAfter();
ok('…so he doesn\'t hop again today', !els.rcSq.classList.contains('hop'));
delete b.recap; reduce = true; els.rcSq = mk('rcSq');
A.recapAfter();
ok('Reduce Motion keeps him still', !els.rcSq.classList.contains('hop') && b.recap.shown);
reduce = false;

// ---- his own line, from the Mac app ----
(async () => {
  let sent = [];
  fetchImpl = async (url, o) => { if(/health/.test(url)) return { ok: true, json: async () => ({ ok: true, ask: true, recap: true }) };
    sent.push(JSON.parse(o.body)); return { ok: true, json: async () => ({ answer: '**Good** work on the first question. Tomorrow, the next day.' }) }; };
  A.ASK().up = true; A.ASK().recap = false;
  await A.recapAsk();
  ok('an app without the recap isn\'t asked', sent.length === 0);
  A.ASK().recap = true; A.S().ap = { voice: 'cheeky' };
  await A.recapAsk();
  ok('the app is asked once, kind recap', sent.length === 1 && sent[0].kind === 'recap');
  ok('…with the facts, the language and the voice', /Questions marked today/.test(sent[0].facts) && sent[0].lang === 'en' && sent[0].voice === 'cheeky');
  ok('his line is kept for today, cleaned of markdown', b.recap.line === 'Good work on the first question. Tomorrow, the next day.' && b.recap.lang === 'en');
  ok('…and shown in place', els.rcLine.textContent === b.recap.line);
  ok('…and the card shows it after', A.doneTodayCard(d1).includes('Good work on the first question'));
  await A.recapAsk();
  ok('he isn\'t asked again the same day', sent.length === 1);
  A.setLang('sv'); A.ASK().up = true;     // (an earlier health check, against no app, may have put it down)
  await A.recapAsk();
  ok('…unless the language changes', sent.length === 2 && sent[1].lang === 'sv');
  A.setLang('en');
  fetchImpl = async () => { throw new Error('closed'); };
  b.recap = { date: A.isoNow(), shown: true };
  await A.recapAsk();
  ok('with the app gone, the page\'s own line stays', !b.recap.line && A.doneTodayCard(d1).includes('id="rcLine"'));
  A.S().ap = {};

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})();
