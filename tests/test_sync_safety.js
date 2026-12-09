// Ways a student could lose work through import, export, restore and sync, each checked on a page built from today's src/
// with the example plan (src/subjects/_template), so it runs on any copy:
//   - Export progress leaves out the phone link's key and the recovery code; Import progress checks the file, asks, merges
//     (anything newer here kept), keeps this browser's link and code, and can be undone
//   - Restore… (and Put a day back) keeps chats, cheat sheets, the Desk, the phone link and the recovery code made since
//   - the recovery code's box keeps this Mac's plans when a page comes up without them, and drops a plan deleted here
//   - ticks and highlights: an untick or a deleted highlight stays so after a sync, and an edited highlight isn't doubled
//   - a save the browser refused once is tried again later
// SIMEON_HTML=<page> runs it on another page (one built from an older src/, to see the checks fail there).
const fs = require('fs'), os = require('os'), path = require('path'), { execFileSync } = require('child_process');
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const pagePath = process.env.SIMEON_HTML || (() => {
  const out = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-sync-')), 'Simeon.html');
  execFileSync('python3', [path.join(__dirname, '..', 'src', 'build_app.py'), '--subjects', '_template', '--out', out], { stdio: 'ignore' });
  return out;
})();
const js = fs.readFileSync(pagePath, 'utf8').match(/<script>\n([\s\S]*)<\/script>/)[1];

(async () => {
  process.env.SIMEON_BOX_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-box-'));
  const box = await import(path.join(__dirname, '..', 'api', 'box.js'));

  function boot(store, o = {}){
    const els = {}, said = { confirm: [], toast: [] }, blobs = [];
    const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
      classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){}, click(){},
      setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null });
    const U = class extends URL {}; U.createObjectURL = () => 'blob:x';
    const env = {
      document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
        querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, removeEventListener(){}, createElement: () => mk('x') },
      window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
      location: { protocol:'file:', href:'file:///x/Simeon.html', pathname:'/x/Simeon.html', hostname:'', hash:'', reload(){} },
      history: { pushState(){}, replaceState(){} }, navigator: { onLine: true },
      localStorage: { getItem: k => k in store ? store[k] : null,
        setItem: (k, v) => { if(o.full && o.full()) throw new Error('QuotaExceededError: the quota has been exceeded'); store[k] = v; },
        removeItem: k => { delete store[k]; } },
      confirm: m => { said.confirm.push(m); return o.yes ? o.yes() : true; }, alert(){},
      requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0, clearTimeout(){},
      Blob: class extends Blob { constructor(parts, o){ super(parts, o); if(o && o.type === 'application/json') blobs.push(parts.join('')); } }, URL: U,
      FileReader: class { readAsText(f){ this.onload({ target: { result: f.text } }); } },
      fetch: async (url, opt = {}) => {
        if(/\/api\/box/.test(url))
          return box[opt.method || 'GET'](new Request('https://getsimeon.com/api/box?' + url.split('?')[1], { method: opt.method || 'GET', headers: opt.headers, body: opt.body }));
        throw new Error('no network in the test: ' + url);
      },
    };
    const names = Object.keys(env);
    const A = new Function(...names, js + `
      return { S: () => S, DATA, CS, C, save, HEALTH, KEY, progressOut, progressMerge, backupRestore, expJSON, impJSON,
               importUndo: typeof importUndo === 'function' ? importUndo : null, REC, recStart, recSync, LINK, linkSync, unseal };`)(...names.map(n => env[n]));
    A.said = said; A.blobs = blobs; A.toastText = () => (els.toast || {}).textContent || '';
    A.importFile = (text, lastModified) => A.impJSON({ files: [{ text, lastModified }], value: '' });
    return A;
  }
  const clone = x => JSON.parse(JSON.stringify(x));

  // ---------------------------------------------------------------- export and import
  console.log('Export progress:');
  let store = {};
  let A = boot(store);
  const c = A.DATA.courses[0];
  ok('(the example plan is in the page)', !!c && c.questions.length >= 2);
  const [q1, q2] = c.questions;
  A.S().course = c.id;
  A.S().phone = { id: 'P'.repeat(22), key: 'phone-key', plans: '', at: 0 };
  A.S().recover = { code: 'ABCDEFGHJKLMNPQRSTUVWXYZ', id: 'rec-id', key: 'rec-key', dev: 'dev-here', plans: '', at: 0 };
  A.S().me = { n: 'Me' };
  A.CS().results[q1.id] = { done: true, hit: 3, tot: 4, at: '2026-12-05T10:00:00.000Z' };
  A.save();
  A.expJSON();
  const file = JSON.parse(A.blobs[A.blobs.length - 1] || '{}');
  ok('the file has the progress', !!(file.courses && file.courses[c.id] && file.courses[c.id].results[q1.id]));
  ok('…but not the phone link\'s key', !('phone' in file), JSON.stringify(file.phone));
  ok('…nor the recovery code', !('recover' in file), JSON.stringify(file.recover));
  ok('…nor the phone\'s name and photo, nor which browser this is', !('me' in file) && !('browser' in file));

  console.log('Import progress, a file that isn\'t a Simeon progress file:');
  for(const bad of ['{}', 'null', '[]', '3', '{"cards":[1]}', 'not json']){
    A.said.confirm.length = 0;
    A.importFile(bad, Date.parse('2026-12-01T10:00:00Z'));
    ok(`${bad}: nothing changes`, !!(A.S().courses[c.id] && A.S().courses[c.id].results[q1.id]) && A.S().recover && A.S().recover.code === 'ABCDEFGHJKLMNPQRSTUVWXYZ',
       Object.keys(A.S().courses).join(','));
  }
  ok('…and it says so', /isn't a Simeon progress file/.test(A.toastText()), A.toastText());

  console.log('Import progress, last week\'s file:');
  const older = clone(file);
  older.courses[c.id].results[q1.id] = { done: true, hit: 1, tot: 4, at: '2026-11-28T10:00:00.000Z' };      // older than the mark here
  older.courses[c.id].results[q2.id] = { done: true, hit: 2, tot: 2, at: '2026-11-28T11:00:00.000Z' };      // not here at all
  older.phone = { id: 'X'.repeat(22), key: 'someone-elses' };                                                // an export from before
  older.recover = { code: 'ZZZZZZZZZZZZZZZZZZZZZZZZ', id: 'other', key: 'other', dev: 'dev-other' };
  let yes = false;
  A = (() => { const s2 = store; const B = boot(s2, { yes: () => yes }); return B; })();
  A.S().course = c.id;
  A.importFile(JSON.stringify(older), Date.parse('2026-11-28T12:00:00Z'));
  ok('it asks first', A.said.confirm.length === 1, A.said.confirm.length);
  ok('…saying what it brings in, and that what\'s here is kept', /2 things/.test(A.said.confirm[0] || '') && /kept/.test(A.said.confirm[0] || ''), A.said.confirm[0]);
  ok('no: nothing changes', !A.S().courses[c.id].results[q2.id]);
  yes = true;
  A.importFile(JSON.stringify(older), Date.parse('2026-11-28T12:00:00Z'));
  const R = A.S().courses[c.id].results;
  ok('yes: the mark made here since is kept', R[q1.id] && R[q1.id].at === '2026-12-05T10:00:00.000Z', JSON.stringify(R[q1.id]));
  ok('…and the file\'s other marks come in', R[q2.id] && R[q2.id].done === true);
  ok('this browser\'s recovery code stays its own', A.S().recover && A.S().recover.code === 'ABCDEFGHJKLMNPQRSTUVWXYZ' && A.S().recover.dev === 'dev-here', JSON.stringify(A.S().recover));
  ok('…and so does its phone link', A.S().phone && A.S().phone.id === 'P'.repeat(22), JSON.stringify(A.S().phone));
  ok('it is saved', JSON.parse(store[A.KEY]).courses[c.id].results[q2.id] !== undefined);
  ok('it can be undone', typeof A.importUndo === 'function' && A.importUndo() === true);
  ok('…back as it was before', !!A.importUndo && !A.S().courses[c.id].results[q2.id] && A.S().courses[c.id].results[q1.id].at === '2026-12-05T10:00:00.000Z');
  ok('…and the copy for undoing is gone after', !!A.importUndo && !Object.keys(store).some(k => /before_import/.test(k)) && A.importUndo() === false);
  const flat = { results: { [q1.id]: { done: true, at: '2026-12-06T10:00:00.000Z' } } };
  ok('a file from before plans were kept apart is still read', (A.importFile(JSON.stringify(flat)), true) && A.said.confirm.length > 0);

  // ---------------------------------------------------------------- restore
  console.log('Restore… and Put a day back:');
  store = {};
  A = boot(store);
  A.S().course = c.id;
  A.CS().results[q1.id] = { done: true, at: '2026-12-01T10:00:00.000Z' };
  A.save();
  const copy = clone(A.S());                                 // the app's copy from that day: before what follows
  A.CS().chats = [{ id: 'chat-tue', t: [{ q: 'why?' }, { a: 'because' }] }];
  A.CS().cheat = { sheet: { at: '2026-12-07T09:00:00.000Z', title: 'Tuesday\'s sheet', sections: [] } };
  A.CS().canvas = { pdfs: [], cards: [], notes: [{ id: 'desk-1', text: 'from Tuesday' }], arrows: [], areas: [], marks: [] };
  A.S().phone = { id: 'P'.repeat(22), key: 'phone-key', plans: '', at: 0 };
  A.S().recover = { code: 'ABCDEFGHJKLMNPQRSTUVWXYZ', id: 'rec-id', key: 'rec-key', dev: 'dev-here', plans: '', at: 0 };
  A.CS().results[q2.id] = { done: true, at: '2026-12-07T10:00:00.000Z' };
  A.save();
  A.backupRestore(clone(copy));
  ok('the marks made since are kept (as before)', !!A.CS().results[q2.id]);
  ok('Ask Simeon\'s chats made since are kept', (A.CS().chats || []).some(x => x.id === 'chat-tue'), JSON.stringify(A.CS().chats));
  ok('the cheat sheet made since is kept', A.CS().cheat && A.CS().cheat.sheet && A.CS().cheat.sheet.title === 'Tuesday\'s sheet');
  ok('the Desk\'s notes made since are kept', ((A.CS().canvas || {}).notes || []).some(x => x.id === 'desk-1'));
  ok('the phone link is kept', A.S().phone && A.S().phone.id === 'P'.repeat(22), JSON.stringify(A.S().phone));
  ok('the recovery code is kept', A.S().recover && A.S().recover.code === 'ABCDEFGHJKLMNPQRSTUVWXYZ', JSON.stringify(A.S().recover));
  ok('…all of it saved', (() => { const s = JSON.parse(store[A.KEY]); return s.recover && s.phone && s.courses[c.id].chats; })());

  // ---------------------------------------------------------------- the recovery code's plans
  console.log('The recovery code\'s plans:');
  store = {};
  A = boot(store);
  await A.recStart();
  if(A.REC.err) console.log('    (recovery: ' + A.REC.err + ')');
  const recBox = { id: A.S().recover.id, key: A.S().recover.key };
  const keptPlans = async P => {
    const r = await box.GET(new Request('https://getsimeon.com/api/box?id=' + recBox.id + '&part=plans'));
    if(!r.ok) return null;
    try{ return await P.unseal(await r.text(), recBox); }catch(e){ console.log('    (unseal: ' + e.message + ')'); return null; }
  };
  ok('(kept in the box)', ((await keptPlans(A)) || {courses: []}).courses.some(x => x.id === c.id));
  const B = boot(JSON.parse(JSON.stringify(store)));        // the same browser, a page that came up without its plans
  B.DATA.courses.length = 0;
  await B.recSync();
  const after = await keptPlans(B);
  ok('a page with no plans doesn\'t empty the box', !!after && after.courses.some(x => x.id === c.id), after && after.courses.map(x => x.id).join(','));
  B.S().gone = [c.id];                                       // deleted here: it goes
  B.REC.lastAt = 0; await B.recSync();
  const gone = await keptPlans(B);
  ok('…but a plan deleted here still leaves it', !!gone && !gone.courses.some(x => x.id === c.id), gone && gone.courses.map(x => x.id).join(','));

  // ---------------------------------------------------------------- ticks and highlights
  console.log('Ticks and highlights, with a phone linked (the Mac gets its own last upload back):');
  store = {};
  A = boot(store);
  A.S().course = c.id;
  A.S().phone = { id: 'C'.repeat(22), key: Buffer.alloc(32, 7).toString('base64url'), plans: '', at: 0 };
  const sync = async () => { A.LINK.lastAt = 0; A.LINK.busy = false; await A.linkSync(); };
  A.CS().caseSeen['0_0'] = true; A.CS().wxSeen = { w1: true };
  A.CS().notes = [{ id: 'n1', msgs: [{ q: 'first' }] }, { id: 'n2', msgs: [{ q: 'other' }] }];
  A.save(); await sync();
  ok('(synced)', !A.LINK.err, A.LINK.err);
  A.CS().caseSeen['0_0'] = false; delete A.CS().wxSeen.w1;          // unticked
  A.CS().notes[0].msgs.push({ a: 'an answer' }); A.CS().notes[0].unseen = true;   // answered
  A.CS().notes.splice(1, 1);                                          // deleted
  A.save(); await sync();
  ok('an unticked case stays unticked', !A.CS().caseSeen['0_0']);
  ok('an unticked exercise stays unticked', !A.CS().wxSeen.w1);
  const ids = A.CS().notes.map(n => n.id + ':' + (n.msgs || []).length);
  ok('an answered highlight isn\'t doubled', ids.filter(x => /^n1:/.test(x)).length === 1 && ids.indexOf('n1:2') >= 0, ids.join(' '));
  ok('a deleted highlight doesn\'t come back', !ids.some(x => /^n2:/.test(x)), ids.join(' '));
  await sync(); await sync();
  ok('…nor after more rounds', A.CS().notes.length === 1 && !A.CS().caseSeen['0_0'], A.CS().notes.map(n => n.id).join(' '));

  console.log('Ticks and highlights, between two devices:');
  const X = boot({}), Y = boot({});
  [X, Y].forEach(P => { P.S().course = c.id; });
  X.CS().caseSeen['0_1'] = true; X.CS().notes = [{ id: 'm1', msgs: [{ q: 'a' }] }, { id: 'm2', msgs: [{ q: 'b' }] }];
  X.save(); Y.progressMerge(clone(X.progressOut())); Y.save();
  ok('(the other device has them)', Y.CS().caseSeen['0_1'] && Y.CS().notes.length === 2);
  const later = (f) => new Promise(r => setTimeout(() => { f(); r(); }, 5));
  await later(() => { X.CS().caseSeen['0_1'] = false; X.CS().notes = X.CS().notes.filter(n => n.id !== 'm2'); X.save(); });
  X.progressMerge(clone(Y.progressOut()));
  ok('the other device\'s older copy doesn\'t tick it again', !X.CS().caseSeen['0_1']);
  ok('…nor bring the deleted highlight back', X.CS().notes.map(n => n.id).join() === 'm1', X.CS().notes.map(n => n.id).join());
  Y.progressMerge(clone(X.progressOut()));
  ok('the other device takes the untick', !Y.CS().caseSeen['0_1']);
  ok('…and the deletion', Y.CS().notes.map(n => n.id).join() === 'm1', Y.CS().notes.map(n => n.id).join());
  await later(() => { Y.CS().caseSeen['0_1'] = true; Y.save(); });
  X.progressMerge(clone(Y.progressOut()));
  ok('ticked again there, later: ticked here too', !!X.CS().caseSeen['0_1']);

  console.log('A save that already has a highlight twice:');
  const twice = clone(JSON.parse(store[A.KEY]));
  twice.courses[c.id].notes = [{ id: 'd1', msgs: [{ q: 'x' }] }, { id: 'd1', msgs: [{ q: 'x' }, { a: 'y' }] }, { id: 'd2', msgs: [] }];
  const D = boot({ [A.KEY]: JSON.stringify(twice) });
  ok('…has it once, with the most answers', D.S().courses[c.id].notes.map(n => n.id + ':' + n.msgs.length).join(' ') === 'd1:2 d2:0',
     D.S().courses[c.id].notes.map(n => n.id + ':' + n.msgs.length).join(' '));

  // ---------------------------------------------------------------- a failed save
  console.log('A save the browser refused:');
  let full = false;
  store = {};
  A = boot(store, { full: () => full });
  A.S().course = c.id;
  A.save();
  full = true;
  A.CS().results[q1.id] = { done: true, at: '2026-12-08T10:00:00.000Z' };
  ok('(refused: not saving)', A.save() === false && A.HEALTH.ok === false);
  full = false;
  A.HEALTH.failAt = Date.now() - 31 * 1000;                   // half a minute on
  A.CS().results[q2.id] = { done: true, at: '2026-12-08T10:05:00.000Z' };
  ok('room again: the next save is tried, and works', A.save() === true && A.HEALTH.ok === true);
  ok('…with everything since', !!JSON.parse(store[A.KEY]).courses[c.id].results[q1.id]);
  const bad = { [A.KEY]: '{not json' }, E = boot(bad);
  E.HEALTH.failAt = 0; E.save();
  ok('a save that couldn\'t be read at load is never written over', bad[E.KEY] === '{not json');

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
