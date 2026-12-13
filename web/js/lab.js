/*
 * lab.js – Strategy Lab: Backtester, rekonstruierte Strategien, Validierung, Regime-Engine.
 * Browser: window.TOILab · Node: module.exports. Benötigt toi-engine.js (TOI) für die Strategie "toi-core".
 *
 * AUSFÜHRUNGSREGELN (konservativ, unverhandelbar):
 *  · Entscheidung nur mit Daten bis einschließlich Kerze i (Schlusskurs).
 *  · Ausführung frühestens zur ERÖFFNUNG von Kerze i+1 (kein Fill zum Signal-Schlusskurs).
 *  · Stop und Ziel in derselben Kerze → Stop zählt zuerst. Gap über den Stop → Ausführung zur Eröffnung (schlechter Kurs).
 *  · Kosten je Seite: halber Spread + Slippage (+ Kommission); Stop-Ausstiege zusätzlich Slippage.
 *  · Ergebnisse in R (Vielfache des Anfangsrisikos inkl. Kosten) – unabhängig von Kontogröße und Hebel.
 */
(function (root, factory) {
  const api = factory(root.TOI || (typeof require === "function" ? require("../toi-engine.js") : null), root.TOIPatterns || (typeof require === "function" ? require("./patterns.js") : null));
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOILab = api;
})(typeof self !== "undefined" ? self : this, function (TOI, PAT) {
  "use strict";
  const NA = NaN, na = (x) => x === null || x === undefined || Number.isNaN(x);

  // ───────────── Indikator-Hilfen (kausal) ─────────────
  const I = TOI._internals;
  function rollMax(a, n) { const o = new Array(a.length).fill(NA); for (let i = n - 1; i < a.length; i++) { let m = -Infinity; for (let j = i - n + 1; j <= i; j++) m = Math.max(m, a[j]); o[i] = m; } return o; }
  function rollMin(a, n) { const o = new Array(a.length).fill(NA); for (let i = n - 1; i < a.length; i++) { let m = Infinity; for (let j = i - n + 1; j <= i; j++) m = Math.min(m, a[j]); o[i] = m; } return o; }
  function argMinBack(a, i, n) { let m = Infinity, k = -1; for (let j = i - n + 1; j <= i; j++) if (a[j] < m) { m = a[j]; k = j; } return k; }
  function argMaxBack(a, i, n) { let m = -Infinity, k = -1; for (let j = i - n + 1; j <= i; j++) if (a[j] > m) { m = a[j]; k = j; } return k; }
  const utcH = (t) => { const d = new Date(t * 1000); return d.getUTCHours() + d.getUTCMinutes() / 60; };
  const dayKey = (t) => Math.floor(t / 86400);

  // ───────────── Regime-Engine ─────────────
  /**
   * Messbare Regime je Kerze (gleichzeitig möglich):
   *  TRENDING   Effizienz-Ratio (Kaufman, 20) ≥ 0,35
   *  RANGE      Effizienz-Ratio ≤ 0,20
   *  TRANSITION dazwischen oder Strukturwechsel in den letzten 5 Kerzen
   *  HIGH_VOL   ATR-Perzentil (200 Kerzen) ≥ 80 %
   *  LOW_VOL    ATR-Perzentil ≤ 20 %
   *  UNKNOWN    zu wenig Historie
   *  EVENT_RISK wird NICHT gemeldet: kein Eventkalender angebunden (ehrlich: unbekannt)
   * confidence = Abstand zur nächsten Schwelle (0–1), KEINE Gewinnwahrscheinlichkeit.
   */
  function regimes(bars, atrArr, structArr) {
    const n = bars.length, c = bars.map((b) => b.close), out = new Array(n);
    const atr = atrArr || I.atr(bars, 14);
    for (let i = 0; i < n; i++) {
      if (i < 200 || na(atr[i])) { out[i] = { labels: ["UNKNOWN"], er: NA, volPct: NA, confidence: 0 }; continue; }
      let path = 0; for (let k = i - 19; k <= i; k++) path += Math.abs(c[k] - c[k - 1]);
      const er = path > 0 ? Math.abs(c[i] - c[i - 20]) / path : 0;
      let below = 0; for (let k = i - 199; k <= i; k++) if (atr[k] < atr[i]) below++;
      const volPct = below / 200;
      const labels = [];
      if (er >= 0.35) labels.push("TRENDING"); else if (er <= 0.2) labels.push("RANGE"); else labels.push("TRANSITION");
      if (structArr && i >= 5 && structArr[i] !== structArr[i - 5] && !labels.includes("TRANSITION")) labels.push("TRANSITION");
      if (volPct >= 0.8) labels.push("HIGH_VOL"); else if (volPct <= 0.2) labels.push("LOW_VOL");
      const dEr = Math.min(Math.abs(er - 0.35), Math.abs(er - 0.2)), dV = Math.min(Math.abs(volPct - 0.8), Math.abs(volPct - 0.2));
      out[i] = { labels, er, volPct, dir: c[i] > c[i - 20] ? 1 : -1, confidence: Math.min(1, Math.min(dEr / 0.15, dV / 0.2)) };
    }
    return out;
  }

  // ───────────── Strategien (rekonstruiert) ─────────────
  /*
   * Schnittstelle: { id, version, name, defaults, grid, tfs, prepare(bars, p, ctx) → state, decide(st, i, pos) → Order | null }
   * Order Einstieg: { side: "entry", dir, stop, targets: [{ r, frac }], maxBars, tag }  (Ausführung zur Eröffnung i+1)
   * Order Ausstieg: { side: "exit", reason }                                             (Ausführung zur Eröffnung i+1)
   */
  const STRATEGIES = {};

  // 1) TOI-Core – die eigene Engine (Signale wie in App/Pine), Ausstieg ½ @1R, Rest @2R, Stop → Einstand
  STRATEGIES["toi-core"] = {
    id: "toi-core", version: "1.5", name: "TOI-Core (EMA-Stack · Struktur · Score · Trigger)",
    defaults: { threshold: 60, minEdge: 20 }, grid: { threshold: [55, 60, 65, 70], minEdge: [10, 20, 30] },
    prepare(bars, p, ctx) {
      const prof = TOI.profileFor(ctx.tf, { goldHours: !!ctx.goldHours, threshold: p.threshold, minEdge: p.minEdge });
      const out = TOI.run(bars, prof), sig = new Map();
      for (const s of out.signals) sig.set(s.time, s);
      return { bars, sig, evalBars: prof.evalBars };
    },
    decide(st, i, pos) {
      if (pos) return null;
      const s = st.sig.get(st.bars[i].time); if (!s) return null;
      return { side: "entry", dir: s.dir, stop: s.sl, targets: [{ r: 1, frac: 0.5, be: true }, { r: 2, frac: 0.5 }], maxBars: st.evalBars, tag: s.setup || "" };
    },
  };

  // 2) Donchian-Breakout nach den Turtle-Regeln (Curtis Faith, „Way of the Turtle“, 2007)
  STRATEGIES["turtle-donchian"] = {
    id: "turtle-donchian", version: "1.0", name: "Turtle / Donchian-Breakout",
    defaults: { entryN: 20, exitN: 10, stopN: 2 }, grid: { entryN: [20, 55], exitN: [10, 20], stopN: [2, 3] },
    prepare(bars, p) {
      const h = bars.map((b) => b.high), l = bars.map((b) => b.low);
      return { bars, hiE: rollMax(h, p.entryN), loE: rollMin(l, p.entryN), hiX: rollMax(h, p.exitN), loX: rollMin(l, p.exitN), atr: I.atr(bars, 20), p };
    },
    decide(st, i, pos) {
      if (i < 1) return null;
      const b = st.bars[i];
      if (pos) {
        if (pos.dir === 1 && b.close < st.loX[i - 1]) return { side: "exit", reason: `${st.p.exitN}-Tief-Ausbruch` };
        if (pos.dir === -1 && b.close > st.hiX[i - 1]) return { side: "exit", reason: `${st.p.exitN}-Hoch-Ausbruch` };
        return null;
      }
      const N = st.atr[i]; if (na(N) || na(st.hiE[i - 1])) return null;
      if (b.close > st.hiE[i - 1]) return { side: "entry", dir: 1, stop: b.close - st.p.stopN * N, targets: [], maxBars: 0, tag: "Breakout" };
      if (b.close < st.loE[i - 1]) return { side: "entry", dir: -1, stop: b.close + st.p.stopN * N, targets: [], maxBars: 0, tag: "Breakout" };
      return null;
    },
  };

  // 3) RSI(2) Mean Reversion (Larry Connors & Cesar Alvarez, „Short Term Trading Strategies That Work“, 2008)
  STRATEGIES["rsi2-connors"] = {
    id: "rsi2-connors", version: "1.0", name: "RSI(2) Mean Reversion (Connors)",
    defaults: { rsiLo: 10, exitSma: 5, stopAtr: 3 }, grid: { rsiLo: [5, 10, 15], exitSma: [5, 10], stopAtr: [3] },
    prepare(bars, p) {
      const c = bars.map((b) => b.close);
      return { bars, rsi: I.rsi(c, 2), s200: I.sma(c, 200), sx: I.sma(c, p.exitSma), atr: I.atr(bars, 14), p };
    },
    decide(st, i, pos) {
      const c = st.bars[i].close;
      if (pos) {
        if (pos.dir === 1 && c > st.sx[i]) return { side: "exit", reason: `Schluss über SMA${st.p.exitSma}` };
        if (pos.dir === -1 && c < st.sx[i]) return { side: "exit", reason: `Schluss unter SMA${st.p.exitSma}` };
        return null;
      }
      if ([st.rsi[i], st.s200[i], st.sx[i], st.atr[i]].some(na)) return null;
      // Abweichung vom Original: Katastrophen-Stop (Original ohne Stop) – Pflicht der Risk-Engine
      if (c > st.s200[i] && st.rsi[i] < st.p.rsiLo) return { side: "entry", dir: 1, stop: c - st.p.stopAtr * st.atr[i], targets: [], maxBars: 10, tag: "Mean Reversion" };
      if (c < st.s200[i] && st.rsi[i] > 100 - st.p.rsiLo) return { side: "entry", dir: -1, stop: c + st.p.stopAtr * st.atr[i], targets: [], maxBars: 10, tag: "Mean Reversion" };
      return null;
    },
  };

  // 4) Opening Range Breakout (Konzept: Toby Crabel 1990; generische Rekonstruktion für Gold-Sessions)
  STRATEGIES["orb-session"] = {
    id: "orb-session", version: "1.0", name: "Opening Range Breakout (London/New York)",
    tfs: [300, 900, 1800], defaults: { open: 7, orMin: 60, targetR: 2 }, grid: { open: [7, 13.5], orMin: [30, 60], targetR: [1.5, 2, 3] },
    prepare(bars, p, ctx) { return { bars, p, tf: ctx.tf, day: null, hi: NA, lo: NA, traded: false, atr: I.atr(bars, 14) }; },
    decide(st, i, pos) {
      const b = st.bars[i], h = utcH(b.time), d = dayKey(b.time), p = st.p, end = p.open + p.orMin / 60;
      if (d !== st.day) { st.day = d; st.hi = NA; st.lo = NA; st.traded = false; }
      if (pos) return h >= Math.min(p.open + 7, 20.5) ? { side: "exit", reason: "Session-Ende" } : null;
      if (h >= p.open && h + st.tf / 3600 <= end + 1e-9) { st.hi = na(st.hi) ? b.high : Math.max(st.hi, b.high); st.lo = na(st.lo) ? b.low : Math.min(st.lo, b.low); return null; }
      if (st.traded || na(st.hi) || h < end || h >= p.open + 4) return null;
      const range = st.hi - st.lo; if (!(range > 0) || na(st.atr[i]) || range < 0.3 * st.atr[i]) return null;
      if (b.close > st.hi) { st.traded = true; return { side: "entry", dir: 1, stop: st.lo, targets: [{ r: p.targetR, frac: 1 }], maxBars: 0, tag: "ORB" }; }
      if (b.close < st.lo) { st.traded = true; return { side: "entry", dir: -1, stop: st.hi, targets: [{ r: p.targetR, frac: 1 }], maxBars: 0, tag: "ORB" }; }
      return null;
    },
  };

  // 5) Turtle Soup / Liquidity Sweep (Linda Raschke & Larry Connors, „Street Smarts“, 1995)
  STRATEGIES["turtle-soup"] = {
    id: "turtle-soup", version: "1.0", name: "Turtle Soup / Liquidity Sweep",
    defaults: { n: 20, minAge: 4, targetR: 2, maxBars: 6 }, grid: { n: [20, 55], minAge: [4], targetR: [1.5, 2, 3], maxBars: [6, 12] },
    prepare(bars, p) { return { bars, l: bars.map((b) => b.low), h: bars.map((b) => b.high), atr: I.atr(bars, 14), p }; },
    decide(st, i, pos) {
      const p = st.p; if (pos || i < p.n + 1 || na(st.atr[i])) return null;
      const b = st.bars[i];
      // Algorithmische Definition „Sweep“: neues n-Tief unter dem vorherigen n-Tief (mind. minAge Kerzen alt) und Schluss wieder darüber
      const kL = argMinBack(st.l, i - 1, p.n), prevLow = st.l[kL];
      if (b.low < prevLow && i - kL >= p.minAge && b.close > prevLow) return { side: "entry", dir: 1, stop: b.low - 0.1 * st.atr[i], targets: [{ r: p.targetR, frac: 1 }], maxBars: p.maxBars, tag: "Liquidity Sweep" };
      const kH = argMaxBack(st.h, i - 1, p.n), prevHigh = st.h[kH];
      if (b.high > prevHigh && i - kH >= p.minAge && b.close < prevHigh) return { side: "entry", dir: -1, stop: b.high + 0.1 * st.atr[i], targets: [{ r: p.targetR, frac: 1 }], maxBars: p.maxBars, tag: "Liquidity Sweep" };
      return null;
    },
  };

  // 6) Chart-Formationen (web/js/patterns.js): Einstieg nach bestätigtem Ausbruch, Stop = Formations-Stop, Ziel = Kursziel der Formation.
  //    Eine Strategie je Formationstyp; Parameter = Swing-Stärke k (Erkennungsempfindlichkeit).
  if (PAT) for (const type of PAT.TYPES) {
    const c = PAT.CATALOG[type];
    STRATEGIES["pattern-" + type] = {
      id: "pattern-" + type, version: PAT.VERSION, name: "Formation: " + c.name, pattern: type,
      defaults: { k: 4 }, grid: { k: [3, 4, 6] },
      prepare(bars, p) {
        const res = PAT.scan(bars, { k: p.k, types: [type] }), byB = new Map();
        for (const x of res.patterns) if (x.bIdx !== undefined) byB.set(x.bIdx, x);
        return { bars, byB };
      },
      decide(st, i, pos) {
        if (pos) return null;
        const x = st.byB.get(i); if (!x) return null;
        const c0 = st.bars[i].close, risk = Math.abs(c0 - x.stop);
        if (!(risk > 0) || (x.dir === 1 ? x.stop >= c0 : x.stop <= c0)) return null;
        const r = x.dir * (x.target - c0) / risk; if (!(r > 0)) return null;
        return { side: "entry", dir: x.dir, stop: x.stop, targets: [{ r, frac: 1 }], maxBars: 2 * Math.max(10, x.width), tag: c.name, patternId: x.id };
      },
    };
  }

  // 7) Momentum (Zeitreihen-Momentum, angelehnt an Moskowitz/Ooi/Pedersen 2012, intraday adaptiert – Regeln eigene Übersetzung)
  STRATEGIES["momentum"] = {
    id: "momentum", version: "1.0", name: "Momentum (ROC + 20er-Hoch/Tief + EMA50)",
    defaults: { roc: 10, brk: 20, stopAtr: 2 }, grid: { roc: [10, 20], brk: [20, 40], stopAtr: [1.5, 2.5] },
    prepare(bars, p) {
      const c = bars.map((b) => b.close);
      return { bars, c, e50: I.ema(c, 50), e20: I.ema(c, 20), atr: I.atr(bars, 14), hi: rollMax(c, p.brk), lo: rollMin(c, p.brk), p };
    },
    decide(st, i, pos) {
      const p = st.p; if (i < Math.max(p.roc, p.brk) + 1) return null;
      const c = st.c[i], roc = c - st.c[i - p.roc];
      if (pos) { if (pos.dir === 1 && c < st.e20[i]) return { side: "exit", reason: "Schluss unter EMA20" }; if (pos.dir === -1 && c > st.e20[i]) return { side: "exit", reason: "Schluss über EMA20" }; return null; }
      if (c >= st.hi[i - 1] && roc > 0 && c > st.e50[i]) return { side: "entry", dir: 1, stop: c - p.stopAtr * st.atr[i], targets: [], maxBars: 0, tag: "Momentum" };
      if (c <= st.lo[i - 1] && roc < 0 && c < st.e50[i]) return { side: "entry", dir: -1, stop: c + p.stopAtr * st.atr[i], targets: [], maxBars: 0, tag: "Momentum" };
      return null;
    },
  };
  // 8) VWAP-Reversion: Rückkehr zum Tages-VWAP nach Überdehnung (Praxisregel, Evidenzklasse D)
  STRATEGIES["vwap-reversion"] = {
    id: "vwap-reversion", version: "1.0", name: "VWAP-Reversion (Überdehnung + RSI)",
    defaults: { k: 2, rsiLo: 30, stopAtr: 1 }, grid: { k: [1.5, 2, 2.5], rsiLo: [25, 30] },
    prepare(bars, p) { const c = bars.map((b) => b.close); return { bars, c, vw: I.vwapDaily(bars), atr: I.atr(bars, 14), rsi: I.rsi(c, 14), p }; },
    decide(st, i, pos) {
      const p = st.p, c = st.c[i], v = st.vw[i], a = st.atr[i]; if (i < 20 || na(v) || na(a)) return null;
      if (pos) { if ((pos.dir === 1 && c >= v) || (pos.dir === -1 && c <= v)) return { side: "exit", reason: "VWAP erreicht" }; return null; }
      if (c < v - p.k * a && st.rsi[i] < p.rsiLo) return { side: "entry", dir: 1, stop: st.bars[i].low - p.stopAtr * a, targets: [], maxBars: 30, tag: "VWAP-Reversion" };
      if (c > v + p.k * a && st.rsi[i] > 100 - p.rsiLo) return { side: "entry", dir: -1, stop: st.bars[i].high + p.stopAtr * a, targets: [], maxBars: 30, tag: "VWAP-Reversion" };
      return null;
    },
  };
  // 8b) Martin-Strategie (Vorgabe des Nutzers, „Golden Martin Ratio“): Marktrichtung auf 15m/10m/5m, Dreieck auf 1m, Ausbruch an der Spitze
  //     Übersetzung der visuellen Regeln in messbare Regeln – ohne Prozentwerte oder feste Kerzengrößen:
  //     · Hoch/Tief = Kerze, deren Hoch (Tief) über (unter) den k Kerzen links und nicht unter (über) den k Kerzen rechts liegt;
  //       es zählt erst, wenn die k Kerzen rechts geschlossen sind (kein Blick in die Zukunft, nichts „rückblickend eingezeichnet“).
  //     · Richtung je Zeiteinheit (5m, 10m, 15m – aus 1m-Kerzen gebildet, nur abgeschlossene Kerzen): letzte zwei Hochs und Tiefs
  //       höher → bullish, beide tiefer → bearish, sonst keine klare Richtung. „Überwiegend“ = mindestens 2 von 3 gleich, keine dagegen.
  //     · Dreieck auf 1m: obere Linie durch die letzten zwei Hochs, untere durch die letzten zwei Tiefs, beide Seiten mindestens zweimal
  //       berührt, die Linien laufen aufeinander zu, seit der ersten Berührung schließen alle Kerzen innerhalb, Spitze noch nicht erreicht.
  //     · Ausbruch = Schluss außerhalb einer Linie. Version 1.0: nur in Richtung des übergeordneten Marktes (sonst side "observe");
  //       Version 2.0 (siehe unten, p.all): jeder Ausbruch wird gehandelt, die Marktrichtung steht nur in der Begründung.
  //     · Stop hinter der gegenüberliegenden Dreieckslinie bzw. dem letzten Tief/Hoch (der weiter entfernte Wert); Ziel über die 3R-Version.
  function pivotsFor(h, l, k) { // bestätigt bei Index j+k
    const ph = [], pl = [];
    for (let j = k; j + k < h.length; j++) {
      let isH = true, isL = true;
      for (let m = 1; m <= k && (isH || isL); m++) {
        if (!(h[j] > h[j - m] && h[j] >= h[j + m])) isH = false;
        if (!(l[j] < l[j - m] && l[j] <= l[j + m])) isL = false;
      }
      if (isH) ph.push({ j, v: h[j], at: j + k }); if (isL) pl.push({ j, v: l[j], at: j + k });
    }
    return { ph, pl };
  }
  function swingDir(ph, pl) { // aus den letzten zwei Hochs und Tiefs
    if (ph.length < 2 || pl.length < 2) return 0;
    const hu = ph[ph.length - 1].v > ph[ph.length - 2].v, hd = ph[ph.length - 1].v < ph[ph.length - 2].v;
    const lu = pl[pl.length - 1].v > pl[pl.length - 2].v, ld = pl[pl.length - 1].v < pl[pl.length - 2].v;
    return hu && lu ? 1 : hd && ld ? -1 : 0;
  }
  function htfDirection(bars, T, k) { // Richtung der Zeiteinheit T (Sekunden) je 1m-Index, nur abgeschlossene T-Kerzen
    const n = bars.length, agg = [], availAt = [];
    for (let i = 0; i < n; i++) {
      const b = bars[i], key = Math.floor(b.time / T) * T, last = agg[agg.length - 1];
      if (last && last.time === key) { last.high = Math.max(last.high, b.high); last.low = Math.min(last.low, b.low); last.close = b.close; }
      else { if (last && availAt[agg.length - 1] === undefined) availAt[agg.length - 1] = i; agg.push({ time: key, high: b.high, low: b.low, close: b.close }); }
      if (b.time + 60 >= key + T) availAt[agg.length - 1] = i; // letzte Minute der T-Kerze geschlossen
    }
    const pv = pivotsFor(agg.map((x) => x.high), agg.map((x) => x.low), k), dirAtHtf = new Array(agg.length).fill(0);
    let a = 0, c = 0; const ph = [], pl = [];
    for (let m = 0; m < agg.length; m++) {
      while (a < pv.ph.length && pv.ph[a].at <= m) ph.push(pv.ph[a++]);
      while (c < pv.pl.length && pv.pl[c].at <= m) pl.push(pv.pl[c++]);
      dirAtHtf[m] = swingDir(ph, pl);
    }
    const out = new Array(n).fill(0); let m = -1;
    for (let i = 0; i < n; i++) { while (m + 1 < agg.length && availAt[m + 1] !== undefined && availAt[m + 1] <= i) m++; out[i] = m >= 0 ? dirAtHtf[m] : 0; }
    return out;
  }
  //     Version 2.0 (Entscheidung des Nutzers 2026-12-03): GROSSE Dreiecke auf mehreren Swing-Größen (Standard 5/8/13/21 Kerzen links und rechts
  //     bestätigt – Dreiecke über Stunden wie in den eToro-Charts des Nutzers) und JEDER Ausbruch wird gehandelt (p.all), auch gegen die Marktrichtung.
  //     Dafür ist der Bot ausdrücklich von der Regel „Short nur im bearischen Markt“ ausgenommen (exemptShortRule).
  // Volumenprofil / POC (Vorgabe des Nutzers 2026-12-12 für Golden Martin Ratio – nur Messung und Begründung, kein Filter):
  //   Fenster der letzten N Kerzen (Standard 240 = 4 h auf 1m). Volumen je Preisstufe (Stufe = 0,02 % des Kurses, Kerze auf ihren
  //   typischen Preis (H+L+C)/3). POC = Preisstufe mit dem meisten Volumen. Käufer/Verkäufer je Stufe aus dem Taker-Kaufvolumen
  //   (Binance „taker buy volume“: aggressive Käufer; Rest = aggressive Verkäufer). Ohne Taker-Daten (eToro) wird NICHT geschätzt.
  //   Volumen-Richtung: Käuferanteil ≥ 55 % → bullish, ≤ 45 % → bearish, sonst neutral; dazu Kurs über/unter dem POC.
  function volumeProfile(bars, N) {
    const n = bars.length, out = new Array(n).fill(null), bins = new Map(), flow = bars.length > 0 && bars.every((b) => Number.isFinite(b.tbv));
    let buy = 0, tot = 0;
    const key = (b) => { const tp = (b.high + b.low + b.close) / 3, w = b.close * 0.0002; return Math.round(tp / w) * w; };
    const add = (b, sgn) => { const k = key(b), e = bins.get(k) || { v: 0, buy: 0 }; e.v += sgn * (b.volume || 0); e.buy += sgn * (flow ? b.tbv : 0); if (e.v <= 1e-12) bins.delete(k); else bins.set(k, e); tot += sgn * (b.volume || 0); buy += sgn * (flow ? b.tbv : 0); };
    for (let i = 0; i < n; i++) {
      add(bars[i], 1); if (i >= N) add(bars[i - N], -1);
      if (i < Math.min(N, 30) - 1 || tot <= 0) continue;
      let poc = null, pv = -1; for (const [k, e] of bins) if (e.v > pv) { pv = e.v; poc = k; }
      if (poc === null) continue;
      const e = bins.get(poc), side = bars[i].close > poc ? "über" : bars[i].close < poc ? "unter" : "am";
      const bShare = flow ? buy / tot : NaN, pShare = flow && e.v > 0 ? e.buy / e.v : NaN;
      const bias = !flow ? 0 : bShare >= 0.55 ? 1 : bShare <= 0.45 ? -1 : 0;
      const text = `POC ${poc.toFixed(2)} (Kurs ${side} POC)` + (flow ? ` · am POC Käufer ${Math.round(pShare * 100)} % / Verkäufer ${Math.round((1 - pShare) * 100)} % · Volumen ${Math.min(N, i + 1)} Kerzen: Käufer ${Math.round(bShare * 100)} % → ${bias > 0 ? "bullish" : bias < 0 ? "bearish" : "neutral"}` : " · Käufer/Verkäufer: keine Taker-Daten (nicht geschätzt)");
      out[i] = { poc, pocVol: e.v, pocBuyShare: pShare, buyShare: bShare, bias, above: bars[i].close > poc, text };
    }
    return out;
  }
  STRATEGIES["martin-triangle"] = {
    id: "martin-triangle", version: "2.0", name: "Martin-Strategie (große Dreiecke 1m · jeder Ausbruch · Richtung 15m/10m/5m)", tfs: [60], exemptShortRule: true,
    defaults: { ks: [5, 8, 13, 21], hk: 2, all: true }, grid: { ks: [[5, 8, 13, 21], [8, 13, 21], [3, 5, 8, 13]], hk: [2, 3] },
    prepare(bars, p) {
      const h = bars.map((b) => b.high), l = bars.map((b) => b.low), c = bars.map((b) => b.close);
      const d5 = htfDirection(bars, 300, p.hk), d10 = htfDirection(bars, 600, p.hk), d15 = htfDirection(bars, 900, p.hk);
      const trend = bars.map((_, i) => { const v = [d5[i], d10[i], d15[i]], up = v.filter((x) => x === 1).length, dn = v.filter((x) => x === -1).length; return up >= 2 && !dn ? 1 : dn >= 2 && !up ? -1 : 0; });
      const ks = Array.isArray(p.ks) ? p.ks : [p.k || 5];
      const scales = ks.map((k) => {
        const pv = pivotsFor(h, l, k), phAt = [], plAt = []; let a = 0, b = 0; const ph = [], pl = [];
        for (let i = 0; i < bars.length; i++) {
          while (a < pv.ph.length && pv.ph[a].at <= i) ph.push(pv.ph[a++]);
          while (b < pv.pl.length && pv.pl[b].at <= i) pl.push(pv.pl[b++]);
          phAt[i] = ph.length >= 2 ? [ph[ph.length - 2], ph[ph.length - 1]] : null; plAt[i] = pl.length >= 2 ? [pl[pl.length - 2], pl[pl.length - 1]] : null;
        }
        return { k, phAt, plAt };
      });
      return { bars, c, trend, d5, d10, d15, scales, p, poc: volumeProfile(bars, p.pocN || 240) };
    },
    triangle(st, i, sc) { // Dreieck, das bei Kerze i aus bestätigten Hochs/Tiefs einer Swing-Größe erkennbar ist (oder null)
      sc = sc || st.scales[0];
      const H = sc.phAt[i], L = sc.plAt[i]; if (!H || !L) return null;
      const [H1, H2] = H, [L1, L2] = L;
      if (!(Math.max(H1.j, L1.j) < Math.min(H2.j, L2.j))) return null;          // Berührungen greifen ineinander
      const su = (H2.v - H1.v) / (H2.j - H1.j), sl = (L2.v - L1.v) / (L2.j - L1.j);
      if (!(su < sl)) return null;                                             // Linien laufen aufeinander zu
      const up = (x) => H1.v + su * (x - H1.j), lo = (x) => L1.v + sl * (x - L1.j);
      const start = Math.min(H1.j, L1.j); if (!(up(start) > lo(start))) return null;
      const apex = (L1.v - sl * L1.j - H1.v + su * H1.j) / (su - sl);          // Schnittpunkt der Linien (Kerzenindex)
      if (!(apex > i)) return null;                                            // Spitze schon überschritten → verworfen
      for (let x = start; x <= i; x++) if (st.c[x] > up(x) || st.c[x] < lo(x)) return null; // Kurs bis einschließlich i innerhalb
      return { H1, H2, L1, L2, su, sl, up: up(i), lo: lo(i), apex, start, k: sc.k };
    },
    decide(st, i, pos) {
      if (pos || i < 1) return null;
      const tr = st.trend[i], info = `Richtung 5m/10m/15m: ${[st.d5[i], st.d10[i], st.d15[i]].map((x) => (x > 0 ? "↑" : x < 0 ? "↓" : "–")).join(" ")}`;
      let observed = null;
      for (const sc of st.scales) {
        const t = STRATEGIES["martin-triangle"].triangle(st, i - 1, sc); if (!t || !(t.apex > i)) continue; // Dreieck bis zur Vorkerze intakt, Spitze noch vor uns …
        const c = st.c[i], upI = t.H1.v + t.su * (i - t.H1.j), loI = t.L1.v + t.sl * (i - t.L1.j);
        const brk = c > upI ? 1 : c < loI ? -1 : 0; if (!brk) continue;     // … und Kerze i schließt außerhalb
        const rel = brk === tr ? "mit dem Markt" : tr ? "gegen die Marktrichtung" : "ohne klare Marktrichtung";
        if (brk !== tr && !st.p.all) { observed = observed || { side: "observe", dir: brk, k: sc.k, tag: `Dreiecksausbruch ${brk > 0 ? "nach oben" : "nach unten"} ${rel} – nicht gehandelt (${info})` }; continue; }
        const stop = brk === 1 ? Math.min(loI, t.L2.v) : Math.max(upI, t.H2.v);
        if (!(brk === 1 ? stop < c : stop > c)) continue;
        const T = (j) => st.bars[j].time, s0 = t.start;
        const draw = [{ label: "Obere Dreieckslinie", a: { t: T(s0), p: t.H1.v + t.su * (s0 - t.H1.j) }, b: { t: T(i), p: upI } }, { label: "Untere Dreieckslinie", a: { t: T(s0), p: t.L1.v + t.sl * (s0 - t.L1.j) }, b: { t: T(i), p: loI } }];
        const vp = st.poc[i]; if (vp) draw.push({ label: `POC ${vp.poc.toFixed(2)}`, a: { t: T(Math.max(0, i - (st.p.pocN || 240) + 1)), p: vp.poc }, b: { t: T(i), p: vp.poc } });
        return { side: "entry", dir: brk, stop, targets: [], maxBars: 0, draw, k: sc.k, poc: vp, tag: `Dreiecksausbruch ${brk > 0 ? "oben" : "unten"} ${rel} (Swing-Größe ${sc.k}, ${info}${vp ? " · " + vp.text : ""})` };
      }
      return observed;
    },
  };
  // 9) 3R-Versionen (Vorgabe Bots: Ziel ≥ 3 R NACH geschätzten Kosten). Eigene Strategieversionen – eigene Lab-Validierung.
  //    Gewinnziel = Kursweg, der nach Kosten 3 R ergibt: Weg = 3·(Stopabstand + Kosten) + Kosten. Ausstiegsregeln der Basis bleiben aktiv.
  //    Regel für alle Bot-Strategien (Vorgabe 2026-12-03): Short NUR in einem bearischen Markt.
  //    Bearish = auf mindestens 2 von 3 höheren Zeiteinheiten tiefere Hochs UND tiefere Tiefs (bestätigte Swings), keine Zeiteinheit bullish.
  const HTF_SET = { 60: [300, 600, 900], 300: [900, 1800, 3600], 900: [3600, 7200, 14400] };
  function marketDirection(bars, tf, hk) {
    const T = HTF_SET[tf] || [3 * tf, 6 * tf, 12 * tf], d = T.map((x) => htfDirection(bars, x, hk || 2));
    return { tfs: T, dirs: d, dir: bars.map((_, i) => { const v = d.map((a) => a[i]), up = v.filter((x) => x === 1).length, dn = v.filter((x) => x === -1).length; return up >= 2 && !dn ? 1 : dn >= 2 && !up ? -1 : 0; }) };
  }
  const tfName = (x) => (x >= 3600 ? x / 3600 + "h" : x / 60 + "m");
  function with3R(base) {
    return {
      id: base.id + "-3r", version: base.version + "-3R.2", name: base.name + " · 3R", base: base.id, defaults: base.defaults, grid: base.grid, tfs: base.tfs, shortOnlyBearish: true,
      prepare(bars, p, ctx) {
        const tf = (ctx && ctx.tf) || (bars.length > 1 ? bars[1].time - bars[0].time : 300);
        return { st: base.prepare(bars, p, ctx), bars, cost: (ctx && ctx.cost) || {}, mkt: marketDirection(bars, tf) };
      },
      decide(w, i, pos) {
        const o = base.decide(w.st, i, pos); if (!o || o.side !== "entry") return o;
        if (o.dir === -1 && !base.exemptShortRule && w.mkt.dir[i] !== -1) {
          const info = w.mkt.tfs.map((x, k) => `${tfName(x)} ${w.mkt.dirs[k][i] > 0 ? "↑" : w.mkt.dirs[k][i] < 0 ? "↓" : "–"}`).join(" · ");
          return { side: "observe", dir: -1, tag: `Short-Signal (${o.tag || base.name}) nicht gehandelt – Markt nicht bearish (${info})` };
        }
        const c = w.bars[i].close, dist = Math.abs(c - o.stop); if (!(dist > 0)) return null;
        const k = w.cost, cpu = (k.spread || 0) + 2 * (k.slippage || 0) + 2 * ((k.commissionPct || 0) + (k.slipPct || 0)) / 100 * c;
        return Object.assign({}, o, { targets: [{ r: (3 * (dist + cpu) + cpu) / dist, frac: 1 }], tag: (o.tag || "") + " · 3R" });
      },
    };
  }
  for (const id of ["toi-core", "turtle-donchian", "rsi2-connors", "turtle-soup", "momentum", "vwap-reversion", "martin-triangle"]) STRATEGIES[id + "-3r"] = with3R(STRATEGIES[id]);

  // 9) Kian Golden Ratio (Vorgabe des Nutzers, 2026-12-06): forschungsgesteuerte Meta-Strategie nach dem „Lernmuster“.
  //    Grundsatz: Eine Hypothese wird erst gehandelt, wenn sie sich auf den VORHERIGEN Kerzen mit Kosten bewiesen hat –
  //    eine überzeugende Erklärung allein reicht nicht. Ohne Beweis: nur beobachten (side "observe"), kein Trade.
  //    Merkmale (kausal, nur Daten bis Kerze i):
  //      · EWMA-Volatilität (λ 0,94, RiskMetrics) je Kerze, Vola-Perzentil über 288 Kerzen
  //      · Kalman-Filter (lokaler linearer Trend auf log-Preis): Steigung und deren z-Wert
  //      · CUSUM-Strukturbruch auf vola-standardisierten Renditen (k 0,5, h 5)
  //      · Orderfluss-Imbalance (2·Taker-Kauf − Volumen)/Volumen – nur wenn die Kerzen Taker-Volumen (tbv) tragen
  //        (Binance/PAXG ja, eToro nein → diese Hypothesen liefern dann keine Signale)
  //    Hypothesen (jede einzeln geprüft): Bruch-Fortsetzung, Bruch-Umkehr, Kalman-Trend bei ruhiger Vola,
  //      Fluss-bestätigter Kalman-Trend, Absorption (hohes Volumen, kleine Spanne, Schluss gegen den Druck).
  //    Validierung je Kerze i: alle früheren Signale der Hypothese, deren Ausgang VOR i feststand, im Fenster der letzten
  //      p.win Kerzen, nachgerechnet mit denselben Ausstiegen (3R netto, R-Stufen, Zeit-Stop) und Kosten.
  //      Freigabe nur bei n ≥ p.minN, Ø R > 0, t ≥ p.tMin (Mehrfachtest: 5 Hypothesen → strengere Schwelle) UND beide Hälften > 0.
  //    Nicht angebunden (keine zugänglichen Daten ohne neue Quellen/Schlüssel): Optionen/GEX, CFTC-COT, Makro/Realzinsen,
  //      ETF-Flüsse, Nachrichten. Sie fließen NICHT ein – nichts davon wird geschätzt oder erfunden.
  function kianFeatures(bars) {
    const n = bars.length, lam = 0.94, out = { sig: new Array(n).fill(NA), kZ: new Array(n).fill(0), cpUp: new Uint8Array(n), cpDn: new Uint8Array(n), imbE: new Array(n).fill(0), absorb: new Int8Array(n), vPct: new Array(n).fill(0.5), flow: false };
    const hasFlow = bars.length > 0 && bars.every((b) => Number.isFinite(b.tbv)); out.flow = hasFlow;
    let v2 = null, x0 = n ? Math.log(bars[0].close) : 0, x1 = 0, P00 = 1e-4, P01 = 0, P11 = 1e-8, sP = 0, sN = 0, s = 0, s2 = 0; const q = 1e-7, rr = 1e-6, hist = [];
    for (let i = 0; i < n; i++) {
      const b = bars[i], r = i ? Math.log(b.close / bars[i - 1].close) : 0;
      v2 = v2 === null ? r * r || 1e-8 : lam * v2 + (1 - lam) * r * r; out.sig[i] = Math.sqrt(v2);
      const px0 = x0 + x1, p00 = P00 + 2 * P01 + P11 + q, p01 = P01 + P11, p11 = P11 + q * 1e-3, S = p00 + rr * Math.max(1, v2 / 1e-7), K0 = p00 / S, K1 = p01 / S, e = Math.log(b.close) - px0;
      x0 = px0 + K0 * e; x1 = x1 + K1 * e; P00 = (1 - K0) * p00; P01 = (1 - K0) * p01; P11 = p11 - K1 * p01; out.kZ[i] = x1 / Math.sqrt(Math.max(P11, 1e-14));
      const z = i ? r / Math.max(out.sig[i - 1], 1e-6) : 0; sP = Math.max(0, sP + z - 0.5); sN = Math.min(0, sN + z + 0.5);
      if (sP > 5) { out.cpUp[i] = 1; sP = sN = 0; } else if (sN < -5) { out.cpDn[i] = 1; sP = sN = 0; }
      hist.push(out.sig[i]); if (hist.length > 288) hist.shift(); let le = 0; for (const x of hist) if (x <= out.sig[i]) le++; out.vPct[i] = le / hist.length;
      if (hasFlow) {
        const imb = b.volume > 0 ? (2 * b.tbv - b.volume) / b.volume : 0; out.imbE[i] = i ? out.imbE[i - 1] + (2 / 7) * (imb - out.imbE[i - 1]) : imb;
        if (i >= 48) { const m = s / 48, sd = Math.sqrt(Math.max(s2 / 48 - m * m, 1e-12)), vz = (b.volume - m) / sd, pos = b.high > b.low ? (b.close - b.low) / (b.high - b.low) : 0.5;
          if (vz > 1.5 && (b.high - b.low) / b.close < 1.5 * out.sig[i]) out.absorb[i] = imb < -0.1 && pos > 0.5 ? 1 : imb > 0.1 && pos < 0.5 ? -1 : 0; }
        s += b.volume; s2 += b.volume * b.volume; if (i >= 48) { s -= bars[i - 48].volume; s2 -= bars[i - 48].volume ** 2; }
      }
    }
    return out;
  }
  const KIAN_H = {
    "bruch-fortsetzung": { name: "Strukturbruch-Fortsetzung", sig: (F, i) => (F.cpUp[i] ? 1 : F.cpDn[i] ? -1 : 0), stop: "sig" },
    "bruch-umkehr": { name: "Strukturbruch-Umkehr", sig: (F, i) => (F.cpDn[i] ? 1 : F.cpUp[i] ? -1 : 0), stop: "swing" },
    "kalman-ruhig": { name: "Kalman-Trend bei ruhiger Vola", sig: (F, i, p) => (F.vPct[i] > 0.5 ? 0 : F.kZ[i] > p.kz && F.kZ[i - 1] <= p.kz ? 1 : F.kZ[i] < -p.kz && F.kZ[i - 1] >= -p.kz ? -1 : 0), stop: "sig" },
    "fluss-trend": { name: "Fluss-bestätigter Kalman-Trend", flow: true, sig: (F, i, p) => { const up = (k) => F.kZ[k] > p.kz && F.imbE[k] > p.imb, dn = (k) => F.kZ[k] < -p.kz && F.imbE[k] < -p.imb; return up(i) && !up(i - 1) ? 1 : dn(i) && !dn(i - 1) ? -1 : 0; }, stop: "sig" },
    "absorption": { name: "Absorption (Volumen ohne Bewegung)", flow: true, sig: (F, i) => F.absorb[i], stop: "swing" },
  };
  STRATEGIES["kian-golden-ratio"] = {
    id: "kian-golden-ratio", version: "1.0", name: "Kian Golden Ratio (forschungsgesteuert, nur bewiesene Hypothesen)",
    defaults: { win: 2000, minN: 30, tMin: 2.3, hold: 24, stopS: 3, kz: 2, imb: 0.05, warm: 300 }, grid: {},
    hypotheses: KIAN_H, features: kianFeatures,
    prepare(bars, p, ctx) {
      const F = kianFeatures(bars), n = bars.length, k = (ctx && ctx.cost) || {}, cpu = (k.spread || 0) + 2 * (k.slippage || 0);
      const side = (px) => (k.spread || 0) / 2 + (k.slippage || 0) + ((k.commissionPct || 0) + (k.slipPct || 0)) / 100 * px;
      const sigs = {}; // je Hypothese: [{ i, dir, stop, r, done }] – r/done = nachgerechneter Ausgang (nur für spätere Kerzen sichtbar)
      for (const [h, H] of Object.entries(KIAN_H)) {
        sigs[h] = []; if (H.flow && !F.flow) continue;
        for (let i = Math.max(p.warm, 2); i < n; i++) {
          const d = H.sig(F, i, p); if (!d || !Number.isFinite(F.sig[i])) continue;
          const b = bars[i]; let stop;
          if (H.stop === "swing") { let x = d === 1 ? b.low : b.high; for (let j = i - 3; j < i; j++) x = d === 1 ? Math.min(x, bars[j].low) : Math.max(x, bars[j].high); stop = x - d * 0.5 * F.sig[i] * b.close; }
          else stop = b.close - d * p.stopS * F.sig[i] * b.close;
          const o = { i, dir: d, stop, r: NaN, done: Infinity };
          if (i + 1 < n) { // Ausgang wie im Bot: Einstieg zur Eröffnung i+1, Stop zuerst, Ziel 3R netto, R-Stufen ab 1R, Zeit-Stop
            const e = bars[i + 1].open, risk = Math.abs(e - stop);
            if (risk > 0 && (d === 1 ? stop < e : stop > e)) {
              const dist0 = Math.abs(b.close - stop), tgt = e + d * ((3 * (dist0 + cpu) + cpu) / dist0) * risk; let sl = stop;
              for (let j = i + 1; j < n; j++) {
                const c = bars[j]; let px = null, stopX = false;
                if (d === 1 ? c.open <= sl : c.open >= sl) { px = c.open; stopX = true; } else if (d === 1 ? c.low <= sl : c.high >= sl) { px = sl; stopX = true; }
                else if (d === 1 ? c.high >= tgt : c.low <= tgt) px = tgt; else if (j - i >= p.hold) px = c.close;
                if (px !== null) { o.r = (d * (px - e) - side(e) - side(px) - (stopX ? (k.slippage || 0) : 0)) / risk; o.done = j; break; }
                const kk = Math.floor((d === 1 ? c.high - e : e - c.low) / risk + 1e-9); if (kk >= 1) { const ns = e + d * kk * risk; if (d === 1 ? ns > sl : ns < sl) sl = ns; }
              }
            }
          }
          sigs[h].push(o);
        }
      }
      return { bars, F, p, sigs };
    },
    /** Beweislage der Hypothese h zur Kerze i – nur Signale, deren Ausgang vor i feststand. */
    evidence(st, h, i) {
      const p = st.p, rs = st.sigs[h].filter((o) => o.done < i && o.i >= i - p.win && Number.isFinite(o.r)).map((o) => o.r), n = rs.length;
      if (n < 2) return { n, mean: NaN, t: NaN, h1: NaN, h2: NaN, ok: false };
      const mean = rs.reduce((a, b) => a + b, 0) / n, sd = Math.sqrt(rs.reduce((a, b) => a + (b - mean) ** 2, 0) / (n - 1)), t = sd > 0 ? mean / (sd / Math.sqrt(n)) : 0;
      const half = Math.floor(n / 2), h1 = rs.slice(0, half).reduce((a, b) => a + b, 0), h2 = rs.slice(half).reduce((a, b) => a + b, 0);
      return { n, mean, t, h1, h2, ok: n >= p.minN && mean > 0 && t >= p.tMin && h1 > 0 && h2 > 0 };
    },
    decide(st, i, pos) {
      if (pos || i < st.p.warm) return null;
      const fired = []; for (const h of Object.keys(st.sigs)) { const o = st.sigs[h].find((x) => x.i === i); if (o) fired.push([h, o]); }
      if (!fired.length) return null;
      let obs = null;
      for (const [h, o] of fired) {
        const ev = STRATEGIES["kian-golden-ratio"].evidence(st, h, i), f = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d) : "–"), info = `n ${ev.n}, Ø ${f(ev.mean)} R, t ${f(ev.t, 1)}, Hälften ${f(ev.h1, 1)}/${f(ev.h2, 1)} R`;
        if (ev.ok) return { side: "entry", dir: o.dir, stop: o.stop, targets: [], maxBars: st.p.hold, stepR: true, tag: `Kian · ${KIAN_H[h].name} (bewiesen: ${info})` };
        obs = obs || { side: "observe", dir: o.dir, tag: `Kian · ${KIAN_H[h].name}: nicht bewiesen (${info}; nötig n ≥ ${st.p.minN}, t ≥ ${st.p.tMin}, beide Hälften > 0) – kein Trade` };
      }
      return obs;
    },
  };

  // 10) Fibonacci (OTE – Optimal Trade Entry), Vorgabe des Nutzers 2026-12-10.
  //     QUELLENLAGE: Eine öffentlich dokumentierte Methode von „Pew Trades“ war nicht auffindbar (keine Videos, Transkripte oder
  //     Regeln). Umgesetzt ist die allgemein beschriebene ICT-OTE-Methode (Lehrbuchwissen, NICHT Pew Trades zugeschrieben):
  //       · Swing-Hoch/-Tief = Pivot mit k Kerzen links/rechts, gilt erst nach Bestätigung (kein Blick in die Zukunft)
  //       · Marktstrukturbruch (BOS/MSS): Schluss über dem letzten bestätigten Swing-Hoch (Long) bzw. unter dem Swing-Tief (Short)
  //       · Impuls gültig: Bein vom Ursprung (tiefstes Tief seit dem gebrochenen Hoch) ≥ p.imp × ATR; optional mit Fair Value Gap
  //         im Bein (p.fvg) und optional Liquiditäts-Sweep: Ursprung unter dem vorigen Swing-Tief (p.sweep)
  //       · Dealing Range = Ursprung (100 %) bis Impulshoch (0 %); das Hoch wächst mit, bis der Rücklauf die Zone erreicht
  //       · OTE-Zone 0,62–0,79 (Sweet Spot 0,705, nur Anzeige): Rücklauf berührt 0,62, schließt nicht unter 0,79 und die Kerze
  //         schließt in Trade-Richtung (Bestätigung). Einstieg zur nächsten Eröffnung – kein Fill zum Wunschpreis.
  //       · Stop hinter dem Ursprung (100 %) + 0,1 ATR. Ungültig: Kurs unter den Ursprung, oder Setup älter als p.maxAge Kerzen.
  //       · Bot „Fibonacci“ (1h): mit Sweep (Standard). Messung 2026-12-10 in docs/BOTS.md 4.17 – kein belastbarer Vorteil.
  //       · Optional Kill Zones (p.kz): Signal nur London 07–10 und New York 12–15 UTC.
  //       · Ziel und Stop-Nachzug wie alle Bots: 3R netto (with3R) und R-Stufen. Short nur im bearischen Markt (with3R).
  //     NICHT enthalten: GEX/Gamma (keine Optionsdaten – nichts geschätzt), DXY, US-Renditen, News-Kalender.
  STRATEGIES["fib-ote"] = {
    id: "fib-ote", version: "1.0", name: "Fibonacci OTE (BOS + Rücklauf 0,62–0,79)",
    defaults: { k: 3, imp: 2, fvg: 0, sweep: 1, kz: 0, maxAge: 48 }, grid: { k: [3, 5], imp: [1.5, 2.5] },
    prepare(bars, p) {
      const n = bars.length, h = bars.map((b) => b.high), l = bars.map((b) => b.low), atr = I.atr(bars, 14), pv = pivotsFor(h, l, p.k), sig = new Array(n).fill(null);
      const PH = [], PL = []; let a = 0, c = 0, brokeH = -1, brokeL = -1, set = null;
      const fvgIn = (d, from, to) => { for (let x = Math.max(from + 2, 2); x <= to; x++) if (d === 1 ? l[x] > h[x - 2] : h[x] < l[x - 2]) return true; return false; };
      const kzOk = (t) => { const H = utcH(t); return (H >= 7 && H < 10) || (H >= 12 && H < 15); };
      for (let i = 0; i < n; i++) {
        while (a < pv.ph.length && pv.ph[a].at <= i) PH.push(pv.ph[a++]);
        while (c < pv.pl.length && pv.pl[c].at <= i) PL.push(pv.pl[c++]);
        const b = bars[i], A = atr[i]; if (na(A)) continue;
        // laufendes Setup führen
        if (set) {
          const d = set.dir, rng = Math.abs(set.H - set.L);
          if ((d === 1 ? b.low < set.L : b.high > set.L) || i - set.born > p.maxAge) set = null;
          else {
            const z62 = set.H - d * 0.62 * rng, z79 = set.H - d * 0.79 * rng, z705 = set.H - d * 0.705 * rng;
            const touched = d === 1 ? b.low <= z62 : b.high >= z62;
            if (touched && i > set.born) {
              set.touched = true;
              const okClose = d === 1 ? b.close >= z79 && b.close > b.open : b.close <= z79 && b.close < b.open;
              if (okClose && (!p.kz || kzOk(b.time))) {
                sig[i] = { side: "entry", dir: d, stop: set.L - d * 0.1 * A, targets: [], maxBars: 0, tag: `OTE ${d === 1 ? "Long" : "Short"}: BOS ${set.lvl.toFixed(2)}, Range ${Math.min(set.L, set.H).toFixed(2)}–${Math.max(set.L, set.H).toFixed(2)}, Zone 0,62–0,79 (0,705 = ${z705.toFixed(2)})${set.sw ? ", nach Sweep" : ""}` };
                set = null;
              }
            } else if (!set.touched && (d === 1 ? b.high > set.H : b.low < set.H)) set.H = d === 1 ? b.high : b.low;
          }
        }
        // neuer Strukturbruch → neues Setup (ersetzt ein altes)
        const lastH = PH[PH.length - 1], lastL = PL[PL.length - 1];
        for (const d of [1, -1]) {
          const pvt = d === 1 ? lastH : lastL; if (!pvt || (d === 1 ? brokeH : brokeL) === pvt.j) continue;
          if (!(d === 1 ? b.close > pvt.v : b.close < pvt.v)) continue;
          if (d === 1) brokeH = pvt.j; else brokeL = pvt.j;
          let o = pvt.j; for (let x = pvt.j; x <= i; x++) if (d === 1 ? l[x] < l[o] : h[x] > h[o]) o = x;
          const L = d === 1 ? l[o] : h[o], H = d === 1 ? b.high : b.low; if (Math.abs(H - L) < p.imp * A) continue;
          if (p.fvg && !fvgIn(d, o, i)) continue;
          const prev = (d === 1 ? PL : PH).filter((q) => q.j < o).pop(), sw = !!prev && (d === 1 ? L < prev.v : L > prev.v);
          if (p.sweep && !sw) continue;
          set = { dir: d, L, H, born: i, lvl: pvt.v, sw, touched: false };
        }
      }
      return { bars, sig, p };
    },
    decide(st, i, pos) { return pos ? null : st.sig[i]; },
  };
  STRATEGIES["kian-golden-ratio-3r"] = with3R(STRATEGIES["kian-golden-ratio"]);
  STRATEGIES["fib-ote-3r"] = with3R(STRATEGIES["fib-ote"]);

  // ───────────── Daytrading-Fenster (Gold, 24/7-Quellen) ─────────────
  // Tägliche Gold-Pause 22:00–23:00 UTC (CME/eToro). Positionen werden ab 21:30 UTC geschlossen, bis 23:00 UTC keine Einstiege.
  // Gleiche Regel im Backtest (ctx.dayFlat) und live (server/worker.js dayEnd) – sonst misst der Test etwas anderes als gehandelt wird.
  const DAYTRADE = { fromMin: 21 * 60 + 30, toMin: 23 * 60 };
  function dayFlat(t) { const d = new Date(t * 1000), m = d.getUTCHours() * 60 + d.getUTCMinutes(); return m >= DAYTRADE.fromMin && m < DAYTRADE.toMin; }
  /** US-Aktien (Daytrading, keine Übernacht-Positionen): Einstiege nur, wenn die Kerze zwischen 10:00 und 15:00 New Yorker Zeit
   *  beginnt (Mo–Fr); ab 15:00 New York flat – eine Stunde vor Börsenschluss. Sommer-/Winterzeit über die Zeitzone. */
  const NY = typeof Intl !== "undefined" ? new Intl.DateTimeFormat("en-US", { timeZone: "America/New_York", hour12: false, weekday: "short", hour: "2-digit", minute: "2-digit" }) : null;
  function usFlat(t) {
    if (!NY) return dayFlat(t);
    const p = Object.fromEntries(NY.formatToParts(new Date(t * 1000)).map((x) => [x.type, x.value])), m = (+p.hour % 24) * 60 + +p.minute;
    return p.weekday === "Sat" || p.weekday === "Sun" || m < 600 || m >= 900;
  }
  const dayFlatFor = (market) => (market && market.session === "us" ? usFlat : dayFlat);

  // ───────────── Backtester ─────────────
  /**
   * @param cost { spread, slippage, commissionPct } in Preiseinheiten je Einheit; Kosten werden in R umgerechnet
   */
  function backtest(strategy, bars, params, ctx, cost) {
    const p = Object.assign({}, strategy.defaults, params || {});
    cost = Object.assign({ spread: 0, slippage: 0, commissionPct: 0, slipPct: 0, mult: 1 }, cost || {});
    const st = strategy.prepare(bars, p, Object.assign({}, ctx || {}, { cost }));
    const trades = []; let pos = null, pending = null, inPos = 0;
    const sideCost = (price) => cost.mult * (cost.spread / 2 + cost.slippage + (cost.commissionPct + cost.slipPct) / 100 * price);
    for (let i = 0; i < bars.length; i++) {
      const b = bars[i];
      // 0) Daytrading (ctx.dayFlat): im Tagesende-Fenster wird zur Eröffnung geschlossen, ausstehende Einstiege verfallen
      if (ctx && ctx.dayFlat && ctx.dayFlat(b.time)) {
        if (pos) closePos(pos, i, b.open, "Tagesende (Daytrading)"); if (pos && pos.closed) pos = null;
        pending = null;
      }
      // 1) ausstehende Order zur Eröffnung ausführen
      if (pending) {
        if (pending.side === "entry" && !pos) {
          const entry = b.open, risk = Math.abs(entry - pending.stop);
          if (risk > 0 && (pending.dir === 1 ? pending.stop < entry : pending.stop > entry)) {
            pos = { dir: pending.dir, entry, stop: pending.stop, risk, sl: pending.stop, entryTime: b.time, entryIdx: i, signalTime: pending.signalTime, left: 1, realized: 0, costR: sideCost(entry) / risk, targets: pending.targets.map((t) => Object.assign({}, t, { price: entry + pending.dir * t.r * risk, done: false })), maxBars: pending.maxBars, tag: pending.tag, exits: [], stepR: !!pending.stepR };
          }
        } else if (pending.side === "exit" && pos) closePos(pos, i, b.open, pending.reason);
        pending = null;
      }
      // 2) Position gegen die Kerze prüfen (Stop zuerst)
      if (pos && pos.entryIdx <= i) {
        inPos++;
        const d = pos.dir;
        const gapStop = d === 1 ? b.open <= pos.sl : b.open >= pos.sl;
        const hitStop = d === 1 ? b.low <= pos.sl : b.high >= pos.sl;
        if (gapStop) closePos(pos, i, b.open, "Stop (Gap)", true);
        else if (hitStop) closePos(pos, i, pos.sl, pos.sl === pos.stop ? "Stop" : "Stop nachgezogen", true);
        else {
          for (const t of pos.targets) {
            if (t.done || !(d === 1 ? b.high >= t.price : b.low <= t.price)) continue;
            const frac = Math.min(t.frac, pos.left);
            pos.realized += frac * d * (t.price - pos.entry) / pos.risk; pos.costR += frac * sideCost(t.price) / pos.risk; pos.left -= frac; t.done = true;
            pos.exits.push(`TP ${t.r}R`);
            if (t.be) pos.sl = pos.entry;
            if (pos.left <= 1e-9) { finish(pos, i, "Ziel"); break; }
          }
          if (pos && !pos.closed && pos.maxBars && i - pos.entryIdx + 1 >= pos.maxBars) closePos(pos, i, b.close, "Zeit-Stop");
          if (pos && !pos.closed && pos.stepR) { // R-Stufen-Stop: Stop auf die zuletzt erreichte volle R-Stufe (ab 1 R), wirkt ab der nächsten Kerze
            const k = Math.floor((d === 1 ? b.high - pos.entry : pos.entry - b.low) / pos.risk + 1e-9);
            if (k >= 1) { const nsl = pos.entry + d * k * pos.risk; if (d === 1 ? nsl > pos.sl : nsl < pos.sl) pos.sl = nsl; }
          }
        }
        if (pos && pos.closed) pos = null;
      }
      // 3) Entscheidung zum Schluss der Kerze (nur Daten ≤ i)
      if (i < bars.length - 1) {
        const o = strategy.decide(st, i, pos && !pos.closed ? pos : null);
        if (o && ((o.side === "entry" && !pos) || (o.side === "exit" && pos))) pending = Object.assign({ signalTime: b.time }, o);
      }
    }
    function closePos(ps, i, price, reason, isStop) {
      const frac = ps.left;
      ps.realized += frac * ps.dir * (price - ps.entry) / ps.risk;
      ps.costR += frac * (sideCost(price) + (isStop ? cost.mult * (cost.slippage + cost.slipPct / 100 * price) : 0)) / ps.risk;
      ps.left = 0; ps.exits.push(reason); finish(ps, i, reason);
    }
    function finish(ps, i, reason) {
      ps.closed = true;
      trades.push({ dir: ps.dir, entryTime: ps.entryTime, exitTime: bars[i].time, signalTime: ps.signalTime, entry: ps.entry, stop: ps.stop, grossR: ps.realized, costR: ps.costR, r: ps.realized - ps.costR, bars: i - ps.entryIdx + 1, reason: ps.exits.join(" + "), tag: ps.tag, entryIdx: ps.entryIdx });
    }
    // Zustand am Ende (für das Radar): offene Position bzw. Order der letzten Kerze (würde zur nächsten Eröffnung ausgeführt)
    let lastOrder = null;
    if (bars.length) { const o2 = strategy.decide(st, bars.length - 1, pos && !pos.closed ? pos : null); if (o2) lastOrder = o2; }
    const openPos = pos && !pos.closed ? { dir: pos.dir, entry: pos.entry, stop: pos.stop, sl: pos.sl, entryTime: pos.entryTime, targets: pos.targets.map((t) => t.price), tag: pos.tag, risk: pos.risk } : null;
    return { trades, exposure: bars.length ? inPos / bars.length : 0, params: p, bars: bars.length, from: bars.length ? bars[0].time : null, to: bars.length ? bars[bars.length - 1].time : null, openPos, lastOrder };
  }

  // ───────────── Kennzahlen ─────────────
  function metrics(trades, opts) {
    const r = trades.map((t) => t.r), n = r.length;
    const sum = r.reduce((a, b) => a + b, 0), wins = r.filter((x) => x > 0), losses = r.filter((x) => x < 0);
    const gw = wins.reduce((a, b) => a + b, 0), gl = -losses.reduce((a, b) => a + b, 0);
    let eq = 0, peak = 0, mdd = 0, ddStart = null, ddLong = 0, cw = 0, cl = 0, mw = 0, ml = 0;
    for (const t of trades) {
      eq += t.r; if (eq > peak) { peak = eq; if (ddStart !== null) ddLong = Math.max(ddLong, t.exitTime - ddStart); ddStart = null; } else if (ddStart === null) ddStart = t.exitTime;
      mdd = Math.max(mdd, peak - eq);
      if (t.r > 0) { cw++; cl = 0; } else if (t.r < 0) { cl++; cw = 0; } mw = Math.max(mw, cw); ml = Math.max(ml, cl);
    }
    if (ddStart !== null && trades.length) ddLong = Math.max(ddLong, trades[trades.length - 1].exitTime - ddStart);
    const mean = n ? sum / n : NA, sd = n > 1 ? Math.sqrt(r.reduce((a, x) => a + (x - mean) ** 2, 0) / (n - 1)) : NA;
    // Tages-R-Reihe (Handelstage zwischen erstem und letztem Trade) für Sharpe/Sortino
    let sharpe = NA, sortino = NA;
    if (n >= 10) {
      const byDay = new Map(); for (const t of trades) byDay.set(dayKey(t.exitTime), (byDay.get(dayKey(t.exitTime)) || 0) + t.r);
      const d0 = dayKey(trades[0].entryTime), d1 = dayKey(trades[n - 1].exitTime), days = [];
      for (let d = d0; d <= d1; d++) { const wd = new Date(d * 86400000).getUTCDay(); if (opts && opts.goldHours && (wd === 0 || wd === 6)) continue; days.push(byDay.get(d) || 0); }
      const m = days.reduce((a, b) => a + b, 0) / days.length, s = Math.sqrt(days.reduce((a, x) => a + (x - m) ** 2, 0) / Math.max(1, days.length - 1));
      const ds = Math.sqrt(days.reduce((a, x) => a + Math.min(0, x) ** 2, 0) / Math.max(1, days.length - 1));
      sharpe = s > 0 ? m / s * Math.sqrt(252) : NA; sortino = ds > 0 ? m / ds * Math.sqrt(252) : NA;
    }
    return {
      trades: n, netR: sum, expR: mean, sdR: sd, winRate: wins.length + losses.length ? wins.length / (wins.length + losses.length) : NA,
      profitFactor: gl > 0 ? gw / gl : gw > 0 ? Infinity : NA, avgWinR: wins.length ? gw / wins.length : NA, avgLossR: losses.length ? -gl / losses.length : NA,
      maxDDR: mdd, maxDDDays: ddLong / 86400, maxWinStreak: mw, maxLossStreak: ml, costR: trades.reduce((a, t) => a + t.costR, 0),
      sharpeDaily: sharpe, sortinoDaily: sortino, longs: trades.filter((t) => t.dir === 1).length, shorts: trades.filter((t) => t.dir === -1).length,
      expRLong: avg(trades.filter((t) => t.dir === 1).map((t) => t.r)), expRShort: avg(trades.filter((t) => t.dir === -1).map((t) => t.r)),
    };
  }
  const avg = (a) => (a.length ? a.reduce((x, y) => x + y, 0) / a.length : NA);

  // ───────────── Statistik: Normalverteilung, Bootstrap, DSR, PBO ─────────────
  function normCdf(x) { const t = 1 / (1 + 0.2316419 * Math.abs(x)), d = 0.3989423 * Math.exp(-x * x / 2); const p = d * t * (0.3193815 + t * (-0.3565638 + t * (1.781478 + t * (-1.821256 + t * 1.330274)))); return x > 0 ? 1 - p : p; }
  function normInv(p) { // Acklam
    const a = [-39.69683028665376, 220.9460984245205, -275.9285104469687, 138.357751867269, -30.66479806614716, 2.506628277459239];
    const b = [-54.47609879822406, 161.5858368580409, -155.6989798598866, 66.80131188771972, -13.28068155288572];
    const c = [-0.007784894002430293, -0.3223964580411365, -2.400758277161838, -2.549732539343734, 4.374664141464968, 2.938163982698783];
    const d = [0.007784695709041462, 0.3224671290700398, 2.445134137142996, 3.754408661907416];
    const pl = 0.02425, ph = 1 - pl; let q, r;
    if (p < pl) { q = Math.sqrt(-2 * Math.log(p)); return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1); }
    if (p <= ph) { q = p - 0.5; r = q * q; return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1); }
    q = Math.sqrt(-2 * Math.log(1 - p)); return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  function rng(seed) { let s = seed >>> 0; return () => { s = (s + 0x6D2B79F5) | 0; let t = Math.imul(s ^ (s >>> 15), 1 | s); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
  /** Bootstrap der Trade-Ergebnisse: Unsicherheit des Erwartungswerts und Drawdown-Verteilung. */
  function monteCarlo(rs, iters, seed) {
    if (rs.length < 5) return null;
    const R = rng(seed || 1), means = [], dds = [], totals = [];
    for (let k = 0; k < (iters || 2000); k++) {
      let s = 0, eq = 0, pk = 0, dd = 0;
      for (let j = 0; j < rs.length; j++) { const x = rs[Math.floor(R() * rs.length)]; s += x; eq += x; pk = Math.max(pk, eq); dd = Math.max(dd, pk - eq); }
      means.push(s / rs.length); totals.push(s); dds.push(dd);
    }
    const q = (a, p) => { const b = a.slice().sort((x, y) => x - y); return b[Math.min(b.length - 1, Math.floor(p * b.length))]; };
    return { expR_p05: q(means, 0.05), expR_p50: q(means, 0.5), expR_p95: q(means, 0.95), pMeanLE0: means.filter((m) => m <= 0).length / means.length, maxDD_p50: q(dds, 0.5), maxDD_p95: q(dds, 0.95), total_p05: q(totals, 0.05) };
  }
  /** Deflated Sharpe Ratio (Bailey & López de Prado, 2014) auf Trade-Basis; srTrials = Sharpe aller getesteten Varianten. */
  function deflatedSharpe(rs, srTrials) {
    const n = rs.length; if (n < 10 || !srTrials || srTrials.length < 2) return NA;
    const m = avg(rs), sd = Math.sqrt(rs.reduce((a, x) => a + (x - m) ** 2, 0) / (n - 1)); if (!(sd > 0)) return NA;
    const sr = m / sd, g3 = rs.reduce((a, x) => a + ((x - m) / sd) ** 3, 0) / n, g4 = rs.reduce((a, x) => a + ((x - m) / sd) ** 4, 0) / n;
    const tm = avg(srTrials), varSR = srTrials.reduce((a, x) => a + (x - tm) ** 2, 0) / (srTrials.length - 1), N = srTrials.length, eg = 0.5772156649;
    const sr0 = Math.sqrt(Math.max(varSR, 1e-12)) * ((1 - eg) * normInv(1 - 1 / N) + eg * normInv(1 - 1 / (N * Math.E)));
    const den = Math.sqrt(Math.max(1e-12, 1 - g3 * sr + (g4 - 1) / 4 * sr * sr));
    return normCdf((sr - sr0) * Math.sqrt(n - 1) / den);
  }
  /**
   * Probability of Backtest Overfitting via CSCV (Bailey, Borwein, López de Prado, Zhu 2015).
   * blockPerf[v][s] = Summe R der Variante v im Zeitblock s (S gerade). Ergebnis: Anteil der Aufteilungen,
   * in denen die IS-beste Variante OOS unter dem Median liegt.
   */
  function pbo(blockPerf) {
    const V = blockPerf.length; if (V < 2) return NA; const S = blockPerf[0].length; if (S < 4 || S % 2) return NA;
    const idx = [...Array(S).keys()], combos = [];
    (function rec(start, cur) { if (cur.length === S / 2) { combos.push(cur.slice()); return; } for (let k = start; k < S; k++) { cur.push(k); rec(k + 1, cur); cur.pop(); } })(0, []);
    let below = 0, total = 0;
    for (const isSet of combos) {
      const oos = idx.filter((k) => !isSet.includes(k));
      const isPerf = blockPerf.map((v) => isSet.reduce((a, k) => a + v[k], 0)), oosPerf = blockPerf.map((v) => oos.reduce((a, k) => a + v[k], 0));
      const best = isPerf.indexOf(Math.max(...isPerf));
      const rank = oosPerf.filter((x) => x < oosPerf[best]).length + 0.5 * (oosPerf.filter((x) => x === oosPerf[best]).length - 1);
      const w = (rank + 0.5) / V; const lambda = Math.log(w / (1 - w));
      if (lambda <= 0) below++; total++;
    }
    return below / total;
  }

  // ───────────── Validierung ─────────────
  function* gridVariants(grid) {
    const keys = Object.keys(grid || {}); if (!keys.length) { yield {}; return; }
    const rec = function* (k, acc) { if (k === keys.length) { yield Object.assign({}, acc); return; } for (const v of grid[keys[k]]) { acc[keys[k]] = v; yield* rec(k + 1, acc); } };
    yield* rec(0, {});
  }
  const sliceT = (bars, a, b) => bars.filter((x) => x.time >= a && x.time < b);
  /**
   * Vollständige Validierung einer Strategie auf einem Markt/TF. Nichts wird auf dem Testteil optimiert.
   * Ablauf: (1) Basisregeln (Original-Defaults) auf IS (70 %) und OOS (30 %), (2) Kostensensitivität ×0/×1/×2 auf OOS,
   * (3) Walk-Forward (5 Folds: Parameterwahl NUR auf dem jeweils vorherigen Abschnitt), (4) Monte-Carlo auf OOS,
   * (5) Parameterstabilität + PBO über das Gitter, (6) DSR der Basisregeln unter Berücksichtigung ALLER Varianten.
   */
  function validate(strategy, bars, ctx, cost, opts) {
    opts = Object.assign({ isFrac: 0.7, folds: 5, warm: 300, minTrainTrades: 10 }, opts || {});
    const t0 = bars[0].time, t1 = bars[bars.length - 1].time + 1, tCut = bars[Math.floor(bars.length * opts.isFrac)].time;
    const runP = (params, a, b, c2) => {
      // Aufwärmphase: Indikatoren brauchen Vorlauf; gezählt werden nur Trades mit Einstieg ab a
      const pre = bars.filter((x) => x.time < a).slice(-opts.warm);
      const r = backtest(strategy, pre.concat(sliceT(bars, a, b)), params, ctx, c2 || cost);
      r.trades = r.trades.filter((t) => t.entryTime >= a); return r;
    };
    const log = [];
    const full = runP({}, t0, t1), is = runP({}, t0, tCut), oos = runP({}, tCut, t1);
    const costs = [0, 1, 2].map((m) => ({ mult: m, m: metrics(runP({}, tCut, t1, Object.assign({}, cost, { mult: m })).trades, ctx) }));
    // Gitter: alle Varianten auf IS (für Stabilität, PBO-Blöcke über die gesamte Historie)
    const variants = [...gridVariants(strategy.grid)];
    const S = 8, edges = Array.from({ length: S + 1 }, (_, k) => bars[Math.min(bars.length - 1, Math.floor(k * bars.length / S))].time); edges[S] = t1;
    const varRes = variants.map((v) => {
      const all = runP(v, t0, t1).trades, isT = all.filter((t) => t.entryTime < tCut);
      const mIS = metrics(isT, ctx);
      log.push({ params: v, period: "IS", trades: mIS.trades, expR: mIS.expR });
      const blocks = edges.slice(0, S).map((a, k) => all.filter((t) => t.entryTime >= a && t.entryTime < edges[k + 1]).reduce((x, t) => x + t.r, 0));
      const rs = all.map((t) => t.r), m = avg(rs), sd = rs.length > 1 ? Math.sqrt(rs.reduce((a2, x) => a2 + (x - m) ** 2, 0) / (rs.length - 1)) : NA;
      return { params: v, mIS, blocks, sr: sd > 0 ? m / sd : 0 };
    });
    const posShare = varRes.filter((x) => x.mIS.trades >= opts.minTrainTrades && x.mIS.expR > 0).length / varRes.length;
    // Walk-Forward
    const fEdges = Array.from({ length: opts.folds + 2 }, (_, k) => bars[Math.min(bars.length - 1, Math.floor(k * bars.length / (opts.folds + 1)))].time); fEdges[opts.folds + 1] = t1;
    const wf = []; let wfTrades = [];
    for (let k = 1; k <= opts.folds; k++) {
      const trainA = fEdges[k - 1], trainB = fEdges[k], testB = fEdges[k + 1];
      let best = null;
      for (const v of variants) { const m = metrics(runP(v, trainA, trainB).trades, ctx); if (m.trades >= opts.minTrainTrades && (!best || m.expR > best.m.expR)) best = { v, m }; }
      const chosen = best ? best.v : {};
      const tt = runP(chosen, trainB, testB).trades; wfTrades = wfTrades.concat(tt);
      const mt = metrics(tt, ctx);
      wf.push({ fold: k, train: [trainA, trainB], test: [trainB, testB], params: chosen, trainExpR: best ? best.m.expR : NA, testTrades: mt.trades, testExpR: mt.expR });
      log.push({ params: chosen, period: `WF${k}-OOS`, trades: mt.trades, expR: mt.expR });
    }
    const oosR = oos.trades.map((t) => t.r);
    // Regime-Aufteilung der OOS-Trades (Regime beim Einstieg)
    const reg = regimes(bars), regAt = new Map(bars.map((b, i) => [b.time, reg[i]]));
    const byReg = {};
    for (const t of oos.trades) { const rg = regAt.get(t.entryTime); for (const lab of rg ? rg.labels : ["UNKNOWN"]) { (byReg[lab] = byReg[lab] || []).push(t.r); } }
    const regime = Object.fromEntries(Object.entries(byReg).map(([k, a]) => [k, { trades: a.length, expR: avg(a) }]));
    // Session-Aufteilung (Einstieg, UTC)
    const sess = {}; for (const t of oos.trades) { const h = utcH(t.entryTime), k = h < 7 ? "Asien" : h < 13 ? "London" : h < 21 ? "New York" : "Spät"; (sess[k] = sess[k] || []).push(t.r); }
    return {
      strategy: strategy.id, version: strategy.version, market: ctx.market, tf: ctx.tf, from: t0, to: t1 - 1, cut: tCut, bars: bars.length, cost,
      full: metrics(full.trades, ctx), is: metrics(is.trades, ctx), oos: metrics(oos.trades, ctx), exposure: full.exposure,
      costSensitivity: costs.map((c) => ({ mult: c.mult, expR: c.m.expR, trades: c.m.trades })),
      walkForward: { folds: wf, metrics: metrics(wfTrades, ctx), positiveFolds: wf.filter((f) => f.testTrades > 0 && f.testExpR > 0).length },
      monteCarlo: monteCarlo(oosR, 2000, 7), dsr: deflatedSharpe(full.trades.map((t) => t.r), varRes.map((v) => v.sr)),
      pbo: pbo(varRes.map((v) => v.blocks)), paramStability: { variants: variants.length, positiveShareIS: posShare },
      regime, sessions: Object.fromEntries(Object.entries(sess).map(([k, a]) => [k, { trades: a.length, expR: avg(a) }])),
      trials: log.length, trialLog: log,
    };
  }

  // ───────────── Freigabe-Kriterien (vor den Tests festgelegt, siehe docs/GOVERNANCE.md) ─────────────
  const GATE = {
    minOosTrades: 30,          // darunter ist der Mittelwert statistisch kaum belastbar
    minWfTrades: 30,
    oosExpRMin: 0,             // Erwartungswert nach Basiskosten > 0
    costStressExpRMin: 0,      // auch bei doppelten Kosten > 0 (Gold-Spread schwankt)
    wfPositiveFoldsMin: 0.6,   // ≥ 60 % der Walk-Forward-Folds positiv
    bootstrapPMax: 0.1,        // Bootstrap: P(Erwartungswert ≤ 0) < 10 %
    pboMax: 0.5,               // PBO < 50 %
    dsrMin: 0.8,               // Deflated Sharpe ≥ 0,8 (nach Mehrfachtests)
  };
  function gate(v) {
    const checks = [
      ["OOS-Trades ≥ " + GATE.minOosTrades, v.oos.trades >= GATE.minOosTrades, v.oos.trades],
      ["Walk-Forward-Trades ≥ " + GATE.minWfTrades, v.walkForward.metrics.trades >= GATE.minWfTrades, v.walkForward.metrics.trades],
      ["OOS-Erwartungswert > 0 R", v.oos.expR > GATE.oosExpRMin, v.oos.expR],
      ["OOS bei doppelten Kosten > 0 R", (v.costSensitivity.find((c) => c.mult === 2) || {}).expR > GATE.costStressExpRMin, (v.costSensitivity.find((c) => c.mult === 2) || {}).expR],
      ["Walk-Forward-Erwartungswert > 0 R", v.walkForward.metrics.expR > 0, v.walkForward.metrics.expR],
      [`≥ ${GATE.wfPositiveFoldsMin * 100} % positive WF-Folds`, v.walkForward.positiveFolds / v.walkForward.folds.length >= GATE.wfPositiveFoldsMin, `${v.walkForward.positiveFolds}/${v.walkForward.folds.length}`],
      [`Bootstrap P(E ≤ 0) < ${GATE.bootstrapPMax * 100} %`, v.monteCarlo !== null && v.monteCarlo.pMeanLE0 < GATE.bootstrapPMax, v.monteCarlo ? v.monteCarlo.pMeanLE0 : "zu wenige Trades"],
      [`PBO < ${GATE.pboMax * 100} %`, na(v.pbo) || v.pbo < GATE.pboMax, v.pbo],
      [`Deflated Sharpe ≥ ${GATE.dsrMin}`, !na(v.dsr) && v.dsr >= GATE.dsrMin, v.dsr],
    ];
    return { passed: checks.every((c) => c[1]), checks: checks.map(([name, ok, value]) => ({ name, ok, value })) };
  }

  // ───────────── Lebenszyklus (keine Sprünge) ─────────────
  const LIFECYCLE = ["RESEARCH", "RECONSTRUCTED", "BACKTESTED", "ROBUSTNESS_TEST", "PAPER_TEST", "PROVISIONAL"];
  const TERMINAL = ["REJECTED", "SUSPENDED"];
  function transition(entry, to, reason, at) {
    const from = entry.status;
    const iFrom = LIFECYCLE.indexOf(from), iTo = LIFECYCLE.indexOf(to);
    const ok = (iTo >= 0 && iFrom >= 0 && iTo === iFrom + 1) || (TERMINAL.includes(to) && from !== to) || (from === "SUSPENDED" && to === "ROBUSTNESS_TEST") || (from === "REJECTED" && to === "RECONSTRUCTED");
    if (!ok) throw new Error(`Unzulässiger Statuswechsel ${from} → ${to}`);
    entry.status = to; (entry.history = entry.history || []).push({ from, to, reason, at });
    return entry;
  }

  // ───────────── Vorwärts-Paper (PAPER_TEST): dieselben Regeln, Ausführung zum Kurs bei Erkennung ─────────────
  /**
   * Ein Schritt des Vorwärts-Paper-Tests. acct = { balance, peak, pos, closed, lastBar, log, cfg:{riskPct} } (wird verändert)
   * bars = geschlossene Kerzen; fill = { now, price } (zuletzt verfügbarer Kurs); risk(p, acct) → { ok, reasons, sizing } (Risk-Engine)
   * Regeln: Stop/Ziele werden ab der Kerze NACH dem Einstieg geprüft (Stop zuerst, Gap → Eröffnung);
   * Strategie-Ausstiege und Einstiege nur, wenn die Entscheidungskerze frisch ist (≤ max(TF, 15 min) alt).
   */
  function forwardStep(acct, strategy, params, bars, ctx, fill, cost, risk) {
    const p = Object.assign({}, strategy.defaults, params || {}), tf = ctx.tf, fx = ctx.eurusd > 0 ? ctx.eurusd : 1;
    cost = Object.assign({ spread: 0, slippage: 0, commissionPct: 0, slipPct: 0 }, cost || {});
    const side = (px) => cost.spread / 2 + cost.slippage + (cost.commissionPct + cost.slipPct) / 100 * px;
    acct.closed = acct.closed || []; acct.log = acct.log || [];
    const closePos = (time, price, reason, stop) => {
      const ps = acct.pos, c = side(price) + (stop ? cost.slippage + cost.slipPct / 100 * price : 0);
      ps.realized += ps.left * ps.dir * (price - ps.entry) / ps.risk; ps.costR += ps.left * c / ps.risk; ps.left = 0;
      const r = ps.realized - ps.costR, pnlEur = r * ps.riskEur;
      acct.balance += pnlEur; acct.peak = Math.max(acct.peak || acct.balance, acct.balance);
      acct.closed.push({ dir: ps.dir, signalTime: ps.signalTime, signalPrice: ps.signalPrice, entryTime: ps.fillTime, entry: ps.entry, stop: ps.stop, exitTime: time, exitPrice: price, r, pnlEur, reason, units: ps.units, costEur: ps.costR * ps.riskEur, balanceAfter: acct.balance, tag: ps.tag });
      acct.pos = null;
    };
    // 1) offene Position gegen neue geschlossene Kerzen prüfen
    for (const b of bars) {
      if (!acct.pos || b.time <= (acct.pos.checkedTo ?? acct.pos.fillBar)) continue;
      const ps = acct.pos, d = ps.dir;
      if (d === 1 ? b.open <= ps.sl : b.open >= ps.sl) closePos(b.time, b.open, "Stop (Gap)", true);
      else if (d === 1 ? b.low <= ps.sl : b.high >= ps.sl) closePos(b.time, ps.sl, ps.sl === ps.stop ? "Stop" : "Stop nachgezogen", true);
      else {
        for (const t of ps.targets) {
          if (t.done || !(d === 1 ? b.high >= t.price : b.low <= t.price)) continue;
          const fr = Math.min(t.frac, ps.left); ps.realized += fr * d * (t.price - ps.entry) / ps.risk; ps.costR += fr * side(t.price) / ps.risk; ps.left -= fr; t.done = true;
          if (t.be) ps.sl = ps.entry;
          if (ps.left <= 1e-9) { ps.left = 0; const r = ps.realized - ps.costR; acct.balance += r * ps.riskEur; acct.peak = Math.max(acct.peak, acct.balance); acct.closed.push({ dir: d, signalTime: ps.signalTime, entryTime: ps.fillTime, entry: ps.entry, stop: ps.stop, exitTime: b.time, exitPrice: t.price, r, pnlEur: r * ps.riskEur, reason: "Ziel", units: ps.units, costEur: ps.costR * ps.riskEur, balanceAfter: acct.balance, tag: ps.tag }); acct.pos = null; break; }
        }
        if (acct.pos) { acct.pos.barsHeld = (acct.pos.barsHeld || 0) + 1; if (acct.pos.maxBars && acct.pos.barsHeld >= acct.pos.maxBars) closePos(b.time, b.close, "Zeit-Stop", false); }
      }
      if (acct.pos) acct.pos.checkedTo = b.time;
    }
    // 2) Entscheidung der Strategie auf der letzten geschlossenen Kerze (Zustand über alle Kerzen aufbauen)
    const n = bars.length; if (!n) return { action: "none" };
    const st = strategy.prepare(bars, p, ctx);
    let o = null; for (let i = 0; i < n; i++) o = strategy.decide(st, i, i === n - 1 ? acct.pos : null);
    const last = bars[n - 1];
    if (last.time <= (acct.lastBar || 0)) return { action: "none" };
    acct.lastBar = last.time;
    const fresh = fill.now - (last.time + tf) <= Math.max(tf, 900);
    if (!o) return { action: "none" };
    if (!fresh) { acct.log.push({ t: fill.now, bar: last.time, status: "EXPIRED", reason: "Entscheidung zu spät erkannt" }); return { action: "expired" }; }
    if (o.side === "exit" && acct.pos) { closePos(fill.now, fill.price, o.reason, false); acct.log.push({ t: fill.now, bar: last.time, status: "EXIT", reason: o.reason }); return { action: "exit" }; }
    if (o.side !== "entry" || acct.pos) return { action: "none" };
    const prop = { dir: o.dir, entry: fill.price, sl: o.stop, targets: o.targets.length ? o.targets.map((t) => fill.price + o.dir * t.r * Math.abs(fill.price - o.stop)) : [fill.price + o.dir * 3 * Math.abs(fill.price - o.stop), fill.price + o.dir * 3 * Math.abs(fill.price - o.stop)], spread: cost.spread, slippage: cost.slippage + cost.slipPct / 100 * fill.price, commissionPct: cost.commissionPct, time: fill.now, dataStatus: fill.dataStatus || "LIVE" };
    if (o.dir === 1 ? fill.price <= o.stop : fill.price >= o.stop) { acct.log.push({ t: fill.now, bar: last.time, status: "INVALIDATED", reason: "Kurs bereits jenseits des Stops" }); return { action: "invalidated" }; }
    const rc = risk ? risk(prop, acct) : { ok: true, sizing: { units: acct.balance * 0.01 * fx / Math.abs(fill.price - o.stop), riskEur: acct.balance * 0.01 } };
    if (!rc.ok) { acct.log.push({ t: fill.now, bar: last.time, status: "BLOCKED", reason: rc.reasons.join("; ") }); return { action: "blocked", reasons: rc.reasons }; }
    const riskDist = Math.abs(fill.price - o.stop);
    acct.pos = { dir: o.dir, entry: fill.price, stop: o.stop, sl: o.stop, risk: riskDist, units: rc.sizing.units, riskEur: rc.sizing.units * riskDist / fx, left: 1, realized: 0, costR: side(fill.price) / riskDist,
      targets: o.targets.map((t) => Object.assign({}, t, { price: fill.price + o.dir * t.r * riskDist, done: false })), maxBars: o.maxBars, tag: o.tag,
      signalTime: last.time, signalPrice: last.close, fillTime: fill.now, fillBar: last.time, checkedTo: last.time };
    acct.log.push({ t: fill.now, bar: last.time, status: "OPENED", reason: `${o.dir === 1 ? "Long" : "Short"} @ ${fill.price}` });
    if (acct.log.length > 300) acct.log = acct.log.slice(-300);
    return { action: "opened" };
  }

  return { STRATEGIES, with3R, volumeProfile, dayFlat, usFlat, dayFlatFor, DAYTRADE, forwardStep, backtest, metrics, validate, gate, GATE, regimes, monteCarlo, deflatedSharpe, pbo, normCdf, normInv, transition, LIFECYCLE, TERMINAL, gridVariants };
});
