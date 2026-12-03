// What a sync brings in is on screen at once, the home screen too: a phone left open on it showed exams written down
// days before (the Mac had long since linked them to their plans), because the home screen was drawn again only when a
// plan's name or colour came in. Not while the student is typing there: then it waits until they leave the box.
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
    return { S: () => S, LINK, linkSync, phoneBoot, gateCatchUp, isGated: () => gated };`)(...names.map(n => env[n]));
  A.doc = doc; A.gate = () => doc.getElementById('gateIn').innerHTML;
  return A;
};

(async () => {
  const phoneJs = js.replace('const PHONE = false || DEMO_PHONE', 'const PHONE = true || DEMO_PHONE');
  const id = 'B'.repeat(22), key = Buffer.alloc(32, 9).toString('base64url');
  const Mac = page(js, {});
  Mac.S().phone = { id, key, plans:'', at:0 };
  const macSync = async () => { Mac.LINK.lastAt = 0; await Mac.linkSync(); };
  const exams = list => { Mac.S().season = { exams: list, done: {}, at: new Date(Date.now() + (++tick) * 1000).toISOString() }; };
  let tick = 0;
  exams([{ id: 'xa', name: 'Statistics resit', date: '' }]);
  await macSync();

  const Ph = page(phoneJs, {}, '#' + id + '.' + key);
  await Ph.phoneBoot(); while(Ph.LINK.busy) await new Promise(r => setImmediate(r));
  console.log('A phone open on its home screen:');
  ok('(it is on the home screen)', Ph.isGated());
  ok('shows the exam written down on the Mac', Ph.gate().includes('Statistics resit'));

  console.log('The Mac changes the exams; the phone syncs and stays open:');
  exams([]);
  await macSync(); Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('the phone has the new list', Ph.S().season.exams.length === 0);
  ok('and shows it without being opened again', !Ph.gate().includes('Statistics resit'));
  exams([{ id: 'xb', name: 'Econometrics retake', date: '' }]);
  await macSync(); Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('an exam added on the Mac appears there too', Ph.gate().includes('Econometrics retake'));

  console.log('Not under someone typing on the home screen:');
  Ph.doc.activeElement = { tagName: 'INPUT', inside: 'gateIn' };
  exams([]);
  await macSync(); Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('the list is taken in', Ph.S().season.exams.length === 0);
  ok('but the screen waits while they type', Ph.gate().includes('Econometrics retake'));
  Ph.gateCatchUp();
  ok('still waiting while the box has the cursor', Ph.gate().includes('Econometrics retake'));
  Ph.doc.activeElement = null; Ph.gateCatchUp();
  ok('drawn again once they leave the box', !Ph.gate().includes('Econometrics retake'));

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
