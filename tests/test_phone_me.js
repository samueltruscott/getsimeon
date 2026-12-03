// Your name and photo on the phone: the computer seals them into the box's own part, small; the phone shows what comes,
// cleaned, and can't change it; a closed app leaves the phone's copy alone; they go with the link, and never in a recovery code.
const fs = require('fs'), path = require('path');
const html = fs.readFileSync(path.join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const SMALL = 'data:image/jpeg;base64,' + 'Q'.repeat(2000);
const BIG = 'data:image/png;base64,' + 'B'.repeat(500000);

function pair(){
  const BOX = {}, puts = {};
  const app = { up: true, name: '', photo: '', shrink: SMALL };
  const page = (src, store, hash) => {
    const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
      classList:{ add(){}, remove(){}, toggle(){}, contains:()=>false }, addEventListener(){}, appendChild(){}, remove(){}, insertBefore(){},
      setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>mk('q'), insertAdjacentHTML(){},
      getBoundingClientRect:()=>({top:0,left:0,right:0,bottom:0,width:0,height:0}), scrollIntoView(){}, focus(){}, closest:()=>null });
    const els = {}, env = {
      document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
        querySelectorAll: () => [], querySelector: () => mk('q'), addEventListener(){}, removeEventListener(){}, visibilityState:'visible',
        createElement: () => Object.assign(mk('x'), { getContext: () => ({ fillRect(){}, drawImage(){} }), toDataURL: () => app.shrink }) },
      window: { scrollTo(){}, addEventListener(){}, postMessage(){}, innerWidth:1200 },
      location: { protocol:'https:', href:'https://x/phone' + (hash || ''), hostname:'x', hash: hash || '' },
      history: { pushState(){}, replaceState(){} }, navigator: { onLine:true }, innerWidth:1200, innerHeight:800,
      localStorage: { getItem: k => k in store ? store[k] : null, setItem: (k, v) => { store[k] = v; }, removeItem(k){ delete store[k]; } },
      getComputedStyle: () => ({ getPropertyValue:()=>'', fontSize:'16px' }),
      Image: class { set src(u){ this.width = this.height = 320; this.onload(); } },
      confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0, clearTimeout(){},
      fetch: async (u, o = {}) => {
        if(/\/profile$/.test(u)){
          if(!app.up) throw new Error('closed');
          return { ok:true, status:200, json: async () => ({ name: app.name, photo: app.photo }) };
        }
        const q = new URL(u, 'https://x'), part = q.searchParams.get('part'), k = q.searchParams.get('id') + ':' + part, m = o.method || 'GET';
        if(m === 'GET') return k in BOX ? { ok:true, status:200, text: async () => BOX[k] } : { ok:false, status:404, text: async () => '', json: async () => ({}) };
        if(m === 'DELETE'){ Object.keys(BOX).forEach(x => delete BOX[x]); return { ok:true, status:200, json: async () => ({}) }; }
        BOX[k] = o.body; puts[part] = (puts[part] || 0) + 1; return { ok:true, status:200, text: async () => '', json: async () => ({}) };
      } };
    const names = Object.keys(env);
    return new Function(...names, src + `
      return { S: () => S, PROFILE, LINK, profileWatch, linkSync, linkStop, phoneBoot, profileLoad, progressOut, recOut, unseal, meClean };`)(...names.map(n => env[n]));
  };
  return { page, BOX, puts, app };
}

// the page starts its own boot as it loads: wait for that round, then one more, so what's in the box has come
const open = async A => {
  await A.phoneBoot();
  while(A.LINK.busy) await new Promise(r => setImmediate(r));
  await A.linkSync();
};
(async () => {
  const P = pair(), phoneJs = js.replace('const PHONE = false || DEMO_PHONE', 'const PHONE = true || DEMO_PHONE');
  const id = 'A'.repeat(22), key = Buffer.alloc(32, 7).toString('base64url'), part = id + ':me';
  const Mac = P.page(js, {});
  const sync = async () => { Mac.LINK.lastAt = 0; await Mac.linkSync(); };
  Mac.S().phone = { id, key, plans:'', at:0 };

  console.log('Before there is anything to send:');
  await Mac.profileLoad(); await sync();
  ok('no name and no photo: nothing goes up', !(part in P.BOX));
  const was = P.puts.progress; await sync(); await sync();
  ok('and the progress isn\'t written again and again for it', P.puts.progress === was);

  console.log('From the computer:');
  P.app.name = 'Ada'; P.app.photo = BIG;
  await sync();
  ok('they go in the box\'s own part', part in P.BOX);
  ok('as ciphertext: no name, no picture', !/Ada|image/.test(P.BOX[part]));
  const me = await Mac.unseal(P.BOX[part]);
  ok('the name, and the small copy only', me.name === 'Ada' && me.photo === SMALL);
  ok('nothing near the original\'s size in the box', P.BOX[part].length < 10000, P.BOX[part].length + ' characters');
  ok('nothing else in what\'s sealed', Object.keys(me).sort().join() === 'name,photo');
  const puts = P.puts.me; await sync();
  ok('unchanged, it isn\'t sent again', P.puts.me === puts);

  console.log('Kept out of the recovery code and the progress:');
  ok('progress carries neither', !/Ada|image\//.test(JSON.stringify(Mac.progressOut())));
  ok('nor does the recovery code', !/Ada|image\//.test(JSON.stringify(Mac.recOut())));
  ok('the computer keeps no copy of the small photo', !JSON.stringify(Mac.S()).includes('QQQQQQQQ'));

  console.log('On the phone:');
  const store = {}, Ph = P.page(phoneJs, store, '#' + id + '.' + key);
  await open(Ph);
  ok('the phone says hello by name, with the photo', Ph.PROFILE.name === 'Ada' && Ph.PROFILE.photo === SMALL);
  ok('and asks nothing of an app', Ph.PROFILE.app === false);
  const Ph2 = P.page(phoneJs, store, '#' + id + '.' + key);
  await open(Ph2);
  ok('still there when it opens again', Ph2.PROFILE.name === 'Ada' && Ph2.PROFILE.photo === SMALL);
  const mePuts = P.puts.me, kept = P.BOX[part]; await Ph.linkSync();
  ok('the phone never writes them', P.puts.me === mePuts && P.BOX[part] === kept);

  console.log('A closed app:');
  P.app.up = false; P.app.name = ''; P.app.photo = '';
  await sync(); await Ph.linkSync();
  ok('says nothing: the box and the phone keep what they have', P.BOX[part] === kept && Ph.PROFILE.name === 'Ada');

  console.log('Changes follow:');
  P.app.up = true; P.app.name = 'Ada L.'; P.app.photo = BIG;
  await sync(); await Ph.linkSync();
  ok('a new name reaches the phone', Ph.PROFILE.name === 'Ada L.');
  P.app.photo = '';
  await sync(); await Ph.linkSync();
  ok('a removed photo goes from the phone too', Ph.PROFILE.photo === '' && Ph.PROFILE.name === 'Ada L.');
  ok('and from the box', (await Mac.unseal(P.BOX[part])).photo === '');

  console.log('If it can\'t be made small:');
  P.app.photo = BIG; P.app.shrink = BIG;
  await sync();
  ok('the original doesn\'t go: too big', (await Mac.unseal(P.BOX[part])).photo === '');
  P.app.name = 'Ada 2'; P.app.shrink = 'not a picture';
  await sync();
  ok('nor anything that isn\'t a picture', (await Mac.unseal(P.BOX[part])).photo === '');
  P.app.shrink = SMALL;

  console.log('What arrives is cleaned:');
  const C = Mac.meClean;
  ok('a photo that breaks out of its tag is dropped', C({ photo: 'data:image/png;base64,AAAA"><img src=x onerror=alert(1)>' }).photo === '');
  ok('another kind of address is dropped', C({ photo: 'https://evil.example/a.png' }).photo === '' && C({ photo: 'data:image/svg+xml;base64,AAAA' }).photo === '');
  ok('so is one too big', C({ photo: 'data:image/png;base64,' + 'A'.repeat(50000) }).photo === '');
  ok('names are cut, and only strings', C({ name: 'x'.repeat(99) }).name.length === 30 && C({ name: {} }).name === '' && C(null).name === '');

  console.log('When the link goes:');
  const store3 = {}, Ph3 = P.page(phoneJs, store3, '#' + id + '.' + key);
  await open(Ph3);
  ok('(a phone that has them)', !!Ph3.PROFILE.name);
  await Ph3.linkStop();
  ok('forgetting on the phone removes them', !Ph3.PROFILE.name && !Ph3.PROFILE.photo && !JSON.stringify(store3).includes('Ada'));
  await Mac.linkStop();
  ok('stop sharing empties the box', !Object.keys(P.BOX).length);
  Ph.LINK.lastAt = 0; await Ph.linkSync();
  ok('and a phone that finds the box gone drops them', !Ph.PROFILE.name && !Ph.S().me);
  ok('with its reason to the student', /stopped sharing/.test(Ph.LINK.err));

  console.log('An app that starts after the page:');
  const Q = pair(); Q.app.up = false; Q.app.name = 'Ada'; Q.app.photo = BIG;
  const Late = Q.page(js, {});
  Late.S().phone = { id, key, plans:'', at:0 };
  await Late.profileLoad(); Late.LINK.lastAt = 0; await Late.linkSync();
  ok('(closed as the page opened: nothing goes)', !(part in Q.BOX));
  Q.app.up = true; await Late.profileWatch();
  ok('the page notices it within a minute', Late.PROFILE.name === 'Ada' && Late.PROFILE.app === true);
  Late.LINK.lastAt = 0; await Late.linkSync();
  ok('and the next round sends the name and photo', (await Late.unseal(Q.BOX[part])).name === 'Ada');

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
