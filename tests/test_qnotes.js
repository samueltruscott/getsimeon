// Your own note on a question: saved, shown in Practice, and carried to the phone and other
// browsers with the marks (progressOut / progressMerge), the newest winning, an emptied one staying emptied.
const fs = require('fs');
const html = fs.readFileSync(require('path').join(__dirname, '..', 'Simeon.html'), 'utf8');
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
  return { S: () => S, DATA: () => DATA, C, CS, qNoteOf, qNoteBox, qCard, progressOut, progressMerge };`)(...names.map(n => env[n]));

const c = A.DATA().courses[0];
if(!c){ console.log('  (no plans in this copy: nothing to check)'); process.exit(0); }
A.S().course = c.id;
const q = c.questions[0];
ok('a question has a note box, empty to start', /Your notes/.test(A.qNoteBox(q)) && A.qNoteOf(q.id) === '');
A.CS().qn = { [q.id]: { t: 'Opening balances <for> profitability', at: '2026-10-19T10:00:00Z' } };
ok('…which shows what was written, escaped', A.qNoteBox(q).includes('Opening balances &lt;for&gt; profitability'));
ok('Practice shows the question has a note', /your note/.test(A.qCard(q)));
const out = JSON.parse(JSON.stringify(A.progressOut()));
ok('the note travels with the marks', out.courses[c.id].qn[q.id].t.startsWith('Opening balances'));
// another device: an older note doesn't win, a newer one does, an emptied one stays emptied
out.courses[c.id].qn[q.id] = { t: 'older', at: '2026-10-18T10:00:00Z' };
A.progressMerge(out);
ok('an older note from another device doesn\'t replace it', A.qNoteOf(q.id).startsWith('Opening balances'));
out.courses[c.id].qn[q.id] = { t: 'newer, from the phone', at: '2026-10-19T12:00:00Z' };
A.progressMerge(out);
ok('a newer one does', A.qNoteOf(q.id) === 'newer, from the phone');
out.courses[c.id].qn[q.id] = { t: '', at: '2026-10-19T13:00:00Z' };
A.progressMerge(out);
ok('…and a note emptied on another device stays emptied', A.qNoteOf(q.id) === '' && !/your note/.test(A.qCard(q)));
out.courses[c.id].qn[q.id] = { t: 42, at: '2026-10-19T14:00:00Z' };
A.progressMerge(out);
ok('something that isn\'t a note is ignored', A.qNoteOf(q.id) === '');

console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
