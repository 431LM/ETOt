/*
 * toi-engine.js – TOI-Signal-Engine (JavaScript-Port von src/TOI.pine bzw. tests/toi_model.py)
 *
 * Reine Berechnungslogik ohne DOM. Läuft im Browser (window.TOI) und in Node (module.exports).
 * Jede Bar wird ausschließlich mit Daten bis einschließlich dieser Bar berechnet (kausal).
 * Signale werden nur auf übergebenen Bars berechnet – die App übergibt nur GESCHLOSSENE Kerzen
 * (entspricht Pine-Modus "Bestätigt"); die laufende Kerze wird separat als "vorläufig" bewertet.
 *
 * Bar-Format: { time: Unix-Sekunden UTC, open, high, low, close, volume }
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOI = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  const NA = NaN;
  const na = (x) => x === null || x === undefined || Number.isNaN(x);

  // ───────────────────────────── Parameter (Defaults = Pine "Auto"-Profil 1m) ─────────────
  const DEFAULTS = Object.freeze({
    emaFast: 9, emaMid: 20, emaSlow: 50, emaTrend: 200,
    rsiLen: 14, rsiOB: 70, rsiOS: 30,
    macdFast: 12, macdSlow: 26, macdSig: 9,
    atrLen: 14, useVola: true, atrBaseLen: 100, atrMin: 0.6, atrMax: 2.8, extAtr: 2.5,
    slAtr: 1.5, slBufAtr: 0.2, slMinAtr: 0.75, slMaxAtr: 3.0, tp1R: 1.0, tp2R: 2.0, tp3R: 3.0, tp4R: 4.0,
    strongScore: 80, strongMinRoomR: 1.5, strongNeedHtf: true, trigRetest: false, retestBars: 12, retestTolAtr: 0.3,
    volLen: 20, relVolThr: 1.3, volValidPct: 90,
    swingL: 8, swingR: 4, cooldown: 10,
    zoneWidth: 0.6, maxZones: 4, breakAtr: 0.25, flipZones: true, minRoom: 1.0,
    threshold: 60, minEdge: 20, trigPb: true, pbLookback: 3, trigBos: true, trigMacd: true,
    wStack: 20, wTrend: 10, wStruct: 15, wHtf: 10, wRsi: 10, wMacd: 10, wVwap: 10, wVol: 5, wRoom: 10,
    evalBars: 60,
    useHtf: true, htfSec: 900, htfFast: 50, htfSlow: 200, htfOffset: 0,
    usePatterns: false, wPattern: 10, trigPattern: true, patternLookback: 3, dbTolAtr: 0.5,
    goldHours: false,
    projReg: 20, projBars: 30, projDamp: 0.93, driftCap: 0.35, projCone: 1.0, projSR: true, projSRk: 0.35,
  });

  /** Auto-Profil wie in Pine: 1m → Swing 8/4, Cooldown 10, HTF 15m · 5m → 5/3, 4, HTF 60m */
  function profileFor(tfSec, overrides) {
    const p = Object.assign({}, DEFAULTS);
    const WEEK_OFFSET = 4 * 86400; // Wochenkerzen beginnen Montag 00:00 UTC (1970-01-05)
    if (tfSec === 300) Object.assign(p, { swingL: 5, swingR: 3, cooldown: 4, htfSec: 3600 });
    else if (tfSec === 900) Object.assign(p, { swingL: 5, swingR: 3, cooldown: 3, htfSec: 14400, evalBars: 48 });
    else if (tfSec === 3600) Object.assign(p, { swingL: 5, swingR: 3, cooldown: 3, htfSec: 14400, evalBars: 48 });
    else if (tfSec === 14400) Object.assign(p, { swingL: 4, swingR: 2, cooldown: 2, htfSec: 86400, evalBars: 30 });
    else if (tfSec === 1800) Object.assign(p, { swingL: 5, swingR: 3, cooldown: 3, htfSec: 14400, evalBars: 48 });
    else if (tfSec === 604800) Object.assign(p, { swingL: 3, swingR: 2, cooldown: 1, htfSec: 2419200, htfOffset: WEEK_OFFSET, htfFast: 6, htfSlow: 12, evalBars: 12 });
    else if (tfSec === 86400) Object.assign(p, { swingL: 3, swingR: 2, cooldown: 2, htfSec: 604800, htfOffset: WEEK_OFFSET, htfFast: 10, htfSlow: 40, evalBars: 20 });
    else if (tfSec === 60) Object.assign(p, { swingL: 8, swingR: 4, cooldown: 10, htfSec: 900 });
    return Object.assign(p, overrides || {});
  }

  // ───────────────────────────── Serien-Primitive (Pine-Semantik) ─────────────────────────
  function sma(src, n) {
    const out = new Array(src.length).fill(NA);
    for (let i = n - 1; i < src.length; i++) {
      let s = 0, bad = false;
      for (let j = i + 1 - n; j <= i; j++) { if (na(src[j])) { bad = true; break; } s += src[j]; }
      out[i] = bad ? NA : s / n;
    }
    return out;
  }
  function maSeeded(src, n, alpha) {
    const seed = sma(src, n), out = new Array(src.length);
    let prev = NA;
    for (let i = 0; i < src.length; i++) {
      const cur = na(prev) ? seed[i] : (na(src[i]) ? prev : alpha * src[i] + (1 - alpha) * prev);
      out[i] = cur; prev = cur;
    }
    return out;
  }
  const ema = (src, n) => maSeeded(src, n, 2 / (n + 1));
  const rma = (src, n) => maSeeded(src, n, 1 / n);
  function rsi(src, n) {
    const up = [NA], dn = [NA];
    for (let i = 1; i < src.length; i++) { const ch = src[i] - src[i - 1]; up.push(Math.max(ch, 0)); dn.push(-Math.min(ch, 0)); }
    const u = rma(up, n), d = rma(dn, n);
    return u.map((a, i) => { const b = d[i]; if (na(a) || na(b)) return NA; if (b === 0) return 100; if (a === 0) return 0; return 100 - 100 / (1 + a / b); });
  }
  function atr(bars, n) {
    const tr = bars.map((b, i) => i === 0 ? b.high - b.low : Math.max(b.high - b.low, Math.abs(b.high - bars[i - 1].close), Math.abs(b.low - bars[i - 1].close)));
    return rma(tr, n);
  }
  function linreg(src, n, offset) {
    const out = new Array(src.length).fill(NA), xm = (n - 1) / 2;
    let sxx = 0; for (let x = 0; x < n; x++) sxx += (x - xm) * (x - xm);
    for (let i = n - 1; i < src.length; i++) {
      let ym = 0; for (let j = 0; j < n; j++) ym += src[i + 1 - n + j]; ym /= n;
      let sxy = 0; for (let j = 0; j < n; j++) sxy += (j - xm) * (src[i + 1 - n + j] - ym);
      const slope = sxy / sxx; out[i] = ym - slope * xm + slope * (n - 1 - offset);
    }
    return out;
  }
  function rollingSum(src, n) {
    const out = new Array(src.length).fill(NA);
    for (let i = n - 1; i < src.length; i++) { let s = 0; for (let j = i + 1 - n; j <= i; j++) s += src[j]; out[i] = s; }
    return out;
  }
  /** Wert am Bestätigungsbar i für Kandidat c = i - right. Links strikt, rechts >= / <=. */
  function pivot(src, left, right, high) {
    const out = new Array(src.length).fill(NA);
    for (let i = 0; i < src.length; i++) {
      const c = i - right; if (c - left < 0) continue;
      const v = src[c]; let ok = true;
      for (let j = c - left; j < c && ok; j++) ok = high ? v > src[j] : v < src[j];
      for (let j = c + 1; j <= i && ok; j++) ok = high ? v >= src[j] : v <= src[j];
      if (ok) out[i] = v;
    }
    return out;
  }
  function vwapDaily(bars) {
    const out = []; let cpv = 0, cv = 0, day = null;
    for (const b of bars) {
      const d = Math.floor(b.time / 86400);
      if (d !== day) { day = d; cpv = 0; cv = 0; }
      const v = na(b.volume) ? 0 : b.volume;
      cpv += (b.high + b.low + b.close) / 3 * v; cv += v;
      out.push(cv > 0 ? cpv / cv : NA);
    }
    return out;
  }
  const crossover = (a, b, a1, b1) => !(na(a) || na(b) || na(a1) || na(b1)) && a > b && a1 <= b1;
  const crossunder = (a, b, a1, b1) => !(na(a) || na(b) || na(a1) || na(b1)) && a < b && a1 >= b1;

  /**
   * HTF-Richtung ohne Lookahead (entspricht Pine request.security(f()[1], lookahead_on)):
   * Jede Bar erhält die Richtung der zuletzt ABGESCHLOSSENEN HTF-Kerze. Eine HTF-Kerze gilt als
   * abgeschlossen, sobald eine Bar einer späteren HTF-Periode existiert.
   */
  function htfDirection(bars, htfSec, fastLen, slowLen, offset) {
    const buckets = []; // {key, close}
    const bucketIdx = new Array(bars.length);
    for (let i = 0; i < bars.length; i++) {
      const key = Math.floor((bars[i].time - (offset || 0)) / htfSec);
      if (!buckets.length || buckets[buckets.length - 1].key !== key) buckets.push({ key, close: bars[i].close });
      else buckets[buckets.length - 1].close = bars[i].close;
      bucketIdx[i] = buckets.length - 1;
    }
    const closes = buckets.map((b) => b.close);
    const e1 = ema(closes, fastLen), e2 = ema(closes, slowLen);
    const dir = closes.map((c, k) => (na(e1[k]) || na(e2[k])) ? NA : (c > e1[k] && e1[k] > e2[k] ? 1 : c < e1[k] && e1[k] < e2[k] ? -1 : 0));
    return bars.map((_, i) => { const k = bucketIdx[i] - 1; return k >= 0 ? dir[k] : NA; });
  }

  /**
   * Gold-Handelszeiten (XAUUSD/eToro, konservativ in UTC): geschlossen Freitag ab 21:00 bis Sonntag 23:00
   * sowie täglich 21:00–23:00 (Tagespause 17–18 Uhr New York, deckt Sommer- und Winterzeit ab).
   */
  function goldOpen(t) {
    const d = new Date(t * 1000), wd = d.getUTCDay(), h = d.getUTCHours();
    if (wd === 6) return false;
    if (wd === 5 && h >= 21) return false;
    if (wd === 0 && h < 23) return false;
    return !(h >= 21 && h < 23);
  }

  // ───────────────────────────── Kerzenmuster (nur bestätigte Kerzen, symmetrisch Long/Short) ──
  const BULL_PATTERNS = ["Bullish Engulfing", "Hammer", "Morning Star", "Three White Soldiers", "Doppelboden"];
  const BEAR_PATTERNS = ["Bearish Engulfing", "Shooting Star", "Evening Star", "Three Black Crows", "Doppeltop"];
  const REVERSAL_BULL = ["Bullish Engulfing", "Hammer", "Morning Star"];
  const REVERSAL_BEAR = ["Bearish Engulfing", "Shooting Star", "Evening Star"];
  /** Klassische Kerzenmuster je Bar; Mindestgröße relativ zur ATR filtert Mikro-Kerzen. */
  function candlePatterns(bars, atrArr) {
    return bars.map((b, i) => {
      const bull = [], bear = [], neutral = [];
      const A = atrArr[i];
      if (na(A) || A <= 0) return { bull, bear, neutral };
      const body = (x) => Math.abs(x.close - x.open), rng = (x) => x.high - x.low;
      const up = (x) => x.close > x.open, dn = (x) => x.close < x.open;
      const upper = (x) => x.high - Math.max(x.open, x.close), lower = (x) => Math.min(x.open, x.close) - x.low;
      const p1 = bars[i - 1], p2 = bars[i - 2];
      // Engulfing
      if (p1 && dn(p1) && up(b) && b.open <= p1.close && b.close >= p1.open && body(b) > body(p1) && body(b) >= 0.3 * A) bull.push("Bullish Engulfing");
      if (p1 && up(p1) && dn(b) && b.open >= p1.close && b.close <= p1.open && body(b) > body(p1) && body(b) >= 0.3 * A) bear.push("Bearish Engulfing");
      // Hammer / Shooting Star am lokalen Tief/Hoch der letzten 5 Kerzen
      if (i >= 4 && rng(b) >= 0.5 * A) {
        let lowest = true, highest = true;
        for (let j = i - 4; j < i; j++) { if (bars[j].low < b.low) lowest = false; if (bars[j].high > b.high) highest = false; }
        if (lowest && lower(b) >= 2 * body(b) && upper(b) <= 0.25 * rng(b)) bull.push("Hammer");
        if (highest && upper(b) >= 2 * body(b) && lower(b) <= 0.25 * rng(b)) bear.push("Shooting Star");
      }
      // Morning / Evening Star
      if (p2 && dn(p2) && body(p2) >= 0.5 * A && body(p1) <= 0.3 * body(p2) && up(b) && b.close > (p2.open + p2.close) / 2) bull.push("Morning Star");
      if (p2 && up(p2) && body(p2) >= 0.5 * A && body(p1) <= 0.3 * body(p2) && dn(b) && b.close < (p2.open + p2.close) / 2) bear.push("Evening Star");
      // Three White Soldiers / Three Black Crows
      if (p2 && [p2, p1, b].every((x) => up(x) && body(x) >= 0.4 * A) && p1.close > p2.close && b.close > p1.close && p1.open >= p2.open && b.open >= p1.open) bull.push("Three White Soldiers");
      if (p2 && [p2, p1, b].every((x) => dn(x) && body(x) >= 0.4 * A) && p1.close < p2.close && b.close < p1.close && p1.open <= p2.open && b.open <= p1.open) bear.push("Three Black Crows");
      // neutral (nur Info)
      if (rng(b) >= 0.3 * A && body(b) <= 0.1 * rng(b)) neutral.push("Doji");
      if (p1 && b.high < p1.high && b.low > p1.low) neutral.push("Inside Bar");
      return { bull, bear, neutral };
    });
  }

  /** Gehört eine Kerze [t, t+tf) zur Gold-Handelszeit? Tageskerzen: Mittag zählt (Sa/So fallen weg). */
  function sessionBar(t, tf) {
    if (tf >= 86400) return goldOpen(t + 12 * 3600);
    if (tf <= 3600) return goldOpen(t);
    for (let x = t; x < t + tf; x += 1800) if (goldOpen(x)) return true;
    return false;
  }

  // ───────────────────────────── Zonen ────────────────────────────────────────────────────
  function addZone(zones, top, bottom, left, maxN) {
    let merged = false;
    for (const z of zones) {
      if (!merged && top >= z.bottom && bottom <= z.top) {
        z.top = (z.top + top) / 2; z.bottom = (z.bottom + bottom) / 2; z.touches += 1; merged = true;
      }
    }
    if (!merged) zones.push({ top, bottom, left, touches: 1 });
    while (zones.length > maxN) zones.shift();
    return merged;
  }
  function breakZones(zones, opposite, isRes, close, buf, flip, maxN, leftTime) {
    let broken = 0;
    for (let i = zones.length - 1; i >= 0; i--) {
      const z = zones[i];
      if (isRes ? close > z.top + buf : close < z.bottom - buf) {
        zones.splice(i, 1); broken++;
        if (flip) { opposite.push({ top: z.top, bottom: z.bottom, left: leftTime, touches: 1 }); while (opposite.length > maxN) opposite.shift(); }
      }
    }
    return broken;
  }
  function nearestRes(zones, price) {
    let bot = NA, top = NA;
    for (const z of zones) if (z.top >= price && (na(bot) || z.bottom < bot)) { bot = z.bottom; top = z.top; }
    return [bot, top];
  }
  function nearestSup(zones, price) {
    let top = NA, bot = NA;
    for (const z of zones) if (z.bottom <= price && (na(top) || z.top > top)) { top = z.top; bot = z.bottom; }
    return [top, bot];
  }
  function evalTrade(d, sl, tp1, low, high) {
    const hitSL = d === 1 ? low <= sl : high >= sl;
    const hitTP = d === 1 ? high >= tp1 : low <= tp1;
    return hitSL ? "loss" : hitTP ? "win" : "open";
  }

  // ───────────────────────────── Projektion ───────────────────────────────────────────────
  function softCap(v, lvl, d, k) {
    if (d === 1 && v > lvl) return lvl + (v - lvl) * k;
    if (d === -1 && v < lvl) return lvl - (lvl - v) * k;
    return v;
  }
  function project(p0, a, slope, p, resBot, supTop) {
    const s = Math.max(-p.driftCap * a, Math.min(p.driftCap * a, slope));
    const base = [p0], up = [p0], dn = [p0];
    let cum = 0;
    for (let k = 1; k <= p.projBars; k++) {
      cum += s * Math.pow(p.projDamp, k);
      const b = p0 + cum, w = a * p.projCone * Math.sqrt(k);
      let u = b + w, d = b - w;
      if (p.projSR && !na(resBot) && resBot > p0) u = Math.max(b, softCap(u, resBot, 1, p.projSRk));
      if (p.projSR && !na(supTop) && supTop < p0) d = Math.min(b, softCap(d, supTop, -1, p.projSRk));
      base.push(b); up.push(u); dn.push(d);
    }
    return { base, up, dn };
  }
  function scenarioWeights(scoreL, scoreS) {
    const wU = Math.max(scoreL, 0), wD = Math.max(scoreS, 0), wN = 50, t = wU + wD + wN;
    return { bull: wU / t * 100, bear: wD / t * 100, base: wN / t * 100 };
  }

  // ───────────────────────────── Engine ───────────────────────────────────────────────────
  /**
   * @param {Array} bars  geschlossene Kerzen, aufsteigend nach Zeit
   * @param {Object} p    Parameter (profileFor / DEFAULTS)
   * @returns {{rows: Array, series: Object, zones: {res: Array, sup: Array}, trades: Array}}
   */
  function run(bars, p) {
    p = Object.assign({}, DEFAULTS, p || {});
    const n = bars.length;
    const o = bars.map((b) => b.open), h = bars.map((b) => b.high), lo = bars.map((b) => b.low);
    const c = bars.map((b) => b.close), v = bars.map((b) => b.volume);
    const eFast = ema(c, p.emaFast), eMid = ema(c, p.emaMid), eSlow = ema(c, p.emaSlow), eTrend = ema(c, p.emaTrend);
    const r = rsi(c, p.rsiLen);
    const mF = ema(c, p.macdFast), mS = ema(c, p.macdSlow);
    const mLine = mF.map((a, i) => (na(a) || na(mS[i])) ? NA : a - mS[i]);
    const mSig = ema(mLine, p.macdSig);
    const mHist = mLine.map((a, i) => (na(a) || na(mSig[i])) ? NA : a - mSig[i]);
    const a = atr(bars, p.atrLen), aBase = sma(a, p.atrBaseLen);
    const volFlag = v.map((x) => (!na(x) && x > 0) ? 1 : 0);
    const volCov = rollingSum(volFlag, p.volLen).map((s) => na(s) ? NA : s / p.volLen * 100);
    const volAvg = sma(v, p.volLen);
    const vw = vwapDaily(bars);
    const lr0 = linreg(c, p.projReg, 0), lr1 = linreg(c, p.projReg, 1);
    const slope = lr0.map((x, i) => (na(x) || na(lr1[i])) ? NA : x - lr1[i]);
    const ph = pivot(h, p.swingL, p.swingR, true), pl = pivot(lo, p.swingL, p.swingR, false);
    const htf = p.useHtf ? htfDirection(bars, p.htfSec, p.htfFast, p.htfSlow, p.htfOffset) : new Array(n).fill(NA);
    const cpat = candlePatterns(bars, a);
    let lastSHTimePrev = null, lastSLTimePrev = null, dbArm = null, dtArm = null, lastPatBull = -1e9, lastPatBear = -1e9;
    let brkUp = null, brkDn = null, lastBosUp = -1e9, lastBosDn = -1e9, lastFlipUp = -1e9, lastFlipDn = -1e9;

    let lastSH = NA, prevSH = NA, lastSL = NA, prevSL = NA, lastSHTime = null, lastSLTime = null;
    let structState = 0, prevLastSH = NA, prevLastSL = NA;
    const resZones = [], supZones = [];
    let lastBuy = null, lastSell = null, bsTouchL = null, bsTouchS = null;
    const trades = [], closedTrades = [];
    const stats = { signals: 0, wins: 0, losses: 0, timeouts: 0 };
    const rows = new Array(n);

    for (let i = 0; i < n; i++) {
      const atrI = a[i];
      const atrRatio = (!na(aBase[i]) && aBase[i] > 0) ? a[i] / aBase[i] : NA;
      const volValid = !na(volCov[i]) && volCov[i] >= p.volValidPct;
      const relVol = (volValid && !na(volAvg[i]) && volAvg[i] > 0) ? v[i] / volAvg[i] : NA;
      const vwapValid = volValid && !na(vw[i]);
      const htfActive = p.useHtf && !na(htf[i]);
      const htfDir = htfActive ? htf[i] : 0;

      // Struktur
      const newPH = !na(ph[i]), newPL = !na(pl[i]);
      if (newPH) { prevSH = lastSH; lastSHTimePrev = lastSHTime; lastSH = ph[i]; lastSHTime = bars[i - p.swingR].time; }
      if (newPL) { prevSL = lastSL; lastSLTimePrev = lastSLTime; lastSL = pl[i]; lastSLTime = bars[i - p.swingR].time; }
      if (newPH || newPL) {
        const have = !na(prevSH) && !na(prevSL);
        if (have && lastSH > prevSH && lastSL > prevSL) structState = 1;
        else if (have && lastSH < prevSH && lastSL < prevSL) structState = -1;
      }
      const xUp = i > 0 && crossover(c[i], lastSH, c[i - 1], prevLastSH);
      const xDn = i > 0 && crossunder(c[i], lastSL, c[i - 1], prevLastSL);
      const structBefore = structState;
      if (xUp) structState = 1;
      if (xDn) structState = -1;

      // Breakout → Retest: nach einem BOS kehrt der Kurs an das gebrochene Niveau zurück und hält es (Schluss)
      let retestUp = false, retestDn = false;
      if (xUp) { lastBosUp = i; brkUp = { level: prevLastSH, bar: i }; }
      if (xDn) { lastBosDn = i; brkDn = { level: prevLastSL, bar: i }; }
      if (!na(atrI)) {
        if (brkUp && i > brkUp.bar) {
          if (i - brkUp.bar > p.retestBars || c[i] < brkUp.level - p.retestTolAtr * atrI) brkUp = null;
          else if (lo[i] <= brkUp.level + p.retestTolAtr * atrI && c[i] > brkUp.level) { retestUp = true; brkUp = null; }
        }
        if (brkDn && i > brkDn.bar) {
          if (i - brkDn.bar > p.retestBars || c[i] > brkDn.level + p.retestTolAtr * atrI) brkDn = null;
          else if (h[i] >= brkDn.level - p.retestTolAtr * atrI && c[i] < brkDn.level) { retestDn = true; brkDn = null; }
        }
      }
      if (structState === 1 && structBefore === -1) lastFlipUp = i;
      if (structState === -1 && structBefore === 1) lastFlipDn = i;
      if (newPH || newPL) { /* Trendwechsel auch über Swing-Folge */ }

      // Chartmuster Doppelboden / Doppeltop (aus bestätigten Swings, Bestätigung per Nackenlinien-Bruch)
      const patBull = cpat[i].bull.slice(), patBear = cpat[i].bear.slice();
      if (!na(atrI)) {
        const tol = p.dbTolAtr * atrI;
        if (newPL && !na(prevSL) && Math.abs(lastSL - prevSL) <= tol && lastSHTime !== null && lastSLTimePrev !== null && lastSHTime > lastSLTimePrev && lastSHTime < lastSLTime)
          dbArm = { neck: lastSH, floor: Math.min(lastSL, prevSL) };
        if (newPH && !na(prevSH) && Math.abs(lastSH - prevSH) <= tol && lastSLTime !== null && lastSHTimePrev !== null && lastSLTime > lastSHTimePrev && lastSLTime < lastSHTime)
          dtArm = { neck: lastSL, ceil: Math.max(lastSH, prevSH) };
        if (dbArm) {
          if (c[i] < dbArm.floor - tol) dbArm = null;
          else if (c[i] > dbArm.neck && i > 0 && c[i - 1] <= dbArm.neck) { patBull.push("Doppelboden"); dbArm = null; }
        }
        if (dtArm) {
          if (c[i] > dtArm.ceil + tol) dtArm = null;
          else if (c[i] < dtArm.neck && i > 0 && c[i - 1] >= dtArm.neck) { patBear.push("Doppeltop"); dtArm = null; }
        }
      }
      const isDir = (arr, names) => arr.some((x) => names.includes(x));
      if (isDir(patBull, BULL_PATTERNS)) lastPatBull = i;
      if (isDir(patBear, BEAR_PATTERNS)) lastPatBear = i;

      // Zonen
      if (newPH && !na(atrI)) addZone(resZones, ph[i], ph[i] - atrI * p.zoneWidth, lastSHTime, p.maxZones);
      if (newPL && !na(atrI)) addZone(supZones, pl[i] + atrI * p.zoneWidth, pl[i], lastSLTime, p.maxZones);
      if (!na(atrI)) {
        breakZones(resZones, supZones, true, c[i], atrI * p.breakAtr, p.flipZones, p.maxZones, bars[i].time);
        breakZones(supZones, resZones, false, c[i], atrI * p.breakAtr, p.flipZones, p.maxZones, bars[i].time);
      }
      const [resBot, resTop] = nearestRes(resZones, c[i]);
      const [supTop, supBot] = nearestSup(supZones, c[i]);
      const distRes = na(resBot) ? NA : Math.max(0, resBot - c[i]);
      const distSup = na(supTop) ? NA : Math.max(0, c[i] - supTop);

      // Score
      const score = (d) => {
        let earned = 0, avail = 0; const f = [];
        const add = (name, w, frac, state) => { avail += w; earned += w * frac; f.push({ name, state }); };
        const stFull = d === 1 ? (eFast[i] > eMid[i] && eMid[i] > eSlow[i]) : (eFast[i] < eMid[i] && eMid[i] < eSlow[i]);
        const stHalf = d === 1 ? eFast[i] > eMid[i] : eFast[i] < eMid[i];
        add("EMA-Stack 9/20/50", p.wStack, stFull ? 1 : stHalf ? 0.5 : 0, stFull ? "ok" : stHalf ? "half" : "no");
        const trOk = d === 1 ? c[i] > eTrend[i] : c[i] < eTrend[i];
        add("Preis vs. EMA 200", p.wTrend, trOk ? 1 : 0, trOk ? "ok" : "no");
        add("Marktstruktur", p.wStruct, structState === d ? 1 : 0, structState === d ? "ok" : "no");
        if (htfActive) add("HTF-Trend", p.wHtf, htfDir === d ? 1 : 0, htfDir === d ? "ok" : "no");
        else f.push({ name: "HTF-Trend", state: "na" });
        const rOk = d === 1 ? (r[i] > 50 && r[i] < p.rsiOB) : (r[i] < 50 && r[i] > p.rsiOS);
        add("RSI-Regime", p.wRsi, rOk ? 1 : 0, rOk ? "ok" : "no");
        const hp = i > 0 ? mHist[i - 1] : NA;
        const mSide = !na(mHist[i]) && (d === 1 ? mHist[i] > 0 : mHist[i] < 0);
        const mRise = !na(hp) && !na(mHist[i]) && (d === 1 ? mHist[i] > hp : mHist[i] < hp);
        add("MACD-Histogramm", p.wMacd, (mSide ? 0.5 : 0) + (mRise ? 0.5 : 0), mSide && mRise ? "ok" : (mSide || mRise) ? "half" : "no");
        if (vwapValid) { const ok = d === 1 ? c[i] > vw[i] : c[i] < vw[i]; add("Preis vs. VWAP", p.wVwap, ok ? 1 : 0, ok ? "ok" : "no"); }
        else f.push({ name: "Preis vs. VWAP", state: "na" });
        if (volValid && !na(relVol)) { const ok = relVol >= p.relVolThr && (d === 1 ? c[i] > o[i] : c[i] < o[i]); add("Volumen-Bestätigung", p.wVol, ok ? 1 : 0, ok ? "ok" : "no"); }
        else f.push({ name: "Volumen-Bestätigung", state: "na" });
        const room = d === 1 ? distRes : distSup;
        const roomOk = na(room) || (!na(atrI) && room >= p.minRoom * atrI);
        add("Raum bis Gegenzone", p.wRoom, roomOk ? 1 : 0, roomOk ? "ok" : "no");
        if (p.usePatterns) {
          const own = d === 1 ? lastPatBull : lastPatBear, opp = d === 1 ? lastPatBear : lastPatBull;
          const pOk = i - own < p.patternLookback && !(i - opp < p.patternLookback && opp >= own);
          add("Chartmuster (letzte " + p.patternLookback + " Kerzen)", p.wPattern, pOk ? 1 : 0, pOk ? "ok" : "no");
        }
        return { value: avail > 0 ? earned / avail * 100 : 0, factors: f };
      };
      const sL = score(1), sS = score(-1), scL = sL.value, scS = sS.value;

      // Trigger, Filter, Signale
      const warm = i >= Math.max(p.emaTrend, p.atrBaseLen);
      const volaOk = !p.useVola || (!na(atrRatio) && atrRatio >= p.atrMin && atrRatio <= p.atrMax);
      const mid = eMid[i];
      const extL = !na(atrI) && !na(mid) && c[i] - mid > p.extAtr * atrI;
      const extS = !na(atrI) && !na(mid) && mid - c[i] > p.extAtr * atrI;
      if (!na(mid) && lo[i] <= mid) bsTouchL = i;
      if (!na(mid) && h[i] >= mid) bsTouchS = i;
      const mxUp = i > 0 && crossover(mLine[i], mSig[i], mLine[i - 1], mSig[i - 1]);
      const mxDn = i > 0 && crossunder(mLine[i], mSig[i], mLine[i - 1], mSig[i - 1]);
      const tPbL = p.trigPb && bsTouchL !== null && i - bsTouchL <= p.pbLookback && !na(mid) && c[i] > mid && c[i] > o[i];
      const tPbS = p.trigPb && bsTouchS !== null && i - bsTouchS <= p.pbLookback && !na(mid) && c[i] < mid && c[i] < o[i];
      const tBosL = p.trigBos && xUp, tBosS = p.trigBos && xDn;
      const tMacdL = p.trigMacd && mxUp, tMacdS = p.trigMacd && mxDn;
      // Muster-Trigger: Umkehrmuster am richtigen Ort (EMA 20 oder S/R-Zone berührt) bzw. Doppelboden/-top-Bruch
      const nearSup = !na(supTop) && !na(atrI) && lo[i] <= supTop + 0.25 * atrI;
      const nearRes = !na(resBot) && !na(atrI) && h[i] >= resBot - 0.25 * atrI;
      const locL = (!na(mid) && Math.min(lo[i], i > 0 ? lo[i - 1] : lo[i]) <= mid) || nearSup;
      const locS = (!na(mid) && Math.max(h[i], i > 0 ? h[i - 1] : h[i]) >= mid) || nearRes;
      const tPatL = p.usePatterns && p.trigPattern && ((isDir(patBull, REVERSAL_BULL) && locL) || patBull.includes("Doppelboden"));
      const tPatS = p.usePatterns && p.trigPattern && ((isDir(patBear, REVERSAL_BEAR) && locS) || patBear.includes("Doppeltop"));
      const tRtL = p.trigRetest && retestUp, tRtS = p.trigRetest && retestDn;
      const trigL = tPbL || tBosL || tMacdL || tPatL || tRtL, trigS = tPbS || tBosS || tMacdS || tPatS || tRtS;
      const sessOk = !p.goldHours || goldOpen(bars[i].time);
      const rawBuy = warm && sessOk && volaOk && trigL && !extL && scL >= p.threshold && scL - scS >= p.minEdge;
      const rawSell = warm && sessOk && volaOk && trigS && !extS && scS >= p.threshold && scS - scL >= p.minEdge && !rawBuy;
      const cd = Math.max(p.cooldown, 1);
      const buy = rawBuy && (lastBuy === null || i - lastBuy >= cd);
      const sell = rawSell && (lastSell === null || i - lastSell >= cd);
      if (buy) lastBuy = i;
      if (sell) lastSell = i;

      let why;
      const trigTxt = (pb, bos, mc, pt, pats, rt) => [pb && "Pullback", bos && "BOS", mc && "MACD", pt && pats.join("/"), rt && "Retest"].filter(Boolean).join(" + ");
      if (rawBuy) why = "Trigger: " + trigTxt(tPbL, tBosL, tMacdL, tPatL, patBull, tRtL);
      else if (rawSell) why = "Trigger: " + trigTxt(tPbS, tBosS, tMacdS, tPatS, patBear, tRtS);
      else if (!warm) why = "Warm-up (zu wenig Historie)";
      else if (!sessOk) why = "Gold-Markt geschlossen (Wochenende/Tagespause)";
      else if (!volaOk) why = "Volatilität außerhalb Bereich";
      else if (Math.max(scL, scS) < p.threshold) why = "Score unter Schwelle";
      else if (Math.abs(scL - scS) < p.minEdge) why = "Kein klarer Vorsprung";
      else if (scL > scS && extL) why = "Long-Bias, aber überdehnt";
      else if (scS > scL && extS) why = "Short-Bias, aber überdehnt";
      else if (scL > scS) why = "Long-Bias, kein Trigger";
      else why = "Short-Bias, kein Trigger";

      // Levels
      const levels = (d) => {
        if (na(atrI)) return { entry: c[i], sl: NA, tp1: NA, tp2: NA, tp3: NA, tp4: NA, risk: NA, roomR: NA };
        const entry = c[i], swing = d === 1 ? lastSL : lastSH;
        const stopS = na(swing) ? NA : swing - d * p.slBufAtr * atrI;
        const sValid = !na(stopS) && (d === 1 ? stopS < entry : stopS > entry);
        let risk = sValid ? Math.abs(entry - stopS) : p.slAtr * atrI;
        risk = Math.min(Math.max(risk, p.slMinAtr * atrI), p.slMaxAtr * atrI);
        const room = d === 1 ? distRes : distSup;
        return { entry, sl: entry - d * risk, tp1: entry + d * risk * p.tp1R, tp2: entry + d * risk * p.tp2R,
          tp3: entry + d * risk * p.tp3R, tp4: entry + d * risk * p.tp4R, risk, roomR: na(room) ? Infinity : room / risk };
      };
      const lvL = levels(1), lvS = levels(-1);

      // Setup-Typ (Beschreibung, beeinflusst die Signalregeln nicht) und Signalstufe
      const setupOf = (d) => {
        const t = [];
        if (d === 1 ? (tBosL || i - lastBosUp <= 2) : (tBosS || i - lastBosDn <= 2)) t.push("Breakout");
        if (d === 1 ? retestUp : retestDn) t.push("Retest");
        if (d === 1 ? tPbL : tPbS) t.push("Pullback");
        if ((d === 1 ? mxUp : mxDn) && (d === 1 ? eFast[i] > eMid[i] && eMid[i] > eSlow[i] : eFast[i] < eMid[i] && eMid[i] < eSlow[i])) t.push("Momentum");
        if (d === 1 ? i - lastFlipUp <= 5 : i - lastFlipDn <= 5) t.push("Trendwechsel");
        if (d === 1 ? tPatL : tPatS) t.push("Muster");
        if (!t.length) t.push(structState === d ? "Trend" : "Range");
        return t;
      };
      const setupL = setupOf(1), setupS = setupOf(-1);
      const isStrong = (d, sc) => sc >= p.strongScore && (!p.strongNeedHtf || (htfActive && htfDir === d)) && (d === 1 ? lvL : lvS).roomR >= p.strongMinRoomR;
      const grade = rawBuy ? (isStrong(1, scL) ? "STRONG BUY" : "BUY") : rawSell ? (isStrong(-1, scS) ? "STRONG SELL" : "SELL") : "WAIT";

      // Statistik (Auswertung ab Folgebar, SL zuerst = konservativ)
      for (let k = trades.length - 1; k >= 0; k--) {
        const t = trades[k];
        if (i > t.bar) {
          const res = evalTrade(t.dir, t.sl, t.tp1, lo[i], h[i]);
          if (res === "loss") { stats.losses++; t.result = "SL"; t.closeTime = bars[i].time; closedTrades.push(t); trades.splice(k, 1); }
          else if (res === "win") { stats.wins++; t.result = "TP1"; t.closeTime = bars[i].time; closedTrades.push(t); trades.splice(k, 1); }
          else if (i - t.bar >= p.evalBars) { stats.timeouts++; t.result = "Timeout"; t.closeTime = bars[i].time; closedTrades.push(t); trades.splice(k, 1); }
        }
      }
      if (buy && !na(atrI)) { trades.push({ dir: 1, time: bars[i].time, bar: i, score: scL, grade, setup: setupL.join("+"), trigger: why, ...lvL, result: "offen" }); stats.signals++; }
      if (sell && !na(atrI)) { trades.push({ dir: -1, time: bars[i].time, bar: i, score: scS, grade, setup: setupS.join("+"), trigger: why, ...lvS, result: "offen" }); stats.signals++; }
      while (trades.length > 200) { const t = trades.shift(); t.result = "Timeout"; closedTrades.push(t); stats.timeouts++; }

      rows[i] = {
        time: bars[i].time, scoreL: scL, scoreS: scS, factorsL: sL.factors, factorsS: sS.factors,
        rawBuy, rawSell, buy, sell, why, structState, htfDir, htfActive,
        newPH, newPL, phTime: newPH ? lastSHTime : null, plTime: newPL ? lastSLTime : null, lastSH, lastSL, prevSH, prevSL,
        close: c[i], grade, setupL, setupS, retestUp, retestDn, lastSHv: lastSH, lastSLv: lastSL,
        macdLine: mLine[i], macdSignal: mSig[i], extL, extS, sessOk, warm,
        bosUp: xUp, bosDn: xDn, patBull, patBear, patNeutral: cpat[i].neutral, resBot, resTop, supTop, supBot, distRes, distSup,
        levelsL: lvL, levelsS: lvS, atr: atrI, atrRatio, volaOk, rsi: r[i], macdHist: mHist[i], macdHistPrev: i > 0 ? mHist[i - 1] : NA,
        volValid, relVol, vwap: vw[i], vwapValid, slope: slope[i],
        emaFast: eFast[i], emaMid: eMid[i], emaSlow: eSlow[i], emaTrend: eTrend[i],
        stats: { ...stats },
      };
      prevLastSH = lastSH; prevLastSL = lastSL;
    }
    const allSignals = closedTrades.concat(trades).sort((x, y) => x.time - y.time);
    return { rows, zones: { res: resZones.map((z) => ({ ...z })), sup: supZones.map((z) => ({ ...z })) }, signals: allSignals };
  }

  // ───────────────────────────── Demo-Konto (Papierhandel, kein echtes Geld) ──────────────
  /*
   * Das Konto handelt jedes Signal der Engine virtuell nach festen Regeln:
   *  · Einstieg zum Schlusskurs der Signalkerze, Spread-Kosten werden sofort berücksichtigt.
   *  · Positionsgröße: riskPct % des Kontostands als Verlust bis SL, begrenzt durch den Hebel.
   *  · Ausstieg je nach exitMode: "split" = ½ bei TP1, Stop auf Einstand, Rest bei TP2;
   *    "tp1" = alles bei TP1; "tp2" = alles bei TP2. Timeout nach evalBars Kerzen zum Schlusskurs.
   *  · Geprüft wird ab der Kerze NACH dem Einstieg. SL und Ziel in derselben Kerze ⇒ SL (konservativ).
   *  · Jede Kerze wird genau einmal verarbeitet (lastBarTime) ⇒ wiederholte Aufrufe ändern nichts.
   */
  const PAPER_DEFAULTS = Object.freeze({ startBalance: 100, riskPct: 2, exitMode: "split", spread: 0.45, leverage: 20, maxOpen: 1, minBalance: 5, overnightPct: 0.02, slippage: 0, commissionPct: 0 });

  /** Anzahl Übernacht-Abrechnungen (22:00 UTC) in (t1, t2]; Freitag zählt dreifach (Wochenende), Sa/So keine. */
  function rolloverUnits(t1, t2) {
    let n = 0;
    for (let d = Math.floor(t1 / 86400); d <= Math.floor(t2 / 86400); d++) {
      const ro = d * 86400 + 22 * 3600;
      if (ro <= t1 || ro > t2) continue;
      const wd = new Date(ro * 1000).getUTCDay();
      if (wd === 6 || wd === 0) continue;
      n += wd === 5 ? 3 : 1;
    }
    return n;
  }

  function paperNew(opts) {
    const cfg = Object.assign({}, PAPER_DEFAULTS, opts && opts.cfg);
    return {
      version: 1, createdAt: (opts && opts.createdAt) || Math.floor(Date.now() / 1000), startTime: opts ? opts.startTime : null,
      source: opts && opts.source, tf: opts && opts.tf, cfg, balance: cfg.startBalance, lastBarTime: null,
      open: [], closed: [], skipped: 0, gaps: [], nextId: 1,
    };
  }

  function paperClose(acct, pos, time, price, units, reason, eurusd) {
    const cfg = acct.cfg;
    // Ausstiegskosten: Slippage bei Stop/Timeout (ungünstig), Kommission auf den Ausstiegswert
    if (/SL|Einstand|Stop|Timeout|Manuell/.test(reason) && cfg.slippage) pos.costUsd += cfg.slippage * units;
    if (cfg.commissionPct) pos.costUsd += cfg.commissionPct / 100 * price * units;
    const pnlUsd = pos.dir * (price - pos.entry) * units;
    pos.legs.push({ time, price, units, pnlUsd, reason });
    pos.unitsLeft -= units;
    if (pos.unitsLeft > 1e-12) return false;
    const grossUsd = pos.legs.reduce((s, l) => s + l.pnlUsd, 0);
    const netUsd = grossUsd - pos.costUsd - (pos.feeUsd || 0);
    const pnlEur = netUsd / eurusd;
    acct.balance += pnlEur;
    const exitPrice = pos.legs.reduce((s, l) => s + l.price * l.units, 0) / pos.units;
    const result = pnlEur > 0.005 ? "W" : pnlEur < -0.005 ? "L" : "BE";
    acct.closed.push({ id: pos.id, dir: pos.dir, time: pos.time, entry: pos.entry, sl: pos.sl, tp1: pos.tp1, tp2: pos.tp2, score: pos.score,
      units: pos.units, exitTime: time, exitPrice, signalTime: pos.signalTime ?? pos.time, signalPrice: pos.signalPrice ?? pos.entry, fillTime: pos.fillTime ?? pos.time, setup: pos.setup || "", grade: pos.grade || "", manual: !!pos.manual, tp3: pos.tp3, tp4: pos.tp4, reason: pos.legs.map((l) => l.reason).join(" + "), costEur: pos.costUsd / eurusd, feeEur: (pos.feeUsd || 0) / eurusd,
      pnlEur, result, balanceAfter: acct.balance, riskEur: pos.riskEur });
    return true;
  }

  /**
   * Verarbeitet alle noch nicht verarbeiteten geschlossenen Kerzen.
   * @param acct    Konto (wird verändert und zurückgegeben)
   * @param bars    geschlossene Kerzen (aufsteigend)
   * @param signals Signale aus run().signals (time, dir, entry, sl, tp1, tp2, score)
   * @param opts    { tfSec, evalBars, eurusd }
   */
  function paperUpdate(acct, bars, signals, opts) {
    const cfg = acct.cfg, eurusd = opts.eurusd > 0 ? opts.eurusd : 1.08, tfSec = opts.tfSec, evalBars = opts.evalBars || 60;
    if (!bars.length) return acct;
    const sigAt = new Map();
    for (const s of signals) if (!sigAt.has(s.time)) sigAt.set(s.time, s);
    if (acct.lastBarTime !== null && bars[0].time > acct.lastBarTime + tfSec) {
      acct.gaps.push({ from: acct.lastBarTime, to: bars[0].time }); // App war länger zu als die geladene Historie
    }
    const startTime = acct.startTime !== null && acct.startTime !== undefined ? acct.startTime : acct.createdAt;
    for (const b of bars) {
      if (acct.lastBarTime !== null && b.time <= acct.lastBarTime) continue;
      if (b.time < startTime) { acct.lastBarTime = b.time; continue; }
      // 1) offene Positionen ab der Folgekerze prüfen
      for (let k = acct.open.length - 1; k >= 0; k--) {
        const pos = acct.open[k];
        if (b.time <= pos.time) continue;
        pos.barsHeld++;
        if (cfg.overnightPct) {
          const from = pos.feeT || pos.time, to = b.time + tfSec;
          const nights = rolloverUnits(from, to);
          if (nights) pos.feeUsd = (pos.feeUsd || 0) + nights * cfg.overnightPct / 100 * pos.unitsLeft * pos.entry;
          pos.feeT = to;
        }
        const d = pos.dir;
        const hitSL = d === 1 ? b.low <= pos.slCur : b.high >= pos.slCur;
        const hit1 = d === 1 ? b.high >= pos.tp1 : b.low <= pos.tp1;
        const hit2 = d === 1 ? b.high >= pos.tp2 : b.low <= pos.tp2;
        let done = false;
        if (hitSL) done = paperClose(acct, pos, b.time, pos.slCur, pos.unitsLeft, !pos.tp1Done ? "SL" : (pos.tpHit || 1) <= 1 ? "Einstand" : "Stop TP" + ((pos.tpHit || 1) - 1), eurusd);
        else if (cfg.exitMode === "tp1" && hit1) done = paperClose(acct, pos, b.time, pos.tp1, pos.unitsLeft, "TP1", eurusd);
        else if (cfg.exitMode === "tp2" && hit2) done = paperClose(acct, pos, b.time, pos.tp2, pos.unitsLeft, "TP2", eurusd);
        else if (cfg.exitMode === "scale4" && !na(pos.tp4)) {
          // ¼ je TP1–TP4; nach TP1 Stop auf Einstand, nach TP2 auf TP1, nach TP3 auf TP2
          const tps = [pos.tp1, pos.tp2, pos.tp3, pos.tp4];
          for (let q = pos.tpHit || 0; q < 4 && !done; q++) {
            const hit = d === 1 ? b.high >= tps[q] : b.low <= tps[q];
            if (!hit) break;
            const u = q === 3 ? pos.unitsLeft : pos.units / 4;
            done = paperClose(acct, pos, b.time, tps[q], u, "TP" + (q + 1), eurusd);
            pos.tpHit = q + 1; pos.tp1Done = true;
            pos.slCur = q === 0 ? pos.entry : tps[q - 1];
          }
        }
        else if (cfg.exitMode === "split") {
          if (!pos.tp1Done && hit1) { paperClose(acct, pos, b.time, pos.tp1, pos.units / 2, "TP1 ½", eurusd); pos.tp1Done = true; pos.slCur = pos.entry; }
          if (pos.tp1Done && hit2) done = paperClose(acct, pos, b.time, pos.tp2, pos.unitsLeft, "TP2", eurusd);
        }
        if (!done && pos.barsHeld >= evalBars) done = paperClose(acct, pos, b.time, b.close, pos.unitsLeft, "Timeout", eurusd);
        if (done) acct.open.splice(k, 1);
      }
      // 2) neues Signal auf dieser (geschlossenen) Kerze
      const s = sigAt.get(b.time);
      // Kein rückwirkender Einstieg: Signale vor openAfter (z. B. nachgeholte Kerzen) verfallen
      if (s && opts.openAfter !== undefined && s.time + tfSec < opts.openAfter) { acct.expired = (acct.expired || 0) + 1; acct.lastBarTime = b.time; continue; }
      // Unabhängige Risk-Engine (optional übergeben): kann jeden Einstieg ablehnen
      if (s && !na(s.sl) && opts.riskCheck) {
        const rc = opts.riskCheck(s, acct, b);
        if (rc && !rc.ok) { acct.riskBlocked = (acct.riskBlocked || 0) + 1; (acct.riskLog = acct.riskLog || []).push({ t: b.time, signalTime: s.time, reasons: rc.reasons }); if (acct.riskLog.length > 200) acct.riskLog.shift(); acct.lastBarTime = b.time; continue; }
      }
      if (s && !na(s.sl)) {
        if (acct.open.length >= cfg.maxOpen || acct.balance < cfg.minBalance) acct.skipped++;
        else {
          const dist = Math.abs(s.entry - s.sl);
          const riskEur = acct.balance * cfg.riskPct / 100;
          let units = dist > 0 ? riskEur * eurusd / dist : 0;
          units = Math.min(units, acct.balance * eurusd * cfg.leverage / s.entry);
          if (units > 0) {
            acct.open.push(newPos(acct, s, units, riskEur, b.time + tfSec, false));
          }
        }
      }
      acct.lastBarTime = b.time;
    }
    return acct;
  }

  /**
   * Einstieg zum Preis im Moment der ERKENNUNG (nicht rückwirkend zum Signal-Schlusskurs).
   * fill = { time (Erkennungszeit, Sek.), price (zuletzt verfügbarer Kurs), evalFrom (erste Kerze, die gegen die Position geprüft wird) }
   * Ergebnis: { status: "OPENED" | "EXPIRED" | "INVALIDATED" | "SKIPPED", reason }
   */
  function paperOpenSignal(acct, sig, fill, eurusd, maxDelaySec) {
    const age = fill.time - sig.closeTime;
    if (age > maxDelaySec) { acct.expired = (acct.expired || 0) + 1; return { status: "EXPIRED", reason: `Signal ${Math.round(age / 60)} min alt (max. ${Math.round(maxDelaySec / 60)} min)` }; }
    const d = sig.dir, p = fill.price;
    if (d === 1 ? p <= sig.sl || p >= sig.tp1 : p >= sig.sl || p <= sig.tp1) { acct.invalidated = (acct.invalidated || 0) + 1; return { status: "INVALIDATED", reason: "Kurs hat Stop oder TP1 bereits erreicht" }; }
    if (acct.open.length >= acct.cfg.maxOpen || acct.balance < acct.cfg.minBalance) { acct.skipped++; return { status: "SKIPPED", reason: "Positionslimit/Kontostand" }; }
    const z = paperSize(acct, p, sig.sl, eurusd > 0 ? eurusd : 1.09);
    if (!(z.units > 0)) { acct.skipped++; return { status: "SKIPPED", reason: "Größe 0" }; }
    const pos = newPos(acct, Object.assign({}, sig, { entry: p, time: fill.evalFrom - 1 }), z.units, z.riskEur, fill.time, false);
    pos.signalTime = sig.time; pos.signalPrice = sig.entry; pos.fillTime = fill.time; pos.fillPrice = p;
    acct.open.push(pos);
    return { status: "OPENED", pos };
  }

  function newPos(acct, s, units, riskEur, feeT, manual) {
    const cfg = acct.cfg;
    const entryCost = cfg.spread * units + (cfg.slippage || 0) * units + (cfg.commissionPct || 0) / 100 * s.entry * units;
    return { id: acct.nextId++, dir: s.dir, time: s.time, entry: s.entry, sl: s.sl, tp1: s.tp1, tp2: s.tp2, tp3: s.tp3, tp4: s.tp4, score: s.score,
      setup: s.setup || "", grade: s.grade || "", manual, units, unitsLeft: units, slCur: s.sl, tp1Done: false, tpHit: 0, barsHeld: 0,
      costUsd: entryCost, feeUsd: 0, feeT, riskEur, legs: [] };
  }
  /** Positionsgröße aus Risiko (Stop-Abstand), begrenzt durch den Hebel. Der Hebel erhöht nie das Risiko. */
  function paperSize(acct, entry, sl, eurusd) {
    const dist = Math.abs(entry - sl), riskEur = acct.balance * acct.cfg.riskPct / 100;
    let units = dist > 0 ? riskEur * eurusd / dist : 0;
    const maxUnits = acct.balance * eurusd * acct.cfg.leverage / entry;
    const capped = units > maxUnits; units = Math.min(units, maxUnits);
    return { units, riskEur: capped ? units * dist / eurusd : riskEur, notionalEur: units * entry / eurusd, marginEur: units * entry / eurusd / acct.cfg.leverage, capped };
  }
  /** Manueller Paper-Trade (z. B. aus der Setup-Detailansicht). Ausgewertet ab der nächsten Kerze nach `time`. */
  function paperOpenManual(acct, s, time, eurusd) {
    if (acct.open.length >= acct.cfg.maxOpen) return { ok: false, reason: "Maximale Anzahl offener Positionen erreicht" };
    if (na(s.sl) || !(s.dir === 1 ? s.sl < s.entry : s.sl > s.entry)) return { ok: false, reason: "Stop liegt auf der falschen Seite" };
    const z = paperSize(acct, s.entry, s.sl, eurusd > 0 ? eurusd : 1.09);
    if (!(z.units > 0)) return { ok: false, reason: "Positionsgröße 0" };
    const pos = newPos(acct, Object.assign({}, s, { time }), z.units, z.riskEur, time, true);
    acct.open.push(pos);
    return { ok: true, pos, size: z };
  }
  /** Manuelles Schließen einer offenen Position zum angegebenen Kurs. */
  function paperCloseManual(acct, id, price, time, eurusd) {
    const k = acct.open.findIndex((x) => x.id === id); if (k < 0) return false;
    const pos = acct.open[k];
    paperClose(acct, pos, time, price, pos.unitsLeft, "Manuell", eurusd > 0 ? eurusd : 1.09);
    acct.open.splice(k, 1); return true;
  }

  /** Auswertung nur aus tatsächlich gespeicherten Trades (keine Annahmen). */
  function paperStats(acct) {
    const c = acct.closed, n = c.length;
    const sum = (a) => a.reduce((x, t) => x + t.pnlEur, 0);
    const w = c.filter((t) => t.result === "W"), l = c.filter((t) => t.result === "L");
    let curW = 0, curL = 0, maxW = 0, maxL = 0;
    for (const t of c) { if (t.result === "W") { curW++; curL = 0; } else if (t.result === "L") { curL++; curW = 0; } else { curW = 0; curL = 0; } maxW = Math.max(maxW, curW); maxL = Math.max(maxL, curL); }
    const rs = c.filter((t) => t.riskEur > 0).map((t) => t.pnlEur / t.riskEur);
    const group = (keyFn) => {
      const m = new Map();
      for (const t of c) { const k = keyFn(t); if (!m.has(k)) m.set(k, []); m.get(k).push(t); }
      return [...m.entries()].map(([k, a]) => {
        const ww = a.filter((t) => t.result === "W").length, ll = a.filter((t) => t.result === "L").length;
        const gw = a.filter((t) => t.pnlEur > 0).reduce((x, t) => x + t.pnlEur, 0), gl = -a.filter((t) => t.pnlEur < 0).reduce((x, t) => x + t.pnlEur, 0);
        return { key: k, trades: a.length, wins: ww, losses: ll, winRate: ww + ll ? ww / (ww + ll) * 100 : NaN, net: sum(a), profitFactor: gl > 0 ? gw / gl : (gw > 0 ? Infinity : NaN) };
      }).sort((x, y) => y.trades - x.trades);
    };
    const session = (t) => { const h = new Date(t.time * 1000).getUTCHours(); return h < 7 ? "Asien (0–7 UTC)" : h < 13 ? "London (7–13 UTC)" : h < 21 ? "New York (13–21 UTC)" : "Spät (21–24 UTC)"; };
    const strength = (t) => (t.grade && t.grade.startsWith("STRONG") ? "STRONG" : t.score >= 80 ? "Score ≥ 80" : t.score >= 70 ? "Score 70–79" : "Score 60–69");
    const grossWin = sum(c.filter((t) => t.pnlEur > 0)), grossLoss = -sum(c.filter((t) => t.pnlEur < 0));
    return {
      trades: n, wins: w.length, losses: l.length, be: n - w.length - l.length,
      winRate: w.length + l.length ? w.length / (w.length + l.length) * 100 : NaN,
      net: sum(c), grossWin, grossLoss, profitFactor: grossLoss > 0 ? grossWin / grossLoss : (grossWin > 0 ? Infinity : NaN),
      expectancyEur: n ? sum(c) / n : NaN, avgR: rs.length ? rs.reduce((a, b) => a + b, 0) / rs.length : NaN,
      avgWin: w.length ? sum(w) / w.length : NaN, avgLoss: l.length ? sum(l) / l.length : NaN,
      maxWinStreak: maxW, maxLossStreak: maxL,
      costs: c.reduce((x, t) => x + (t.costEur || 0) + (t.feeEur || 0), 0),
      bySetup: group((t) => (t.setup || "unbekannt").split("+")[0]), byStrength: group(strength), bySession: group(session),
      byDirection: group((t) => (t.dir === 1 ? "Long" : "Short")),
    };
  }

  /** Kennzahlen + offene P/L zum aktuellen Preis (nur Anzeige). */
  function paperSummary(acct, lastPrice, eurusd) {
    const c = acct.closed, w = c.filter((t) => t.result === "W"), l = c.filter((t) => t.result === "L");
    const gw = w.reduce((s, t) => s + t.pnlEur, 0), gl = -l.reduce((s, t) => s + t.pnlEur, 0);
    let peak = acct.cfg.startBalance, maxDd = 0, bal = acct.cfg.startBalance;
    for (const t of c) { bal = t.balanceAfter; peak = Math.max(peak, bal); maxDd = Math.max(maxDd, (peak - bal) / peak * 100); }
    const er = eurusd > 0 ? eurusd : 1.08;
    const unreal = acct.open.reduce((s, p) => s + (p.legs.reduce((a, g) => a + g.pnlUsd, 0) + p.dir * (lastPrice - p.entry) * p.unitsLeft - p.costUsd - (p.feeUsd || 0)) / er, 0);
    return { balance: acct.balance, equity: acct.balance + (na(unreal) ? 0 : unreal), unrealized: unreal, pnl: acct.balance - acct.cfg.startBalance,
      pnlPct: (acct.balance / acct.cfg.startBalance - 1) * 100, trades: c.length, wins: w.length, losses: l.length, be: c.length - w.length - l.length,
      winRate: (w.length + l.length) ? w.length / (w.length + l.length) * 100 : NaN, profitFactor: gl > 0 ? gw / gl : (gw > 0 ? Infinity : NaN),
      avgWin: w.length ? gw / w.length : NaN, avgLoss: l.length ? -gl / l.length : NaN, maxDrawdownPct: maxDd, skipped: acct.skipped };
  }

  /**
   * Nachvollziehbare Begründung für eine Richtung (dir = 1 Long, -1 Short) aus einer VOLLSTÄNDIGEN Zeile.
   * Keine Wahrscheinlichkeiten – nur, welche Kriterien erfüllt sind, welche nicht, und welche Risiken bestehen.
   */
  function explain(r, dir, p) {
    p = Object.assign({}, DEFAULTS, p || {});
    const f = dir === 1 ? r.factorsL : r.factorsS, lv = dir === 1 ? r.levelsL : r.levelsS;
    const pro = [], contra = [], risks = [], missing = [];
    for (const x of f || []) {
      if (x.state === "ok") pro.push(x.name);
      else if (x.state === "half") { pro.push(x.name + " (teilweise)"); }
      else if (x.state === "no") contra.push(x.name);
      else missing.push(x.name);
    }
    const fx = (v) => (na(v) ? "—" : v.toFixed(2));
    if (!na(r.rsi) && (dir === 1 ? r.rsi >= p.rsiOB : r.rsi <= p.rsiOS)) risks.push(`RSI ${r.rsi.toFixed(0)} – ${dir === 1 ? "überkauft" : "überverkauft"}, Rücksetzer wahrscheinlicher`);
    const room = lv && lv.roomR;
    if (Number.isFinite(room) && room < 1) risks.push(`Gegenzone nur ${room.toFixed(1)} R entfernt (${dir === 1 ? "Widerstand" : "Unterstützung"} ${fx(dir === 1 ? r.resBot : r.supTop)})`);
    if (!na(r.atrRatio) && r.atrRatio > 1.8) risks.push(`Volatilität erhöht (ATR ×${r.atrRatio.toFixed(2)} vom Mittel) – Stops werden leichter erreicht`);
    if (!na(r.atrRatio) && r.atrRatio < 0.8) risks.push(`Volatilität niedrig (ATR ×${r.atrRatio.toFixed(2)}) – Ziele werden evtl. nicht erreicht`);
    if (r.htfActive && r.htfDir === -dir) risks.push("Höherer Timeframe zeigt in die Gegenrichtung");
    if (!r.htfActive) risks.push("HTF-Trend nicht verfügbar (zu wenig Historie)");
    if (!r.vwapValid) risks.push("Keine validen Volumendaten – VWAP/Volumen fließen nicht ein");
    if (!na(r.atr) && !na(r.emaMid) && !na(r.close) && Math.abs(r.close - r.emaMid) > 0.7 * p.extAtr * r.atr) risks.push(`Kurs ${(Math.abs(r.close - r.emaMid) / r.atr).toFixed(1)} ATR von der EMA 20 entfernt – überdehnt`);
    if (r.sessOk === false) risks.push("Gold-Markt geschlossen – kein Einstieg möglich");
    const swing = dir === 1 ? r.lastSLv : r.lastSHv;
    const invalidation = lv && !na(lv.sl)
      ? `Ungültig bei Schlusskurs ${dir === 1 ? "unter" : "über"} ${fx(lv.sl)} (Stop)` + (!na(swing) ? `; Struktur bricht ${dir === 1 ? "unter" : "über"} dem letzten Swing ${fx(swing)}` : "")
      : "Keine Level (ATR noch nicht berechnet)";
    const raw = dir === 1 ? r.rawBuy : r.rawSell;
    const trigger = raw ? r.why : "Noch kein Trigger (Pullback-Reclaim EMA 20, BOS oder MACD-Kreuzung)";
    const waitReason = raw ? null : r.why;
    return { dir, grade: r.grade, score: dir === 1 ? r.scoreL : r.scoreS, pro, contra, missing, risks, invalidation, trigger, waitReason,
      setup: dir === 1 ? r.setupL : r.setupS, levels: lv };
  }

  /** Verkleinert ein run()-Ergebnis für die Übertragung (Worker → Oberfläche): alle Zeilen schlank, die letzte vollständig. */
  const SLIM_KEYS = ["time", "scoreL", "scoreS", "buy", "sell", "rawBuy", "rawSell", "why", "patBull", "patBear", "patNeutral", "rsi", "structState",
    "htfDir", "htfActive", "newPH", "newPL", "phTime", "plTime", "lastSH", "prevSH", "lastSL", "prevSL", "emaFast", "emaMid", "emaSlow", "emaTrend",
    "vwap", "vwapValid", "atr", "slope", "resBot", "supTop", "grade", "bosUp", "bosDn", "retestUp", "retestDn", "macdLine", "macdSignal", "macdHist", "close"];
  function slimResult(out) {
    const n = out.rows.length;
    const rows = out.rows.map((r, i) => { if (i === n - 1) return r; const o = {}; for (const k of SLIM_KEYS) o[k] = r[k]; return o; });
    return { rows, zones: out.zones, signals: out.signals };
  }

  // ───────────────────────────── Synthetische Daten (Demo/Tests, keine Marktdaten) ────────
  function mulberry32(seed) {
    return function () { seed |= 0; seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  }
  function demoBars(n, tfSec, seed, startTime, startPrice) {
    const rnd = mulberry32(seed || 42);
    const gauss = () => { let u = 0, w = 0; while (u === 0) u = rnd(); while (w === 0) w = rnd(); return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * w); };
    const out = []; let price = startPrice || 3650, drift = 0;
    const t0 = startTime || (Math.floor(Date.now() / 1000 / tfSec) * tfSec - n * tfSec);
    const scale = Math.sqrt(tfSec / 60);
    for (let i = 0; i < n; i++) {
      if (i % 250 === 0) drift = [-0.12, -0.06, 0, 0.06, 0.12][Math.floor(rnd() * 5)] * scale;
      const sigma = 0.55 * scale * (1 + 0.5 * Math.sin(i / 90) ** 2);
      const path = [price];
      for (let k = 0; k < 4; k++) path.push(path[k] + drift / 4 + gauss() * sigma / 2);
      const cl = path[4], hi = Math.max(...path) + Math.abs(gauss() * sigma / 4), lw = Math.min(...path) - Math.abs(gauss() * sigma / 4);
      const r2 = (x) => Math.round(x * 100) / 100;
      out.push({ time: t0 + i * tfSec, open: r2(price), high: r2(hi), low: r2(lw), close: r2(cl), volume: Math.round(50 + Math.abs(gauss()) * 120) });
      price = r2(cl);
    }
    return out;
  }

  return { NA, na, DEFAULTS, profileFor, goldOpen, sessionBar, candlePatterns, rolloverUnits, BULL_PATTERNS, BEAR_PATTERNS, run, project, scenarioWeights, htfDirection, evalTrade, demoBars,
           PAPER_DEFAULTS, paperNew, paperUpdate, paperOpenSignal, paperSummary, slimResult, explain, paperSize, paperOpenManual, paperCloseManual, paperStats,
           _internals: { sma, ema, rma, rsi, atr, linreg, pivot, vwapDaily, crossover, crossunder } };
});
