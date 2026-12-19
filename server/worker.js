#!/usr/bin/env node
/*
 * TOI-Server-Worker: bis zu 10 MEGAMIND-Bots rund um die Uhr (nur Paper) + schreibgeschützte JSON-API für die Website.
 *
 *   TOI_DATA=/var/lib/toi TOI_TOKEN=… TOI_PORT=8787 node server/worker.js
 *
 * · Jeder Bot = eigene MEGAMIND-Instanz (web/js/megamind.js) mit fester Strategie, eigenem 1.000-€-Konto, Journal, Lernhistorie.
 * · Modus EVIDENCE: ein Bot handelt nur, wenn seine Strategie freigegeben ist oder nach (doppelten) Kosten belegt positiv ist.
 * · Risiko je Trade = Verlust am SL (1–3 % des Bot-Kontos), Ziel ≥ 3 R nach Kosten, Hebel BTC ≤ 2×, Gold ≤ 100× (dynamisch).
 * · Daten: Binance-Marktdaten (ohne Schlüssel) alle 15 s; Einstieg zum Kurs bei Erkennung; Stop/Ziel auch zwischen Kerzen.
 * · Gold: mit ETORO_API_KEY/ETORO_USER_KEY (Leserechte, /etc/toi/env) eToro „GOLD (Non Expiry)“ – auch am Wochenende,
 *   solange eToro Kurse liefert; sonst/bei Fehlern Binance PAXG (Handel nur zu Gold-Handelszeiten).
 * · Keine Echtgeld-Orders. Steuerbefehle nur mit Token (Umgebungsvariable, nie im Repository).
 */
"use strict";
const fs = require("fs"), path = require("path"), http = require("http"), crypto = require("crypto");
const ROOT = path.resolve(__dirname, "..");
const TOI = require(path.join(ROOT, "web/toi-engine.js"));
const D = require(path.join(ROOT, "web/js/data.js"));
const Lab = require(path.join(ROOT, "web/js/lab.js"));
const MM = require(path.join(ROOT, "web/js/megamind.js"));
const Learn = require(path.join(ROOT, "web/js/learn.js"));
const ET = require(path.join(ROOT, "server/etoro.js"));
const KB = require(path.join(ROOT, "server/keybox.js"));
const DEMO = require(path.join(ROOT, "server/etoro-demo.js"));
const SCAN = require(path.join(ROOT, "server/scanner.js"));
require(path.join(ROOT, "web/js/flow.js")); // registriert die Gen-2-Strategie „gen2-flow-3r“ im Strategy Lab
const FLOWE = require(path.join(ROOT, "server/flow-engine.js"));
const MICRO = require(path.join(ROOT, "server/micro-engine.js")); // MEGAMIND Micro-Profit-Capture (1m-Scalping Gold & EUR/USD)
const SW = require(path.join(ROOT, "web/js/swing.js")); // MEGAMIND Multi-Markt (Forex + Rohstoffe, Daytrading/Swing)
let keybox = null; // versiegelte eToro-Schlüssel (server/etoro-keys.sealed.json), Status ohne Werte

const VERSION = "4.0.0";
const DATA = process.env.TOI_DATA || path.join(ROOT, "server-data");
const PORT = +(process.env.TOI_PORT || 8787);
const TOKEN = process.env.TOI_TOKEN || "";
const ORIGINS = (process.env.TOI_ORIGINS || "https://431lm.github.io").split(",").map((x) => x.trim());
const TICK_MS = +(process.env.TOI_TICK_MS || 15000);
const RUN_SECONDS = +(process.env.TOI_RUN_SECONDS || 0);      // > 0: nach dieser Zeit sauber beenden (GitHub-Actions-Betrieb)
const EXPORT = process.env.TOI_EXPORT === "1" || PORT === 0;  // overview.json für die Website schreiben (ohne API-Server)
const CFG = JSON.parse(fs.readFileSync(process.env.TOI_BOTS || path.join(ROOT, "server/bots.json"), "utf8"));
fs.mkdirSync(DATA, { recursive: true });

const nowS = () => Math.floor(Date.now() / 1000);
const log = (...a) => console.log(new Date().toISOString(), ...a);
function writeAtomic(file, obj) { const tmp = file + ".tmp"; fs.writeFileSync(tmp, typeof obj === "string" ? obj : JSON.stringify(obj)); fs.renameSync(tmp, file); }
function readJson(file, def) { try { return JSON.parse(fs.readFileSync(file, "utf8")); } catch (e) { return def; } }

// eToro-Demo-Spiegel (CFG.etoroDemo): Bot-Positionen auf dem eToro-Demokonto ausführen – nie Echtgeld (server/etoro-demo.js)
const demo = DEMO.create({ state: readJson(path.join(DATA, "etoro-demo.json"), null) || undefined, log: (m) => log(m), maxSpread: CFG.etoroDemoMaxSpread || 1.5, killBelow: CFG.etoroDemoKillBelow === undefined ? 50000 : +CFG.etoroDemoKillBelow });
function demoPapers() {
  const out = [];
  for (const b of bots.values()) {
    if (!(b.cfg.market === "GOLD" || etoroOnly(b.cfg.market))) continue;
    for (const p of b.s.acct.positions) {
      const tg = (p.targets || []).filter((t) => t.frac > 0), tp = tg.length ? tg[tg.length - 1].price : NaN;
      out.push({ id: p.id, market: b.cfg.market, sym: ETORO_SYM[b.cfg.market], maxSpreadPct: (CFG.markets[b.cfg.market] || {}).maxSpreadPct, bot: b.cfg.id, botName: b.cfg.name, seq: p.seq, dir: p.dir, entry: p.entry, sl: p.sl, tp, fillTime: p.fillTime, stakeEur: b.cfg.stakeEur || p.margin || 100, lev: p.lev || b.cfg.levMax || 1, fx: p.fx || EURUSD });
    }
  }
  for (const p of micro.papers(EURUSD)) out.push(Object.assign(p, { sym: ETORO_SYM[p.market], maxSpreadPct: (CFG.markets[p.market] || {}).maxSpreadPct }));
  for (const p of swing.papers(EURUSD)) out.push(Object.assign(p, { maxSpreadPct: (CFG.markets[p.market] || {}).maxSpreadPct || 0.25 }));
  return out;
}
async function demoSync() {
  if (!ET.enabled()) return;
  const papers = demoPapers();
  for (const p of papers) { try { p.instrumentId = await ET.instrumentId(p.sym); } catch (e) { p.instrumentId = null; } }
  await demo.sync({ now: nowS(), enabled: CFG.etoroDemo === true, killSwitch: !!worker.killSwitch, instrumentId: ET.state.instrumentId || 18, papers,
    paperStats: () => [...bots.values()].map(botSummary).map((x) => ({ id: x.id, name: x.name, strategy: x.strategyName, trades: x.trades, wins: x.wins, pnl: x.pnl })),
    onKill: (rep) => { worker.killSwitch = true; worker.killReason = rep.reason; writeAtomic(path.join(DATA, "worker.json"), worker); writeAtomic(path.join(DATA, `etoro-demo-report-${rep.at}.json`), rep); log("Kill-Switch:", rep.reason); } });
  writeAtomic(path.join(DATA, "etoro-demo.json"), demo.state);
}

// ───────────── Zustand ─────────────
const worker = readJson(path.join(DATA, "worker.json"), { killSwitch: false, startedAt: null, created: nowS() });
worker.startedAt = nowS(); worker.version = VERSION; worker.errors = [];
const bots = new Map();
const TF_OVERRIDE_FILE = path.join(DATA, "tf-override.json"), tfOverride = readJson(TF_OVERRIDE_FILE, {});
for (const b of CFG.bots) if (tfOverride[b.id] && (CFG.researchTfs || []).concat(b.tf).includes(tfOverride[b.id].tf) && tfOverride[b.id].from === b.tf) b.tf = tfOverride[b.id].tf;
for (const b of CFG.bots.filter((x) => x.role !== "research" && !x.engine)) { // Micro-Bots laufen in server/micro-engine.js, Multi-Markt-Bots in server/swing-engine.js
  const file = path.join(DATA, `bot-${b.id}.json`);
  let s = null; try { s = MM.restore(fs.readFileSync(file, "utf8"), nowS()); } catch (e) { s = null; }
  const START = CFG.startBalance || 1000;
  if (!s) { s = MM.newState({ market: b.market, tf: b.tf, balance: START, now: nowS() }); MM.control(s, "START", { now: nowS() }); }
  s.esc = s.esc || { level: 0, runs: [], tried: [], killed: false };
  if (s.market && s.market !== b.market && !s.acct.positions.length) {
    MM.note(s, nowS(), "CONTROL", `Marktwechsel ${s.market} → ${b.market} (Konfiguration)`, "warn");
    s.market = b.market; s.lastBar = null; s.learn.histCache = {};
  }
  if (s.acct.start !== START || (s.tf && s.tf !== b.tf && s.market === b.market)) { // Kapital oder Timeframe umgestellt → bisherigen Lauf archivieren, neues Konto
    if (s.acct.closed.length || s.acct.positions.length) archiveRun(s, `Umstellung: Konto ${s.acct.start} → ${START} €, TF ${s.tf} → ${b.tf} s`, nowS());
    s.acct = { start: START, balance: START, peak: START, positions: [], pos: null, closed: [], seq: 0 }; s.lastBar = null; s.learn.histCache = {}; s.esc.level = 0;
    MM.note(s, nowS(), "CONTROL", `Neues Konto ${START.toLocaleString("de-DE")} € (${b.tf / 60} min, Daytrading) – frühere Läufe archiviert`, "warn");
  }
  // Konfiguration ist maßgeblich (Strategie, TF, Markt) – bei Änderung Historie behalten, Hinweis loggen
  // eine durch Eskalation gewählte Strategie hat Vorrang, solange sie zu den Kandidaten des Bots gehört
  const cand = [b.strategy].concat(b.candidates || []);
  const cur = s.esc.strategy && cand.includes(s.esc.strategy) ? s.esc.strategy : b.strategy;
  if (s.only && s.only[0] !== cur) MM.note(s, nowS(), "CONTROL", `Strategie gewechselt: ${s.only[0]} → ${cur} (Historie bleibt erhalten)`, "warn");
  if (!s.esc.tried.includes(cur)) s.esc.tried.push(cur);
  Object.assign(s, { botId: b.id, botName: b.name, only: [cur], book: b.mode === "always" ? "ALWAYS" : "EVIDENCE", ...(s.market && s.market !== b.market && s.acct.positions.length ? {} : { market: b.market, tf: b.tf }), riskPct: Math.min(3, Math.max(0.1, s.riskPct || b.riskPct || 1)) });
  if (b.params && Lab.STRATEGIES[cur]) { s.params = s.params || {}; if (JSON.stringify(s.params[cur] || {}) !== JSON.stringify(b.params)) MM.note(s, nowS(), "CONTROL", `Feste Parameter ${cur}: ${JSON.stringify(b.params)} (Konfiguration)`, "info"); s.params[cur] = Object.assign({}, b.params); } // feste Parameter (bots.json) – Research/Neustart stellen sie nicht nach
  bots.set(b.id, { cfg: b, s, file, dirty: true });
}

// ───────────── Eskalation bei Scheitern (vorab festgelegt, docs/BOTS.md) ─────────────
// Scheitern = Drawdown im laufenden Lauf ≥ failDdPct (Standard 10 %) ODER die Lern-Engine stuft die Strategie als
// „nachhaltige Verschlechterung“ ein. Geprüft wird nur ohne offene Position.
//   Stufe 1 (erstes Scheitern):  Lernen + Neustart – Lauf archivieren, neues 1.000-€-Konto, Lernfilter/Hypothesen bleiben.
//   Stufe 2 (erneutes Scheitern): Bot-Kill-Switch für diese Strategie → nächste Kandidaten-Strategie, neues Konto.
//   Keine Kandidaten mehr:        Bot gestoppt (Kill-Switch), mit Begründung.
// Archivierte Läufe werden NIE gelöscht; Gesamt-G/V über alle Läufe bleibt sichtbar (keine Verlustverschiebung).
function failureOf(b) {
  const s = b.s, a = s.acct; if ((a.positions && a.positions.length) || s.mode === "STOPPED") return null;
  const lim = b.cfg.failDdPct || 10, dd = a.peak > 0 ? (a.peak - a.balance) / a.peak * 100 : 0;
  if (b.cfg.failDdEur && a.peak - a.balance >= b.cfg.failDdEur) return `Drawdown ${(a.peak - a.balance).toFixed(0)} € ≥ ${b.cfg.failDdEur} € im laufenden Lauf`;
  if (!b.cfg.failDdEur && dd >= lim) return `Drawdown ${dd.toFixed(1)} % ≥ ${lim} % im laufenden Lauf`;
  const st = s.learn.states[s.only[0]];
  if (st && st.state === "PAUSED" && /NACHHALTIGE VERSCHLECHTERUNG/.test(st.reason || "")) return "Lern-Engine: " + st.reason;
  return null;
}
function archiveRun(s, reason, now) {
  const a = s.acct, p = MM.performance(s);
  s.esc.runs.push({ n: s.esc.runs.length + 1, strategy: s.only[0], from: a.closed.length ? a.closed[0].fillTime : s.created, to: now, start: a.start, end: a.balance, pnl: a.balance - a.start,
    trades: a.closed.length, wins: p.wins, losses: p.losses, expR: p.windows.all.mean, reason, closed: a.closed });
}
function freshAccount(s, start) { s.acct = { start, balance: start, peak: start, positions: [], pos: null, closed: [], seq: 0 }; s.lastBar = null; }
/** Manueller Reset per Konfiguration (bots.json: resetRev + resetReason). Wird nur ohne offene Position ausgeführt;
 *  der bisherige Lauf wird archiviert (nie gelöscht), Lernfilter/Hypothesen bleiben, neues Konto mit Startkapital. */
function applyReset(b, now) {
  const s = b.s, rev = b.cfg.resetRev; if (!rev || s.esc.resetRev === rev) return false;
  if (s.acct.positions.length) { if (s.esc.resetWait !== rev) { s.esc.resetWait = rev; MM.note(s, now, "CONTROL", `Reset ${rev} angefordert – wird nach Schließen der offenen Position ausgeführt`, "warn"); } return false; }
  const start = CFG.startBalance || 1000, why = b.cfg.resetReason || "manueller Reset";
  if (s.acct.closed.length) archiveRun(s, `Reset ${rev}: ${why}`, now);
  if (b.cfg.resetClearTotals) { // „alle Zahlen auf 0“: frühere Läufe ins Archiv der Bot-Datei (nicht gelöscht), zählen nicht mehr ins Gesamt-G/V
    s.esc.archive = (s.esc.archive || []).concat(s.esc.runs.map((r) => Object.assign({ archivedAt: now, archivedBy: rev }, r))); s.esc.runs = []; s.esc.tried = [];
  }
  freshAccount(s, start); s.esc.level = 0; s.esc.resetRev = rev; delete s.esc.resetWait;
  if (s.only[0] !== b.cfg.strategy) MM.note(s, now, "CONTROL", `Reset: Strategie ${s.only[0]} → ${b.cfg.strategy} (Konfiguration)`, "warn");
  delete s.esc.strategy; s.only = [b.cfg.strategy]; if (!s.esc.tried.includes(b.cfg.strategy)) s.esc.tried.push(b.cfg.strategy); // Reset = Neustart mit der konfigurierten Strategie
  s.learn.adaptations.push({ t: now, kind: "RESET", strategy: s.only[0], reason: why });
  MM.note(s, now, "CONTROL", `RESET ${rev}: ${why} → Lauf archiviert, neues Konto ${start.toLocaleString("de-DE")} € (Lernfilter bleiben)`, "warn");
  return true;
}
/** Kandidaten-Reihenfolge: Research-Rangliste (qualifizierte zuerst), sonst Konfiguration. */
/** Research-Rangliste des Bots im aktuellen Zeitrahmen (das Research testet bei eToro-Märkten mehrere Zeitrahmen, Zeile.tf). */
/** Nur Ergebnisse für GENAU diesen Markt und Zeitrahmen zählen (nach einem Markt-/TF-Wechsel ist ein altes Ergebnis ungültig). */
const rankFor = (b, rr) => (!rr || !rr.ranking || (rr.market && rr.market !== b.cfg.market) ? [] : rr.ranking.filter((r) => (r.tf ? r.tf === b.cfg.tf : !rr.tf || rr.tf === b.cfg.tf)));
function candidateOrder(b) {
  const cfgList = [b.cfg.strategy].concat(b.cfg.candidates || []), rr = research && research.bots && research.bots[b.cfg.id];
  if (!rr) return cfgList;
  const ranked = rankFor(b, rr).map((r) => r.strategy).filter((id) => cfgList.includes(id));
  return ranked.concat(cfgList.filter((id) => !ranked.includes(id)));
}
function escalate(b, now) {
  const s = b.s, why = failureOf(b); if (!why) return null;
  const start = CFG.startBalance || 1000, strat = s.only[0];
  const tune = (id) => { if (b.cfg.params) return null; const rr = research && research.bots && research.bots[b.cfg.id]; const row = rankFor(b, rr).find((r) => r.strategy === id); if (row && row.params) { s.params[id] = row.params; return row.params; } return null; };
  if (s.esc.level === 0) {
    archiveRun(s, "Stufe 1: " + why, now); freshAccount(s, start); s.esc.level = 1;
    const st = s.learn.states[strat]; if (st) Object.assign(st, { state: "ACTIVE", since: now, reason: "Neustart nach Scheitern – Lernfilter bleiben aktiv" });
    const tp = tune(strat); if (tp) MM.note(s, now, "ADAPTIVE LEARNING", `Feinnachstellung ${strat}: Parameter ${JSON.stringify(tp)} (jüngstes Walk-Forward-Fenster)`, "info");
    s.learn.adaptations.push({ t: now, kind: "NEUSTART", strategy: strat, reason: why });
    MM.note(s, now, "ADAPTIVE LEARNING", `SCHEITERN (Stufe 1): ${why} → Lernen + Neustart mit ${start} € (Lauf ${s.esc.runs.length} archiviert, Lernfilter: ${s.learn.filters.length})`, "warn");
    return "restart";
  }
  archiveRun(s, "Stufe 2: " + why, now);
  if (b.cfg.lockStrategy) { // feste Strategie (Vorgabe): kein Wechsel – Kill-Switch, Feinjustierung für einen späteren manuellen Neustart
    const tp = tune(strat); MM.control(s, "STOP", { now, price: NaN }); s.esc.killed = true; s.esc.level = 0; freshAccount(s, start);
    s.learn.adaptations.push({ t: now, kind: "KILL-SWITCH", strategy: strat, reason: why });
    MM.note(s, now, "CONTROL", `SCHEITERN (Stufe 2): ${why} → Kill-Switch. Strategie ist fest (${strat}), kein Wechsel. ${tp ? "Feinjustierte Parameter " + JSON.stringify(tp) + " liegen bereit" : "Keine neuen Parameter aus dem Research"} – Neustart nur manuell (START).`, "bad");
    return "killed";
  }
  const cand = candidateOrder(b).filter((id) => Lab.STRATEGIES[id] && !s.esc.tried.includes(id));
  MM.note(s, now, "CONTROL", `SCHEITERN (Stufe 2): ${why} → Bot-Kill-Switch für ${strat}`, "bad");
  if (!cand.length) { MM.control(s, "STOP", { now, price: NaN }); s.esc.killed = true; MM.note(s, now, "CONTROL", "Keine weitere Kandidaten-Strategie – Bot gestoppt (Kill-Switch). Historie bleibt erhalten.", "bad"); return "killed"; }
  const next = cand[0]; s.esc.tried.push(next); s.esc.strategy = next; s.esc.level = 0; s.only = [next]; freshAccount(s, start); tune(next);
  s.learn.adaptations.push({ t: now, kind: "STRATEGIEWECHSEL", strategy: next, reason: `${strat} zweimal gescheitert` });
  MM.note(s, now, "STRATEGY SELECTION", `Neue Strategie: ${Lab.STRATEGIES[next].name} (${next}) – neues Konto ${start} €`, "warn");
  return "switch";
}

// ───────────── Marktdaten ─────────────
const chartCache = new Map(); // tf → { at, bars } (eToro-Kerzen für Chart-Zeiteinheiten ohne Bot)
const feeds = new Map(); // key market|tf → { bars, restMs, error }
let EURUSD = 1.08, eurAt = 0;
// Gold: ausschließlich eToro „GOLD (Non Expiry)“ (Vorgabe des Nutzers) – kein Rückfall auf Binance. Ohne Schlüssel oder bei
// eToro-Fehlern gibt es für Gold keine (frischen) Daten → Datenprüfung sperrt Einstiege. `goldSource: "binance"` schaltet zurück.
let etoroRetryAt = 0; // nach einem Fehler höchstens alle 60 s neu versuchen
const goldViaEtoro = (market) => market === "GOLD" && CFG.goldSource !== "binance";
// Übergang (Entscheidung des Nutzers 05.12.): solange keine eToro-Schlüssel auf dem Server sind, Gold über Binance PAXG – ebenfalls 24/7
// (PAXG wird rund um die Uhr gehandelt), deutlich gekennzeichnet. Mit Schlüsseln wechselt der Worker automatisch auf eToro (Historie neu).
const goldSrc = () => (ET.enabled() ? "etoro" : "paxg");
const ETORO_SYM = Object.assign({ GOLD: "GOLD", BTC: "BTC", ETH: "ETH" }, Object.fromEntries(Object.values(D.MARKETS).filter((m) => m.etoro).map((m) => [m.id, m.etoro]))); // Website-Charts über eToro (XAUT gibt es bei eToro nicht → Binance)
for (const [k, m] of Object.entries(SW.MARKETS)) if (!ETORO_SYM[k]) ETORO_SYM[k] = m.etoro; // MEGAMIND Multi-Markt: weitere Forex-/Rohstoffmärkte (nur eToro)
const etoroOnly = (market) => !!((D.MARKETS[market] && D.MARKETS[market].etoro) || (SW.MARKETS[market] && market !== "GOLD")); // Forex/Rohstoffe/Indizes/Aktien: nur eToro, kein Rückfall
/** eToro-Symbol je Multi-Markt auflösen (Hauptschreibweise, sonst Alternativen) – nur Lesezugriff auf die Instrumentsuche. */
const swSym = {};
async function swResolve(market) {
  const m = SW.MARKETS[market]; if (!m) return null; if (swSym[market]) return swSym[market];
  for (const sym of [m.etoro].concat(m.alt || [])) { try { const id = await ET.instrumentId(sym); swSym[market] = { sym, id }; ETORO_SYM[market] = sym; return swSym[market]; } catch (e) { swSym[market + "!"] = String(e.message || e).slice(0, 120); } }
  return null;
}
const SRC_LABEL = { etoro: "eToro GOLD (Non Expiry)", paxg: "PAXG/USDT (Binance) – Übergang bis eToro-Schlüssel", binance: "Binance" };
const srcLabel = (market, src) => (src === "binance" ? D.MARKETS[market].symbol + " (Binance)" : src === "etoro" && market !== "GOLD" ? `eToro ${D.MARKETS[market] ? D.MARKETS[market].name : market}` : SRC_LABEL[src]);
// Kurshistorie der eToro-Märkte wächst auf dem Server mit (eToro liefert je Abruf höchstens 1000 Kerzen) – Grundlage fürs Research
const barsFile = (market, tf) => path.join(DATA, `bars-${market}-${tf}.json`);
function saveBars(market, tf, bars) { // an die gespeicherte Historie anhängen (der Arbeitsspeicher hält nur die jüngsten 3000)
  try { const old = readJson(barsFile(market, tf), []), last = old.length ? old[old.length - 1].time : -Infinity, keep = old.filter((b) => b.time < (bars[0] ? bars[0].time : Infinity));
    writeAtomic(barsFile(market, tf), keep.concat(bars).slice(-20000)); return last; } catch (e) { return null; } }
async function feed(market, tf) {
  const key = `${market}|${tf}`; let f = feeds.get(key);
  const srcName = etoroOnly(market) ? "etoro" : goldViaEtoro(market) ? goldSrc() : "binance";
  if (f && f.source !== srcName) { f = null; feeds.delete(key); } // Quelle gewechselt → Historie komplett neu (nie mischen)
  if (!f) { f = { source: srcName, bars: null, restMs: 0, error: null }; feeds.set(key, f); }
  try {
    if (srcName === "etoro") {
      if (f.error && Date.now() < (market === "GOLD" ? etoroRetryAt : f.retryAt || 0)) return f;
      if (f.bars && Date.now() - f.restMs < 10000) return f; // eToro höchstens alle 10 s je Zeiteinheit
      const fr = await ET.candles(tf, f.bars ? 5 : 1000, undefined, ETORO_SYM[market] || "GOLD");
      if (!f.bars) {
        if (market === "GOLD") f.bars = fr;
        else { const old = readJson(barsFile(market, tf), []).filter((b) => b && b.time < fr[0].time); f.bars = old.concat(fr); f.saved = Date.now(); saveBars(market, tf, f.bars); }
      } else merge(f, fr);
      if (market !== "GOLD" && Date.now() - (f.saved || 0) > 600000) { f.saved = Date.now(); saveBars(market, tf, f.bars); }
    } else {
      const src = D.binance(D.MARKETS[market]);
      if (!f.bars) f.bars = await src.history(tf, 3000); else merge(f, await src.latest(tf));
    }
    f.restMs = Date.now(); f.error = null;
  } catch (e) {
    f.error = String(e.message || e);
    if (srcName === "etoro" && market !== "GOLD") { f.retryAt = Date.now() + 60000; log(`eToro-Daten ${market} (${tf} s) fehlgeschlagen: ${f.error} – neuer Versuch in 60 s`); }
    else if (srcName === "etoro") { etoroRetryAt = Date.now() + 60000; log(`eToro-Daten (${tf} s) fehlgeschlagen: ${f.error} – neuer Versuch in 60 s (kein Rückfall)`); }
  }
  return f;
}
function merge(f, fr) { for (const b of fr) { const i = f.bars.length - 1; if (f.bars[i].time === b.time) f.bars[i] = b; else if (b.time > f.bars[i].time) f.bars.push(b); } if (f.bars.length > 3600) f.bars = f.bars.slice(-3000); }
// (die gespeicherte Historie der eToro-Märkte bleibt vollständig – nur der Arbeitsspeicher hält die jüngsten 3000 Kerzen)
let collectAt = 0;
async function collect() {
  if (!ET.enabled() || Date.now() - collectAt < 300000) return; collectAt = Date.now();
  const tfs = [...new Set(CFG.researchTfs || [])].filter((tf) => ET.INTERVAL[tf]);
  for (const m of Object.values(D.MARKETS).filter((x) => x.etoro)) for (const tf of tfs.concat(3600)) {
    if (feeds.has(`${m.id}|${tf}`)) continue; // ein Bot lädt diesen Zeitrahmen schon (und speichert ihn)
    try { const have = readJson(barsFile(m.id, tf), []), fr = await ET.candles(tf, have.length ? 60 : 1000, undefined, m.etoro); saveBars(m.id, tf, fr); }
    catch (e) { log(`Kerzen sammeln ${m.id} ${tf / 60} min: ${String(e.message || e)}`); }
  }
}
// ───────────── Ausbruch-Scanner Aktien (nur Anzeige + Beleg, keine Orders) ─────────────
let scanner = readJson(path.join(DATA, "scanner.json"), null), scanBusy = false;
const scanBars = new Map();
async function scanCycle() {
  if (scanBusy || !ET.enabled() || CFG.scanner === false) return; scanBusy = true;
  try {
    const all = {}, fails = [];
    for (const sym of SCAN.UNIVERSE) {
      let b = scanBars.get(sym); if (!b) b = readJson(barsFile("SCAN-" + sym, SCAN.TF), []);
      try { const fr = await ET.candles(SCAN.TF, b.length ? 30 : 1000, undefined, sym); const t0 = fr.length ? fr[0].time : Infinity; b = b.filter((x) => x.time < t0).concat(fr).slice(-3000); saveBars("SCAN-" + sym, SCAN.TF, fr); }
      catch (e) { fails.push(`${sym}: ${String(e.message || e).slice(0, 80)}`); if (!b.length) { all[sym] = []; continue; } }
      await new Promise((r) => setTimeout(r, 400)); // eToro-Abruflimit schonen (die Bots laden parallel)
      scanBars.set(sym, b); all[sym] = b;
    }
    if (fails.length) log(`Scanner: ${fails.length} Abrufe fehlgeschlagen (nächster Versuch in 15 min) – ${fails.slice(0, 3).join(" · ")}`);
    const r = SCAN.scan(all, nowS()); r.lastRun = new Date().toISOString();
    const prev = scanner && scanner.hits ? scanner.hits : [];
    for (const h of r.hits) if (!prev.includes(h)) log(`Scanner: Ausbruch ${h} (Beleg ${r.evidence.qualified ? "qualifiziert" : "NICHT qualifiziert"}, ${r.evidence.n} Trades, Ø ${r.evidence.meanR.toFixed(2)} R)`);
    scanner = r; writeAtomic(path.join(DATA, "scanner.json"), r);
  } catch (e) { log("Scanner: " + String(e.message || e)); }
  finally { scanBusy = false; }
}
// ───────────── MEGAMIND v2: Order Flow (Gen 2) ─────────────
const flow = FLOWE.create({ DATA, log, fetchJson: (u, o) => D.fetchJSON(u, o), H: 4 });
const isGen2 = (id) => /^gen2-flow/.test(id || "");
const flowMarkets = () => { const m = new Map([["GOLD|3600", ["GOLD", 3600]], ["EURUSD|3600", ["EURUSD", 3600]]]); for (const b of bots.values()) if (isGen2(b.s.only[0])) m.set(b.cfg.market + "|" + b.cfg.tf, [b.cfg.market, b.cfg.tf]); return [...m.values()]; };
let flowBusy = false;
const micro = MICRO.create({ DATA, log, fetchJson: (u, o) => D.fetchJSON(u, o), flowState: flow.state,
  rates: async (sym) => { if (!ET.enabled()) throw new Error("keine eToro-Schlüssel"); const id = await ET.instrumentId(sym); const r = await ET.request("GET", `/api/v1/market-data/instruments/rates?instrumentIds=${id}`); const x = ET.lc(((r && r.rates) || [])[0] || {}); return { bid: +x.bid, ask: +x.ask, spread: +x.ask - +x.bid }; } });
const microCfgs = () => CFG.bots.filter((b) => b.engine === "micro");
micro.load(microCfgs());
/** Micro-Bots: Tagespause wie Daytrading (21:30–23:00 UTC) und Wochenende – nie über Nacht */
const microFlat = (market, t) => Lab.dayFlatFor(D.MARKETS[market])(t) || weekendWindow(t);
// ───────────── MEGAMIND Multi-Markt (Forex + Rohstoffe, Daytrading 1h / Swingtrading 4h+1D) ─────────────
const SWE = require(path.join(ROOT, "server/swing-engine.js")), SWR = require(path.join(ROOT, "server/swing-research.js"));
async function etRates(ids) { // Geld/Brief aller Multi-Markt-Instrumente in einem Abruf (Lesezugriff)
  const r = await ET.request("GET", `/api/v1/market-data/instruments/rates?instrumentIds=${ids.join(",")}`), arr = ((r && r.rates) || []).map(ET.lc), out = {};
  arr.forEach((x, k) => { const id = +(x.instrumentid ?? x.instrumentId ?? (arr.length === ids.length ? ids[k] : NaN)); if (Number.isFinite(id)) out[id] = { bid: +x.bid, ask: +x.ask }; });
  return out;
}
const swing = SWE.create({ DATA, log, closed: (t) => weekendWindow(t), demoOn: () => CFG.etoroDemo === true,
  et: { enabled: () => ET.enabled(), instrumentId: (s) => ET.instrumentId(s), candles: (tf, n, s) => ET.candles(tf, n, undefined, s), rates: etRates } });
const swingCfgs = () => CFG.bots.filter((b) => b.engine === "swing");
swing.load(swingCfgs());
let swingResearchBusy = false;
function swingResearchSpawn() {
  if (swingResearchBusy || !swingCfgs().length || !ET.enabled()) return; swingResearchBusy = true;
  const out = path.join(DATA, "swing-research.json"), child = require("child_process").fork(path.join(ROOT, "server/swing-research.js"), [out, DATA], { stdio: "inherit" });
  log("Swing-Research gestartet (eigener Prozess)");
  child.on("exit", (code) => { swingResearchBusy = false; if (code !== 0) { log("Swing-Research-Fehler, Code", code); return; } const r = readJson(out, null); if (r) { swing.setResearch(r); log("Swing-Research fertig:", r.at); } });
}
let microResearchBusy = false;
function microResearchSpawn() {
  if (microResearchBusy || !microCfgs().length) return; microResearchBusy = true;
  const out = path.join(DATA, "micro-research.json"), child = require("child_process").fork(path.join(ROOT, "server/micro-research.js"), [out, DATA], { stdio: "inherit" });
  log("Micro-Research gestartet (eigener Prozess)");
  child.on("exit", (code) => { microResearchBusy = false; if (code !== 0) { log("Micro-Research-Fehler, Code", code); return; } const r = readJson(out, null); if (r) { micro.setResearch(r); log("Micro-Research fertig:", r.at); } });
}
const flowTick = () => { if (flowBusy || CFG.flow === false) return; flowBusy = true; flow.tick(flowMarkets()).catch((e) => log("Flow: " + (e.message || e))).finally(() => { flowBusy = false; }); };
const scannerBrief = () => (scanner ? { at: scanner.at, hits: scanner.hits, n: scanner.rows.length, evidence: { n: scanner.evidence.n, meanR: scanner.evidence.meanR, t: scanner.evidence.t, qualified: scanner.evidence.qualified } } : null);
async function eurusd() {
  if (Date.now() - eurAt < 600000) return EURUSD;
  try { const d = await D.fetchJSON("https://data-api.binance.vision/api/v3/ticker/price?symbol=EURUSDT", { retries: 1 }); if (+d.price > 0.5 && +d.price < 2) { EURUSD = +d.price; eurAt = Date.now(); } } catch (e) { /* alter Wert */ }
  return EURUSD;
}

// ───────────── Evidenz (Lab-Ergebnisse im Repository + täglicher Research-Lauf) ─────────────
let research = readJson(path.join(DATA, "research.json"), null);
function evidenceFor(market, tf) {
  const out = {}, res = readJson(path.join(ROOT, "research/results.json"), { results: [] }), reg = readJson(path.join(ROOT, "strategies/registry.json"), { strategies: [] });
  for (const r of res.results) {
    if (r.market !== market || r.tf !== tf) continue;
    const st = reg.strategies.find((x) => x.id === r.strategy), dep = st && st.deployments ? st.deployments[`${market}|${tf}`] : null;
    out[r.strategy] = { expR: r.oos.expR, n: r.oos.trades, sd: r.oos.sdR, pMeanLE0: r.monteCarlo ? r.monteCarlo.pMeanLE0 : NaN, x2: r.costSensitivity && r.costSensitivity[2] ? r.costSensitivity[2].expR : NaN,
      regimeExp: r.regime, mddP95: r.monteCarlo ? r.monteCarlo.maxDD_p95 : NaN, status: dep ? dep.status : null, source: "Strategy Lab (Repository)" };
  }
  // jüngere Research-Ergebnisse vom Server ergänzen die Zahlen (der Freigabestatus bleibt bei der Registry)
  if (research && research.results) for (const r of research.results) if (r.market === market && r.tf === tf && out[r.strategy]) Object.assign(out[r.strategy], { expR: r.expR, n: r.n, sd: r.sd, pMeanLE0: r.pMeanLE0, x2: r.x2, source: `Research-Bot ${research.at}` });
  return out;
}

// ───────────── Schleife ─────────────
let busy = false, cycles = 0;
const migrating = (b) => !!(b.s.market && b.s.market !== b.cfg.market && b.s.acct.positions.length);
async function cycle() {
  if (busy) return; busy = true;
  const t0 = Date.now();
  try {
    const fx = await eurusd();
    const need = new Set([...bots.values()].map((b) => (migrating(b) ? `${b.s.market}|${b.s.tf}` : `${b.cfg.market}|${b.cfg.tf}`)).concat(microCfgs().map((b) => `${b.market}|60`)));
    for (const k of need) { const [m, tf] = k.split("|"); await feed(m, +tf); }
    for (const b of bots.values()) {
      const { s } = b, mig = migrating(b), cfg = mig ? Object.assign({}, b.cfg, { market: s.market, tf: s.tf }) : b.cfg; // Marktwechsel: alte Position erst auf dem alten Markt schließen
      const m = D.MARKETS[cfg.market], tf = cfg.tf, f = feeds.get(`${cfg.market}|${tf}`), now = nowS();
      if (!f || !f.bars) { // ohne Daten kein Handel; Meldung nur bei Änderung oder alle 10 min (kein Journal-Spam)
        const msg = "keine Daten: " + (f && f.error); if (b.noData !== msg || now - (b.noDataT || 0) >= 600) { MM.note(s, now, "DATA CHECK", msg, "bad"); b.noData = msg; b.noDataT = now; b.dirty = true; }
        b.robot = MM.robotState(s, now); b.data = { status: "NO DATA", reasons: [String(f && f.error)], ageS: null, source: srcLabel(cfg.market, f ? f.source : "binance") };
        if (b.dirty) { writeAtomic(b.file, MM.serialize(b.s)); b.dirty = false; } continue;
      }
      b.noData = null;
      // eToro und PAXG-Übergang: 24/7 – Handelszeiten ergeben sich aus den gelieferten Kerzen (auch Wochenende)
      const etoro = f.source === "etoro" || f.source === "paxg", gold = !!m.goldHours && !etoro;
      const closed = f.bars.filter((x) => x.time + tf <= now && (!gold || TOI.sessionBar(x.time, tf)));
      const fresh = closed.length > 0 && now - (closed[closed.length - 1].time + tf) < 3 * tf;
      const forming = f.bars[f.bars.length - 1], lastC = closed[closed.length - 1];
      // eToro liefert evtl. keine laufende Kerze: dann gilt der Schluss der gerade geschlossenen Kerze (≤ 60 s alt) als aktueller Kurs
      const price = forming && forming.time + tf > now ? forming.close : etoro && lastC && now - (lastC.time + tf) <= 60 ? lastC.close : NaN;
      const valid = D.validateBars(closed.slice(-1000), tf, gold ? (t, x) => TOI.sessionBar(t, x) : etoro ? () => false : null);
      const ds = D.dataStatus({ now: Date.now(), lastRestMs: f.restMs, lastTickMs: f.restMs, validation: valid, streamState: "open", online: true, lastError: f.error, marketOpen: etoro ? fresh : !gold || TOI.goldOpen(now) });
      const gate = D.signalsAllowed(ds, tf);
      const mk = CFG.markets[cfg.market] || {};
      const ctx = { now, bars: closed.slice(-900), histBars: closed, price, dataGate: { ok: gate.ok, reason: gate.reason || "", status: ds.status }, eurusd: fx, evidence: evidenceFor(cfg.market, tf),
        cost: mk.cost, killSwitch: worker.killSwitch, goldHours: gold, minNetR: 3, beR: cfg.beR || 0, stepR: cfg.stepR !== false && CFG.stepR !== false,
        limits: Object.assign({ riskPct: s.riskPct, maxRiskPct: 3, minRR: 2.999, maxLeverage: mk.maxLeverage || 1, maxExposurePct: (mk.maxLeverage || 1) * 100, isolatedMargin: true, maxPositions: cfg.maxPositions || 1, maxOpenRiskPct: cfg.maxOpenRiskPct || 3, maxTradesPerDay: cfg.maxTradesPerDay || 6 },
          cfg.stakeEur ? { stakeEur: cfg.stakeEur, levMin: cfg.levMin || 20, levMax: Math.min(cfg.levMax || 100, mk.maxLeverage || 100), maxLeverage: Math.min(cfg.levMax || 100, mk.maxLeverage || 100), maxExposurePct: 100000 } : {},
          cfg.cooldownMin !== undefined ? { cooldownMin: cfg.cooldownMin } : {}, cfg.maxConsecLosses ? { maxConsecLosses: cfg.maxConsecLosses } : {}) };
      const lastClosed = closed.length ? closed[closed.length - 1].time : null, before = s.acct.closed.length, hadN = s.acct.positions.length;
      ctx.flat = dayEnd(cfg.market, now, etoro, fresh) || (worker.killSwitch && !!worker.killReason) || mig; // Demokonto-Grenze bzw. Marktwechsel: schließen
      const wait = waitReason(b); if (wait) ctx.noEntry = wait;
      const opp = opposing(b); if (opp && opp.both) ctx.noEntry = ctx.noEntry || opp.reason; else if (opp) ctx.blockDir = opp;
      if (cfg.longOnly && !ctx.blockDir) ctx.blockDir = { dir: -1, reason: "nur Long (Vorgabe: nur einsteigen, wenn es belegt nach oben geht)" };
      if (ctx.flat && s.acct.positions.length && Number.isFinite(price)) { MM.onTick(s, ctx); b.dirty = true; }
      if (isGen2(s.only[0]) && lastClosed !== s.lastBar) { try { const g = await flow.ensure(cfg.market, tf, closed); if (!g) ctx.noEntry = ctx.noEntry || "Order-Flow-Vorhersage für diese Kerze noch nicht bereit (Stellvertreter-Daten fehlen)"; } catch (e) { ctx.noEntry = ctx.noEntry || "Order Flow: " + (e.message || e); } }
      if (closed.length >= 250 && lastClosed !== s.lastBar) { MM.onBar(s, ctx); b.dirty = true; }
      else if (s.acct.positions.length && Number.isFinite(price)) { MM.onTick(s, ctx); b.dirty = true; }
      for (const t of s.acct.closed.slice(before)) log(`${cfg.id}: Trade #${t.seq} ${t.reason} ${t.r.toFixed(2)} R ${t.pnlEur.toFixed(2)} €`);
      if (s.acct.positions.length > hadN) { const np = s.acct.positions[s.acct.positions.length - 1]; log(`${cfg.id}: eröffnet #${np.seq} ${np.dir === 1 ? "Long" : "Short"} @ ${np.entry} (${s.acct.positions.length} offen)`); }
      if (mig && !s.acct.positions.length) { MM.note(s, now, "CONTROL", `Marktwechsel ${s.market} → ${b.cfg.market} nach Schließen der Position`, "warn"); s.market = b.cfg.market; s.tf = b.cfg.tf; s.lastBar = null; s.learn.histCache = {}; b.dirty = true; }
      if (applyReset(b, now)) { b.dirty = true; log(`${cfg.id}: Reset ${cfg.resetRev} ausgeführt`); }
      const esc = escalate(b, now); if (esc) { b.dirty = true; log(`${cfg.id}: Eskalation → ${esc}`); }
      b.robot = MM.robotState(b.s, now); b.data = { status: ds.status, reasons: ds.reasons, ageS: ds.ageS, source: srcLabel(cfg.market, f.source) };
      if (b.dirty) { writeAtomic(b.file, MM.serialize(b.s)); b.dirty = false; }
    }
    try { await micro.tick({ feed: (m) => feeds.get(`${m}|60`), flat: microFlat, killSwitch: worker.killSwitch }); } catch (e) { log("Micro Fehler", e); }
    try { await swing.tick(); } catch (e) { log("Swing Fehler", e); }
    flowTick();
    try { await demoSync(); } catch (e) { log("eToro-Demo Fehler", e); }
    try { await collect(); } catch (e) { log("Sammler Fehler", e); }
    worker.lastCycle = nowS(); worker.cycleMs = Date.now() - t0; cycles++;
    if (EXPORT) writeAtomic(path.join(DATA, "overview.json"), overview());
    if (cycles % 20 === 1) writeAtomic(path.join(DATA, "worker.json"), worker);
  } catch (e) { worker.errors.push({ t: nowS(), msg: String(e.stack || e).slice(0, 400) }); worker.errors = worker.errors.slice(-20); log("Fehler", e); }
  finally { busy = false; }
}

// ───────────── Daytrading: Tagesende ─────────────
// Gold (PAXG, Handelszeiten des Gold-Markts): 15 min vor der täglichen bzw. Wochenend-Pause flat, keine neuen Einstiege.
// Krypto (24/7): ab 23:45 UTC flat bis Tageswechsel.
// eToro-Quelle (GOLD Non Expiry, 24/7): gehandelt wird, solange eToro frische Kerzen liefert – keine festen Gold-Pausen.
// Bleiben die Kerzen aus (Pause/Störung), werden offene Positionen geschlossen und keine neuen eröffnet.
const weekendWindow = (t) => { const d = new Date(t * 1000), wd = d.getUTCDay(), h = d.getUTCHours(); return wd === 6 || (wd === 5 && h >= 21) || (wd === 0 && h < 23); };
/** Tagesende. Mit CFG.dayTrade (nur Daytrading): Gold-Pause wie im Backtest (Lab.dayFlat, 21:30–23:00 UTC) – Positionen schließen, keine Einstiege. */
function dayEnd(market, now, etoro, fresh) {
  if (etoro) return !fresh || (CFG.dayTrade === true && Lab.dayFlatFor(D.MARKETS[market])(now));
  if (D.MARKETS[market].goldHours) return !TOI.goldOpen(now) || !TOI.goldOpen(now + 900);
  const d = new Date(now * 1000); return d.getUTCHours() === 23 && d.getUTCMinutes() >= 45;
}

/** Ein gemeinsames Konto (Vorgabe 13.12.): Bots handeln nicht gegeneinander. Hält irgendein Bot eine Position im selben Markt,
 *  sind Einstiege in die GEGENrichtung für alle Bots gesperrt (gleiche Richtung bleibt erlaubt). CFG.oneAccount schaltet es ein. */
function opposing(b) {
  if (CFG.oneAccount !== true) return null;
  const open = [...bots.values()].filter((x) => x !== b && x.cfg.market === b.cfg.market).flatMap((x) => x.s.acct.positions.map((p) => ({ dir: p.dir, bot: x.cfg.name })));
  for (const own of b.s.acct.positions) open.push({ dir: own.dir, bot: b.cfg.name });
  const dirs = new Set(open.map((p) => p.dir)); if (!dirs.size) return null;
  const who = [...new Set(open.map((p) => p.bot))].join(", ");
  if (dirs.size > 1) return { dir: 0, both: true, reason: `gemeinsames Konto: Long und Short offen (${who}) – keine neuen Einstiege, bis eine Seite geschlossen ist` };
  const d = [...dirs][0];
  return { dir: -d, reason: `gemeinsames Konto: ${who} ${d === 1 ? "long" : "short"} in ${b.cfg.market} – keine Gegenposition` };
}

/** requireQualified: Bot handelt erst, wenn das Research (wie live: Daytrading, R-Stufen, Kosten) seine aktuelle Strategie qualifiziert. */
function waitReason(b) {
  if (!b.cfg.requireQualified) return null;
  const rr = research && research.bots && research.bots[b.cfg.id], row = rankFor(b, rr).find((r) => r.strategy === b.s.only[0]);
  if (row && row.qualified) return null;
  return `Wartet auf Beleg: ${b.s.only[0]} ${row ? "besteht den Research-Test nicht (" + (row.failed || []).join(", ") + ")" : "noch nicht vom Research geprüft"} – keine neuen Einstiege`;
}

// ───────────── Research: Strategie-Suche je Bot (eigener Prozess, alle 6 h) ─────────────
let researchBusy = false;
function researchSpawn() {
  if (researchBusy) return; researchBusy = true;
  const out = path.join(DATA, "research.json"), cfgFile = process.env.TOI_BOTS || path.join(ROOT, "server/bots.json");
  const child = require("child_process").fork(path.join(ROOT, "server/research.js"), [cfgFile, out, DATA], { stdio: "inherit" });
  log("Research gestartet (eigener Prozess)");
  child.on("exit", (code) => { researchBusy = false; if (code !== 0) { log("Research-Fehler, Code", code); return; } research = readJson(out, research); applyResearch(nowS()); log("Research fertig:", research.at); });
}
/** Ergebnis übernehmen: Dauerbetrieb-Bots wechseln zur besten qualifizierten Strategie (nur ohne offene Positionen) und übernehmen die Feineinstellung. */
const fx3 = (x) => (Number.isFinite(x) ? x.toFixed(3) : "—");
function applyResearch(now) {
  if (!research || !research.bots) return;
  for (const b of bots.values()) {
    const rr = research.bots[b.cfg.id], s = b.s; if (!rr) continue;
    // Zeitrahmen-Wechsel (nur eToro-Märkte mit researchTfs, ohne offene Position, nicht bei fester Strategie): qualifiziert nur ein anderer TF → dorthin
    if (!b.cfg.lockStrategy && b.cfg.mode === "always" && !s.acct.positions.length && !s.esc.killed && !rankFor(b, rr).some((r) => r.qualified)) {
      const from = (tfOverride[b.cfg.id] && tfOverride[b.cfg.id].from) || b.cfg.tf; // konfigurierter Zeitrahmen (bots.json)
      const alt = rr.ranking.find((r) => r.qualified && r.tf && r.tf !== b.cfg.tf && (CFG.researchTfs || []).concat(from).includes(r.tf));
      if (alt) {
        MM.note(s, now, "STRATEGY SELECTION", `Research: Zeitrahmen ${b.cfg.tf / 60} min → ${alt.tf / 60} min (${alt.strategy} besteht dort den Test: WF ${alt.wfTrades} Trades, ${fx3(alt.wfExpR)} R nach Kosten)`, "ok");
        b.cfg.tf = alt.tf; s.tf = alt.tf; s.lastBar = null; s.learn.histCache = {};
        tfOverride[b.cfg.id] = { tf: alt.tf, from, at: now }; writeAtomic(TF_OVERRIDE_FILE, tfOverride);
      }
    }
    const cur = s.only[0], curRow = rankFor(b, rr).find((r) => r.strategy === cur);
    // keine Doppelbelegung: dieselbe Strategie auf demselben Markt/TF nur in EINEM Bot (sonst doppeltes Risiko auf dasselbe Signal)
    const taken = new Set([...bots.values()].filter((x) => x !== b && x.cfg.market === b.cfg.market && x.cfg.tf === b.cfg.tf).map((x) => x.s.only[0]));
    const best = rankFor(b, rr).find((r) => r.qualified && (r.strategy === cur || !taken.has(r.strategy))) || null;
    if (b.cfg.lockStrategy) { if (b.cfg.params) continue; if (curRow && curRow.params && JSON.stringify(curRow.params) !== JSON.stringify(s.params[cur] || {})) { s.params[cur] = curRow.params; MM.note(s, now, "ADAPTIVE LEARNING", `Research: Feinjustierung ${cur} (Strategie fest) → Parameter ${JSON.stringify(curRow.params)} · WF ${curRow.wfTrades ?? "—"} Trades, ${fx3(curRow.wfExpR)} R nach Kosten`, "info"); } continue; }
    if (best && best.strategy !== cur && b.cfg.mode === "always" && !s.acct.positions.length && !s.esc.killed) {
      if (s.acct.closed.length) archiveRun(s, `Research: Wechsel zu qualifizierter Strategie ${best.strategy}`, now);
      freshAccount(s, CFG.startBalance || 1000); s.only = [best.strategy]; s.esc.strategy = best.strategy; s.esc.level = 0; if (!s.esc.tried.includes(best.strategy)) s.esc.tried.push(best.strategy);
      s.params[best.strategy] = best.params || {};
      MM.note(s, now, "STRATEGY SELECTION", `Research: neue Strategie ${best.strategy} (WF ${best.wfTrades ?? "—"} Trades, ${fx3(best.wfExpR)} R nach Kosten, ×2 Kosten ${fx3(best.x2)} R) · Parameter ${JSON.stringify(best.params || {})}`, "ok");
    } else if (curRow && curRow.params && JSON.stringify(curRow.params) !== JSON.stringify(s.params[cur] || {})) {
      s.params[cur] = curRow.params;
      MM.note(s, now, "ADAPTIVE LEARNING", `Feinnachstellung ${cur}: ${JSON.stringify(curRow.params)} (jüngstes Walk-Forward-Fenster${curRow.qualified ? "" : "; Strategie derzeit nicht qualifiziert: " + curRow.failed.join(", ")})`, "info");
    } else if (!best) {
      const q = rankFor(b, rr).filter((r) => r.qualified), owner = q.length ? [...bots.values()].find((x) => x !== b && x.cfg.market === b.cfg.market && x.cfg.tf === b.cfg.tf && x.s.only[0] === q[0].strategy) : null;
      MM.note(s, now, "STRATEGY SELECTION", owner ? `Research: qualifizierte Strategie ${q[0].strategy} wird bereits von „${owner.cfg.name}“ gehandelt (keine Doppelbelegung) – Dauerbetrieb mit aktueller Strategie ${cur}` : "Research: keine Strategie qualifiziert sich auf diesem Markt/TF nach Kosten – Dauerbetrieb mit aktueller Strategie", "warn");
    }
    b.dirty = true;
  }
}

// ───────────── API ─────────────
function botSummary(b) {
  const s = b.s, p = MM.performance(s), ps = s.acct.positions[0] || null, sid = s.only[0], st = s.learn.ranking.find((r) => r.id === sid) || {};
  const runs = (s.esc && s.esc.runs) || [], archived = runs.reduce((x, r) => x + r.pnl, 0);
  const last = s.acct.closed[s.acct.closed.length - 1];
  const fx = feeds.get(`${b.cfg.market}|${b.cfg.tf}`), px = fx && fx.bars ? fx.bars[fx.bars.length - 1].close : NaN;
  return { id: b.cfg.id, name: b.cfg.name, market: b.cfg.market, instrument: goldViaEtoro(b.cfg.market) ? SRC_LABEL[goldSrc()] : etoroOnly(b.cfg.market) ? `eToro ${D.MARKETS[b.cfg.market].symbol}` : D.MARKETS[b.cfg.market].symbol, tf: b.cfg.tf, strategy: sid, strategyName: (Lab.STRATEGIES[sid] || {}).name, version: (Lab.STRATEGIES[sid] || {}).version, book: s.book,
    run: runs.length + 1, escLevel: s.esc ? s.esc.level : 0, killed: !!(s.esc && s.esc.killed), totalPnl: archived + (s.acct.balance - s.acct.start), runs: runs.map(({ closed, ...r }) => r),
    mode: s.mode, robot: b.robot || "IDLE", riskPct: s.riskPct, evidenceState: st.state || null, evidenceReason: st.stateReason || null, evidence: { e: st.eHist, n: st.nHist, src: st.src },
    balance: s.acct.balance, start: s.acct.start, pnl: p.pnl, pnlPct: p.pnlPct, trades: p.trades, wins: p.wins, losses: p.losses, ddPct: p.ddPct, fees: p.fees, w: p.windows.all,
    pos: ps ? { seq: ps.seq, dir: ps.dir, entry: ps.entry, sl: ps.sl, stop: ps.stop, targets: ps.targets.map((t) => t.price), fillTime: ps.fillTime, riskEur: ps.riskEur, units: ps.units, unrealR: Number.isFinite(px) ? ps.realized + ps.left * ps.dir * (px - ps.entry) / ps.risk - ps.costR : null } : null,
    stake: b.cfg.stakeEur ? { eur: b.cfg.stakeEur, levMin: b.cfg.levMin || 20, levMax: b.cfg.levMax || 100 } : null,
    positions: s.acct.positions.map((q) => ({ seq: q.seq, dir: q.dir, entry: q.entry, sl: q.sl, stop: q.stop, stepK: q.stepK || 0, fillTime: q.fillTime, signalTime: q.signalTime, strategy: q.strategy, strategyName: q.strategyName, tag: q.tag || null, draw: q.draw || null, regime: q.regime || null, pattern: q.pattern || null, targets: q.targets.map((t) => t.price), riskEur: q.riskEur, lev: q.lev || null, margin: q.margin || null, unrealR: Number.isFinite(px) ? q.realized + q.left * q.dir * (px - q.entry) / q.risk - q.costR : null })),
    openRiskEur: s.acct.positions.reduce((x, q) => x + q.riskEur, 0), params: s.params[sid] || null,
    research: research && research.bots && research.bots[b.cfg.id] ? { at: research.at, best: research.bots[b.cfg.id].best, ranking: research.bots[b.cfg.id].ranking.map(({ params, ...r }) => r) } : null,
    decision: s.decision ? { t: s.decision.t, trade: s.decision.trade, reasons: s.decision.reasons.slice(0, 3) } : null,
    lastTrade: last ? { seq: last.seq, r: last.r, pnlEur: last.pnlEur, reason: last.reason, exitTime: last.exitTime, result: last.analysis ? last.analysis.result : null, learning: last.analysis ? last.analysis.learnings.slice(0, 2) : [] } : null,
    data: b.data || null, curve: p.curve.slice(-120) };
}
function overview() {
  return { version: VERSION, now: nowS(), lastCycle: worker.lastCycle, killSwitch: worker.killSwitch, eurusd: EURUSD, host: process.env.TOI_HOST || "server", runEndsAt: RUN_SECONDS ? worker.startedAt + RUN_SECONDS : null,
    research: research && research.bots ? { at: research.at, datasets: research.datasets, best: Object.fromEntries(Object.entries(research.bots).map(([k, v]) => [k, v.best ? { strategy: v.best.strategy, wfTrades: v.best.wfTrades, wfExpR: v.best.wfExpR, x2: v.best.x2 } : null])) } : null, markets: CFG.markets, bots: [...bots.values()].map(botSummary), scanner: scannerBrief(), micro: micro.dashboard().bots.map(({ journal, trades, ...x }) => x), swing: swing.dashboard().bots.map((x) => ({ id: x.id, name: x.name, horizon: x.horizon, horizonName: x.horizonName, tfs: x.tfs, mode: x.mode, exec: x.exec, konto: x.konto, positions: x.positions, performance: { all: x.performance.all }, noTrade: { last24: x.noTrade.last24.slice(0, 3) }, research: x.research ? { at: x.research.at, count: x.research.count } : null })), flow: flowMarkets().map(([m, tf]) => flow.brief(m, tf)).filter(Boolean), etoroDemo: CFG.etoroDemo === true || Object.keys(demo.state.map).length ? Object.assign({ on: CFG.etoroDemo === true }, demo.summary()) : null, errors: worker.errors.slice(-5) };
}
function send(res, code, obj, origin) {
  const h = { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" };
  if (origin && (ORIGINS.includes(origin) || ORIGINS.includes("*"))) Object.assign(h, { "Access-Control-Allow-Origin": origin, "Vary": "Origin", "Access-Control-Allow-Headers": "Authorization, Content-Type", "Access-Control-Allow-Methods": "GET, POST, OPTIONS" });
  res.writeHead(code, h); res.end(obj === null ? "" : JSON.stringify(obj));
}
const authOk = (req) => { const a = String(req.headers.authorization || ""); if (!TOKEN || !a.startsWith("Bearer ")) return false; const x = Buffer.from(a.slice(7)), y = Buffer.from(TOKEN); return x.length === y.length && crypto.timingSafeEqual(x, y); };
const server = http.createServer((req, res) => {
  const origin = req.headers.origin, url = new URL(req.url, "http://x"), p = url.pathname;
  if (req.method === "OPTIONS") return send(res, 204, null, origin);
  if (req.method === "GET" && p === "/api/health") return send(res, 200, { ok: true, version: VERSION, startedAt: worker.startedAt, lastCycle: worker.lastCycle, cycleMs: worker.cycleMs, bots: bots.size }, origin);
  if (req.method === "GET" && p === "/api/etoro") return send(res, 200, { enabled: ET.enabled(), base: ET.BASE, instrumentId: ET.state.instrumentId, instrument: ET.state.instrument, lastOk: ET.state.lastOk, lastError: ET.state.lastError, lastShape: ET.state.lastShape, calls: ET.state.calls, keybox, demo: demo.summary(), mode: !goldViaEtoro("GOLD") ? "Binance" : ET.enabled() ? "eToro" : "PAXG-Übergang (keine eToro-Schlüssel)", retryAt: etoroRetryAt || null, feeds: [...feeds.entries()].map(([k, f]) => ({ key: k, source: f.source, bars: f.bars ? f.bars.length : 0, last: f.bars && f.bars.length ? f.bars[f.bars.length - 1] : null, error: f.error })) }, origin); // keine Schlüssel
  if (req.method === "GET" && p === "/api/flow") { // MEGAMIND v2: Order-Flow-Analyse je eToro-Markt (Stellvertreter-Daten, Preise auf eToro umgerechnet)
    const q = url.searchParams, market = q.get("market") || "GOLD", tf = +q.get("tf") || 3600, f = feeds.get(`${market}|${tf}`);
    const closedB = f && f.bars ? f.bars.filter((x) => x.time + tf <= nowS()) : [];
    try { return send(res, 200, flow.analysis(market, tf, closedB), origin); } catch (e) { return send(res, 500, { error: String(e.message || e) }, origin); }
  }
  if (req.method === "GET" && p === "/api/swing/symbols") { // Auflösung der eToro-Instrumente der Multi-Markt-Bots (keine Schlüssel, nur IDs)
    if (!ET.enabled()) return send(res, 503, { error: "keine eToro-Schlüssel auf dem Server" }, origin);
    Promise.all(Object.keys(SW.MARKETS).map(async (k) => [k, (await swResolve(k)) || { error: swSym[k + "!"] || "nicht gefunden" }])).then((r) => send(res, 200, Object.fromEntries(r), origin)).catch((e) => send(res, 502, { error: String(e.message || e) }, origin));
    return;
  }
  if (req.method === "GET" && p === "/api/swing") return send(res, 200, swing.dashboard(), origin); // MEGAMIND Multi-Markt: Konten, Positionen, Entscheidungen, Prüfung
  if (req.method === "GET" && p === "/api/swing-research") { const r = readJson(path.join(DATA, "swing-research.json"), null); return r ? send(res, 200, r, origin) : send(res, 404, { error: "noch kein Research-Lauf" }, origin); }
  const smm = p.match(/^\/api\/swing\/([a-z0-9-]+)$/);
  if (req.method === "GET" && smm && smm[1] !== "symbols") { const st = swing.state(smm[1]); if (!st) return send(res, 404, { error: "unbekannt" }, origin); return send(res, 200, { journal: st.journal.slice(-400), trades: st.acct.closed.slice(-300) }, origin); }
  if (req.method === "GET" && p === "/api/micro") return send(res, 200, micro.dashboard(), origin);
  if (req.method === "GET" && p === "/api/micro-research") { const r = readJson(path.join(DATA, "micro-research.json"), null); if (!r) return send(res, 404, { error: "noch kein Research-Lauf" }, origin); const o = JSON.parse(JSON.stringify(r)); for (const m of Object.values(o.markets || {})) if (m.model) delete m.model.state; return send(res, 200, o, origin); } // vollständiges Research (ohne Modellzustand) – Vergleich alt ↔ neu, Ziel-Profil, Frequenz, Pausen-Test // MEGAMIND Micro-Profit-Capture: Konto, Markt, Signal, Performance, Learning
  const mm = p.match(/^\/api\/micro\/([a-z0-9-]+)$/);
  if (req.method === "GET" && mm) { const st = micro.state(mm[1]); if (!st) return send(res, 404, { error: "unbekannt" }, origin); return send(res, 200, { summary: micro.summary(mm[1]), journal: st.journal.slice(-400), trades: st.acct.closed.slice(-300), shadow: st.shadow.done.slice(-300), runs: st.runs || [] }, origin); }
  if (req.method === "GET" && p === "/api/scanner") return send(res, 200, scanner || { rows: [], hits: [], evidence: null, note: ET.enabled() ? "erster Scan läuft" : "keine eToro-Schlüssel" }, origin);
  if (req.method === "GET" && p === "/api/bars") { // Kerzen genau aus der Quelle, mit der die Bots rechnen (Website-Charts); Gold = eToro
    const q = new URL(req.url, "http://x").searchParams, market = q.get("market"), tf = +q.get("tf"), n = Math.max(1, Math.min(1000, +q.get("n") || 300));
    const f = feeds.get(`${market}|${tf}`);
    if (f && f.bars) return send(res, 200, { source: srcLabel(market, f.source), error: f.error, bars: f.bars.slice(-n) }, origin);
    // Zeiteinheit/Markt ohne Bot (z. B. 1h/4h/1D, BTC, ETH für den Chart): auf Abruf, 15 s zwischengespeichert.
    // Mit eToro-Schlüsseln: GOLD/BTC/ETH von eToro; ohne: Gold = PAXG-Übergang, BTC/ETH = Binance (jeweils gekennzeichnet).
    if (ETORO_SYM[market]) {
      if (etoroOnly(market) && !ET.enabled()) return send(res, 503, { error: "keine eToro-Schlüssel auf dem Server" }, origin);
      const src = ET.enabled() ? "etoro" : market === "GOLD" ? "paxg" : "binance";
      if (src === "etoro" && !ET.INTERVAL[tf]) return send(res, 400, { error: `Zeiteinheit ${tf} s bei eToro nicht verfügbar` }, origin);
      const ck = market + "|" + src + "|" + tf, c = chartCache.get(ck);
      const load = () => (src === "etoro" ? (SW.MARKETS[market] ? swResolve(market) : Promise.resolve()).then(() => ET.candles(tf, 1000, undefined, ETORO_SYM[market])) : D.binance(D.MARKETS[market]).history(tf, 1000));
      const fresh = c && Date.now() - c.at < 15000 ? Promise.resolve(c.bars) : load().then((b) => { chartCache.set(ck, { at: Date.now(), bars: b }); return b; });
      const label = src === "etoro" ? (market === "GOLD" ? SRC_LABEL.etoro : `eToro ${D.MARKETS[market] && D.MARKETS[market].etoro ? D.MARKETS[market].name : ETORO_SYM[market]}`) : srcLabel(market, src);
      fresh.then((b) => send(res, 200, { source: label, error: null, bars: b.slice(-n) }, origin)).catch((e) => send(res, 502, { error: String(e.message || e) }, origin));
      return;
    }
    return send(res, 404, { error: f && f.error ? f.error : "keine Daten für diesen Markt/Zeitrahmen" }, origin);
  }
  if (req.method === "GET" && p === "/api/overview") return send(res, 200, overview(), origin);
  if (req.method === "GET" && p === "/api/trades") { // alle Trades aller Bots (Startseite: Kurve, Kennzahlen, Historie)
    const lim = Math.min(2000, +(url.searchParams.get("limit") || 800)), rows = [];
    for (const b of bots.values()) {
      const s = b.s, sym = D.MARKETS[b.cfg.market].symbol, base = { bot: b.cfg.id, botName: b.cfg.name, market: b.cfg.market, symbol: sym, tf: b.cfg.tf };
      const pick = (x, run, open) => Object.assign({}, base, { run, open, seq: x.seq, dir: x.dir, strategy: x.strategy, fillTime: x.fillTime, entry: x.entry, sl: open ? x.sl : x.stop,
        target: open ? (x.targets.length ? x.targets[x.targets.length - 1].price : null) : x.target ?? null, exitTime: open ? null : x.exitTime, exitPrice: open ? null : x.exitPrice,
        r: open ? null : x.r, pnlEur: open ? null : x.pnlEur, costEur: open ? null : x.costEur, reason: open ? "offen" : x.reason, lev: x.lev || null, margin: x.margin || null, riskEur: x.riskEur });
      const runs = (s.esc && s.esc.runs) || [];
      runs.forEach((r) => (r.closed || []).forEach((x) => rows.push(pick(x, r.n, false))));
      s.acct.closed.forEach((x) => rows.push(pick(x, runs.length + 1, false)));
      s.acct.positions.forEach((x) => rows.push(pick(x, runs.length + 1, true)));
    }
    rows.sort((a, b2) => (b2.exitTime || b2.fillTime) - (a.exitTime || a.fillTime));
    return send(res, 200, { now: nowS(), bots: [...bots.values()].map((b) => ({ id: b.cfg.id, name: b.cfg.name, market: b.cfg.market, start: b.s.acct.start, balance: b.s.acct.balance, run: ((b.s.esc && b.s.esc.runs) || []).length + 1, since: b.s.acct.closed.length ? b.s.acct.closed[0].fillTime : null })), trades: rows.slice(0, lim) }, origin);
  }
  const mb = p.match(/^\/api\/bot\/([a-z0-9-]+)$/);
  if (req.method === "GET" && mb) { const b = bots.get(mb[1]); if (!b) return send(res, 404, { error: "unbekannt" }, origin);
    const s = JSON.parse(MM.serialize(b.s)); s.log = s.log.slice(-200); s.learn.hyps = s.learn.hyps.slice(-80); s.journal = (s.journal || []).slice(-1500); return send(res, 200, { summary: botSummary(b), state: s }, origin); }
  if (req.method === "POST" && p === "/api/control") {
    if (!authOk(req)) return send(res, 401, { error: "Token fehlt oder falsch" }, origin);
    let body = ""; req.on("data", (c) => { body += c; if (body.length > 4096) req.destroy(); });
    req.on("end", () => {
      let q; try { q = JSON.parse(body || "{}"); } catch (e) { return send(res, 400, { error: "JSON" }, origin); }
      if (swing.bots.has(q.bot)) return swing.control(q.bot, q.cmd) ? send(res, 200, { ok: true }, origin) : send(res, 400, { error: "Befehl unbekannt (START, PAUSE, RESUME, STOP, EXIT, RESET)" }, origin);
      if (micro.bots.has(q.bot)) return micro.control(q.bot, q.cmd) ? send(res, 200, { ok: true }, origin) : send(res, 400, { error: "Befehl unbekannt (START, PAUSE, RESUME, STOP, EXIT, RESET)" }, origin);
      const targets = q.bot === "all" ? [...bots.values()] : [bots.get(q.bot)].filter(Boolean);
      if (q.cmd === "KILL" || q.cmd === "UNKILL") { worker.killSwitch = q.cmd === "KILL"; if (!worker.killSwitch) worker.killReason = null; writeAtomic(path.join(DATA, "worker.json"), worker); log("Kill-Switch", worker.killSwitch); return send(res, 200, { ok: true, killSwitch: worker.killSwitch }, origin); }
      if (!targets.length) return send(res, 404, { error: "Bot unbekannt" }, origin);
      for (const b of targets) {
        if (q.cmd === "RISK") { const r = Math.min(3, Math.max(0.1, +q.riskPct || 1)); b.s.riskPct = r; MM.note(b.s, nowS(), "CONTROL", `Risiko je Trade auf ${r} % gesetzt (Verlust am SL)`, "info"); }
        else if (["START", "PAUSE", "RESUME", "STOP", "EXIT"].includes(q.cmd)) {
          const f = feeds.get(`${b.cfg.market}|${b.cfg.tf}`), price = f && f.bars ? f.bars[f.bars.length - 1].close : NaN;
          MM.control(b.s, q.cmd, { now: nowS(), price, seq: q.seq === undefined ? NaN : +q.seq, cost: (CFG.markets[b.cfg.market] || {}).cost, evidence: evidenceFor(b.cfg.market, b.cfg.tf) });
        } else return send(res, 400, { error: "Befehl unbekannt" }, origin);
        writeAtomic(b.file, MM.serialize(b.s));
      }
      return send(res, 200, { ok: true }, origin);
    });
    return;
  }
  send(res, 404, { error: "nicht gefunden" }, origin);
});

if (require.main === module) {
  try { const kb = KB.init(DATA); keybox = { fp: kb.fp, pub: kb.pub, ...KB.load(kb, path.join(ROOT, "server/etoro-keys.sealed.json")) }; if (keybox.loaded.length) log(`eToro-Schlüssel aus versiegelter Datei geladen (${keybox.loaded.join(", ")})`); if (keybox.error) log(keybox.error); }
  catch (e) { keybox = { error: "keybox: " + (e.message || e) }; log(keybox.error); }
  if (PORT > 0) server.listen(PORT, "127.0.0.1", () => log(`TOI-Worker ${VERSION} · ${bots.size} Bots · API http://127.0.0.1:${PORT} · Daten ${DATA}${TOKEN ? "" : " · WARNUNG: kein TOI_TOKEN – Steuerung gesperrt"}`));
  else log(`TOI-Worker ${VERSION} · ${bots.size} Bots · ohne API (Export nach ${DATA}/overview.json)${RUN_SECONDS ? ` · Laufzeit ${RUN_SECONDS} s` : ""}`);
  cycle(); setInterval(cycle, TICK_MS);
  setTimeout(() => { scanCycle(); setInterval(scanCycle, 15 * 60000); }, 60000); // Ausbruch-Scanner Aktien alle 15 min
  const lastR = research && research.at ? Date.parse(research.at) : 0, EVERY = 6 * 3600000;
  if (!research || !research.bots) research = null; // altes Format verwerfen
  else applyResearch(nowS()); // vorhandenes Ergebnis sofort übernehmen (Strategie/Feineinstellung)
  // Konfiguration geändert (anderer Markt je Bot) → altes Ergebnis passt nicht mehr: neuer Lauf nach 3 min
  const stale = !research || !research.bots || [...bots.values()].some((b) => { const rr = research.bots[b.cfg.id]; return !rr || (rr.market && rr.market !== b.cfg.market); });
  setTimeout(() => { researchSpawn(); setInterval(researchSpawn, EVERY); }, stale || Date.now() - lastR > EVERY ? 180000 : EVERY - (Date.now() - lastR));
  const mr = readJson(path.join(DATA, "micro-research.json"), null), MR_EVERY = 12 * 3600000, mrAge = mr && mr.at && mr.version === require(path.join(ROOT, "server/micro-research.js")).VERSION ? Date.now() - Date.parse(mr.at) : Infinity; // neue Research-Version → sofort neu rechnen
  setTimeout(() => { microResearchSpawn(); setInterval(microResearchSpawn, MR_EVERY); }, mrAge > MR_EVERY ? 300000 : MR_EVERY - mrAge);
  const sr = readJson(path.join(DATA, "swing-research.json"), null), SR_EVERY = 12 * 3600000, srAge = sr && sr.at && sr.version === SWR.VERSION ? Date.now() - Date.parse(sr.at) : Infinity;
  setTimeout(() => { swingResearchSpawn(); setInterval(swingResearchSpawn, SR_EVERY); }, srAge > SR_EVERY ? 240000 : SR_EVERY - srAge);
  const stop = () => { try { flow.save(); micro.save(); swing.save(); } catch (e) { /* */ } for (const b of bots.values()) writeAtomic(b.file, MM.serialize(b.s)); writeAtomic(path.join(DATA, "worker.json"), worker); if (EXPORT) writeAtomic(path.join(DATA, "overview.json"), overview()); log("beendet – Zustand gespeichert"); process.exit(0); };
  process.on("SIGTERM", stop); process.on("SIGINT", stop);
  if (RUN_SECONDS > 0) setTimeout(() => { const wait = () => (busy ? setTimeout(wait, 500) : stop()); wait(); }, RUN_SECONDS * 1000);
}
module.exports = { swing, micro, microFlat, demoPapers, opposing, waitReason, weekendWindow, feed, feeds, cycle, botSummary, bots, server, worker, evidenceFor, escalate, applyReset, failureOf, dayEnd, applyResearch, setResearch: (r) => { research = r; } };
