// miniSimeon, on the side of your screen (minisimeon.js): the parts that don't draw anything, so a test can check
// them (desktop/tests/test_minisimeon.js). The Mac app's EdgeTabLogic.swift, the same rules: where the tab and its
// card go on a screen, which plans it lists, what its tab says, and every setting it has (Settings → Appearance),
// each a key in settings.json named as the Mac's UserDefaults keys are.
// Coordinates are a monitor's work area (clear of the taskbar), from its top left, in its logical pixels.
"use strict";

const MiniLogic = (() => {
  /** Every setting, with what it is when the student hasn't chosen (EdgeTabPrefs.defaults). */
  const DEFAULTS = {
    edgeOn: false,          // the tab is there at all; off until the student turns it on
    edgeSide: "right",      // "right" or "left"
    edgePlace: 0.62,        // how far up the edge its middle is, 0 (bottom) to 1 (top)
    edgeColour: "black",    // COLOURS
    edgeSize: "m",          // "s", "m" or "l"
    edgeShows: "ring",      // what's on the tab: SHOWS
    edgeDot: false,         // a dot under Simeon while today isn't done (off: the ring says it)
    edgeOpacity: 1,         // the tab, shut and left alone: 0.35 to 1
    edgeHover: false,       // opens when the pointer rests on it, not only on a click
    edgeMotion: "bouncy",   // "bouncy" or "smooth" (reduced motion: a fade, whatever this is)
    edgeHello: true,        // the card: hello and streak
    edgeGoal: true,         // …your goal's ring
    edgePlans: true,        // …a row per plan
    edgeOnlyLeft: false,    // …only the plans with something left today
    edgeCountdown: true,    // …the days to each exam
    edgeBars: true,         // …a bar for each day's progress
    edgeButtons: true,      // …Open Simeon and Ask Simeon
    edgeFullScreen: false,  // over full-screen apps too
    edgeNudge: false,       // peeks out once in the afternoon when nothing's been studied
  };
  /** Kept by the tab itself, not chosen: the screen it was left on (a monitor's name), the day it last peeked. */
  const KEPT = ["edgeScreen", "edgeNudged"];

  const MAIN_COLOURS = ["black", "white", "offwhite", "grey"];
  const MORE_COLOURS = ["auto", "orange", "blue", "green", "purple", "pink", "graphite"];
  const COLOURS = MAIN_COLOURS.concat(MORE_COLOURS);
  const SHOWS = ["simeon", "ring", "left", "exam"];

  /** A setting as it is now: the student's, if it's one it may be, or the default. */
  function setting(settings, key) {
    const v = (settings || {})[key], d = DEFAULTS[key];
    if (v == null || typeof v !== typeof d) return d;
    if (key === "edgeColour" && !COLOURS.includes(v)) return d;
    if (key === "edgeShows" && !SHOWS.includes(v)) return d;
    if (key === "edgeSize" && !["s", "m", "l"].includes(v)) return d;
    if (key === "edgeSide" && !["left", "right"].includes(v)) return d;
    if (key === "edgeMotion" && !["bouncy", "smooth"].includes(v)) return d;
    if (key === "edgeOpacity") return Math.max(0.35, Math.min(1, v));
    if (key === "edgePlace") return Math.max(0, Math.min(1, v));
    return v;
  }

  /** Whether `value` may be kept as `key` (set_setting asks the same in Rust). */
  function valid(key, value) {
    if (key === "edgeScreen" || key === "edgeNudged") return typeof value === "string" && value.length <= 200;
    if (!(key in DEFAULTS) || typeof value !== typeof DEFAULTS[key]) return false;
    return setting({ [key]: value }, key) === value;
  }

  // ---------- sizes

  function size(key) {
    if (key === "s") return { tab: { w: 38, h: 48 }, card: { w: 300, h: 400 }, pixel: 1 };
    if (key === "l") return { tab: { w: 54, h: 68 }, card: { w: 380, h: 500 }, pixel: 1.5 };
    return { tab: { w: 46, h: 58 }, card: { w: 340, h: 450 }, pixel: 1.25 };
  }

  /** The open card's height for what it shows: the header (always: Simeon's in it), then the goal, the plans and
   *  the buttons if they're shown. Never more than the size's card (that's for geometry); a long list scrolls. */
  function cardHeight({ rows, goal, plans, buttons }) {
    let h = 28 + 54;
    if (goal) h += 64;
    if (plans) h += Math.max(1, rows) * 60 + 4;
    if (buttons) h += 40;
    return Math.max(h, 150);
  }

  // ---------- where it goes

  /** Room left around the shape for its shadow, on every side but the screen's edge: the open card's shadow
   *  (18px blur, 4 down) needs it, and a window any tighter cuts it off in a faint box. */
  const MARGIN = 30;
  const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

  /** The tab and the card on a screen. `visible`: the work area {x, y, w, h}; `place` 0…1 the tab's middle up the edge. */
  function geometry({ visible, right, place, size: sz }) {
    const v = visible, m = MARGIN;
    const tw = sz.tab.w, th = sz.tab.h;
    const mid = v.y + (1 - clamp(place, 0, 1)) * v.h;
    // as far from the screen's top and bottom as the card keeps, so the card always covers it
    const ty = Math.max(v.y + m, Math.min(v.y + v.h - th - m, mid - th / 2));
    const tab = { x: right ? v.x + v.w - tw : v.x, y: ty, w: tw, h: th };
    const cw = Math.min(sz.card.w, v.w - 2 * m), ch = Math.min(sz.card.h, v.h - 2 * m);
    const cy = Math.max(v.y + m, Math.min(v.y + v.h - ch - m, ty + th / 2 - ch / 2));
    const card = { x: right ? v.x + v.w - cw : v.x, y: cy, w: cw, h: ch };
    return { visible: v, right, tab, card };
  }

  /** The window that holds `shape`: the shape with room for its shadow, except at the edge. */
  function windowAround(g, shape) {
    return { x: g.right ? shape.x - MARGIN : shape.x, y: shape.y - MARGIN, w: shape.w + MARGIN, h: shape.h + 2 * MARGIN };
  }

  /** `r` inside `win`, from its top left. */
  const local = (r, win) => ({ x: r.x - win.x, y: r.y - win.y, w: r.w, h: r.h });

  /** Both rectangles together. */
  function union(a, b) {
    const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y);
    return { x, y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y };
  }

  /** Let go after a drag with the tab's middle at `point`: the nearer edge, and how far up it. */
  function snap(point, visible) {
    const place = visible.h > 0 ? 1 - (point.y - visible.y) / visible.h : 0.5;
    return { right: point.x >= visible.x + visible.w / 2, place: clamp(place, 0, 1) };
  }

  // ---------- what it shows (today.json, as the study page wrote it: TodaySummary)

  /** The plan's day on `date`: today's, as the page fixed it, or, read on a later date, the next one still to do. */
  const day = (s, p, date) => (date === s.date ? p.today : p.next) || { day: 1, title: "", total: 0, done: 0, mins: 0 };

  /** Today's work for a plan is done (a day with nothing to mark counts once something was studied). */
  function doneToday(s, p, date) {
    if (p.finished) return true;
    const d = day(s, p, date);
    if (date !== s.date) return false;
    return d.total === 0 ? (p.studied || 0) > 0 : d.done >= d.total;
  }

  /** The card's rows: every plan, in the student's order, with the names they gave them; with `onlyLeft`, only
   *  those with something still to do today (a finished plan never has). */
  function plans(s, onlyLeft, date) {
    const order = s.order || [], names = s.names || {};
    const at = id => { const i = order.indexOf(id); return i < 0 ? Infinity : i };
    const sorted = (s.plans || []).map((p, i) => [p, i])
      .sort((a, b) => at(a[0].id) !== at(b[0].id) ? at(a[0].id) - at(b[0].id) : a[1] - b[1]).map(x => x[0]);
    const named = sorted.map(p => names[p.id] ? Object.assign({}, p, { name: names[p.id] }) : p);
    return onlyLeft ? named.filter(p => !p.finished && !doneToday(s, p, date)) : named;
  }

  /** Plans done today, and of how many (finished plans left out of both). */
  function doneCount(s, date) {
    const live = (s.plans || []).filter(p => !p.finished);
    return { done: live.filter(p => doneToday(s, p, date)).length, of: live.length };
  }

  /** The dot: some plan still has work today. */
  function dot(s, date) {
    if (!s) return false;
    const c = doneCount(s, date);
    return c.done < c.of;
  }

  /** Questions still to mark today, every plan together. */
  function left(s, date) {
    return (s.plans || []).filter(p => !p.finished).reduce((n, p) => {
      const d = day(s, p, date);
      return n + Math.max(0, d.total - (date === s.date ? d.done : 0));
    }, 0);
  }

  /** Today's part done, 0…1: questions marked of those set, every plan together. */
  function progress(s, date) {
    const live = (s.plans || []).filter(p => !p.finished);
    if (!live.length) return 1;
    const total = live.reduce((n, p) => n + day(s, p, date).total, 0);
    if (total <= 0) return doneCount(s, date).done / live.length;
    return (total - left(s, date)) / total;
  }

  /** Days to the nearest exam still ahead, null without one. */
  function examIn(s, date) {
    const d = x => /^\d{4}-\d{2}-\d{2}$/.test(x || "") ? Date.UTC(+x.slice(0, 4), +x.slice(5, 7) - 1, +x.slice(8, 10)) / 864e5 : null;
    const t = d(date); if (t == null) return null;
    const ahead = (s.plans || []).filter(p => !p.finished).map(p => d(p.exam)).filter(x => x != null && x >= t).map(x => x - t);
    return ahead.length ? Math.min(...ahead) : null;
  }

  /** Time to peek out: it's afternoon, nothing's been studied today, there's work left, and it hasn't today. */
  function nudgeDue(s, date, hour, nudged) {
    if (!s || hour < 16 || hour >= 22 || nudged === date || ((s.dates || {})[date] || 0) !== 0) return false;
    return dot(s, date);
  }

  /** The streak up to `date`, as the page's streakOf and the Mac's Profile.streak: days in a row studied; today not yet
   *  studied leaves it going; a day off in your time (rule.off, weekdays, 0 Sunday) never breaks it; a missed day uses a
   *  freeze, one earned for every 7 days studied and two held at most, none used while there's no streak; the days the old
   *  rule let off (rule.grant) count as freezes given. {days, today, held, frozen}. */
  function streakOf(dates, date, rule) {
    const out = { days: 0, today: false, held: 0, frozen: [] };
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date || "")) return out;
    rule = rule || {};
    const off = rule.off || [], away = new Set(rule.away || []), grant = new Set(rule.grant || []);
    const on = iso => ((dates || {})[iso] || 0) > 0;
    const num = iso => Date.UTC(+iso.slice(0, 4), +iso.slice(5, 7) - 1, +iso.slice(8, 10)) / 864e5;
    const iso = n => new Date(n * 864e5).toISOString().slice(0, 10);
    const first = Object.keys(dates || {}).filter(on).sort()[0];
    let n = 0, since = 0, held = 0;
    const earn = () => { if (++since >= 7) { since = 0; held = Math.min(2, held + 1) } };
    if (first) for (let k = num(first), end = num(date), i = 0; k < end && i < 4000; k++, i++) {
      const d = iso(k);
      if (on(d)) { n++; earn(); continue }
      if (!n || off.includes(new Date(k * 864e5).getUTCDay()) || away.has(d)) continue;
      if (grant.has(d)) out.frozen.push(d);
      else if (held > 0) { held--; out.frozen.push(d) }
      else { n = 0; since = 0 }
    }
    if (on(date)) { n++; earn() }
    out.days = n; out.today = on(date); out.held = held;
    return out;
  }
  /** Days in a row studied, up to `date` (streakOf's days). */
  function streak(dates, date, rule) { return streakOf(dates, date, rule).days }

  /** Minutes as the card says them: 40 min, 2 h, 1 h 30. */
  const hm = m => m >= 60 ? (m % 60 === 0 ? `${m / 60} h` : `${Math.floor(m / 60)} h ${m % 60}`) : `${m} min`;

  return { DEFAULTS, KEPT, MAIN_COLOURS, MORE_COLOURS, COLOURS, SHOWS, MARGIN, setting, valid, size, cardHeight, geometry,
    windowAround, local, union, snap, day, doneToday, plans, doneCount, dot, left, progress, examIn, nudgeDue, streak, streakOf, hm };
})();
if (typeof module !== "undefined") module.exports = MiniLogic;
