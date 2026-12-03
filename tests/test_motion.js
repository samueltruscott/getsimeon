// Motion, the way Apple does it (the study page's spring, throw projection and rubber-banding):
// the maths that drags, throws and the chat's minimising rely on. Run without a browser: the spring
// is driven by a stand-in for requestAnimationFrame.
const fs = require('fs');
const html = fs.readFileSync(require('path').join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };
const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{ setProperty(){} },
  classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){},
  setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null });
let frames = [], now = 0, reduce = false;
const env = {
  document: { body: mk('body'), documentElement: mk('html'), getElementById: () => mk('x'), querySelectorAll: () => [], querySelector: () => null,
              addEventListener(){}, createElement: () => mk('x') },
  window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
  location: { protocol:'file:', href:'file:///x/Simeon.html', hostname:'', hash:'', reload(){} },
  history: { pushState(){}, replaceState(){} },
  localStorage: { getItem: () => null, setItem(){}, removeItem(){} },
  confirm: () => true, alert(){}, setInterval: () => 0, fetch: async () => { throw 0; },
  requestAnimationFrame: f => { frames.push(f); return frames.length; }, cancelAnimationFrame(){},
  matchMedia: q => ({ matches: reduce && /reduced-motion/.test(q), addEventListener(){} }),
};
const A = new Function(...Object.keys(env), js + `;return { spring, motionProject, rubberband, motionTracker };`)(...Object.values(env));
const run = (ms) => { for(let t = 0; t < ms; t += 16.7){ now += 16.7; const fs_ = frames; frames = []; fs_.forEach(f => f(now)); } };

console.log('A spring:');
{
  let last = null, done = false, max = 0;
  const s = A.spring(0, 100, {response: 0.4, damping: 1}, x => { last = x; max = Math.max(max, x); }, () => { done = true; });
  run(1500);
  ok('it gets there, and says so', done && last === 100, String(last));
  ok('critically damped, it never overshoots', max <= 100.5, String(max));
}
{
  let max = 0;
  A.spring(0, 100, {response: 0.4, damping: 0.6}, x => { max = Math.max(max, x); });
  run(1500);
  ok('with less damping, a little bounce past the target', max > 101, String(max.toFixed(1)));
}
{
  let xs = [];
  A.spring(0, 100, {response: 0.4, damping: 1, velocity: 2000}, x => xs.push(x));
  run(50);
  let ys = [];
  A.spring(0, 100, {response: 0.4, damping: 1}, x => ys.push(x));
  run(50);
  ok('let go fast, it carries that speed on', xs[1] > ys[1] * 2, xs[1].toFixed(1) + ' vs ' + ys[1].toFixed(1));
}
{
  let last = null;
  const s = A.spring(0, 100, {response: 0.4}, x => { last = x; });
  run(100);
  const mid = last;
  s.retarget(0);
  run(1500);
  ok('turned round mid-flight, it goes back from where it was, not from the end', mid > 5 && mid < 95 && Math.abs(last) < 1, mid.toFixed(1));
}
{
  let done = false; frames = [];
  A.spring(0, 100, {response: 0.4}, () => {}, () => { done = true; });
  run(1300);
  ok('it never runs on: settled or not, it ends', done);
}
{
  reduce = true; let last = null, done = false;
  A.spring(0, 100, {}, x => { last = x; }, () => { done = true; });
  ok('with Reduce Motion, it goes straight to the end', done && last === 100);
  reduce = false;
}

console.log('\nThrowing and soft edges:');
ok('a throw lands further the faster it is', A.motionProject(2000) > A.motionProject(500) && A.motionProject(500) > 0);
ok('…and goes the way it was thrown', A.motionProject(-1000) < 0);
ok('a slow drop barely carries', Math.abs(A.motionProject(50)) < 6, A.motionProject(50).toFixed(1));
const rb = [10, 100, 1000].map(o => A.rubberband(o, 400));
ok('past a limit it follows less and less', rb[0] < 10 && rb[1] / 100 < rb[0] / 10 && rb[2] / 1000 < rb[1] / 100 && rb[2] < 400, rb.map(x => x.toFixed(0)).join(', '));
ok('…and not at all with nothing past it', A.rubberband(0, 400) === 0);

{
  const t = A.motionTracker(); let clock = 1000;
  global.performance = { now: () => clock };
  for(let i = 0; i < 6; i++){ t.add(900 - i * 50, 600); clock += 16; }
  clock -= 16;
  const fast = t.v().x;
  clock += 200;
  ok('the pointer\'s speed, from its last moves', fast < -2500, String(Math.round(fast)));
  ok('…but held still before letting go, it isn\'t a throw', t.v().x === 0);
}
console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
