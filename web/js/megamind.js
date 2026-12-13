/*
 * megamind.js – MEGAMIND: autonomer Paper-Trading-Agent mit sichtbarem Lern-Loop. Browser: window.TOIMegamind · Node: module.exports
 *
 * Loop (jeder Schritt erzeugt einen echten Log-Eintrag mit Systemzeit):
 *   DATA CHECK → MARKET SCAN → REGIME DETECTION → PATTERN DETECTION → POSITION MANAGEMENT → STRATEGY SELECTION
 *   → SETUP EVALUATION → RISK CHECK → PAPER EXECUTION → (TRADE CLOSED → +/- ANALYSIS → ADAPTIVE LEARNING → STRATEGY RE-RANKING) → NEXT SCAN
 *
 * Reine Zustandsmaschine: alle Eingaben (Kerzen, Kurs, Zeit, Datenstatus, Evidenz) kommen von außen (App-Schleife oder Test),
 * der Zustand ist reines JSON (persistierbar, nach Neustart fortsetzbar).
 *
 * Unverhandelbar:
 *  · Nur Paper. Keine Echtgeld-Orders, keine Broker-Anbindung.
 *  · Einstieg zum Kurs bei Erkennung (nie rückwirkend zum Signal-Schlusskurs); zu späte Signale verfallen.
 *  · Jeder Einstieg durch die Risk Engine. Kill-Switch und Datenstatus blockieren neue Einstiege.
 *  · PAUSE: keine neuen Einstiege, offene Positionen werden weiter verwaltet. STOP: Schleife aus, offene Positionen werden zum aktuellen Kurs geschlossen.
 *  · Mehrere Positionen gleichzeitig nur bis limits.maxPositions und bis zum Gesamtrisiko limits.maxOpenRiskPct (Summe der Verluste am SL).
 *  · Daytrading: ctx.flat = true schließt alle Positionen (Tagesende) und sperrt neue Einstiege.
 *  · ctx.blockDir = { dir, reason }: Einstiege in diese Richtung gesperrt (gemeinsames Konto, keine Gegenpositionen).
 *  · ctx.noEntry = Begründung: keine neuen Einstiege (offene Positionen werden normal geführt).
 *  · Lernen ist nur einschränkend (Filter/WATCH/PAUSED); nichts davon erhöht Risiko oder ändert die Strategy Registry.
 */
(function (root, factory) {
  const req = (n, g) => root[g] || (typeof require === "function" ? require(n) : null);
  const api = factory(req("../toi-engine.js", "TOI"), req("./lab.js", "TOILab"), req("./patterns.js", "TOIPatterns"), req("./risk.js", "TOIRisk"), req("./learn.js", "TOILearn"));
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIMegamind = api;
})(typeof self !== "undefined" ? self : this, function (TOI, Lab, PAT, Risk, Learn) {
  "use strict";
  const VERSION = "1.0";
  const STEPS = ["DATA CHECK", "MARKET SCAN", "REGIME DETECTION", "PATTERN DETECTION", "POSITION MANAGEMENT", "STRATEGY SELECTION", "SETUP EVALUATION", "RISK CHECK", "PAPER EXECUTION", "TRADE CLOSED", "+/- ANALYSIS", "ADAPTIVE LEARNING", "STRATEGY RE-RANKING", "NEXT SCAN"];
  const LOG_MAX = 400, TRADES_MAX = 300;
  const f2 = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d) : "—");
  const I = TOI._internals;

  function newState(o) {
    o = o || {};
    return {
      v: 1, version: VERSION, mode: "STOPPED", book: o.book || "EXPLORATION", market: o.market || "GOLD", tf: o.tf || 900,
      acct: { start: o.balance || 100, balance: o.balance || 100, peak: o.balance || 100, positions: [], pos: null, closed: [], seq: 0 }, params: {},
      lastBar: null, log: [], cur: { step: null, at: null }, decision: null, candidates: [], patternsSeen: [],
      learn: { hyps: [], filters: [], adaptations: [], states: {}, rankings: [], ranking: [], current: null, previous: null, histCache: {} },
      created: o.now || null, updated: o.now || null,
    };
  }
  // Ereignis-Journal: nur bedeutsame Ereignisse, 7 Tage (max. 5.000) – das Detail-Log bleibt kurz (LOG_MAX).
  const JOURNAL_DAYS = 7, JOURNAL_MAX = 5000;
  const ROUTINE = /^(keine offene Position|Kein Setup|Kein Trade\.$|warte auf nächste Kerze|Datenstatus LIVE$|Datenstatus DELAYED$|Rangliste aktualisiert \(Kerzenschluss\)|\d+ Strategien im Ranking|Position #\d+ .* überwacht|Kein Trade: Keine Strategie mit frischem Signal)/;
  const JOURNAL_STEPS = new Set(["CONTROL", "SETUP EVALUATION", "RISK CHECK", "PAPER EXECUTION", "POSITION MANAGEMENT", "TRADE CLOSED", "+/- ANALYSIS", "ADAPTIVE LEARNING", "STRATEGY SELECTION", "STRATEGY RE-RANKING", "DATA CHECK", "NEXT SCAN"]);
  function journalWorthy(step, msg, level) { return level !== "info" || (JOURNAL_STEPS.has(step) && !ROUTINE.test(msg) && !(step === "STRATEGY RE-RANKING" && /Kerzenschluss/.test(msg))); }
  function log(s, now, step, msg, level, ref) {
    const e = { t: now, step, msg, level: level || "info", ref: ref || null };
    s.log.push(e);
    if (s.log.length > LOG_MAX) s.log.splice(0, s.log.length - LOG_MAX);
    s.cur = { step, at: now };
    if (journalWorthy(step, msg, e.level)) {
      s.journal = s.journal || []; s.journal.push(e);
      const cut = now - JOURNAL_DAYS * 86400; let k = 0; while (k < s.journal.length && s.journal[k].t < cut) k++;
      if (k) s.journal.splice(0, k); if (s.journal.length > JOURNAL_MAX) s.journal.splice(0, s.journal.length - JOURNAL_MAX);
    }
  }

  // ───────────── Steuerung ─────────────
  function control(s, cmd, ctx) {
    const now = ctx.now;
    if (cmd === "START") { if (s.mode === "RUNNING") return s; s.mode = "RUNNING"; log(s, now, "CONTROL", `Autonomer Paper-Modus gestartet (${s.book === "VALIDATED" ? "nur validierte Strategien" : "Exploration: auch nicht validierte Strategien, nur Paper"}, ${s.market} ${s.tf / 60} min)`); }
    else if (cmd === "PAUSE") { if (s.mode !== "RUNNING") return s; s.mode = "PAUSED"; log(s, now, "CONTROL", "Pausiert – keine neuen Einstiege; offene Position wird weiter überwacht"); }
    else if (cmd === "RESUME") { if (s.mode !== "PAUSED") return s; s.mode = "RUNNING"; log(s, now, "CONTROL", "Fortgesetzt"); }
    else if (cmd === "EXIT") { // GO – Get out: offene Position(en) sofort zum aktuellen Kurs schließen, Bot läuft weiter
      const sel = s.acct.positions.filter((ps) => !Number.isFinite(ctx.seq) || ps.seq === ctx.seq);
      if (!sel.length) log(s, now, "CONTROL", "GO: keine offene Position", "info");
      else if (!Number.isFinite(ctx.price)) log(s, now, "CONTROL", "GO: kein gültiger Kurs – Position bleibt offen", "warn");
      else for (const ps of sel) { const t = closePos(s, ps, now, ctx.price, "GO – manuell verlassen", false, ctx); log(s, now, "CONTROL", `GO: Position #${t.seq} manuell zum Kurs ${f2(ctx.price)} verlassen: ${f2(t.r)} R / ${f2(t.pnlEur)} €`, t.pnlEur >= 0 ? "ok" : "warn"); afterClose(s, t, ctx); }
    }
    else if (cmd === "STOP") {
      const was = s.mode; s.mode = "STOPPED";
      if (s.acct.positions.length && Number.isFinite(ctx.price)) for (const ps of s.acct.positions.slice()) { const t = closePos(s, ps, now, ctx.price, "Agent gestoppt (STOP)", false, ctx); log(s, now, "CONTROL", `Position #${t.seq} zum aktuellen Kurs ${f2(ctx.price)} geschlossen: ${f2(t.r)} R / ${f2(t.pnlEur)} €`); afterClose(s, t, ctx); }
      else if (s.acct.positions.length) log(s, now, "CONTROL", "STOP: kein gültiger Kurs – offene Positionen bleiben bis zum nächsten Kurs stehen", "warn");
      log(s, now, "CONTROL", `Gestoppt (vorher ${was})`);
    }
    s.updated = now; return s;
  }

  // ───────────── Hilfen ─────────────
  const sideCost = (c, px) => c.spread / 2 + c.slippage + ((c.commissionPct || 0) + (c.slipPct || 0)) / 100 * px;
  const slipOnly = (c, px) => c.slippage + (c.slipPct || 0) / 100 * px;
  function indicators(bars) {
    const atr = I.atr(bars, 14), c = bars.map((b) => b.close), ema200 = I.ema(c, 200), vol = bars.map((b) => b.volume || 0), volSma = I.sma(vol, 20);
    return { atr, ema200, volSma };
  }
  function featuresAt(bars, ind, regs, i, dir, stop, entry) {
    return Learn.features({ bars, i, atr: ind.atr, ema200: ind.ema200, volSma: ind.volSma, regime: regs[i] }, dir, stop, entry);
  }
  /** Evidenz-Regel für den Bot-Modus EVIDENCE: Registry-Freigabe ODER (≥ 30 OOS-Trades, E > 0 bei doppelten Kosten, Bootstrap-P(E ≤ 0) < 0,5). */
  const evidenceOk = (ev) => !!ev && (["PAPER_TEST", "PROVISIONAL"].includes(ev.status) || (ev.n >= 30 && ev.x2 > 0 && ev.pMeanLE0 < 0.5));
  const eligibleBase = (s, id, strat, ev) => {
    if (s.only && s.only.length && !s.only.includes(id)) return { state: "EXCLUDED", reason: "nicht die Strategie dieses Bots" };
    if (strat.tfs && !strat.tfs.includes(s.tf)) return { state: "EXCLUDED", reason: "Timeframe in der Strategie nicht vorgesehen" };
    if (s.book === "VALIDATED" && !["PAPER_TEST", "PROVISIONAL"].includes(ev && ev.status)) return { state: "EXCLUDED", reason: `nicht validiert (${(ev && ev.status) || "ungetestet"})` };
    if (s.book === "ALWAYS") return null; // Dauerbetrieb (Scalping-Bots): keine Evidenz-Sperre – Risk Engine und Eskalation entscheiden
    if (ev && ev.n >= 30 && ev.pMeanLE0 >= 0.95) return { state: "EXCLUDED", reason: `historisch klar negativ nach Kosten (E ${f2(ev.expR)} R, P(E≤0) ${f2(ev.pMeanLE0)}, n=${ev.n})` };
    // Gewinnorientierter Bot-Modus: nur freigegebene Einsätze oder belegt positive Evidenz nach (doppelten) Kosten
    if (s.book === "EVIDENCE" && !evidenceOk(ev)) return { state: "EXCLUDED", reason: `keine positive Evidenz nach Kosten (OOS ${ev && ev.n ? ev.n + " Trades, E " + f2(ev.expR) + " R, ×2 Kosten " + f2(ev.x2) + " R" : "nicht getestet"})` };
    return null;
  };

  // ───────────── Position ─────────────
  const sync = (a) => { a.positions = a.positions || []; a.pos = a.positions[0] || null; };
  function closePos(s, ps, time, price, reason, isStop, ctx) {
    const c = ctx.cost;
    const px = price;
    ps.realized += ps.left * ps.dir * (px - ps.entry) / ps.risk;
    ps.costR += ps.left * (sideCost(c, px) + (isStop ? slipOnly(c, px) : 0)) / ps.risk;
    ps.slipPx += ps.left * (slipOnly(c, px) + (isStop ? slipOnly(c, px) : 0));
    ps.left = 0;
    return finish(s, ps, time, px, reason);
  }
  function finish(s, ps, time, px, reason) {
    const a = s.acct, fx = ps.fx || 1;
    const r = ps.realized - ps.costR, pnlEur = r * ps.riskEur;
    const balanceBefore = a.balance;
    a.balance += pnlEur; a.peak = Math.max(a.peak, a.balance);
    const t = { id: ps.id, seq: ps.seq, strategy: ps.strategy, strategyName: ps.strategyName, version: ps.version, pattern: ps.pattern || null, patternId: ps.patternId || null,
      dir: ps.dir, tf: s.tf, market: s.market, signalTime: ps.signalTime, signalPrice: ps.signalPrice, fillTime: ps.fillTime, entry: ps.entry, stop: ps.stop,
      exitTime: time, exitPrice: px, reason, r, grossR: ps.realized, costR: ps.costR, pnlEur, costEur: ps.costR * ps.riskEur, slipEur: ps.slipPx * ps.units / fx,
      riskEur: ps.riskEur, units: ps.units, balanceBefore, balanceAfter: a.balance, mfeR: ps.mfeR, maeR: ps.maeR, bars: ps.barsHeld || 0,
      dataStatus: ps.dataStatus, riskOk: ps.riskOk, features: ps.features, regime: ps.regime, book: s.book, lev: ps.lev || null, margin: ps.margin || null, target: ps.targets.length ? ps.targets[ps.targets.length - 1].price : null };
    a.closed.push(t); if (a.closed.length > TRADES_MAX) a.closed.splice(0, a.closed.length - TRADES_MAX);
    a.positions = a.positions.filter((x) => x !== ps); sync(a);
    return t;
  }
  function track(ps, hi, lo) {
    const fav = ps.dir === 1 ? hi - ps.entry : ps.entry - lo, adv = ps.dir === 1 ? lo - ps.entry : ps.entry - hi;
    ps.mfeR = Math.max(ps.mfeR, fav / ps.risk); ps.maeR = Math.min(ps.maeR, adv / ps.risk);
  }
  /** R-Stufen-Regel: Sobald eine volle R-Stufe (1 R, 2 R, …) erreicht ist, liegt der Stop (= gesicherter TP) auf der zuletzt
   *  erreichten Stufe. Beispiel: Hoch bei 2,34 R → Stop auf 2 R; fällt der Kurs wieder unter 2 R, wird bei 2 R geschlossen.
   *  Das 3R-Ziel bleibt bestehen. Der Stop wird nur nachgezogen, nie zurückgesetzt. */
  function ratchet(s, ps, hi, lo, now, px) {
    if (!ps.stepR || !(ps.risk > 0)) return;
    const d = ps.dir; let k = Math.floor((d === 1 ? hi - ps.entry : ps.entry - lo) / ps.risk + 1e-9);
    // Stufe aus einem Kerzen-Hoch erst nachträglich bekannt: nur bis zur Stufe, über der der aktuelle Kurs noch liegt –
    // sonst läge der Stop „hinter“ dem Kurs und würde sofort zum schlechteren Marktkurs auslösen (Fehler 04.12., Momentum #10)
    if (Number.isFinite(px)) k = Math.min(k, Math.floor((d === 1 ? px - ps.entry : ps.entry - px) / ps.risk + 1e-9));
    if (k < 1 || k <= (ps.stepK || 0)) return;
    const nsl = ps.entry + d * k * ps.risk; if (!(d === 1 ? nsl > ps.sl : nsl < ps.sl)) return;
    ps.stepK = k; ps.sl = nsl;
    log(s, now, "POSITION MANAGEMENT", `+${k} R erreicht – Stop/TP auf ${k} R nachgezogen (${f2(nsl)}); schließt nur, wenn der Kurs wieder unter ${k} R fällt`, "ok", ps.id);
  }
  const stopLabel = (ps) => ps.stepK ? `R-Stufe ${ps.stepK} R gesichert` : ps.sl === ps.stop ? "Stop" : "Stop (Einstand)";
  /** Kerze gegen offene Position prüfen (Stop zuerst). Gibt den geschlossenen Trade zurück oder null. */
  function checkBar(s, ps, b, ctx) {
    const d = ps.dir, c = ctx.cost;
    if (d === 1 ? b.open <= ps.sl : b.open >= ps.sl) return closePos(s, ps, b.time + s.tf, b.open, "Stop (Gap)", true, ctx);
    if (d === 1 ? b.low <= ps.sl : b.high >= ps.sl) { track(ps, d === 1 ? b.high : ps.sl, d === 1 ? ps.sl : b.low); return closePos(s, ps, b.time + s.tf, ps.sl, stopLabel(ps), true, ctx); }
    track(ps, b.high, b.low);
    for (const t of ps.targets) {
      if (t.done || !(d === 1 ? b.high >= t.price : b.low <= t.price)) continue;
      const fr = Math.min(t.frac, ps.left);
      ps.realized += fr * d * (t.price - ps.entry) / ps.risk; ps.costR += fr * sideCost(c, t.price) / ps.risk; ps.slipPx += fr * slipOnly(c, t.price); ps.left -= fr; t.done = true;
      if (t.be) ps.sl = ps.entry;
      if (ps.left <= 1e-9) { ps.left = 0; return finish(s, ps, b.time + s.tf, t.price, "Ziel"); }
    }
    ratchet(s, ps, b.high, b.low, b.time + s.tf, ctx.price);
    ps.barsHeld = (ps.barsHeld || 0) + 1;
    if (ps.maxBars && ps.barsHeld >= ps.maxBars) return closePos(s, ps, b.time + s.tf, b.close, "Zeit-Stop", false, ctx);
    return null;
  }

  /** Intrabar: aktueller Kurs gegen Stop/Ziel (zwischen zwei Kerzenschlüssen). */
  function onTick(s, ctx) {
    sync(s.acct); if (!s.acct.positions.length || !Number.isFinite(ctx.price)) return null;
    let lastT = null;
    if (ctx.flat) { for (const ps of s.acct.positions.slice()) { const t = closePos(s, ps, ctx.now, ctx.price, "Tagesende (Daytrading)", false, ctx); log(s, ctx.now, "TRADE CLOSED", `Trade #${t.seq} zum Tagesende geschlossen @ ${f2(t.exitPrice)} → ${f2(t.r)} R`, t.r >= 0 ? "ok" : "bad", t.id); afterClose(s, t, ctx); lastT = t; } s.updated = ctx.now; return lastT; }
    for (const ps of s.acct.positions.slice()) { const t = tickOne(s, ps, ctx); if (t) lastT = t; }
    s.updated = ctx.now;
    return lastT;
  }
  function tickOne(s, ps, ctx) {
    if (ps.stepR === undefined && ctx.stepR) ps.stepR = true;
    const p = ctx.price, d = ps.dir; track(ps, p, p);
    let t = null;
    if (d === 1 ? p <= ps.sl : p >= ps.sl) t = closePos(s, ps, ctx.now, p, stopLabel(ps), true, ctx);
    else {
      for (const tg of ps.targets) {
        if (tg.done || !(d === 1 ? p >= tg.price : p <= tg.price)) continue;
        const fr = Math.min(tg.frac, ps.left), c = ctx.cost;
        ps.realized += fr * d * (tg.price - ps.entry) / ps.risk; ps.costR += fr * sideCost(c, tg.price) / ps.risk; ps.slipPx += fr * slipOnly(c, tg.price); ps.left -= fr; tg.done = true;
        log(s, ctx.now, "POSITION MANAGEMENT", fr > 0 ? `Teilziel ${f2(tg.price)} erreicht (${Math.round(fr * 100)} %)${tg.be ? " – Stop auf Einstand" : ""}` : `Kurs ${f2(tg.price)} erreicht – Stop auf Einstand (Break-even)`, "ok", ps.id);
        if (tg.be) ps.sl = ps.entry;
        if (ps.left <= 1e-9) { ps.left = 0; t = finish(s, ps, ctx.now, tg.price, "Ziel"); break; }
      }
    }
    if (!t) ratchet(s, ps, p, p, ctx.now, p);
    if (t) { log(s, ctx.now, "TRADE CLOSED", `Trade #${t.seq} geschlossen (${t.reason}) @ ${f2(t.exitPrice)}`, t.r >= 0 ? "ok" : "bad", t.id); afterClose(s, t, ctx); }
    return t;
  }

  // ───────────── Evidenz & Replay ─────────────
  /** Historisches Replay einer Strategie auf den übergebenen Kerzen, mit Merkmalen je Trade (für Hypothesen). */
  function replay(s, id, ctx, ind, regs) {
    const key = `${id}|${ctx.histBars.length}|${ctx.histBars[ctx.histBars.length - 1].time}`;
    if (s.learn.histCache[id] && s.learn.histCache[id].key === key) return s.learn.histCache[id].trades;
    const strat = Lab.STRATEGIES[id], hb = ctx.histBars;
    const bt = Lab.backtest(strat, hb, (s.params || {})[id] || {}, { tf: s.tf, goldHours: ctx.goldHours }, ctx.cost);
    const trades = bt.trades.map((t) => { const i = Math.max(0, t.entryIdx - 1); return { r: t.r, time: t.entryTime, features: featuresAt(hb, ind, regs, i, t.dir, t.stop, t.entry) }; });
    s.learn.histCache[id] = { key, trades: trades.slice(-400) }; // nur Kennzahlen speichern (persistierbar)
    return s.learn.histCache[id].trades;
  }
  function evidenceFor(s, id, ctx) {
    const ev = ctx.evidence && ctx.evidence[id];
    if (ev && Number.isFinite(ev.expR)) return Object.assign({ source: "Strategy Lab (OOS)" }, ev);
    const hc = s.learn.histCache[id];
    if (hc && hc.trades.length) { const st = Learn.stats(hc.trades.map((t) => t.r)); return { expR: st.mean, n: st.n, sd: st.sd, source: "Replay auf geladener Historie", status: ev ? ev.status : null }; }
    return { expR: NaN, n: 0, source: "keine Evidenz", status: ev ? ev.status : null };
  }

  // ───────────── Lern-Pipeline nach jedem Trade ─────────────
  function afterClose(s, t, ctx) {
    const now = ctx.now, L = s.learn;
    // +/- Analyse
    let ind = null, regs = null;
    if (ctx.histBars && ctx.histBars.length > 250) { ind = indicators(ctx.histBars); regs = Lab.regimes(ctx.histBars, ind.atr); }
    const hist = ind ? replay(s, t.strategy, ctx, ind, regs) : [];
    const segmentStats = (sid, key, value) => { const x = hist.filter((h) => h.features && h.features[key] === value).map((h) => h.r); return x.length ? { n: x.length, mean: x.reduce((a, b) => a + b, 0) / x.length } : null; };
    t.analysis = Learn.analyze(t, { segmentStats });
    const an = t.analysis;
    log(s, now, "+/- ANALYSIS", `Trade #${t.seq}: ${an.result} ${f2(t.pnlEur)} € (${f2(an.pct)} %, ${f2(t.r)} R) · Kosten ${f2(t.costEur)} € · Einstieg ${an.entryQuality.label} · Ausstieg ${an.exitQuality.label}`, t.r >= 0 ? "ok" : "bad", t.id);
    // Lernfenster & Einordnung der Strategie
    const mine = s.acct.closed.filter((x) => x.strategy === t.strategy);
    const ev = evidenceFor(s, t.strategy, ctx);
    const cls = Learn.classify(mine, { expR: ev.expR, sd: ev.sd, n: ev.n, mddP95: ev.mddP95, regimeExp: ev.regimeExp }, t.features && t.features.regime);
    const st = L.states[t.strategy] = L.states[t.strategy] || { state: "ACTIVE", since: now, reason: "Start" };
    const prevState = st.state;
    if (cls.label === "NACHHALTIGE VERSCHLECHTERUNG" || cls.label === "DATENFEHLER") { st.state = "PAUSED"; st.pausedAt = now; st.pausedBars = 0; st.reason = `${cls.label}: ${cls.detail}`; }
    else if ((cls.label === "ANZEICHEN EINER VERÄNDERUNG" || cls.label === "REGIMEWECHSEL") && st.state === "ACTIVE") { st.state = "WATCH"; st.reason = `${cls.label}: ${cls.detail}`; }
    else if (st.state === "WATCH" && (cls.label === "NORMALE SCHWANKUNG" || cls.label === "NORMALER DRAWDOWN") && mine.length - (st.watchFrom || 0) >= 5) { st.state = "ACTIVE"; st.reason = `${cls.label} über 5 weitere Trades`; }
    if (st.state === "WATCH" && prevState !== "WATCH") st.watchFrom = mine.length;
    st.lastClass = cls;
    if (st.state !== prevState) { st.since = now; L.adaptations.push({ t: now, kind: "STATUS", strategy: t.strategy, from: prevState, to: st.state, reason: st.reason }); log(s, now, "ADAPTIVE LEARNING", `${t.strategyName}: ${prevState} → ${st.state} (${st.reason})`, st.state === "ACTIVE" ? "ok" : "warn"); }
    else log(s, now, "ADAPTIVE LEARNING", `${t.strategyName}: ${cls.label} – ${cls.detail}`);
    // Hypothesen
    const fwd = s.acct.closed.filter((x) => x.strategy === t.strategy && x.features);
    const upd = Learn.updateHypotheses(L.hyps, t.strategy, hist, fwd, t.features, now);
    const touched = L.hyps.filter((h) => upd.changed.includes(h.id));
    const best = touched.sort((a, b) => Math.abs(b.evidence ? b.evidence.isT || 0 : 0) - Math.abs(a.evidence ? a.evidence.isT || 0 : 0))[0];
    if (best) { L.previous = L.current; L.current = { id: best.id, at: now, trade: t.seq }; log(s, now, "ADAPTIVE LEARNING", `Hypothese ${best.status}: ${best.statement} – ${best.why}`, "info", best.id); }
    log(s, now, "ADAPTIVE LEARNING", `${upd.changed.length} Hypothese(n) aktualisiert · Mehrfachtest-Schwelle |t| ≥ ${f2(upd.tCrit)}`);
    // Filter (nur einschränkend)
    const nf = Learn.filtersFrom(L.hyps), old = L.filters;
    for (const f of nf) if (!old.some((o) => o.id === f.id)) { L.adaptations.push({ t: now, kind: "FILTER_AN", strategy: f.strategy, filter: f.id, reason: f.reason }); log(s, now, "ADAPTIVE LEARNING", `Filter aktiviert: ${f.strategy} nicht bei ${Learn.FEATURE_NAME[f.key]} „${f.value}“ – ${f.reason}`, "warn", f.id); }
    for (const f of old) if (!nf.some((o) => o.id === f.id)) { L.adaptations.push({ t: now, kind: "FILTER_AUS", strategy: f.strategy, filter: f.id, reason: "Hypothese nicht mehr gestützt" }); log(s, now, "ADAPTIVE LEARNING", `Filter aufgehoben: ${f.id} (Hypothese nicht mehr gestützt)`, "info", f.id); }
    L.filters = nf;
    if (L.adaptations.length > 300) L.adaptations.splice(0, L.adaptations.length - 300);
    // Re-Ranking
    rerank(s, ctx, t.features && t.features.regime, "nach Trade #" + t.seq);
  }

  function rerank(s, ctx, regime, why) {
    const L = s.learn, now = ctx.now, items = [];
    for (const id of (s.only && s.only.length ? s.only : Object.keys(Lab.STRATEGIES))) {
      const strat = Lab.STRATEGIES[id]; if (!strat) continue; const ev = evidenceFor(s, id, ctx);
      const hard = eligibleBase(s, id, strat, ctx.evidence && ctx.evidence[id] ? Object.assign({}, ctx.evidence[id]) : ev);
      const st = L.states[id] = L.states[id] || { state: "ACTIVE", since: now, reason: "Start" };
      if (hard) { if (st.state !== "EXCLUDED" || st.reason !== hard.reason) { st.state = "EXCLUDED"; st.reason = hard.reason; st.since = now; } }
      else if (st.state === "EXCLUDED") { st.state = "ACTIVE"; st.reason = "Ausschlussgrund entfallen"; st.since = now; }
      items.push({ id, name: strat.name, version: strat.version + (L.filters.some((f) => f.strategy === id) ? ` · ${L.filters.filter((f) => f.strategy === id).length} Filter` : ""), state: st.state, stateReason: st.reason,
        hist: { expR: ev.expR, n: ev.n, sd: ev.sd, pMeanLE0: ev.pMeanLE0, regimeExp: ev.regimeExp, source: ev.source, status: ev.status }, fwd: s.acct.closed.filter((x) => x.strategy === id).map((x) => x.r) });
    }
    const prev = L.ranking.map((r) => ({ id: r.id, rank: r.rank }));
    L.ranking = Learn.rank(items, { regime, dataOk: true, prev }).map((r) => ({ id: r.id, name: r.name, version: r.version, state: r.state, stateReason: r.stateReason, rank: r.rank, delta: r.delta, score: r.score, post: r.post, se: r.se, regAdj: r.regAdj, eHist: r.hist.expR, nHist: r.hist.n, src: r.hist.source, regStatus: r.hist.status, nFwd: r.fwd.length, eFwd: r.fwd.length ? r.fwd.reduce((a, b) => a + b, 0) / r.fwd.length : null }));
    L.rankings.push({ t: now, why, top: L.ranking.filter((r) => r.rank).slice(0, 8).map((r) => ({ id: r.id, rank: r.rank, score: r.score })) });
    if (L.rankings.length > 60) L.rankings.splice(0, L.rankings.length - 60);
    const moves = L.ranking.filter((r) => r.delta).slice(0, 3).map((r) => `${r.name}: ${r.delta > 0 ? "↑" : "↓"}${Math.abs(r.delta)} → Platz ${r.rank}`);
    log(s, now, "STRATEGY RE-RANKING", `Rangliste aktualisiert (${why}) · Platz 1: ${(L.ranking.find((r) => r.rank === 1) || {}).name || "—"}${moves.length ? " · " + moves.join(" · ") : ""}`);
  }

  // ───────────── Haupt-Schritt je geschlossener Kerze ─────────────
  /**
   * @param ctx { now, bars (geschlossen, ≥ 250), histBars (längere Historie für Replay, optional = bars), price, dataGate {ok, reason, status},
   *              eurusd, evidence {id: {expR, n, sd, pMeanLE0, regimeExp, mddP95, status}}, cost, killSwitch, goldHours, params }
   */
  function onBar(s, ctx) {
    const now = ctx.now, bars = ctx.bars, n = bars.length;
    ctx.histBars = ctx.histBars && ctx.histBars.length >= n ? ctx.histBars : bars;
    if (!n) return s;
    const last = bars[n - 1];
    const newBar = last.time !== s.lastBar;
    // 1) DATA CHECK
    log(s, now, "DATA CHECK", `Datenstatus ${ctx.dataGate.status || "?"}${ctx.dataGate.ok ? "" : " – " + ctx.dataGate.reason}`, ctx.dataGate.ok ? "info" : "warn");
    // 2) MARKET SCAN
    log(s, now, "MARKET SCAN", `${s.market} ${s.tf / 60} min: Kerze ${new Date(last.time * 1000).toISOString().slice(11, 16)} UTC geschlossen @ ${f2(last.close)} · ${n} Kerzen`);
    // 3) REGIME
    const ind = indicators(bars), regs = Lab.regimes(bars, ind.atr), reg = regs[n - 1];
    const regime = (reg.labels || ["UNKNOWN"])[0];
    log(s, now, "REGIME DETECTION", `Regime ${reg.labels.join(" + ")}${Number.isFinite(reg.er) ? ` (Effizienz ${f2(reg.er)}, ATR-Perzentil ${Math.round(reg.volPct * 100)} %)` : ""}`);
    // 4) PATTERNS
    const sc = PAT.scan(bars, { k: (ctx.params && ctx.params.k) || 4 });
    const active = sc.patterns.filter((p) => !p.closedStatus || p.endIdx >= n - 30).slice(-12);
    const brk = sc.patterns.filter((p) => p.bIdx === n - 1);
    s.patternsSeen = active.map((p) => ({ id: p.id, type: p.type, name: p.name, status: p.status, dir: p.dir, detTime: p.detTime }));
    log(s, now, "PATTERN DETECTION", `${sc.patterns.length} Formationen in ${n} Kerzen geprüft · ${active.filter((p) => p.status === "FORMING").length} in Bildung · ${active.filter((p) => p.closedStatus).length} kürzlich beendet` + (active.length ? ": " + active.slice(-3).map((p) => `${p.name} ${p.status}`).join(", ") : "") + (brk.length ? ` · Ausbruch jetzt: ${brk.map((p) => p.name).join(", ")}` : ""));
    // 5) POSITION MANAGEMENT (jede offene Position einzeln; Tagesende schließt alle)
    sync(s.acct);
    if (s.acct.positions.length) {
      for (const ps of s.acct.positions.slice()) {
        let closed = null; if (ps.stepR === undefined && ctx.stepR) ps.stepR = true; // Regel gilt auch für bereits offene Positionen
        for (const b of bars) { if (b.time <= ps.checkedTo) continue; ps.checkedTo = b.time; closed = checkBar(s, ps, b, ctx); if (closed) break; }
        if (!closed && ctx.flat && Number.isFinite(ctx.price)) closed = closePos(s, ps, now, ctx.price, "Tagesende (Daytrading)", false, ctx);
        if (!closed) {
          const strat = Lab.STRATEGIES[ps.strategy];
          if (strat && !strat.pattern) {
            const st = strat.prepare(bars, Object.assign({}, strat.defaults, (s.params || {})[ps.strategy] || {}), { tf: s.tf, goldHours: ctx.goldHours, cost: ctx.cost });
            const o = strat.decide(st, n - 1, { dir: ps.dir, entry: ps.entry, stop: ps.stop, sl: ps.sl, entryIdx: bars.findIndex((b) => b.time >= ps.fillTime) });
            if (o && o.side === "exit" && Number.isFinite(ctx.price)) closed = closePos(s, ps, now, ctx.price, "Strategie-Ausstieg: " + o.reason, false, ctx);
          }
        }
        if (closed) { log(s, now, "TRADE CLOSED", `Trade #${closed.seq} geschlossen (${closed.reason}) @ ${f2(closed.exitPrice)} → ${f2(closed.r)} R / ${f2(closed.pnlEur)} €`, closed.r >= 0 ? "ok" : "bad", closed.id); afterClose(s, closed, ctx); }
        else log(s, now, "POSITION MANAGEMENT", `Position #${ps.seq} ${ps.dir === 1 ? "Long" : "Short"} überwacht · Stop ${f2(ps.sl)} · MFE ${f2(ps.mfeR)} R · MAE ${f2(ps.maeR)} R`);
      }
    } else log(s, now, "POSITION MANAGEMENT", "keine offene Position");
    // PAUSED-Strategien nach 50 Kerzen erneut prüfen (→ WATCH)
    if (newBar) for (const [id, st] of Object.entries(s.learn.states)) if (st.state === "PAUSED") { st.pausedBars = (st.pausedBars || 0) + 1; if (st.pausedBars >= 50) { st.state = "WATCH"; st.since = now; st.reason = "Pause abgelaufen (50 Kerzen) – unter Beobachtung"; s.learn.adaptations.push({ t: now, kind: "STATUS", strategy: id, from: "PAUSED", to: "WATCH", reason: st.reason }); log(s, now, "ADAPTIVE LEARNING", `${id}: PAUSED → WATCH (${st.reason})`); } }
    // Replay-Evidenz für Strategien ohne Lab-Ergebnis (einmal je 50 Kerzen)
    if (!s.learn.replayAt || n && last.time - s.learn.replayAt >= 50 * s.tf) {
      const hb = ctx.histBars; if (hb.length > 250) { const hi = indicators(hb), hr = Lab.regimes(hb, hi.atr); for (const id of (s.only && s.only.length ? s.only : Object.keys(Lab.STRATEGIES))) if (Lab.STRATEGIES[id] && !(ctx.evidence && ctx.evidence[id] && Number.isFinite(ctx.evidence[id].expR)) && !(Lab.STRATEGIES[id].tfs && !Lab.STRATEGIES[id].tfs.includes(s.tf))) replay(s, id, ctx, hi, hr); }
      s.learn.replayAt = last.time;
    }
    // 6) STRATEGY SELECTION
    rerank(s, ctx, regime, "Kerzenschluss");
    { const R = s.learn.ranking, act = R.filter((r) => r.rank), exc = R.filter((r) => r.state === "EXCLUDED"), pau = R.filter((r) => r.state === "PAUSED");
      log(s, now, "STRATEGY SELECTION", `${act.length} Strategien im Ranking (${act.filter((r) => r.state === "WATCH").length} WATCH) · ${pau.length} pausiert · ${exc.length} ausgeschlossen${s.learn.filters.length ? ` · ${s.learn.filters.length} Lernfilter aktiv` : ""}`); }
    s.lastBar = last.time;
    const decision = { t: now, bar: last.time, trade: false, reasons: [], candidates: [] };
    s.decision = decision;
    if (s.mode !== "RUNNING") { decision.reasons.push(s.mode === "PAUSED" ? "Agent pausiert – keine neuen Einstiege" : "Agent gestoppt"); log(s, now, "NEXT SCAN", decision.reasons[0]); s.updated = now; return s; }
    const L0 = ctx.limits || {}, maxPos = L0.maxPositions || 1, openRiskPct = s.acct.positions.reduce((x, p) => x + p.riskEur, 0) / s.acct.balance * 100;
    if (ctx.flat) { decision.reasons.push("Tagesende – Daytrading: keine neuen Einstiege"); log(s, now, "NEXT SCAN", decision.reasons[0]); s.updated = now; return s; }
    if (ctx.noEntry) { decision.reasons.push(ctx.noEntry); log(s, now, "NEXT SCAN", ctx.noEntry); s.updated = now; return s; } // z. B. „wartet auf Beleg“ (requireQualified)
    if (s.acct.positions.length >= maxPos) { decision.reasons.push(`${s.acct.positions.length} Positionen offen – Maximum ${maxPos}`); log(s, now, "NEXT SCAN", decision.reasons[0]); s.updated = now; return s; }
    const newRiskPct = L0.stakeEur ? L0.stakeEur / s.acct.balance * 100 : (L0.riskPct || 1);
    if (L0.maxOpenRiskPct && openRiskPct + newRiskPct > L0.maxOpenRiskPct + 1e-9) { decision.reasons.push(`Offenes Risiko ${openRiskPct.toFixed(1)} % + neuer Trade > ${L0.maxOpenRiskPct} %`); log(s, now, "NEXT SCAN", decision.reasons[0]); s.updated = now; return s; }
    if (!ctx.dataGate.ok) { decision.reasons.push("Daten: " + ctx.dataGate.reason); log(s, now, "SETUP EVALUATION", "Kein Trade – Datenqualität unzureichend", "warn"); log(s, now, "NEXT SCAN", "warte auf nächste Kerze"); s.updated = now; return s; }
    // 7) SETUP EVALUATION
    const fresh = now - (last.time + s.tf) <= Math.max(s.tf, 900);
    const cands = [];
    for (const r of s.learn.ranking) {
      if (!r.rank) continue;
      const strat = Lab.STRATEGIES[r.id]; let o = null, patternId = null;
      if (strat.pattern) { const x = brk.find((p) => p.type === strat.pattern); if (x) { o = strat.decide({ bars, byB: new Map([[n - 1, x]]) }, n - 1, null); patternId = x.id; } }
      else { const bt = Lab.backtest(strat, bars, (s.params || {})[r.id] || {}, { tf: s.tf, goldHours: ctx.goldHours }, ctx.cost); if (bt.lastOrder && bt.lastOrder.side === "entry") o = bt.lastOrder; else if (bt.lastOrder && bt.lastOrder.side === "observe" && newBar && fresh) log(s, now, "SETUP EVALUATION", `Beobachtet: ${bt.lastOrder.tag}`, "info"); }
      if (!o) continue;
      const feat = featuresAt(bars, ind, regs, n - 1, o.dir, o.stop, last.close);
      const filt = s.learn.filters.find((f) => f.strategy === r.id && feat[f.key] === f.value);
      cands.push({ id: r.id, name: r.name, rank: r.rank, score: r.score, order: o, patternId, features: feat, filter: filt || null });
    }
    decision.candidates = cands.map((c) => ({ id: c.id, name: c.name, rank: c.rank, dir: c.order.dir, stop: c.order.stop, tag: c.order.tag, filter: c.filter ? c.filter.reason : null }));
    const blockedAll = !s.learn.ranking.some((r) => r.rank);
    if (!cands.length) { decision.reasons.push(blockedAll ? "Gesperrt: " + ((s.learn.ranking[0] || {}).stateReason || "keine handelbare Strategie") : "Keine Strategie mit frischem Signal auf dieser Kerze"); log(s, now, "SETUP EVALUATION", "Kein Setup – keine Strategie signalisiert auf dieser Kerze"); log(s, now, "NEXT SCAN", "Kein Trade."); s.updated = now; return s; }
    log(s, now, "SETUP EVALUATION", `${cands.length} Signal(e): ${cands.map((c) => `${c.name} (${c.order.dir === 1 ? "Long" : "Short"}, Platz ${c.rank})`).join(", ")}`);
    if (!newBar) { decision.reasons.push("Analyse ohne Ausführung – diese Kerze wurde bereits ausgewertet (kein doppelter Einstieg)"); log(s, now, "SETUP EVALUATION", decision.reasons[0]); s.updated = now; return s; }
    if (!fresh) { decision.reasons.push("Signal zu spät erkannt – verfallen (kein rückwirkender Einstieg)"); log(s, now, "SETUP EVALUATION", "Signale verfallen: Kerzenschluss zu lange her", "warn"); s.updated = now; return s; }
    // 8) RISK CHECK + 9) PAPER EXECUTION
    const fx = ctx.eurusd > 0 ? ctx.eurusd : 1, price = ctx.price, c = ctx.cost;
    for (const cd of cands) {
      if (ctx.blockDir && cd.order.dir === ctx.blockDir.dir) { const m = `${cd.name}: ${cd.order.dir === 1 ? "Long" : "Short"} gesperrt – ${ctx.blockDir.reason}`; decision.reasons.push(m); log(s, now, "SETUP EVALUATION", m, "warn"); continue; } // gemeinsames Konto: nicht gegeneinander handeln
      if (cd.filter) { decision.reasons.push(`${cd.name}: Lernfilter – ${cd.filter.reason}`); log(s, now, "SETUP EVALUATION", `${cd.name} blockiert durch Lernfilter (${Learn.FEATURE_NAME[cd.filter.key]} „${cd.filter.value}“)`, "warn", cd.filter.id); continue; }
      const o = cd.order;
      if (!Number.isFinite(price) || (o.dir === 1 ? price <= o.stop : price >= o.stop)) { decision.reasons.push(`${cd.name}: Kurs bereits jenseits des Stops – ungültig`); log(s, now, "SETUP EVALUATION", `${cd.name}: INVALIDATED (Kurs jenseits des Stops)`, "warn"); continue; }
      const riskDist = Math.abs(price - o.stop);
      if (Lab.STRATEGIES[cd.id].base && ctx.minNetR) { // 3R-Versionen: Ziel auf den echten Einstieg und die echten Kosten beziehen
        const cpu = c.spread + 2 * c.slippage + 2 * ((c.commissionPct || 0) + (c.slipPct || 0)) / 100 * price;
        o.targets = [{ r: (ctx.minNetR * (riskDist + cpu) + cpu) / riskDist, frac: 1 }];
        if (ctx.beR > 0) o.targets.unshift({ r: ctx.beR, frac: 0, be: true }); // Break-even: Stop auf Einstand ab +beR (gemessen, docs/BOTS.md 4.11)
      }
      const targets = (o.targets || []).map((t) => price + o.dir * t.r * riskDist);
      const rc = Risk.evaluate({ dir: o.dir, entry: price, sl: o.stop, targets, noTarget: !targets.length, spread: c.spread, slippage: c.slippage + (c.slipPct || 0) / 100 * price, commissionPct: c.commissionPct || 0, time: now, dataStatus: ctx.dataGate.status },
        { balance: s.acct.balance, peak: s.acct.peak, open: s.acct.positions.map((x) => ({ units: x.units * x.left, entry: x.entry, riskEur: x.riskEur, fillTime: x.fillTime })), closed: s.acct.closed.map((t) => ({ exitTime: t.exitTime, entryTime: t.fillTime, pnlEur: t.pnlEur })), killSwitch: !!ctx.killSwitch, eurusd: fx },
        Object.assign({ maxPositions: 1, minRR: 1.0 }, ctx.limits || {}));
      if (!rc.ok) { decision.reasons.push(`${cd.name}: Risk-Engine – ${rc.reasons[0]}`); log(s, now, "RISK CHECK", `${cd.name} abgelehnt: ${rc.reasons.join("; ")}`, "warn"); continue; }
      log(s, now, "RISK CHECK", `${cd.name}: freigegeben · ${rc.sizing.stake ? `Einsatz ${f2(rc.sizing.stake.stakeEur)} € · Hebel ${rc.sizing.stake.leverage}× · Verlust am Stop ${f2(rc.sizing.stake.lossAtStopEur)} € (${Math.round(rc.sizing.stake.lossShare * 100)} % des Einsatzes)` : `Risiko ${f2(rc.sizing.riskEur)} €`} · Kosten ${f2(rc.sizing.costR)} R${rc.warnings.length ? " · " + rc.warnings[0] : ""}`, "ok");
      const strat = Lab.STRATEGIES[cd.id], a = s.acct;
      a.seq++;
      const np = { id: `${s.market}-${s.tf}-${now}-${a.seq}`, seq: a.seq, strategy: cd.id, strategyName: cd.name, version: strat.version, pattern: strat.pattern ? PAT.CATALOG[strat.pattern].name : null, patternId: cd.patternId,
        dir: o.dir, signalTime: last.time, signalPrice: last.close, fillTime: now, entry: price, stop: o.stop, sl: o.stop, risk: riskDist, stepR: !!ctx.stepR, units: rc.sizing.units, riskEur: rc.sizing.units * riskDist / fx, fx,
        left: 1, realized: 0, costR: sideCost(c, price) / riskDist, slipPx: slipOnly(c, price), targets: (o.targets || []).map((t) => ({ price: price + o.dir * t.r * riskDist, frac: t.frac, be: !!t.be, done: false })),
        maxBars: o.maxBars || 0, barsHeld: 0, checkedTo: last.time, mfeR: 0, maeR: 0, features: cd.features, regime: reg.labels, dataStatus: ctx.dataGate.status, riskOk: true, tag: o.tag, draw: o.draw || null, params: (s.params || {})[cd.id] || null, lev: rc.sizing.leverageSet || null, margin: rc.sizing.marginEur || null };
      a.positions.push(np); sync(a);
      decision.trade = true; decision.opened = np.id;
      log(s, now, "PAPER EXECUTION", `Paper-Trade #${a.seq} eröffnet: ${o.dir === 1 ? "Long" : "Short"} ${cd.name} @ ${f2(price)} (Signal ${f2(last.close)}) · Stop ${f2(o.stop)}${targets.length ? " · Ziel " + f2(targets[targets.length - 1]) : " · Ausstieg per Strategieregel"} · ${rc.sizing.units.toFixed(4)} Einheiten · offen ${a.positions.length}/${maxPos}`, "ok", np.id);
      break;
    }
    if (!decision.trade) log(s, now, "NEXT SCAN", "Kein Trade: " + (decision.reasons[0] || "—"));
    else log(s, now, "NEXT SCAN", "warte auf nächste Kerze");
    s.updated = now;
    return s;
  }

  /** Zusammenfassung der Agenten-Leistung (nur echte geschlossene Paper-Trades). */
  function performance(s) {
    const tr = s.acct.closed, rs = tr.map((t) => t.r);
    const w = Learn.windows(rs);
    let eq = s.acct.start; const curve = [{ t: s.created, v: eq }]; for (const t of tr) { eq = t.balanceAfter; curve.push({ t: t.exitTime, v: eq }); }
    return { trades: tr.length, balance: s.acct.balance, pnl: s.acct.balance - s.acct.start, pnlPct: (s.acct.balance / s.acct.start - 1) * 100, fees: tr.reduce((a, t) => a + (t.costEur || 0), 0), windows: w, curve,
      wins: tr.filter((t) => t.pnlEur > 0).length, losses: tr.filter((t) => t.pnlEur < 0).length, ddPct: s.acct.peak > 0 ? (s.acct.peak - s.acct.balance) / s.acct.peak * 100 : 0 };
  }
  /** Persistierbarer Zustand (ohne Replay-Cache, der jederzeit neu berechnet werden kann). */
  function serialize(s) { return JSON.stringify(s, function (k, v) { if (k === "histCache") return {}; if (k === "pos" && this && Array.isArray(this.positions)) return undefined; return v; }); }
  function restore(json, now) {
    const s = typeof json === "string" ? JSON.parse(json) : json;
    if (!s || s.v !== 1) return null;
    if (!Array.isArray(s.acct.positions)) s.acct.positions = s.acct.pos ? [s.acct.pos] : []; // Migration (eine Position → Liste)
    sync(s.acct); s.params = s.params || {};
    if (now) log(s, now, "CONTROL", `Neustart: Zustand geladen (Modus ${s.mode}, ${s.acct.closed.length} Trades${s.acct.pos ? ", Position offen" : ""})`);
    return s;
  }
  /**
   * Sichtbarer Roboter-Zustand – ausschließlich aus dem echten Zustand abgeleitet:
   * IDLE, SCANNING, ANALYZING, PATTERN DETECTED, SETUP, PAPER TRADE ACTIVE, MONITORING, LEARNING, RISK BLOCKED, MARKET CLOSED, DATA ERROR
   */
  function robotState(s, nowS) {
    if (s.mode === "STOPPED") return "IDLE";
    const L = s.log, last = L[L.length - 1], recent = (step, sec) => L.some((l) => l.step === step && nowS - l.t <= sec);
    const dc = [...L].reverse().find((l) => l.step === "DATA CHECK");
    if (dc && dc.level !== "info") return /Markt geschlossen/.test(dc.msg) ? "MARKET CLOSED" : "DATA ERROR"; // Wochenende/Handelspause: Daten ok, Markt zu
    if (recent("ADAPTIVE LEARNING", 90)) return "LEARNING";
    if (s.acct.pos) return recent("PAPER EXECUTION", 90) ? "PAPER TRADE ACTIVE" : "MONITORING";
    if (s.learn.ranking.length && !s.learn.ranking.some((r) => r.rank)) return "RISK BLOCKED";
    if (recent("RISK CHECK", 300) && [...L].reverse().find((l) => l.step === "RISK CHECK").level === "warn" && !(s.decision && s.decision.trade)) return "RISK BLOCKED";
    if (s.decision && s.decision.candidates && s.decision.candidates.length && nowS - s.decision.t < s.tf) return "SETUP";
    if (s.patternsSeen && s.patternsSeen.some((p) => p.status === "FORMING" || p.status === "CONFIRMED")) return "PATTERN DETECTED";
    if (last && ["REGIME DETECTION", "PATTERN DETECTION", "STRATEGY SELECTION", "SETUP EVALUATION"].includes(last.step) && nowS - last.t < 20) return "ANALYZING";
    return "SCANNING";
  }
  return { VERSION, STEPS, newState, control, onBar, onTick, performance, serialize, restore, closePos, checkBar, rerank, robotState, evidenceOk, sync, note: log };
});
