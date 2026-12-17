/*
 * MEGAMIND Micro-Profit-Capture – Live-/Paper-Betrieb auf dem Server (ersetzt die Gen-2-1h-Logik der beiden MEGAMIND-Bots).
 *
 * Datenquellen (je Minute):
 *   · eToro 1m-Kerzen (Instrument des Bots) – Preis, Ausführung, Stop/Ziel. Kein Orderbuch, kein Volumen bei eToro.
 *   · eToro-Kurse (Bid/Ask) – tatsächlicher Spread vor jedem Einstieg (alle 60 s).
 *   · Binance-Spot 1m mit Taker-Kaufvolumen (Stellvertreter: Gold = PAXG + XAUT, EUR/USD = EUR/USDT) – Order Flow (CVD, Delta, Volumen).
 *   · Binance-Orderbuch des Stellvertreters (aus server/flow-engine.js) – Ungleichgewicht nahe am Kurs. Ein Binance-Orderbuch ist KEIN eToro-Orderbuch.
 * Ausführung: PAPER (simuliert, realistische Kosten) + Spiegel auf das eToro-DEMOkonto (virtuelles Geld) über server/etoro-demo.js.
 * LIVE (Echtgeld) ist gesperrt (Vorgabe: keine Echtgeld-Orders) – liveExecute() ist nur die Schnittstelle und wirft immer.
 *
 * Ablauf je Kerzenschluss: Datenprüfung → Regime → Strategien A–E → Plan (Größe/Stop/Ziel/Kosten) → Modell (LONG/SHORT getrennt, kalibriert)
 * → Erwartungswert netto → Risk Engine → Paper-Einstieg (eine Position je Bot) → Verwaltung je 15 s (Ziel, Stop, Gewinnschutz, Zeit,
 * Invalidierung, Notfall) → Abschluss → Journal + Fehleranalyse → Lernen (aus allen Signalen im Schatten, nicht aus Einzeltrades).
 */
"use strict";
const fs = require("fs"), path = require("path");
const MC = require(path.join(__dirname, "../web/js/micro.js"));

const SPOT = "https://data-api.binance.vision";
const PROXY_FLOW = { GOLD: ["PAXGUSDT", "XAUTUSDT"], EURUSD: ["EURUSDT"] };
const ETORO_SYM = { GOLD: "GOLD", EURUSD: "EURUSD" };
const USD_SIGN = { GOLD: -1, EURUSD: -1 }; // Long Gold ≈ Short USD, Long EUR/USD ≈ Short USD (Korrelationsschutz)

function liveExecute() { throw new Error("LIVE (Echtgeld) ist gesperrt: keine Echtgeld-Orders. Ausführung nur Paper + eToro-Demo."); }

function create(opts) {
  const { DATA, log, fetchJson } = opts, nowS = opts.now || (() => Math.floor(Date.now() / 1000));
  const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, "utf8")); } catch (e) { return d; } };
  const write = (f, o) => { try { const t = f + ".tmp"; fs.writeFileSync(t, JSON.stringify(o)); fs.renameSync(t, f); } catch (e) { log("Micro: Speichern " + e.message); } };
  const fileOf = (id) => path.join(DATA, `micro-${id}.json`), barsFile = (m) => path.join(DATA, `bars-MICRO-${m}-60.json`);
  const RV = require(path.join(__dirname, "micro-research.js")).VERSION, own = readJson(path.join(DATA, "micro-research.json"), null);
  let research = own && own.version === RV ? own : readJson(path.join(__dirname, "../research/micro-results.json"), null) || own; // ältere Server-Läufe gelten erst nach dem nächsten Research-Lauf nicht mehr
  const flows = {}; // market → { bars: Map time → {vol, delta}, at, error }
  const spreads = {}; // market → { spread, at, error }
  const saved = {}; // market → letzte Speicherung eToro-1m
  const bots = new Map();

  function newState(cfg) {
    const mk = Object.assign({}, MC.MARKETS[cfg.market], cfg.mk || {}), cap = cfg.capitalUsd || mk.capitalUsd;
    return { v: 1, id: cfg.id, market: cfg.market, created: nowS(), mode: "RUNNING", exec: "PAPER", seq: 0,
      acct: { start: cap, balance: cap, peak: cap, position: null, closed: [], killed: false, killReason: null },
      model: null, modelFrom: null, modelLog: [], shadow: { pending: [], done: [], byStrat: {} }, journal: [], decision: null, lastBar: null, lastPriceT: null };
  }
  const J = (s, level, msg, extra) => { s.journal.push(Object.assign({ t: nowS(), level, msg }, extra || {})); if (s.journal.length > 1500) s.journal.splice(0, s.journal.length - 1500); };

  function warmModel(s) {
    const r = research && research.markets && research.markets[s.market];
    if (s.model && !MC.modelOk(s.model)) { s.modelLog.push({ t: nowS(), what: `Modell-Format geändert (${MC.KEYS.length} Faktoren inkl. neuer Setups F–M und Stufen) – Neustart des Modells` }); s.model = null; }
    if (r && r.model && r.model.state && MC.modelOk(r.model.state) && (!s.model || (s.model.L.n + s.model.S.n < 50 && s.modelFrom !== research.at))) {
      s.model = JSON.parse(JSON.stringify(r.model.state)); s.modelFrom = research.at;
      s.modelLog.push({ t: nowS(), what: `Modell aus Research ${research.at} übernommen (${r.model.state.L.n + r.model.state.S.n} Lernschritte, stummgeschaltet: ${(r.model.dropped || []).map((d) => d.k).join(", ") || "–"})` });
    }
    if (!s.model) { s.model = MC.newModel(); s.modelLog.push({ t: nowS(), what: "neues Modell (ohne Vorwissen)" }); }
  }
  function load(cfgs) {
    for (const cfg of cfgs) {
      let s = readJson(fileOf(cfg.id), null);
      if (!s || s.market !== cfg.market) { s = newState(cfg); J(s, "warn", `Micro-Profit-Capture gestartet: Konto ${s.acct.start} USD, Hebel ≤ ${(cfg.mk || {}).lev || MC.MARKETS[cfg.market].lev}×, Risiko ${MC.DEFAULTS.riskPct} % je Trade, 1-Minuten-Chart. Die bisherige Gen-2-Strategie (1h) handelt nicht mehr – sie läuft nur als Vergleichsmodell weiter.`); }
      warmModel(s);
      bots.set(cfg.id, { cfg, s, mk: Object.assign({}, MC.MARKETS[cfg.market], cfg.mk || {}), dirty: true, P: null });
    }
  }
  const save = () => { for (const b of bots.values()) if (b.dirty) { write(fileOf(b.cfg.id), b.s); b.dirty = false; } };

  // ───────────── Daten ─────────────
  async function pollFlow(market) {
    const F = flows[market] || (flows[market] = { bars: new Map(), at: 0, error: null, loaded: false });
    if (Date.now() - F.at < 15000) return F; F.at = Date.now();
    try {
      const per = [];
      for (const sym of PROXY_FLOW[market]) per.push(await fetchJson(`${SPOT}/api/v3/klines?symbol=${sym}&interval=1m&limit=${F.loaded ? 3 : 1000}`, { retries: 1 }));
      const m = new Map(); for (const rows of per) for (const x of rows) { const t = x[0] / 1000, e = m.get(t) || { vol: 0, delta: 0, n: 0 }; e.vol += +x[7]; e.delta += 2 * +x[10] - +x[7]; e.n++; m.set(t, e); }
      for (const [t, e] of m) if (e.n === PROXY_FLOW[market].length) F.bars.set(t, { vol: e.vol, delta: e.delta });
      if (F.bars.size > 3000) { const keys = [...F.bars.keys()].sort((a, b) => a - b); for (const k of keys.slice(0, F.bars.size - 2500)) F.bars.delete(k); }
      F.loaded = true; F.error = null;
    } catch (e) { F.error = String(e.message || e).slice(0, 160); }
    return F;
  }
  async function pollSpread(market) {
    const S = spreads[market] || (spreads[market] = { spread: null, at: 0, error: null });
    if (!opts.rates || Date.now() - S.at < 60000) return S; S.at = Date.now();
    try { const r = await opts.rates(ETORO_SYM[market]); if (fin(r.spread) && r.spread >= 0) { S.spread = r.spread; S.bid = r.bid; S.ask = r.ask; S.t = nowS(); S.error = null; } } catch (e) { S.error = String(e.message || e).slice(0, 160); }
    return S;
  }
  const fin = Number.isFinite;
  function bookNow(market) {
    const st = opts.flowState && opts.flowState[`${market}|3600`]; if (!st || !st.snaps || !st.snaps.length) return null;
    const sn = st.snaps[st.snaps.length - 1], mid = sn.mid, tick = sn.tick; if (!(mid > 0)) return null;
    let bv = 0, av = 0; for (const [k, v] of Object.entries(sn.b)) if (Math.abs((+k + 0.5) * tick / mid - 1) <= 0.001) bv += v; for (const [k, v] of Object.entries(sn.a)) if (Math.abs((+k + 0.5) * tick / mid - 1) <= 0.001) av += v;
    return bv + av > 0 ? { imb: (bv - av) / (bv + av), time: sn.t - 60, age: nowS() - sn.t } : null;
  }
  function persistBars(market, bars) { // eToro-1m-Historie wächst auf dem Server (eToro liefert je Abruf höchstens 1000) → Grundlage fürs Research
    if (Date.now() - (saved[market] || 0) < 600000) return; saved[market] = Date.now();
    try { const old = readJson(barsFile(market), []), t0 = bars.length ? bars[0].time : Infinity; write(barsFile(market), old.filter((b) => b.time < t0).concat(bars.map(({ time, open, high, low, close }) => ({ time, open, high, low, close }))).slice(-43200)); } catch (e) { /* nächster Versuch */ }
  }

  // ───────────── Strategie-Status aus dem Research ─────────────
  function stratInfo(market) {
    const r = research && research.markets && research.markets[market]; const out = {};
    for (const k of Object.keys(MC.STRATS)) { const x = r && r.strategies && r.strategies[k]; out[k] = { status: x ? x.status : "PAPER-TEST", params: (r && r.params && r.params[k]) || { targetUsd: MC.TIERS[MC.STRATS[k].tier].targetUsd, stopModel: MC.DEFAULTS.stopModel }, failed: x ? x.failed : ["noch nicht getestet"] }; }
    return out;
  }

  // ───────────── Takt (alle 15 s) ─────────────
  async function tick(ctx) {
    const now = nowS();
    for (const b of bots.values()) {
      const { s, cfg, mk } = b, f = ctx.feed(cfg.market);
      try {
        const F = await pollFlow(cfg.market), SP = await pollSpread(cfg.market);
        if (!f || !f.bars || !f.bars.length) { if (s.acct.position && s.lastPriceT && now - s.lastPriceT > MC.DEFAULTS.staleS) closeNow(b, s.lastPrice, "Notfall-Exit: keine eToro-Kurse", now, true); continue; }
        const closed = f.bars.filter((x) => x.time + 60 <= now), forming = f.bars[f.bars.length - 1], lastC = closed[closed.length - 1];
        const price = forming && forming.time + 60 > now ? forming.close : lastC && now - (lastC.time + 60) <= 60 ? lastC.close : NaN;
        if (fin(price)) { s.lastPrice = price; s.lastPriceT = now; }
        persistBars(cfg.market, closed);
        // FORMING: Setups auf der sich bildenden Kerze (nur Anzeige – gehandelt wird ausschließlich nach Kerzenschluss = CONFIRMED)
        if (forming && forming.time + 60 > now && closed.length >= 400) { try { const PF = MC.prepare(closed.slice(-999).concat([forming]), null), k = PF.n - 1; s.forming = { t: now, bar: forming.time, setups: MC.detect(PF, k, null, { forming: true }).map((x) => ({ strategy: x.strategy, name: MC.STRATS[x.strategy].name, dir: x.dir, tier: x.tier, why: x.why, status: "FORMING" })) }; } catch (e) { s.forming = null; } }
        const stale = !s.lastPriceT || now - s.lastPriceT > MC.DEFAULTS.staleS, flat = !!ctx.flat(cfg.market, now), soon = flat || !!ctx.flat(cfg.market, now + 1800), kill = !!ctx.killSwitch; // keine Einstiege 30 min vor der Pause
        // 1) offene Position je Kurs verwalten (Notfall zuerst)
        const ps = s.acct.position;
        if (ps) {
          const em = stale ? "Datenausfall (kein frischer eToro-Kurs)" : kill ? "Kill-Switch" : flat ? "Tagesende / Markt schließt" : s.mode === "STOPPED" ? "Bot gestoppt" : null;
          if (em) closeNow(b, fin(price) ? price : s.lastPrice, "Notfall-Exit: " + em, now, true);
          else if (fin(price)) { const x = MC.manage(ps, { px: price }, {}); if (x) finish(b, x, now); }
        }
        // 2) neuer Kerzenschluss → Schatten-Signale weiterführen, Position (Zeit/Invalidierung), neue Entscheidung
        if (lastC && lastC.time !== s.lastBar && closed.length >= 400) {
          s.lastBar = lastC.time; b.dirty = true;
          const bk = bookNow(cfg.market), P = MC.prepare(closed.slice(-1000), F.bars, { book: bk });
          b.P = P; const i = P.n - 1;
          advanceShadow(b, P, i);
          if (s.acct.position) {
            const q = s.acct.position, entryBar = Math.floor(q.entryTime / 60) * 60, bar = P.bars[i];
            const hiLo = bar.time > entryBar ? { high: bar.high, low: bar.low } : { high: bar.close, low: bar.close }; // Einstiegskerze: nur Kurse ab Einstieg
            const x = MC.manage(q, Object.assign({ close: bar.close, barClose: true }, hiLo), {}); if (x) finish(b, x, now);
          }
          decide(b, P, i, { now, price, stale, flat: soon, kill, spread: SP.spread, flowOk: P.hasFlow[i], flowErr: F.error, book: bk, others: others(cfg.id) });
        }
      } catch (e) { J(s, "bad", "Fehler im Takt: " + String(e.message || e).slice(0, 200)); b.dirty = true; }
    }
    save();
  }

  // Schatten: JEDES erkannte Signal (auch nicht gehandelte/abgelehnte Strategien) wird auf eToro-Kursen zu Ende simuliert → Lernstichprobe + Strategievergleich
  function advanceShadow(b, P, i) {
    const s = b.s, bar = P.bars[i], keep = [];
    for (const z of s.shadow.pending) {
      if (bar.time <= z.entryBar) { keep.push(z); continue; }
      const x = MC.manage(z.pos, { open: bar.time > z.entryBar + 60 ? bar.open : NaN, high: bar.high, low: bar.low, close: bar.close, barClose: true }, {});
      if (!x) { if (bar.time - z.entryBar > 3600) continue; keep.push(z); continue; }
      const t = MC.closePos(z.pos, x, bar.time + 60);
      MC.learn(s.model, z.dir, z.x, z.strategy, t.pnl > 0 ? 1 : 0, t.pnl);
      const st = s.shadow.byStrat[z.strategy] || (s.shadow.byStrat[z.strategy] = { n: 0, wins: 0, sum: 0, sumWin: 0, sumLoss: 0 });
      st.n++; st.sum += t.pnl; if (t.pnl > 0) { st.wins++; st.sumWin += t.pnl; } else st.sumLoss += -t.pnl;
      s.shadow.done.push({ time: z.time, strategy: z.strategy, dir: z.dir, pnl: +t.pnl.toFixed(4), reason: t.reason, p: z.p }); if (s.shadow.done.length > 1000) s.shadow.done.shift();
      const side = z.dir === 1 ? s.model.L : s.model.S; if (side.n % 50 === 0) s.modelLog.push({ t: bar.time + 60, what: `${z.dir === 1 ? "LONG" : "SHORT"}-Modell: ${side.n} Lernschritte, Kalibrierung a ${side.platt.a.toFixed(2)} b ${side.platt.b.toFixed(2)} (aus ${side.platt.n} Vorhersagen)` });
      if (s.modelLog.length > 100) s.modelLog.shift();
    }
    s.shadow.pending = keep.slice(-60);
  }

  function decide(b, P, i, o) {
    const s = b.s, cfg = b.cfg, mk = b.mk, info = stratInfo(cfg.market), bar = P.bars[i], rg = MC.regime(P, i);
    const cost = MC.costOf(mk, o.spread), entry = fin(o.price) ? o.price : bar.close;
    const reasons = [], dq = { etoro: !o.stale, flow: !!o.flowOk, flowErr: o.flowErr || null, book: !!(o.book && o.book.age < 120), spreadLive: fin(o.spread), spread: fin(o.spread) ? o.spread : mk.spread };
    dq.level = !dq.etoro ? "unzureichend" : dq.flow && dq.spreadLive ? (dq.book ? "hoch" : "mittel") : "eingeschränkt";
    const all = MC.detect(P, i, null, { withBlocked: true }), sigs = all.filter((x) => !x.blocked), cands = [];
    for (const sg of sigs) {
      const pr = info[sg.strategy].params, pl = MC.plan(sg, P, i, { mk, capital: s.acct.balance, cost, entry, stopModel: pr.stopModel, targetUsd: pr.targetUsd, riskScale: corrScale(cfg, sg.dir, o.others) });
      const x = MC.features(P, i, sg.dir, sg, pl.ok ? pl : null), pd = MC.predict(s.model, sg.dir, x, sg.strategy), ev = pl.ok ? MC.expectancy(s.model, sg.dir, sg.strategy, pd.p, pl) : null;
      // Schatten (jedes Signal mit gültigem Plan; Einstieg zum aktuellen Kurs wie live)
      if (pl.ok) s.shadow.pending.push({ time: bar.time, entryBar: bar.time, strategy: sg.strategy, dir: sg.dir, x, p: +pd.p.toFixed(3), pos: MC.openPos(pl, sg, { entryTime: o.now, stopSlipPx: cost.stopSlip }) });
      cands.push({ sg, pl, x, pd, ev, st: info[sg.strategy] });
    }
    // Auswahl: höchster erwarteter Netto-Ertrag unter den freigegebenen Strategien mit gültigem Plan
    let best = null;
    for (const c of cands) { if (!c.pl.ok || c.st.status === "REJECTED" || !c.ev) continue; if (!best || c.ev.ev > best.ev.ev) best = c; }
    const view = (dir) => { const c = cands.filter((q) => q.sg.dir === dir && q.pl.ok && q.ev).sort((a, z) => z.ev.ev - a.ev.ev)[0]; if (!c) return null; return { strategy: c.sg.strategy, name: MC.STRATS[c.sg.strategy].name, tier: c.sg.tier, status: c.st.status, p: c.pd.p, pBE: c.ev.pBE, ev: c.ev.ev, avgWin: c.ev.avgWin, avgLoss: c.ev.avgLoss, netWin: c.pl.targetUsd, maxLoss: c.pl.lossUsd, conf: MC.confidence((dir === 1 ? s.model.L : s.model.S).n, c.pd.p), why: c.sg.why, contrib: c.pd.contrib }; };
    const dec = { t: o.now, bar: bar.time, price: entry, regime: rg.id, regimeName: rg.name, slope5: rg.ctx.slope5, er15: rg.ctx.er15, atr: P.atr[i], atrPct: P.atrPct[i], dq, long: view(1), short: view(-1),
      signals: all.map((sg) => { const c = cands.find((q) => q.sg === sg); return { strategy: sg.strategy, dir: sg.dir, tier: sg.tier, status: c ? c.st.status : "—", blocked: !!sg.blocked, ok: !!(c && c.pl.ok), why: sg.blocked ? `${sg.why} – nicht im Regime ${rg.name}` : c && !c.pl.ok ? c.pl.reason : sg.why, p: c ? c.pd.p : null, ev: c && c.ev ? c.ev.ev : null }; }),
      action: "NO TRADE", reasons, cat: null };
    // NO-TRADE-Kategorie: wie weit kam das beste Setup?
    let cat = null;
    if (s.mode !== "RUNNING") { cat = "PAUSED"; reasons.push(`Bot ${s.mode === "PAUSED" ? "pausiert" : "gestoppt"}`); }
    else if (o.stale) { cat = "DATA"; reasons.push("kein frischer eToro-Kurs"); }
    else if (!all.length) { cat = "NO_SETUP"; reasons.push(`Kein Setup (Regime: ${rg.name})`); }
    else if (!sigs.length) { cat = "REGIME"; reasons.push(`${all.length} Setup(s) erkannt, aber nicht im Regime „${rg.name}“ erlaubt: ${[...new Set(all.map((x) => MC.STRATS[x.strategy].short))].join(", ")}`); }
    else if (!cands.some((c) => c.pl.ok)) { const f = cands.map((c) => c.pl.cat || "TARGET"); cat = MC.mainCat(f); reasons.push("Kein gültiger Plan: " + (cands.find((c) => (c.pl.cat || "TARGET") === cat) || cands[0]).pl.reason); }
    else if (!best) { cat = "NOT_APPROVED"; reasons.push("Setups nur von abgelehnten Strategien: " + [...new Set(cands.filter((c) => c.pl.ok).map((c) => MC.STRATS[c.sg.strategy].name))].join(", ")); }
    if (best && !cat) {
      const rc = MC.riskCheck(s.acct, best.pl, { now: o.now, mk, ev: best.ev.ev, p: best.pd.p, pBE: best.ev.pBE, sig: best.sg, sigTime: bar.time, spreadNow: o.spread, dataOk: dq.etoro && !o.flat, dataReason: o.flat ? "Tagesende / Markt schließt" : "kein frischer eToro-Kurs", killSwitch: o.kill, strategyStatus: best.st.status, limits: limitsFor(cfg.market) });
      Object.assign(dec, { strategy: best.sg.strategy, strategyName: MC.STRATS[best.sg.strategy].name, tier: best.sg.tier, dir: best.sg.dir, p: best.pd.p, pBE: best.ev.pBE, ev: best.ev.ev, entry: best.pl.entry, stop: best.pl.stop, target: best.pl.target, costUsd: best.pl.costUsd, maxLoss: best.pl.lossUsd, netWin: best.pl.targetUsd, units: best.pl.units, margin: best.pl.margin, lev: best.pl.lev, why: best.sg.why, status: best.st.status });
      if (rc.ok) { open(b, best, o, dq, rg); dec.action = best.sg.dir === 1 ? "LONG" : "SHORT"; cat = "TRADE"; }
      else { reasons.push(...rc.reasons); cat = MC.mainCat(rc.cats); }
    }
    dec.cat = cat; dec.catName = MC.NT[cat];
    countCat(s, bar.time, cat);
    s.decision = dec;
    if (cat !== "TRADE" && cat !== "NO_SETUP" && cat !== "BUSY" && cat !== "PAUSED") { const lj = (s.lastNtJournal || (s.lastNtJournal = {})); if (!lj[cat] || o.now - lj[cat] >= 600) { lj[cat] = o.now; J(s, "info", `NO TRADE (${MC.NT[cat]}): ${reasons.slice(0, 2).join(" · ")}`, { kind: "decision", cat }); } }
  }
  /** NO-TRADE-Statistik: seit Start und gleitend über die letzten 24 h (1440 Kerzen) */
  function countCat(s, bar, cat) {
    const st = s.stats || (s.stats = { since: nowS(), bars: 0, cats: {}, recent: [] });
    st.bars++; st.cats[cat] = (st.cats[cat] || 0) + 1; st.recent.push([bar, cat]); if (st.recent.length > 1440) st.recent.splice(0, st.recent.length - 1440);
  }
  /** Grenzen je Markt: Pause nach Verlustserie aus dem Research-Test (nie unter 15 min), alles andere fest (DEFAULTS) */
  function limitsFor(market) { const r = research && research.markets && research.markets[market]; const p = r && Number.isFinite(r.pauseRec) ? Math.max(15, Math.min(60, r.pauseRec)) : MC.DEFAULTS.consecPauseMin; return { consecPauseMin: p }; }
  function corrScale(cfg, dir, others) { // gleiche USD-Richtung beim anderen Bot offen → halbes Risiko (Risiko sinkt, steigt nie)
    for (const o of others || []) if (o.position && USD_SIGN[o.market] * o.position.dir === USD_SIGN[cfg.market] * dir) return 0.5;
    return 1;
  }
  function open(b, c, o, dq, rg) {
    const s = b.s, pl = c.pl; s.seq++; s.acct.lastEntryBar = c.sg.time;
    const scale = corrScale(b.cfg, c.sg.dir, o.others);
    s.acct.position = MC.openPos(pl, c.sg, { id: `MICRO-${b.cfg.id}-${s.seq}`, seq: s.seq, entryTime: o.now, stopSlipPx: b.mk.stopSlip, p: c.pd.p, ev: c.ev.ev, x: c.x, spread: dq.spread, spreadLive: dq.spreadLive, regimeName: rg.name, contrib: c.pd.contrib, corrScale: scale, status: c.st.status });
    J(s, "ok", `${c.sg.dir === 1 ? "LONG" : "SHORT"} #${s.seq} ${MC.STRATS[c.sg.strategy].name} @ ${pl.entry.toFixed(b.mk.dp)} · Stop ${pl.stop.toFixed(b.mk.dp)} · Ziel ${pl.target.toFixed(b.mk.dp)} · ${pl.units.toPrecision(4)} Einheiten (${pl.lev.toFixed(1)}×, Margin ${pl.margin.toFixed(2)} USD) · p ${(c.pd.p * 100).toFixed(0)} % · EV ${c.ev.ev.toFixed(3)} USD · Verlust am Stop ≤ ${pl.lossUsd.toFixed(2)} USD · Kosten ${pl.costUsd.toFixed(3)} USD${scale < 1 ? " · halbes Risiko (gleiche USD-Richtung beim anderen Bot)" : ""} · ${c.sg.why}`, { kind: "open", seq: s.seq });
    b.dirty = true;
  }
  function closeNow(b, px, reason, now, stop) { if (!b.s.acct.position || !fin(px)) return; finish(b, { exit: true, px, reason, stop }, now); }
  function finish(b, x, now) {
    const s = b.s, ps = s.acct.position; if (!ps) return;
    const t = MC.closePos(ps, x, now); t.id = ps.id; t.seq = ps.seq; t.spread = ps.spread; t.spreadLive = ps.spreadLive; t.slippage = ps.units * (b.mk.slip * 2 + (x.stop ? b.mk.stopSlip : 0)); t.tf = "1m"; t.regimeName = ps.regimeName; t.status = ps.status;
    t.error = MC.classify(t, { atr: b.P ? b.P.atr[b.P.n - 1] : NaN }); t.forecast = `p ${((ps.p || 0) * 100).toFixed(0)} % · EV ${(ps.ev || 0).toFixed(3)} USD`;
    s.acct.position = null; s.acct.balance += t.pnl; s.acct.peak = Math.max(s.acct.peak, s.acct.balance); s.acct.closed.push(t); if (s.acct.closed.length > 2000) s.acct.closed.shift();
    const dd = (s.acct.peak - s.acct.balance) / s.acct.peak * 100;
    J(s, t.pnl > 0 ? "ok" : "bad", `#${t.seq} geschlossen: ${t.reason} @ ${t.exit.toFixed(b.mk.dp)} → netto ${t.pnl >= 0 ? "+" : ""}${t.pnl.toFixed(2)} USD (brutto ${t.gross.toFixed(2)}, Kosten ${t.cost.toFixed(3)}) · MFE ${t.mfeUsd.toFixed(2)} / MAE ${t.maeUsd.toFixed(2)} USD · Analyse: ${t.error}`, { kind: "close", seq: t.seq });
    if (dd >= MC.DEFAULTS.killDdPct && !s.acct.killed) { s.acct.killed = true; s.acct.killReason = `Drawdown ${dd.toFixed(1)} % ≥ ${MC.DEFAULTS.killDdPct} %`; s.mode = "STOPPED"; J(s, "bad", `KILL-SWITCH: ${s.acct.killReason} – keine neuen Trades, Neustart nur manuell`); log(`${b.cfg.id}: Kill-Switch – ${s.acct.killReason}`); }
    log(`${b.cfg.id}: Micro #${t.seq} ${t.reason} ${t.pnl.toFixed(2)} USD`);
    b.dirty = true;
  }

  // ───────────── Steuerung ─────────────
  function control(id, cmd) {
    const b = bots.get(id); if (!b) return false; const s = b.s, now = nowS();
    if (cmd === "PAUSE") { s.mode = "PAUSED"; J(s, "warn", "PAUSE: keine neuen Einstiege, offene Position wird weiter verwaltet"); }
    else if (cmd === "RESUME" || cmd === "START") { if (s.acct.killed) { J(s, "warn", "Kill-Switch aktiv – erst RESET (neues Konto)"); } else { s.mode = "RUNNING"; J(s, "ok", "läuft"); } }
    else if (cmd === "STOP" || cmd === "EXIT") { if (s.acct.position) closeNow(b, s.lastPrice, "Manuell geschlossen", now, false); if (cmd === "STOP") { s.mode = "STOPPED"; J(s, "warn", "STOP: Bot angehalten"); } }
    else if (cmd === "RESET") { if (s.acct.position) closeNow(b, s.lastPrice, "Reset", now, false); const old = s.acct; s.runs = (s.runs || []).concat([{ at: now, start: old.start, end: old.balance, trades: old.closed.length, reason: old.killReason || "manueller Reset" }]); s.acct = { start: b.mk.capitalUsd, balance: b.mk.capitalUsd, peak: b.mk.capitalUsd, position: null, closed: [], killed: false, killReason: null }; s.mode = "RUNNING"; J(s, "warn", `RESET: neues Konto ${b.mk.capitalUsd} USD (alter Lauf archiviert)`); }
    else return false;
    b.dirty = true; save(); return true;
  }
  function setResearch(r) { research = r; for (const b of bots.values()) { warmModel(b.s); b.s.modelLog.push({ t: nowS(), what: `Research ${r.at}: Strategie-Status ${Object.entries(stratInfo(b.cfg.market)).map(([k, v]) => k + " " + v.status).join(" · ")}` }); b.dirty = true; } }

  // ───────────── Auswertung & Dashboard ─────────────
  const dayOf = (t) => Math.floor(t / 86400);
  function perf(tr) { const st = MC.stats(tr, { boot: 200 }); return st.n ? { n: st.n, wins: tr.filter((t) => t.pnl > 0).length, losses: tr.filter((t) => t.pnl <= 0).length, winRate: st.winRate, avgWin: st.avgWin, avgLoss: st.avgLoss, expectancy: st.expectancy, pf: st.pf, maxDd: st.maxDd, sum: st.sum, sharpe: st.sharpe, sortino: st.sortino, maxConsecLosses: st.maxConsecLosses, mfe: st.mfe, mae: st.mae, cost: st.cost } : { n: 0, wins: 0, losses: 0 }; }
  function summary(b) {
    const s = b.s, a = s.acct, now = nowS(), ps = a.position, px = s.lastPrice, info = stratInfo(b.cfg.market), rr = research && research.markets && research.markets[b.cfg.market];
    const today = a.closed.filter((t) => dayOf(t.exitTime) === dayOf(now)), upnl = ps && fin(px) ? ps.units * (ps.dir * (px - ps.entry) - ps.costPerUnit) : 0;
    const sh = Object.entries(s.shadow.byStrat).map(([k, v]) => ({ k, name: MC.STRATS[k].name, n: v.n, winRate: v.n ? v.wins / v.n : null, expectancy: v.n ? v.sum / v.n : null }));
    const ranked = sh.filter((x) => x.n >= 10).sort((x, y) => y.expectancy - x.expectancy);
    const st = s.stats || { since: s.created, bars: 0, cats: {}, recent: [] }, since = a.closed.filter((t) => t.entryTime >= st.since);
    const cats24 = st.recent.filter(([t]) => t >= now - 86400).reduce((m, [, c]) => { m[c] = (m[c] || 0) + 1; return m; }, {}), bars24 = st.recent.filter(([t]) => t >= now - 86400).length;
    const grp = (f) => Object.fromEntries(Object.entries(MC.byKey(a.closed, f)).map(([k, x]) => [k, { n: x.n, winRate: x.winRate, expectancy: x.expectancy, sum: x.sum }]));
    const errs = Object.entries(a.closed.filter((t) => t.pnl <= 0).reduce((m, t) => { m[t.error] = (m[t.error] || 0) + 1; return m; }, {})).sort((x, y) => y[1] - x[1]).slice(0, 5);
    return {
      id: b.cfg.id, name: b.cfg.name, market: b.cfg.market, label: b.mk.label, mode: s.mode, exec: "PAPER + eToro-Demo-Spiegel (virtuelles Geld)", live: "gesperrt – keine Echtgeld-Orders", ccy: "USD", tf: 60,
      konto: { start: a.start, balance: a.balance, equity: a.balance + upnl, day: today.reduce((x, t) => x + t.pnl, 0), total: a.balance - a.start, marginUsed: ps ? ps.margin : 0, available: a.balance - (ps ? ps.margin : 0), exposure: ps && fin(px) ? ps.units * px : 0, killed: a.killed, killReason: a.killReason, levMax: b.mk.lev, riskPct: MC.DEFAULTS.riskPct, riskUsd: a.balance * MC.DEFAULTS.riskPct / 100 },
      markt: s.decision ? { price: px, regime: s.decision.regime, regimeName: s.decision.regimeName, dir: s.decision.slope5 > 0.2 ? "aufwärts" : s.decision.slope5 < -0.2 ? "abwärts" : "seitwärts", atr: s.decision.atr, atrPct: s.decision.atrPct, spread: s.decision.dq.spread, spreadLive: s.decision.dq.spreadLive, spreadNormal: b.mk.spread, dq: s.decision.dq, bar: s.decision.bar } : { price: px },
      signal: s.decision, position: ps ? { seq: ps.seq, id: ps.id, dir: ps.dir, strategy: ps.strategy, strategyName: MC.STRATS[ps.strategy].name, entry: ps.entry, sl: ps.sl, stop: ps.stop, target: ps.target, units: ps.units, margin: ps.margin, lev: ps.lev, entryTime: ps.entryTime, hold: ps.hold, bars: ps.bars, be: ps.be, trail: ps.trail, p: ps.p, ev: ps.ev, upnl, lossUsd: ps.lossUsd, why: ps.why, tier: ps.tier } : null,
      forming: s.forming && now - s.forming.t < 60 ? s.forming : null,
      performance: { today: perf(today), all: perf(a.closed), freq: MC.freqStats(since, st.bars / 60), freq24: MC.freqStats(a.closed.filter((t) => t.entryTime >= now - 86400), bars24 / 60),
        byStrategy: grp((t) => t.strategy), byRegime: grp((t) => t.regimeName || t.regime), byTier: grp((t) => t.tier || "STANDARD") },
      noTrade: { bars: st.bars, since: st.since, all: MC.funnelShares(st.cats), bars24, last24: MC.funnelShares(cats24) },
      limits: Object.assign({ riskPct: MC.DEFAULTS.riskPct, dailyLossPct: MC.DEFAULTS.dailyLossPct, killDdPct: MC.DEFAULTS.killDdPct, maxConsecLosses: MC.DEFAULTS.maxConsecLosses, cooldownBars: MC.DEFAULTS.cooldownBars, revengeMin: MC.DEFAULTS.revengeMin, maxTradesPerDay: MC.DEFAULTS.maxTradesPerDay }, limitsFor(b.cfg.market)),
      learning: { best: ranked[0] || null, worst: ranked.length > 1 ? ranked[ranked.length - 1] : null, shadow: sh, regime: s.decision ? s.decision.regimeName : null, errors: errs, modelLog: s.modelLog.slice(-8), model: { L: { n: s.model.L.n, platt: s.model.L.platt }, S: { n: s.model.S.n, platt: s.model.S.platt } },
        lastValidation: research ? research.at : null, strategies: Object.fromEntries(Object.entries(info).map(([k, v]) => [k, { name: MC.STRATS[k].name, tier: MC.STRATS[k].tier, status: v.status, params: v.params, failed: v.failed, oos: rr && rr.strategies && rr.strategies[k] ? rr.strategies[k].oos : null }])),
        research: rr ? { at: research.at, account: rr.account ? { withModel: rr.account.withModel, ruleOnly: rr.account.ruleOnly } : null, proxyNote: rr.proxyNote, pathQuality: rr.pathQuality || null, etoroCheck: rr.etoroCheck ? rr.etoroCheck.signals : null, primary: rr.primary || "proxy",
          compare: rr.compare || null, targetProfile: rr.targetProfile || null, bestTarget: rr.bestTarget || null, freqAt: rr.freqAt || null, freqAtNoLimits: rr.freqAtNoLimits || null, pauseTest: rr.pauseTest || null, pauseRec: rr.pauseRec ?? null, signalLevel: rr.signalLevel || null, funnel: rr.account ? rr.account.funnel || null : null, freq: rr.account ? rr.account.freq || null : null } : null },
      trades: a.closed.slice(-40).reverse().map((t) => ({ seq: t.seq, strategy: t.strategy, dir: t.dir, entryTime: t.entryTime, exitTime: t.exitTime, entry: t.entry, exit: t.exit, pnl: t.pnl, gross: t.gross, cost: t.cost, reason: t.reason, error: t.error, p: t.p, ev: t.ev, tier: t.tier, mfeUsd: t.mfeUsd, maeUsd: t.maeUsd, regime: t.regimeName || t.regime, spread: t.spread })),
      journal: s.journal.slice(-25).reverse(), curve: a.closed.slice(-200).map((t) => ({ t: t.exitTime, v: t.pnl })),
    };
  }
  /** Positionen für den eToro-Demo-Spiegel (Format wie die übrigen Bots) */
  function papers(fx) {
    const out = [];
    for (const b of bots.values()) { const ps = b.s.acct.position; if (!ps) continue; out.push({ id: ps.id, market: b.cfg.market, bot: b.cfg.id, botName: b.cfg.name, seq: ps.seq, dir: ps.dir, entry: ps.entry, sl: ps.stop, tp: ps.target, fillTime: ps.entryTime, stakeEur: ps.margin / (fx || 1), lev: Math.max(1, Math.round(b.mk.lev)), fx: fx || 1 }); }
    return out;
  }
  const others = (id) => [...bots.values()].filter((x) => x.cfg.id !== id).map((x) => ({ market: x.cfg.market, position: x.s.acct.position }));
  return { load, tick, control, setResearch, summary: (id) => summary(bots.get(id)), dashboard: () => ({ now: nowS(), research: research ? { at: research.at } : null, bots: [...bots.values()].map(summary) }), papers, others, bots, save: () => { for (const b of bots.values()) b.dirty = true; save(); }, state: (id) => (bots.get(id) || {}).s, liveExecute };
}

module.exports = { create, liveExecute, PROXY_FLOW, USD_SIGN };
