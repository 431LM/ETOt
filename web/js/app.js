/*
 * app.js – TOI 2.0 Oberfläche. Rechnet nichts selbst: Analyse kommt aus toi-engine.js (im Web Worker),
 * Daten aus data.js, Radar-Logik aus radar.js. Keine erfundenen Kurse – Simulation ist deutlich markiert.
 */
(function () {
  "use strict";
  const LWC = window.LightweightCharts, D = window.TOIData, RD = window.TOIRadar, Lab = window.TOILab, Risk = window.TOIRisk;
  const PAT = window.TOIPatterns, MM = window.TOIMegamind, Learn = window.TOILearn;
  // Forschungsdaten (Registry, Lab-Ergebnisse, Katalog): eingebettet beim Build, sonst aus dem Repository
  let RESEARCH = null;
  try { const el = document.getElementById("toi-research"); if (el) RESEARCH = JSON.parse(el.textContent); } catch (e) { RESEARCH = null; }
  const REPO_RAW = "https://raw.githubusercontent.com/431LM/ETOt/claude/toi-pine-script-indicator-my1f1t/";
  async function loadResearch() {
    if (RESEARCH) return;
    try {
      const [registry, results, catalog, patterns] = await Promise.all(["strategies/registry.json", "research/results.json", "research/catalog.json", "research/patterns.json"].map((f) => fetch(REPO_RAW + f, { cache: "no-store" }).then((r) => r.json())));
      RESEARCH = { registry, results, catalog, patterns };
    } catch (e) { RESEARCH = { registry: { strategies: [] }, results: { results: [] }, catalog: { candidates: [] }, patterns: null }; }
  }
  const depOf = (id, market, tf) => { const st = RESEARCH && RESEARCH.registry.strategies.find((x) => x.id === id); return st && st.deployments ? st.deployments[`${market}|${tf}`] || null : null; };
  const depStatus = (id, market, tf) => { const d = depOf(id, market, tf); return d ? d.status : "RESEARCH"; };
  const stratName = (id) => { const st = RESEARCH && RESEARCH.registry.strategies.find((x) => x.id === id); return st ? st.name : id; };
  const $ = (id) => document.getElementById(id);
  const na = TOI.na;
  const MARKETS = D.MARKETS, TF_LABEL = D.TF_LABEL;
  // Kerzenfarben (alle Charts) wie in der eToro-App (Vorgabe 13.12.: Chart 1:1 wie eToro): steigend Hellgrün, fallend Lachsrot
  const CANDLE = { up: "#96FC97", wickUp: "#96FC97", down: "#ED7064", wickDown: "#ED7064" };
  const CHART_BG = "#0B0D10", CHART_GRID = "#1C1E22"; // eToro-Hintergrund/Gitter (aus Screenshot gemessen)
  const CHART_TFS = [60, 300, 900, 1800, 3600, 14400, 86400, 604800];

  // ═══════════════ Einstellungen ═══════════════
  const DEF = {
    market: "GOLD", source: "binance", tf: 300, view: "dash",
    threshold: 60, minEdge: 20, strongScore: 80, strongMinRoomR: 1.5, strongNeedHtf: true,
    tp1R: 1, tp2R: 2, tp3R: 3, tp4R: 4, projBars: 30, volValidPct: 90,
    useHtf: true, useVola: true, goldHours: true, usePatterns: false, trigRetest: false, projLive: true, patternNames: false,
    twelveKey: "", notify: false, refs: {}, memMode: "server", sub: "rsi", panel: true, killSwitch: false, limits: {}, mmDraw: false, area: "GOLD", navWide: false,
    ind: { ema9: true, ema20: true, ema50: true, ema200: true, vwap: true, vol: true, struct: true, zones: true, patterns: true, proj: true, levels: true, signals: true, trend: true, flow: true },
    watch: ["GOLD", "XAUT", "BTC", "ETH"], radarTfs: [900, 3600, 14400, 86400], rCat: "alle", rSort: "beste", rMkt: "", rTf: "",
  };
  const store = {
    get(k, d) { try { const v = localStorage.getItem(k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } },
    set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); return true; } catch (e) { return false; } },
    del(k) { try { localStorage.removeItem(k); } catch (e) { /* */ } },
  };
  function loadSettings() {
    const raw = store.get("toi.settings", {}) || {};
    const s = Object.assign({}, DEF, raw);
    s.ind = Object.assign({}, DEF.ind, raw.ind || {});
    // Migration v1.x → 2.0
    if (raw.source === "demo") s.source = "sim";
    if (raw.etoroOffset !== undefined && raw.etoroOffset !== null && !(raw.refs && raw.refs.GOLD)) s.refs = { GOLD: { offset: raw.etoroOffset, at: raw.etoroOffsetAt } };
    for (const [o, n] of [["showZones", "zones"], ["showProj", "proj"], ["showSwings", "struct"], ["showPatterns", "patterns"]]) if (raw[o] === false) s.ind[n] = false;
    if (raw.showPatternNames) s.patternNames = true;
    if (!TF_LABEL[s.tf]) s.tf = 300;
    if (!MARKETS[s.market]) s.market = "GOLD";
    return s;
  }
  let S = loadSettings();
  if (S.ind && S.ind.flow === undefined) S.ind.flow = true; // MEGAMIND v2: Order-Flow-Ebene ab Start sichtbar (Gold, EUR/USD)
  const save = () => store.set("toi.settings", S);

  // ═══════════════ Hilfen ═══════════════
  const TZ = -new Date().getTimezoneOffset() * 60;
  const chartTime = (t) => t + TZ;
  const fmtT = (t, o) => (t ? new Date(t * 1000).toLocaleString("de-DE", Object.assign({ day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }, o || {})) : "—");
  const px = (v, d) => (na(v) || v === null || v === undefined || !Number.isFinite(v) ? "—" : v.toLocaleString("de-DE", { minimumFractionDigits: d ?? pxDec(), maximumFractionDigits: d ?? pxDec() }));
  const pct = (v, d) => (na(v) || !Number.isFinite(v) ? "—" : (v > 0 ? "+" : "") + v.toFixed(d ?? 2).replace(".", ",") + " %");
  const eur = (v, sign) => (na(v) || !Number.isFinite(v) ? "—" : (sign && v > 0 ? "+" : "") + v.toLocaleString("de-DE", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " €");
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
  const ago = (sec) => (sec === null || sec === undefined || !Number.isFinite(sec) ? "—" : sec < 60 ? `${Math.round(sec)} s` : sec < 3600 ? `${Math.round(sec / 60)} min` : sec < 86400 ? `${(sec / 3600).toFixed(1).replace(".", ",")} h` : `${(sec / 86400).toFixed(1).replace(".", ",")} Tg`);
  const nowS = () => Math.floor(Date.now() / 1000);
  const col = (v) => (v > 0 ? "ok" : v < 0 ? "no" : "");
  const gradeCls = (g) => (g === "STRONG BUY" ? "g-sbuy" : g === "BUY" ? "g-buy" : g === "STRONG SELL" ? "g-ssell" : g === "SELL" ? "g-sell" : /BIAS/.test(g || "") ? "g-bias" : "g-wait");
  const gradeTag = (g) => `<span class="tag ${gradeCls(g)}">${esc(g || "WAIT")}</span>`;
  const M = () => MARKETS[S.market];
  const pxDec = () => (M() && (M().kind === "Forex" || M().id === "EURUSD") ? 5 : 2); // EUR/USD mit 5 Nachkommastellen wie bei eToro
  // Gold über eToro (GOLD Non Expiry, 24/7): keine Gold-Handelszeiten-Filter – die Kerzen bestimmen, wann gehandelt wird
  const sessGold = (m) => !!m.goldHours && !(m.id === "GOLD" && srcFor("GOLD").id === "etoro");
  const isGoldView = (m) => sessGold(m || M()) && S.goldHours !== false;

  const toasts = [];
  function toast(msg, ms) {
    const el = document.createElement("div"); el.className = "toast"; el.textContent = msg;
    $("toasts").appendChild(el); toasts.push(el);
    while (toasts.length > 4) toasts.shift().remove();
    setTimeout(() => { el.remove(); const i = toasts.indexOf(el); if (i >= 0) toasts.splice(i, 1); }, ms || 6000);
  }
  const errLog = [];
  function logErr(area, msg) {
    errLog.unshift({ t: nowS(), area, msg: String(msg && msg.message ? msg.message : msg) });
    if (errLog.length > 60) errLog.pop();
    if (curView === "data") renderData();
  }

  // ═══════════════ Rechenkern (Web Worker, Rückfall Haupt-Thread) ═══════════════
  const ENGINE_SRC = (document.getElementById("toi-engine-src") || {}).textContent || "";
  let worker = null, reqId = 0; const pending = new Map();
  function computeLocal(d, store2) {
    const base = d.bars || store2;
    const out = TOI.run(d.forming ? base.concat([d.forming]) : base, d.p);
    if (d.kind === "prov") return { last: out.rows[out.rows.length - 1] };
    if (d.kind === "radar") return { last: out.rows[out.rows.length - 1], signals: out.signals.slice(-6) };
    return TOI.slimResult(out);
  }
  const localStore = {};
  if (ENGINE_SRC && window.Worker && !/noworker/.test(location.search)) {
    try {
      const tail = "\nvar ST={};self.onmessage=function(e){var d=e.data;try{if(d.bars)ST[d.key]=d.bars;var base=ST[d.key]||[];" +
        "var out=TOI.run(d.forming?base.concat([d.forming]):base,d.p);var res=d.kind==='prov'?{last:out.rows[out.rows.length-1]}:d.kind==='radar'?{last:out.rows[out.rows.length-1],signals:out.signals.slice(-6)}:TOI.slimResult(out);" +
        "self.postMessage({id:d.id,ok:true,res:res});}catch(err){self.postMessage({id:d.id,ok:false,err:String(err)});}};";
      worker = new Worker(URL.createObjectURL(new Blob([ENGINE_SRC, tail], { type: "text/javascript" })));
      worker.onmessage = (e) => { const c = pending.get(e.data.id); if (!c) return; pending.delete(e.data.id); e.data.ok ? c.res(e.data.res) : c.rej(new Error(e.data.err)); };
      worker.onerror = (ev) => {
        worker = null; if (ev && ev.preventDefault) ev.preventDefault(); logErr("Rechenkern", "Worker ausgefallen – rechne im Haupt-Thread");
        for (const [id, c] of pending) { pending.delete(id); try { c.res(computeLocal(c.d, localStore[c.d.key])); } catch (err) { c.rej(err); } }
      };
    } catch (e) { worker = null; }
  }
  const sentBars = new Map();
  function compute(kind, key, bars, p, forming) {
    const d = { kind, key, p, forming: forming || null, bars };
    if (!worker) {
      localStore[key] = bars;
      return new Promise((res, rej) => setTimeout(() => { try { res(computeLocal(d, bars)); } catch (e) { rej(e); } }, 0));
    }
    const id = ++reqId; d.id = id;
    const msg = { id, kind, key, p, forming: d.forming, bars: sentBars.get(key) === bars ? null : bars };
    if (msg.bars) sentBars.set(key, bars);
    return new Promise((res, rej) => { pending.set(id, { res, rej, d }); worker.postMessage(msg); });
  }
  function paramsFor(tf, market) {
    return TOI.profileFor(tf, {
      threshold: +S.threshold, minEdge: +S.minEdge, tp1R: +S.tp1R, tp2R: +S.tp2R, tp3R: +S.tp3R, tp4R: +S.tp4R, projBars: +S.projBars,
      volValidPct: +S.volValidPct, useHtf: !!S.useHtf, useVola: !!S.useVola, goldHours: isGoldView(market), usePatterns: !!S.usePatterns,
      trigRetest: !!S.trigRetest, strongScore: +S.strongScore, strongMinRoomR: +S.strongMinRoomR, strongNeedHtf: !!S.strongNeedHtf,
    });
  }
  const params = () => paramsFor(S.tf, M());

  // ═══════════════ Quellen ═══════════════
  function simSource(market) {
    let simBars = null, tick = 0;
    return {
      id: "sim", label: "SIMULATION – keine Marktdaten", live: false, pollMs: 2000,
      async history(tf) { const n = Math.min(D.HISTORY_BARS[tf], 4000); simBars = TOI.demoBars(n, tf, 42, Math.floor(nowS() / tf) * tf - (n - 1) * tf, market.id === "BTC" ? 60000 : 3650); tick = 0; return simBars.slice(); },
      async latest(tf) {
        const last = simBars[simBars.length - 1]; tick++;
        if (tick % 6 === 0) simBars.push(TOI.demoBars(1, tf, 1000 + tick, last.time + tf, last.close)[0]);
        else { const st = TOI.demoBars(2, tf, 5000 + tick, last.time, last.close)[1]; last.close = st.close; last.high = Math.max(last.high, st.close); last.low = Math.min(last.low, st.close); }
        return simBars.slice(-5).map((x) => Object.assign({}, x));
      },
      async ticker() { return null; }, streams() { return []; },
    };
  }
  /** Charts über den eigenen TOI-Server (/api/bars): Gold, BTC und ETH von eToro (Schlüssel nur auf dem Server).
   *  Ohne eToro-Schlüssel liefert der Server Gold = PAXG-Übergang, BTC/ETH = Binance – die Quelle steht in der Antwort und wird angezeigt. */
  const srvLabel = {}, srvName = { GOLD: ["Gold (eToro)", "GOLD (Non Expiry)"], BTC: ["Bitcoin (eToro)", "BTC (eToro)"], ETH: ["Ethereum (eToro)", "ETH (eToro)"] };
  const DEFAULT_SERVER = (typeof location !== "undefined" && /(^|\.)github\.io$/.test(location.hostname) ? "https://167-172-98-150.sslip.io" : ""); // veröffentlichte Website: eigener TOI-Server ist vorverbunden (nur Lesen; Steuerung braucht weiter den Token)
  const serverUrl = () => { let u = ""; try { u = JSON.parse(localStorage.getItem("toi.server.v1") || "{}").url || ""; } catch (e) { /* leer */ } return (u || DEFAULT_SERVER).replace(/\/+$/, ""); };
  function etoroSource(m) {
    const id = m.id, url = serverUrl();
    const get = async (tf, n) => {
      if (!url) throw new Error("Charts kommen über eToro vom TOI-Server – bitte unter Bots den Server verbinden");
      const r = await fetch(`${url}/api/bars?market=${id}&tf=${tf}&n=${n}`, { cache: "no-store" }), j = await r.json().catch(() => ({}));
      if (!r.ok) throw new Error(j.error || "Server HTTP " + r.status);
      if (j.source && j.source !== srvLabel[id]) { // Server meldet die tatsächliche Quelle (eToro, PAXG-Übergang oder Binance) → ehrlich beschriften
        srvLabel[id] = j.source; const et = /eToro/.test(j.source);
        if (id === "GOLD") { goldSrcLabel = j.source; Object.assign(MARKETS.GOLD, et ? { name: "Gold (eToro)", symbol: "GOLD (Non Expiry)", instrument: j.source } : { name: "Gold (PAXG · Übergang)", symbol: "PAXG/USDT (Übergang)", instrument: j.source }); }
        else if (et && srvName[id]) Object.assign(MARKETS[id], { name: srvName[id][0], symbol: srvName[id][1], instrument: j.source });
        else if (et) MARKETS[id].instrument = j.source; // Forex/Rohstoffe/Indizes/Aktien behalten ihren Namen (z. B. EUR/USD)
        try { renderMarkets(); } catch (e) { /* vor dem ersten Rendern */ }
      }
      return j.bars || [];
    };
    return { id: "etoro", get label() { return (srvLabel[id] || "Kurse vom TOI-Server") + " · über TOI-Server"; }, live: true, pollMs: 10000,
      async history(tf) { return get(tf, 1000); }, async latest(tf) { return get(tf, 5); }, async ticker() { return null; }, streams() { return []; } };
  }
  let goldSrcLabel = "Gold-Kurse vom TOI-Server";
  if (S.source !== "twelve" && S.source !== "sim") Object.assign(MARKETS.GOLD, { name: "Gold (eToro)", symbol: "GOLD (Non Expiry)", kind: "eToro", instrument: "eToro „GOLD (Non Expiry)“ – Kurse über den TOI-Server (eToro Public API), 24/7 solange eToro handelt", note: "eToro GOLD (Non Expiry)" });
  function srcFor(mid) {
    const m = MARKETS[mid];
    if (mid === "GOLD" && S.source === "twelve") return D.twelve(m, S.twelveKey);
    if (mid === "GOLD" && S.source === "sim") return simSource(m);
    if (mid === "GOLD") return etoroSource(m); // Vorgabe: Gold nur über eToro (kein Binance-PAXG mehr)
    if ((mid === "BTC" || mid === "ETH") && serverUrl()) return etoroSource(m);
    if (m && m.etoro) return etoroSource(m); // Forex/Rohstoffe/Indizes/Aktien: nur eToro über den TOI-Server // Vorgabe 13.12.: alle Charts über eToro (Server); ohne Server weiter Binance
    return D.binance(m); // XAUT gibt es bei eToro nicht
  }

  // ═══════════════ Marktdaten-Zustand ═══════════════
  const tickers = {};      // Symbol → letzter 24h-Ticker {last, open, high, low, changePct, ms, eventMs}
  const conn = { state: "idle", lastTickMs: 0, lastRestMs: 0, latencyMs: null, reconnects: 0, lastError: null };
  let stream = null;
  function streamList() {
    const list = [];
    const src = srcFor(S.market);
    if (src.id === "binance") list.push(...src.streams(S.tf).filter((s) => s.includes("@kline")));
    const syms = new Set([...S.watch, "GOLD", "XAUT", S.market].filter((id) => srcFor(id).id !== "etoro").map((id) => MARKETS[id] && MARKETS[id].binance).filter(Boolean));
    for (const s of syms) list.push(`${s.toLowerCase()}@miniTicker`);
    return list;
  }
  function setupStream() {
    if (!stream) {
      stream = new D.StreamClient({
        staleMs: 90000,
        onState: (s, info) => { conn.state = s; if (s === "reconnecting") { conn.reconnects++; if (conn.reconnects > 1) logErr("Stream", `Verbindung unterbrochen – neuer Versuch in ${Math.round(info.inMs / 1000)} s`); } if (s === "stale") logErr("Stream", "Keine Nachrichten seit 90 s – Verbindung neu aufgebaut"); renderPill(); },
        onMessage: (name, data) => {
          const m = D.parseStreamMsg(name, data); if (!m) return;
          if (m.type === "ticker") {
            tickers[m.symbol] = Object.assign(tickers[m.symbol] || {}, { last: m.last, open: m.open, high: m.high, low: m.low, changePct: m.open ? (m.last / m.open - 1) * 100 : NaN, change: m.last - m.open, ms: Date.now(), eventMs: m.eventMs });
            if (m.symbol === M().binance) { renderQuote(); conn.lastTickMs = Date.now(); conn.latencyMs = Date.now() - m.eventMs; }
          } else if (m.type === "kline" && m.symbol === M().binance && m.iv === D.BIN_IV[S.tf] && srcFor(S.market).id === "binance") {
            conn.lastTickMs = Date.now(); conn.latencyMs = Date.now() - m.eventMs;
            onLiveBar(m.bar, m.closed);
          }
        },
      });
    }
    if (stream.state === "idle" || stream.state === "off") stream.connect(streamList()); else stream.update(streamList());
  }
  async function refreshTickers() {
    for (const id of new Set([...S.watch, "GOLD", "XAUT", S.market])) {
      const m = MARKETS[id]; if (!m || srcFor(id).id === "etoro") continue; // eToro-Gold: Kurs aus den eToro-Kerzen, kein Binance-Ticker
      try { const t = await D.binance(m).ticker(); tickers[m.binance] = Object.assign(tickers[m.binance] || {}, t, { ms: Date.now() }); }
      catch (e) { logErr("Ticker " + m.symbol, e); }
    }
    renderQuote();
  }

  // ═══════════════ Chart ═══════════════
  const chartOpts = (extra) => Object.assign({
    autoSize: true,
    layout: { background: { type: "solid", color: CHART_BG }, textColor: "rgba(226,232,240,.78)", fontSize: 11 },
    grid: { vertLines: { color: CHART_GRID }, horzLines: { color: CHART_GRID } },
    rightPriceScale: { borderColor: "#1A1D24", minimumWidth: 72 },
    timeScale: { borderColor: "#1A1D24", timeVisible: true, secondsVisible: false, rightOffset: 36 },
    crosshair: { mode: LWC.CrosshairMode.Normal },
    localization: { locale: "de-DE", priceFormatter: (p) => p.toFixed(2) },
  }, extra || {});
  const chart = LWC.createChart($("chartMain"), chartOpts({ rightPriceScale: { borderColor: "#1A1D24", minimumWidth: 72, scaleMargins: { top: 0.08, bottom: 0.12 } }, localization: { locale: "de-DE", priceFormatter: (p) => p.toFixed(pxDec()) } }));
  const sub = LWC.createChart($("chartSub"), chartOpts({ timeScale: { borderColor: "#1A1D24", timeVisible: true, rightOffset: 36 }, handleScale: { axisPressedMouseMove: false } }));
  const candles = chart.addCandlestickSeries({ upColor: CANDLE.up, downColor: CANDLE.down, borderVisible: false, wickUpColor: CANDLE.wickUp, wickDownColor: CANDLE.wickDown });
  const vol = chart.addHistogramSeries({ priceScaleId: "vol", priceFormat: { type: "volume" }, lastValueVisible: false, priceLineVisible: false });
  chart.priceScale("vol").applyOptions({ scaleMargins: { top: 0.86, bottom: 0 }, visible: false });
  const lo = (color, w, extra) => Object.assign({ color, lineWidth: w || 1, priceLineVisible: false, lastValueVisible: false, crosshairMarkerVisible: false }, extra || {});
  const sE = { ema9: chart.addLineSeries(lo("#22c3e6")), ema20: chart.addLineSeries(lo("#f2d14b")), ema50: chart.addLineSeries(lo("#b07cf0")), ema200: chart.addLineSeries(lo("#E2E8F0", 2)) };
  const sVwap = chart.addLineSeries(lo("#f2a33a", 2));
  const subS = {
    rsi: sub.addLineSeries(lo("#8ab4ff", 1.5, { lastValueVisible: true })),
    macdH: sub.addHistogramSeries({ priceLineVisible: false, lastValueVisible: false }),
    macdL: sub.addLineSeries(lo("#22c3e6")), macdS: sub.addLineSeries(lo("#f2a33a")),
    atr: sub.addLineSeries(lo("#b07cf0", 1.5, { lastValueVisible: true })),
    cvd: sub.addLineSeries(lo("#38bdf8", 1.5, { lastValueVisible: true, priceFormat: { type: "volume" } })), dlt: sub.addHistogramSeries({ priceLineVisible: false, lastValueVisible: false, priceFormat: { type: "volume" } }),
  };
  for (const v of [30, 50, 70]) subS.rsi.createPriceLine({ price: v, color: v === 50 ? "#23272F" : "#2A2F3A", lineWidth: 1, lineStyle: LWC.LineStyle.Dashed, axisLabelVisible: false });
  // Zeitachsen koppeln
  let syncing = false;
  chart.timeScale().subscribeVisibleLogicalRangeChange((r) => { if (syncing || !r || S.sub === "off") return; syncing = true; sub.timeScale().setVisibleLogicalRange(r); syncing = false; });
  let subActive = false;
  for (const ev of ["pointerenter", "touchstart"]) $("chartSub").addEventListener(ev, () => { subActive = true; }, { passive: true });
  $("chartSub").addEventListener("pointerleave", () => { subActive = false; });
  $("chartMain").addEventListener("touchstart", () => { subActive = false; }, { passive: true });
  sub.timeScale().subscribeVisibleLogicalRangeChange((r) => { if (syncing || !r || !subActive) return; syncing = true; chart.timeScale().setVisibleLogicalRange(r); syncing = false; });

  // ═══════════════ MEGAMIND v2 · Order Flow (Gen 2) – Daten vom Server (/api/flow) ═══════════════
  const FLOW_MK = { GOLD: 1, EURUSD: 1 };
  let flowData = null, flowAt = 0, flowErr = null, flowTry = 0, flowTryMk = null, flowBusy = false;
  const flowWanted = () => FLOW_MK[S.market] && (S.ind.flow || S.sub === "cvd" || S.sub === "delta" || (MMUI && MMUI.wantsFlow && MMUI.wantsFlow()));
  async function loadFlow(force) {
    if (!FLOW_MK[S.market]) { if (flowData) { flowData = null; overlay.flow = null; overlay.update(); } return null; }
    if (!flowWanted() && !force) return flowData;
    if (!force && flowData && flowData.market === S.market && Date.now() - flowAt < 30000) return flowData;
    // Kein Dauerfeuer: nach einem Versuch (auch Fehler) frühestens nach 30 s erneut, außer bei Marktwechsel
    if (flowBusy || (flowTryMk === S.market && Date.now() - flowTry < (force ? 3000 : 30000))) return flowData;
    flowBusy = true; flowTry = Date.now(); flowTryMk = S.market;
    try {
      const r = await fetch(`${serverUrl()}/api/flow?market=${S.market}&tf=3600`, { cache: "no-store" }), j = await r.json();
      if (!r.ok || j.error) throw new Error(j.error || "HTTP " + r.status);
      if (j.market !== S.market) return flowData;
      flowData = j; flowAt = Date.now(); flowErr = null;
    } catch (e) { flowErr = String(e.message || e); } finally { flowBusy = false; }
    overlay.flow = S.ind.flow && flowData && flowData.market === S.market ? flowData : null; overlay.update();
    if ((S.sub === "cvd" || S.sub === "delta") && lastRun) renderSub(lastRun.rows, formingBar());
    if (MMUI && MMUI.flowChanged) MMUI.flowChanged();
    return flowData;
  }
  setInterval(() => { if (flowWanted()) loadFlow(false); }, 30000);
  /** CVD/Delta je Chart-Kerze (Stunden-Daten des Stellvertreters, bei kleineren Zeiteinheiten die laufende Stunde) */
  function flowSeries(rows) {
    if (!flowData || flowData.market !== S.market || !flowData.cvd || !flowData.cvd.length) return null;
    const h = flowData.cvd, tf = S.tf; let k = 0;
    return rows.map((r) => { const t0 = r.time, t1 = r.time + tf; let d = 0, c = null, any = false;
      if (tf >= 3600) { for (const x of h) if (x.t >= t0 && x.t < t1) { d += x.d; c = x.c; any = true; } }
      else { while (k < h.length - 1 && h[k + 1].t <= t0) k++; const x = h[k]; if (x && x.t <= t0 && t0 < x.t + 3600) { d = x.d; c = x.c; any = true; } }
      return { time: chartTime(r.time), d: any ? d : null, c: any ? c : null }; });
  }
  function drawFlow(fl, ctx, hr, vr, W, H, ts, Y) {
    if (fl.market !== S.market || !bars.length) return;
    const lb = bars[bars.length - 1], xl = ts.timeToCoordinate(chartTime(lb.time)), bs = (ts.options().barSpacing || 6) * hr;
    const X = (t) => (xl === null ? null : xl * hr + ((t - lb.time) / S.tf - 0.5) * bs);
    // Liquiditäts-Heatmap: sichtbare Limit-Orders über die Zeit (15-s-Schnappschüsse)
    const hm = fl.heatmap;
    if (hm && hm.z && hm.z.length) {
      const dt = hm.t.length > 1 ? (hm.t[hm.t.length - 1] - hm.t[0]) / (hm.t.length - 1) : 15, cw = Math.max(1, dt / S.tf * bs);
      for (let c = 0; c < hm.z.length; c++) { const x = X(hm.t[c]); if (x === null || x < -cw || x > W) continue; const row = hm.z[c];
        for (let j = 0; j < hm.rows; j++) { const v = +row[j]; if (v < 2) continue; const p = hm.p0 + j * hm.step, y1 = Y(p), y2 = Y(p + hm.step); if (y1 === null || y2 === null) continue;
          ctx.fillStyle = v >= 7 ? `rgba(250,204,21,${0.25 + v * 0.05})` : `rgba(56,189,248,${0.06 + v * 0.05})`; ctx.fillRect(x, Math.min(y1, y2), cw + 0.5, Math.max(1, Math.abs(y2 - y1))); } }
    }
    // Volume Profile (rechts): Käufer grün, Verkäufer rot; POC, Value Area
    const pr = fl.profile;
    if (pr && pr.bins && pr.bins.length) {
      const mx = Math.max(...pr.bins.map((b) => b[1])), PW = Math.min(W * 0.22, 180 * hr), step = pr.bins.length > 1 ? Math.abs(pr.bins[1][0] - pr.bins[0][0]) : 1;
      for (const [p, v, buy] of pr.bins) { const y1 = Y(p - step / 2), y2 = Y(p + step / 2); if (y1 === null || y2 === null) continue; const top = Math.min(y1, y2), h = Math.max(1, Math.abs(y2 - y1) - 0.5), w = v / mx * PW, wb = v > 0 ? w * buy / v : 0;
        const inVA = p <= pr.vah && p >= pr.val; ctx.fillStyle = inVA ? "rgba(0,255,102,.30)" : "rgba(0,255,102,.16)"; ctx.fillRect(W - w, top, wb, h); ctx.fillStyle = inVA ? "rgba(255,30,86,.30)" : "rgba(255,30,86,.16)"; ctx.fillRect(W - w + wb, top, w - wb, h); }
      const line = (p, col, dash, lab) => { const y = Y(p); if (y === null) return; ctx.strokeStyle = col; ctx.lineWidth = 1.2 * hr; ctx.setLineDash(dash.map((d) => d * hr)); ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(W, y); ctx.stroke(); ctx.setLineDash([]); ctx.fillStyle = col; ctx.fillText(lab, W - PW - 70 * hr, y - 3 * vr); };
      line(pr.poc, "rgba(250,204,21,.9)", [6, 3], `POC ${px(pr.poc)}`); line(pr.vah, "rgba(226,232,240,.45)", [2, 4], `VAH ${px(pr.vah)}`); line(pr.val, "rgba(226,232,240,.45)", [2, 4], `VAL ${px(pr.val)}`);
    }
    const x0 = X(lb.time - 10 * S.tf), xs = x0 === null ? W * 0.6 : Math.max(0, x0);
    const seg = (p, col, lab, dash) => { const y = Y(p); if (y === null) return; ctx.strokeStyle = col; ctx.lineWidth = 1.4 * hr; ctx.setLineDash(dash || []); ctx.beginPath(); ctx.moveTo(xs, y); ctx.lineTo(W, y); ctx.stroke(); ctx.setLineDash([]); ctx.fillStyle = col; ctx.fillText(lab, xs + 2 * hr, y - 3 * vr); };
    // Orderbuch-Wände, vermutete Stopp-Cluster, geschätzte Liquidationen
    if (fl.book) for (const w of fl.book.walls.slice(0, 6)) seg(w.p, w.side > 0 ? "rgba(56,189,248,.85)" : "rgba(251,146,60,.85)", `${w.side > 0 ? "Bid" : "Ask"}-Wand ${Math.round(w.usd / 1000)}k $${w.persist >= 0.8 ? " · steht" : ""}`);
    for (const z of (fl.stops || []).slice(0, 6)) seg(z.p, z.side > 0 ? "rgba(255,30,86,.6)" : "rgba(0,255,102,.6)", z.side > 0 ? "Buy-Stops vermutet ↑" : "Sell-Stops vermutet ↓", [3 * hr, 3 * hr]);
    for (const z of ((fl.liquidations && fl.liquidations.zones) || []).slice(0, 5)) seg(z.p, "rgba(217,70,239,.8)", `${z.side > 0 ? "Short" : "Long"}-Liquidationen geschätzt ${Math.round(z.usd / 1000)}k $`, [1 * hr, 3 * hr]);
    // Ereignisse: Sweep, Absorption, Divergenz, Wechsel
    const byT = new Map(bars.map((b) => [b.time, b])), SYM = { Sweep: "⚡", Absorption: "■", Divergenz: "◆", Wechsel: "⇄" };
    for (const e of fl.events || []) { const b = byT.get(Math.floor(e.t / S.tf) * S.tf) || (S.tf < 3600 ? byT.get(e.t + 3600 - S.tf) : null); if (!b) continue; const x = ts.timeToCoordinate(chartTime(b.time)); if (x === null) continue;
      const y = Y(e.dir > 0 ? b.low : b.high); if (y === null) continue; ctx.fillStyle = e.dir > 0 ? "rgba(0,255,102,.95)" : "rgba(255,30,86,.95)"; ctx.fillText(SYM[e.kind] || "•", x * hr - 4 * hr, e.dir > 0 ? y + 14 * vr : y - 6 * vr); }
    // Vorhersage
    const pd = fl.prediction;
    if (pd) { const up = pd.p, txt = `MEGAMIND v2 · nächste ${pd.horizonH} h: ${up >= 0.5 ? "↑ " + Math.round(up * 100) : "↓ " + Math.round((1 - up) * 100)} %${pd.dir ? (pd.dir > 0 ? " → Long" : " → Short") : " → kein Trade"} · ${pd.why || ""}`;
      ctx.font = `${11 * vr}px ui-sans-serif, system-ui, sans-serif`; const tw = ctx.measureText(txt).width; ctx.fillStyle = "rgba(11,13,16,.82)"; ctx.fillRect(8 * hr, 26 * vr, tw + 12 * hr, 18 * vr); ctx.fillStyle = pd.dir > 0 ? "#7DFFB0" : pd.dir < 0 ? "#FF8FA8" : "#E2E8F0"; ctx.fillText(txt, 14 * hr, 39 * vr); ctx.font = `${10.5 * vr}px ui-sans-serif, system-ui, sans-serif`; }
  }

  // Overlay: Zonen, Trendband, Trade-Level, Projektion (direkt auf die Zeichenfläche – kein setData pro Tick)
  const overlay = {
    zones: [], proj: null, trade: null, ribbon: null, dw: null, flow: null, _c: null, _s: null, _req: null,
    attached(p) { this._c = p.chart; this._s = p.series; this._req = p.requestUpdate; }, detached() {}, updateAllViews() {},
    update() { if (this._req) this._req(); },
    paneViews() {
      const self = this;
      return [{ zOrder() { return "bottom"; }, renderer() { return { draw(target) { target.useBitmapCoordinateSpace((sc) => self.draw(sc)); } }; } }];
    },
    draw(sc) {
      const ctx = sc.context, hr = sc.horizontalPixelRatio, vr = sc.verticalPixelRatio, W = sc.bitmapSize.width, H = sc.bitmapSize.height;
      const ts = this._c.timeScale(), s = this._s;
      const Y = (p) => { const y = s.priceToCoordinate(p); return y === null ? null : y * vr; };
      ctx.font = `${10.5 * vr}px ui-sans-serif, system-ui, sans-serif`;
      if (this.flow) drawFlow(this.flow, ctx, hr, vr, W, H, ts, Y);
      // Trendband (Marktstruktur je Kerze)
      const rb = this.ribbon, vis = ts.getVisibleLogicalRange();
      if (rb && vis) {
        const bs = (ts.options().barSpacing || 6) * hr;
        for (let i = Math.max(0, Math.floor(vis.from)); i <= Math.min(rb.length - 1, Math.ceil(vis.to)); i++) {
          const x = ts.logicalToCoordinate(i); if (x === null) continue;
          ctx.fillStyle = rb[i] === 1 ? "rgba(0,255,102,.55)" : rb[i] === -1 ? "rgba(255,30,86,.55)" : "rgba(127,137,155,.25)";
          ctx.fillRect(x * hr - bs / 2, H - 4 * vr, bs + 0.5, 3 * vr);
        }
      }
      // Zonen
      for (const z of this.zones) {
        const y1 = Y(z.top), y2 = Y(z.bottom); if (y1 === null || y2 === null) continue;
        let x = ts.timeToCoordinate(z.left); x = x === null ? 0 : Math.max(0, x * hr);
        const top = Math.min(y1, y2), h = Math.max(1, Math.abs(y2 - y1));
        ctx.fillStyle = z.isRes ? "rgba(255,30,86,.10)" : "rgba(0,255,102,.10)"; ctx.fillRect(x, top, W - x, h);
        ctx.strokeStyle = z.isRes ? "rgba(255,30,86,.35)" : "rgba(0,255,102,.35)"; ctx.lineWidth = 1; ctx.strokeRect(x + .5, top + .5, W - x, h);
        ctx.fillStyle = z.isRes ? "rgba(255,30,86,.85)" : "rgba(0,255,102,.85)"; ctx.fillText((z.isRes ? "R" : "S") + " ×" + z.touches, x + 4 * hr, top + h / 2 + 3.5 * vr);
      }
      // Trade-Level (Positionswerkzeug-Darstellung)
      const t = this.trade;
      if (t) {
        let x0 = ts.timeToCoordinate(t.t0); x0 = x0 === null ? 0 : x0 * hr;
        const x1r = ts.logicalToCoordinate(t.endLogical); const x1 = x1r === null ? W : Math.min(W, x1r * hr);
        const yE = Y(t.entry), ySL = Y(t.sl), yT4 = Y(t.tp4);
        if (yE !== null && ySL !== null && x1 > x0) {
          ctx.setLineDash(t.prov ? [5 * hr, 4 * hr] : []);
          ctx.fillStyle = "rgba(255,30,86,.13)"; ctx.fillRect(x0, Math.min(yE, ySL), x1 - x0, Math.abs(ySL - yE));
          if (yT4 !== null) { ctx.fillStyle = "rgba(0,255,102,.09)"; ctx.fillRect(x0, Math.min(yE, yT4), x1 - x0, Math.abs(yT4 - yE)); }
          const yZ1 = Y(t.zoneLo), yZ2 = Y(t.zoneHi);
          if (yZ1 !== null && yZ2 !== null) { ctx.fillStyle = "rgba(123,97,255,.22)"; ctx.fillRect(x0, Math.min(yZ1, yZ2), x1 - x0, Math.max(1, Math.abs(yZ2 - yZ1))); }
          const lines = [["Entry", t.entry, "#7B61FF", 0], ["SL", t.sl, "#FF1E56", -1], ["TP1", t.tp1, "#00FF66", 1], ["TP2", t.tp2, "#00FF66", 2], ["TP3", t.tp3, "#00FF66", 3], ["TP4", t.tp4, "#00FF66", 4]];
          for (const [lab, p, c, rr] of lines) {
            const y = Y(p); if (y === null) continue;
            ctx.strokeStyle = c; ctx.lineWidth = (lab === "Entry" || lab === "SL" ? 1.5 : 1) * hr; ctx.beginPath(); ctx.moveTo(x0, y); ctx.lineTo(x1, y); ctx.stroke();
            const txt = `${lab} ${p.toFixed(pxDec())}${rr ? ` (${rr > 0 ? "+" : ""}${rr}R)` : ""}`;
            const tw = ctx.measureText(txt).width + 8 * hr, lx = Math.max(x0, x1 - tw - 2 * hr);
            ctx.setLineDash([]); ctx.fillStyle = "rgba(0,0,0,.85)"; ctx.fillRect(lx, y - 8 * vr, tw, 15 * vr);
            ctx.fillStyle = c; ctx.fillText(txt, lx + 4 * hr, y + 3.5 * vr); ctx.setLineDash(t.prov ? [5 * hr, 4 * hr] : []);
          }
          ctx.setLineDash([]);
          if (t.label) { ctx.fillStyle = t.dir === 1 ? "rgba(0,255,102,.95)" : "rgba(255,30,86,.95)"; ctx.fillText(t.label, x0 + 4 * hr, (t.dir === 1 ? Math.min(yE, ySL) : Math.max(yE, ySL)) + (t.dir === 1 ? -6 : 14) * vr); }
        }
      }
      // Projektion
      const c = this.proj;
      if (c && c.up.length > 1) {
        const d = c.delta || 0;
        const pt = (k, v) => { const x = ts.logicalToCoordinate(c.logical0 + k), y = s.priceToCoordinate(v + d); return x === null || y === null ? null : [x * hr, y * vr]; };
        ctx.beginPath(); let st = false;
        for (let k = 0; k < c.up.length; k++) { const q = pt(k, c.up[k]); if (!q) continue; if (!st) { ctx.moveTo(q[0], q[1]); st = true; } else ctx.lineTo(q[0], q[1]); }
        for (let k = c.dn.length - 1; k >= 0; k--) { const q = pt(k, c.dn[k]); if (q) ctx.lineTo(q[0], q[1]); }
        ctx.closePath(); ctx.fillStyle = "rgba(127,137,155,.10)"; if (st) ctx.fill();
        const L = [[c.up, "rgba(0,255,102,.9)", c.wU, [6, 4], `Bull ${Math.round(c.pU)}%`], [c.base, "rgba(180,186,198,.85)", 1, [2, 4], `Basis ${Math.round(c.pN)}%`], [c.dn, "rgba(255,30,86,.9)", c.wD, [6, 4], `Bear ${Math.round(c.pD)}%`]];
        for (const [arr, colr, w, dash, label] of L) {
          ctx.setLineDash(dash.map((v) => v * hr)); ctx.lineWidth = w * hr; ctx.strokeStyle = colr; ctx.beginPath(); let s2 = false;
          for (let k = 0; k < arr.length; k++) { const q = pt(k, arr[k]); if (!q) continue; if (!s2) { ctx.moveTo(q[0], q[1]); s2 = true; } else ctx.lineTo(q[0], q[1]); }
          if (s2) ctx.stroke();
          const e = pt(arr.length - 1, arr[arr.length - 1]);
          if (e) { const tw = ctx.measureText(label).width + 8 * hr, x = Math.min(e[0] + 4 * hr, W - tw - 2 * hr), y = Math.max(8 * vr, Math.min(H - 10 * vr, e[1])); ctx.setLineDash([]); ctx.fillStyle = colr; ctx.fillRect(x, y - 8 * vr, tw, 16 * vr); ctx.fillStyle = "#000000"; ctx.fillText(label, x + 4 * hr, y + 4 * vr); }
        }
        ctx.setLineDash([]);
      }
      if (this.dw) this.drawAnalysis(ctx, ts, Y, hr, vr, W);
    },
    /** MEGAMIND-Zeichnungen: Formationen, Trendlinien, Liquidität, Agenten-Position (Indizes = Kerzenindex im Chart) */
    drawAnalysis(ctx, ts, Y, hr, vr, W) {
      const dw = this.dw, X = (i) => { const x = ts.logicalToCoordinate(i); return x === null ? null : x * hr; };
      const seg = (x1, y1, x2, y2) => { if (x1 === null || x2 === null || y1 === null || y2 === null) return; ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); };
      const tag = (txt, x, y, colr) => { if (x === null || y === null) return; const tw = ctx.measureText(txt).width + 8 * hr; const lx = Math.min(Math.max(2, x), W - tw - 2); ctx.fillStyle = "rgba(0,0,0,.88)"; ctx.fillRect(lx, y - 8 * vr, tw, 15 * vr); ctx.fillStyle = colr; ctx.fillText(txt, lx + 4 * hr, y + 3.5 * vr); };
      for (const z of dw.liq) {
        const x = X(z.i0), y1 = Y(z.top), y2 = Y(z.bottom); if (x === null || y1 === null || y2 === null) continue;
        ctx.fillStyle = "rgba(242,163,58,.09)"; ctx.fillRect(x, Math.min(y1, y2), W - x, Math.max(2, Math.abs(y2 - y1)));
        tag(`Liquidität ×${z.n}`, x + 2 * hr, Math.min(y1, y2) - 2 * vr, "rgba(242,163,58,.95)");
      }
      ctx.lineWidth = 1.2 * hr; ctx.setLineDash([7 * hr, 5 * hr]);
      for (const L of dw.trend) { ctx.strokeStyle = L.dir === 1 ? "rgba(0,255,102,.6)" : "rgba(255,30,86,.6)"; seg(X(L.i1), Y(L.p1), X(L.i2), Y(L.p2)); }
      ctx.setLineDash([]);
      for (const p of dw.patterns) {
        const focus = p.id === dw.focus, colr = p.dead ? "rgba(127,137,155,.6)" : p.dir === 1 ? "rgba(0,255,102,.95)" : p.dir === -1 ? "rgba(255,30,86,.95)" : "rgba(138,180,255,.95)";
        if (p.zones && !p.dead) {
          const x0 = X(p.zones.i0), x1 = X(p.zones.i1);
          if (x0 !== null && x1 !== null) {
            const box = (a, b, f) => { const ya = Y(a), yb = Y(b); if (ya === null || yb === null) return; ctx.fillStyle = f; ctx.fillRect(x0, Math.min(ya, yb), x1 - x0, Math.max(1, Math.abs(yb - ya))); };
            box(p.zones.target[0], p.zones.target[1], "rgba(0,255,102,.10)"); box(p.zones.stop[0], p.zones.stop[1], "rgba(255,30,86,.12)"); box(p.zones.entry[0], p.zones.entry[1], "rgba(123,97,255,.28)");
            tag("Ziel " + p.zones.target[1].toFixed(pxDec()), x1, Y(p.zones.target[1]), "rgba(0,255,102,.95)"); tag("Stop " + p.zones.stop[1].toFixed(pxDec()), x1, Y(p.zones.stop[1]), "rgba(255,30,86,.95)");
          }
        }
        ctx.strokeStyle = colr; ctx.lineWidth = (focus ? 2.6 : 1.6) * hr;
        for (const L of p.lines) { ctx.setLineDash(L.brk ? [6 * hr, 4 * hr] : p.dead ? [3 * hr, 3 * hr] : []); seg(X(L.i1), Y(L.p1), X(L.i2), Y(L.p2)); }
        ctx.setLineDash([]); ctx.fillStyle = colr;
        for (const q of p.points) { const x = X(q.i), y = Y(q.p); if (x === null || y === null) continue; ctx.beginPath(); ctx.arc(x, y, (focus ? 4 : 3) * hr, 0, Math.PI * 2); ctx.fill(); if (q.label) { ctx.fillText(q.label, x - ctx.measureText(q.label).width / 2, y + (q.type === 1 ? -7 : 14) * vr); } }
        if (p.retest) { const x = X(p.retest.i), y = Y(p.retest.p); if (x !== null && y !== null) { ctx.strokeStyle = "rgba(138,180,255,.95)"; ctx.beginPath(); ctx.arc(x, y, 5 * hr, 0, Math.PI * 2); ctx.stroke(); } }
        tag(`${p.name} · ${p.status}`, X(p.labelAt.i), Y(p.labelAt.p) + (p.labelAt.up ? -14 : 16) * vr, colr);
      }
      const a = dw.agent;
      if (a) {
        const x0 = X(a.i0) ?? 0;
        for (const [lab, v, c2] of [["MEGAMIND #" + a.seq + " Entry", a.entry, "#7B61FF"], ["Stop", a.sl, "#FF1E56"], ...a.targets.map((t, k) => ["Ziel " + (k + 1), t, "#00FF66"])]) {
          const y = Y(v); if (y === null) continue; ctx.strokeStyle = c2; ctx.lineWidth = 1.4 * hr; ctx.setLineDash([2 * hr, 3 * hr]); seg(x0, y, W, y); ctx.setLineDash([]); tag(`${lab} ${v.toFixed(pxDec())}`, W - 160 * hr, y, c2);
        }
      }
    },
  };
  candles.attachPrimitive(overlay);
  let axisLines = [];

  // ═══════════════ Chart-Daten & Live ═══════════════
  let bars = [], lastRun = null, provisional = null, lastClosedArr = null, loadToken = 0, firstRender = true, pollTimer = null, notifiedTime = null;
  let rowByTime = new Map(), barByTime = new Map(), baseMarkers = [], lastMarkerSig = "", projCache = null, activeTrade = null, valid = null;
  const histCache = new Map();
  const cacheKey = () => `${srcFor(S.market).id}|${S.market}|${S.tf}`;
  const isClosed = (b, tf) => b.time + (tf || S.tf) <= nowS();
  const inView = (b, tf, m) => !isGoldView(m) || TOI.sessionBar(b.time, tf || S.tf);
  const viewBars = () => (isGoldView() ? bars.filter((b) => TOI.sessionBar(b.time, S.tf)) : bars);
  function lastClosedView() { for (let i = bars.length - 1; i >= Math.max(0, bars.length - 6); i--) { const b = bars[i]; if (isClosed(b) && inView(b)) return b.time; } return null; }
  function formingBar() { const b = bars[bars.length - 1]; return b && !isClosed(b) && inView(b) ? b : null; }

  async function loadChart() {
    const token = ++loadToken; clearInterval(pollTimer); livePending = null; $("sPx").textContent = "—";
    candles.applyOptions({ priceFormat: { type: "price", precision: pxDec(), minMove: 1 / 10 ** pxDec() } });
    const src = srcFor(S.market);
    acct = paperStore.load(); firstPaperRender = true; loadServer(false);
    renderNote();
    const cached = histCache.get(cacheKey());
    try {
      if (cached && src.id !== "sim") { bars = cached; firstRender = true; notifiedTime = null; recompute(); await poll(true); }
      else {
        renderPill("Lade Historie …"); bars = []; setTxt($("qPx"), "—"); $("qPx").dataset.v = ""; // keine Kurse des vorherigen Markts anzeigen
        const h = await src.history(S.tf);
        if (token !== loadToken) return;
        if (h.length < (src.id === "etoro" ? 100 : 300)) throw new Error(`zu wenig Historie (${h.length} Kerzen)`);
        bars = h; conn.lastRestMs = Date.now(); firstRender = true; notifiedTime = null; recompute();
      }
      if (token !== loadToken) return;
      histCache.set(cacheKey(), bars); renderQuote(); // Kurs oben rechts zum neuen Markt
      overlay.flow = null; if (flowWanted()) loadFlow(true); else if (!FLOW_MK[S.market]) flowData = null;
      pollTimer = setInterval(() => poll(false), src.id === "binance" ? 30000 : src.pollMs);
      setupStream();
    } catch (e) {
      if (token !== loadToken) return;
      logErr("Historie " + M().symbol, e); conn.lastError = String(e.message || e);
      bars = []; candles.setData([]); vol.setData([]); // nie die Kerzen des vorherigen Markts unter neuem Namen stehen lassen
      $("gradeWhy").textContent = "Keine Daten: " + (e.message || e); renderPill();
    }
  }
  function mergeBar(b) {
    const i = bars.length - 1;
    if (i >= 0 && bars[i].time === b.time) { bars[i] = b; return; }
    if (i < 0 || b.time > bars[i].time) { bars.push(b); return; }
    for (let k = i - 1; k >= 0 && bars[k].time >= b.time; k--) if (bars[k].time === b.time) { bars[k] = b; return; }
  }
  async function poll(gap) {
    const token = loadToken, src = srcFor(S.market);
    try {
      const fresh = await src.latest(S.tf);
      if (token !== loadToken || !fresh.length) return;
      if (gap && bars.length && fresh[0].time > bars[bars.length - 1].time + S.tf) { const h = await src.history(S.tf); if (token !== loadToken) return; bars = h; conn.lastRestMs = Date.now(); recompute(); return; }
      for (const b of fresh) mergeBar(b);
      if (bars.length > D.HISTORY_BARS[S.tf] + 500) bars = bars.slice(-D.HISTORY_BARS[S.tf]);
      histCache.set(cacheKey(), bars); conn.lastRestMs = Date.now(); conn.lastError = null;
      const lc = lastClosedView();
      if (!lastRun || (lc !== null && lc !== lastRun.rows[lastRun.rows.length - 1].time)) recompute();
      else { const f = formingBar(); if (f) { safeUpd(candles, cbar(f)); liveProvisional(); } }
      renderPill();
    } catch (e) { conn.lastError = String(e.message || e); logErr("Abfrage " + M().symbol, e); renderPill(); }
  }
  const cbar = (b) => ({ time: chartTime(b.time), open: b.open, high: b.high, low: b.low, close: b.close });
  // Nach einem Markt-/TF-Wechsel kann ein Tick des alten Streams noch ausstehen → älter als die neue Serie: verwerfen statt Fehler
  const safeUpd = (series, d) => { try { series.update(d); } catch (e) { if (!/oldest data/.test(e.message)) throw e; } };

  // Live-Tick: sofort zeichnen (gebündelt pro Frame), Bewertung im Hintergrund ~1×/s
  let livePending = null, liveRaf = 0, lastPaint = 0, lastLiveRun = 0;
  function onLiveBar(b, closed) {
    mergeBar(b);
    if (closed) { recompute(); renderPill(); return; }
    if (inView(b)) scheduleLivePaint(b);
    if (Date.now() - lastLiveRun > 700) { lastLiveRun = Date.now(); liveProvisional(); }
  }
  function scheduleLivePaint(b) {
    livePending = b; if (liveRaf) return;
    const run = () => {
      liveRaf = 0; const x = livePending; livePending = null; if (!x) return;
      if (performance.now() - lastPaint < 120) { livePending = livePending || x; liveRaf = requestAnimationFrame(run); return; }
      lastPaint = performance.now();
      safeUpd(candles, cbar(x));
      if (S.ind.vol) safeUpd(vol, { time: chartTime(x.time), value: x.volume, color: x.close >= x.open ? "rgba(150,252,151,.35)" : "rgba(237,112,100,.35)" });
      if (projCache && formingBar() && projCache.t0 === formingBar().time) { projCache.delta = x.close - projCache.p0; overlay.proj = projCache; overlay.update(); }
      flash($("sPx"), x.close);
    };
    liveRaf = requestAnimationFrame(run);
  }
  const setTxt = (el, t) => { if (el && el.textContent !== t) el.textContent = t; };
  const lastFlash = new WeakMap();
  function flash(el, v) {
    if (!el) return; const prev = lastFlash.get(el); el.textContent = px(v); lastFlash.set(el, v);
    if (prev !== undefined && v !== prev && el.animate) el.animate([{ backgroundColor: v > prev ? "rgba(150,252,151,.35)" : "rgba(237,112,100,.35)" }, { backgroundColor: "rgba(0,0,0,0)" }], { duration: 800, easing: "ease-out" });
  }

  let fullBusy = false, fullAgain = false, provBusy = false, provAgain = false;
  async function recompute() {
    if (fullBusy) { fullAgain = true; return; }
    fullBusy = true;
    try {
      do {
        fullAgain = false;
        const p = params(), vb = viewBars();
        const closed = vb.filter((b) => isClosed(b));
        const forming = vb.length && !isClosed(vb[vb.length - 1]) ? vb[vb.length - 1] : null;
        if (closed.length < 50) { renderPill("Zu wenige Kerzen in Handelszeiten"); break; }
        const token = loadToken;
        const res = await compute("full", "chart", closed, p);
        if (token !== loadToken) { fullAgain = true; continue; }
        lastRun = res; lastClosedArr = closed;
        valid = D.validateBars(closed.slice(-1500), S.tf, isGoldView() ? (t, tf) => TOI.sessionBar(t, tf) : null);
        render(closed, forming, p);
        checkNewSignal(); paperStep(closed, p);
        if (S.mmDraw) liveAnalysis(false);
        if (forming) liveProvisional(); else { provisional = null; renderLive(); }
        renderDash();
      } while (fullAgain);
    } catch (e) { logErr("Berechnung", e); } finally { fullBusy = false; }
  }
  async function liveProvisional() {
    if (!lastRun) return;
    if (provBusy) { provAgain = true; return; }
    provBusy = true;
    try {
      do {
        provAgain = false;
        const f = formingBar();
        if (!f) { provisional = null; renderLive(); break; }
        const token = loadToken, closed = lastClosedArr || viewBars().filter((b) => isClosed(b));
        const r = await compute("prov", "chart", closed, params(), Object.assign({}, f));
        if (token !== loadToken) break;
        provisional = r.last; provisional._forming = Object.assign({}, f); provisional._logical = closed.length;
        renderLive(); renderSide();
      } while (provAgain);
    } catch (e) { logErr("Vorschau", e); } finally { provBusy = false; }
  }

  // ═══════════════ MEGAMIND: Live-Analyse & Zeichnungen ═══════════════
  let analysis = null, lastScan = null, focusId = null;
  function liveAnalysis(force) {
    if (!(S.mmDraw || force) || !lastClosedArr || !lastRun) return null;
    const vb = lastClosedArr, n = vb.length, k = S.tf >= 14400 ? 4 : 4;
    const sc = PAT.scan(vb, { k }); lastScan = { sc, bars: vb, market: S.market, tf: S.tf };
    const A = sc.atr, aN = A[n - 1], price = bars.length ? bars[bars.length - 1].close : vb[n - 1].close;
    // relevante Formationen: aktiv + in den letzten 150 Kerzen beendet (invalidierte bleiben sichtbar), max. 6
    // Nicht überladen: max. 3 Formationen – laufende zuerst, beendete nur, wenn jung (≤ 60 Kerzen), davon höchstens eine invalidierte/gescheiterte
    const deadSt = ["INVALIDATED", "EXPIRED", "FAILED", "TIMEOUT"];
    const live = sc.patterns.filter((p) => !p.closedStatus).sort((a, b) => b.detIdx - a.detIdx);
    const done = sc.patterns.filter((p) => p.closedStatus && p.endIdx >= n - 60).sort((a, b) => b.endIdx - a.endIdx);
    let pats = live.slice(0, 3);
    for (const p of done) { if (pats.length >= 3) break; if (deadSt.includes(p.status) && pats.some((q) => deadSt.includes(q.status))) continue; pats.push(p); }
    if (focusId && !pats.some((p) => p.id === focusId)) { const f = sc.patterns.find((p) => p.id === focusId); if (f) pats.push(f); }
    const disp = pats.map((p) => {
      const dead = ["INVALIDATED", "EXPIRED", "FAILED", "TIMEOUT"].includes(p.status);
      const end = p.bIdx ?? (p.closedStatus ? p.endIdx : n - 1);
      const lines = p.lines.map((L) => { const to = L.role === "pole" || L.role === "handle" ? L.i2 : end; return { i1: L.i1, p1: L.p1, i2: to, p2: PAT.lineAt(L, to), brk: L.role === "breakout" }; });
      let zones = null;
      const lvl = p.bLevel ?? (p.breakout.kind === "h" ? p.breakout.level : p.breakout.kind === "line" ? PAT.lineAt(p.breakout.line, n - 1) : NaN);
      const tgt = Number.isFinite(p.target) ? p.target : Number.isFinite(lvl) && p.dir !== 0 && Number.isFinite(p.targetFromBreakout) ? lvl + p.targetFromBreakout : NaN;
      if (Number.isFinite(lvl) && Number.isFinite(tgt) && Number.isFinite(p.stop)) { const i0 = p.bIdx ?? n - 1; zones = { i0, i1: i0 + 15, entry: [lvl - 0.15 * aN, lvl + 0.15 * aN], stop: [lvl, p.stop], target: [lvl, tgt] }; }
      const lastPt = p.points[p.points.length - 1];
      return { id: p.id, type: p.type, name: p.name, status: p.status, dir: p.dir, dead, lines, points: p.points, zones, retest: p.retest ? { i: p.retest.i, p: vb[p.retest.i].close } : null, labelAt: { i: p.points[0].i, p: p.points[0].p, up: p.points[0].type === 1 }, raw: p };
    });
    // Trendlinien aus den letzten zwei bestätigten Hochs bzw. Tiefs
    const piv = sc.pivots, hs = piv.filter((q) => q.type === 1).slice(-2), ls = piv.filter((q) => q.type === -1).slice(-2), trend = [];
    for (const [pr, d] of [[hs, -1], [ls, 1]]) if (pr.length === 2 && pr[0].i >= n - 250) { const L = { i1: pr[0].i, p1: pr[0].p, i2: pr[1].i, p2: pr[1].p }; trend.push({ i1: L.i1, p1: L.p1, i2: n - 1, p2: PAT.lineAt(L, n - 1), dir: d }); }
    // Liquidität: gleiche Hochs/Tiefs (≥ 2 Swingpunkte innerhalb 0,25 ATR) der letzten 300 Kerzen
    const liq = [];
    for (const t of [1, -1]) {
      const q = piv.filter((x) => x.type === t && x.i >= n - 300).sort((a, b) => a.p - b.p);
      for (let i = 0; i < q.length; i++) { let j = i; while (j + 1 < q.length && q[j + 1].p - q[i].p <= 0.25 * aN) j++; if (j > i) { const grp = q.slice(i, j + 1); liq.push({ i0: Math.min(...grp.map((x) => x.i)), top: grp[grp.length - 1].p + 0.1 * aN, bottom: grp[0].p - 0.1 * aN, n: grp.length, mid: (grp[0].p + grp[grp.length - 1].p) / 2 }); i = j; } }
    }
    liq.sort((a, b) => Math.abs(a.mid - price) - Math.abs(b.mid - price)); liq.splice(2);
    // Agenten-Position im selben Markt/TF
    const ag = MMUI && MMUI.state, ap = ag && ag.acct.pos && ag.market === S.market && ag.tf === S.tf ? ag.acct.pos : null;
    const agent = ap ? { seq: ap.seq, entry: ap.entry, sl: ap.sl, targets: ap.targets.filter((t) => !t.done).map((t) => t.price), i0: vb.findIndex((b) => b.time >= ap.signalTime) } : null;
    overlay.dw = S.mmDraw || force ? { patterns: disp, trend, liq, agent, focus: focusId } : null;
    overlay.update();
    // Bericht
    const ds = dsChart(), r = lastRun.rows[lastRun.rows.length - 1];
    const act = disp.filter((p) => !p.dead && p.status === "FORMING");
    const trig = act.map((p) => { const L = p.raw.breakout; const lv = L.kind === "h" ? L.level : L.kind === "line" ? PAT.lineAt(L.line, n - 1) : NaN; return Number.isFinite(lv) ? `${p.name}: Schluss ${p.dir === 1 ? "über" : p.dir === -1 ? "unter" : "jenseits"} ${lv.toFixed(pxDec())} (${((lv - price) / aN).toFixed(1)} ATR entfernt)` : `${p.name}: Ausbruch aus einer der beiden Linien`; });
    const best = disp.find((p) => !p.dead && p.zones && p.dir !== 0);
    const libSt = (type) => { const st = RESEARCH && RESEARCH.registry.strategies.find((x) => x.id === "pattern-" + type); return st ? st.status : "—"; };
    analysis = { title: `${M().name} ${TF_LABEL[S.tf]}`, at: nowS(), patterns: disp.map((p) => ({ id: p.id, name: p.name, status: p.status, detTime: p.raw.detTime, bTime: p.raw.bTime })),
      steps: [
        { k: "1 Datenqualität", v: `${ds.status}${ds.reasons.length ? " – " + ds.reasons.join(", ") : ""} · fehlende Kerzen ${valid ? valid.missing : "—"}` },
        { k: "2 Chart", v: `${n} geschlossene Kerzen bis ${fmtT(vb[n - 1].time)} · Kurs ${px(price)}` },
        { k: "3 Marktstruktur", v: `Struktur ${r.structState === 1 ? "steigend (HH/HL)" : r.structState === -1 ? "fallend (LH/LL)" : "neutral"} · HTF ${r.htfActive ? (r.htfDir === 1 ? "steigend" : r.htfDir === -1 ? "fallend" : "neutral") : "n. v."}` },
        { k: "4 Swingpunkte", v: `${piv.length} bestätigte Swingpunkte (Stärke ${k}) · letztes Hoch ${hs.length ? px(hs[hs.length - 1].p) : "—"} · letztes Tief ${ls.length ? px(ls[ls.length - 1].p) : "—"}` },
        { k: "5 Pattern-Kandidaten", v: `${sc.patterns.length} Formationen in ${n} Kerzen erkannt, ${disp.length} relevant (${act.length} in Bildung)` },
        { k: "6 Gezeichnet", v: disp.length ? disp.map((p) => `${p.name} (${p.status})`).join(", ") : "keine – nichts Relevantes" },
        { k: "7 Trendlinien", v: trend.length ? trend.map((t) => `${t.dir === 1 ? "Unterstützung" : "Widerstand"} bei ${px(t.p2)}`).join(" · ") : "keine aktuelle" },
        { k: "8 Support/Resistance", v: `${overlay.zones.length} Zonen (TOI-Engine)` },
        { k: "9 Liquidität", v: liq.length ? liq.map((z) => `${px(z.mid)} (×${z.n})`).join(" · ") : "keine gleichen Hochs/Tiefs" },
        { k: "10 Trigger", v: trig.length ? trig.join(" · ") : "kein offener Formations-Trigger" },
        { k: "11 Szenario", v: best ? `${best.name}: Entry-Zone ${px(best.zones.entry[0])}–${px(best.zones.entry[1])} · Stop ${px(best.zones.stop[1])} · Ziel ${px(best.zones.target[1])} (Formation als Strategie: ${libSt(best.type)})` : "kein Formations-Szenario" },
      ],
      risks: [ds.status === "LIVE" ? "Daten aktuell" : `Datenstatus ${ds.status} – keine Signale`, "Keine der Formationen hat das Lab-Gate nach Kosten bestanden – Zeichnung ist Analyse, kein Signal",
        "Formationen bleiben nach Erkennung unverändert (kein Repaint); Ziel/Stop richtungsoffener Formationen entstehen erst beim Ausbruch", isGoldView() ? "PAXG/XAUT ≠ Spot-Gold ≠ eToro-Kurs" : "Krypto: 1 % eToro-Gebühr je Seite"] };
    if (MMUI) MMUI.render();
    return analysis;
  }
  chart.subscribeClick((param) => {
    if (!overlay.dw || !param.point || param.logical === undefined || !lastScan) return;
    const idx = Math.round(param.logical), price = candles.coordinateToPrice(param.point.y); if (price === null) return;
    const aN = lastScan.sc.atr[Math.min(lastScan.bars.length - 1, Math.max(0, idx))] || 1;
    let best = null, bd = Infinity;
    for (const p of overlay.dw.patterns) {
      const lo = Math.min(...p.points.map((q) => q.i)) - 3, hi = Math.max(p.zones ? p.zones.i1 : 0, ...p.lines.map((l) => l.i2)) + 3;
      if (idx < lo || idx > hi) continue;
      let d = Math.min(...p.points.map((q) => Math.abs(q.p - price) + Math.abs(q.i - idx) * 0.05 * aN));
      for (const L of p.lines) if (idx >= L.i1 && idx <= L.i2) d = Math.min(d, Math.abs(L.p1 + (L.p2 - L.p1) * (idx - L.i1) / Math.max(1, L.i2 - L.i1) - price));
      if (p.zones && idx >= p.zones.i0 && idx <= p.zones.i1) { const z = p.zones; const lo2 = Math.min(z.stop[1], z.target[1]), hi2 = Math.max(z.stop[1], z.target[1]); if (price >= lo2 && price <= hi2) d = Math.min(d, 0.5 * aN); }
      if (d < bd) { bd = d; best = p; }
    }
    if (best && bd <= 2 * aN) showPatternDialog(best.raw);
  });
  function showPatternDialog(p) {
    focusId = p.id; liveAnalysis(true);
    const ag = MMUI && MMUI.state, trades = ag ? ag.acct.closed.filter((t) => t.patternId === p.id) : [], open = ag && ag.acct.pos && ag.acct.pos.patternId === p.id ? ag.acct.pos : null;
    const logs = ag ? ag.log.filter((l) => l.ref === p.id) : [];
    const st = RESEARCH && RESEARCH.registry.strategies.find((x) => x.id === "pattern-" + p.type);
    const rk = ag && ag.learn.ranking.find((x) => x.id === "pattern-" + p.type);
    let why;
    if (open) why = `MEGAMIND hat Paper-Trade #${open.seq} auf diesen Ausbruch eröffnet.`;
    else if (trades.length) why = `MEGAMIND hat ${trades.length} Paper-Trade(s) auf diese Formation ausgeführt: ` + trades.map((t) => `#${t.seq} ${eur(t.pnlEur, true)}`).join(", ");
    else if (p.status === "FORMING") why = "Kein Trade: Formation noch nicht bestätigt (kein Ausbruch per Schlusskurs).";
    else if (["INVALIDATED", "EXPIRED"].includes(p.status)) why = `Kein Trade: Formation ${p.status === "INVALIDATED" ? "vor dem Ausbruch invalidiert" : "ohne Ausbruch verfallen"}.`;
    else if (!ag || ag.market !== S.market || ag.tf !== S.tf) why = `Kein Agenten-Bezug: MEGAMIND beobachtet ${ag ? `${MARKETS[ag.market].name} ${TF_LABEL[ag.tf]}` : "nichts"} (${ag ? ag.mode : "—"}).`;
    else if (rk && !rk.rank) why = `Blockiert: Strategie „${rk.name}“ ist ${rk.state} – ${rk.stateReason}.`;
    else if (ag.mode !== "RUNNING") why = `Kein Trade: MEGAMIND ist ${ag.mode}.`;
    else why = "Kein Trade auf diese Formation protokolliert (Ausbruch lag vor dem Agenten-Start, Position offen oder Risk-Engine – siehe Live-Log).";
    const ev = p.events.map((e) => `<li><b>${e.status}</b> ${fmtT(e.t)} – ${esc(e.note || "")}</li>`).join("");
    $("patDlgBody").innerHTML = `<h3>${esc(p.name)} <span class="hs hs-${p.status}">${p.status}</span></h3><div class="mu">${esc(PAT.CATALOG[p.type].category)} · erkannt ${fmtT(p.detTime)} (Bestätigung des letzten Swingpunkts) · Version ${p.version}</div>` +
      `<h4>Warum erkannt – Regeln</h4><ul class="xl">${p.rules.map((r) => `<li><span class="s ${r.ok ? "ok" : "no"}">${r.ok ? "✓" : "✗"}</span><span>${esc(r.name)}${r.value ? ` <span class="mu">(${esc(r.value)})</span>` : ""}${r.required ? "" : ' <span class="mu">– informativ</span>'}</span></li>`).join("")}</ul>` +
      `<h4>Verwendete Punkte</h4><div class="mu">${p.points.map((q) => `${esc(q.label || "")} ${px(q.p)} (${fmtT(q.t)})`).join(" · ")}</div>` +
      `<h4>Status</h4><dl class="kv"><dt>Bestätigt</dt><dd>${p.bTime ? "ja – " + fmtT(p.bTime) + " @ " + px(p.bPrice) : "nein"}</dd><dt>Trigger</dt><dd>${esc(PAT.CATALOG[p.type].trigger)}</dd><dt>Invalidierung</dt><dd>${esc(PAT.CATALOG[p.type].invalid)}${Number.isFinite(p.invalid) ? " · Niveau " + px(p.invalid) : ""}</dd><dt>Stop / Ziel</dt><dd>${px(p.stop)} / ${px(p.target)}</dd><dt>Retest</dt><dd>${p.retest ? fmtT(p.retest.t) : "—"}</dd></dl>` +
      `<h4>Verlauf</h4><ul>${ev}</ul><h4>Trade ausgelöst oder blockiert?</h4><div>${esc(why)}</div>` + (logs.length ? `<div class="mu" style="margin-top:4px">${logs.slice(-4).map((l) => esc(new Date(l.t * 1000).toLocaleTimeString("de-DE") + " " + l.step + ": " + l.msg)).join("<br>")}</div>` : "") +
      `<h4>Evidenz als Strategie</h4><div class="mu">${st ? `Strategy Registry: ${st.status}` : "noch nicht getestet"} – Erkennung ≠ Profitabilität. Details in der Pattern Library.</div>`;
    $("dlgPat").showModal();
  }
  function setDraw(on) { S.mmDraw = !!on; save(); if (on) liveAnalysis(true); else { overlay.dw = null; focusId = null; overlay.update(); } }
  function focusPattern(id) { focusId = id; S.mmDraw = true; save(); go("chart"); liveAnalysis(true); const p = lastScan && lastScan.sc.patterns.find((x) => x.id === id); if (p) { const i0 = p.points[0].i; chart.timeScale().setVisibleLogicalRange({ from: Math.max(0, i0 - 40), to: (p.bIdx ?? p.endIdx) + 40 }); } }
  function findPatternInChart(type) {
    S.mmDraw = true; save(); go("chart"); liveAnalysis(true);
    const p = lastScan && lastScan.sc.patterns.filter((x) => x.type === type).pop();
    if (!p) { toast(`Keine „${PAT.CATALOG[type].name}“ im geladenen ${M().name}-${TF_LABEL[S.tf]}-Chart erkannt.`); return; }
    focusPattern(p.id); toast(`${p.name} vom ${fmtT(p.detTime)} · ${p.status}`);
  }

  // ═══════════════ Chart zeichnen ═══════════════
  const SHORT = { "Bullish Engulfing": "Engulf", "Bearish Engulfing": "Engulf", "Hammer": "Hammer", "Shooting Star": "S-Star", "Morning Star": "M-Star", "Evening Star": "E-Star", "Three White Soldiers": "3 Soldiers", "Three Black Crows": "3 Crows", "Doppelboden": "Doppelboden", "Doppeltop": "Doppeltop" };
  function render(closed, forming, p) {
    const rows = lastRun.rows, all = forming ? closed.concat([forming]) : closed;
    candles.setData(all.map(cbar));
    vol.setData(S.ind.vol ? all.map((b) => ({ time: chartTime(b.time), value: Number.isFinite(b.volume) ? b.volume : 0, color: b.close >= b.open ? "rgba(150,252,151,.35)" : "rgba(237,112,100,.35)" })) : []);
    const line = (k) => rows.map((r) => (na(r[k]) ? { time: chartTime(r.time) } : { time: chartTime(r.time), value: r[k] }));
    for (const [k, key] of [["ema9", "emaFast"], ["ema20", "emaMid"], ["ema50", "emaSlow"], ["ema200", "emaTrend"]]) { sE[k].setData(S.ind[k] ? line(key) : []); }
    sVwap.setData(S.ind.vwap ? rows.map((r) => (r.vwapValid ? { time: chartTime(r.time), value: r.vwap } : { time: chartTime(r.time) })) : []);
    renderSub(rows, forming);

    const mk = [], recent = rows.length > 800 ? rows.slice(-800) : rows;
    if (S.ind.struct) for (const r of recent) {
      if (r.newPH && r.phTime !== null) mk.push({ time: chartTime(r.phTime), position: "aboveBar", color: "rgba(255,30,86,.7)", shape: "arrowDown", size: 0.45, text: na(r.prevSH) ? "" : r.lastSH > r.prevSH ? "HH" : "LH" });
      if (r.newPL && r.plTime !== null) mk.push({ time: chartTime(r.plTime), position: "belowBar", color: "rgba(0,255,102,.7)", shape: "arrowUp", size: 0.45, text: na(r.prevSL) ? "" : r.lastSL > r.prevSL ? "HL" : "LL" });
      if (r.bosUp) mk.push({ time: chartTime(r.time), position: "aboveBar", color: "rgba(0,255,102,.9)", shape: "square", size: 0.35, text: "BOS" });
      if (r.bosDn) mk.push({ time: chartTime(r.time), position: "belowBar", color: "rgba(255,30,86,.9)", shape: "square", size: 0.35, text: "BOS" });
      if (r.retestUp) mk.push({ time: chartTime(r.time), position: "belowBar", color: "rgba(138,180,255,.95)", shape: "circle", size: 0.4, text: "Retest" });
      if (r.retestDn) mk.push({ time: chartTime(r.time), position: "aboveBar", color: "rgba(138,180,255,.95)", shape: "circle", size: 0.4, text: "Retest" });
    }
    if (S.ind.patterns) for (const r of recent) {
      if (r.patBull.length) mk.push({ time: chartTime(r.time), position: "belowBar", color: "rgba(0,255,102,.9)", shape: "circle", size: 0.35, text: S.patternNames ? r.patBull.map((x) => SHORT[x] || x).join(" · ") : "" });
      if (r.patBear.length) mk.push({ time: chartTime(r.time), position: "aboveBar", color: "rgba(255,30,86,.9)", shape: "circle", size: 0.35, text: S.patternNames ? r.patBear.map((x) => SHORT[x] || x).join(" · ") : "" });
    }
    if (S.ind.signals) for (const s of lastRun.signals) {
      const strong = /STRONG/.test(s.grade || "");
      mk.push({ time: chartTime(s.time), position: s.dir === 1 ? "belowBar" : "aboveBar", color: s.dir === 1 ? (strong ? "#66FFA3" : "#00FF66") : (strong ? "#FF5C85" : "#FF1E56"), shape: s.dir === 1 ? "arrowUp" : "arrowDown", size: strong ? 1.8 : 1.4, text: `${s.grade || (s.dir === 1 ? "BUY" : "SELL")} ${Math.round(s.score)}` });
    }
    mk.sort((a, b) => a.time - b.time);
    baseMarkers = mk; lastMarkerSig = ""; candles.setMarkers(mk);
    rowByTime = new Map(rows.map((r) => [chartTime(r.time), r]));
    barByTime = new Map(all.map((b) => [chartTime(b.time), b]));
    overlay.zones = S.ind.zones ? lastRun.zones.res.map((z) => Object.assign({}, z, { left: chartTime(z.left), isRes: true })).concat(lastRun.zones.sup.map((z) => Object.assign({}, z, { left: chartTime(z.left), isRes: false }))) : [];
    overlay.ribbon = S.ind.trend ? rows.map((r) => r.structState) : null;
    const last = rows[rows.length - 1];
    computeActiveTrade(closed);
    drawProjection(last, closed[closed.length - 1].time, closed[closed.length - 1].close, closed.length - 1, p);
    if (firstRender) { pendingFit = { n: all.length, proj: S.ind.proj ? p.projBars + 4 : 10 }; firstRender = false; applyFit(); }
    renderSide(); renderHistory(); renderNote();
  }
  // Standard-Zoom erst anwenden, wenn der Chart sichtbar ist (verborgene Ansicht hat Breite 0)
  let pendingFit = null;
  function applyFit() {
    if (!pendingFit || $("chartMain").clientWidth < 50) return;
    const span = window.innerWidth < 700 ? 70 : 150, f = pendingFit; pendingFit = null;
    chart.timeScale().setVisibleLogicalRange({ from: Math.max(0, f.n - span), to: f.n + f.proj });
  }
  function renderSub(rows, forming) {
    const show = S.sub;
    $("chartSub").classList.toggle("off", show === "off");
    chart.applyOptions({ timeScale: { visible: show === "off" } });
    const pad = (arr) => (forming ? arr.concat([{ time: chartTime(forming.time) }]) : arr);
    const L = (k) => pad(rows.map((r) => (na(r[k]) ? { time: chartTime(r.time) } : { time: chartTime(r.time), value: r[k] })));
    subS.rsi.setData(show === "rsi" ? L("rsi") : []);
    subS.macdH.setData(show === "macd" ? pad(rows.map((r) => (na(r.macdHist) ? { time: chartTime(r.time) } : { time: chartTime(r.time), value: r.macdHist, color: r.macdHist >= 0 ? "rgba(0,255,102,.6)" : "rgba(255,30,86,.6)" }))) : []);
    subS.macdL.setData(show === "macd" ? L("macdLine") : []); subS.macdS.setData(show === "macd" ? L("macdSignal") : []);
    subS.atr.setData(show === "atr" ? L("atr") : []);
    const fd = flowSeries(rows); // MEGAMIND v2: CVD / Delta aus echten Aggressor-Daten des Stellvertreters (1h)
    subS.cvd.setData(show === "cvd" && fd ? pad(fd.map((x) => (x.c === null ? { time: x.time } : { time: x.time, value: x.c }))) : []);
    subS.dlt.setData(show === "delta" && fd ? pad(fd.map((x) => (x.d === null ? { time: x.time } : { time: x.time, value: x.d, color: x.d >= 0 ? "rgba(0,255,102,.6)" : "rgba(255,30,86,.6)" }))) : []);
    $("subLabel").textContent = show === "rsi" ? "RSI 14 · 30 / 70" : show === "macd" ? "MACD 12/26/9 · Histogramm, Linie, Signal" : show === "atr" ? "ATR 14" : show === "cvd" || show === "delta" ? (fd ? `${show === "cvd" ? "CVD (kumuliertes Delta)" : "Delta je Stunde"} · aggressive Käufe − Verkäufe in USD · ${flowData.symbols.join("+")} (Stellvertreter)` : "CVD/Delta: nur Gold und EUR/USD mit Server – Daten werden geladen …") : "";
    const r = chart.timeScale().getVisibleLogicalRange(); if (r && show !== "off") { syncing = true; sub.timeScale().setVisibleLogicalRange(r); syncing = false; }
  }
  function computeActiveTrade(closed) {
    for (const l of axisLines) candles.removePriceLine(l); axisLines = [];
    activeTrade = null; overlay.trade = null;
    const sig = lastRun.signals[lastRun.signals.length - 1];
    if (sig) {
      const after = closed.filter((b) => b.time > sig.time);
      const tr = RD.trackSignal(sig, after);
      const age = after.length;
      if (!tr.stopped && tr.tpHit < 4 && age <= params().evalBars) activeTrade = Object.assign({}, sig, { track: tr, ageBars: age });
    }
    drawTradeOverlay();
  }
  function drawTradeOverlay() {
    overlay.trade = null;
    for (const l of axisLines) candles.removePriceLine(l); axisLines = [];
    if (!S.ind.levels) { overlay.update(); return; }
    const last = lastRun && lastRun.rows[lastRun.rows.length - 1];
    let t = null;
    if (activeTrade) t = { s: activeTrade, prov: false, t0: activeTrade.time, label: `${activeTrade.grade} · seit ${activeTrade.ageBars} Kerzen${activeTrade.track.tpHit ? " · TP" + activeTrade.track.tpHit + " erreicht" : ""}` };
    else if (provisional && (provisional.rawBuy || provisional.rawSell) && provisional._forming) { const d = provisional.rawBuy ? 1 : -1; t = { s: Object.assign({ dir: d, grade: provisional.grade }, d === 1 ? provisional.levelsL : provisional.levelsS), prov: true, t0: provisional._forming.time, label: `${provisional.grade}? · vorläufig` }; }
    if (t && !na(t.s.sl)) {
      const atr = last ? last.atr : 0, n = lastClosedArr ? lastClosedArr.length : 0;
      overlay.trade = { t0: chartTime(t.t0), endLogical: n + 18, entry: t.s.entry, sl: t.s.sl, tp1: t.s.tp1, tp2: t.s.tp2, tp3: t.s.tp3, tp4: t.s.tp4, zoneLo: t.s.entry - 0.15 * atr, zoneHi: t.s.entry + 0.15 * atr, dir: t.s.dir, prov: t.prov, label: t.label };
      const add = (p, c, title) => axisLines.push(candles.createPriceLine({ price: p, color: c, lineWidth: 1, lineVisible: false, axisLabelVisible: true, title }));
      add(t.s.sl, "#FF1E56", "SL"); add(t.s.entry, "#7B61FF", "Entry"); add(t.s.tp1, "#00FF66", "TP1"); add(t.s.tp2, "#00FF66", "TP2");
    }
    overlay.update();
  }
  function drawProjection(r, t0, p0, logical0, p) {
    if (!S.ind.proj || !r || na(r.atr) || na(r.slope)) { overlay.proj = null; projCache = null; overlay.update(); return; }
    const pp = p || params();
    const pr = TOI.project(p0, r.atr, r.slope, pp, r.resBot, r.supTop), w = TOI.scenarioWeights(r.scoreL, r.scoreS);
    projCache = { t0, p0, logical0, up: pr.up, base: pr.base, dn: pr.dn, pU: w.bull, pD: w.bear, pN: w.base, wU: w.bull >= w.bear && w.bull >= w.base ? 2 : 1, wD: w.bear > w.bull && w.bear >= w.base ? 2 : 1, delta: 0 };
    const ro = pp.projBars + 6; if (chart.timeScale().options().rightOffset < ro) { chart.timeScale().applyOptions({ rightOffset: ro }); sub.timeScale().applyOptions({ rightOffset: ro }); }
    overlay.proj = projCache; overlay.update();
  }
  function renderLive() {
    const pv = provisional, f = pv && pv._forming, mk = baseMarkers.slice();
    if (pv && f) {
      const t = chartTime(f.time);
      if (S.ind.patterns && pv.patBull.length) mk.push({ time: t, position: "belowBar", color: "rgba(0,255,102,.55)", shape: "circle", size: 0.5, text: pv.patBull[0] + "?" });
      if (S.ind.patterns && pv.patBear.length) mk.push({ time: t, position: "aboveBar", color: "rgba(255,30,86,.55)", shape: "circle", size: 0.5, text: pv.patBear[0] + "?" });
      if (S.ind.signals && pv.rawBuy) mk.push({ time: t, position: "belowBar", color: "rgba(0,255,102,.6)", shape: "arrowUp", size: 1.2, text: pv.grade + "?" });
      if (S.ind.signals && pv.rawSell) mk.push({ time: t, position: "aboveBar", color: "rgba(255,30,86,.6)", shape: "arrowDown", size: 1.2, text: pv.grade + "?" });
      if (S.projLive !== false) drawProjection(pv, f.time, bars[bars.length - 1].close, pv._logical);
      rowByTime.set(t, Object.assign({}, pv, { _prov: true }));
    }
    const sig = mk.length + "|" + mk.slice(-4).map((m) => m.time + m.text).join(",");
    if (sig !== lastMarkerSig) { lastMarkerSig = sig; candles.setMarkers(mk); }
    if (!activeTrade) drawTradeOverlay();
  }
  function renderNote() {
    const m = M(), src = srcFor(S.market), p = lastRun ? params() : null;
    $("cnote").innerHTML = `<b>${esc(m.symbol)}</b><span>${TF_LABEL[S.tf]}</span><span>${esc(src.label)}</span>` + (p ? `<span>HTF ${TF_LABEL[p.htfSec] || Math.round(p.htfSec / 86400) + "T"}</span>` : "");
    const b = $("banner");
    if (src.id === "sim") { b.className = "on errbox"; b.textContent = "SIMULATION – keine echten Marktdaten"; }
    else if (isGoldView() && !TOI.goldOpen(nowS())) { b.className = "on warnbox"; b.textContent = "Gold-Markt geschlossen – Bewertung der letzten Handelskerze"; }
    else b.className = "";
  }

  // Inspektor
  chart.subscribeCrosshairMove((param) => {
    const box = $("inspect");
    if (!param || param.time === undefined || !param.point) { box.style.display = "none"; return; }
    const r = rowByTime.get(param.time), b = barByTime.get(param.time);
    if (!b) { box.style.display = "none"; return; }
    let h = `<div class="row"><b>${fmtT(param.time - TZ)}</b><span class="mu">${TF_LABEL[S.tf]}</span></div><div class="mu num">O ${px(b.open)} · H ${px(b.high)} · T ${px(b.low)} · S ${px(b.close)}</div>`;
    if (r) {
      h += `<div class="row" style="margin-top:4px">${r._prov ? '<span class="wa">laufend · vorläufig</span>' : gradeTag(r.grade)}<span>L <b class="ok">${Math.round(r.scoreL)}</b> · S <b class="no">${Math.round(r.scoreS)}</b></span></div><div class="mu">${esc(r.why)}</div>`;
      const pats = [...r.patBull.map((x) => `<span class="ok">${esc(x)}</span>`), ...r.patBear.map((x) => `<span class="no">${esc(x)}</span>`), ...(r.patNeutral || []).map((x) => `<span class="mu">${esc(x)}</span>`)];
      if (pats.length) h += `<div>Muster: ${pats.join(", ")}</div>`;
      if (r.bosUp || r.bosDn || r.retestUp || r.retestDn) h += `<div>${[r.bosUp && "BOS ↑", r.bosDn && "BOS ↓", r.retestUp && "Retest ↑", r.retestDn && "Retest ↓"].filter(Boolean).join(" · ")}</div>`;
      h += `<div class="mu">RSI ${na(r.rsi) ? "—" : r.rsi.toFixed(0)} · Struktur ${r.structState === 1 ? "↑" : r.structState === -1 ? "↓" : "–"} · HTF ${r.htfActive ? (r.htfDir === 1 ? "↑" : r.htfDir === -1 ? "↓" : "–") : "n. v."}</div>`;
    } else h += '<div class="wa">laufende Kerze – Bewertung folgt</div>';
    box.innerHTML = h; box.style.display = "block";
  });

  // ═══════════════ Seitenpanel (Setup-Detail) ═══════════════
  const ref = () => S.refs[S.market] || null;
  const withRef = (v) => (na(v) || !ref() ? v : v + ref().offset);
  function currentSetup() {
    const r = lastRun && lastRun.rows[lastRun.rows.length - 1]; if (!r) return null;
    if (activeTrade) return { dir: activeTrade.dir, lv: activeTrade, signal: true, label: `${activeTrade.grade} aktiv (seit ${activeTrade.ageBars} Kerzen)` };
    const dir = r.rawSell || (!r.rawBuy && r.scoreS > r.scoreL) ? -1 : 1;
    return { dir, lv: dir === 1 ? r.levelsL : r.levelsS, signal: false, label: r.rawBuy || r.rawSell ? `${r.grade} – Setup erfüllt (Cooldown)` : `${dir === 1 ? "Long" : "Short"}-Level · hypothetisch` };
  }
  function renderSide() {
    const r = lastRun && lastRun.rows[lastRun.rows.length - 1]; if (!r) return;
    const p = params(), g = r.grade;
    $("gradeBox").className = /BUY/.test(g) ? "buy" : /SELL/.test(g) ? "sell" : "wait";
    $("gradeTxt").textContent = g; $("gradeWhy").textContent = r.why; $("sigTime").textContent = fmtT(r.time);
    const bar = (id, v) => { $("f" + id).style.width = Math.max(0, Math.min(100, v)) + "%"; $("v" + id).textContent = Math.round(v); $("t" + id).style.left = p.threshold + "%"; };
    bar("L", r.scoreL); bar("S", r.scoreS);
    const pv = provisional;
    if (pv) {
      const pats = pv.patBull.concat(pv.patBear);
      const head = pv.rawBuy || pv.rawSell ? `<b class="${pv.rawBuy ? "ok" : "no"}">⏳ Mögliches ${esc(pv.grade)} bei Kerzenschluss</b>` : "<span>Laufende Kerze: WAIT</span>";
      $("prov").innerHTML = `${head} · L ${Math.round(pv.scoreL)} / S ${Math.round(pv.scoreS)}${pats.length ? " · Muster in Bildung: " + esc(pats.join(", ")) : ""}<br><span class="mu">${esc(pv.why)} – vorläufig, zählt erst bei Kerzenschluss</span>`;
    } else $("prov").innerHTML = isGoldView() && !TOI.goldOpen(nowS()) ? '<span class="mu">Gold-Markt geschlossen – Bewertung der letzten Handelskerze.</span>' : "";
    // Level
    const st = currentSetup(), lv = st.lv, R = Math.abs(lv.entry - lv.sl), d = st.dir;
    $("lvTitle").textContent = st.label;
    $("rrInfo").textContent = Number.isFinite(lv.roomR) ? `Raum ${lv.roomR.toFixed(1)} R` : lv.roomR === Infinity ? "Raum frei" : "";
    const rows = [["Entry", lv.entry, 0], ["SL", lv.sl, -1], ["TP1", lv.tp1, 1], ["TP2", lv.tp2, 2], ["TP3", lv.tp3, 3], ["TP4", lv.tp4, 4]];
    $("lvTab").innerHTML = `<span class="h"></span><span class="h">Quelle</span><span class="h">eToro${ref() ? "" : " (–)"}</span><span class="h">R</span><span></span>` +
      rows.map(([k, v, rr]) => `<span class="${k === "SL" ? "no" : k === "Entry" ? "" : "ok"}">${k}</span><span>${px(v)}</span><span>${ref() ? px(withRef(v)) : "—"}</span><span class="mu">${rr ? (rr > 0 ? "+" : "") + rr : "0"}</span><button type="button" data-copy="${na(v) ? "" : withRef(v).toFixed(pxDec())}" title="Kopieren">⧉</button>`).join("");
    const acc = paperAcctLocal();
    const size = acc && !na(lv.sl) ? TOI.paperSize(acc, lv.entry, lv.sl, EURUSD) : null;
    $("lvHint").innerHTML = na(R) ? "" : `Risiko ${px(R)} USD je Einheit (${pct(R / lv.entry * 100, 2).replace("+", "")} · ${(R / r.atr).toFixed(2).replace(".", ",")} ATR).` + (size ? ` Browser-Konto: ${size.units.toFixed(4)} Einheiten, Risiko ${eur(size.riskEur)}, Margin ${eur(size.marginEur)}${size.capped ? " (durch Hebel begrenzt)" : ""}.` : "") + (st.signal ? "" : " <span class='wa'>Kein bestätigtes Signal.</span>");
    $("btnPaper").textContent = d === 1 ? "Long als Paper-Trade öffnen" : "Short als Paper-Trade öffnen";
    // Begründung
    const ex = TOI.explain(r, d, p);
    const li = (arr, sym, cls) => arr.length ? `<ul class="xl">${arr.map((x) => `<li><span class="s ${cls}">${sym}</span><span>${esc(x)}</span></li>`).join("")}</ul>` : '<div class="hint">—</div>';
    $("explain").innerHTML = `<div class="hint">Setup-Typ: <b>${esc(ex.setup.join(", "))}</b> · Score ${Math.round(ex.score)}/100 (Anteil erfüllter Kriterien, keine Wahrscheinlichkeit)</div>` +
      `<div class="xh">Dafür</div>${li(ex.pro, "✓", "ok")}<div class="xh">Dagegen</div>${li(ex.contra, "✗", "no")}` +
      (ex.missing.length ? `<div class="xh">Ohne Daten</div>${li(ex.missing, "–", "mu")}` : "") +
      `<div class="xh">Risiken</div>${li(ex.risks, "!", "wa")}<div class="xh">Trigger</div><div>${esc(ex.trigger)}</div>` +
      `<div class="xh">Ungültig, wenn</div><div>${esc(ex.invalidation)}</div>` + (ex.waitReason && !st.signal ? `<div class="xh">Warum noch kein Einstieg</div><div class="wa">${esc(ex.waitReason)}</div>` : "");
    // Indikatoren
    const dirT = (x) => (x === 1 ? '<span class="ok">bullisch</span>' : x === -1 ? '<span class="no">bärisch</span>' : "neutral");
    const kv = [
      ["EMA 9 / 20", `${px(r.emaFast)} / ${px(r.emaMid)}`], ["EMA 50 / 200", `${px(r.emaSlow)} / ${px(r.emaTrend)}`],
      ["RSI 14", na(r.rsi) ? "—" : r.rsi.toFixed(1)], ["MACD-Hist.", na(r.macdHist) ? "—" : r.macdHist.toFixed(3) + (r.macdHist > r.macdHistPrev ? " ↑" : " ↓")],
      ["ATR 14", `${px(r.atr)}${na(r.atrRatio) ? "" : " · ×" + r.atrRatio.toFixed(2)}`], ["VWAP", r.vwapValid ? px(r.vwap) : '<span class="mu">n. v.</span>'],
      ["Rel. Volumen", r.volValid && !na(r.relVol) ? r.relVol.toFixed(2) : '<span class="mu">n. v.</span>'],
      ["Struktur", dirT(r.structState)], ["HTF (" + (TF_LABEL[p.htfSec] || "") + ")", r.htfActive ? dirT(r.htfDir) : '<span class="mu">n. v.</span>'],
      ["Letztes Swing-Hoch", px(r.lastSHv)], ["Letztes Swing-Tief", px(r.lastSLv)],
      ["Widerstand", na(r.resBot) ? "—" : `${px(r.resBot)} <span class="mu">(${(r.distRes / r.atr).toFixed(1)} ATR)</span>`],
      ["Unterstützung", na(r.supTop) ? "—" : `${px(r.supTop)} <span class="mu">(${(r.distSup / r.atr).toFixed(1)} ATR)</span>`],
      ["Muster (letzte Kerze)", r.patBull.concat(r.patBear, r.patNeutral || []).join(", ") || "—"],
    ];
    $("ind").innerHTML = kv.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("");
  }
  $("lvTab").addEventListener("click", async (e) => {
    const b = e.target.closest("button[data-copy]"); if (!b || !b.dataset.copy) return;
    try { await navigator.clipboard.writeText(b.dataset.copy); toast("Kopiert: " + b.dataset.copy); } catch (err) { toast("Kopieren nicht möglich: " + b.dataset.copy); }
  });
  $("btnPaper").addEventListener("click", () => {
    const st = currentSetup(); if (!st) return;
    let a = paperAcctLocal();
    if (!a) {
      if (!confirm(`Für ${M().symbol} ${TF_LABEL[S.tf]} gibt es noch kein Browser-Demo-Konto. Jetzt eines mit ${eur(paperCfg.startBalance)} anlegen?`)) return;
      const closed = viewBars().filter((b) => isClosed(b));
      a = acct = TOI.paperNew({ source: srcFor(S.market).id, tf: S.tf, cfg: paperCfg, createdAt: closed[closed.length - 1].time + 1, startTime: null }); a.market = S.market;
    }
    const f = bars[bars.length - 1], price = f ? f.close : st.lv.entry;
    const lv = st.lv, d = st.dir;
    // Einstieg zum aktuellen Kurs; Stop/Ziele bleiben die analysierten Level
    const s = { dir: d, entry: price, sl: lv.sl, tp1: lv.tp1, tp2: lv.tp2, tp3: lv.tp3, tp4: lv.tp4, score: d === 1 ? lastRun.rows[lastRun.rows.length - 1].scoreL : lastRun.rows[lastRun.rows.length - 1].scoreS, setup: "Manuell", grade: "MANUELL" };
    const t = formingBar() ? formingBar().time : nowS();
    const c = costFor(S.market), ds = dsChart();
    const rc = Risk.evaluate({ dir: d, entry: price, sl: lv.sl, targets: [lv.tp1, lv.tp2, lv.tp3, lv.tp4], spread: c.spread, slippage: c.slippage, commissionPct: c.commissionPct, time: nowS(), dataStatus: ds.status }, riskAcct(a), S.limits);
    if (!rc.ok) { riskLog.unshift({ t: nowS(), acct: `${S.market} ${TF_LABEL[S.tf]} (manuell)`, reasons: rc.reasons }); toast("Risk-Engine lehnt ab: " + rc.reasons[0]); return; }
    const res = TOI.paperOpenManual(a, s, t, EURUSD);
    if (!res.ok) { toast("Paper-Trade nicht möglich: " + res.reason); return; }
    paperStore.save(a); S.memMode = "local"; save(); renderPaper();
    toast(`Paper-Trade eröffnet: ${d === 1 ? "Long" : "Short"} ${res.size.units.toFixed(4)} @ ${px(price)} · Risiko ${eur(res.size.riskEur)}`);
  });

  // ═══════════════ Signal-Benachrichtigung ═══════════════
  function checkNewSignal() {
    const last = lastRun.rows[lastRun.rows.length - 1]; if (!last) return;
    if (notifiedTime === null) { notifiedTime = last.time; return; }
    if (last.time <= notifiedTime) return;
    notifiedTime = last.time;
    if (last.buy || last.sell) notify(`${M().name} ${TF_LABEL[S.tf]}: ${last.grade} · Score ${Math.round(last.buy ? last.scoreL : last.scoreS)} · Entry ${px(withRef(last.close))}`, last.buy ? 880 : 440);
  }
  function notify(msg, freq) {
    toast(msg, 9000); document.title = "● " + msg.slice(0, 40);
    if (!S.notify) return;
    try { const ac = new (window.AudioContext || window.webkitAudioContext)(); const o = ac.createOscillator(), g = ac.createGain(); o.frequency.value = freq || 660; o.connect(g); g.connect(ac.destination); g.gain.setValueAtTime(0.15, ac.currentTime); g.gain.exponentialRampToValueAtTime(0.001, ac.currentTime + 0.5); o.start(); o.stop(ac.currentTime + 0.5); } catch (e) { /* */ }
    try { if ("Notification" in window && Notification.permission === "granted") new Notification("TOI", { body: msg }); } catch (e) { /* */ }
  }

  // ═══════════════ Marktleiste & Datenstatus ═══════════════
  function renderQuote() {
    const m = M(), t = tickers[m.binance] || {}, src = srcFor(S.market);
    const last = src.id === "binance" && t.last ? t.last : bars.length ? bars[bars.length - 1].close : NaN;
    setTxt($("qPx"), px(last)); const q = $("qPx"); const pv = +q.dataset.v; if (Number.isFinite(last) && pv && last !== pv) q.style.color = last > pv ? "#7DFFB0" : "#FF8FA8"; else if (!Number.isFinite(pv)) q.style.color = ""; q.dataset.v = last;
    if (src.id === "binance" && Number.isFinite(t.changePct)) { setTxt($("qChg"), `${t.change >= 0 ? "+" : ""}${px(t.change)} (${pct(t.changePct)}) 24h`); $("qChg").className = "num " + col(t.change); }
    else { setTxt($("qChg"), src.id === "sim" ? "Simulation" : "24h n. v."); $("qChg").className = "num mu"; }
    setTxt($("qHi"), src.id === "binance" ? px(t.high) : "—"); setTxt($("qLo"), src.id === "binance" ? px(t.low) : "—");
    const r = lastRun && lastRun.rows[lastRun.rows.length - 1];
    setTxt($("qVol"), r && !na(r.atr) ? `${(r.atr / r.close * 100).toFixed(2).replace(".", ",")} % (${TF_LABEL[S.tf]})` : "—");
    const open = !sessGold(m) || TOI.goldOpen(nowS());
    $("qMkt").innerHTML = open ? '<span class="ok">offen</span>' : '<span class="wa">geschlossen</span>';
    if ($("sPx").textContent === "—" && Number.isFinite(last)) $("sPx").textContent = px(last);
  }
  function fresh() {
    const m = M(), src = srcFor(S.market);
    if (src.id === "sim") return { status: "none", label: "Simulation", ageS: null };
    return D.freshness({ now: Date.now(), lastTickMs: conn.lastTickMs, lastRestMs: conn.lastRestMs, marketOpen: !sessGold(m) || TOI.goldOpen(nowS()) });
  }
  /** Verbindlicher Datenstatus LIVE/DELAYED/STALE/OFFLINE/INVALID/RECOVERING des Charts. Simulation ist immer INVALID. */
  function dsChart() {
    const m = M(), src = srcFor(S.market);
    if (src.id === "sim") return { status: "INVALID", reasons: ["Simulation – keine Marktdaten"], ageS: null, marketClosed: false };
    return D.dataStatus({ now: Date.now(), lastTickMs: conn.lastTickMs, lastRestMs: conn.lastRestMs, validation: valid, streamState: src.id === "binance" ? conn.state : "open",
      online: navigator.onLine, lastError: conn.lastError, marketOpen: !sessGold(m) || TOI.goldOpen(nowS()) });
  }
  const DS_DOT = { LIVE: "live", DELAYED: "delayed", STALE: "stale", OFFLINE: "err", INVALID: "err", RECOVERING: "delayed" };
  function renderPill(override) {
    const ds = dsChart(), src = srcFor(S.market);
    $("dataDot").className = "dot " + (ds.marketClosed ? "closed" : DS_DOT[ds.status]);
    const st = src.id === "binance" ? (conn.state === "open" ? "Stream" : conn.state === "reconnecting" || conn.state === "connecting" ? "verbinde" : "REST") : src.id === "twelve" ? "REST 2 min" : src.id === "etoro" ? "eToro 10 s" : "SIM";
    $("dataTxt").textContent = override || `${ds.status}${ds.marketClosed ? " · Markt zu" : ""}${ds.ageS !== null && ds.status !== "LIVE" ? " · " + ago(ds.ageS) : ""} · ${st}`;
    $("sideSt").innerHTML = `<span class="dot ${ds.status === "LIVE" ? "on" : ds.status === "OFFLINE" || ds.status === "INVALID" ? "bad" : ""}"></span><span>${esc(ds.status)} · ${esc(M().symbol)}</span>`;
    $("dataPill").title = ds.reasons.join(" · ") || "Daten aktuell";
  }

  // ═══════════════ Countdown ═══════════════
  function tick1s() {
    const f = formingBar(), el = $("countdown");
    if (!f) el.textContent = isGoldView() && !TOI.goldOpen(nowS()) ? "Markt geschlossen" : "";
    else {
      const sec = Math.max(0, f.time + S.tf - nowS()), d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
      el.textContent = "Kerze schließt in " + (d ? `${d} T ${h} h` : h ? `${h} h ${String(m).padStart(2, "0")} min` : `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`);
      $("cdFill").style.transform = `scaleX(${(1 - sec / S.tf).toFixed(4)})`;
    }
    if (lastRun && lastRun.rows.length) { const lc = lastClosedView(); if (lc !== null && lc > lastRun.rows[lastRun.rows.length - 1].time) recompute(); }
    renderPill();
    if (curView === "data") renderData();
  }

  // ═══════════════ Radar ═══════════════
  const radar = { items: new Map(), busy: false, notified: new Map(), lastFull: 0 };
  const radarCombos = () => { const out = []; for (const id of S.watch) if (MARKETS[id]) for (const tf of S.radarTfs) out.push([MARKETS[id], tf]); return out; };
  async function radarScan() {
    if (radar.busy) return; radar.busy = true;
    const combos = radarCombos(); let done = 0;
    try {
      for (const [m, tf] of combos) {
        const key = `${m.id}|${tf}`; let it = radar.items.get(key);
        try {
          const src = srcFor(m.id);
          let changed = false;
          if (!it || !it.bars) { it = { bars: await src.history(tf), restMs: Date.now() }; radar.items.set(key, it); changed = true; }
          else if (nowS() >= (it.lastClosed || 0) + 2 * tf - 5) { const f = await src.latest(tf); for (const b of f) { const i = it.bars.length - 1; if (it.bars[i].time === b.time) it.bars[i] = b; else if (b.time > it.bars[i].time) it.bars.push(b); } it.restMs = Date.now(); changed = true; }
          if (changed || it.paramsSig !== JSON.stringify(paramsFor(tf, m))) {
            const closed = it.bars.filter((b) => b.time + tf <= nowS() && (!isGoldView(m) || TOI.sessionBar(b.time, tf)));
            const lc = closed.length ? closed[closed.length - 1].time : 0;
            if (lc !== it.lastClosed || it.paramsSig !== JSON.stringify(paramsFor(tf, m))) {
              const p = paramsFor(tf, m);
              const res = await compute("radar", "r:" + key, closed, p);
              it.last = res.last; it.signals = res.signals; it.closed = closed; it.lastClosed = lc; it.paramsSig = JSON.stringify(p); it.updated = Date.now(); it.error = null;
            }
          }
          if (it.last) {
            const t = tickers[m.binance];
            it.entry = RD.buildEntry({ market: m, tf, tfLabel: TF_LABEL[tf], last: it.last, signals: it.signals, closedBars: it.closed, livePrice: t ? t.last : NaN, now: nowS(), params: paramsFor(tf, m), activeBars: Math.min(paramsFor(tf, m).evalBars, 30) });
            it.entry.updated = it.updated;
            // Datenstatus dieser Kombination (REST-Abruf + Live-Ticker) und Governance
            if (!it.valid || it.validFor !== it.lastClosed) { it.valid = D.validateBars(it.closed.slice(-1000), tf, isGoldView(m) ? (tt, f) => TOI.sessionBar(tt, f) : null); it.validFor = it.lastClosed; }
            const dsR = D.dataStatus({ now: Date.now(), lastRestMs: it.restMs, lastTickMs: t ? t.ms : 0, validation: it.valid, streamState: "open", online: navigator.onLine, marketOpen: !sessGold(m) || TOI.goldOpen(nowS()) });
            const gate = D.signalsAllowed(dsR, tf);
            const lastS = it.signals && it.signals.length ? it.signals[it.signals.length - 1] : null;
            const trk = lastS ? RD.trackSignal(lastS, it.closed.filter((b) => b.time > lastS.time)) : null;
            it.entry = RD.govern(it.entry, { strategyId: "toi-core", strategyVersion: "1.5", strategyStatus: depStatus("toi-core", m.id, tf), data: gate, lastSignal: trk });
            it.entry.dataStatus = dsR.status; it.entry.strategyName = stratName("toi-core");
            // Weitere Strategien mit gültigem Einsatz (PAPER_TEST/PROVISIONAL) auf diesem Markt/TF
            it.extra = [];
            for (const st of (RESEARCH ? RESEARCH.registry.strategies : [])) {
              if (st.id === "toi-core" || !Lab.STRATEGIES[st.id] || !RD.TRADABLE.includes(depStatus(st.id, m.id, tf))) continue;
              const COST = m.binance === "BTCUSDT" || m.binance === "ETHUSDT" ? { commissionPct: 1, slipPct: 0.02 } : { spread: 0.45, slippage: 0.1 };
              const bt = Lab.backtest(Lab.STRATEGIES[st.id], it.closed.slice(-900), {}, { tf, goldHours: sessGold(m) }, COST);
              const px0 = t && t.last ? t.last : it.closed[it.closed.length - 1].close;
              let e2 = { key: `${m.id}|${tf}|${st.id}`, market: m.id, marketName: m.name, symbol: m.symbol, tf, tfLabel: TF_LABEL[tf], status: "WAIT", dir: 1, grade: "WAIT", score: NaN, scoreOpp: NaN, price: px0, setup: [st.name], trend: { struct: it.last.structState, htf: it.last.htfActive ? it.last.htfDir : null }, why: "kein Signal der Strategie", trigger: "—", updated: it.updated, hypothetical: true };
              const o = bt.lastOrder, op = bt.openPos;
              if (o && o.side === "entry") { const R = Math.abs(px0 - o.stop); Object.assign(e2, { status: "NEU", dir: o.dir, grade: o.dir === 1 ? "BUY" : "SELL", entry: px0, entryLo: px0, entryHi: px0, sl: o.stop, tp1: o.targets[0] ? px0 + o.dir * o.targets[0].r * R : NaN, riskAbs: R, riskPct: R / px0 * 100, roomR: NaN, trigger: o.tag, why: o.tag, hypothetical: false }); }
              else if (op) { Object.assign(e2, { status: "AKTIV", dir: op.dir, grade: op.dir === 1 ? "BUY" : "SELL", entry: op.entry, entryLo: op.entry, entryHi: op.entry, sl: op.sl, tp1: op.targets[0] ?? NaN, riskAbs: op.risk, riskPct: op.risk / op.entry * 100, roomR: NaN, trigger: op.tag + " seit " + fmtT(op.entryTime), why: "Position der Strategie offen (Ausstieg nach Strategieregel)", hypothetical: false, signalTime: op.entryTime }); }
              else { e2.entry = NaN; e2.sl = NaN; e2.riskPct = NaN; e2.roomR = NaN; }
              e2 = RD.govern(e2, { strategyId: st.id, strategyVersion: st.version, strategyStatus: depStatus(st.id, m.id, tf), data: gate });
              e2.dataStatus = dsR.status; e2.strategyName = st.name;
              it.extra.push(e2);
            }
            if (it.entry.gov === "TRIGGERED" && radar.notified.get(key) !== it.entry.signalTime) {
              if (radar.notified.has(key)) notify(`Radar: ${m.name} ${TF_LABEL[tf]} – ${it.entry.grade} · Score ${Math.round(it.entry.score)}`, it.entry.dir === 1 ? 880 : 440);
              radar.notified.set(key, it.entry.signalTime);
            } else if (!radar.notified.has(key)) radar.notified.set(key, it.entry.signalTime);
          }
        } catch (e) { if (it) it.error = String(e.message || e); logErr(`Radar ${m.symbol} ${TF_LABEL[tf]}`, e); }
        done++; $("rProg").style.width = (done / combos.length * 100).toFixed(0) + "%";
        if (done % 3 === 0 || done === combos.length) { renderRadar(); renderDash(); }
      }
    } finally { radar.busy = false; setTimeout(() => { $("rProg").style.width = "0"; }, 800); }
    for (const key of [...radar.items.keys()]) if (!combos.some(([m, tf]) => `${m.id}|${tf}` === key)) radar.items.delete(key);
    renderRadar(); renderDash();
  }
  const radarEntries = () => [...radar.items.values()].flatMap((i) => [i.entry].concat(i.extra || [])).filter(Boolean);
  const govSort = (a, b) => (b.tradable - a.tradable) || a.govRank - b.govRank || (b.score || 0) - (a.score || 0);
  const CATS = [["alle", "Alle"], ["signale", "Aktive Signale"], ["long", "Long"], ["short", "Short"], ["momentum", "Momentum"], ["breakout", "Breakout/Retest"], ["pullback", "Pullback"], ["trendwechsel", "Trendwechsel"], ["wait", "WAIT"]];
  /** Bot-Zuordnung: Server-Bot mit gleichem Markt und Timeframe (Strategie-Familie) */
  function botFor(e) {
    const o = BOTS && BOTS.overview; if (!o) return "";
    const fam = (id) => String(id || "").replace(/-3r$/, "");
    const b = o.bots.filter((x) => x.market === e.market && x.tf === e.tf);
    if (!b.length) return "";
    return "<br>" + b.map((x) => `<span class="mu" style="font-size:11px">Bot: ${esc(x.name)}${fam(x.strategy) === fam(e.strategyId) ? "" : " (" + esc(fam(x.strategy)) + ")"} · ${x.robot} · ${x.trades} Tr</span>`).join("<br>");
  }
  function radarRow(e, compact) {
    const tr = (x) => (x === 1 ? '<span class="ok">↑</span>' : x === -1 ? '<span class="no">↓</span>' : "–");
    const age = e.updated ? ago((Date.now() - e.updated) / 1000) : "—";
    const gtag = `<span class="tag st-${e.gov || e.status}" title="${esc((e.blocks || []).join(" · "))}">${e.gov || e.status}</span>`;
    const sc = Number.isFinite(e.score) ? Math.round(e.score) : "—";
    if (compact) return `<tr class="click" data-k="${e.key}"><td class="l"><b>${esc(e.marketName)}</b></td><td class="l">${e.tfLabel}</td><td class="l">${gtag}</td><td class="l">${gradeTag(e.grade)}</td><td>${sc}</td><td>${px(e.entry)}</td><td class="opt no">${px(e.sl)}</td><td class="opt">${Number.isFinite(e.roomR) ? e.roomR.toFixed(1) + " R" : "frei"}</td></tr>`;
    return `<tr class="click" data-k="${e.key}"><td class="l"><b>${esc(e.marketName)}</b> <span class="mu">${esc(e.symbol)}</span></td><td class="l">${e.tfLabel}</td><td class="l">${gtag}${e.tpHit ? ` <span class="ok">TP${e.tpHit}</span>` : ""}${e.blocks && e.blocks.length ? `<br><span class="mu" style="font-size:11px">${esc(/nicht validiert/.test(e.blocks[0]) ? "nicht validiert" : e.blocks[0].slice(0, 28))}</span>` : ""}</td>` +
      `<td class="l">${esc(e.strategyName || "")}<br><span class="lc lc-${e.strategyStatus}">${e.strategyStatus || ""}</span> <span class="mu">${e.dataStatus || ""}</span>${botFor(e)}</td><td class="l">${gradeTag(e.grade)}</td>` +
      `<td><b>${sc}</b> <span class="mu">${Number.isFinite(e.scoreOpp) ? "/" + Math.round(e.scoreOpp) : ""}</span></td><td>${px(e.price)}</td><td>${px(e.entryLo)}–${px(e.entryHi)}</td><td class="no">${px(e.sl)}</td><td class="opt">${px(e.tp1)} · ${px(e.tp2)}<br><span class="mu">${px(e.tp3)} · ${px(e.tp4)}</span></td>` +
      `<td>${pct(e.riskPct, 2).replace("+", "")}</td><td class="opt">${Number.isFinite(e.roomR) ? e.roomR.toFixed(1) + " R" : "frei"}</td><td class="l opt">Str ${tr(e.trend.struct)} · HTF ${e.trend.htf === null ? "n. v." : tr(e.trend.htf)}</td>` +
      `<td class="l opt">${esc(e.setup.join(", "))}<br><span class="mu">${esc(e.status === "NEU" || e.status === "AKTIV" || e.status === "SETUP" ? e.trigger : e.why)}</span></td><td class="opt mu">${age}</td></tr>`;
  }
  function renderRadar() {
    const all = radarEntries().filter((e) => areaOf(e.market) === S.area);
    const filtered = RD.filterEntries(all, S.rCat === "signale" ? "alle" : S.rCat, { market: S.rMkt || null, tf: S.rTf ? +S.rTf : null }).filter((e) => S.rCat !== "signale" || ["TRIGGERED", "ACTIVE"].includes(e.observedStatus));
    const list = S.rSort === "beste" ? filtered.slice().sort(govSort) : RD.rankEntries(filtered, S.rSort);
    $("rBody").innerHTML = list.length ? list.map((e) => radarRow(e)).join("") : `<tr><td class="l" colspan="15">${radar.busy ? "Radar lädt …" : "Keine Einträge in dieser Kategorie."}</td></tr>`;
    const active = all.filter((e) => e.tradable).length;
    $("radarBadge").hidden = !active; $("radarBadge").textContent = active;
    const errs = [...radar.items.values()].filter((i) => i.error).length;
    $("rInfo").textContent = `${all.length} von ${radarCombos().length} Märkten/Timeframes geladen` + (errs ? ` · ${errs} mit Fehler` : "") + " · Aktualisierung je Kerzenschluss";
  }
  function openEntry(key) {
    const [mid, tf] = key.split("|"); // Strategie-Einträge haben einen dritten Teil – Chart zeigt Markt + TF
    const changed = S.market !== mid || S.tf !== +tf;
    S.market = mid; S.tf = +tf; save(); renderMarkets(); renderTfSeg(); go("chart");
    if (changed) { setupStream(); loadChart(); }
  }
  $("rBody").addEventListener("click", (e) => { const tr = e.target.closest("tr[data-k]"); if (tr) openEntry(tr.dataset.k); });
  $("dTop").addEventListener("click", (e) => { const tr = e.target.closest("tr[data-k]"); if (tr) openEntry(tr.dataset.k); });

  // ═══════════════ Übersicht ═══════════════
  function renderDash() {
    if (curView !== "dash") return;
    const all = radarEntries().filter((e) => areaOf(e.market) === S.area), ranked = all.slice().sort(govSort), dec = RD.decision(all);
    const top = dec.trade ? dec.best : null;
    if (!dec.trade && all.length) {
      const obs = all.filter((e) => !e.tradable && e.observedStatus && e.observedStatus !== "WAIT").sort((a, b) => a.statusRank - b.statusRank || b.score - a.score)[0];
      const papers = RESEARCH ? RESEARCH.registry.strategies.flatMap((st) => Object.entries(st.deployments || {}).filter(([, d]) => RD.TRADABLE.includes(d.status)).map(([k, d]) => { const [mk, tf] = k.split("|"); return `${st.name} · ${mk} ${TF_LABEL[tf]} → ${d.status}`; })) : [];
      $("dHero").innerHTML = `<h3>Entscheidung <a data-go="strat">Strategien →</a></h3><div class="notrade">KEIN TRADE</div>` +
        `<div class="hint" style="margin:6px 0">Kein Kandidat erfüllt gleichzeitig: validierte Strategie · ausreichende Datenqualität · Risk-Engine. Das ist das gewollte Ergebnis, wenn die Evidenz fehlt.</div>` +
        `<ul>${dec.reasons.map((x) => `<li class="mu">${esc(x)}</li>`).join("")}</ul>` +
        (papers.length ? `<div class="hint">Im Paper-Test: ${papers.map(esc).join(" · ")}</div>` : "") +
        dec.running.map((e) => `<div class="hint" style="margin-top:6px">Laufend: <b>${esc(e.strategyName)}</b> · ${esc(e.marketName)} ${e.tfLabel} · ${e.dir === 1 ? "Long" : "Short"} seit ${e.signalTime ? fmtT(e.signalTime) : "—"} @ ${px(e.entry)} · Stop ${px(e.sl)} · Ausstieg nach Strategieregel</div>`).join("") +
        (obs ? `<div class="warnbox" style="margin-top:8px">Beobachtet (blockiert, nur Information): ${esc(obs.marketName)} ${obs.tfLabel} · ${esc(obs.grade)} · Score ${Number.isFinite(obs.score) ? Math.round(obs.score) : "—"} – ${esc((obs.blocks || [])[0] || "")}</div>` : "");
    }
    if (top) {
      const it = radar.items.get(top.key), ex = it && it.last ? TOI.explain(it.last, top.dir, paramsFor(top.tf, MARKETS[top.market])) : null;
      const lvl = (k, v, cls) => `<div class="lv ${cls}"><div class="k">${k}</div><div class="v">${px(v)}</div></div>`;
      const intro = `<div class="hint" style="margin-bottom:6px">Paper-Kandidat · Strategie ${esc(top.strategyName || top.strategyId)} (${top.strategyStatus}) · Daten ${top.dataStatus || "—"} · nur Paper, keine Echtgeldfreigabe</div>`;
      $("dHero").innerHTML = `<h3>Paper-Kandidat <a data-go="radar">Radar öffnen →</a></h3>${intro}<div class="heroGrade"><span class="big">${esc(top.marketName)} · ${top.tfLabel}</span>${gradeTag(top.grade)}<span class="tag st-${top.status}">${top.status}</span><span class="mu">${Number.isFinite(top.score) ? `Score <b>${Math.round(top.score)}</b>/100 · ` : ""}${esc(top.setup.join(", "))}</span></div>` +
        `<div class="lvls">${lvl("Kurs", top.price, "")}${lvl("Entry", top.entry, "en")}${lvl("Stop", top.sl, "sl")}${lvl("TP1", top.tp1, "tp")}${lvl("TP2", top.tp2, "tp")}${lvl("TP3", top.tp3, "tp")}${lvl("TP4", top.tp4, "tp")}<div class="lv"><div class="k">Risiko</div><div class="v">${pct(top.riskPct).replace("+", "")}</div></div></div>` +
        (ex ? `<div class="reasons"><div><h4>Dafür</h4><ul>${ex.pro.slice(0, 5).map((x) => `<li>${esc(x)}</li>`).join("") || "<li>—</li>"}</ul></div><div><h4>Dagegen / Risiken</h4><ul>${ex.contra.concat(ex.risks).slice(0, 5).map((x) => `<li>${esc(x)}</li>`).join("") || "<li>—</li>"}</ul></div></div><div class="hint" style="margin-top:6px">${esc(ex.invalidation)}</div>` : "") +
        `<div class="btnrow"><button class="btn pri" data-open="${top.key}">Im Chart analysieren</button></div>`;
    } else if (!all.length) $("dHero").innerHTML = `<h3>Entscheidung</h3><div class="hint">${radar.busy ? "Radar lädt …" : "Noch keine Radar-Daten."}</div>`;
    $("dTop").innerHTML = ranked.slice(0, 7).map((e) => radarRow(e, true)).join("") || '<tr><td class="l" colspan="8">Lade …</td></tr>';
    const r = lastRun && lastRun.rows[lastRun.rows.length - 1];
    $("dNow").innerHTML = `<h3>Aktueller Chart · ${esc(M().name)} ${TF_LABEL[S.tf]} <a data-go="chart">Chart öffnen →</a></h3>` + (r ? `<div class="heroGrade"><span class="big num">${px(bars.length ? bars[bars.length - 1].close : r.close)}</span>${gradeTag(r.grade)}</div><div class="mu">${esc(r.why)}</div>` +
      `<div class="scorerow"><span>Long</span><div class="bar"><i style="width:${r.scoreL}%;background:var(--buy)"></i></div><b>${Math.round(r.scoreL)}</b></div><div class="scorerow"><span>Short</span><div class="bar"><i style="width:${r.scoreS}%;background:var(--sell)"></i></div><b>${Math.round(r.scoreS)}</b></div>` +
      `<dl class="kv" style="margin-top:8px"><dt>Struktur / HTF</dt><dd>${r.structState === 1 ? '<span class="ok">↑</span>' : r.structState === -1 ? '<span class="no">↓</span>' : "–"} / ${r.htfActive ? (r.htfDir === 1 ? '<span class="ok">↑</span>' : r.htfDir === -1 ? '<span class="no">↓</span>' : "–") : "n. v."}</dd><dt>RSI · ATR</dt><dd>${na(r.rsi) ? "—" : r.rsi.toFixed(0)} · ${px(r.atr)}</dd><dt>Letzte Kerze</dt><dd>${fmtT(r.time)}</dd></dl>` : '<div class="hint">Lade …</div>');
    const ov = serverOverview;
    $("dAcc").innerHTML = `<h3>24/7-Demo-Konten (Gold) <a data-go="konto">Konto →</a></h3>` + (ov ? `<div class="tw"><table><thead><tr><th class="l">TF</th><th>Konto</th><th>G/V</th><th>Trades</th><th>W/L</th><th>offen</th></tr></thead><tbody>${ov.accounts.map((a) => `<tr><td class="l"><b>${a.label}</b></td><td>${eur(a.balance)}</td><td class="${col(a.pnl)}">${eur(a.pnl, true)}</td><td>${a.trades}</td><td><span class="ok">${a.wins}</span>/<span class="no">${a.losses}</span></td><td>${a.open}</td></tr>`).join("")}</tbody></table></div><div class="hint" style="margin-top:6px">Letzter Server-Lauf vor ${ago(nowS() - ov.updatedAt)}.</div>` : `<div class="hint">${serverErr || "Lade …"}</div>`);
    const ds = dsChart(), cross = crossCheck();
    $("dDq").innerHTML = `<h3>Datenlage <a data-go="data">Details →</a></h3><div class="tiles"><div class="tile"><div class="k">Datenstatus</div><div class="v"><span class="dot ${DS_DOT[ds.status]}" style="display:inline-block"></span> ${ds.status}</div></div><div class="tile"><div class="k">Quelle</div><div class="v" style="font-size:13px">${esc(srcFor(S.market).label)}</div></div><div class="tile"><div class="k">Verbindung</div><div class="v" style="font-size:14px">${esc(conn.state)}</div></div><div class="tile"><div class="k">Fehlende Kerzen</div><div class="v">${valid ? valid.missing : "—"}</div></div><div class="tile"><div class="k">PAXG ↔ XAUT</div><div class="v">${cross ? pct(cross.pct, 3) : "—"}</div></div><div class="tile"><div class="k">eToro-Abgleich</div><div class="v" style="font-size:13px">${ref() ? `${ref().offset >= 0 ? "+" : ""}${px(ref().offset)} · vor ${ago(nowS() - Math.floor(ref().at / 1000))}` : "nicht gesetzt"}</div></div></div>`;
  }
  document.addEventListener("click", (e) => {
    const g = e.target.closest("[data-go]"); if (g) { e.preventDefault(); go(g.dataset.go); }
    const o = e.target.closest("[data-open]"); if (o) openEntry(o.dataset.open);
  });

  // ═══════════════ Paper-Trading ═══════════════
  let EURUSD = 1.09;
  async function loadEurUsd() { try { const d = await D.fetchJSON("https://data-api.binance.vision/api/v3/ticker/price?symbol=EURUSDT", { retries: 1 }); if (+d.price > 0.5 && +d.price < 2) EURUSD = +d.price; } catch (e) { logErr("EUR/USD", e); } }
  const paperKey = (src, mkt, tf) => `toi.paper.${src}.${mkt}.${tf}`;
  (function migratePaper() { // v1.2 → v1.3 → v2.0
    const old = store.get("toi.paper", null);
    if (old && old.version === 1 && !store.get(`toi.paper.${old.source}.${old.tf}`, null)) store.set(`toi.paper.${old.source}.${old.tf}`, old);
    store.del("toi.paper");
    for (const tf of [60, 300, 900, 3600, 14400, 86400]) for (const src of ["binance", "demo", "twelve"]) {
      const a = store.get(`toi.paper.${src}.${tf}`, null);
      if (a && a.version === 1) { const nsrc = src === "demo" ? "sim" : src; if (!store.get(paperKey(nsrc, "GOLD", tf), null)) { a.market = "GOLD"; a.source = nsrc; store.set(paperKey(nsrc, "GOLD", tf), a); } store.del(`toi.paper.${src}.${tf}`); }
    }
  })();
  const paperStore = {
    load() { const a = store.get(paperKey(srcFor(S.market).id, S.market, S.tf), null); return a && a.version === 1 ? a : null; },
    save(a) { if (!store.set(paperKey(a.source, a.market || "GOLD", a.tf), a)) toast("Speichern im Browser nicht möglich – bitte Backup nutzen."); },
  };
  let acct = null, firstPaperRender = true;
  let paperCfg = Object.assign({}, TOI.PAPER_DEFAULTS, { slippage: 0.1 }, store.get("toi.paperCfg", {}) || {});
  const paperAcctLocal = () => (acct && acct.tf === S.tf && (acct.market || "GOLD") === S.market ? acct : null);
  const APP_START = nowS(); // Signale, die vor dem Öffnen der App entstanden, werden nicht nachträglich gefüllt
  const riskLog = [];
  function costFor(market) { const m = D.MARKETS[market] || M(); return m.binance === "BTCUSDT" || m.binance === "ETHUSDT" ? { spread: 0, slippage: 0, commissionPct: 1 } : { spread: paperCfg.spread, slippage: paperCfg.slippage, commissionPct: paperCfg.commissionPct || 0 }; }
  function riskAcct(a) { return { balance: a.balance, peak: Math.max(a.cfg.startBalance || a.balance, ...a.closed.map((t) => t.balanceAfter || 0), a.balance), open: a.open, closed: a.closed, killSwitch: S.killSwitch, eurusd: EURUSD }; }
  function riskCheckFor(a, ds) {
    return (sig, acc, b) => {
      const c = costFor(acc.market || S.market);
      const rc = Risk.evaluate({ dir: sig.dir, entry: sig.entry, sl: sig.sl, targets: [sig.tp1, sig.tp2, sig.tp3, sig.tp4], spread: c.spread, slippage: c.slippage, commissionPct: c.commissionPct, time: b.time, dataStatus: ds }, riskAcct(acc), S.limits);
      const dep = depStatus("toi-core", acc.market || S.market, acc.tf);
      if (!RD.TRADABLE.includes(dep)) { rc.ok = false; rc.reasons.unshift(`Strategie toi-core ${dep} – nicht validiert`); }
      if (!rc.ok) { riskLog.unshift({ t: b.time, acct: `${acc.market || "GOLD"} ${TF_LABEL[acc.tf]}`, reasons: rc.reasons }); riskLog.length = Math.min(riskLog.length, 60); }
      if (rc.sizing && rc.sizing.drawdownPct >= Risk.LIMITS.maxDrawdownPct && !S.killSwitch) { S.killSwitch = true; save(); toast("Kill-Switch ausgelöst: Drawdown-Limit erreicht"); }
      return rc;
    };
  }
  function paperStep(closed, p) {
    const a = paperAcctLocal();
    if (a) {
      const before = a.closed.length, openIds = new Set(a.open.map((x) => x.id));
      TOI.paperUpdate(a, closed, lastRun.signals, { tfSec: S.tf, evalBars: p.evalBars, eurusd: EURUSD, openAfter: Math.max(APP_START, a.createdAt || 0), riskCheck: riskCheckFor(a, dsChart().status) });
      paperStore.save(a);
      if (!firstPaperRender) {
        for (const t of a.closed.slice(before)) toast(`Browser-Konto: ${t.dir === 1 ? "Long" : "Short"} geschlossen (${t.reason}) ${eur(t.pnlEur, true)} · Konto ${eur(t.balanceAfter)}`);
        for (const o of a.open.filter((x) => !openIds.has(x.id))) toast(`Browser-Konto: ${o.dir === 1 ? "Long" : "Short"} eröffnet @ ${px(o.entry)}`);
      }
    }
    firstPaperRender = false;
    if (curView === "konto") renderPaper();
  }
  // 24/7-Server-Konten (GitHub Actions, Branch demo-konto-daten)
  const SERVER = "https://raw.githubusercontent.com/431LM/ETOt/demo-konto-daten/";
  const serverAccts = new Map(); let serverOverview = null, serverErr = null;
  const isServer = () => S.memMode !== "local" && S.market === "GOLD" && srcFor("GOLD").id === "binance";
  const viewAcct = () => (isServer() ? serverAccts.get(S.tf) || null : paperAcctLocal());
  async function loadServerTf(tf) {
    if (serverOverview && !serverOverview.accounts.some((a) => a.tf === tf)) return null; // Server führt diesen TF (noch) nicht
    const r = await fetch(`${SERVER}konto-${TF_LABEL[tf]}.json?t=${Math.floor(Date.now() / 60000)}`, { cache: "no-store" });
    if (!r.ok) return null; const a = await r.json(); if (a && a.version === 1) serverAccts.set(tf, a); return a;
  }
  async function loadServer(quiet) {
    try {
      const r = await fetch(`${SERVER}uebersicht.json?t=${Math.floor(Date.now() / 60000)}`, { cache: "no-store" });
      serverOverview = r.ok ? await r.json() : null; serverErr = serverOverview ? null : "Noch keine Server-Daten";
      if (S.market === "GOLD" && serverOverview) {
        const prev = serverAccts.get(S.tf), a = await loadServerTf(S.tf);
        if (a && prev && quiet && isServer()) for (const t of a.closed.slice(prev.closed.length)) toast(`24/7-Konto ${TF_LABEL[S.tf]}: ${t.dir === 1 ? "Long" : "Short"} geschlossen (${t.reason}) ${eur(t.pnlEur, true)}`);
      }
    } catch (e) { serverErr = "Server-Daten nicht erreichbar"; logErr("24/7-Konto", e); }
    if (curView === "konto") renderPaper(); if (curView === "dash") renderDash(); if (curView === "stats") renderStats();
  }
  function renderPaper() {
    const a = viewAcct(), server = isServer();
    document.querySelectorAll("#memMode button").forEach((b) => b.setAttribute("aria-pressed", String((b.dataset.m === "server") === server)));
    for (const id of ["memNew", "memBacktest", "memCfgBtn", "memRestoreL"]) $(id).style.display = server ? "none" : "";
    $("memOverview").innerHTML = server && serverOverview ? `<div class="tw"><table><thead><tr><th class="l">TF</th><th class="l">Zustand</th><th>Konto</th><th>G/V</th><th>Trades</th><th>W/L</th><th>Quote</th><th>PF</th><th>Max DD</th><th>offen</th></tr></thead><tbody>` +
      serverOverview.accounts.map((x) => `<tr class="click" data-tf="${x.tf}" style="${x.tf === S.tf ? "background:rgba(123,97,255,.08)" : ""}"><td class="l"><b>${x.label}</b></td><td class="l">${esc(x.state || "")}</td><td>${eur(x.balance)}</td><td class="${col(x.pnl)}">${eur(x.pnl, true)}</td><td>${x.trades}</td><td><span class="ok">${x.wins}</span>/<span class="no">${x.losses}</span></td><td>${x.winRate === null ? "—" : Math.round(x.winRate) + " %"}</td><td>${x.profitFactor === null ? "—" : x.profitFactor === Infinity ? "∞" : x.profitFactor.toFixed(2)}</td><td>${x.maxDrawdownPct.toFixed(1)} %</td><td>${x.open}</td></tr>`).join("") +
      `</tbody></table></div><div class="hint" style="margin-top:4px">Letzter Server-Lauf vor ${ago(nowS() - serverOverview.updatedAt)} · GitHub startet die Läufe oft verzögert (beobachtet: alle 60–90 min statt 15).</div>` : server ? `<div class="warnbox">${esc(serverErr || "Lade …")}</div>` : "";
    if (!a) {
      $("memChip").textContent = server ? (S.market !== "GOLD" ? "24/7-Konten gibt es nur für Gold." : `24/7 · ${TF_LABEL[S.tf]}: noch keine Daten für diesen Timeframe.`) : `Kein Browser-Konto für ${M().symbol} ${TF_LABEL[S.tf]}. Jeder Markt/Timeframe hat sein eigenes Konto.`;
      $("memTiles").innerHTML = ""; $("journalBody").innerHTML = ""; $("memGaps").innerHTML = ""; $("memOpen").innerHTML = '<h3>Offene Positionen</h3><div class="hint">keine</div>'; drawEquity(null);
      $("memCfg").textContent = server ? "" : "„Neues Browser-Konto“ sammelt ab jetzt, „rückwirkend“ handelt die geladene Historie nach. Manuelle Paper-Trades öffnest du im Chart-Panel.";
      return;
    }
    const last = bars.length ? bars[bars.length - 1].close : NaN;
    $("memChip").textContent = server ? `24/7-Server · Gold ${TF_LABEL[a.tf]} · seit ${fmtT(a.createdAt)} · Stand vor ${ago(nowS() - ((a.server && a.server.updatedAt) || 0))}` : `Browser · ${M().symbol} ${TF_LABEL[a.tf]} · seit ${fmtT(a.startTime ?? a.createdAt)}`;
    const sm = TOI.paperSummary(a, last, EURUSD), st = TOI.paperStats(a);
    const T = [["Kontostand", eur(sm.balance), ""], ["Equity inkl. offen", eur(sm.equity), col(sm.equity - sm.balance)], ["Netto G/V", `${eur(sm.pnl, true)} <small>(${pct(sm.pnlPct, 1)})</small>`, col(sm.pnl)],
      ["Trades", String(sm.trades), ""], ["W / L / BE", `<span class="ok">${sm.wins}</span> / <span class="no">${sm.losses}</span> / ${sm.be}`, ""], ["Trefferquote", na(sm.winRate) ? "—" : sm.winRate.toFixed(0) + " %", ""],
      ["Profit-Faktor", na(sm.profitFactor) ? "—" : sm.profitFactor === Infinity ? "∞" : sm.profitFactor.toFixed(2), sm.profitFactor >= 1 ? "ok" : sm.profitFactor < 1 ? "no" : ""],
      ["Erwartung je Trade", eur(st.expectancyEur, true), col(st.expectancyEur)], ["Ø Ergebnis in R", na(st.avgR) ? "—" : (st.avgR >= 0 ? "+" : "") + st.avgR.toFixed(2) + " R", col(st.avgR)],
      ["Max. Drawdown", sm.maxDrawdownPct.toFixed(1) + " %", sm.maxDrawdownPct > 20 ? "no" : ""], ["Kosten gesamt", eur(st.costs), ""], ["Übersprungen", String(sm.skipped), ""]];
    $("memTiles").innerHTML = T.map(([k, v, c]) => `<div class="tile"><div class="k">${k}</div><div class="v ${c}">${v}</div></div>`).join("");
    $("memOpen").innerHTML = "<h3>Offene Positionen</h3>" + (a.open.length ? a.open.map((o) => {
      const u = (o.legs.reduce((x, g) => x + g.pnlUsd, 0) + o.dir * (last - o.entry) * o.unitsLeft - o.costUsd - (o.feeUsd || 0)) / EURUSD;
      return `<dl class="kv"><dt>Seite</dt><dd class="${o.dir === 1 ? "ok" : "no"}">${o.dir === 1 ? "Long" : "Short"} · ${esc(o.grade || "")} ${Math.round(o.score)}${o.manual ? " · manuell" : ""}</dd><dt>Seit</dt><dd>${fmtT(o.time)}</dd><dt>Entry</dt><dd>${px(o.entry)}</dd><dt>Stop aktuell</dt><dd>${px(o.slCur)}</dd><dt>TP1–TP4</dt><dd>${[o.tp1, o.tp2, o.tp3, o.tp4].map((x) => px(x)).join(" · ")}</dd><dt>Größe</dt><dd>${o.unitsLeft.toFixed(4)}</dd><dt>Margin</dt><dd>${eur(o.unitsLeft * o.entry / EURUSD / a.cfg.leverage)}</dd><dt>Risiko</dt><dd>${eur(o.riskEur)}</dd><dt>Offen G/V</dt><dd class="${col(u)}">${eur(u, true)}</dd></dl>` + (server ? "" : `<div class="btnrow"><button class="btn" data-closepos="${o.id}">Zum aktuellen Kurs schließen</button></div>`);
    }).join("<hr style='border:0;border-top:1px solid var(--line)'>") : '<div class="hint">keine – wartet auf das nächste Signal</div>');
    $("memGaps").innerHTML = a.gaps && a.gaps.length ? `<div class="warnbox">Lücken: ${a.gaps.length}× länger ausgefallen als Historie nachgeladen werden kann (zuletzt ${fmtT(a.gaps[a.gaps.length - 1].from)} – ${fmtT(a.gaps[a.gaps.length - 1].to)}).</div>` : "";
    const ex = { split: "½ TP1 + Rest TP2", scale4: "¼ je TP1–TP4", tp1: "alles TP1", tp2: "alles TP2" };
    $("memCfg").textContent = `Regeln: Risiko ${a.cfg.riskPct} % je Trade · Ausstieg ${ex[a.cfg.exitMode] || a.cfg.exitMode} · Spread ${a.cfg.spread} · Slippage ${a.cfg.slippage || 0} · Kommission ${a.cfg.commissionPct || 0} % · Übernacht ${a.cfg.overnightPct ?? 0} %/Nacht · Hebel max. 1:${a.cfg.leverage} · max. ${a.cfg.maxOpen} Position(en) · EUR/USD ${EURUSD.toFixed(4)}`;
    $("journalBody").innerHTML = a.closed.length ? a.closed.slice().reverse().map((t) => `<tr><td>${t.id}</td><td class="l">${fmtT(t.time)}</td><td class="l ${t.dir === 1 ? "ok" : "no"}">${t.dir === 1 ? "Long" : "Short"}</td><td class="l">${esc(t.setup || "")}</td><td>${Math.round(t.score)}</td><td>${px(t.entry)}</td><td>${px(t.sl)}</td><td>${px(t.tp1)}</td><td>${px(t.tp2)}</td><td class="l">${fmtT(t.exitTime)}</td><td>${px(t.exitPrice)}</td><td class="l">${esc(t.reason)}</td><td>${eur((t.costEur || 0) + (t.feeEur || 0))}</td><td class="${col(t.pnlEur)}">${eur(t.pnlEur, true)}</td><td>${eur(t.balanceAfter)}</td></tr>`).join("")
      : '<tr><td class="l" colspan="15">Noch keine abgeschlossenen Trades.</td></tr>';
    drawEquity(a);
  }
  let eqChart = null, eqSeries = null;
  function drawEquity(a) {
    if (!eqChart) {
      eqChart = LWC.createChart($("equity"), { autoSize: true, layout: { background: { type: "solid", color: "#000000" }, textColor: "rgba(226,232,240,.78)", fontSize: 11 }, grid: { vertLines: { visible: false }, horzLines: { color: "#12141A" } }, rightPriceScale: { borderColor: "#1A1D24" }, timeScale: { borderColor: "#1A1D24", timeVisible: true }, localization: { locale: "de-DE", priceFormatter: (v) => v.toFixed(2) + " €" }, handleScroll: false, handleScale: false });
      eqSeries = eqChart.addBaselineSeries({ baseValue: { type: "price", price: 100 }, topLineColor: "#00FF66", bottomLineColor: "#FF1E56", topFillColor1: "rgba(0,255,102,.25)", topFillColor2: "rgba(0,255,102,.02)", bottomFillColor1: "rgba(255,30,86,.02)", bottomFillColor2: "rgba(255,30,86,.25)", lineWidth: 2 });
    }
    if (!a || !a.closed.length) { eqSeries.setData([]); $("equityEmpty").style.display = "flex"; return; }
    $("equityEmpty").style.display = "none";
    eqSeries.applyOptions({ baseValue: { type: "price", price: a.cfg.startBalance } });
    const pts = [{ time: chartTime(Math.min(a.startTime ?? a.createdAt, a.closed[0].time)), value: a.cfg.startBalance }];
    for (const t of a.closed) { const tt = chartTime(t.exitTime); if (tt <= pts[pts.length - 1].time) pts[pts.length - 1].value = t.balanceAfter; else pts.push({ time: tt, value: t.balanceAfter }); }
    eqSeries.setData(pts); eqChart.timeScale().fitContent();
  }
  function renderHistory() {
    if (!lastRun) return;
    const sigs = lastRun.signals.slice(-50).reverse(), st = lastRun.rows[lastRun.rows.length - 1].stats, dec = st.wins + st.losses;
    $("histStats").innerHTML = [["Signale", st.signals], ["TP1 zuerst", `<span class="ok">${st.wins}</span>`], ["SL zuerst", `<span class="no">${st.losses}</span>`], ["Timeout", st.timeouts], ["Trefferquote", dec ? Math.round(st.wins / dec * 100) + " %" : "—"]].map(([k, v]) => `<div class="tile"><div class="k">${k}</div><div class="v">${v}</div></div>`).join("");
    $("histBody").innerHTML = sigs.length ? sigs.map((s) => `<tr><td class="l">${fmtT(s.time)}</td><td class="l">${gradeTag(s.grade || (s.dir === 1 ? "BUY" : "SELL"))}</td><td class="l">${esc(s.setup || "")}</td><td>${Math.round(s.score)}</td><td>${px(s.entry)}</td><td>${px(s.sl)}</td><td>${px(s.tp1)}</td><td>${px(s.tp2)}</td><td class="l ${s.result === "TP1" ? "ok" : s.result === "SL" ? "no" : "mu"}">${s.result}</td></tr>`).join("") : '<tr><td class="l" colspan="9">Keine Signale in der geladenen Historie.</td></tr>';
  }
  $("memOpen").addEventListener("click", (e) => {
    const b = e.target.closest("[data-closepos]"); const a = paperAcctLocal(); if (!b || !a) return;
    const price = bars.length ? bars[bars.length - 1].close : NaN; if (!Number.isFinite(price)) return;
    if (TOI.paperCloseManual(a, +b.dataset.closepos, price, nowS(), EURUSD)) { paperStore.save(a); renderPaper(); toast(`Position zu ${px(price)} geschlossen.`); }
  });
  $("memOverview").addEventListener("click", (e) => { const tr = e.target.closest("tr[data-tf]"); if (tr) { S.tf = +tr.dataset.tf; save(); renderTfSeg(); loadChart(); } });
  document.querySelectorAll("#memMode button").forEach((b) => b.addEventListener("click", () => { S.memMode = b.dataset.m; save(); renderPaper(); if (isServer()) loadServer(false); }));
  function newAccount(backtest) {
    const cur = paperAcctLocal();
    if (cur && cur.closed.length && !confirm(`Das Browser-Konto mit ${cur.closed.length} Trades wird ersetzt. Fortfahren?`)) return;
    const closed = viewBars().filter((b) => isClosed(b)); if (!closed.length) { toast("Noch keine Kursdaten geladen."); return; }
    acct = TOI.paperNew({ source: srcFor(S.market).id, tf: S.tf, cfg: paperCfg, createdAt: closed[closed.length - 1].time + 1, startTime: backtest ? closed[0].time : null }); acct.market = S.market;
    S.memMode = "local"; save(); firstPaperRender = true; paperStep(closed, params());
    toast(backtest ? `Browser-Konto rückwirkend: ${acct.closed.length} Trades aus der geladenen Historie.` : `Neues Browser-Konto mit ${eur(acct.cfg.startBalance)} – handelt ab dem nächsten Signal.`);
    renderPaper();
  }
  $("memNew").addEventListener("click", () => newAccount(false));
  $("memBacktest").addEventListener("click", () => newAccount(true));
  const download = (name, text, type) => { const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([text], { type })); a.download = name; document.body.appendChild(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500); };
  $("memCsv").addEventListener("click", () => {
    const a = viewAcct(); if (!a) { toast("Kein Konto vorhanden."); return; }
    const n = (v) => (na(v) || v === undefined ? "" : String(v.toFixed(4)).replace(".", ","));
    const head = "Nr;Einstieg;Seite;Setup;Stufe;Score;Entry;SL;TP1;TP2;TP3;TP4;Ausstieg;Ausstiegskurs;Grund;Einheiten;Kosten EUR;Übernacht EUR;G/V EUR;Kontostand EUR";
    const lines = a.closed.map((t) => [t.id, new Date(t.time * 1000).toISOString(), t.dir === 1 ? "Long" : "Short", t.setup || "", t.grade || "", Math.round(t.score), n(t.entry), n(t.sl), n(t.tp1), n(t.tp2), n(t.tp3), n(t.tp4), new Date(t.exitTime * 1000).toISOString(), n(t.exitPrice), t.reason, n(t.units), n(t.costEur), n(t.feeEur || 0), n(t.pnlEur), n(t.balanceAfter)].join(";"));
    download(`toi-journal-${a.market || "GOLD"}-${TF_LABEL[a.tf]}.csv`, "﻿" + [head].concat(lines).join("\n"), "text/csv");
  });
  $("memBackup").addEventListener("click", () => { const a = viewAcct(); if (!a) { toast("Kein Konto vorhanden."); return; } download(`toi-konto-${a.market || "GOLD"}-${TF_LABEL[a.tf]}.json`, JSON.stringify(a), "application/json"); });
  $("memRestore").addEventListener("change", async (e) => {
    const f = e.target.files[0]; if (!f) return;
    try { const a = JSON.parse(await f.text()); if (!a || a.version !== 1 || !Array.isArray(a.closed)) throw new Error("ungültige Datei"); a.market = a.market || "GOLD"; paperStore.save(a); if (a.market === S.market && a.tf === S.tf) acct = a; toast(`Backup geladen: ${a.closed.length} Trades (${a.market} ${TF_LABEL[a.tf]}).`); renderPaper(); }
    catch (err) { toast("Backup konnte nicht geladen werden: " + err.message); }
    e.target.value = "";
  });
  const fMem = $("fMem");
  $("memCfgBtn").addEventListener("click", () => { for (const el of fMem.elements) if (el.name) el.value = paperCfg[el.name]; $("dlgMem").showModal(); });
  $("dlgMem").addEventListener("close", () => { if ($("dlgMem").returnValue !== "ok") return; for (const el of fMem.elements) if (el.name) paperCfg[el.name] = el.tagName === "SELECT" ? el.value : +el.value; store.set("toi.paperCfg", paperCfg); toast("Regeln gespeichert – gelten für das nächste neue Browser-Konto."); });

  // ═══════════════ Statistik ═══════════════
  async function renderStats() {
    const sel = $("stSel");
    const opts = [];
    if (serverOverview) for (const a of serverOverview.accounts) opts.push([`s:${a.tf}`, `24/7-Server · Gold ${a.label}`]);
    opts.push([`b:${S.market}:${S.tf}`, `Browser · ${M().symbol} ${TF_LABEL[S.tf]}`]);
    if (!sel.value || !opts.some((o) => o[0] === sel.value)) sel.dataset.v = sel.dataset.v || `s:${S.tf}`;
    const cur = opts.some((o) => o[0] === sel.dataset.v) ? sel.dataset.v : opts[0][0];
    sel.innerHTML = opts.map(([v, l]) => `<option value="${v}" ${v === cur ? "selected" : ""}>${esc(l)}</option>`).join("");
    let a = null;
    if (cur.startsWith("s:")) { const tf = +cur.slice(2); a = serverAccts.get(tf) || (await loadServerTf(tf).catch(() => null)); }
    else a = paperAcctLocal();
    if (!a) { $("stTiles").innerHTML = '<div class="hint">Für diese Auswahl gibt es noch kein Konto.</div>'; $("stGroups").innerHTML = ""; }
    else {
      const st = TOI.paperStats(a), sm = TOI.paperSummary(a, bars.length ? bars[bars.length - 1].close : NaN, EURUSD);
      const T = [["Trades", st.trades], ["Trefferquote", na(st.winRate) ? "—" : st.winRate.toFixed(0) + " %"], ["Nettogewinn", eur(st.net, true)], ["Bruttogewinne", eur(st.grossWin)], ["Bruttoverluste", eur(-st.grossLoss)], ["Profit-Faktor", na(st.profitFactor) ? "—" : st.profitFactor === Infinity ? "∞" : st.profitFactor.toFixed(2)],
        ["Erwartungswert", eur(st.expectancyEur, true)], ["Ø Ergebnis (R)", na(st.avgR) ? "—" : st.avgR.toFixed(2) + " R"], ["Ø Gewinn", eur(st.avgWin)], ["Ø Verlust", eur(st.avgLoss)], ["Längste Gewinnserie", st.maxWinStreak], ["Längste Verlustserie", st.maxLossStreak], ["Max. Drawdown", sm.maxDrawdownPct.toFixed(1) + " %"], ["Kosten gesamt", eur(st.costs)]];
      $("stTiles").innerHTML = T.map(([k, v]) => `<div class="tile"><div class="k">${k}</div><div class="v">${v}</div></div>`).join("");
      const tbl = (title, g) => `<div class="card"><h3>${title}</h3><div class="tw"><table><thead><tr><th class="l">Gruppe</th><th>Trades</th><th>W/L</th><th>Quote</th><th>Netto</th><th>PF</th></tr></thead><tbody>${g.length ? g.map((x) => `<tr><td class="l">${esc(x.key)}</td><td>${x.trades}</td><td><span class="ok">${x.wins}</span>/<span class="no">${x.losses}</span></td><td>${na(x.winRate) ? "—" : Math.round(x.winRate) + " %"}</td><td class="${col(x.net)}">${eur(x.net, true)}</td><td>${na(x.profitFactor) ? "—" : x.profitFactor === Infinity ? "∞" : x.profitFactor.toFixed(2)}</td></tr>`).join("") : '<tr><td class="l" colspan="6">keine Trades</td></tr>'}</tbody></table></div></div>`;
      $("stGroups").innerHTML = tbl("Nach Setup", st.bySetup) + tbl("Nach Signalstärke", st.byStrength) + tbl("Nach Session (Einstieg, UTC)", st.bySession) + tbl("Nach Richtung", st.byDirection);
    }
    $("stByTf").innerHTML = serverOverview ? `<table><thead><tr><th class="l">TF</th><th>Konto</th><th>Netto</th><th>Trades</th><th>W/L</th><th>Quote</th><th>PF</th><th>Max DD</th></tr></thead><tbody>${serverOverview.accounts.map((x) => `<tr><td class="l"><b>${x.label}</b></td><td>${eur(x.balance)}</td><td class="${col(x.pnl)}">${eur(x.pnl, true)}</td><td>${x.trades}</td><td>${x.wins}/${x.losses}</td><td>${x.winRate === null ? "—" : Math.round(x.winRate) + " %"}</td><td>${x.profitFactor === null ? "—" : x.profitFactor === Infinity ? "∞" : x.profitFactor.toFixed(2)}</td><td>${x.maxDrawdownPct.toFixed(1)} %</td></tr>`).join("")}</tbody></table>` : `<div class="hint">${esc(serverErr || "Lade …")}</div>`;
  }
  $("stSel").addEventListener("change", (e) => { e.target.dataset.v = e.target.value; renderStats(); });

  // ═══════════════ Datenlage ═══════════════
  function crossCheck() {
    const a = tickers.PAXGUSDT, b = tickers.XAUTUSDT;
    if (!a || !b || !a.last || !b.last) return null;
    return { paxg: a.last, xaut: b.last, diff: a.last - b.last, pct: (a.last / b.last - 1) * 100, ageS: (Date.now() - Math.min(a.ms, b.ms)) / 1000 };
  }
  function renderData() {
    const f = fresh(), src = srcFor(S.market), t = tickers[M().binance];
    const kv = (rows) => rows.map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("");
    $("dqConn").innerHTML = kv([["Markt", `${esc(M().name)} · ${esc(M().symbol)}`], ["Quelle", esc(src.label)], ["Status", `<span class="dot ${f.status}" style="display:inline-block"></span> ${esc(f.label)}`],
      ["Stream (WebSocket)", src.id === "binance" ? esc(conn.state) + (conn.reconnects ? ` · ${conn.reconnects} Neuverbindungen` : "") : "nicht verfügbar"],
      ["Letzter Live-Tick", conn.lastTickMs ? `vor ${ago((Date.now() - conn.lastTickMs) / 1000)}` : "—"], ["Letzte REST-Bestätigung", conn.lastRestMs ? `vor ${ago((Date.now() - conn.lastRestMs) / 1000)}` : "—"],
      ["Verzögerung (geschätzt)", conn.latencyMs !== null ? `${Math.max(0, Math.round(conn.latencyMs))} ms` : "—"], ["24h-Ticker", t && t.ms ? `vor ${ago((Date.now() - t.ms) / 1000)}` : "—"],
      ["Rechenkern", worker ? "Web Worker (Hintergrund)" : "Haupt-Thread"], ["Letzter Fehler", conn.lastError ? `<span class="no">${esc(conn.lastError)}</span>` : "keiner"]]);
    $("dqBars").innerHTML = valid ? kv([["Timeframe", TF_LABEL[S.tf]], ["Geprüfte Kerzen", valid.count], ["Zeitraum", `${fmtT(valid.firstTime)} – ${fmtT(valid.lastTime)}`], ["Fehlende Kerzen", valid.missing ? `<span class="wa">${valid.missing}</span>` : '<span class="ok">0</span>'],
      ["Ungültige OHLC", valid.invalid ? `<span class="no">${valid.invalid}</span>` : '<span class="ok">0</span>'], ["Duplikate / Reihenfolge", `${valid.duplicates} / ${valid.outOfOrder}`], ["Qualität", `${valid.quality.toFixed(1)} %`],
      ["Größte Lücke", valid.gaps.length ? `${valid.gaps.sort((x, y) => y.bars - x.bars)[0].bars} Kerzen ab ${fmtT(valid.gaps[0].from)}` : "—"], ["Gold-Handelszeiten", isGoldView() ? "Lücken außerhalb werden nicht gezählt" : "—"]]) : '<div class="hint">Lade …</div>';
    const c = crossCheck();
    $("dqCross").innerHTML = c ? kv([["PAXG/USDT", px(c.paxg)], ["XAUT/USDT", px(c.xaut)], ["Differenz", `${c.diff >= 0 ? "+" : ""}${px(c.diff)} (${pct(c.pct, 3)})`], ["Bewertung", Math.abs(c.pct) < 0.15 ? '<span class="ok">unauffällig</span>' : Math.abs(c.pct) < 0.5 ? '<span class="wa">erhöht</span>' : '<span class="no">auffällig</span>'], ["Stand", `vor ${ago(c.ageS)}`]]) : '<div class="hint">Warte auf beide Ticker …</div>';
    const rf = ref(), plat = bars.length ? bars[bars.length - 1].close : NaN, st = currentSetup();
    $("dqRef").innerHTML = rf ? kv([["Plattformkurs (jetzt)", px(plat)], ["eToro-Referenz (eingegeben)", px(rf.ref ?? plat + rf.offset)], ["Differenz", `${rf.offset >= 0 ? "+" : ""}${px(rf.offset)} (${pct(rf.offset / (rf.plat || plat) * 100, 3)})`], ["Gesetzt vor", ago(nowS() - Math.floor(rf.at / 1000)) + (Date.now() - rf.at > 3600e3 ? ' <span class="wa">– neu abgleichen</span>' : "")]]
      .concat(st ? [["Entry → eToro", `${px(st.lv.entry)} → <b>${px(withRef(st.lv.entry))}</b>`], ["Stop → eToro", `${px(st.lv.sl)} → <b>${px(withRef(st.lv.sl))}</b>`], ["TP1 / TP2 → eToro", `${px(withRef(st.lv.tp1))} / ${px(withRef(st.lv.tp2))}`], ["TP3 / TP4 → eToro", `${px(withRef(st.lv.tp3))} / ${px(withRef(st.lv.tp4))}`]] : [])) : '<div class="hint">Kein Abgleich gesetzt.</div>';
    $("dqLog").innerHTML = errLog.length ? errLog.map((e) => `<tr><td class="l">${fmtT(e.t, { second: "2-digit" })}</td><td class="l">${esc(e.area)}</td><td class="l">${esc(e.msg)}</td></tr>`).join("") : '<tr><td class="l" colspan="3">Keine Fehler.</td></tr>';
  }
  $("refSet").addEventListener("click", () => {
    const v = parseFloat(String($("refPx").value).replace(",", "."));
    const plat = bars.length ? bars[bars.length - 1].close : NaN;
    if (!Number.isFinite(v) || !Number.isFinite(plat)) { toast("Bitte einen gültigen Kurs eingeben."); return; }
    S.refs[S.market] = { offset: v - plat, at: Date.now(), ref: v, plat }; save();
    if (Math.abs(v / plat - 1) > 0.03) toast("Achtung: Differenz über 3 % – richtiges Instrument?");
    renderData(); renderSide();
  });
  $("refClr").addEventListener("click", () => { delete S.refs[S.market]; save(); renderData(); renderSide(); });
  $("dataPill").addEventListener("click", () => go("data"));

  // ═══════════════ Strategien (Registry · Lab · Paper · Katalog) ═══════════════
  const f2 = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d) : "—");
  const lcTag = (st) => `<span class="lc lc-${st}">${st}</span>`;
  let labSel = null;
  async function renderStrat() {
    await loadResearch();
    const reg = RESEARCH.registry, res = RESEARCH.results.results || [];
    $("regInfo").textContent = reg.updated ? "Stand " + new Date(reg.updated).toLocaleString("de-DE") : "";
    $("regBody").innerHTML = reg.strategies.map((st) => {
      const deps = Object.entries(st.deployments || {}).map(([k, d]) => { const [mk, tf] = k.split("|"); return `<span class="nowrap">${mk} ${TF_LABEL[tf]} ${lcTag(d.status)}</span>`; }).join(" ");
      return `<tr><td class="l"><b>${esc(st.name)}</b><br><span class="mu" style="font-size:11px;white-space:normal">${esc(st.source || "")}</span></td><td class="l">${esc(st.version || "—")}</td><td class="l">${esc(st.evidence || "—")}</td><td class="l">${lcTag(st.status)}</td><td class="l" style="white-space:normal">${deps || '<span class="mu">DATEN FEHLEN / nicht rekonstruiert</span>'}</td></tr>`;
    }).join("");
    $("labInfo").textContent = RESEARCH.results.generated ? `Lauf ${new Date(RESEARCH.results.generated).toLocaleString("de-DE")} · ${res.length} Kombinationen` : "noch kein Lauf";
    $("labBody").innerHTML = res.map((x, i) => `<tr class="click" data-lab="${i}"${labSel === i ? ' style="background:rgba(123,97,255,.08)"' : ""}><td class="l">${esc(stratName(x.strategy))}</td><td class="l">${x.market}</td><td class="l">${TF_LABEL[x.tf]}</td><td>${x.oos.trades}</td><td class="${col(x.oos.expR)}">${f2(x.oos.expR, 3)}</td><td>${f2(x.oos.profitFactor)}</td><td class="${col(x.walkForward.metrics.expR)}">${f2(x.walkForward.metrics.expR, 3)}</td><td>${x.walkForward.positiveFolds}/5</td><td class="${col(x.costSensitivity[2].expR)}">${f2(x.costSensitivity[2].expR, 3)}</td><td>${x.monteCarlo ? f2(x.monteCarlo.pMeanLE0) : "—"}</td><td>${f2(x.pbo)}</td><td>${f2(x.dsr)}</td><td class="l">${x.gate.passed ? '<span class="lc lc-PAPER_TEST">bestanden</span>' : '<span class="lc lc-REJECTED">abgelehnt</span>'}</td></tr>`).join("") || '<tr><td class="l" colspan="13">DATEN FEHLEN – noch kein Lab-Lauf.</td></tr>';
    if (labSel !== null && res[labSel]) renderLabDetail(res[labSel]);
    const ov = serverOverview, sa = ov && ov.strategyAccounts ? ov.strategyAccounts : [];
    $("stratPaper").innerHTML = sa.length ? `<div class="tw"><table><thead><tr><th class="l">Strategie</th><th class="l">Markt · TF</th><th class="l">Status</th><th>Konto</th><th>Trades</th><th>offen</th><th>E[R]</th><th class="l">seit</th></tr></thead><tbody>${sa.map((x) => `<tr><td class="l">${esc(stratName(x.strategy))} ${esc(x.version)}</td><td class="l">${x.market} ${x.label}</td><td class="l">${lcTag(x.status)}</td><td>${eur(x.balance)}</td><td>${x.trades}</td><td>${x.open}</td><td>${x.expR === null ? "—" : f2(x.expR, 3)}</td><td class="l">${x.startedAt ? fmtT(x.startedAt) : "—"}</td></tr>`).join("")}</tbody></table></div><div class="hint" style="margin-top:4px">Vorwärtstest ab Start ohne Rückrechnung: Einstieg erst bei einem NEUEN Signal, Ausführung zum Kurs bei Erkennung. Zu wenige Trades erlauben noch keine Aussage.</div>` : `<div class="hint">${esc(serverErr || (ov ? "Noch keine Strategie im Paper-Test auf dem Server (Runner 3.0 nötig)." : "Lade …"))}</div>`;
    $("catalog").innerHTML = `<div class="tw"><table><thead><tr><th class="l">Kandidat</th><th class="l">Quelle</th><th class="l">Evidenz</th><th class="l">Daten</th><th class="l">Umgesetzt</th></tr></thead><tbody>${(RESEARCH.catalog.candidates || []).map((c) => `<tr><td class="l"><b>${esc(c.name)}</b></td><td class="l" style="white-space:normal;font-size:12px">${esc(c.source)}</td><td class="l" title="${esc(c.evidenceNote || "")}">${esc(c.evidence)}</td><td class="l" style="white-space:normal;font-size:12px">${esc(c.data || "")}</td><td class="l">${c.implemented ? "ja" : '<span class="mu">nein</span>'}</td></tr>`).join("")}</tbody></table></div><div class="hint" style="margin-top:4px">Evidenzklassen: A begutachtete Studie mit Replikation · B Buch/Primärquelle mit nachvollziehbaren Regeln · C Praxisquelle, Regeln teils interpretiert · D anekdotisch · E nicht überprüfbar. Fehlende Angaben stehen als „DATEN FEHLEN“.</div>`;
  }
  function renderLabDetail(x) {
    const m = (o) => `${o.trades} Tr · E ${f2(o.expR, 3)} R · PF ${f2(o.profitFactor)} · Quote ${Math.round(o.winRate * 100)} % · Max DD ${f2(o.maxDDR, 1)} R`;
    const tab = (obj) => Object.entries(obj || {}).map(([k, v]) => `<dt>${esc(k)}</dt><dd class="${col(v.expR)}">${v.trades} Tr · ${f2(v.expR, 3)} R</dd>`).join("");
    $("labDetail").innerHTML = `<h3>${esc(stratName(x.strategy))} ${esc(x.version)} · ${x.market} ${TF_LABEL[x.tf]}</h3>` +
      `<div class="hint">Daten: ${esc(x.dataSource)} · ${new Date(x.from * 1000).toISOString().slice(0, 10)} → ${new Date(x.to * 1000).toISOString().slice(0, 10)} · ${x.bars} Kerzen · fehlend ${x.validation.missing} · Kosten: ${esc(x.costNote)}</div>` +
      `<dl class="kv" style="margin-top:8px"><dt>Gesamt</dt><dd>${m(x.full)}</dd><dt>In-Sample (70 %)</dt><dd>${m(x.is)}</dd><dt>Out-of-Sample (30 %)</dt><dd>${m(x.oos)}</dd>` +
      `<dt>OOS Long / Short</dt><dd>${x.oos.longs} Tr ${f2(x.oos.expRLong, 3)} R / ${x.oos.shorts} Tr ${f2(x.oos.expRShort, 3)} R</dd>` +
      `<dt>Kosten ×0 / ×1 / ×2</dt><dd>${x.costSensitivity.map((c) => f2(c.expR, 3)).join(" / ")} R</dd>` +
      `<dt>Walk-Forward</dt><dd>${x.walkForward.folds.map((f) => `${f.testTrades} Tr ${f2(f.testExpR, 2)}`).join(" · ")}</dd>` +
      (x.monteCarlo ? `<dt>Bootstrap E[R] 5–95 %</dt><dd>${f2(x.monteCarlo.expR_p05, 3)} … ${f2(x.monteCarlo.expR_p95, 3)} · Max DD p95 ${f2(x.monteCarlo.maxDD_p95, 1)} R</dd>` : "") +
      `<dt>PBO · DSR · Varianten</dt><dd>${f2(x.pbo)} · ${f2(x.dsr)} · ${x.trials}</dd><dt>Parameterstabilität</dt><dd>${x.paramStability ? `${Math.round(x.paramStability.positiveShareIS * 100)} % von ${x.paramStability.variants} Varianten IS positiv` : "—"}</dd><dt>Zeit im Markt</dt><dd>${Math.round((x.exposure || 0) * 100)} %</dd></dl>` +
      `<div class="xh">Regime (OOS)</div><dl class="kv">${tab(x.regime)}</dl><div class="xh">Sessions (OOS)</div><dl class="kv">${tab(x.sessions)}</dl>` +
      `<div class="xh">Gate</div><ul class="xl">${x.gate.checks.map((c) => `<li><span class="s ${c.ok ? "ok" : "no"}">${c.ok ? "✓" : "✗"}</span><span>${esc(c.name)}: ${typeof c.value === "number" ? f2(c.value, 3) : esc(String(c.value))}</span></li>`).join("")}</ul>` +
      `<div class="hint">Ergebnisse vergangener Daten nach Kostenannahmen – keine Prognose, keine Gewinnzusage.</div>`;
  }
  $("labBody").addEventListener("click", (e) => { const tr = e.target.closest("tr[data-lab]"); if (!tr) return; labSel = +tr.dataset.lab; renderStrat(); });

  // ═══════════════ Risiko ═══════════════
  function renderRisk() {
    const L = Object.assign({}, Risk.LIMITS, S.limits);
    $("ksState").innerHTML = S.killSwitch ? '<span class="tag st-BLOCKED">AKTIV</span>' : '<span class="tag st-WAIT">aus</span>';
    $("ksBtn").textContent = S.killSwitch ? "Kill-Switch lösen" : "Kill-Switch auslösen";
    const lab = { riskPct: "Risiko je Trade %", maxRiskPct: "Max. Risiko je Trade %", dailyLossPct: "Tagesverlust-Limit %", maxDrawdownPct: "Drawdown-Limit % (Kill-Switch)", maxExposurePct: "Max. Exposure %", maxLeverage: "Max. Hebel", maxPositions: "Max. offene Positionen", maxTradesPerDay: "Max. Trades/Tag", minRR: "Min. Chance/Risiko nach Kosten", maxSpreadPct: "Max. Spread %", maxCostR: "Max. Kosten in R", cooldownMin: "Pause nach Verlust (min)", maxConsecLosses: "Verluste in Folge → Tagespause", minDataStatus: "Erlaubter Datenstatus" };
    $("riskLimits").innerHTML = Object.entries(lab).map(([k, t]) => `<dt>${t}</dt><dd>${Array.isArray(L[k]) ? L[k].join(", ") : L[k]}</dd>`).join("");
    const a = paperAcctLocal();
    if (a) {
      const ra = riskAcct(a), c = costFor(S.market);
      const probe = Risk.evaluate({ dir: 1, entry: a.open[0] ? a.open[0].entry : (bars.length ? bars[bars.length - 1].close : 1), sl: NaN, targets: [], spread: c.spread, slippage: c.slippage, commissionPct: c.commissionPct, time: nowS(), dataStatus: dsChart().status }, ra, S.limits);
      const sz = probe.sizing;
      $("riskState").innerHTML = `<dt>Konto</dt><dd>${eur(a.balance)} · Höchststand ${eur(ra.peak)}</dd><dt>Drawdown</dt><dd>${f2(sz.drawdownPct, 1)} %</dd><dt>G/V heute (UTC)</dt><dd class="${col(sz.dayPnlEur)}">${eur(sz.dayPnlEur, true)}</dd><dt>Offene Positionen</dt><dd>${a.open.length}</dd><dt>Datenstatus</dt><dd>${dsChart().status}</dd>` +
        `<dt>Sperren (unabhängig vom Signal)</dt><dd style="white-space:normal">${probe.reasons.filter((r) => !/Stop|Chance|Kosten|Spread/.test(r)).map(esc).join("<br>") || '<span class="ok">keine</span>'}</dd>`;
    } else $("riskState").innerHTML = `<dt>Browser-Konto</dt><dd class="mu">für ${esc(M().name)} ${TF_LABEL[S.tf]} nicht angelegt</dd>`;
    const accs = [];
    for (let i = 0; i < localStorage.length; i++) { const k = localStorage.key(i); if (k && k.startsWith("toi.paper.") && k !== "toi.paperCfg") { const x = store.get(k, null); if (x && x.version === 1) accs.push(x); } }
    for (const x of serverAccts.values()) accs.push(Object.assign({ market: "GOLD" }, x));
    const pf = Risk.portfolio(accs, EURUSD);
    $("riskPort").innerHTML = `<dt>Konten</dt><dd>${accs.length}</dd><dt>Nominal offen</dt><dd>${eur(pf.notionalEur)}</dd><dt>Offenes Risiko</dt><dd>${eur(pf.openRiskEur)}</dd>` + Object.entries(pf.byMarket).map(([k, v]) => `<dt>${esc(k)}</dt><dd>${eur(v)}</dd>`).join("") +
      `<dt>Hinweis</dt><dd class="mu" style="white-space:normal">PAXG und XAUT bilden denselben Basiswert (Gold) ab und zählen als korreliert. Eine Korrelationsmatrix ist noch nicht umgesetzt.</dd>`;
    $("riskLog").innerHTML = riskLog.length ? riskLog.slice(0, 40).map((x) => `<tr><td class="l">${fmtT(x.t)}</td><td class="l">${esc(x.acct)}</td><td class="l" style="white-space:normal">${x.reasons.map(esc).join(" · ")}</td></tr>`).join("") : '<tr><td class="l" colspan="3">Keine Ablehnungen in dieser Sitzung.</td></tr>';
  }
  $("ksBtn").addEventListener("click", () => {
    if (S.killSwitch && !confirm("Kill-Switch lösen? Neue Paper-Einstiege im Browser sind danach wieder möglich (nur nach Risk-Engine-Prüfung).")) return;
    S.killSwitch = !S.killSwitch; save(); renderRisk(); toast(S.killSwitch ? "Kill-Switch aktiv – keine neuen Einstiege" : "Kill-Switch gelöst");
  });

  // ═══════════════ Navigation & Bedienung ═══════════════
  let curView = S.view || "dash";
  function go(v) {
    curView = v; S.view = v; save();
    document.querySelectorAll(".view").forEach((el) => el.classList.toggle("on", el.id === "v-" + v));
    document.querySelectorAll("#nav button").forEach((b) => (b.dataset.view === v ? b.setAttribute("aria-current", "page") : b.removeAttribute("aria-current")));
    if (v === "dash") { renderDash(); if (HOME) HOME.render(); } if (v === "radar") renderRadar(); if (v === "konto") renderPaper(); if (v === "stats") renderStats(); if (v === "data") renderData();
    if (v === "strat") renderStrat(); if (v === "risk") renderRisk(); if (v === "bots" && BOTS) BOTS.render();
    if (innerWidth <= 1000) navOpen(false); if (v === "pat" && MMUI) loadResearch().then(() => MMUI.renderLibrary());
    if (v === "chart" && lastRun) { renderSide(); requestAnimationFrame(() => requestAnimationFrame(() => { applyFit(); overlay.update(); })); }
    if (location.hash !== "#" + v) history.replaceState(null, "", "#" + v);
  }
  document.querySelectorAll("#nav button[data-view]").forEach((b) => b.addEventListener("click", () => go(b.dataset.view)));
  /** Handelsbereiche klar getrennt: GOLD (PAXG, XAUT – getrennte Instrumente) und BITCOIN (BTC; ETH als weiteres Krypto-Instrument) */
  const areaOf = (mid) => (mid === "GOLD" || mid === "XAUT" || mid === "EURUSD" ? "GOLD" : "BTC");
  const AREA_ALWAYS = { GOLD: ["GOLD", "EURUSD"] }; // Vorgabe 14.12.: im Hauptchart zwischen Gold und EUR/USD wechseln (EUR/USD-Bot)
  function setArea(a, quiet) {
    S.area = a === "BTC" ? "BTC" : "GOLD"; save();
    $("areaSw").dataset.area = S.area;
    document.documentElement.dataset.area = S.area;
    if (areaOf(S.market) !== S.area) { S.market = S.area === "GOLD" ? "GOLD" : "BTC"; save(); renderMarkets(); renderQuote(); setupStream(); loadChart(); } else renderMarkets();
    if (!quiet) { if (curView === "radar") renderRadar(); if (curView === "dash") { renderDash(); if (HOME) HOME.render(); } if (BOTS) BOTS.render(); toast(S.area === "GOLD" ? "Bereich GOLD" : "Bereich BITCOIN"); }
  }
  $("areaSw").addEventListener("click", (e) => { const b = e.target.closest("[data-area]"); if (b && b.dataset.area !== S.area) setArea(b.dataset.area); });
  const navOpen = (on) => { document.body.classList.toggle("navOpen", on); $("navScrim").hidden = !on || innerWidth > 1000; };
  $("btnMenu").addEventListener("click", () => navOpen(true));
  $("navClose").addEventListener("click", () => navOpen(false));
  $("navScrim").addEventListener("click", () => navOpen(false));
  document.querySelector('#nav [data-mmopen]').addEventListener("click", () => { navOpen(false); if (MMUI) MMUI.open(); });
  function renderMarkets() {
    if ($("btnTv")) $("btnTv").hidden = S.area !== "GOLD" || S.market === "EURUSD"; // Vergleich Spot-Gold nur bei Gold
    $("mkts").innerHTML = Object.values(MARKETS).filter((m) => (S.watch.includes(m.id) || m.id === S.market || (AREA_ALWAYS[S.area] || []).includes(m.id)) && areaOf(m.id) === S.area).map((m) => `<button class="mkt" data-m="${m.id}" aria-pressed="${m.id === S.market}" title="${esc(m.note)}">${esc(m.name)}</button>`).join("");
  }
  $("mkts").addEventListener("click", (e) => {
    const b = e.target.closest("[data-m]"); if (!b || b.dataset.m === S.market) return;
    S.market = b.dataset.m; save(); renderMarkets(); renderQuote(); setupStream(); loadChart();
  });
  function renderTfSeg() { $("tfSeg").innerHTML = CHART_TFS.map((tf) => `<button type="button" data-tf="${tf}" aria-pressed="${tf === S.tf}">${TF_LABEL[tf]}</button>`).join(""); }
  $("tfSeg").addEventListener("click", (e) => { const b = e.target.closest("[data-tf]"); if (!b || +b.dataset.tf === S.tf) return; S.tf = +b.dataset.tf; save(); renderTfSeg(); setupStream(); loadChart(); });
  const IND = [["ema9", "EMA 9"], ["ema20", "EMA 20"], ["ema50", "EMA 50"], ["ema200", "EMA 200"], ["vwap", "VWAP"], ["vol", "Volumen"], ["struct", "Struktur/BOS"], ["zones", "S/R-Zonen"], ["trend", "Trendband"], ["patterns", "Muster"], ["signals", "Signale"], ["levels", "Trade-Level"], ["proj", "Projektion"], ["flow", "Order Flow (Gen 2)"]];
  const plainView = () => IND.every(([k]) => !S.ind[k]);
  function renderInd() { $("indChips").innerHTML = `<span class="chip" role="button" tabindex="0" data-ind="__plain" aria-pressed="${plainView()}">eToro-Ansicht (nur Kerzen)</span>` + IND.map(([k, l]) => `<span class="chip" role="button" tabindex="0" data-ind="${k}" aria-pressed="${!!S.ind[k]}">${l}</span>`).join(""); }
  $("indChips").addEventListener("click", (e) => {
    const c = e.target.closest("[data-ind]"); if (!c) return;
    if (c.dataset.ind === "__plain") { // alle Ebenen aus (wie eToro) – erneut tippen stellt die vorherige Auswahl wieder her
      if (plainView()) S.ind = Object.assign({}, S.indPrev || DEF.ind); else { S.indPrev = Object.assign({}, S.ind); for (const [k] of IND) S.ind[k] = false; }
    } else S.ind[c.dataset.ind] = !S.ind[c.dataset.ind];
    save(); renderInd(); if (c.dataset.ind === "flow" || c.dataset.ind === "__plain") { overlay.flow = S.ind.flow && flowData && flowData.market === S.market ? flowData : null; loadFlow(true); }
    if (lastRun) { const vb = viewBars(), closed = lastClosedArr || vb.filter((b) => isClosed(b)), f = formingBar(); render(closed, f, params()); renderLive(); }
  });
  $("subSel").value = S.sub;
  $("subSel").addEventListener("change", (e) => { S.sub = e.target.value; save(); if (lastRun) { const f = formingBar(); renderSub(lastRun.rows, f); } if (S.sub === "cvd" || S.sub === "delta") loadFlow(true); });
  // Vergleichs-Chart Spot-Gold: offizielles TradingView-Widget (Einbettung mit Quellenhinweis), nur Anzeige – keine Datenquelle der Bots
  const TV_IV = { 60: "1", 300: "5", 900: "15", 1800: "30", 3600: "60", 14400: "240", 86400: "D", 604800: "W" };
  function openTv() {
    const box = $("tvBox"), host = $("tvWidget"); box.hidden = false; host.innerHTML = '<div class="tradingview-widget-container__widget" style="height:100%;width:100%"></div>';
    const sc = document.createElement("script"); sc.type = "text/javascript"; sc.async = true;
    sc.src = "https://s3.tradingview.com/external-embedding/embed-widget-advanced-chart.js";
    sc.text = JSON.stringify({ autosize: true, symbol: "OANDA:XAUUSD", interval: TV_IV[S.tf] || "5", timezone: "Europe/Berlin", theme: "dark", style: "1", locale: "de_DE", allow_symbol_change: false, hide_side_toolbar: true, support_host: "https://www.tradingview.com" });
    host.appendChild(sc);
  }
  $("btnTv").addEventListener("click", openTv);
  $("tvClose").addEventListener("click", () => { $("tvBox").hidden = true; $("tvWidget").innerHTML = ""; });
  $("btnPanel").addEventListener("click", () => { S.panel = !S.panel; save(); $("cbody").classList.toggle("collapsed", !S.panel); });
  $("cbody").classList.toggle("collapsed", !S.panel);
  const updNotify = () => { $("btnNotify").textContent = S.notify ? "🔔" : "🔕"; };
  $("btnNotify").addEventListener("click", async () => { S.notify = !S.notify; save(); updNotify(); if (S.notify) { notify("Benachrichtigungen aktiv", 660); try { if ("Notification" in window && Notification.permission === "default") await Notification.requestPermission(); } catch (e) { /* */ } } });
  // Radar-Bedienung
  $("rCats").innerHTML = CATS.map(([k, l]) => `<span class="chip" data-cat="${k}" aria-pressed="${k === S.rCat}">${l}</span>`).join("");
  $("rCats").addEventListener("click", (e) => { const c = e.target.closest("[data-cat]"); if (!c) return; S.rCat = c.dataset.cat; save(); document.querySelectorAll("#rCats .chip").forEach((x) => x.setAttribute("aria-pressed", String(x === c))); renderRadar(); });
  const fillRadarFilters = () => {
    $("rMkt").innerHTML = '<option value="">alle</option>' + S.watch.map((id) => `<option value="${id}">${esc(MARKETS[id].name)}</option>`).join("");
    $("rTf").innerHTML = '<option value="">alle</option>' + S.radarTfs.map((tf) => `<option value="${tf}">${TF_LABEL[tf]}</option>`).join("");
    $("rSort").value = S.rSort; $("rMkt").value = S.rMkt; $("rTf").value = S.rTf;
  };
  for (const [id, key] of [["rSort", "rSort"], ["rMkt", "rMkt"], ["rTf", "rTf"]]) $(id).addEventListener("change", (e) => { S[key] = e.target.value; save(); renderRadar(); });
  // Einstellungen
  const fSet = $("fSet");
  function openSettings() {
    for (const el of fSet.elements) { if (!el.name) continue; if (el.type === "checkbox") el.checked = !!S[el.name]; else el.value = S[el.name] ?? ""; }
    $("fWatch").innerHTML = Object.values(MARKETS).map((m) => `<span class="chip" data-w="${m.id}" aria-pressed="${S.watch.includes(m.id)}">${esc(m.name)}</span>`).join("");
    $("fRtf").innerHTML = CHART_TFS.filter((tf) => tf >= 300).map((tf) => `<span class="chip" data-rt="${tf}" aria-pressed="${S.radarTfs.includes(tf)}">${TF_LABEL[tf]}</span>`).join("");
    $("dlgSet").showModal();
  }
  $("fWatch").addEventListener("click", (e) => { const c = e.target.closest("[data-w]"); if (c) c.setAttribute("aria-pressed", String(c.getAttribute("aria-pressed") !== "true")); });
  $("fRtf").addEventListener("click", (e) => { const c = e.target.closest("[data-rt]"); if (c) c.setAttribute("aria-pressed", String(c.getAttribute("aria-pressed") !== "true")); });
  $("btnSettings").addEventListener("click", openSettings);
  $("dlgSet").addEventListener("close", () => {
    const rv = $("dlgSet").returnValue; if (rv !== "ok" && rv !== "reset") return;
    const before = JSON.stringify([S.source, S.twelveKey, S.watch, S.radarTfs]);
    if (rv === "reset") { const keep = { market: S.market, tf: S.tf, view: S.view, refs: S.refs, twelveKey: S.twelveKey, notify: S.notify, memMode: S.memMode }; S = Object.assign({}, DEF, keep); S.ind = Object.assign({}, DEF.ind); }
    else {
      for (const el of fSet.elements) { if (!el.name) continue; S[el.name] = el.type === "checkbox" ? el.checked : el.type === "number" ? +el.value : el.value.trim(); }
      const w = [...document.querySelectorAll("#fWatch [data-w]")].filter((c) => c.getAttribute("aria-pressed") === "true").map((c) => c.dataset.w);
      const t = [...document.querySelectorAll("#fRtf [data-rt]")].filter((c) => c.getAttribute("aria-pressed") === "true").map((c) => +c.dataset.rt);
      S.watch = w.length ? w : ["GOLD"]; S.radarTfs = t.length ? t : [3600];
    }
    save(); renderMarkets(); renderInd(); fillRadarFilters();
    const srcChanged = before !== JSON.stringify([S.source, S.twelveKey, S.watch, S.radarTfs]);
    if (srcChanged) { setupStream(); loadChart(); refreshTickers(); } else { firstRender = true; recompute(); }
    radarScan();
  });
  window.addEventListener("online", () => { logErr("Netz", "wieder online – verbinde neu"); if (stream) stream.kick(); poll(true); });
  window.addEventListener("offline", () => { logErr("Netz", "offline"); conn.lastError = "Gerät offline"; renderPill(); });
  document.addEventListener("visibilitychange", () => { if (!document.hidden) { document.title = "TOI Trading Intelligence"; poll(true); if (stream && conn.state !== "open") stream.kick(); } });

  // ═══════════════ Start ═══════════════
  window.__TOI_APP__ = {
    get bars() { return bars; }, get lastRun() { return lastRun; }, get provisional() { return provisional; }, get worker() { return !!worker; }, get acct() { return viewAcct(); },
    get radar() { return radarEntries(); }, get conn() { return conn; }, get valid() { return valid; }, get settings() { return S; },
    simTick(dp) { const l = bars[bars.length - 1]; if (!l) return; const c = l.close + dp; onLiveBar({ time: l.time, open: l.open, high: Math.max(l.high, c), low: Math.min(l.low, c), close: c, volume: l.volume + 1 }, false); },
    go, reload: loadChart, radarScan, get research() { return RESEARCH; }, get riskLog() { return riskLog; },
    get megamind() { return MMUI; }, get bots() { return BOTS; }, setArea, liveAnalysis, get drawings() { return overlay.dw; }, showPatternDialog, focusPattern,
    /** Bildschirmposition eines Kerzenindex/Preises (für Klick-Tests) */
    screenPoint(i, price) { const r = $("chartMain").getBoundingClientRect(), x = chart.timeScale().logicalToCoordinate(i), y = candles.priceToCoordinate(price); return x === null || y === null ? null : { x: r.left + x, y: r.top + y }; },
  };
  let MMUI = null, BOTS = null, HOME = null;
  try {
    MMUI = window.TOIMegamindUI.init({ D, TOI, PAT, MM, Learn, Risk, Lab, TF_LABEL, go, toast, esc, fmtT, eur, px, ago, nowS,
      research: () => RESEARCH, killSwitch: () => !!S.killSwitch, eurusd: () => EURUSD, costFor: (mk) => { const c = costFor(mk); return { spread: c.spread || 0, slippage: c.slippage || 0, commissionPct: c.commissionPct || 0, slipPct: c.commissionPct ? 0.02 : 0 }; },
      liveAnalysis, setDraw, analysisState: () => analysis, focusPattern, findPatternInChart, agentChanged: () => { if (S.mmDraw && curView === "chart") liveAnalysis(false); },
      server: () => (BOTS ? BOTS.aggregate() : null), go2: (v) => go(v), flow: () => flowData, flowErr: () => flowErr, loadFlow, market: () => S.market, serverUrl,
      chartSummary: () => {
        if (!lastRun || !lastClosedArr) return null;
        const r = lastRun.rows[lastRun.rows.length - 1], reg = Lab.regimes(lastClosedArr.slice(-400))[Math.min(399, lastClosedArr.length - 1)];
        return { title: `${M().name} ${TF_LABEL[S.tf]}`, trend: `Struktur ${r.structState === 1 ? "steigend (HH/HL)" : r.structState === -1 ? "fallend (LH/LL)" : "neutral"} · HTF ${r.htfActive ? (r.htfDir === 1 ? "steigend" : r.htfDir === -1 ? "fallend" : "neutral") : "n. v."} · ${r.grade}`, regime: (reg && reg.labels ? reg.labels.join(" + ") : "—") };
      } });
  } catch (e) { logErr("MEGAMIND", e); }
  try {
    BOTS = window.TOIBotsUI.init({ TF_LABEL, toast, esc, eur, px, ago, LWC, CANDLE, chartOpts, tz: TZ, bars: (m, tf, n) => (srcFor(m).id === "etoro" ? srcFor(m).history(tf) : D.binance(MARKETS[m]).history(tf, n)), area: () => S.area, openMicro: () => { if (MMUI) MMUI.tab("micro"); }, openSwing: () => { if (MMUI) MMUI.tab("swing"); }, serverChanged: () => { if (MMUI) { MMUI.renderFab(); MMUI.microChanged(); } if (curView === "radar") renderRadar(); if (curView === "dash" && HOME) HOME.render(); } });
  } catch (e) { logErr("Bots", e); }
  try {
    HOME = window.TOIHome.init({ LWC, esc, eur, px, ago, fmtT, area: () => S.area, bots: () => BOTS, mmState: () => (MMUI ? MMUI.state : null), killSwitch: () => !!S.killSwitch,
      symbol: (m) => (MARKETS[m] || {}).symbol || m, tz: () => TZ, curView: () => curView, renderTradeTab: () => renderDash() });
    let tab = "acct"; try { tab = localStorage.getItem("toi.homeTab") || "acct"; } catch (e) { /* leer */ }
    HOME.show(tab === "trade" ? "trade" : "acct");
  } catch (e) { logErr("Startseite", e); }
  // Seitenleiste: schmale Schiene oder breit (gespeichert)
  document.body.classList.toggle("navWide", !!S.navWide);
  $("navToggle").addEventListener("click", () => { S.navWide = !S.navWide; save(); document.body.classList.toggle("navWide", S.navWide); });
  // Chart: Ebenen hinter einem Knopf
  $("btnLayers").addEventListener("click", (e) => { e.stopPropagation(); const o = $("indChips").classList.toggle("open"); $("btnLayers").setAttribute("aria-expanded", String(o)); });
  document.addEventListener("click", (e) => { if (e.target.isConnected && !e.target.closest(".layersWrap")) { $("indChips").classList.remove("open"); $("btnLayers").setAttribute("aria-expanded", "false"); } });
  $("areaSw").dataset.area = S.area || "GOLD"; document.documentElement.dataset.area = S.area || "GOLD";
  if (areaOf(S.market) !== S.area) { S.area = areaOf(S.market); $("areaSw").dataset.area = S.area; }
  renderMarkets(); renderTfSeg(); renderInd(); fillRadarFilters(); updNotify();
  const h = (location.hash || "").slice(1); go(["dash", "radar", "chart", "konto", "stats", "data", "strat", "risk", "pat", "bots"].includes(h) ? h : curView);
  loadEurUsd(); refreshTickers(); loadResearch().then(() => { loadChart().then(() => radarScan()); if (curView === "strat") renderStrat(); });
  setInterval(tick1s, 1000);
  setInterval(radarScan, 60000);
  setInterval(refreshTickers, 120000);
  setInterval(() => loadServer(true), 120000);
})();
