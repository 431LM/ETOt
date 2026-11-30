// Tests: Signalstufen, TP1–TP4, Begründung, Retest/Setup-Typen, Paper-Erweiterungen, Statistik
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");

const bars5 = TOI.demoBars(5000, 300, 23, 1_700_006_400);
const P = TOI.profileFor(300);
const out = TOI.run(bars5, P);

test("TP1–TP4 liegen auf der richtigen Seite und im Abstand 1R…4R", () => {
  for (const r of out.rows) {
    for (const [d, lv] of [[1, r.levelsL], [-1, r.levelsS]]) {
      if (Number.isNaN(lv.sl)) continue;
      const R = Math.abs(lv.entry - lv.sl);
      [lv.tp1, lv.tp2, lv.tp3, lv.tp4].forEach((tp, k) => assert.ok(Math.abs(d * (tp - lv.entry) - R * (k + 1)) < 1e-6));
      assert.ok(Math.abs(R - lv.risk) < 1e-9);
    }
  }
});

test("Signalstufe: STRONG nur bei Score ≥ 80, HTF in Richtung und genug Raum; WAIT ohne Setup", () => {
  let strong = 0;
  for (const r of out.rows) {
    if (!r.rawBuy && !r.rawSell) { assert.equal(r.grade, "WAIT"); continue; }
    const d = r.rawBuy ? 1 : -1, sc = d === 1 ? r.scoreL : r.scoreS, lv = d === 1 ? r.levelsL : r.levelsS;
    const shouldStrong = sc >= P.strongScore && r.htfActive && r.htfDir === d && lv.roomR >= P.strongMinRoomR;
    assert.equal(r.grade, (shouldStrong ? "STRONG " : "") + (d === 1 ? "BUY" : "SELL"));
    if (shouldStrong) strong++;
  }
  assert.ok(strong > 0, "mindestens ein STRONG-Signal in 5000 Kerzen");
});

test("Neue Felder ändern die Signale nicht (Standard: Retest-Trigger aus)", () => {
  const base = TOI.run(bars5, Object.assign({}, P, { trigRetest: false }));
  assert.deepEqual(base.rows.map((r) => r.buy), out.rows.map((r) => r.buy));
  const withRt = TOI.run(bars5, Object.assign({}, P, { trigRetest: true }));
  assert.ok(withRt.rows.filter((r) => r.rawBuy || r.rawSell).length >= out.rows.filter((r) => r.rawBuy || r.rawSell).length);
});

test("Retest erst NACH einem Breakout, kausal", () => {
  const rows = out.rows;
  const idx = rows.map((r, i) => (r.retestUp ? i : -1)).filter((i) => i >= 0);
  assert.ok(idx.length > 0);
  for (const i of idx) {
    let bos = -1; for (let k = i - 1; k >= Math.max(0, i - P.retestBars - 1); k--) if (rows[k].bosUp) { bos = k; break; }
    assert.ok(bos >= 0, `Retest bei ${i} ohne vorherigen BOS`);
  }
  const pref = TOI.run(bars5.slice(0, 3000), P).rows;
  for (let i = 0; i < 3000; i++) assert.equal(pref[i].retestUp, rows[i].retestUp);
});

test("Begründung: Pro/Contra entsprechen exakt den Faktoren; Invalidierung nennt den Stop", () => {
  const r = out.rows.at(-1);
  for (const d of [1, -1]) {
    const ex = TOI.explain(r, d, P);
    const f = d === 1 ? r.factorsL : r.factorsS;
    assert.equal(ex.pro.length, f.filter((x) => x.state === "ok" || x.state === "half").length);
    assert.equal(ex.contra.length, f.filter((x) => x.state === "no").length);
    assert.ok(ex.invalidation.includes((d === 1 ? r.levelsL : r.levelsS).sl.toFixed(2)));
    if (!(d === 1 ? r.rawBuy : r.rawSell)) assert.equal(ex.waitReason, r.why);
  }
});

test("Setup-Typen sind gesetzt und Signale tragen Stufe + Setup", () => {
  assert.ok(out.rows.every((r) => r.setupL.length > 0 && r.setupS.length > 0));
  assert.ok(out.signals.every((s) => /BUY|SELL/.test(s.grade) && typeof s.setup === "string" && !Number.isNaN(s.tp4)));
});

const B = (t, o, h, l, c) => ({ time: t, open: o, high: h, low: l, close: c, volume: 1 });
const opts = { tfSec: 60, evalBars: 60, eurusd: 1 };

test("Staffel-Ausstieg TP1–TP4 mit nachgezogenem Stop", () => {
  const a = TOI.paperNew({ startTime: 0, cfg: { exitMode: "scale4", spread: 0, riskPct: 4, leverage: 1000 } });
  const sig = { time: 60, dir: 1, entry: 100, sl: 99, tp1: 101, tp2: 102, tp3: 103, tp4: 104, score: 70 };
  // 4 Einheiten (4 € Risiko / 1 USD) → je 1 Einheit bei TP1, TP2, dann Stop auf TP1
  TOI.paperUpdate(a, [B(60, 100, 100, 100, 100), B(120, 100, 102.2, 99.8, 102), B(180, 102, 102.1, 100.9, 101)], [sig], opts);
  const t = a.closed[0];
  assert.equal(t.reason, "TP1 + TP2 + Stop TP1");
  assert.ok(Math.abs(t.pnlEur - (1 + 2 + 2 * 1)) < 1e-9, `G/V ${t.pnlEur}`);
});

test("Slippage und Kommission werden als Kosten gebucht", () => {
  const a = TOI.paperNew({ startTime: 0, cfg: { exitMode: "tp1", spread: 0, slippage: 0.1, commissionPct: 0.01, riskPct: 2, leverage: 1000 } });
  TOI.paperUpdate(a, [B(60, 100, 100, 100, 100), B(120, 100, 100, 98.5, 99)], [{ time: 60, dir: 1, entry: 100, sl: 99, tp1: 101, tp2: 102, tp3: 103, tp4: 104, score: 70 }], opts);
  const t = a.closed[0];
  // 2 Einheiten: Verlust 2 + Slippage (0,1×2 Einstieg + 0,1×2 Stop) + Kommission 0,01 % von 200 und 198
  const exp = -2 - 0.4 - (0.02 + 0.0198);
  assert.ok(Math.abs(t.pnlEur - exp) < 1e-9, `${t.pnlEur} vs ${exp}`);
});

test("Positionsgröße: Risiko aus Stop-Abstand, Hebel begrenzt nur nach unten", () => {
  const a = TOI.paperNew({ startTime: 0, cfg: { riskPct: 2, leverage: 20 } });
  const z = TOI.paperSize(a, 3000, 2990, 1);
  assert.ok(Math.abs(z.units - 0.2) < 1e-12 && Math.abs(z.riskEur - 2) < 1e-12 && !z.capped);
  const z2 = TOI.paperSize(a, 3000, 2999.9, 1); // sehr enger Stop → Hebelgrenze greift, Risiko sinkt
  assert.ok(z2.capped && z2.riskEur < 2 && Math.abs(z2.marginEur - 100) < 1e-9);
});

test("Manueller Paper-Trade: Auswertung erst ab der nächsten Kerze; manuelles Schließen", () => {
  const a = TOI.paperNew({ startTime: 0, cfg: { spread: 0, exitMode: "tp1", leverage: 1000 } });
  const r = TOI.paperOpenManual(a, { dir: -1, entry: 100, sl: 101, tp1: 99, tp2: 98, tp3: 97, tp4: 96, score: 65 }, 60, 1);
  assert.ok(r.ok);
  TOI.paperUpdate(a, [B(60, 100, 101.5, 98, 100)], [], opts); // gleiche Kerze → nicht ausgewertet
  assert.equal(a.open.length, 1);
  assert.ok(TOI.paperCloseManual(a, a.open[0].id, 99.5, 130, 1));
  assert.equal(a.closed[0].reason, "Manuell"); assert.ok(a.closed[0].manual);
  assert.equal(TOI.paperOpenManual(a, { dir: 1, entry: 100, sl: 101 }, 200, 1).ok, false);
});

test("Statistik: Erwartungswert, Serien, Gruppen aus gespeicherten Trades", () => {
  const a = TOI.paperNew({ startTime: 0 });
  const mk = (pnl, res, setup, score, h) => ({ pnlEur: pnl, result: res, setup, score, grade: "", riskEur: 2, time: Date.UTC(2026, 0, 5, h) / 1000, dir: 1 });
  a.closed = [mk(2, "W", "Pullback", 65, 8), mk(2, "W", "Breakout", 82, 14), mk(-2, "L", "Pullback", 72, 2), mk(-2, "L", "Pullback", 72, 15), mk(-2, "L", "Breakout", 61, 9), mk(4, "W", "Pullback", 90, 10)];
  const s = TOI.paperStats(a);
  assert.equal(s.trades, 6); assert.equal(s.maxWinStreak, 2); assert.equal(s.maxLossStreak, 3);
  assert.ok(Math.abs(s.expectancyEur - 2 / 6) < 1e-12); assert.ok(Math.abs(s.profitFactor - 8 / 6) < 1e-12);
  assert.ok(Math.abs(s.avgR - (1 + 1 - 1 - 1 - 1 + 2) / 6) < 1e-12);
  const pb = s.bySetup.find((g) => g.key === "Pullback"); assert.equal(pb.trades, 4); assert.equal(pb.wins, 2);
  assert.equal(s.bySession.reduce((x, g) => x + g.trades, 0), 6);
});

test("Profile 30m und 1W: HTF größer als Chart-TF", () => {
  assert.ok(TOI.profileFor(1800).htfSec > 1800);
  assert.ok(TOI.profileFor(604800).htfSec > 604800);
});
