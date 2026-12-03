// Renaming a plan (planRename): the student's own name for it, kept beside its colour and icon (S.look),
// shown wherever the page names it, saved, sent to the Mac or Windows app with the day's summary (`names`,
// for the app's own lists of plans), and put back to the course's own name on request.
const fs = require('fs'), path = require('path');
const html = fs.readFileSync(path.join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

function boot(store){
  const els = {};
  const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
    classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){},
    setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null });
  const env = {
    document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
      querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
    window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
    location: { protocol:'file:', href:'file:///x/Simeon.html', hostname:'', hash:'' },
    history: { pushState(){}, replaceState(){} },
    localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(k){ delete store[k]; } },
    confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){},
    setInterval: () => 0, setTimeout: () => 0, clearTimeout(){},
    fetch: async () => ({ ok: false, status: 404, json: async () => ({}) }),
  };
  const names = Object.keys(env);
  return new Function(...names, js + `
    return { S: () => S, DATA, planRename, planNames, vHome, todaySummary, nameCard, openCourse, progressMerge };`)(...names.map(n => env[n]));
}

const store = {};
const A = boot(store);
if(!A.DATA.courses.length){ console.log('No plans in Simeon.html: nothing to rename. Skipped.'); process.exit(0); }
const c = A.DATA.courses[0], own = c.subject, other = A.DATA.courses[1];

console.log('Renaming a plan:');
A.planRename(c.id, '  My retake  ');
ok('it goes by the new name, trimmed', c.subject === 'My retake', c.subject);
ok('…its own name is kept', c._subject === own);
ok('…the home screen shows it', A.vHome().includes('My retake'));
ok('…kept beside its colour and icon', A.S().look[c.id].n === 'My retake');
ok('…and saved', Object.values(store).some(v => String(v).includes('My retake')));
const sum = A.todaySummary(true);
ok('the summary for the app has it, by id', sum.names && sum.names[c.id] === 'My retake', JSON.stringify(sum.names));
ok('…and only the renamed ones', !other || !(other.id in sum.names));
const wide = A.todaySummary(false);
ok('…the home screen\'s summary too', wide.names && wide.names[c.id] === 'My retake');
ok('a very long name is cut to 80 characters', (A.planRename(c.id, 'x'.repeat(200)), c.subject.length === 80));

console.log('After a reload:');
A.planRename(c.id, 'My retake');
const B = boot(store);
B.planNames();
ok('the new name is still there', B.DATA.courses[0].subject === 'My retake', B.DATA.courses[0].subject);

console.log('Putting it back:');
A.planRename(c.id, '');
ok('an empty name puts the course\'s own back', c.subject === own, c.subject);
ok('…and nothing is kept for it', !('n' in (A.S().look[c.id] || {})));
ok('…the summary has no name for it', !(c.id in A.todaySummary(true).names));
A.planRename(c.id, own);
ok('the course\'s own name, typed, keeps nothing either', !('n' in (A.S().look[c.id] || {})));

/* The Mac and the phone, each its own page, against one box: names, colours and order, both ways */
function pair(){
  const BOX = {}; let plansRead = 0;
  const page = (src, store, hash) => {
    const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
      classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){}, remove(){}, insertBefore(){},
      setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>mk('q'), insertAdjacentHTML(){},
      getBoundingClientRect:()=>({top:0,left:0,right:0,bottom:0,width:0,height:0}), scrollIntoView(){}, focus(){}, closest:()=>null });
    const els = {}, env = {
      document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
        querySelectorAll: () => [], querySelector: () => mk('q'), addEventListener(){}, removeEventListener(){}, createElement: () => mk('x'), visibilityState:'visible' },
      window: { scrollTo(){}, addEventListener(){}, postMessage(){}, innerWidth:1200 },
      location: { protocol:'https:', href:'https://x/phone' + (hash || ''), hostname:'x', hash: hash || '' },
      history: { pushState(){}, replaceState(){} }, navigator: { onLine:true }, innerWidth:1200, innerHeight:800,
      localStorage: { getItem: k => k in store ? store[k] : null, setItem: (k, v) => { store[k] = v; }, removeItem(k){ delete store[k]; } },
      getComputedStyle: () => ({ getPropertyValue:()=>'', fontSize:'16px' }),
      confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0, clearTimeout(){},
      fetch: async (u, o = {}) => {
        const q = new URL(u, 'https://x'), k = q.searchParams.get('id') + ':' + q.searchParams.get('part'), m = o.method || 'GET';
        if(m === 'GET'){ if(q.searchParams.get('part') === 'plans') plansRead++; return k in BOX ? { ok:true, status:200, text: async () => BOX[k] } : { ok:false, status:404, text: async () => '', json: async () => ({}) }; }
        BOX[k] = o.body; return { ok:true, status:200, text: async () => '', json: async () => ({}) };
      } };
    const names = Object.keys(env);
    return new Function(...names, src + `
      return { S: () => S, DATA, planRename, lookSet, lookMove, hidePlan, showPlan, isHidden, linkSync, phoneBoot, LINK };`)(...names.map(n => env[n]));
  };
  return { page, reads: () => plansRead, BOX };
}
(async () => {
  const P = pair(), phoneJs = js.replace('const PHONE = false || DEMO_PHONE', 'const PHONE = true || DEMO_PHONE');
  const Mac = P.page(js, {});
  const sync = async () => { Mac.LINK.lastAt = 0; await Mac.linkSync(); };
  const key = Buffer.alloc(32, 7).toString('base64url'), id = 'A'.repeat(22);
  Mac.S().phone = { id, key, plans:'', at:0 };
  await sync();
  const Ph = P.page(phoneJs, {}, '#' + id + '.' + key);
  await Ph.phoneBoot();
  const a = c.id, b = other ? other.id : c.id, name = (A, x) => A.DATA.courses.find(y => y.id === x).subject;

  console.log('Between the Mac and the phone:');
  let was = P.reads(); await Ph.phoneBoot();
  ok('a phone starting reads the plans once, not again for its sync', P.reads() === was + 1, String(P.reads() - was));
  was = P.reads(); await sync(); await Ph.linkSync();
  ok('…and nothing new means no reading them', P.reads() === was, String(P.reads() - was));
  Mac.planRename(a, 'Mac name'); await sync(); await Ph.linkSync();
  ok('renamed on the Mac: a phone left open has it when it comes back', name(Ph, a) === 'Mac name', name(Ph, a));
  Ph.planRename(a, 'Phone name'); await Ph.linkSync(); await sync();
  ok('renamed on the phone: the Mac has it', name(Mac, a) === 'Phone name', name(Mac, a));
  await Ph.phoneBoot();
  ok('…and the phone keeps it when it starts again', name(Ph, a) === 'Phone name', name(Ph, a));
  Ph.planRename(a, ''); await Ph.linkSync(); await sync(); await Ph.phoneBoot();
  ok('put back on the phone: back on both', name(Mac, a) === c._subject && name(Ph, a) === c._subject, name(Mac, a) + ' / ' + name(Ph, a));
  Ph.lookSet(b, 'c', 3); await Ph.linkSync(); await sync();
  ok('a colour chosen on the phone reaches the Mac', Mac.S().look[b].c === 3);
  if(other){
    Ph.lookMove(other.id, c.id); await Ph.linkSync(); await sync();
    ok('…and so does the order', Mac.S().order.indexOf(other.id) < Mac.S().order.indexOf(c.id));
  }

  console.log('Hidden plans, between the Mac and the phone:');
  Ph.S().hidden = [b]; await sync(); await Ph.phoneBoot();
  ok('hidden only on the phone, from before this, with none on the Mac: it stays hidden there', Ph.isHidden(b));
  ok('…and the Mac doesn\'t take it up', !Mac.isHidden(b));
  Ph.S().hidden = [];
  Mac.S().hidden = [a]; await sync(); await Ph.linkSync();
  ok('hidden on the Mac before this came in: a phone left open hides it too', Ph.isHidden(a));
  const New = P.page(phoneJs, {}, '#' + id + '.' + key);
  await New.phoneBoot();
  ok('…and so does a phone that\'s new', New.isHidden(a));
  Mac.showPlan(a); await sync(); await Ph.linkSync();
  ok('shown again on the Mac, the last one hidden: shown on the phone', !Ph.isHidden(a));
  Ph.hidePlan(b); await Ph.linkSync(); await sync();
  ok('hidden on the phone: hidden on the Mac', Mac.isHidden(b));
  await Ph.phoneBoot();
  ok('…and still on the phone when it starts again', Ph.isHidden(b));
  Mac.showPlan(b); await sync(); await Ph.linkSync(); await Ph.phoneBoot();
  ok('shown on the Mac, the newer change: shown on the phone, after it starts again too', !Ph.isHidden(b));

  console.log('Older and hostile data:');
  const C2 = boot({});
  const L = C2.S();
  C2.planRename(a, 'Mine');
  C2.progressMerge({ courses:{}, look:{ [a]: { n:'Older', at:'2020-01-01T00:00:00.000Z' } } });
  ok('an older name doesn\'t replace a newer one', L.look[a].n === 'Mine');
  C2.progressMerge({ courses:{}, look:{ [a]: { n:'No time' } } });
  ok('nor does one with no time', L.look[a].n === 'Mine');
  C2.progressMerge({ courses:{}, look:{ [a]: { n:'x'.repeat(200), c:'<b>', i:{}, evil:1, at:'2999-01-01T00:00:00.000Z' } } });
  ok('what comes in is cleaned', L.look[a].n.length === 80 && !('c' in L.look[a]) && !('i' in L.look[a]) && !('evil' in L.look[a]));
  ok('merging the same again changes nothing', !C2.progressMerge({ courses:{}, look:{ [a]: { n:L.look[a].n, at:L.look[a].at } } }));

  const H2 = boot({});
  H2.S().hidden = [a]; H2.S().hiddenAt = '2026-01-01T00:00:00.000Z';
  H2.progressMerge({ courses:{}, hidden:[], hiddenAt:'2020-01-01T00:00:00.000Z' });
  ok('an older list of hidden plans doesn\'t replace a newer one', H2.S().hidden.length === 1);
  H2.progressMerge({ courses:{}, hidden:[{}, 7, a, 'x'], hiddenAt:'2999-01-01T00:00:00.000Z' });
  ok('…and what comes in is only ids', JSON.stringify(H2.S().hidden) === JSON.stringify([a, 'x']));

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
