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
 * Ablauf je Markt: erste Hälfte (In-Sample) → je Strategie bestes Ziel (0,40/0,60/0,80/1,00 USD) × Stop-Modell (Struktur/1 ATR/1,5 ATR);
 * zweite Hälfte (Out-of-Sample) → Bewertung mit diesen festen Parametern: Regel allein, mit Modell (prequential gelernt), Kosten ×1,5/×2,
 * eine Kerze Verzögerung, je Regime, Bootstrap. Freigabe nur bei bestandenen Kriterien – sonst Paper-Test oder abgelehnt.
 */
"use strict";
const fs = require("fs"), path = require("path");
const MC = require(path.join(__dirname, "../web/js/micro.js"));

const PROXY = { GOLD: { paths: ["fut:XAUUSDT", "XAUTUSDT", "PAXGUSDT"], flow: ["PAXGUSDT", "XAUTUSDT"], note: "Pfad: bester Stellvertreter (XAUUSDT-Future, XAUT oder PAXG), Order Flow PAXG/XAUT-Spot" }, EURUSD: { paths: ["EURUSDT"], flow: ["EURUSDT"], note: "EUR/USDT-Pfad + Order Flow (schwacher Stellvertreter: 1m-Korrelation ≈ 0,44)" } };
const ETORO_PRIMARY_BARS = 4320; // ab 3 Tagen gesammelter eToro-1m-Kerzen zählt der Test auf echten eToro-Kursen (Stellvertreter nur noch Gegenprobe)
const TARGETS = [0.4, 0.6, 0.8, 1.0], STOPS = ["struct", "atr1", "atr15"];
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

/** Research für einen Markt. path: 1m-Kerzen auf eToro-Skala, flow: Map oder null, etoroBars: gesammelte eToro-1m (optional) */
function researchMarket(market, path_, flow, opt) {
  opt = opt || {}; const mk = Object.assign({}, MC.MARKETS[market], opt.mk || {}), cap = mk.capitalUsd;
  const P = MC.prepare(path_, flow), SIG = MC.signalsOf(P), n = P.n, tMid = P.bars[Math.floor(n / 2)].time, tEnd = P.bars[n - 1].time + 60;
  const out = { market, bars: n, from: P.bars[0].time, to: tEnd, split: tMid, flowShare: P.hasFlow.filter(Boolean).length / n, costs: MC.costOf(mk), strategies: {}, grid: {} };
  // 1) Gitter je Strategie: alle Signale unabhängig simuliert (Lernstichprobe), In-Sample-Auswahl
  const params = {};
  for (const k of Object.keys(MC.STRATS)) {
    const rows = [];
    for (const tg of TARGETS) for (const sm of STOPS) {
      const r = MC.simulate(P, { mk, capital: cap, only: [k], targetUsd: tg, stopModel: sm, risk: false, sigs: SIG });
      const is = MC.stats(inWin(r.signals, 0, tMid).map((s) => s.t), { boot: 100 }), oos = MC.stats(inWin(r.signals, tMid, Infinity).map((s) => s.t), { boot: 100 });
      rows.push({ targetUsd: tg, stopModel: sm, is: { n: is.n || 0, e: is.expectancy || 0, wr: is.winRate || 0 }, oos: { n: oos.n || 0, e: oos.expectancy || 0, wr: oos.winRate || 0 } });
    }
    out.grid[k] = rows;
    const ok = rows.filter((x) => x.is.n >= 30).sort((a, b) => b.is.e - a.is.e);
    params[k] = ok.length ? { targetUsd: ok[0].targetUsd, stopModel: ok[0].stopModel } : { targetUsd: 0.6, stopModel: "struct" };
  }
  // 2) Out-of-Sample je Strategie mit den In-Sample-Parametern (Regel allein, Signal-Ebene)
  const scen = (k, extra) => MC.simulate(P, Object.assign({ mk, capital: cap, only: [k], risk: false, sigs: SIG }, params[k], extra));
  for (const k of Object.keys(MC.STRATS)) {
    const base = scen(k, {}), oosT = inWin(base.signals, tMid, Infinity).map((s) => s.t), isT = inWin(base.signals, 0, tMid).map((s) => s.t);
    const c15 = inWin(scen(k, { costX: 1.5 }).signals, tMid, Infinity).map((s) => s.t), c2 = inWin(scen(k, { costX: 2 }).signals, tMid, Infinity).map((s) => s.t), dl = inWin(scen(k, { delayBars: 1 }).signals, tMid, Infinity).map((s) => s.t);
    out.strategies[k] = { name: MC.STRATS[k].name, params: params[k], is: pick(MC.stats(isT)), oos: pick(MC.stats(oosT)), oosCost15: pick(MC.stats(c15, { boot: 100 })), oosCost2: pick(MC.stats(c2, { boot: 100 })), oosDelay1: pick(MC.stats(dl, { boot: 100 })),
      oosRegime: Object.fromEntries(Object.entries(MC.byKey(oosT, (t) => t.regime)).map(([r, s]) => [r, { n: s.n, expectancy: s.expectancy, winRate: s.winRate }])),
      errors: Object.entries(oosT.filter((t) => t.pnl <= 0).reduce((m, t) => { const e = MC.classify(t); m[e] = (m[e] || 0) + 1; return m; }, {})).sort((a, b) => b[1] - a[1]).slice(0, 4) };
  }
  // 3) Modell: Faktoren entdoppeln (In-Sample), dann prequential über alle Daten (lernt nur aus bereits abgeschlossenen Signalen)
  const allSig = MC.simulate(P, { mk, capital: cap, params, risk: false, sigs: SIG }).signals, isSig = inWin(allSig, 0, tMid);
  const rows = isSig.map((s) => MC.vec(s.x, s.strategy)), ys = isSig.map((s) => (s.pnl > 0 ? 1 : 0)), my = ys.reduce((a, b) => a + b, 0) / Math.max(1, ys.length);
  const strength = MC.KEYS.map((_, j) => { let c = 0, vx = 0, vy = 0; const mx = rows.reduce((a, r) => a + r[j], 0) / Math.max(1, rows.length); rows.forEach((r, q) => { c += (r[j] - mx) * (ys[q] - my); vx += (r[j] - mx) ** 2; vy += (ys[q] - my) ** 2; }); return vx > 0 && vy > 0 ? Math.abs(c / Math.sqrt(vx * vy)) : 0; });
  const dd = MC.dedupe(rows, strength), model = MC.newModel(); model.mask = dd.mask;
  const NOKILL = { killDdPct: 1e9 }; // zur Messung weiterlaufen; killAt meldet, wann der Kill-Switch live gegriffen hätte
  const acc = MC.simulate(P, { mk, capital: cap, params, model, useModel: true, sigs: SIG, limits: NOKILL });
  const accOos = acc.trades.filter((t) => t.entryTime >= tMid), ruleAcc = MC.simulate(P, { mk, capital: cap, params, sigs: SIG, limits: NOKILL }).trades.filter((t) => t.entryTime >= tMid);
  const accC15 = MC.simulate(P, { mk, capital: cap, params, model: Object.assign(MC.newModel(), { mask: dd.mask }), useModel: true, costX: 1.5, sigs: SIG, limits: NOKILL }).trades.filter((t) => t.entryTime >= tMid);
  // Kalibrierung: Treffer je p-Klasse (Out-of-Sample, Konto-Trades)
  const calib = [[0, 0.5], [0.5, 0.55], [0.55, 0.6], [0.6, 0.65], [0.65, 1.01]].map(([a, b]) => { const g = accOos.filter((t) => t.p >= a && t.p < b); return { from: a, to: b, n: g.length, p: g.length ? g.reduce((x, t) => x + t.p, 0) / g.length : null, hit: g.length ? g.filter((t) => t.pnl > 0).length / g.length : null }; });
  out.account = { withModel: pick(MC.stats(accOos)), withModelCost15: pick(MC.stats(accC15, { boot: 100 })), ruleOnly: pick(MC.stats(ruleAcc)), byStrategy: Object.fromEntries(Object.entries(MC.byKey(accOos, (t) => t.strategy)).map(([k, s]) => [k, pick(s)])),
    byRegime: Object.fromEntries(Object.entries(MC.byKey(accOos, (t) => t.regime)).map(([k, s]) => [k, { n: s.n, expectancy: s.expectancy, winRate: s.winRate }])), calibration: calib, killAt: acc.killAt, maxDdPct: acc.maxDdPct,
    brier: accOos.length ? accOos.reduce((x, t) => x + (t.p - (t.pnl > 0 ? 1 : 0)) ** 2, 0) / accOos.length : null,
    errors: Object.entries(accOos.filter((t) => t.pnl <= 0).reduce((m, t) => { m[t.error] = (m[t.error] || 0) + 1; return m; }, {})).sort((a, b) => b[1] - a[1]).slice(0, 6) };
  out.model = { mask: dd.mask, dropped: dd.dropped, weights: { L: model.L.w.map((w, j) => +(w * dd.mask[j]).toFixed(4)), S: model.S.w.map((w, j) => +(w * dd.mask[j]).toFixed(4)) }, keys: MC.KEYS, strength: Object.fromEntries(MC.KEYS.map((k, j) => [k, +strength[j].toFixed(3)])), state: model };
  // 4) Freigabe je Strategie (Konto-Ebene mit Modell; Regel-Ebene als Gegenprobe)
  const am = out.account.byStrategy;
  for (const k of Object.keys(MC.STRATS)) {
    const s = out.strategies[k], a = am[k] || { n: 0 }, fails = [];
    const ref = a.n >= 20 ? a : s.oos; // Konto-Ebene, sonst Regel-Ebene
    if (!(ref.n >= GATE.minTrades)) fails.push(`Stichprobe ${ref.n || 0} < ${GATE.minTrades}`);
    if (!(ref.expectancy > 0)) fails.push(`Netto-Erwartungswert ${(ref.expectancy || 0).toFixed(3)} USD ≤ 0`);
    if (!(ref.half1 > 0 && ref.half2 > 0)) fails.push("nicht in beiden Hälften positiv");
    if (!(s.oosCost15.expectancy > 0)) fails.push("bei 1,5-fachen Kosten ≤ 0");
    if (!(ref.pLE0 <= GATE.maxPLE0)) fails.push(`Bootstrap P(E ≤ 0) ${(ref.pLE0 ?? 1).toFixed(2)} > ${GATE.maxPLE0}`);
    if (!(ref.maxDd <= GATE.maxDdShare * cap)) fails.push(`Max-Drawdown ${(ref.maxDd || 0).toFixed(2)} USD > ${GATE.maxDdShare * 100} % des Kontos`);
    const clearlyNeg = s.oos.n >= 40 && s.oos.expectancy < 0 && (s.oos.pLE0 >= 0.8) && !(a.n >= 20 && a.expectancy > 0);
    s.status = !fails.length ? "QUALIFIED" : clearlyNeg ? "REJECTED" : "PAPER-TEST"; s.failed = fails;
    // Beleg nur aus Daten, die das eToro-Instrument abbilden: nicht repräsentativer Stellvertreter → weder Freigabe noch Ablehnung (Paper-Test)
    if (opt.representative === false && s.status !== "PAPER-TEST") { s.failed = [`${s.status === "QUALIFIED" ? "Freigabe" : "Ablehnung"} ausgesetzt: ${opt.qualityWhy || "Stellvertreter nicht repräsentativ"}`].concat(fails); s.statusProxy = s.status; s.status = "PAPER-TEST"; }
  }
  // 5) Abgleich auf echten eToro-1m-Kerzen (kurz, nur Plausibilität – keine Freigabe)
  if (opt.etoroBars && opt.etoroBars.length >= 600) {
    const PE = MC.prepare(opt.etoroBars, flow), r = MC.simulate(PE, { mk, capital: cap, params, risk: false });
    out.etoroCheck = { bars: opt.etoroBars.length, from: opt.etoroBars[0].time, to: opt.etoroBars[opt.etoroBars.length - 1].time, signals: pick(MC.stats(r.signals.map((s) => s.t), { boot: 100 })), byStrategy: Object.fromEntries(Object.entries(MC.byKey(r.signals.map((s) => s.t), (t) => t.strategy)).map(([k, s]) => [k, { n: s.n, expectancy: s.expectancy, winRate: s.winRate }])) };
  }
  out.params = params;
  return out;
}

async function run(outFile, dataDir, fetchJson, days) {
  const at = new Date().toISOString(), res = { at, version: "1.1", proxy: PROXY, gate: GATE, targets: TARGETS, stops: STOPS, markets: {} };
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
module.exports = { pathQuality, ETORO_PRIMARY_BARS, PROXY, TARGETS, STOPS, GATE, researchMarket, run, flowMap, scaled, ratioTo, klineRows, fetchKlines };
