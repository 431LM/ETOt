/*
 * data.js – Marktdaten-Schicht der TOI-Plattform (Browser: window.TOIData, Node: module.exports)
 *
 * Grundsätze: nur echte Datenquellen, keine erfundenen Kurse. Jede Quelle meldet Zeitstempel und
 * Zustand; veraltete Daten werden als solche erkannt. Genau EINE WebSocket-Verbindung für alle Streams.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIData = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  // ───────────── Märkte & Timeframes ─────────────
  const MARKETS = {
    GOLD: { id: "GOLD", name: "Gold (PAXG)", symbol: "PAXG/USDT", instrument: "Tokenisiertes Gold (PAX Gold) – NICHT identisch mit XAU/USD-Spot, Gold-Futures oder eToro „Gold (Non Expiry)“", binance: "PAXGUSDT", twelve: "XAU/USD", goldHours: true, kind: "Gold-Token",
      note: "PAX Gold – 1 Token = 1 Feinunze, Proxy für XAUUSD" },
    XAUT: { id: "XAUT", name: "Gold (XAUT)", symbol: "XAUT/USDT", instrument: "Tokenisiertes Gold (Tether Gold) – NICHT identisch mit XAU/USD-Spot", binance: "XAUTUSDT", twelve: null, goldHours: true, kind: "Gold-Token",
      note: "Tether Gold – zweiter Gold-Token, dient auch zur Gegenprüfung" },
    BTC: { id: "BTC", name: "Bitcoin", symbol: "BTC/USDT", binance: "BTCUSDT", twelve: null, goldHours: false, kind: "Krypto", note: "24/7-Markt" },
    ETH: { id: "ETH", name: "Ethereum", symbol: "ETH/USDT", binance: "ETHUSDT", twelve: null, goldHours: false, kind: "Krypto", note: "24/7-Markt" },
    // Weitere Märkte (Vorgabe 13.12.): Kurse nur von eToro über den TOI-Server (Instrument per eToro-Symbol)
    EURUSD: { id: "EURUSD", name: "EUR/USD", symbol: "EUR/USD", etoro: "EURUSD", binance: null, twelve: null, goldHours: false, kind: "Forex", note: "eToro EUR/USD, Forex 24/5" },
    OIL: { id: "OIL", name: "Öl", symbol: "Oil (Non Expiry)", etoro: "OIL", binance: null, twelve: null, goldHours: false, kind: "Rohstoff", note: "eToro Oil (Non Expiry)" },
    NSDQ100: { id: "NSDQ100", name: "NASDAQ 100", symbol: "NASDAQ100 (Non Expiry)", etoro: "NSDQ100", binance: null, twelve: null, goldHours: false, kind: "Index", note: "eToro NASDAQ100 Index (Non Expiry)" },
    NVDA: { id: "NVDA", name: "NVIDIA", symbol: "NVDA", etoro: "NVDA", binance: null, twelve: null, goldHours: false, kind: "Aktie", session: "us", note: "eToro NVIDIA (CFD), US-Börsenzeiten" },
    TSLA: { id: "TSLA", name: "Tesla", symbol: "TSLA", etoro: "TSLA", binance: null, twelve: null, goldHours: false, kind: "Aktie", session: "us", note: "eToro Tesla (CFD), US-Börsenzeiten" },
    AAPL: { id: "AAPL", name: "Apple", symbol: "AAPL", etoro: "AAPL", binance: null, twelve: null, goldHours: false, kind: "Aktie", session: "us", note: "eToro Apple (CFD), US-Börsenzeiten" },
  };
  const TFS = [60, 300, 900, 1800, 3600, 14400, 86400, 604800];
  const TF_LABEL = { 60: "1m", 300: "5m", 900: "15m", 1800: "30m", 3600: "1h", 14400: "4h", 86400: "1D", 604800: "1W" };
  const BIN_IV = { 60: "1m", 300: "5m", 900: "15m", 1800: "30m", 3600: "1h", 14400: "4h", 86400: "1d", 604800: "1w" };
  const TW_IV = { 60: "1min", 300: "5min", 900: "15min", 1800: "30min", 3600: "1h", 14400: "4h", 86400: "1day", 604800: "1week" };
  const HISTORY_BARS = { 60: 7500, 300: 3500, 900: 6000, 1800: 4000, 3600: 4000, 14400: 3000, 86400: 2500, 604800: 600 };
  const REST = "https://data-api.binance.vision/api/v3";
  const WS = "wss://data-stream.binance.vision/stream?streams=";

  // ───────────── HTTP mit Timeout + Retry ─────────────
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const backoffDelay = (attempt, base = 1000, max = 30000) => Math.min(max, base * Math.pow(2, attempt));
  async function fetchJSON(url, o) {
    o = Object.assign({ timeoutMs: 15000, retries: 2, fetchImpl: typeof fetch !== "undefined" ? (...a) => fetch(...a) : null }, o || {}); // gebunden aufrufen (sonst „Illegal invocation“ im Browser)
    let err;
    for (let a = 0; a <= o.retries; a++) {
      const ctl = typeof AbortController !== "undefined" ? new AbortController() : null;
      const to = ctl ? setTimeout(() => ctl.abort(), o.timeoutMs) : null;
      try {
        const r = await o.fetchImpl(url, { cache: "no-store", signal: ctl ? ctl.signal : undefined });
        if (!r.ok) { const e = new Error(`HTTP ${r.status}`); e.status = r.status; throw e; }
        return await r.json();
      } catch (e) {
        err = e.name === "AbortError" ? new Error(`Zeitüberschreitung nach ${o.timeoutMs / 1000} s`) : e;
        if (e.status && e.status >= 400 && e.status < 500 && e.status !== 429) break; // Client-Fehler nicht wiederholen
        if (a < o.retries) await sleep(backoffDelay(a, 600));
      } finally { if (to) clearTimeout(to); }
    }
    throw err;
  }

  const parseKlines = (d) => d.map((k) => ({ time: Math.floor(k[0] / 1000), open: +k[1], high: +k[2], low: +k[3], close: +k[4], volume: +k[5], tbv: +k[9] }));

  // ───────────── Validierung ─────────────
  /**
   * Prüft Kerzen auf Plausibilität und Lücken.
   * sessionFn(t, tf) → true, wenn zu diesem Zeitpunkt eine Kerze erwartet wird (z. B. Gold-Handelszeiten).
   */
  function validateBars(bars, tf, sessionFn) {
    const rep = { count: bars.length, invalid: 0, duplicates: 0, outOfOrder: 0, missing: 0, gaps: [], firstTime: bars.length ? bars[0].time : null, lastTime: bars.length ? bars[bars.length - 1].time : null };
    const okNum = (x) => typeof x === "number" && Number.isFinite(x);
    for (let i = 0; i < bars.length; i++) {
      const b = bars[i];
      if (![b.open, b.high, b.low, b.close].every(okNum) || b.low <= 0 || b.high < Math.max(b.open, b.close) - 1e-9 || b.low > Math.min(b.open, b.close) + 1e-9 || (b.volume !== undefined && okNum(b.volume) && b.volume < 0)) rep.invalid++;
      if (i === 0) continue;
      const dt = b.time - bars[i - 1].time;
      if (dt === 0) rep.duplicates++;
      else if (dt < 0) rep.outOfOrder++;
      else if (dt > tf) {
        let miss = 0, steps = 0;
        for (let t = bars[i - 1].time + tf; t < b.time && steps < 20000; t += tf, steps++) if (!sessionFn || sessionFn(t, tf)) miss++;
        if (miss) { rep.missing += miss; if (rep.gaps.length < 20) rep.gaps.push({ from: bars[i - 1].time, to: b.time, bars: miss }); }
      }
    }
    rep.ok = rep.invalid === 0 && rep.duplicates === 0 && rep.outOfOrder === 0;
    rep.quality = bars.length ? Math.max(0, 100 - (rep.invalid + rep.duplicates + rep.outOfOrder) * 10 - rep.missing / Math.max(1, bars.length) * 100) : 0;
    return rep;
  }
  /** Entfernt Duplikate/ungeordnete Kerzen (letzte Version gewinnt) und sortiert. */
  function cleanBars(bars) {
    const m = new Map(); for (const b of bars) m.set(b.time, b);
    return [...m.values()].sort((a, b) => a.time - b.time);
  }

  /**
   * Aktualität der Daten. Ein ruhiger Markt sendet evtl. lange keinen Tick – darum zählt auch eine
   * erfolgreiche REST-Bestätigung. Nie wird „live“ gemeldet, wenn beides alt ist.
   */
  function freshness(o) {
    if (o.marketOpen === false) return { status: "closed", label: "Markt geschlossen", ageS: null };
    const ages = [o.lastTickMs, o.lastRestMs].filter((x) => x).map((x) => (o.now - x) / 1000);
    if (!ages.length) return { status: "none", label: "keine Daten", ageS: null };
    const age = Math.min(...ages);
    if (age <= (o.liveS || 20)) return { status: "live", label: o.lastTickMs && (o.now - o.lastTickMs) / 1000 <= (o.liveS || 20) ? "live" : "aktuell (REST)", ageS: age };
    if (age <= (o.delayedS || 90)) return { status: "delayed", label: "verzögert", ageS: age };
    return { status: "stale", label: "veraltet", ageS: age };
  }

  /**
   * Verbindlicher Datenstatus (Priorität von oben nach unten):
   *  OFFLINE     Gerät offline oder seit > 5 min keine erfolgreiche Antwort und kein Tick
   *  INVALID     Kerzenprüfung: ungültige OHLC, Duplikate, falsche Reihenfolge oder > 2 % fehlende Kerzen
   *  RECOVERING  Verbindung wird gerade neu aufgebaut
   *  STALE       letzte Daten älter als 90 s (bei offenem Markt)
   *  DELAYED     letzte Daten 20–90 s alt
   *  LIVE        Tick oder REST-Bestätigung < 20 s
   * Zusätzlich: marketClosed (Gold-Handelszeiten) – dann keine Signale, Status bleibt sichtbar.
   */
  function dataStatus(o) {
    const reasons = [];
    const f = freshness({ now: o.now, lastTickMs: o.lastTickMs, lastRestMs: o.lastRestMs, marketOpen: true });
    const v = o.validation;
    let status;
    if (o.online === false || (f.status === "none" && o.lastError) || (f.ageS !== null && f.ageS > 300 && o.lastError)) { status = "OFFLINE"; reasons.push(o.online === false ? "Gerät offline" : `keine Daten: ${o.lastError || "Provider antwortet nicht"}`); }
    else if (v && (v.invalid > 0 || v.duplicates > 0 || v.outOfOrder > 0 || (v.count > 0 && v.missing / v.count > 0.02))) { status = "INVALID"; reasons.push(`Kerzenprüfung: ${v.invalid} ungültig, ${v.duplicates} doppelt, ${v.outOfOrder} ungeordnet, ${v.missing} fehlend`); }
    else if (o.streamState === "reconnecting" || o.streamState === "connecting" || o.streamState === "stale") { status = "RECOVERING"; reasons.push("Verbindung wird neu aufgebaut"); }
    else if (f.status === "stale" || f.status === "none") { status = "STALE"; reasons.push(f.ageS !== null ? `letzte Daten vor ${Math.round(f.ageS)} s` : "noch keine Daten"); }
    else if (f.status === "delayed") { status = "DELAYED"; reasons.push(`letzte Daten vor ${Math.round(f.ageS)} s`); }
    else status = "LIVE";
    return { status, reasons, ageS: f.ageS, source: f.label, marketClosed: o.marketOpen === false };
  }
  /** Dürfen auf Basis dieses Status Signale entstehen? DELAYED nur ab 5-Minuten-Kerzen. */
  function signalsAllowed(ds, tf) {
    if (ds.marketClosed) return { ok: false, reason: "Markt geschlossen" };
    if (ds.status === "LIVE") return { ok: true };
    if (ds.status === "DELAYED" && tf >= 300) return { ok: true, note: "verzögerte Daten – für diesen Timeframe noch zulässig" };
    return { ok: false, reason: `Datenstatus ${ds.status}: ${ds.reasons.join(", ")}` };
  }

  // ───────────── EINE WebSocket-Verbindung für alle Streams ─────────────
  /**
   * StreamClient: verbindet genau einen kombinierten Binance-Stream, verbindet bei Abbruch mit Backoff neu
   * und erzwingt einen Neuaufbau, wenn länger als staleMs keine Nachricht kam (Watchdog).
   */
  function StreamClient(o) {
    this.o = Object.assign({ WebSocketImpl: typeof WebSocket !== "undefined" ? WebSocket : null, staleMs: 90000, now: () => Date.now(), setTimer: (f, ms) => setTimeout(f, ms), clearTimer: (t) => clearTimeout(t) }, o || {});
    this.ws = null; this.streams = []; this.attempt = 0; this.state = "idle"; this.lastMsg = 0; this.reconnects = 0; this.timer = null; this.dog = null; this.gen = 0;
  }
  StreamClient.prototype._emitState = function (s, info) { this.state = s; if (this.o.onState) this.o.onState(s, info || {}); };
  StreamClient.prototype.connect = function (streams) {
    this.streams = streams.slice(); this.attempt = 0; this._open();
  };
  StreamClient.prototype._open = function () {
    this._closeSocket();
    if (!this.streams.length || !this.o.WebSocketImpl) { this._emitState("off"); return; }
    const gen = ++this.gen;
    let ws;
    try { ws = new this.o.WebSocketImpl(WS + this.streams.join("/")); } catch (e) { this._schedule(); return; }
    this.ws = ws; this._emitState("connecting");
    ws.onopen = () => { if (gen !== this.gen) return; this.attempt = 0; this.lastMsg = this.o.now(); this._emitState("open"); this._watch(); };
    ws.onmessage = (ev) => {
      if (gen !== this.gen) return;
      this.lastMsg = this.o.now();
      let m; try { m = JSON.parse(ev.data); } catch (e) { return; }
      if (this.o.onMessage) this.o.onMessage(m.stream, m.data);
    };
    ws.onclose = () => { if (gen !== this.gen) return; this._emitState("closed"); this._schedule(); };
    ws.onerror = () => { try { ws.close(); } catch (e) { /* */ } };
  };
  StreamClient.prototype._schedule = function () {
    if (this.timer) this.o.clearTimer(this.timer);
    const d = backoffDelay(this.attempt++);
    this.reconnects++;
    this._emitState("reconnecting", { inMs: d });
    this.timer = this.o.setTimer(() => { this.timer = null; this._open(); }, d);
  };
  StreamClient.prototype._watch = function () {
    if (this.dog) this.o.clearTimer(this.dog);
    this.dog = this.o.setTimer(() => {
      if (this.state === "open" && this.o.now() - this.lastMsg > this.o.staleMs) { this._emitState("stale"); this._open(); }
      else if (this.state === "open") this._watch();
    }, Math.min(this.o.staleMs, 15000));
  };
  StreamClient.prototype._closeSocket = function () {
    if (this.dog) { this.o.clearTimer(this.dog); this.dog = null; }
    if (this.ws) { const w = this.ws; this.ws = null; this.gen++; try { w.onclose = w.onmessage = w.onerror = w.onopen = null; w.close(); } catch (e) { /* */ } }
  };
  /**
   * Abos ändern, OHNE die Verbindung neu aufzubauen (Binance SUBSCRIBE/UNSUBSCRIBE).
   * Ist keine Verbindung offen, wird regulär verbunden.
   */
  StreamClient.prototype.update = function (streams) {
    const ws = this.ws;
    if (!ws || this.state !== "open" || (typeof ws.readyState === "number" && ws.readyState !== 1)) { this.connect(streams); return "connect"; }
    const add = streams.filter((x) => !this.streams.includes(x)), del = this.streams.filter((x) => !streams.includes(x));
    this.msgId = (this.msgId || 0) + 1;
    if (del.length) ws.send(JSON.stringify({ method: "UNSUBSCRIBE", params: del, id: this.msgId++ }));
    if (add.length) ws.send(JSON.stringify({ method: "SUBSCRIBE", params: add, id: this.msgId++ }));
    this.streams = streams.slice();
    return add.length || del.length ? "update" : "same";
  };
  /** Sofort neu verbinden (z. B. Netz wieder da, App wieder sichtbar). */
  StreamClient.prototype.kick = function () { if (this.streams.length) { this.attempt = 0; this._open(); } };
  StreamClient.prototype.close = function () { if (this.timer) this.o.clearTimer(this.timer); this.timer = null; this.streams = []; this._closeSocket(); this._emitState("off"); };

  // Nachrichten zerlegen
  function parseStreamMsg(stream, d) {
    if (!d) return null;
    if (d.e === "kline") return { type: "kline", symbol: d.s, iv: d.k.i, eventMs: d.E, closed: !!d.k.x,
      bar: { time: Math.floor(d.k.t / 1000), open: +d.k.o, high: +d.k.h, low: +d.k.l, close: +d.k.c, volume: +d.k.v } };
    if (d.e === "24hrMiniTicker") return { type: "ticker", symbol: d.s, eventMs: d.E, last: +d.c, open: +d.o, high: +d.h, low: +d.l, volume: +d.v, quoteVolume: +d.q };
    return null;
  }

  // ───────────── Quellen ─────────────
  function binance(market) {
    const sym = market.binance;
    return {
      id: "binance", label: `${market.symbol} · Binance-Marktdaten`, live: true, pollMs: 30000,
      async range(tf, limit, endMs) {
        const d = await fetchJSON(`${REST}/klines?symbol=${sym}&interval=${BIN_IV[tf]}&limit=${limit}` + (endMs ? `&endTime=${endMs}` : ""));
        return parseKlines(d);
      },
      async history(tf, need) {
        need = need || HISTORY_BARS[tf]; let out = []; let end = null;
        while (out.length < need) {
          const chunk = await this.range(tf, 1000, end);
          if (!chunk.length) break;
          out = chunk.concat(out.filter((b) => b.time > chunk[chunk.length - 1].time));
          end = chunk[0].time * 1000 - 1;
          if (chunk.length < 1000) break;
        }
        return cleanBars(out);
      },
      async latest(tf) { return this.range(tf, 5, null); },
      async ticker() {
        const d = await fetchJSON(`${REST}/ticker/24hr?symbol=${sym}`);
        return { last: +d.lastPrice, open: +d.openPrice, high: +d.highPrice, low: +d.lowPrice, change: +d.priceChange, changePct: +d.priceChangePercent, quoteVolume: +d.quoteVolume, closeMs: d.closeTime };
      },
      streams(tf) { const s = sym.toLowerCase(); return [`${s}@kline_${BIN_IV[tf]}`, `${s}@miniTicker`]; },
    };
  }
  function twelve(market, key) {
    return {
      id: "twelve", label: `${market.twelve} · Twelve Data`, live: false, pollMs: 120000,
      async fetchN(tf, n) {
        if (!key) throw new Error("Kein Twelve-Data-Schlüssel (Einstellungen)");
        const d = await fetchJSON(`https://api.twelvedata.com/time_series?symbol=${encodeURIComponent(market.twelve)}&interval=${TW_IV[tf]}&outputsize=${n}&timezone=UTC&order=asc&apikey=${encodeURIComponent(key)}`, { retries: 1 });
        if (d.status !== "ok" || !Array.isArray(d.values)) throw new Error("Twelve Data: " + (d.message || "unbekannter Fehler"));
        return cleanBars(d.values.map((v) => ({ time: Math.floor(Date.parse(v.datetime.replace(" ", "T") + "Z") / 1000), open: +v.open, high: +v.high, low: +v.low, close: +v.close, volume: v.volume !== undefined ? +v.volume : NaN })));
      },
      async history(tf) { return this.fetchN(tf, 5000); },
      async latest(tf) { return this.fetchN(tf, 5); },
      async ticker() { return null; },
      streams() { return []; },
    };
  }

  return { MARKETS, TFS, TF_LABEL, BIN_IV, TW_IV, HISTORY_BARS, fetchJSON, backoffDelay, parseKlines, validateBars, cleanBars, freshness, dataStatus, signalsAllowed,
    StreamClient, parseStreamMsg, binance, twelve };
});
