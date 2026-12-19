/*
 * swing.js – MEGAMIND Multi-Markt: Daytrading (1h) und Swingtrading (4h/1D) auf Forex- und Rohstoffmärkten von eToro.
 * Browser: window.TOISwing · Node: module.exports. Reine Logik ohne Netz (im Backtest und live identisch):
 *   prepare()    Indikatoren je Kerze (EMA/SMA, ATR, RSI, Bollinger-Breite, Donchian, Sitzungszeit)
 *   STRATS       6 klassische, dokumentierte Strategie-Familien (wenige Parameter): Donchian-Trend, Trend-Pullback,
 *                RSI(2)-Reversion, Volatilitäts-Ausbruch, Fehlausbruch (Turtle Soup), London-Ausbruch (nur Daytrading)
 *   simulate()   sequentieller Backtest je Markt × Strategie: Einstieg zum nächsten Eröffnungskurs, Spread + Slippage, Stop mit Kurslücke,
 *                Trailing-Stop nur enger, Daytrading = vor dem Tageswechsel flat, Swing = Übernachtfinanzierung (Annahme, s. COST)
 *   walkForward() Parameterwahl nur auf früheren Daten (verankert, 4 OOS-Abschnitte), Kosten ×1 und ×2, Bootstrap
 *   status()     APPROVED / PAPER-TEST / REJECTED nach vorab festgelegten Grenzen (GATE) – inkl. Gegenprobe über alle Märkte der Klasse
 *   size(), riskCheck()  Positionsgröße aus 1 % Risiko, Hebelgrenze, offene Risikosumme, Korrelationsgruppen, Tagesverlust, Drawdown-Notbremse
 * Grundsätze: keine erfundenen Kurse, Ergebnisse in R (Vielfache des Anfangsrisikos) nach Kosten. Keine Strategie ist gewinnsicher –
 * auch eine bestandene Prüfung ist nur ein Beleg auf vergangenen Daten.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOISwing = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  // eToro-Symbol (internalSymbolFull) je Markt; alt = weitere Schreibweisen, die der Server bei der Instrumentsuche probiert.
  // lev = eToro-Höchsthebel für Privatkunden (ESMA): Forex-Majors 30, übrige Forex/Gold 20, andere Rohstoffe 10.
  const MARKETS = {
    EURUSD: { etoro: "EURUSD", kind: "Forex", name: "EUR/USD", lev: 30, usd: { base: "EUR", quote: "USD" } },
    GBPUSD: { etoro: "GBPUSD", kind: "Forex", name: "GBP/USD", lev: 30, usd: { base: "GBP", quote: "USD" } },
    USDJPY: { etoro: "USDJPY", kind: "Forex", name: "USD/JPY", lev: 30, usd: { base: "USD", quote: "JPY" } },
    AUDUSD: { etoro: "AUDUSD", kind: "Forex", name: "AUD/USD", lev: 20, usd: { base: "AUD", quote: "USD" } },
    USDCAD: { etoro: "USDCAD", kind: "Forex", name: "USD/CAD", lev: 30, usd: { base: "USD", quote: "CAD" } },
    USDCHF: { etoro: "USDCHF", kind: "Forex", name: "USD/CHF", lev: 30, usd: { base: "USD", quote: "CHF" } },
    NZDUSD: { etoro: "NZDUSD", kind: "Forex", name: "NZD/USD", lev: 20, usd: { base: "NZD", quote: "USD" } },
    EURGBP: { etoro: "EURGBP", kind: "Forex", name: "EUR/GBP", lev: 30, usd: { base: "EUR", quote: "GBP" } },
    EURJPY: { etoro: "EURJPY", kind: "Forex", name: "EUR/JPY", lev: 30, usd: { base: "EUR", quote: "JPY" } },
    GBPJPY: { etoro: "GBPJPY", kind: "Forex", name: "GBP/JPY", lev: 30, usd: { base: "GBP", quote: "JPY" } },
    GOLD: { etoro: "GOLD", kind: "Rohstoff", name: "Gold", lev: 20, usd: { base: "XAU", quote: "USD" } },
    SILVER: { etoro: "SILVER", kind: "Rohstoff", name: "Silber", lev: 10, usd: { base: "XAG", quote: "USD" } },
    OIL: { etoro: "OIL", kind: "Rohstoff", name: "Öl (WTI)", lev: 10, usd: { base: "OIL", quote: "USD" } },
    NATGAS: { etoro: "NATGAS", alt: ["NGAS", "NATURALGAS"], kind: "Rohstoff", name: "Erdgas", lev: 10, usd: { base: "NG", quote: "USD" } },
    PLATINUM: { etoro: "PLATINUM", alt: ["XPTUSD"], kind: "Rohstoff", name: "Platin", lev: 10, usd: { base: "XPT", quote: "USD" } },
  };

  const fin = Number.isFinite;
  // Kosten-Annahmen bis zur eigenen Messung (Median der live gemessenen eToro-Spreads ersetzt sie, sobald ≥ 30 Messungen vorliegen).
  // spread in Preiseinheiten; Slippage 25 %, Stop-Slippage zusätzlich 50 % des Spreads. Finanzierung (nur über Nacht gehaltene CFDs):
  // finRate p. a. auf den Nominalwert, für Long UND Short belastet (vorsichtig, ein möglicher positiver Carry wird nicht gutgeschrieben).
  const SPREAD = { EURUSD: 0.0001, GBPUSD: 0.0002, USDJPY: 0.015, AUDUSD: 0.0001, USDCAD: 0.0002, USDCHF: 0.00015, NZDUSD: 0.00025, EURGBP: 0.00015,
    EURJPY: 0.02, GBPJPY: 0.03, GOLD: 0.45, SILVER: 0.04, OIL: 0.05, NATGAS: 0.008, PLATINUM: 1.5 };
  const COST = { slipFrac: 0.25, stopSlipFrac: 0.5, finRate: 0.06, rolloverHour: 21 };
  const GROUP = { GOLD: "Edelmetall", SILVER: "Edelmetall", PLATINUM: "Edelmetall", OIL: "Energie", NATGAS: "Energie" };
  const HORIZONS = {
    DAY: { label: "Daytrading", tfs: [3600], flatHour: 20, lastEntryHour: 18, warm: 210 },
    SWING: { label: "Swingtrading", tfs: [14400, 86400], warm: 210 },
  };
  const GATE = { minTrades: { 3600: 25, 14400: 25, 86400: 20 }, minE: 0.05, maxPBoot: 0.1, foldShare: 0.6, paperMinTrades: 10 };
  const LIMITS = { riskPct: 1, paperRiskPct: 0.5, maxOpenRiskPct: 4, maxPositions: 6, maxPerGroup: 2, maxUsdSide: 3, dailyLossPct: 3, killDdPct: 10, streakPause: 4, streakPauseH: 12, maxMarginPct: 30, maxSpreadX: 3 };

  // ───────────── Indikatoren ─────────────
  function ema(a, n) { const o = new Array(a.length).fill(NaN), k = 2 / (n + 1); let e = NaN; for (let i = 0; i < a.length; i++) { e = fin(e) ? e + k * (a[i] - e) : i === n - 1 ? a.slice(0, n).reduce((x, y) => x + y, 0) / n : NaN; o[i] = e; } return o; }
  function sma(a, n) { const o = new Array(a.length).fill(NaN); let s = 0; for (let i = 0; i < a.length; i++) { s += a[i]; if (i >= n) s -= a[i - n]; if (i >= n - 1) o[i] = s / n; } return o; }
  function sdv(a, n) { const m = sma(a, n), o = new Array(a.length).fill(NaN); for (let i = n - 1; i < a.length; i++) { let v = 0; for (let j = i - n + 1; j <= i; j++) v += (a[j] - m[i]) ** 2; o[i] = Math.sqrt(v / n); } return o; }
  function atr(bars, n) { const o = new Array(bars.length).fill(NaN); let a = NaN; for (let i = 1; i < bars.length; i++) { const b = bars[i], pc = bars[i - 1].close, tr = Math.max(b.high - b.low, Math.abs(b.high - pc), Math.abs(b.low - pc)); a = fin(a) ? a + (tr - a) / n : i >= n ? tr : NaN; if (!fin(a) && i === n) a = tr; o[i] = a; } return o; }
  function rsi(c, n) { const o = new Array(c.length).fill(NaN); let g = 0, l = 0; for (let i = 1; i < c.length; i++) { const d = c[i] - c[i - 1], up = Math.max(d, 0), dn = Math.max(-d, 0); if (i <= n) { g += up / n; l += dn / n; if (i === n) o[i] = l === 0 ? 100 : 100 - 100 / (1 + g / l); } else { g = (g * (n - 1) + up) / n; l = (l * (n - 1) + dn) / n; o[i] = l === 0 ? 100 : 100 - 100 / (1 + g / l); } } return o; }
  function rollMax(a, n) { const o = new Array(a.length).fill(NaN); for (let i = n - 1; i < a.length; i++) { let m = -Infinity; for (let j = i - n + 1; j <= i; j++) if (a[j] > m) m = a[j]; o[i] = m; } return o; }
  function rollMin(a, n) { const o = new Array(a.length).fill(NaN); for (let i = n - 1; i < a.length; i++) { let m = Infinity; for (let j = i - n + 1; j <= i; j++) if (a[j] < m) m = a[j]; o[i] = m; } return o; }

  function prepare(bars, tf) {
    const c = bars.map((b) => b.close), h = bars.map((b) => b.high), l = bars.map((b) => b.low), sd20 = sdv(c, 20), s20 = sma(c, 20);
    const I = { bars, tf, n: bars.length, c, h, l, o: bars.map((b) => b.open), atr: atr(bars, 14), ema10: ema(c, 10), ema50: ema(c, 50), ema200: ema(c, 200), sma5: sma(c, 5), sma20: s20, sma200: sma(c, 200),
      rsi2: rsi(c, 2), rsi3: rsi(c, 3), bbw: s20.map((m, i) => (m > 0 ? (4 * sd20[i]) / m : NaN)), bbUp: s20.map((m, i) => m + 2 * sd20[i]), bbLo: s20.map((m, i) => m - 2 * sd20[i]),
      hour: bars.map((b) => new Date(b.time * 1000).getUTCHours()), day: bars.map((b) => Math.floor(b.time / 86400)), cache: {} };
    return I;
  }
  const hhOf = (I, n) => I.cache["hh" + n] || (I.cache["hh" + n] = rollMax(I.h, n));
  const llOf = (I, n) => I.cache["ll" + n] || (I.cache["ll" + n] = rollMin(I.l, n));
  const bbwMinOf = (I, n) => I.cache["bw" + n] || (I.cache["bw" + n] = rollMin(I.bbw.map((x) => (fin(x) ? x : Infinity)), n));

  // ───────────── Strategien (Signal am Schluss der Kerze i, Einstieg zum nächsten Eröffnungskurs) ─────────────
  // Rückgabe: { dir, stop, target|null, trailK (ATR-Vielfaches, 0 = aus), maxBars (0 = aus), exit: Regel-Ausstieg am Kerzenschluss, why }
  const STRATS = {
    TREND: { name: "Donchian-Trend", family: "Trend", horizons: ["DAY", "SWING"], grid: [{ n: 20, k: 3 }, { n: 55, k: 3 }, { n: 20, k: 4.5 }],
      desc: "Schluss über dem höchsten Hoch der letzten n Kerzen in Richtung EMA200 → Einstieg, Stop 2 ATR, danach Chandelier-Trailing k ATR",
      signal(I, i, p) { const hh = hhOf(I, p.n)[i - 1], ll = llOf(I, p.n)[i - 1], c = I.c[i], a = I.atr[i];
        if (c > hh && c > I.ema200[i]) return { dir: 1, stop: c - 2 * a, target: null, trailK: p.k, maxBars: 0, why: `Schluss über ${p.n}-Kerzen-Hoch, über EMA200` };
        if (c < ll && c < I.ema200[i]) return { dir: -1, stop: c + 2 * a, target: null, trailK: p.k, maxBars: 0, why: `Schluss unter ${p.n}-Kerzen-Tief, unter EMA200` };
        return null; } },
    PULLBACK: { name: "Trend-Pullback", family: "Trend", horizons: ["DAY", "SWING"], grid: [{ r: 10, t: 2 }, { r: 20, t: 2 }, { r: 10, t: 3 }],
      desc: "Aufwärtstrend (EMA50 > EMA200, Schluss > EMA200) und kurzer Rücksetzer RSI(3) < r → Long; Ziel t ATR, Stop 1,5 ATR, max. 15 Kerzen (Short spiegelbildlich)",
      signal(I, i, p) { const c = I.c[i], a = I.atr[i];
        if (I.ema50[i] > I.ema200[i] && c > I.ema200[i] && I.rsi3[i] < p.r) return { dir: 1, stop: c - 1.5 * a, target: c + p.t * a, trailK: 0, maxBars: 15, why: `Rücksetzer im Aufwärtstrend (RSI3 ${I.rsi3[i].toFixed(0)})` };
        if (I.ema50[i] < I.ema200[i] && c < I.ema200[i] && I.rsi3[i] > 100 - p.r) return { dir: -1, stop: c + 1.5 * a, target: c - p.t * a, trailK: 0, maxBars: 15, why: `Erholung im Abwärtstrend (RSI3 ${I.rsi3[i].toFixed(0)})` };
        return null; } },
    REVERT: { name: "RSI(2)-Reversion", family: "Mean Reversion", horizons: ["DAY", "SWING"], grid: [{ lo: 5 }, { lo: 10 }],
      desc: "Über SMA200 und RSI(2) < lo → Long, Ausstieg bei Schluss über SMA5, Notstop 3 ATR, max. 10 Kerzen (Short spiegelbildlich)",
      signal(I, i, p) { const c = I.c[i], a = I.atr[i];
        if (c > I.sma200[i] && I.rsi2[i] < p.lo) return { dir: 1, stop: c - 3 * a, target: null, trailK: 0, maxBars: 10, exit: "sma5", why: `RSI2 ${I.rsi2[i].toFixed(0)} über SMA200` };
        if (c < I.sma200[i] && I.rsi2[i] > 100 - p.lo) return { dir: -1, stop: c + 3 * a, target: null, trailK: 0, maxBars: 10, exit: "sma5", why: `RSI2 ${I.rsi2[i].toFixed(0)} unter SMA200` };
        return null; } },
    SQUEEZE: { name: "Volatilitäts-Ausbruch", family: "Ausbruch", horizons: ["DAY", "SWING"], grid: [{ lb: 100, k: 2.5 }, { lb: 50, k: 2.5 }],
      desc: "Bollinger-Breite auf dem Tief der letzten lb Kerzen (Squeeze), dann Schluss außerhalb des Bandes → Einstieg; Stop 1,5 ATR, Trailing k ATR, max. 40 Kerzen",
      signal(I, i, p) { if (i < p.lb + 6) return null; const mn = bbwMinOf(I, p.lb), sq = Math.min(I.bbw[i - 1], I.bbw[i - 2], I.bbw[i - 3]) <= mn[i - 1] * 1.0001; if (!sq) return null;
        const c = I.c[i], a = I.atr[i];
        if (c > I.bbUp[i]) return { dir: 1, stop: c - 1.5 * a, target: null, trailK: p.k, maxBars: 40, why: "Ausbruch nach Squeeze (oben)" };
        if (c < I.bbLo[i]) return { dir: -1, stop: c + 1.5 * a, target: null, trailK: p.k, maxBars: 40, why: "Ausbruch nach Squeeze (unten)" };
        return null; } },
    SOUP: { name: "Fehlausbruch (Turtle Soup)", family: "Mean Reversion", horizons: ["DAY", "SWING"], grid: [{ n: 20, r: 1.5 }, { n: 20, r: 2.5 }],
      desc: "Neues n-Kerzen-Tief, aber Schluss wieder darüber → Long; Stop unter dem Tief, Ziel r × Risiko, max. 12 Kerzen (Short spiegelbildlich)",
      signal(I, i, p) { const pl = llOf(I, p.n)[i - 1], ph = hhOf(I, p.n)[i - 1], b = I.bars[i], a = I.atr[i];
        if (b.low < pl && b.close > pl) { const st = b.low - 0.25 * a, rk = b.close - st; if (rk > 0.3 * a && rk < 3 * a) return { dir: 1, stop: st, target: b.close + p.r * rk, trailK: 0, maxBars: 12, why: `${p.n}-Tief unterschritten und zurückerobert` }; }
        if (b.high > ph && b.close < ph) { const st = b.high + 0.25 * a, rk = st - b.close; if (rk > 0.3 * a && rk < 3 * a) return { dir: -1, stop: st, target: b.close - p.r * rk, trailK: 0, maxBars: 12, why: `${p.n}-Hoch überschritten und zurückgefallen` }; }
        return null; } },
    MOMO: { name: "Zeitreihen-Momentum", family: "Trend", horizons: ["SWING"], grid: [{ n: 60 }, { n: 120 }],
      desc: "Rendite der letzten n Kerzen wechselt das Vorzeichen (und EMA50 zeigt in dieselbe Richtung) → Einstieg in Richtung der Rendite; Ausstieg beim Gegenwechsel, Stop 3 ATR, Trailing 4 ATR",
      signal(I, i, p) { if (i <= p.n + 1) return null; const r0 = I.c[i] / I.c[i - p.n] - 1, r1 = I.c[i - 1] / I.c[i - 1 - p.n] - 1, sl = I.ema50[i] - I.ema50[i - 5], a = I.atr[i], c = I.c[i];
        if (r0 > 0 && r1 <= 0 && sl > 0) return { dir: 1, stop: c - 3 * a, target: null, trailK: 4, maxBars: 0, exit: "mom" + p.n, why: `${p.n}-Kerzen-Rendite dreht positiv` };
        if (r0 < 0 && r1 >= 0 && sl < 0) return { dir: -1, stop: c + 3 * a, target: null, trailK: 4, maxBars: 0, exit: "mom" + p.n, why: `${p.n}-Kerzen-Rendite dreht negativ` };
        return null; } },
    LONDON: { name: "London-Ausbruch", family: "Ausbruch", horizons: ["DAY"], tfs: [3600], grid: [{ r: 1.5 }, { r: 2 }],
      desc: "Spanne der Asien-Sitzung (00–07 UTC); Schluss außerhalb zwischen 07 und 12 UTC → Einstieg, Stop Mitte der Spanne, Ziel r × Risiko, ein Trade je Tag, Tagesende flat",
      signal(I, i, p) { if (I.tf !== 3600) return null; const hr = I.hour[i], d = I.day[i]; if (hr < 7 || hr > 11) return null;
        let hi = -Infinity, lo = Infinity, k = 0, j = i;
        for (; j >= 0 && I.day[j] === d; j--) if (I.hour[j] < 7) { hi = Math.max(hi, I.h[j]); lo = Math.min(lo, I.l[j]); k++; }
        if (k < 5) return null;
        for (let x = j + 1; x < i; x++) if (I.hour[x] >= 7 && (I.c[x] > hi || I.c[x] < lo)) return null; // nur der erste Ausbruch des Tages
        const c = I.c[i], a = I.atr[i], mid = (hi + lo) / 2;
        if (c > hi) { const rk = c - mid; if (rk > 0.3 * a && rk < 2.5 * a) return { dir: 1, stop: mid, target: c + p.r * rk, trailK: 0, maxBars: 0, why: "Ausbruch über die Asien-Spanne" }; }
        if (c < lo) { const rk = mid - c; if (rk > 0.3 * a && rk < 2.5 * a) return { dir: -1, stop: mid, target: c - p.r * rk, trailK: 0, maxBars: 0, why: "Ausbruch unter die Asien-Spanne" }; }
        return null; } },
  };
  const stratsFor = (horizon, tf) => Object.keys(STRATS).filter((k) => STRATS[k].horizons.includes(horizon) && (!STRATS[k].tfs || STRATS[k].tfs.includes(tf)));

  // ───────────── Kosten ─────────────
  /** Kosten je Einheit (Preiseinheiten): Spread + Slippage bei Ein- und Ausstieg, beim Stop zusätzliche Slippage. */
  function costPU(spread, stopExit, mult) { const m = mult || 1; return m * (spread * (1 + 2 * COST.slipFrac) + (stopExit ? spread * COST.stopSlipFrac : 0)); }
  /** Anzahl belasteter Übernachtungen zwischen Ein- und Ausstieg (Rollover 21 UTC; freitags ×3 fürs Wochenende, Sa/So kein Rollover). */
  function nights(t0, t1) {
    let n = 0; for (let d = Math.floor(t0 / 86400); d * 86400 <= t1; d++) { const r = d * 86400 + COST.rolloverHour * 3600; if (r <= t0 || r > t1) continue; const wd = new Date(r * 1000).getUTCDay(); n += wd === 5 ? 3 : wd === 0 || wd === 6 ? 0 : 1; }
    return n;
  }
  const finPU = (price, n, mult, rate) => (mult || 1) * price * (rate == null ? COST.finRate : rate) / 365 * n;

  // ───────────── Positionsverwaltung (Backtest und live) ─────────────
  /** Am Kerzenschluss: Trailing-Stop nachziehen (nur enger), Regel- und Zeitausstieg prüfen. → { stop, exit: Grund|null } */
  function onClose(pos, I, i) {
    let stop = pos.stop, exit = null; const a = I.atr[i], c = I.c[i];
    pos.best = pos.dir === 1 ? Math.max(pos.best, c) : Math.min(pos.best, c);
    if (pos.trailK > 0 && fin(a)) { const t = pos.best - pos.dir * pos.trailK * a; if ((t - stop) * pos.dir > 0) stop = t; }
    if (pos.exit === "sma5" && fin(I.sma5[i]) && (c - I.sma5[i]) * pos.dir > 0) exit = "Schluss jenseits SMA5 (Ziel der Reversion)";
    if (!exit && /^mom\d+$/.test(pos.exit || "")) { const n = +pos.exit.slice(3); if (i > n && (c / I.c[i - n] - 1) * pos.dir < 0) exit = `${n}-Kerzen-Rendite hat gedreht`; }
    if (!exit && pos.maxBars > 0 && i - pos.sigIdx >= pos.maxBars) exit = `Zeitausstieg nach ${pos.maxBars} Kerzen`;
    return { stop, exit };
  }
  /** Daytrading: nach Tagesende-Stunde oder an einem neuen Tag flat; keine Einstiege nach lastEntryHour. */
  const dayFlatAt = (I, j, entDay, H) => I.hour[j] >= H.flatHour || I.day[j] !== entDay;

  /**
   * Backtest einer Strategie mit festen Parametern auf einem Markt. opt: { horizon, spread, costMult }.
   * Ein Trade je Zeitpunkt, Einstieg am Eröffnungskurs der Folgekerze. Ergebnis je Trade in R = Netto-Bewegung / Anfangsrisiko.
   */
  function simulate(I, key, p, opt) {
    const S = STRATS[key], H = HORIZONS[opt.horizon], cm = opt.costMult || 1, sp = opt.spread, out = [], day = opt.horizon === "DAY";
    let pos = null;
    const close = (j, px, reason, stopHit) => {
      const t1 = I.bars[j].time + (pos.atOpen ? 0 : I.tf), n = day ? 0 : nights(pos.t0, t1);
      const gross = pos.dir * (px - pos.entry), cost = costPU(sp, stopHit, cm), fn = finPU(pos.entry, n, cm, opt.finRate), r = (gross - cost - fn) / pos.risk;
      out.push({ sig: pos.sigIdx, t: pos.t0, t1, dir: pos.dir, entry: pos.entry, exit: px, risk: pos.risk, r, gross: gross / pos.risk, costR: (cost + fn) / pos.risk, nights: n, bars: j - pos.sigIdx, reason });
      pos = null;
    };
    for (let i = Math.max(H.warm, 2); i < I.n; i++) {
      if (pos && i > pos.sigIdx) { // Kerze i läuft: Tagesende, Kurslücke, Stop, Ziel (Stop zuerst, falls beides in einer Kerze)
        const b = I.bars[i];
        if (pos.pend) { pos.atOpen = true; close(i, b.open, pos.pend, false); }
        else if (day && dayFlatAt(I, i, pos.day, H)) { pos.atOpen = true; close(i, b.open, "Tagesende (Daytrading flat)", false); }
        else if ((b.open - pos.stop) * pos.dir <= 0) { pos.atOpen = true; close(i, b.open, "Stop (Kurslücke)", true); }
        else if ((pos.dir === 1 ? b.low <= pos.stop : b.high >= pos.stop)) close(i, pos.stop, pos.stop === pos.stop0 ? "Stop" : "Trailing-Stop", true);
        else if (pos.target != null && (pos.dir === 1 ? b.high >= pos.target : b.low <= pos.target)) close(i, pos.target, "Ziel", false);
        if (pos) { const u = onClose(pos, I, i); pos.stop = u.stop; if (u.exit) pos.pend = u.exit; }
      }
      if (!pos && i + 1 < I.n && fin(I.atr[i]) && I.atr[i] > 0) {
        if (day && (I.hour[i + 1] > H.lastEntryHour || I.day[i + 1] !== I.day[i])) continue;
        const sg = S.signal(I, i, p); if (!sg) continue;
        const e = I.o[i + 1]; if ((e - sg.stop) * sg.dir <= 0) continue; // Kurslücke über den Stop hinaus → kein Einstieg
        if (sg.target != null && (sg.target - e) * sg.dir <= 0) continue;
        pos = { sigIdx: i, t0: I.bars[i + 1].time, day: I.day[i + 1], dir: sg.dir, entry: e, stop: sg.stop, stop0: sg.stop, target: sg.target, trailK: sg.trailK, maxBars: sg.maxBars, exit: sg.exit, risk: Math.abs(e - sg.stop), best: e, pend: null };
        // Einstiegskerze selbst: Stop/Ziel können schon in ihr liegen
        const b = I.bars[i + 1];
        if ((pos.dir === 1 ? b.low <= pos.stop : b.high >= pos.stop)) { close(i + 1, pos.stop, "Stop", true); continue; }
        if (pos.target != null && (pos.dir === 1 ? b.high >= pos.target : b.low <= pos.target)) { close(i + 1, pos.target, "Ziel", false); continue; }
        if (day && I.hour[i + 1] >= H.flatHour) { close(i + 1, b.close, "Tagesende (Daytrading flat)", false); continue; }
        const u = onClose(pos, I, i + 1); pos.stop = u.stop; if (u.exit) pos.pend = u.exit;
        i++; // Kerze i+1 ist verarbeitet
      }
    }
    return out;
  }

  // ───────────── Statistik ─────────────
  function rng(seed) { let s = seed >>> 0 || 1; return () => { s ^= s << 13; s >>>= 0; s ^= s >> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; }; }
  function stats(tr, boot) {
    const r = tr.map((t) => t.r), n = r.length; if (!n) return { n: 0, E: null, sd: null, wr: null, pf: null, sum: 0, maxDd: 0, lcb: null, pBoot: null };
    const sum = r.reduce((a, b) => a + b, 0), E = sum / n, sd = n > 1 ? Math.sqrt(r.reduce((a, b) => a + (b - E) ** 2, 0) / (n - 1)) : null;
    const w = r.filter((x) => x > 0), lo = r.filter((x) => x <= 0), gw = w.reduce((a, b) => a + b, 0), gl = -lo.reduce((a, b) => a + b, 0);
    let eq = 0, pk = 0, dd = 0; for (const x of r) { eq += x; pk = Math.max(pk, eq); dd = Math.max(dd, pk - eq); }
    let pBoot = null; if (boot && n >= 5) { const R = rng(n * 7919 + Math.round(sum * 1000)); let le = 0; for (let k = 0; k < 500; k++) { let s = 0; for (let j = 0; j < n; j++) s += r[Math.floor(R() * n)]; if (s <= 0) le++; } pBoot = le / 500; }
    const avgHold = tr.reduce((a, t) => a + (t.t1 - t.t), 0) / n / 3600;
    return { n, E, sd, wr: w.length / n, pf: gl > 0 ? gw / gl : null, sum, maxDd: dd, lcb: sd != null ? E - sd / Math.sqrt(n) : null, pBoot, costR: tr.reduce((a, t) => a + t.costR, 0) / n, avgHoldH: avgHold };
  }

  /**
   * Walk-Forward je Markt × Strategie: erste 40 % der Signale nur zum Lernen, danach 4 OOS-Abschnitte; vor jedem Abschnitt werden die
   * Parameter nur aus den Trades davor gewählt (höchste untere Schranke E − sd/√n). OOS bei Kosten ×1 und ×2 mit denselben Parametern.
   * live = Parameterwahl auf allen Daten (für den Live-Handel).
   */
  function walkForward(I, key, opt) {
    const S = STRATS[key], H = HORIZONS[opt.horizon], w = Math.max(H.warm, 2), span = I.n - w;
    const runs = S.grid.map((p) => ({ p, t1: simulate(I, key, p, Object.assign({}, opt, { costMult: 1 })), t2: simulate(I, key, p, Object.assign({}, opt, { costMult: 2 })) }));
    const cut = [0.4, 0.55, 0.7, 0.85, 1].map((f) => w + Math.floor(f * span)), oos = [], oos2 = [], folds = [];
    const pick = (to) => { let best = runs[0], bs = -Infinity; for (const r of runs) { const st = stats(r.t1.filter((t) => t.sig < to)); const sc = st.n >= 3 ? st.lcb != null ? st.lcb : st.E : -Infinity; if (sc > bs) { bs = sc; best = r; } } return best; };
    for (let k = 0; k < 4; k++) {
      const a = cut[k], b = cut[k + 1], r = pick(a), f1 = r.t1.filter((t) => t.sig >= a && t.sig < b), f2 = r.t2.filter((t) => t.sig >= a && t.sig < b);
      oos.push(...f1); oos2.push(...f2); const st = stats(f1); folds.push({ p: r.p, n: st.n, E: st.E, from: I.bars[a].time, to: I.bars[Math.min(b, I.n - 1)].time });
    }
    const live = pick(I.n), all = stats(live.t1);
    let noFin = null; if (opt.horizon === "SWING") { const t0 = []; for (let k = 0; k < 4; k++) { const r = pick(cut[k]); t0.push(...simulate(I, key, r.p, Object.assign({}, opt, { costMult: 1, finRate: 0 })).filter((t) => t.sig >= cut[k] && t.sig < cut[k + 1])); } noFin = stats(t0); }
    return { oos: stats(oos, true), oos2: stats(oos2), folds, posFolds: folds.filter((f) => f.n > 0 && f.E > 0).length, foldsWith: folds.filter((f) => f.n > 0).length, live: live.p, full: all, noFin, trades: oos };
  }
  /** Freigabe-Status. pooled = OOS-Statistik derselben Strategie über alle Märkte der Klasse (Schutz vor Rosinenpicken). */
  function status(wf, tf, pooled) {
    const o = wf.oos, why = [], min = GATE.minTrades[tf] || 25;
    if (o.n < min) why.push(`OOS-Trades ${o.n} < ${min}`);
    if (!(o.E >= GATE.minE)) why.push(`OOS-Erwartungswert ${o.E == null ? "–" : o.E.toFixed(3)} R < ${GATE.minE} R`);
    if (!(wf.oos2.E > 0)) why.push("bei doppelten Kosten nicht positiv");
    if (!(o.pBoot != null && o.pBoot <= GATE.maxPBoot)) why.push(`Bootstrap P(E ≤ 0) ${o.pBoot == null ? "–" : o.pBoot.toFixed(2)} > ${GATE.maxPBoot}`);
    if (!(wf.foldsWith && wf.posFolds >= Math.ceil(GATE.foldShare * wf.foldsWith))) why.push(`nur ${wf.posFolds}/${wf.foldsWith} OOS-Abschnitte positiv`);
    if (!(pooled && pooled.E > 0)) why.push("über alle Märkte der Klasse nicht positiv");
    if (!why.length) return { status: "APPROVED", why };
    if (o.n >= GATE.paperMinTrades && o.E > 0 && wf.oos2.E > -0.05 && pooled && pooled.E > 0) return { status: "PAPER-TEST", why };
    return { status: "REJECTED", why };
  }

  // ───────────── Größe und Risiko (live) ─────────────
  const classOf = (m) => (MARKETS[m] && MARKETS[m].kind === "Forex" ? "Forex" : "Rohstoff");
  /** USD-Richtung einer Position: +1 = Long USD, −1 = Short USD, 0 = ohne USD (Kreuzkurs). Rohstoffe in USD: Long Rohstoff ≈ Short USD. */
  function usdSide(m, dir) { const u = (MARKETS[m] || {}).usd || {}; return u.quote === "USD" ? -dir : u.base === "USD" ? dir : 0; }
  /** Umrechnung Quote-Währung → USD aus aktuellen Kursen (px: Markt → Mittelkurs). null, wenn kein Kurs. */
  function quoteToUsd(m, px) {
    const q = ((MARKETS[m] || {}).usd || {}).quote; if (q === "USD") return 1;
    const via = { JPY: ["USDJPY", -1], CAD: ["USDCAD", -1], CHF: ["USDCHF", -1], GBP: ["GBPUSD", 1] }[q]; if (!via || !(px[via[0]] > 0)) return null;
    return via[1] === 1 ? px[via[0]] : 1 / px[via[0]];
  }
  /** Einheiten so, dass Verlust am Stop inkl. Kosten = riskPct des Kontos; Marge ≤ maxMarginPct; Hebel ≤ eToro-Höchsthebel. */
  function size(o) {
    const L = Object.assign({}, LIMITS, o.limits || {}), q = o.q2u; if (!(q > 0) || !(o.stopDist > 0)) return { ok: false, why: "keine Umrechnung/Stopweite" };
    const riskUsd = o.balance * o.riskPct / 100, perUnit = (o.stopDist + costPU(o.spread, true, 1)) * q, units = riskUsd / perUnit;
    let notional = units * o.price * q, margin = notional / o.lev, u = units;
    const capM = o.balance * L.maxMarginPct / 100; if (margin > capM) { u = units * capM / margin; notional = u * o.price * q; margin = capM; }
    if (margin < (o.minMargin || 10)) return { ok: false, why: `Marge ${margin.toFixed(2)} USD unter eToro-Mindestbetrag ${o.minMargin || 10} USD`, margin };
    return { ok: true, units: u, notional, margin, riskUsd: u * perUnit };
  }
  /** Unabhängige Risikoprüfung vor jeder Order. acct: { balance, peak, dayStart, positions, closed, pauseUntil, killed } */
  function riskCheck(acct, cand, o) {
    const L = Object.assign({}, LIMITS, o.limits || {}), why = [], pos = acct.positions || [];
    if (acct.killed) why.push(["RISK", "Notbremse aktiv (Drawdown-Grenze)"]);
    if ((acct.peak - acct.balance) / acct.peak * 100 >= L.killDdPct) why.push(["RISK", `Drawdown ≥ ${L.killDdPct} %`]);
    if (acct.dayStart && (acct.dayStart - acct.balance) / acct.dayStart * 100 >= L.dailyLossPct) why.push(["RISK", `Tagesverlust ≥ ${L.dailyLossPct} %`]);
    if (acct.pauseUntil && o.now < acct.pauseUntil) why.push(["RISK", `Pause nach ${L.streakPause} Verlusten in Folge`]);
    if (pos.some((p) => p.market === cand.market)) why.push(["BUSY", "Markt hat schon eine offene Position"]);
    if (pos.length >= L.maxPositions) why.push(["RISK", `höchstens ${L.maxPositions} offene Positionen`]);
    const openRisk = pos.reduce((a, p) => a + (p.riskUsd || 0), 0); if ((openRisk + cand.riskUsd) / acct.balance * 100 > L.maxOpenRiskPct + 1e-9) why.push(["RISK", `offenes Risiko > ${L.maxOpenRiskPct} %`]);
    const g = GROUP[cand.market]; if (g && pos.filter((p) => GROUP[p.market] === g).length >= L.maxPerGroup) why.push(["CORR", `höchstens ${L.maxPerGroup} Positionen in ${g}`]);
    const us = usdSide(cand.market, cand.dir); if (us && pos.filter((p) => usdSide(p.market, p.dir) === us).length >= L.maxUsdSide) why.push(["CORR", `höchstens ${L.maxUsdSide} Positionen in dieselbe USD-Richtung`]);
    if (cand.spreadNow > 0 && cand.spreadMed > 0 && cand.spreadNow > L.maxSpreadX * cand.spreadMed) why.push(["SPREAD", `Spread ${cand.spreadNow} > ${L.maxSpreadX}× Median`]);
    if (o.dataOk === false) why.push(["DATA", o.dataWhy || "keine frischen Kurse"]);
    return { ok: !why.length, why };
  }

  return { MARKETS, SPREAD, COST, GROUP, HORIZONS, GATE, LIMITS, STRATS, stratsFor, prepare, simulate, onClose, stats, walkForward, status, costPU, nights, finPU, size, riskCheck, usdSide, quoteToUsd, classOf, ema, sma, atr, rsi };
});
