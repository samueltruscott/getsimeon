// Ask Simeon, the page's half: what it sends, how a saved note finds its words again
// after a render, and when it stays out of the way.
// The bridge's half is local/mac-app/tests/test_ask_server.swift.
require('./clock').pinDay(14);   // whatever the date, an afternoon: never late evening, across midnight or a clock change (M-4)
const fs = require('fs'), path = require('path');
const html = fs.readFileSync(process.argv[2] || require('./page')(), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];

let fails = 0, passes = 0;
const ok = (label, cond, detail) => {
  if (cond) { passes++; return; }
  fails++; console.log(`  FAIL  ${label}${detail ? '  → ' + detail : ''}`);
};

const mk = () => ({ textContent: '', innerHTML: '', innerText: '', value: '', style: {}, dataset: {},
  files: [], checked: false, classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
  addEventListener() {}, appendChild() {}, click() {}, closest: () => null,
  querySelectorAll: () => [], querySelector: () => null });

// A tree small enough to reason about: text(3) and element(1) nodes, nothing else.
// askIndex() only ever walks it for text, which is all a highlight is made of.
const txt = v => ({ nodeType: 3, nodeValue: v });
const el = (...kids) => ({ nodeType: 1, childNodes: kids });

const els = {};
const sandbox = {
  localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
  NodeFilter: { SHOW_TEXT: 4 },
  document: { body: { classList: { toggle() {}, add() {}, remove() {} }, appendChild() {} },
    getElementById: id => (els[id] = els[id] || mk()), querySelectorAll: () => [], querySelector: () => null,
    addEventListener() {}, createElement: () => mk(),
    createTreeWalker: root => {
      const out = [];
      (function walk(n) { n.nodeType === 3 ? out.push(n) : (n.childNodes || []).forEach(walk); })(root);
      let i = 0;
      return { nextNode: () => out[i++] || null };
    } },
  window: { scrollTo() {}, addEventListener() {}, postMessage() {}, getSelection: () => null },
  location: { protocol: 'file:', href: 'file:///x/Simeon.html' },
  navigator: { userAgent: 'Chrome/126' },
  setInterval: () => 0, setTimeout: () => 0, clearTimeout() {}, confirm: () => false,
  AudioContext: function () {}, Blob: function () {}, URL: { createObjectURL: () => 'x' },
  FileReader: function () {}, fetch: undefined, console,
};
const A = new Function(...Object.keys(sandbox), js + `
  ;return { DATA, ASK, ASK_URL, askPayload, askProbe, askIndex, askNth, askWhere, askNeedle,
            askPlace, askNotes, openCourse, C, CS, S: () => S, bdChats, bdRich, bdPayload, refChip, refOn, refToggle, refKeep, refSources, refWait, chatAboutChip, chatMax, chatUI, chatDay, chatLogHTML, chatTurns,
            chatSync, chatPlain, gradeRead, gradeBox, gradeButton, typedBox, typingIn, adjApply, adjUndo, adjRead, adjFind, adjLog, adjSettle, examDateOf, skipped, focusOf, dayDate, currentDay, chatDo, startCard, datable, graphFn, graphHTML, graphPull, askText, diagramHTML, todayDay, doneForToday, keepGoing, studyLog, timelineCard, isoNow, paceFor, setMins, qMins, catchUpCard, paceSamples, adj, mins,
            setView: v => { view = v; }, setCtx: c => { ctx = c; } };`)(...Object.values(sandbox));

console.log('Ask Simeon:');
ok('it asks the app on this Mac, nowhere else', A.ASK_URL === 'http://127.0.0.1:8765', A.ASK_URL);
ok('it starts assuming the app is not there', A.ASK.up === false);
ok('no fetch, no crash', (() => { try { A.askProbe(); return true; } catch { return false; } })());

console.log('\nWhat Claude is told:');
if (A.DATA.courses.length) {
  A.openCourse(A.DATA.courses[0].id);
  A.setView('q');
  const card = { innerText: 'Find any stationary points of f(x, y) = (xy + y²)e^-x.' };
  const node = { closest: sel => (sel.includes('.card') ? card : null) };
  const hl = 'Since e^-x > 0 always, the system is:';
  const p = A.askPayload(hl, { text: hl, node });
  ok('it sends what was highlighted', p.question === hl && p.highlight === hl);
  ok('…where it was', p.where === 'q', p.where);
  ok('…which course', /(.+) — (.+)/.test(p.course), p.course);
  ok('…and the card it sits in', p.context.includes('stationary points'));
  ok('a first ask carries no thread', Array.isArray(p.thread) && p.thread.length === 0);
  const typed = A.askPayload('What does the system mean here?', { text: hl, node });
  ok('a question typed over the highlight is sent with it, each as itself',
     typed.question === 'What does the system mean here?' && typed.highlight === hl && typed.thread.length === 0);

  const f = A.askPayload('Why can you divide by it?', { text: hl, node },
                         [{ q: hl, a: 'Because it is never zero.' }]);
  ok('a follow-up sends the new question', f.question === 'Why can you divide by it?');
  ok('…still anchored to the highlight', f.highlight === hl);
  ok('…with what was already said', f.thread[0].a === 'Because it is never zero.');

  const long = A.askPayload('x'.repeat(9000), { text: 'x'.repeat(9000) });
  ok('a huge highlight is trimmed', long.highlight.length === 1200, String(long.highlight.length));
  ok('…but a long question is kept, up to 6,000 characters', long.question.length === 6000, String(long.question.length));
  ok('the chat box takes a long question (a whole brief), not 600 characters', /id="\$\{full \? "chatQFull" : "chatQ"\}" rows="1" maxlength="6000"/.test(js));
  const bare = A.askPayload('why?', { text: 'why?', node: { closest: () => null } });
  ok('no card, no context — still sends', bare.question === 'why?' && bare.context === '');
}

console.log('\nFinding the highlight again, after the page is rebuilt:');
// A fraction: numerator, bar and denominator are three elements. A highlight across
// them is one run of text to the reader and three text nodes to the browser.
const num = txt('x + 1'), den = txt('2y'), tail = txt(' is the rate.');
const root = el(el(txt('\n   The ratio ')), el(el(num), txt('/'), el(den)), tail);
const idx = A.askIndex(root);
// Whitespace is left out of both sides: a selection reports a space between two table
// cells where the DOM has no character, so only what is not whitespace can be compared.
ok('every word survives the flattening', idx.flat === 'Theratiox+1/2yistherate.', idx.flat);
ok('…one map entry per character', idx.map.length === idx.flat.length);
ok('the template’s indentation is not part of it', !/\s/.test(idx.flat));
ok('a highlight is reduced to the same thing',
   A.askNeedle('  The   ratio\n x ') === 'Theratiox');

const needle = 'x+1/2y';
ok('a highlight spanning three elements is found', idx.flat.indexOf(needle) === A.askWhere(idx, needle, 0));
ok('…and maps back to the node it started in', idx.map[A.askWhere(idx, needle, 0)].n === num);
ok('…and to the one it ended in',
   idx.map[A.askWhere(idx, needle, 0) + needle.length - 1].n === den);

// The same words twice: the note has to come back to the copy it was made on.
const one = txt('the residual, '), two = txt('the residual.');
const twice = el(one, two);
const ti = A.askIndex(twice);
ok('the second copy is counted as the second', A.askNth(ti, 'theresidual', two, 0) === 1);
ok('…and the first as the first', A.askNth(ti, 'theresidual', one, 0) === 0);
ok('…and that is where the mark goes back', A.askWhere(ti, 'theresidual', 1) === 12,
   String(A.askWhere(ti, 'theresidual', 1)));
ok('a copy that is no longer there falls back to the first',
   A.askWhere(ti, 'theresidual', 9) === 0);
ok('words the screen no longer says are not marked', A.askWhere(ti, 'theintercept', 0) === -1);

// Two cells side by side: the reader sees a space between them, the DOM has none.
const c1 = txt('(√x)′ ='), c2 = txt('1'), c3 = txt('2√x');
const cells = el(el(c1), el(el(c2), el(c3)));
const ci = A.askIndex(cells);
ok('a highlight across two cells still finds its place',
   A.askWhere(ci, A.askNeedle('(√x)′ = 1 2√x'), 0) === 0,
   String(A.askWhere(ci, A.askNeedle('(√x)′ = 1 2√x'), 0)));
ok('…and a highlight across two lines too',
   A.askWhere(ci, A.askNeedle('= 1\n2√x'), 0) === 5,
   String(A.askWhere(ci, A.askNeedle('= 1\n2√x'), 0)));

console.log('\nWhere a note lives:');
if (A.DATA.courses.length) {
  A.setView('q'); A.setCtx({ id: 'q1' });
  const place = A.askPlace();
  ok('a note remembers its screen and what was on it', place === 'q:q1', place);
  A.setCtx({ id: 'q2' });
  ok('…so another question is not the same place', A.askPlace() !== place);
  A.setView('day'); A.setCtx({ day: 3 });
  ok('…and a day is its own place', A.askPlace() === 'day:3', A.askPlace());

  const notes = A.askNotes();
  ok('notes start empty', Array.isArray(notes) && notes.length === 0);
  notes.push({ id: 'n1', place: 'q:q1', text: 'hello', nth: 0, msgs: [] });
  ok('…and are kept with that course’s progress', A.CS().notes.length === 1);
}

console.log('\nTyping in the chat is typing, never a shortcut:');
ok('the chat\u2019s box (a textarea) is typing, as is any input', A.typingIn({ target: { tagName: 'TEXTAREA' } })
   && A.typingIn({ target: { tagName: 'INPUT' } }) && A.typingIn({ target: { tagName: 'DIV', isContentEditable: true } }));
ok('…and the page itself isn\u2019t', !A.typingIn({ target: { tagName: 'BODY' } }));
ok('Space (the question timer), p and s wait for it', /if\(typingIn\(e\)\) return;\n  if\(e\.key===" "&&view==="q"\)/.test(js));

console.log('\nMarking a photo of the answer:');
{
  const g = A.gradeRead('1: yes — differentiated correctly\n2: no — wrote 2 instead of 2x\n**3**: Yes: units given\nFEEDBACK: Good method. Watch the final line.', 3);
  ok('each point ticked or not, as he said', g.hits.join() === 'true,false,true', g.hits.join());
  ok('…with why', g.why[1] === 'wrote 2 instead of 2x', g.why[1]);
  ok('…and his line of feedback', g.feedback === 'Good method. Watch the final line.');
  ok('Swedish works too', A.gradeRead('1: ja — rätt\n2: nej — fel tecken', 2).hits.join() === 'true,false');
  ok('a photo he couldn\u2019t read says so', /couldn\u2019t read|couldn't read/.test(A.gradeRead('UNREADABLE: the photo is blurred', 2).err || ''));
  ok('…and nothing he could mark is an error, not all wrong', !!A.gradeRead('I like squirrels.', 2).err);
  ok('a point he invented isn\u2019t ticked', A.gradeRead('5: yes — extra', 2).err !== undefined);
}

console.log('\nTyping the answer instead:');
if (A.DATA.courses.length) {
  const q = A.C().questions[0];
  A.setView('q'); A.setCtx({ id: q.id, rev: false });
  ok('beside the photo, a way to type the answer', /Type my answer/.test(A.gradeButton()) && /Mark a photo/.test(A.gradeButton()));
  ok('…which opens a box to write it in', A.typedBox() === '' && (A.setCtx({ id: q.id, rev: false, typing: true, typed: 'My answer, in words.' }), /typedAns/.test(A.typedBox()))
     && /My answer, in words\./.test(A.typedBox()));
  ok('…not once the model answer is showing', (A.setCtx({ id: q.id, rev: true, typing: true }), A.typedBox() === '' && !/Type my answer/.test(A.gradeButton())));
  ok('a typed answer that isn\u2019t one says so, not about a photo', /answer to this question/.test(A.gradeRead('UNREADABLE: that is a shopping list', 2, true).err)
     && !/photo/.test(A.gradeRead('UNREADABLE', 2, true).err));
  A.setCtx({ id: q.id, rev: true, typed: 'It is the next best thing given up.',
             grade: { typed: true, hits: q.points.map((_, i) => i === 0), why: [], feedback: 'Good start.' } });
  const box = A.gradeBox(q);
  ok('marked, it shows what was typed, and says it marked your answer', /Your answer/.test(box) && /next best thing given up/.test(box)
     && /marked your answer/.test(box) && !/marked your photo/.test(box));
}

console.log('\nThe chat in the corner, and changing the plan through it:');
if (A.DATA.courses.length) {
  const c = A.C();
  ok('today and yesterday are said so', A.chatDay('2026-10-05T10:00:00', '2026-10-05T18:00:00') === 'Today'
     && A.chatDay('2026-10-04T10:00:00', '2026-10-05T18:00:00') === 'Yesterday');
  const chats = A.bdChats(); chats.length = 0;
  chats.push({ id: 'cA', t: [{ q: 'first one', a: 'an answer', at: '2026-10-01T09:00:00Z' }], at: '2026-10-01T09:00:00Z', x: 0, y: 0 },
             { id: 'cB', src: 'chat', t: [{ q: 'second one', a: 'another', at: '2026-10-03T09:00:00Z' },
                                         { q: 'and more', a: '', at: '2026-10-03T09:01:00Z' }], at: '2026-10-03T09:00:00Z', x: 0, y: 240 });
  A.S().chatUI = { mode: 'float' };
  const log = A.chatLogHTML();
  ok('the board\u2019s chats are bubbles to pick, the newest first', (log.match(/class="chItem/g) || []).length === 2
     && log.indexOf('second one') < log.indexOf('first one'), log.slice(0, 200));
  ok('…grouped by day, a heading each', (log.match(/class="chDay"/g) || []).length === 2);
  ok('…one still waiting says so', /Simeon is thinking/.test(log));
  A.S().chatUI.sel = 'cB';
  const open = A.chatLogHTML();
  ok('picked, a chat is its own messages, with the way back', /second one/.test(open) && /and more/.test(open)
     && !/first one/.test(open) && /All chats/.test(open));
  A.S().chatUI.sel = null;
  ok('a preview keeps what a link names', /Day 1/.test(A.chatPlain('Start with [[day:1]], then rest.')) && !/\[\[/.test(A.chatPlain('x [[day:1]] [[do:exam=2027-01-01]]')));
  const tag = Object.keys(c.topics || {})[0];
  const ans = `Move it: [[do:exam=2027-01-14]] and start today [[do:start=2026-10-06]]. [[do:skip=1]] ${tag ? `[[do:focus=${tag}]]` : ''} [[do:skip=999]] [[do:rm=everything]]`;
  chats[1].t[1].a = ans;
  const rich = A.bdRich(ans, null, { ch: 'cB', i: 1 });
  ok('a change it offers is a button to press', (rich.match(/class="bdDo"/g) || []).length === (tag ? 4 : 3), rich);
  ok('…not one for a day the plan hasn\u2019t got, or a change it can\u2019t make', !/999|everything/.test(rich));
  ok('…and the tags themselves never show', !/\[\[do:/.test(rich));
  const before = A.examDateOf(c);
  A.chatDo('cB', 1, 0);
  ok('pressing it moves the exam', A.examDateOf(c) === '2027-01-14', A.examDateOf(c));
  ok('…the answer now shows it done', /bdDo done/.test(A.bdRich(ans, null, { ch: 'cB', i: 1 })));
  ok('…and it is listed, to undo', A.adjLog(c).length === 1 && A.adjLog(c)[0].k === 'exam');
  A.chatDo('cB', 1, 2);
  ok('leaving out a day: never today', A.skipped(1, c) && A.currentDay() !== 1, String(A.currentDay()));
  (A.S().courses[c.id] = A.S().courses[c.id] || { results: {} }).goal = { none: true, at: 'x' };   // off the schedule (there's always a time now), so a start dates it
  A.chatDo('cB', 1, 1);
  const first = c.plan.find(p => !A.skipped(p.day, c));
  ok('dated from a start: the first day kept is that date, the one left out has none',
     A.dayDate(first.day, c).toISOString().slice(0, 10) === '2026-10-06' && A.dayDate(1, c) === null);
  const p = A.bdPayload(c.id, 'when is my exam?', []);
  A.ASK.about = true;
  const lp = A.bdPayload(c.id, 'teach me', [], { label: '2024 Q3', text: 'LEARN MODE. … FOR YOU ONLY: 42', learn: true, q: 'x' });
  ok('Teach me how to do it: the chat says it\u2019s learn mode, with the question and (for Simeon only) its answer', lp.learn === true && /LEARN MODE/.test(lp.about) && /FOR YOU ONLY/.test(lp.about));
  ok('…a usual chat about a question doesn\u2019t', A.bdPayload(c.id, 'why?', [], { label: '2024 Q3', text: 'Question' }).learn === undefined);
  ok('…and a learn chat has room to go step by step', A.chatMax({ about: { learn: true } }) > A.chatMax({ about: {} }) && A.chatMax(null) === 3);
  // Reference the course: off by default, a chip, only with an app that can and a plan with a map
  A.ASK.reference = false;
  ok('Reference the course: no chip with an app that can\u2019t look in a course', A.refChip() === '');
  A.ASK.reference = true;
  const had = c.library;
  c.library = false;
  ok('…a plan with no map offers to make one, in the app', /Make a course library/.test(A.refChip()) && /refMap\(\)/.test(A.refChip()));
  c.library = true;
  ok('…with a map it\u2019s off to begin with: Ask Simeon as quick as it was', !A.refOn(c) && /aria-pressed="false"/.test(A.refChip())
     && A.bdPayload(c.id, 'what is NPV?', []).reference === undefined);
  A.refToggle();
  const rp = A.bdPayload(c.id, 'what is NPV?', []);
  ok('…on, a question goes with "reference" and the plan\u2019s id', A.refOn(c) && rp.reference === true && rp.plan === c.id && /aria-pressed="true"/.test(A.refChip()));
  ok('…kept with the plan', A.CS().ref === true);
  const m = { q: 'x', a: 'y', ref: true };
  ok('…the wait says he\u2019s looking in the course', /looking in the course/.test(A.refWait(m)) && /thinking/.test(A.refWait({})));
  A.refKeep(m, [{ file: 'Lecture 3 <b>', at: 'slide 12' }, { file: '', at: 'x' }, 'junk']);
  ok('…where the answer came from shows under it, escaped', m.src.length === 1 && /Lecture 3 &lt;b&gt;, slide 12/.test(A.refSources(m)));
  A.refKeep(m, []);
  ok('…and nothing shows when nothing was found', m.src === undefined && A.refSources(m) === '');
  A.refToggle();
  c.library = had;
  A.chatUI().about = { label: '2024 Q3', text: 'Question', q: 'x' };
  const chip = A.chatAboutChip();
  ok('the question a chat is about shows as a chip on the box, named, with \u00d7 to take it off', /chAboutChip/.test(chip) && /2024 Q3/.test(chip) && /chatAboutDrop\(\)/.test(chip));
  A.chatUI().about = { label: '2024 Q3', text: 'Question', q: c.questions[0].id };
  ok('…its name opens the question', A.chatAboutChip().includes(`go('q',{id:'${c.questions[0].id}'})`));
  ok('…and the chats list isn\u2019t pushed down by a preview of it', !/chAbout"/.test(A.chatLogHTML()) && !/Ask anything about it below/.test(A.chatLogHTML()));
  A.chatUI().about = { label: '2024 Q3', text: 'Question', learn: true };
  ok('…and says when it\u2019s learn mode', /Learning/.test(A.chatAboutChip()) && /learn/.test(A.chatAboutChip()));
  delete A.chatUI().about;
  ok('…and with nothing it\u2019s about, there\u2019s no chip', A.chatAboutChip() === '');
  ok('Simeon is told what has changed, and that he can offer changes', p.actions === true && /exam has moved to 2027-01-14/.test(p.brief) && /LEFT OUT/.test(p.brief));
  A.adjLog(c).slice().forEach(e => A.adjUndo(e.id, c.id));
  // a moved exam gives way to a newer date from the course, and Undo keeps the student's own
  {
    const own = c.examDate, b = A.CS();
    A.adjApply('exam', '2027-02-02', c);
    A.adjSettle();
    ok('the course\'s date unchanged: the moved one stays', A.examDateOf(c) === '2027-02-02');
    c.examDate = '2027-03-03'; A.adjSettle();
    ok('an update brings a new date: the course wins', A.examDateOf(c) === '2027-03-03' && !b.adj.exam);
    const e = A.adjLog(c).slice(-1)[0];
    ok('…and it\'s in the list, marked as the course\'s', e.course === true && e.prev === '2027-02-02');
    A.adjUndo(e.id, c.id);
    ok('Undo keeps the student\'s date', A.examDateOf(c) === '2027-02-02');
    A.adjSettle();
    ok('…and it stays', A.examDateOf(c) === '2027-02-02');
    const last = A.adjLog(c).slice(-1)[0]; A.adjUndo(last.id, c.id);
    c.examDate = own; A.adjSettle();
    const old = b.adj; old.exam = '2027-04-04'; delete old.examOf; A.adjSettle();
    ok('an older save starts remembering the date it replaced', old.examOf === (own || '') && A.examDateOf(c) === '2027-04-04');
    delete old.exam; delete old.examOf;
  }
  ok('every change undone: as it was', A.examDateOf(c) === before && !A.skipped(1, c) && A.dayDate(1, c) === null && A.adjLog(c).length === 0);
  if (A.datable(c)) {
    const n = c.plan.length, card0 = A.startCard();
    ok('Settings: an undated plan says it goes as you finish, and where starting today would end', /Not dated/.test(card0) && /Starting today/.test(card0));
    A.adjApply('start', '2026-10-06', c);
    A.adjApply('exam', '2026-10-08', c);
    const card1 = A.startCard();
    ok('…dated, it gives the first and the last day\u2019s dates', /is on <b>/.test(card1) && /the last, on <b>/.test(card1), card1);
    ok('…and says when the last comes after the exam, and what to do', n > 3 ? /after .* on .*leave out/s.test(card1) : true, card1);
    ok('the plan still goes by what\u2019s done, not by the dates', A.currentDay() === c.plan.find(p => !A.skipped(p.day, c)).day);
    A.adjApply('start', 'none', c);
    ok('No dates takes them off, as a change to undo', A.dayDate(c.plan[0].day, c) === null && A.adjLog(c).slice(-1)[0].v === 'none');
    A.adjUndo(A.adjLog(c).slice(-1)[0].id, c.id);
    ok('…and undoing it puts them back', A.dayDate(c.plan[0].day, c) !== null);
    A.adjLog(c).slice().forEach(e => A.adjUndo(e.id, c.id));
    ok('…every change undone again', A.examDateOf(c) === before && A.dayDate(1, c) === null);
  }
  ok('a plan set out by the time of day is never dated', A.datable({ plan: [{ day: 1, when: 'Saturday morning' }] }) === false
     && A.adjRead('start', '2026-10-06', { plan: [{ day: 1, when: 'Saturday morning' }] }) === null);
  ok('…and its buttons can be pressed again', !/bdDo done/.test(A.bdRich(ans, null, { ch: 'cB', i: 1 })));
  const other = JSON.parse(JSON.stringify(A.S()));
  other.courses[c.id].chats.push({ id: 'cC', t: [{ q: 'from the other tab', a: 'yes' }], at: '2026-10-05T09:00:00Z' });
  ok('another tab\u2019s chats arrive here', A.chatSync(JSON.stringify(other)) && A.bdChats().some(x => x.id === 'cC'));
  ok('…and nothing changed is nothing to redraw', !A.chatSync(JSON.stringify(other)));
  other.courses[c.id].cheat = { opts: { pages: 1 }, sheet: { at: '2026-10-12T08:00:00Z', sections: [{ h: 'F', items: [] }] } };
  ok('another tab’s cheat sheet arrives here too (so this tab never saves over it)',
     A.chatSync(JSON.stringify(other)) && A.S().courses[c.id].cheat.sheet.at === '2026-10-12T08:00:00Z');
  chats.length = 0;
}

console.log('\nWhat it will not do:');
console.log('\nThe day it is, by the clock:');
{
  const c = A.DATA.courses.find(x => !x.unit && x.plan.length > 2);
  if (c) {
    A.openCourse(c.id);
    const R = A.CS().results, saved = JSON.stringify(R);
    Object.keys(R).forEach(k => delete R[k]); delete A.CS().today;
    const first = c.plan[0].day, now = new Date().toISOString();
    c.questions.filter(q => q.day === first).forEach(q => { R[q.id] = { done: true, hits: [], hit: 1, tot: 2, at: now }; });
    ok("a day finished today is still today's, and you're done for today", A.todayDay() === first && A.doneForToday() === true);
    ok('…the log has today, with that day in it', (A.studyLog()[A.isoNow()] || {}).days.includes(first));
    ok('…and the dashboard says so, with tomorrow\u2019s day on the timeline', /Your days/.test(A.timelineCard(first, true)));
    A.keepGoing();
    ok('Keep going starts the next day now', A.todayDay() === c.plan[1].day && A.doneForToday() === false);
    A.CS().today = { date: '2000-01-01', day: first };
    Object.keys(R).forEach(k => { R[k].at = '2000-01-01T10:00:00Z'; });
    ok('a new day: today is the first not done', A.todayDay() === c.plan[1].day);
    Object.keys(R).forEach(k => delete R[k]); Object.assign(R, JSON.parse(saved)); delete A.CS().today;
  } else console.log('  SKIP  no plan dated by day with three days or more in this copy: the day by the clock isn\'t checked');
}

console.log('\nYour pace, and catching up:');
{
  const c = A.DATA.courses.find(x => !x.unit && x.plan.length > 4 && x.questions.length > 10);
  if (c) {
    A.openCourse(c.id);
    const R = A.CS().results, saved = JSON.stringify(R), base = c.minsPerMark || 3.2, day = 864e5, now = Date.now();
    Object.keys(R).forEach(k => delete R[k]); delete A.CS().today;
    const q0 = c.questions.find(q => q.marks > 0);
    ok('nothing timed: exam pace', A.paceFor(q0) === null && A.qMins(q0) === A.mins(q0.marks));
    // three questions timed at twice exam pace
    c.questions.filter(q => q.marks > 0 && q.id !== q0.id).slice(0, 3).forEach(q => { R[q.id] = { done: true, hits: [], hit: 1, tot: 2, at: new Date(now - 3 * day).toISOString(), spent: Math.round(q.marks * base * 2 * 60) }; });
    ok('three timed: your pace, from them', Math.abs(A.paceFor(q0) - base * 2) < 0.01 && A.qMins(q0) === Math.round(q0.marks * base * 2));
    ok('…and a day is timed by it, said to be yours', A.setMins([q0]).mine === true);
    R[q0.id] = { done: true, hits: [], hit: 1, tot: 2, at: new Date().toISOString(), spent: 5 };
    ok('a stray few seconds is not a sample', A.paceSamples().length === 3);
    // revealed well inside a quarter of the exam time: a glance, not an attempt
    R[q0.id].spent = Math.floor(A.mins(q0.marks) * 60 / 4) - 1;
    ok('an answer revealed under a quarter of the exam time is not a sample', R[q0.id].spent >= 20 && A.paceSamples().length === 3);
    R[q0.id].spent = Math.max(20, Math.ceil(A.mins(q0.marks) * 60 / 4));
    ok('…a quarter of it or more is', A.paceSamples().length === 4);
    delete R[q0.id];
    // studied three days ago, nothing since: a missed day or two
    const card = A.catchUpCard(c.plan[0].day);
    ok('days missed: tips to catch up, not to do them all at once', /That's fine/.test(card) && /at once/.test(card), card.replace(/\s+/g, ' ').slice(0, 400));
    A.adj(c).exam = new Date(now + 2 * day).toISOString().slice(0, 10);
    const tight = A.catchUpCard(c.plan[0].day);
    ok('…and when the plan outruns the exam, the lightest days to double up on', /Double up on the lightest/.test(tight));
    delete A.adj(c).exam;
    Object.keys(R).forEach(k => delete R[k]);
    ok('not started yet: nothing to catch up on', A.catchUpCard(c.plan[0].day) === '');
    Object.assign(R, JSON.parse(saved)); delete A.CS().today;
  } else console.log('  SKIP  no plan dated by day with five days and eleven questions in this copy: pace and catching up aren\'t checked');
}

console.log('\nGraphs in an answer:');
{
  const f = A.graphFn('100-2x'), g = A.graphFn('3x^2 - 2(x+1) + sqrt(4) + e^0 + ln(e)'), h = A.graphFn('-x^2');
  ok('a formula in x is read, with implicit multiplication and powers', f && f(10) === 80 && g && Math.abs(g(2) - (12 - 6 + 2 + 1 + 1)) < 1e-9 && h(3) === -9);
  ok('…and nothing that isn\u2019t a formula: no code ever runs',
     ['alert(1)', 'x;fetch(1)', 'constructor', 'window', 'x)(', ''].every(t => A.graphFn(t) === null));
  const ans = 'The curves cross at 20.\n\n```graph\n{"title":"Demand and supply","x":{"label":"Q","min":0,"max":50},"lines":[{"label":"Demand","f":"100-2x"},{"label":"Supply","f":"20+2x","dashed":true}],"points":[{"x":20,"y":60,"label":"Equilibrium <b>"}]}\n```\n\nSo P = 60.';
  const rich = A.bdRich(ans);
  ok('a graph block is drawn as a chart, between the words around it', /<figure class="sgraph">/.test(rich) && /<svg/.test(rich) && /<path [^>]*d="M/.test(rich)
     && rich.indexOf('cross at 20') < rich.indexOf('<svg') && rich.indexOf('<svg') < rich.indexOf('So P = 60'));
  ok('…its labels escaped, and the JSON never shown', /Equilibrium &lt;b&gt;/.test(rich) && !/```|"lines"/.test(rich));
  ok('…in a highlight\u2019s note too', /<svg/.test(A.askText(ans)));
  ok('…as "(a graph)" in a preview', /\(a graph\)/.test(A.graphPull(ans, '(a graph)').text) && !/lines/.test(A.graphPull(ans, '(a graph)').text));
  ok('bars for a few amounts', (A.graphHTML('{"bars":[{"label":"A","value":3},{"label":"B","value":-1}]}').match(/<rect/g) || []).length === 2);
  const dia = A.bdRich('The chain:\n\n```diagram\n{"nodes":[{"id":"a","label":"Rates rise","key":true},{"id":"b","label":"Spending <falls>"},{"id":"c","label":"Prices ease"}],"edges":[{"from":"a","to":"b","label":"dearer loans"},{"from":"b","to":"c"},{"from":"c","to":"a","dashed":true},{"from":"a","to":"nowhere"}]}\n```');
  ok('a diagram block is drawn: a box for each, an arrow for each that joins two', (dia.match(/class="dBox[ "]/g) || []).length === 3 && (dia.match(/class="dEdge"/g) || []).length === 3, dia);
  ok('…the key box marked, labels escaped, a loop back drawn as a curve', /dBox key/.test(dia) && /Spending &lt;falls&gt;/.test(dia) && /<path d="M[^"]*C/.test(dia));
  ok('…and a diagram with nothing in it says so', /didn't come out right/.test(A.diagramHTML('{"nodes":[]}')) && /didn't come out right/.test(A.diagramHTML('nope')));
  ok('a broken block says so instead', /didn't come out right/.test(A.graphHTML('{nope')) && /didn't come out right/.test(A.graphHTML('{"lines":[{"f":"x+"}]}')));
}

const rules0 = [
  ['the corner is a bar to type in: "Ask Simeon something…"', /Ask Simeon something…/],
  ['a file is only offered when the app says it can take one', /ASK\.files = !!\(j && j\.ok && j\.files\)/],
  ['a question goes with its files, and they are let go once it is answered', /if\(CHAT\.out\[key\]\) body\.files = CHAT\.out\[key\]/],
  ['…only their names are kept with the chat', /ch\.t\[i\]\.files = files\.map\(f => \(\{name: f\.name, kind: f\.from\}\)\)/],
  ['a PDF goes as its text, or pictures of its pages when it is a scan', /getTextContent[\s\S]{0,600}a scan: pictures of its first pages/],
  ['Word and the like are turned away with what to do instead', /save it as a PDF and add that/],
];
rules0.forEach(([label, re]) => ok(label, re.test(js)));

const rules = [
  ['the button only follows a highlight inside the page', /wrap\.contains\(node\)/],
  ['a stray click is not a question', /text\.length < 3/],
  ['a highlight that isn\u2019t about studying gets the board\u2019s line, not an answer', /j\.offTopic\) m\.a = bdOff\(\)/],
  ['a note is not made on top of a note', /sel\.containsNode\(m, true\)/],
  ['…nor starting inside one: those, and anything too long for a note, go to the chat beside the page instead',
   /ASK\.long = text\.length > 1200 \|\| over \|\| !!\(node\.closest && node\.closest\("mark\.amk"\)\)/],
  ['…which opens about what was selected, up to 12,000 characters', /return chatAbout\(tr\("What you selected"/],
  ['a note pops out into the chat, its answers and all, and leaves the page', /function askPopOut\(\)[\s\S]{0,700}askDelete\(\)[\s\S]{0,500}bdChats\(\)\.push\(ch\)/],
  ['a question can be talked through whole, beside it', /onclick="qAskAbout\('\$\{q\.id\}'\)"/],
  ['…or taught, without the answer: Teach me how to do it', /onclick="qAskAbout\('\$\{q\.id\}',true\)"[\s\S]{0,400}Teach me how to do it/],
  ['…which starts by itself, asking to be taught', /chatAskNow\(tr\("I have no idea how to do this one/],
  ['…its model answer only once revealed, and Simeon told not to give it away before', /shown = S\.mode !== "test" \|\| \(ctx\.id === id && ctx\.rev\)[\s\S]{0,2500}don't give the answer away/],
  ['a cheat sheet is asked for whole: pages, presets, topics, the plan, its formula sheet and reminders',
   /kind: "cheatsheet", question:[\s\S]{0,300}pages: o\.pages[\s\S]{0,400}formulas: t\.formulas, refcards: t\.refcards/],
  ['…and changed as asked, with the sheet they have', /body\.revise = JSON\.stringify\(st\.sheet\); body\.change = change/],
  ['…as a conversation: what was said so far goes with it, and the language to answer in', /body\.talk = \(st\.talk \|\| \[\]\)\.slice\(-8\)[\s\S]{0,200}body\.ui = /],
  ['…Simeon\u2019s reply says what he changed, with the lines counted and an Undo', /cheatSay\(now, "sim", reply \|\| cheatDiffSays\(d\), \{diff:[\s\S]{0,120}undo:/],
  ['…the sheet before each change is kept, and any version can be gone back to', /function cheatKeep\(st, why\)[\s\S]{0,400}while\(v\.length > CHEAT_KEEP\)[\s\S]{0,20000}function cheatRestore\(i\)/],
  ['…and what changed is highlighted on the sheet, never in print', /editable && CHEAT\.changed && CHEAT\.changed\.has\(i \+ "," \+ j\)/],
  ['…its lines can only be bold, italic, raised, lowered or broken: nothing else of HTML', /&lt;\(\\\/\?\)\(b\|i\|sup\|sub\|br\)/],
  ['…and it prints alone, with Simeon at the foot of each page', /@bottom-center\{content:/],
  ['what a chat is about goes with every question in it', /bdPayload\(cid, m\.q, prior, ch\.about\)/],
  ['…and to an app from before, with the question', /else body\.question = \(tr\("About this: "/],
  ['a highlight in the chat isn\u2019t asked about again', /closest\("\.chatP"\)\) return askHide/],
  ['the bridge is only asked when it answered the probe (or on the demo, which only shows how)', /if\(\(!ASK\.up && !onDemo\(\)\) \|\| ASK\.busy \|\| ASK\.compose\) return/],
  ['…and the demo never sends anything: it says it’s a demo instead', /if\(onDemo\(\) && !ASK\.up\)\{ m\.demo = true; askDraw\(\); return; \}/],
  ['typing over a highlight starts a question, before the page\u2019s own keys', /e\.stopImmediatePropagation\(\);\s*askCompose\(e\.key\)/],
  ['every call carries the key the app gave this page, so the browser must ask first and only this page gets in', /"X-Simeon":\s*PAGE_KEY/],
  ['…the key is built in where the page is the student\u2019s own', /const PAGE_KEY = "[A-Za-z0-9_-]*" \|\| "-";/],
  ['the answer is escaped before it is shown', /askM sim">\$\{askText\(m\.a\)\}/],
  ['…and the follow-up too', /askM you">\$\{esc\(m\.q\)\}/],
  ['a note is only saved once it has an answer', /if\(m\.a\) save\(\)/],
  ['an unanswered note is not left behind', /!t\.msgs\.some\(m => m\.a\)\) return askDelete/],
  ['…unless Simeon is still answering it: clicking away keeps the highlight', /const waiting = t && ASK\.busy && ASK\.asking === t\.id;\s*if\(t && !waiting/],
  ['…and an answer that lands while it\u2019s closed makes the highlight pulse until opened', /if\(m\.a\)\{ t\.unseen = true;/],
  ['…and opening it stops the pulse', /if\(t && t\.unseen\)\{ delete t\.unseen/],
  ['a highlight brings the little box straight away, not focused, so copying still works', /if\(!ASK\.long && !CV\.sel\) return askOffer\(r\)/],
  ['…which says you can add to the question, or just ask', /Add to your question, or just ask/],
  ['a new answer opens at its start, with the question above it, not scrolled to its end', /else if\(last && last\.a\)\{[\s\S]{0,300}const to = lastQ \|\| lastA;/],
  ['…and a redraw with nothing new keeps where it was scrolled to', /if\(ASK\.shape === shape\) ms\.scrollTop = scrollWas;/],
  ['…and Enter asks about the highlight as it is', /e\.key === "Enter" && ASK\.offer\)\{[^}]*askSend\(""\)/],
  ['deleting a note puts the page back as it was', /while\(m\.firstChild\) p\.insertBefore/],
  ['the notes are repainted after every render', /mathify\(w\);\n\s*(?:numTag\(w\);[^\n]*\n\s*)?askPaint\(\);/],
  ['clicking a highlight opens its thread', /closest\("mark\.amk"\);\n\s*if\(m && m\.dataset\.n\) askOpen/],
  ['a thread you cannot add to says why', /Open the Simeon app to ask more/],
  ['Escape closes it', /e\.key==="Escape"\) askClose/],
];
rules.forEach(([label, re]) => ok(label, re.test(js)));

// Fix, beside a question that failed: the app's Check everything, run from the page. A fake app answers /fix.
(async () => {
  console.log('\nFix, beside a failed question:');
  let reply = null, sent = [], again = 0;
  const boxes = [{ dataset: { retry: 'askAgain(0)' }, innerHTML: '' }];
  const sb = { ...sandbox,
    fetch: async (url, opts) => { sent.push([url, opts && opts.body]); return { ok: true, status: 200, json: async () => reply }; },
    document: { ...sandbox.document, querySelectorAll: sel => (sel === '.fixBox' ? boxes : []) } };
  const F = new Function(...Object.keys(sb), js + `
    ;askAgain = () => { globalThis.__again(); };
    return { ASK, FIX, fixBtn, fixRun, fixInner };`)(...Object.values(sb));
  globalThis.__again = () => again++;
  ok('no Fix from an app that has none', F.fixBtn('askAgain(0)') === '');
  F.ASK.fix = true;
  ok('Fix from an app that has it', /class="fixGo"/.test(F.fixBtn('askAgain(0)')) && /data-retry="askAgain\(0\)"/.test(F.fixBtn('askAgain(0)')));
  const btn = { closest: () => boxes[0] };
  reply = { ok: false, checks: [{ title: 'Claude Code is installed', ok: true }, { title: 'Signed in to Claude', ok: false, fix: 'Press Sign in.', action: 'signIn', label: 'Sign in' }] };
  await F.fixRun(btn);
  ok('it asks the app to check', sent.some(([u]) => /\/fix$/.test(u)));
  ok('something wrong: the first thing, what to do, and its button', /Signed in to Claude/.test(boxes[0].innerHTML) && /fixAct\('signIn'\)/.test(boxes[0].innerHTML) && /Check again/.test(boxes[0].innerHTML), boxes[0].innerHTML);
  ok('…and nothing asked again', again === 0);
  reply = { ok: true, checks: [{ title: 'Claude Code answers a question', ok: true }] };
  await F.fixRun(btn);
  ok('all fine: the question is asked again by itself', again === 1);
  ok('…and the Fix is back to a plain button', /class="fixGo"/.test(boxes[0].innerHTML) && !/Signed in/.test(boxes[0].innerHTML));
  boxes[0].dataset.retry = 'alert(1)';
  await F.fixRun(btn);
  ok('only a retry of its own is ever run', again === 1);
  reply = null;
  await F.fixRun(btn);
  ok('no app: says so', /listening/.test(boxes[0].innerHTML));

  console.log(`\n${passes} checks passed, ${fails} failed.`);
  process.exit(fails ? 1 : 0);
})();
