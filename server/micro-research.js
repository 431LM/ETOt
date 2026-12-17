#!/usr/bin/env node
/*
 * MEGAMIND Micro-Profit-Capture – quantitative Validierung (Walk-Forward, Out-of-Sample, Kosten-/Verzögerungs-Szenarien, Bootstrap).
 *
 *   node server/micro-research.js <out.json> [<dataDir>]      (Server: eigener Prozess, alle 12 h)
 *
 * Daten: öffentliche Binance-1m-Kerzen mit Taker-Kaufvolumen (Stellvertreter, NICHT eToro):
 *   Gold    Pfad XAUT/USDT (1m-Korrelation zu eToro GOLD ≈ 0,88), Order Flow PAXG/USDT + XAUT/USDT
 *   EUR/USD Pfad + Order Flow EUR/USDT (1m-Korrelation zu eToro EUR/USD nur ≈ 0,44 → schwacher Beleg, deutlich gekennzeichnet)
 * Der Pfad wird mit dem Verhältnis zum eToro-Kurs auf die eToro-Skala gebracht. Zusätzlich: Abgleich auf den gesammelten eToro-1m-Kerzen.
 *
 * Ablauf je Markt: erste Hälfte (In-Sample) → je Strategie bestes Ziel (0,20/0,30/0,40/0,60/0,80/1,00 USD, robust: Mittel − 1 SE) × Stop-Modell (Struktur/1 ATR/1,5 ATR);
 * zweite Hälfte (Out-of-Sample) → Bewertung mit diesen festen Parametern: Regel allein, mit Modell (prequential gelernt), Kosten ×1,5/×2,
 * eine Kerze Verzögerung, je Regime, Bootstrap. Freigabe nur bei bestandenen Kriterien – sonst Paper-Test oder abgelehnt.
 */
"use strict";
const fs = require("fs"), path = require("path");
const MC = require(path.join(__dirname, "../web/js/micro.js"));

const PROXY = { GOLD: { paths: ["fut:XAUUSDT", "XAUTUSDT", "PAXGUSDT"], flow: ["PAXGUSDT", "XAUTUSDT"], note: "Pfad: bester Stellvertreter (XAUUSDT-Future, XAUT oder PAXG), Order Flow PAXG/XAUT-Spot" }, EURUSD: { paths: ["EURUSDT"], flow: ["EURUSDT"], note: "EUR/USDT-Pfad + Order Flow (schwacher Stellvertreter: 1m-Korrelation ≈ 0,44)" } };
const ETORO_PRIMARY_BARS = 4320; // ab 3 Tagen gesammelter eToro-1m-Kerzen zählt der Test auf echten eToro-Kursen (Stellvertreter nur noch Gegenprobe)
const TARGETS = [0.2, 0.3, 0.4, 0.6, 0.8, 1.0], LEGACY_TARGETS = [0.4, 0.6, 0.8, 1.0], STOPS = ["struct", "atr1", "atr15"];
const VERSION = "2.0";
const GATE = { minTrades: 100, maxPLE0: 0.10, maxDdShare: 0.2 };

function klineRows(rows) { return rows.map((x) => ({ time: x[0] / 1000, open: +x[1], high: +x[2], low: +x[3], close: +x[4], vol: +x[7], delta: 2 * +x[10] - +x[7], n: +x[8] })); }
async function fetchKlines(sym, days, fetchJson) {
  let end = Date.now(); const start = end - days * 864e5, m = new Map(), fut = /^fut:/.test(sym), s = sym.replace(/^fut:/, "");
  while (end > start) {
    const k = await fetchJson(fut ? `https://fapi.binance.com/fapi/v1/klines?symbol=${s}&interval=1m&limit=1500&endTime=${end}` : `https://data-api.binance.vision/api/v3/klines?symbol=${s}&interval=1m&limit=1000&endTime=${end}`);
    if (!Array.isArray(k) || !k.length) break;
    for (const b of klineRows(k)) m.set(b.time, b); end = k[0][0] - 1;
    await new Promise((r) => setTimeout(r, 150));
  }
  return [...m.values()].filter((b) => b.time * 1000 >= start).sort((a, b) => a.time - b.time);
}
/** Order-Flow-Karte: Summe aller Stellvertreter je Minute (USD-Volumen, Delta = Taker-Kauf − Taker-Verkauf) */
function flowMap(lists) { const m = new Map(); for (const l of lists) for (const b of l) { const e = m.get(b.time) || { vol: 0, delta: 0 }; e.vol += b.vol; e.delta += b.delta; m.set(b.time, e); } return m; }
function scaled(path_, ratio) { return path_.map((b) => ({ time: b.time, open: b.open * ratio, high: b.high * ratio, low: b.low * ratio, close: b.close * ratio })); }
/** Wie gut bildet ein Stellvertreter-Pfad die eToro-1m-Kerzen ab? Korrelation der 1m-Renditen, Spanne und Docht (Median, Verhältnis) */
function pathQuality(etoro, proxy) {
  const m = new Map(proxy.map((b) => [b.time, b])), a = [], c = [], rE = [], rP = [], wE = [], wP = [];
  for (let i = 1; i < etoro.length; i++) { const p = m.get(etoro[i].time), q = m.get(etoro[i - 1].time); if (!p || !q || etoro[i].time - etoro[i - 1].time !== 60) continue;
    a.push(Math.log(etoro[i].close / etoro[i - 1].close)); c.push(Math.log(p.close / q.close)); rE.push(etoro[i].high - etoro[i].low); rP.push(p.high - p.low); wE.push(etoro[i].high - etoro[i].low - Math.abs(etoro[i].close - etoro[i].open)); wP.push(p.high - p.low - Math.abs(p.close - p.open)); }
  if (a.length < 200) return { n: a.length, corr: null, rangeRatio: null, wickRatio: null, representative: false, why: "zu wenig Überlappung mit eToro-1m-Kerzen" };
  const mu = (x) => x.reduce((s, v) => s + v, 0) / x.length, med = (x) => x.slice().sort((u, v) => u - v)[x.length >> 1], ma = mu(a), mc = mu(c);
  let cv = 0, va = 0, vc = 0; for (let i = 0; i < a.length; i++) { cv += (a[i] - ma) * (c[i] - mc); va += (a[i] - ma) ** 2; vc += (c[i] - mc) ** 2; }
  const corr = cv / Math.sqrt(va * vc), rangeRatio = med(rP) / Math.max(1e-12, med(rE)), wickRatio = med(wP) / Math.max(1e-12, med(wE));
  const representative = corr >= 0.8 && rangeRatio >= 0.8 && rangeRatio <= 1.25 && wickRatio >= 0.6 && wickRatio <= 1.6;
  return { n: a.length, corr, rangeRatio, wickRatio, representative, why: representative ? "repräsentativ" : `nicht repräsentativ für 1m-Pfade (Korrelation ${corr.toFixed(2)}, Spanne ×${rangeRatio.toFixed(2)}, Docht ×${wickRatio.toFixed(2)})` };
}
function ratioTo(etoro, proxy) { const m = new Map(proxy.map((b) => [b.time, b.close])), r = []; for (const b of etoro) { const p = m.get(b.time); if (p > 0) r.push(b.close / p); } r.sort((a, b) => a - b); return r.length >= 30 ? r[r.length >> 1] : 1; }

const pick = (s) => s && s.n ? { n: s.n, winRate: s.winRate, avgWin: s.avgWin, avgLoss: s.avgLoss, expectancy: s.expectancy, sum: s.sum, pf: s.pf, sharpe: s.sharpe, sortino: s.sortino, maxDd: s.maxDd, maxConsecLosses: s.maxConsecLosses, mfe: s.mfe, mae: s.mae, costPerTrade: s.costPerTrade, half1: s.half1, half2: s.half2, pLE0: s.pLE0, perDay: s.perDay } : { n: 0 };
const inWin = (rows, a, b) => rows.filter((t) => t.time >= a && t.time < b);
const lcb = (xs) => { const n = xs.length; if (n < 2) return -Infinity; const m = xs.reduce((a, b) => a + b, 0) / n, sd = Math.sqrt(xs.reduce((a, b) => a + (b - m) ** 2, 0) / (n - 1)); return m - sd / Math.sqrt(n); }; // robuste Schätzung: Mittel − 1 Standardfehler
const mean = (xs) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : null);
const LIMITS = { killDdPct: 1e9 }; // zur Messung weiterlaufen; killAt meldet, wann der Kill-Switch live gegriffen hätte
const PAUSES = [60, 30, 15, 5], FREQ_TARGETS = [5, 10, 15], EV_GRID = [-0.4, -0.3, -0.2, -0.15, -0.1, -0.07, -0.05, -0.03, -0.02, -0.01, 0, 0.005, 0.01, 0.02, 0.05];

/**
 * Eine Konfiguration (Stand 4.23 „legacy“ oder neu „v2“) auf denselben Daten bewerten.
 * cfg: { only, tiers, limits, targets, full (Szenarien je Strategie, Ziel-Profil, Pausen-/Frequenztest) }
 */
function evaluate(P, SIG, mk, tMid, cfg) {
  const cap = mk.capitalUsd, strats = cfg.only || Object.keys(MC.STRATS), out = { strategies: {}, grid: {}, targetProfile: {} }, base = { mk, capital: cap, sigs: SIG, tiers: cfg.tiers };
  const lim = (x) => Object.assign({}, cfg.limits || {}, LIMITS, x || {});
  // 1) Gitter je Strategie: Ziel × Stop-Modell, alle Signale unabhängig (Signal-Ebene). Auswahl nur In-Sample nach robustem Netto-E (Mittel − 1 SE)
  const params = {}, prof = {};
  for (const k of strats) {
    const rows = [];
    for (const tg of cfg.targets) for (const sm of STOPS) {
      const r = MC.simulate(P, Object.assign({}, base, { only: [k], targetUsd: tg, stopModel: sm, risk: false }));
      const isP = inWin(r.signals, 0, tMid).map((s) => s.pnl), ooP = inWin(r.signals, tMid, Infinity).map((s) => s.pnl);
      rows.push({ targetUsd: tg, stopModel: sm, is: { n: isP.length, e: mean(isP), lcb: lcb(isP) }, oos: { n: ooP.length, e: mean(ooP) }, isP, ooP });
    }
    const ok = rows.filter((x) => x.is.n >= 30).sort((x, y) => y.is.lcb - x.is.lcb);
    params[k] = ok.length ? { targetUsd: ok[0].targetUsd, stopModel: ok[0].stopModel } : { targetUsd: MC.TIERS[MC.STRATS[k].tier].targetUsd, stopModel: "struct" };
    // Ziel-Profil: je Ziel das In-Sample-beste Stop-Modell dieser Strategie
    for (const tg of cfg.targets) { const rr = rows.filter((x) => x.targetUsd === tg && x.is.n >= 10).sort((x, y) => y.is.lcb - x.is.lcb)[0]; if (!rr) continue; const q = prof[tg] || (prof[tg] = { isP: [], ooP: [] }); q.isP.push(...rr.isP); q.ooP.push(...rr.ooP); }
    out.grid[k] = rows.map(({ isP, ooP, ...x }) => x);
  }
  for (const [tg, q] of Object.entries(prof)) out.targetProfile[tg] = { is: { n: q.isP.length, e: mean(q.isP), lcb: lcb(q.isP) }, oos: { n: q.ooP.length, e: mean(q.ooP), lcb: lcb(q.ooP) } };
  const tps = Object.entries(out.targetProfile).filter(([, v]) => v.is.n >= 30).sort((x, y) => y[1].is.lcb - x[1].is.lcb);
  out.bestTarget = tps.length ? { targetUsd: +tps[0][0], is: tps[0][1].is, oos: tps[0][1].oos } : null;
  // 2) Out-of-Sample je Strategie (Signal-Ebene) mit festen In-Sample-Parametern + Szenarien
  const scen = (k, extra) => MC.simulate(P, Object.assign({}, base, { only: [k], risk: false }, params[k], extra));
  for (const k of strats) {
    const r0 = scen(k, {}), oosT = inWin(r0.signals, tMid, Infinity).map((s) => s.t), isT = inWin(r0.signals, 0, tMid).map((s) => s.t);
    const st = { name: MC.STRATS[k].name, tier: MC.STRATS[k].tier, params: params[k], is: pick(MC.stats(isT)), oos: pick(MC.stats(oosT)),
      oosRegime: Object.fromEntries(Object.entries(MC.byKey(oosT, (t) => t.regime)).map(([g, x]) => [g, { n: x.n, expectancy: x.expectancy, winRate: x.winRate }])) };
    if (cfg.full) {
      st.oosCost15 = pick(MC.stats(inWin(scen(k, { costX: 1.5 }).signals, tMid, Infinity).map((s) => s.t), { boot: 100 }));
      st.oosCost2 = pick(MC.stats(inWin(scen(k, { costX: 2 }).signals, tMid, Infinity).map((s) => s.t), { boot: 100 }));
      st.oosDelay1 = pick(MC.stats(inWin(scen(k, { delayBars: 1 }).signals, tMid, Infinity).map((s) => s.t), { boot: 100 }));
      st.errors = Object.entries(oosT.filter((t) => t.pnl <= 0).reduce((m, t) => { const e = MC.classify(t); m[e] = (m[e] || 0) + 1; return m; }, {})).sort((x, y) => y[1] - x[1]).slice(0, 4);
    }
    out.strategies[k] = st;
  }
  // 3) Modell: Faktoren entdoppeln (In-Sample), dann prequential (lernt nur aus abgeschlossenen Signalen)
  const allSig = MC.simulate(P, Object.assign({}, base, { only: strats, params, risk: false })).signals, isSig = inWin(allSig, 0, tMid);
  const rows = isSig.map((s) => MC.vec(s.x, s.strategy)), ys = isSig.map((s) => (s.pnl > 0 ? 1 : 0)), my = mean(ys) || 0;
  const strength = MC.KEYS.map((_, j) => { let c = 0, vx = 0, vy = 0; const mx = rows.reduce((a, r) => a + r[j], 0) / Math.max(1, rows.length); rows.forEach((r, q) => { c += (r[j] - mx) * (ys[q] - my); vx += (r[j] - mx) ** 2; vy += (ys[q] - my) ** 2; }); return vx > 0 && vy > 0 ? Math.abs(c / Math.sqrt(vx * vy)) : 0; });
  const dd = MC.dedupe(rows, strength), fresh = () => Object.assign(MC.newModel(), { mask: dd.mask.slice() });
  const acct = (x) => MC.simulate(P, Object.assign({}, base, { only: strats, params, model: fresh(), useModel: true, limits: lim() }, x || {}));
  const oosOf = (r) => r.trades.filter((t) => t.entryTime >= tMid), hOos = (r) => r.hours * (P.bars.filter((b) => b.time >= tMid).length / P.n);
  const model = fresh(), acc = MC.simulate(P, Object.assign({}, base, { only: strats, params, model, useModel: true, limits: lim() }));
  const accOos = oosOf(acc), hours = hOos(acc);
  const ruleR = MC.simulate(P, Object.assign({}, base, { only: strats, params, limits: lim() })), ruleAcc = oosOf(ruleR);
  const c15 = oosOf(acct({ costX: 1.5 }));
  const calib = [[0, 0.4], [0.4, 0.5], [0.5, 0.55], [0.55, 0.6], [0.6, 1.01]].map(([a, b]) => { const g = accOos.filter((t) => t.p >= a && t.p < b); return { from: a, to: b, n: g.length, p: g.length ? g.reduce((x, t) => x + t.p, 0) / g.length : null, hit: g.length ? g.filter((t) => t.pnl > 0).length / g.length : null }; });
  out.account = { withModel: pick(MC.stats(accOos)), withModelCost15: pick(MC.stats(c15, { boot: 100 })), ruleOnly: pick(MC.stats(ruleAcc)),
    freq: MC.freqStats(accOos, hours), freqRule: MC.freqStats(ruleAcc, hours), funnel: MC.funnelShares(acc.funnel),
    byStrategy: Object.fromEntries(Object.entries(MC.byKey(accOos, (t) => t.strategy)).map(([k, x]) => [k, pick(x)])),
    byTier: Object.fromEntries(Object.entries(MC.byKey(accOos, (t) => t.tier || "STANDARD")).map(([k, x]) => [k, { n: x.n, expectancy: x.expectancy, winRate: x.winRate }])),
    byRegime: Object.fromEntries(Object.entries(MC.byKey(accOos, (t) => t.regime)).map(([k, x]) => [k, { n: x.n, expectancy: x.expectancy, winRate: x.winRate }])),
    calibration: calib, killAt: acc.killAt, maxDdPct: acc.maxDdPct, brier: accOos.length ? accOos.reduce((x, t) => x + (t.p - (t.pnl > 0 ? 1 : 0)) ** 2, 0) / accOos.length : null,
    errors: Object.entries(accOos.filter((t) => t.pnl <= 0).reduce((m, t) => { m[t.error] = (m[t.error] || 0) + 1; return m; }, {})).sort((x, y) => y[1] - x[1]).slice(0, 6) };
  // Signal-Ebene: was alle erkannten Setups (ohne Modellfilter) bringen – Obergrenze der Frequenz
  const sigOos = inWin(allSig, tMid, Infinity); out.signalLevel = { n: sigOos.length, perHour: sigOos.length / Math.max(1e-9, hours), expectancy: mean(sigOos.map((s) => s.pnl)) };
  out.model = { mask: dd.mask, dropped: dd.dropped, keys: MC.KEYS, strength: Object.fromEntries(MC.KEYS.map((k, j) => [k, +strength[j].toFixed(3)])), state: model };
  out.params = params;
  if (!cfg.full) return out;
  // 4) Pausen-Test nach Verlustserie (alle übrigen Grenzen unverändert und unabhängig)
  out.pauseTest = PAUSES.map((m) => { const r = acct({ limits: lim({ consecPauseMin: m }) }), t = oosOf(r), s = MC.stats(t, { boot: 100 }); return { pauseMin: m, n: s.n || 0, expectancy: s.expectancy ?? null, sum: s.sum ?? 0, maxDd: s.maxDd ?? 0, maxConsecLosses: s.maxConsecLosses ?? 0, perHour: t.length / Math.max(1e-9, hours) }; });
  const p60 = out.pauseTest[0], okP = out.pauseTest.filter((x) => x.n >= 30 && x.expectancy !== null && p60.expectancy !== null && x.expectancy >= p60.expectancy - 0.005 && x.maxDd <= p60.maxDd * 1.1 + 0.5);
  const okLive = okP.filter((x) => x.pauseMin >= 15); out.pauseRec = okLive.length ? Math.min(...okLive.map((x) => x.pauseMin)) : 60; // nur bestandene Pausen ≥ 15 min, sonst 60
  // 5) Frequenz-Kurve: Modell-Schwelle variieren → Trades je Stunde ↔ Netto-Ergebnis. Nur Analyse; live gilt die Schwelle der Stufe (> 0)
  const curve = EV_GRID.map((th) => { const t = oosOf(acct({ minEvUsd: th, fixedCapital: true })), f = MC.freqStats(t, hours); return { minEvUsd: th, perHour: f.perHour, n: f.n, expectancy: f.expectancy ?? null, pnlPerHour: f.pnlPerHour ?? 0, costPerHour: f.costPerHour ?? 0 }; });
  out.freqCurve = curve; const at = (cv) => { const maxRate = Math.max(...cv.map((c) => c.perHour)); return FREQ_TARGETS.map((f) => { const c = cv.slice().sort((x, y) => Math.abs(x.perHour - f) - Math.abs(y.perHour - f))[0]; return Object.assign({ target: f, reachable: maxRate >= 0.8 * f, maxRate }, c); }); };
  out.freqAt = at(curve);
  // dieselbe Kurve ohne Tagesverlust-/Serien-/Tageslimit (nur eine Position, sequentiell, feste Größe 1 % von 50 USD) – zeigt, was 5/10/15 Trades je Stunde netto bringen würden. NUR Analyse.
  const free = lim({ dailyLossPct: 1e9, maxConsecLosses: 1e9, maxTradesPerDay: 1e9 });
  const curveFree = EV_GRID.concat([-1, -5]).map((th) => { const t = oosOf(acct({ minEvUsd: th, limits: free, fixedCapital: true })), f = MC.freqStats(t, hours); return { minEvUsd: th, perHour: f.perHour, n: f.n, expectancy: f.expectancy ?? null, pnlPerHour: f.pnlPerHour ?? 0, costPerHour: f.costPerHour ?? 0 }; });
  out.freqCurveNoLimits = curveFree; out.freqAtNoLimits = at(curveFree);
  return out;
}

/** Research für einen Markt. path: 1m-Kerzen auf eToro-Skala, flow: Map oder null. Vergleicht Stand 4.23 (legacy) und neu (v2) auf identischen Daten. */
function researchMarket(market, path_, flow, opt) {
  opt = opt || {}; const mk = Object.assign({}, MC.MARKETS[market], opt.mk || {}), cap = mk.capitalUsd;
  const P = MC.prepare(path_, flow), SIG = MC.signalsOf(P), n = P.n, tMid = P.bars[Math.floor(n / 2)].time, tEnd = P.bars[n - 1].time + 60;
  const v2 = evaluate(P, SIG, mk, tMid, { targets: TARGETS, full: true });
  const legacy = evaluate(P, SIG, mk, tMid, { only: MC.LEGACY, tiers: MC.LEGACY_TIERS, limits: MC.LEGACY_LIMITS, targets: LEGACY_TARGETS, full: false });
  const out = Object.assign({ market, bars: n, from: P.bars[0].time, to: tEnd, split: tMid, flowShare: P.hasFlow.filter(Boolean).length / n, costs: MC.costOf(mk) }, v2);
  const sum = (e) => ({ trades: e.account.withModel.n, perHour: e.account.freq.perHour, avgGapMin: e.account.freq.avgGapMin, avgHoldMin: e.account.freq.avgHoldMin, expectancy: e.account.withModel.expectancy ?? null, sum: e.account.withModel.sum ?? 0, pnlPerHour: e.account.freq.pnlPerHour ?? 0, costPerHour: e.account.freq.costPerHour ?? 0, pf: e.account.withModel.pf ?? null, maxDd: e.account.withModel.maxDd ?? 0, winRate: e.account.withModel.winRate ?? null, ruleOnly: { n: e.account.ruleOnly.n, expectancy: e.account.ruleOnly.expectancy ?? null, perHour: e.account.freqRule.perHour }, signalLevel: e.signalLevel, funnel: e.account.funnel, bestTarget: e.bestTarget });
  out.compare = { legacy: sum(legacy), v2: sum(v2), note: "identische Kerzen, Kosten und Out-of-Sample-Hälfte; legacy = Stand 4.23 (Strategien A–E, Ziele 0,40–1,00, Cooldown 2 min, EV > 0,02)" };
  // 4) Freigabe je Strategie (Konto-Ebene mit Modell; Regel-Ebene als Gegenprobe)
  const am = out.account.byStrategy;
  for (const k of Object.keys(MC.STRATS)) {
    const s = out.strategies[k], a = am[k] || { n: 0 }, fails = [];
    const ref = a.n >= 20 ? a : s.oos;
    if (!(ref.n >= GATE.minTrades)) fails.push(`Stichprobe ${ref.n || 0} < ${GATE.minTrades}`);
    if (!(ref.expectancy > 0)) fails.push(`Netto-Erwartungswert ${(ref.expectancy || 0).toFixed(3)} USD ≤ 0`);
    if (!(ref.half1 > 0 && ref.half2 > 0)) fails.push("nicht in beiden Hälften positiv");
    if (!(s.oosCost15.expectancy > 0)) fails.push("bei 1,5-fachen Kosten ≤ 0");
    if (!(ref.pLE0 <= GATE.maxPLE0)) fails.push(`Bootstrap P(E ≤ 0) ${(ref.pLE0 ?? 1).toFixed(2)} > ${GATE.maxPLE0}`);
    if (!(ref.maxDd <= GATE.maxDdShare * cap)) fails.push(`Max-Drawdown ${(ref.maxDd || 0).toFixed(2)} USD > ${GATE.maxDdShare * 100} % des Kontos`);
    const clearlyNeg = s.oos.n >= 40 && s.oos.expectancy < 0 && (s.oos.pLE0 >= 0.8) && !(a.n >= 20 && a.expectancy > 0);
    s.status = !fails.length ? "QUALIFIED" : clearlyNeg ? "REJECTED" : "PAPER-TEST"; s.failed = fails;
    if (opt.representative === false && s.status !== "PAPER-TEST") { s.failed = [`${s.status === "QUALIFIED" ? "Freigabe" : "Ablehnung"} ausgesetzt: ${opt.qualityWhy || "Stellvertreter nicht repräsentativ"}`].concat(fails); s.statusProxy = s.status; s.status = "PAPER-TEST"; }
  }
  // 5) Abgleich auf echten eToro-1m-Kerzen (kurz, nur Plausibilität – keine Freigabe), ebenfalls alt ↔ neu
  if (opt.etoroBars && opt.etoroBars.length >= 600) {
    const PE = MC.prepare(opt.etoroBars, flow), SE = MC.signalsOf(PE), h = opt.etoroBars.length / 60;
    const one = (o) => { const r = MC.simulate(PE, Object.assign({ mk, capital: cap, risk: false, sigs: SE }, o)), t = r.signals.map((s) => s.t); return { signals: pick(MC.stats(t, { boot: 100 })), perHour: t.length / h, byStrategy: Object.fromEntries(Object.entries(MC.byKey(t, (x) => x.strategy)).map(([k, x]) => [k, { n: x.n, expectancy: x.expectancy, winRate: x.winRate }])) }; };
    const nv = one({ params: out.params }), lg = one({ only: MC.LEGACY, tiers: MC.LEGACY_TIERS, params: legacy.params });
    out.etoroCheck = Object.assign({ bars: opt.etoroBars.length, from: opt.etoroBars[0].time, to: opt.etoroBars[opt.etoroBars.length - 1].time }, nv, { legacy: lg });
  }
  return out;
}

async function run(outFile, dataDir, fetchJson, days) {
  const at = new Date().toISOString(), res = { at, version: VERSION, proxy: PROXY, gate: GATE, targets: TARGETS, stops: STOPS, markets: {} };
  for (const market of Object.keys(PROXY)) {
    const px = PROXY[market], f = dataDir && path.join(dataDir, `bars-MICRO-${market}-60.json`), et = f && fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, "utf8")) : [];
    const flowBars = {}; for (const s of px.flow) flowBars[s] = await fetchKlines(s, days || 45, fetchJson);
    // Pfad: jeden Kandidaten gegen die eToro-1m-Kerzen prüfen, den besten nehmen (nicht erreichbare Quellen werden übersprungen)
    const cands = [];
    for (const s of px.paths) { try { const b = flowBars[s] || await fetchKlines(s, days || 45, fetchJson); if (b.length > 5000) cands.push({ sym: s, bars: b, q: pathQuality(et, b) }); } catch (e) { cands.push({ sym: s, error: String(e.message || e).slice(0, 120) }); } }
    const ok = cands.filter((c) => c.bars).sort((x, y) => (y.q.corr ?? -1) - (x.q.corr ?? -1)); if (!ok.length) throw new Error(`${market}: keine Stellvertreter-Daten`);
    const best = ok[0], ratio = ratioTo(et, best.bars), flow = flowMap(Object.values(flowBars));
    const primary = et.length >= ETORO_PRIMARY_BARS ? "etoro" : "proxy";
    const r = primary === "etoro"
      ? researchMarket(market, et, flow, { representative: true })
      : researchMarket(market, scaled(best.bars, ratio), flow, { etoroBars: et, representative: best.q.representative, qualityWhy: best.q.why });
    if (primary === "etoro") r.proxyCheck = { sym: best.sym, quality: best.q }; // Stellvertreter nur noch Gegenprobe
    Object.assign(r, { ratio, primary, path: primary === "etoro" ? "eToro 1m (gesammelt)" : best.sym, pathQuality: best.q, pathCandidates: cands.map((c) => ({ sym: c.sym, error: c.error || null, quality: c.q || null })), proxyNote: px.note, etoroBars: et.length });
    res.markets[market] = r;
  }
  fs.writeFileSync(outFile + ".tmp", JSON.stringify(res)); fs.renameSync(outFile + ".tmp", outFile);
  return res;
}

if (require.main === module) {
  const [out, dataDir] = process.argv.slice(2);
  const fj = async (u) => { for (let a = 0; a < 4; a++) { try { const r = await fetch(u); if (r.ok) return r.json(); } catch (e) { /* neuer Versuch */ } await new Promise((r) => setTimeout(r, 1500 * (a + 1))); } throw new Error("Abruf fehlgeschlagen: " + u.split("?")[0]); };
  run(out || "micro-research.json", dataDir, fj).then((r) => { console.log("Micro-Research fertig", r.at); process.exit(0); }).catch((e) => { console.error(e); process.exit(1); });
}
module.exports = { VERSION, evaluate, PAUSES, FREQ_TARGETS, LEGACY_TARGETS, pathQuality, ETORO_PRIMARY_BARS, PROXY, TARGETS, STOPS, GATE, researchMarket, run, flowMap, scaled, ratioTo, klineRows, fetchKlines };
