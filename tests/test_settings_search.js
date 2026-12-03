// Settings' search (setFind on the page, sfPaint in the Windows app): what it finds and in what order, that the words it
// offers and adds to are the settings' own in all three languages, and that the line is drawn over the list. Reading the page
// and landing on a row need a real page: the Mac app's half is in local/mac-app/tests/test_build_runner.swift.
const fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
const src = fs.readFileSync(path.join(root, 'src', 'build_app.py'), 'utf8');
const win = fs.readFileSync(path.join(root, 'desktop', 'ui', 'app.js'), 'utf8');
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const mk = id => ({ id, textContent: '', innerHTML: '', value: '', dataset: {}, style: {},
  classList: { add() {}, remove() {}, toggle() {}, contains: () => false }, addEventListener() {}, appendChild() {},
  setAttribute() {}, getAttribute: () => null, querySelectorAll: () => [], querySelector: () => null });
const els = {}, store = {};
const env = {
  document: { body: mk('body'), documentElement: mk('html'), getElementById: id => (els[id] = els[id] || mk(id)),
    querySelectorAll: () => [], querySelector: () => null, addEventListener() {}, createElement: () => mk('x') },
  window: { scrollTo() {}, addEventListener() {}, postMessage() {} },
  location: { protocol: 'file:', href: 'file:///x/Simeon.html', hostname: '', hash: '' },
  history: { pushState() {}, replaceState() {} },
  localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(k) { delete store[k]; } },
  confirm: () => true, alert() {}, requestAnimationFrame: () => 0, cancelAnimationFrame() {},
  setInterval: () => 0, setTimeout: () => 0, clearTimeout() {},
  fetch: async () => ({ ok: false, status: 404, json: async () => ({}) }),
};
const names = Object.keys(env);
const A = new Function(...names, js + `
  return { setFindMatch, setFold, setFindHTML, setRecents, SETF, S: () => S };`)(...names.map(n => env[n]));

const items = [
  { sec: 'look', secName: 'How Simeon looks', label: 'Theme', hint: 'Auto Light Dark Midnight dark mode' },
  { sec: 'look', secName: 'How Simeon looks', label: 'Text size', hint: 'bigger smaller' },
  { sec: 'more', secName: 'Language and help', label: 'Language', hint: 'Auto English Svenska' },
  { sec: 'time', secName: 'Your time', label: 'Study reminders', hint: 'notifications' },
  { sec: 'safe', secName: 'Backups and devices', label: 'Reminders of backups', hint: '' },
  { sec: 'time', secName: 'Your time', label: 'Days you can\'t study', hint: 'holiday' },
];
const find = q => A.setFindMatch(items, q).map(i => i.label);
ok('nothing typed finds nothing (the list offers Suggestions instead)', find('').length === 0 && find('   ').length === 0);
ok('a word a setting doesn\'t use finds it', find('dark mode')[0] === 'Theme' && find('holiday')[0] === 'Days you can\'t study');
ok('a choice in its control finds it', find('svenska')[0] === 'Language');
ok('a name that starts with it comes before one that has it later', find('rem').join() === 'Reminders of backups,Study reminders');
ok('capitals and accents don\'t matter', find('LÁNG')[0] === 'Language');
ok('every word has to be there', find('reminders zebra').length === 0 && find('zebra').length === 0);
ok('its section\'s name counts: how theme', find('how theme')[0] === 'Theme');
ok('the middle of a word in what\'s said about it doesn\'t', find('ight').length === 0);

const h = A.setFindHTML();
ok('the line says what it searches, for a screen reader', h.includes('role="combobox"') && h.includes('aria-label="Search Settings"'));
A.SETF.q = '"><b>'; const esc = A.setFindHTML(); A.SETF.q = '';
ok('what\'s typed is escaped when the line is drawn again', !esc.includes('"><b>'));
A.S().setRecent = 'nonsense';
ok('an old or odd save has no recents, and doesn\'t break', Array.isArray(A.setRecents()) && A.setRecents().length === 0);

// the words it offers and adds to go by a setting's name: each has to be that setting's own name, in all three languages
const triple = /tr\(\s*"((?:[^"\\]|\\.)*)",\s*"((?:[^"\\]|\\.)*)",\s*"((?:[^"\\]|\\.)*)"\)/g;
function same(file, from, to, label) {
  const a = file.indexOf(from), b = file.indexOf(to, a), part = file.slice(a, b), out = [];
  for (const line of part.split('\n')) {
    const m = [...line.matchAll(triple)];
    if (m.length) m.slice(0, label(line)).forEach(x => out.push(x));
  }
  const rest = file.slice(0, a) + file.slice(b);
  return out.filter(x => !rest.includes(x[0].replace(/\s+/g, ' ').trim()) && !rest.replace(/\s+/g, ' ').includes(x[0].replace(/\s+/g, ' ')));
}
const page = same(src, 'function setAlso(){', 'function setFindScan(){', line => line.includes('["Simeon"') ? 0 : line.includes('setSuggest') || line.includes('tr("Theme", "Tema", "Thema"), tr("Language"') ? 9 : 1);
ok('the page: each name it goes by is a setting\'s own, word for word in all three languages', page.length === 0, page.map(x => x[1]).join(' | '));
const desk = same(win, 'function sfAlso() {', 'function settingFinds() {', () => 1);
ok('the Windows app: the same', desk.length === 0, desk.map(x => x[1]).join(' | '));
ok('the Windows app reads every section', win.includes('settingsSections().forEach') && win.includes('box.innerHTML = settingsBody(tab)'));

console.log(`\n${fails ? fails + ' FAILED, ' : ''}${passes} passed`);
process.exit(fails ? 1 : 0);
