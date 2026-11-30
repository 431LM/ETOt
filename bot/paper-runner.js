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

const RUNNER_VERSION = "2.0.0";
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
function processTf(acct, rawBars, tf, now, eurusd) {
  const p = paramsFor(tf);
  if (!acct) {
    acct = TOI.paperNew({ source: "binance", tf, createdAt: now, startTime: null, cfg: {} });
    acct.server = { startedAt: now, params: { threshold: p.threshold, minEdge: p.minEdge, goldHours: true, usePatterns: false, swingL: p.swingL, swingR: p.swingR, cooldown: p.cooldown, htfSec: p.htfSec } };
  }
  const bars = rawBars.filter((b) => TOI.sessionBar(b.time, tf) && b.time + tf <= now);
  if (bars.length < 300) { acct.server.lastError = `zu wenige Kerzen (${bars.length})`; return acct; }
  const out = TOI.run(bars, p);
  TOI.paperUpdate(acct, bars, out.signals, { tfSec: tf, evalBars: p.evalBars, eurusd });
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
  const overview = { version: RUNNER_VERSION, updatedAt: now, eurusd, marketOpen: TOI.goldOpen(now), accounts: [] };
  for (const tf of tfs) {
    const file = path.join(dir, `konto-${TF_LABEL[tf]}.json`);
    let acct = null;
    try { acct = JSON.parse(fs.readFileSync(file, "utf8")); } catch (e) { acct = null; }
    try {
      const raw = await history(tf);
      acct = processTf(acct, raw, tf, now, eurusd);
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
  fs.writeFileSync(path.join(dir, "uebersicht.json"), JSON.stringify(overview, null, 1));
  fs.writeFileSync(path.join(dir, "README.md"), "# TOI Demo-Konten (virtuell)\n\nAutomatisch erzeugt von `bot/paper-runner.js` (GitHub Actions). Kein echtes Geld, keine echten Orders.\nDiese Daten werden von der TOI-App angezeigt. Bitte nicht von Hand ändern.\n");
}

if (require.main === module) main().catch((e) => { console.error(e); process.exit(1); });
module.exports = { processTf, summarize, paramsFor };
