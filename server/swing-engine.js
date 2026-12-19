/*
 * MEGAMIND Multi-Markt – Server-Engine für Daytrading (1h) und Swingtrading (4h/1D) auf Forex- und Rohstoffmärkten (eToro).
 *
 * · Kurse: eToro-Kerzen je Markt und Zeiteinheit (nach jedem Kerzenschluss nachgeladen, Historie in TOI_DATA/bars-SW-<Markt>-<tf>.json)
 *   und eToro-Geld/Brief-Kurse aller Märkte in einem Abruf alle 30 s (Stop/Ziel zwischen den Kerzen, gemessener Spread).
 * · Entscheidung nur am Kerzenschluss, nur Strategien mit bestandener Prüfung (server/swing-research.js): APPROVED 1 % Risiko,
 *   PAPER-TEST 0,5 % Risiko, REJECTED handelt nicht. Alle Einstiege laufen durch TOISwing.riskCheck (Tagesverlust, Drawdown-Notbremse,
 *   offene Risikosumme, Korrelationsgruppen, USD-Richtung, Spread, Daten).
 * · Ausführung: PAPER zu echten eToro-Geld/Brief-Kursen; optional Spiegel aufs eToro-DEMOkonto (virtuelles Geld) über server/etoro-demo.js.
 *   Keine Echtgeld-Orders. Keine Strategie ist gewinnsicher.
 */
"use strict";
const fs = require("fs"), path = require("path");
const SW = require(path.join(__dirname, "../web/js/swing.js"));
const fin = Number.isFinite;

function create(opts) {
  const { DATA, log, et } = opts, nowS = opts.now || (() => Math.floor(Date.now() / 1000)), closed = opts.closed || (() => false);
  const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, "utf8")); } catch (e) { return d; } };
  const write = (f, o) => { try { const t = f + ".tmp"; fs.writeFileSync(t, JSON.stringify(o)); fs.renameSync(t, f); } catch (e) { log("Swing: Speichern " + e.message); } };
  const fileOf = (id) => path.join(DATA, `swing-${id}.json`), barsFile = (m, tf) => path.join(DATA, `bars-SW-${m}-${tf}.json`), spreadFile = path.join(DATA, "swing-spreads.json");
  let research = readJson(path.join(DATA, "swing-research.json"), null) || readJson(path.join(__dirname, "../research/swing-results.json"), null);
  const bots = new Map(), mkt = {}; // mkt[m] = { sym, id, err, bars: {tf: []}, next: {tf}, px: {bid, ask, t, chg}, sp: [] }
  let lastRates = 0, lastSpreadSave = 0, lastResolve = 0;
  const spreadSaved = readJson(spreadFile, {});

  // ───────────── Zustand ─────────────
  function newState(cfg) {
    const cap = cfg.capitalUsd || 1000;
    return { v: 1, id: cfg.id, horizon: cfg.horizon, created: nowS(), mode: "RUNNING", seq: 0,
      acct: { start: cap, balance: cap, peak: cap, dayStart: cap, dayKey: Math.floor(nowS() / 86400), positions: [], closed: [], pauseUntil: 0, killed: false, killReason: null, streak: 0 },
      journal: [], decisions: {}, stats: { since: nowS(), bars: 0, cats: {} }, observed: [] };
  }
  const J = (s, level, msg, extra) => { s.journal.push(Object.assign({ t: nowS(), level, msg }, extra || {})); if (s.journal.length > 1500) s.journal.splice(0, s.journal.length - 1500); };
  function load(cfgs) {
    for (const cfg of cfgs) {
      let s = readJson(fileOf(cfg.id), null);
      if (!s || s.horizon !== cfg.horizon) { s = newState(cfg); J(s, "warn", `MEGAMIND ${SW.HORIZONS[cfg.horizon].label} gestartet: Konto ${s.acct.start} USD, ${marketsOf(cfg).length} Forex-/Rohstoffmärkte, Zeiteinheiten ${tfsOf(cfg).map(tfName).join(" + ")}, Risiko ${SW.LIMITS.riskPct} % je Trade (PAPER-TEST ${SW.LIMITS.paperRiskPct} %). Handelt nur Strategien mit bestandener Prüfung.`); }
      bots.set(cfg.id, { cfg, s, dirty: true });
    }
  }
  const marketsOf = (cfg) => (cfg.markets && cfg.markets.length ? cfg.markets : Object.keys(SW.MARKETS)).filter((m) => SW.MARKETS[m]);
  const tfsOf = (cfg) => cfg.tfs || SW.HORIZONS[cfg.horizon].tfs;
  const tfName = (tf) => ({ 3600: "1h", 14400: "4h", 86400: "1D" }[tf] || tf + "s");
  const save = () => { for (const b of bots.values()) if (b.dirty) { write(fileOf(b.cfg.id), b.s); b.dirty = false; } };
  const allMarkets = () => [...new Set([...bots.values()].flatMap((b) => marketsOf(b.cfg)))];
  const allTfs = (m) => [...new Set([...bots.values()].filter((b) => marketsOf(b.cfg).includes(m)).flatMap((b) => tfsOf(b.cfg)))];

  // ───────────── Daten ─────────────
  async function resolve() {
    if (Date.now() - lastResolve < 600000) return; lastResolve = Date.now();
    for (const m of allMarkets()) {
      const M = (mkt[m] = mkt[m] || { bars: {}, next: {}, px: null, sp: (spreadSaved[m] && spreadSaved[m].samples) || [] }); if (M.id) continue;
      for (const sym of [SW.MARKETS[m].etoro].concat(SW.MARKETS[m].alt || [])) { try { M.id = await et.instrumentId(sym); M.sym = sym; M.err = null; break; } catch (e) { M.err = "eToro-Instrument nicht gefunden"; } }
    }
  }
  async function pollRates(now) {
    if (now - lastRates < 30) return; lastRates = now;
    const ms = allMarkets().filter((m) => mkt[m] && mkt[m].id); if (!ms.length) return;
    let r = {}; try { r = await et.rates(ms.map((m) => mkt[m].id)); } catch (e) { for (const m of ms) mkt[m].rateErr = String(e.message || e).slice(0, 100); return; }
    for (const m of ms) {
      const x = r[mkt[m].id], M = mkt[m]; if (!x || !(x.bid > 0) || !(x.ask >= x.bid)) continue;
      const chg = !M.px || M.px.bid !== x.bid || M.px.ask !== x.ask;
      M.px = { bid: x.bid, ask: x.ask, mid: (x.bid + x.ask) / 2, t: now, chg: chg ? now : M.px.chg }; M.rateErr = null;
      if (chg && !closed(now)) { M.sp.push(x.ask - x.bid); if (M.sp.length > 2000) M.sp.splice(0, M.sp.length - 2000); }
    }
    if (Date.now() - lastSpreadSave > 600000) { lastSpreadSave = Date.now(); const o = {}; for (const m of Object.keys(mkt)) { const a = mkt[m].sp.slice().sort((p, q) => p - q); o[m] = { n: a.length, median: a.length ? a[a.length >> 1] : null, p90: a.length ? a[Math.floor(a.length * 0.9)] : null, samples: mkt[m].sp.slice(-2000) }; } write(spreadFile, o); }
  }
  const spreadMed = (m) => { const a = ((mkt[m] || {}).sp || []).slice(-500).sort((p, q) => p - q); return a.length >= 30 ? a[a.length >> 1] : null; };
  const fresh = (m, now) => { const p = (mkt[m] || {}).px; return !!(p && now - p.t < 120 && now - p.chg < 900 && !closed(now)); };

  /** Kerzen nachladen, wenn eine neue Kerze geschlossen sein muss. Gibt die (m, tf) mit neuer geschlossener Kerze zurück. */
  async function pollBars(now) {
    const out = []; let calls = 0;
    for (const m of allMarkets()) {
      const M = mkt[m]; if (!M || !M.id) continue;
      for (const tf of allTfs(m)) {
        if (calls >= 8) return out;
        if (!M.bars[tf]) M.bars[tf] = readJson(barsFile(m, tf), []).slice(-3000);
        const b = M.bars[tf], last = b.length ? b[b.length - 1].time : 0;
        if (M.next[tf] && now < M.next[tf]) continue;
        if (last && now < last + 2 * tf + 15 && b.length >= 600) { M.next[tf] = last + 2 * tf + 15; continue; } // nächste Kerze noch offen
        calls++;
        try {
          const fr = (await et.candles(tf, b.length >= 600 ? 6 : 1000, M.sym)).filter((x) => x.time + tf <= now); // nur abgeschlossene Kerzen
          const t0 = fr.length ? fr[0].time : Infinity, nb = b.filter((x) => x.time < t0).concat(fr).slice(-3000), nl = nb.length ? nb[nb.length - 1].time : 0;
          M.bars[tf] = nb; M.barErr = null;
          if (nl > last) { if (last) out.push([m, tf]); try { const old = readJson(barsFile(m, tf), []), keep = old.filter((x) => x.time < t0); write(barsFile(m, tf), keep.concat(fr).slice(-20000)); } catch (e) { /* */ } }
          M.next[tf] = nl > last ? nl + 2 * tf + 15 : now + Math.min(600, Math.max(60, tf / 6)); // Kerze fehlt (Markt zu) → später erneut
        } catch (e) { M.barErr = String(e.message || e).slice(0, 120); M.next[tf] = now + 300; }
      }
    }
    return out;
  }

  // ───────────── Entscheidung ─────────────
  const resOf = (hz, tf, m) => (research && research.results && research.results[hz + "|" + tf] && research.results[hz + "|" + tf][m]) || null;
  function countCat(s, cat) { const st = s.stats; st.bars++; st.cats[cat] = (st.cats[cat] || 0) + 1; (st.recent = st.recent || []).push([nowS(), cat]); if (st.recent.length > 3000) st.recent.splice(0, st.recent.length - 3000); }
  const CAT = { TRADE: "Trade eröffnet", NO_SETUP: "kein Setup", NOT_APPROVED: "Setup nur bei nicht freigegebener Strategie", RISK: "Risikolimit", CORR: "Korrelationsgrenze", BUSY: "Markt schon belegt", SPREAD: "Spread zu hoch", DATA: "keine frischen Kurse / Markt zu", SESSION: "außerhalb der Handelszeit (Daytrading)", SIZE: "Positionsgröße nicht umsetzbar", PAUSED: "Bot pausiert", NO_RESEARCH: "noch keine Prüfung" };
  function pxMap() { const o = {}; for (const m of Object.keys(mkt)) if (mkt[m].px) o[m] = mkt[m].px.mid; else if (mkt[m].bars[86400] && mkt[m].bars[86400].length) o[m] = mkt[m].bars[86400].slice(-1)[0].close; return o; }

  function decide(b, m, tf, now) {
    const s = b.s, hz = b.cfg.horizon, H = SW.HORIZONS[hz], bars = mkt[m].bars[tf], I = SW.prepare(bars, tf), i = I.n - 1, dec = { t: now, bar: bars[i].time, m, tf, signals: [] };
    const set = (cat, text) => { dec.cat = cat; dec.catName = CAT[cat]; dec.text = text || CAT[cat]; s.decisions[m + "|" + tf] = dec; countCat(s, cat); b.dirty = true; return dec; };
    if (I.n < H.warm + 5) return set("DATA", `erst ${I.n} Kerzen`);
    const R = resOf(hz, tf, m);
    for (const k of SW.stratsFor(hz, tf)) {
      const r = R && R[k], p = r ? r.live : SW.STRATS[k].grid[0], sg = SW.STRATS[k].signal(I, i, p);
      if (sg) dec.signals.push(Object.assign({ k, name: SW.STRATS[k].name, status: r ? r.status : "UNGEPRÜFT", oosE: r && r.oos ? r.oos.E : null, p }, sg));
    }
    if (s.mode !== "RUNNING") return set("PAUSED");
    if (!dec.signals.length) return set("NO_SETUP");
    if (!research) return set("NO_RESEARCH");
    const ok = dec.signals.filter((x) => x.status === "APPROVED" || x.status === "PAPER-TEST").sort((x, y) => (x.status === y.status ? (y.oosE || 0) - (x.oosE || 0) : x.status === "APPROVED" ? -1 : 1));
    for (const x of dec.signals.filter((y) => !ok.includes(y))) { s.observed.push({ t: now, m, tf, k: x.k, dir: x.dir, status: x.status }); if (s.observed.length > 300) s.observed.splice(0, s.observed.length - 300); }
    if (!ok.length) return set("NOT_APPROVED", `${dec.signals.map((x) => `${x.name} ${x.dir > 0 ? "↑" : "↓"} (${x.status})`).join(", ")}`);
    const hr = new Date(now * 1000).getUTCHours();
    if (hz === "DAY" && (hr > H.lastEntryHour || hr >= H.flatHour)) return set("SESSION", `nach ${H.lastEntryHour}:59 UTC keine neuen Daytrades`);
    if (!fresh(m, now)) return set("DATA");
    const sg = ok[0], px = mkt[m].px, entry = sg.dir === 1 ? px.ask : px.bid, sp = px.ask - px.bid;
    if ((entry - sg.stop) * sg.dir <= 0) return set("NO_SETUP", "Kurs bereits jenseits des Stops");
    if (sg.target != null && (sg.target - entry) * sg.dir <= 0) return set("NO_SETUP", "Ziel bereits erreicht");
    const q2u = SW.quoteToUsd(m, pxMap()), a = s.acct, riskPct = sg.status === "APPROVED" ? SW.LIMITS.riskPct : SW.LIMITS.paperRiskPct;
    const sz = SW.size({ balance: a.balance, riskPct, stopDist: Math.abs(entry - sg.stop), spread: sp, price: entry, lev: SW.MARKETS[m].lev, q2u, minMargin: 10 });
    if (!sz.ok) return set("SIZE", sz.why);
    const rc = SW.riskCheck(a, { market: m, dir: sg.dir, riskUsd: sz.riskUsd, spreadNow: sp, spreadMed: spreadMed(m) }, { now, dataOk: true });
    if (!rc.ok) return set(rc.why[0][0], rc.why.map((w) => w[1]).join(" · "));
    // Einstieg (Paper zu echtem eToro-Kurs)
    const pos = { id: `${s.id}-${++s.seq}`, seq: s.seq, market: m, tf, k: sg.k, name: sg.name, status: sg.status, dir: sg.dir, entry, entryTime: now, sigTime: bars[i].time, stop: sg.stop, stop0: sg.stop, target: sg.target,
      trailK: sg.trailK, maxBars: sg.maxBars, exit: sg.exit, best: entry, units: sz.units, margin: sz.margin, notional: sz.notional, riskUsd: sz.riskUsd, riskPct, lev: SW.MARKETS[m].lev, q2u, spreadIn: sp, finUsd: 0, lastRoll: now, why: sg.why, p: sg.p };
    a.positions.push(pos); dec.trade = pos.id;
    J(s, "ok", `#${pos.seq} ${sg.dir > 0 ? "LONG" : "SHORT"} ${SW.MARKETS[m].name} ${tfName(tf)} · ${sg.name} (${sg.status}) · Entry ${+entry.toPrecision(6)} · Stop ${+sg.stop.toPrecision(6)}${sg.target != null ? " · Ziel " + +sg.target.toPrecision(6) : ""} · Risiko ${sz.riskUsd.toFixed(2)} USD (${riskPct} %) · Marge ${sz.margin.toFixed(2)} USD · ${sg.why}`);
    return set("TRADE", `${sg.name} ${sg.dir > 0 ? "LONG" : "SHORT"}`);
  }

  // ───────────── Positionen ─────────────
  function closePos(b, pos, px, reason, now) {
    const a = b.s.acct, q = SW.quoteToUsd(pos.market, pxMap()) || pos.q2u, gross = pos.units * (px - pos.entry) * pos.dir * q, pnl = gross - pos.finUsd;
    a.positions = a.positions.filter((x) => x !== pos); a.balance += pnl; a.peak = Math.max(a.peak, a.balance);
    const t = { id: pos.id, seq: pos.seq, market: pos.market, tf: pos.tf, k: pos.k, name: pos.name, status: pos.status, dir: pos.dir, entry: pos.entry, exit: px, entryTime: pos.entryTime, exitTime: now, pnl, finUsd: pos.finUsd, riskUsd: pos.riskUsd, r: pnl / (pos.units * Math.abs(pos.entry - pos.stop0) * pos.q2u), spreadUsd: pos.units * pos.spreadIn * pos.q2u, reason, margin: pos.margin };
    a.closed.push(t); if (a.closed.length > 3000) a.closed.splice(0, a.closed.length - 3000);
    a.streak = pnl < 0 ? a.streak + 1 : 0;
    if (a.streak >= SW.LIMITS.streakPause) { a.pauseUntil = now + SW.LIMITS.streakPauseH * 3600; a.streak = 0; J(b.s, "warn", `${SW.LIMITS.streakPause} Verluste in Folge → ${SW.LIMITS.streakPauseH} h keine neuen Einstiege`); }
    if ((a.peak - a.balance) / a.peak * 100 >= SW.LIMITS.killDdPct && !a.killed) { a.killed = true; a.killReason = `Drawdown ≥ ${SW.LIMITS.killDdPct} % vom Höchststand`; J(b.s, "bad", "Notbremse: " + a.killReason + " – keine neuen Einstiege bis RESET"); }
    J(b.s, pnl >= 0 ? "ok" : "bad", `#${pos.seq} ${SW.MARKETS[pos.market].name} ${pos.dir > 0 ? "LONG" : "SHORT"} geschlossen (${reason}) · ${+pos.entry.toPrecision(6)} → ${+px.toPrecision(6)} · ${pnl >= 0 ? "+" : ""}${pnl.toFixed(2)} USD (${t.r.toFixed(2)} R)${pos.finUsd ? ` · Finanzierung ${pos.finUsd.toFixed(2)} USD` : ""}`);
    b.dirty = true;
  }
  function manage(b, now, newBars) {
    const a = b.s.acct, hz = b.cfg.horizon, H = SW.HORIZONS[hz], hr = new Date(now * 1000).getUTCHours();
    const dk = Math.floor(now / 86400); if (dk !== a.dayKey) { a.dayKey = dk; a.dayStart = a.balance; }
    for (const pos of a.positions.slice()) {
      const M = mkt[pos.market], px = M && M.px; if (!px || now - px.t > 120) continue;
      const exitPx = pos.dir === 1 ? px.bid : px.ask;
      // Finanzierung je Rollover (21 UTC; freitags ×3) – Annahme s. swing.js COST
      if (hz === "SWING") { const n = SW.nights(pos.lastRoll, now); if (n > 0) { pos.finUsd += pos.notional * SW.COST.finRate / 365 * n; pos.lastRoll = now; } }
      if (hz === "DAY" && (hr >= H.flatHour || Math.floor(pos.entryTime / 86400) !== dk) && fresh(pos.market, now)) { closePos(b, pos, exitPx, "Tagesende (Daytrading flat)", now); continue; }
      if (!fresh(pos.market, now)) continue;
      if ((exitPx - pos.stop) * pos.dir <= 0) { closePos(b, pos, exitPx, pos.stop === pos.stop0 ? "Stop" : "Trailing-Stop", now); continue; }
      if (pos.target != null && (exitPx - pos.target) * pos.dir >= 0) { closePos(b, pos, exitPx, "Ziel", now); continue; }
      if (pos.pend) { closePos(b, pos, exitPx, pos.pend, now); continue; }
    }
    // Kerzenschluss der Positions-Zeiteinheit: Trailing (nur enger), Regel- und Zeitausstieg
    for (const [m, tf] of newBars) for (const pos of a.positions.filter((x) => x.market === m && x.tf === tf)) {
      const bars = mkt[m].bars[tf], I = SW.prepare(bars, tf), i = I.n - 1, since = Math.round((bars[i].time - pos.sigTime) / tf);
      const u = SW.onClose(Object.assign(pos, { sigIdx: i - since }), I, i);
      if ((u.stop - pos.stop) * pos.dir > 0) { pos.stop = u.stop; J(b.s, "info", `#${pos.seq} Trailing-Stop → ${+u.stop.toPrecision(6)}`); }
      if (u.exit) pos.pend = u.exit;
      b.dirty = true;
    }
  }

  // ───────────── Takt ─────────────
  async function tick() {
    if (!bots.size || !et.enabled()) return;
    const now = nowS(); await resolve(); await pollRates(now);
    const nb = await pollBars(now);
    for (const b of bots.values()) {
      manage(b, now, nb);
      for (const [m, tf] of nb) if (marketsOf(b.cfg).includes(m) && tfsOf(b.cfg).includes(tf)) { try { decide(b, m, tf, now); } catch (e) { log("Swing decide", m, tf, e.message); } }
      if (nb.length) manage(b, now, []); // sofort fällige Regel-Ausstiege
    }
    save();
  }
  function setResearch(r) { research = r; for (const b of bots.values()) { J(b.s, "info", `Neue Prüfung ${r.at}: ${r.count.APPROVED} freigegeben, ${r.count["PAPER-TEST"]} Paper-Test, ${r.count.REJECTED} abgelehnt (von ${r.nTests} Kombinationen)`); b.dirty = true; } }
  function control(id, cmd) {
    const b = bots.get(id); if (!b) return false; const s = b.s, now = nowS();
    if (cmd === "PAUSE") s.mode = "PAUSED"; else if (cmd === "RESUME" || cmd === "START") s.mode = "RUNNING"; else if (cmd === "STOP") s.mode = "STOPPED";
    else if (cmd === "EXIT") { for (const p of s.acct.positions.slice()) { const px = (mkt[p.market] || {}).px; if (px) closePos(b, p, p.dir === 1 ? px.bid : px.ask, "manuell geschlossen", now); } }
    else if (cmd === "RESET") { b.s = newState(b.cfg); J(b.s, "warn", "RESET: neues Konto"); }
    else return false;
    J(b.s, "info", "Befehl " + cmd); b.dirty = true; save(); return true;
  }

  // ───────────── Ausgabe ─────────────
  function perf(tr) {
    const n = tr.length; if (!n) return { n: 0 };
    const w = tr.filter((t) => t.pnl > 0), pnl = tr.reduce((x, t) => x + t.pnl, 0), gw = w.reduce((x, t) => x + t.pnl, 0), gl = -tr.filter((t) => t.pnl <= 0).reduce((x, t) => x + t.pnl, 0);
    let eq = 0, pk = 0, dd = 0; for (const t of tr) { eq += t.pnl; pk = Math.max(pk, eq); dd = Math.max(dd, pk - eq); }
    return { n, wins: w.length, winRate: w.length / n, pnl, expUsd: pnl / n, expR: tr.reduce((x, t) => x + (fin(t.r) ? t.r : 0), 0) / n, pf: gl > 0 ? gw / gl : null, maxDd: dd, fin: tr.reduce((x, t) => x + (t.finUsd || 0), 0), avgHoldH: tr.reduce((x, t) => x + (t.exitTime - t.entryTime), 0) / n / 3600 };
  }
  const groupBy = (tr, f) => { const o = {}; for (const t of tr) (o[f(t)] = o[f(t)] || []).push(t); return Object.fromEntries(Object.entries(o).map(([k, v]) => [k, perf(v)])); };
  function summary(b) {
    const s = b.s, a = s.acct, now = nowS(), hz = b.cfg.horizon, px = pxMap();
    const open = a.positions.map((p) => { const M = mkt[p.market] || {}, x = M.px, cur = x ? (p.dir === 1 ? x.bid : x.ask) : null, q = SW.quoteToUsd(p.market, px) || p.q2u;
      return { id: p.id, seq: p.seq, market: p.market, name: SW.MARKETS[p.market].name, tf: p.tf, k: p.k, strategy: p.name, status: p.status, dir: p.dir, entry: p.entry, stop: p.stop, stop0: p.stop0, target: p.target, cur, upnl: cur != null ? p.units * (cur - p.entry) * p.dir * q - p.finUsd : null, finUsd: p.finUsd, riskUsd: p.riskUsd, margin: p.margin, lev: p.lev, entryTime: p.entryTime, why: p.why }; });
    const upnl = open.reduce((x, p) => x + (p.upnl || 0), 0), day0 = now - 86400;
    const res = {}; for (const tf of tfsOf(b.cfg)) { const k = hz + "|" + tf; res[tfName(tf)] = research && research.results ? research.results[k] || {} : {}; }
    const st = s.stats, rec = (st.recent || []).filter((x) => x[0] >= day0), cats = (list, n) => Object.entries(list).map(([cat, k]) => ({ cat, name: CAT[cat] || cat, n: k, share: n ? k / n : 0 })).sort((x, y) => y.n - x.n);
    const c24 = {}; for (const [, c] of rec) c24[c] = (c24[c] || 0) + 1;
    return { id: b.cfg.id, name: b.cfg.name, horizon: hz, horizonName: SW.HORIZONS[hz].label, tfs: tfsOf(b.cfg).map(tfName), mode: s.mode, exec: "PAPER" + (opts.demoOn && opts.demoOn() ? " + eToro-Demo" : ""), live: "GESPERRT (kein Echtgeld)",
      konto: { start: a.start, balance: a.balance, equity: a.balance + upnl, day: a.balance - a.dayStart, total: a.balance - a.start, peak: a.peak, ddPct: (a.peak - a.balance) / a.peak * 100, openRiskUsd: a.positions.reduce((x, p) => x + p.riskUsd, 0), marginUsed: a.positions.reduce((x, p) => x + p.margin, 0), killed: a.killed, killReason: a.killReason, pauseUntil: a.pauseUntil > now ? a.pauseUntil : null },
      limits: SW.LIMITS, positions: open,
      performance: { all: perf(a.closed), last30d: perf(a.closed.filter((t) => t.exitTime >= now - 30 * 86400)), byMarket: groupBy(a.closed, (t) => t.market), byStrategy: groupBy(a.closed, (t) => t.k), byTf: groupBy(a.closed, (t) => tfName(t.tf)) },
      noTrade: { since: st.since, bars: st.bars, all: cats(st.cats, st.bars), bars24: rec.length, last24: cats(c24, rec.length) },
      decisions: Object.values(s.decisions).sort((x, y) => y.t - x.t).slice(0, 60).map((d) => ({ t: d.t, bar: d.bar, m: d.m, name: SW.MARKETS[d.m].name, tf: tfName(d.tf), cat: d.cat, catName: d.catName, text: d.text, signals: d.signals.map((x) => ({ k: x.k, name: x.name, dir: x.dir, status: x.status })) })),
      markets: marketsOf(b.cfg).map((m) => { const M = mkt[m] || { bars: {} }, sm = spreadMed(m); return { m, name: SW.MARKETS[m].name, kind: SW.MARKETS[m].kind, sym: M.sym || null, err: M.err || M.barErr || M.rateErr || null, bid: M.px ? M.px.bid : null, ask: M.px ? M.px.ask : null, fresh: fresh(m, now), spreadMed: sm, spreadAssumed: SW.SPREAD[m], spreadN: (M.sp || []).length, bars: Object.fromEntries(tfsOf(b.cfg).map((tf) => [tfName(tf), (M.bars[tf] || []).length])) }; }),
      research: research ? { at: research.at, version: research.version, count: research.count, nTests: research.nTests, results: res, pooled: Object.fromEntries(tfsOf(b.cfg).map((tf) => [tfName(tf), research.pooled ? research.pooled[hz + "|" + tf] : null])), dataInfo: research.markets } : null,
      strategies: Object.fromEntries([...new Set(tfsOf(b.cfg).flatMap((tf) => SW.stratsFor(hz, tf)))].map((k) => [k, { name: SW.STRATS[k].name, family: SW.STRATS[k].family, desc: SW.STRATS[k].desc }])),
      observed: s.observed.slice(-20).reverse() };
  }
  /** Offene Paper-Positionen für den eToro-Demo-Spiegel. */
  function papers(fx) {
    const out = [];
    for (const b of bots.values()) for (const p of b.s.acct.positions) out.push({ id: p.id, market: p.market, sym: (mkt[p.market] || {}).sym || SW.MARKETS[p.market].etoro, bot: b.cfg.id, botName: b.cfg.name, seq: p.seq, dir: p.dir, entry: p.entry, sl: p.stop, tp: p.target, fillTime: p.entryTime, stakeEur: p.margin / (fx || 1), lev: p.lev, fx: fx || 1 });
    return out;
  }
  return { load, tick, control, setResearch, summary: (id) => (bots.has(id) ? summary(bots.get(id)) : null), dashboard: () => ({ now: nowS(), research: research ? { at: research.at, count: research.count } : null, bots: [...bots.values()].map(summary) }),
    papers, bots, mkt, save: () => { for (const b of bots.values()) b.dirty = true; save(); }, state: (id) => (bots.get(id) || {}).s, _decide: decide, _manage: manage };
}

module.exports = { create };
