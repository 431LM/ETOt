#!/usr/bin/env node
/*
 * paper-runner.js – führt die TOI-Demo-Konten (virtuelles Geld) rund um die Uhr fort.
 *
 * Läuft per GitHub Actions alle ~15 Minuten (.github/workflows/demo-konto.yml):
 *   1. lädt die Kursdaten (PAXG/USDT, Binance-Marktdaten, ohne Schlüssel) je Timeframe,
 *   2. berechnet mit derselben Engine wie die App (web/toi-engine.js) die Signale,
 *   3. bucht neue Demo-Trades / Ausstiege nach den Konto-Regeln,
 *   4. schreibt die Konten als JSON in den Ordner <stateDir> (Branch "demo-konto-daten").
 *
 * Es werden KEINE echten Orders ausgelöst. Jedes Konto startet mit 100 € beim ersten Lauf
 * (nur vorwärts, keine Rückrechnung) und verarbeitet jede geschlossene Kerze genau einmal.
 *
 * Aufruf:  node bot/paper-runner.js <stateDir>      (Node ≥ 18, keine Pakete)
 */
"use strict";
const fs = require("fs");
const path = require("path");
const TOI = require("../web/toi-engine.js");
const Lab = require("../web/js/lab.js");
const Risk = require("../web/js/risk.js");
const DATA = require("../web/js/data.js");

const RUNNER_VERSION = "3.0.0";
const TF_LABEL = { 60: "1m", 300: "5m", 900: "15m", 1800: "30m", 3600: "1h", 14400: "4h", 86400: "1D", 604800: "1W" };
const BIN_IV = { 60: "1m", 300: "5m", 900: "15m", 1800: "30m", 3600: "1h", 14400: "4h", 86400: "1d", 604800: "1w" };
const HISTORY_BARS = { 60: 7500, 300: 3500, 900: 6000, 1800: 4000, 3600: 4000, 14400: 3000, 86400: 2500, 604800: 600 };
const API = "https://data-api.binance.vision/api/v3";

/** Parameter wie in der App mit Standard-Einstellungen (Gold-Handelszeiten an, Muster nur Anzeige). */
const paramsFor = (tf) => TOI.profileFor(tf, { goldHours: true, usePatterns: false });

async function getJSON(url, tries = 4) {
  let err;
  for (let k = 0; k < tries; k++) {
    try {
      const r = await fetch(url, { headers: { "User-Agent": "toi-demo-runner" }, signal: AbortSignal.timeout(20000) });
      if (!r.ok) throw new Error(`HTTP ${r.status} ${url}`);
      return await r.json();
    } catch (e) { err = e; await new Promise((res) => setTimeout(res, 1500 * (k + 1))); }
  }
  throw err;
}

async function history(tf) {
  const need = HISTORY_BARS[tf]; let out = []; let end = null;
  while (out.length < need) {
    const d = await getJSON(`${API}/klines?symbol=PAXGUSDT&interval=${BIN_IV[tf]}&limit=1000` + (end ? `&endTime=${end}` : ""));
    const chunk = d.map((k) => ({ time: Math.floor(k[0] / 1000), open: +k[1], high: +k[2], low: +k[3], close: +k[4], volume: +k[5] }));
    if (!chunk.length) break;
    out = chunk.concat(out.filter((b) => b.time > chunk[chunk.length - 1].time));
    end = chunk[0].time * 1000 - 1;
    if (chunk.length < 1000) break;
  }
  return out;
}

/**
 * Reine Verarbeitung eines Timeframes (testbar ohne Netzwerk).
 * @returns {Object} aktualisiertes Konto
 */
function processTf(acct, rawBars, tf, now, eurusd, gov) {
  gov = gov || { allowEntries: true };
  const p = paramsFor(tf);
  if (!acct) {
    acct = TOI.paperNew({ source: "binance", tf, createdAt: now, startTime: null, cfg: {} });
    acct.lastSignalSeen = now; // Signale vor dem Start zählen nicht
    acct.server = { v2Since: now, startedAt: now, params: { threshold: p.threshold, minEdge: p.minEdge, goldHours: true, usePatterns: false, swingL: p.swingL, swingR: p.swingR, cooldown: p.cooldown, htfSec: p.htfSec } };
  }
  const bars = rawBars.filter((b) => TOI.sessionBar(b.time, tf) && b.time + tf <= now);
  if (bars.length < 300) { acct.server.lastError = `zu wenige Kerzen (${bars.length})`; return acct; }
  const out = TOI.run(bars, p);
  // 1) Nur Positionsverwaltung über die geschlossenen Kerzen – KEINE rückwirkenden Einstiege
  TOI.paperUpdate(acct, bars, [], { tfSec: tf, evalBars: p.evalBars, eurusd });
  // 2) Einstieg nur für das neueste Signal, zum Kurs im Moment der Erkennung (Ausführungsmodell v2)
  if (acct.lastSignalSeen === undefined) acct.lastSignalSeen = acct.server.v2Since ? acct.lastSignalSeen : (acct.lastBarTime || now);
  acct.execModel = "v2: Einstieg zum Kurs bei Erkennung, Signale > max(TF, 15 min) verfallen";
  acct.execLog = acct.execLog || [];
  const fresh = out.signals.filter((x) => x.time > acct.lastSignalSeen);
  if (fresh.length && !gov.allowEntries) {
    acct.lastSignalSeen = fresh[fresh.length - 1].time;
    acct.blocked = (acct.blocked || 0) + fresh.length;
    acct.execLog.push({ t: now, signalTime: fresh[fresh.length - 1].time, dir: fresh[fresh.length - 1].dir, status: "BLOCKED", reason: gov.reason });
  } else if (fresh.length) {
    acct.lastSignalSeen = fresh[fresh.length - 1].time;
    const lastRaw = rawBars[rawBars.length - 1];
    const forming = lastRaw.time + tf > now;
    const fill = { time: now, price: lastRaw.close, evalFrom: forming ? lastRaw.time : lastRaw.time + tf };
    for (const sig of fresh.slice(0, -1)) { acct.expired = (acct.expired || 0) + 1; acct.execLog.push({ t: now, signalTime: sig.time, dir: sig.dir, status: "EXPIRED", reason: "durch neueres Signal ersetzt / verpasst" }); }
    const sig = Object.assign({}, fresh[fresh.length - 1], { closeTime: fresh[fresh.length - 1].time + tf });
    // Unabhängige Risk-Engine vor jedem Einstieg
    const rc = Risk.evaluate({ dir: sig.dir, entry: fill.price, sl: sig.sl, targets: [sig.tp1, sig.tp2], spread: acct.cfg.spread, slippage: acct.cfg.slippage || 0.1, time: now, dataStatus: "LIVE" },
      { balance: acct.balance, peak: Math.max(acct.cfg.startBalance, ...acct.closed.map((t) => t.balanceAfter)), open: acct.open, closed: acct.closed.map((t) => ({ exitTime: t.exitTime, entryTime: t.fillTime ?? t.time, pnlEur: t.pnlEur })), eurusd },
      { riskPct: acct.cfg.riskPct, maxRiskPct: acct.cfg.riskPct, maxPositions: acct.cfg.maxOpen });
    const res = rc.ok ? TOI.paperOpenSignal(acct, sig, fill, eurusd, Math.max(tf, 900)) : { status: "BLOCKED", reason: "Risk-Engine: " + rc.reasons.join("; ") };
    acct.execLog.push({ t: now, signalTime: sig.time, dir: sig.dir, status: res.status, reason: res.reason || "", signalPrice: sig.entry, fillPrice: fill.price });
    if (acct.execLog.length > 200) acct.execLog = acct.execLog.slice(-200);
  }
  const last = out.rows[out.rows.length - 1];
  acct.server.updatedAt = now;
  acct.server.lastPrice = rawBars.length ? rawBars[rawBars.length - 1].close : null;
  acct.server.lastBarTime = last.time;
  acct.server.state = last.rawBuy ? "BUY" : last.rawSell ? "SELL" : "WAIT";
  acct.server.why = last.why;
  acct.server.scoreL = Math.round(last.scoreL);
  acct.server.scoreS = Math.round(last.scoreS);
  acct.server.marketOpen = TOI.goldOpen(now);
  acct.server.eurusd = eurusd;
  delete acct.server.lastError;
  return acct;
}

function summarize(acct) {
  const s = TOI.paperSummary(acct, acct.server.lastPrice || 0, acct.server.eurusd || 1.09);
  return {
    tf: acct.tf, label: TF_LABEL[acct.tf], startedAt: acct.server.startedAt, updatedAt: acct.server.updatedAt,
    balance: s.balance, equity: s.equity, pnl: s.pnl, pnlPct: s.pnlPct, trades: s.trades, wins: s.wins, losses: s.losses, be: s.be,
    winRate: Number.isFinite(s.winRate) ? s.winRate : null, profitFactor: Number.isFinite(s.profitFactor) ? s.profitFactor : null,
    maxDrawdownPct: s.maxDrawdownPct, skipped: s.skipped, open: acct.open.length, gaps: acct.gaps.length,
    expired: acct.expired || 0, invalidated: acct.invalidated || 0, execModel: acct.execModel || "",
    state: acct.server.state, why: acct.server.why, scoreL: acct.server.scoreL, scoreS: acct.server.scoreS, lastError: acct.server.lastError || null,
  };
}

async function main() {
  const dir = path.resolve(process.argv[2] || "state");
  fs.mkdirSync(dir, { recursive: true });
  const tfs = (process.env.TOI_TFS || "60,300,900,1800,3600,14400,86400,604800").split(",").map(Number).filter((x) => TF_LABEL[x]);
  const now = Math.floor(Date.now() / 1000);
  let eurusd = 1.09;
  try { const d = await getJSON(`${API}/ticker/price?symbol=EURUSDT`); if (+d.price > 0.5 && +d.price < 2) eurusd = +d.price; } catch (e) { console.warn("EUR/USD nicht abrufbar, nutze 1,09"); }
  const overview = { version: RUNNER_VERSION, updatedAt: now, eurusd, marketOpen: TOI.goldOpen(now), accounts: [], strategyAccounts: [] };
  let registry = null;
  try { registry = JSON.parse(fs.readFileSync(path.join(__dirname, "..", "strategies", "registry.json"), "utf8")); } catch (e) { console.warn("Keine Strategy Registry – alle Einstiege blockiert"); }
  const depStatus = (id, market, tf) => { const st = registry && registry.strategies.find((x) => x.id === id); const d = st && st.deployments && st.deployments[`${market}|${tf}`]; return d ? d.status : "RESEARCH"; };
  const tradable = (status) => ["PAPER_TEST", "PROVISIONAL"].includes(status);
  for (const tf of tfs) {
    const file = path.join(dir, `konto-${TF_LABEL[tf]}.json`);
    let acct = null;
    try { acct = JSON.parse(fs.readFileSync(file, "utf8")); } catch (e) { acct = null; }
    try {
      const raw = await history(tf);
      const stTc = depStatus("toi-core", "GOLD", tf);
      acct = processTf(acct, raw, tf, now, eurusd, { allowEntries: tradable(stTc), reason: `Strategie toi-core auf Gold ${TF_LABEL[tf]}: ${stTc} – nicht validiert (Strategy Registry)` });
      acct.server.strategyStatus = stTc;
    } catch (e) {
      if (acct) acct.server.lastError = String(e.message || e);
      console.error(`${TF_LABEL[tf]}: ${e.message || e}`);
    }
    if (acct) {
      fs.writeFileSync(file, JSON.stringify(acct));
      const sm = summarize(acct);
      overview.accounts.push(sm);
      console.log(`${sm.label.padStart(3)}: ${sm.balance.toFixed(2)} € · ${sm.trades} Trades (${sm.wins}W/${sm.losses}L) · offen ${sm.open} · ${sm.state} – ${sm.why}`);
    }
  }
  // Vorwärts-Paper-Tests für Einsätze im Status PAPER_TEST/PROVISIONAL (Strategy Lab)
  const COST = { GOLD: { spread: 0.45, slippage: 0.1 }, BTC: { commissionPct: 1, slipPct: 0.02 } };
  for (const st of (registry ? registry.strategies : [])) {
    const strat = Lab.STRATEGIES[st.id]; if (!strat) continue;
    for (const [key, dep] of Object.entries(st.deployments || {})) {
      if (!tradable(dep.status)) continue;
      const [market, tfS] = key.split("|"), tf = +tfS, m = DATA.MARKETS[market];
      const file = path.join(dir, `paper-${st.id}-${market}-${TF_LABEL[tf]}.json`);
      let a = null; try { a = JSON.parse(fs.readFileSync(file, "utf8")); } catch (e) { a = { strategy: st.id, version: strat.version, market, tf, startedAt: now, balance: 100, peak: 100, pos: null, closed: [], lastBar: Math.floor(now / tf) * tf, log: [] }; }
      try {
        const raw = await DATA.binance(m).history(tf, Math.max(600, 400));
        const bars = raw.filter((b) => b.time + tf <= now && (!m.goldHours || TOI.sessionBar(b.time, tf)));
        const res = Lab.forwardStep(a, strat, {}, bars, { tf, goldHours: m.goldHours, eurusd }, { now, price: raw[raw.length - 1].close, dataStatus: "LIVE" }, COST[market],
          (prop, acc) => Risk.evaluate(prop, { balance: acc.balance, peak: acc.peak, open: acc.pos ? [{ units: acc.pos.units, entry: acc.pos.entry, riskEur: acc.pos.riskEur }] : [], closed: acc.closed.map((t) => ({ exitTime: t.exitTime, entryTime: t.entryTime, pnlEur: t.pnlEur })), eurusd }, { maxPositions: 1, minRR: 0 }));
        a.updatedAt = now; a.status = dep.status; a.lastAction = res.action; delete a.lastError;
      } catch (e) { a.lastError = String(e.message || e); }
      fs.writeFileSync(file, JSON.stringify(a));
      const rs = a.closed.map((t) => t.r);
      overview.strategyAccounts.push({ strategy: st.id, version: strat.version, market, tf, label: TF_LABEL[tf], status: dep.status, balance: a.balance, trades: a.closed.length, open: a.pos ? 1 : 0, expR: rs.length ? rs.reduce((x, y) => x + y, 0) / rs.length : null, startedAt: a.startedAt, lastError: a.lastError || null });
      console.log(`Paper ${st.id} ${market} ${TF_LABEL[tf]}: ${a.balance.toFixed(2)} € · ${a.closed.length} Trades · offen ${a.pos ? 1 : 0} · ${a.lastAction || ""}`);
    }
  }
  fs.writeFileSync(path.join(dir, "uebersicht.json"), JSON.stringify(overview, null, 1));
  fs.writeFileSync(path.join(dir, "README.md"), "# TOI Demo-Konten (virtuell)\n\nAutomatisch erzeugt von `bot/paper-runner.js` (GitHub Actions). Kein echtes Geld, keine echten Orders.\nDiese Daten werden von der TOI-App angezeigt. Bitte nicht von Hand ändern.\n");
}

if (require.main === module) main().catch((e) => { console.error(e); process.exit(1); });
module.exports = { processTf, summarize, paramsFor };
