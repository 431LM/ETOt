// Tests des Setup-Radars: Statuslogik, Signalverfolgung, Ranking, Filter
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");
const R = require("../js/radar.js");

const M = { id: "GOLD", name: "Gold", symbol: "PAXG/USDT" };
const bar = (t, h, l, c) => ({ time: t, open: c, high: h, low: l, close: c, volume: 1 });
const sig = { time: 100, dir: 1, entry: 100, sl: 99, tp1: 101, tp2: 102, tp3: 103, tp4: 104, score: 70, grade: "BUY", setup: "Pullback", trigger: "Trigger: Pullback" };

test("trackSignal: Stop vor Ziel in derselben Kerze; Einstand nach TP1", () => {
  assert.deepEqual(R.trackSignal(sig, [bar(200, 101.5, 98.5, 100)]).stopped, true);
  const t = R.trackSignal(sig, [bar(200, 101.2, 100.1, 101), bar(300, 101.1, 99.9, 100)]);
  assert.equal(t.tpHit, 1); assert.equal(t.stopped, true); assert.equal(t.stopAtEntry, true);
  assert.equal(R.trackSignal(sig, [bar(200, 104.5, 100, 104)]).tpHit, 4);
});

test("buildEntry: Status NEU / AKTIV / Erledigt aus echten Engine-Daten", () => {
  const bars = TOI.demoBars(4000, 300, 31, 1_700_006_400);
  const out = TOI.run(bars, TOI.profileFor(300));
  const k = out.rows.findIndex((r, i) => i > 400 && r.buy);
  assert.ok(k > 0);
  const closed = bars.slice(0, k + 1);
  const last = TOI.run(closed, TOI.profileFor(300)).rows.at(-1);
  const e = R.buildEntry({ market: M, tf: 300, tfLabel: "5m", last, signals: out.signals.filter((s) => s.time <= bars[k].time), closedBars: closed, now: 0 });
  assert.equal(e.status, "NEU"); assert.equal(e.dir, 1); assert.ok(e.entryLo < e.entry && e.entryHi > e.entry);
  assert.ok(/BUY/.test(e.grade)); assert.equal(e.hypothetical, false);
  assert.ok(Math.abs(e.riskAbs - (e.entry - e.sl)) < 1e-9);
});

test("buildEntry: ohne Signal → SETUP/BIAS/WAIT, Level als hypothetisch markiert", () => {
  const bars = TOI.demoBars(3000, 300, 7, 1_700_006_400);
  const out = TOI.run(bars, TOI.profileFor(300));
  const seen = new Set();
  for (let k = 500; k < 3000; k += 37) {
    const e = R.buildEntry({ market: M, tf: 300, tfLabel: "5m", last: out.rows[k], signals: [], closedBars: bars.slice(0, k + 1), now: 0 });
    seen.add(e.status);
    if (e.status === "WAIT" || e.status === "BIAS") assert.equal(e.hypothetical, true);
    assert.ok(e.score >= 0 && e.score <= 100);
  }
  assert.ok(seen.has("WAIT"));
});

test("rankEntries: Signale vor Setups vor Bias vor Wait; innerhalb nach Score", () => {
  const mk = (status, score, extra) => Object.assign({ status, statusRank: R.STATUS_RANK[status], score, roomR: 2, riskPct: 0.3, market: "GOLD", tf: 300, setup: ["Trend"], dir: 1 }, extra);
  const list = [mk("WAIT", 90), mk("BIAS", 70), mk("AKTIV", 61), mk("NEU", 65), mk("BIAS", 85), mk("SETUP", 60)];
  assert.deepEqual(R.rankEntries(list, "beste").map((e) => e.status + e.score), ["NEU65", "AKTIV61", "SETUP60", "BIAS85", "BIAS70", "WAIT90"]);
  assert.equal(R.rankEntries(list, "score")[0].score, 90);
  assert.equal(R.filterEntries(list, "signale").length, 2);
  assert.equal(R.filterEntries(list, "wait").length, 1);
});

test("Governance: nicht validierte Strategie → BLOCKED, validierte → handelbar; KEIN TRADE ohne Kandidat", () => {
  const e = { status: "NEU", marketName: "Gold", tfLabel: "4h", score: 70 };
  const blocked = R.govern(e, { strategyId: "toi-core", strategyStatus: "REJECTED", data: { ok: true } });
  assert.equal(blocked.gov, "BLOCKED"); assert.equal(blocked.tradable, false); assert.equal(blocked.observedStatus, "TRIGGERED");
  const ok = R.govern(e, { strategyId: "toi-core", strategyStatus: "PAPER_TEST", data: { ok: true } });
  assert.equal(ok.gov, "TRIGGERED"); assert.equal(ok.tradable, true);
  assert.equal(R.govern(e, { strategyId: "x", strategyStatus: "PAPER_TEST", data: { ok: false, reason: "Datenstatus STALE" } }).gov, "BLOCKED");
  assert.equal(R.govern(e, { strategyId: "x", strategyStatus: "PAPER_TEST", data: { ok: true }, risk: { ok: false, reasons: ["Tagesverlust"] } }).gov, "BLOCKED");
  assert.equal(R.govern({ status: "WAIT", marketName: "G", tfLabel: "1h" }, { strategyStatus: "PAPER_TEST", lastSignal: { stopped: true } }).gov, "INVALIDATED");
  assert.equal(R.govern({ status: "WAIT", marketName: "G", tfLabel: "1h" }, { strategyStatus: "PAPER_TEST", lastSignal: { stopped: false } }).gov, "EXPIRED");
  const d0 = R.decision([blocked]); assert.equal(d0.trade, false); assert.ok(d0.reasons.length > 0);
  assert.equal(R.decision([blocked, ok]).best, ok);
  const running = R.govern(Object.assign({}, e, { status: "AKTIV" }), { strategyId: "toi-core", strategyStatus: "PAPER_TEST", data: { ok: true } });
  const d1 = R.decision([running]); assert.equal(d1.trade, false, "laufende Position ist kein neuer Einstieg"); assert.equal(d1.running.length, 1);
});
