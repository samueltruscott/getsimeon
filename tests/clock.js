// A clock the suites can set, so a check never depends on what day it happens to be (review M-3, M-4).
//   node -r ./tests/clock.js tests/test_x.js     with SIMEON_TEST_NOW=2027-02-01T10:00 (any Date-readable time):
//       every suite run so believes it's that moment (the clock still ticks from there)
//   const clock = require('./clock'); clock.pin('2026-12-09T14:00');   a suite pinning its own "now"
//   clock.pinDay(14)                          today (or SIMEON_TEST_NOW's day), at 14:00
// The page runs in the suite's own realm (new Function), so replacing the global Date is enough; Date.now(),
// new Date() and Date() all move, and everything with arguments (new Date(2026, 11, 8)) is untouched.
const RealDate = global.__simeonRealDate || Date;
let offset = 0;

function FakeDate(...a) {
  if (!new.target) return new RealDate(RealDate.now() + offset).toString();
  return a.length ? new RealDate(...a) : new RealDate(RealDate.now() + offset);
}
FakeDate.prototype = RealDate.prototype;
FakeDate.now = () => RealDate.now() + offset;
FakeDate.parse = RealDate.parse;
FakeDate.UTC = RealDate.UTC;
Object.defineProperty(FakeDate, 'name', { value: 'Date' });

function pin(when) {
  const t = when instanceof RealDate ? when.getTime() : typeof when === 'number' ? when : new RealDate(when).getTime();
  if (!Number.isFinite(t)) throw new Error('clock.pin: not a time: ' + when);
  offset = t - RealDate.now();
  if (global.Date !== FakeDate) { global.__simeonRealDate = RealDate; global.Date = FakeDate; }
}
function reset() { offset = 0; }
// pinDay(14): today (or SIMEON_TEST_NOW's day) at 14:00 local, so a suite still runs on whatever date it's given but
// never late in the evening, across midnight or on the hour the clocks change.
function pinDay(hour = 14) {
  const d = new RealDate(process.env.SIMEON_TEST_NOW ? new RealDate(process.env.SIMEON_TEST_NOW).getTime() : RealDate.now());
  pin(new RealDate(d.getFullYear(), d.getMonth(), d.getDate(), hour, 0, 0));
}

if (process.env.SIMEON_TEST_NOW && !global.__simeonClockFromEnv) {
  global.__simeonClockFromEnv = true;
  pin(process.env.SIMEON_TEST_NOW);
}
module.exports = { pin, pinDay, reset, RealDate, now: () => new FakeDate(), fromEnv: !!process.env.SIMEON_TEST_NOW };
