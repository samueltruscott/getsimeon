// miniSimeon, on the side of your screen (desktop/ui/minisimeon-logic.js): the Mac app's checks of EdgeTabLogic in
// test_build_runner.swift, the same rules here. `node desktop/tests/test_minisimeon.js`; cargo test runs it too.
"use strict";
const L = require("../ui/minisimeon-logic.js");

let fails = 0;
const ok = (what, cond, said) => { console.log((cond ? "  ok   " : "  FAIL ") + what + (cond || said == null ? "" : `  (${said})`)); if (!cond) fails++ };
const near = (a, b) => Math.abs(a - b) < 0.001;

console.log("miniSimeon (minisimeon-logic.js):");
const plan = (id, name, done, total, exam, finished) => ({ id, name, title: name, colour: "#1D9E75", icon: "chart", unit: "day", days: 20, exam,
  today: { day: 4, title: "t", total, done, mins: 30 }, next: { day: 5, title: "t", total: 6, done: 0, mins: 30 }, studied: done, finished: !!finished });
const s = { date: "2026-10-21", dates: { "2026-10-20": 3 }, order: ["b", "a", "c"], names: { a: "My stats" },
  plans: [plan("a", "Statistics", 5, 5, "2026-10-30"), plan("b", "Macro", 2, 7, "2026-11-05"), plan("c", "Old", 0, 0, "2026-06-01", true)] };
const rows = L.plans(s, false, "2026-10-21");
ok("the card's plans follow the student's order", rows.map(p => p.id).join() === "b,a,c", rows.map(p => p.id));
ok("…with the names they gave them", rows.find(p => p.id === "a").name === "My stats" && s.plans[0].name === "Statistics");
ok("only the ones with work left: the unfinished, not done today", L.plans(s, true, "2026-10-21").map(p => p.id).join() === "b");
const n = L.doneCount(s, "2026-10-21");
ok("done today: one of two (a finished plan doesn't count)", n.done === 1 && n.of === 2, JSON.stringify(n));
ok("questions left today", L.left(s, "2026-10-21") === 5);
ok("…read the next day, the next day's are all to do", L.left(s, "2026-10-22") === 12);
ok("today's part done", near(L.progress(s, "2026-10-21"), 7 / 12));
ok("…with no plans left, all of it", L.progress({ date: "2026-10-21", plans: [] }, "2026-10-21") === 1);
ok("the dot: something's left", L.dot(s, "2026-10-21") && !L.dot(null, "2026-10-21"));
ok("days to the nearest exam, a finished plan's left out", L.examIn(s, "2026-10-21") === 9);
ok("the peek: in the afternoon, nothing studied yet, once a day",
  L.nudgeDue(s, "2026-10-21", 16, null) && !L.nudgeDue(s, "2026-10-21", 11, null)
  && !L.nudgeDue(s, "2026-10-21", 17, "2026-10-21") && !L.nudgeDue(s, "2026-10-20", 17, null));
ok("…not late at night", !L.nudgeDue(s, "2026-10-21", 22, null));
ok("the streak: today not yet studied leaves it going", L.streak({ "2026-10-20": 1, "2026-10-19": 2 }, "2026-10-21") === 2);
ok("…a missed day with no freeze ends it, a day off in your time doesn't", L.streak({ "2026-10-21": 1, "2026-10-19": 1, "2026-10-18": 1 }, "2026-10-21") === 1
  && L.streak({ "2026-10-21": 1, "2026-10-19": 1, "2026-10-18": 1 }, "2026-10-21", { off: [2] }) === 3);
{
  const seven = {}; for (let i = 0; i < 7; i++) seven["2026-10-0" + (3 + i)] = 1;
  const k = L.streakOf(Object.assign(seven, { "2026-10-11": 1, "2026-10-12": 1, "2026-10-13": 1 }), "2026-10-13");
  ok("…a freeze for every 7 days studied, and a missed day uses it", k.days === 10 && k.held === 0 && k.frozen.join() === "2026-10-10");
  ok("…and the old rule's let-off days count as freezes given", L.streak({ "2026-10-13": 1, "2026-10-11": 1, "2026-10-10": 1 }, "2026-10-13", { grant: ["2026-10-12"] }) === 3);
}
ok("minutes as the card says them", L.hm(40) === "40 min" && L.hm(120) === "2 h" && L.hm(90) === "1 h 30");

// a 1440 × 875 work area, as the Mac's test has; here from the top left
const screen = { x: 0, y: 0, w: 1440, h: 875 };
const size = L.size("m");
const g = L.geometry({ visible: screen, right: true, place: 0.5, size });
const mid = r => r.y + r.h / 2;
ok("the tab sits against the right edge, its middle where it was left", g.tab.x + g.tab.w === 1440 && near(mid(g.tab), 437.5), JSON.stringify(g.tab));
ok("…the card too, level with it", g.card.x + g.card.w === 1440 && near(mid(g.card), mid(g.tab)));
const left = L.geometry({ visible: screen, right: false, place: 0.5, size });
ok("on the left edge", left.tab.x === 0 && left.card.x === 0);
const up = L.geometry({ visible: screen, right: true, place: 0.8, size });
ok("further up the edge is nearer the top", up.tab.y < g.tab.y && near(mid(up.tab), 875 * 0.2));
const low = L.geometry({ visible: screen, right: true, place: 0, size });
ok("at the very bottom, the card stays on the screen and still holds the tab",
  low.card.y + low.card.h <= 875 && low.card.y <= low.tab.y && low.card.y + low.card.h >= low.tab.y + low.tab.h, JSON.stringify([low.card, low.tab]));
const high = L.geometry({ visible: screen, right: true, place: 1, size });
ok("…and at the top", high.card.y >= 0 && high.tab.y >= 8);
const taskbar = { x: 1920, y: 0, w: 1920, h: 1032 };   // a second screen, with the taskbar along its bottom
const tb = L.geometry({ visible: taskbar, right: true, place: 0, size: L.size("l") });
ok("clear of the taskbar: inside the work area, on whichever screen", tb.tab.y + tb.tab.h <= 1032 - L.MARGIN && tb.card.y + tb.card.h <= 1032 && tb.tab.x + tb.tab.w === 3840);
const tiny = L.geometry({ visible: { x: 0, y: 0, w: 280, h: 300 }, right: true, place: 0.5, size });
ok("on a small screen the card shrinks to fit", tiny.card.w <= 280 - 2 * L.MARGIN && tiny.card.h <= 300 - 2 * L.MARGIN);
const w = L.windowAround(g, g.tab);
ok("the window leaves room for the shadow, but not past the edge", w.x + w.w === 1440 && w.x === g.tab.x - L.MARGIN && w.h === g.tab.h + 2 * L.MARGIN);
const loc = L.local(g.tab, w);
ok("the tab in its window, from the top left", loc.x === L.MARGIN && loc.y === L.MARGIN);
const open = L.windowAround(g, L.union(g.card, g.tab));
const inOpen = L.local(g.tab, open);
ok("open, the window holds the card and the tab where it was", inOpen.x + inOpen.w === open.w && inOpen.y >= 0 && inOpen.y + inOpen.h <= open.h);
const second = { x: 0, y: 0, w: 1920, h: 1050 };
const snapped = L.snap({ x: 60, y: 1050 * 0.75 }, second);
ok("let go near a screen's left edge: it goes there, as far up as it was", !snapped.right && near(snapped.place, 0.25));
ok("…past the middle, the right", L.snap({ x: 1500, y: -40 }, second).right && L.snap({ x: 1500, y: -40 }, second).place === 1);
ok("the card fits what it shows", L.cardHeight({ rows: 2, goal: true, plans: true, buttons: true }) < L.cardHeight({ rows: 4, goal: true, plans: true, buttons: true })
  && L.cardHeight({ rows: 0, goal: false, plans: false, buttons: false }) >= 150);

ok("off until it's turned on; pitch black, today's ring, no dot", L.DEFAULTS.edgeOn === false && L.DEFAULTS.edgeColour === "black"
  && L.DEFAULTS.edgeShows === "ring" && L.DEFAULTS.edgeDot === false);
ok("every colour and every thing on the tab has a default", L.COLOURS.includes(L.DEFAULTS.edgeColour) && L.SHOWS.includes(L.DEFAULTS.edgeShows)
  && L.MAIN_COLOURS.join() === "black,white,offwhite,grey" && L.MORE_COLOURS[0] === "auto");
ok("a setting not chosen, or not one it may be, is the default", L.setting({}, "edgeSize") === "m" && L.setting({ edgeColour: "teal" }, "edgeColour") === "black"
  && L.setting({ edgeOpacity: 0.1 }, "edgeOpacity") === 0.35 && L.setting({ edgeHover: true }, "edgeHover") === true);
ok("only what a setting may be is kept", L.valid("edgeColour", "white") && !L.valid("edgeColour", "teal") && !L.valid("edgeOn", "yes")
  && !L.valid("edgeOpacity", 2) && L.valid("edgeScreen", "\\\\.\\DISPLAY2") && !L.valid("edgeWhatever", true));

// the Mac's defaults, read from EdgeTabLogic.swift: the two apps start the same
const fs = require("fs"), path = require("path");
const swift = fs.readFileSync(path.join(__dirname, "../../local/mac-app/Sources/EdgeTabLogic.swift"), "utf8");
const block = swift.slice(swift.indexOf("static let defaults"), swift.indexOf("static func register"));
const mac = {};
for (const m of block.matchAll(/(\w+): ("[^"]*"|[\d.]+|true|false)/g)) mac[m[1]] = JSON.parse(m[2]);
const keyOf = {};
for (const m of swift.matchAll(/static let (\w+) = "(edge\w+)"/g)) keyOf[m[1]] = m[2];
// only miniSimeon's own (edge…) settings: the Mac's menu bar is a setting of its own
const macDefaults = Object.fromEntries(Object.entries(mac).filter(([k]) => keyOf[k]).map(([k, v]) => [keyOf[k], v]));
const differ = Object.keys(macDefaults).filter(k => macDefaults[k] !== L.DEFAULTS[k]).concat(Object.keys(L.DEFAULTS).filter(k => !(k in macDefaults)));
ok("every setting and its default as the Mac's", Object.keys(macDefaults).length >= 18 && differ.length === 0, differ.join());

console.log(fails ? `\n${fails} FAILURE(S)` : "\nALL MINISIMEON TESTS PASSED");
process.exit(fails ? 1 : 0);
