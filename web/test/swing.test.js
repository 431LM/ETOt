/* MEGAMIND Multi-Markt: Kern (web/js/swing.js), Prüfung (server/swing-research.js) und Server-Engine (server/swing-engine.js) */
"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("fs"), os = require("os"), path = require("path");
const SW = require("../js/swing.js");
const SR = require("../../server/swing-research.js");
const SE = require("../../server/swing-engine.js");

const T0 = 1_760_000_000 - (1_760_000_000 % 86400); // Mitternacht UTC
/** Kerzen aus einer Schlusskurs-Folge (deterministisch, keine Zufallsdaten). */
function barsFrom(closes, tf, t0, wick) {
  return closes.map((c, i) => { const o = i ? closes[i - 1] : c, w = wick == null ? Math.abs(c) * 0.0008 : wick; return { time: (t0 || T0) + i * tf, open: o, high: Math.max(o, c) + w, low: Math.min(o, c) - w, close: c }; });
}
const wave = (n, base, amp, per, drift) => Array.from({ length: n }, (_, i) => base + amp * Math.sin(i / per) + (drift || 0) * i + ((i * 37) % 11 - 5) * amp * 0.02);

test("Indikatoren: EMA/SMA/RSI/ATR plausibel", () => {
  const c = Array.from({ length: 50 }, (_, i) => 100 + i);
  assert.equal(SW.sma(c, 5)[4], 102); assert.ok(Number.isNaN(SW.sma(c, 5)[3]));
  assert.ok(Math.abs(SW.ema(c, 10)[49] - 144.5) < 0.6);
  assert.equal(SW.rsi(c, 14)[30], 100); // nur Anstiege
  const a = SW.atr(barsFrom(c, 3600, T0, 0.5), 14); assert.ok(a[30] > 1.9 && a[30] < 2.1);
});

test("Übernachtungen: Rollover 21 UTC, freitags ×3, Wochenende 0", () => {
  const mon = T0 + ((8 - new Date(T0 * 1000).getUTCDay()) % 7) * 86400; // nächster Montag 00:00
  assert.equal(SW.nights(mon + 10 * 3600, mon + 20 * 3600), 0);
  assert.equal(SW.nights(mon + 10 * 3600, mon + 22 * 3600), 1);
  assert.equal(SW.nights(mon + 4 * 86400 + 10 * 3600, mon + 7 * 86400 + 10 * 3600), 3); // Fr → Mo
  assert.equal(SW.nights(mon, mon + 7 * 86400 + 10 * 3600), 7);
});

test("Backtest: Stop zuerst, Kurslücke über den Stop, Kosten in R, kein Blick in die Zukunft", () => {
  // klarer Aufwärtstrend → Donchian-Long; danach Absturz mit Lücke unter den Stop
  const up = wave(260, 100, 0.3, 5, 0.05), down = [up[259] - 8, up[259] - 9, up[259] - 9.5];
  const bars = barsFrom(up.concat(down).concat(wave(20, up[259] - 9.5, 0.2, 4, 0)), 14400, T0);
  bars[260] = Object.assign({}, bars[260], { open: bars[260].close + 0.5, high: bars[260].close + 0.6 }); // Kurslücke nach unten
  const I = SW.prepare(bars, 14400), tr = SW.simulate(I, "TREND", { n: 20, k: 4.5 }, { horizon: "SWING", spread: 0.02 });
  assert.ok(tr.length >= 1);
  for (const t of tr) { assert.ok(t.costR > 0); assert.ok(bars.findIndex((b) => b.time === t.t) === t.sig + 1, "Einstieg = Eröffnung der Folgekerze"); }
  const gap = tr.find((t) => t.reason === "Stop (Kurslücke)"); assert.ok(gap, "Kurslücke erkannt"); assert.ok(gap.r < -1, "Lücke kostet mehr als 1 R");
  // Signal an Kerze i hängt nur von Kerzen ≤ i ab: zukünftige Kerzen ändern frühere Signale nicht
  const I2 = SW.prepare(bars.slice(0, 200), 14400), a = SW.simulate(I2, "TREND", { n: 20, k: 4.5 }, { horizon: "SWING", spread: 0.02 }).filter((t) => t.sig < 190).map((t) => t.sig);
  const b = tr.filter((t) => t.sig < 190).map((t) => t.sig); assert.deepEqual(a, b);
});

test("Daytrading: keine Einstiege nach 18 UTC, Position spätestens um 20 UTC geschlossen", () => {
  const bars = barsFrom(wave(1200, 1.1, 0.002, 3, 0), 3600, T0, 0.0004);
  const I = SW.prepare(bars, 3600);
  for (const k of SW.stratsFor("DAY", 3600)) for (const t of SW.simulate(I, k, SW.STRATS[k].grid[0], { horizon: "DAY", spread: 0.0001 })) {
    const h0 = new Date(t.t * 1000).getUTCHours(), d0 = Math.floor(t.t / 86400), d1 = Math.floor((t.t1 - 1) / 86400);
    assert.ok(h0 <= 18, `${k}: Einstieg ${h0} UTC`); assert.equal(d0, d1, `${k}: über Nacht gehalten`); assert.equal(t.nights, 0);
    assert.ok(new Date(t.t1 * 1000).getUTCHours() <= 20 || t.t1 % 86400 === 0);
  }
  assert.ok(SW.stratsFor("DAY", 3600).includes("LONDON") && !SW.stratsFor("SWING", 14400).includes("LONDON") && SW.stratsFor("SWING", 86400).includes("MOMO"));
});

test("Walk-Forward: Parameterwahl je Abschnitt nur aus früheren Daten; Kosten ×2 schlechter; Status-Grenzen", () => {
  const bars = barsFrom(wave(900, 50, 2, 9, 0.01), 14400, T0, 0.05);
  const I = SW.prepare(bars, 14400), wf = SW.walkForward(I, "REVERT", { horizon: "SWING", spread: 0.03 });
  assert.equal(wf.folds.length, 4);
  // Zukunft verändern → erster Abschnitt wählt dieselben Parameter
  const b2 = bars.map((b, i) => (i > 700 ? Object.assign({}, b, { close: b.close * 1.3, open: b.open * 1.3, high: b.high * 1.3, low: b.low * 1.3 }) : b));
  const wf2 = SW.walkForward(SW.prepare(b2, 14400), "REVERT", { horizon: "SWING", spread: 0.03 });
  assert.deepEqual(wf2.folds[0].p, wf.folds[0].p);
  if (wf.oos.n) assert.ok(wf.oos2.E < wf.oos.E);
  // Gates
  const good = { oos: { n: 40, E: 0.3, pBoot: 0.02 }, oos2: { E: 0.1 }, posFolds: 4, foldsWith: 4 };
  assert.equal(SW.status(good, 14400, { E: 0.1 }).status, "APPROVED");
  assert.equal(SW.status(good, 14400, { E: -0.1 }).status, "REJECTED", "Klassen-Gegenprobe negativ → nie freigegeben");
  assert.equal(SW.status(Object.assign({}, good, { oos: { n: 12, E: 0.3, pBoot: 0.2 } }), 14400, { E: 0.1 }).status, "PAPER-TEST");
  assert.equal(SW.status(Object.assign({}, good, { oos2: { E: -0.2 } }), 14400, { E: 0.1 }).status, "REJECTED");
  assert.equal(SW.status(Object.assign({}, good, { oos: { n: 40, E: -0.01, pBoot: 0.6 } }), 14400, { E: 0.1 }).status, "REJECTED");
});

test("Größe und Risiko: 1 % inkl. Kosten, Margen-Deckel, Mindestbetrag, Umrechnung JPY", () => {
  const z = SW.size({ balance: 1000, riskPct: 1, stopDist: 0.005, spread: 0.0001, price: 1.1, lev: 30, q2u: 1 });
  assert.ok(z.ok && Math.abs(z.riskUsd - 10) < 1e-9 && z.margin <= 300);
  const big = SW.size({ balance: 1000, riskPct: 1, stopDist: 0.0002, spread: 0.0001, price: 1.1, lev: 30, q2u: 1 });
  assert.ok(big.ok && Math.abs(big.margin - 300) < 1e-6 && big.riskUsd < 10, "Marge auf 30 % gedeckelt, Risiko sinkt");
  assert.equal(SW.size({ balance: 50, riskPct: 1, stopDist: 0.05, spread: 0.0001, price: 1.1, lev: 30, q2u: 1 }).ok, false);
  assert.ok(Math.abs(SW.quoteToUsd("USDJPY", { USDJPY: 150 }) - 1 / 150) < 1e-12);
  assert.equal(SW.quoteToUsd("EURGBP", { GBPUSD: 1.25 }), 1.25);
  assert.equal(SW.quoteToUsd("EURJPY", {}), null);
  assert.equal(SW.usdSide("EURUSD", 1), -1); assert.equal(SW.usdSide("USDJPY", 1), 1); assert.equal(SW.usdSide("EURGBP", 1), 0); assert.equal(SW.usdSide("GOLD", 1), -1);
});

test("Risikoprüfung: Korrelationsgruppen, USD-Richtung, offenes Risiko, Tagesverlust, Notbremse, Spread", () => {
  const acct = { balance: 1000, peak: 1000, dayStart: 1000, positions: [], pauseUntil: 0 };
  const P = (market, dir, riskUsd) => ({ market, dir, riskUsd: riskUsd || 10 });
  assert.equal(SW.riskCheck(acct, P("EURUSD", 1), { now: 1 }).ok, true);
  const cats = (a, c) => SW.riskCheck(a, c, { now: 1 }).why.map((w) => w[0]);
  assert.ok(cats(Object.assign({}, acct, { positions: [P("GOLD", 1), P("SILVER", 1)] }), P("PLATINUM", 1)).includes("CORR"));
  assert.ok(cats(Object.assign({}, acct, { positions: [P("EURUSD", 1), P("GBPUSD", 1), P("AUDUSD", 1)] }), P("NZDUSD", 1)).includes("CORR"));
  assert.ok(!cats(Object.assign({}, acct, { positions: [P("EURUSD", 1), P("GBPUSD", 1), P("AUDUSD", 1)] }), P("USDJPY", 1)).includes("CORR"), "Long USD/JPY ist die Gegenrichtung");
  assert.ok(cats(Object.assign({}, acct, { positions: [P("EURUSD", 1, 35)] }), P("GOLD", 1, 10)).includes("RISK"), "offenes Risiko > 4 %");
  assert.ok(cats(Object.assign({}, acct, { positions: [P("EURUSD", 1)] }), P("EURUSD", -1)).includes("BUSY"));
  assert.ok(cats(Object.assign({}, acct, { balance: 965 }), P("EURUSD", 1)).includes("RISK"), "Tagesverlust 3,5 %");
  assert.ok(cats(Object.assign({}, acct, { killed: true }), P("EURUSD", 1)).includes("RISK"));
  assert.ok(cats(acct, Object.assign(P("EURUSD", 1), { spreadNow: 0.0005, spreadMed: 0.0001 })).includes("SPREAD"));
});

test("Prüfung über mehrere Märkte: Struktur, Klassen-Gegenprobe, nur abgeschlossene Kerzen", () => {
  const mk = (base, amp, drift) => ({ 3600: barsFrom(wave(700, base, amp, 6, drift), 3600, T0), 14400: barsFrom(wave(700, base, amp * 2, 8, drift), 14400, T0), 86400: barsFrom(wave(500, base, amp * 4, 10, drift), 86400, T0) });
  const e = SR.evaluateAll({ EURUSD: mk(1.1, 0.002, 0), GOLD: mk(2000, 4, 0.05) }, { EURUSD: 0.0001, GOLD: 0.45 });
  assert.deepEqual(Object.keys(e.results).sort(), ["DAY|3600", "SWING|14400", "SWING|86400"]);
  assert.ok(e.results["DAY|3600"].EURUSD.LONDON && !e.results["SWING|14400"].EURUSD.LONDON);
  for (const k of Object.keys(e.results)) for (const m of Object.keys(e.results[k])) for (const s of Object.keys(e.results[k][m])) {
    const x = e.results[k][m][s]; assert.ok(["APPROVED", "PAPER-TEST", "REJECTED"].includes(x.status));
    const pool = e.pooled[k][SW.classOf(m)][s]; if (x.status !== "REJECTED") assert.ok(pool.E > 0);
  }
  assert.equal(e.count.APPROVED + e.count["PAPER-TEST"] + e.count.REJECTED, e.nTests);
  const now = T0 + 10 * 3600 + 5, merged = SR.mergeBars([{ time: T0 }], barsFrom([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11], 3600, T0), 3600, now);
  assert.equal(merged[merged.length - 1].time, T0 + 9 * 3600, "laufende Kerze wird nicht verwendet");
});

test("Engine: handelt nur freigegebene Strategien, Risikoprüfung, Stop zwischen Kerzen, NO-TRADE-Gründe", async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "swing-"));
  // Daten: EUR/USD 4h mit langem Aufwärtstrend (Donchian-Signale), Kurse aus den Kerzen
  const closes = wave(400, 1.0, 0.004, 5, 0.0006), B = { 14400: barsFrom(closes, 14400, T0, 0.0004), 86400: barsFrom(wave(300, 1.0, 0.01, 6, 0.001), 86400, T0 - 300 * 86400, 0.002) };
  let T = B[14400][300].time + 14400 + 30, live = null;
  const et = { enabled: () => true, instrumentId: async (s) => { if (s !== "EURUSD") throw new Error("nf"); return 1; },
    candles: async (tf, n) => (B[tf] || []).filter((b) => b.time <= T).slice(-n),
    rates: async () => { const h = B[14400].filter((b) => b.time <= T), c = live != null ? live : h[h.length - 1].close; return { 1: { bid: c - 0.00005, ask: c + 0.00005 } }; } };
  const resOf = (status) => ({ at: "t", version: SR.VERSION, count: { APPROVED: 1, "PAPER-TEST": 0, REJECTED: 0 }, nTests: 1, results: { "SWING|14400": { EURUSD: Object.fromEntries(SW.stratsFor("SWING", 14400).map((k) => [k, { status, live: SW.STRATS[k].grid[0], oos: { n: 30, E: 0.2 }, why: [] }])) }, "SWING|86400": { EURUSD: {} } }, pooled: {} });
  fs.writeFileSync(path.join(dir, "swing-research.json"), JSON.stringify(resOf("REJECTED")));
  const e = SE.create({ DATA: dir, log: () => {}, et, now: () => T, closed: () => false });
  e.load([{ id: "sw", engine: "swing", horizon: "SWING", markets: ["EURUSD"], capitalUsd: 1000 }]);
  const step = async (n) => { for (let i = 0; i < n; i++) { T += 14400; await e.tick(); T += 40; await e.tick(); } };
  await step(40);
  let s = e.summary("sw");
  assert.equal(s.positions.length, 0, "abgelehnte Strategien handeln nicht");
  assert.ok(s.noTrade.all.some((x) => x.cat === "NOT_APPROVED"), "Grund: nicht freigegeben");
  e.setResearch(resOf("APPROVED"));
  for (let i = 0; i < 60 && !e.summary("sw").positions.length; i++) await step(1);
  s = e.summary("sw"); assert.equal(s.positions.length, 1, "freigegebene Strategie handelt");
  const p = s.positions[0]; assert.ok(p.riskUsd <= 10 + 1e-6, "Risiko ≤ 1 % des Kontos");
  // Kurs fällt zwischen zwei Kerzen unter den Stop → Schließung zum Geld/Brief-Kurs
  live = p.dir === 1 ? p.stop - 0.001 : p.stop + 0.001; T += 60; await e.tick();
  s = e.summary("sw"); assert.equal(s.positions.length, 0); const t = e.state("sw").acct.closed.slice(-1)[0];
  assert.match(t.reason, /Stop/); assert.ok(t.pnl < 0 && t.r < -1 && t.r > -2, "Verlust etwas größer als 1 R (Spread, Lücke)");
  assert.ok(fs.existsSync(path.join(dir, "bars-SW-EURUSD-14400.json")), "Kurshistorie wird gesammelt");
  assert.ok(e.papers(1).length === 0);
  assert.equal(e.control("sw", "PAUSE"), true); assert.equal(e.state("sw").mode, "PAUSED");
});
