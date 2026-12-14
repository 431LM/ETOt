"use strict";
// MEGAMIND v2 (Order Flow): Profil, Footprint, lernendes Modell und Bot-Strategie mit synthetischen Testdaten
const test = require("node:test"), assert = require("node:assert");
const Lab = require("../js/lab.js"), F = require("../js/flow.js");

test("Volume Profile: POC an der volumenstärksten Stufe, Value Area umschließt den POC", () => {
  const bars = [];
  for (let i = 0; i < 50; i++) bars.push({ time: i * 3600, open: 100, high: 101, low: 99, close: 100, volume: 10, buy: 5, sell: 5 });
  bars.push({ time: 50 * 3600, open: 100, high: 100.4, low: 100.1, close: 100.3, volume: 500, buy: 400, sell: 100 });
  const p = F.profile(bars, 0.5);
  assert.ok(Math.abs(p.poc - 100.25) < 1e-9, "POC " + p.poc);
  assert.ok(p.val <= p.poc && p.vah >= p.poc);
  assert.ok(p.buyShare > 0.5);
});

test("Footprint: Delta und gestapelte Käufer-Imbalance", () => {
  const tr = [];
  for (let k = 0; k < 5; k++) { tr.push({ t: 1000, p: 100 + k + 0.1, q: 10, m: false }); tr.push({ t: 1000, p: 100 + k + 0.1, q: 1, m: true }); }
  const fp = F.footprint(tr, 3600, 1);
  assert.strictEqual(fp.length, 1);
  assert.ok(fp[0].delta > 0);
  assert.strictEqual(fp[0].stacked, 1);
});

test("Modell lernt ein Signal und wird besser als Zufall", () => {
  const m = F.newModel(); let hit = 0, n = 0;
  for (let i = 0; i < 2000; i++) {
    const s = (i * 7919 % 13) / 6 - 1, f = Object.fromEntries(F.FEATURES.map(([k]) => [k, 0])); f.deltaZ = s; const y = s > 0 ? 1 : 0;
    if (i >= 1000) { n++; if ((F.predict(m, f).p >= 0.5 ? 1 : 0) === y) hit++; }
    F.learn(m, f, y);
  }
  assert.ok(hit / n > 0.9, "Treffer " + hit / n);
  assert.ok(F.stats(m).n === 2000);
});

test("Label nur bei Bewegung über den Kosten", () => {
  assert.strictEqual(F.label([1, 1.001, 1.002], 0, 2, 0.01), null);
  assert.strictEqual(F.label([1, 1.1, 1.2], 0, 2, 0.01), 1);
  assert.strictEqual(F.label([1, 0.9, 0.8], 0, 2, 0.01), 0);
});

test("Strategie gen2-flow-3r: Short bei p ≤ 0,42, kein Trade ohne Vorhersage, 3R-Ziel", () => {
  const S = Lab.STRATEGIES["gen2-flow-3r"]; assert.ok(S && S.base === "gen2-flow" && Lab.STRATEGIES["gen2-flow"].exemptShortRule);
  const bars = [];
  for (let i = 0; i < 60; i++) { const c = 2000 + Math.sin(i / 3) * 5; bars.push({ time: i * 3600, open: c, high: c + 3, low: c - 3, close: c, volume: 0 }); }
  const st = S.prepare(bars, Object.assign({}, S.defaults));
  assert.strictEqual(S.decide(st, 59, null), null);
  bars[59].g2 = { p: 0.3, why: "Test" };
  const d = S.decide(st, 59, null);
  assert.ok(d && d.side === "entry" && d.dir === -1 && d.stop > bars[59].close);
  assert.ok(d.targets[0].r >= 3);
  bars[59].g2 = { p: 0.5 }; assert.strictEqual(S.decide(st, 59, null), null);
});
