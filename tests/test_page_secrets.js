// What a page must never carry or send, whatever plans there are (CLAUDE.md, "Don't break these"):
// - the page key is only in the student's own page: the demo and the phone page get none, nor the copies of them
//   committed under site/, which getsimeon.com serves (review M-10);
// - a test build's key is the test's own, never the student's real one (review M-11);
// - the study page sends no counts: only the apps and the install command do (review M-13).
// Builds the template plan into a temporary folder: needs no plans of this computer's.
const fs = require('fs'), os = require('os'), path = require('path'), { execFileSync } = require('child_process');
const sandbox = require('./sandbox');   // SIMEON_DATA_DIR in a temp folder, and a guard on the real one
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const ROOT = path.join(__dirname, '..');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-secrets-'));
const build = (name, ...args) => {
  const out = path.join(TMP, name);
  execFileSync('python3', [path.join(ROOT, 'src', 'build_app.py'), '--out', out, ...args], { stdio: 'ignore' });
  return fs.readFileSync(out, 'utf8');
};
const keyOf = html => { const m = html.match(/const PAGE_KEY = "([^"]*)" \|\| "-";/); return m ? m[1] : null; };

try {
  const own = build('own.html', '--subjects', '_template');
  const demo = build('demo.html', '--subjects', '_template', '--demo');
  const phone = build('phone.html', '--subjects', 'none', '--phone');

  console.log('The page key:');
  const k = keyOf(own);
  ok('the student\'s own page has one', /^[A-Za-z0-9_-]{32,64}$/.test(k || ''), k === null ? 'no PAGE_KEY line' : `${(k || '').length} characters`);
  const testKey = (() => { try { return fs.readFileSync(path.join(process.env.SIMEON_DATA_DIR, 'page-key'), 'utf8').trim(); } catch (e) { return ''; } })();
  ok('…the test\'s own key, made in its own folder', !!testKey && k === testKey);
  const realKey = (() => { try { return fs.readFileSync(path.join(sandbox.REAL, 'page-key'), 'utf8').trim(); } catch (e) { return ''; } })();
  ok('…never the student\'s real one', !realKey || k !== realKey);
  ok('the demo has none', keyOf(demo) === '', String(keyOf(demo)).slice(0, 6));
  ok('the phone page has none', keyOf(phone) === '', String(keyOf(phone)).slice(0, 6));
  for (const f of ['site/app.html', 'site/phone.html']) {
    const p = path.join(ROOT, f);
    if (!fs.existsSync(p)) { console.log(`  SKIP  ${f} isn't in this copy`); continue; }
    const kk = keyOf(fs.readFileSync(p, 'utf8'));
    ok(`${f}, served by getsimeon.com, has none`, kk === '', kk === null ? 'no PAGE_KEY line' : `${kk.length} characters`);
  }

  console.log('\nNo counts from the study page:');
  for (const [name, html] of [['the student\'s page', own], ['the demo', demo], ['the phone page', phone]]) {
    ok(`${name} never calls /api/count`, !/api\/count|count\.js/.test(html));
  }
  // every address the page's script names on getsimeon.com: the box (phone link, recovery), the phone page, the site
  const hosts = new Set((own.match(/https?:\/\/getsimeon\.com\/[A-Za-z0-9_\/.-]*/g) || []).map(u => u.replace(/^https?:\/\/getsimeon\.com/, '')));
  const bad = [...hosts].filter(p => p.startsWith('/api/') && p !== '/api/box');
  ok('the only getsimeon.com API it names is the box', bad.length === 0, bad.join(', '));
} finally {
  fs.rmSync(TMP, { recursive: true, force: true });
}

console.log(`\n${passes} passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
