/*
 * megamind-ui.js – sichtbare MEGAMIND-Oberfläche: schwebender Roboter, Kontroll-Panel, Live-Log, Adaptive Learning,
 * Pattern Library und die Agenten-Schleife im Browser. Wird von app.js mit init(api) gestartet.
 *
 * Ehrlich: Die Schleife läuft, solange die App geöffnet ist (Browser/iPad im Vordergrund). Beim erneuten Öffnen
 * werden offene Positionen gegen die inzwischen geschlossenen Kerzen geprüft (Stop zuerst); neue Einstiege gibt es
 * nie rückwirkend. Alle Log-Einträge stammen aus echten Schritten (megamind.js) – es gibt keine Animation ohne Prozess.
 */
(function (root) {
  "use strict";
  const KEY = "toi.megamind.v1";
  let A = null, S = null, timer = null, busy = false, hist = null, histKey = "", lastRestMs = 0, lastError = null, panelTab = "micro", lastNotified = 0, microSel = 0, microDet = {}, microBusy = false, swingSel = 0, swingData = null, swingBusy = false, swingDet = {};
  const $ = (id) => document.getElementById(id);
  const f2 = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d).replace(".", ",") : "—");
  const sg = (x, d = 2) => (Number.isFinite(x) ? (x > 0 ? "+" : "") + x.toFixed(d).replace(".", ",") : "—");
  const tm = (t) => (t ? new Date(t * 1000).toLocaleTimeString("de-DE", { hour: "2-digit", minute: "2-digit", second: "2-digit" }) : "—");
  const TFS = [300, 900, 1800, 3600, 14400];

  // ───────────── Persistenz ─────────────
  function load() {
    try { const raw = localStorage.getItem(KEY); if (raw) { const s = A.MM.restore(raw, A.nowS()); if (s) return s; } } catch (e) { /* leer */ }
    return A.MM.newState({ market: "GOLD", tf: 900, now: A.nowS() });
  }
  function save() { try { localStorage.setItem(KEY, A.MM.serialize(S)); } catch (e) { A.toast("MEGAMIND: Speichern im Browser nicht möglich"); } }

  // ───────────── Evidenz aus dem Strategy Lab ─────────────
  function evidence() {
    const R = A.research(); const out = {};
    if (!R) return out;
    for (const r of R.results.results || []) {
      if (r.market !== S.market && !(S.market === "XAUT" && r.market === "GOLD")) continue;
      if (r.tf !== S.tf) continue;
      const st = R.registry.strategies.find((x) => x.id === r.strategy), dep = st && st.deployments ? st.deployments[`${r.market}|${r.tf}`] : null;
      out[r.strategy] = { expR: r.oos.expR, n: r.oos.trades, sd: r.oos.sdR, pMeanLE0: r.monteCarlo ? r.monteCarlo.pMeanLE0 : NaN, regimeExp: r.regime, mddP95: r.monteCarlo ? r.monteCarlo.maxDD_p95 : NaN, status: dep ? dep.status : null };
    }
    return out;
  }
  function cost() { return A.costFor(S.market); }

  // ───────────── Agenten-Schleife ─────────────
  async function cycle(force) {
    if (busy) return; busy = true;
    try {
      const m = A.D.MARKETS[S.market], src = A.D.binance(m), tf = S.tf, now = A.nowS();
      const gold = !!m.goldHours, inView = (b) => !gold || A.TOI.sessionBar(b.time, tf);
      const k = `${S.market}|${tf}`;
      if (!hist || histKey !== k) { hist = await src.history(tf, 3000); histKey = k; lastRestMs = Date.now(); }
      else {
        const fr = await src.latest(tf); lastRestMs = Date.now();
        for (const b of fr) { const i = hist.length - 1; if (hist[i].time === b.time) hist[i] = b; else if (b.time > hist[i].time) hist.push(b); }
        if (hist.length > 3600) hist = hist.slice(-3000);
      }
      lastError = null;
      const closed = hist.filter((b) => b.time + tf <= now && inView(b));
      const forming = hist[hist.length - 1];
      const price = forming && forming.time + tf > now ? forming.close : closed.length ? closed[closed.length - 1].close : NaN;
      const valid = A.D.validateBars(closed.slice(-1000), tf, gold ? (t, f) => A.TOI.sessionBar(t, f) : null);
      const ds = A.D.dataStatus({ now: Date.now(), lastRestMs, lastTickMs: lastRestMs, validation: valid, streamState: "open", online: navigator.onLine, lastError, marketOpen: !gold || A.TOI.goldOpen(now) });
      const gate = A.D.signalsAllowed(ds, tf);
      const ctx = { now, bars: closed.slice(-900), histBars: closed, price, dataGate: { ok: gate.ok, reason: gate.reason || "", status: ds.status }, eurusd: A.eurusd(), evidence: evidence(), cost: cost(), killSwitch: A.killSwitch(), goldHours: gold };
      const before = S.acct.closed.length, hadPos = !!S.acct.pos;
      const lastClosed = closed.length ? closed[closed.length - 1].time : null;
      if (closed.length >= 250 && (force || lastClosed !== S.lastBar)) A.MM.onBar(S, ctx);
      else if (S.acct.pos) A.MM.onTick(S, ctx);
      // Benachrichtigungen bei echten Ereignissen
      for (const t of S.acct.closed.slice(before)) A.toast(`MEGAMIND Trade #${t.seq}: ${t.analysis ? t.analysis.result : ""} ${A.eur(t.pnlEur, true)} (${sg(t.r)} R) · ${t.strategyName}`, 6000);
      if (!hadPos && S.acct.pos) A.toast(`MEGAMIND eröffnet Paper-Trade #${S.acct.pos.seq}: ${S.acct.pos.dir === 1 ? "Long" : "Short"} @ ${A.px(S.acct.pos.entry)} · ${S.acct.pos.strategyName}`, 6000);
      save();
    } catch (e) {
      lastError = String(e.message || e);
      S.log.push({ t: A.nowS(), step: "DATA CHECK", msg: "Datenabruf fehlgeschlagen: " + lastError, level: "bad" }); save();
    } finally { busy = false; renderFab(); if (isOpen()) renderPanel(); A.agentChanged && A.agentChanged(); }
  }
  function ensureLoop() {
    const want = S.mode === "RUNNING" || S.mode === "PAUSED";
    if (want && !timer) { timer = setInterval(() => cycle(false), 10000); cycle(false); }
    if (!want && timer) { clearInterval(timer); timer = null; }
  }
  function control(cmd) {
    const price = hist && hist.length ? hist[hist.length - 1].close : NaN;
    if (cmd === "STOP" && S.acct.pos && !confirm("MEGAMIND stoppen? Die offene Paper-Position wird zum aktuellen Kurs geschlossen.")) return;
    A.MM.control(S, cmd, { now: A.nowS(), price, cost: cost(), histBars: null, evidence: evidence() });
    save(); ensureLoop(); renderFab(); renderPanel(); A.agentChanged && A.agentChanged();
  }

  // ───────────── DOM ─────────────
  const ROBOT = `<svg viewBox="0 0 64 64" aria-hidden="true"><defs><linearGradient id="mmG" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#22d3ee"/><stop offset="1" stop-color="#8b5cf6"/></linearGradient></defs><path d="M32 6 54 19v26L32 58 10 45V19Z" fill="none" stroke="url(#mmG)" stroke-width="3"/><rect x="20" y="24" width="24" height="16" rx="6" fill="none" stroke="#cfe9ff" stroke-width="2.6"/><circle class="eye" cx="27" cy="32" r="2.6" fill="#22d3ee"/><circle class="eye" cx="37" cy="32" r="2.6" fill="#22d3ee"/><path d="M32 14v8" stroke="#cfe9ff" stroke-width="2.6" stroke-linecap="round"/></svg>`;
  function buildDom() {
    const fab = document.createElement("button");
    fab.id = "mmFab"; fab.type = "button"; fab.setAttribute("aria-label", "MEGAMIND öffnen"); fab.innerHTML = ROBOT + '<span id="mmFabDot"></span><span class="s" id="mmFabState">IDLE</span>';
    document.body.appendChild(fab);
    const p = document.createElement("aside");
    p.id = "mmPanel"; p.hidden = true; p.setAttribute("aria-label", "MEGAMIND");
    p.innerHTML = `
      <div class="mmHead"><span class="mmLogo">${ROBOT}</span><div><b>MEGAMIND</b><div class="mu" id="mmSub"></div></div><button class="ibtn" id="mmClose" type="button" aria-label="Schließen">✕</button></div>
      <div class="mmCtl">
        <button class="btn pri" data-mm="START" type="button">▶ START AUTONOMOUS PAPER MODE</button>
        <button class="btn" data-mm="PAUSE" type="button" id="mmPause">❚❚ PAUSE</button>
        <button class="btn" data-mm="STOP" type="button">■ STOP</button>
        <button class="btn" data-mm="ANALYZE" type="button">⟳ ANALYZE NOW</button>
        <button class="btn" data-mm="DRAW" type="button">✎ DRAW PATTERNS</button>
        <button class="btn" data-mm="CLEAR" type="button">⌫ CLEAR / HIDE DRAWINGS</button>
      </div>
      <div class="mmTabs" role="tablist">
        <button data-tab="swing" type="button">Multi-Markt</button><button data-tab="micro" type="button">Micro-Scalper</button><button data-tab="gen2" type="button">Gen 2 · Order Flow</button><button data-tab="over" type="button">Übersicht</button><button data-tab="bots" type="button">Bots</button><button data-tab="live" type="button">Live</button><button data-tab="setup" type="button">Setup</button><button data-tab="trade" type="button">Trade</button>
        <button data-tab="learn" type="button">Learning</button><button data-tab="perf" type="button">Performance</button><button data-tab="strat" type="button">Strategien</button>
        <button data-tab="risk" type="button">Risiken</button><button data-tab="analysis" type="button">Analyse</button><button data-mm="LIB" type="button">Patterns →</button>
      </div>
      <div class="mmBody" id="mmBody"></div>`;
    document.body.appendChild(p);
    fab.addEventListener("click", () => { p.hidden = !p.hidden; if (!p.hidden) renderPanel(); });
    $("mmClose").addEventListener("click", () => { p.hidden = true; });
    p.addEventListener("click", (e) => {
      const b = e.target.closest("[data-mm]"); if (b) { action(b.dataset.mm); return; }
      const mi = e.target.closest("[data-micro]"); if (mi) { microSel = +mi.dataset.micro; renderPanel(); return; }
      const si = e.target.closest("[data-swing]"); if (si) { swingSel = +si.dataset.swing; renderPanel(); return; }
      const t = e.target.closest("[data-tab]"); if (t) { panelTab = t.dataset.tab; renderPanel(); return; }
      const st = e.target.closest("[data-set]"); if (st) return;
      const tr = e.target.closest("[data-trade]"); if (tr) { const x = S.acct.closed.find((q) => q.id === tr.dataset.trade); if (x) showTrade(x); }
      const pt = e.target.closest("[data-pat]"); if (pt) A.focusPattern(pt.dataset.pat);
    });
    p.addEventListener("change", (e) => {
      const el = e.target.closest("[data-set]"); if (!el) return;
      if (S.mode !== "STOPPED") { A.toast("Einstellungen nur im gestoppten Zustand änderbar"); renderPanel(); return; }
      if (S.acct.pos) { A.toast("Erst die offene Position schließen (STOP)"); renderPanel(); return; }
      if (el.dataset.set === "market") S.market = el.value; if (el.dataset.set === "tf") S.tf = +el.value; if (el.dataset.set === "book") S.book = el.value;
      S.lastBar = null; S.learn.histCache = {}; hist = null; save(); renderPanel(); renderFab();
    });
  }
  function action(a) {
    if (a === "START") control(S.mode === "PAUSED" ? "RESUME" : "START");
    else if (a === "PAUSE") control(S.mode === "PAUSED" ? "RESUME" : "PAUSE");
    else if (a === "STOP") control("STOP");
    else if (a === "ANALYZE") { A.liveAnalysis(true); panelTab = "analysis"; cycle(true); renderPanel(); }
    else if (a === "DRAW") { A.setDraw(true); A.go("chart"); A.liveAnalysis(true); panelTab = "analysis"; renderPanel(); }
    else if (a === "CLEAR") { A.setDraw(false); A.toast("Zeichnungen ausgeblendet"); }
    else if (a === "LIB") { A.go("pat"); }
    else if (a === "BOTS") { $("mmPanel").hidden = true; A.go("bots"); }
  }
  const isOpen = () => $("mmPanel") && !$("mmPanel").hidden;
  /** Sichtbarer Zustand: Server-Bots (falls verbunden) und der Browser-Agent – aus echten Zuständen, nie animiert ohne Prozess. */
  const RANK = ["DATA ERROR", "PAPER TRADE ACTIVE", "MONITORING", "SETUP", "LEARNING", "PATTERN DETECTED", "ANALYZING", "SCANNING", "RISK BLOCKED", "MARKET CLOSED", "IDLE"];
  function robot() {
    const local = A.MM.robotState(S, A.nowS()), srv = A.server && A.server();
    const st = [local].concat(srv ? [srv.state] : []).sort((a, b) => RANK.indexOf(a) - RANK.indexOf(b))[0];
    return { state: st, local, srv };
  }
  function renderFab() {
    const dot = $("mmFabDot"); if (!dot) return;
    const r = robot();
    $("mmFab").dataset.mode = r.srv && r.srv.state !== "IDLE" ? "RUNNING" : S.mode; $("mmFab").dataset.state = r.state;
    const fl = A.flow && A.flow(), pd = fl && fl.prediction; $("mmFabState").textContent = pd ? `v2 ${pd.p >= 0.5 ? "↑" + Math.round(pd.p * 100) : "↓" + Math.round((1 - pd.p) * 100)}%` : r.state;
    dot.title = S.mode;
    $("mmFab").title = `MEGAMIND · ${r.state}${r.srv ? ` · Server: ${r.srv.bots.length} Bots, ${r.srv.open} offen` : " · Server nicht verbunden"} · Browser-Agent: ${S.mode}`;
    const nv = document.getElementById("mmNavState"); if (nv) nv.textContent = r.state === "IDLE" ? "" : r.state.split(" ")[0];
  }

  // ───────────── MEGAMIND v2 · Gen 2 (Order Flow, Auction Market Theory, Liquidity Intelligence) ─────────────
  const k$ = (v) => (Number.isFinite(v) ? (Math.abs(v) >= 1e6 ? f2(v / 1e6, 2) + " Mio $" : Math.abs(v) >= 1e3 ? f2(v / 1e3, 0) + "k $" : f2(v, 0) + " $") : "—");
  const pc = (v, d = 0) => (Number.isFinite(v) ? f2(v, d) + " %" : "—");
  const tmS = (t) => (t ? new Date(t * 1000).toLocaleTimeString("de-DE", { hour: "2-digit", minute: "2-digit" }) : "—");
  function pGen2() {
    const mk = A.market ? A.market() : "GOLD", fl = A.flow ? A.flow() : null, err = A.flowErr ? A.flowErr() : null;
    if (mk !== "GOLD" && mk !== "EURUSD") return `<div class="hint">MEGAMIND v2 (Order Flow) rechnet für <b>Gold (eToro)</b> und <b>EUR/USD</b>. Im Chart oben einen der beiden Märkte wählen.</div>`;
    if (!fl || fl.market !== mk) return `<div class="hint">${err ? '<span class="no">Server: ' + A.esc(err) + "</span>" : "Lade Order-Flow-Daten vom Server …"}</div>`;
    if (fl.note) return `<div class="hint">${A.esc(fl.note)}</div>`;
    const P = fl.prediction, mo = fl.model || {}, pre = mo.pre, live = mo.live || {}, w = fl.who || {}, X = (v) => A.px(v);
    const up = P ? P.p : NaN, dirTxt = !P ? "—" : P.dir > 0 ? "→ Long" : P.dir < 0 ? "→ Short" : "→ kein Trade (unter 58 %)";
    let h = `<h3>Vorhersage nächste ${fl.H} Stunden · ${mk === "GOLD" ? "Gold (eToro)" : "EUR/USD"}</h3>
      <div class="tiles"><div class="tile"><div class="k">Richtung</div><div class="v ${up >= 0.5 ? "ok" : "no"}">${P ? (up >= 0.5 ? "↑ " + Math.round(up * 100) : "↓ " + Math.round((1 - up) * 100)) + " %" : "—"}</div></div><div class="tile"><div class="k">Bot</div><div class="v" style="font-size:14px">${dirTxt}</div></div>
      <div class="tile"><div class="k">Treffer live</div><div class="v">${live.n ? pc(live.hitRate * 100) + ` <span class="mu" style="font-size:11px">(${live.n})</span>` : "—"}</div></div><div class="tile"><div class="k">Treffer Vortraining</div><div class="v">${pre ? pc(pre.hitRate * 100, 1) + ` <span class="mu" style="font-size:11px">(${pre.n})</span>` : "—"}</div></div></div>`;
    if (P && P.contrib) h += `<div class="mu" style="font-size:11.5px">Gründe (Beitrag zur Wahrscheinlichkeit): ${P.contrib.map((c) => `<span class="${c.c > 0 ? "ok" : "no"}">${A.esc(c.name)} ${c.c > 0 ? "↑" : "↓"}</span>`).join(" · ")} · Kerze ${tmS(P.time)}</div>`;
    h += `<div class="mu" style="font-size:11px">Wahrscheinlichkeit aus einem lernenden Modell (logistische Regression, lernt nach jeder Stunde aus dem eToro-Ergebnis). Treffer = Richtung über ${fl.H} h, nur Bewegungen über den Kosten. Keine Gewinnzusage. Die Bots „MEGAMIND v2“ handeln ab 58 %.</div>`;
    h += `<h3>Wer kauft, wer verkauft?</h3><div class="tiles"><div class="tile"><div class="k">letzte Stunde Käufer</div><div class="v ${w.lastBarBuyPct >= 50 ? "ok" : "no"}">${pc(w.lastBarBuyPct)}</div></div><div class="tile"><div class="k">24 h Käufer</div><div class="v">${pc(w.buyPct24)}</div></div><div class="tile"><div class="k">Aggressor 5 min</div><div class="v">${pc(w.aggrBuyPct5m)} Kauf</div></div><div class="tile"><div class="k">Delta / CVD</div><div class="v" style="font-size:13px">${k$(w.delta)} / ${k$(w.cvd)}</div></div></div>`;
    const pr = fl.profile, pt = fl.profileTrades;
    if (pr) h += `<h3>Wo wurde am meisten gehandelt? (Volume Profile)</h3><table class="mmT"><tr><th></th><th>${A.esc(pr.span)}</th><th>${pt ? A.esc(pt.span) : ""}</th></tr><tr><td>POC (meistes Volumen)</td><td>${X(pr.poc)}</td><td>${pt ? X(pt.poc) : "—"}</td></tr><tr><td>Value Area oben (VAH)</td><td>${X(pr.vah)}</td><td>${pt ? X(pt.vah) : "—"}</td></tr><tr><td>Value Area unten (VAL)</td><td>${X(pr.val)}</td><td>${pt ? X(pt.val) : "—"}</td></tr></table><div class="mu" style="font-size:11px">HVN (akzeptiert): ${pr.hvn.map(X).join(" · ") || "—"} · LVN (abgelehnt, schneller Durchlauf): ${pr.lvn.map(X).join(" · ") || "—"} · Käuferanteil ${pc(pr.buyShare * 100)}</div>`;
    const bk = fl.book;
    if (bk) h += `<h3>Wo sitzen die größten offenen Orders? (Orderbuch)</h3><div class="mu" style="font-size:11.5px">Ungleichgewicht ±0,25 %: <b class="${bk.imbalance > 0 ? "ok" : "no"}">${sg(bk.imbalance * 100, 0)} %</b> (Bid ${k$(bk.bidUsd)} · Ask ${k$(bk.askUsd)})</div><table class="mmT"><tr><th>Preis</th><th>Seite</th><th>Größe</th><th>× Median</th><th>steht seit</th></tr>${bk.walls.slice(0, 8).map((x) => `<tr><td>${X(x.p)}</td><td class="${x.side > 0 ? "ok" : "no"}">${x.side > 0 ? "Bid (Kauf)" : "Ask (Verkauf)"}</td><td>${k$(x.usd)}</td><td>${f2(x.strength, 1)}</td><td>${pc(x.persist * 100)} der Zeit</td></tr>`).join("")}</table>${bk.pulled.length ? `<div class="no" style="font-size:11.5px">Entfernte große Orders (mögliches Spoofing): ${bk.pulled.map((x) => `${x.side > 0 ? "Bid" : "Ask"} ${X(x.p)} (${k$(x.usd)})`).join(" · ")}</div>` : ""}`;
    h += `<h3>Wo liegen Stopps und Liquidationen?</h3><table class="mmT"><tr><th>Preis</th><th>was</th><th>Gewicht</th></tr>${(fl.stops || []).slice(0, 8).map((z) => `<tr><td>${X(z.p)}</td><td class="${z.side > 0 ? "no" : "ok"}">${A.esc(z.why)}</td><td>${f2(z.w, 2)}</td></tr>`).join("")}${(fl.liquidations.zones || []).slice(0, 6).map((z) => `<tr><td>${X(z.p)}</td><td style="color:#d946ef">${A.esc(z.why)}</td><td>${k$(z.usd)}</td></tr>`).join("")}</table><div class="mu" style="font-size:11px">Stopps sind vermutet (Swing-Hochs/-Tiefs, gleiche Hochs/Tiefs, runde Zahlen). Liquidationen geschätzt aus Open-Interest-Zuwachs × typischem Hebel – nur mit Futures-Daten.</div>`;
    if (fl.liquidations.recent.length) h += `<div style="font-size:11.5px">Echte Liquidationen zuletzt: ${fl.liquidations.recent.slice(-6).map((l) => `<span class="${l.side > 0 ? "ok" : "no"}">${A.esc(l.what)} ${X(l.p)} ${k$(l.usd)}</span>`).join(" · ")}</div>`;
    h += `<h3>Absorption, Sweeps, Wechsel, Divergenzen</h3>${(fl.events || []).length ? `<table class="mmT">${fl.events.slice(-10).reverse().map((e) => `<tr><td>${tmS(e.t)}</td><td><b>${A.esc(e.kind)}</b></td><td class="${e.dir > 0 ? "ok" : "no"}">${A.esc(e.text)}${e.p ? " · " + X(e.p) : ""}</td></tr>`).join("")}</table>` : '<div class="hint">keine Ereignisse in den letzten 60 Stunden</div>'}`;
    const fp = (fl.footprint || []).slice(-3);
    if (fp.length) h += `<h3>Footprint (15 min, Bid × Ask je Preisstufe)</h3><div style="display:flex;gap:8px;overflow-x:auto">${fp.map((b) => { const lv = b.levels, mx = Math.max(1, ...lv.map((L) => L[1] + L[2])), im = new Map(b.imb.map((x) => [x[0], x[1]])); return `<table class="mmT" style="font-size:10.5px;white-space:nowrap"><tr><th colspan="2">${tmS(b.time)} · Δ <span class="${b.delta >= 0 ? "ok" : "no"}">${k$(b.delta)}</span>${b.stacked ? (b.stacked > 0 ? " · gestapelte Käufer-Imbalance" : " · gestapelte Verkäufer-Imbalance") : ""}</th></tr>${lv.slice(0, 18).map((L) => `<tr style="${L[0] === b.poc ? "outline:1px solid rgba(250,204,21,.6)" : ""}"><td>${X(L[0])}</td><td><span class="${im.get(L[0]) === -1 ? "no" : ""}" style="opacity:${0.4 + 0.6 * L[1] / mx}">${k$(L[1])}</span> × <span class="${im.get(L[0]) === 1 ? "ok" : ""}" style="opacity:${0.4 + 0.6 * L[2] / mx}">${k$(L[2])}</span></td></tr>`).join("")}</table>`; }).join("")}</div>`;
    const tp = fl.tape;
    if (tp) h += `<h3>Time & Sales (große Trades ≥ ${k$(tp.thresholdUsd)})</h3><div class="mu" style="font-size:11.5px">große Trades netto 15 min: <b class="${tp.largeNet15m >= 0 ? "ok" : "no"}">${sg((tp.largeNet15m || 0) * 100, 0)} %</b> · ${tp.trades6h} Trades in 6 h${tp.series.length ? ` · Serien: ${tp.series.slice(-3).map((x) => `<span class="${x.side > 0 ? "ok" : "no"}">${x.n}× ${x.side > 0 ? "Kauf" : "Verkauf"} ${k$(x.usd)}</span>`).join(" · ")}` : ""}</div><table class="mmT">${tp.large.slice(-8).reverse().map((x) => `<tr><td>${new Date(x.t).toLocaleTimeString("de-DE")}</td><td class="${x.side > 0 ? "ok" : "no"}">${x.side > 0 ? "Kauf (Aggressor)" : "Verkauf (Aggressor)"}</td><td>${X(x.p)}</td><td>${k$(x.usd)}</td></tr>`).join("")}</table>`;
    const fu = fl.futures;
    h += `<h3>Open Interest, Funding, Positionierung</h3>${fu && fu.symbol ? `<div style="font-size:12px">Kontrakt ${A.esc(fu.symbol)} · OI ${fu.oi ? k$(fu.oi.usd) : "—"} (${pc(fu.oiChange24h, 1)} in 24 h) · ${A.esc(fu.regime || "")} · Funding ${fu.funding ? f2(fu.funding.rate * 100, 4) + " %" : "—"}${fu.longShort ? ` · Konten long ${pc(fu.longShort.longPct)}` : ""} · Liquidations-Stream ${fu.liqStream ? "live" : "aus"}</div>` : `<div class="hint">${A.esc((fu && fu.note) || "—")}</div>`}`;
    h += `<h3>Options-Flow / Gamma</h3><div class="hint">${A.esc(fl.options)}</div>`;
    if (mo.weights) h += `<h3>Was MEGAMIND gelernt hat (Gewichte)</h3><table class="mmT"><tr><th>Merkmal</th><th>Gewicht</th><th>Treffer allein</th></tr>${Object.entries(mo.weights).map(([k, v]) => { const pf = mo.perFeature && mo.perFeature[k]; return `<tr><td>${A.esc(k)}</td><td class="${v > 0 ? "ok" : v < 0 ? "no" : ""}">${sg(v, 3)}</td><td>${pf && pf.n ? pc(pf.hit * 100) + ` (${pf.n})` : "—"}</td></tr>`; }).join("")}</table>`;
    h += `<div class="mu" style="font-size:11px;margin-top:8px">Datenquelle: ${A.esc(fl.proxy)}. Preise auf eToro umgerechnet (× ${f2(fl.ratio, 5)}). eToro selbst liefert für diese Märkte kein Volumen, kein Orderbuch und keine Trades.</div>`;
    return h;
  }

  // ───────────── MEGAMIND Micro-Profit-Capture (1m-Scalping, Server-Engine) ─────────────
  const usd = (v, s) => (Number.isFinite(v) ? (s && v > 0 ? "+" : "") + f2(v, 2) + " $" : "—");
  const STAT = { QUALIFIED: "ok", REJECTED: "no", "PAPER-TEST": "" };
  async function loadMicroDetail(id) {
    if (microBusy || (microDet[id] && Date.now() - microDet[id].at < 20000)) return; microBusy = true;
    try { const r = await fetch(`${A.serverUrl()}/api/micro/${id}`, { cache: "no-store" }); const j = await r.json(); if (j && j.summary) { microDet[id] = { at: Date.now(), j }; if (isOpen() && panelTab === "micro") renderPanel(); } }
    catch (e) { microDet[id] = { at: Date.now(), err: String(e.message || e) }; } finally { microBusy = false; }
  }
  function pMicro() {
    const srv = A.server && A.server(), list = srv && srv.micro ? srv.micro : [];
    if (!list.length) return `<div class="hint">${srv ? "Der Server meldet keine Micro-Bots (älterer Server-Stand?)." : "Server nicht verbunden – der Micro-Scalper läuft nur auf dem Server."}</div>`;
    const m = list[Math.min(microSel, list.length - 1)], det = microDet[m.id], k = m.konto || {}, mk = m.markt || {}, d = m.signal, ps = m.position, L = m.learning || {}, P = m.performance || {};
    loadMicroDetail(m.id);
    const X = (v) => A.px(v), pct = (v, n = 0) => (Number.isFinite(v) ? f2(v * 100, n) + " %" : "—");
    let h = `<div class="btnrow">${list.map((b, i) => `<button class="btn${i === microSel ? " pri" : ""}" type="button" data-micro="${i}">${A.esc(b.label || b.market)}</button>`).join("")}</div>`;
    h += `<div class="hint">1-Minuten-Scalping mit Netto-Gewinnziel je Trade. Ausführung: <b>${A.esc(m.exec)}</b>. LIVE (Echtgeld): <b class="no">${A.esc(m.live)}</b>. Wahrscheinlichkeiten stammen aus einem lernenden Modell und sind <b>keine Gewinnzusage</b>.</div>`;
    // KONTO
    h += `<h3>Konto</h3><div class="tiles"><div class="tile"><div class="k">Kontostand</div><div class="v">${usd(k.balance)}</div></div><div class="tile"><div class="k">Equity</div><div class="v">${usd(k.equity)}</div></div><div class="tile"><div class="k">Heute</div><div class="v ${(k.day || 0) >= 0 ? "ok" : "no"}">${usd(k.day, true)}</div></div><div class="tile"><div class="k">Gesamt seit ${usd(k.start)}</div><div class="v ${(k.total || 0) >= 0 ? "ok" : "no"}">${usd(k.total, true)}</div></div></div>
      <div class="mu" style="font-size:11.5px">Margin genutzt ${usd(k.marginUsed)} · verfügbar ${usd(k.available)} · Exposure ${usd(k.exposure)} · Hebel ≤ ${k.levMax}× (Obergrenze, kein Ziel) · Risiko je Trade ${f2(k.riskPct, 0)} % = ${usd(k.riskUsd)} · Modus <b>${A.esc(m.mode)}</b>${k.killed ? ` · <b class="no">Kill-Switch: ${A.esc(k.killReason || "")}</b>` : ""}</div>`;
    // MARKT
    const dq = mk.dq || {};
    h += `<h3>Markt</h3><dl class="kv"><dt>Kurs (eToro)</dt><dd>${X(mk.price)}</dd><dt>Regime</dt><dd>${A.esc(mk.regimeName || "—")} · ${A.esc(mk.dir || "")}</dd><dt>Volatilität</dt><dd>ATR(1m) ${X(mk.atr)} · Perzentil ${pct(mk.atrPct)}</dd>
      <dt>Spread</dt><dd>${Number.isFinite(mk.spread) ? mk.spread.toPrecision(3) : "—"} ${mk.spreadLive ? "(eToro live)" : "(Standardwert – kein Live-Spread)"} · normal ${mk.spreadNormal}</dd>
      <dt>Datenqualität</dt><dd><b>${A.esc(dq.level || "—")}</b> · eToro-Kurse ${dq.etoro ? "✓" : "✗"} · Order Flow (Binance-Stellvertreter) ${dq.flow ? "✓" : "✗"}${dq.flowErr ? " " + A.esc(dq.flowErr) : ""} · Orderbuch (Binance) ${dq.book ? "✓" : "✗"}</dd></dl>`;
    // SIGNAL
    const side = (v, t) => (v ? `<tr><td><b>${t}</b></td><td>${A.esc(v.name)} <span class="tag">${A.esc(v.tier || "")}</span> <span class="${STAT[v.status] || ""}">${A.esc(v.status)}</span></td><td>${pct(v.p)}${Number.isFinite(v.pBE) ? ` <span class="mu" style="font-size:10.5px">(Schwelle ${pct(v.pBE)})</span>` : ""}</td><td>${usd(v.netWin)}</td><td>${usd(v.maxLoss)}</td><td class="${v.ev > 0 ? "ok" : "no"}">${usd(v.ev, true)}</td><td>${A.esc(v.conf || "")}</td></tr>` : `<tr><td><b>${t}</b></td><td colspan="6" class="mu">kein Setup</td></tr>`);
    h += `<h3>Signal (Kerze ${d ? tmS(d.bar) : "—"})</h3>`;
    if (!d) h += '<div class="hint">Noch keine Entscheidung (braucht ≥ 400 geschlossene 1m-Kerzen von eToro).</div>';
    else {
      h += `<div style="font-size:18px" class="${d.action === "NO TRADE" ? "notrade" : "ok"}">${A.esc(d.action)}${d.action === "NO TRADE" && d.catName ? ` <span class="mu" style="font-size:13px">– ${A.esc(d.catName)}</span>` : ""}</div>${(d.reasons || []).length ? `<ul>${d.reasons.slice(0, 4).map((r) => `<li class="mu">${A.esc(r)}</li>`).join("")}</ul>` : ""}
        <table class="mmT"><tr><th></th><th>Strategie</th><th>p (kal.)</th><th>Netto-Ziel</th><th>max. Verlust</th><th>EV netto</th><th>Konfidenz</th></tr>${side(d.long, "LONG")}${side(d.short, "SHORT")}</table>`;
      if (d.strategy) h += `<div class="mu" style="font-size:11.5px">Gewählt: ${A.esc(d.strategyName)} · Entry ${X(d.entry)} · Stop ${X(d.stop)} · Ziel ${X(d.target)} · Kosten ${usd(d.costUsd)} · ${Number.isFinite(d.lev) ? f2(d.lev, 1) + "×" : ""} · ${A.esc(d.why || "")}</div>`;
    }
    const sgl = (d && d.signals) || [];
    if (sgl.length) h += `<div class="mu" style="font-size:11.5px">Setups dieser Kerze (CONFIRMED): ${sgl.map((x) => `<span class="${x.blocked ? "mu" : x.ok ? (x.dir === 1 ? "ok" : "no") : ""}">${x.strategy} ${x.dir === 1 ? "↑" : "↓"} ${A.esc(x.tier || "")}${x.blocked ? " (Regime)" : !x.ok ? " (kein Plan)" : ""}</span>`).join(" · ")}</div>`;
    const fm = m.forming;
    h += `<div class="mu" style="font-size:11.5px">In Entwicklung (FORMING, wird erst nach Kerzenschluss gehandelt): ${fm && fm.setups.length ? fm.setups.map((x) => `<span class="${x.dir === 1 ? "ok" : "no"}">${A.esc(x.name)} ${x.dir === 1 ? "↑" : "↓"} ${A.esc(x.tier)}</span>`).join(" · ") : "—"}</div>`;
    // NO-TRADE-Gründe getrennt
    const nt = m.noTrade, ntRow = (list) => (list || []).map((x) => `<tr><td>${A.esc(x.name)}</td><td>${x.n}</td><td><div style="background:${x.cat === "TRADE" ? "var(--buy)" : "var(--mu, #888)"};height:8px;width:${Math.max(1, Math.round(x.share * 160))}px;border-radius:2px;display:inline-block"></div> ${pct(x.share, 1)}</td></tr>`).join("");
    if (nt) h += `<h3>Warum (kein) Trade? – Entscheidungen je 1m-Kerze</h3><div style="display:flex;gap:12px;flex-wrap:wrap"><div><div class="mu" style="font-size:11.5px">letzte 24 h (${nt.bars24} Kerzen)</div><table class="mmT">${ntRow(nt.last24) || '<tr><td class="mu">noch keine</td></tr>'}</table></div><div><div class="mu" style="font-size:11.5px">seit Start (${nt.bars} Kerzen)</div><table class="mmT">${ntRow(nt.all) || '<tr><td class="mu">noch keine</td></tr>'}</table></div></div>`;
    if (ps) h += `<h3>Offene Position</h3><div class="bpos"><b class="${ps.dir === 1 ? "ok" : "no"}">${ps.dir === 1 ? "LONG" : "SHORT"}</b> #${ps.seq} ${A.esc(ps.strategyName)} · Entry ${X(ps.entry)} · Stop ${X(ps.sl)}${ps.trail ? " (Gewinnschutz)" : ps.be ? " (Einstand)" : ""} · Ziel ${X(ps.target)} · ${f2(ps.lev, 1)}× · Margin ${usd(ps.margin)} · ${ps.bars}/${ps.hold} min · offen <b class="${ps.upnl >= 0 ? "ok" : "no"}">${usd(ps.upnl, true)}</b></div>`;
    // PERFORMANCE
    const pr = (t, x) => (x && x.n ? `<tr><td>${t}</td><td>${x.n}</td><td>${pct(x.winRate)}</td><td>${usd(x.avgWin)}</td><td>${usd(-x.avgLoss)}</td><td class="${x.expectancy > 0 ? "ok" : "no"}">${usd(x.expectancy, true)}</td><td>${x.pf === Infinity || x.pf === null ? "∞" : f2(x.pf)}</td><td>${usd(-x.maxDd)}</td><td>${f2(x.sharpe)}</td><td>${x.maxConsecLosses}</td></tr>` : `<tr><td>${t}</td><td colspan="9" class="mu">keine Trades</td></tr>`);
    const fq = P.freq || {}, f24 = P.freq24 || {}, fr = (x) => `<tr><td>${x === fq ? "seit Start" : "letzte 24 h"}</td><td>${x.n || 0}</td><td>${f2(x.perHour, 2)}</td><td>${Number.isFinite(x.avgGapMin) ? f2(x.avgGapMin, 1) + " min" : "—"}</td><td>${Number.isFinite(x.avgHoldMin) ? f2(x.avgHoldMin, 1) + " min" : "—"}</td><td class="${(x.pnlPerHour || 0) >= 0 ? "ok" : "no"}">${usd(x.pnlPerHour, true)}</td><td>${usd(x.costPerHour)}</td></tr>`;
    h += `<h3>Handelsfrequenz</h3><table class="mmT"><tr><th></th><th>Trades</th><th>je Stunde</th><th>Ø Abstand</th><th>Ø Haltedauer</th><th>Gewinn / h</th><th>Kosten / h</th></tr>${fr(f24)}${fr(fq)}</table><div class="mu" style="font-size:11px">Stunden = Markt-Minuten mit ausgewerteter Kerze / 60. Zielgröße 5–15 Trades je Stunde nur, wenn der Markt genug Setups mit positivem Erwartungswert bietet – die Frequenz wird nicht erzwungen.</div>`;
    const gt = (o, t) => (o && Object.keys(o).length ? `<table class="mmT"><tr><th>${t}</th><th>n</th><th>Treffer</th><th>Ø netto</th></tr>${Object.entries(o).map(([k, x]) => `<tr><td>${A.esc((L.strategies && L.strategies[k] ? k + " " + L.strategies[k].name : k))}</td><td>${x.n}</td><td>${pct(x.winRate)}</td><td class="${x.expectancy > 0 ? "ok" : "no"}">${usd(x.expectancy, true)}</td></tr>`).join("")}</table>` : "");
    if (P.byStrategy && Object.keys(P.byStrategy).length) h += `<div style="display:flex;gap:10px;flex-wrap:wrap">${gt(P.byStrategy, "Setup")}${gt(P.byRegime, "Regime")}${gt(P.byTier, "Stufe")}</div>`;
    h += `<h3>Performance (Paper, netto nach Kosten)</h3><table class="mmT"><tr><th></th><th>Trades</th><th>Trefferq.</th><th>Ø Gewinn</th><th>Ø Verlust</th><th>Erwartung</th><th>PF</th><th>Max DD</th><th>Sharpe</th><th>Serie −</th></tr>${pr("Heute", P.today)}${pr("Gesamt", P.all)}</table>`;
    // LEARNING
    const sts = L.strategies || {};
    h += `<h3>Learning & Validierung</h3><table class="mmT"><tr><th>Strategie</th><th>Stufe</th><th>Status</th><th>Research OOS n</th><th>OOS Ø netto</th><th>Schatten live n</th><th>Schatten Ø netto</th></tr>${Object.entries(sts).map(([key, v]) => { const sh = (L.shadow || []).find((x) => x.k === key); return `<tr><td>${key} ${A.esc(v.name)}</td><td>${A.esc(v.tier || "")}</td><td class="${STAT[v.status] || ""}">${A.esc(v.status)}</td><td>${v.oos ? v.oos.n : "—"}</td><td>${v.oos && v.oos.n ? usd(v.oos.expectancy, true) : "—"}</td><td>${sh ? sh.n : 0}</td><td>${sh && sh.n ? usd(sh.expectancy, true) : "—"}</td></tr>`; }).join("")}</table>`;
    const rr = L.research;
    if (rr) h += `<div class="mu" style="font-size:11.5px">Letzte Validierung ${A.esc(rr.at || "—")} auf ${rr.primary === "etoro" ? "eToro-1m-Kerzen" : "Stellvertreter-Daten"}${rr.pathQuality ? ` (Korrelation zu eToro ${f2(rr.pathQuality.corr, 2)}, ${rr.pathQuality.representative ? "repräsentativ" : "nicht repräsentativ → alle Strategien bleiben PAPER-TEST"})` : ""}${rr.account && rr.account.withModel ? ` · Konto-Simulation mit Modell: ${rr.account.withModel.n} Trades, Ø ${usd(rr.account.withModel.expectancy, true)}` : ""}. ${A.esc(rr.proxyNote || "")}</div>`;
    if (rr && rr.compare) {
      const cl = rr.compare.legacy, cv = rr.compare.v2, row = (t, x) => `<tr><td>${t}</td><td>${x.trades}</td><td>${f2(x.perHour, 2)}</td><td>${Number.isFinite(x.avgHoldMin) ? f2(x.avgHoldMin, 1) : "—"}</td><td class="${x.expectancy > 0 ? "ok" : "no"}">${usd(x.expectancy, true)}</td><td class="${x.pnlPerHour > 0 ? "ok" : "no"}">${usd(x.pnlPerHour, true)}</td><td>${usd(x.costPerHour)}</td><td>${f2(x.signalLevel ? x.signalLevel.perHour : NaN, 1)}</td><td>${x.bestTarget ? usd(x.bestTarget.targetUsd) : "—"}</td></tr>`;
      h += `<h4>Vergleich Stand 4.23 ↔ neu (identische Daten, Out-of-Sample, mit Modell)</h4><table class="mmT"><tr><th></th><th>Trades</th><th>je h</th><th>Ø Halten (min)</th><th>Ø netto</th><th>Gewinn/h</th><th>Kosten/h</th><th>Setups/h</th><th>bestes Ziel</th></tr>${row("4.23 (A–E)", cl)}${row("neu (A–M, Stufen)", cv)}</table>`;
    }
    if (rr && rr.targetProfile) h += `<h4>Gewinnziel je Trade (alle Setups, Out-of-Sample)</h4><table class="mmT"><tr><th>Ziel netto</th>${Object.keys(rr.targetProfile).sort((a, b) => a - b).map((t) => `<th>${usd(+t)}</th>`).join("")}</tr><tr><td>Ø netto je Signal</td>${Object.keys(rr.targetProfile).sort((a, b) => a - b).map((t) => { const x = rr.targetProfile[t].oos; return `<td class="${x.e > 0 ? "ok" : "no"}">${usd(x.e, true)} <span class="mu" style="font-size:10px">(${x.n})</span></td>`; }).join("")}</tr></table>`;
    if (rr && rr.freqAtNoLimits) h += `<h4>Was brächten 5 / 10 / 15 Trades je Stunde? (nur Analyse)</h4><table class="mmT"><tr><th>Ziel</th><th>erreicht je h</th><th>Ø netto</th><th>Gewinn/h</th><th>Kosten/h</th></tr>${rr.freqAtNoLimits.map((x) => `<tr><td>${x.target}/h</td><td>${f2(x.perHour, 1)}${x.reachable ? "" : ' <span class="no">(nicht erreichbar)</span>'}</td><td class="${x.expectancy > 0 ? "ok" : "no"}">${usd(x.expectancy, true)}</td><td class="${x.pnlPerHour > 0 ? "ok" : "no"}">${usd(x.pnlPerHour, true)}</td><td>${usd(x.costPerHour)}</td></tr>`).join("")}</table><div class="mu" style="font-size:11px">Beste Setups nach Modell-Erwartung, eine Position, ohne Tages-/Serienlimit, feste Größe – zeigt den Preis höherer Frequenz. Live gilt weiter: nur Setups mit positivem Erwartungswert.</div>`;
    if (rr && rr.pauseTest) h += `<div class="mu" style="font-size:11.5px">Pause nach 4 Verlusten in Folge – Test: ${rr.pauseTest.map((x) => `${x.pauseMin} min: ${x.n} Trades, Ø ${usd(x.expectancy, true)}, Max-DD ${usd(-x.maxDd)}`).join(" · ")} → live <b>${m.limits ? m.limits.consecPauseMin : "—"} min</b> (nie unter 15).</div>`;
    h += `<div class="mu" style="font-size:11.5px">Modell LONG ${L.model ? L.model.L.n : 0} / SHORT ${L.model ? L.model.S.n : 0} Lernschritte (aus allen Signalen im Schatten, nicht aus Einzeltrades)${L.best ? ` · beste Strategie live: ${A.esc(L.best.name)} ${usd(L.best.expectancy, true)}` : ""}${L.worst ? ` · schwächste: ${A.esc(L.worst.name)} ${usd(L.worst.expectancy, true)}` : ""}</div>`;
    if ((L.errors || []).length) h += `<div class="mu" style="font-size:11.5px">Häufigste Fehler: ${L.errors.map(([e, n]) => `${A.esc(e)} (${n})`).join(" · ")}</div>`;
    if ((L.modelLog || []).length) h += `<ul>${L.modelLog.slice().reverse().map((x) => `<li class="mu" style="font-size:11px">${tmS(x.t)} ${A.esc(x.what)}</li>`).join("")}</ul>`;
    // Journal & Trades (Detail-Abruf)
    if (det && det.j) {
      const tr = (det.j.trades || []).slice(-15).reverse();
      h += `<h3>Trade-Journal</h3>${tr.length ? `<table class="mmT"><tr><th>#</th><th>Zeit</th><th>Strat.</th><th>Richt.</th><th>Entry → Exit</th><th>netto</th><th>Kosten</th><th>Grund</th><th>Analyse</th></tr>${tr.map((t) => `<tr><td>${t.seq}</td><td>${tmS(t.entryTime)}</td><td>${t.strategy}</td><td class="${t.dir === 1 ? "ok" : "no"}">${t.dir === 1 ? "L" : "S"}</td><td>${X(t.entry)} → ${X(t.exit)}</td><td class="${t.pnl > 0 ? "ok" : "no"}">${usd(t.pnl, true)}</td><td>${usd(t.cost)}</td><td>${A.esc(t.reason)}</td><td class="mu">${A.esc(t.error || "")}</td></tr>`).join("")}</table>` : '<div class="hint">noch keine abgeschlossenen Trades</div>'}`;
      h += `<h3>Protokoll</h3><ul>${(det.j.journal || []).slice(-12).reverse().map((x) => `<li class="${x.level === "bad" ? "no" : x.level === "ok" ? "ok" : "mu"}" style="font-size:11.5px">${tmS(x.t)} ${A.esc(x.msg)}</li>`).join("")}</ul>`;
    } else if (det && det.err) h += `<div class="hint no">Journal nicht abrufbar: ${A.esc(det.err)}</div>`;
    h += `<div class="btnrow"><button class="btn" type="button" data-mm="BOTS">Steuerung (Pause / Stop / Reset) unter Bots →</button></div>`;
    return h;
  }

  // ───────────── MEGAMIND Multi-Markt (Forex + Rohstoffe, Daytrading 1h / Swingtrading 4h+1D, Server-Engine) ─────────────
  async function loadSwing() {
    if (swingBusy || (swingData && Date.now() - swingData.at < 20000)) return; swingBusy = true;
    try { const r = await fetch(`${A.serverUrl()}/api/swing`, { cache: "no-store" }); const j = await r.json(); swingData = { at: Date.now(), j };
      if (isOpen() && panelTab === "swing") renderPanel(); }
    catch (e) { swingData = { at: Date.now(), err: String(e.message || e) }; } finally { swingBusy = false; }
  }
  async function loadSwingDet(id) {
    const c = swingDet[id]; if (c && (c.busy || Date.now() - c.at < 20000)) return; swingDet[id] = Object.assign({}, c, { busy: true, at: Date.now() });
    try { const d = await fetch(`${A.serverUrl()}/api/swing/${id}`, { cache: "no-store" }).then((x) => x.json()); swingDet[id] = Object.assign(d, { at: Date.now() }); if (isOpen() && panelTab === "swing") renderPanel(); }
    catch (e) { swingDet[id] = { at: Date.now(), err: String(e.message || e) }; }
  }
  const SWS = { APPROVED: "ok", REJECTED: "no", "PAPER-TEST": "" };
  function pSwing() {
    loadSwing();
    if (!swingData) return '<div class="hint">Lade die Multi-Markt-Bots vom Server …</div>';
    if (swingData.err) return `<div class="hint no">Server nicht erreichbar: ${A.esc(swingData.err)}</div>`;
    const list = swingData.j.bots || []; if (!list.length) return '<div class="hint">Der Server meldet keine Multi-Markt-Bots (älterer Server-Stand?).</div>';
    const m = list[Math.min(swingSel, list.length - 1)], k = m.konto || {}, P = m.performance || {}, R = m.research; loadSwingDet(m.id); const det = swingDet[m.id] && swingDet[m.id].trades ? swingDet[m.id] : null;
    const r2 = (v) => (Number.isFinite(v) ? sg(v, 2) + " R" : "—"), px = (v) => (Number.isFinite(v) ? String(+v.toPrecision(6)) : "—");
    let h = `<div class="btnrow">${list.map((b, i) => `<button class="btn${i === swingSel ? " pri" : ""}" type="button" data-swing="${i}">${A.esc(b.horizonName)} (${A.esc(b.tfs.join(" + "))})</button>`).join("")}</div>`;
    h += `<div class="hint">${A.esc(m.name)}: ${m.markets.length} eToro-Märkte, Long & Short, Entscheidung nur am Kerzenschluss. Gehandelt werden nur Strategien mit bestandener Prüfung (APPROVED 1 % Risiko, PAPER-TEST 0,5 %). Ausführung <b>${A.esc(m.exec)}</b>. LIVE (Echtgeld): <b class="no">${A.esc(m.live)}</b>. Eine bestandene Prüfung ist ein Beleg auf vergangenen Daten – <b>keine Strategie ist gewinnsicher</b>.</div>`;
    h += `<h3>Konto</h3><div class="tiles"><div class="tile"><div class="k">Kontostand</div><div class="v">${usd(k.balance)}</div></div><div class="tile"><div class="k">Equity</div><div class="v">${usd(k.equity)}</div></div><div class="tile"><div class="k">Heute</div><div class="v ${(k.day || 0) >= 0 ? "ok" : "no"}">${usd(k.day, true)}</div></div><div class="tile"><div class="k">Gesamt seit ${usd(k.start)}</div><div class="v ${(k.total || 0) >= 0 ? "ok" : "no"}">${usd(k.total, true)}</div></div></div>
      <div class="mu" style="font-size:11.5px">offenes Risiko ${usd(k.openRiskUsd)} (≤ ${m.limits.maxOpenRiskPct} %) · Marge genutzt ${usd(k.marginUsed)} · Drawdown ${f2(k.ddPct, 1)} % (Notbremse ${m.limits.killDdPct} %) · Tagesverlust-Grenze ${m.limits.dailyLossPct} % · höchstens ${m.limits.maxPositions} Positionen, ${m.limits.maxPerGroup} je Rohstoffgruppe, ${m.limits.maxUsdSide} in dieselbe USD-Richtung · Modus <b>${A.esc(m.mode)}</b>${k.pauseUntil ? ` · Pause bis ${tmS(k.pauseUntil)}` : ""}${k.killed ? ` · <b class="no">Notbremse: ${A.esc(k.killReason || "")}</b>` : ""}</div>`;
    h += `<h3>Offene Positionen (${m.positions.length})</h3>${m.positions.length ? `<table class="mmT"><tr><th>#</th><th>Markt</th><th>TF</th><th>Strategie</th><th>Richt.</th><th>Entry</th><th>Stop</th><th>Ziel</th><th>aktuell</th><th>offen</th><th>Risiko</th></tr>${m.positions.map((p) => `<tr><td>${p.seq}</td><td>${A.esc(p.name)}</td><td>${p.tf === 3600 ? "1h" : p.tf === 14400 ? "4h" : "1D"}</td><td>${A.esc(p.strategy)} <span class="${SWS[p.status] || ""}">${A.esc(p.status)}</span></td><td class="${p.dir === 1 ? "ok" : "no"}">${p.dir === 1 ? "LONG" : "SHORT"}</td><td>${px(p.entry)}</td><td>${px(p.stop)}${p.stop !== p.stop0 ? " (nachgezogen)" : ""}</td><td>${px(p.target)}</td><td>${px(p.cur)}</td><td class="${(p.upnl || 0) >= 0 ? "ok" : "no"}">${usd(p.upnl, true)}</td><td>${usd(p.riskUsd)}</td></tr>`).join("")}</table>` : '<div class="hint">keine</div>'}`;
    const nt = m.noTrade, ntRow = (l) => (l || []).map((x) => `<tr><td>${A.esc(x.name)}</td><td>${x.n}</td><td><div style="background:${x.cat === "TRADE" ? "var(--buy)" : "var(--mu, #888)"};height:8px;width:${Math.max(1, Math.round(x.share * 160))}px;border-radius:2px;display:inline-block"></div> ${pc(x.share * 100, 1)}</td></tr>`).join("");
    h += `<h3>Warum (kein) Trade? – Entscheidungen je Markt und Kerzenschluss</h3><div style="display:flex;gap:12px;flex-wrap:wrap"><div><div class="mu" style="font-size:11.5px">letzte 24 h (${nt.bars24})</div><table class="mmT">${ntRow(nt.last24) || '<tr><td class="mu">noch keine</td></tr>'}</table></div><div><div class="mu" style="font-size:11.5px">seit Start (${nt.bars})</div><table class="mmT">${ntRow(nt.all) || '<tr><td class="mu">noch keine</td></tr>'}</table></div></div>`;
    const dl = (m.decisions || []).filter((d) => d.signals.length || d.cat === "TRADE").slice(0, 12);
    if (dl.length) h += `<h4>Letzte Signale</h4><table class="mmT"><tr><th>Zeit</th><th>Markt</th><th>TF</th><th>Setups</th><th>Entscheidung</th></tr>${dl.map((d) => `<tr><td>${tmS(d.t)}</td><td>${A.esc(d.name)}</td><td>${A.esc(d.tf)}</td><td>${d.signals.map((x) => `<span class="${x.dir === 1 ? "ok" : "no"}">${A.esc(x.name)} ${x.dir === 1 ? "↑" : "↓"}</span> <span class="${SWS[x.status] || "mu"}" style="font-size:10.5px">${A.esc(x.status)}</span>`).join(" · ")}</td><td class="${d.cat === "TRADE" ? "ok" : "mu"}">${A.esc(d.catName)}${d.text && d.text !== d.catName ? " – " + A.esc(d.text) : ""}</td></tr>`).join("")}</table>`;
    const pr = (t, x) => (x && x.n ? `<tr><td>${A.esc(t)}</td><td>${x.n}</td><td>${pc(x.winRate * 100)}</td><td class="${x.expR > 0 ? "ok" : "no"}">${r2(x.expR)}</td><td class="${x.pnl >= 0 ? "ok" : "no"}">${usd(x.pnl, true)}</td><td>${x.pf == null ? "∞" : f2(x.pf)}</td><td>${usd(-x.maxDd)}</td><td>${usd(x.fin)}</td><td>${f2(x.avgHoldH, 1)} h</td></tr>` : "");
    const nm = (o, f) => Object.entries(o || {}).map(([key, x]) => pr(f(key), x)).join("");
    h += `<h3>Performance (Paper, netto nach Spread und Finanzierung)</h3><table class="mmT"><tr><th></th><th>Trades</th><th>Treffer</th><th>Ø R</th><th>G/V</th><th>PF</th><th>Max DD</th><th>Finanzierung</th><th>Ø Haltedauer</th></tr>${pr("Gesamt", P.all) || '<tr><td colspan="9" class="mu">noch keine abgeschlossenen Trades</td></tr>'}${pr("letzte 30 Tage", P.last30d)}${nm(P.byTf, (x) => "TF " + x)}${nm(P.byStrategy, (x) => (m.strategies[x] || {}).name || x)}${nm(P.byMarket, (x) => x)}</table>`;
    // Prüfung
    if (!R) h += '<div class="hint">Noch keine Strategie-Prüfung – der erste Lauf startet wenige Minuten nach dem Serverstart (danach alle 12 h).</div>';
    else {
      h += `<h3>Strategie-Prüfung (Walk-Forward, Out-of-Sample, nach Kosten)</h3><div class="mu" style="font-size:11.5px">Lauf ${A.esc(String(R.at).slice(0, 16).replace("T", " "))} UTC · ${R.count.APPROVED} freigegeben · ${R.count["PAPER-TEST"]} Paper-Test · ${R.count.REJECTED} abgelehnt (von ${R.nTests} Markt × Strategie × Zeiteinheit). Freigabe: genug OOS-Trades, Ø ≥ 0,05 R, bei doppelten Kosten positiv, Bootstrap P(E ≤ 0) ≤ 0,1, ≥ 60 % der OOS-Abschnitte positiv und die Strategie über alle Märkte der Klasse positiv.</div>`;
      for (const [tf, res] of Object.entries(R.results || {})) {
        const ks = Object.keys(m.strategies).filter((x) => Object.values(res).some((r) => r[x]));
        h += `<h4>${A.esc(tf)} – Ø R je Trade out-of-sample (Trades)</h4><div style="overflow-x:auto"><table class="mmT" style="font-size:11px"><tr><th>Markt</th>${ks.map((x) => `<th>${A.esc(m.strategies[x].name)}</th>`).join("")}</tr>${Object.entries(res).map(([mk, r]) => `<tr><td>${A.esc(mk)}</td>${ks.map((x) => { const v = r[x]; return v ? `<td class="${SWS[v.status] || ""}" title="${A.esc(v.status + (v.why.length ? ": " + v.why.join("; ") : ""))}">${v.oos.n ? sg(v.oos.E, 2) : "—"} <span class="mu">(${v.oos.n})</span>${v.status !== "REJECTED" ? " ●" : ""}</td>` : "<td>—</td>"; }).join("")}</tr>`).join("")}
          <tr><td><b>Forex gesamt</b></td>${ks.map((x) => { const v = R.pooled && R.pooled[tf] && R.pooled[tf].Forex[x]; return `<td class="${v && v.E > 0 ? "ok" : "no"}">${v && v.n ? sg(v.E, 2) + ` <span class="mu">(${v.n})</span>` : "—"}</td>`; }).join("")}</tr>
          <tr><td><b>Rohstoffe gesamt</b></td>${ks.map((x) => { const v = R.pooled && R.pooled[tf] && R.pooled[tf].Rohstoff[x]; return `<td class="${v && v.E > 0 ? "ok" : "no"}">${v && v.n ? sg(v.E, 2) + ` <span class="mu">(${v.n})</span>` : "—"}</td>`; }).join("")}</tr></table></div>`;
      }
      h += `<div class="mu" style="font-size:11px">● = handelt (grün APPROVED, sonst PAPER-TEST). Zahl = Ø Ergebnis je Trade in R (Vielfache des Anfangsrisikos) nach Spread, Slippage${m.horizon === "SWING" ? " und Übernachtfinanzierung (Annahme 6 % p. a. auf den Nominalwert, Long und Short belastet)" : ""}. Mauszeiger auf eine Zelle zeigt die nicht bestandenen Kriterien.</div>`;
    }
    h += `<h3>Strategien</h3><ul>${Object.entries(m.strategies).map(([key, x]) => `<li style="font-size:11.5px"><b>${A.esc(x.name)}</b> (${A.esc(x.family)}): ${A.esc(x.desc)}</li>`).join("")}</ul>`;
    h += `<h3>Märkte und Daten</h3><table class="mmT" style="font-size:11px"><tr><th>Markt</th><th>Art</th><th>Geld / Brief</th><th>Spread (Median gemessen)</th><th>Annahme</th><th>Kerzen</th><th></th></tr>${m.markets.map((x) => `<tr><td>${A.esc(x.name)}</td><td>${A.esc(x.kind)}</td><td>${px(x.bid)} / ${px(x.ask)}</td><td>${x.spreadMed != null ? px(x.spreadMed) + ` <span class="mu">(${x.spreadN})</span>` : '<span class="mu">noch zu wenige Messungen</span>'}</td><td>${px(x.spreadAssumed)}</td><td>${Object.entries(x.bars).map(([t, n]) => `${t} ${n}`).join(" · ")}</td><td class="${x.fresh ? "ok" : "mu"}">${x.err ? A.esc(x.err) : x.fresh ? "live" : "Markt zu / kein frischer Kurs"}</td></tr>`).join("")}</table>`;
    if (det) {
      const tr = (det.trades || []).slice(-15).reverse();
      h += `<h3>Trade-Journal</h3>${tr.length ? `<table class="mmT"><tr><th>#</th><th>Zeit</th><th>Markt</th><th>Strategie</th><th>Richt.</th><th>Entry → Exit</th><th>netto</th><th>R</th><th>Grund</th></tr>${tr.map((t) => `<tr><td>${t.seq}</td><td>${tmS(t.entryTime)}</td><td>${A.esc(t.market)}</td><td>${A.esc(t.name)}</td><td class="${t.dir === 1 ? "ok" : "no"}">${t.dir === 1 ? "L" : "S"}</td><td>${px(t.entry)} → ${px(t.exit)}</td><td class="${t.pnl > 0 ? "ok" : "no"}">${usd(t.pnl, true)}</td><td>${sg(t.r, 2)}</td><td>${A.esc(t.reason)}</td></tr>`).join("")}</table>` : '<div class="hint">noch keine abgeschlossenen Trades</div>'}`;
      h += `<h3>Protokoll</h3><ul>${(det.journal || []).slice(-12).reverse().map((x) => `<li class="${x.level === "bad" ? "no" : x.level === "ok" ? "ok" : "mu"}" style="font-size:11.5px">${tmS(x.t)} ${A.esc(x.msg)}</li>`).join("")}</ul>`;
    }
    h += `<div class="btnrow"><button class="btn" type="button" data-mm="BOTS">Steuerung (Pause / Positionen schließen / Reset) unter Bots →</button></div>`;
    return h;
  }

  // ───────────── Panel-Inhalte ─────────────
  function renderPanel() {
    if (!isOpen()) return;
    const M = A.D.MARKETS[S.market];
    $("mmSub").innerHTML = `<span class="mmMode m-${S.mode}">${S.mode}</span> · ${S.book === "VALIDATED" ? "nur validierte Strategien" : "Exploration (nicht validiert, nur Paper)"} · ${A.esc(M.name)} ${A.TF_LABEL[S.tf]} · Konto ${A.eur(S.acct.balance)}`;
    $("mmPause").textContent = S.mode === "PAUSED" ? "▶ FORTSETZEN" : "❚❚ PAUSE";
    document.querySelectorAll("#mmPanel [data-tab]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.tab === panelTab)));
    if (panelTab === "gen2" && A.loadFlow) A.loadFlow(false);
    const fn = { swing: pSwing, micro: pMicro, gen2: pGen2, over: pOver, bots: pBots, live: pLive, setup: pSetup, trade: pTrade, learn: pLearn, perf: pPerf, strat: pStrat, risk: pRisk, analysis: pAnalysis }[panelTab] || pLive;
    $("mmBody").innerHTML = fn();
  }
  function pipeline() {
    const cur = S.cur && S.cur.step;
    return `<div class="mmPipe">${A.MM.STEPS.map((s) => `<span class="${s === cur ? "on" : ""}">${s}</span>`).join("<i>↓</i>")}</div>` +
      `<div class="hint">Zuletzt ausgeführt: <b>${A.esc(cur || "—")}</b> ${S.cur && S.cur.at ? "um " + tm(S.cur.at) : ""}${S.mode === "STOPPED" ? " · Agent gestoppt – keine Schritte" : ""}</div>`;
  }
  function settings() {
    const dis = S.mode !== "STOPPED" ? " disabled" : "";
    return `<div class="mmSet"><label>Markt <select data-set="market"${dis}>${Object.values(A.D.MARKETS).map((m) => `<option value="${m.id}"${m.id === S.market ? " selected" : ""}>${A.esc(m.name)}</option>`).join("")}</select></label>
      <label>Timeframe <select data-set="tf"${dis}>${TFS.map((t) => `<option value="${t}"${t === S.tf ? " selected" : ""}>${A.TF_LABEL[t]}</option>`).join("")}</select></label>
      <label>Modus <select data-set="book"${dis}><option value="EXPLORATION"${S.book === "EXPLORATION" ? " selected" : ""}>Exploration (Paper)</option><option value="VALIDATED"${S.book === "VALIDATED" ? " selected" : ""}>Nur validiert</option></select></label></div>` +
      `<div class="hint">Exploration handelt auf Papier auch nicht validierte Strategien und Formationen, um Vorwärtsdaten zu sammeln. Diese Trades sind <b>keine</b> Freigabe und ändern die Strategy Registry nicht. Strategien mit klar negativer Evidenz bleiben ausgeschlossen.</div>`;
  }
  function logList(n) {
    const L = S.log.slice(-n).reverse();
    return L.length ? `<div class="mmLog">${L.map((l) => `<div class="lv-${l.level}"><span class="t">${tm(l.t)}</span><span class="s">${A.esc(l.step)}</span><span>${A.esc(l.msg)}</span></div>`).join("")}</div>` : '<div class="hint">Noch keine Einträge – START drücken. Einträge entstehen nur durch echte Schritte des Agenten.</div>';
  }
  function pOver() {
    const r = robot(), srv = r.srv, lastOf = (step) => { const l = [...S.log].reverse().find((x) => x.step === step); return l ? l.msg : "—"; };
    const an = A.analysisState && A.analysisState(), cs = A.chartSummary && A.chartSummary();
    const opens = (srv ? srv.bots.filter((b) => b.pos).map((b) => ({ who: b.name, inst: b.instrument, p: b.pos })) : []).concat(S.acct.pos ? [{ who: "Browser-Agent", inst: A.D.MARKETS[S.market].symbol, p: { dir: S.acct.pos.dir, entry: S.acct.pos.entry, sl: S.acct.pos.sl, targets: S.acct.pos.targets.map((t) => t.price), riskEur: S.acct.pos.riskEur } }] : []);
    const lastT = (srv ? srv.bots.filter((b) => b.lastTrade).map((b) => Object.assign({ who: b.name }, b.lastTrade)) : []).concat(S.acct.closed.length ? [Object.assign({ who: "Browser-Agent" }, S.acct.closed[S.acct.closed.length - 1])] : []).sort((a, b) => b.exitTime - a.exitTime)[0];
    const perf = srv ? srv.bots.reduce((a, b) => ({ bal: a.bal + b.balance, st: a.st + b.start, n: a.n + b.trades }), { bal: 0, st: 0, n: 0 }) : null;
    return `<div class="mmBig"><span class="hs">${r.state}</span> <span class="mu">${srv ? `Server: ${srv.bots.length} Bots · letzter Zyklus vor ${A.ago(srv.ageS)}${srv.killSwitch ? " · KILL-SWITCH" : ""}` : "Server nicht verbunden – nur Browser-Agent"}</span></div>
      <dl class="kv"><dt>Aktueller Markt</dt><dd>Chart: ${A.esc(cs ? cs.title : "—")} · Browser-Agent: ${A.esc(A.D.MARKETS[S.market].name)} ${A.TF_LABEL[S.tf]}</dd>
      <dt>Trend / Struktur</dt><dd>${A.esc(cs ? cs.trend : "—")}</dd><dt>Marktregime</dt><dd>${A.esc(cs ? cs.regime : lastOf("REGIME DETECTION"))}</dd>
      <dt>Erkannte Muster</dt><dd>${A.esc(S.patternsSeen.map((p) => p.name + " " + p.status).join(", ") || (an ? an.steps[5].v : "—"))}</dd>
      <dt>Aktive Setups</dt><dd>${A.esc(S.decision && S.decision.candidates.length ? S.decision.candidates.map((c) => c.name).join(", ") : "keine")}${srv ? " · Server: " + srv.bots.filter((b) => b.robot === "SETUP").length : ""}</dd>
      <dt>Aktive Bots</dt><dd>${srv ? srv.bots.filter((b) => b.mode === "RUNNING" && b.evidenceState !== "EXCLUDED").map((b) => A.esc(b.name)).join(", ") || "keiner mit Handelsfreigabe" : "—"}</dd>
      <dt>Performance (Server)</dt><dd>${perf ? `${A.eur(perf.bal)} · ${A.eur(perf.bal - perf.st, true)} · ${perf.n} Trades` : "—"}</dd></dl>
      <h4>Offene Paper-Trades</h4>${opens.length ? `<table class="mmT"><tr><th>Bot</th><th>Richtung</th><th>Entry</th><th>SL</th><th>TP</th><th>Risiko</th></tr>${opens.map((o) => `<tr><td>${A.esc(o.who)}</td><td>${o.p.dir === 1 ? "Long" : "Short"}</td><td>${A.px(o.p.entry)}</td><td>${A.px(o.p.sl)}</td><td>${o.p.targets.map((t) => A.px(t)).join(" / ") || "Regel"}</td><td>${A.eur(o.p.riskEur)}</td></tr>`).join("")}</table>` : '<div class="hint">keine</div>'}
      <h4>Letzte Trade-Analyse</h4>${lastT ? `<div class="mmTrade ${lastT.pnlEur >= 0 ? "win" : "loss"}"><div class="hd"><b>${A.esc(lastT.who)} · Trade #${lastT.seq}</b><span class="${lastT.pnlEur >= 0 ? "ok" : "no"}">${A.eur(lastT.pnlEur, true)} (${sg(lastT.r)} R)</span></div><div class="mu">${A.esc(lastT.reason)}</div>${(lastT.learning || (lastT.analysis ? lastT.analysis.learnings : [])).slice(0, 2).map((x) => `<div class="mu">• ${A.esc(x)}</div>`).join("")}</div>` : '<div class="hint">noch kein abgeschlossener Trade</div>'}
      <h4>Begründung der letzten Entscheidung</h4><div class="mu">${A.esc(S.decision ? (S.decision.trade ? "Paper-Trade eröffnet" : "Kein Trade: " + (S.decision.reasons[0] || "—")) : "—")}</div>`;
  }
  function pBots() {
    const srv = A.server && A.server();
    if (!srv) return '<div class="hint">Server nicht verbunden. Einrichten unter <b>Bots → Server-Verbindung</b> (Anleitung docs/SERVER.md).</div><div class="btnrow"><button class="btn pri" type="button" data-mm="BOTS">Bots öffnen</button></div>';
    return `<table class="mmT"><tr><th>Bot</th><th>Zustand</th><th>Konto</th><th>Trades G:V</th><th>Position</th></tr>${srv.bots.map((b) => `<tr><td>${A.esc(b.name)}<div class="mu">${A.esc(b.instrument)} ${A.TF_LABEL[b.tf]}</div></td><td><span class="hs">${b.mode === "RUNNING" ? b.robot : b.mode}</span>${b.evidenceState === "EXCLUDED" ? `<div class="mu" style="white-space:normal">${A.esc(b.evidenceReason || "")}</div>` : ""}</td><td>${A.eur(b.balance)}</td><td>${b.wins}:${b.losses}</td><td>${b.pos ? `${b.pos.dir === 1 ? "Long" : "Short"} ${A.px(b.pos.entry)} · SL ${A.px(b.pos.sl)} · TP ${b.pos.targets.map((t) => A.px(t)).join("/")}` : "—"}</td></tr>`).join("")}</table><div class="btnrow"><button class="btn" type="button" data-mm="BOTS">Bots-Seite öffnen →</button></div>`;
  }
  function pLive() { return settings() + pipeline() + `<h4>Live-Log</h4>` + logList(80); }
  function pSetup() {
    const d = S.decision;
    if (!d) return '<div class="hint">Noch keine Auswertung. START oder ANALYZE NOW.</div>';
    return `<h4>Entscheidung (Kerze ${tm(d.bar)})</h4><div class="${d.trade ? "ok" : "notrade"}" style="font-size:18px">${d.trade ? "PAPER-TRADE ERÖFFNET" : "KEIN TRADE"}</div>` +
      (d.reasons.length ? `<ul>${d.reasons.map((r) => `<li class="mu">${A.esc(r)}</li>`).join("")}</ul>` : "") +
      `<h4>Kandidaten dieser Kerze</h4>` + (d.candidates.length ? `<table class="mmT"><tr><th>Strategie</th><th>Platz</th><th>Richtung</th><th>Stop</th><th>Filter</th></tr>${d.candidates.map((c) => `<tr><td>${A.esc(c.name)}</td><td>${c.rank}</td><td>${c.dir === 1 ? "Long" : "Short"}</td><td>${A.px(c.stop)}</td><td>${c.filter ? '<span class="wa">blockiert</span>' : "—"}</td></tr>`).join("")}</table>` : '<div class="hint">keine Signale</div>') +
      `<h4>Formationen im Agenten-Markt</h4>` + (S.patternsSeen.length ? S.patternsSeen.map((p) => `<span class="tag">${A.esc(p.name)} · ${p.status}</span>`).join(" ") : '<div class="hint">keine relevanten</div>');
  }
  function pTrade() {
    const ps = S.acct.pos;
    if (!ps) return '<div class="hint">Keine offene Paper-Position.</div>' + (S.acct.closed.length ? `<h4>Letzter Trade</h4>${tradeCard(S.acct.closed[S.acct.closed.length - 1])}` : "");
    const last = hist && hist.length ? hist[hist.length - 1].close : NaN;
    const unreal = Number.isFinite(last) ? (ps.realized + ps.left * ps.dir * (last - ps.entry) / ps.risk - ps.costR) : NaN;
    return `<h4>Aktive Paper-Position #${ps.seq}</h4><dl class="kv"><dt>Strategie</dt><dd>${A.esc(ps.strategyName)} ${A.esc(ps.version)}</dd><dt>Richtung</dt><dd>${ps.dir === 1 ? '<span class="ok">Long</span>' : '<span class="no">Short</span>'}</dd>` +
      `<dt>Signal</dt><dd>${tm(ps.signalTime + S.tf)} @ ${A.px(ps.signalPrice)}</dd><dt>Ausführung</dt><dd>${tm(ps.fillTime)} @ ${A.px(ps.entry)}</dd><dt>Stop</dt><dd>${A.px(ps.sl)}${ps.sl !== ps.stop ? " (Einstand)" : ""}</dd>` +
      `<dt>Ziele</dt><dd>${ps.targets.length ? ps.targets.map((t) => `${A.px(t.price)}${t.done ? " ✓" : ""}`).join(" · ") : "Ausstieg per Strategieregel"}</dd><dt>Einheiten · Risiko</dt><dd>${ps.units.toFixed(4)} · ${A.eur(ps.riskEur)}</dd>` +
      `<dt>Unrealisiert (nach Kosten)</dt><dd class="${unreal >= 0 ? "ok" : "no"}">${sg(unreal)} R · ${A.eur(unreal * ps.riskEur, true)}</dd><dt>MFE / MAE</dt><dd>${sg(ps.mfeR)} R / ${sg(ps.maeR)} R</dd><dt>Regime beim Einstieg</dt><dd>${A.esc((ps.regime || []).join(" + "))}</dd></dl>`;
  }
  function tradeCard(t) {
    const a = t.analysis || {};
    return `<div class="mmTrade ${t.pnlEur >= 0 ? "win" : "loss"}" data-trade="${t.id}"><div class="hd"><b>TRADE #${String(t.seq).padStart(3, "0")}</b><span class="${t.pnlEur >= 0 ? "ok" : "no"}">${A.eur(t.pnlEur, true)}</span></div>` +
      `<div class="mu">${A.esc(t.strategyName)}${t.pattern && !t.strategyName.includes(t.pattern) ? " · " + A.esc(t.pattern) : ""} · ${t.dir === 1 ? "Long" : "Short"} · ${A.esc(t.reason)} · ${sg(t.r)} R · ${f2(a.pct)} %</div>` +
      `<div class="mu">Regime: ${A.esc((t.regime || []).join(" + ") || "—")} · Einstieg: ${A.esc(a.entryQuality ? a.entryQuality.label : "—")} · Ausstieg: ${A.esc(a.exitQuality ? a.exitQuality.label : "—")}</div>` +
      (a.learnings ? `<ul class="xl">${a.learnings.slice(0, 2).map((x) => `<li>${A.esc(x)}</li>`).join("")}</ul>` : "") + `</div>`;
  }
  function showTrade(t) {
    const a = t.analysis || {};
    const li = (arr, cls) => (arr && arr.length ? `<ul>${arr.map((x) => `<li class="${cls}">${A.esc(x)}</li>`).join("")}</ul>` : '<div class="hint">—</div>');
    $("mmBody").innerHTML = `<button class="btn" data-tab="learn" type="button">← zurück</button>` +
      `<h4>TRADE #${String(t.seq).padStart(3, "0")} · ${a.result || ""}</h4><dl class="kv">` +
      [["Ergebnis brutto", A.eur(a.grossEur, true)], ["Netto nach Kosten", A.eur(t.pnlEur, true)], ["in Prozent", f2(a.pct) + " %"], ["in R", sg(t.r) + " R (brutto " + sg(t.grossR) + " R)"],
        ["Gebühren/Spread gesamt", A.eur(t.costEur)], ["davon Slippage", A.eur(t.slipEur)], ["Dauer", A.ago(a.durationS) + ` (${t.bars} Kerzen)`], ["Strategie", t.strategyName + " " + t.version],
        ["Pattern", t.pattern || "—"], ["Marktregime", (t.regime || []).join(" + ")], ["Signal → Ausführung", `${tm(t.signalTime + t.tf)} @ ${A.px(t.signalPrice)} → ${tm(t.fillTime)} @ ${A.px(t.entry)}`],
        ["Ausstieg", `${tm(t.exitTime)} @ ${A.px(t.exitPrice)} (${t.reason})`], ["Entry-Qualität", a.entryQuality ? a.entryQuality.label + ` (${sg(a.entryQuality.slipR)} R vom Signal)` : "—"],
        ["Exit-Qualität", a.exitQuality ? a.exitQuality.label + ` · MFE ${sg(t.mfeR)} R · MAE ${sg(t.maeR)} R` : "—"], ["Regelkonformität", a.conformity ? (a.conformity.ok ? "✓ alle Prüfungen erfüllt" : "✗ " + a.conformity.checks.filter((c) => !c.ok).map((c) => c.name).join(", ")) : "—"]]
        .map(([k, v]) => `<dt>${k}</dt><dd>${A.esc(String(v))}</dd>`).join("") + `</dl>` +
      `<h4>Fehler</h4>${li(a.errors, "no")}<h4>Positive Faktoren</h4>${li(a.positives, "ok")}<h4>Negative Faktoren</h4>${li(a.negatives, "no")}<h4>Learning</h4>${li(a.learnings, "")}` +
      `<h4>Merkmale beim Einstieg</h4><div class="mu">${A.esc(Object.entries(t.features || {}).map(([k, v]) => `${A.Learn.FEATURE_NAME[k] || k}: ${v}`).join(" · "))}</div>`;
  }
  function hypCard(h, label) {
    if (!h) return `<div class="hint">${label}: noch keine</div>`;
    const e = h.evidence || {};
    return `<div class="mmHyp"><div class="hd"><span>${label}</span><span class="hs hs-${h.status}">${h.status}</span></div><div>${A.esc(h.statement)}</div>` +
      `<div class="mu">Daten: Segment ${e.nSeg ?? 0} von ${e.nHist ?? 0} historischen Trades · IS t=${f2(e.isT)} · OOS t=${f2(e.oosT)} · vorwärts ${e.fwdN ?? 0} Trades · Schwelle |t| ≥ ${f2(e.tCrit)}</div>` +
      `<div class="mu">Begründung: ${A.esc(h.why || "—")}</div><div class="mu">Nächste Testanforderung: ${A.esc(h.next || "—")}</div></div>`;
  }
  function pLearn() {
    const L = S.learn, cur = L.current && L.hyps.find((h) => h.id === L.current.id), prev = L.previous && L.hyps.find((h) => h.id === L.previous.id);
    const ad = L.adaptations.slice(-1)[0], all = S.acct.closed;
    const w = A.Learn.windows(all.map((t) => t.r));
    const strat = cur ? cur.strategy : all.length ? all[all.length - 1].strategy : null;
    const rk = L.ranking.find((r) => r.id === strat);
    const mine = all.filter((t) => t.strategy === strat).map((t) => t.r);
    const st = strat ? L.states[strat] : null;
    const prevRank = L.rankings.length > 1 ? L.rankings[L.rankings.length - 2] : null;
    return `<h3 class="mmH">ADAPTIVE LEARNING</h3>` +
      `<h4>Letzte abgeschlossene Trades</h4>` + (all.length ? all.slice(-5).reverse().map(tradeCard).join("") : '<div class="hint">Noch keine abgeschlossenen Paper-Trades. Die Lernschleife startet nach dem ersten geschlossenen Trade.</div>') +
      `<h4>Hypothesen</h4>${hypCard(cur, "Aktuelle Lernhypothese")}${hypCard(prev, "Vorherige Lernhypothese")}` +
      `<h4>Aktuelle Anpassung</h4>` + (ad ? `<div class="mmHyp"><div>${A.esc(ad.kind === "STATUS" ? `${ad.strategy}: ${ad.from} → ${ad.to}` : ad.kind === "FILTER_AN" ? `Filter aktiviert (${ad.strategy})` : `Filter aufgehoben (${ad.strategy})`)}</div><div class="mu">Grund: ${A.esc(ad.reason)}</div><div class="mu">${tm(ad.t)}</div></div>` : '<div class="hint">Keine Anpassung bisher – ohne statistische Evidenz bleibt alles unverändert (gewollt).</div>') +
      `<h4>Betroffene Strategie</h4>` + (strat ? `<dl class="kv"><dt>Strategie · Version</dt><dd>${A.esc(rk ? rk.name + " " + rk.version : strat)}</dd><dt>Status</dt><dd>${st ? st.state + " – " + A.esc(st.reason) : "—"}</dd><dt>Einordnung</dt><dd>${st && st.lastClass ? A.esc(st.lastClass.label + ": " + st.lastClass.detail) : "—"}</dd>` +
        `<dt>Kurzfristig (letzte 10)</dt><dd>${sg(A.Learn.stats(mine.slice(-10)).mean, 3)} R (n=${Math.min(10, mine.length)})</dd><dt>Langfristig (Lab/Replay)</dt><dd>${rk ? sg(rk.eHist, 3) + " R (n=" + rk.nHist + ", " + A.esc(rk.src || "") + ")" : "—"}</dd>` +
        `<dt>Betroffene Pattern</dt><dd>${A.esc([...new Set(all.filter((t) => t.strategy === strat && t.pattern).map((t) => t.pattern))].join(", ") || "—")}</dd></dl>` : '<div class="hint">—</div>') +
      `<h4>Lernfenster (alle Agenten-Trades)</h4>` + windowsTable(w) +
      `<h4>Veränderung der Setup-Rangliste</h4>` + rankChange(prevRank) +
      `<h4>Aktive Lernfilter</h4>` + (L.filters.length ? L.filters.map((f) => `<div class="wa">${A.esc(f.reason)} <span class="mu">(${f.status})</span></div>`).join("") : '<div class="hint">keine (Filter entstehen nur aus IS+OOS-gestützten Hypothesen nach Mehrfachtest-Korrektur)</div>') +
      `<h4>Alle Hypothesen (${L.hyps.length})</h4>` + (L.hyps.length ? `<table class="mmT"><tr><th>Strategie</th><th>Merkmal</th><th>Status</th><th>n</th><th>IS t</th><th>OOS t</th></tr>${L.hyps.slice().sort((a, b) => (b.updated || 0) - (a.updated || 0)).slice(0, 40).map((h) => `<tr><td>${A.esc(h.strategy)}</td><td>${A.esc(A.Learn.FEATURE_NAME[h.key] + ": " + h.value)}</td><td><span class="hs hs-${h.status}">${h.status}</span></td><td>${h.evidence ? h.evidence.nSeg : 0}</td><td>${f2(h.evidence && h.evidence.isT)}</td><td>${f2(h.evidence && h.evidence.oosT)}</td></tr>`).join("")}</table>` : "");
  }
  function windowsTable(w) {
    return `<table class="mmT"><tr><th>Fenster</th><th>n</th><th>Ø R</th><th>Quote</th><th>PF</th><th>Max DD R</th></tr>${[...A.Learn.WINDOWS, "all"].map((k) => { const x = w[k]; return `<tr><td>${k === "all" ? "alle" : "letzte " + k}</td><td>${x.n}</td><td class="${x.mean >= 0 ? "ok" : "no"}">${sg(x.mean, 3)}</td><td>${Number.isFinite(x.winRate) ? Math.round(x.winRate * 100) + " %" : "—"}</td><td>${x.pf === Infinity ? "∞" : f2(x.pf)}</td><td>${f2(x.maxDD)}</td></tr>`; }).join("")}</table><div class="hint">Fenster dienen der Beobachtung – sie lösen allein keine Änderung aus.</div>`;
  }
  function rankChange(prevRank) {
    const top = S.learn.ranking.filter((r) => r.rank).slice(0, 8);
    if (!top.length) return '<div class="hint">noch keine Rangliste</div>';
    return `<table class="mmT"><tr><th>#</th><th>Strategie</th><th>Δ</th><th>Score</th><th>Status</th></tr>${top.map((r) => `<tr><td>${r.rank}</td><td>${A.esc(r.name)}</td><td class="${r.delta > 0 ? "ok" : r.delta < 0 ? "no" : "mu"}">${r.delta ? (r.delta > 0 ? "↑" : "↓") + Math.abs(r.delta) : "–"}</td><td>${sg(r.score, 3)}</td><td>${r.state}</td></tr>`).join("")}</table>` +
      `<div class="hint">Score = Evidenz-gewichteter Erwartungswert (Lab/Replay + Vorwärts, ggf. Regime) minus Unsicherheit – keine Gewinnwahrscheinlichkeit.${prevRank ? " Vorherige Rangliste: " + tm(prevRank.t) + " (" + A.esc(prevRank.why) + ")" : ""}</div>`;
  }
  function pPerf() {
    const p = A.MM.performance(S);
    const curve = p.curve.filter((x) => x.t);
    let svg = "";
    if (curve.length > 1) {
      const vs = curve.map((x) => x.v), lo = Math.min(...vs), hi = Math.max(...vs), W = 360, H = 90;
      const pts = curve.map((x, k) => `${(k / (curve.length - 1) * W).toFixed(1)},${(H - (x.v - lo) / Math.max(1e-9, hi - lo) * (H - 8) - 4).toFixed(1)}`).join(" ");
      svg = `<svg viewBox="0 0 ${W} ${H}" class="mmCurve" role="img" aria-label="Kontoverlauf"><polyline points="${pts}" fill="none" stroke="${p.pnl >= 0 ? "var(--buy)" : "var(--sell)"}" stroke-width="2"/></svg>`;
    }
    return `<div class="tiles"><div class="tile"><div class="k">Konto</div><div class="v">${A.eur(p.balance)}</div></div><div class="tile"><div class="k">G/V</div><div class="v ${p.pnl >= 0 ? "ok" : "no"}">${A.eur(p.pnl, true)} (${sg(p.pnlPct)} %)</div></div><div class="tile"><div class="k">Trades</div><div class="v">${p.trades} (${p.wins}/${p.losses})</div></div><div class="tile"><div class="k">Kosten gesamt</div><div class="v">${A.eur(p.fees)}</div></div><div class="tile"><div class="k">Drawdown</div><div class="v">${f2(p.ddPct, 1)} %</div></div></div>` +
      (svg || '<div class="hint">Kontoverlauf erscheint ab zwei geschlossenen Trades.</div>') + windowsTable(p.windows) +
      `<h4>Alle Trades</h4>` + (S.acct.closed.length ? `<table class="mmT"><tr><th>#</th><th>Zeit</th><th>Strategie</th><th>R</th><th>€</th></tr>${S.acct.closed.slice().reverse().slice(0, 60).map((t) => `<tr data-trade="${t.id}" class="click"><td>${t.seq}</td><td>${tm(t.exitTime)}</td><td>${A.esc(t.strategyName)}</td><td class="${t.r >= 0 ? "ok" : "no"}">${sg(t.r)}</td><td class="${t.pnlEur >= 0 ? "ok" : "no"}">${A.eur(t.pnlEur, true)}</td></tr>`).join("")}</table>` : '<div class="hint">keine</div>') +
      `<div class="hint">Nur echte, im Browser vorwärts ausgeführte Paper-Trades (Kurs bei Erkennung, Kosten inklusive). Keine Rückrechnung, keine Garantie.</div>`;
  }
  function pStrat() {
    const R = S.learn.ranking;
    if (!R.length) return '<div class="hint">Rangliste entsteht beim ersten Scan.</div>';
    return `<table class="mmT"><tr><th>#</th><th>Strategie</th><th>Status</th><th>Lab/Replay E</th><th>n</th><th>Vorwärts</th><th>Score</th></tr>${R.map((r) => `<tr><td>${r.rank || "—"}</td><td>${A.esc(r.name)}<div class="mu">${A.esc(r.version)}</div></td><td><span class="hs hs-${r.state}">${r.state}</span><div class="mu" style="white-space:normal">${A.esc(r.stateReason || "")}</div></td><td>${sg(r.eHist, 3)}<div class="mu">${A.esc(r.src || "")}</div></td><td>${r.nHist || 0}</td><td>${r.nFwd ? sg(r.eFwd, 3) + " (" + r.nFwd + ")" : "—"}</td><td>${r.rank ? sg(r.score, 3) : "—"}</td></tr>`).join("")}</table>` +
      `<div class="hint">ACTIVE = handelbar (Paper) · WATCH = Schwäche beobachtet, Abschlag im Ranking · PAUSED = vorübergehend aus (Prüfung nach 50 Kerzen) · EXCLUDED = harte Regel (klar negative Evidenz, falscher Timeframe oder im Modus „nur validiert“ nicht freigegeben). Kein Status hier ändert die Strategy Registry.</div>`;
  }
  function pRisk() {
    const L = Object.assign({}, A.Risk.LIMITS, { maxPositions: 1, minRR: 1.0 });
    const p = A.MM.performance(S), c = cost();
    return `<dl class="kv"><dt>Kill-Switch</dt><dd>${A.killSwitch() ? '<span class="no">AKTIV – keine neuen Einstiege</span>' : "aus"}</dd><dt>Datenstatus (Agent)</dt><dd>${A.esc(S.log.filter((l) => l.step === "DATA CHECK").slice(-1).map((l) => l.msg)[0] || "—")}</dd>` +
      `<dt>Risiko je Trade</dt><dd>${L.riskPct} % des Kontostands</dd><dt>Tagesverlust-Limit</dt><dd>${L.dailyLossPct} %</dd><dt>Drawdown-Limit</dt><dd>${L.maxDrawdownPct} % (aktuell ${f2(p.ddPct, 1)} %)</dd><dt>Max. Positionen</dt><dd>1</dd>` +
      `<dt>Min. Chance/Risiko</dt><dd>1,0 R nach Kosten bei festem Ziel; Trendfolge ohne festes Ziel: Prüfung entfällt (Stop und Kosten werden geprüft)</dd><dt>Max. Kosten</dt><dd>${L.maxCostR} R</dd><dt>Pause nach Verlust</dt><dd>${L.cooldownMin} min · nach ${L.maxConsecLosses} Verlusten Tagespause</dd>` +
      `<dt>Kostenmodell</dt><dd>${c.commissionPct ? c.commissionPct + " % je Seite + " + (c.slipPct || 0) + " % Slippage" : `Spread ${c.spread} + Slippage ${c.slippage} je Seite`}</dd></dl>` +
      `<h4>Letzte Ablehnungen</h4>` + (S.log.filter((l) => l.step === "RISK CHECK" && l.level === "warn").slice(-10).reverse().map((l) => `<div class="mu">${tm(l.t)} · ${A.esc(l.msg)}</div>`).join("") || '<div class="hint">keine</div>') +
      `<h4>Risiken (Hinweise)</h4><ul><li class="mu">Tokenisiertes Gold (PAXG/XAUT) ist nicht identisch mit Spot-Gold oder dem eToro-Instrument.</li><li class="mu">Exploration handelt nicht validierte Regeln – Verluste sind erwartbar; das Konto ist virtuell.</li><li class="mu">Die Schleife läuft nur bei geöffneter App; GitHub-Server-Konten sind getrennt.</li><li class="mu">Kein Ereigniskalender angebunden – Nachrichtenrisiko (EVENT_RISK) wird nicht erkannt.</li></ul>`;
  }
  function pAnalysis() {
    const an = A.analysisState();
    if (!an) return '<div class="hint">ANALYZE NOW oder DRAW PATTERNS untersucht den aktuell geöffneten Chart und zeichnet die Ergebnisse ein.</div>';
    return `<h4>Live-Analyse · ${A.esc(an.title)} · ${tm(an.at)}</h4><ol class="mmSteps">${an.steps.map((s) => `<li><b>${A.esc(s.k)}</b>: ${A.esc(s.v)}</li>`).join("")}</ol>` +
      `<h4>Formationen (antippen = im Chart zeigen)</h4>` + (an.patterns.length ? an.patterns.map((p) => `<div class="mmPat click" data-pat="${A.esc(p.id)}"><b>${A.esc(p.name)}</b> <span class="hs hs-${p.status}">${p.status}</span> <span class="mu">erkannt ${A.fmtT(p.detTime)}${p.bTime ? " · Ausbruch " + A.fmtT(p.bTime) : ""}</span></div>`).join("") : '<div class="hint">keine relevanten Formationen im sichtbaren Zeitraum</div>') +
      `<h4>Risiken</h4><ul>${an.risks.map((r) => `<li class="mu">${A.esc(r)}</li>`).join("")}</ul>`;
  }

  // ───────────── Pattern Library ─────────────
  function patternSvg(type) {
    const ex = A.PAT.example(type), p = ex.pattern, bars = ex.bars;
    const W = 320, H = 150, n = bars.length;
    let lo = Infinity, hi = -Infinity; for (const b of bars) { lo = Math.min(lo, b.low); hi = Math.max(hi, b.high); }
    if (p) { for (const v of [p.target, p.stop]) if (Number.isFinite(v)) { lo = Math.min(lo, v); hi = Math.max(hi, v); } }
    const X = (i) => 6 + i / (n - 1) * (W - 40), Y = (v) => 16 + (hi - v) / (hi - lo) * (H - 30);
    const pathD = bars.map((b, i) => `${i ? "L" : "M"}${X(i).toFixed(1)},${Y(b.close).toFixed(1)}`).join("");
    let g = "";
    if (p) {
      const end = p.bIdx ?? p.endIdx;
      const lineEl = (L, to, cls) => `<line x1="${X(L.i1)}" y1="${Y(L.p1)}" x2="${X(to)}" y2="${Y(A.PAT.lineAt(L, to))}" class="${cls}"/>`;
      for (const L of p.lines) g += lineEl(L, L.role === "pole" ? L.i2 : end, L.role === "breakout" ? "brk" : L.role === "pole" ? "pole" : "bnd");
      const b0 = p.bIdx ?? end, x0 = X(b0), x1 = X(Math.min(n - 1, b0 + 12));
      if (Number.isFinite(p.target) && Number.isFinite(p.bLevel)) {
        g += `<rect x="${x0}" y="${Math.min(Y(p.target), Y(p.bLevel))}" width="${x1 - x0}" height="${Math.abs(Y(p.target) - Y(p.bLevel))}" class="zt"/>`;
        g += `<rect x="${x0}" y="${Math.min(Y(p.stop), Y(p.bLevel))}" width="${x1 - x0}" height="${Math.abs(Y(p.stop) - Y(p.bLevel))}" class="zs"/>`;
        g += `<rect x="${x0 - 3}" y="${Y(p.bLevel) - 3}" width="${x1 - x0 + 3}" height="6" class="ze"/>`;
        g += `<circle cx="${x0}" cy="${Y(p.bPrice)}" r="3.5" class="bk"/>`;
        g += `<text x="${x1 + 2}" y="${Y(p.target) + 3}" class="lb">Ziel</text><text x="${x1 + 2}" y="${Y(p.stop) + 3}" class="lb">Stop</text>`;
      }
      if (p.retest) g += `<circle cx="${X(p.retest.i)}" cy="${Y(bars[p.retest.i].close)}" r="3" class="rt"/>`;
      for (const q of p.points) g += `<circle cx="${X(q.i)}" cy="${Y(q.p)}" r="3" class="pt"/><text x="${X(q.i)}" y="${Y(q.p) + (q.type === 1 ? -6 : 12)}" class="lb" text-anchor="middle">${A.esc(q.label || "")}</text>`;
    }
    return `<svg viewBox="0 0 ${W} ${H}" class="patSvg" role="img" aria-label="Schema ${A.esc(A.PAT.CATALOG[type].name)}"><path d="${pathD}" class="px"/>${g}</svg>`;
  }
  function libStatus(type) {
    const R = A.research(), id = "pattern-" + type;
    const st = R && R.registry.strategies.find((x) => x.id === id);
    const deps = st ? Object.values(st.deployments || {}) : [];
    if (!deps.length) return { label: "IMPLEMENTED", why: "Erkennung umgesetzt und mit Lehrbeispielen getestet; noch kein Lab-Lauf" };
    if (deps.some((d) => d.status === "PROVISIONAL")) return { label: "PAPER VALIDATED", why: "Paper-Test bestanden" };
    if (deps.some((d) => d.status === "PAPER_TEST")) return { label: "TESTED", why: "Gate auf mindestens einem Markt/TF bestanden – Paper-Test läuft" };
    if (deps.every((d) => d.status === "REJECTED")) return { label: "REJECTED", why: "Als Handelsstrategie auf allen getesteten Märkten/TFs nach Kosten abgelehnt – Erkennung bleibt verfügbar" };
    return { label: "TESTED", why: "getestet" };
  }
  function renderLibrary() {
    const R = A.research(), pats = R && R.patterns ? R.patterns : null;
    const host = $("patLib"); if (!host) return;
    const totals = (type) => { let det = 0, conf = 0, ds = []; if (pats) for (const d of pats.datasets) { const x = d.stats[type]; if (x) { det += x.detected; conf += x.confirmed; ds.push(d); } } return { det, conf }; };
    const audit = pats ? pats.datasets.reduce((a, d) => ({ c: a.c + d.audit.compared, d: a.d + d.audit.deviations }), { c: 0, d: 0 }) : null;
    $("patInfo").innerHTML = `${A.PAT.TYPES.length} Formationen implementiert · Repaint-/Lookahead-Audit auf Echtdaten: ${audit ? `${audit.d} Abweichungen in ${audit.c} Vergleichen` : "—"}`;
    host.innerHTML = A.PAT.TYPES.map((type) => {
      const c = A.PAT.CATALOG[type], s = libStatus(type), t = totals(type);
      return `<div class="card patCard click" data-type="${type}"><h3><span>${A.esc(c.name)}</span><span class="hs hs-${s.label.replace(" ", "_")}">${s.label}</span></h3><div class="mu">${A.esc(c.category)}</div>${patternSvg(type)}<div class="mu" style="font-size:12px">${A.esc(c.geometry)}</div><div class="hint">Erkennungen historisch: ${t.det} · bestätigt: ${t.conf}</div></div>`;
    }).join("");
  }
  function showPatternCard(type) {
    const c = A.PAT.CATALOG[type], s = libStatus(type), R = A.research(), ex = A.PAT.example(type);
    const rows = R ? (R.results.results || []).filter((r) => r.strategy === "pattern-" + type) : [];
    const pats = R && R.patterns ? R.patterns.datasets : [];
    const fmtD = (t) => new Date(t * 1000).toISOString().slice(0, 10);
    $("patDetail").innerHTML = `<h3>${A.esc(c.name)} <span class="hs hs-${s.label.replace(" ", "_")}">${s.label}</span></h3><div class="mu">${A.esc(s.why)}</div>${patternSvg(type)}` +
      `<div class="legend mu"><span class="lg-b">— Ausbruchslinie</span> <span class="lg-e">▬ Entry-Zone</span> <span class="lg-s">▬ Stop-Zone</span> <span class="lg-t">▬ Ziel-Zone</span> <span>● Swingpunkte</span> <span class="lg-r">● Retest</span></div>` +
      `<dl class="kv"><dt>Kategorie</dt><dd>${A.esc(c.category)}</dd><dt>Geometrie</dt><dd>${A.esc(c.geometry)}</dd><dt>Swingpunkte</dt><dd>${A.esc(ex.pattern ? ex.pattern.points.map((q) => q.label).join(" → ") : "—")}</dd>` +
      `<dt>Bestätigung</dt><dd>${A.esc(c.confirm)}</dd><dt>Invalidierung</dt><dd>${A.esc(c.invalid)}</dd><dt>Trigger</dt><dd>${A.esc(c.trigger)}</dd><dt>Ziel</dt><dd>${A.esc(c.target)}</dd><dt>Stop</dt><dd>${A.esc(c.stop)}</dd>` +
      `<dt>Trade-Richtung</dt><dd>${c.dir === 1 ? "Long" : c.dir === -1 ? "Short" : "beide (Ausbruchsrichtung)"}</dd><dt>Notwendige Daten</dt><dd>OHLC geschlossener Kerzen, ATR(14)${type.startsWith("double") ? "; Volumen nur informativ" : ""}</dd>` +
      `<dt>Version</dt><dd>${A.PAT.VERSION} (web/js/patterns.js)</dd><dt>Implementierung</dt><dd>✓ umgesetzt · ✓ Lehrbeispiel erkannt · ✓ Lebenszyklus FORMING→CONFIRMED→Ziel/Stop</dd></dl>` +
      `<h4>Erkennungsregeln (Lehrbeispiel)</h4><ul class="xl">${ex.pattern ? ex.pattern.rules.map((r) => `<li><span class="s ${r.ok ? "ok" : "no"}">${r.ok ? "✓" : "✗"}</span><span>${A.esc(r.name)}${r.value ? ` <span class="mu">(${A.esc(r.value)})</span>` : ""}${r.required ? "" : ' <span class="mu">– informativ</span>'}</span></li>`).join("") : ""}</ul>` +
      `<h4>Historische Erkennung (k = 4)</h4>` + (pats.length ? `<table class="mmT"><tr><th>Markt</th><th>TF</th><th>Zeitraum</th><th>erkannt</th><th>bestätigt</th><th>Ziel</th><th>Stop</th><th>invalid.</th></tr>${pats.map((d) => { const x = d.stats[type] || {}; return `<tr><td>${d.market}</td><td>${A.TF_LABEL[d.tf]}</td><td>${fmtD(d.from)} – ${fmtD(d.to)}</td><td>${x.detected || 0}</td><td>${x.confirmed || 0}</td><td>${x.targetHit || 0}</td><td>${x.failed || 0}</td><td>${x.invalidated || 0}</td></tr>`; }).join("")}</table>` : '<div class="hint">DATEN FEHLEN – noch kein Lauf</div>') +
      `<h4>Als Strategie getestet (nach Kosten, Strategy Lab)</h4>` + (rows.length ? `<table class="mmT"><tr><th>Markt</th><th>TF</th><th>Signale</th><th>E[R] gesamt</th><th>OOS E[R]</th><th>PF</th><th>Max DD R</th><th>×2 Kosten</th><th>P(E≤0)</th><th>Gate</th></tr>${rows.map((r) => `<tr><td>${r.market}</td><td>${A.TF_LABEL[r.tf]}</td><td>${r.full.trades}</td><td class="${r.full.expR >= 0 ? "ok" : "no"}">${sg(r.full.expR, 3)}</td><td>${r.oos.trades ? sg(r.oos.expR, 3) : "—"} <span class="mu">(${r.oos.trades})</span></td><td>${f2(r.full.profitFactor)}</td><td>${f2(r.full.maxDDR, 1)}</td><td>${r.oos.trades ? sg(r.costSensitivity[2].expR, 3) : "—"}</td><td>${r.monteCarlo ? f2(r.monteCarlo.pMeanLE0) : "—"}</td><td>${r.gate.passed ? '<span class="ok">✓</span>' : '<span class="no">✗</span>'}</td></tr>`).join("")}</table><div class="hint">Unter 30 Signalen ist der Mittelwert statistisch kaum belastbar – dann zählt das Ergebnis nicht. Erkennung ≠ Profitabilität.</div>` : '<div class="hint">noch nicht getestet</div>') +
      `<h4>Quelle</h4><div class="mu">Definitionen: Edwards & Magee, „Technical Analysis of Stock Trends“; Bulkowski, „Encyclopedia of Chart Patterns“ – in messbare Regeln übersetzt. Das vorgegebene TradingView-Cheat-Sheet konnte in dieser Umgebung NICHT abgerufen werden (siehe docs/PATTERNS.md); es wurde nicht ausgewertet.</div>` +
      `<div class="btnrow"><button class="btn pri" type="button" data-showchart="${type}">Im aktuellen Chart suchen</button></div>`;
    $("patDetail").scrollIntoView({ block: "start", behavior: "smooth" });
  }

  function init(api) {
    A = api; S = load(); buildDom(); renderFab(); ensureLoop(); setInterval(renderFab, 5000);
    $("patLib") && $("patLib").addEventListener("click", (e) => { const c = e.target.closest("[data-type]"); if (c) showPatternCard(c.dataset.type); });
    $("patDetail") && $("patDetail").addEventListener("click", (e) => { const b = e.target.closest("[data-showchart]"); if (b) A.findPatternInChart(b.dataset.showchart); });
    return { swingChanged: () => { if (isOpen() && panelTab === "swing") { swingData = null; renderPanel(); } }, microChanged: () => { if (isOpen() && panelTab === "micro") renderPanel(); }, wantsFlow: () => isOpen() && panelTab === "gen2", flowChanged: () => { if (isOpen() && panelTab === "gen2") renderPanel(); renderFab(); }, renderLibrary, showPatternCard, get state() { return S; }, control, cycle, open() { $("mmPanel").hidden = false; renderPanel(); }, tab(t) { panelTab = t; $("mmPanel").hidden = false; renderPanel(); }, render: renderPanel, renderFab };
  }
  root.TOIMegamindUI = { init };
})(typeof self !== "undefined" ? self : this);
