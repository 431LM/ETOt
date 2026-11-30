/* Pattern-Erkennung: Geometrie, Lebenszyklus, Negativbeispiele, kein Lookahead/Repaint (node --test) */
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const P = require("../js/patterns.js");
const TOI = require("../toi-engine.js");
const { path, FIX } = require("./pattern-fixtures.js");

test("Alle 18 Formationen werden in ihrem Lehrbeispiel erkannt, bestätigt und erreichen das Ziel", () => {
  assert.equal(P.TYPES.length, 18);
  for (const type of P.TYPES) {
    const r = P.scan(path(FIX[type]), { k: 3 });
    const hit = r.patterns.filter((p) => p.type === type);
    assert.ok(hit.length >= 1, `${type} nicht erkannt`);
    const ok = hit.find((p) => p.status === "TARGET_HIT");
    assert.ok(ok, `${type}: kein Verlauf bis zum Ziel (${hit.map((p) => p.status)})`);
    assert.ok(ok.events.map((e) => e.status).includes("CONFIRMED"));
    assert.ok(ok.rules.filter((x) => x.required).every((x) => x.ok), `${type}: Pflichtregel verletzt`);
    assert.ok(ok.bIdx > ok.detIdx, `${type}: Ausbruch muss nach der Erkennung liegen`);
  }
});

test("Geometrie Double Top: Ziel = Nackenlinie − Höhe, Stop über dem höheren Hoch, Erkennung erst nach Bestätigung", () => {
  const bars = path(FIX["double-top"]), r = P.scan(bars, { k: 3 }), p = r.patterns.find((x) => x.type === "double-top");
  const [, t1, neck, t2] = p.points, top = Math.max(t1.p, t2.p), h = top - neck.p;
  assert.ok(Math.abs(p.target - (neck.p - h)) < 1e-9);
  assert.ok(p.stop > top && p.invalid === top);
  assert.ok(Math.abs(t1.p - t2.p) <= 0.5 * r.atr[p.detIdx] + 1e-9);
  assert.equal(p.detIdx, t2.i + 3, "erst k Kerzen nach dem zweiten Hoch bekannt");
  assert.equal(p.dir, -1);
});

test("Geometrie Kopf-Schulter: Kopf über beiden Schultern, Nackenlinie durch beide Täler", () => {
  const p = P.scan(path(FIX["head-shoulders"]), { k: 3 }).patterns.find((x) => x.type === "head-shoulders");
  const [ls, n1, head, n2, rs] = p.points;
  assert.ok(head.p > ls.p && head.p > rs.p);
  assert.deepEqual([p.lines[0].p1, p.lines[0].p2], [n1.p, n2.p]);
  assert.ok(p.target < P.lineAt(p.lines[0], p.bIdx));
});

test("Negativbeispiele werden NICHT als Formation erkannt", () => {
  // zweites Hoch 4 Einheiten (≈ 4 ATR) höher → kein Double Top
  const dt = FIX["double-top"].map(([i, v]) => [i, i === 74 ? 119 : v]);
  assert.ok(!P.scan(path(dt), { k: 3 }).patterns.some((p) => p.type === "double-top"));
  // Flagge mit 80 % Rücksetzer → keine Bull Flag
  const bf = FIX["bull-flag"].map(([i, v]) => [i, i === 58 ? 102 : v]);
  assert.ok(!P.scan(path(bf), { k: 3 }).patterns.some((p) => p.type === "bull-flag"));
  // Tasse nur 1,5 Einheiten tief → keine Cup-and-Handle
  const cup = FIX["cup-handle"].map(([i, v]) => [i, i > 40 && i < 80 ? 112 - (112 - v) * 0.2 : v]);
  assert.ok(!P.scan(path(cup), { k: 3 }).patterns.some((p) => p.type === "cup-handle"));
  // gerader Anstieg → gar keine Formation
  assert.equal(P.scan(path([[0, 100], [200, 160]]), { k: 3 }).patterns.length, 0);
});

test("Invalidierung: Double Top wird ungültig, wenn der Kurs vor dem Ausbruch über die Hochs schließt", () => {
  const w = FIX["double-top"].slice(0, 5).concat([[86, 108], [100, 119], [110, 121]]);
  const p = P.scan(path(w), { k: 3 }).patterns.find((x) => x.type === "double-top");
  assert.ok(p, "erkannt");
  assert.equal(p.status, "INVALIDATED");
  assert.ok(!p.events.some((e) => e.status === "CONFIRMED"));
});

test("Verfall: Rechteck ohne Ausbruch verfällt (EXPIRED)", () => {
  const w = FIX["rectangle"].slice(0, 7); for (let k = 1; k <= 12; k++) w.push([88 + k * 6, k % 2 ? 105 : 109]);
  const p = P.scan(path(w), { k: 3 }).patterns.find((x) => x.type === "rectangle");
  assert.ok(p && p.status === "EXPIRED", p && p.status);
});

test("Kein Lookahead / kein Repaint: Erkennung auf gekürzten Daten = Erkennung auf allen Daten bis zum Schnitt", () => {
  const bars = TOI.demoBars(3000, 900, 21, 1_700_006_400);
  const full = P.scan(bars, { k: 4 }).patterns;
  assert.ok(full.length > 10, "genug Formationen für die Prüfung");
  for (const cut of [800, 1500, 2200, 2990]) {
    const part = P.scan(bars.slice(0, cut + 1), { k: 4 }).patterns, ref = full.filter((p) => p.detIdx <= cut);
    assert.equal(part.length, ref.length, `Anzahl bei ${cut}`);
    for (let q = 0; q < ref.length; q++) {
      const a = ref[q], b = part[q];
      assert.equal(a.id, b.id);
      assert.deepEqual([a.points, a.lines, a.rules, a.height, a.width], [b.points, b.lines, b.rules, b.height, b.width], a.id);
      assert.deepEqual(a.events.filter((e) => e.i <= cut), b.events, "Statusverlauf bis zum Schnitt identisch: " + a.id);
      if (a.bIdx !== undefined && a.bIdx <= cut) assert.deepEqual([a.target, a.stop], [b.target, b.stop]);
    }
  }
});

test("Swingpunkte werden genau k Kerzen nach dem Extrem bestätigt; Formationen nutzen nur bestätigte Punkte", () => {
  const bars = TOI.demoBars(1500, 900, 5, 1_700_006_400), k = 4, r = P.scan(bars, { k });
  for (const q of r.pivots) assert.equal(q.conf - q.i, k);
  for (const p of r.patterns) for (const q of p.points) if (q.conf !== undefined) assert.ok(q.conf <= p.detIdx, `${p.id}: Punkt nach Erkennung`);
});

test("Erkennungsstatistik zählt jeden Ausgang genau einmal", () => {
  const r = P.scan(TOI.demoBars(3000, 900, 8, 1_700_006_400), { k: 4 }), st = P.detectionStats(r.patterns);
  for (const x of Object.values(st)) assert.equal(x.detected, x.invalidated + x.expired + x.targetHit + x.failed + x.timeout + x.open);
});
