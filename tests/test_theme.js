// The study page's theme: Auto (the system's light or dark, following a change), Light or
// Dark, from the button in that order; and what an older save becomes.
const fs = require('fs');
const html = fs.readFileSync(require('path').join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

function boot(saved, systemLight){
  const store = {}; if(saved) store.simeon_v1 = JSON.stringify(saved);
  const classes = new Set(), els = {};
  const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
    classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){},
    setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null });
  const sys = { matches: !!systemLight, fns: [], addEventListener(_, f){ this.fns.push(f); } };
  const body = mk('body');
  body.classList = { add: c => classes.add(c), remove: c => classes.delete(c), contains: c => classes.has(c),
    toggle: (c, on) => { (on === undefined ? !classes.has(c) : on) ? classes.add(c) : classes.delete(c); } };
  const env = {
    document: { body, documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
      querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
    window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
    location: { protocol:'file:', href:'file:///x/Simeon.html', hostname:'', hash:'' },
    history: { pushState(){}, replaceState(){} },
    localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
    matchMedia: q => /prefers-color-scheme: light/.test(q) ? sys : { matches:false, addEventListener(){} },
    confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){},
    setInterval: () => 0, setTimeout: () => 0, clearTimeout(){},
    fetch: async () => { throw new Error('no network in the test'); },
  };
  const names = Object.keys(env);
  const A = new Function(...names, js + `\nreturn { S: () => S };`)(...names.map(n => env[n]));
  const btn = els.themeBtn;
  return { A, light: () => classes.has('light'), midnight: () => classes.has('midnight'), btn, sys, saved: () => JSON.parse(store.simeon_v1 || '{}') };
}

console.log('A new Simeon:');
let b = boot(null, true);
ok('starts on Auto', b.A.S().theme === 'auto' && b.btn.textContent === 'Auto');
ok('…light on a computer set to light', b.light());
b = boot(null, false);
ok('…dark on one set to dark', !b.light());
b.sys.matches = true; b.sys.fns.forEach(f => f());
ok('…and follows it when it changes', b.light());

console.log('\nThe button:');
b = boot(null, false);
b.btn.onclick();
ok('Auto → Light', b.A.S().theme === 'light' && b.light() && b.btn.textContent === 'Light');
b.btn.onclick();
ok('Light → Dark', b.A.S().theme === 'dark' && !b.light() && b.btn.textContent === 'Dark');
b.sys.matches = true; b.sys.fns.forEach(f => f());
ok('…which stays dark when the system goes light', !b.light());
b.btn.onclick();
ok('Dark → Midnight', b.A.S().theme === 'midnight' && !b.light() && b.midnight() && b.btn.textContent === 'Midnight');
ok('…which stays midnight when the system goes light', !b.light());
b.btn.onclick();
ok('Midnight → Auto, light again with the system', b.A.S().theme === 'auto' && b.light() && !b.midnight());
ok('…and the choice is saved', b.saved().theme === 'auto');

console.log('\nA save from before Auto:');
b = boot({ theme:'dark', courses:{} }, true);
ok('its dark was the old default, so it becomes Auto', b.A.S().theme === 'auto' && b.light());
b = boot({ theme:'light', courses:{} }, false);
ok('light was picked, so it stays light', b.A.S().theme === 'light' && b.light());
b = boot({ theme:'dark', themeV:2, courses:{} }, true);
ok('a dark picked since stays dark', b.A.S().theme === 'dark' && !b.light());
b = boot(null, true); b.btn.onclick(); b.btn.onclick();
const again = boot(b.saved(), true);
ok('a dark picked on a new Simeon is still dark next time', again.A.S().theme === 'dark' && !again.light());

console.log(`\n${fails ? fails + ' FAILED' : 'ALL THEME TESTS PASSED'} (${passes} passed)`);
process.exit(fails ? 1 : 0);
