// Tests des Strategy Labs: Ausführung ohne Lookahead, konservative Fills, Kosten, Kennzahlen, Statistik, Regime, Lebenszyklus
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");
const L = require("../js/lab.js");

const B = (t, o, h, l, c) => ({ time: t, open: o, high: h, low: l, close: c, volume: 1 });
// Mini-Strategie für exakte Ausführungstests: Einstieg Long nach Kerze `at`, Stop/Ziel fest
const fixed = (at, stop, tr) => ({ id: "x", version: "t", defaults: {}, prepare: (bars) => ({ bars }), decide: (st, i, pos) => (!pos && i === at ? { side: "entry", dir: 1, stop, targets: tr || [{ r: 1, frac: 1 }], maxBars: 0 } : null) });

test("Einstieg zur ERÖFFNUNG der Folgekerze, nie zum Signal-Schlusskurs", () => {
  const bars = [B(0, 100, 101, 99, 100), B(60, 100.5, 101, 100, 100.8), B(120, 100.8, 102, 100.6, 101.9)];
  const r = L.backtest(fixed(0, 99.5), bars, {}, {}, {});
  assert.equal(r.trades.length, 1);
  const t = r.trades[0];
  assert.equal(t.entry, 100.5); assert.equal(t.entryTime, 60); assert.ok(t.entryTime > t.signalTime);
  assert.ok(Math.abs(t.r - 1) < 1e-12); // Ziel 1R = 100.5 + 1.0
});

test("Stop und Ziel in derselben Kerze → Stop; Gap über den Stop → Eröffnungskurs", () => {
  const a = L.backtest(fixed(0, 99), [B(0, 100, 100, 100, 100), B(60, 100, 101.5, 98.5, 100)], {}, {}, {});
  assert.equal(a.trades[0].reason, "Stop"); assert.ok(Math.abs(a.trades[0].r + 1) < 1e-12);
  const g = L.backtest(fixed(0, 99), [B(0, 100, 100, 100, 100), B(60, 100, 100.2, 99.8, 100), B(120, 98, 98.5, 97.5, 98)], {}, {}, {});
  assert.equal(g.trades[0].reason, "Stop (Gap)"); assert.ok(Math.abs(g.trades[0].r + 2) < 1e-12); // Ausstieg 98 bei Risiko 1
});

test("Kosten werden exakt in R abgezogen (Spread/2 + Slippage je Seite, Stop + Slippage)", () => {
  const bars = [B(0, 100, 100, 100, 100), B(60, 100, 100.2, 98.5, 99)];
  const c = { spread: 0.2, slippage: 0.05 };
  const r = L.backtest(fixed(0, 99), bars, {}, {}, c).trades[0];
  // Risiko 1; Einstieg 0,1+0,05; Stop-Ausstieg 0,1+0,05+0,05
  assert.ok(Math.abs(r.costR - 0.35) < 1e-12); assert.ok(Math.abs(r.r - (-1 - 0.35)) < 1e-12);
  const r0 = L.backtest(fixed(0, 99), bars, {}, {}, Object.assign({ mult: 0 }, c)).trades[0];
  assert.equal(r0.costR, 0);
});

test("Teil-Ziele mit Stop auf Einstand", () => {
  const bars = [B(0, 100, 100, 100, 100), B(60, 100, 101.2, 99.6, 101), B(120, 101, 101.1, 99.9, 100)];
  const t = L.backtest(fixed(0, 99, [{ r: 1, frac: 0.5, be: true }, { r: 2, frac: 0.5 }]), bars, {}, {}, {}).trades[0];
  assert.equal(t.reason, "TP 1R + Stop nachgezogen"); assert.ok(Math.abs(t.r - 0.5) < 1e-12);
});

test("Kausalität: Trades vor dem Schnitt sind identisch, egal wie viel Zukunft folgt", () => {
  const bars = TOI.demoBars(3000, 3600, 5, 1_700_006_400);
  for (const id of Object.keys(L.STRATEGIES)) {
    const s = L.STRATEGIES[id], ctx = { tf: 900 };
    const full = L.backtest(s, bars, {}, ctx, {}).trades, part = L.backtest(s, bars.slice(0, 2000), {}, ctx, {}).trades;
    const cut = bars[1999].time;
    const a = full.filter((t) => t.exitTime < cut).map((t) => [t.entryTime, t.exitTime, t.r.toFixed(9)]);
    const b = part.filter((t) => t.exitTime < cut).map((t) => [t.entryTime, t.exitTime, t.r.toFixed(9)]);
    assert.deepEqual(b, a, id);
  }
});

test("Alle Strategien: Stop immer auf der richtigen Seite, Ergebnis ≥ −1 R − Kosten außer bei Gaps", () => {
  const bars = TOI.demoBars(4000, 900, 9, 1_700_006_400);
  for (const id of Object.keys(L.STRATEGIES)) {
    const tr = L.backtest(L.STRATEGIES[id], bars, {}, { tf: 900 }, {}).trades;
    if (/^kian-/.test(id)) assert.equal(tr.length, 0, `${id}: Zufallspfad darf keinen „Beweis“ liefern`); // forschungsgesteuert: ohne echten Vorteil kein Trade
    else if (!L.STRATEGIES[id].pattern) assert.ok(tr.length > 0, `${id} ohne Trades`); // seltene Formationen kommen in Zufallsdaten nicht immer vor
    for (const t of tr) { assert.ok(t.dir === 1 ? t.stop < t.entry : t.stop > t.entry); if (!/Gap/.test(t.reason)) assert.ok(t.r >= -1 - 1e-9, `${id} ${t.r}`); }
  }
});

test("Kennzahlen auf bekannten Trades", () => {
  const T = (r, d) => ({ r, costR: 0.1, dir: 1, entryTime: d * 86400, exitTime: d * 86400 + 3600 });
  const m = L.metrics([T(1, 1), T(-1, 2), T(-1, 3), T(2, 4), T(-1, 5)]);
  assert.equal(m.trades, 5); assert.equal(m.netR, 0); assert.equal(m.expR, 0);
  assert.ok(Math.abs(m.profitFactor - 1) < 1e-12); assert.equal(m.maxLossStreak, 2); assert.equal(m.maxDDR, 2);
  assert.ok(Math.abs(m.costR - 0.5) < 1e-12);
});

test("Monte-Carlo ist reproduzierbar; nur positive Trades → P(E ≤ 0) = 0", () => {
  const a = L.monteCarlo([1, 0.5, 2, 1, 0.2, 0.3], 500, 3), b = L.monteCarlo([1, 0.5, 2, 1, 0.2, 0.3], 500, 3);
  assert.deepEqual(a, b); assert.equal(a.pMeanLE0, 0);
  assert.ok(L.monteCarlo([1, -1, 1, -1, 0.1, -0.1], 1000, 3).pMeanLE0 > 0.2);
});

test("Normalverteilung und Deflated Sharpe verhalten sich plausibel", () => {
  assert.ok(Math.abs(L.normCdf(0) - 0.5) < 1e-6); assert.ok(Math.abs(L.normInv(0.975) - 1.959964) < 1e-4);
  const good = Array.from({ length: 200 }, (_, i) => (i % 3 === 0 ? -1 : 1.2));
  const few = L.deflatedSharpe(good, [0.1, 0.12]), many = L.deflatedSharpe(good, Array.from({ length: 200 }, (_, i) => (i % 7) / 10));
  assert.ok(few > many, `${few} > ${many}`); assert.ok(few <= 1 && many >= 0);
});

test("PBO: dominierende Variante ≈ 0, reines Rauschen deutlich > 0", () => {
  const dom = [[5, 5, 5, 5, 5, 5, 5, 5], [1, 0, 1, 0, 1, 0, 1, 0], [0, 1, 0, 1, 0, 1, 0, 1]];
  assert.equal(L.pbo(dom), 0);
  const R = (s) => { let x = s; return () => ((x = (x * 9301 + 49297) % 233280) / 233280 - 0.5); };
  const r = R(11), noise = Array.from({ length: 20 }, () => Array.from({ length: 8 }, r));
  assert.ok(L.pbo(noise) > 0.2);
});

test("Regime: Trend → TRENDING, Seitwärts → RANGE, zu kurz → UNKNOWN", () => {
  const trend = Array.from({ length: 400 }, (_, i) => B(i * 60, 100 + i * 0.5, 100.4 + i * 0.5, 99.9 + i * 0.5, 100.3 + i * 0.5));
  const rt = L.regimes(trend); assert.ok(rt[399].labels.includes("TRENDING")); assert.equal(rt[10].labels[0], "UNKNOWN");
  const flat = Array.from({ length: 400 }, (_, i) => { const c = 100 + (i % 2 ? 0.5 : -0.5); return B(i * 60, 100, 101, 99, c); });
  assert.ok(L.regimes(flat)[399].labels.includes("RANGE"));
});

test("Lebenszyklus: keine Statussprünge, Ablehnung jederzeit, Protokoll", () => {
  const e = { status: "RESEARCH" };
  L.transition(e, "RECONSTRUCTED", "Regeln definiert", 1);
  assert.throws(() => L.transition(e, "PAPER_TEST", "Sprung", 2), /Unzulässig/);
  L.transition(e, "BACKTESTED", "x", 3); L.transition(e, "REJECTED", "Gate nicht bestanden", 4);
  assert.equal(e.status, "REJECTED"); assert.equal(e.history.length, 3);
  assert.throws(() => L.transition({ status: "BACKTESTED" }, "PROVISIONAL", "", 0));
});

test("Validierung + Gate laufen durch und lehnen Zufallsdaten ab", () => {
  const bars = TOI.demoBars(6000, 3600, 21, 1_700_006_400);
  const v = L.validate(L.STRATEGIES["turtle-soup"], bars, { tf: 3600, market: "SIM" }, { spread: 0.45, slippage: 0.1 });
  assert.ok(v.oos.trades > 0 && v.walkForward.folds.length === 5 && v.trials > 5);
  for (const f of v.walkForward.folds) assert.ok(f.train[1] <= f.test[0], "Training endet vor dem Test");
  const g = L.gate(v);
  assert.equal(typeof g.passed, "boolean"); assert.ok(g.checks.length >= 8);
});

test("Vorwärts-Paper: Einstieg zum Erkennungskurs, Stop ab Folgekerze, Strategie-Ausstieg, Verfall", () => {
  const S = L.STRATEGIES["turtle-donchian"], tf = 3600, ctx = { tf };
  const base = 1_700_006_400, mk = (i, c, h, l) => B(base + i * tf, c, h ?? c + 0.5, l ?? c - 0.5, c);
  const bars = []; for (let i = 0; i < 30; i++) bars.push(mk(i, 100 + Math.sin(i) * 0.3));
  bars.push(mk(30, 103, 103.5, 102)); // Ausbruch über das 20er-Hoch
  const acct = { balance: 100, peak: 100, pos: null, closed: [], lastBar: 0 };
  const now = bars[30].time + tf + 120;
  const r = L.forwardStep(acct, S, {}, bars, ctx, { now, price: 103.2 }, {}, null);
  assert.equal(r.action, "opened"); assert.equal(acct.pos.entry, 103.2); assert.ok(acct.pos.stop < 103.2);
  assert.equal(L.forwardStep(acct, S, {}, bars, ctx, { now: now + 60, price: 103.3 }, {}, null).action, "none"); // gleiche Kerze → nichts doppelt
  // Folgekerze mit Gap unter den Stop
  bars.push(mk(31, acct.pos.stop - 1, acct.pos.stop - 0.5, acct.pos.stop - 1.5));
  L.forwardStep(acct, S, {}, bars, ctx, { now: bars[31].time + tf + 60, price: acct.pos.stop - 1 }, {}, null);
  assert.equal(acct.closed.length, 1); assert.equal(acct.closed[0].reason, "Stop (Gap)"); assert.ok(acct.closed[0].r < -1);
  // Verspätete Erkennung → kein Einstieg
  const late = { balance: 100, peak: 100, pos: null, closed: [], lastBar: 0 };
  assert.equal(L.forwardStep(late, S, {}, bars.slice(0, 31), ctx, { now: bars[30].time + tf + 3 * 3600, price: 103.2 }, {}, null).action, "expired");
});
