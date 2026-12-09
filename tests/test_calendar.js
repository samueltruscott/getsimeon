// The plan in your calendar: the .ics file the page makes (Settings → This plan → In your calendar).
// It must be a calendar file every calendar reads, put in only what the student chose, and never
// split a line inside a character.
require('./clock').pinDay(14);   // whatever the date, an afternoon: never late evening, across midnight or a clock change (M-4)
const fs = require('fs');
const html = fs.readFileSync(require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const store = {};
const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
  classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){},
  setAttribute(){}, getAttribute:()=>null, click(){}, remove(){}, querySelectorAll:()=>[], querySelector:()=>null });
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
  return { S: () => S, DATA: () => DATA, C, CS, icsMake, calDays, calCard, calSet, calOf, adj, icsFold, isoNow, calTimes, calFit, calFitUndo, calShare, seasonIcs, seasonBlocks, seasonCalOf, seasonCalSet, seasonEvents, seasonCalDiff, seasonCalDownload, seasonCalSent, seasonCalHTML, calSyncSend, calSyncTurn, calSyncList, CALSYNC, seasonHTML, timeDaysSet, calSyncFollow, seasonEdit: on => { SEASONE = !!on; }, icsText, goalRun, timeClean, goalDayMins, CALFIT: () => CALFIT };`)(...names.map(n => env[n]));

const c = A.DATA().courses.find(x => !x.plan.some(p => p.when));
if(!c){ require('./skip')('no plan dated by day in this copy'); }
A.S().course = c.id;
const lines = ics => ics.replace(/\r\n /g, '').split('\r\n').filter(Boolean);
const events = ics => ics.split('BEGIN:VEVENT').length - 1;

console.log(`Plan: ${c.id}`);
// there's always a time now (1.5 h a plan, assumed), so a plan has its own calendar only when it's out of the schedule: left out
A.CS().goal = {none: true, at: 'x'};
A.adj(c).start = '2026-11-02'; A.adj(c).exam = '2026-12-01';
let ics = A.icsMake(c, Object.assign(A.calOf(), {style: 'days'}), new Date('2026-10-13T10:00:00Z'));
const L = lines(ics), days = c.plan.filter(p => !(A.adj(c).skip || []).includes(p.day)).length;
ok('a calendar file: VCALENDAR, CRLF line ends, every event closed', L[0] === 'BEGIN:VCALENDAR' && L[L.length - 1] === 'END:VCALENDAR'
   && /\r\n$/.test(ics) && !/[^\r]\n/.test(ics) && events(ics) === ics.split('END:VEVENT').length - 1);
ok('one line a day: an event for each day, and the exam', events(ics) === days + 1, events(ics) + ' vs ' + (days + 1));
ok('…all day, and shown as free, so they never block time', L.filter(l => l.startsWith('DTSTART;VALUE=DATE:')).length === days + 1
   && L.filter(l => l === 'TRANSP:TRANSPARENT').length === days + 1);
ok('…on the plan\'s dates: day 1 on the start', L.includes('DTSTART;VALUE=DATE:20261102'));
ok('…each linking back to its day', L.some(l => l === `URL:file:///Users/me/Simeon/Simeon.html#/${c.id}/day/${c.plan[0].day}`));
ok('…the same id each time, so a calendar can match them up', L.includes(`UID:simeon-${c.id}-${c.plan[0].day}@getsimeon.com`));
ok('no alerts unless asked for', !/VALARM/.test(ics));
ok('no line over 75 bytes, folded never inside a character', ics.split('\r\n').every(l => Buffer.byteLength(l) <= 75)
   && A.icsFold('å'.repeat(60)).split('\r\n ').every(p => Buffer.byteLength(p) <= 75 && !p.includes('�')));
ok('commas, semicolons and new lines escaped', !L.filter(l => l.startsWith('SUMMARY:')).some(l => /[^\\][,;]/.test(l.slice(8))));

ics = A.icsMake(c, Object.assign(A.calOf(), {style: 'exam'}));
ok('just the exam: one event', events(ics) === 1 && /DTSTART;VALUE=DATE:20261201/.test(ics));

ics = A.icsMake(c, Object.assign(A.calOf(), {style: 'blocks', time: '18:30', len: '60', alert: 'before', exam: false}));
const B = lines(ics);
ok('study blocks: at the time chosen, an hour long, busy', B.includes('DTSTART:20261102T183000') && B.includes('DTEND:20261102T193000') && B.includes('TRANSP:OPAQUE'));
ok('…with the alert asked for, and no exam when left out', /TRIGGER:-PT15M/.test(ics) && events(ics) === days);

delete A.adj(c).start;
const left = A.calDays(c, '2026-10-20');
ok('undated: the days still to do, one a day from the date chosen', left.length > 0 && left[0].date.toISOString().slice(0, 10) === '2026-10-20'
   && (left.length < 2 || left[1].date.toISOString().slice(0, 10) === '2026-10-21'));
ok('Settings offers it, with the three ways', /In your calendar/.test(A.calCard()) && /Just the exam/.test(A.calCard()) && /One line a day/.test(A.calCard()) && /Study blocks/.test(A.calCard()));

// A plan set out by time of day: its blocks at their times, on their weekdays before the exam
(async () => {
const t = A.DATA().courses.find(x => x.plan.some(p => p.when && /monday|saturday|sunday/i.test(p.when)));
if(t){
  console.log(`\nTime-of-day plan: ${t.id}`);
  A.S().course = t.id; A.adj(t).exam = '2026-10-20';            // a Tuesday
  const T = A.calTimes(t);
  const iso = d => d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
  ok('every block placed, in order, none after the exam', T.length > 0 && T.every((x, i) => !i || x.start >= T[i - 1].start) && T.every(x => iso(x.start) <= '2026-10-20'),
     T.map(x => iso(x.start) + ' ' + x.start.toTimeString().slice(0, 5)).join(', '));
  ok('each on the weekday its words name', T.every(x => { const w = x.p.when.toLowerCase(); return !/monday/.test(w) || x.start.getDay() === 1; }));
  ok('a morning block at 9, never two blocks at once', T.some(x => /\bmorning/.test(x.p.when.toLowerCase()) && !/late|early/.test(x.p.when.toLowerCase()) && x.start.getHours() === 9)
     && T.every((x, i) => !i || T[i - 1].end <= x.start));
  const tic = A.icsMake(t, Object.assign(A.calOf(), {style: 'times', alert: 'none', exam: true}));
  ok('the file: a timed event a block, and the exam', events(tic) === T.length + 1 && /DTSTART:2026101\dT\d{6}/.test(tic));
  ok('Settings offers the blocks at their times', /at their times/.test(A.calCard()));

  // Simeon's fit: a good answer is kept and used, a bad one leaves the plan's times
  A.adj(t).exam = (() => { const d = new Date(); d.setDate(d.getDate() + 14); return iso(d); })();   // two weeks on, so none is past
  const plain = A.calTimes(t, true), isoD = x => iso(x.start);
  const answer = blocks => ({ ok: true, json: async () => ({ answer: 'Here you go: ' + JSON.stringify({ blocks, note: 'Breaks added.' }) }) });
  // keep them in order on their own dates: one block a slot, an hour each, 70 minutes apart
  const goodOrdered = plain.map((x, i) => ({ day: x.p.day, date: isoD(x), start: String(8 + i).padStart(2, '0') + ':00', end: String(8 + i).padStart(2, '0') + ':50' }));
  const ordered = goodOrdered.every((f, i) => !i || f.date > goodOrdered[i - 1].date || f.start > goodOrdered[i - 1].start);
  globalThis.__fetch = async () => answer(goodOrdered);
  await A.calFit();
  const fitted = A.calTimes(t);
  ok('a good fit from Simeon is kept, and the file uses it', ordered && fitted.every(x => x.fitted) && fitted[0].start.getHours() === 8
     && A.icsMake(t, Object.assign(A.calOf(), {style: 'times', alert: 'none'})).includes('T080000'));
  A.calFitUndo();
  ok('…and Back to the plan\'s times takes it away', !A.calTimes(t).some(x => x.fitted));
  globalThis.__fetch = async () => answer(goodOrdered.slice(1));
  await A.calFit();
  ok('a fit that leaves a block out is turned down', !A.calTimes(t).some(x => x.fitted));
  const after = (() => { const d = new Date(A.adj(t).exam + 'T12:00:00'); d.setDate(d.getDate() + 1); return iso(d); })();
  A.calFitUndo(); globalThis.__fetch = async () => answer(goodOrdered.map(f => ({ ...f, date: after })));
  await A.calFit();
  ok('…and one that puts blocks after the exam', !A.calTimes(t).some(x => x.fitted));
  A.calFitUndo(); globalThis.__fetch = async () => answer(goodOrdered.map(f => ({ ...f, start: '09:00', end: '10:00' })));
  await A.calFit();
  ok('…and one with blocks on top of each other', !A.calTimes(t).some(x => x.fitted));
  // squeezed: one block left out on purpose, the rest fitted
  A.calFitUndo();
  globalThis.__fetch = async () => answer(goodOrdered.map((f, i) => i === goodOrdered.length - 1 ? { day: f.day, skip: true } : f));
  await A.calFit();
  const sq = A.calTimes(t);
  ok('a squeeze that leaves an optional block out is kept, without it', sq.length === goodOrdered.length - 1 && sq.every(x => x.fitted));
  const card = A.calCard();
  ok('…and the download says it\'s Simeon\'s fitted times, with the plan\'s own beside it', /fitted times/.test(card) && /the plan's own times/.test(card), /fitted times/.test(card) ? '' : 'button not shown (needs the app)');
  const own = A.icsMake(t, Object.assign(A.calOf(), {style: 'times', alert: 'none', exam: false, raw: true}));
  ok('…which really are the plan\'s own', events(own) === A.calTimes(t, true).length && !own.includes('T080000'));
  delete globalThis.__fetch;
} else console.log('  SKIP  no plan set out by time of day in this copy: its calendar blocks aren\'t checked');

// Your time (Your goal): study blocks sized to the share goalRun gives this plan each date, and none on a day off
const two = A.DATA().courses.filter(x => !x.unit && x.questions.length && !x.plan.some(p => p.when));
if(two.length >= 2){
  const [g, h] = two;
  console.log(`\nYour time: ${g.id}, sharing it with ${h.id}`);
  const isoK = k => { const t = new Date(); t.setDate(t.getDate() + k); const z = n => String(n).padStart(2, '0'); return t.getFullYear() + '-' + z(t.getMonth() + 1) + '-' + z(t.getDate()); };
  A.S().hidden = A.DATA().courses.filter(x => x.id !== g.id && x.id !== h.id).map(x => x.id); A.S().hiddenDefaulted = true;
  A.S().course = g.id; delete A.adj(g).start;
  const cal = () => A.S().courses[g.id].cal;
  A.S().courses[g.id].cal = {style: 'blocks', time: '18:00', alert: 'none', exam: false};
  // out of the schedule (left out: there's always a time now): the plan's own calendar card, as ever
  delete A.S().time;
  const out = () => { A.S().courses[g.id].goal = {none: true, at: 'x'}; A.S().courses[h.id] = A.S().courses[h.id] || {results: {}}; A.S().courses[h.id].goal = {none: true, at: 'x'}; };
  const back = () => { A.S().courses[g.id].goal = {aim: 'good', at: 'y'}; A.S().courses[h.id].goal = {aim: 'good', at: 'y'}; };
  out();
  A.adj(g).exam = isoK(10); A.adj(h).exam = isoK(30);      // a block's notes name the exam's day, so the dates are set before the first file
  const plainOf = () => A.icsMake(g, Object.assign(A.calOf(), {len: 'day'}), new Date('2026-10-13T10:00:00Z'));
  const before = plainOf();
  ok('no goal: the card is the plan\'s own', A.calOf().len === 'day' && /How long/.test(A.calCard()) && !/This exam season/.test(A.calCard()) && A.calShare(g) === null);
  ok('…and left out, neither is in the season\'s file', events(A.seasonIcs(A.seasonCalOf(), new Date())) === 0 && A.seasonBlocks().length === 0);
  // your time set: the calendar is the season's, one file for every plan
  back();
  A.S().time = A.timeClean({hours: 2, off: [0], at: '2026-10-20T10:00:00Z'});
  ok('your time set: the plan has no calendar of its own, the one file has it', A.calCard() === '');
  const run = A.goalRun(), share = A.calShare(g), t = A.S().time;
  ok('each date\'s share of a plan comes from the run', share.length > 0 && share.every(x => { const d = run.days.find(y => y.iso === x.iso); return d && x.m === Math.round(d.mins[g.id]); }));
  ok('…none on a day off, none over the day\'s hours', share.every(x => x.date.getDay() !== 0 && x.m <= A.goalDayMins(t, x.date)));
  ok('…none after the exam', share.every(x => x.iso < A.adj(g).exam));
  A.seasonCalSet('time', '18:00');
  const bl = A.seasonBlocks(), tf = A.seasonIcs(A.seasonCalOf(), new Date()), tl = lines(tf);
  ok('one file: a block for each plan\'s share, and both exams', events(tf) === bl.length + 2 && bl.some(x => x.c.id === g.id) && bl.some(x => x.c.id === h.id));
  ok('…every date with a share is in it', bl.filter(x => x.c.id === g.id).length === share.length);
  ok('…from the time chosen, with the plan\'s own ids', tl.includes(`DTSTART:${bl[0].iso.replace(/-/g, '')}T180000`) && tl.includes(`UID:simeon-${bl[0].c.id}-time-${bl[0].iso}@getsimeon.com`) && tl.includes(`UID:simeon-${g.id}-exam@getsimeon.com`));
  const days = {}; bl.forEach(x => (days[x.iso] = days[x.iso] || []).push(x));
  ok('…a date\'s blocks in a row, never overlapping, the nearest exam first', Object.values(days).every(a => a.every((x, i) => Math.abs((x.end - x.start) / 60000 - x.m) <= 5 && x.end > x.start && x.end.getMinutes() % 5 === 0 && (!i || a[i - 1].end.getTime() === x.start.getTime()))));
  ok('…and never over your hours', Object.values(days).every(a => a.reduce((n, x) => n + x.m, 0) <= A.goalDayMins(t, a[0].start) + a.length));
  A.seasonCalSet('style', 'exams');
  ok('just the exams: no blocks', events(A.seasonIcs(A.seasonCalOf(), new Date())) === 2 && A.seasonBlocks().length === 0);
  A.seasonCalSet('style', 'blocks'); A.seasonCalSet('alert', 'before');
  ok('reminders only if asked', /VALARM/.test(A.seasonIcs(A.seasonCalOf(), new Date())));
  // what an event says: tidy, and everything the plan knows about that sitting
  { const evs = A.seasonEvents(), b0 = evs.find(e => !e.allDay && e.id.startsWith(`simeon-${g.id}-time-`)), p0 = A.seasonBlocks().find(x => x.c.id === g.id).p, ex = evs.find(e => e.id === `simeon-${g.id}-exam`);
    const qn = g.questions.filter(q => q.day === p0.day).length, steps = g.plan.length;
    ok('a block\'s notes open with what it is: which day of how many, its questions and marks', new RegExp(`^.+ of ${steps} · ${qn} question`).test(b0.notes) && / marks/.test(b0.notes.split('\n')[0]), b0.notes.split('\n')[0]);
    ok('…then what it\'s for, what to read and what you can do by the end, each where the plan has one', [p0.focus, p0.reading && 'Read: ' + p0.reading, p0.checkpoint && 'By the end: ' + p0.checkpoint].filter(Boolean).every(x => b0.notes.includes(x)));
    ok('…and the day of the exam it\'s for', /\n\n[^\n]*: [^\n]*\d/.test(b0.notes) && b0.notes.includes(new Date(A.adj(g).exam + 'T12:00:00').toLocaleDateString('en-GB', {weekday: 'long'})));
    ok('the exam\'s notes say which course and how big the plan is', ex.notes.includes(g.code) && new RegExp(`${steps} steps?, ${g.questions.length} past-paper`).test(ex.notes) && /^[A-ZÅÄÖ]/.test(ex.title));
    ok('nothing in the notes changes from day to day: no days left, nothing done so far', !/\bin \d+ days|left|done|%/.test(b0.notes + ex.notes));
    const sy = A.calSyncList().find(e => e.id === b0.id);
    ok('the file ends its notes with the link back; in Calendar the link is the event\'s own', /Open it in Simeon: file:/.test(b0.notes) && !/Open it in Simeon/.test(sy.notes) && sy.url === b0.url && b0.notes.startsWith(sy.notes));
    const mk = A.DATA().courses.find(x => x.mock && x.plan.some(p => p.day === x.mock.day) && !x.plan.some(p => p.when));
    if(mk){ const was = A.S().course; A.S().course = mk.id; const f = A.icsMake(mk, Object.assign(A.calOf(), {style: 'days'}), new Date()).replace(/\r\n /g, ''); A.S().course = was;
      ok('a mock says it\'s timed, and for how long', /Timed mock exam · \d/.test(f)); }
  }
  // versions: what a file had is remembered, so the page can say when the calendar is behind
  A.seasonCalSet('alert', 'none');
  const seqs = f => { const m = {}; f.replace(/\r\n /g, '').split('BEGIN:VEVENT').slice(1).forEach(e => { m[e.match(/UID:([^@]*)@/)[1]] = +e.match(/SEQUENCE:(\d+)/)[1]; }); return m; };
  ok('semicolons in a title are escaped', A.icsText('a; b, c') === 'a\; b\\, c');
  delete A.S().seasonCalSent;
  ok('before a first download: nothing to be out of date, and the button just downloads', A.seasonCalDiff() === null && /Download for your calendar/.test(A.seasonCalHTML()) && !/out of date/.test(A.seasonCalHTML()));
  const f1 = A.seasonIcs();
  ok('every event carries a version: 0 the first time, and when it was last changed', Object.values(seqs(f1)).every(n => n === 0) && events(f1) === (f1.match(/LAST-MODIFIED:\d{8}T\d{6}Z/g) || []).length);
  // This exam season's Add to your calendar: out in the open until the calendar has the season, not behind Edit
  ok('before the calendar has it: Add to your calendar shows without Edit', /ssCalGo[\s\S]*Add to your calendar/.test(A.seasonHTML()));
  A.seasonCalDownload();
  ok('…once it has it (a file, still current): just a little calendar with a tick, saying it\'s in', /ssCalIn[^>]*aria-label="In your calendar"/.test(A.seasonHTML()) && !/Add to your calendar/.test(A.seasonHTML()));
  const sent = A.seasonCalSent(), n1 = A.seasonEvents().length;
  ok('a download is remembered: version 1, every event in it', sent && sent.v === 1 && Object.keys(sent.ev).length === n1 && n1 === events(f1));
  ok('…and the calendar is up to date, which the page says', A.seasonCalDiff().any === false && /up to date: version 1/.test(A.seasonCalHTML()) && !/out of date/.test(A.seasonCalHTML()));
  // the plan changes: a weekday off, so some dates lose their block and the rest are resized
  const idsWas = A.seasonEvents().map(e => e.id);
  A.S().time = A.timeClean({hours: 2, off: [0, 3], at: '2026-10-20T10:00:00Z'});
  const evNow = A.seasonEvents(), idsNow = evNow.map(e => e.id), diff = A.seasonCalDiff();
  const goneN = idsWas.filter(x => !idsNow.includes(x)).length, addN = idsNow.filter(x => !idsWas.includes(x)).length;
  ok('the plan changes: the calendar is out of date, by exactly what changed', diff.any && diff.gone === goneN && goneN > 0 && diff.added === addN && diff.changed > 0, `${diff.changed} changed, ${diff.added} new, ${diff.gone} gone`);
  ok('…and This exam season shows the button again, without Edit: Calendar out of date', /ssCalGo[\s\S]*Calendar out of date/.test(A.seasonHTML()));
  ok('…the page says so, with what to do about the ones that have gone', /out of date/.test(A.seasonCalHTML()) && /no longer in the plan/.test(A.seasonCalHTML()) && /Download version 2/.test(A.seasonCalHTML()));
  const f2 = A.seasonIcs(), s2 = seqs(f2), m1 = sent.ev;
  ok('…and the next file\'s versions go up only for what changed', evNow.every(e => s2[e.id] === (m1[e.id] ? (A.seasonCalDiff() && m1[e.id][1] + (A.seasonCalSent().ev[e.id][0] === m1[e.id][0] && f1.includes(e.id) && sameEv(f1, f2, e.id) ? 0 : 1)) : 0))
     && Object.values(s2).some(n => n === 1) && Object.values(s2).some(n => n === 0));
  function sameEv(a, b, id){ const pick = f => { const e = f.replace(/\r\n /g, '').split('BEGIN:VEVENT').find(x => x.includes('UID:' + id + '@')) || ''; return e.replace(/DTSTAMP:[^\r]*|LAST-MODIFIED:[^\r]*|SEQUENCE:[^\r]*/g, ''); }; return pick(a) === pick(b); }
  A.seasonCalDownload();
  ok('downloading again: version 2, up to date once more', A.seasonCalSent().v === 2 && A.seasonCalDiff().any === false && Object.keys(A.seasonCalSent().ev).length === evNow.length);
  A.S().time = A.timeClean({hours: 2, off: [0], at: '2026-10-20T10:00:00Z'});
  // kept up to date in the Mac's Calendar: only beside an app that says it can
  ok('no Mac app: no switch, just the file', !/Keep it up to date in Calendar/.test(A.seasonCalHTML()));
  A.CALSYNC.app = true;
  ok('beside the Mac app: the switch, and the file kept for Google Calendar or Outlook', /Keep it up to date in Calendar/.test(A.seasonCalHTML()) && /Or a file/.test(A.seasonCalHTML()));
  // the app beside the page: it says it keeps a calendar, and only what goes to /calendar is counted
  const app = cal => async (u, o) => /\/calendar/.test(u) ? cal(u, o) : { ok: true, json: async () => /\/health/.test(u) ? { ok: true, calendarSync: true } : {} };
  const posts = []; globalThis.__fetch = app(async (u, o) => { posts.push({u, o, body: JSON.parse(o.body)}); return { ok: true, json: async () => ({ ok: true, added: 3, calendar: 'Simeon', account: 'iCloud' }) }; });
  await A.calSyncSend(true);
  ok('…off until it\'s turned on: nothing is sent', posts.length === 0);
  await new Promise(r => setTimeout(r, 10)); A.CALSYNC.app = true;      // any earlier knock on the app has been answered by now
  A.calSyncTurn(true); await new Promise(r => setTimeout(r, 10));
  const sentEv = posts[0] && posts[0].body.events, bl2 = A.seasonBlocks();
  ok('turned on: the whole list goes to the app, with the page\'s key', posts.length === 1 && /\/calendar$/.test(posts[0].u) && !!posts[0].o.headers['X-Simeon'] && sentEv.length === A.seasonEvents().length);
  ok('…a block as its start and end, an exam as its day', sentEv.some(e => !e.allDay && e.start === +bl2[0].start && e.end === +bl2[0].end && e.id === `simeon-${bl2[0].c.id}-time-${bl2[0].iso}`)
     && sentEv.some(e => e.allDay && e.date === A.adj(g).exam && e.id === `simeon-${g.id}-exam` && e.start === undefined));
  ok('…and the page says it\'s up to date, and where', /Your calendar is up to date/.test(A.seasonCalHTML()) && /iCloud/.test(A.seasonCalHTML()) && /Remove it from Calendar/.test(A.seasonCalHTML()));
  // Weekends and days off, pressed on Your hours: the Simeon calendar follows by itself (save → calSyncSoon)
  {
    const before = posts.length, timeWas = A.S().time, wd = new Date(bl2[0].iso + 'T12:00:00').getDay(), dow = e => new Date(e.start).getDay();
    A.timeDaysSet('off', wd); await new Promise(r => setTimeout(r, 1700));
    const ev = posts.length > before ? posts[posts.length - 1].body.events : [];
    ok('a weekday made a day off on Your hours: the calendar is sent again, with no block on that day', posts.length === before + 1 && ev.filter(e => !e.allDay).length > 0 && !ev.some(e => !e.allDay && dow(e) === wd));
    A.timeDaysSet('off', wd); A.timeDaysSet('off', 0); A.timeDaysSet('weekend', '4'); await new Promise(r => setTimeout(r, 1700));
    const ev2 = posts[posts.length - 1].body.events, mins = f => ev2.filter(e => !e.allDay && f(dow(e))).reduce((a, e) => a + (e.end - e.start) / 60000, 0);
    ok('…and the weekend\'s hours changed: the calendar has Saturday\'s blocks at the new hours', posts.length === before + 2 && mins(d => d === 6) > 0 && A.seasonEvents().length === ev2.length);
    ok('…a file instead says it\'s out of date', !!A.seasonCalSent() && A.seasonCalDiff().any === true);
    A.S().time = timeWas; await A.calSyncSend(true); posts.length = before;     // as it was, for what follows
  }
  ok('…the switch tells the app it was turned on here; a list sent by itself doesn\'t (H-10)', posts[0].body.turnOn === true);
  await A.calSyncSend();
  ok('nothing changed: nothing is sent again', posts.length === 1);
  A.S().time = A.timeClean({hours: 3, off: [0], at: '2026-10-20T10:00:00Z'}); await A.calSyncSend();
  ok('the plan changes: the new list is sent by itself', posts.length === 2 && JSON.stringify(posts[1].body.events) !== JSON.stringify(posts[0].body.events));
  ok('…without turnOn', posts[1].body.turnOn === undefined);
  { // switched off in the Mac app, and this tab hasn't heard yet: the app refuses its list, and the page follows instead of showing an error
    const was = globalThis.__fetch;
    globalThis.__fetch = app(async () => ({ ok: false, status: 409, json: async () => ({ error: 'off', why: 'off' }) }));
    A.S().time = A.timeClean({hours: 4, off: [0], at: '2026-10-20T10:00:00Z'}); await A.calSyncSend();
    ok('switched off in the app before this tab heard: refused there, and this page turns its switch off too, with no error', A.seasonCalOf().sync === false && !A.CALSYNC.err && !A.CALSYNC.busy);
    A.S().seasonCal = Object.assign(A.seasonCalOf(), {sync: true}); globalThis.__fetch = was;
    A.S().time = A.timeClean({hours: 3, off: [0], at: '2026-10-20T10:00:00Z'}); A.CALSYNC.sig = JSON.stringify(A.calSyncList()); A.CALSYNC.tried = '';
  }
  globalThis.__fetch = app(async () => ({ ok: false, json: async () => ({ error: 'no', why: 'denied' }) }));
  await A.calSyncSend(true);
  ok('macOS said no: the page says where to allow it, and offers to try again', /Privacy &amp; Security|Privacy & Security/.test(A.seasonCalHTML()) && /Try again/.test(A.seasonCalHTML()));
  A.calSyncTurn(false); posts.length = 0; globalThis.__fetch = app(async (u, o) => { posts.push(u); return { ok: true, json: async () => ({}) }; });
  A.S().time = A.timeClean({hours: 2, off: [0], at: '2026-10-20T10:00:00Z'}); await A.calSyncSend();
  ok('turned off: nothing more is sent', posts.length === 0 && A.seasonCalOf().sync === false);
  // turned on in another browser (or the app's window): the app says it keeps one, and this page follows, either way
  ok('the app keeps a Simeon calendar this browser never heard of: the page follows, and says it\'s in', A.calSyncFollow({ok: true, calendarSync: true, calendarOn: true}) && A.seasonCalOf().sync === true
     && /ssCalIn/.test(A.seasonHTML()) && /Your calendar is up to date|Updating your calendar/.test(A.seasonCalHTML()));
  ok('…stopped elsewhere: this page stops too', A.calSyncFollow({ok: true, calendarSync: true, calendarOn: false}) && A.seasonCalOf().sync === false);
  ok('…an app from before this, that doesn\'t say: nothing changes', !A.calSyncFollow({ok: true, calendarSync: true}) && A.seasonCalOf().sync === false);
  A.CALSYNC.err = 'x'; ok('…nor while there\'s an error to show', !A.calSyncFollow({ok: true, calendarSync: true, calendarOn: true})); A.CALSYNC.err = '';
  await new Promise(r => setTimeout(r, 1700)); posts.length = 0;
  A.CALSYNC.app = false; delete globalThis.__fetch; delete A.S().seasonCalSent;
  delete A.S().seasonCal;
  ok('a time-of-day plan keeps its own card', (() => { const w = A.DATA().courses.find(x => x.plan.some(p => p.when)); if(!w) return true; const was = A.S().course; A.S().course = w.id; const r = !/This exam season/.test(A.calCard()); A.S().course = was; return r; })());
  delete A.S().time; out();
  ok('out of the schedule again: the plan\'s file is exactly as before', plainOf() === before && A.calOf().len === 'day');
} else console.log('  SKIP  fewer than two plans dated by day in this copy: Your time\'s calendar blocks aren\'t checked');

console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
})();
