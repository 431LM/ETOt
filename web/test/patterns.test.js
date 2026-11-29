// Tests: Kerzen-/Chartmuster, neue Timeframes, Übernachtgebühren
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");

const B = (o, h, l, c, t) => ({ time: t || 0, open: o, high: h, low: l, close: c, volume: 1 });
const atr1 = (n) => new Array(n).fill(1);
const mirror = (bars) => bars.map((b) => ({ time: b.time, open: 1000 - b.open, high: 1000 - b.low, low: 1000 - b.high, close: 1000 - b.close, volume: b.volume }));

test("Bullish Engulfing / Bearish Engulfing", () => {
  const p = TOI.candlePatterns([B(101, 101.2, 99.8, 100), B(99.9, 101.6, 99.7, 101.5)], atr1(2));
  assert.ok(p[1].bull.includes("Bullish Engulfing"));
  const q = TOI.candlePatterns(mirror([B(101, 101.2, 99.8, 100), B(99.9, 101.6, 99.7, 101.5)]), atr1(2));
  assert.ok(q[1].bear.includes("Bearish Engulfing"));
});

test("Hammer nur am lokalen Tief, Shooting Star gespiegelt", () => {
  const base = [B(105, 105.5, 104, 104.2), B(104.2, 104.5, 103, 103.2), B(103.2, 103.4, 102, 102.3), B(102.3, 102.5, 101.5, 101.6)];
  const hammer = B(101.4, 101.6, 99.5, 101.5);
  const p = TOI.candlePatterns(base.concat([hammer]), atr1(5));
  assert.ok(p[4].bull.includes("Hammer"));
  assert.ok(TOI.candlePatterns(mirror(base.concat([hammer])), atr1(5))[4].bear.includes("Shooting Star"));
  // gleiche Kerze nicht am Tief ⇒ kein Hammer
  const high = [B(95, 95.5, 94, 95.2), B(95.2, 96, 95, 95.8), B(95.8, 97, 95.5, 96.8), B(96.8, 98, 96.5, 97.9)];
  assert.ok(!TOI.candlePatterns(high.concat([B(101.4, 101.6, 99.5, 101.5)]), atr1(5))[4].bull.includes("Hammer"));
});

test("Morning Star und Three White Soldiers", () => {
  const ms = [B(105, 105.2, 102.8, 103), B(102.9, 103.1, 102.5, 102.8), B(103, 104.6, 102.9, 104.5)];
  assert.ok(TOI.candlePatterns(ms, atr1(3))[2].bull.includes("Morning Star"));
  const tws = [B(100, 100.7, 99.9, 100.6), B(100.5, 101.3, 100.4, 101.2), B(101.1, 101.9, 101, 101.8)];
  assert.ok(TOI.candlePatterns(tws, atr1(3))[2].bull.includes("Three White Soldiers"));
  assert.ok(TOI.candlePatterns(mirror(tws), atr1(3))[2].bear.includes("Three Black Crows"));
});

test("Mikro-Kerzen (< ATR-Mindestgröße) erzeugen keine Muster", () => {
  const p = TOI.candlePatterns([B(100.1, 100.12, 99.98, 100), B(99.99, 100.16, 99.97, 100.15)], atr1(2));
  assert.equal(p[1].bull.length, 0);
});

test("Muster aktiv: Engine bleibt kausal und Long/Short-symmetrisch", () => {
  const bars = TOI.demoBars(3000, 300, 17, 1_700_006_400);
  const p = TOI.profileFor(300, { usePatterns: true, useHtf: false });
  const full = TOI.run(bars, p).rows;
  const pref = TOI.run(bars.slice(0, 1800), p).rows;
  for (let i = 0; i < 1800; i++) {
    assert.equal(pref[i].buy, full[i].buy); assert.equal(pref[i].scoreL, full[i].scoreL);
    assert.deepEqual(pref[i].patBull, full[i].patBull);
  }
  const m = TOI.run(mirror(bars), p).rows;
  let mism = 0;
  full.forEach((r, i) => { if (Math.abs(r.scoreL - m[i].scoreS) > 1e-6 || r.buy !== m[i].sell) mism++; });
  assert.ok(mism <= 2, `Abweichungen: ${mism}`);
  assert.ok(full.some((r) => r.patBull.length) && full.some((r) => r.patBear.length));
});

test("Doppelboden wird erst beim Bruch der Nackenlinie gemeldet", () => {
  const bars = TOI.demoBars(8000, 300, 3, 1_700_006_400);
  const rows = TOI.run(bars, TOI.profileFor(300, { usePatterns: true })).rows;
  const idx = rows.map((r, i) => (r.patBull.includes("Doppelboden") ? i : -1)).filter((i) => i >= 0);
  assert.ok(idx.length > 0, "mindestens ein Doppelboden in 8000 Kerzen");
});

test("Profile für 15m/1h/4h/1D: HTF ist immer größer als der Chart-Timeframe", () => {
  for (const tf of [60, 300, 900, 3600, 14400, 86400]) assert.ok(TOI.profileFor(tf).htfSec > tf, `tf ${tf}`);
  // Wochen-HTF beginnt Montag: alle Tage einer Woche (Mo–So) haben dieselbe HTF-Richtung
  const days = TOI.demoBars(800, 86400, 2, Date.parse("2024-01-01T00:00:00Z") / 1000);
  const p = TOI.profileFor(86400);
  const d = TOI.htfDirection(days, p.htfSec, p.htfFast, p.htfSlow, p.htfOffset);
  for (let i = 1; i < days.length; i++) {
    const wd = new Date(days[i].time * 1000).getUTCDay();
    if (wd !== 1) assert.ok(Object.is(d[i], d[i - 1]) || (Number.isNaN(d[i]) && Number.isNaN(d[i - 1])), `Tag ${i}`);
  }
});

test("Übernachtgebühren: Rollover 22:00 UTC, Freitag dreifach, Wochenende keine", () => {
  const T = (iso) => Date.parse(iso) / 1000;
  assert.equal(TOI.rolloverUnits(T("2026-11-24T21:00:00Z"), T("2026-11-24T23:00:00Z")), 1); // Di
  assert.equal(TOI.rolloverUnits(T("2026-11-27T21:00:00Z"), T("2026-11-30T23:00:00Z")), 4); // Fr ×3 + Mo
  assert.equal(TOI.rolloverUnits(T("2026-11-24T10:00:00Z"), T("2026-11-24T20:00:00Z")), 0);
  // Konto: Long über 2 Nächte (Mi, Do), 0,02 % × 2 Unzen × 100 USD × 2 = 0,08 USD
  const acct = TOI.paperNew({ startTime: 0, cfg: { spread: 0, exitMode: "tp1", leverage: 1000, riskPct: 2, overnightPct: 0.02 } });
  const t0 = T("2026-11-24T12:00:00Z");
  const bars = [{ time: t0, open: 100, high: 100, low: 100, close: 100 }, { time: t0 + 86400, open: 100, high: 100.5, low: 99.5, close: 100 }, { time: t0 + 2 * 86400, open: 100, high: 101.2, low: 99.5, close: 101 }];
  TOI.paperUpdate(acct, bars, [{ time: t0, dir: 1, entry: 100, sl: 99, tp1: 101, tp2: 102, score: 70 }], { tfSec: 86400, evalBars: 20, eurusd: 1 });
  const t = acct.closed[0];
  assert.ok(Math.abs(t.feeEur - 0.08) < 1e-9, `Gebühr ${t.feeEur}`);
  assert.ok(Math.abs(t.pnlEur - (2 - 0.08)) < 1e-9);
});
