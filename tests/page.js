// The page a suite reads: SIMEON_PAGE if it's set (tests/run_all.sh builds one from today's src/ into a temp folder
// and sets it; not SIMEON_HTML, which stands in for tests/app_fixture.py's page in the suites that check the old named
// plans), otherwise the repo's own Simeon.html — but only if it's at least as new as the code it's built from, so a
// suite never quietly passes against a page from before the last change (review M-2).
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
module.exports = function page() {
  if (process.env.SIMEON_PAGE) return process.env.SIMEON_PAGE;
  const p = path.join(ROOT, 'Simeon.html');
  if (!fs.existsSync(p)) {
    console.error('No Simeon.html: run `python3 src/build_app.py` first, or `bash tests/run_all.sh`, which builds one.');
    process.exit(1);
  }
  const built = fs.statSync(p).mtimeMs;
  const newer = ['src/build_app.py', 'src/squirrel.py', 'src/simeon_run.json']
    .filter(f => { try { return fs.statSync(path.join(ROOT, f)).mtimeMs > built + 1000; } catch (e) { return false; } });
  if (newer.length && !process.env.SIMEON_ALLOW_STALE) {
    console.error(`Simeon.html is older than ${newer.join(', ')}: this suite would test the page as it was before.\n` +
      'Rebuild it (python3 src/build_app.py), or run bash tests/run_all.sh. SIMEON_ALLOW_STALE=1 to go ahead anyway.');
    process.exit(1);
  }
  return p;
};
