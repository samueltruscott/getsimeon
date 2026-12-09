// Flashcards, Spaced repetition: FSRS-6 (open-spaced-repetition, the scheduler Anki uses) checked against its
// published formulas, and the mode itself: today's cards, Again and Good, the exam as the last day, kept apart from Just practise.
require('./clock').pinDay(14);   // whatever the date, an afternoon: never late evening, across midnight or a clock change (M-4)
const fs = require('fs');
const html = fs.readFileSync(require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const store = {};
const mk = id => { const cls = new Set(); return { id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
  classList:{ add: c => cls.add(c), remove: c => cls.delete(c), toggle(){}, contains: c => cls.has(c) }, addEventListener(){}, appendChild(){},
  setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null,
  getContext: () => ({ clearRect(){}, fillRect(){} }) }; };
const els = {};
let reduce = false, fetchImpl = async () => { throw new Error('no network'); };
const env = {
  document: { body: mk('body'), documentElement: mk('html'), getElementById: id => id === 'boot' ? null : (els[id] = els[id] || mk(id)),
    querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
  window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
  location: { protocol:'file:', href:'file:///Users/me/Simeon/Simeon.html#/x', hostname:'', hash:'', reload(){} },
  history: { pushState(){}, replaceState(){} },
  localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
  confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0,
  matchMedia: () => ({ matches: reduce }),
  fetch: (...a) => fetchImpl(...a),
};
const names = Object.keys(env);
const A = new Function(...names, js + `
  return { S: () => S, DATA: () => DATA, C, CS, render, setCtx: (v, c) => { S.view = v; ctx = c; }, getCtx: () => ctx, vCards, cardsPhone,
    cardRound, cardGrade, cardFlip, cardKey, cardMode, srsMode, srsMoreNew, srsQueue, srsWhen, fsrsNext, fsrsR, fsrsIvl, srsDue,
    FSRS_W, FSRS_NEW, DAY_MS, isoOf, examDateOf };`)(...names.map(n => env[n]));

const c = A.DATA().courses[0];
if(!c){ require('./skip')('no plan in this copy'); }
A.S().course = c.id;
c.flashcards = JSON.parse(fs.readFileSync(require('path').join(__dirname, '..', 'src', 'subjects', '_template', 'flashcards.json'), 'utf8'));
const cards = c.flashcards.cards, N = cards.length;
const W = A.FSRS_W, D = A.DAY_MS, near = (a, b, e = 1e-6) => Math.abs(a - b) < e;

// ---- FSRS, against its published formulas ----
ok('FSRS-6: twenty-one default parameters', W.length === 21);
ok('a card is 90% remembered after its stability in days', near(A.fsrsR(5, 5), 0.9) && near(A.fsrsR(0, 5), 1));
ok('…so at 90% the interval is the stability itself', near(A.fsrsIvl(7.3), 7.3, 1e-9));
const t0 = new Date(2026, 0, 10, 9).getTime();
const g1 = A.fsrsNext(null, 1, t0), g3 = A.fsrsNext(null, 3, t0);
ok('a new card: stability w0 after Again, w2 after Good', near(g1.s, W[0]) && near(g3.s, W[2]));
ok('…and difficulty D0(G) = w4 - e^(w5(G-1)) + 1', near(g3.d, W[4] - Math.exp(W[5] * 2) + 1) && near(g1.d, W[4]));
const later = A.fsrsNext({s: g3.s, d: g3.d, last: t0}, 3, t0 + 3 * D);
const R = A.fsrsR(3, g3.s);
ok('Good, days later: S·(e^w8·(11-D)·S^-w9·(e^(w10(1-R))-1)+1)',
   near(later.s, g3.s * (Math.exp(W[8]) * (11 - g3.d) * Math.pow(g3.s, -W[9]) * (Math.exp(W[10] * (1 - R)) - 1) + 1)) && later.s > g3.s);
const lapse = A.fsrsNext({s: 20, d: 5, last: t0}, 1, t0 + 25 * D);
ok('Again, days later: stability falls, and never above what it was', lapse.s < 20 && lapse.s > 0);
ok('…and the card gets harder; Good makes it easier', lapse.d > 5 && A.fsrsNext({s: 20, d: 5, last: t0}, 3, t0 + 25 * D).d < 5);
const same = A.fsrsNext({s: 2, d: 5, last: t0}, 3, t0 + 60000);
ok('the same day: S·e^(w17(G-3+w18))·S^-w19, never less after Good', near(same.s, 2 * Math.max(1, Math.exp(W[17] * W[18]) * Math.pow(2, -W[19]))));
ok('Again comes back in ten minutes', A.srsDue(1, 1, t0, {}) === t0 + 600000);
const due = A.srsDue(8.3, 3, t0, {});
ok('Good is due at the start of the day its interval ends on', new Date(due).getHours() === 0 && Math.round((due - new Date(2026, 0, 10).getTime()) / D) === 8);
const exam = {examDate: '2026-01-14'};
ok('…but never after the day before the exam', A.isoOf(new Date(A.srsDue(30, 3, t0, exam))) === '2026-01-13');

// ---- the mode ----
A.setCtx('cards', {});
A.srsMode();
const X = () => A.getCtx();
ok('Spaced repetition is its own mode, not Just practise', X().srs && !X().free);
ok(`new cards come in the deck's order, up to ${A.FSRS_NEW} a day`, X().queue.length === Math.min(N, A.FSRS_NEW) && X().queue.every((id, i) => id === cards[i].id));
let page = A.vCards();
ok('the page credits FSRS and Anki', /open-spaced-repetition/.test(page) && /FSRS/.test(page) && /Anki uses/.test(page));
A.cardFlip(); page = A.vCards();
ok('turned over: Again and Good, each with when it would come back', /Again/.test(page) && /Good/.test(page) && /10 min/.test(page) && /\d+ days?/.test(page));
const id0 = X().queue[0];
A.cardGrade(true);
const st = A.CS().cards[id0];
ok('Good saves a schedule beside the mark', st.k === 1 && st.s > 0 && st.d >= 1 && st.due > Date.now() && st.first);
const id1 = X().queue[1], len = X().queue.length;
A.cardFlip(); A.cardGrade(false);
ok('Again: the card comes round once more this sitting', X().queue.length === len + 1 && X().queue[len] === id1 && A.CS().cards[id1].k === 0);
while (X().i < X().queue.length) { A.cardFlip(); A.cardGrade(true); }
page = A.vCards();
ok('when today\'s are done, it says so', /Done for today/.test(page));
A.cardRound();
ok('a card graded Good isn\'t due again today', !X().queue.includes(id0));
A.CS().cards[id0].due = Date.now() - 1000;
A.cardRound();
ok('…until it is due, and then it comes first', X().queue[0] === id0);
// marking a card in the other mode leaves its schedule alone
const keep = JSON.stringify([A.CS().cards[id0].s, A.CS().cards[id0].due]);
A.srsMode();
A.cardRound(); const at = X().queue.indexOf(id0); X().i = at; A.cardGrade(false);
ok('marking it Not yet (not spaced) keeps its schedule', JSON.stringify([A.CS().cards[id0].s, A.CS().cards[id0].due]) === keep && A.CS().cards[id0].k === 0);
A.srsMode(); A.cardMode();
ok('Just practise turns spaced repetition off: one mode at a time', X().free && !X().srs);
A.srsMode();
ok('…and the other way round', X().srs && !X().free);
// keys
A.cardRound();
if (X().queue.length) {
  const k0 = X().queue[0];
  ok('Space turns it over, Space again is Good', A.cardKey(' ', 'Space') && X().flip && A.cardKey(' ', 'Space') && A.CS().cards[k0].k === 1);
}
// the phone
A.cardRound();
page = A.cardsPhone();
ok('on the phone, a Spaced button and the credit', /srsMode\(\)/.test(page) && /FSRS/.test(page));

console.log(`\n${passes} passed, ${fails} failed`);
process.exit(fails ? 1 : 0);
