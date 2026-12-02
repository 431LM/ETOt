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

// ───────────── Zustand ─────────────
const worker = readJson(path.join(DATA, "worker.json"), { killSwitch: false, startedAt: null, created: nowS() });
worker.startedAt = nowS(); worker.version = VERSION; worker.errors = [];
const bots = new Map();
for (const b of CFG.bots.filter((x) => x.role !== "research")) {
  const file = path.join(DATA, `bot-${b.id}.json`);
  let s = null; try { s = MM.restore(fs.readFileSync(file, "utf8"), nowS()); } catch (e) { s = null; }
  if (!s) { s = MM.newState({ market: b.market, tf: b.tf, balance: CFG.startBalance || 1000, now: nowS() }); MM.control(s, "START", { now: nowS() }); }
  // Konfiguration ist maßgeblich (Strategie, TF, Markt) – bei Änderung Historie behalten, Hinweis loggen
  s.esc = s.esc || { level: 0, runs: [], tried: [], killed: false };
  // eine durch Eskalation gewählte Strategie hat Vorrang, solange sie zu den Kandidaten des Bots gehört
  const cand = [b.strategy].concat(b.candidates || []);
  const cur = s.esc.strategy && cand.includes(s.esc.strategy) ? s.esc.strategy : b.strategy;
  if (s.only && s.only[0] !== cur) s.log.push({ t: nowS(), step: "CONTROL", msg: `Strategie gewechselt: ${s.only[0]} → ${cur} (Historie bleibt erhalten)`, level: "warn" });
  if (!s.esc.tried.includes(cur)) s.esc.tried.push(cur);
  Object.assign(s, { botId: b.id, botName: b.name, only: [cur], book: b.mode === "always" ? "ALWAYS" : "EVIDENCE", market: b.market, tf: b.tf, riskPct: Math.min(3, Math.max(0.1, s.riskPct || b.riskPct || 1)) });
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
  const s = b.s, a = s.acct; if (a.pos || s.mode === "STOPPED") return null;
  const lim = b.cfg.failDdPct || 10, dd = a.peak > 0 ? (a.peak - a.balance) / a.peak * 100 : 0;
  if (dd >= lim) return `Drawdown ${dd.toFixed(1)} % ≥ ${lim} % im laufenden Lauf`;
  const st = s.learn.states[s.only[0]];
  if (st && st.state === "PAUSED" && /NACHHALTIGE VERSCHLECHTERUNG/.test(st.reason || "")) return "Lern-Engine: " + st.reason;
  return null;
}
function archiveRun(s, reason, now) {
  const a = s.acct, p = MM.performance(s);
  s.esc.runs.push({ n: s.esc.runs.length + 1, strategy: s.only[0], from: a.closed.length ? a.closed[0].fillTime : s.created, to: now, start: a.start, end: a.balance, pnl: a.balance - a.start,
    trades: a.closed.length, wins: p.wins, losses: p.losses, expR: p.windows.all.mean, reason, closed: a.closed });
}
function freshAccount(s, start) { s.acct = { start, balance: start, peak: start, pos: null, closed: [], seq: 0 }; s.lastBar = null; }
function escalate(b, now) {
  const s = b.s, why = failureOf(b); if (!why) return null;
  const start = CFG.startBalance || 1000, strat = s.only[0];
  if (s.esc.level === 0) {
    archiveRun(s, "Stufe 1: " + why, now); freshAccount(s, start); s.esc.level = 1;
    const st = s.learn.states[strat]; if (st) Object.assign(st, { state: "ACTIVE", since: now, reason: "Neustart nach Scheitern – Lernfilter bleiben aktiv" });
    s.learn.adaptations.push({ t: now, kind: "NEUSTART", strategy: strat, reason: why });
    s.log.push({ t: now, step: "ADAPTIVE LEARNING", msg: `SCHEITERN (Stufe 1): ${why} → Lernen + Neustart mit ${start} € (Lauf ${s.esc.runs.length} archiviert, Lernfilter: ${s.learn.filters.length})`, level: "warn" });
    return "restart";
  }
  archiveRun(s, "Stufe 2: " + why, now);
  const cand = [b.cfg.strategy].concat(b.cfg.candidates || []).filter((id) => Lab.STRATEGIES[id] && !s.esc.tried.includes(id));
  s.log.push({ t: now, step: "CONTROL", msg: `SCHEITERN (Stufe 2): ${why} → Bot-Kill-Switch für ${strat}`, level: "bad" });
  if (!cand.length) { MM.control(s, "STOP", { now, price: NaN }); s.esc.killed = true; s.log.push({ t: now, step: "CONTROL", msg: "Keine weitere Kandidaten-Strategie – Bot gestoppt (Kill-Switch). Historie bleibt erhalten.", level: "bad" }); return "killed"; }
  const next = cand[0]; s.esc.tried.push(next); s.esc.strategy = next; s.esc.level = 0; s.only = [next]; freshAccount(s, start);
  s.learn.adaptations.push({ t: now, kind: "STRATEGIEWECHSEL", strategy: next, reason: `${strat} zweimal gescheitert` });
  s.log.push({ t: now, step: "STRATEGY SELECTION", msg: `Neue Strategie: ${Lab.STRATEGIES[next].name} (${next}) – neues Konto ${start} €`, level: "warn" });
  return "switch";
}

// ───────────── Marktdaten ─────────────
const feeds = new Map(); // key market|tf → { bars, restMs, error }
let EURUSD = 1.08, eurAt = 0;
async function feed(market, tf) {
  const key = `${market}|${tf}`; let f = feeds.get(key);
  const src = D.binance(D.MARKETS[market]);
  try {
    if (!f || !f.bars) { f = { bars: await src.history(tf, 3000) }; feeds.set(key, f); }
    else { const fr = await src.latest(tf); for (const b of fr) { const i = f.bars.length - 1; if (f.bars[i].time === b.time) f.bars[i] = b; else if (b.time > f.bars[i].time) f.bars.push(b); } if (f.bars.length > 3600) f.bars = f.bars.slice(-3000); }
    f.restMs = Date.now(); f.error = null;
  } catch (e) { f = f || { bars: null }; f.error = String(e.message || e); feeds.set(key, f); }
  return f;
}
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
  if (research) for (const r of research.results || []) if (r.market === market && r.tf === tf && out[r.strategy]) Object.assign(out[r.strategy], { expR: r.expR, n: r.n, sd: r.sd, pMeanLE0: r.pMeanLE0, x2: r.x2, source: `Research-Bot ${research.at}` });
  return out;
}

// ───────────── Schleife ─────────────
let busy = false, cycles = 0;
async function cycle() {
  if (busy) return; busy = true;
  const t0 = Date.now();
  try {
    const fx = await eurusd();
    const need = new Set([...bots.values()].map((b) => `${b.cfg.market}|${b.cfg.tf}`));
    for (const k of need) { const [m, tf] = k.split("|"); await feed(m, +tf); }
    for (const b of bots.values()) {
      const { cfg, s } = b, m = D.MARKETS[cfg.market], tf = cfg.tf, f = feeds.get(`${cfg.market}|${tf}`), now = nowS();
      if (!f || !f.bars) { s.log.push({ t: now, step: "DATA CHECK", msg: "keine Daten: " + (f && f.error), level: "bad" }); b.dirty = true; continue; }
      const gold = !!m.goldHours, closed = f.bars.filter((x) => x.time + tf <= now && (!gold || TOI.sessionBar(x.time, tf)));
      const forming = f.bars[f.bars.length - 1], price = forming && forming.time + tf > now ? forming.close : NaN;
      const valid = D.validateBars(closed.slice(-1000), tf, gold ? (t, x) => TOI.sessionBar(t, x) : null);
      const ds = D.dataStatus({ now: Date.now(), lastRestMs: f.restMs, lastTickMs: f.restMs, validation: valid, streamState: "open", online: true, lastError: f.error, marketOpen: !gold || TOI.goldOpen(now) });
      const gate = D.signalsAllowed(ds, tf);
      const mk = CFG.markets[cfg.market] || {};
      const ctx = { now, bars: closed.slice(-900), histBars: closed, price, dataGate: { ok: gate.ok, reason: gate.reason || "", status: ds.status }, eurusd: fx, evidence: evidenceFor(cfg.market, tf),
        cost: mk.cost, killSwitch: worker.killSwitch, goldHours: gold, minNetR: 3,
        limits: { riskPct: s.riskPct, maxRiskPct: 3, minRR: 2.999, maxLeverage: mk.maxLeverage || 1, maxExposurePct: (mk.maxLeverage || 1) * 100, isolatedMargin: true, maxPositions: 1 } };
      const lastClosed = closed.length ? closed[closed.length - 1].time : null, before = s.acct.closed.length, had = !!s.acct.pos;
      if (closed.length >= 250 && lastClosed !== s.lastBar) { MM.onBar(s, ctx); b.dirty = true; }
      else if (s.acct.pos && Number.isFinite(price)) { MM.onTick(s, ctx); b.dirty = true; }
      for (const t of s.acct.closed.slice(before)) log(`${cfg.id}: Trade #${t.seq} ${t.reason} ${t.r.toFixed(2)} R ${t.pnlEur.toFixed(2)} €`);
      if (!had && s.acct.pos) log(`${cfg.id}: eröffnet #${s.acct.pos.seq} ${s.acct.pos.dir === 1 ? "Long" : "Short"} @ ${s.acct.pos.entry}`);
      const esc = escalate(b, now); if (esc) { b.dirty = true; log(`${cfg.id}: Eskalation → ${esc}`); }
      b.robot = MM.robotState(b.s, now); b.data = { status: ds.status, reasons: ds.reasons, ageS: ds.ageS };
      if (b.dirty) { writeAtomic(b.file, MM.serialize(b.s)); b.dirty = false; }
    }
    worker.lastCycle = nowS(); worker.cycleMs = Date.now() - t0; cycles++;
    if (EXPORT) writeAtomic(path.join(DATA, "overview.json"), overview());
    if (cycles % 20 === 1) writeAtomic(path.join(DATA, "worker.json"), worker);
  } catch (e) { worker.errors.push({ t: nowS(), msg: String(e.stack || e).slice(0, 400) }); worker.errors = worker.errors.slice(-20); log("Fehler", e); }
  finally { busy = false; }
}

// ───────────── Research-Bot (täglich, handelt nicht) ─────────────
async function researchRun() {
  const out = { at: new Date().toISOString(), results: [] }, seen = new Set();
  for (const b of bots.values()) {
    const k = `${b.cfg.strategy}|${b.cfg.market}|${b.cfg.tf}`; if (seen.has(k)) continue; seen.add(k);
    try {
      const m = D.MARKETS[b.cfg.market], tf = b.cfg.tf, raw = await D.binance(m).history(tf, tf <= 900 ? 8000 : 6000), now = nowS();
      const bars = raw.filter((x) => x.time + tf <= now && (!m.goldHours || TOI.sessionBar(x.time, tf)));
      const v = Lab.validate(Lab.STRATEGIES[b.cfg.strategy], bars, { tf, market: b.cfg.market, goldHours: !!m.goldHours }, (CFG.markets[b.cfg.market] || {}).cost);
      const g = Lab.gate(v);
      out.results.push({ strategy: b.cfg.strategy, market: b.cfg.market, tf, bars: bars.length, from: v.from, to: v.to, expR: v.oos.expR, n: v.oos.trades, sd: v.oos.sdR, x2: v.costSensitivity[2].expR, pMeanLE0: v.monteCarlo ? v.monteCarlo.pMeanLE0 : NaN, pbo: v.pbo, dsr: v.dsr, gatePassed: g.passed, failed: g.checks.filter((c) => !c.ok).map((c) => c.name) });
    } catch (e) { out.results.push({ strategy: b.cfg.strategy, market: b.cfg.market, tf: b.cfg.tf, error: String(e.message || e) }); }
  }
  research = out; writeAtomic(path.join(DATA, "research.json"), out);
  log(`Research: ${out.results.length} Kombinationen neu validiert`);
}

// ───────────── API ─────────────
function botSummary(b) {
  const s = b.s, p = MM.performance(s), ps = s.acct.pos, sid = s.only[0], st = s.learn.ranking.find((r) => r.id === sid) || {};
  const runs = (s.esc && s.esc.runs) || [], archived = runs.reduce((x, r) => x + r.pnl, 0);
  const last = s.acct.closed[s.acct.closed.length - 1];
  const fx = feeds.get(`${b.cfg.market}|${b.cfg.tf}`), px = fx && fx.bars ? fx.bars[fx.bars.length - 1].close : NaN;
  return { id: b.cfg.id, name: b.cfg.name, market: b.cfg.market, instrument: D.MARKETS[b.cfg.market].symbol, tf: b.cfg.tf, strategy: sid, strategyName: (Lab.STRATEGIES[sid] || {}).name, version: (Lab.STRATEGIES[sid] || {}).version, book: s.book,
    run: runs.length + 1, escLevel: s.esc ? s.esc.level : 0, killed: !!(s.esc && s.esc.killed), totalPnl: archived + (s.acct.balance - s.acct.start), runs: runs.map(({ closed, ...r }) => r),
    mode: s.mode, robot: b.robot || "IDLE", riskPct: s.riskPct, evidenceState: st.state || null, evidenceReason: st.stateReason || null, evidence: { e: st.eHist, n: st.nHist, src: st.src },
    balance: s.acct.balance, start: s.acct.start, pnl: p.pnl, pnlPct: p.pnlPct, trades: p.trades, wins: p.wins, losses: p.losses, ddPct: p.ddPct, fees: p.fees, w: p.windows.all,
    pos: ps ? { seq: ps.seq, dir: ps.dir, entry: ps.entry, sl: ps.sl, stop: ps.stop, targets: ps.targets.map((t) => t.price), fillTime: ps.fillTime, riskEur: ps.riskEur, units: ps.units, unrealR: Number.isFinite(px) ? ps.realized + ps.left * ps.dir * (px - ps.entry) / ps.risk - ps.costR : null } : null,
    decision: s.decision ? { t: s.decision.t, trade: s.decision.trade, reasons: s.decision.reasons.slice(0, 3) } : null,
    lastTrade: last ? { seq: last.seq, r: last.r, pnlEur: last.pnlEur, reason: last.reason, exitTime: last.exitTime, result: last.analysis ? last.analysis.result : null, learning: last.analysis ? last.analysis.learnings.slice(0, 2) : [] } : null,
    data: b.data || null, curve: p.curve.slice(-120) };
}
function overview() {
  return { version: VERSION, now: nowS(), lastCycle: worker.lastCycle, killSwitch: worker.killSwitch, eurusd: EURUSD, host: process.env.TOI_HOST || "server", runEndsAt: RUN_SECONDS ? worker.startedAt + RUN_SECONDS : null,
    research: research ? { at: research.at, results: research.results } : null, markets: CFG.markets, bots: [...bots.values()].map(botSummary), errors: worker.errors.slice(-5) };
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
  if (req.method === "GET" && p === "/api/overview") return send(res, 200, overview(), origin);
  const mb = p.match(/^\/api\/bot\/([a-z0-9-]+)$/);
  if (req.method === "GET" && mb) { const b = bots.get(mb[1]); if (!b) return send(res, 404, { error: "unbekannt" }, origin);
    const s = JSON.parse(MM.serialize(b.s)); s.log = s.log.slice(-200); s.learn.hyps = s.learn.hyps.slice(-80); return send(res, 200, { summary: botSummary(b), state: s }, origin); }
  if (req.method === "POST" && p === "/api/control") {
    if (!authOk(req)) return send(res, 401, { error: "Token fehlt oder falsch" }, origin);
    let body = ""; req.on("data", (c) => { body += c; if (body.length > 4096) req.destroy(); });
    req.on("end", () => {
      let q; try { q = JSON.parse(body || "{}"); } catch (e) { return send(res, 400, { error: "JSON" }, origin); }
      const targets = q.bot === "all" ? [...bots.values()] : [bots.get(q.bot)].filter(Boolean);
      if (q.cmd === "KILL" || q.cmd === "UNKILL") { worker.killSwitch = q.cmd === "KILL"; writeAtomic(path.join(DATA, "worker.json"), worker); log("Kill-Switch", worker.killSwitch); return send(res, 200, { ok: true, killSwitch: worker.killSwitch }, origin); }
      if (!targets.length) return send(res, 404, { error: "Bot unbekannt" }, origin);
      for (const b of targets) {
        if (q.cmd === "RISK") { const r = Math.min(3, Math.max(0.1, +q.riskPct || 1)); b.s.riskPct = r; b.s.log.push({ t: nowS(), step: "CONTROL", msg: `Risiko je Trade auf ${r} % gesetzt (Verlust am SL)`, level: "info" }); }
        else if (["START", "PAUSE", "RESUME", "STOP"].includes(q.cmd)) {
          const f = feeds.get(`${b.cfg.market}|${b.cfg.tf}`), price = f && f.bars ? f.bars[f.bars.length - 1].close : NaN;
          MM.control(b.s, q.cmd, { now: nowS(), price, cost: (CFG.markets[b.cfg.market] || {}).cost, evidence: evidenceFor(b.cfg.market, b.cfg.tf) });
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
  if (PORT > 0) server.listen(PORT, "127.0.0.1", () => log(`TOI-Worker ${VERSION} · ${bots.size} Bots · API http://127.0.0.1:${PORT} · Daten ${DATA}${TOKEN ? "" : " · WARNUNG: kein TOI_TOKEN – Steuerung gesperrt"}`));
  else log(`TOI-Worker ${VERSION} · ${bots.size} Bots · ohne API (Export nach ${DATA}/overview.json)${RUN_SECONDS ? ` · Laufzeit ${RUN_SECONDS} s` : ""}`);
  cycle(); setInterval(cycle, TICK_MS);
  const lastR = research ? Date.parse(research.at) : 0;
  setTimeout(() => { researchRun().catch((e) => log("Research-Fehler", e)); setInterval(() => researchRun().catch((e) => log("Research-Fehler", e)), 86400000); }, Date.now() - lastR > 86400000 ? 120000 : 86400000 - (Date.now() - lastR));
  const stop = () => { for (const b of bots.values()) writeAtomic(b.file, MM.serialize(b.s)); writeAtomic(path.join(DATA, "worker.json"), worker); if (EXPORT) writeAtomic(path.join(DATA, "overview.json"), overview()); log("beendet – Zustand gespeichert"); process.exit(0); };
  process.on("SIGTERM", stop); process.on("SIGINT", stop);
  if (RUN_SECONDS > 0) setTimeout(() => { const wait = () => (busy ? setTimeout(wait, 500) : stop()); wait(); }, RUN_SECONDS * 1000);
}
module.exports = { cycle, botSummary, bots, server, worker, researchRun, evidenceFor, escalate, failureOf };
