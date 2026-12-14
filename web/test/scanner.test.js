"use strict";
const test = require("node:test"), assert = require("node:assert");
const SC = require("../../server/scanner.js");

// 1h-Kerzen, letzte Kerze startet Mo 15.12.2025 13:00 NY (18:00 UTC) → nächste Eröffnung 14:00 NY = im Einstiegsfenster
function series(lastClose) {
  const end = Date.UTC(2025, 11, 15, 18) / 1000, out = [];
  for (let i = 199; i >= 0; i--) { const t = end - i * 3600, c = 100 + Math.sin(i / 3) * 0.5; out.push({ time: t, open: c, high: c + 0.3, low: c - 0.3, close: c }); }
  const l = out[out.length - 1]; Object.assign(l, { high: lastClose + 0.1, close: lastClose }); return out;
}

test("Scanner: Ausbruch über das 20-Kerzen-Hoch im Fenster 10–15 Uhr NY ist ein Treffer mit Stop/Ziel", () => {
  const bars = series(103), now = bars[bars.length - 1].time + 3600 + 5;
  const r = SC.scan({ TEST: bars }, now, { x2: false });
  assert.deepStrictEqual(r.hits, ["TEST"]);
  const row = r.rows[0];
  assert.ok(row.abovePct > 0 && row.stop < row.close && row.target > row.close);
  assert.ok(row.eurAtStop < 0 && row.eurAtTarget > 0);
  assert.ok(Math.abs(row.stakeAtStopPct - row.stopPct * -5) < 1e-9, "Einsatz-% = Kurs-% × 5");
});

test("Scanner: laufende Kerze zählt nicht, ohne Ausbruch kein Treffer", () => {
  const bars = series(103), now = bars[bars.length - 1].time + 1800; // letzte Kerze noch offen → fällt weg
  assert.deepStrictEqual(SC.scan({ TEST: bars }, now, { x2: false }).hits, []);
  const flat = series(100.1), now2 = flat[flat.length - 1].time + 3700;
  assert.deepStrictEqual(SC.scan({ TEST: flat }, now2, { x2: false }).hits, []);
});

test("Scanner: gepoolter Beleg rechnet ehrlich und qualifiziert nur mit allen Prüfungen", () => {
  const mk = (rs) => [{ trades: rs.map((r, i) => ({ t: i, r })) }];
  const bad = SC.pooled(mk(Array.from({ length: 100 }, (_, i) => (i % 2 ? 0.5 : -0.9))), 0.1);
  assert.strictEqual(bad.qualified, false); assert.ok(bad.meanR < 0);
  const few = SC.pooled(mk([1, 2, 3]), 1); assert.strictEqual(few.qualified, false);
  const good = SC.pooled(mk(Array.from({ length: 120 }, (_, i) => (i % 3 ? 1.2 : -1))), 0.2);
  assert.strictEqual(good.qualified, true); assert.ok(good.t >= 2);
  assert.strictEqual(SC.pooled(mk(Array.from({ length: 120 }, (_, i) => (i % 3 ? 1.2 : -1))), -0.1).qualified, false, "doppelte Kosten müssen > 0 sein");
});

test("Scanner: Universum nur Aktien, Hebel 5×", () => {
  assert.ok(SC.UNIVERSE.length >= 30 && new Set(SC.UNIVERSE).size === SC.UNIVERSE.length);
  assert.strictEqual(SC.LEV, 5);
});
