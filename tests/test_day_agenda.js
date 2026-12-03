// How the day runs, worked out: a day with no agenda of its own gets one from its readings and questions, at your pace,
// in sittings of about 50 minutes with breaks, adding up to its start times; a plan's own agenda stays as written.
const fs = require('fs');
const html = fs.readFileSync(require('path').join(__dirname, '..', 'Simeon.html'), 'utf8');
const js = html.match(/<script>\n([\s\S]*)<\/script>/)[1];
let fails = 0, passes = 0;
const ok = (l, c, d) => { c ? passes++ : fails++; console.log(`  ${c ? 'PASS' : 'FAIL'}  ${l}${d ? '  → ' + d : ''}`); };

const store = {};
const mk = id => ({ id, textContent:'', innerHTML:'', value:'', dataset:{}, style:{},
  classList:{ add(){}, remove(){}, toggle(){}, contains: () => false }, addEventListener(){}, appendChild(){},
  setAttribute(){}, getAttribute:()=>null, querySelectorAll:()=>[], querySelector:()=>null, getContext: () => ({ clearRect(){}, fillRect(){} }) });
const env = {
  document: { body: mk('body'), documentElement: mk('html'), getElementById: id => id === 'boot' ? null : mk(id),
    querySelectorAll: () => [], querySelector: () => null, addEventListener(){}, createElement: () => mk('x') },
  window: { scrollTo(){}, addEventListener(){}, postMessage(){} },
  location: { protocol:'file:', href:'file:///Users/me/Simeon/Simeon.html#/x', hostname:'', hash:'', reload(){} },
  history: { pushState(){}, replaceState(){} },
  localStorage: { getItem: k => store[k] || null, setItem: (k, v) => { store[k] = v; }, removeItem(){} },
  confirm: () => true, alert(){}, requestAnimationFrame: () => 0, cancelAnimationFrame(){}, setInterval: () => 0, setTimeout: () => 0,
  matchMedia: () => ({ matches: false }), fetch: async () => { throw new Error('no network'); },
};
const names = Object.keys(env);
const A = new Function(...names, js + `
  return { S: () => S, DATA: () => DATA, C, CS, dayAgenda, agendaCard, setMins, mockDay, setLang: l => { S.lang = l; langApply(); } };`)(...names.map(n => env[n]));

// a plan of our own, so the checks don't depend on which subjects this copy has
const q = (id, day, marks) => ({ id, day, marks, year: '2025', part: 'A', num: id, topics: ['t'], prompt: 'x', answer: 'y', points: ['p'] });
const course = { id: 'agtest', code: 'AG1', subject: 'Agenda test', title: 'Agenda test', minsPerMark: 2, topics: [{id: 't', name: 'T'}],
  plan: [
    { day: 1, title: 'Lots', focus: 'f', checkpoint: 'c' },
    { day: 2, title: 'Own', focus: 'f', checkpoint: 'c', hours: 1, agenda: [[30, 'First half'], [30, 'Second half']], end: 'Done.' },
    { day: 3, title: 'Tiny', focus: 'f', checkpoint: 'c' },
    { day: 4, title: 'Mock', focus: 'f', checkpoint: 'c' },
  ],
  questions: [q('a', 1, 10), q('b', 1, 10), q('c', 1, 10), q('d', 1, 10), q('e', 1, 5), q('f', 2, 5), q('g', 3, 2), q('h', 4, 20)],
  readings: [{ id: 'r1', day: 1, title: 'The article', minutes: 25, claim: 'c' }],
  mock: { day: 4 } };
A.DATA().courses.push(course);
A.S().course = 'agtest'; A.S().lang = 'en';
A.CS();

const ag = A.dayAgenda(course.plan[0]);
ok('a day with no agenda gets one', Array.isArray(ag) && ag.length > 3, ag && ag.length);
const qRows = ag.filter(([, t]) => /^Questions? /.test(t));
ok('its questions come in more than one sitting', qRows.length >= 2, qRows.map(r => r[1]).join(' | '));
ok('…none much over 50 minutes, unless it is one long question', qRows.every(([m]) => m <= 60), qRows.map(r => r[0]).join(','));
ok('a break between sittings', ag.filter(([, t]) => /^Break/.test(t)).length === qRows.length - 1);
ok('the sittings number every question once, 1 to 5', qRows[0][1].startsWith('Questions 1') && /5:/.test(qRows[qRows.length - 1][1]));
const qMins = A.setMins(course.questions.filter(x => x.day === 1)).t;
const sum = qRows.reduce((a, [m]) => a + m, 0);
ok('the sittings add up to the questions\' time with marking (to 5 minutes each)', Math.abs(sum - qMins) <= 5 * qRows.length, `${sum} vs ${qMins}`);
ok('the reading is in it, by name', ag.some(([m, t]) => /The article/.test(t) && m === 25));
ok('it starts with setting up and ends going over what went wrong', /set up/.test(ag[0][1]) && /got wrong/.test(ag[ag.length - 1][1]));
ok('every row is a whole number of minutes, 5 or more', ag.every(([m]) => Number.isInteger(m) && m >= 5));

const card = A.agendaCard(course.plan[0]);
ok('the card says How the day runs', /How the day runs/.test(card));
ok('…and that it was worked out, at exam pace for now', /Worked out from the day/.test(card) && /exam pace/.test(card));
const total = ag.reduce((a, [m]) => a + m, 0), hm = m => Math.floor(m / 60) + ':' + String(m % 60).padStart(2, '0');
ok('its last time is the whole day\'s length', card.includes(`<span class="agT">${hm(total)}</span>`), hm(total));

const own = A.agendaCard(course.plan[1]);
ok('a plan\'s own agenda is kept as written', /First half/.test(own) && /Second half/.test(own) && /Done\./.test(own) && !/Worked out/.test(own));
ok('a day under half an hour gets none', A.dayAgenda(course.plan[2]) === null && A.agendaCard(course.plan[2]) === '');
ok('the mock\'s day gets none', A.mockDay() === 4 && A.dayAgenda(course.plan[3]) === null);
ok('nor a repair step', A.dayAgenda(Object.assign({}, course.plan[0], { redo: true })) === null);

A.setLang('sv');
ok('in Swedish, Så går dagen till', /Så går dagen till/.test(A.agendaCard(course.plan[0])));
A.setLang('nl');
ok('in Dutch, Hoe de dag verloopt', /Hoe de dag verloopt/.test(A.agendaCard(course.plan[0])));

console.log(`\n${passes} passed, ${fails} failed`);
process.exit(fails ? 1 : 0);
