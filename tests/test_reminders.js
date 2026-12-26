// Study reminders, the page's half: when they fall, what they say, each plan's own
// settings, and what goes to the Simeon Mac app or to this browser's notifications.
// Runs on Simeon.html with whatever plans are in it; the app's half is in
// local/mac-app/tests (test_ask_server.swift).
const fs = require('fs'), path = require('path');
// The checks are written around Monday 5 October 2026, 09:00 (MON below), and the page reads the clock too ("studied
// today", the schedule from today): so the clock is that Monday morning, whatever day the suite runs (review M-4).
require('./clock').pin(new Date(2026, 9, 5, 9, 0));

let fails = 0;
const ok = (l, c, d) => { if (c) console.log(`  PASS  ${l}${d ? '  → ' + d : ''}`);
  else { fails++; console.log(`  FAIL  ${l}${d ? '  → ' + d : ''}`); } };

const html = fs.readFileSync(require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];

// just enough of a browser, with fetch, timers and Notification recorded
const posts = [], timers = [], shown = [];
let perm = 'default';
function Notification(title, opts) { shown.push({ title, ...opts }); }
Object.defineProperty(Notification, 'permission', { get: () => perm });
Notification.requestPermission = () => Promise.resolve(perm);
const mk = () => ({ textContent: '', innerHTML: '', value: '', style: {}, dataset: {}, files: [], checked: false,
  classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
  addEventListener() {}, appendChild() {}, click() {}, querySelectorAll: () => [], querySelector: () => null });
const els = {}, store = {};
const loc = { protocol: 'file:', href: 'file:///Users/me/Simeon/Simeon.html' };
const sandbox = {
  localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem() {} },
  document: { body: { classList: { toggle() {}, add() {}, remove() {} } },
    getElementById: id => (els[id] = els[id] || mk()), querySelectorAll: () => [], querySelector: () => null,
    addEventListener() {}, createElement: () => mk() },
  window: { scrollTo() {}, addEventListener() {}, postMessage() {}, focus() {} },
  location: loc, navigator: { userAgent: 'Chrome/126' },
  setInterval: () => 0, setTimeout: (f, ms) => { timers.push({ f, ms }); return timers.length; }, clearTimeout() {},
  confirm: () => false, AudioContext: function () {}, Blob: function () {}, URL: { createObjectURL: () => 'x' },
  FileReader: function () {}, console, Notification,
  fetch: (url, o) => { posts.push({ url, body: o && o.body ? JSON.parse(o.body) : null });
    // the app, answering: its /health says both are on
    return Promise.resolve({ ok: true, json: () => Promise.resolve({ ok: true, ask: true, reminders: true }) }); },
};
const A = new Function(...Object.keys(sandbox), js + `;return { DATA, S, C, CS, REM, remNextText, remindShareOut, remindShareTake, remindAt, REMIND_SYNC: () => REMIND_SYNC, setFetch: f => { fetch = f; }, remG, remP, remIso, remSchedule, remSend, remTurnOn,
  getView: () => view, isGated: () => gated,
  remCard, remPlanCard, vSettings, remWhere, remLine, remArm, remFire, remTest, remSet, remDay, remTime, remBrowserStatus, save,
  setView: v => { view = v; } };`)(...Object.values(sandbox));

if (!A.DATA.courses.length) { require('./skip')('no plans in this Simeon.html, nothing to remind about'); }
const [c1, c2] = A.DATA.courses;
A.S.hidden = [];
// there's always a time now (1.5 h a plan, assumed), and on it the schedule chooses the days: the reminder rule's own days
// are checked on plans left out of the schedule, and the schedule's further down
const outAll = () => A.DATA.courses.forEach(c => { A.S.courses[c.id] = A.S.courses[c.id] || { results: {} }; A.S.courses[c.id].goal = { none: true, at: 'x' }; });
const inAll = () => A.DATA.courses.forEach(c => { A.S.courses[c.id].goal = { aim: 'good', at: 'y' }; });
outAll();
const g = A.remG();
const at = (ms) => new Date(ms);
// Monday 5 October 2026, 09:00, local time
const MON = new Date(2026, 9, 5, 9, 0);
const days = list => [...new Set(list.map(r => at(r.at).getDay()))].sort().join('');

console.log('Off until switched on:');
ok('nothing is sent before the student asks for it', !g.on && A.remSchedule(MON).length === 0);
ok('defaults: the Simeon app, 18:00, every day', g.via === 'app' && g.times.join() === '18:00' && g.days.length === 7);

console.log('\nWhen they fall:');
g.on = true;
let list = A.remSchedule(MON);
ok('every day at 18:00, the first one tonight', list.length > 0 && at(list[0].at).getDate() === 5 && at(list[0].at).getHours() === 18,
   list.length + ' lined up');
ok('never more than macOS keeps waiting (60)', list.length <= 60);
ok('in time order', list.every((r, i) => !i || r.at >= list[i - 1].at));
const late = new Date(2026, 9, 5, 19, 0);
ok('a time already gone today waits for tomorrow', at(A.remSchedule(late)[0].at).getDate() === 6);
g.days = [1, 2, 3, 4, 5];
ok('weekdays only: no Saturdays or Sundays', days(A.remSchedule(MON)) === '12345', days(A.remSchedule(MON)));
g.days = [6, 0];
ok('weekends only', days(A.remSchedule(MON)) === '06');
g.days = [1, 2, 3, 4, 5, 6, 0];
g.times = ['20:00', '07:30', '20:00', 'nonsense'];
list = A.remSchedule(MON).filter(r => r.plan === c1.id || r.plan === '');
const hours = [...new Set(list.map(r => at(r.at).getHours() + ':' + at(r.at).getMinutes()))].sort();
ok('several times a day, each once, and a broken one ignored', hours.join() === '20:0,7:30', hours.join());
g.times = ['18:00'];
g.repeat = 'every'; g.every = 3; g.from = '2026-10-05';
list = A.remSchedule(MON);
const gaps = list.slice(1, 4).map((r, i) => Math.round((r.at - list[i].at) / 86400000));
ok('every 3 days, from the day chosen', at(list[0].at).getDate() === 5 && gaps.every(x => x === 3 || x === 0), gaps.join());
g.repeat = 'days';
g.pause = '2026-10-10';
ok('paused until a date: nothing before it', at(A.remSchedule(MON)[0].at).getDate() === 10);
g.pause = '';

console.log('\nWhat they say:');
g.together = false;
list = A.remSchedule(MON);
const mine = list.find(r => r.plan === c1.id), w = A.remWhere(c1);
ok('named for the plan', mine && mine.title === 'Time to study ' + c1.code, mine && mine.title);
ok('the next step and what is left of it', w && mine.body.includes(w.title) && /questions? to go/.test(mine.body), mine && mine.body);
g.say.step = false; g.say.left = false; g.say.exam = false;
ok('with nothing chosen to say, it still says which plan', A.remSchedule(MON).find(r => r.plan === c1.id).body === c1.subject);
g.say = { step: true, left: true, exam: true };
const exam = c1.examDate;
c1.examDate = '2026-10-15'; c1.examName = 'the final';
ok('days to the exam', /10 days to the final/.test(A.remLine(c1, w, MON, g)), A.remLine(c1, w, MON, g));
ok('stops after the exam', A.remSchedule(MON).filter(r => r.plan === c1.id).every(r => at(r.at) < new Date(2026, 9, 16)));
g.stopAfterExam = false;
// one plan on its own: with several, the 60 macOS keeps fill up before the exam is reached
A.S.hidden = A.DATA.courses.filter(c => c !== c1).map(c => c.id);
ok('…unless told not to', A.remSchedule(MON).some(r => r.plan === c1.id && at(r.at) > new Date(2026, 9, 16)));
A.S.hidden = [];
g.stopAfterExam = true;
c1.examDate = exam;

console.log('\nEach plan:');
const p1 = A.remP(c1.id);
ok('a plan follows the others until told otherwise', p1.mode === 'usual');
p1.mode = 'off';
ok('a plan with no reminders gets none', !A.remSchedule(MON).some(r => r.plan === c1.id));
p1.mode = 'own'; p1.times = ['06:15']; p1.days = [3];
list = A.remSchedule(MON).filter(r => r.plan === c1.id);
ok('a plan with its own times keeps to them', list.length > 0 && list.every(r => at(r.at).getDay() === 3 && at(r.at).getHours() === 6),
   list.length + ' on Wednesdays at 06:15');
p1.mode = 'usual';
// with your time set, a plan is only reminded on the dates the schedule gives it
{
  const was = A.S.time, wasEx = c1.examDate;
  const NOW = new Date(), iso = d => A.remIso(d), day = k => new Date(NOW.getFullYear(), NOW.getMonth(), NOW.getDate() + k);   // the schedule runs from today
  // c1 alone on the schedule: another plan with an earlier exam would take the whole hour first (review: a plan with an
  // exam two weeks off left c1 no time today or tomorrow), and this block is about c1's reminders, not the sharing
  c1.examDate = iso(day(30)); A.S.courses[c1.id].goal = { aim: 'good', at: 'y' };
  A.S.time = { hours: 1, weekend: null, off: [], at: 'x' };
  A.S.away = { dates: [iso(day(2)), iso(day(3))], at: 'x' };
  const rule = A.remG(), days = rule.days; rule.days = [(NOW.getDay() + 1) % 7];    // reminder days set to a single weekday
  const on = A.remSchedule(NOW).filter(r => r.plan === c1.id || (!r.plan && r.body.includes(c1.code)));
  ok('reminders follow the schedule: none on a date you\'re away', on.length > 0 && !on.some(r => [iso(day(2)), iso(day(3))].includes(iso(new Date(r.at)))), on.length + ' reminders');
  ok('…the schedule chooses the days, whatever the reminder days say', new Set(on.map(r => new Date(r.at).getDay())).size > 1, on.length + ' reminders');
  const far = on.filter(r => A.remIso(new Date(r.at)) >= iso(day(2)));
  // a shared reminder has a line for every plan on this computer: only c1's own is read here
  const mine = r => r.plan ? r.body : r.body.split('\n').filter(l => l.startsWith(c1.code + ' ')).join('\n');
  ok('…today and tomorrow name the work; further on they don\'t', on.some(r => /: /.test(mine(r))) && far.every(r => !/\d+ (question|day \d)/.test(mine(r)) && !mine(r).includes('Day ')), JSON.stringify(far[0]));
  A.S.time = { none: true, at: 'y' };
  const noHours = A.remSchedule(NOW).filter(r => [iso(day(2)), iso(day(3))].includes(iso(new Date(r.at))));
  ok('…and on the assumed time, still none on a date you\'re away', noHours.length === 0);
  outAll(); A.S.time = { hours: 1, weekend: null, off: [], at: 'x' }; A.S.courses[c1.id].goal = { aim: 'good', at: 'y' };
  ok('…and a plan left out goes back to the reminder days', A.remSchedule(NOW).filter(r => r.plan !== c1.id && r.plan).every(r => new Date(r.at).getDay() === rule.days[0]));
  rule.days = days; A.S.time = was; delete A.S.away; c1.examDate = wasEx; outAll();
}
if (c2) {
  A.S.hidden = [c2.id];
  ok('a hidden plan sends nothing', !A.remSchedule(MON).some(r => r.plan === c2.id));
  A.S.hidden = [];
  g.together = true;
  A.S.hidden = A.DATA.courses.filter(c => c !== c1 && c !== c2).map(c => c.id);      // two plans: each has its whole line
  const both = A.remSchedule(MON).find(r => r.plan === '');
  ok('plans at the same time share one reminder', both && both.body.includes(c1.code) && both.body.includes(c2.code) && both.body.includes(A.remWhere(c1).title));
  A.S.hidden = [];
  g.together = false;
  ok('…or get one each', A.remSchedule(MON).filter(r => r.at === A.remSchedule(MON)[0].at).length >= 2);
}

console.log('\nMany plans, and the 60 the app keeps:');
{
  const n = A.DATA.courses.filter(c => A.remWhere(c)).length;
  g.together = true;
  const first = A.remSchedule(MON)[0], lines = first.body.split('\n');
  if (n > 4) ok('more than four plans at a time: four short lines and how many more', lines.length <= 6 && /^and \d+ more plans?$/.test(lines[4]) && !lines[0].includes(': '), first.body);
  else if (n > 2) ok('three or four plans at a time: short lines, no titles', lines.slice(0, n).every(l => !l.includes(': ')), first.body);
  ok('a shared reminder fits what the Mac app keeps (400 characters)', A.remSchedule(MON).every(r => r.body.length <= 400));
  g.together = false; g.stopAfterExam = false;
  const each = A.remSchedule(MON), daysOf = l => new Set(l.map(r => A.remIso(at(r.at)))).size;
  g.together = true;
  ok('one for each plan still reaches two weeks, however many plans', each.length <= 60 && daysOf(each) >= 14, daysOf(each) + ' days, ' + each.filter(r => r.plan).length + ' of them one plan\'s own');
  if (n > 1) ok('…with one each to begin with', each[0].plan !== '');
  ok('the last one lined up says so', /last reminder lined up/.test(each[each.length - 1].body) && !/last reminder/.test(each[0].body));
  g.stopAfterExam = true; g.together = false;
}

console.log('\nOnce studied, and once finished:');
const b1 = A.S.courses[c1.id] || (A.S.courses[c1.id] = {});
b1.results = b1.results || {};
const q0 = c1.questions.find(q => q.day === w.day);
b1.results[q0.id] = { done: true, at: new Date(2026, 9, 5, 8, 0).toISOString() };
// whole dates: a schedule a month long has a 5th in November too
ok('studied today: no more today for that plan', !A.remSchedule(MON).some(r => r.plan === c1.id && A.remIso(at(r.at)) === '2026-10-05')
   && A.remSchedule(MON).some(r => r.plan === c1.id && A.remIso(at(r.at)) === '2026-10-06'));
g.skipDone = false;
ok('…unless told to keep on', A.remSchedule(MON).some(r => r.plan === c1.id && A.remIso(at(r.at)) === '2026-10-05'));
g.skipDone = true;
const saved = b1.results;
b1.results = Object.fromEntries(c1.questions.map(q => [q.id, { done: true, at: '2026-01-01T00:00:00Z' }]));
ok('a finished plan sends nothing', A.remWhere(c1) === null && !A.remSchedule(MON).some(r => r.plan === c1.id));
b1.results = saved;
delete b1.results[q0.id];

console.log('\nSent to the Simeon app:');
(async () => {
  const flush = () => new Promise(r => setImmediate(r));
  A.REM.app = true;
  // Simeon opened in another browser, where reminders were never on: the app's reminders are left alone
  g.on = false; delete g.appHas;
  posts.length = 0;
  await A.remSend(); await flush();
  ok('a page that never sent the app reminders never clears them', !posts.some(p => /\/reminders$/.test(p.url)));
  g.on = true;
  posts.length = 0;
  await A.remSend(); await flush();
  const sent = posts.find(p => /\/reminders$/.test(p.url));
  g.on = false;
  posts.length = 0;
  await A.remSend(); await flush();
  await A.remSend(); await flush();
  const cleared = posts.filter(p => /\/reminders$/.test(p.url));
  ok('…the page that did, switched off, clears them once', cleared.length === 1 && cleared[0].body.list.length === 0 && !g.appHas);
  g.on = true;
  await A.remSend(); await flush();
  ok('the whole list goes to the app, with the page to open', sent && sent.body.list.length > 0 && sent.body.page === loc.href,
     sent && sent.body.list.length + ' reminders');
  g.via = 'browser';
  posts.length = 0;
  await A.remSend(); await flush();
  ok('switched to this browser: the app is told to send none', posts.some(p => /\/reminders$/.test(p.url) && p.body.list.length === 0));
  // macOS won't show Simeon's notifications: the page says so in its own words, not the app's English
  g.via = 'app';
  const realFetch = sandbox.fetch;
  A.setFetch(() => Promise.resolve({ ok: false, json: () => Promise.resolve({ error: 'ENGLISH FROM THE APP', why: 'notifications' }) }));
  await A.remSend(); await flush();
  ok('notifications off on the Mac: said in the page\'s words', /System Settings/.test(A.REM.error) && !/ENGLISH/.test(A.REM.error), A.REM.error);
  A.setFetch(realFetch);
  ok('ready to send: says what is lined up', /lined up/.test(A.remNextText()));
  A.REM.app = false;
  ok('nobody to send them: nothing is "lined up"', A.remNextText() === '');
  await A.remSend();
  ok("the app not answering: says so", /isn't answering/.test(A.REM.error));
  g.pause = '2026-01-01';
  A.remCard();
  ok('a pause that is over is gone', g.pause === '');

  console.log('\nThis browser:');
  g.via = 'browser';
  perm = 'default';
  ok('asks permission with a button', /Allow notifications/.test(A.remBrowserStatus()));
  perm = 'denied';
  ok("a page opened from a file that's refused: says to use the app", /opened from a file/.test(A.remBrowserStatus()));
  loc.protocol = 'https:';
  ok('…and on the website, how to allow them', /beside the address/.test(A.remBrowserStatus()));
  loc.protocol = 'file:';
  timers.length = 0;
  A.remArm();
  ok('no permission: no timer', timers.length === 0);
  perm = 'granted';
  A.remArm();
  const t = timers[timers.length - 1];
  ok('allowed: a timer for the next one, checking back within six hours', t && t.ms >= 1000 && t.ms <= 6 * 3600000, t && Math.round(t.ms / 60000) + ' min');
  // the timer goes off half a second after the first reminder was due
  const first = A.REM.armedFor, due = A.remSchedule(new Date(first - 1)).filter(r => r.at === first);
  const realNow = Date.now;
  Date.now = () => first + 500;
  shown.length = 0;
  A.remFire(); await flush();
  ok('when it goes off, what was due shows', due.length > 0 && shown.length === due.length && shown[0].title === due[0].title,
     shown.length + ' shown');
  Date.now = () => first + 2 * 3600000;
  shown.length = 0;
  A.REM.armedFor = first;
  A.remFire(); await flush();
  ok('…but not hours late, after the Mac slept through it', shown.length === 0);
  // sent from both: the app has it, so the browser doesn't show it a second time
  Date.now = () => first + 500;
  g.via = 'both'; g.appHas = true; g.appDesk = false;
  A.REM.armedFor = first; A.remFire(); await flush();
  ok('sent from both, the Mac app has it: the browser stays quiet', shown.length === 0);
  g.appDesk = true;
  A.setFetch(() => Promise.reject(new Error('shut')));
  A.REM.armedFor = first; A.remFire(); await flush(); await flush();
  ok('…the app for Windows shut: the browser shows it', shown.length === due.length, shown.length + ' shown');
  shown.length = 0;
  A.setFetch(() => Promise.resolve({ ok: true, json: () => Promise.resolve({ ok: true }) }));
  A.REM.armedFor = first; A.remFire(); await flush(); await flush();
  ok('…and open: it stays quiet', shown.length === 0);
  A.setFetch(sandbox.fetch); g.via = 'browser'; g.appDesk = false;
  Date.now = realNow;
  shown.length = 0;
  A.remTest();
  ok('Send a test shows one now', shown.length === 1 && shown[0].title.startsWith('Time to study'));

  console.log('\nSaid yes in the Mac app, after a first plan:');
  g.on = false; g.via = 'browser';
  A.REM.app = true;
  posts.length = 0;
  A.remTurnOn();
  ok('reminders go on, and the app is added as a sender', g.on === true && g.via === 'both');
  ok("the plan's reminder settings open", A.getView() === 'settings' && !A.isGated());
  g.via = 'app';

  console.log('\nThe settings card:');
  A.setView('settings');
  let card = A.remCard();
  ok('the three senders', /Simeon app/.test(card) && /This browser/.test(card) && /Both/.test(card));
  ok('times, days and repeat, for every plan', /type="time"/.test(card) && /Weekdays/.test(card) && /Every few days/.test(card)
     && !/Its own times/.test(card));
  const own = A.remPlanCard();
  ok("this plan's own times are under Your plans", /Its own times/.test(own) && /Like my other plans/.test(own)
     && A.vSettings().includes('Your plans') && A.vSettings().includes(own));
  ok('what they say, and the options', /Questions to go/.test(card) && /Pause until/.test(card) && /With a sound/.test(card));
  g.on = false;
  card = A.remCard();
  g.on = true; A.REM.app = true; A.REM.desktop = true; g.via = 'app';
  card = A.remCard();
  ok('the app for Windows: reminders come while it is open, and no sound to choose', /while the app is open/.test(card) && !/even after you quit/.test(card) && !/With a sound/.test(card));
  A.REM.desktop = false;
  ok('the Mac app: even after you quit it', /even after you quit/.test(A.remCard()) && /With a sound/.test(A.remCard()));
  g.on = false; card = A.remCard();
  ok('switched off, only the switch', /Remind me to study/.test(card) && !/type="time"/.test(card));

  // ---- set in the Mac app's Settings (GET/POST /remind): the newer wins, each setting checked ----
  { const keep = JSON.stringify(A.S.remind), keepAt = JSON.stringify(A.S.setAt || {});
    const out = A.remindShareOut();
    ok('the page tells the app its reminders, never with no time at all', out.at >= 1 && out.remind.on === false && Array.isArray(out.remind.times));
    const later = Math.max(A.remindAt(), 1) + 1000;
    ok('a newer one from the app is taken', A.remindShareTake({ at: later, remind: { on: true, via: 'both', times: ['07:30', 'bad', '21:00'], pause: 'soon', sound: false, say: { exam: false, nope: true } } })
       && A.remG().on && A.remG().via === 'both' && A.remG().times.join() === '07:30,21:00' && A.remG().sound === false && A.remG().say.exam === false && A.remG().pause !== 'soon');
    ok('…and kept as taken, not as a change here to send back', A.remindAt() === later && A.REMIND_SYNC().sent === later);
    ok('an older one isn\'t', !A.remindShareTake({ at: later - 1, remind: { on: false } }) && A.remG().on);
    ok('nonsense isn\'t either', !A.remindShareTake(null) && !A.remindShareTake({ at: later + 5 }) && A.remG().on);
    A.S.remind = JSON.parse(keep); A.S.setAt = JSON.parse(keepAt); }

  console.log('\n' + (fails === 0 ? 'ALL REMINDER TESTS PASSED' : fails + ' FAILURE(S)'));
  process.exit(fails === 0 ? 0 : 1);
})();
