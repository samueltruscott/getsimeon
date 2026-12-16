// The study app in English, Swedish and Dutch: every page drawn each way, for every plan in the
// build. On-screen text that comes out exactly the same as in English — and isn't the plan's own
// content, a name, or a number — is a line with no Swedish (or Dutch): the check fails on it.
const fs = require('fs');
const html = fs.readFileSync(require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];

// ---- just enough of a browser to draw pages ----
const store = {};
const mkEl = id => ({ id, textContent: '', innerHTML: '', value: '', dataset: {}, style: {},
  classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
  addEventListener() {}, appendChild() {}, setAttribute() {}, getAttribute: () => null,
  querySelectorAll: () => [], querySelector: () => null, focus() {} });
const els = {};
global.document = { body: mkEl('body'), documentElement: mkEl('html'),
  getElementById: id => (els[id] = els[id] || mkEl(id)), querySelectorAll: () => [], querySelector: () => null,
  addEventListener() {}, removeEventListener() {}, createElement: () => mkEl('tmp') };
global.window = { scrollTo() {}, addEventListener() {}, postMessage() {}, innerWidth: 1400, innerHeight: 900 };
global.location = { protocol: 'file:', href: 'file:///x/Simeon.html', hostname: '', hash: '' };
global.history = { pushState() {}, replaceState() {} };
global.localStorage = { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem() {} };
global.setInterval = () => 0; global.setTimeout = () => 0; global.clearTimeout = () => {};
global.confirm = () => false; global.alert = () => {};
global.requestAnimationFrame = () => 0; global.cancelAnimationFrame = () => {};

let A;
try {
  A = new Function(js + `
    return { DATA, S, langApply, getSV: () => SV, getNL: () => NL, C, setCtx: (v, c) => { view = v; ctx = c || {}; },
      views: { dash: vDash, plan: vPlan, day: vDay, q: vQ, practice: vPractice, ref: vRef, prog: vProg,
               settings: vSettings, cards: vCards, notes: vNotes, map: vMap, board: vBoard, canvas: vCanvas,
               worked: vWorked },
      vHome, navItems, whatsNew, motiPool, remCard, linkCard, canvasInner, banners };`)();
} catch (e) { console.log('BOOT FAILED: ' + e.message); process.exit(1); }

let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

// ---- what a page says: its text, and the text of its titles, labels and placeholders ----
const ENT = { amp: '&', lt: '<', gt: '>', quot: '"', rsquo: '’', lsquo: '‘', ldquo: '“', rdquo: '”',
              mdash: '—', ndash: '–', nbsp: ' ', middot: '·', rarr: '→', times: '×', plus: '+', hellip: '…' };
const decode = s => s.replace(/&(#\d+|[a-z]+);/g, (m, e) => e[0] === '#' ? String.fromCharCode(+e.slice(1)) : (ENT[e] ?? m));
function pieces(h){
  h = String(h).replace(/<(script|style|svg)[\s\S]*?<\/\1>/g, ' ');
  const out = [];
  h.replace(/\b(?:title|placeholder|aria-label)="([^"]*)"/g, (_, v) => { out.push(v); return ''; });
  h.replace(/<[^>]*>/g, '\u0000').split('\u0000').forEach(t => out.push(t));
  return out.map(t => decode(t).replace(/\s+/g, ' ').trim()).filter(t => /[A-Za-zÅÄÖåäöëïéè]{2}/.test(t));
}

// The plan's own words — everything in DATA — are the plan's language, not the app's.
// A plan's rich text is split by its own tags, so each fragment counts as the plan's too; and by its
// lines, as the student's own notes are shown (one string, a line a paragraph).
const content = [];
(function walk(v){ if(typeof v === 'string') v.split(/<[^>]*>|\n/).forEach(x => content.push(decode(x).replace(/\s+/g, ' ').trim()));
  else if(v && typeof v === 'object') Object.values(v).forEach(walk); })(A.DATA);
const own = new Set(content.filter(Boolean));
const blob = content.join('\n');
// Names, and words that are the same in both languages
const SAME = new Set(['Simeon', 'Canvas', 'Anki', 'PDF', '+ PDF', 'Pomodoro', 'Beta', 'Auto', 'Tips', 'English',
  'Svenska', 'Nederlands', 'Flashcards', 'Block', 'Chrome', 'ChatGPT', 'Claude', 'Claude Code', 'Codex', 'Zoom', 'Status', 'Plan', 'Version',
  'getsimeon.com', 'bug@getsimeon.com', 'min', 'Safari', 'Messages', 'WhatsApp', 'X', 'LinkedIn', 'Reddit', 'Orange', 'Max', 'OK']);
// …and words Dutch shares with English
const SAME_NL = new Set(['Start', 'Focus', 'Later', 'Dashboard', 'Browser', 'Model', 'Vision', 'Plan', 'Status', 'Tijd', 'Auto',
  'Simeon:', 'Bugs', 'Start →', 'Focus & Simeon', 'Export', 'Update', 'Updates', 'Chat', 'Chats', 'Notitie', 'Open', 'Open Canvas', 'Opus', 'Sonnet', 'Haiku']);
// One piece of the page is the plan's when it is one of the plan's strings, a long stretch of
// its prose, or its strings and numbers joined up: "Past Exam 2 · Q4", "Growth 12", "← Plan".
const bit = t => !t || SAME.has(t) || /^\/[a-z-]+$/.test(t) || own.has(t) || (t.length >= 30 && blob.includes(t)) || /^[\d\s.,:%½¼¾]*h?$/.test(t);
const joined = [...own].filter(x => /[\s\d]/.test(x) && x.length >= 2).sort((a, b) => b.length - a.length);
const minus = t => { joined.forEach(w => { if(t.includes(w)) t = t.split(w).join(' · '); }); return t; };
const same = t => bit(t) || minus(t).split(/\s*[·—→←↑↓×＋+]\s*|\s+(?=\d)|(?<=\d)\s+/).map(x => x.trim()).every(bit);
const bitNl = t => bit(t) || SAME_NL.has(t);
const sameNl = t => bitNl(t) || minus(t).split(/\s*[·—→←↑↓×＋+]\s*|\s+(?=\d)|(?<=\d)\s+/).map(x => x.trim()).every(bitNl);

function both(label, draw){
  A.S.lang = 'en'; A.langApply();
  let en, sv;
  try { en = draw(); } catch (e) { ok(`${label}: draws in English`, false, e.message); return; }
  A.S.lang = 'sv'; A.langApply();
  try { sv = draw(); } catch (e) { ok(`${label}: draws in Swedish`, false, e.message); return; }
  const svSet = new Set(pieces(sv));
  const left = [...new Set(pieces(en))].filter(t => svSet.has(t) && !same(t));
  ok(`${label}`, !left.length, left.slice(0, 6).map(t => JSON.stringify(t.slice(0, 70))).join(', '));
  A.S.lang = 'nl'; A.langApply();
  let nl;
  try { nl = draw(); } catch (e) { ok(`${label}: draws in Dutch`, false, e.message); return; }
  const nlSet = new Set(pieces(nl));
  const leftNl = [...new Set(pieces(en))].filter(t => nlSet.has(t) && !sameNl(t));
  ok(`${label} (Dutch)`, !leftNl.length, leftNl.slice(0, 6).map(t => JSON.stringify(t.slice(0, 70))).join(', '));
}

console.log('Every page, for every plan, in both languages:');
A.DATA.courses.forEach(c => {
  A.S.course = c.id;
  const has = { cards: c.flashcards && (c.flashcards.cards || []).length, notes: c.notes && (c.notes.sections || []).length,
                worked: (c.worked || []).length };
  Object.entries(A.views).forEach(([v, draw]) => {
    if(has[v] === 0 || (v in has && !has[v])) return;
    const ctx = v === 'day' ? { day: 1 } : v === 'q' ? { id: c.questions[0].id } : {};
    both(`${c.code} · ${v}`, () => { A.setCtx(v, Object.assign({}, ctx)); return draw(); });
  });
  both(`${c.code} · the sidebar`, () => A.navItems().map(n => `<b>${n.label}</b><i>${n.sub}</i>`).join(''));
});
both('the plan picker', () => A.vHome());
both('the Canvas export card', () => A.canvasInner());
if(A.DATA.courses.length) both('the reminders', () => A.remCard());
A.S.lang = 'sv'; A.langApply();
ok('Svenska is Swedish', A.getSV() === true);
A.S.lang = 'en'; A.langApply();
ok('English is English', A.getSV() === false);
A.S.lang = 'auto';
Object.defineProperty(global, 'navigator', { value: { languages: ['sv-SE', 'en'] }, configurable: true, writable: true }); A.langApply();
ok('Auto, in a Swedish browser, is Swedish', A.getSV() === true);
Object.defineProperty(global, 'navigator', { value: { languages: ['en-GB'] }, configurable: true, writable: true }); A.langApply();
ok('…and in an English one, English', A.getSV() === false);
Object.defineProperty(global, 'navigator', { value: { languages: ['nl-NL', 'en'] }, configurable: true, writable: true }); A.langApply();
ok('…and in a Dutch one, Dutch', A.getNL() === true && A.getSV() === false);
A.S.lang = 'nl'; A.langApply();
ok('Nederlands is Dutch', A.getNL() === true);
if(A.DATA.courses.length) ok('the motivational messages come in Swedish too', (() => { A.S.lang = 'sv'; A.langApply();
  const p = A.motiPool(); return p.some(x => /Du behöver inte känna dig redo/.test(x)) && !p.some(x => /You don't need to feel ready/.test(x)); })());
if(A.DATA.courses.length) ok('…and in Dutch', (() => { A.S.lang = 'nl'; A.langApply();
  const p = A.motiPool(); return p.some(x => /Je hoeft je niet klaar te voelen/.test(x)) && !p.some(x => /You don't need to feel ready/.test(x)); })());

// mapper.js's progress steps and error codes are worded by each app (the Canvas export, D-8): one that's
// missing in an app would show its English text there
{
  const root = require('path').join(__dirname, '..'), rd = f => fs.readFileSync(require('path').join(root, f), 'utf8');
  const mapper = rd('extension/mapper.js'), page = rd('src/build_app.py'), win = rd('desktop/ui/app.js'),
        mac = rd('local/mac-app/Sources/CanvasExport.swift');
  const said = new Set([...mapper.matchAll(/\b(?:step|code): '(\w+)'/g)].map(m => m[1]));
  const lacking = [...said].filter(k => !new RegExp(`\\b${k}: \\(\\) =>`).test(page.slice(page.indexOf('function canvasSays')))
    || !new RegExp(`\\b${k}: \\(\\) =>`).test(win.slice(win.indexOf('function exportSays')))
    || !mac.includes(`case "${k}"`));
  ok(`every step and code mapper.js sends is worded on the page, on Windows and on the Mac (${said.size})`, said.size > 10 && !lacking.length, lacking.join(', '));
  // a label typed in the CSS (content:"…") has its Swedish and Dutch beside it
  const css = page.slice(0, page.indexOf('</style>'));
  const typed = [...css.matchAll(/^([.#][\w-]+(?:::?[\w-]+)*)\{content:"[A-Za-z][^"]*"/gm)].map(m => m[1]);
  const half = typed.filter(sel => !css.includes(`html[lang="sv"] ${sel}{content:`) || !css.includes(`html[lang="nl"] ${sel}{content:`));
  ok(`words typed into the CSS come in Swedish and Dutch too (${typed.length})`, !half.length, half.join(', '));
}

console.log(`\n${passes} checks passed, ${fails} failed.`);
process.exit(fails ? 1 : 0);
