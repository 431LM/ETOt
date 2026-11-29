// Node-Tests der Web-Engine:  node --test web/test/
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const TOI = require("../toi-engine.js");

const same = (a, b) => (Number.isNaN(a) && Number.isNaN(b)) || a === b;

test("HTF-Richtung nutzt nur abgeschlossene HTF-Kerzen", () => {
  const bars = TOI.demoBars(6000, 60, 9, 1_700_000_000 - (1_700_000_000 % 900));
  const dir = TOI.htfDirection(bars, 900, 50, 200);
  // Innerhalb einer HTF-Periode muss der Wert konstant sein (keine Änderung durch laufende HTF-Kerze)
  for (let i = 1; i < bars.length; i++) {
    if (Math.floor(bars[i].time / 900) === Math.floor(bars[i - 1].time / 900)) assert.ok(same(dir[i], dir[i - 1]), `Bar ${i}`);
  }
  // Abschneiden mitten in einer HTF-Periode ändert keine früheren Werte
  for (const cut of [1234, 3333, 5999]) {
    const d2 = TOI.htfDirection(bars.slice(0, cut), 900, 50, 200);
    for (let i = 0; i < cut; i++) assert.ok(same(d2[i], dir[i]), `cut ${cut} bar ${i}`);
  }
  assert.ok(dir.some((x) => Number.isFinite(x)), "HTF liefert nach Warm-up Werte");
  // Über mehrere lange Reihen müssen beide Richtungen vorkommen
  const seen = new Set();
  for (const seed of [1, 2, 3, 4, 5]) TOI.htfDirection(TOI.demoBars(12000, 60, seed), 900, 50, 200).forEach((x) => seen.add(x));
  assert.ok(seen.has(1) && seen.has(-1), `Richtungen: ${[...seen]}`);
});

test("Engine mit HTF ist kausal (Präfix = Gesamtlauf)", () => {
  const bars = TOI.demoBars(4000, 60, 5);
  const full = TOI.run(bars, TOI.profileFor(60)).rows;
  for (const cut of [800, 2500, 3999]) {
    const pref = TOI.run(bars.slice(0, cut), TOI.profileFor(60)).rows;
    for (let i = 0; i < cut; i++) {
      for (const k of ["scoreL", "scoreS", "buy", "sell", "structState", "resBot", "supTop", "htfDir"]) {
        assert.ok(same(pref[i][k], full[i][k]), `cut ${cut} bar ${i} ${k}: ${pref[i][k]} vs ${full[i][k]}`);
      }
    }
  }
});

test("Signale respektieren Schwelle, Vorsprung, Warm-up", () => {
  const p = TOI.profileFor(60);
  const { rows } = TOI.run(TOI.demoBars(4000, 60, 11), p);
  rows.forEach((r, i) => {
    assert.ok(r.scoreL >= 0 && r.scoreL <= 100 && r.scoreS >= 0 && r.scoreS <= 100);
    assert.ok(!(r.buy && r.sell));
    if (i < 200) assert.ok(!r.buy && !r.sell);
    if (r.buy) { assert.ok(r.scoreL >= p.threshold && r.scoreL - r.scoreS >= p.minEdge); assert.ok(r.levelsL.sl < r.levelsL.entry && r.levelsL.tp1 > r.levelsL.entry); }
    if (r.sell) { assert.ok(r.scoreS >= p.threshold && r.scoreS - r.scoreL >= p.minEdge); assert.ok(r.levelsS.sl > r.levelsS.entry && r.levelsS.tp1 < r.levelsS.entry); }
  });
});

test("Projektion: Bull ≥ Basis ≥ Bear, Kegel wächst", () => {
  const p = TOI.profileFor(60);
  const pr = TOI.project(3650, 1.5, 0.1, p, NaN, NaN);
  assert.equal(pr.base.length, p.projBars + 1);
  for (let k = 0; k < pr.base.length; k++) { assert.ok(pr.up[k] >= pr.base[k] && pr.dn[k] <= pr.base[k]); }
  for (let k = 1; k < pr.base.length; k++) assert.ok(pr.up[k] - pr.dn[k] > pr.up[k - 1] - pr.dn[k - 1]);
  const w = TOI.scenarioWeights(80, 20);
  assert.ok(Math.abs(w.bull + w.bear + w.base - 100) < 1e-9 && w.bull > w.bear);
});

for (const tf of ["1m", "5m"]) {
  test(`Echte PAXG-Kerzen (${tf}, Binance-Fixture) laufen ohne Fehler`, () => {
    const bars = JSON.parse(fs.readFileSync(path.join(__dirname, "fixtures", `paxgusdt_${tf}.json`)));
    const tfSec = tf === "1m" ? 60 : 300;
    const out = TOI.run(bars, TOI.profileFor(tfSec));
    assert.equal(out.rows.length, bars.length);
    const last = out.rows[out.rows.length - 1];
    assert.ok(Number.isFinite(last.scoreL) && Number.isFinite(last.atr) && Number.isFinite(last.emaTrend));
    console.log(`  ${tf}: ${bars.length} Bars, Signale ${out.signals.length}, Volumen gültig ${last.volValid}, Zonen R${out.zones.res.length}/S${out.zones.sup.length}, letzter Zustand: ${last.why}`);
  });
}

test("Gold-Handelszeiten: Wochenende und Tagespause geschlossen", () => {
  const T = (iso) => Date.parse(iso) / 1000;
  assert.equal(TOI.goldOpen(T("2026-11-27T20:59:00Z")), true);   // Freitag
  assert.equal(TOI.goldOpen(T("2026-11-27T21:00:00Z")), false);  // Freitag Schluss
  assert.equal(TOI.goldOpen(T("2026-11-28T12:00:00Z")), false);  // Samstag
  assert.equal(TOI.goldOpen(T("2026-11-29T22:59:00Z")), false);  // Sonntag vor Öffnung
  assert.equal(TOI.goldOpen(T("2026-11-29T23:00:00Z")), true);   // Sonntag Öffnung
  assert.equal(TOI.goldOpen(T("2026-11-24T21:30:00Z")), false);  // Dienstag Tagespause
  const bars = TOI.demoBars(6000, 60, 4, T("2026-11-20T00:00:00Z"));
  const out = TOI.run(bars, TOI.profileFor(60, { goldHours: true }));
  assert.ok(out.signals.length > 0 && out.signals.every((s) => TOI.goldOpen(s.time)));
});
