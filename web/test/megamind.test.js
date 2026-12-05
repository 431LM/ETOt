/* MEGAMIND-Agent: Zustände, Ausführung, Kosten, Stop/Ziel, Lern-Pipeline, Persistenz, Neustart (node --test) */
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const TOI = require("../toi-engine.js");
const Lab = require("../js/lab.js");
const MM = require("../js/megamind.js");

const TF = 900, T0 = 1_700_006_400;
// Test-Strategie: Long-Signal genau auf der Kerze SIGNAL_AT, Stop 5 unter Schluss, Ziel 2 R
let SIGNAL_AT = null;
Lab.STRATEGIES["zz-test"] = { id: "zz-test", version: "t", name: "Teststrategie", defaults: {}, grid: {},
  prepare(bars) { return { bars }; },
  decide(st, i, pos) { if (pos || st.bars[i].time !== SIGNAL_AT) return null; return { side: "entry", dir: 1, stop: st.bars[i].close - 5, targets: [{ r: 2, frac: 1 }], maxBars: 0, tag: "Test" }; } };
// alle anderen Strategien über die Evidenz hart ausschließen → deterministisch
const EVID = {}; for (const id of Object.keys(Lab.STRATEGIES)) if (id !== "zz-test") EVID[id] = { expR: -1, n: 100, sd: 1, pMeanLE0: 1, status: "REJECTED" };
const COST = { spread: 0.45, slippage: 0.1, commissionPct: 0 };
const base = () => TOI.demoBars(400, TF, 3, T0).map((b) => ({ ...b, volume: 100 }));
const bar = (prev, o, h, l, c) => ({ time: prev.time + TF, open: o, high: h, low: l, close: c, volume: 100 });
function ctx(bars, o) { const last = bars[bars.length - 1]; return Object.assign({ now: last.time + TF + 20, bars, histBars: bars, price: last.close + 0.3, dataGate: { ok: true, status: "LIVE" }, eurusd: 1.1, evidence: EVID, cost: COST, killSwitch: false }, o || {}); }
function started() { const s = MM.newState({ market: "GOLD", tf: TF, now: T0 }); MM.control(s, "START", { now: T0 }); return s; }
function withSignal() { const b = base(); SIGNAL_AT = b[b.length - 1].time; return b; }

test("Einstieg zum Kurs bei Erkennung (nicht zum Signal-Schlusskurs); Signal- und Ausführungsdaten werden gespeichert", () => {
  const s = started(), b = withSignal(), c = ctx(b);
  MM.onBar(s, c);
  const p = s.acct.pos;
  assert.ok(p, "Position eröffnet");
  assert.equal(p.entry, c.price); assert.equal(p.signalPrice, b[b.length - 1].close); assert.equal(p.signalTime, b[b.length - 1].time); assert.equal(p.fillTime, c.now);
  assert.equal(p.stop, b[b.length - 1].close - 5);
  assert.ok(Math.abs(p.targets[0].price - (c.price + 2 * (c.price - p.stop))) < 1e-9, "Ziel relativ zum echten Einstieg");
  assert.ok(p.costR > 0 && p.riskEur > 0 && p.units > 0);
  const steps = new Set(s.log.map((l) => l.step));
  for (const st of ["DATA CHECK", "MARKET SCAN", "REGIME DETECTION", "PATTERN DETECTION", "POSITION MANAGEMENT", "STRATEGY SELECTION", "SETUP EVALUATION", "RISK CHECK", "PAPER EXECUTION", "NEXT SCAN"]) assert.ok(steps.has(st), "Schritt fehlt: " + st);
});

test("Zu spät erkannte Signale verfallen – kein rückwirkender Einstieg", () => {
  const s = started(), b = withSignal();
  MM.onBar(s, ctx(b, { now: b[b.length - 1].time + TF + 2000 }));
  assert.equal(s.acct.pos, null); assert.ok(s.decision.reasons.some((r) => /verfallen/.test(r)));
});

test("Schlechte Daten, Kill-Switch und gestoppter Agent verhindern Einstiege", () => {
  let s = started(), b = withSignal();
  MM.onBar(s, ctx(b, { dataGate: { ok: false, status: "STALE", reason: "veraltet" } })); assert.equal(s.acct.pos, null);
  s = started(); MM.onBar(s, ctx(b, { killSwitch: true })); assert.equal(s.acct.pos, null); assert.ok(s.log.some((l) => l.step === "RISK CHECK" && /Kill-Switch/.test(l.msg)));
  s = MM.newState({ tf: TF }); MM.onBar(s, ctx(b)); assert.equal(s.acct.pos, null); assert.equal(s.mode, "STOPPED");
});

test("Dieselbe Kerze wird nie zweimal ausgeführt (kein doppelter Einstieg nach ANALYZE NOW)", () => {
  const s = started(), b = withSignal(), c = ctx(b);
  MM.onBar(s, c); const id = s.acct.pos.id;
  MM.control(s, "STOP", { now: c.now + 5, price: c.price, cost: COST }); MM.control(s, "START", { now: c.now + 6 });
  MM.onBar(s, ctx(b, { now: c.now + 10 }));
  assert.equal(s.acct.pos, null, "kein zweiter Einstieg auf derselben Kerze"); assert.equal(s.acct.closed.length, 1); assert.equal(s.acct.closed[0].id, id);
});

test("Ziel erreicht: Ergebnis ≈ 2 R minus Kosten, Gebühren/Slippage in €, Analyse + Lernen + Re-Ranking laufen sofort", () => {
  const s = started(), b = withSignal(), c = ctx(b); MM.onBar(s, c);
  const p = s.acct.pos, nb = b.concat([bar(b[b.length - 1], p.entry, p.targets[0].price + 1, p.entry - 1, p.targets[0].price + 0.5)]);
  MM.onBar(s, ctx(nb));
  assert.equal(s.acct.pos, null); const t = s.acct.closed[0];
  assert.equal(t.reason, "Ziel"); assert.ok(t.grossR > 1.99 && t.grossR < 2.01); assert.ok(t.r < t.grossR && t.r > 1.8);
  assert.ok(t.costEur > 0 && t.slipEur > 0); assert.ok(Math.abs(t.pnlEur - t.r * t.riskEur) < 1e-9); assert.ok(Math.abs(s.acct.balance - (100 + t.pnlEur)) < 1e-9);
  assert.ok(t.analysis && t.analysis.result === "GEWINN");
  const after = s.log.slice(s.log.findIndex((l) => l.step === "TRADE CLOSED")).map((l) => l.step);
  for (const st of ["TRADE CLOSED", "+/- ANALYSIS", "ADAPTIVE LEARNING", "STRATEGY RE-RANKING"]) assert.ok(after.includes(st), st);
  assert.ok(s.learn.hyps.some((h) => h.strategy === "zz-test"), "Hypothesen zum Trade angelegt");
});

test("Stop und Ziel in derselben Kerze → Stop zählt (konservativ); Gap über den Stop → Ausführung zur Eröffnung", () => {
  let s = started(), b = withSignal(); MM.onBar(s, ctx(b));
  let p = s.acct.pos; MM.onBar(s, ctx(b.concat([bar(b[b.length - 1], p.entry, p.targets[0].price + 1, p.stop - 1, p.entry)])));
  let t = s.acct.closed[0]; assert.equal(t.reason, "Stop"); assert.ok(t.r < -1 && t.r > -1.4, String(t.r));
  s = started(); b = withSignal(); MM.onBar(s, ctx(b)); p = s.acct.pos;
  MM.onBar(s, ctx(b.concat([bar(b[b.length - 1], p.stop - 3, p.stop - 2, p.stop - 4, p.stop - 3)])));
  t = s.acct.closed[0]; assert.equal(t.reason, "Stop (Gap)"); assert.ok(t.r < -1.5);
});

test("Intrabar-Kurs löst Stop aus (onTick)", () => {
  const s = started(), b = withSignal(); MM.onBar(s, ctx(b)); const p = s.acct.pos;
  const t = MM.onTick(s, { now: ctx(b).now + 60, price: p.stop - 0.2, cost: COST, evidence: EVID });
  assert.ok(t && /Stop/.test(t.reason)); assert.equal(s.acct.pos, null);
});

test("PAUSE: keine neuen Einstiege, offene Position wird weiter verwaltet; STOP schließt zum aktuellen Kurs", () => {
  let s = started(), b = withSignal(); MM.control(s, "PAUSE", { now: T0 + 1 });
  MM.onBar(s, ctx(b)); assert.equal(s.acct.pos, null, "pausiert → kein Einstieg");
  s = started(); MM.onBar(s, ctx(b)); const p = s.acct.pos; MM.control(s, "PAUSE", { now: T0 + 2 });
  MM.onBar(s, ctx(b.concat([bar(b[b.length - 1], p.entry, p.entry + 1, p.stop - 1, p.stop - 0.5)])));
  assert.equal(s.acct.pos, null, "Position trotz Pause verwaltet (Stop)"); assert.equal(s.mode, "PAUSED");
  s = started(); MM.onBar(s, ctx(b)); MM.control(s, "STOP", { now: ctx(b).now + 30, price: s.acct.pos.entry + 1, cost: COST });
  assert.equal(s.mode, "STOPPED"); assert.equal(s.acct.pos, null); assert.match(s.acct.closed[0].reason, /STOP/);
});

test("Persistenz und Neustart: Zustand als JSON, nach Laden geht es nahtlos weiter", () => {
  const s = started(), b = withSignal(); MM.onBar(s, ctx(b));
  const json = MM.serialize(s), r = MM.restore(json, T0 + 99);
  assert.equal(r.mode, "RUNNING"); assert.deepEqual(r.acct.positions, JSON.parse(json).acct.positions); assert.equal(r.acct.pos, r.acct.positions[0], "Alias auf erste Position");
  assert.ok(/Neustart/.test(r.log[r.log.length - 1].msg));
  assert.deepEqual(r.learn.histCache, {}, "Replay-Cache wird nicht gespeichert");
  const p = r.acct.pos; MM.onBar(r, ctx(b.concat([bar(b[b.length - 1], p.entry, p.targets[0].price + 1, p.entry - 0.5, p.targets[0].price)])));
  assert.equal(r.acct.closed.length, 1); assert.equal(r.acct.closed[0].reason, "Ziel");
  assert.equal(MM.restore('{"v":99}'), null, "fremdes Format wird abgelehnt");
});

test("Re-Ranking: ausgeschlossene Strategien (klar negative Evidenz) nie im Ranking; Modus „nur validiert“ schließt Nicht-Validierte aus", () => {
  const s = started(), b = withSignal(); MM.onBar(s, ctx(b));
  const ex = s.learn.ranking.filter((r) => r.id !== "zz-test");
  assert.ok(ex.every((r) => r.state === "EXCLUDED" && r.rank === null));
  const v = MM.newState({ tf: TF, book: "VALIDATED" }); MM.control(v, "START", { now: T0 }); MM.onBar(v, ctx(b));
  assert.equal(v.acct.pos, null); assert.equal(v.learn.ranking.find((r) => r.id === "zz-test").state, "EXCLUDED");
});

test("Mehrere Positionen gleichzeitig bis maxPositions und Gesamtrisiko; Tagesende schließt alle und sperrt neue Einstiege", () => {
  const s = started(); let b = withSignal();
  const lim = { riskPct: 1, maxRiskPct: 3, minRR: 1, maxPositions: 2, maxOpenRiskPct: 3, maxExposurePct: 5000, maxLeverage: 100 };
  MM.onBar(s, ctx(b, { limits: lim })); assert.equal(s.acct.positions.length, 1);
  // neues Signal auf der nächsten Kerze → zweite Position
  b = b.concat([bar(b[b.length - 1], b[b.length - 1].close, b[b.length - 1].close + 0.5, b[b.length - 1].close - 0.5, b[b.length - 1].close + 0.2)]); SIGNAL_AT = b[b.length - 1].time;
  MM.onBar(s, ctx(b, { limits: lim })); assert.equal(s.acct.positions.length, 2, "zweite Position offen");
  b = b.concat([bar(b[b.length - 1], b[b.length - 1].close, b[b.length - 1].close + 0.5, b[b.length - 1].close - 0.5, b[b.length - 1].close + 0.2)]); SIGNAL_AT = b[b.length - 1].time;
  MM.onBar(s, ctx(b, { limits: lim })); assert.equal(s.acct.positions.length, 2, "Maximum 2 erreicht"); assert.match(s.decision.reasons[0], /Maximum 2/);
  const c = ctx(b, { limits: lim, flat: true }); c.now += 30;
  MM.onTick(s, c); assert.equal(s.acct.positions.length, 0, "Tagesende: alle geschlossen");
  assert.ok(s.acct.closed.slice(-2).every((t) => /Tagesende/.test(t.reason)));
  b = b.concat([bar(b[b.length - 1], b[b.length - 1].close, b[b.length - 1].close + 0.5, b[b.length - 1].close - 0.5, b[b.length - 1].close + 0.2)]); SIGNAL_AT = b[b.length - 1].time;
  MM.onBar(s, ctx(b, { limits: lim, flat: true })); assert.equal(s.acct.positions.length, 0); assert.match(s.decision.reasons[0], /Tagesende/);
  const json = MM.serialize(s); assert.ok(!/"pos":/.test(json), "Alias wird nicht doppelt gespeichert");
});

test("Ereignis-Journal: bedeutsame Ereignisse 7 Tage, Routine nicht; älter als 7 Tage fällt heraus", () => {
  const s = started(), b = withSignal(); MM.onBar(s, ctx(b));
  const j = s.journal.map((e) => e.step);
  assert.ok(j.includes("PAPER EXECUTION") && j.includes("RISK CHECK") && j.includes("CONTROL"));
  assert.ok(!j.includes("MARKET SCAN") && !j.includes("REGIME DETECTION"), "Routine nicht im Journal");
  const n = s.journal.length; MM.note(s, ctx(b).now + 8 * 86400, "CONTROL", "Test später", "info");
  assert.equal(s.journal.length, 1, "Einträge älter als 7 Tage entfernt"); assert.ok(n > 1);
});

test("GO (Get out): offene Position zum aktuellen Kurs schließen, Bot läuft weiter; ohne Kurs bleibt sie offen", () => {
  const MMg = require("../js/megamind.js"), T = 1796200000;
  const s = MMg.newState({ market: "GOLD", tf: 300, balance: 100000, now: T }); MMg.control(s, "START", { now: T });
  const pos = { id: "x", seq: 1, strategy: "toi-core-3r", strategyName: "TOI", dir: 1, signalTime: T, fillTime: T, entry: 3650, stop: 3640, sl: 3640, risk: 10, units: 1, riskEur: 10, fx: 1, left: 1, realized: 0, costR: 0, slipPx: 0, targets: [{ price: 3680, frac: 1, done: false }], maxBars: 0, barsHeld: 0, mfeR: 0, maeR: 0, features: {}, regime: [] };
  s.acct.positions.push(pos); s.acct.seq = 1;
  MMg.control(s, "EXIT", { now: T + 60, price: NaN });
  assert.equal(s.acct.positions.length, 1, "ohne Kurs nichts schließen");
  MMg.control(s, "EXIT", { now: T + 60, price: 3655, cost: { spread: 0, slippage: 0 } });
  assert.equal(s.acct.positions.length, 0); assert.equal(s.mode, "RUNNING", "Bot läuft weiter");
  const t = s.acct.closed[s.acct.closed.length - 1]; assert.ok(/GO/.test(t.reason)); assert.ok(t.r > 0.4 && t.r <= 0.5);
});

test("Break-even: ab +1 R Stop auf Einstand; Rücklauf schließt bei 0 R statt −1 R (Stop (Einstand))", () => {
  const MMg = require("../js/megamind.js"), T = 1796200000;
  const s = MMg.newState({ market: "GOLD", tf: 300, balance: 100000, now: T }); MMg.control(s, "START", { now: T });
  const pos = { id: "y", seq: 1, strategy: "momentum-3r", strategyName: "M", dir: 1, signalTime: T, fillTime: T, entry: 3650, stop: 3640, sl: 3640, risk: 10, units: 1, riskEur: 10, fx: 1, left: 1, realized: 0, costR: 0, slipPx: 0,
    targets: [{ price: 3660, frac: 0, be: true, done: false }, { price: 3680, frac: 1, done: false }], maxBars: 0, barsHeld: 0, mfeR: 0, maeR: 0, features: {}, regime: [] };
  s.acct.positions.push(pos); s.acct.seq = 1; const c = { spread: 0, slippage: 0 };
  MMg.onTick(s, { now: T + 60, price: 3661, cost: c });
  assert.equal(s.acct.positions.length, 1, "Position bleibt offen – frac 0 schließt nichts"); assert.equal(pos.sl, 3650, "Stop auf Einstand");
  MMg.onTick(s, { now: T + 120, price: 3649.9, cost: c });
  const t = s.acct.closed[s.acct.closed.length - 1]; assert.equal(t.reason, "Stop (Einstand)"); assert.ok(Math.abs(t.r) < 0.05, "≈ 0 R statt −1 R");
});

test("R-Stufen-Regel: 2,34 R erreicht → Stop/TP auf 2 R; Rückfall unter 2 R schließt bei 2 R; Stop wird nie zurückgesetzt", () => {
  const MMg = require("../js/megamind.js"), T = 1796200000;
  const s = MMg.newState({ market: "GOLD", tf: 300, balance: 100000, now: T }); MMg.control(s, "START", { now: T });
  const pos = { id: "z", seq: 1, strategy: "toi-core-3r", strategyName: "T", dir: 1, signalTime: T, fillTime: T, entry: 3650, stop: 3640, sl: 3640, risk: 10, units: 1, riskEur: 10, fx: 1, left: 1, realized: 0, costR: 0, slipPx: 0,
    targets: [{ price: 3681, frac: 1, done: false }], maxBars: 0, barsHeld: 0, mfeR: 0, maeR: 0, features: {}, regime: [] };
  s.acct.positions.push(pos); s.acct.seq = 1; const c = { spread: 0, slippage: 0 }, ctx = (t, p) => ({ now: T + t, price: p, cost: c, stepR: true });
  MMg.onTick(s, ctx(10, 3659.9)); assert.equal(pos.sl, 3640, "unter 1 R: Stop unverändert");
  MMg.onTick(s, ctx(20, 3661)); assert.equal(pos.sl, 3660, "1 R erreicht → Stop auf 1 R");
  MMg.onTick(s, ctx(30, 3673.4)); assert.equal(pos.sl, 3670, "2,34 R → Stop auf 2 R"); assert.equal(pos.stepK, 2);
  MMg.onTick(s, ctx(40, 3671)); assert.equal(s.acct.positions.length, 1, "über 2 R: bleibt offen"); assert.equal(pos.sl, 3670, "nie zurückgesetzt");
  MMg.onTick(s, ctx(50, 3669.9));
  const t = s.acct.closed[s.acct.closed.length - 1]; assert.equal(t.reason, "R-Stufe 2 R gesichert"); assert.ok(t.r > 1.95 && t.r < 2.0, "≈ 2 R");
});

test("R-Stufen-Regel im Backtest: Stop folgt den vollen R-Stufen ab der nächsten Kerze", () => {
  const L = require("../js/lab.js"), t0 = 1796200000, bar = (k, o, h, l, c) => ({ time: t0 + k * 300, open: o, high: h, low: l, close: c, volume: 1 });
  const S = { id: "x", defaults: {}, prepare: () => ({}), decide: (st, i, pos) => (i === 0 && !pos ? { side: "entry", dir: 1, stop: 90, targets: [{ r: 5, frac: 1 }], stepR: true } : null) };
  const bars = [bar(0, 100, 100, 100, 100), bar(1, 100, 123.4, 99, 122), bar(2, 122, 122, 115, 116)];
  const t = L.backtest(S, bars, {}, { tf: 300 }, {}).trades[0];
  assert.ok(Math.abs(t.r - 2) < 1e-9, "bei 2 R geschlossen: " + t.r);
});

test("R-Stufen-Regel: Kerzen-Hoch über 1 R, aktueller Kurs schon darunter → Stop nicht hinter den Kurs ziehen (kein Sofort-Ausstieg im Minus)", () => {
  const MMg = require("../js/megamind.js"), T = 1796200000;
  const s = MMg.newState({ market: "GOLD", tf: 300, balance: 100000, now: T }); MMg.control(s, "START", { now: T });
  const pos = { id: "w", seq: 1, strategy: "momentum-3r", strategyName: "M", dir: 1, signalTime: T, fillTime: T, entry: 3720, stop: 3706, sl: 3706, risk: 14, units: 1, riskEur: 10, fx: 1, left: 1, realized: 0, costR: 0, slipPx: 0,
    targets: [{ price: 3765, frac: 1, done: false }], maxBars: 0, barsHeld: 0, mfeR: 0, maeR: 0, features: {}, regime: [], stepR: true, checkedTo: T - 300 };
  s.acct.positions.push(pos); s.acct.seq = 1; const c = { spread: 0, slippage: 0 };
  // Kerze mit Hoch bei +1,2 R, aktueller Kurs 3715 (unter Einstand) – vorher: Stop auf 3734 → Ausstieg bei 3715 als „R-Stufe 1 R“ mit −0,36 R
  assert.equal(MMg.checkBar(s, pos, { time: T, open: 3720, high: 3737, low: 3714, close: 3716 }, { now: T + 300, price: 3715, cost: c }), null);
  assert.equal(pos.sl, 3706, "Stop bleibt, weil der Kurs nicht mehr über 1 R liegt");
  MMg.onTick(s, { now: T + 310, price: 3715, cost: c, stepR: true }); assert.equal(s.acct.positions.length, 1, "Position bleibt offen");
  // liegt der Kurs noch über 1 R, wird nachgezogen
  MMg.checkBar(s, pos, { time: T + 300, open: 3716, high: 3740, low: 3715, close: 3736 }, { now: T + 600, price: 3736, cost: c }); assert.equal(pos.sl, 3734);
});

test("Roboter-Status: Markt geschlossen (Wochenende) ist MARKET CLOSED, kein DATA ERROR", () => {
  const MMg = require("../js/megamind.js"), T = 1796200000;
  const s = MMg.newState({ market: "GOLD", tf: 300, balance: 100000, now: T }); MMg.control(s, "START", { now: T });
  MMg.note(s, T, "DATA CHECK", "Datenstatus LIVE – Markt geschlossen", "warn"); assert.equal(MMg.robotState(s, T + 5), "MARKET CLOSED");
  MMg.note(s, T + 10, "DATA CHECK", "Datenstatus STALE – Daten veraltet", "warn"); assert.equal(MMg.robotState(s, T + 15), "DATA ERROR");
});
