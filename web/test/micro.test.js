/* MEGAMIND Micro-Profit-Capture: Kern (web/js/micro.js) und Server-Engine (server/micro-engine.js) */
"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("fs"), os = require("os"), path = require("path");
const MC = require("../js/micro.js");
const ENG = require("../../server/micro-engine.js");

// ruhiger Zickzack-Markt um 2000 (Gold-ähnlich), 1m-Kerzen
function calmBars(n, t0, base) {
  const out = []; let px = base || 2000;
  for (let i = 0; i < n; i++) {
    const d = Math.sin(i / 7) * 0.4 + ((i * 37) % 11 - 5) * 0.03, o = px, c = px + d;
    out.push({ time: t0 + i * 60, open: o, high: Math.max(o, c) + 0.3, low: Math.min(o, c) - 0.3, close: c }); px = c;
  }
  return out;
}
const T0 = 1_760_000_000 - (1_760_000_000 % 86400);
const mkG = MC.MARKETS.GOLD;

test("Plan: Verlust am Stop inkl. Kosten ≤ 1 % des Kontos, Hebel ≤ Obergrenze, Ziel = Netto-Gewinn nach Kosten", () => {
  const P = MC.prepare(calmBars(400, T0), null);
  const i = P.n - 1, px = P.bars[i].close;
  for (const dir of [1, -1]) {
    const sig = { strategy: "B", dir, stop: px - dir * 1.0, inval: null };
    const pl = MC.plan(sig, P, i, { mk: mkG, capital: 50, targetUsd: 0.6, maxTargetMove: 100 });
    assert.ok(pl.lossUsd <= 0.5 + 1e-9, "Verlust ≤ 0,50 USD");
    assert.ok(pl.lev <= mkG.lev + 1e-9, "Hebel ≤ 20×");
    assert.ok(Math.abs(pl.units * dir * (pl.target - pl.entry) - pl.costUsd - 0.6) < 1e-9, "Ziel netto 0,60 USD");
    assert.equal(Math.sign(pl.entry - pl.stop), dir);
  }
  // sehr enger Stop → Größe wird durch den Hebel begrenzt, Risiko sinkt (steigt nie)
  const tight = MC.plan({ strategy: "B", dir: 1, stop: px - 0.0001 }, P, i, { mk: mkG, capital: 50, stopModel: "atr1", maxTargetMove: 100 });
  assert.ok(tight.lev <= mkG.lev + 1e-9);
  // Korrelationsschutz halbiert das Risikobudget
  const half = MC.plan({ strategy: "B", dir: 1, stop: px - 1 }, P, i, { mk: mkG, capital: 50, riskScale: 0.5, maxTargetMove: 100 });
  assert.ok(half.lossUsd <= 0.25 + 1e-9);
  // Ziel zu weit für die Volatilität → kein gültiger Plan (NO TRADE)
  const far = MC.plan({ strategy: "B", dir: 1, stop: px - 1 }, P, i, { mk: mkG, capital: 50, targetUsd: 50 });
  assert.equal(far.ok, false);
  assert.match(far.reason, /Bewegung zu klein|Risikobudget|Mindestgröße/);
});

function pos(dir, opt) {
  return MC.openPos({ dir, entry: 100, stop: 100 - dir * 1, target: 100 + dir * 2, units: 1, costPerUnit: 0.1, lossUsd: 1.2, targetUsd: 1.9, hold: 3, margin: 5, lev: 20, notional: 100 },
    { strategy: "A", inval: (opt && opt.inval) || null, why: "t", regime: "UP" }, { entryTime: T0, stopSlipPx: 0.05 });
}

test("Exit: Stop zuerst, Ziel, Einstand/Trailing nur enger, Zeit-, Invalidierungs- und Notfall-Exit", () => {
  for (const d of [1, -1]) {
    // Stop vor Ziel, wenn eine Kerze beide berührt
    let p = pos(d); let x = MC.manage(p, { high: 103, low: 97 });
    assert.equal(x.stop, true); assert.equal(x.px, p.sl);
    // Ziel
    p = pos(d); x = MC.manage(p, { px: 100 + d * 2 });
    assert.match(x.reason, /Ziel/);
    // Gewinnschutz: ab 60 % auf Einstand + Kosten, ab 80 % Trailing; der Stop wird nie weiter
    p = pos(d); const sl0 = p.sl;
    assert.equal(MC.manage(p, { px: 100 + d * 1.3 }), null); assert.ok(p.be); assert.ok(d * (p.sl - sl0) > 0); assert.ok(Math.abs(p.sl - (100 + d * 0.1)) < 1e-9);
    const sl1 = p.sl; assert.equal(MC.manage(p, { px: 100 + d * 1.8 }), null); assert.ok(p.trail); assert.ok(d * (p.sl - sl1) > 0);
    const sl2 = p.sl; MC.manage(p, { px: 100 + d * 1.5 }); assert.equal(p.sl, sl2, "Rücksetzer weitet den Stop nicht");
    x = MC.manage(p, { px: sl2 - d * 0.01 }); assert.match(x.reason, /Gewinnschutz/);
    // Zeit-Exit nach hold Kerzen
    p = pos(d); let r = null; for (let k = 0; k < 3 && !r; k++) r = MC.manage(p, { high: 100.05, low: 99.95, close: 100, barClose: true });
    assert.match(r.reason, /Zeit-Exit/);
    // Invalidierung: Schluss jenseits des Levels
    p = pos(d, { inval: { type: "close", level: 100 - d * 0.5 } });
    r = MC.manage(p, { high: 100.2, low: 99.2, close: 100 - d * 0.6, barClose: true });
    assert.match(r.reason, /Invalidierung/);
    // Notfall
    p = pos(d); r = MC.manage(p, { px: 100, emergency: "Datenausfall" }); assert.match(r.reason, /Notfall/);
    // Lücke über den Stop → Ausführung zum Eröffnungskurs
    p = pos(d); r = MC.manage(p, { open: 100 - d * 1.5, high: 101, low: 98, close: 100 }); assert.equal(r.px, 100 - d * 1.5);
  }
});

test("Abschluss: Netto-P&L enthält Kosten und Stop-Slippage, Fehleranalyse", () => {
  const p = pos(1); const x = MC.manage(p, { high: 100.2, low: 98.9 });
  const t = MC.closePos(p, x, T0 + 120);
  assert.ok(Math.abs(t.pnl - (1 * (99 - 100) - 0.1 - 0.05)) < 1e-9);
  assert.ok(t.gross < 0 && t.cost > 0);
  assert.equal(typeof MC.classify(t), "string");
  const w = MC.closePos(pos(1), { px: 102, reason: "Ziel (Netto-Gewinn erreicht)", stop: false }, T0 + 60);
  assert.ok(w.pnl > 0); assert.match(MC.classify(w), /Ziel/);
});

test("Risk Engine: Tagesverlust, Drawdown-Kill, Verlustserie, Cooldown, eine Position, EV, Hebel, Spread, Datenqualität", () => {
  const pl = { ok: true, lossUsd: 0.4, lev: 10 }, base = { now: T0 + 3600 * 12, mk: mkG, ev: 0.1 };
  const acct = (o) => Object.assign({ balance: 50, peak: 50, closed: [], position: null, killed: false }, o);
  assert.equal(MC.riskCheck(acct(), pl, base).ok, true);
  const L = (pnl, t) => ({ pnl, entryTime: t, exitTime: t });
  assert.match(MC.riskCheck(acct({ balance: 48.4, closed: [L(-1.6, base.now - 4000)] }), pl, base).reasons.join(), /Tagesverlust/);
  assert.match(MC.riskCheck(acct({ balance: 44.9, peak: 50 }), pl, base).reasons.join(), /Kill-Switch/);
  const four = [1, 2, 3, 4].map((k) => L(-0.05, base.now - 900 + k * 60));
  assert.match(MC.riskCheck(acct({ closed: four }), pl, base).reasons.join(), /in Folge/);
  // Cooldown je Kerze: Signal-Kerze überschneidet den Verlust → gesperrt; die nächste abgeschlossene Kerze ist erlaubt (keine pauschale Wartezeit)
  const lossAt = base.now - 30, lossT = Object.assign(L(-0.1, lossAt), { dir: 1, strategy: "A" });
  assert.match(MC.riskCheck(acct({ closed: [lossT] }), pl, Object.assign({}, base, { sigTime: lossAt - 40 })).reasons.join(), /Cooldown/);
  assert.equal(MC.riskCheck(acct({ closed: [lossT] }), pl, Object.assign({}, base, { sigTime: lossAt + 30, sig: { dir: -1, strategy: "A" } })).ok, true);
  // Fortsetzung des Verlust-Trades (gleiche Richtung + gleiches Setup binnen 10 min) → gesperrt; anderes Setup erlaubt
  assert.match(MC.riskCheck(acct({ closed: [lossT] }), pl, Object.assign({}, base, { sigTime: lossAt + 30, sig: { dir: 1, strategy: "A" } })).reasons.join(), /Fortsetzung des Verlust-Trades/);
  assert.equal(MC.riskCheck(acct({ closed: [lossT] }), pl, Object.assign({}, base, { sigTime: lossAt + 30, sig: { dir: 1, strategy: "F" } })).ok, true);
  // dieselbe Kerze nie zweimal
  assert.match(MC.riskCheck(acct({ lastEntryBar: base.now - 60 }), pl, Object.assign({}, base, { sigTime: base.now - 60 })).reasons.join(), /bereits gehandelt/);
  // Stand 4.23 (Vergleich): 2-min-Cooldown
  assert.match(MC.riskCheck(acct({ closed: [lossT] }), pl, Object.assign({}, base, { limits: MC.LEGACY_LIMITS, ev: 0.1 })).reasons.join(), /Cooldown nach Verlust \(2 min\)/);
  // Kategorien für die NO-TRADE-Auswertung
  const rc = MC.riskCheck(acct({ position: {} }), pl, Object.assign({}, base, { ev: -0.1, p: 0.2, pBE: 0.45 }));
  assert.ok(rc.cats.includes("BUSY") && rc.cats.includes("PROB")); assert.equal(MC.mainCat(rc.cats), "PROB");
  assert.equal(MC.mainCat(MC.riskCheck(acct(), pl, Object.assign({}, base, { ev: 0.001, p: 0.6, pBE: 0.45 })).cats), "EV");
  assert.match(MC.riskCheck(acct({ position: {} }), pl, base).reasons.join(), /Position offen/);
  assert.match(MC.riskCheck(acct(), pl, Object.assign({}, base, { ev: 0.005 })).reasons.join(), /NO TRADE/);
  assert.match(MC.riskCheck(acct(), { ok: true, lossUsd: 0.6, lev: 10 }, base).reasons.join(), /1 % des Kontos/);
  assert.match(MC.riskCheck(acct(), { ok: true, lossUsd: 0.4, lev: 25 }, base).reasons.join(), /Hebel/);
  assert.match(MC.riskCheck(acct(), pl, Object.assign({}, base, { spreadNow: 1 })).reasons.join(), /Spread/);
  assert.match(MC.riskCheck(acct(), pl, Object.assign({}, base, { dataOk: false, dataReason: "x" })).reasons.join(), /Datenqualität/);
  assert.match(MC.riskCheck(acct(), pl, Object.assign({}, base, { strategyStatus: "REJECTED" })).reasons.join(), /abgelehnt/);
  assert.match(MC.riskCheck(acct({ killed: true }), pl, base).reasons.join(), /Kill-Switch/);
});

test("Strategie B erkennt einen Liquidity Sweep (synthetisch), A/E respektieren das Regime", () => {
  const bars = calmBars(400, T0), last = bars[bars.length - 1], ll15 = Math.min(...bars.slice(-15).map((b) => b.low));
  bars.push({ time: last.time + 60, open: last.close - 0.1, low: ll15 - 2, close: last.close + 0.2, high: last.close + 0.3 });
  const P = MC.prepare(bars, null), s = MC.detect(P, P.n - 1);
  const b = s.find((x) => x.strategy === "B");
  assert.ok(b, "Sweep erkannt"); assert.equal(b.dir, 1); assert.ok(b.stop < ll15 - 2);
  for (const x of s) assert.ok(MC.allowed(x.strategy, x.dir, MC.regime(P, P.n - 1)));
  assert.equal(MC.allowed("A", -1, { id: "UP" }), false);
  assert.equal(MC.allowed("E", 1, { id: "UP" }), false);
  assert.equal(MC.allowed("E", 1, { id: "RANGE" }), true);
  assert.deepEqual(MC.detect(P, 100), [], "zu wenig Historie → kein Signal");
});

test("Modell: LONG/SHORT getrennt, lernt Richtung, Kalibrierung nach ≥ 100 Beispielen, Dubletten werden stummgeschaltet", () => {
  const m = MC.newModel(), x1 = Object.fromEntries(MC.FEATURES.map(([k]) => [k, 0])), good = Object.assign({}, x1, { mom: 2 }), bad = Object.assign({}, x1, { mom: -2 });
  for (let k = 0; k < 300; k++) { MC.learn(m, 1, good, "A", 1, 0.6); MC.learn(m, 1, bad, "A", 0, -0.5); }
  assert.ok(MC.predict(m, 1, good, "A").p > MC.predict(m, 1, bad, "A").p);
  assert.equal(m.S.n, 0, "SHORT-Seite unberührt");
  assert.ok(m.L.platt.n >= 100);
  const ev = MC.expectancy(m, 1, "A", 0.5, { targetUsd: 0.6, lossUsd: 0.5 });
  assert.ok(Number.isFinite(ev.ev) && ev.avgWin > 0 && ev.avgLoss > 0);
  // Dedupe: zwei identische Spalten → eine wird stummgeschaltet; konstante Spalte → stumm
  const rows = []; for (let k = 0; k < 50; k++) { const v = MC.KEYS.map(() => 0); v[0] = k; v[1] = 2 * k; v[2] = (k * 7) % 5; rows.push(v); }
  const dd = MC.dedupe(rows, { 0: 2, 1: 1, 2: 0.5 });
  assert.equal(dd.mask[0], 1); assert.equal(dd.mask[1], 0); assert.equal(dd.mask[3], 0);
  assert.equal(MC.confidence(20, 0.6), "niedrig");
});

test("Backtest: sequentiell (eine Position), Kosten belasten, Kennzahlen vollständig", () => {
  const bars = calmBars(3000, T0); for (let i = 600; i < 3000; i += 97) { const b = bars[i]; b.low -= 3; } // regelmäßige Sweeps
  const P = MC.prepare(bars, null);
  const r = MC.simulate(P, { mk: mkG, capital: 50, only: ["B", "E", "D"] });
  for (let k = 1; k < r.trades.length; k++) assert.ok(r.trades[k].entryTime >= r.trades[k - 1].exitTime, "keine Überlappung");
  for (const t of r.trades) { assert.ok(t.cost > 0); assert.ok(t.pnl <= t.gross + 1e-9); assert.ok(-t.pnl <= t.lossUsd * 1.0001 || /Lücke|Notfall/.test(t.reason)); }
  let bal = 50; for (const t of r.trades) { assert.ok(t.lossUsd <= bal * 0.01 + 1e-9, "Risiko ≤ 1 % des Kontos bei Einstieg"); bal += t.pnl; }
  const c2 = MC.simulate(P, { mk: mkG, capital: 50, only: ["B", "E", "D"], costX: 2, risk: false });
  const c1 = MC.simulate(P, { mk: mkG, capital: 50, only: ["B", "E", "D"], risk: false });
  const k1 = new Map(c1.signals.map((x) => [x.i + x.strategy + x.dir, x])); let matched = 0;
  for (const x of c2.signals) { const y = k1.get(x.i + x.strategy + x.dir); if (y && y.t.reason === x.t.reason && /Zeit|Invalid/.test(x.t.reason)) { matched++; assert.ok(x.t.cost > y.t.cost); } }
  assert.ok(c2.signals.length <= c1.signals.length, "höhere Kosten → weniger gültige Pläne");
  const st = MC.stats([{ pnl: 1, exitTime: T0 }, { pnl: -0.5, exitTime: T0 + 60 }, { pnl: -0.5, exitTime: T0 + 120 }], { boot: 50 });
  for (const k of ["winRate", "avgWin", "avgLoss", "expectancy", "pf", "sharpe", "sortino", "maxDd", "maxConsecLosses", "pLE0"]) assert.ok(k in st, k);
  assert.equal(st.maxConsecLosses, 2);
});

test("Server-Engine: Entscheidung je Kerzenschluss, Notfall-Exit bei Datenausfall, Demo-Spiegel-Format, Steuerung, LIVE gesperrt", async () => {
  const DATA = fs.mkdtempSync(path.join(os.tmpdir(), "micro-"));
  let now = T0 + 401 * 60 + 5;
  const logs = [], eng = ENG.create({ DATA, log: (m) => logs.push(m), fetchJson: async () => [], now: () => now, rates: async () => ({ spread: 0.3, bid: 1, ask: 1.3 }) });
  eng.load([{ id: "megamind-gold", market: "GOLD", name: "Micro Gold", capitalUsd: 50, mk: { lev: 20 } }]);
  const bars = calmBars(402, T0);
  const ctx = { feed: () => ({ bars }), flat: () => false, killSwitch: false };
  await eng.tick(ctx);
  const s = eng.state("megamind-gold");
  assert.ok(s.decision, "Entscheidung vorhanden"); assert.ok(["NO TRADE", "LONG", "SHORT"].includes(s.decision.action));
  assert.equal(s.decision.dq.flow, false, "kein Order Flow → ehrlich als fehlend markiert");
  const sum = eng.summary("megamind-gold");
  assert.equal(sum.konto.start, 50); assert.equal(sum.ccy, "USD"); assert.match(sum.live, /gesperrt/);
  for (const k of ["konto", "markt", "signal", "performance", "learning"]) assert.ok(k in sum, k);
  // Position einsetzen → Demo-Spiegel liefert das gemeinsame Format
  const px = bars[bars.length - 1].close;
  s.acct.position = MC.openPos({ dir: 1, entry: px, stop: px - 1, target: px + 2, units: 0.2, costPerUnit: 0.35, lossUsd: 0.3, targetUsd: 0.6, hold: 15, margin: 20, lev: 8, notional: 400 },
    { strategy: "B", why: "t", regime: "RANGE" }, { id: "MICRO-megamind-gold-1", seq: 1, entryTime: now, stopSlipPx: 0.1 });
  const pp = eng.papers(1.1);
  assert.equal(pp.length, 1);
  for (const k of ["id", "market", "bot", "dir", "entry", "sl", "tp", "stakeEur", "lev", "fx"]) assert.ok(k in pp[0], k);
  assert.ok(Math.abs(pp[0].stakeEur * 1.1 - 20) < 1e-9);
  // Datenausfall: keine frischen Kurse > 150 s → Notfall-Exit
  now += 400; await eng.tick({ feed: () => ({ bars: [] }), flat: () => false });
  assert.equal(s.acct.position, null);
  assert.match(s.acct.closed[s.acct.closed.length - 1].reason, /Notfall/);
  assert.ok(eng.control("megamind-gold", "PAUSE")); assert.equal(s.mode, "PAUSED");
  assert.ok(eng.control("megamind-gold", "RESET")); assert.equal(eng.state("megamind-gold").acct.balance, 50);
  assert.throws(() => eng.liveExecute(), /gesperrt/);
  assert.throws(() => ENG.liveExecute(), /gesperrt/);
  assert.ok(fs.existsSync(path.join(DATA, "micro-megamind-gold.json")));
  fs.rmSync(DATA, { recursive: true, force: true });
});

// Hilfen für synthetische Muster: ruhiger Vorlauf (400 Kerzen), dann gezielte Kerzen
function withTail(tail) {
  const bars = calmBars(400, T0); let t = bars[bars.length - 1].time;
  for (const [o, h, l, c] of tail) { t += 60; bars.push({ time: t, open: o, high: h, low: l, close: c }); }
  return MC.prepare(bars, null);
}
const strats = (P) => MC.detect(P, P.n - 1, null, { withBlocked: true });

test("Neue Micro-Setups: Momentum-Welle, lokaler Ausbruch, Fortsetzung nach Konsolidierung, Fehlausbruch – mit Stufe und Status", () => {
  const base = calmBars(400, T0), px = base[base.length - 1].close;
  // H: 4 steigende Kerzen, zusammen ≈ 1,5–2 ATR
  const w = [[px, px + 0.05, px - 0.25, px - 0.2], [px - 0.2, px - 0.15, px - 0.45, px - 0.4]]; let z = px - 0.4;
  for (let k = 0; k < 4; k++) { w.push([z, z + 0.45, z - 0.02, z + 0.42]); z += 0.42; }
  const P1 = withTail(w), s1 = strats(P1);
  assert.ok(s1.some((x) => x.strategy === "H" && x.dir === 1), JSON.stringify(s1.map((x) => x.strategy + x.dir)));
  const flat = []; for (let k = 0; k < 5; k++) flat.push([px, px + 0.1, px - 0.1, px + (k % 2 ? 0.02 : -0.02)]);
  const PI = withTail(flat.concat([[px, px + 0.55, px - 0.02, px + 0.5]]));
  assert.ok(strats(PI).some((x) => x.strategy === "I" && x.dir === 1), "lokales Hoch überschritten: " + JSON.stringify(strats(PI).map((x) => x.strategy + x.dir)));
  for (const x of s1) { assert.ok(["SCALP", "STANDARD", "PREMIUM"].includes(x.tier)); assert.equal(x.status, "CONFIRMED"); assert.ok(x.conf); }
  // L: Impuls ≥ 2 ATR, enge Box, Ausbruch
  const up = []; let q = px; for (let k = 0; k < 7; k++) { up.push([q, q + 0.75, q - 0.05, q + 0.7]); q += 0.7; }
  const P2 = withTail(up.concat([[q, q + 0.15, q - 0.15, q + 0.05], [q + 0.05, q + 0.15, q - 0.15, q - 0.05], [q, q + 0.15, q - 0.15, q + 0.05], [q + 0.05, q + 0.75, q, q + 0.7]]));
  assert.ok(strats(P2).some((x) => x.strategy === "L" && x.dir === 1), JSON.stringify(strats(P2).map((x) => x.strategy + x.dir)));
  // M: Schluss unter dem 10-Kerzen-Tief, danach erster Schluss zurück darüber → Long
  const ll = Math.min(...base.slice(-10).map((b) => b.low));
  const P3 = withTail([[px, px + 0.1, ll - 0.8, ll - 0.6], [ll - 0.6, ll + 0.6, ll - 0.7, ll + 0.5]]);
  assert.ok(strats(P3).some((x) => x.strategy === "M" && x.dir === 1), JSON.stringify(strats(P3).map((x) => x.strategy + x.dir)));
  // FORMING wird gekennzeichnet
  assert.ok(MC.detect(P1, P1.n - 1, null, { forming: true }).every((x) => x.status === "FORMING"));
});

test("Signalstufen: eigene Ziel-, Exit- und Kostenparameter; PREMIUM nur bei Übereinstimmung", () => {
  assert.ok(MC.TIERS.SCALP.targetUsd < MC.TIERS.STANDARD.targetUsd && MC.TIERS.STANDARD.targetUsd < MC.TIERS.PREMIUM.targetUsd);
  const P = MC.prepare(calmBars(400, T0), null), i = P.n - 1, px = P.bars[i].close;
  const sc = MC.plan({ strategy: "F", tier: "SCALP", dir: 1, stop: px - 1 }, P, i, { mk: mkG, capital: 50, maxTargetMove: 100 });
  const st = MC.plan({ strategy: "A", tier: "STANDARD", dir: 1, stop: px - 1 }, P, i, { mk: mkG, capital: 50, maxTargetMove: 100 });
  assert.equal(sc.tier, "SCALP"); assert.equal(sc.targetUsd, 0.3); assert.equal(sc.beAt, 0.5); assert.equal(st.targetUsd, 0.6);
  assert.ok(sc.lossUsd <= 0.5 + 1e-9 && st.lossUsd <= 0.5 + 1e-9, "Risiko je Stufe unverändert ≤ 1 %");
  // Kostenfilter der Stufe: Kosten > maxCostAtr × ATR → Kategorie SPREAD
  const pricey = MC.plan({ strategy: "F", tier: "SCALP", dir: 1, stop: px - 1 }, P, i, { mk: mkG, capital: 50, cost: { perUnit: 0.6 * P.atr[i], stopSlip: 0 } });
  assert.equal(pricey.ok, false); assert.equal(pricey.cat, "SPREAD");
  // Position übernimmt die Exit-Parameter der Stufe
  const ps = MC.openPos(sc, { strategy: "F", why: "t" }, {}); assert.equal(ps.beAt, 0.5); assert.equal(ps.trailAt, 0.75);
  // ohne Order Flow kein PREMIUM
  const P1 = MC.prepare(calmBars(400, T0), null); const sg = { strategy: "A", dir: 1 }; MC.grade(P1, P1.n - 1, sg, MC.ctxAt(P1, P1.n - 1)); assert.notEqual(sg.tier, "PREMIUM");
});

test("Backtest: NO-TRADE-Auswertung je Kerze, Frequenz-Kennzahlen, Vergleich Stand 4.23 ↔ neu auf identischen Daten", () => {
  const bars = calmBars(3000, T0); for (let i = 600; i < 3000; i += 41) { bars[i].low -= 3; bars[i + 1].high += 2; }
  const P = MC.prepare(bars, null), SIG = MC.signalsOf(P);
  const v2 = MC.simulate(P, { mk: mkG, capital: 50, sigs: SIG, model: MC.newModel(), useModel: true, minEvUsd: -1 });
  const lg = MC.simulate(P, { mk: mkG, capital: 50, sigs: SIG, only: MC.LEGACY, tiers: MC.LEGACY_TIERS, limits: MC.LEGACY_LIMITS, model: MC.newModel(), useModel: true, minEvUsd: -1 });
  for (const r of [v2, lg]) {
    const tot = Object.values(r.funnel).reduce((a, b) => a + b, 0);
    assert.ok(Math.abs(tot - r.hours * 60) <= 2, `jede Kerze genau einmal kategorisiert (${tot} vs ${r.hours * 60})`);
    assert.equal(r.funnel.TRADE || 0, r.trades.length);
    for (const k of Object.keys(r.funnel)) assert.ok(MC.NT[k], k);
    // eine Kerze nie zweimal, Trades nacheinander
    const seen = new Set(); for (const t of r.trades) { assert.ok(!seen.has(t.entryTime)); seen.add(t.entryTime); }
    for (let k = 1; k < r.trades.length; k++) assert.ok(r.trades[k].entryTime >= r.trades[k - 1].exitTime);
  }
  assert.ok(lg.trades.every((t) => MC.LEGACY.includes(t.strategy)));
  const f = MC.freqStats(v2.trades, v2.hours);
  for (const k of ["perHour", "avgGapMin", "avgHoldMin", "pnlPerHour", "costPerHour"]) assert.ok(k in f, k);
  if (f.n) { assert.ok(f.costPerHour > 0); assert.ok(f.avgHoldMin >= 1); }
  const sh = MC.funnelShares(v2.funnel); assert.ok(Math.abs(sh.reduce((a, x) => a + x.share, 0) - 1) < 1e-9);
  // nach einem Verlust: nächster Einstieg frühestens aus der Kerze nach dem Verlust-Ausstieg
  for (let k = 1; k < v2.trades.length; k++) if (v2.trades[k - 1].pnl <= 0) assert.ok(v2.trades[k].entryTime - 60 >= v2.trades[k - 1].exitTime);
});

test("Research: Ziel-Profil 0,20–1,00 USD, Pausen-Test, Frequenz 5/10/15 je Stunde, Vergleich alt ↔ neu", () => {
  const R = require("../../server/micro-research.js");
  assert.deepEqual(R.TARGETS, [0.2, 0.3, 0.4, 0.6, 0.8, 1.0]); assert.deepEqual(R.PAUSES, [60, 30, 15, 5]); assert.deepEqual(R.FREQ_TARGETS, [5, 10, 15]);
  const bars = calmBars(2400, T0); for (let i = 500; i < 2400; i += 37) { bars[i].low -= 3; bars[i + 1].high += 2; }
  const r = R.researchMarket("GOLD", bars, null, {});
  assert.ok(r.compare && r.compare.legacy && r.compare.v2);
  for (const k of ["perHour", "expectancy", "pnlPerHour", "costPerHour", "funnel"]) assert.ok(k in r.compare.v2, k);
  assert.ok(Object.keys(r.targetProfile).every((t) => R.TARGETS.includes(+t)));
  assert.equal(r.pauseTest.length, 4); assert.ok(r.pauseRec >= 15);
  assert.equal(r.freqAt.length, 3); assert.equal(r.freqAtNoLimits.length, 3);
  assert.ok(Object.keys(r.strategies).length === Object.keys(MC.STRATS).length);
  assert.ok(MC.modelOk(r.model.state));
});
