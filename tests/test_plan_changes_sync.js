// A plan's changes (Settings → Changes to this plan: an exam moved, a start, days skipped) reach the phone: before, they
// stayed on the Mac, so a plan whose exam date was set there showed "No date yet" on the phone, and its days could differ.
const fs = require('fs'), path = require('path');
const html = fs.readFileSync(path.join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const BOX = {};
const page = (src, store, hash) => {
  const mk = id => ({ id, tagName: 'DIV', textContent:'', innerHTML:'', value:'', dataset:{}, style:{ setProperty(){} },
    classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){}, remove(){}, insertBefore(){},
    setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>mk('q'), insertAdjacentHTML(){},
    getBoundingClientRect:()=>({top:0,left:0,right:0,bottom:0,width:0,height:0}), scrollIntoView(){}, focus(){}, closest:()=>null,
    contains(x){ return !!x && x.inside === this.id; } });
  const els = {}, doc = { body: mk('body'), documentElement: mk('html'), activeElement: null, getElementById: id => (els[id] = els[id] || mk(id)),
    querySelectorAll: () => [], querySelector: () => mk('q'), addEventListener(){}, removeEventListener(){}, visibilityState:'visible',
    createElement: () => mk('x') };
  const env = {
    document: doc, window: { scrollTo(){}, addEventListener(){}, postMessage(){}, innerWidth:400 },
    location: { protocol:'https:', href:'https://x/phone' + (hash || ''), hostname:'x', hash: hash || '' },
    history: { pushState(){}, replaceState(){} }, navigator: { onLine:true }, innerWidth:400, innerHeight:800,
    localStorage: { getItem: k => k in store ? store[k] : null, setItem: (k, v) => { store[k] = v; }, removeItem(k){ delete store[k]; } },
    getComputedStyle: () => ({ getPropertyValue:()=>'', fontSize:'16px' }),
    confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0, clearTimeout(){},
    fetch: async (u, o = {}) => {
      if(/\/profile$/.test(u)) throw new Error('no app');
      const q = new URL(u, 'https://x'), k = q.searchParams.get('id') + ':' + q.searchParams.get('part'), m = o.method || 'GET';
      if(m === 'GET') return k in BOX ? { ok:true, status:200, text: async () => BOX[k] } : { ok:false, status:404, text: async () => '', json: async () => ({}) };
      BOX[k] = o.body; return { ok:true, status:200, text: async () => '', json: async () => ({}) };
    } };
  const names = Object.keys(env);
  const A = new Function(...names, src + `
    return { S: () => S, LINK, linkSync, phoneBoot, DATA, adjApply, adjUndo, examDateOf, progressOut, progressMerge, adjClean, adjLogClean };`)(...names.map(n => env[n]));
  A.doc = doc; A.gate = () => doc.getElementById('gateIn').innerHTML;
  return A;
};

(async () => {
  const phoneJs = js.replace('const PHONE = false || DEMO_PHONE', 'const PHONE = true || DEMO_PHONE');
  const id = 'C'.repeat(22), key = Buffer.alloc(32, 5).toString('base64url');
  const Mac = page(js, {});
  const c = Mac.DATA.courses.find(x => !x.examDate) || Mac.DATA.courses[0];
  if(!c){ console.log('  (no plans in this copy: nothing to check)'); process.exit(0); }
  Mac.S().phone = { id, key, plans:'', at:0 };
  const macSync = async () => { Mac.LINK.lastAt = 0; await Mac.linkSync(); };
  const later = new Date(Date.now() + 40 * 864e5).toISOString().slice(0, 10), later2 = new Date(Date.now() + 50 * 864e5).toISOString().slice(0, 10);
  await macSync();
  const Ph = page(phoneJs, {}, '#' + id + '.' + key);
  await Ph.phoneBoot(); while(Ph.LINK.busy) await new Promise(r => setImmediate(r));
  const pc = () => Ph.DATA.courses.find(x => x.id === c.id);
  console.log('An exam date set on the Mac:');
  const was = Ph.examDateOf(pc());
  const eid = Mac.adjApply('exam', later, c);
  ok('(set there)', !!eid && Mac.examDateOf(c) === later);
  await macSync(); Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('reaches the phone', Ph.examDateOf(pc()) === later, Ph.examDateOf(pc()));
  ok('with its line in Changes to this plan', (Ph.S().courses[c.id].adjLog || []).some(e => e.id === eid));
  console.log('Undone on the Mac:');
  Mac.adjUndo(eid, c.id);
  await new Promise(r => setTimeout(r, 5));
  await macSync(); Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('the phone goes back too', Ph.examDateOf(pc()) === was, Ph.examDateOf(pc()));
  console.log('The newer set wins:');
  Mac.adjApply('exam', later2, c);
  await macSync(); Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('(the phone has the newest)', Ph.examDateOf(pc()) === later2);
  Mac.LINK.lastAt = 0; await Mac.linkSync();
  ok('and the Mac keeps it', Mac.examDateOf(c) === later2);
  const st = JSON.parse(JSON.stringify(Mac.progressOut())); st.courses[c.id].adj = { exam: later }; st.courses[c.id].adjAt = '2020-01-01T00:00:00.000Z';
  Mac.progressMerge(st);
  ok('an older set coming in changes nothing', Mac.examDateOf(c) === later2);
  st.courses[c.id].adjAt = '2999-01-01T00:00:00.000Z'; Mac.progressMerge(st);
  ok('a newer one is taken', Mac.examDateOf(c) === later);
  const old = { adj: { exam: later2 }, adjLog: [{ id: 'z', k: 'exam', v: later2, at: '2026-01-01T00:00:00.000Z' }] };
  Mac.S().courses[c.id] = Object.assign(Mac.S().courses[c.id], old); delete Mac.S().courses[c.id].adjAt;
  st.courses[c.id].adjAt = '2025-06-01T00:00:00.000Z'; Mac.progressMerge(st);
  ok('a save from before stamps (its list dated) still counts as newer than an older set', Mac.examDateOf(c) === later2);
  console.log('What arrives is cleaned:');
  const cl = Mac.adjClean({ exam: '<b>', start: later, examOf: 'x', skip: ['1', 'a', -3, 2.5, 4], focus: [{}, 'T1'], other: 1 });
  ok('dates only as dates', !('exam' in cl) && cl.start === later && !('examOf' in cl));
  ok('days only as whole numbers', JSON.stringify(cl.skip) === '[1,4]');
  ok('topics only as strings, nothing else kept', JSON.stringify(cl.focus) === '["T1"]' && !('other' in cl));
  const lg = Mac.adjLogClean([{ id: 'a1', k: 'exam', v: later, at: 'x', prev: null, evil: '<script>' }, 'junk', { k: 'skip' }]);
  ok('the list keeps only its own fields', lg.length === 1 && !('evil' in lg[0]) && lg[0].prev === null);
  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
