// Tests der Risk Engine: jede Regel einzeln, Priorität, Größe, keine Risikoerhöhung nach Verlusten
const test = require("node:test");
const assert = require("node:assert/strict");
const R = require("../js/risk.js");

const T = Date.parse("2026-11-30T12:00:00Z") / 1000; // Mittag UTC (Tagesgrenzen eindeutig)
const P = (x) => Object.assign({ dir: 1, entry: 3600, sl: 3590, targets: [3610, 3620, 3630, 3640], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, x || {});
const A = (x) => Object.assign({ balance: 100, peak: 100, open: [], closed: [], eurusd: 1 }, x || {});

test("Gültiger Vorschlag: Risiko 1 % inkl. Kosten, Größe aus Stop-Abstand", () => {
  const r = R.evaluate(P(), A());
  assert.ok(r.ok, r.reasons.join("; "));
  const dist = 10, cost = 0.45 + 0.2;
  assert.ok(Math.abs(r.sizing.units - 1 / (dist + cost)) < 1e-12);
  assert.ok(Math.abs(r.sizing.riskEur - 1) < 1e-9);
  assert.ok(r.sizing.rr > 1.5);
});

test("Kein Trade ohne Stop / Stop auf falscher Seite", () => {
  assert.ok(R.evaluate(P({ sl: NaN }), A()).reasons.some((x) => /ohne Stop/.test(x)));
  assert.ok(R.evaluate(P({ sl: 3610 }), A()).reasons.some((x) => /falschen Seite/.test(x)));
});

test("Datenqualität blockiert", () => {
  for (const s of ["STALE", "OFFLINE", "INVALID", "RECOVERING", undefined]) assert.equal(R.evaluate(P({ dataStatus: s }), A()).ok, false, String(s));
  assert.equal(R.evaluate(P({ dataStatus: "DELAYED" }), A()).ok, true);
});

test("Kill-Switch und Drawdown-Limit haben Vorrang", () => {
  assert.match(R.evaluate(P(), A({ killSwitch: true })).reasons[0], /Kill-Switch/);
  assert.match(R.evaluate(P(), A({ balance: 84, peak: 100 })).reasons[0], /Drawdown/);
});

test("Tagesverlust, Verlustserie und Cooldown verhindern Revenge-Trading", () => {
  const loss = (min, eur) => ({ exitTime: T - min * 60, entryTime: T - min * 60 - 600, pnlEur: eur });
  assert.ok(R.evaluate(P(), A({ balance: 97, closed: [loss(120, -3.1)] })).reasons.some((x) => /Tagesverlust/.test(x)));
  assert.ok(R.evaluate(P(), A({ closed: [loss(200, -0.5), loss(150, -0.5), loss(100, -0.5)] })).reasons.some((x) => /in Folge/.test(x)));
  assert.ok(R.evaluate(P(), A({ closed: [loss(10, -0.5)] })).reasons.some((x) => /Cooldown/.test(x)));
  assert.ok(R.evaluate(P(), A({ closed: [loss(40, -0.5)] })).ok);
});

test("Kosten/Spread/R:R-Grenzen", () => {
  assert.ok(R.evaluate(P({ sl: 3599 }), A()).reasons.some((x) => /Kosten/.test(x)));          // Stop zu eng
  assert.ok(R.evaluate(P({ spread: 3 }), A()).reasons.some((x) => /Spread/.test(x)));
  assert.ok(R.evaluate(P({ targets: [3605, 3612] }), A()).reasons.some((x) => /Chance\/Risiko/.test(x)));
});

test("Positions- und Trade-Limits", () => {
  const o = { units: 0.01, entry: 3600, riskEur: 1, time: T };
  assert.ok(R.evaluate(P(), A({ open: [o, o] })).reasons.some((x) => /offene Positionen/.test(x)));
  const many = Array.from({ length: 6 }, (_, k) => ({ entryTime: T - 3000 + k, exitTime: T - 2000 + k, pnlEur: 0.1 }));
  assert.ok(R.evaluate(P(), A({ closed: many })).reasons.some((x) => /Trades heute/.test(x)));
});

test("Exposure-/Hebellimit verkleinert die Position – Risiko steigt nie", () => {
  const r = R.evaluate(P({ sl: 3599.0, spread: 0.01, slippage: 0 }), A(), { maxExposurePct: 100, maxCostR: 1 });
  assert.ok(r.warnings.length && r.sizing.notionalEur <= 100 + 1e-9 && r.sizing.riskEur < 1);
});

test("Nach Verlusten nie größeres Risiko (fester Anteil des aktuellen Kontos)", () => {
  const a = R.evaluate(P(), A({ balance: 100 })), b = R.evaluate(P(), A({ balance: 95, peak: 100 }));
  assert.ok(b.sizing.riskEur < a.sizing.riskEur);
  assert.ok(R.evaluate(P(), A(), { riskPct: 5 }).sizing.riskPct <= R.LIMITS.maxRiskPct);
});

test("Tagesgrenze UTC: Verluste vom Vortag zählen nicht zum Tageslimit", () => {
  const t = Date.parse("2026-11-30T00:30:00Z") / 1000;
  const r = R.evaluate(P({ time: t }), A({ balance: 97, closed: [{ exitTime: t - 7200, entryTime: t - 7800, pnlEur: -3.1 }] }));
  assert.ok(!r.reasons.some((x) => /Tagesverlust/.test(x)));
});
