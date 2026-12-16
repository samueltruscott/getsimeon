// Simeon with no subjects — what a new copy looks like before its first /build-subject —
// and with only some of them. Builds into a temp folder; Simeon.html is left alone.
require('./sandbox');   // SIMEON_DATA_DIR in a temp folder: no build here touches the real Simeon folder
const fs = require('fs'), os = require('os'), path = require('path');
const { execFileSync, spawnSync } = require('child_process');

let fails = 0;
const ok = (l, c, d) => { if (c) console.log(`  PASS  ${l}${d ? '  → ' + d : ''}`);
  else { fails++; console.log(`  FAIL  ${l}${d ? '  → ' + d : ''}`); } };

const SRC = path.join(__dirname, '..', 'src');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-empty-'));
const build = (subjects, name) => {
  const out = path.join(TMP, name);
  execFileSync('python3', ['build_app.py', '--subjects', subjects, '--out', out], { cwd: SRC, stdio: 'ignore' });
  return fs.readFileSync(out, 'utf8');
};

// boot a built page with just enough DOM to run it
function boot(html) {
  const js = html.match(/<script>\r?\n([\s\S]*)<\/script>/)[1];
  const mk = () => ({ textContent: '', innerHTML: '', value: '', style: {}, dataset: {}, files: [], checked: false,
    classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
    addEventListener() {}, appendChild() {}, click() {}, querySelectorAll: () => [], querySelector: () => null });
  const els = {};
  const sandbox = {
    localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
    document: { body: { classList: { toggle() {}, add() {}, remove() {} } },
      getElementById: id => (els[id] = els[id] || mk()), querySelectorAll: () => [], querySelector: () => null,
      addEventListener() {}, createElement: () => mk() },
    window: { scrollTo() {}, addEventListener() {}, postMessage() {} },
    location: { protocol: 'file:', href: 'file:///x/Simeon.html' },
    navigator: { userAgent: 'Chrome/126' },
    setInterval: () => 0, setTimeout: () => 0, clearTimeout() {}, confirm: () => false,
    AudioContext: function () {}, Blob: function () {}, URL: { createObjectURL: () => 'x' },
    FileReader: function () {}, console,
  };
  const app = new Function(...Object.keys(sandbox), js +
    ';return { DATA, vHome, render, openGate, motiVisible, isGated: () => gated, CANVAS, KEY, vProg, vSettings, dashShare };')(
    ...Object.values(sandbox));
  return { app, els };
}

console.log('No subjects:');
{
  let b;
  try { b = boot(build('none', 'none.html')); } catch (e) { ok('boots', false, e.message); process.exit(1); }
  const { app, els } = b;
  ok('boots', true);
  ok('carries no subjects', app.DATA.courses.length === 0);
  ok('stays on the home screen', app.isGated() === true);
  const home = app.vHome();
  ok('says there are no plans yet', home.includes('No plans yet.'));
  ok('says how to build the first one', home.includes('/build-subject') && home.includes('Claude Code')
     && home.includes('Missing a course?') && home.includes('Simeon Mac app'));
  ok('offers no subject cards', !home.includes('class="subj"'));
  app.CANVAS.checked = true;
  ok('still offers the Canvas export card', /Missing a course\?/.test(app.vHome()) && /id="canvasCard" class="cvs"/.test(app.vHome()));
  let threw = null; try { app.render(); app.openGate(); } catch (e) { threw = e.message; }
  ok('rendering and reopening the home screen never reach for a subject', threw === null, threw || '');
  ok('…and leave the app behind it empty', !(els.wrap && els.wrap.innerHTML));
  ok('no motivational messages without a subject', app.motiVisible() === false);
}

// whichever subjects this copy has: two of them, or none in a copy that has fewer
const SUBJECTS = fs.readdirSync(path.join(SRC, 'subjects'))
  .filter(n => !/^[_.]/.test(n) && fs.existsSync(path.join(SRC, 'subjects', n, '__init__.py'))).sort();
console.log('\nSome subjects:');
if (SUBJECTS.length < 2) console.log('  (skipped: this copy has ' + (SUBJECTS.length || 'no') + ' subject' + (SUBJECTS.length === 1 ? '' : 's') + ')');
else {
  const two = SUBJECTS.slice(0, 2).join();
  const { app } = boot(build(two, 'some.html'));
  // A plan's id is usually its folder's name; an imported one keeps its own id with "-" where the folder has "_".
  ok('only the ones asked for', app.DATA.courses.map(c => c.id.replace(/-/g, '_')).sort().join() === two,
     app.DATA.courses.map(c => c.code).join(', '));
  ok('the home screen says "Pick a plan."', app.vHome().includes('Pick a plan.') && !app.vHome().includes('No plans yet'));
}

console.log('\nThe template subject (src/subjects/_template):');
{
  const page = path.join(TMP, 'template.html');
  build('_template', 'template.html');
  const r = spawnSync('node', [path.join(__dirname, 'test_subjects.js'), page]);
  const out = String(r.stdout);
  ok('builds on its own and passes every subject check', r.status === 0 && /ALL SUBJECTS VALID/.test(out),
     (out.match(/\d+ checks passed, \d+ failed/) || [out.slice(-200)])[0]);
  const templateId = boot(fs.readFileSync(page, 'utf8')).app.DATA.courses[0].id;
  ok('…and never appears in a normal build',
     !boot(build('', 'all.html')).app.DATA.courses.some(c => c.id === templateId), templateId);
}

console.log('\nNo sharing: a plan is built from the student\'s own course, so a friend gets Simeon instead:');
{
  const html = build('_template', 'own.html'), app = boot(html).app;
  const r = spawnSync('python3', ['build_app.py', '--share', '_template', '--out', path.join(TMP, 'x.html')], { cwd: SRC });
  ok('build_app.py makes no shared file', r.status !== 0 && !fs.existsSync(path.join(TMP, 'x.html')));
  ok('the page has no Add a friend\'s plan or Share this plan', !html.includes('simeon://import') && !html.includes('simeon://share') && !html.includes('importSend'));
  ok('…and Today offers Tell a friend about Simeon, which sends getsimeon.com', typeof app.dashShare === 'function' && app.dashShare().includes('Tell a friend about Simeon'));
  ok('one storage key, the student\'s own', app.KEY === 'simeon_v1');
}

console.log('\nA subject that doesn\'t exist:');
{
  const r = spawnSync('python3', ['build_app.py', '--subjects', 'be999', '--out', path.join(TMP, 'x.html')], { cwd: SRC });
  ok('the build stops and names it', r.status !== 0 && /no such subject folder: be999/.test(String(r.stderr) + String(r.stdout)));
}

fs.rmSync(TMP, { recursive: true, force: true });
console.log('\n' + (fails === 0 ? 'ALL EMPTY-SIMEON TESTS PASSED' : fails + ' FAILURE(S)'));
process.exit(fails === 0 ? 0 : 1);
