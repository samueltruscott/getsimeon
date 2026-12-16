// Your time: there's always one. Until the student sets theirs, Simeon assumes 1.5 h a day for each plan sharing it (timeAssumed),
// never saved, and says no plan fits or is tight on it: a shortfall asks for the real time first.
// It's set on You, the home screen's own page, not inside a plan: your time (hours a day, weekends, days off) is shared by
// every plan, each with its own aim: the days run forward, the nearest exam first, so each plan knows when it'd be done or
// how short it falls, and today's split comes out of the same run. A ring, the week and the days your hours were hit; a
// home-screen widget. Carried to the phone, the newest winning.
require('./clock').pinDay(14);   // whatever the date, an afternoon: never late evening, across midnight or a clock change (M-4)
const fs = require('fs');
const html = fs.readFileSync(require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const store = {};
const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
  classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){},
  setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null });
const els = {};
const env = {
  document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
    querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
  window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
  location: { protocol:'file:', href:'file:///Users/me/Simeon/Simeon.html#/x', hostname:'', hash:'', reload(){} },
  history: { pushState(){}, replaceState(){} },
  localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
  confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0,
  fetch: async (...a) => { if(globalThis.__fetch) return globalThis.__fetch(...a); throw new Error('no network'); },
};
const names = Object.keys(env);
const A = new Function(...names, js + `
  return { todayCard, ongoingOf, ongoingBy, goalSays, seasonState, timelineCard, S: () => S, DATA: () => DATA, C, CS, goalClean, timeClean, timeOf, aimOf, goalRun, seasonSummaryOut, seasonEdit, SEASONE: () => SEASONE, calSittings, todaySummary, goalMix, schedToday, todayDay, doneForToday, examDateOf, adjLog, skipped, seasonHTML, seasonPast, seasonFinish, seasonDone, seasonBringOpen, seasonBring, qPast, sittingsOf, SB: v => { SEASONB = v; }, progressMerge: typeof progressMerge === "function" ? progressMerge : null, goalIn, isHidden, showPlan, hidePlan, seasonLeave: id => youAim(id, ""), seasonBack, seasonRows, seasonOf, seasonClean, seasonLink, seasonBuild, planNames, seasonOpen, seasonAdd, seasonDate, seasonRemove, seasonPastOut, awayOf, SEASON_SYNC: () => SEASON_SYNC, save, seasonShareOut, seasonShareTake, seasonShareAt, SD: v => { SEASOND = v; }, progressOut: () => progressOut(), setMins, dayLeftMins, goalNeed, goalDash, timeSet, timeCard, timeDaysSet, timeAwayAdd, timeAwayDrop, awayOf, streakRule, notBefore, onSchedule, startOf, startCard, dayDate, adjApply, adjLabel: typeof adjLabel === 'function' ? adjLabel : null, vSettings, goalDayMins,
    labelsOf, typeRank, qtypeOf, lastWeekCard, vPractice, timeShareOut, timeShareTake, seasonSummaryOut, ownSet, ownAuto, ownMins, ownNeed, ownClean, timeSliderHTML, tsTotalSet, timeIsSet, goalNew, goalSet, goalSave, homeGoalPh, vYou, youAim, goalWords, GOALD: () => GOALD, fitPropose, fitOpen, fitApply, fitUndo, fitKeep, fitCancel, fitDays, adjOf, todayDay, FIT: () => FIT, goalRemove, goalLeave, goalToday, goalVisual, youRing, homeHello, todaySummary, goalBudgetOut, goalFromBuild, timeCard, ringFlip, homeOf, progressOut, progressMerge, vDash, langApply, setLang: l => { S.lang = l; langApply(); } };`)(...names.map(n => env[n]));


const plans = A.DATA().courses.filter(c => !c.unit && c.questions.length);
if(plans.length < 2){ require('./skip')('fewer than two plans in this copy'); }
const [c, d2] = plans;
// only these two plans count: the rest are hidden for the test
A.S().hidden = A.DATA().courses.filter(x => x.id !== c.id && x.id !== d2.id).map(x => x.id); A.S().hiddenDefaulted = true;
A.S().course = c.id;
const iso = k => { const t = new Date(); t.setDate(t.getDate() + k); const z = n => String(n).padStart(2, '0'); return t.getFullYear() + '-' + z(t.getMonth() + 1) + '-' + z(t.getDate()); };
const bucket = id => A.S().courses[id] || (A.S().courses[id] = { results: {}, caseSeen: {}, shockSeen: {}, wxSeen: {}, notes: [], cards: {} });
const exam = (id, k) => { const b = bucket(id); b.adj = Object.assign(b.adj || {}, { exam: iso(k) }); };
const run = () => A.goalRun(), of = (r, id) => r.ps.find(p => p.id === id);
exam(c.id, 40); exam(d2.id, 40);

// ---- before the student sets a time: 1.5 h a day for each plan, assumed ----
ok('a time is assumed: 1.5 h for each of the two plans', A.timeOf() && A.timeOf().assumed && A.timeOf().hours === 3 && A.goalRun() !== null);
{ d2.unit = 'Block';                 // a plan in blocks shares the time like any other: counted in the guess, given its time today
  ok('…a plan in blocks counts too: still 3 h', A.timeOf().assumed && A.timeOf().hours === 3);
  ok('…and it has its share of today', A.schedToday(d2) !== null && A.goalRun().ps.some(p => p.id === d2.id));
  delete d2.unit; }
ok('…and never saved', A.S().time === undefined || !A.timeClean(A.S().time) || A.timeClean(A.S().time).none);
ok('…so there\'s no grey Set a goal any more', A.homeGoalPh() === '');
{ const r = A.goalRun(), p = of(r, c.id);
  ok('…and no verdict on it: no "it fits" or "tight" (quiet whenever it fits now)', p.state === 'short' || (A.seasonState(r, c.id) === null && !/It fits|tight/.test(A.goalSays(r, p).line)));
  ok('…a shortfall names the assumed time and asks for the real one', p.state !== 'short' || (/1\.5 h a day for each plan/.test(A.goalSays(r, p).line) && /goalNew/.test(A.goalSays(r, p).tips.join(' ')))); }
ok('…Settings says it\'s Simeon\'s guess and offers to set it', /Simeon's guess/.test(A.timeCard()) && /Set your time/.test(A.timeSet()));
ok('You offers to set your time', /Set your time/.test(A.vYou()));
A.goalRemove(true);
ok('× (an older save) changes nothing: still the assumed time', A.homeGoalPh() === '' && A.timeOf().assumed);

// ---- setting it ----
A.goalNew();
ok('Set a goal opens the form for your time, in Settings', A.GOALD() && !('aim' in A.GOALD()) && /Hours a day/.test(A.timeSet()) && !/Hours a day/.test(A.vYou()));
ok('…the first time with every weekday lit and the weekend off', A.GOALD().off.slice().sort().join() === '0,6' && (A.timeSet().match(/class="chip on" aria-pressed="true" onclick="goalSet/g) || []).length === 5);
A.goalSet('hours', '3'); A.goalSet('off', 6); A.goalSet('weekend', '1');
A.goalSave();
A.youAim(c.id, 'top'); A.goalWords('I need a <7>');
const t = A.timeOf();
ok('your time is saved once, for every plan', t && t.hours === 3 && t.weekend === 1 && t.off.join() === '0' && A.S().time.hours === 3);
ok('…and the aim and words with this plan', A.aimOf(c) === 'top' && A.CS().goal.say === 'I need a <7>' && !('hours' in A.CS().goal));
ok('another plan counts as a good grade until it\'s set', A.aimOf(d2) === 'good');
ok('Today shows it, escaped', /goalCard/.test(A.goalDash()) && A.goalDash().includes('I need a &lt;7&gt;') && !/goalPh/.test(A.goalDash()));
ok('…with the way to Settings, where your time is changed', /openTime\(\)/.test(A.goalDash()) && !/goalNew/.test(A.goalDash()));
ok('You shows how the week went, and sends you to Settings for your time', (y => !y.includes("youAim(") && !/Hours a day/.test(y) && /openTime\(\)/.test(y))(A.vYou()));;
ok('Settings, Your time has your hours and every plan\'s aim and words', (h => /Your hours/.test(h) && /What to cover/.test(h) && /In your words/.test(h) && h.includes('I need a &lt;7&gt;') && (h.match(/class="timeAim"/g) || []).length >= 2)(A.timeSet()));
ok('…and a plan\'s own settings don\'t repeat them', !/What to cover/.test(A.vSettings().split('id="set-plan"')[1].split('id="set-focus"')[0]));
A.youAim(d2.id, ''); ok('a plan left out from You is out', A.aimOf(d2) === null);
A.youAim(d2.id, 'good'); ok('…and counted in again', A.aimOf(d2) === 'good');
const sun = new Date(2026, 9, 18), sat = new Date(2026, 9, 17), mon = new Date(2026, 9, 19);
ok('a day off has no time, a Saturday the weekend\'s, a Monday the weekday\'s', A.goalDayMins(t, sun) === 0 && A.goalDayMins(t, sat) === 60 && A.goalDayMins(t, mon) === 180);

// ---- two plans, one person ----
A.S().time = A.timeClean({ hours: 14, off: [], at: '2026-10-20T10:00:00Z' });
let r = run();
const nc = of(r, c.id).need, nd = of(r, d2.id).need;
ok('both plans share the time, each with what it has left', r.ps.length === 2 && nc > 0 && nd > 0, `${nc} + ${nd} min`);
ok('plenty of hours: both fit', of(r, c.id).state === 'fits' && of(r, d2.id).state === 'fits');
// enough for each alone before its exam, not for both: hours (in half hours) and days found to fit that
let setup = null;
for(let days = 3; days < 60 && !setup; days++) for(let h = .5; h <= 14 && !setup; h += .5){
  const m = h * 60; if(m * days >= Math.max(nc, nd) && m * (days + 1) < nc + nd) setup = { days, h };
}
if(setup){
  exam(c.id, setup.days); exam(d2.id, setup.days + 1);
  A.S().time = A.timeClean({ hours: setup.h, off: [], at: '2026-10-20T10:01:00Z' });
  r = run();
  ok('the earlier exam takes the time first and fits', of(r, c.id).state !== 'short', of(r, c.id).state);
  ok('…and the later one, alone it would fit, falls short sharing it', of(r, d2.id).state === 'short', `${of(r, d2.id).state}, ${setup.h} h over ${setup.days} days`);
  A.S().course = d2.id;
  ok('…and its card says the other plan has an exam first', /has an exam first/.test(A.goalDash()) && /doesn't fit/.test(A.goalDash()));
  ok('…and shows the other plan sharing your time', /Sharing your time/.test(A.goalDash()));
  A.S().course = c.id;
} else ok('the two-plan case could be set up', false, `needs ${nc} and ${nd}`);
ok('today\'s split comes out of the run, for the nearest exam first', (r.split[c.id] || 0) > 0);
// a plan left out takes none of the time
A.goalLeave(true);
r = run();
ok('a plan left out of the goal takes none of the time', !of(r, c.id) && of(r, d2.id).state !== 'short' && A.goalDash() === '');
A.goalLeave(false);
ok('…and counted in again, it does', !!of(run(), c.id));
// aiming just to pass: the key questions are enough
A.S().courses[c.id].goal = A.goalClean({ aim: 'pass', at: '2026-10-20T10:02:00Z' });
r = run();
ok('a plan aiming just to pass is still planned in full', of(r, c.id).need === nc);
ok('…and the run with only its key questions needs less', of(A.goalRun(true), c.id).need <= nc);
// exam tomorrow, half an hour: short, and how much more a day
exam(c.id, 1); exam(d2.id, 60);
A.S().time = A.timeClean({ hours: 0.5, off: [], at: '2026-10-20T10:03:00Z' });
A.S().courses[c.id].goal = A.goalClean({ aim: 'top', at: '2026-10-20T10:04:00Z' });
ok('half an hour and the exam tomorrow: it doesn\'t fit', of(run(), c.id).state === 'short' && /doesn't fit/.test(A.goalDash()));
ok('…it says how much more a day would do it', /more a day would make it fit/.test(A.goalDash()));
ok('…and for the top grade, never to leave things out', /leave nothing out/.test(A.goalDash()));
A.S().time = A.timeClean({ hours: 2, off: [0, 1, 2, 3, 4, 5], at: '2026-10-20T10:05:00Z' });
exam(c.id, 0);
ok('the exam today: the plan no longer takes your time', !of(run(), c.id));
delete A.S().courses[c.id].adj.exam;
if(!c.examDate) ok('no exam date: when it would be done instead', of(run(), c.id).state === 'nodate' && /finish the plan around/.test(A.goalDash()));

// ---- the ring, the week and the streak: all plans together ----
{
  [c, d2].forEach(x => { bucket(x.id).results = {}; });
  const at = (k, hr) => { const x = new Date(); x.setHours(12, 0, 0, 0); x.setDate(x.getDate() + k); x.setHours(hr || 10); return x; };
  const put = (pl, k, n, spent) => { const b = bucket(pl.id); let i = Object.keys(b.results).length;
    for(let j = 0; j < n; j++) b.results[pl.questions[i++].id] = { done: true, hits: [], hit: 1, tot: 2, at: at(k, 9 + j).toISOString(), spent }; };
  A.S().time = A.timeClean({ hours: 1, off: [], at: '2026-10-24T00:00:00Z' });
  put(c, -4, 2, 1800); put(c, -3, 1, 1800); put(d2, -3, 1, 1800); put(d2, -2, 2, 1800); put(c, -1, 1, 600); put(d2, 0, 1, 1800);
  let k = A.goalToday();
  ok('today\'s minutes, from the time each question was timed plus marking, across plans', k.done === 40 && k.goal === 60, `${k.done} of ${k.goal}`);
  ok('two plans on one day make one day at your hours', k.week.length === 7);
  ok('the streak is the one streak: every day studied, the hours hit or not', k.streak === 5, String(k.streak));
  const hitsBefore = k.hits;
  put(d2, -1, 2, 1800); put(c, 0, 1, 1800); k = A.goalToday();
  ok('your hours hit this week are counted, today once it\'s hit', k.done >= 60 && k.hits >= hitsBefore + 1 && k.hits === k.week.filter(x => x.st === 'on').length, `${hitsBefore} → ${k.hits}`);
  ok('the ring has a part for each plan studied today', k.parts.length === 2 && /goalParts/.test(A.goalVisual()));
  A.S().time = A.timeClean({ hours: 1, off: [at(0).getDay()], at: '2026-10-26T00:00:00Z' });
  ok('on a day off the ring says so', A.goalToday().goal === 0 && /Day off/.test(A.goalVisual()));
  A.S().time = A.timeClean({ hours: 1, off: [], at: '2026-10-27T00:00:00Z' });
  put(c, 0, 1, 0);
  ok('an untimed question counts its time at your pace, and says it\'s estimated', /estimated at your pace/.test(A.goalVisual()) && A.goalToday().done > 60);
  ok('Today\'s card has the ring, the week and the streak', /goalRing/.test(A.goalDash()) && /goalWeek/.test(A.goalDash()) && /Your hours hit on/.test(A.goalDash()));

  // ---- the home screen ----
  const s = A.todaySummary(true);
  ok('the summary carries today against your time, and each plan\'s part', s.goal && s.goal.goal === 60 && s.goal.streak === 5 && s.goal.plans.length === 2);
  ok('the ring is shown or hidden under Your hours', /ringFlip/.test(A.timeCard()));
  ok('…and it draws as a ring round your picture', /gAvaRing/.test(A.youRing(s.goal)) && /gAvaRing/.test(A.homeHello()));
  ok('…each part in its plan\'s colour, which the ring\'s own style can\'t cover', /class="on"[^>]*style="stroke:#/.test(A.youRing({goal: 60, done: 30, parts: [{id: 'a', colour: '#123456', m: 30}]})));
  ok('…with no ring on a day off', A.youRing({goal: 0, done: 0, parts: []}) === '');
  A.ringFlip();
  ok('hidden, it\'s off the home screen', !(A.todaySummary().layout || []).includes('goal') && !/gAvaRing/.test(A.homeHello()));
  ok('…kept as it always was, so a ring hidden before stays hidden', A.homeOf().hide.includes('goal') && /Show/.test(A.timeCard()));
  A.ringFlip();
  ok('…and shown again', (A.todaySummary().layout || []).includes('goal'));
}

// ---- junk, older saves, and the phone ----
ok('nonsense isn\'t your time', A.timeClean({ hours: 'lots' }) === null && A.timeClean(null) === null && A.timeClean({ hours: 99 }) === null);
ok('…and every day off isn\'t either', A.timeClean({ hours: 2, off: [0, 1, 2, 3, 4, 5, 6] }).off.length === 0);
ok('an unknown aim becomes a good grade, long words are cut', (x => x.aim === 'good' && x.say.length === 300)(A.goalClean({ aim: 'x', say: 'a'.repeat(999) })));
{
  const keep = A.S().time; delete A.S().time;
  A.S().courses[c.id].goal = { aim: 'pass', hours: 2.5, weekend: 1, off: [6], at: '2026-10-20T09:00:00Z' };
  ok('a goal saved with its own hours gives them to your time once', A.timeOf().hours === 2.5 && A.timeOf().off.join() === '6' && A.aimOf(c) === 'pass');
  A.S().time = keep;
}
const out = JSON.parse(JSON.stringify(A.progressOut()));
ok('your time travels with the marks', out.time && out.time.hours === 1);
out.time = { hours: 4, off: [], at: '2026-10-19T00:00:00Z' };
A.progressMerge(out);
ok('an older time from another device doesn\'t replace it', A.timeOf().hours === 1);
out.time = { hours: 4, off: [], at: '2026-10-28T00:00:00Z' };
A.progressMerge(out);
ok('a newer one does', A.timeOf().hours === 4);
out.courses[c.id].goal = { aim: 'good', at: '2026-10-28T00:00:00Z' };
A.progressMerge(out);
ok('a plan\'s aim travels too', A.aimOf(c) === 'good');
out.time = { none: true, at: '2026-10-29T00:00:00Z' };
A.progressMerge(out);
ok('…and a time removed on another device goes back to the assumed one', A.timeOf().assumed);

// ---- for the apps' builds and updates: your time, each plan's aim and share of it, and the aim a build chose ----
A.S().time = A.timeClean({ hours: 2, off: [], at: '2026-10-29T12:00:00Z' });
exam(c.id, 10); exam(d2.id, 20);
A.S().courses[c.id].goal = { aim: 'top', say: 'I want a 9', at: '2026-10-29T12:00:00Z' };
delete A.S().courses[d2.id].goal;
{
  const b = A.goalBudgetOut(), pc = b.plans.find(p => p.id === c.id), pd = b.plans.find(p => p.id === d2.id);
  ok('the apps are sent your time and every plan', b.time && b.time.hours === 2 && pc && pd);
  ok('…each plan\'s aim, their words, and whether the student set it', pc.aim === 'top' && pc.say === 'I want a 9' && pc.set && pd.aim === 'good' && !pd.set);
  ok('the nearer exam has all your time before it', pc.total === 10 * 120 && pc.days === 10, `${pc.total}, ${pc.days}`);
  ok('…and the later one what the nearer leaves it', pd.total === 20 * 120 - Math.min(pc.need, 10 * 120) && pd.days === 20, `${pd.total}, need ${pc.need}`);
  A.S().season = { exams: [{ id: 'xheld', name: 'Qqzz held', date: iso(5) }], done: {}, at: 'z' };
  const b2 = A.goalBudgetOut(), held = b2.held.find(h => h.exam === iso(5));
  ok('an exam with no plan yet holds time from the exams after it', held && held.need > 0 && b2.plans.find(p => p.id === c.id).total === 10 * 120 - Math.min(held.need, 5 * 120), `${JSON.stringify(b2.held)}`);
  delete A.S().season;
  ok('it goes with the summary each backup sends', JSON.stringify(A.todaySummary().budget) === JSON.stringify(b) && JSON.stringify(A.todaySummary(true).budget) === JSON.stringify(b));
}
A.S().time = { none: true, at: '2026-10-29T13:00:00Z' };
ok('with no time set, the aims go but no shares', (b => b.time === null && b.plans.every(p => !('total' in p)) && b.plans.find(p => p.id === c.id).aim === 'top')(A.goalBudgetOut()));
delete c.buildGoal; delete d2.buildGoal;   // the subjects' own goal.json (a real build's aim) mustn't decide these checks
c.buildGoal = { aim: 'pass', say: 'just get through', at: '2026-10-29T14:00:00Z' };
ok('a build\'s aim is saved into the plan\'s progress', A.goalFromBuild() && A.aimOf(c) === 'pass' && A.S().courses[c.id].goal.say === 'just get through');
ok('…once', !A.goalFromBuild());
A.S().courses[c.id].goal = { aim: 'good', say: '', at: '2026-10-29T15:00:00Z' };
ok('…and never over an aim the student set since', !A.goalFromBuild() && A.aimOf(c) === 'good');
d2.buildGoal = { aim: 'top', say: '', at: '2026-10-29T14:00:00Z' };
ok('a plan with no aim yet takes the build\'s', A.goalFromBuild() && A.aimOf(d2) === 'top');
delete c.buildGoal; delete d2.buildGoal;

// ---- Make it fit ----
{
  A.S().course = c.id;
  A.S().courses[d2.id].goal = A.goalClean({ none: true, at: '2026-10-31T00:00:00Z' });   // only this plan takes the time
  const b = bucket(c.id); b.results = {}; delete b.today; delete b.fitUndo; b.adj = { exam: iso(10), skip: [] }; b.adjLog = [];
  const mock = (c.mock || {}).day;
  // one day started (a question marked on it), not the first, not the mock
  const started = c.plan.map(p => p.day).find(d => d !== c.plan[0].day && d !== mock && c.questions.some(q => q.day === d));
  const sq = c.questions.find(q => q.day === started);
  b.results[sq.id] = { done: true, hits: [], hit: 1, tot: 2, at: new Date(Date.now() - 86400000 * 3).toISOString(), spent: 600 };
  const today = A.todayDay(), saved = JSON.stringify(b.results);
  const setAim = aim => { b.goal = A.goalClean({ aim, at: '2026-10-31T00:00:00Z' }); };
  const st = () => of(run(), c.id);
  setAim('pass');
  A.S().time = A.timeClean({ hours: 14, off: [], at: '2026-10-31T00:00:00Z' });
  const need = st().need;
  // hardly any time: everything that may go is proposed, and still it doesn't fit
  A.S().time = A.timeClean({ hours: 0.5, off: [], at: '2026-10-31T00:01:00Z' });
  let pr = A.fitPropose();
  ok('short: Make it fit is on the card', st().state === 'short' && /Make it fit/.test(A.goalDash()));
  ok('the mock day is never left out', !pr.skip.includes(mock));
  ok('…nor today\'s day', !pr.skip.includes(today), `today is ${today}`);
  ok('…nor a day with progress on it', !pr.skip.includes(started), `day ${started}`);
  ok('…nor a day already left out, and each only once', new Set(pr.skip).size === pr.skip.length);
  const dm = A.fitDays(c), mOf = d => dm.find(x => x.day === d);
  const heavy = x => x.key && !x.reading, seq = pr.skip.map(mOf);
  ok('just pass: reading-only days and days without key questions first, lightest first',
    seq.every((x, i) => !i || heavy(seq[i - 1]) < heavy(x) || (heavy(seq[i - 1]) === heavy(x) && seq[i - 1].m <= x.m)));
  b.adj.exam = iso(2); pr = A.fitPropose();
  if(pr.run && of(pr.run, c.id).state === 'short'){
    A.fitOpen();
    ok('when even that isn\'t enough, it says so honestly', /Even leaving out all/.test(A.goalDash()) && /still about/.test(A.goalDash()));
    ok('…and offers the time instead, or says not even 14 hours would do', pr.times.length ? /Or find the time instead/.test(A.goalDash()) : /Even 14 hours a day/.test(A.goalDash()));
    A.fitCancel();
  } else ok('a plan that can\'t fit by leaving out could be set up', false);
  b.adj.exam = iso(10);
  // a little short: leaving out a day or two makes it fit
  let setupF = null;
  for(let h = 0.5; h <= 14 && !setupF; h += 0.5){ A.S().time = A.timeClean({ hours: h, off: [], at: '2026-10-31T00:02:00Z' });
    if(st().state !== 'short') break;
    const q = A.fitPropose(); if(q.run && of(q.run, c.id).state !== 'short') setupF = { h, q }; }
  if(setupF){
    pr = setupF.q;
    ok('just pass: the proposal makes it fit, and says how', of(pr.run, c.id).state !== 'short');
    A.fitOpen();
    ok('…shown as Leave out … → fits', /Leave out .*→ fits/.test(A.goalDash()) && /Apply/.test(A.goalDash()), A.goalDash().match(/Leave out[^<]*/) + '');
    ok('nothing changes until Apply', A.adjOf(c).skip.length === 0 && st().state === 'short');
    const logN = b.adjLog.length;
    A.fitApply('skip');
    ok('Apply leaves the days out through the plan\'s own skips', JSON.stringify(A.adjOf(c).skip) === JSON.stringify(pr.skip) && b.adjLog.length === logN + pr.skip.length);
    ok('…and goalRun then says it fits', st().state !== 'short', st().state);
    ok('…with progress and ids untouched', JSON.stringify(b.results) === saved);
    ok('the Undo is kept with the plan, so it survives a reload', !!JSON.parse(store.simeon_v1).courses[c.id].fitUndo && /Undo/.test(A.goalDash()));
    A.fitUndo();
    ok('Undo restores the skip list exactly, and the log', JSON.stringify(A.adjOf(c).skip) === '[]' && b.adjLog.length === logN && !b.fitUndo && st().state === 'short');
    // a skip list from before stays exactly as it was
    const other = A.fitDays(c).map(x => x.day).filter(d => !pr.skip.includes(d)).slice(-1);
    b.adj.skip = other.slice(); A.fitOpen();
    if(A.FIT()){ A.fitApply('skip'); A.fitUndo(); }
    ok('…including days left out before', JSON.stringify(A.adjOf(c).skip) === JSON.stringify(other));
    b.adj.skip = [];
  } else ok('a plan a little short could be set up', false, `needs ${need}`);
  // a good grade: only days without key questions
  setAim('good'); A.S().time = A.timeClean({ hours: 0.5, off: [], at: '2026-10-31T00:03:00Z' });
  pr = A.fitPropose();
  ok('a good grade: never a day with key questions', pr.skip.every(d => !mOf(d) || !mOf(d).key) && pr.skip.length === pr.could);
  // the top grade: nothing left out, the time instead
  setAim('top');
  const t0 = JSON.stringify(A.timeOf());
  A.S().time = A.timeClean({ hours: Math.max(0.5, (setupF ? setupF.h : 1)), off: [], at: '2026-10-31T00:04:00Z' });
  const tBefore = JSON.parse(JSON.stringify(A.S().time));
  if(st().state === 'short'){
    pr = A.fitPropose();
    ok('the top grade: nothing is left out', pr.skip.length === 0);
    ok('…it offers the time that makes every plan fit', pr.times.length > 0 && pr.times[0].hours > tBefore.hours, JSON.stringify(pr.times));
    A.fitOpen();
    ok('…as Use this time', /Use this time/.test(A.goalDash()) && /more a day/.test(A.goalDash()));
    const skip0 = JSON.stringify(A.adjOf(c).skip), log0 = b.adjLog.length;
    A.fitApply(0);
    ok('…which changes only your time', A.timeOf().hours === pr.times[0].hours && JSON.stringify(A.adjOf(c).skip) === skip0 && b.adjLog.length === log0 && JSON.stringify(b.results) === saved);
    ok('…and then every plan fits', !run().ps.some(p => p.state === 'short'));
    A.fitUndo();
    const t1 = A.S().time;
    ok('Undo puts your time back exactly', t1.hours === tBefore.hours && t1.weekend === tBefore.weekend && JSON.stringify(t1.off) === JSON.stringify(tBefore.off) && st().state === 'short');
    A.setLang('sv'); A.fitOpen();
    ok('Make it fit in Swedish', /Få det att gå ihop/.test(A.goalDash()) && /Använd den tiden/.test(A.goalDash()) && !/Use this time|every plan/.test(A.goalDash()));
    A.setLang('nl'); A.fitOpen();
    ok('…and in Dutch', /Laat het passen/.test(A.goalDash()) && /Gebruik deze tijd/.test(A.goalDash()) && !/Use this time|every plan/.test(A.goalDash()));
    A.setLang('en'); A.fitCancel();
  } else ok('a top-grade plan short of time could be set up', false);
  A.S().courses[d2.id].goal = A.goalClean({ aim: 'good', at: '2026-10-31T00:05:00Z' });
  b.goal = A.goalClean({ aim: 'top', at: '2026-10-31T00:05:00Z' }); delete b.fitUndo;
}

// ---- in Swedish and Dutch ----
// a day off that is neither today nor tomorrow (the exam): on a Saturday, a Saturday off left no study day before it,
// and the page rightly said so instead (review M-4)
A.S().time = A.timeClean({ hours: 0.5, off: [(new Date().getDay() + 3) % 7], at: '2026-10-30T00:00:00Z' });
exam(c.id, 1);
A.setLang('sv');
ok('in Swedish', /Din tid/.test(A.goalDash()) && /Det går inte ihop/.test(A.goalDash()) && !/doesn't fit| a day/.test(A.goalDash()));
A.setLang('nl');
ok('…and in Dutch', /Je tijd/.test(A.goalDash()) && /Het past niet/.test(A.goalDash()));
A.setLang('en');
ok('the dashboard draws with your time', /Your time/.test(A.vDash()));

// You is short on words: the rule behind a press, the key behind a hover, and a tile or bar where a sentence was
(y => {
  ok('You shows how freezes work only when asked', /id="ysWhy" hidden/.test(y) && /onclick="ysWhy\(this\)"/.test(y));
  ok('You has a snowflake for each freeze you can hold', (y.match(/class="ysPips"[\s\S]*?<\/span><\/span>/) || [''])[0].split('<svg').length - 1 === 2);
  ok('You draws no hint under the heatmap until a day is pressed', /id="hmSay"[^>]*><\/p>/.test(y));
  ok('You says This week once', (y.match(/This week/g) || []).length === 1);
})(A.vYou());
ok('…while a plan\'s own goal card keeps the week\'s label and key', /goalVisL/.test(A.goalVisual()) && /goalKey/.test(A.goalVisual()));

// One estimate of a day's time, marking and readings included: Today, your goal and the calendar all read it
{
  const was = A.S().course, keep = {readings: c.readings, plan: c.plan.map(p => p.hours)}, b = bucket(c.id), rd = b.rd;
  A.S().course = c.id;
  const p = c.plan.find(x => c.questions.some(q => q.day === x.day && !(b.results[q.id] || {}).done));
  const open = c.questions.filter(q => q.day === p.day && !(b.results[q.id] || {}).done);
  p.hours = 0; c.readings = (c.readings || []).filter(r => r.day !== p.day);
  const bare = A.dayLeftMins(p), per = c.minsPerMark || 3.2, written = open.reduce((t, q) => t + Math.max(3, Math.round(q.marks * per)), 0);
  ok('a day\'s time includes marking it', bare >= written * 1.25 && A.setMins(open).t === bare, `${bare} for ${written} written`);
  c.readings = c.readings.concat([{id: 'zzr', day: p.day, title: 'r', minutes: 30}, {id: 'zzx', day: p.day, title: 'x', minutes: 45, core: false}]);
  ok('…and a core reading not read yet, not an extra one', A.dayLeftMins(p) === bare + 30);
  b.rd = {zzr: {s: 1}};
  ok('…and not once it\'s read', A.dayLeftMins(p) === bare);
  c.readings = c.readings.filter(r => r.day !== p.day);
  p.hours = 100;
  ok('…and what else the day\'s hours allow for', A.dayLeftMins(p) > bare + 60);
  p.hours = 0;
  const need = c.plan.filter(x => !A.skipped(x.day, c)).reduce((t, x) => t + A.dayLeftMins(x), 0);
  ok('your goal counts the same minutes', A.goalNeed(c).need === need, `${A.goalNeed(c).need}, ${need}`);
  c.readings = keep.readings; c.plan.forEach((x, i) => { x.hours = keep.plan[i]; }); b.rd = rd; A.S().course = was;
}

// This exam season: every plan to come and the exams written down, the nearest first, with Build, Update and the date to change
{
  const b = bucket(c.id), keepAdj = JSON.stringify(b.adj || {}), keepLog = JSON.stringify(b.adjLog || []), keepS = A.S().season, keepHid = A.S().hidden;
  const keepGoals = [bucket(c.id).goal, bucket(d2.id).goal]; bucket(c.id).goal = null; bucket(d2.id).goal = null;
  delete A.S().season;
  exam(c.id, 30); exam(d2.id, 20);
  let h = A.seasonHTML();
  ok('at first it\'s the essentials: the plans, their dates, how they stand, and Add an exam', /This exam season/.test(h) && !/type="date"/.test(h) && !/seasonUpdate\(|seasonLeave\(|seasonCalToggle\(|Past exams/.test(h) && /seasonEdit\(/.test(h) && /seasonOpen\(/.test(h));
  ok('…and a row opens its plan', h.includes(`openCourse(`));
  { const was = JSON.stringify(bucket(c.id).goal), wasB = c.buildGoal;
    delete c.buildGoal;
    bucket(c.id).goal = { aim: 'good', say: '', at: '2026-01-01T00:00:00Z' };
    ok('an aim saved before and never changed doesn\'t say it waits', !/takes effect when you update/.test(A.seasonHTML()));
    A.youAim(c.id, 'top');
    let w = A.seasonHTML();
    ok('a new aim says it waits for an update, with Update there', /takes effect when you update/.test(w) && /seasonUpdate\(/.test(w));
    A.youAim(c.id, 'good');
    ok('…and changing it back, it doesn\'t', !/takes effect when you update/.test(A.seasonHTML()));
    A.youAim(c.id, 'top');
    c.buildGoal = { aim: 'top', say: '', at: '2026-01-01T00:00:00Z' };
    ok('…and once the plan is built for it, it doesn\'t', !/takes effect when you update/.test(A.seasonHTML()));
    A.seasonEdit();
    ok('the aim is in Settings, not the season: Edit goes there', !/youAim\(/.test(A.seasonHTML()) && /openTime\(\)/.test(A.seasonHTML()));
    A.seasonEdit();
    if(wasB === undefined) delete c.buildGoal; else c.buildGoal = wasB; bucket(c.id).goal = JSON.parse(was); }
  A.seasonEdit();
  h = A.seasonHTML();
  ok('Edit shows the options', /type="date"/.test(h) && /seasonUpdate\(/.test(h) && !/seasonLeave\(/.test(h) && /seasonOpen\(/.test(h) && /Done/.test(h));   // no ×: 0 on a course's slider pauses it
  ok('with both plans and their dates to change', /This exam season/.test(h) && h.includes(`value="${iso(30)}"`) && h.includes(`value="${iso(20)}"`));
  ok('the nearest exam comes first', A.seasonRows()[0].id === d2.id);
  ok('a plan has Open and Update', /seasonUpdate\(/.test(h) && /openCourse\(/.test(h));
  A.SD({name: '  Qqzz Quantum  ', date: iso(10)}); A.seasonAdd();
  const e = A.seasonOf().exams[0];
  ok('an exam can be written down before it has a plan', e && e.name === 'Qqzz Quantum' && e.date === iso(10));
  h = A.seasonHTML();
  ok('…first, with Build and no plan yet', A.seasonRows()[0].id === e.id && /seasonBuild\(/.test(h) && /No plan yet/.test(h));
  A.SD({name: '<b>Odd</b>', date: ''}); A.seasonAdd();
  ok('its name is escaped', A.seasonHTML().includes('&lt;b&gt;Odd') && !A.seasonHTML().includes('<b><b>Odd'));
  A.seasonRemove(A.seasonOf().exams[1].id);
  ok('…and it can be removed', A.seasonOf().exams.length === 1);
  A.seasonDate(e.id, iso(12));
  ok('its date can change', A.seasonOf().exams[0].date === iso(12));
  A.seasonDate(e.id, iso(-3));
  ok('…but not to one that\'s passed', A.seasonOf().exams[0].date === iso(12));
  A.seasonDate(c.id, iso(35));
  ok('a plan\'s date moves the exam the plan reads, and can be undone', A.examDateOf(c) === iso(35) && A.adjLog(c).slice(-1)[0].k === 'exam' && !!A.adjLog(c).slice(-1)[0].id);
  A.seasonDate(c.id, '');
  ok('…and clearing the box leaves it', A.examDateOf(c) === iso(35));
  const before = A.seasonOf().exams.length;
  A.SD({name: c.subject || c.code, date: iso(36)}); A.seasonAdd();
  ok('writing down a plan you have moves its date, not a second row', A.seasonOf().exams.length === before && A.examDateOf(c) === iso(36));
  // the plan arrives: it takes over from what was written down
  const saved = A.seasonOf(), today = (n => new Date(n - new Date(n).getTimezoneOffset() * 60000).toISOString().slice(0, 10))(Date.now()), d2h = d2.history;   // the page's day: local, not UTC
  A.S().season = { exams: saved.exams.concat([{ id: 'xold', name: d2.subject || d2.code, date: iso(21), at: today }]), at: 'z' };
  d2.history = [{ kind: 'build', date: '2026-01-02' }];
  ok('a plan built before the exam was written down doesn\'t take it over by name', A.seasonLink() === false && A.seasonOf().exams.some(x => x.id === 'xold'));
  d2.history = [{ kind: 'build', date: today }];
  A.S().season = { exams: saved.exams.concat([{ id: 'xlink', name: d2.subject || d2.code, date: iso(21) }]), at: 'z' };
  ok('a plan built for an exam written down takes over from it', A.seasonLink() === true && !A.seasonOf().exams.some(x => x.id === 'xlink'));
  // Build pressed for an exam whose name the plan won't have: the next new plan takes its place, and its name
  { const keepLook = JSON.stringify(A.S().look || {});
    A.S().season = { exams: A.seasonOf().exams.concat([{ id: 'xb', name: 'Zzqx Two Week Blast', date: '' }]), done: {}, at: 'z' };
    A.seasonBuild('xb');
    ok('Build remembers which exam it was for, and the plans there were', A.seasonOf().wait.id === 'xb' && A.seasonOf().wait.had.includes(d2.id));
    ok('…kept while no new plan has come', A.seasonLink() === false && A.seasonOf().exams.some(x => x.id === 'xb'));
    A.S().season.wait.had = A.S().season.wait.had.filter(x => x !== d2.id);   // d2: a plan this page didn't know of
    d2.history = [{ kind: 'build', date: '2026-01-02' }];
    ok('…but an old plan this page didn\'t know of doesn\'t take it, or its name', A.seasonLink() === false && A.seasonOf().exams.some(x => x.id === 'xb') && d2.subject !== 'Zzqx Two Week Blast');
    d2.history = undefined;
    ok('…nor a plan with no history', A.seasonLink() === false && A.seasonOf().exams.some(x => x.id === 'xb'));
    d2.history = [{ kind: 'build', date: today }];   // d2 is the plan that arrived, built today
    ok('the new plan takes the exam\'s place', A.seasonLink() === true && !A.seasonOf().exams.some(x => x.id === 'xb') && !A.seasonOf().wait);
    ok('…under the name it was written down as', d2.subject === 'Zzqx Two Week Blast');
    A.S().look = JSON.parse(keepLook); A.planNames();
    const older = c.subject;
    A.S().season = { exams: [{ id: 'xd', name: older + ' Blast', date: '' }], done: {}, at: 'z', wait: { id: 'xd', at: new Date().toISOString(), had: A.DATA().courses.map(x => x.id).filter(x => x !== d2.id) } };
    ok('named like an older plan of the course, it still goes to the new one', A.seasonLink() === true && d2.subject === older + ' Blast' && c.subject === older);
    A.S().look = JSON.parse(keepLook); A.planNames();
    A.S().season = { exams: [{ id: 'xc', name: 'Qqq', date: '' }], done: {}, at: 'z', wait: { id: 'xc', at: new Date(Date.now() - 3 * 864e5).toISOString(), had: A.DATA().courses.map(x => x.id) } };
    ok('a build that never came isn\'t waited for after two days', A.seasonLink() === true && !A.seasonOf().wait && A.seasonOf().exams.length === 1);
    A.S().season = saved; d2.history = d2h; }
  // ---- the season set up in the apps (GET/POST /season): the newer list wins, with a plan's date and Build pressed there ----
  { const keep = JSON.stringify(A.S().season || null), keepAdj = JSON.stringify(A.S().courses[c.id].adj || {}), d2h = d2.history;
    A.S().season = { exams: [{ id: 'xs1', name: 'Shared Law', date: iso(20) }], done: {}, at: new Date(Date.now() - 60e3).toISOString() };
    const mine = A.seasonShareOut();
    ok('the page tells the apps its season, when it last changed', mine.at === A.seasonShareAt() && mine.at > 0 && mine.exams.length === 1 && mine.exams[0].id === 'xs1');
    ok('…an older one from the app is turned down', !A.seasonShareTake({ at: mine.at - 1, exams: [] }) && A.seasonOf().exams.length === 1);
    ok('…and nonsense is', !A.seasonShareTake(null) && !A.seasonShareTake({ exams: [] }));
    const later = mine.at + 1000;
    ok('a newer one is taken: an exam written down in the app, one taken off', A.seasonShareTake({ at: later, exams: [{ id: 'xs2', name: 'Tax', date: iso(25), at: today }, { id: '', name: 'no id' }], done: {} })
       && A.seasonOf().exams.length === 1 && A.seasonOf().exams[0].id === 'xs2' && A.seasonShareAt() === later);
    ok('…shown on the home screen\'s season', A.seasonRows().some(r => r.id === 'xs2'));
    A.seasonShareTake({ at: later + 1000, exams: A.seasonOf().exams, dates: { [c.id]: iso(41), nope: iso(41), [d2.id]: iso(-2) } });
    ok('a plan\'s date moved in the app moves it here, and can be undone', A.examDateOf(c) === iso(41) && A.adjLog(c).slice(-1)[0].k === 'exam');
    ok('…but never to a date that\'s passed', A.examDateOf(d2) !== iso(-2));
    ok('…and the same again changes nothing', (n => { A.seasonShareTake({ at: later + 1500, exams: A.seasonOf().exams, dates: { [c.id]: iso(41) } }); return A.adjLog(c).length === n; })(A.adjLog(c).length));
    const had = A.DATA().courses.map(x => x.id).filter(x => x !== d2.id);
    { const look = JSON.stringify(A.S().look || {}), name = c.subject, n0 = A.seasonOf().exams;
      const send = o => A.seasonShareTake(Object.assign({ at: A.seasonShareAt() + 1, exams: n0, done: {} }, o));
      send({ names: { [c.id]: '  Renamed In The App ', nope: 'x', [d2.id]: '' } });
      ok('a plan renamed in the app has that name here', c.subject === 'Renamed In The App' && A.S().look[c.id].n === 'Renamed In The App' && A.seasonRows().some(x => x.name === 'Renamed In The App'));
      send({ names: { [c.id]: name } });
      ok('…and back to what it was', c.subject === name);
      A.S().look = JSON.parse(look);
      send({ hide: { [c.id]: true, nope: true } });
      ok('one hidden in the app is hidden, its marks kept', A.isHidden(c.id) && !A.seasonRows().some(x => x.id === c.id) && !!A.S().courses[c.id]);
      send({ hide: { [c.id]: false } });
      ok('…and shown again by Undo', !A.isHidden(c.id) && A.seasonRows().some(x => x.id === c.id));
      const fake = Object.assign({}, c, { id: 'zzgone' }), had = A.S().course;
      A.DATA().courses.push(fake); A.S().courses.zzgone = JSON.parse(JSON.stringify(A.S().courses[c.id]));
      send({ gone: ['zzgone', 'nope'] });
      ok('one deleted in the app goes, with its progress, and nothing else does', !A.DATA().courses.some(x => x.id === 'zzgone') && !A.S().courses.zzgone && A.S().gone.includes('zzgone')
         && !A.S().gone.includes('nope') && !!A.S().courses[c.id] && A.S().course === had);
    }
    A.seasonShareTake({ at: later + 2000, exams: A.seasonOf().exams.concat([{ id: 'xs3', name: 'Zzqy Built In The App', date: '' }]), build: { id: 'xs3', at: new Date().toISOString(), had } });
    ok('Build pressed in the app says which exam it was for', A.seasonOf().wait && A.seasonOf().wait.id === 'xs3' && !A.seasonOf().wait.had.includes(d2.id));
    d2.history = [{ kind: 'build', date: today }];
    ok('…so the plan that comes back takes its place, under its name', A.seasonLink() === true && !A.seasonOf().exams.some(x => x.id === 'xs3') && d2.subject === 'Zzqy Built In The App');
    A.seasonShareTake({ at: later + 3000, exams: A.seasonOf().exams, build: { id: 'gone', at: new Date().toISOString(), had: [] } });
    ok('…and a Build for an exam not on the list waits for nothing', !A.seasonOf().wait);
    ok('the summary says when the season last changed, for the apps', A.todaySummary().seasonAt === A.seasonShareAt());
    { let sent = null; globalThis.__fetch = async (u, o) => { if(/\/season$/.test(u) && o && o.method === 'POST') sent = JSON.parse(o.body); return { ok: true, json: async () => ({}) }; };
      A.S().season = Object.assign({}, A.seasonOf(), { at: new Date(later + 5000).toISOString() });
      A.SEASON_SYNC().app = true; A.save();
      ok('a change here goes to the app after the save', sent && sent.at === later + 5000);
      sent = null; A.save();
      ok('…once', sent === null);
      A.SEASON_SYNC().app = false; delete globalThis.__fetch; }
    A.S().look = {}; A.planNames(); d2.history = d2h;
    // the past exams, for the apps: Finish and Bring back done there
    A.S().season = { exams: [], done: {}, at: new Date(later + 6000).toISOString() };
    const keepD2 = JSON.stringify(A.S().courses[d2.id] || {}), d2ex = A.examDateOf(d2);
    A.seasonFinish(d2.id);
    ok('the apps are told the exams behind you, one finished by hand among them', A.seasonPastOut().some(p => p.id === d2.id && p.finished && typeof p.total === 'number'));
    A.seasonShareTake({ at: A.seasonShareAt() + 1000, exams: [], done: A.seasonOf().done, bring: { id: d2.id, date: iso(30), clean: false } });
    ok('Bring back pressed in the app brings it back, with its new date', !A.seasonDone(d2.id) && A.examDateOf(d2) === iso(30) && !A.seasonPastOut().some(p => p.id === d2.id));
    A.seasonShareTake({ at: A.seasonShareAt() + 1000, exams: [], done: {}, bring: { id: 'nope', date: iso(30) } });
    ok('…and one for a plan that isn\'t behind you changes nothing', A.examDateOf(d2) === iso(30));
    A.S().courses[d2.id] = JSON.parse(keepD2);
    { const own = A.seasonShareAt() - 5000; A.SEASON_SYNC().own = own;
      ok('out of sight, the summary gives the page\'s own season time, so the app keeps what the page hasn\'t taken', A.todaySummary().seasonAt === own);
      A.SEASON_SYNC().own = null; }
    A.S().season = JSON.parse(keep) || undefined; A.S().courses[c.id].adj = JSON.parse(keepAdj); }
  // ---- the rest of Your time from the apps' Settings: weekends, days off, days away, each plan's start and aim ----
  { const keepT = JSON.stringify(A.S().time || null), keepA = JSON.stringify(A.S().away || null), keepAdj = JSON.stringify(A.S().courses[c.id].adj || {}), keepG = JSON.stringify(A.S().courses[c.id].goal || null);
    A.S().time = A.timeClean({ hours: 3, weekend: null, off: [], at: 'z' }); A.S().timeShareAt = 1000;
    const out = A.timeShareOut();
    ok('the page tells the apps the rest of your time', out.weekend === null && Array.isArray(out.off) && Array.isArray(out.away) && typeof out.starts === 'object' && out.aims[c.id] !== undefined);
    A.timeShareTake({ at: 2000, hours: 3, own: {}, weekend: 1.5, off: [3] });
    ok('the weekend\'s hours and a weekday off, set in the app, are taken', A.timeOf().weekend === 1.5 && A.timeOf().off.includes(3));
    A.timeShareTake({ at: 3000, hours: 3, own: {}, off: [0, 3, 6] });
    ok('…and both weekend days off leave no weekend hours', A.timeOf().weekend === null);
    A.S().away = { dates: [iso(-3)], at: 'z' };
    A.timeShareTake({ at: 4000, hours: 3, own: {}, away: [iso(5), iso(6), 'nope', iso(-1)] });
    ok('days away from the app are taken from today on, the ones behind you kept', A.awayOf().includes(iso(5)) && A.awayOf().includes(iso(6)) && A.awayOf().includes(iso(-3)) && !A.awayOf().includes(iso(-1)));
    A.timeShareTake({ at: 5000, hours: 3, own: {}, starts: { [c.id]: iso(4), nope: iso(4) } });
    ok('a plan\'s start set in the app goes in, and can be undone', A.adjOf(c).start === iso(4) && A.adjLog(c).slice(-1)[0].k === 'start');
    A.timeShareTake({ at: 6000, hours: 3, own: {}, starts: { [c.id]: '' } });
    ok('…and taking it off starts it now', !A.adjOf(c).start);
    A.timeShareTake({ at: 7000, hours: 3, own: {}, aims: { [c.id]: 'top', [d2.id]: 'bogus' } });
    ok('what a plan covers, chosen in the app, is taken', A.aimOf(c) === 'top');
    ok('…and an older one isn\'t', !A.timeShareTake({ at: 6500, aims: { [c.id]: 'pass' } }) && A.aimOf(c) === 'top');
    ok('the summary carries the rest of your time for the apps', (t => t && t.weekend === null && Array.isArray(t.off) && t.aims && t.aims[c.id] === 'top')(A.todaySummary().time));
    A.S().time = JSON.parse(keepT) || undefined; A.S().away = JSON.parse(keepA) || undefined; A.S().courses[c.id].adj = JSON.parse(keepAdj); A.S().courses[c.id].goal = JSON.parse(keepG) || undefined; }
  ok('nonsense isn\'t a season', A.seasonClean({ exams: [{ id: 'a', name: '', date: 'x' }, 7] }).exams.length === 0 && A.seasonClean(null) === null);
  // left out of this season: still a plan, not hidden, and none of your time
  A.youAim(d2.id, 'top');
  A.seasonLeave(d2.id);
  ok('a plan can be left out of the season', !A.seasonRows().some(x => x.id === d2.id) && A.aimOf(d2) === null);
  ok('…not hidden, and at 0 under Per course, to bring back', !A.S().hidden.includes(d2.id) && A.timeSliderHTML(A.goalRun(), true).includes(`id="own-${d2.id}"`) && /Paused/.test(A.timeSliderHTML(A.goalRun(), true)));
  ok('…and taking none of your time', !A.goalRun().ps.some(p => p.id === d2.id));
  A.seasonBack(d2.id);
  ok('put back, it\'s aiming for what it was', A.seasonRows().some(x => x.id === d2.id) && A.aimOf(d2) === 'top');
  A.seasonLeave(d2.id);
  A.SD({name: d2.subject || d2.code, date: ''}); A.seasonAdd();
  ok('writing it down brings it back, not a second row', A.aimOf(d2) === 'top' && !A.seasonOf().exams.some(x => x.name === (d2.subject || d2.code)));
  // Finish, Past exams, and Bring back for a retake
  {
    const dq = c.questions.find(q => q.marks > 0), keepR = JSON.stringify(b.results), keepSit = b.sittings;
    b.adj = Object.assign(b.adj || {}); delete b.adj.exam; delete b.adj.examOf;
    const had = c.examDate; c.examDate = '';
    ok('a plan with no date offers Finish', /seasonFinish\(/.test(A.seasonHTML()));
    A.seasonFinish(c.id);
    ok('Finish moves it to Past exams', A.seasonDone(c.id) && A.seasonPast().some(x => x.id === c.id) && !A.seasonRows().some(x => x.id === c.id));
    ok('…where it takes none of your time', !A.goalIn(c));
    ok('…and it isn\'t hidden', !A.isHidden(c.id) && /Past exams/.test(A.seasonHTML()));
    A.SB({ id: c.id, date: '', clean: false }); A.seasonBring();
    ok('with no date to pass, it can come straight back, marks kept', !A.seasonDone(c.id) && A.seasonRows().some(x => x.id === c.id) && b.results && JSON.stringify(b.results) === keepR);
    c.examDate = had;
    exam(c.id, -5);
    ok('a date that has passed moves it there by itself', A.seasonPast().some(x => x.id === c.id) && !A.seasonRows().some(x => x.id === c.id));
    const wasE = A.SEASONE(); if(!wasE) A.seasonEdit();
    ok('Edit alone keeps past exams out of the way', !/Past exams/.test(A.seasonHTML()));
    A.SD({ name: '', date: '' });
    ok('Add an exam brings them up, with Bring back', /Past exams/.test(A.seasonHTML()) && /seasonBringOpen\(/.test(A.seasonHTML()));
    A.SD(null); if(!wasE) A.seasonEdit();
    A.SD({ name: c.subject || c.code, date: iso(60) }); A.seasonAdd();
    ok('writing down a past plan offers to bring it back, not build it', /seasonBringOpen\(/.test(A.seasonHTML()) && A.seasonOf().exams.length > 0);
    b.results[dq.id] = { done: true, hit: 2, tot: 3, at: new Date().toISOString() };
    A.SB({ id: c.id, date: '', clean: true }); A.seasonBring();
    ok('a passed exam needs its new date', A.seasonPast().some(x => x.id === c.id) && !!b.results[dq.id]);
    A.hidePlan(c.id);
    A.SB({ id: c.id, date: iso(60), clean: true }); A.seasonBring();
    ok('a retake has its new date', A.examDateOf(c) === iso(60) && A.seasonRows().some(x => x.id === c.id));
    ok('…and is shown again', !A.isHidden(c.id));
    ok('…and starts clean', !b.results[dq.id] && !!b.wiped);
    ok('…with the old marks kept', A.sittingsOf(c.id).length === 1 && A.sittingsOf(c.id)[0].marks[dq.id].join() === '2,3');
    ok('…and shown under the question', /2 of 3 marks/.test(A.qPast(dq)));
    ok('…and what was written down is gone', !A.seasonOf().exams.some(x => x.name === (c.subject || c.code)));
    const o = A.progressOut();
    ok('the sittings travel with the marks', o.courses[c.id].sittings.length === 1);
    b.results = JSON.parse(keepR); delete b.wiped; if(keepSit === undefined) delete b.sittings; else b.sittings = keepSit;
  }
  const out = A.progressOut();
  ok('the list travels with the marks', out.season && out.season.exams.length === A.seasonOf().exams.length);
  A.S().hidden = keepHid;
  A.seasonEdit();
  bucket(c.id).goal = keepGoals[0]; bucket(d2.id).goal = keepGoals[1];
  b.adj = JSON.parse(keepAdj); b.adjLog = JSON.parse(keepLog); if(keepS === undefined) delete A.S().season; else A.S().season = keepS;
}

// A timed mock is one sitting, on one date
{
  const P = d => ({ day: d, title: 'D' + d }), fake = { mock: { day: 3 }, plan: [{ day: 1 }, { day: 2 }, { day: 3, hours: 4 }, { day: 4 }] };
  const sh = (iso, m, ...ds) => ({ iso, m, p: P(ds[0]), ps: ds.map(P) });
  let o = A.calSittings(fake, [sh('a', 90, 1, 2), sh('b', 90, 2, 3), sh('c', 90, 3), sh('d', 90, 3), sh('e', 90, 3, 4), sh('f', 90, 4)]);
  ok('a mock starting partway through a date moves to the next one, whole', o.filter(x => x.ps.some(p => p.day === 3)).map(x => x.iso + x.m).join() === 'c240', JSON.stringify(o.map(x => [x.iso, x.m, x.ps.map(p => p.day)])));
  ok('…the dates after it keep only their other work', o.map(x => x.iso).join() === 'a,b,c,e,f' && o.find(x => x.iso === 'e').ps.map(p => p.day).join() === '4');
  o = A.calSittings(fake, [sh('a', 90, 2), sh('b', 90, 3), sh('c', 90, 3)]);
  ok('…and one starting a date sits there', o.map(x => x.iso + x.m).join() === 'a90,b240');
  o = A.calSittings(fake, [sh('a', 90, 2, 3)]);
  ok('…and with no date after it, it stays on the last', o[0].m === 330 && o[0].ps.some(p => p.day === 3));
}

// The schedule mixes the exams, and never at the cost of fitting
{
  const t = { hours: 4, weekend: null, off: [] }, today = iso(0), sumOf = (m, id) => m.days.reduce((a, d) => a + (d.mins[id] || 0), 0);
  let m = A.goalMix(t, [{ id: 'a', ex: iso(14), need: 960 }, { id: 'b', ex: iso(28), need: 960 }], 0, today);
  ok('two exams: both get time today, the nearer the most', m.split.a > m.split.b && m.split.b >= 20, JSON.stringify(m.split));
  ok('…each at the pace that ends it at its exam, inside your hours', Math.round(m.split.a) === Math.round(960 / 14) && Math.round(m.split.b) === Math.round(960 / 28), JSON.stringify(m.split));
  ok('…so each finishes on its last day, not weeks early', m.end.a && m.days.filter(d => d.mins.a).pop().iso === iso(13) && m.days.filter(d => d.mins.b).pop().iso === iso(27));
  ok('…and all the work is planned', Math.round(sumOf(m, 'a')) === 960 && Math.round(sumOf(m, 'b')) === 960);
  ok('…each before its own exam', m.days.every(d => (!d.mins.a || d.iso < iso(14)) && (!d.mins.b || d.iso < iso(28))));
  m = A.goalMix(t, [{ id: 'a', ex: iso(2), need: 480 }, { id: 'b', ex: iso(30), need: 200 }], 0, today);
  ok('an exam that needs every minute gets every minute', Math.round(m.split.a) === 240 && !m.split.b, JSON.stringify(m.split));
  m = A.goalMix(t, ['a', 'b', 'c', 'd', 'e'].map((id, i) => ({ id, ex: iso(40 + i), need: 600 })), 0, today);
  ok('no more than three plans a day', m.days.every(d => Object.keys(d.mins).length <= 3));
  ok('…and every plan still gets its time', ['a', 'b', 'c', 'd', 'e'].every(id => Math.round(sumOf(m, id)) === 600));
  m = A.goalMix(t, [{ id: 'a', ex: iso(10), need: 60 }, { id: 'u', ex: '', need: 300 }], 0, today);
  ok('a plan with no date gets what the dated ones leave', (m.split.a || 0) + (m.split.u || 0) === 240 && m.split.u > 0, JSON.stringify(m.split));
  m = A.goalMix(t, [{ id: 'small', ex: iso(40), need: 120 }, { id: 'big', ex: iso(40), need: 4000 }], 0, today);
  ok('a little left over many days comes as half hours, not crumbs', m.days.every(d => !d.mins.small || d.mins.small >= 20) && Math.round(sumOf(m, 'small')) === 120, m.days.map(d => Math.round(d.mins.small || 0)).filter(Boolean).join());
  m = A.goalMix(t, [{ id: 'a', ex: iso(10), need: 900 }], 0, today, { a: { m: 30 } });
  ok('what\'s studied today counts towards today\'s pace', Math.round(m.split.a) === Math.round((900 + 30) / 10 - 30), JSON.stringify(m.split));
  ok('what\'s studied comes off today', Math.round(Object.values(A.goalMix(t, [{ id: 'a', ex: iso(10), need: 2000 }], 100, today).split)[0]) === 140);
  m = A.goalMix(t, [{ id: 'a', ex: iso(21), need: 720 }, { id: 'b', ex: iso(35), need: 2200 }, { id: 'huge', ex: iso(70), need: 13000 }], 0, today);
  ok('a plan that can\'t fit doesn\'t take today from those that can', m.split.a > 0 && m.split.b > 0, JSON.stringify(m.split));
  ok('…and the plan that can\'t fit is still moving', m.split.huge > 0 && m.split.a + m.split.b + m.split.huge > 239, JSON.stringify(m.split));
  ok('…and they still get everything they need', Math.round(sumOf(m, 'a')) === 720 && Math.round(sumOf(m, 'b')) === 2200);
  // whatever the exams: if nearest-first can fit them, so can the mix
  let bad = 0, tried = 0;
  for(let n = 0; n < 400; n++){
    const r = k => Math.floor(((n * 7919 + k * 104729) % 1000) / 1000 * 1e6) % 1e3 / 1e3;
    const off = [[], [0], [0, 6]][n % 3], tt = { hours: 1 + (n % 6), weekend: n % 4 ? null : 0.5 + n % 3, off }, count = 1 + n % 5;
    const ps = [...Array(count)].map((_, i) => ({ id: 'p' + i, ex: iso(2 + Math.floor(r(i + 1) * 50)), need: 0 }));
    // fill to the edge of what fits, nearest first
    const by = ps.slice().sort((a, b) => a.ex.localeCompare(b.ex)); let used = 0;
    by.forEach((p, i) => { let cap = 0; for(let k = 0; iso(k) < p.ex; k++){ const d = new Date(iso(k) + 'T12:00:00'); cap += A.goalDayMins(tt, d); }
      p.need = Math.max(0, Math.floor((cap - used) * r(i + 11))); used += p.need; });
    tried++;
    const mx = A.goalMix(tt, ps, 0, iso(0));
    ps.forEach(p => { const before = mx.days.filter(d => d.iso < p.ex).reduce((a, d) => a + (d.mins[p.id] || 0), 0); if(before < p.need - 1) bad++; });
  }
  ok(`whatever fits nearest-first fits mixed (${tried} cases)`, bad === 0, `${bad} short`);
  // Today follows it
  const keepR = JSON.stringify(bucket(c.id).results), keepToday = bucket(c.id).today, keepTime = A.S().time;
  A.S().time = A.timeClean({ hours: 14, off: [], at: 'zzz' }); exam(c.id, 2); exam(d2.id, 40); A.S().course = c.id; A.S().hidden = A.DATA().courses.filter(x => x.id !== c.id && x.id !== d2.id).map(x => x.id);
  A.youAim(c.id, 'good'); A.youAim(d2.id, 'good');
  const first = c.plan.find(p => c.questions.some(q => q.day === p.day));
  bucket(c.id).today = null; c.questions.forEach(q => { if(q.day === first.day) bucket(c.id).results[q.id] = { done: true, hit: 1, tot: 1, at: new Date().toISOString() }; });
  bucket(c.id).today = { date: iso(0), day: first.day };
  ok('a day finished with time still to give moves on, not Done for today', A.schedToday(c) >= 15 && A.todayDay() !== first.day && !A.doneForToday(), `${A.schedToday(c)}, ${A.todayDay()}`);
  A.S().time = A.timeClean({ hours: 0.2, off: [], at: 'zzzz' });
  bucket(c.id).today = { date: iso(0), day: first.day };
  ok('…and with today\'s time used, it\'s Done for today', A.todayDay() === first.day && A.doneForToday(), `${A.schedToday(c)}`);
  A.S().time = A.timeClean({ hours: 3, off: [], at: 'zzzzz' }); A.youAim(d2.id, '');
  { const t2 = A.todaySummary(true), p = t2.plans.find(x => x.id === d2.id);
    ok('a plan left out gets nothing today, so it doesn\'t wait', !p || p.sched === 0); }
  A.youAim(d2.id, 'good');
  A.S().time = keepTime; bucket(c.id).results = JSON.parse(keepR); bucket(c.id).today = keepToday;
}

// This exam season: no box to type in, Add an exam always there
(async () => {
  A.S().time = A.timeClean({ hours: 3, off: [], at: 'zzzzzz' }); exam(c.id, 30); exam(d2.id, 40); bucket(c.id).goal = null; bucket(d2.id).goal = null; delete A.S().season;
  ok('no box to type to Simeon in', !/ssTellIn/.test(A.seasonHTML()));
  ok('Add an exam without Edit', /seasonOpen\(\)/.test(A.seasonHTML()));
  A.seasonEdit();
  ok('…and under Edit', /seasonOpen\(\)/.test(A.seasonHTML()) && !/ssTellIn/.test(A.seasonHTML()));
  ok('today\'s strip is its own card, headed Today, and not in the season', (h => /class="tdCard"/.test(h) && h.indexOf('>Today<') < h.indexOf('TODAY'))(A.todayCard('TODAY')) && !/tdStrip/.test(A.seasonHTML()));
  A.seasonEdit();
  A.S().season = { exams: [{ id: 'xs', name: 'Qq', date: iso(3) }], done: {}, at: 'z' };
  const out = A.seasonSummaryOut();
  ok('the apps get the rows, nearest first, with how each stands (nothing when it fits or is tight: quiet when it\'s fine)', out[0].id === 'xs' && out[0].plan === false && out.find(r => r.id === c.id).plan === true
     && (s => s === '' || ['short', 'nodays', 'done', 'nodate'].includes(s))(out.find(r => r.id === c.id).state));
  delete A.S().season;

  // ---- a course still being taught: paced to the next lecture, not spread out to the exam ----
  {
    const mins = id => { const r = run(), got = r.days.filter(x => Math.round(x.mins[id] || 0) >= 5).map(x => x.iso); return {r, got, last: got[got.length - 1]}; };
    const left = id => { const was = A.S().course; A.S().course = id; try { return of(run(), id).need; } finally { A.S().course = was; } };
    const hoursWere = JSON.stringify(A.S().time);
    A.goalSet && (A.S().time = Object.assign({}, A.S().time, { hours: 3 }));
    exam(c.id, 300); exam(d2.id, 300);
    const plain = mins(c.id), total = left(c.id);
    c.ongoing = { still: 'Sessions <2>–9' };
    const taught = mins(c.id), by = A.ongoingBy(A.ongoingOf(c), iso(0));
    ok('a plan with no dates aims at a Monday at least three days on', new Date(by + 'T12:00:00').getDay() === 1 && by >= iso(3) && by <= iso(9), by);
    ok('it ends sooner than the same plan spread out to the exam', taught.last < plain.last, `${taught.last} against ${plain.last}`);
    ok('…and whether it fits by the exam is checked as before', of(taught.r, c.id).state === of(plain.r, c.id).state, of(taught.r, c.id).state);
    ok('…the same minutes in all', Math.abs(taught.r.days.reduce((a, x) => a + (x.mins[c.id] || 0), 0) - total) < 2);
    ok('the state says it\'s still being taught', /Still being taught/.test((A.seasonState(taught.r, c.id) || {}).t || ''), (A.seasonState(taught.r, c.id) || {}).t);
    ok('what it says doesn\'t claim to spread out to the exam', !/spread out up to the exam/.test(A.goalSays(taught.r, of(taught.r, c.id), null).line));
    A.S().course = c.id;
    const card = A.timelineCard(0, false);
    ok('Your days says what\'s still to come, escaped', /Still to be taught: Sessions &lt;2&gt;–9/.test(card) && /update the plan/.test(card));
    c.ongoing = { still: 'x', dates: [iso(1), iso(5), iso(12)] };
    ok('with dates, the next at least three days on', A.ongoingBy(A.ongoingOf(c), iso(0)) === iso(5));
    ok('…and the last one when only that is left', A.ongoingBy(A.ongoingOf(c), iso(11)) === iso(12));
    c.ongoing = { still: 'x', dates: [iso(-9), iso(-2)] };
    ok('past its last date it isn\'t marked any more', A.ongoingOf(c) === null);
    ok('…so it spreads out to the exam again', mins(c.id).last === plain.last);
    c.ongoing = { still: 'x', dates: 'soon' };
    ok('a mark that\'s no use is ignored rather than breaking', A.ongoingOf(c).dates.length === 0 && !!run());
    delete c.ongoing;
    ok('without the mark, it\'s as it was', mins(c.id).last === plain.last);
    // sharing: a nearer exam still fits beside a course being taught
    exam(d2.id, 20); c.ongoing = { still: 'x' };
    const r2 = run(), got2 = r2.days.filter(x => x.iso < iso(20)).reduce((a, x) => a + (x.mins[d2.id] || 0), 0);
    ok('a nearer exam still gets all it can fit, before the exam', of(r2, d2.id).state === 'short' || got2 >= of(r2, d2.id).need - 2, `${of(r2, d2.id).state}: ${Math.round(got2)} of ${Math.round(of(r2, d2.id).need)}`);
    delete c.ongoing; A.S().time = JSON.parse(hoursWere);
  }
  // ---- weekends and days off, on Your hours itself (not only behind Change) ----
  {
    const was = JSON.stringify(A.S().time);
    A.S().time = A.timeClean({ hours: 4, weekend: null, off: [], at: '2026-11-01T00:00:00Z' });
    ok('Your hours shows the days you study without pressing Change', /Days you study/.test(A.timeCard()) && /At weekends/.test(A.timeCard()));
    ok('…every day lit while none is off: a lit chip is a day you study', (A.timeCard().match(/class="chip on" aria-pressed="true" onclick="timeDaysSet/g) || []).length === 7);
    A.timeDaysSet('off', 6); A.timeDaysSet('off', 0);
    ok('…a day\'s chip saves at once; both weekend days off, no weekend hours asked', A.timeOf().off.slice().sort().join() === '0,6' && !/At weekends/.test(A.timeCard()));
    ok('…and a day off is no longer lit', !/class="chip on"[^>]*timeDaysSet\('off',0\)/.test(A.timeCard()) && /class="chip on"[^>]*timeDaysSet\('off',1\)/.test(A.timeCard()));
    A.timeDaysSet('off', 0); A.timeDaysSet('weekend', '2');
    ok('…Sunday back, and its hours set from the card', A.timeOf().off.join() === '6' && A.timeOf().weekend === 2 && A.timeOf().hours === 4);
    A.S().time = JSON.parse(was);
  }
  // ---- days away, and a start date giving way to the schedule ----
  {
    const was = JSON.stringify(A.S().time), wasAdj = JSON.stringify(A.CS().adj || null);
    A.S().time = { hours: 3, weekend: null, off: [], at: 'x' };
    const add = k => { const t = new Date(); t.setDate(t.getDate() + k); const z = n => String(n).padStart(2, '0'); return `${t.getFullYear()}-${z(t.getMonth() + 1)}-${z(t.getDate())}`; };
    ok('an old save with no days away is read', A.timeOf().away.length === 0 || !A.timeOf().away);
    ok('days away: from and to, both included', A.timeAwayAdd(add(2), add(4)) && A.timeOf().away.join() === [add(2), add(3), add(4)].join());
    ok('…a date away has no time, the next has', A.goalDayMins(A.timeOf(), new Date(add(3) + 'T12:00:00')) === 0 && A.goalDayMins(A.timeOf(), new Date(add(5) + 'T12:00:00')) === 180);
    const r = A.goalRun();
    ok('…and the schedule puts nothing on them', r.days.filter(d => d.iso >= add(2) && d.iso <= add(4)).every(d => !Object.values(d.mins).some(m => m > 0)));
    ok('…shown as one run in Settings, to remove', /timeAwayDrop\('/.test(A.timeSet()) && (A.timeSet().match(/timeAwayDrop\(/g) || []).length === 1);
    A.goalNew(); A.goalSet('hours', '2'); A.goalSave();
    ok('…kept when your hours change', A.timeOf().hours === 2 && A.timeOf().away.length === 3);
    A.S().time = A.timeClean(Object.assign({}, A.S().time, { hours: 4, off: [], at: 'w' }));
    ok('…and when they change again', A.timeOf().hours === 4 && A.timeOf().away.length === 3);
    A.timeAwayAdd(add(8), add(9)); ok('another run of dates away', A.timeOf().away.length === 5);
    A.timeAwayDrop(add(2), add(4));
    ok('removing a run leaves the others', A.timeOf().away.join() === [add(8), add(9)].join());
    A.goalRemove(false);
    ok('…and removing your hours keeps them', A.timeOf().assumed && A.awayOf().join() === [add(8), add(9)].join() && A.streakRule().away.length === 2);
    ok('…and on the assumed time they can still be added', A.timeAwayAdd(add(11), add(11)));
    ok('…shown in Settings too', A.awayOf().length === 3 && /timeAwayDrop\('/.test(A.timeSet()));
    ok('…and they travel with the marks', JSON.stringify(A.progressOut().away.dates) === JSON.stringify(A.awayOf()));
    A.S().away = { dates: [], at: '' }; A.S().time = { hours: 3, weekend: null, off: [], away: [add(6)], at: 'x' };
    ok('dates kept with your hours, as they were at first, move across', A.timeOf().away.join() === add(6) && !('away' in A.S().time));
    A.S().away = { dates: [], at: '' };
    // a start date
    A.S().time = { hours: 3, weekend: null, off: [], at: 'x' };
    A.youAim(c.id, 'good'); A.CS().adj = Object.assign({}, A.CS().adj, { start: add(1) });
    ok('with your time set, the schedule dates the plan, not a start', A.onSchedule(c) && A.startOf(c) === '' && A.dayDate(c.plan[0].day, c) === null && A.startCard() === '');
    A.S().time = { none: true, at: 'y' };
    ok('…and on the assumed time the schedule still dates it, the start kept', A.onSchedule(c) && A.timeOf().assumed && A.adjOf(c).start === add(1));
    // on the schedule a start means not before
    A.S().time = { hours: 3, weekend: null, off: [], at: 'x' };
    A.CS().adj = Object.assign({}, A.CS().adj, { start: add(3) });
    const hold = A.goalRun();
    ok('a start on the schedule means not before: nothing for it until then', A.notBefore(c) === add(3) && hold.days.filter(d => d.iso < add(3)).every(d => !d.mins[c.id]) && !(hold.split[c.id] > 0));
    ok('…and its time from then on', hold.days.some(d => d.iso >= add(3) && d.mins[c.id] > 0));
    ok('…shown in Settings, with Start now (no date to set there)', /Not before/.test(A.timeSet()) && /timeStart\(/.test(A.timeSet()) && !/type="date"[^>]*timeStart/.test(A.timeSet()));
    A.CS().adj.start = add(-2);
    ok('…a start already come changes nothing', A.notBefore(c) === '');
    A.goalNew(); A.goalSet('weekend', '5'); A.goalSet('off', 6);
    ok('At weekends stays while one weekend day is still on', /At weekends/.test(A.timeSet()));
    A.goalSet('off', 0);
    ok('…and goes with Saturday and Sunday both off', !/At weekends/.test(A.timeSet()));
    A.goalSave();
    ok('…and saving clears weekend hours nobody can use', A.timeOf().weekend == null && !/at weekends/.test(A.timeSet()));
    A.S().time = JSON.parse(was); if(JSON.parse(wasAdj)) A.CS().adj = JSON.parse(wasAdj); else delete A.CS().adj;
  }
  // ---- a plan's own time: taken off the top of your time, the rest shared as before ----
  {
    const was = JSON.stringify(A.S().time), wasC = JSON.stringify(A.S().courses[c.id].goal || null), wasD = JSON.stringify(A.S().courses[d2.id].goal || null);
    delete A.S().time; A.youAim(c.id, 'good'); A.youAim(d2.id, 'good'); exam(c.id, 40); exam(d2.id, 40);
    delete A.S().courses[c.id].adj.start; delete A.S().courses[d2.id].adj.start;
    ok('two plans, no time set: 1.5 h each, 3 h', A.timeOf().assumed && A.timeOf().hours === 3);
    A.ownSet(c.id, 120);
    ok('a plan given its own time keeps it', A.ownMins(c) === 120 && A.S().courses[c.id].goal.mins === 120);
    ok('…and the guess is 1.5 h for the other plus its own: 3 h 30', A.timeOf().assumed && A.timeOf().hours === 3.5);
    { const r = A.goalRun(), full = r.days.filter(d => d.full > 0 && r.ps.find(p => p.id === c.id).need > 0);
      ok('…each study day it gets its own time, never more', r.days.every(d => !(d.mins[c.id] > 120)) && r.days.slice(1).some(d => d.mins[c.id] === 120));
      ok('…and a day never holds more than your time', r.days.every(d => Object.values(d.mins).reduce((a, m) => a + m, 0) <= d.full + 1));
      ok('…the other plan shares what\'s left', r.days.slice(1).some(d => d.mins[d2.id] > 0)); }
    A.tsTotalSet(2);
    ok('Time a day set on the slider saves your time', A.timeIsSet() && A.timeOf().hours === 2);
    A.ownSet(c.id, 180);
    ok('own times past your time raise it to match', A.timeOf().hours === 3 && A.ownMins(c) === 180);
    ok('quarter hours are kept', A.ownClean(50) === 45 && A.ownClean(5) === 0 && A.ownClean(999) === 0);
    const html = A.timeSliderHTML(A.goalRun(), true);
    ok('the home screen: Time a day, and a slider for each course', /id="tsTotal"/.test(html) && html.includes(`id="own-${c.id}"`) && html.includes(`id="own-${d2.id}"`) && /Your own/.test(html) && /Per course/.test(html));
    ok('…Time a day can\'t go below the own times', /id="tsTotal" min="3"/.test(html));
    A.ownAuto(c.id);
    ok('Auto shares your time again', A.ownMins(c) === 0 && A.aimOf(c) === 'good');
    A.ownSet(d2.id, 0);
    ok('0 pauses a plan: left out, its aim kept for later', A.aimOf(d2) === null && !A.goalIn(d2) && A.S().courses[d2.id].goal.aim === 'good');
    A.ownSet(d2.id, 60);
    ok('…and dragging it up brings it back with that time', A.aimOf(d2) === 'good' && A.ownMins(d2) === 60);
    const out = A.progressOut();
    ok('a plan\'s own time travels with the marks', out.courses[d2.id].goal.mins === 60);
    // what a plan needs to fit
    A.S().time = A.timeClean({ hours: 0.5, weekend: null, off: [], at: 'z' }); A.ownAuto(d2.id); exam(d2.id, 60);
    exam(c.id, Math.ceil(A.goalNeed(c).need / 180) + 2);     // about 3 h a day would do it: half an hour won't
    { const r = A.goalRun(), p = r.ps.find(x => x.id === c.id);
      if(p.state === 'short'){ const m = A.ownNeed(c, r), q = m && A.goalRun(false, { [c.id]: m }).ps.find(x => x.id === c.id);
        ok('a plan that doesn\'t fit says what own time would make it', m > 0 && q.state !== 'short', m + ' min');
        ok('…and offers it on the home screen', A.timeSliderHTML(r, true).includes(`ownSet(${JSON.stringify(c.id).replace(/"/g, "'")},${m})`) || A.timeSliderHTML(r, true).includes(`,${m})`)); }
      else ok('(the plan fits even on half an hour: nothing to need)', true); }
    { const html = A.timeSliderHTML(A.goalRun(), true);
      ok('…with Make it fit beside it, to cover less instead', /seasonFit\(/.test(html) && /Or cover less/.test(html)); }
    exam(c.id, 40); A.S().time = A.timeClean({ hours: 8, weekend: null, off: [], at: 'z' });
    { const r = A.goalRun(), p = r.ps.find(x => x.id === c.id);
      ok('quiet when it fits: nothing on the row or the plan\'s Today', p.state !== 'fits' || (A.seasonState(r, c.id) === null && A.goalSays(r, p).line === '')); }
    // the apps' sliders: the same time both ways, the newer winning
    A.tsTotalSet(2); A.ownSet(c.id, 60);
    const mine = A.timeShareOut();
    ok('the page tells the apps your time and each plan\'s own', mine.hours === 2 && mine.own[c.id] === 60 && mine.own[d2.id] === 0 && mine.at > 0);
    ok('…an older one from the app is turned down', !A.timeShareTake({ at: mine.at - 1, hours: 5, own: {} }) && A.timeOf().hours === 2);
    ok('…a newer one is taken: your time, an own time, Auto and a pause', A.timeShareTake({ at: mine.at + 1000, hours: 4, own: { [c.id]: 0, [d2.id]: -1, nope: 30 } })
       && A.timeOf().hours === 4 && A.ownMins(c) === 0 && A.aimOf(d2) === null);
    A.timeShareTake({ at: mine.at + 2000, own: { [d2.id]: 90 } });
    ok('…and a paused plan comes back with its time', A.aimOf(d2) === 'good' && A.ownMins(d2) === 90 && A.timeOf().hours === 4);
    { const rows = A.seasonSummaryOut() || [];
      ok('the apps\' season rows carry each plan\'s own time', !rows.length || rows.filter(r => r.id === d2.id).every(r => r.own === 90)); }
    delete A.S().time;
    { const rows = A.seasonSummaryOut() || [];
      ok('…and no "fits" on Simeon\'s guess', rows.every(r => r.state !== 'fits' && r.state !== 'tight')); }
    A.S().time = JSON.parse(was); A.S().courses[c.id].goal = JSON.parse(wasC) || undefined; A.S().courses[d2.id].goal = JSON.parse(wasD) || undefined;
  }
  // ---- question types (labels.json): the last week arranged by them, with no AI ----
  {
    const was = c.labels, wasEx = JSON.stringify(A.S().courses[c.id].adj || {}), qs = c.questions.filter(q => q.marks > 0 && !q.twin).slice(0, 6);
    if(qs.length >= 4){
      const yrs = [...new Set(c.questions.map(q => String(q.year)))];
      c.labels = { types: { often: 'Often asked', rare: 'Rarely asked', '<bad>': 'x' }, qtype: Object.fromEntries(qs.map((q, i) => [q.id, i < 4 ? 'often' : 'rare']).concat([['nope', 'often']])),
                   needs: { [Object.keys(c.topics)[0]]: [Object.keys(c.topics)[0], 'not-a-topic'] } };
      const L = A.labelsOf(c);
      ok('labels are cleaned: a bad type, an unknown question, a topic needing itself all dropped', L && !L.types['<bad>'] && !L.qtype.nope && (L.needs[Object.keys(c.topics)[0]] || []).length === 0);
      ok('…and every labelled question has its type', A.qtypeOf(qs[0], c) === 'often' && A.qtypeOf(qs[5] || qs[4], c) === 'rare');
      const R = A.typeRank(c);
      ok('the type with the most past-paper questions comes first', R[0].t === 'often' && R.length === 2, R.map(x => x.t + ':' + x.past).join(' '));
      A.S().course = c.id; exam(c.id, 5);
      ok('five days to go: the last week\'s card, by question type, the commonest first', /This week: past papers, by question type/.test(A.lastWeekCard()) && A.lastWeekCard().indexOf('Often asked') < A.lastWeekCard().indexOf('Rarely asked'));
      ok('…each with Practise, filtered to that type', A.lastWeekCard().includes("go('practice',{filter:'t-often'})"));
      exam(c.id, 2);
      ok('two days to go: just the essentials', /Just the essentials now/.test(A.lastWeekCard()));
      exam(c.id, 10);
      ok('ten days to go: no card yet', A.lastWeekCard() === '');
      exam(c.id, 1);
      ok('the day before: the summary\'s card, not this one', A.lastWeekCard() === '');
      c.labels = undefined; 
      ok('a plan without labels works as before', A.typeRank(c).length === 0);
    }
    c.labels = was; A.S().courses[c.id].adj = JSON.parse(wasEx);
  }
  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})();
