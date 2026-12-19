#!/usr/bin/env node
/*
 * MEGAMIND Multi-Markt – Strategie-Prüfung für Daytrading (1h) und Swingtrading (4h, 1D) auf Forex- und Rohstoffmärkten.
 *
 *   node server/swing-research.js <out.json> [<dataDir>]      (Server: eigener Prozess, alle 12 h)
 *
 * Daten: echte eToro-Kerzen des jeweiligen Instruments (je Abruf höchstens 1000) plus die vom Server gesammelte Historie
 * (TOI_DATA/bars-SW-<Markt>-<tf>.json, wächst mit jeder Stunde). Keine Stellvertreter, keine erfundenen Kurse.
 * Kosten: gemessener eToro-Spread (Median, TOI_DATA/swing-spreads.json) oder – bis genug Messungen vorliegen – die Annahme aus swing.js;
 * dazu Slippage und beim Swing die Übernachtfinanzierung (Annahme 6 % p. a., Long und Short belastet).
 *
 * Je Horizont × Zeiteinheit × Markt × Strategie: verankerter Walk-Forward (Parameter nur aus früheren Daten), OOS bei Kosten ×1 und ×2,
 * Bootstrap, Anteil positiver OOS-Abschnitte und Gegenprobe über alle Märkte derselben Klasse (Forex bzw. Rohstoffe).
 * Ergebnis: APPROVED (handelt mit 1 % Risiko), PAPER-TEST (handelt mit 0,5 % Risiko), REJECTED (handelt nicht, wird nur beobachtet).
 */
"use strict";
const fs = require("fs"), path = require("path");
const SW = require(path.join(__dirname, "../web/js/swing.js"));
const VERSION = "1.0";
const JOBS = [["DAY", 3600], ["SWING", 14400], ["SWING", 86400]];
const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, "utf8")); } catch (e) { return d; } };

/** Gespeicherte Historie + frische eToro-Kerzen zusammenführen (frische gewinnen), nur abgeschlossene Kerzen. */
function mergeBars(old, fresh, tf, now) {
  const t0 = fresh.length ? fresh[0].time : Infinity, all = (old || []).filter((b) => b.time < t0).concat(fresh || []);
  return all.filter((b) => b.time + tf <= now);
}
/** Gemessener Spread (Median ≥ 30 Messungen) oder Annahme. */
function spreadFor(m, dataDir) {
  const sp = dataDir ? readJson(path.join(dataDir, "swing-spreads.json"), {}) : {}, x = sp[m];
  return x && x.n >= 30 && x.median > 0 ? { used: x.median, source: "gemessen (eToro, Median)", n: x.n, assumed: SW.SPREAD[m] } : { used: SW.SPREAD[m], source: "Annahme (noch zu wenige Messungen)", n: x ? x.n : 0, assumed: SW.SPREAD[m] };
}

/** Prüfung auf fertigen Kerzen: bars[m][tf] = [...]. Reine Funktion (testbar). */
function evaluateAll(bars, spreads) {
  const results = {}, pooled = {};
  for (const [hz, tf] of JOBS) {
    const key = hz + "|" + tf, R = (results[key] = {});
    for (const m of Object.keys(bars)) {
      const b = (bars[m] || {})[tf]; if (!b || b.length < SW.HORIZONS[hz].warm + 150) continue;
      const I = SW.prepare(b, tf); R[m] = {};
      for (const k of SW.stratsFor(hz, tf)) R[m][k] = SW.walkForward(I, k, { horizon: hz, spread: spreads[m] });
    }
    const P = (pooled[key] = {});
    for (const cls of ["Forex", "Rohstoff"]) { P[cls] = {};
      for (const k of SW.stratsFor(hz, tf)) { const tr = []; for (const m of Object.keys(R)) if (SW.classOf(m) === cls && R[m][k]) tr.push(...R[m][k].trades); P[cls][k] = SW.stats(tr, true); } }
    for (const m of Object.keys(R)) for (const k of Object.keys(R[m])) {
      const wf = R[m][k], st = SW.status(wf, tf, P[SW.classOf(m)][k]);
      R[m][k] = { status: st.status, why: st.why, live: wf.live, oos: wf.oos, oos2: wf.oos2, noFin: wf.noFin, folds: wf.folds, posFolds: wf.posFolds, foldsWith: wf.foldsWith, full: wf.full,
        recent: wf.trades.slice(-5).map((t) => ({ t: t.t, dir: t.dir, r: +t.r.toFixed(3), reason: t.reason })) };
    }
  }
  const count = { APPROVED: 0, "PAPER-TEST": 0, REJECTED: 0 }, tests = [];
  for (const key of Object.keys(results)) for (const m of Object.keys(results[key])) for (const k of Object.keys(results[key][m])) { const x = results[key][m][k]; count[x.status]++; tests.push(x.oos.pBoot); }
  return { results, pooled, count, nTests: tests.length }; // viele Tests → einzelne Zufallstreffer möglich; daher Klassen-Gegenprobe und strenge Grenzen
}

async function run(outFile, dataDir, deps) {
  const at = new Date().toISOString(), now = Math.floor(Date.now() / 1000), bars = {}, info = {}, spreads = {};
  for (const m of Object.keys(SW.MARKETS)) {
    const M = SW.MARKETS[m]; info[m] = { bars: {} };
    let sym = null; for (const s of [M.etoro].concat(M.alt || [])) { try { await deps.instrumentId(s); sym = s; break; } catch (e) { /* nächste Schreibweise */ } }
    if (!sym) { info[m].error = "eToro-Instrument nicht gefunden"; continue; }
    info[m].sym = sym; bars[m] = {}; const sp = spreadFor(m, dataDir); spreads[m] = sp.used; info[m].spread = sp;
    for (const [, tf] of JOBS) {
      if (bars[m][tf]) continue;
      const old = dataDir ? readJson(path.join(dataDir, `bars-SW-${m}-${tf}.json`), []) : [];
      let fresh = []; try { fresh = await deps.candles(tf, 1000, sym); } catch (e) { info[m].bars[tf] = { error: String(e.message || e).slice(0, 120) }; }
      const b = mergeBars(old, fresh, tf, now); bars[m][tf] = b;
      info[m].bars[tf] = Object.assign(info[m].bars[tf] || {}, { n: b.length, from: b.length ? b[0].time : null, to: b.length ? b[b.length - 1].time : null });
    }
  }
  const ev = evaluateAll(bars, spreads);
  const res = Object.assign({ at, version: VERSION, gate: SW.GATE, cost: SW.COST, jobs: JOBS, markets: info }, ev);
  if (outFile) { fs.writeFileSync(outFile + ".tmp", JSON.stringify(res)); fs.renameSync(outFile + ".tmp", outFile); }
  return res;
}

if (require.main === module) {
  const [out, dataDir] = process.argv.slice(2), ET = require(path.join(__dirname, "etoro.js"));
  if (!ET.enabled()) { console.error("Swing-Research: keine eToro-Schlüssel"); process.exit(2); }
  run(out || "swing-research.json", dataDir, { instrumentId: (s) => ET.instrumentId(s), candles: (tf, n, s) => ET.candles(tf, n, undefined, s) })
    .then((r) => { console.log("Swing-Research fertig", r.at, JSON.stringify(r.count)); process.exit(0); }).catch((e) => { console.error(e); process.exit(1); });
}
module.exports = { VERSION, JOBS, run, evaluateAll, mergeBars, spreadFor };
