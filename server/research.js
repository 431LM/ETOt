#!/usr/bin/env node
/*
 * research.js – Strategie-Suche je Bot (läuft als eigener Prozess, damit die Bots währenddessen weiterhandeln).
 *
 * Für jeden Bot (Markt × Timeframe) werden ALLE Kandidaten-Strategien mit ihrem Parameterraster auf frischen Daten
 * validiert (web/js/lab.js: IS/OOS, Walk-Forward mit Parameterwahl nur auf früheren Daten, Kosten ×1/×2, Bootstrap, PBO, DSR).
 *
 * „Qualifiziert“ (vorab festgelegt, docs/BOTS.md):
 *   · Walk-Forward: ≥ 30 Trades, Erwartungswert > 0 R nach Kosten, ≥ 3 von 5 Folds positiv
 *   · OOS bei doppelten Kosten > 0 R
 *   · Bootstrap P(E ≤ 0) < 0,5
 * Rangfolge: untere Schranke des Walk-Forward-Erwartungswerts (E − Streuung/√n) – so gewinnt nicht die glücklichste kleine Stichprobe.
 * Feineinstellung: Parameter, die im jüngsten Walk-Forward-Fenster gewählt wurden (ohne Blick auf die Daten danach).
 *
 * Aufruf: node server/research.js <bots.json> <ausgabe.json>
 */
"use strict";
const fs = require("fs"), path = require("path");
const ROOT = path.resolve(__dirname, "..");
const TOI = require(path.join(ROOT, "web/toi-engine.js"));
const D = require(path.join(ROOT, "web/js/data.js"));
const Lab = require(path.join(ROOT, "web/js/lab.js"));

/** Wie live: Daytrading-Tagesende (cfg.dayTrade → Lab.dayFlat) und R-Stufen-Regel (bots.json stepR), sonst misst das Research eine andere Strategie als die, die handelt. */
function live(S, stepR) {
  if (!stepR) return S;
  return Object.assign({}, S, { decide(w, i, pos) { const o = S.decide(w, i, pos); return o && o.side === "entry" ? Object.assign({}, o, { stepR: true }) : o; } });
}
function score(v) {
  const wf = v.walkForward.metrics, n = wf.trades, sd = Number.isFinite(wf.sdR) && n > 1 ? wf.sdR : 1.2;
  return n ? wf.expR - sd / Math.sqrt(n) : -Infinity;
}
function qualified(v) {
  const wf = v.walkForward.metrics;
  const checks = [
    ["WF-Trades ≥ 30", wf.trades >= 30], ["WF-Erwartungswert > 0 R", wf.expR > 0], ["≥ 3/5 WF-Folds positiv", v.walkForward.positiveFolds >= 3],
    ["OOS bei doppelten Kosten > 0 R", v.costSensitivity[2].expR > 0], ["Bootstrap P(E ≤ 0) < 0,5", v.monteCarlo ? v.monteCarlo.pMeanLE0 < 0.5 : false],
  ];
  return { ok: checks.every((c) => c[1]), failed: checks.filter((c) => !c[1]).map((c) => c[0]) };
}

async function main() {
  const cfg = JSON.parse(fs.readFileSync(process.argv[2], "utf8")), out = { at: new Date().toISOString(), bots: {}, datasets: {} };
  const cache = new Map(), allDayOf = {}, now = Math.floor(Date.now() / 1000);
  for (const b of cfg.bots.filter((x) => x.role !== "research")) {
    const m = D.MARKETS[b.market], tf = b.tf, key = `${b.market}|${tf}`, allDay = b.market === "GOLD" && !!cfg.goldSource;
    if (!cache.has(key)) {
      const raw = await D.binance(m).history(tf, tf <= 300 ? 12000 : 9000);
      // Gold mit goldSource (eToro bzw. PAXG-Übergang) handelt live rund um die Uhr → auch hier ohne Sitzungsfilter testen
      const bars = raw.filter((x) => x.time + tf <= now && (allDay || !m.goldHours || TOI.sessionBar(x.time, tf)));
      cache.set(key, bars); out.datasets[key] = { bars: bars.length, from: bars[0].time, to: bars[bars.length - 1].time, source: `Binance ${m.symbol}` };
    }
    const bars = cache.get(key), cost = (cfg.markets[b.market] || {}).cost;
    const ids = [...new Set([b.strategy].concat(b.candidates || []))].filter((id) => Lab.STRATEGIES[id]);
    const rows = [];
    for (const id of ids) {
      try {
        const v = Lab.validate(live(Lab.STRATEGIES[id], cfg.stepR && b.stepR !== false), bars, { tf, market: b.market, goldHours: !!m.goldHours && !allDay, dayFlat: cfg.dayTrade === true ? Lab.dayFlat : undefined }, cost);
        const q = qualified(v), folds = v.walkForward.folds, last = folds[folds.length - 1];
        rows.push({ strategy: id, version: v.version, score: score(v), qualified: q.ok, failed: q.failed, params: last && last.params ? last.params : {},
          wfTrades: v.walkForward.metrics.trades, wfExpR: v.walkForward.metrics.expR, wfFolds: v.walkForward.positiveFolds, oosTrades: v.oos.trades, oosExpR: v.oos.expR,
          x2: v.costSensitivity[2].expR, pMeanLE0: v.monteCarlo ? v.monteCarlo.pMeanLE0 : null, pbo: v.pbo, dsr: v.dsr, winRate: v.walkForward.metrics.winRate, pf: v.walkForward.metrics.profitFactor, trials: v.trials });
      } catch (e) { rows.push({ strategy: id, error: String(e.message || e), score: -Infinity, qualified: false }); }
    }
    rows.sort((x, y) => (y.qualified - x.qualified) || y.score - x.score);
    out.bots[b.id] = { market: b.market, tf, best: rows.find((r) => r.qualified) || null, ranking: rows };
  }
  fs.writeFileSync(process.argv[3] + ".tmp", JSON.stringify(out)); fs.renameSync(process.argv[3] + ".tmp", process.argv[3]);
}
main().catch((e) => { console.error(e); process.exit(1); });
