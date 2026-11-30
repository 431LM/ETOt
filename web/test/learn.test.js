/* Rapid Adaptive Learning: Analyse, Lernfenster, Einordnung, Hypothesen, Ranking (node --test) */
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const L = require("../js/learn.js");

const T = (o) => Object.assign({ id: "x", seq: 1, strategy: "s1", strategyName: "S1", dir: 1, tf: 900, signalTime: 1000, signalPrice: 100, fillTime: 1000 + 900 + 20, entry: 100.02, stop: 99,
  exitTime: 5000, exitPrice: 102, reason: "Ziel", r: 1.8, grossR: 1.95, costR: 0.15, pnlEur: 1.8, costEur: 0.15, slipEur: 0.05, riskEur: 1, balanceBefore: 100, mfeR: 2, maeR: -0.3, bars: 4, dataStatus: "LIVE", riskOk: true,
  features: { regime: "TRENDING", vol: "NORMAL_VOL", session: "London", dir: "Long", trend: "mit EMA200", volume: "Volumen hoch", stopWidth: "Stop 1–2,5 ATR" } }, o || {});

test("+/- Analyse: echte Werte, Einordnung, Regelkonformität, keine Schlussfolgerung aus einem Trade", () => {
  const a = L.analyze(T());
  assert.equal(a.result, "GEWINN"); assert.equal(a.netEur, 1.8); assert.ok(Math.abs(a.grossEur - 1.95) < 1e-9); assert.ok(Math.abs(a.pct - 1.8) < 1e-9);
  assert.equal(a.r, 1.8); assert.equal(a.feesEur, 0.15); assert.equal(a.slippageEur, 0.05); assert.equal(a.durationS, 5000 - 1920);
  assert.equal(a.exitQuality.label, "Ziel erreicht"); assert.ok(a.conformity.ok);
  assert.ok(a.learnings.some((x) => /kein Beweis/.test(x))); assert.ok(a.learnings.some((x) => /nicht allein aufgrund dieses Trades/.test(x)));
  const b = L.analyze(T({ r: -1.1, pnlEur: -1.1, reason: "Stop", mfeR: 1.3, dataStatus: "STALE", entry: 100.4 }));
  assert.equal(b.result, "VERLUST"); assert.equal(b.conformity.ok, false);
  assert.ok(b.errors.some((x) => /Datenqualität/.test(x)));
  assert.ok(b.errors.some((x) => /vom Signalkurs/.test(x)), "Ausführung 0,4 R vom Signal");
  assert.ok(/wieder abgegeben/.test(b.exitQuality.label));
});

test("Historischer Vergleich je Merkmal fließt als positiver/negativer Faktor ein (nur ab n ≥ 10)", () => {
  const a = L.analyze(T(), { segmentStats: (s, k, v) => (k === "regime" ? { n: 25, mean: -0.3 } : k === "session" ? { n: 5, mean: 1 } : null) });
  assert.ok(a.negatives.some((x) => /Marktregime „TRENDING“: historisch -0.30 R \(n=25\)/.test(x)));
  assert.ok(!a.positives.concat(a.negatives).some((x) => /Session/.test(x)), "n=5 zu klein");
});

test("Lernfenster 5/10/20/50/100/alle", () => {
  const rs = Array.from({ length: 30 }, (_, i) => (i % 3 === 0 ? -1 : 1));
  const w = L.windows(rs);
  assert.equal(w[5].n, 5); assert.equal(w[50].n, 30); assert.equal(w.all.n, 30);
  assert.ok(Math.abs(w.all.mean - 1 / 3) < 1e-12); assert.ok(Math.abs(w.all.winRate - 2 / 3) < 1e-12); assert.equal(w.all.pf, 2);
});

test("Einordnung: zu wenige Daten · Schwankung · Anzeichen · nachhaltige Verschlechterung · Datenfehler · Regimewechsel", () => {
  const mk = (rs, o) => rs.map((r) => Object.assign({ r, dataStatus: "LIVE" }, o || {}));
  assert.equal(L.classify(mk([1, -1, 1]), { expR: 0.2 }).label, "ZU WENIGE DATEN");
  assert.equal(L.classify(mk([1, -1, 1, -1, 0.5, 0.2, -0.4, 1, -1, 0.3]), { expR: 0.1, sd: 1 }).label, "NORMALE SCHWANKUNG");
  assert.equal(L.classify(mk(Array(12).fill(-1)), { expR: 0.3, sd: 1 }).label, "ANZEICHEN EINER VERÄNDERUNG");
  assert.equal(L.classify(mk(Array(22).fill(-1)), { expR: 0.3, sd: 1 }).label, "NACHHALTIGE VERSCHLECHTERUNG");
  assert.equal(L.classify(mk([1, 1, -1, 1, 1]).concat(mk([1], { dataStatus: "STALE" })), { expR: 0.3 }).label, "DATENFEHLER");
  assert.equal(L.classify(mk([0.5, -0.2, 0.4, -0.5, 0.6, 0.1]), { expR: 0.3, sd: 1, regimeExp: { RANGE: { n: 30, expR: -0.4 } } }, "RANGE").label, "REGIMEWECHSEL");
});

test("Hypothesen: echter Segment-Effekt wird GESTÜTZT (IS + OOS), dann vorwärts BESTÄTIGT; erzeugt nur einschränkende Filter", () => {
  const hist = []; for (let i = 0; i < 300; i++) { const rng = ((i * 7919) % 13) / 13; const reg = i % 2 ? "RANGE" : "TRENDING"; hist.push({ r: reg === "RANGE" ? -0.6 + rng * 0.4 : 0.6 + rng * 0.4, features: { regime: reg, session: i % 3 ? "London" : "Asien" } }); }
  const list = [];
  const f = { regime: "RANGE", session: "London" };
  let u = L.updateHypotheses(list, "s1", hist, [], f, 100);
  const h = list.find((x) => x.id === "s1|regime|RANGE");
  assert.equal(h.status, "GESTÜTZT"); assert.ok(h.weaker); assert.ok(/schwächer/.test(h.statement));
  assert.ok(u.tCrit > 1.96, "Mehrfachtest-Korrektur hebt die Schwelle");
  const sess = list.find((x) => x.id === "s1|session|London");
  assert.notEqual(sess.status, "GESTÜTZT", "Session hat keinen echten Effekt");
  const filters = L.filtersFrom(list);
  assert.equal(filters.length, 1); assert.equal(filters[0].value, "RANGE");
  const fwd = Array.from({ length: 24 }, (_, i) => ({ r: i % 2 ? -1 : 0.8, features: { regime: i % 2 ? "RANGE" : "TRENDING" } }));
  L.updateHypotheses(list, "s1", hist, fwd, f, 200);
  assert.equal(h.status, "BESTÄTIGT"); assert.ok(h.history.length >= 2, "Statuswechsel protokolliert");
});

test("Hypothesen: zu wenige Daten → BEOBACHTEN mit nächster Testanforderung; kein Effekt bei großer Stichprobe → VERWORFEN", () => {
  const list = [];
  L.updateHypotheses(list, "s2", [{ r: 1, features: { regime: "RANGE" } }], [], { regime: "RANGE" }, 1);
  assert.equal(list[0].status, "BEOBACHTEN"); assert.ok(/weitere historische Trades/.test(list[0].next));
  const flat = Array.from({ length: 200 }, (_, i) => ({ r: i % 2 ? 1 : -1, features: { regime: i % 4 < 2 ? "RANGE" : "TRENDING" } }));
  const l2 = []; L.updateHypotheses(l2, "s3", flat, [], { regime: "RANGE" }, 1);
  assert.equal(l2[0].status, "VERWORFEN");
});

test("Ranking: Evidenz mit Unsicherheitsabschlag; PAUSED/EXCLUDED nicht im Ranking; Veränderung gegenüber vorher", () => {
  const items = [
    { id: "a", state: "ACTIVE", hist: { expR: 0.3, n: 100, sd: 1 }, fwd: [] },
    { id: "b", state: "ACTIVE", hist: { expR: 0.5, n: 4, sd: 0.1 }, fwd: [] }, // wenig Evidenz → großer Abschlag
    { id: "c", state: "PAUSED", hist: { expR: 1, n: 100 }, fwd: [] },
    { id: "d", state: "WATCH", hist: { expR: 0.3, n: 100, sd: 1 }, fwd: [] },
  ];
  const r = L.rank(items, { regime: "RANGE", prev: [{ id: "b", rank: 1 }, { id: "a", rank: 2 }] });
  const byId = Object.fromEntries(r.map((x) => [x.id, x]));
  assert.equal(byId.a.rank, 1); assert.equal(byId.c.rank, null); assert.ok(byId.d.rank > byId.a.rank, "WATCH mit Abschlag");
  assert.ok(byId.b.score < byId.a.score); assert.equal(byId.a.delta, 1); assert.equal(byId.b.delta < 0, true);
  // schwache Vorwärtsergebnisse senken den Score
  const r2 = L.rank([{ id: "a", state: "ACTIVE", hist: { expR: 0.3, n: 50, sd: 1 }, fwd: Array(30).fill(-1) }], {});
  assert.ok(r2[0].post < 0);
});
