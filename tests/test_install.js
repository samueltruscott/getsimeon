// The install command (site/install.sh), run for real against stand-in Simeon.zips, in a home folder of the test's
// own: it never deletes what's a student's own, it updates only a folder that is Simeon, and a failed update never
// leaves Simeon closed. `open` and `pkill` are stand-ins on PATH, so nothing on this Mac is opened or closed.
//
//     node tests/test_install.js
const fs = require('fs'), os = require('os'), path = require('path');
const { execFileSync, spawnSync } = require('child_process');

let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${c || !d ? '' : '  → ' + d}`); };
const ROOT = path.join(__dirname, '..');
// the repository's, or (in a copy handed out) the one at its top
const SCRIPT = [path.join(ROOT, 'site', 'install.sh'), path.join(ROOT, 'install.sh')].find(f => fs.existsSync(f));
if (!SCRIPT) { console.log('No install.sh in this copy: nothing to test.'); process.exit(0); }
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-install-'));
const H = path.join(TMP, 'home'), DEST = path.join(H, 'Simeon'), TRASH = path.join(TMP, 'trash'), BIN = path.join(TMP, 'bin');
const put = (f, text = 'x') => { fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, text); };
const there = f => fs.existsSync(path.join(DEST, f));
const trashed = () => { const out = []; const walk = d => { if (!fs.existsSync(d)) return; for (const n of fs.readdirSync(d)) { const p = path.join(d, n); fs.statSync(p).isDirectory() ? walk(p) : out.push(path.relative(TRASH, p)); } }; walk(TRASH); return out; };

// stand-ins: `open` writes down what it was asked to open; `pkill` says it found Simeon running (exit 0)
fs.mkdirSync(BIN, { recursive: true });
fs.writeFileSync(path.join(BIN, 'open'), `#!/bin/sh\necho "$@" >> "${TMP}/opened"\n`, { mode: 0o755 });
fs.writeFileSync(path.join(BIN, 'pkill'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
// …and `mdimport` writes down that macOS was told about a Simeon: with SIMEON_NO_REGISTER it never is (M-8)
fs.writeFileSync(path.join(BIN, 'mdimport'), `#!/bin/sh\necho "$@" >> "${TMP}/registered"\n`, { mode: 0o755 });

// a stand-in release: Simeon's folders, its own files, and a VERSION whose length differs per release
function release(name, version, extra = []) {
  const src = path.join(TMP, 'zips', name, 'Simeon');
  for (const f of ['local/mac-app/build/Simeon.app/Contents/Info.plist', 'src/build_app.py', 'src/subjects/__init__.py',
                   'src/subjects/README.md', 'src/subjects/_template/plan.py', 'src/subjects/_lib/x.py', 'Simeon.html', ...extra])
    put(path.join(src, f), f);
  put(path.join(src, 'VERSION'), version + '\n');
  const zip = path.join(TMP, name + '.zip');
  execFileSync('ditto', ['-c', '-k', '--keepParent', src, zip]);
  return zip;
}
const v1 = release('v1', '2026-12-01 (one)', ['local/old_module.py', 'docs/gone.md']);
const v2 = release('v2', '2026-12-08 (two two)');

const install = (zip, extra = {}) => spawnSync('bash', [SCRIPT], {
  env: { ...process.env, HOME: H, PATH: BIN + ':' + process.env.PATH, SIMEON_ZIP_URL: 'file://' + zip, SIMEON_PLAIN: '1',
         SIMEON_NO_COUNT: '1', SIMEON_NO_REGISTER: '1', SIMEON_CLEAN_IN: path.join(TMP, 'nowhere'), SIMEON_APPS_DIR: path.join(H, 'Applications'),
         SIMEON_DESKTOP_DIR: path.join(H, 'Desktop'), SIMEON_TRASH_DIR: TRASH, SIMEON_DMG_APP: path.join(TMP, 'none.app'), ...extra },
  encoding: 'utf8' });
const why = r => ((r.stdout || '') + (r.stderr || '')).trim().slice(-300);
fs.mkdirSync(path.join(H, 'Desktop'), { recursive: true });

console.log('A folder called Simeon that isn’t Simeon:');
put(path.join(DEST, 'Thesis', 'chapter1.docx'), 'my thesis');
put(path.join(DEST, 'notes.txt'), 'my notes');
let r = install(v1, { SIMEON_NO_OPEN: '1' });
ok('the install stops, and says why', r.status !== 0 && /already something called ~\/Simeon that isn't Simeon/.test(r.stderr), why(r));
ok('…and nothing in it is touched', fs.readFileSync(path.join(DEST, 'Thesis', 'chapter1.docx'), 'utf8') === 'my thesis'
   && fs.readFileSync(path.join(DEST, 'notes.txt'), 'utf8') === 'my notes' && fs.readdirSync(DEST).length === 2 && !trashed().length);
ok('…before anything is downloaded', !/Downloading/.test(r.stdout));
const sh = fs.readFileSync(SCRIPT, 'utf8');
ok('it is never rsync --delete', !/rsync[^\n]*--delete/.test(sh));

console.log('\nAn empty Simeon folder (only Finder’s .DS_Store):');
fs.rmSync(DEST, { recursive: true });
put(path.join(DEST, '.DS_Store'), '');
r = install(v1, { SIMEON_NO_OPEN: '1' });
ok('Simeon is set up in it, not inside it', r.status === 0 && there('src/build_app.py') && there('VERSION') && !there('Simeon/VERSION'), why(r));
ok('…with the list of what Simeon is made of', there('.simeon-files') && fs.readFileSync(path.join(DEST, '.simeon-files'), 'utf8').includes('local/old_module.py\n'));

console.log('\nAn update, with your own files in Simeon:');
put(path.join(DEST, 'notes.txt'), 'mine');
put(path.join(DEST, 'Thesis', 'chapter1.docx'), 'my thesis');
put(path.join(DEST, 'src', 'subjects', 'fin201', 'plan.py'), 'a plan');
put(path.join(DEST, 'src', 'subjects', '_template', 'my-idea.md'), 'mine too');
put(path.join(DEST, 'Simeon.html'), 'the page with my plans');
put(path.join(DEST, 'local', '.venv', 'bin', 'python'), 'venv');
put(path.join(DEST, 'local', 'course_context', '__pycache__', 'a.cpython-313.pyc'), 'pyc');
r = install(v2, { SIMEON_NO_OPEN: '1' });
ok('it updates', r.status === 0 && fs.readFileSync(path.join(DEST, 'VERSION'), 'utf8').includes('two two') && /Updated\./.test(r.stdout), why(r));
ok('the files Simeon no longer has go', !there('local/old_module.py') && !there('docs/gone.md') && !there('docs'));
ok('your own files stay exactly where they were', fs.readFileSync(path.join(DEST, 'notes.txt'), 'utf8') === 'mine'
   && fs.readFileSync(path.join(DEST, 'Thesis', 'chapter1.docx'), 'utf8') === 'my thesis'
   && fs.readFileSync(path.join(DEST, 'src/subjects/_template/my-idea.md'), 'utf8') === 'mine too');
ok('…and it says so', /Left 3 file\(s\) of yours in ~\/Simeon just where they were/.test(r.stdout), r.stdout);
ok('your plans, your page and the engine’s Python are left as they are', there('src/subjects/fin201/plan.py')
   && fs.readFileSync(path.join(DEST, 'Simeon.html'), 'utf8') === 'the page with my plans' && there('local/.venv/bin/python'));
ok('nothing went to the Trash', !trashed().length, trashed().join(', '));
ok('the list is now the new release’s', !fs.readFileSync(path.join(DEST, '.simeon-files'), 'utf8').includes('old_module'));

console.log('\nAn update of a Simeon from before it kept a list:');
fs.rmSync(path.join(DEST, '.simeon-files'));
put(path.join(DEST, 'local', 'leftover.py'), 'old Simeon code');
r = install(v2, { SIMEON_NO_OPEN: '1' });
const t = trashed();
ok('what it can’t tell is Simeon’s goes to the Trash, in one folder, never deleted', r.status === 0
   && t.some(f => /^Simeon update [^/]+\/local\/leftover\.py$/.test(f)) && t.some(f => /^Simeon update [^/]+\/notes\.txt$/.test(f))
   && t.some(f => /^Simeon update [^/]+\/Thesis\/chapter1\.docx$/.test(f)), t.join(', ') + ' ' + why(r));
ok('…and it says so', /to the Trash, in "Simeon update [^"]+": nothing was deleted/.test(r.stdout), r.stdout);
ok('…but never a plan, the page or the engine’s Python', there('src/subjects/fin201/plan.py') && there('Simeon.html') && there('local/.venv/bin/python'));
fs.rmSync(TRASH, { recursive: true, force: true });

console.log('\nA failed update:');
// an old copy of Simeon that can't be moved to the Trash (the Trash is a file here, so mv fails)
const olds = path.join(TMP, 'olds');
put(path.join(olds, 'Simeon.app', 'Contents', 'Info.plist'),
    '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.getsimeon.open</string></dict></plist>');
put(path.join(TMP, 'trash-is-a-file'), '');
fs.rmSync(path.join(TMP, 'opened'), { force: true });
r = install(v2, { SIMEON_CLEAN_IN: olds, SIMEON_TRASH_DIR: path.join(TMP, 'trash-is-a-file', 'x'), SIMEON_OPEN_QUIET: '1' });
ok('an old copy that can’t be moved doesn’t stop it: it finishes, and says so', r.status === 0 && /Updated\./.test(r.stdout)
   && /Couldn't move an older Simeon to the Trash/.test(r.stdout) && fs.existsSync(path.join(olds, 'Simeon.app')), why(r));
ok('…and Simeon is opened again', fs.existsSync(path.join(TMP, 'opened')) && fs.readFileSync(path.join(TMP, 'opened'), 'utf8').includes('Simeon.app'));
// a write that fails after Simeon was closed: a file in the new release where this Simeon has a folder of the student's
fs.rmSync(path.join(TMP, 'opened'), { force: true });
const v3 = release('v3', '2026-12-09 (three three three)', ['Thesis']);
put(path.join(DEST, 'Thesis', 'chapter1.docx'), 'my thesis');
r = install(v3, { SIMEON_OPEN_QUIET: '1' });
ok('a failure after Simeon was closed: it says it stopped', r.status !== 0 && /stopped partway/.test(r.stderr), why(r));
ok('…and opens Simeon again, so he isn’t left closed', fs.existsSync(path.join(TMP, 'opened')) && fs.readFileSync(path.join(TMP, 'opened'), 'utf8').includes('-g'));
ok('…and the student’s folder is still there', fs.readFileSync(path.join(DEST, 'Thesis', 'chapter1.docx'), 'utf8') === 'my thesis');
fs.rmSync(path.join(TMP, 'opened'), { force: true });
r = install(v3, { SIMEON_NO_OPEN: '1' });
ok('…but not when it was told not to open (an update on quitting)', r.status !== 0 && !fs.existsSync(path.join(TMP, 'opened')));

ok('SIMEON_NO_REGISTER=1: none of these installs told macOS about a Simeon that is about to be deleted (M-8)', !fs.existsSync(path.join(TMP, 'registered')));
ok('…and every lsregister and mdimport in the script goes through register(), which it skips',
   sh.split('\n').filter(l => /lsregister|mdimport/.test(l) && !/^\s*#/.test(l)).every(l => /^\s*(local LSREG=|\[ -x "\$LSREG" \]|mdimport "\$1")/.test(l))
   && /register\(\) \{ \[ -n "\$\{SIMEON_NO_REGISTER:-\}" \] && return 0/.test(sh));

console.log('\nThe download is checked against the release’s SHA-256:');
const sha = f => require('crypto').createHash('sha256').update(fs.readFileSync(f)).digest('hex');
const fresh = path.join(TMP, 'fresh-home');
const into = extra => install(v1, { HOME: fresh, SIMEON_DIR: path.join(fresh, 'Simeon'), SIMEON_NO_OPEN: '1',
  SIMEON_APPS_DIR: path.join(fresh, 'Applications'), SIMEON_DESKTOP_DIR: path.join(fresh, 'Desktop'), ...extra });
fs.mkdirSync(path.join(fresh, 'Desktop'), { recursive: true });
r = into({ SIMEON_ZIP_SHA256: '0'.repeat(64) });
ok('a zip that isn’t the release’s: it stops, and says so', r.status !== 0 && /isn't the Simeon we released, so nothing was installed/.test(r.stderr), why(r));
ok('…and nothing is installed', !fs.existsSync(path.join(fresh, 'Simeon')) && !fs.existsSync(path.join(fresh, 'Applications')));
r = into({ SIMEON_ZIP_SHA256: sha(v1) });
ok('the release’s own zip: it installs, and says it was checked', r.status === 0 && /Checked: this is the Simeon getsimeon\.com released\./.test(r.stdout)
   && fs.existsSync(path.join(fresh, 'Simeon', 'VERSION')), why(r));
ok('the line is pinned to a release, with a SHA-256 for each Mac',
   /^PIN_TAG="v\d{4}\.\d{2}\.\d{2}(\.\d+)?"$/m.test(sh) && /^PIN_SHA256_ARM="[0-9a-f]{64}"$/m.test(sh) && /^PIN_SHA256_INTEL="[0-9a-f]{64}"$/m.test(sh));
ok('…and downloads that release, never releases/latest', /releases\/download\/\$PIN_TAG\/\$ZIP_NAME/.test(sh) && !/releases\/latest/.test(sh));
ok('…and checks before it unzips', sh.indexOf('shasum -a 256 "$TMP/Simeon.zip"') > 0 && sh.indexOf('shasum -a 256 "$TMP/Simeon.zip"') < sh.indexOf('ditto -x -k "$TMP/Simeon.zip"'));

fs.rmSync(TMP, { recursive: true, force: true });
console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
