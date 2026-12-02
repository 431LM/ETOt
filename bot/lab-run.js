#!/usr/bin/env node
/*
 * lab-run.js – führt das Strategy Lab auf echten Marktdaten aus (Binance-Marktdaten, ohne Schlüssel).
 *
 *   node bot/lab-run.js            Daten laden (oder Cache nutzen), validieren, Registry + Ergebnisse schreiben
 *   node bot/lab-run.js --cache    nur zwischengespeicherte Daten aus research/data/ verwenden (reproduzierbar)
 *
 * Ausgaben:
 *   research/data/<MARKT>_<TF>.json.gz   verwendete Kerzen (Quelle, Abrufzeit) – Datenbasis jedes Ergebnisses
 *   research/results.json                Validierungsergebnisse je Strategie × Markt × TF
 *   research/trials.jsonl                Protokoll ALLER getesteten Varianten (Mehrfachtest-Kontrolle)
 *   strategies/registry.json             Strategy Registry mit Lebenszyklus und Historie
 * Es werden keine Ergebnisse geschönt: jede Kombination durchläuft dasselbe vorab festgelegte Gate.
 */
"use strict";
const fs = require("fs"), path = require("path"), zlib = require("zlib");
const TOI = require("../web/toi-engine.js");
const L = require("../web/js/lab.js");
const D = require("../web/js/data.js");
const PAT = require("../web/js/patterns.js");

const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "research", "data");
const USE_CACHE = process.argv.includes("--cache");
const ONLY_RAW = (process.argv.find((a) => a.startsWith("--only=")) || "").slice(7); // regulärer Ausdruck, z. B. --only=^pattern- oder --only=-3r$
const ONLY = ONLY_RAW ? new RegExp(ONLY_RAW) : null;
const RUN_ID = new Date().toISOString().replace(/[:.]/g, "-");

// Kostenmodelle (Annahmen, dokumentiert in docs/GOVERNANCE.md)
const COSTS = {
  GOLD: { spread: 0.45, slippage: 0.1, commissionPct: 0, note: "eToro-ähnlich: Spread 0,45 USD/oz, Slippage 0,10 USD je Seite" },
  BTC: { spread: 0, slippage: 0, commissionPct: 1.0, slipPct: 0.02, note: "eToro Krypto: 1 % Gebühr je Seite + 0,02 % Slippage" },
};
const PLAN = [
  { market: "GOLD", tf: 300, bars: 20000 }, { market: "GOLD", tf: 900, bars: 20000 }, { market: "GOLD", tf: 3600, bars: 20000 }, { market: "GOLD", tf: 14400, bars: 14000 }, { market: "GOLD", tf: 86400, bars: 3000 },
  { market: "BTC", tf: 3600, bars: 20000 }, { market: "BTC", tf: 14400, bars: 14000 }, { market: "BTC", tf: 86400, bars: 3000 },
];

async function loadBars(market, tf, need) {
  fs.mkdirSync(DATA, { recursive: true });
  const file = path.join(DATA, `${market}_${D.TF_LABEL[tf]}.json.gz`);
  if (USE_CACHE && fs.existsSync(file)) return JSON.parse(zlib.gunzipSync(fs.readFileSync(file)));
  const src = D.binance(D.MARKETS[market]);
  const raw = await src.history(tf, need);
  const now = Math.floor(Date.now() / 1000);
  const closed = raw.filter((b) => b.time + tf <= now);
  const pack = { source: `Binance-Marktdaten ${D.MARKETS[market].symbol} ${D.BIN_IV[tf]}`, fetchedAt: new Date().toISOString(), tf, market,
    bars: closed.map((b) => [b.time, b.open, b.high, b.low, b.close, b.volume]) };
  fs.writeFileSync(file, zlib.gzipSync(JSON.stringify(pack)));
  return pack;
}

function registryLoad() {
  const f = path.join(ROOT, "strategies", "registry.json");
  if (fs.existsSync(f)) {
    const reg = JSON.parse(fs.readFileSync(f, "utf8"));
    // neu hinzugekommene Strategien (z. B. Chart-Formationen) aufnehmen – Start bei RESEARCH
    for (const id of Object.keys(L.STRATEGIES)) if (!reg.strategies.some((s) => s.id === id)) {
      const st = L.STRATEGIES[id];
      reg.strategies.push({ id, name: st.name, version: st.version, source: st.pattern ? "Klassische Formation (Edwards & Magee; Bulkowski) – Regeln: web/js/patterns.js, Doku: docs/PATTERNS.md" : st.base ? `Version von ${st.base} mit Ziel ≥ 3 R nach Kosten (Bot-Vorgabe)` : id === "momentum" ? "Moskowitz, Ooi & Pedersen, „Time series momentum“, JFE 2012 – intraday adaptiert" : id === "vwap-reversion" ? "Praxisregel (VWAP-Rückkehr), keine begutachtete Quelle" : "—", evidence: st.pattern ? "C" : st.base ? "wie Basis" : id === "momentum" ? "B" : "D", status: "RESEARCH", history: [], deployments: {} });
    }
    return reg;
  }
  const cat = JSON.parse(fs.readFileSync(path.join(ROOT, "research", "catalog.json"), "utf8"));
  return { version: 1, gate: L.GATE, strategies: cat.candidates.map((c) => ({ id: c.id, name: c.name, version: (L.STRATEGIES[c.id] || {}).version || "—", source: c.source, evidence: c.evidence, status: "RESEARCH", history: [], deployments: {} })) };
}

/** Prüft, ob die Erkennung auf gekürzten Daten dieselben Formationen liefert (kein Repaint, kein Lookahead). */
function prefixAudit(bars, k) {
  const full = PAT.scan(bars, { k }).patterns; let compared = 0, deviations = 0;
  for (const frac of [0.25, 0.5, 0.75, 0.97]) {
    const cut = Math.floor(bars.length * frac), part = PAT.scan(bars.slice(0, cut + 1), { k }).patterns, ref = full.filter((p) => p.detIdx <= cut);
    if (part.length !== ref.length) { deviations += Math.abs(part.length - ref.length); continue; }
    for (let q = 0; q < ref.length; q++) {
      const a = ref[q], b = part[q]; compared++;
      const sig = (x) => JSON.stringify([x.id, x.points, x.lines, x.rules, x.height, x.width, x.events.filter((e) => e.i <= cut), x.bIdx !== undefined && x.bIdx <= cut ? [x.target, x.stop] : null]);
      if (sig(a) !== sig(b)) deviations++;
    }
  }
  return { compared, deviations };
}

async function main() {
  const reg = registryLoad();
  const patternReport = { version: PAT.VERSION, generated: new Date().toISOString(), datasets: [] };
  const now = new Date().toISOString();
  const results = [];
  const trialsFile = path.join(ROOT, "research", "trials.jsonl");
  // Rekonstruierte Strategien: RESEARCH → RECONSTRUCTED (einmalig)
  for (const s of reg.strategies) if (L.STRATEGIES[s.id] && s.status === "RESEARCH") L.transition(s, "RECONSTRUCTED", "Regeln messbar definiert (web/js/lab.js)", now);
  for (const job of PLAN) {
    const pack = await loadBars(job.market, job.tf, job.bars);
    const m = D.MARKETS[job.market];
    let bars = pack.bars.map((x) => ({ time: x[0], open: x[1], high: x[2], low: x[3], close: x[4], volume: x[5] }));
    if (m.goldHours) bars = bars.filter((b) => TOI.sessionBar(b.time, job.tf));
    const val = D.validateBars(bars, job.tf, m.goldHours ? (t, tf) => TOI.sessionBar(t, tf) : null);
    { const sc = PAT.scan(bars, { k: 4 }); patternReport.datasets.push({ market: job.market, tf: job.tf, bars: bars.length, from: bars[0].time, to: bars[bars.length - 1].time, source: pack.source, k: 4, stats: PAT.detectionStats(sc.patterns), audit: prefixAudit(bars, 4) }); }
    console.log(`\n${job.market} ${D.TF_LABEL[job.tf]}: ${bars.length} Kerzen ${new Date(bars[0].time * 1000).toISOString().slice(0, 10)} → ${new Date(bars[bars.length - 1].time * 1000).toISOString().slice(0, 10)} · fehlend ${val.missing} · ungültig ${val.invalid}`);
    for (const s of reg.strategies) {
      const strat = L.STRATEGIES[s.id]; if (!strat) continue;
      if (ONLY && !ONLY.test(s.id)) continue;
      if (strat.tfs && !strat.tfs.includes(job.tf)) continue;
      const key = `${job.market}|${job.tf}`;
      const dep = s.deployments[key] = s.deployments[key] || { status: "RECONSTRUCTED", history: [] };
      if (dep.status === "REJECTED") L.transition(dep, "RECONSTRUCTED", "Neuer Lab-Lauf (Revalidierung)", now);
      if (dep.status !== "RECONSTRUCTED") continue; // höhere Stufen werden nur durch Paper-Ergebnisse verändert
      const t0 = Date.now();
      const v = L.validate(strat, bars, { tf: job.tf, market: job.market, goldHours: m.goldHours }, COSTS[job.market]);
      const g = L.gate(v);
      L.transition(dep, "BACKTESTED", `Backtest ${v.full.trades} Trades, Daten ${pack.source} (${pack.fetchedAt})`, now);
      L.transition(dep, "ROBUSTNESS_TEST", "OOS, Walk-Forward, Monte-Carlo, Kosten, PBO, DSR", now);
      if (g.passed) L.transition(dep, "PAPER_TEST", "Gate bestanden – nur Paper, keine Echtgeldfreigabe", now);
      else L.transition(dep, "REJECTED", "Gate nicht bestanden: " + g.checks.filter((c) => !c.ok).map((c) => c.name).join("; "), now);
      dep.lastRun = RUN_ID; dep.gate = g; dep.summary = { oosTrades: v.oos.trades, oosExpR: v.oos.expR, wfExpR: v.walkForward.metrics.expR, pf: v.oos.profitFactor, dsr: v.dsr, pbo: v.pbo };
      const { trialLog, ...compact } = v;
      results.push(Object.assign(compact, { gate: g, dataSource: pack.source, fetchedAt: pack.fetchedAt, validation: { missing: val.missing, invalid: val.invalid, duplicates: val.duplicates }, costNote: COSTS[job.market].note }));
      fs.appendFileSync(trialsFile, trialLog.map((t) => JSON.stringify(Object.assign({ run: RUN_ID, strategy: s.id, version: strat.version, market: job.market, tf: job.tf, from: v.from, to: v.to }, t))).join("\n") + "\n");
      const f = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d) : "—");
      console.log(`  ${s.id.padEnd(16)} OOS ${String(v.oos.trades).padStart(4)} Tr E=${f(v.oos.expR, 3).padStart(7)}R PF=${f(v.oos.profitFactor)} · WF ${String(v.walkForward.metrics.trades).padStart(4)} Tr E=${f(v.walkForward.metrics.expR, 3).padStart(7)}R ${v.walkForward.positiveFolds}/5 · ×2 Kosten E=${f(v.costSensitivity[2].expR, 3)} · P(E≤0)=${v.monteCarlo ? f(v.monteCarlo.pMeanLE0) : "—"} · PBO=${f(v.pbo)} · DSR=${f(v.dsr)} → ${dep.status} (${((Date.now() - t0) / 1000).toFixed(0)} s)`);
    }
  }
  // Gesamtstatus je Strategie = höchste Stufe ihrer Einsätze (nur Anzeige)
  const order = ["REJECTED", "SUSPENDED", ...L.LIFECYCLE];
  for (const s of reg.strategies) {
    const deps = Object.values(s.deployments);
    if (!deps.length) continue;
    const best = deps.map((d) => d.status).sort((a, b) => order.indexOf(b) - order.indexOf(a))[0];
    if (best !== s.status) {
      try { if (best === "REJECTED") L.transition(s, "REJECTED", "Alle Einsätze abgelehnt", now); else while (s.status !== best && L.LIFECYCLE.indexOf(s.status) < L.LIFECYCLE.indexOf(best)) L.transition(s, L.LIFECYCLE[L.LIFECYCLE.indexOf(s.status) + 1], "Status eines Einsatzes", now); }
      catch (e) { console.warn(s.id, e.message); }
    }
  }
  reg.gate = L.GATE; reg.updated = now; reg.lastRun = RUN_ID;
  fs.writeFileSync(path.join(ROOT, "strategies", "registry.json"), JSON.stringify(reg, null, 1));
  fs.writeFileSync(path.join(ROOT, "research", "patterns.json"), JSON.stringify(patternReport, null, 1));
  // Ergebnisse früherer Läufe für nicht neu validierte Kombinationen behalten
  const resFile = path.join(ROOT, "research", "results.json");
  if (ONLY && fs.existsSync(resFile)) { const old = JSON.parse(fs.readFileSync(resFile, "utf8")).results || []; for (const r of old) if (!results.some((x) => x.strategy === r.strategy && x.market === r.market && x.tf === r.tf)) results.push(r); }
  fs.writeFileSync(resFile, JSON.stringify({ run: RUN_ID, generated: now, gate: L.GATE, results }, null, 0));
  console.log(`\nRegistry: ${reg.strategies.map((s) => `${s.id}=${s.status}`).join(", ")}`);
}
main().catch((e) => { console.error(e); process.exit(1); });
