// The Desk (Simeon Canvas, as it was called), the page's half, without a browser: the PDF reader built into the page
// (and left out where there is no Canvas), how a PDF is laid out on the board, and what
// comes back from Simeon. Drawing and highlighting need a real browser; those were run in
// headless Chrome, from the file, when the Canvas was built.
require('./sandbox');   // SIMEON_DATA_DIR in a temp folder: no build here touches the real Simeon folder
const fs = require('fs'), os = require('os'), path = require('path'), zlib = require('zlib');
const { execFileSync } = require('child_process');

let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const SRC = path.join(__dirname, '..', 'src');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'simeon-canvas-'));
const build = (args, name) => {
  const out = path.join(TMP, name);
  execFileSync('python3', ['build_app.py', ...args, '--out', out], { cwd: SRC, stdio: 'ignore' });
  return fs.readFileSync(out, 'utf8');
};
const block = (html, id) => { const m = html.match(new RegExp(`<script type="application/octet-stream" id="${id}">([^<]*)</script>`)); return m && m[1]; };

console.log('The PDF reader in the page:');
const html = build(['--subjects', '_template'], 'plan.html');
const lib = block(html, 'pdfjsLib'), worker = block(html, 'pdfjsWorker');
ok('PDF.js and its worker are built in, as inert data', !!lib && !!worker);
const libJs = lib && zlib.gunzipSync(Buffer.from(lib, 'base64')).toString();
const workerJs = worker && zlib.gunzipSync(Buffer.from(worker, 'base64')).toString();
const vend = f => fs.readFileSync(path.join(SRC, 'vendor', 'pdfjs', f), 'utf8');
ok('…exactly the vendored library, once unpacked', libJs === vend('pdf.min.mjs'));
ok('the worker runs as a classic script: its export became what PDF.js looks for',
   !!workerJs && !/export\{/.test(workerJs.slice(-400)) && /globalThis\.pdfjsWorker=\{WorkerMessageHandler:\w+\};$/.test(workerJs));
ok('…and is otherwise the vendored worker', workerJs.length > vend('pdf.worker.min.mjs').length - 60);
ok('the page starts a classic worker (a module one won\'t start from a file)', /workerPort = new Worker\(worker\)/.test(html));
ok('PDFs are never run as code', /isEvalSupported: false/.test(html));
ok('the phone page carries no PDF reader', !block(build(['--phone', '--subjects', 'none'], 'phone.html'), 'pdfjsLib'));

// boot the page far enough to call its functions
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
const mk = () => ({ textContent: '', innerHTML: '', value: '', style: {}, dataset: {}, files: [], checked: false,
  classList: { add() {}, remove() {}, toggle() {}, contains: () => false }, setAttribute() {},
  addEventListener() {}, appendChild() {}, click() {}, insertAdjacentHTML() {}, remove() {}, querySelectorAll: () => [], querySelector: () => null });
const els = {};
const sandbox = {
  localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
  document: { body: { classList: { toggle() {}, add() {}, remove() {} } }, getElementById: id => (els[id] = els[id] || mk()),
    querySelectorAll: () => [], querySelector: () => null, addEventListener() {}, createElement: () => mk() },
  window: { scrollTo() {}, addEventListener() {}, postMessage() {} },
  location: { protocol: 'file:', href: 'file:///x/Simeon.html', hostname: '' }, navigator: { userAgent: 'Chrome/126' },
  setInterval: () => 0, setTimeout: () => 0, clearTimeout() {}, confirm: () => false,
  AudioContext: function () {}, Blob: function () {}, URL: { createObjectURL: () => 'x' }, FileReader: function () {}, console,
};
const A = new Function(...Object.keys(sandbox), js + `;return { DATA, navItems, openCourse, vCanvas, cvState, cvPages, cvPdfH,
  cvParseCards, cvEdge, cvLinks, cvCarry, cvMin, cvBox, CV_MIN, cvMark, cvRecolor, cvUnmark, cvHlHTML, cvSearch, cvKind, cvJpegPdf, cvB64, cvUnB64, CV, CV_PW, CV_HEAD, CV_GAP, bdRich, setView: v => { view = v; } };`)(...Object.values(sandbox));

console.log('\nThe page:');
A.openCourse(A.DATA.courses[0].id);
ok('every plan has a Desk page', A.navItems().some(n => n.v === 'canvas'));
const page = A.vCanvas();
ok('it opens empty, with a way to add a PDF, a picture or a document', /Drop a PDF, picture or document here/.test(page) && /cvPick\(\)/.test(page)
   && /accept="application\/pdf,\.pdf,image\/\*,\.doc,\.docx/.test(page));
ok('…notes, areas, arrows and search', ['cvAddNote()', 'cvAddArea()', 'cvArrowTool()', 'cvSearch('].every(s => page.includes(s)));
ok('…and says the files stay on this Mac, kept in the plan\'s folder, not in backups', /in this browser, and with the Simeon app open, in the plan's own folder too/.test(page) && /not the files themselves/.test(page));

console.log('\nLaying out a PDF:');
const p = { id: 'p1', file: 'f1', name: 'Slides', n: 3, r: [0.707, 0.707, 1.414], x: 0, y: 0 };
const g = A.cvPages(p);
ok('each page is as tall as its own shape, at the board\'s page width',
   g[0].h === Math.round(A.CV_PW * 0.707) && g[2].h === Math.round(A.CV_PW * 1.414));
ok('…one under another, below the PDF\'s bar', g[0].y === A.CV_HEAD && g[1].y === g[0].y + g[0].h + A.CV_GAP);
ok('the PDF is as tall as its pages', A.cvPdfH(p) === g[2].y + g[2].h);
const e = A.cvEdge({ x: 0, y: 0, w: 100, h: 50 }, 300, 25);
ok('an arrow leaves a box at its edge, not its middle', e[0] === 100 && e[1] === 25, e.join(','));

console.log('\nWhat Simeon sends back:');
const fc = A.cvParseCards('Q: What is the current ratio? A: Current assets over current liabilities.\n' +
  '2. Q: Quick ratio leaves out? A: Inventories.\n- Q: Rule of thumb? || A: Above one.\nSome other line.');
ok('flashcards are read line by line, numbered or not', fc.length === 3 && fc[1].a === 'Inventories.' && fc[2].q === 'Rule of thumb?',
   JSON.stringify(fc.map(f => f.q)));
ok('…and a page with nothing worth a card gives none', A.cvParseCards('This is a title slide.').length === 0);
const c = A.DATA.courses[0];
A.CV.text.f1 = { name: 'Slides', text: [c.plan[0].title + ' ' + c.plan[0].focus + ' ' + (c.questions[0].prompt || ''), '', ''] };
A.cvState().pdfs.push(p);
A.cvLinks('p1', 0);
const links = A.cvState().cards.find(x => x.kind === 'links');
ok('"In your plan" finds the plan\'s own day for a page that talks about it', !!links && /bdGo\('day','1'\)/.test(links.links),
   links && links.links.replace(/<[^>]+>/g, '').slice(0, 90));

console.log('\nMoving things, and folding a PDF away:');
ok('every kind of thing has a round handle to drag it by', ['cvPdfHTML', 'cvNoteHTML', 'cvAreaHTML', 'cvCardHTML']
   .every(f => new RegExp('function ' + f + '[\\s\\S]{0,1600}cvMoveBtn\\(').test(html)));
ok('…which keeps its size on screen at any zoom', /scale\(var\(--inv,1\)\)/.test(html) && /setProperty\("--inv"/.test(html));
ok('the zoom buttons\' box doesn\'t stretch over the board (it once caught every click on the right)',
   /\.cvWrap \.cvCtl\{top:12px;bottom:auto;[^}]*pointer-events:none\}/.test(html));
const st = A.cvState();
st.cards.length = 0; st.notes.length = 0;
st.cards.push({ id: 'c1', kind: 'page', pdf: 'p1', page: 0, x: 690, y: 40, h: 200, t: [] });
st.notes.push({ id: 'n1', x: 690, y: 300, text: 'beside it' }, { id: 'n2', x: -4000, y: 0, text: 'far away' });
const carry = A.cvCarry(p).map(x => x.id).sort().join(',');
ok('a PDF carries its chats, and the notes beside it, not the ones elsewhere', carry === 'c1,n1', carry);
A.cvMin('p1', true);
ok('minimised, it folds them away with it', p.min === true && st.cards[0].hid === 'p1' && st.notes[0].hid === 'p1' && !st.notes[1].hid);
ok('…and its icon is where they are drawn to', A.cvBox('c1').w === A.CV_MIN[0] && A.cvBox('c1').x === p.x);
p.x += 500; p.y += 100;
A.cvMin('p1', false);
ok('opened again, they come back around it, wherever it went', st.cards[0].x === 1190 && st.cards[0].y === 140
   && st.notes[0].x === 1190 && st.notes[0].y === 400 && !st.cards[0].hid && st.notes[1].x === -4000);

console.log('\nHighlighting:');
ok('the top bar has a highlighter, with four colours', /onclick="cvPen\(\)"/.test(A.vCanvas()) && (A.vCanvas().match(/onclick="cvColor\('/g) || []).length === 4);
A.CV.sel = { pdf: 'p1', page: 1, text: 'current ratio', rects: [[0.1, 0.2, 0.3, 0.02]] };
A.cvMark('green');
const hl = A.cvState().marks;
ok('a selection becomes a highlight, in the colour picked', hl.length === 1 && hl[0].color === 'green' && hl[0].text === 'current ratio' && A.CV.sel === null);
const drawn = A.cvHlHTML('p1', 1);
ok('…drawn on its page, where it was', /class="cvMark c-green"/.test(drawn) && /left:10\.00%;top:20\.00%;width:30\.00%/.test(drawn));
A.cvRecolor(hl[0].id, 'pink');
ok('it can be recoloured', A.cvState().marks[0].color === 'pink');
ok('the selection bar offers highlighting and Ask Simeon', /cvMark\('\$\{c\}'\)/.test(html) && /cvAskSel\(\(this\.previousElementSibling\|\|\{\}\)\.value\|\|''\)">\$\{tr\("Ask Simeon"/.test(html));
ok('…with a line to type a question on, or just ask', /class="askIn"[^>]*placeholder="\$\{tr\("Add to your question, or just ask/.test(html) && /cvAskSel\(this\.value\)/.test(html));
ok('a Desk thing is deleted with the bin, in two clicks, never a dialog', (html.match(/onclick="cvBin\(this,/g) || []).length === 4 && !/confirm\(tr\(`Take/.test(html));
ok('a PDF can have its own name on the Desk, the file keeping its own', /function cvTitle\(p\)\{ return \(p && \(p\.label \|\| p\.name\)\)/.test(html) && /document: p\.name/.test(html));
ok('the Desk takes PDFs, pictures and documents, and nothing else', A.cvKind({name: 'a.pdf', type: ''}) === 'pdf'
   && A.cvKind({name: 'IMG_1.HEIC', type: ''}) === 'image' && A.cvKind({name: 'x', type: 'image/png'}) === 'image'
   && A.cvKind({name: 'Notes.docx', type: ''}) === 'doc' && A.cvKind({name: 'old.doc', type: ''}) === 'doc' && A.cvKind({name: 'x.zip', type: ''}) === '');
{ const jpg = new Uint8Array([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]), pdf = A.cvJpegPdf(jpg, 400, 300), t = Buffer.from(pdf).toString('latin1');
  const xref = +t.match(/startxref\n(\d+)/)[1], offs = [...t.slice(xref).matchAll(/(\d{10}) 00000 n/g)].map(m => +m[1]);
  ok('a picture becomes a one-page PDF, every object where its table says', t.startsWith('%PDF-1.4') && t.slice(xref).startsWith('xref')
     && offs.length === 5 && offs.every((o, k) => t.slice(o).startsWith(`${k + 1} 0 obj`)) && /\/Width 400 \/Height 300/.test(t) && /\/MediaBox \[0 0 842\.00 631\.50\]/.test(t)); }
ok('files go to the app as base64 and come back the same', Buffer.from(A.cvUnB64(A.cvB64(new Uint8Array(70000).map((_, i) => i % 251)))).equals(Buffer.from(new Uint8Array(70000).map((_, i) => i % 251))));
ok('kept in the plan\'s folder with the app open, restored from it, and dropped from it with the file', /\/desk\/keep/.test(html) && /\/desk\/file\?plan=/.test(html) && /\/desk\/drop/.test(html) && /ASK\.desk = !!\(j && j\.ok && j\.desk\)/.test(html));
{ const st = A.cvState(), was = st.pdfs.slice();
  st.pdfs.splice(0, st.pdfs.length, {id: 'pn', name: 'canvas-reading', label: 'Week 3 reading', file: 'fn', n: 2});
  A.CV.text.fn = {text: ['Retrieval practice works.', 'Nothing here.']};
  A.cvSearch('week 3'); const byName = A.CV.hits[0];
  A.cvSearch('canvas-read'); const byFile = A.CV.hits[0];
  A.cvSearch('retrieval'); const byText = A.CV.hits[0];
  ok('search finds a PDF by its Desk name, its file\u2019s name and its text', byName && byName.named && byFile && byFile.named && byFile.file === 'canvas-reading'
     && byText && !byText.named && byText.i === 0);
  st.pdfs.splice(0, st.pdfs.length, ...was); delete A.CV.text.fn; A.cvSearch(''); }
ok('highlighting works without the Mac app (only asking needs it)', /if\(view === "canvas"\) return cvSelectionUp\(\);\n[\s\S]{0,120}?if\(\(!ASK\.up/.test(html));
A.cvUnmark(A.cvState().marks[0].id);
ok('…and removed', A.cvState().marks.length === 0);

// the website (site/) isn't in a copy made to hand out: its demo board is checked only here
if (fs.existsSync(path.join(__dirname, '..', 'site', 'demo', 'canvas.json'))) {
console.log('\nThe public demo\'s example board:');
const SITE = path.join(__dirname, '..', 'site', 'demo');
const spec = JSON.parse(fs.readFileSync(path.join(SITE, 'canvas.json'), 'utf8'));
const deploy = JSON.parse(fs.readFileSync(path.join(SRC, 'deploy.json'), 'utf8'));
ok('deploy.json points the demo at it, where the site serves it', deploy.canvas === '/site/demo/canvas.json');
ok('…and its PDFs are there', spec.pdfs.every(f => fs.existsSync(path.join(SITE, f.url))), spec.pdfs.map(f => f.url).join(', '));
ok('it shows every kind of thing: highlights, answers, flashcards, notes, an area, an arrow, a minimised PDF',
   spec.marks.length >= 2 && spec.cards.some(c => c.kind === 'hl' && c.t.length >= 2) && spec.cards.some(c => c.kind === 'cards' && c.fc.length)
   && spec.cards.some(c => c.kind === 'page') && spec.notes.length && spec.areas.length && spec.arrows.length && spec.pdfs.some(f => f.min));
ok('every highlight is somewhere on its page', spec.marks.concat(spec.cards.filter(c => c.rects)).every(m =>
   m.rects.length && m.rects.every(r => r.every(n => n >= 0 && n <= 1))));
ok('its answers link only to what any plan has', spec.cards.every(c => c.t.every(m => !/\[\[(q|topic|day):/.test(m.a))));
ok('the app only lays it out on the demo\'s own hosts', /if\(!onDemo\(\) \|\| !d \|\| !d\.canvas \|\| CS\(\)\.cvDemo \|\| CV\.seeding\) return;/.test(html));
ok('…where the board says it\'s a demo, and that asking needs the Mac app', /This is a demo board\./.test(html) && /needs the free\s+<b>Simeon Mac app<\/b>/.test(html));
ok('…and only counts it done once it has worked (a failed load tries again next time)',
   /CS\(\)\.cvDemo = true;\s+\/\/ done, only now it has worked/.test(html) && /if\(!r\.ok\) throw/.test(html));
{ const tracked = execFileSync('git', ['ls-files', 'site/demo'], { cwd: path.join(__dirname, '..') }).toString();
  ok('the sample PDFs are in git, so the site has them (*.pdf is ignored everywhere else)',
     spec.pdfs.every(f => tracked.includes('site/demo/' + f.url)), tracked.trim().split('\n').join(', ')); }
ok('the samples are our own writing, not any course\'s', !/be302|be502|Accounting|Macro/i.test(fs.readFileSync(path.join(SITE, 'canvas.json'), 'utf8')));

}

fs.rmSync(TMP, { recursive: true, force: true });
console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
