// A suite with nothing to check on this computer (no plan of the shape it needs, no Chrome…) says so and exits 77,
// the usual "skipped" code: tests/run_all.sh shows it as skipped, and nothing mistakes it for a pass (review M-3).
module.exports = function skip(why) {
  console.log(`SKIPPED: ${why}`);
  process.exit(77);
};
