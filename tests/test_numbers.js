// Where a number comes from: a model answer's numbers, tapped, are compared with the page's others as
// numbers, however they're written; single digits and years on their own aren't worth tapping.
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
  return { numNorm, numWorth, NUM_RE };`)(...names.map(n => env[n]));
const same = (a, b) => A.numNorm(a) === A.numNorm(b) && A.numNorm(a) !== '';
ok('47 418, 47,418, 47418 and 47\u202f418 are one number', same('47 418', '47,418') && same('47418', '47\u202f418') && same('47 418', '47418.0'));
ok('a decimal comma is a decimal: 0,5 is 0.5, and 11,70 is 11.7', same('0,5', '0.5') && same('11,70', '11.7'));
ok('1,234,567 and 1 234 567.5 group thousands', A.numNorm('1,234,567') === '1234567' && A.numNorm('1 234 567.5') === '1234567.5');
ok('a minus sign of either kind', same('\u22125', '-5'));
ok('different numbers stay different', !same('47 418', '47 481') && !same('0.5', '5'));
const found = s => (s.match(A.NUM_RE) || []);
ok('found in running text, not inside words or codes', found('ROCE 11.7% on CE 47 418, Q1.1 and v2').join('|') === '11.7|47 418');
ok('single digits and years on their own aren\'t tagged', !A.numWorth('5', A.numNorm('5')) && !A.numWorth('2025', A.numNorm('2025')) && A.numWorth('47 418', A.numNorm('47 418')) && A.numWorth('0.5', A.numNorm('0.5')));

console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
