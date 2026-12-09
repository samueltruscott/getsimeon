// Keeps a node suite out of the student's real Simeon data folder (~/Library/Application Support/Simeon).
//   require('./sandbox');   // first, before anything that builds a page or runs src/*.py
// On require it points SIMEON_DATA_DIR at a temporary folder of this run's own (unless it already names one that
// isn't the real folder), so every build_app.py (and app_fixture.py) the suite starts writes its plans.json and
// page-key there, never the student's. It notes the real folder's plans.json and page-key, and if either changes
// while the suite runs, the suite fails loudly at exit. tests/sandbox.py is the same for the Python suites.
const fs = require('fs'), os = require('os'), path = require('path');

const WATCHED = ['plans.json', 'page-key'];

function realFolder() {
  const home = os.homedir();
  if (process.platform === 'win32') return path.join(process.env.APPDATA || home, 'Simeon');
  if (process.platform === 'darwin') return path.join(home, 'Library', 'Application Support', 'Simeon');
  return path.join(process.env.XDG_DATA_HOME || path.join(home, '.local', 'share'), 'Simeon');
}
const real = p => { try { return fs.realpathSync(p); } catch (e) { return path.resolve(p); } };
const stamp = folder => WATCHED.map(n => {
  try { const s = fs.statSync(path.join(folder, n)); return n + ':' + s.mtimeMs + ':' + s.size; } catch (e) { return n + ':none'; }
}).join('|');

const REAL = realFolder();
const before = stamp(REAL);
let made = null;
const given = process.env.SIMEON_DATA_DIR;
if (given && real(given) === real(REAL)) {
  console.error(`sandbox: SIMEON_DATA_DIR is the real Simeon folder (${REAL}); a test must never write there`);
  process.exit(1);
}
if (!given) {
  made = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-test-data-'));
  process.env.SIMEON_DATA_DIR = made;
}

// What changed, if a test did it: the page-key (only a build without SIMEON_DATA_DIR makes one when it's there already),
// or a plans.json pointing at a page in a temporary folder. One pointing at a real Simeon.html is a real build (the
// Simeon app, or a build in another checkout) that happened meanwhile: said, not failed.
const stampOf = n => stamp(REAL).split('|').find(x => x.startsWith(n + ':'));
const beforeOf = n => before.split('|').find(x => x.startsWith(n + ':'));
function writtenByATest() {
  if (stampOf('page-key') !== beforeOf('page-key')) return 'page-key';
  if (stampOf('plans.json') !== beforeOf('plans.json')) {
    let page = '';
    try { page = JSON.parse(fs.readFileSync(path.join(REAL, 'plans.json'), 'utf8')).page || ''; } catch (e) { return 'plans.json (unreadable now)'; }
    if (!page || !fs.existsSync(page) || page.startsWith(os.tmpdir()) || real(page).startsWith(real(os.tmpdir())) || page.includes('/simeon-')) return `plans.json (its page is now ${page})`;
    console.error(`\nsandbox: the real plans.json was rewritten meanwhile by a build of ${page}, not by this suite.`);
  }
  return null;
}

process.on('exit', () => {
  if (made) try { fs.rmSync(made, { recursive: true, force: true }); } catch (e) {}
  const what = writtenByATest();
  if (what) {
    console.error(`\nGUARD FAIL: a test wrote to the real Simeon folder (${REAL}): ${what}.`);
    process.exitCode = 1;
  }
});

module.exports = { REAL, DATA: process.env.SIMEON_DATA_DIR, check: () => writtenByATest() === null };
