// Backups to the Mac app, the page's half: a stand-in app on /health and /backup, and the
// page run twice — once as a browser whose data was cleared, once as one with its own.
// Its checks name BE502's questions, so it runs on the page tests/app_fixture.py builds (today's src/
// with BE401, BE502, BE601 and BE601 W from git), not on this Mac's own Simeon.html.
require('./sandbox');   // SIMEON_DATA_DIR in a temp folder: no build here touches the real Simeon folder
require('./clock').pinDay(14);   // whatever the date, an afternoon: never late evening, across midnight or a clock change (M-4)
const fs = require('fs');
const page = process.env.SIMEON_HTML || require('child_process').execFileSync('python3', [require('path').join(__dirname, 'app_fixture.py')], {encoding: 'utf8'}).trim();
const html = fs.readFileSync(page, 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };
const sleep = ms => new Promise(r => setTimeout(r, ms));
let sayYes = true;
let appPrefs = null;
const prefPosts = [];
const dels = [];
let appMarks = [];                              // marks saved from a chat with Claude, waiting in the app (ChatMarks)
const marksDone = [];
let appAsk = null;                              // Put back… pressed in the app's Settings: {day, at}
const askDone = [];
const dayCopies = {};                           // the app's copy for each day

let appUp = true;                               // whether the Simeon app is open and answering
let fetches = 0;                                // requests the page made (the app's look out of sight makes none)
let booted = 0;                                 // which boot is the latest: an earlier page's timers don't count against it
function boot(saved, appBackup, win){
  const me = ++booted;
  const store = {}; if(saved) store[saved.key] = JSON.stringify(saved.state);
  const posts = [];
  // the app's copy: what it was given last, and when
  const kept = { state: appBackup ? JSON.parse(JSON.stringify(appBackup)) : null, at: appBackup ? '2026-10-02T12:20:00Z' : null };
  const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
    classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){},
    setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null });
  const els = {};
  const env = {
    document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
      querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
    window: Object.assign({ scrollTo(){}, addEventListener(){}, postMessage(){} }, win || {}),
    location: { protocol:'file:', href:'file:///x/Simeon.html', hostname:'', hash:'', reload(){} },
    history: { pushState(){}, replaceState(){} },
    localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
    confirm: () => sayYes, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){},
    setInterval: () => 0,
    fetch: async (url, o) => {
      if(me === booted) fetches++;
      const reply = (status, body) => ({ ok: status < 300, status, json: async () => body });
      if(!/127\.0\.0\.1:8765/.test(url)) throw new Error('no network in the test: ' + url);
      if(!appUp) throw new Error('the app is shut');
      if(/\/health/.test(url)) return reply(200, { ok:true, ask:false, reminders:false, backup:true, prefs:true, marks: appMarks.length > 0 });
      if(/\/marks/.test(url) && o && o.method === 'POST'){ const d = JSON.parse(o.body).done; marksDone.push(...d); appMarks = appMarks.filter(m => d.indexOf(m.id) < 0); return reply(200, { ok:true }); }
      if(/\/marks/.test(url)) return reply(200, { marks: JSON.parse(JSON.stringify(appMarks)) });
      if(/\/prefs/.test(url) && o && o.method === 'POST'){ prefPosts.push(JSON.parse(o.body)); return reply(200, { ok:true }); }
      if(/\/prefs/.test(url)) return reply(200, appPrefs || { at: 0 });
      if(/\/backup\/asked/.test(url)){ askDone.push(JSON.parse(o.body)); appAsk = null; return reply(200, { ok:true }); }
      if(/\/backup\/ask/.test(url)) return reply(200, appAsk || {});
      { const m = /\/backup\?key=[a-z0-9_]+&day=(\d{4}-\d{2}-\d{2})/.exec(url);
        if(m) return dayCopies[m[1]] ? reply(200, { ok:true, at:m[1] + 'T23:00:00Z', state: JSON.parse(JSON.stringify(dayCopies[m[1]])) }) : reply(404, { none:true }); }
      if(/\/backup/.test(url) && (!o || o.method !== 'POST'))
        return kept.state ? reply(200, { ok:true, at:kept.at, state: JSON.parse(JSON.stringify(kept.state)) }) : reply(404, { none:true });
      if(/\/delete/.test(url)){ dels.push(JSON.parse(o.body).id); return reply(200, { ok:true }); }
      if(/\/backup/.test(url)){ const b = JSON.parse(o.body); posts.push(b); kept.state = b.state; kept.at = new Date(Date.now() + posts.length).toISOString(); return reply(200, { ok:true, at:kept.at }); }
      return reply(404, {});
    },
  };
  const names = Object.keys(env);
  const A = new Function(...names, js + `
    return { S: () => S, backupAskedByApp, timeOf, calSyncList, BACKUP, HEALTH, KEY, vHome, banners, backupRestore, backupTake, backupTick, backupSend, eraseAll, planDelete, chatMarksTake, vQ, ctx: () => ctx, DATA: () => DATA, save, progressCount, C, CS,
             vSettings, todaySummary, homeHello, todayStrip, youRing, streakOf, streakLetOff, ap, apSet, apSync, waitingText, streakLine, remTitle, motiPool, themeNow, AP_SYNC, apCard, adj, isoNow, setGated: g => { gated = g; } };`)(...names.map(n => env[n]));
  return { A, store, posts, kept };
}

(async () => {
  const key = 'simeon_v1';
  const backup = { course:'be502', theme:'light', courses:{ be502:{ results:{
    'q1':{ done:true, hit:3, tot:4, at:'2026-10-01T10:00:00Z' }, 'q2':{ done:true, hit:1, tot:2, at:'2026-10-01T10:05:00Z' } } } } };

  console.log('A browser whose data was cleared, with a copy in the app:');
  let { A, posts, kept } = boot(null, backup);
  // marked something here before the app answered
  { const C0 = A.S().courses; C0.be502 = C0.be502 || {}; C0.be502.results = C0.be502.results || {};
    C0.be502.results['q3'] = { done:true, hit:2, tot:2, at:'2026-10-02T13:00:00Z' }; }
  await sleep(900);
  ok('it notices it opened with nothing saved', A.HEALTH.loaded === false);
  const R = A.S().courses.be502.results;
  ok('the app\'s copy comes back by itself, nothing to press', R.q1 && R.q2 && R.q1.hit === 3);
  ok('…keeping what was marked here meanwhile', R.q3 && R.q3.done);
  ok('…and the settings too (the theme here)', A.S().theme === 'light');
  ok('no Welcome back to answer on the plan picker', !/Welcome back/.test(A.vHome()));
  await sleep(2400);
  ok('then it keeps the app up to date, with everything merged', posts.length >= 1 && A.progressCount(posts[posts.length - 1].state) === 3 && posts[posts.length - 1].key === key);
  ok('…and the empty copy was never sent', posts.every(p => A.progressCount(p.state) >= 2));
  const sent = posts.length;
  A.save(); await sleep(2400);
  ok('a save with nothing new writes nothing', posts.length === sent, String(posts.length - sent));
  A.BACKUP.round = 0; A.backupTick(); await sleep(100);
  ok('the round every two minutes writes nothing either, when nothing changed', posts.length === sent);
  kept.state.courses.be502.results.q4 = { done:true, hit:1, tot:1, at:'2026-10-03T09:00:00Z' }; kept.at = '2026-10-03T09:00:01Z';
  A.BACKUP.round = 0; A.backupTick(); await sleep(100);
  ok('…but brings in what another browser gave the app', A.S().courses.be502.results.q4 && A.S().courses.be502.results.q4.done);
  ok('…and gives the app back the two together', A.progressCount(kept.state) === 4, String(A.progressCount(kept.state)));
  A.BACKUP.round = Date.now(); const before = posts.length; A.backupTick(); await sleep(100);
  ok('…and not again before two minutes are up', posts.length === before);
  // Put back… in the app's Settings: a day's copy, put back here, merged, and said done
  dayCopies['2026-10-01'] = { courses:{ be502:{ results:{ q9:{ done:true, hit:2, tot:3, at:'2026-10-01T09:00:00Z' }, q1:{ done:true, hit:0, tot:4, at:'2026-09-30T09:00:00Z' } } } } };
  appAsk = { day:'2026-10-01', at: 77 };
  await A.backupAskedByApp();
  ok('a day asked for in the app is put back here', A.S().courses.be502.results.q9 && A.S().courses.be502.results.q9.done);
  ok('…anything newer here kept', A.S().courses.be502.results.q1.hit === 3);
  ok('…and the app told it\'s done, so no other page does it again', askDone.length === 1 && askDone[0].at === 77 && askDone[0].ok === true && appAsk === null);
  await A.backupAskedByApp();
  ok('with nothing asked, nothing happens', askDone.length === 1);

  console.log('\nErase all progress:');
  A.eraseAll(); await sleep(300);
  ok('the browser starts again', A.progressCount(A.S()) === 0);
  ok('…and so does the app\'s copy, without taking its old one back in', A.progressCount(kept.state) === 0 && A.progressCount(A.S()) === 0);

  console.log('\nThe app opened after the page:');
  appUp = false;
  ({ A, posts, kept } = boot({ key, state: { course:'be502', courses:{ be502:{ results:{ q7:{ done:true, hit:1, tot:1, at:'2026-10-04T10:00:00Z' } } } } } }, backup));
  await sleep(900);
  ok('with the app shut, the page carries on by itself', !A.BACKUP.app && A.S().courses.be502.results.q7.done);
  appUp = true; A.backupTick(); await sleep(300);
  ok('it\'s found on the next look, half a minute later at most', A.BACKUP.app && A.BACKUP.ready);
  ok('…and the two catch up at once: each has the other\'s', A.progressCount(A.S()) === 3 && A.progressCount(kept.state) === 3, `${A.progressCount(A.S())} ${A.progressCount(kept.state)}`);
  appUp = false; A.S().courses.be502.results.q8 = { done:true, hit:1, tot:1, at:'2026-10-04T11:00:00Z' }; await A.backupSend();
  ok('the app quits: the page notices, and keeps the mark itself', !A.BACKUP.app && A.S().courses.be502.results.q8.done);
  appUp = true; A.backupTick(); await sleep(300);
  ok('…and the app gets it when it\'s back', A.progressCount(kept.state) === 4, String(A.progressCount(kept.state)));

  console.log('\nA browser with its own progress:');
  ({ A, posts } = boot({ key, state: { course:'be502', courses:{ be502:{ results:{ q9:{ done:true, hit:1, tot:1 } } } } } }, backup));
  await sleep(900);
  ok('it had progress when it opened, so it is the one kept', A.HEALTH.loaded === true && A.S().courses.be502.results.q9.done);
  ok('…and it\'s backed up straight away', posts.length === 1);
  ok('another browser\'s backup (q1, q2) is merged in first: the backup has both', A.progressCount(posts[0].state) === 3,
     String(A.progressCount(posts[0].state)));
  ok('…and so does this browser', A.progressCount(A.S()) === 3 && A.S().courses.be502.results.q9.done);
  const sheet = at => ({ opts: { pages: 1 }, sheet: { at, sections: [{ h: at, items: [] }] } });
  A.S().courses.be502.cheat = sheet('2026-10-10T08:00:00Z');
  ok('another browser\'s newer cheat sheet is taken', A.backupTake({ courses: { be502: { cheat: sheet('2026-10-12T08:00:00Z') } } })
     && A.S().courses.be502.cheat.sheet.at === '2026-10-12T08:00:00Z');
  ok('…and an older one isn\'t', !A.backupTake({ courses: { be502: { cheat: sheet('2026-10-01T08:00:00Z') } } })
     && A.S().courses.be502.cheat.sheet.at === '2026-10-12T08:00:00Z');
  // the rest of the settings: each the newer side's, between browsers through the app's copy
  {
    const later = Date.now() + 60e3;
    A.S().sideMin = false; A.save();
    A.S().sideMin = true; A.save();
    ok('a setting changed here is stamped with when', (A.S().setAt || {}).sideMin > 0);
    ok('another browser\'s newer setting is taken (the calendar turned on there)', A.backupTake({ courses: {}, seasonCal: { style: 'blocks', sync: true }, setAt: { seasonCal: later } })
       && A.S().seasonCal.sync === true);
    ok('…and an older one isn\'t', !A.backupTake({ courses: {}, sideMin: false, setAt: { sideMin: 1 } }) && A.S().sideMin === true);
    ok('a setting this browser has never had is filled in from the other, even with no times', (delete A.S().mini, A.backupTake({ courses: {}, mini: { side: 'left', place: 0.3 } })) && A.S().mini.side === 'left');
    ok('a plan\'s own (its calendar) is the newer side\'s too', A.backupTake({ courses: { be502: { cal: { len: 'day', time: '07:30' }, setAt: { cal: later } } } })
       && A.S().courses.be502.cal.time === '07:30');
    ok('…and what came in isn\'t stamped as changed here, so it doesn\'t bounce back as newer', (A.save(), (A.S().setAt || {}).seasonCal === later && A.S().courses.be502.setAt.cal === later));
    ok('a copy from before this, with no times, changes nothing already set here', !A.backupTake({ courses: {}, sideMin: false }) && A.S().sideMin === true);
  }
  A.save(); A.save(); A.save(); await sleep(2400);
  ok('a burst of saves is one backup, two seconds after the last', posts.length === 2, String(posts.length));
  if(A.C()){
    ok('Settings, under This plan, can delete it', /planDelete\('be502'\)/.test(A.vSettings()));
    sayYes = false; await A.planDelete('be502');
    ok('…but not without the student saying yes', dels.length === 0 && A.S().courses.be502);
    sayYes = true; await A.planDelete('be502');
    ok('said yes, the Mac app is asked to delete it, and its progress here goes too', dels.join() === 'be502' && !A.S().courses.be502);
    A.DATA().courses = A.DATA().courses.filter(c => c.id !== 'be502');      // the page, opened again without it
    A.backupTake({ courses: { be502: { results: { q1: { done:true, hit:1, tot:1, at:'2026-10-12T09:00:00Z' } } } } });
    ok('…and another browser\'s or the phone\'s copy of it doesn\'t bring it back', !A.S().courses.be502);
  }
  if(A.C()) ok('Settings says the app keeps it too, with a way to restore', /Kept by the Simeon app too/.test(A.vSettings()) && /backupAsk\(\)/.test(A.vSettings()));

  console.log('\nToday, for the Mac app and the plan picker:');
  ({ A, posts } = boot(null, null));
  await sleep(900);
  const all = A.DATA().courses;
  if(all.length){
    const soon = new Date(); soon.setDate(soon.getDate() + 10);
    const later = new Date(); later.setDate(later.getDate() + 3);
    const iso = d => d.toISOString().slice(0, 10);
    all.forEach((c, i) => { A.S().course = c.id; A.adj(c).exam = i === 0 ? iso(soon) : i === 1 ? iso(later) : '2020-01-01'; });
    const t = A.todaySummary();
    ok('only plans with the exam still to come, nearest first', t.plans.map(p => p.id).join() === (all.length > 1 ? [all[1].id, all[0].id] : [all[0].id]).join(),
       t.plans.map(p => p.id).join());
    ok('…each with the day it is on and how much of it is done', t.plans.every(p => p.today.day >= 1 && p.today.done <= p.today.total) && t.date === A.isoNow());
    all.forEach(c => { A.adj(c).exam = '2020-01-01'; });
    ok('with no exam coming up, no widgets, and Simeon says so', A.todaySummary().plans.length === 0 && A.todayStrip() === ''
       && /No exams in the next two months/.test(A.homeHello()));
    A.save(); await sleep(2400);
    ok('it goes to the app with the backup', posts.length > 0 && posts[posts.length - 1].today && Array.isArray(posts[posts.length - 1].today.plans));
  }

  console.log('\nThe streak (as the Mac app counts it):');
  const sk = (o, n, t) => { const k = A.streakOf(o, '2026-10-13'); return k.days === n && k.today === t; };
  ok('days in a row with a question marked', sk({'2026-10-13':2, '2026-10-12':1, '2026-10-11':4}, 3, true));
  ok('today not yet studied leaves it going', sk({'2026-10-12':1, '2026-10-11':4}, 2, false));
  const span = (from, n) => { const o = {}; for(let i = 0; i < n; i++){ const d = new Date(from + 'T12:00:00'); d.setDate(d.getDate() + i); o[d.toISOString().slice(0, 10)] = 1; } return o; };
  ok('a missed day with no freeze ends it', sk({'2026-10-13':1, '2026-10-11':1, '2026-10-10':1}, 1, true) && sk({'2026-10-11':1, '2026-10-10':1}, 0, false));
  { const k = A.streakOf(Object.assign(span('2026-10-03', 7), {'2026-10-11':1, '2026-10-12':1, '2026-10-13':1}), '2026-10-13');
    ok('a freeze for every 7 days studied, and a missed day uses it', k.days === 10 && k.held === 0 && k.frozen.join() === '2026-10-10', JSON.stringify(k)); }
  ok('two held at most', A.streakOf(span('2026-09-23', 21), '2026-10-13').held === 2);
  { const k = A.streakOf(Object.assign(span('2026-09-20', 14), {'2026-10-05':1, '2026-10-07':1, '2026-10-13':1}), '2026-10-13');
    ok('…and with none left, the next missed day ends it', k.days === 1 && k.frozen.length === 2, JSON.stringify(k)); }
  ok('a day off in your time never breaks it, and costs no freeze', (k => k.days === 3 && k.frozen.length === 0)(A.streakOf({'2026-10-13':1, '2026-10-11':1, '2026-10-10':1}, '2026-10-13', {off: [1]})));
  ok('the days the old rule let off are kept as given freezes', A.streakLetOff({'2026-10-13':1, '2026-10-11':1, '2026-10-10':1}, '2026-10-13').join() === '2026-10-12'
     && A.streakOf({'2026-10-13':1, '2026-10-11':1, '2026-10-10':1}, '2026-10-13', {grant: ['2026-10-12']}).days === 3);
  console.log('\nHow Simeon looks, and the Mac app:');
  ({ A, posts } = boot(null, null));
  await sleep(900);
  ok('the app is found to share them with', A.AP_SYNC.app === true);
  ok('to start with: orange, Simeon\'s font, normal size, kind', JSON.stringify([A.ap().accent, A.ap().font, A.ap().size, A.ap().voice]) === '["orange","simeon","m","kind"]');
  if(A.C()){
    A.apSet('accent', 'blue');
    await sleep(50);
    ok('changed here, it goes to the app, as the newest', prefPosts.length && prefPosts[prefPosts.length - 1].accent === 'blue' && prefPosts[prefPosts.length - 1].at > 0);
    appPrefs = { theme: 'midnight', accent: 'green', font: 'easy', size: 'l', space: 'relaxed', voice: 'cheeky', at: Date.now() + 60000 };
    await A.apSync();
    ok('changed in the app since, the page takes the app\'s', A.ap().accent === 'green' && A.ap().font === 'easy' && A.themeNow() === 'midnight' && A.ap().voice === 'cheeky');
    appPrefs = { accent: 'pink', at: 5 }; const n = prefPosts.length;
    await A.apSync();
    ok('…but not an older copy: the page\'s goes back instead', A.ap().accent === 'green' && prefPosts.length === n + 1);
    ok('Settings has it all: theme, accent, font, size, spacing and voice',
       ['Appearance', 'Accent', 'Easy to read', 'Line spacing', 'Cheeky'].every(w => A.apCard().indexOf(w) >= 0));
    // cheeky
    ok('cheeky, the hello teases', /very patient/.test(A.waitingText(['Macro'], 1)) && /I'm not counting/.test(A.waitingText(['A', 'B'], 3)));
    ok('…the streak too', /flame goes out/.test(A.streakLine({days: 3, today: false})));
    ok('…and reminders, a different line each hour', A.remTitle({code: 'BE401'}, 0) !== A.remTitle({code: 'BE401'}, 36e5) && /BE401/.test(A.remTitle({code: 'BE401'}, 0)));
    ok('…and his notes get a few of his own', A.motiPool().some(l => /acorns for less/.test(l)));
    A.apSet('voice', 'kind');
    ok('kind, as before', A.waitingText(['Macro'], 1) === 'Your plan is waiting for you.' && A.remTitle({code: 'BE401'}, 0) === 'Time to study BE401'
       && !A.motiPool().some(l => /acorns for less/.test(l)));
    // the home screen's widgets
    const all = A.DATA().courses, iso = d => d.toISOString().slice(0, 10), soon = new Date(); soon.setDate(soon.getDate() + 5);
    all.forEach(c => { A.S().course = c.id; A.adj(c).exam = iso(soon); });
    const first = A.todaySummary().layout;
    ok('the widgets: each plan with an exam coming up, your time today, and no streak (it\'s on your picture)', first.indexOf('streak') < 0 && first.filter(x => x !== 'goal').length === all.length);
    ok('the strip is one thing to do: the nearest exam, with Continue', (t => t.includes("openDay('" + first[0] + "',") && (t.match(/tdStripGo/g) || []).length === 1)(A.todayStrip()));
    ok('the home screen draws no streak widget: the streak is on your picture', !/tdStreak|No streak yet/.test(A.todayStrip())
       && !/Your streak/.test(A.apCard()));
    const later = new Date(); later.setDate(later.getDate() + 3);
    A.S().course = first[1]; A.adj(all.find(c => c.id === first[1])).exam = iso(later);
    const moved = A.todaySummary().layout;
    ok('an exam moving nearer takes the strip with it, and the layout the apps follow', moved[0] === first[1] && A.todayStrip().includes("openDay('" + first[1] + "',"));
    A.S().home = {hide: [all[0].id], order: [all[all.length - 1].id]};
    ok('an order or a hidden plan saved by an older copy changes nothing', A.todaySummary().plans.some(p => p.id === all[0].id) && A.todaySummary().layout[0] === moved[0]);
    ok('Settings has no plans to order or hide under How Simeon looks', !/Move up|Home screen/.test(A.apCard()));
  }

  console.log('\nMarks saved from a chat with Claude (save_mark), waiting in the app:');
  {
    appMarks = [];
    const c = boot(null, null).A.DATA().courses.find(x => (x.questions || []).some(q => q.points.length >= 2));
    await sleep(900); marksDone.length = 0;
    const q = c.questions.find(x => x.points.length >= 2), q2 = c.questions.find(x => x !== q && x.points.length >= 1);
    const saved = { course: c.id, courses: { [c.id]: { results: { [q2.id]: { done:true, hits: q2.points.map(() => true), hit: q2.points.length,
                    tot: q2.points.length, at: '2030-01-01T00:00:00.000Z' } } } } };
    appMarks = [
      { id:'m-1', plan:c.id, q:q.id, hits:q.points.map((_, i) => i === 0), at:'2026-10-21T10:00:00.000Z', via:'Claude', answer:'my working' },
      { id:'m-2', plan:c.id, q:q2.id, hits:q2.points.map(() => false), at:'2026-10-21T10:01:00.000Z', via:'Claude' },  // older than the page's
      { id:'m-3', plan:c.id, q:q.id, hits:[true], at:new Date().toISOString(), via:'Claude' },                         // the wrong number of points
      { id:'m-4', plan:'nosuchplan', q:'x', hits:[true], at:new Date().toISOString(), via:'Claude' },                 // a plan this page hasn't got (yet)
      { id:'m-5', plan:'nosuchplan', q:'x', hits:[true], at:new Date(Date.now() - 40 * 864e5).toISOString(), via:'Claude' },   // …waiting over a month
      { id:'m-6', plan:c.id, q:q.id, hits:'yes', at:new Date().toISOString(), via:'Claude' },                         // never a mark
      { id:'m-7', plan:'gonePlan', q:'x', hits:[true], at:new Date().toISOString(), via:'Claude' },                  // a plan deleted here
    ];
    saved.gone = ['gonePlan'];
    let A;
    ({ A } = boot({ key: 'simeon_v1', state: saved }, null));
    await sleep(900);
    const R = A.S().courses[c.id].results;
    ok('the page takes them as it opens: the mark is in its progress', R[q.id] && R[q.id].done && R[q.id].hit === 1 && R[q.id].tot === q.points.length
       && R[q.id].hits[0] === true && R[q.id].via === 'Claude' && R[q.id].typed === 'my working', JSON.stringify(R[q.id]));
    ok('…a newer mark made on the page wins', R[q2.id].hit === q2.points.length);
    ok('…one that doesn\'t fit the question, or a plan that isn\'t here, is left out', R[q.id].hits.length === q.points.length && !A.S().courses.nosuchplan);
    ok('…and the app is told it took the ones it merged, so they don\'t come back', ['m-1', 'm-2'].every(id => marksDone.indexOf(id) >= 0));
    ok('…and lets go of one that can never be a mark, one for a plan deleted here, and one waiting over a month', ['m-5', 'm-6', 'm-7'].every(id => marksDone.indexOf(id) >= 0));
    ok('…but one that doesn\'t fit this page, or for a plan it hasn\'t got yet, stays in the app for a page that has it (H-7)',
       marksDone.indexOf('m-3') < 0 && marksDone.indexOf('m-4') < 0 && appMarks.map(m => m.id).join() === 'm-3,m-4', appMarks.map(m => m.id).join());
    A.S().course = c.id; A.S().mode = 'learn'; A.ctx().id = q.id;
    ok('the question says where it was marked', /marked in Claude/.test(A.vQ()));
  }

  console.log('\nWith nothing backed up yet:');
  ({ A, posts } = boot(null, null));
  await sleep(900);
  ok('a browser with no copy in the app just starts', A.BACKUP.ready && A.progressCount(A.S()) === 0);

  console.log('\nThe Simeon app\'s own look at the page, out of sight (PageSummary.swift):');
  {
    const said = [];
    const win = { __simeonSummaryOnly: true, __simeonSummaryState: true, webkit: { messageHandlers: { simeonSummary: { postMessage: m => said.push(m) } } } };
    const c0 = A.DATA().courses[0], q0 = c0.questions[0];
    const mine = { course: c0.id, courses: { [c0.id]: { results: { [q0.id]: { done:true, hit:1, tot:1, at: new Date().toISOString() } } } } };
    fetches = 0;
    let B;
    ({ A: B, posts } = boot({ key: 'simeon_v1', state: mine }, mine, win));
    await sleep(900);
    const t = said.length === 1 && said[0] ? JSON.parse(said[0]) : null;
    ok('it hands the app the home screen\'s summary, once', !!t && Array.isArray(t.plans) && typeof t.date === 'string', String(said.length));
    ok('…with every plan the page has, a new one too', !!t && Array.isArray(t.order) && t.order.length === B.DATA().courses.length);
    ok('…worked out from the progress it was given', !!t && Object.keys(t.dates).length >= 1);
    ok('…and when the page was made, for the app to tell an older tab\'s from it', !!t && typeof t.built === 'number');
    ok('it asks nothing of the app and sends nothing anywhere', fetches === 0 && posts.length === 0, String(fetches));
    // kept up to date in Calendar, and hours moved on the app's home screen since: taken, and the calendar's list goes too
    said.length = 0;
    const timed = Object.assign({}, mine, { time: { hours: 2, weekend: null, off: [], at: '2026-11-01T10:00:00.000Z' }, timeShareAt: 1000, seasonCal: { style: 'blocks', time: '18:00', alert: 'none', sync: true } });
    const winT = Object.assign({}, win, { __simeonTimeShare: { at: Date.now(), hours: 5, own: {} } });
    ({ A: B } = boot({ key: 'simeon_v1', state: timed }, timed, winT));
    await sleep(900);
    const tt = said.length === 1 && said[0] ? JSON.parse(said[0]) : null, blk = tt && tt.calendarSync ? tt.calendarSync.events.filter(e => !e.allDay) : [];
    ok('hours moved on the app\'s home screen are taken, with no tab open', !!tt && B.timeOf().hours === 5);
    ok('…and, kept up to date in Calendar, the calendar\'s list comes too, at the new hours', blk.length > 0 && JSON.stringify(blk.map(e => [e.start, e.end])) === JSON.stringify(B.calSyncList().filter(e => !e.allDay).map(e => [e.start, e.end])));
    said.length = 0;
    ({ A: B } = boot(null, null, win));
    await sleep(300);
    ok('progress it was given that didn\'t load: nothing, never an empty home screen', said.length === 1 && said[0] === '');
    fetches = 0;
    ({ A: B } = boot(null, null, { webkit: win.webkit }));
    await sleep(300);
    ok('an ordinary page never does this', said.length === 1);
  }

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})();
