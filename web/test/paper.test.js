// Tests des virtuellen Demo-Kontos:  node --test web/test/
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");

const bar = (t, o, h, l, c) => ({ time: t, open: o, high: h, low: l, close: c, volume: 1 });
const sig = (t, dir, entry, sl, tp1, tp2) => ({ time: t, dir, entry, sl, tp1, tp2, score: 70 });
const opts = { tfSec: 60, evalBars: 60, eurusd: 1 };
const near = (a, b) => Math.abs(a - b) < 1e-9;

test("Long: SL-Treffer kostet genau das Risiko + Spread", () => {
  const acct = TOI.paperNew({ startTime: 0, cfg: { riskPct: 2, spread: 0.5, exitMode: "tp1", leverage: 1000 } });
  const bars = [bar(60, 100, 100, 100, 100), bar(120, 100, 100.5, 98.9, 99)];
  TOI.paperUpdate(acct, bars, [sig(60, 1, 100, 99, 101, 102)], opts);
  const t = acct.closed[0];
  assert.equal(t.result, "L"); assert.equal(t.reason, "SL");
  // Risiko 2 € bei 1 USD Abstand ⇒ 2 Einheiten; Spread 0,5 × 2 = 1 €
  assert.ok(near(t.units, 2)); assert.ok(near(t.pnlEur, -3)); assert.ok(near(acct.balance, 97));
});

test("Gleiche Kerze trifft SL und Ziel ⇒ Verlust (konservativ)", () => {
  const acct = TOI.paperNew({ startTime: 0, cfg: { spread: 0, exitMode: "tp1", leverage: 1000 } });
  TOI.paperUpdate(acct, [bar(60, 100, 100, 100, 100), bar(120, 100, 101.5, 98.5, 100)], [sig(60, 1, 100, 99, 101, 102)], opts);
  assert.equal(acct.closed[0].result, "L");
});

test("Split: ½ bei TP1, Stop auf Einstand, Rest Einstand ⇒ Gewinn = halbes TP1", () => {
  const acct = TOI.paperNew({ startTime: 0, cfg: { riskPct: 2, spread: 0, exitMode: "split", leverage: 1000 } });
  const bars = [bar(60, 100, 100, 100, 100), bar(120, 100, 101.2, 99.6, 101), bar(180, 101, 101, 99.9, 100)];
  TOI.paperUpdate(acct, bars, [sig(60, 1, 100, 99, 101, 102)], opts);
  const t = acct.closed[0];
  assert.equal(t.reason, "TP1 ½ + Einstand"); assert.equal(t.result, "W"); assert.ok(near(t.pnlEur, 1)); // 1 Einheit × 1 USD
});

test("Short mit TP2 im Split-Modus", () => {
  const acct = TOI.paperNew({ startTime: 0, cfg: { riskPct: 2, spread: 0, exitMode: "split", leverage: 1000 } });
  const bars = [bar(60, 100, 100, 100, 100), bar(120, 100, 100.2, 98.8, 99), bar(180, 99, 99.1, 97.9, 98)];
  TOI.paperUpdate(acct, bars, [sig(60, -1, 100, 101, 99, 98)], opts);
  const t = acct.closed[0];
  assert.equal(t.reason, "TP1 ½ + TP2"); assert.ok(near(t.pnlEur, 3)); // 1×1 + 1×2
});

test("Hebel begrenzt die Positionsgröße", () => {
  const acct = TOI.paperNew({ startTime: 0, cfg: { riskPct: 50, spread: 0, leverage: 2 } });
  TOI.paperUpdate(acct, [bar(60, 3000, 3000, 3000, 3000)], [sig(60, 1, 3000, 2999, 3001, 3002)], opts);
  assert.ok(near(acct.open[0].units, 100 * 2 / 3000)); // max Nominal = 200 €
});

test("Idempotent: erneute Verarbeitung derselben Kerzen ändert nichts", () => {
  const bars = TOI.demoBars(3000, 60, 21, 1_700_000_040);
  const out = TOI.run(bars, TOI.profileFor(60));
  const a = TOI.paperNew({ startTime: 0 });
  TOI.paperUpdate(a, bars, out.signals, opts);
  const snap = JSON.stringify(a);
  TOI.paperUpdate(a, bars, out.signals, opts);
  assert.equal(JSON.stringify(a), snap);
  assert.ok(a.closed.length > 5, "es wurden Trades ausgeführt");
});

test("Schrittweise = auf einmal (keine Zukunftsdaten, Neustart-sicher)", () => {
  const bars = TOI.demoBars(3000, 60, 33, 1_700_000_040);
  const out = TOI.run(bars, TOI.profileFor(60));
  const a = TOI.paperNew({ startTime: 0 }), b = TOI.paperNew({ startTime: 0 });
  TOI.paperUpdate(a, bars, out.signals, opts);
  for (let cut = 500; cut <= 3000; cut += 250) {
    const sigs = out.signals.filter((s) => s.time <= bars[cut - 1].time);
    TOI.paperUpdate(b, bars.slice(0, cut), sigs, opts);
    b._ = JSON.parse(JSON.stringify(b)); delete b._;
  }
  assert.deepEqual(JSON.parse(JSON.stringify(b)), JSON.parse(JSON.stringify(a)));
});

test("Kontostand = Start + Summe aller Trade-Ergebnisse; Kennzahlen konsistent", () => {
  const bars = TOI.demoBars(4000, 60, 5, 1_700_000_040);
  const out = TOI.run(bars, TOI.profileFor(60));
  const a = TOI.paperNew({ startTime: 0 });
  TOI.paperUpdate(a, bars, out.signals, opts);
  const sum = a.closed.reduce((s, t) => s + t.pnlEur, 0);
  assert.ok(near(a.balance, 100 + sum));
  const s = TOI.paperSummary(a, bars.at(-1).close, 1);
  assert.equal(s.trades, s.wins + s.losses + s.be);
  assert.equal(a.closed.length + a.open.length + a.skipped, out.signals.filter((x) => x.time >= bars[0].time).length);
  for (const t of a.closed) assert.ok(t.exitTime > t.time, "Ausstieg frühestens in der Folgekerze");
});

test("Konto ab jetzt ignoriert ältere Signale; Lücke wird erkannt", () => {
  const bars = TOI.demoBars(1000, 60, 8, 1_700_000_040);
  const out = TOI.run(bars, TOI.profileFor(60));
  const a = TOI.paperNew({ createdAt: bars[900].time, startTime: null });
  TOI.paperUpdate(a, bars, out.signals, opts);
  assert.ok(a.closed.concat(a.open).every((t) => t.time >= bars[900].time));
  TOI.paperUpdate(a, [bar(bars.at(-1).time + 3600, 1, 1, 1, 1)], [], opts);
  assert.equal(a.gaps.length, 1);
});

test("Risk-Hook: abgelehnte Einstiege werden nicht eröffnet und protokolliert", () => {
  const bars = TOI.demoBars(3000, 60, 21, 1_700_000_040);
  const out = TOI.run(bars, TOI.profileFor(60));
  const a = TOI.paperNew({ startTime: 0 });
  TOI.paperUpdate(a, bars, out.signals, Object.assign({}, opts, { riskCheck: () => ({ ok: false, reasons: ["Test-Sperre"] }) }));
  assert.equal(a.closed.length + a.open.length, 0); assert.ok(a.riskBlocked > 0); assert.equal(a.riskLog[0].reasons[0], "Test-Sperre");
});
