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
 * Aufruf: node server/research.js <bots.json> <ausgabe.json> [<TOI_DATA>]
 * Weitere Märkte (Forex/Rohstoffe/Indizes/Aktien, D.MARKETS[m].etoro): Kurse von eToro – gespeicherte Historie des Workers
 * (TOI_DATA/bars-<Markt>-<tf>.json) plus die jüngsten 1000 Kerzen. Mit longOnly im Bot werden nur Long-Einstiege getestet.
 */
"use strict";
const fs = require("fs"), path = require("path");
const ROOT = path.resolve(__dirname, "..");
const TOI = require(path.join(ROOT, "web/toi-engine.js"));
const D = require(path.join(ROOT, "web/js/data.js"));
const Lab = require(path.join(ROOT, "web/js/lab.js"));
require(path.join(__dirname, "../web/js/flow.js")); // Gen-2-Strategie registrieren (Bots mit fester Strategie)
const ET = require(path.join(ROOT, "server/etoro.js"));
/** Nur Long (Vorgabe 13.12. für die Multi-Markt-Bots): Short-Einstiege werden verworfen – wie live (ctx.blockDir). */
function longOnly(S) { return Object.assign({}, S, { decide(w, i, pos) { const o = S.decide(w, i, pos); return o && o.side === "entry" && o.dir === -1 ? null : o; } }); }
async function etoroBars(m, tf, dataDir) {
  let old = []; try { old = JSON.parse(fs.readFileSync(path.join(dataDir, `bars-${m.id}-${tf}.json`), "utf8")); } catch (e) { /* noch keine */ }
  let fresh = []; try { fresh = await ET.candles(tf, 1000, undefined, m.etoro); } catch (e) { if (!old.length) throw e; }
  const t0 = fresh.length ? fresh[0].time : Infinity; return old.filter((b) => b.time < t0).concat(fresh);
}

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
  const dataDir = process.argv[4] || process.env.TOI_DATA || path.join(ROOT, "server-data");
  const cfg = JSON.parse(fs.readFileSync(process.argv[2], "utf8")), out = { at: new Date().toISOString(), bots: {}, datasets: {} };
  const cache = new Map(), allDayOf = {}, now = Math.floor(Date.now() / 1000);
  const jobs = [];
  for (const b of cfg.bots.filter((x) => x.role !== "research" && !x.engine)) { // Micro-/Swing-Bots: eigenes Research (server/micro-research.js, server/swing-research.js)
    const m = D.MARKETS[b.market];
    const tfs = m && m.etoro && !b.lockStrategy ? [...new Set([b.tf].concat(cfg.researchTfs || []))] : [b.tf];
    for (const tf of tfs) jobs.push({ b, tf, multi: tfs.length > 1 });
  }
  for (const { b, tf, multi } of jobs) {
    const m = D.MARKETS[b.market], key = `${b.market}|${tf}`, allDay = b.market === "GOLD" && !!cfg.goldSource;
    if (!cache.has(key)) try {
      const raw = m.etoro ? await etoroBars(m, tf, dataDir) : await D.binance(m).history(tf, tf <= 300 ? 12000 : 9000);
      // Gold mit goldSource (eToro bzw. PAXG-Übergang) handelt live rund um die Uhr → auch hier ohne Sitzungsfilter testen
      const bars = raw.filter((x) => x.time + tf <= now && (allDay || !m.goldHours || TOI.sessionBar(x.time, tf)));
      cache.set(key, bars); out.datasets[key] = { bars: bars.length, from: bars[0].time, to: bars[bars.length - 1].time, source: m.etoro ? `eToro ${m.name}` : `Binance ${m.symbol}` };
    } catch (e) { cache.set(key, null); out.datasets[key] = { error: String(e.message || e) }; }
    if (!cache.get(key)) { if (!out.bots[b.id]) out.bots[b.id] = { market: b.market, tf, best: null, ranking: [], error: "keine Kursdaten" }; continue; }
    const bars = cache.get(key), cost = (cfg.markets[b.market] || {}).cost;
    const ids = [...new Set([b.strategy].concat(b.candidates || []))].filter((id) => Lab.STRATEGIES[id]);
    const rows = [];
    for (const id of ids) {
      try {
        const S0 = live(Lab.STRATEGIES[id], cfg.stepR && b.stepR !== false), S = b.longOnly ? longOnly(S0) : S0;
        const v = Lab.validate(S, bars, { tf, market: b.market, goldHours: !!m.goldHours && !allDay, dayFlat: cfg.dayTrade === true ? Lab.dayFlatFor(m) : undefined }, cost);
        const q = qualified(v), folds = v.walkForward.folds, last = folds[folds.length - 1];
        rows.push({ strategy: id, tf: multi ? tf : undefined, version: v.version, score: score(v), qualified: q.ok, failed: q.failed, params: last && last.params ? last.params : {},
          wfTrades: v.walkForward.metrics.trades, wfExpR: v.walkForward.metrics.expR, wfFolds: v.walkForward.positiveFolds, oosTrades: v.oos.trades, oosExpR: v.oos.expR,
          x2: v.costSensitivity[2].expR, pMeanLE0: v.monteCarlo ? v.monteCarlo.pMeanLE0 : null, pbo: v.pbo, dsr: v.dsr, winRate: v.walkForward.metrics.winRate, pf: v.walkForward.metrics.profitFactor, trials: v.trials });
      } catch (e) { rows.push({ strategy: id, tf: multi ? tf : undefined, error: String(e.message || e), score: -Infinity, qualified: false }); }
    }
    const prev = out.bots[b.id] && multi ? out.bots[b.id].ranking : [], all = prev.concat(rows);
    all.sort((x, y) => (y.qualified - x.qualified) || y.score - x.score);
    out.bots[b.id] = { market: b.market, tf: b.tf, tfs: multi ? [...new Set(all.map((r) => r.tf))] : undefined, best: all.find((r) => r.qualified) || null, ranking: all };
  }
  fs.writeFileSync(process.argv[3] + ".tmp", JSON.stringify(out)); fs.renameSync(process.argv[3] + ".tmp", process.argv[3]);
}
main().catch((e) => { console.error(e); process.exit(1); });
