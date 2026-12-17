/*
 * micro.js – MEGAMIND Micro-Profit-Capture-Engine (1-Minuten-Scalping, Gold und EUR/USD). Browser: window.TOIMicro · Node: module.exports
 *
 * Reine Logik ohne Netz und ohne Zustand außerhalb der übergebenen Objekte (testbar, im Backtest und live identisch):
 *   prepare()   Indikatoren je 1m-Kerze (1m Ausführung, 5m lokaler Kontext, 15m übergeordneter Kontext) + Order Flow (Stellvertreter)
 *   features()  14 Faktoren, je Richtung ausgerichtet (getrennte LONG- und SHORT-Modelle)
 *   regime()    Marktregime → erlaubte Strategien (Strategy Selection)
 *   detect()    Strategien A–E (Momentum, Liquidity Sweep, Absorption, Breakout, Range) – jede nur mit eigenen Bedingungen
 *   plan()      Positionsgröße aus Risikobudget (1 % des Kontos) und Hebelgrenze, Netto-Ziel in USD, Kosten, Machbarkeit
 *   riskCheck() unabhängige Risikoprüfung vor jeder Order (Tagesverlust, Drawdown/Kill, Serie, Cooldown, eine Position, Spread …)
 *   manage()    Exit-Engine: Ziel, Stop, Break-even/Gewinnschutz (Stop wird nur enger, nie weiter), Zeit, Invalidierung, Notfall
 *   Model       logistische Regression je Richtung + Platt-Kalibrierung; EV = p × Ø Gewinn − (1 − p) × Ø Verlust (netto)
 *   simulate()  sequentieller Backtest (eine Position, Einstieg zum nächsten Eröffnungskurs, Spread/Slippage/Verzögerung)
 *   stats()     Win Rate, Ø Gewinn/Verlust, Erwartungswert, Profit Factor, Sharpe, Sortino, Max-Drawdown, Serien, MFE/MAE, Kosten, Bootstrap
 *   classify()  Fehleranalyse je Trade
 *
 * Grundsätze: keine erfundenen Daten (fehlt Order Flow, sind die Flow-Faktoren 0 und Strategie C handelt nicht), Wahrscheinlichkeiten sind
 * Modellwerte für „Netto-Gewinn bei Ausstieg“ – keine Gewinnzusage. Kein Martingale, keine Stop-Erweiterung, keine Risikoerhöhung nach Verlusten.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIMicro = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  const fin = Number.isFinite, clip = (x, a) => (fin(x) ? Math.max(-a, Math.min(a, x)) : 0), sgn = (x) => (x > 0 ? 1 : x < 0 ? -1 : 0);

  // ───────────── Konfiguration (Vorgabe: 50 USD je Bot, Gold 20×, EUR/USD 30×, 1 % Risiko, Ziel 0,60–1,00 USD netto) ─────────────
  const MARKETS = {
    GOLD: { capitalUsd: 50, lev: 20, spread: 0.25, slip: 0.05, stopSlip: 0.10, dp: 2, minMarginUsd: 10, label: "Gold (eToro GOLD)" },
    EURUSD: { capitalUsd: 50, lev: 30, spread: 0.00002, slip: 0.00001, stopSlip: 0.00002, dp: 5, minMarginUsd: 10, label: "EUR/USD (eToro)" },
  };
  const DEFAULTS = {
    riskPct: 1,               // Verlust am Stop inkl. Kosten ≤ 1 % des aktuellen Kontos (50 USD → 0,50 USD)
    targetUsd: 0.6,           // Netto-Gewinnziel je Trade (Forschungsparameter 0,40–1,00)
    stopModel: "struct",      // struct (Struktur der Strategie, 0,6–2,5 ATR) | atr1 | atr15
    beAt: 0.6,                // ab 60 % des Zielwegs: Stop auf Einstand + Kosten (netto ±0)
    trailAt: 0.8,             // ab 80 %: Stop sichert 50 % des bisher besten Buchgewinns
    trailLock: 0.5,
    maxHold: { A: 15, B: 20, C: 20, D: 15, E: 25, F: 8, G: 8, H: 6, I: 6, J: 8, K: 12, L: 10, M: 10 }, // Zeit-Exit in Minuten je Strategie
    maxTargetMove: 1.25,      // Ziel weiter als 1,25 × ATR(1m) × √Haltedauer → Bewegung nach Kosten zu klein → NO TRADE
    minEvUsd: 0.01,           // erwarteter Netto-Ertrag muss > 0,01 USD sein (je Stufe eigener Wert, siehe TIERS)
    dailyLossPct: 3,          // Tagesverlust 3 % → Pause bis UTC-Tageswechsel
    killDdPct: 10,            // Drawdown 10 % vom Höchststand → Kill-Switch (Neustart nur manuell)
    maxConsecLosses: 4,       // 4 Verluste in Folge → 60 min Pause
    consecPauseMin: 60,       // Research testet 60/30/15/5 min (pauseTest); live nie unter 15 min
    cooldownMin: 0,           // keine pauschale Wartezeit mehr …
    cooldownBars: 1,          // … nach einem Verlust frühestens auf der NÄCHSTEN abgeschlossenen 1m-Kerze ein neues Setup
    revengeMin: 10,           // nach Verlust: gleiche Richtung + gleiches Setup binnen 10 min = Fortsetzung des Verlusttrades → gesperrt
    maxTradesPerDay: 200,
    maxSpreadX: 3,            // Spread > 3 × Normalwert → kein Einstieg, offene Position: Notfall-Exit nur bei Datenausfall
    staleS: 150,              // Kurs älter als 150 s → Notfall-Exit (Datenausfall)
  };
  const STRATS = {
    A: { id: "A", name: "Momentum Capture", short: "Momentum", tier: "STANDARD" },
    B: { id: "B", name: "Liquidity Sweep Reversal", short: "Sweep", tier: "STANDARD" },
    C: { id: "C", name: "Absorption Reversal", short: "Absorption", needsFlow: true, tier: "STANDARD" },
    D: { id: "D", name: "Breakout Capture", short: "Breakout", tier: "STANDARD" },
    E: { id: "E", name: "Range Micro-Scalping", short: "Range", tier: "STANDARD" },
    // 4.24 – kontinuierliche Micro-Setups (kleine, häufige Bewegungen)
    F: { id: "F", name: "Micro-Pullback", short: "Pullback", tier: "SCALP" },
    G: { id: "G", name: "EMA9-Reclaim", short: "EMA9-Reclaim", tier: "SCALP" },
    H: { id: "H", name: "Momentum-Welle (3–5 Kerzen)", short: "Welle", tier: "SCALP" },
    I: { id: "I", name: "Lokaler Hoch/Tief-Ausbruch", short: "Lokal-Ausbruch", tier: "SCALP" },
    J: { id: "J", name: "Kurzfristige Gegenbewegung", short: "Gegenbewegung", tier: "SCALP" },
    K: { id: "K", name: "Range-Rotation", short: "Rotation", tier: "SCALP" },
    L: { id: "L", name: "Fortsetzung nach Konsolidierung", short: "Konsolidierung", tier: "STANDARD" },
    M: { id: "M", name: "Fehlausbruch mit Rückeroberung", short: "Fehlausbruch", tier: "STANDARD" },
  };
  const LEGACY = ["A", "B", "C", "D", "E"]; // Stand 4.23 (Vergleich alt ↔ neu)
  /**
   * Signalstufen mit eigenen Entry-, Exit- und Kostenparametern.
   * SCALP: kleine kurze Bewegungen · STANDARD: bestätigte Momentum-/Breakout-Setups · PREMIUM: Momentum + Order Flow + Struktur + Raum stimmen überein.
   */
  const TIERS = {
    SCALP: { id: "SCALP", name: "Scalp", targetUsd: 0.3, holdX: 1, beAt: 0.5, trailAt: 0.75, trailLock: 0.5, maxTargetMove: 1.0, maxCostAtr: 0.5, minEvUsd: 0.005 },
    STANDARD: { id: "STANDARD", name: "Standard", targetUsd: 0.6, holdX: 1, beAt: 0.6, trailAt: 0.8, trailLock: 0.5, maxTargetMove: 1.25, maxCostAtr: 0.7, minEvUsd: 0.01 },
    PREMIUM: { id: "PREMIUM", name: "Premium", targetUsd: 0.8, holdX: 1.3, beAt: 0.6, trailAt: 0.85, trailLock: 0.5, maxTargetMove: 1.5, maxCostAtr: 1.0, minEvUsd: 0.01 },
  };
  const LEGACY_T = { id: "STANDARD", name: "Standard (4.23)", targetUsd: 0.6, holdX: 1, beAt: 0.6, trailAt: 0.8, trailLock: 0.5, maxTargetMove: 1.25, maxCostAtr: 0, minEvUsd: 0.02 };
  const LEGACY_TIERS = { SCALP: LEGACY_T, STANDARD: LEGACY_T, PREMIUM: LEGACY_T };
  const LEGACY_LIMITS = { cooldownMin: 2, cooldownBars: 0, revengeMin: 0, maxTradesPerDay: 60, minEvUsd: 0.02, consecPauseMin: 60 };
  /** Gründe für NO TRADE (getrennt gezählt und im Dashboard gezeigt) */
  const NT = {
    NO_SETUP: "kein erkanntes Setup", REGIME: "Regimefilter (Setup passt nicht zum Marktregime)", TARGET: "Zielbewegung zu groß für die Volatilität",
    SPREAD: "Spread / Kosten zu hoch", EV: "erwarteter Nettogewinn zu niedrig", PROB: "Modellwahrscheinlichkeit unter der Gewinnschwelle",
    NOT_APPROVED: "Strategie nicht freigegeben (abgelehnt)", RISK: "Risikolimit erreicht", BUSY: "Position offen (ein Trade nach dem anderen)",
    DATA: "Daten unzureichend / Markt schließt", PAUSED: "Bot pausiert oder gestoppt", TRADE: "Trade eröffnet",
  };
  const FEATURES = [
    ["mom", "Micro-Momentum (5 min)"], ["acc", "Preisbeschleunigung"], ["cvd", "CVD-Richtung (5 min)"], ["delta", "Delta der Kerze (z)"],
    ["absorb", "Absorption"], ["sweep", "Liquidity Sweep"], ["book", "Orderbuch-Ungleichgewicht"], ["volAnom", "Volumen-Anomalie"],
    ["struct", "Marktstruktur (EMA 9/21)"], ["vola", "Volatilität (Perzentil)"], ["room", "Abstand Gegenzone (ATR)"], ["mtf", "5m/15m-Kontext"],
    ["cost", "Kosten / ATR"], ["expMove", "erwartete Bewegung / Zielweg"],
  ];
  const SIGNED = new Set(["mom", "acc", "cvd", "delta", "absorb", "sweep", "book", "volAnom", "struct", "mtf"]); // Vorzeichen = Richtung → je Modell ausgerichtet

  // ───────────── Indikatoren ─────────────
  function ema(a, n) { const k = 2 / (n + 1), o = new Array(a.length); let e = NaN; for (let i = 0; i < a.length; i++) { const v = a[i]; if (!fin(v)) { o[i] = e; continue; } e = fin(e) ? e + k * (v - e) : v; o[i] = e; } return o; }
  function atrW(bars, n) { const o = new Array(bars.length); let a = NaN; for (let i = 0; i < bars.length; i++) { const b = bars[i], pc = i ? bars[i - 1].close : b.open, tr = Math.max(b.high - b.low, Math.abs(b.high - pc), Math.abs(b.low - pc)); a = fin(a) ? a + (tr - a) / n : tr; o[i] = a; } return o; }
  /** 1m → tf-Kerzen (nur vollständige Fenster); map[i] = Index der zuletzt ABGESCHLOSSENEN tf-Kerze bei Schluss der 1m-Kerze i */
  function aggregate(bars, tf) {
    const out = [], map = new Array(bars.length).fill(-1); let cur = null;
    for (let i = 0; i < bars.length; i++) {
      const b = bars[i], t0 = Math.floor(b.time / tf) * tf;
      if (!cur || cur.time !== t0) { cur = { time: t0, open: b.open, high: b.high, low: b.low, close: b.close, n: 0 }; out.push(cur); }
      cur.high = Math.max(cur.high, b.high); cur.low = Math.min(cur.low, b.low); cur.close = b.close; cur.n++;
      map[i] = b.time + 60 >= t0 + tf ? out.length - 1 : out.length - 2; // diese 1m schließt das Fenster → es ist abgeschlossen
    }
    return { bars: out, map };
  }
  function rollMax(a, n, i) { let m = -Infinity; for (let k = Math.max(0, i - n); k < i; k++) if (a[k] > m) m = a[k]; return m; }
  function rollMin(a, n, i) { let m = Infinity; for (let k = Math.max(0, i - n); k < i; k++) if (a[k] < m) m = a[k]; return m; }

  /**
   * bars: eToro-1m-Kerzen {time, open, high, low, close} (Live) bzw. Stellvertreter-Pfad (Backtest).
   * flow: Map time → {vol, delta} aus öffentlichen Binance-Trades (Stellvertreter, KEIN eToro-Orderflow) oder null.
   */
  function prepare(bars, flow, opt) {
    opt = opt || {};
    const n = bars.length, H = bars.map((b) => b.high), L = bars.map((b) => b.low), C = bars.map((b) => b.close);
    const atr = atrW(bars, 14), e9 = ema(C, 9), e21 = ema(C, 21);
    const tr = bars.map((b, i) => Math.max(b.high - b.low, i ? Math.abs(b.high - bars[i - 1].close) : 0, i ? Math.abs(b.low - bars[i - 1].close) : 0));
    const vol = new Array(n).fill(NaN), dl = new Array(n).fill(NaN);
    if (flow) for (let i = 0; i < n; i++) { const f = flow.get(bars[i].time); if (f && fin(f.vol)) { vol[i] = f.vol; dl[i] = f.delta; } }
    const dz = new Array(n).fill(0), vz = new Array(n).fill(0), cvd5 = new Array(n).fill(0), hasFlow = new Array(n).fill(false);
    // gleitende Fenster (60 Kerzen) für Delta-Streuung und Volumen-Median
    for (let i = 0; i < n; i++) {
      if (!fin(vol[i])) continue;
      let s = 0, ss = 0, c = 0; const vs = [];
      for (let k = Math.max(0, i - 60); k < i; k++) if (fin(dl[k])) { s += dl[k]; ss += dl[k] * dl[k]; c++; vs.push(vol[k]); }
      if (c < 20) continue;
      const sd = Math.sqrt(Math.max(1e-12, ss / c - (s / c) ** 2)); vs.sort((a, b) => a - b); const med = vs[vs.length >> 1] || 0;
      hasFlow[i] = true; dz[i] = clip(dl[i] / sd, 5); vz[i] = med > 0 ? Math.min(10, vol[i] / med) : 0;
      let c5 = 0, k5 = 0; for (let k = Math.max(0, i - 4); k <= i; k++) if (fin(dl[k])) { c5 += dl[k]; k5++; } cvd5[i] = clip(c5 / (sd * Math.sqrt(Math.max(1, k5))), 5);
    }
    const a5 = aggregate(bars, 300), a15 = aggregate(bars, 900);
    const e5 = ema(a5.bars.map((b) => b.close), 20), at5 = atrW(a5.bars, 14), at15 = atrW(a15.bars, 14);
    const er15 = a15.bars.map((b, j) => { if (j < 12) return NaN; let p = 0; for (let k = j - 11; k <= j; k++) p += Math.abs(a15.bars[k].close - a15.bars[k - 1].close); return p > 0 ? (b.close - a15.bars[j - 12].close) / p : 0; });
    const trS = new Array(n).fill(NaN), trL = new Array(n).fill(NaN), atrPct = new Array(n).fill(0.5);
    let s20 = 0, s240 = 0;
    for (let i = 0; i < n; i++) {
      s20 += tr[i]; s240 += tr[i]; if (i >= 20) s20 -= tr[i - 20]; if (i >= 240) s240 -= tr[i - 240];
      if (i >= 240) { trS[i] = s20 / 20; trL[i] = s240 / 240; }
      if (i >= 300 && i % 15 === 0) { const w = atr.slice(i - 300, i).filter(fin).sort((a, b) => a - b); let r = 0; while (r < w.length && w[r] < atr[i]) r++; for (let k = i; k < Math.min(n, i + 15); k++) atrPct[k] = r / w.length; }
    }
    return { bars, n, H, L, C, atr, e9, e21, tr, dz, vz, cvd5, hasFlow, vol, dl, a5, a15, e5, at5, at15, er15, trS, trL, atrPct, book: opt.book || null, cost: opt.cost || null };
  }

  /** Kontext 5m/15m bei Schluss der 1m-Kerze i (nur abgeschlossene Fenster) */
  function ctxAt(P, i) {
    const j5 = P.a5.map[i], j15 = P.a15.map[i];
    const slope5 = j5 >= 3 && fin(P.at5[j5]) && P.at5[j5] > 0 ? (P.e5[j5] - P.e5[j5 - 3]) / P.at5[j5] : 0;
    const er = j15 >= 0 && fin(P.er15[j15]) ? P.er15[j15] : 0;
    const expans = fin(P.trS[i]) && P.trL[i] > 0 ? P.trS[i] / P.trL[i] : 1;
    const comp = i >= 1 && fin(P.trS[i - 1]) && P.trL[i - 1] > 0 ? P.trS[i - 1] / P.trL[i - 1] : 1;
    return { j5, j15, slope5, er15: er, expans, comp, atr5: j5 >= 0 ? P.at5[j5] : NaN };
  }

  // ───────────── Regime & Strategy Selection ─────────────
  const REGIMES = { UP: "Starker Aufwärtsimpuls", DOWN: "Starker Abwärtsimpuls", RANGE: "Seitwärtsmarkt", VOLX: "Volatilitätsausbruch", UNCLEAR: "Unklare Marktphase" };
  function regime(P, i) {
    const c = ctxAt(P, i);
    let r = "UNCLEAR";
    if (Math.abs(c.slope5) >= 0.5 && Math.abs(c.er15) >= 0.3 && sgn(c.slope5) === sgn(c.er15)) r = c.slope5 > 0 ? "UP" : "DOWN";
    else if (Math.abs(c.er15) < 0.25 && Math.abs(c.slope5) < 0.3) r = "RANGE";
    else if (c.expans >= 1.5) r = "VOLX";
    return { id: r, name: REGIMES[r], ctx: c };
  }
  /** welche Strategie in welchem Regime handeln darf (Sweep/Absorption = eigene Ereignis-Regime, in jedem Regime erlaubt) */
  function allowed(strat, dir, rg) {
    const opp = (rg.id === "UP" && dir === -1) || (rg.id === "DOWN" && dir === 1); // gegen einen starken Impuls
    if (strat === "F" || strat === "H") return !opp && rg.id !== "RANGE";
    if (strat === "G" || strat === "I" || strat === "J" || strat === "L") return !opp;
    if (strat === "K") return rg.id === "RANGE";
    if (strat === "M") return true;
    if (strat === "A") return (rg.id === "UP" && dir === 1) || (rg.id === "DOWN" && dir === -1);
    if (strat === "D") return rg.id === "VOLX" || rg.id === "RANGE" || rg.id === "UNCLEAR"; // Ausbruch aus Kompression
    if (strat === "E") return rg.id === "RANGE";
    return true; // B, C
  }

  // ───────────── Strategien A–E (Signal bei Schluss der Kerze i, Einstieg frühestens zum nächsten Kurs) ─────────────
  function detect(P, i, only, opt) {
    opt = opt || {}; const out = [], b = P.bars[i], a = P.atr[i]; if (i < 300 || !fin(a) || a <= 0) return out;
    const rng = b.high - b.low, body = b.close - b.open, rg = regime(P, i), c = rg.ctx, want = (k) => !only || only.includes(k);
    const hh5 = rollMax(P.H, 5, i), ll5 = rollMin(P.L, 5, i), hh15 = rollMax(P.H, 15, i), ll15 = rollMin(P.L, 15, i);
    const push = (k, dir, stop, inval, why) => {
      const ok = allowed(k, dir, rg); if (!ok && !opt.withBlocked) return;
      const sg = { i, time: b.time, strategy: k, dir, stop, inval, why, regime: rg.id, status: opt.forming ? "FORMING" : "CONFIRMED" };
      if (!ok) sg.blocked = true; grade(P, i, sg, c); out.push(sg);
    };
    // A Momentum Capture: bestätigter Impuls (Schluss über dem 5-min-Hoch, Körper ≥ 60 %, Spanne ≥ 1 ATR), Druck im Delta, nicht überdehnt
    if (want("A") && rng >= a) {
      for (const d of [1, -1]) {
        const brk = d === 1 ? b.close > hh5 : b.close < ll5, strong = d * body >= 0.6 * rng, press = !P.hasFlow[i] || d * P.dz[i] >= 0.5, ext = d * (b.close - P.e21[i]) <= 2.5 * a;
        if (brk && strong && press && ext) push("A", d, d === 1 ? b.low - 0.1 * a : b.high + 0.1 * a, { type: "close", level: d === 1 ? hh5 : ll5 }, `Impuls ${d === 1 ? "über" : "unter"} das 5-min-${d === 1 ? "Hoch" : "Tief"}${P.hasFlow[i] ? `, Delta z ${P.dz[i].toFixed(1)}` : ""}`);
      }
    }
    // B Liquidity Sweep Reversal: 15-min-Tief/Hoch abgeholt, Schluss zurück über/unter dem Level, Docht ≥ 50 %, Kerze in Gegenrichtung
    if (want("B") && rng > 0) {
      if (b.low < ll15 && b.close > ll15 && (Math.min(b.open, b.close) - b.low) >= 0.5 * rng && body > 0) push("B", 1, b.low - 0.15 * a, { type: "close", level: ll15 }, "15-min-Tief abgeholt und zurückerobert");
      if (b.high > hh15 && b.close < hh15 && (b.high - Math.max(b.open, b.close)) >= 0.5 * rng && body < 0) push("B", -1, b.high + 0.15 * a, { type: "close", level: hh15 }, "15-min-Hoch abgeholt und zurückgewiesen");
    }
    // C Absorption Reversal (braucht Order Flow): aggressive Verkäufe/Käufe ohne Preisfortschritt, dann bestätigte Gegenbewegung
    if (want("C") && P.hasFlow[i] && P.hasFlow[i - 1]) {
      const p = P.bars[i - 1], pr = p.high - p.low;
      if (pr > 0 && P.vz[i - 1] >= 1.5) {
        if (P.dz[i - 1] <= -1.5 && (p.close - p.low) >= 0.4 * pr && body > 0 && b.close > p.close && P.dz[i] > 0) push("C", 1, Math.min(p.low, b.low) - 0.1 * a, { type: "close", level: p.low }, `Verkäufe absorbiert (Delta z ${P.dz[i - 1].toFixed(1)}, Volumen ×${P.vz[i - 1].toFixed(1)}), Gegenbewegung bestätigt`);
        if (P.dz[i - 1] >= 1.5 && (p.high - p.close) >= 0.4 * pr && body < 0 && b.close < p.close && P.dz[i] < 0) push("C", -1, Math.max(p.high, b.high) + 0.1 * a, { type: "close", level: p.high }, `Käufe absorbiert (Delta z ${P.dz[i - 1].toFixed(1)}, Volumen ×${P.vz[i - 1].toFixed(1)}), Gegenbewegung bestätigt`);
      }
    }
    // D Breakout Capture: Kompression (ATR 20 ≤ 0,7 × ATR 240), Schluss außerhalb der 20-min-Box, nicht überdehnt, Aktivität steigt
    if (want("D") && c.comp <= 0.7) {
      const hh = rollMax(P.H, 20, i), ll = rollMin(P.L, 20, i), mid = (hh + ll) / 2, act = !P.hasFlow[i] || P.vz[i] >= 1.2;
      if (act && b.close > hh + 0.1 * a && b.close - hh <= a) push("D", 1, Math.min(mid, b.close - 0.8 * a), { type: "close", level: hh }, "Ausbruch aus Kompression nach oben");
      if (act && b.close < ll - 0.1 * a && ll - b.close <= a) push("D", -1, Math.max(mid, b.close + 0.8 * a), { type: "close", level: ll }, "Ausbruch aus Kompression nach unten");
    }
    // E Range Micro-Scalping: Seitwärtsmarkt, Reaktion am Rand der 30-min-Range, kein Ausbruch, genug Platz zur Gegenseite
    if (want("E")) {
      const hh = rollMax(P.H, 30, i), ll = rollMin(P.L, 30, i), w = hh - ll;
      if (w >= 3 * a) {
        if (b.low <= ll + 0.15 * w && b.close > ll && body > 0 && b.close < ll + 0.35 * w) push("E", 1, ll - 0.3 * a, { type: "close", level: ll, far: hh - 0.15 * w }, "Reaktion am Range-Boden");
        if (b.high >= hh - 0.15 * w && b.close < hh && body < 0 && b.close > hh - 0.35 * w) push("E", -1, hh + 0.3 * a, { type: "close", level: hh, far: ll + 0.15 * w }, "Reaktion an der Range-Decke");
      }
    }
    // ── 4.24: kontinuierliche Micro-Setups ──
    const H = P.H, L = P.L, C = P.C, e9 = P.e9, e21 = P.e21, O = (k) => P.bars[k].open, top = (d) => (rng > 0 ? (d === 1 ? b.close - b.low : b.high - b.close) / rng : 0);
    const lo = (k0, k1) => { let m = Infinity; for (let k = k0; k <= k1; k++) m = Math.min(m, L[k]); return m; }, hi = (k0, k1) => { let m = -Infinity; for (let k = k0; k <= k1; k++) m = Math.max(m, H[k]); return m; };
    const ext = (d, k0, k1) => (d === 1 ? lo(k0, k1) - 0.1 * a : hi(k0, k1) + 0.1 * a);
    for (const d of [1, -1]) {
      // F Micro-Pullback: Trend (EMA9/21 + steigende EMA21), Rücksetzer an die EMA9 (nicht unter die EMA21), Schluss wieder in Trendrichtung
      if (want("F") && d * (e9[i] - e21[i]) > 0 && d * (e21[i] - e21[i - 5]) > 0) {
        const touch = d === 1 ? lo(i - 2, i) <= e9[i] + 0.1 * a : hi(i - 2, i) >= e9[i] - 0.1 * a, shallow = d === 1 ? lo(i - 2, i) >= e21[i] - 0.5 * a : hi(i - 2, i) <= e21[i] + 0.5 * a;
        if (touch && shallow && d * (b.close - e9[i]) > 0 && d * body >= 0.4 * rng && d * (b.close - C[i - 1]) > 0 && top(d) >= 0.7) push("F", d, ext(d, i - 3, i), { type: "close", level: e21[i] }, `Rücksetzer an die EMA9 im ${d === 1 ? "Aufwärts" : "Abwärts"}trend, Schluss wieder in Trendrichtung`);
      }
      // G EMA9-Reclaim: ≥ 2 Schlüsse auf der anderen Seite der EMA9, jetzt zurückerobert mit Momentum (3 Kerzen ≥ 0,5 ATR) und Delta
      if (want("G") && d * (C[i - 1] - e9[i - 1]) < 0 && d * (C[i - 2] - e9[i - 2]) < 0 && d * (b.close - e9[i]) >= 0.1 * a && d * body >= 0.5 * rng && d * (b.close - C[i - 3]) >= 0.5 * a && (!P.hasFlow[i] || d * P.dz[i] >= 0))
        push("G", d, ext(d, i - 3, i), { type: "close", level: d === 1 ? b.low : b.high }, `EMA9 zurückerobert mit Momentum${P.hasFlow[i] ? `, Delta z ${P.dz[i].toFixed(1)}` : ""}`);
      // H Momentum-Welle: 3–5 Kerzen in Folge in eine Richtung, zusammen 1,2–3 ATR (nicht erschöpft), letzte Kerze kräftig, CVD nicht dagegen
      if (want("H")) {
        let n = 0; while (n < 6 && d * (C[i - n] - O(i - n)) > 0 && d * (C[i - n] - C[i - n - 1]) > 0) n++;
        const mv = n >= 1 ? d * (b.close - O(i - n + 1)) : 0;
        if (n >= 3 && n <= 5 && mv >= 1.2 * a && mv <= 3 * a && d * body >= 0.5 * rng && (!P.hasFlow[i] || d * P.cvd5[i] >= 0)) push("H", d, ext(d, i - 1, i), { type: "close", level: d === 1 ? L[i - 1] : H[i - 1] }, `${n} Kerzen in Folge ${d === 1 ? "steigend" : "fallend"} (${(mv / a).toFixed(1)} ATR)`);
      }
      // I Lokaler Ausbruch: Schluss über dem 5-Kerzen-Hoch (Box ≤ 2,5 ATR), Körper ≥ 40 %, Spanne ≥ 0,5 ATR
      if (want("I")) {
        const h5 = hi(i - 5, i - 1), l5 = lo(i - 5, i - 1), box = h5 - l5, lvl = d === 1 ? h5 : l5;
        if (box <= 2.5 * a && d * (b.close - lvl) >= 0.05 * a && d * body >= 0.4 * rng && rng >= 0.5 * a) push("I", d, d === 1 ? Math.min(b.low, (h5 + l5) / 2) - 0.1 * a : Math.max(b.high, (h5 + l5) / 2) + 0.1 * a, { type: "close", level: lvl }, `Ausbruch über das lokale ${d === 1 ? "Hoch" : "Tief"} (5 Kerzen)`);
      }
      // J Gegenbewegung: Welle ≥ 2 ATR gegen d, Kurs ≥ 1,5 ATR von der EMA9 überdehnt, Umkehrkerze über die Mitte der Vorkerze, Delta dreht
      if (want("J") && d * (e9[i - 1] - C[i - 1]) >= 1.5 * a && d * (C[i - 1] - C[i - 5]) <= -2 * a && d * body >= 0.4 * rng && d * (b.close - (H[i - 1] + L[i - 1]) / 2) > 0 && (!P.hasFlow[i] || d * P.dz[i] > 0))
        push("J", d, ext(d, i - 1, i), { type: "close", level: d === 1 ? lo(i - 1, i) : hi(i - 1, i), far: e21[i] }, `Überdehnung ${(Math.abs(e9[i - 1] - C[i - 1]) / a).toFixed(1)} ATR von der EMA9, Umkehrkerze`);
      // K Range-Rotation: Seitwärtsmarkt, Kurs kreuzt die Range-Mitte mit Momentum Richtung Gegenseite
      if (want("K")) {
        const hh = rollMax(H, 30, i), ll = rollMin(L, 30, i), w = hh - ll, mid = (hh + ll) / 2;
        if (w >= 2.5 * a && d * (C[i - 1] - mid) < 0 && d * (b.close - mid) >= 0.1 * a && d * body >= 0.5 * rng) push("K", d, d === 1 ? b.low - 0.2 * a : b.high + 0.2 * a, { type: "close", level: mid, far: d === 1 ? hh - 0.1 * w : ll + 0.1 * w }, "Rotation durch die Range-Mitte zur Gegenseite");
      }
      // L Fortsetzung nach Konsolidierung: Impuls ≥ 2 ATR (Kerzen −10…−4), enge Box ≤ 1 ATR (3 Kerzen), Ausbruch in Impulsrichtung
      if (want("L") && d * (C[i - 4] - C[i - 10]) >= 2 * a) {
        const bh = hi(i - 3, i - 1), bl = lo(i - 3, i - 1);
        if (bh - bl <= 1.0 * a && d * (b.close - (d === 1 ? bh : bl)) >= 0.05 * a && d * body >= 0.5 * rng) push("L", d, d === 1 ? bl - 0.1 * a : bh + 0.1 * a, { type: "close", level: d === 1 ? bh : bl }, "Impuls, kurze Konsolidierung, Fortsetzung");
      }
      // M Fehlausbruch mit Rückeroberung: vor 1–3 Kerzen Schluss jenseits des 10-Kerzen-Extrems, jetzt erster Schluss zurück → Gegenrichtung d
      if (want("M")) {
        for (let k = 1; k <= 3; k++) {
          const j = i - k, lvl = d === 1 ? rollMin(L, 10, j) : rollMax(H, 10, j);
          if (!(d * (lvl - C[j]) >= 0.05 * a)) continue; // Ausbruch gegen d per Schluss
          let first = true; for (let q = j + 1; q < i; q++) if (d * (C[q] - lvl) > 0) first = false;
          if (first && d * (b.close - lvl) >= 0.05 * a && d * body > 0) { push("M", d, ext(d, j, i), { type: "close", level: lvl }, `Fehlausbruch ${d === 1 ? "unter das Tief" : "über das Hoch"} (10 Kerzen) zurückerobert`); break; }
        }
      }
    }
    return out;
  }
  /** Stufe: PREMIUM, wenn Order Flow (CVD + Delta), Struktur (EMA9/21 + 5m-Steigung) und Raum zur Gegenzone (≥ 1,5 ATR) übereinstimmen */
  function grade(P, i, sg, c) {
    const d = sg.dir, a = P.atr[i], b = P.bars[i];
    const flow = !!P.hasFlow[i] && d * P.cvd5[i] >= 1 && d * P.dz[i] >= 0.3, struct = d * (P.e9[i] - P.e21[i]) > 0 && d * c.slope5 >= 0.3;
    const room = (d === 1 ? rollMax(P.H, 30, i) - b.close : b.close - rollMin(P.L, 30, i)) / a, liq = room >= 1.5 || sg.strategy === "B" || sg.strategy === "M";
    sg.conf = { flow, struct, liq }; sg.tier = flow && struct && liq ? "PREMIUM" : STRATS[sg.strategy].tier;
  }

  // ───────────── Faktoren (14) ─────────────
  function features(P, i, dir, sig, pl) {
    const b = P.bars[i], a = P.atr[i] || 1e-9, c = ctxAt(P, i), C = P.C;
    const mom = i >= 5 ? (C[i] - C[i - 5]) / (a * Math.sqrt(5)) : 0, acc = i >= 6 ? ((C[i] - C[i - 3]) - (C[i - 3] - C[i - 6])) / a : 0;
    const rng = b.high - b.low, absorb = P.hasFlow[i] && P.vz[i] >= 1.5 && rng > 0 && Math.abs(b.close - b.open) < 0.3 * rng ? -sgn(P.dz[i]) : 0;
    const ll15 = rollMin(P.L, 15, i), hh15 = rollMax(P.H, 15, i), sweep = b.low < ll15 && b.close > ll15 ? 1 : b.high > hh15 && b.close < hh15 ? -1 : 0;
    const hh30 = rollMax(P.H, 30, i), ll30 = rollMin(P.L, 30, i), room = dir === 1 ? (hh30 - b.close) / a : (b.close - ll30) / a;
    const tgtDist = pl ? Math.abs(pl.target - pl.entry) : NaN, hold = sig ? DEFAULTS.maxHold[sig.strategy] || 15 : 15;
    const raw = {
      mom, acc, cvd: P.cvd5[i], delta: P.dz[i], absorb, sweep, book: P.book && fin(P.book.imb) && P.book.time >= b.time ? P.book.imb : 0,
      volAnom: P.hasFlow[i] ? clip(P.vz[i] - 1, 4) * sgn(b.close - b.open) : 0, struct: (P.e9[i] - P.e21[i]) / a, vola: (P.atrPct[i] - 0.5) * 2,
      room: clip(room, 6) / 3, mtf: clip(c.slope5, 3) / 2 + clip(c.er15, 1), cost: pl ? clip(pl.costPerUnit / a, 3) : 0,
      expMove: fin(tgtDist) && tgtDist > 0 ? clip(a * Math.sqrt(hold) / tgtDist, 5) / 2 : 0,
    };
    const x = {}; for (const [k] of FEATURES) x[k] = clip(SIGNED.has(k) ? raw[k] * dir : raw[k], 5);
    if (sig && sig.tier) x._tier = sig.tier;
    return x;
  }

  // ───────────── Kosten & Positionsgröße ─────────────
  /** Kosten je Einheit (Hin + Rück, USD): Spread + 2 × Slippage; Stop-Ausstieg zusätzlich stopSlip. Übernacht: 0 (flat vor dem Rollover). */
  function costOf(mk, spreadNow) { const sp = fin(spreadNow) && spreadNow > 0 ? spreadNow : mk.spread; return { spread: sp, perUnit: sp + 2 * mk.slip, stopSlip: mk.stopSlip, financing: 0 }; }
  function stopDist(sig, P, i, model) {
    const a = P.atr[i], b = P.bars[i];
    if (model === "atr1") return a; if (model === "atr15") return 1.5 * a;
    const d = Math.abs(b.close - sig.stop); return Math.min(2.5 * a, Math.max(0.6 * a, d));
  }
  /**
   * Plan für einen Einstieg zum Kurs `entry` (Mitte): Positionsgröße so, dass Verlust am Stop inkl. Kosten ≤ riskPct des Kontos;
   * Nominal ≤ Hebel × Konto (Hebel ist Obergrenze, kein Ziel). Ziel = Netto-Gewinn targetUsd nach Kosten.
   */
  const tierOf = (sig, o) => ((o && o.tiers) || TIERS)[sig.tier || STRATS[sig.strategy].tier] || TIERS.STANDARD;
  function plan(sig, P, i, o) {
    const mk = o.mk, cap = o.capital, cost = o.cost || costOf(mk), entry = fin(o.entry) ? o.entry : P.bars[i].close, d = sig.dir, T = tierOf(sig, o);
    const sd = stopDist(sig, P, i, o.stopModel || DEFAULTS.stopModel), riskBudget = cap * (o.riskPct || DEFAULTS.riskPct) / 100 * (o.riskScale || 1);
    if (!(sd > 0) || !(cap > 0)) return { ok: false, reason: "kein gültiger Stop" };
    let units = riskBudget / (sd + cost.perUnit + cost.stopSlip);
    const maxUnits = (o.lev || mk.lev) * cap / entry; let capped = false;
    if (units > maxUnits) { units = maxUnits; capped = true; }
    const notional = units * entry, lev = notional / cap, margin = notional / (o.lev || mk.lev);
    const costUsd = units * cost.perUnit, lossUsd = units * (sd + cost.perUnit + cost.stopSlip);
    const tUsd = o.targetUsd || T.targetUsd, tDist = (tUsd + costUsd) / units;
    const stop = entry - d * sd, target = entry + d * tDist, hold = Math.max(3, Math.round(((o.maxHold || DEFAULTS.maxHold)[sig.strategy] || 15) * (T.holdX || 1))), a = P.atr[i];
    const p = { ok: true, dir: d, entry, stop, target, units, notional, lev, margin, costUsd, costPerUnit: cost.perUnit, lossUsd, targetUsd: tUsd, grossTargetUsd: tUsd + costUsd, stopDist: sd, targetDist: tDist, hold, capped, riskBudget,
      tier: T.id, beAt: T.beAt, trailAt: T.trailAt, trailLock: T.trailLock, minEvUsd: T.minEvUsd };
    const no = (cat, reason) => Object.assign(p, { ok: false, cat, reason });
    if (lossUsd > riskBudget * 1.0001) return no("RISK", `Verlust am Stop ${lossUsd.toFixed(2)} USD > Risikobudget ${riskBudget.toFixed(2)} USD`);
    if (margin < (mk.minMarginUsd || 0)) return no("RISK", `Einsatz ${margin.toFixed(2)} USD unter der Mindestgröße ${mk.minMarginUsd} USD`);
    if (T.maxCostAtr > 0 && cost.perUnit > T.maxCostAtr * a) return no("SPREAD", `Kosten ${(cost.perUnit / a).toFixed(2)} × ATR > ${T.maxCostAtr} × ATR (Stufe ${T.name})`);
    if (tDist > (o.maxTargetMove || T.maxTargetMove) * a * Math.sqrt(hold)) return no("TARGET", `Bewegung zu klein nach Kosten: Ziel ${tDist.toPrecision(3)} entfernt, erwartbar ≈ ${(a * Math.sqrt(hold)).toPrecision(3)} in ${hold} min`);
    if (sig.inval && fin(sig.inval.far) && d * (sig.inval.far - entry) > 0 && d * (sig.inval.far - target) < 0) return no("TARGET", "Ziel liegt jenseits der Gegenzone");
    return p;
  }

  // ───────────── Modell: LONG und SHORT getrennt, logistische Regression + Platt-Kalibrierung ─────────────
  const KEYS = FEATURES.map(([k]) => k).concat(Object.keys(STRATS).map((k) => "s" + k), ["tSCALP", "tPREMIUM"]);
  function vec(x, strat) { return KEYS.map((k) => (k.length === 2 && k[0] === "s" ? (k[1] === strat ? 1 : 0) : k === "tSCALP" ? (x._tier === "SCALP" ? 1 : 0) : k === "tPREMIUM" ? (x._tier === "PREMIUM" ? 1 : 0) : x[k] || 0)); }
  function newSide() { return { w: KEYS.map(() => 0), b: 0, n: 0, platt: { a: 1, b: 0, n: 0 }, hist: [], wins: {}, losses: {} }; }
  const modelOk = (m) => !!(m && m.L && m.L.w && m.L.w.length === KEYS.length && m.mask && m.mask.length === KEYS.length);
  function newModel() { return { v: 2, lr: 0.03, l2: 0.003, mask: KEYS.map(() => 1), L: newSide(), S: newSide() }; }
  const side = (m, dir) => (dir === 1 ? m.L : m.S), sig1 = (z) => 1 / (1 + Math.exp(-z)), logit = (p) => Math.log(Math.max(1e-6, p) / Math.max(1e-6, 1 - p));
  function rawP(m, dir, x, strat) { const s = side(m, dir), v = vec(x, strat); let z = s.b; for (let j = 0; j < v.length; j++) z += m.mask[j] * s.w[j] * v[j]; return sig1(z); }
  function predict(m, dir, x, strat) {
    const s = side(m, dir), pr = rawP(m, dir, x, strat), p = sig1(s.platt.a * logit(pr) + s.platt.b);
    const v = vec(x, strat), contrib = KEYS.map((k, j) => ({ k, c: m.mask[j] * s.w[j] * v[j] })).filter((c) => Math.abs(c.c) > 0.03 && c.k.length > 2).sort((a, b) => Math.abs(b.c) - Math.abs(a.c)).slice(0, 4);
    return { p, raw: pr, n: s.n, contrib };
  }
  /** y = 1 bei Netto-Gewinn > 0 am Ausstieg. pnl in USD (für Ø Gewinn / Ø Verlust je Strategie). */
  function learn(m, dir, x, strat, y, pnl) {
    const s = side(m, dir), v = vec(x, strat), pr = rawP(m, dir, x, strat), g = pr - y;
    for (let j = 0; j < v.length; j++) s.w[j] -= m.lr * (g * v[j] + m.l2 * s.w[j]); s.b -= m.lr * g; s.n++;
    s.hist.push([pr, y]); if (s.hist.length > 600) s.hist.shift();
    const W = s.wins[strat] || (s.wins[strat] = { n: 0, sum: 0 }), Lo = s.losses[strat] || (s.losses[strat] = { n: 0, sum: 0 });
    if (fin(pnl)) { if (pnl > 0) { W.n++; W.sum += pnl; } else { Lo.n++; Lo.sum += -pnl; } }
    if (s.n % 50 === 0) calibrate(s);
  }
  /** Platt-Skalierung auf den letzten (bis 600) Vorhersagen: p_kal = σ(a·logit(p) + b) */
  function calibrate(s) {
    const h = s.hist; if (h.length < 100) return;
    let a = 1, b = 0;
    for (let it = 0; it < 200; it++) { let ga = 0, gb = 0; for (const [p, y] of h) { const z = logit(p), q = sig1(a * z + b), e = q - y; ga += e * z; gb += e; } a -= 0.5 * ga / h.length; b -= 0.5 * gb / h.length; }
    s.platt = { a: Math.max(0.2, Math.min(3, a)), b: Math.max(-2, Math.min(2, b)), n: h.length };
  }
  /** Erwartungswert netto (USD): p × Ø Gewinn − (1 − p) × Ø Verlust. Ø-Werte: gemessen je Strategie (geschrumpft zum Plan). */
  function expectancy(m, dir, strat, p, pl) {
    const s = side(m, dir), W = s.wins[strat] || { n: 0, sum: 0 }, Lo = s.losses[strat] || { n: 0, sum: 0 }, k = 20;
    const avgWin = (W.sum + k * pl.targetUsd) / (W.n + k), avgLoss = (Lo.sum + k * pl.lossUsd) / (Lo.n + k);
    return { ev: p * avgWin - (1 - p) * avgLoss, avgWin, avgLoss, pBE: avgLoss / Math.max(1e-12, avgWin + avgLoss) };
  }
  function confidence(n, p) { const se = Math.sqrt(Math.max(1e-9, p * (1 - p)) / Math.max(1, n)); return n < 100 ? "niedrig" : se < 0.03 && Math.abs(p - 0.5) > 0.08 ? "hoch" : "mittel"; }
  /** Doppelte Information vermeiden: Faktor stummschalten, wenn |Korrelation| > 0,8 zu einem stärkeren Faktor (Research) */
  function dedupe(rows, strength) {
    const k = KEYS.length, mask = KEYS.map(() => 1), mean = new Array(k).fill(0), sd = new Array(k).fill(0);
    for (const r of rows) for (let j = 0; j < k; j++) mean[j] += r[j] / rows.length;
    for (const r of rows) for (let j = 0; j < k; j++) sd[j] += (r[j] - mean[j]) ** 2 / rows.length;
    const order = KEYS.map((_, j) => j).filter((j) => KEYS[j].length > 2).sort((x, y) => (strength[y] || 0) - (strength[x] || 0)), kept = [], dropped = [];
    for (const j of order) {
      if (!(sd[j] > 1e-12)) { mask[j] = 0; dropped.push({ k: KEYS[j], why: "keine Streuung (Daten fehlen)" }); continue; }
      let bad = null; for (const q of kept) { let c = 0; for (const r of rows) c += (r[j] - mean[j]) * (r[q] - mean[q]); c /= rows.length * Math.sqrt(sd[j] * sd[q]); if (Math.abs(c) > 0.8) { bad = { q: KEYS[q], c }; break; } }
      if (bad) { mask[j] = 0; dropped.push({ k: KEYS[j], why: `korreliert ${bad.c.toFixed(2)} mit ${bad.q}` }); } else kept.push(j);
    }
    return { mask, dropped };
  }

  // ───────────── Risk Engine (unabhängig, vor JEDER Order) ─────────────
  const dayOf = (t) => Math.floor(t / 86400);
  /**
   * o: { now, mk, ev, sig (Signal), sigTime (Kerzenzeit des Signals), spreadNow, dataOk, dataReason, killSwitch, strategyStatus, limits, minEvUsd }
   * Gibt { ok, reasons[], cats[] } – cats = NO-TRADE-Kategorie je Grund (siehe NT).
   */
  function riskCheck(acct, pl, o) {
    const L = Object.assign({}, DEFAULTS, o.limits || {}), r = [], cats = [], now = o.now, cl = acct.closed || [], add = (cat, t) => { r.push(t); cats.push(cat); };
    if (o.killSwitch || acct.killed) add("RISK", "Kill-Switch aktiv – Neustart nur manuell");
    const dd = acct.peak > 0 ? (acct.peak - acct.balance) / acct.peak * 100 : 0;
    if (dd >= L.killDdPct) add("RISK", `Drawdown ${dd.toFixed(1)} % ≥ ${L.killDdPct} % – Kill-Switch`);
    const today = cl.filter((t) => dayOf(t.exitTime) === dayOf(now)), dayPnl = today.reduce((x, t) => x + t.pnl, 0);
    if (-dayPnl >= L.dailyLossPct / 100 * (acct.balance - dayPnl)) add("RISK", `Tagesverlust ${(-dayPnl).toFixed(2)} USD ≥ ${L.dailyLossPct} % – Pause bis morgen (UTC)`);
    let streak = 0; for (let k = cl.length - 1; k >= 0 && cl[k].pnl <= 0; k--) streak++;
    if (streak >= L.maxConsecLosses && now - cl[cl.length - 1].exitTime < L.consecPauseMin * 60) add("RISK", `${streak} Verluste in Folge – Pause ${L.consecPauseMin} min (kein Revenge-Trading)`);
    const last = cl[cl.length - 1], st = fin(o.sigTime) ? o.sigTime : null;
    if (last && last.pnl <= 0) {
      if (L.cooldownMin > 0 && now - last.exitTime < L.cooldownMin * 60) add("RISK", `Cooldown nach Verlust (${L.cooldownMin} min)`);
      if (L.cooldownBars > 0 && st !== null && st < last.exitTime) add("RISK", "Cooldown: Signal-Kerze überschneidet den Verlust-Trade – frühestens die nächste abgeschlossene Kerze");
      if (L.revengeMin > 0 && o.sig && st !== null && o.sig.dir === last.dir && o.sig.strategy === last.strategy && st - last.exitTime < L.revengeMin * 60) add("RISK", `Fortsetzung des Verlust-Trades (gleiche Richtung, gleiches Setup binnen ${L.revengeMin} min) – keine Verlustkompensation`);
    }
    if (st !== null && acct.lastEntryBar === st) add("RISK", "Diese Kerze wurde bereits gehandelt – kein zweites Signal aus derselben Kerze");
    if (acct.position) add("BUSY", "Position offen – ein Trade nach dem anderen");
    if (cl.filter((t) => dayOf(t.entryTime) === dayOf(now)).length >= L.maxTradesPerDay) add("RISK", `${L.maxTradesPerDay} Trades heute – Tageslimit`);
    if (!pl || !pl.ok) add(pl && pl.cat ? pl.cat : "TARGET", pl ? pl.reason : "kein Plan");
    else {
      if (!(pl.lossUsd <= acct.balance * L.riskPct / 100 + 1e-9)) add("RISK", `Verlust am Stop ${pl.lossUsd.toFixed(2)} USD > ${L.riskPct} % des Kontos`);
      if (pl.lev > o.mk.lev + 1e-9) add("RISK", `Hebel ${pl.lev.toFixed(1)}× > ${o.mk.lev}×`);
      const minEv = fin(o.minEvUsd) ? o.minEvUsd : fin(pl.minEvUsd) && !(o.limits && fin(o.limits.minEvUsd)) ? pl.minEvUsd : L.minEvUsd || 0;
      if (!(o.ev > minEv)) add(fin(o.pBE) && fin(o.p) && o.p < o.pBE ? "PROB" : "EV", `Erwarteter Netto-Ertrag ${fin(o.ev) ? o.ev.toFixed(3) : "—"} USD ≤ ${minEv} USD – NO TRADE`);
    }
    if (fin(o.spreadNow) && o.spreadNow > L.maxSpreadX * o.mk.spread) add("SPREAD", `Spread ${o.spreadNow} > ${L.maxSpreadX} × normal – Kosten zehren den Vorteil auf`);
    if (o.dataOk === false) add("DATA", "Datenqualität unzureichend: " + (o.dataReason || "unbekannt"));
    if (o.strategyStatus === "REJECTED") add("NOT_APPROVED", "Strategie im Test abgelehnt (negativer Netto-Erwartungswert) – nur Beobachtung");
    return { ok: r.length === 0, reasons: r, cats, ddPct: dd, dayPnl };
  }
  /** Hauptgrund einer Ablehnung (Reihenfolge: Daten → Freigabe → Spread → Ziel → Wahrscheinlichkeit/EV → Risiko → Position offen) */
  const CAT_ORDER = ["DATA", "PAUSED", "NOT_APPROVED", "SPREAD", "TARGET", "PROB", "EV", "RISK", "BUSY"];
  const mainCat = (cats) => CAT_ORDER.find((c) => cats.includes(c)) || cats[0] || "NO_SETUP";

  // ───────────── Exit-Engine ─────────────
  /** Position eröffnen (Mitte = Plan-Einstieg; Kosten werden beim Schließen voll abgezogen). */
  function openPos(pl, sig, meta) {
    return Object.assign({ dir: pl.dir, entry: pl.entry, stop: pl.stop, sl: pl.stop, target: pl.target, units: pl.units, costPerUnit: pl.costPerUnit, lossUsd: pl.lossUsd, targetUsd: pl.targetUsd, hold: pl.hold,
      margin: pl.margin, lev: pl.lev, notional: pl.notional, tier: pl.tier, beAt: pl.beAt, trailAt: pl.trailAt, trailLock: pl.trailLock, strategy: sig.strategy, inval: sig.inval, why: sig.why, regime: sig.regime, mfe: 0, mae: 0, bars: 0, be: false, trail: false }, meta || {});
  }
  const net = (ps, px, stop) => ps.units * (ps.dir * (px - ps.entry) - ps.costPerUnit - (stop ? ps.stopSlipPx || 0 : 0));
  /**
   * Eine Kerze (Backtest) oder ein Kurs (live: hi = lo = px) gegen die Position. Reihenfolge: Notfall → Stop (zuerst) → Ziel → Gewinnschutz.
   * barClose: Kerze ist abgeschlossen → Zeit- und Invalidierungs-Exit prüfen. Gibt {exit, px, reason, stop} oder null.
   */
  function manage(ps, q, o) {
    o = o || {}; const d = ps.dir, L = Object.assign({}, DEFAULTS, o.limits || {});
    if (q.emergency) return { exit: true, px: q.px, reason: "Notfall-Exit: " + q.emergency, stop: true };
    if (fin(q.open) && (d === 1 ? q.open <= ps.sl : q.open >= ps.sl)) return { exit: true, px: q.open, reason: ps.trail ? "Gewinnschutz (Lücke)" : ps.be ? "Einstand (Lücke)" : "Stop (Lücke)", stop: true };
    const hi = fin(q.high) ? q.high : q.px, lo = fin(q.low) ? q.low : q.px;
    if (d === 1 ? lo <= ps.sl : hi >= ps.sl) { track(ps, d === 1 ? hi : ps.sl, d === 1 ? ps.sl : lo); return { exit: true, px: ps.sl, reason: ps.trail ? "Gewinnschutz" : ps.be ? "Einstand" : "Stop", stop: true }; }
    track(ps, hi, lo);
    if (d === 1 ? hi >= ps.target : lo <= ps.target) return { exit: true, px: ps.target, reason: "Ziel (Netto-Gewinn erreicht)", stop: false };
    // Gewinnschutz: Stop nur enger, nie weiter
    const tdist = Math.abs(ps.target - ps.entry), fav = ps.mfe;
    const beAt = fin(ps.beAt) ? ps.beAt : L.beAt, trailAt = fin(ps.trailAt) ? ps.trailAt : L.trailAt, lock = fin(ps.trailLock) ? ps.trailLock : L.trailLock;
    if (!ps.be && fav >= beAt * tdist) { const nsl = ps.entry + d * ps.costPerUnit; if (d === 1 ? nsl > ps.sl : nsl < ps.sl) { ps.sl = nsl; ps.be = true; } }
    if (fav >= trailAt * tdist) { const nsl = ps.entry + d * Math.max(ps.costPerUnit, lock * fav); if (d === 1 ? nsl > ps.sl : nsl < ps.sl) { ps.sl = nsl; ps.trail = true; } }
    if (q.barClose) {
      ps.bars++;
      const c = q.close;
      if (ps.inval && fin(ps.inval.level) && (d === 1 ? c < ps.inval.level : c > ps.inval.level) && ps.bars >= 1) return { exit: true, px: c, reason: "Invalidierung (Idee hinfällig)", stop: false };
      if (ps.bars >= ps.hold) return { exit: true, px: c, reason: `Zeit-Exit (${ps.hold} min)`, stop: false };
    }
    return null;
  }
  function track(ps, hi, lo) { const d = ps.dir; ps.mfe = Math.max(ps.mfe, d === 1 ? hi - ps.entry : ps.entry - lo); ps.mae = Math.min(ps.mae, d === 1 ? lo - ps.entry : ps.entry - hi); }
  function closePos(ps, x, time) {
    const pnl = net(ps, x.px, x.stop), gross = ps.units * ps.dir * (x.px - ps.entry);
    return { strategy: ps.strategy, dir: ps.dir, regime: ps.regime, entryTime: ps.entryTime, exitTime: time, entry: ps.entry, exit: x.px, stop: ps.stop, target: ps.target, units: ps.units, margin: ps.margin, lev: ps.lev,
      pnl, gross, cost: ps.units * ps.costPerUnit + (x.stop ? ps.units * (ps.stopSlipPx || 0) : 0), reason: x.reason, mfeUsd: ps.units * ps.mfe, maeUsd: ps.units * ps.mae, mfe: ps.mfe, mae: ps.mae,
      targetUsd: ps.targetUsd, lossUsd: ps.lossUsd, bars: ps.bars, p: ps.p, ev: ps.ev, why: ps.why, be: ps.be, trail: ps.trail, tier: ps.tier };
  }
  /** Fehleranalyse (kurz, je Trade). Regeln werden NICHT nach einzelnen Trades geändert. */
  function classify(t, o) {
    o = o || {}; const tdist = Math.abs(t.target - t.entry), sdist = Math.abs(t.entry - t.stop);
    if (t.pnl > 0) return /Ziel/.test(t.reason) ? "Prognose bestätigt – Ziel erreicht" : "Gewinn mitgenommen (Schutz/Zeit) – Ziel nicht ganz erreicht";
    if (t.gross > 0 && t.pnl <= 0) return "Spread/Kosten haben den Vorteil aufgezehrt";
    if (t.mfe >= 0.6 * tdist) return "Richtige Richtung, Ziel zu weit entfernt (Bewegung drehte vor dem Ziel)";
    if (/Stop/.test(t.reason) && t.mfe >= 0.3 * tdist) return "Richtige Richtung, aber schlechter Entry (erst gegen die Position)";
    if (/Stop/.test(t.reason) && t.bars <= 1 && sdist < 0.8 * (o.atr || sdist)) return "Stop zu eng für die aktuelle Volatilität";
    if (t.strategy === "B" && /Stop|Invalid/.test(t.reason)) return "Liquidity Sweep falsch interpretiert (Level nicht gehalten)";
    if (t.strategy === "A" && t.mfe < 0.2 * tdist) return "Momentum zu spät erkannt (Impuls war schon vorbei)";
    if (/Zeit/.test(t.reason)) return "Keine Bewegung im Prognosehorizont (Regime/Volatilität falsch eingeschätzt)";
    if (fin(t.p) && t.p >= 0.6) return "Prognose war nicht ausreichend kalibriert (hohe p, Verlust)";
    return "Marktregime falsch klassifiziert / Gegenbewegung";
  }

  /** alle Signale einmal erkennen (Parameter-unabhängig) → { idx:[i…], at: Map i → Signale } */
  function signalsOf(P, only) { const at = new Map(), idx = []; for (let i = 300; i < P.n; i++) { const s = detect(P, i, only, { withBlocked: true }); if (s.length) { at.set(i, s); idx.push(i); } } return { idx, at }; }
  // ───────────── Backtest (sequentiell, eine Position) ─────────────
  /**
   * o: { mk, capital, targetUsd, stopModel, only:[Strategien], params:{A:{targetUsd,stopModel}…}, model (prequential), useModel, from, to,
   *      costX (Kostenfaktor), delayBars (0 = nächster Eröffnungskurs), risk: true (Risk Engine), limits, tiers (LEGACY_TIERS = Stand 4.23), minEvUsd (Schwelle überschreiben) }
   * Gibt trades (Konto-Ebene), signals (jedes Signal unabhängig simuliert = Lernstichprobe) und funnel (NO-TRADE-Gründe je Kerze) zurück.
   */
  function simulate(P, o) {
    const mk = o.mk, cx = o.costX || 1, base = costOf(mk, o.spread), cost = { spread: base.spread * cx, perUnit: base.perUnit * cx, stopSlip: base.stopSlip * cx };
    const from = Math.max(300, o.from || 0), to = Math.min(P.n - 1, o.to || P.n - 1), delay = o.delayBars || 0;
    const acct = { balance: o.capital || mk.capitalUsd, peak: o.capital || mk.capitalUsd, closed: [], position: null, killed: false, lastEntryBar: null }, trades = [], signals = [], pending = [];
    const funnel = {}; let evalBars = 0, sigBars = 0; const cnt = (c) => { funnel[c] = (funnel[c] || 0) + 1; };
    let maxDdPct = 0, killAt = null;
    const params = (k) => Object.assign({ targetUsd: o.targetUsd, stopModel: o.stopModel || DEFAULTS.stopModel }, (o.params || {})[k] || {});
    const learnUntil = (t) => { if (!o.model) return; for (let k = 0; k < pending.length; k++) { const s = pending[k]; if (s.exitTime <= t) { learn(o.model, s.dir, s.x, s.strategy, s.pnl > 0 ? 1 : 0, s.pnl); pending.splice(k--, 1); } } };
    const gap = (i) => P.bars[i].time - P.bars[i - 1].time > 180;
    function runOut(ps, i0) { // Position ab Kerze i0 (Einstiegskerze) bis Ausstieg simulieren
      for (let j = i0; j <= to; j++) {
        const b = P.bars[j]; if (j > i0 && gap(j)) return { j, x: { exit: true, px: b.open, reason: "Notfall-Exit: Datenlücke", stop: true } };
        const x = manage(ps, { open: j > i0 ? b.open : NaN, high: b.high, low: b.low, close: b.close, barClose: true }, o);
        if (x) return { j, x };
      }
      return { j: to, x: { exit: true, px: P.bars[to].close, reason: "Ende der Daten", stop: false } };
    }
    const only = o.only || null, SIG = o.sigs || signalsOf(P, only);
    for (const i of SIG.idx) {
      if (i < from || i >= to - 1 - delay) continue;
      learnUntil(P.bars[i].time + 60);
      const all = SIG.at.get(i).filter((s) => !only || only.includes(s.strategy)); if (!all.length) continue;
      sigBars++;
      const sigs = all.filter((s) => !s.blocked);
      if (!sigs.length) { cnt("REGIME"); continue; }
      const ei = i + 1 + delay, eb = P.bars[ei]; if (gap(ei)) { cnt("DATA"); continue; }
      const cands = [], fails = [];
      for (const s of sigs) {
        const pr = params(s.strategy), pl = plan(s, P, i, { mk, capital: o.risk === false || o.fixedCapital ? (o.capital || mk.capitalUsd) : acct.balance, cost, entry: eb.open, stopModel: pr.stopModel, targetUsd: pr.targetUsd, riskPct: o.riskPct, maxTargetMove: o.maxTargetMove, tiers: o.tiers });
        if (!pl.ok) { fails.push(pl.cat || "TARGET"); continue; }
        const x = features(P, i, s.dir, s, pl);
        const ps = openPos(pl, s, { entryTime: eb.time, stopSlipPx: cost.stopSlip });
        const r = runOut(ps, ei), t = closePos(ps, r.x, P.bars[r.j].time + 60);
        const sigRow = { i, time: P.bars[i].time, strategy: s.strategy, tier: pl.tier, dir: s.dir, regime: s.regime, x, pnl: t.pnl, exitTime: t.exitTime, reason: t.reason, targetUsd: pl.targetUsd, lossUsd: pl.lossUsd, mfe: t.mfe, mae: t.mae, t };
        signals.push(sigRow);
        let pred = null, ev = NaN, e = null;
        if (o.model) { pred = predict(o.model, s.dir, x, s.strategy); e = expectancy(o.model, s.dir, s.strategy, pred.p, pl); ev = e.ev; pending.push(sigRow); }
        cands.push({ s, pl, x, pred, ev, e, t, j: r.j });
      }
      if (!cands.length) { cnt(mainCat(fails)); continue; }
      if (acct.position || (acct.busyUntil && P.bars[ei].time < acct.busyUntil)) { cnt("BUSY"); continue; }
      // Auswahl: höchster erwarteter Netto-Ertrag (mit Modell) bzw. erstes Signal (ohne Modell)
      const minEvOf = (c) => (fin(o.minEvUsd) ? o.minEvUsd : o.limits && fin(o.limits.minEvUsd) ? o.limits.minEvUsd : c.pl.minEvUsd ?? DEFAULTS.minEvUsd);
      let best = null, top = null;
      for (const c of cands) { if (o.useModel && (!top || c.ev > top.ev)) top = c; if (o.useModel && !(c.ev > minEvOf(c))) continue; if (!best || (o.useModel ? c.ev > best.ev : false)) best = c; }
      if (!best) { cnt(top && top.pred && top.pred.p < top.e.pBE ? "PROB" : "EV"); continue; }
      if (o.risk !== false) { const rc = riskCheck(o.fixedCapital ? Object.assign({}, acct, { balance: Math.max(acct.balance, o.capital || mk.capitalUsd), peak: Math.max(acct.peak, o.capital || mk.capitalUsd) }) : acct, best.pl, { now: eb.time, mk, ev: o.useModel ? best.ev : 1, minEvUsd: o.useModel ? minEvOf(best) : 0, limits: o.limits, sig: best.s, sigTime: P.bars[i].time }); if (!rc.ok) { cnt(mainCat(rc.cats)); continue; } }
      // Konto-Trade = genau die simulierte Spur des gewählten Signals (Größe aus dem aktuellen Kontostand)
      cnt("TRADE");
      const t = Object.assign({}, best.t, { p: best.pred ? best.pred.p : null, ev: best.ev, tier: best.pl.tier });
      t.error = classify(t, { atr: P.atr[i] });
      acct.balance += t.pnl; acct.peak = Math.max(acct.peak, acct.balance); acct.closed.push(t); trades.push(t); acct.busyUntil = t.exitTime; acct.lastEntryBar = P.bars[i].time;
      const dd = (acct.peak - acct.balance) / acct.peak * 100; if (dd > maxDdPct) maxDdPct = dd; if (dd >= DEFAULTS.killDdPct && killAt === null) killAt = t.exitTime; // Bericht: wann der Kill-Switch live ausgelöst hätte
    }
    for (let i = from; i < to - 1 - delay; i++) if (!(P.bars[i].time - P.bars[Math.max(0, i - 1)].time > 180)) evalBars++;
    funnel.NO_SETUP = Math.max(0, evalBars - sigBars);
    return { trades, signals, balance: acct.balance, maxDdPct, killAt, funnel, hours: evalBars / 60 };
  }
  /** Handelsfrequenz: Trades je Stunde (Markt-Stunden mit Daten), Ø Abstand, Ø Haltedauer, Gewinn und Kosten je Stunde */
  function freqStats(tr, hours) {
    const n = tr.length, h = Math.max(1e-9, hours || 0); if (!n) return { n: 0, hours, perHour: 0 };
    let gap = 0, g = 0; for (let k = 1; k < n; k++) { gap += tr[k].entryTime - tr[k - 1].exitTime; g++; }
    const sum = tr.reduce((a, t) => a + t.pnl, 0), cost = tr.reduce((a, t) => a + (t.cost || 0), 0);
    return { n, hours, perHour: n / h, avgGapMin: g ? gap / g / 60 : null, avgHoldMin: tr.reduce((a, t) => a + (t.exitTime - t.entryTime), 0) / n / 60, pnlPerHour: sum / h, costPerHour: cost / h, expectancy: sum / n };
  }
  /** NO-TRADE-Anteile aus einem funnel-Objekt: [{cat, name, n, share}] absteigend */
  function funnelShares(f) {
    const tot = Object.values(f || {}).reduce((a, b) => a + b, 0);
    return Object.entries(f || {}).filter(([, n]) => n > 0).map(([cat, n]) => ({ cat, name: NT[cat] || cat, n, share: tot ? n / tot : 0 })).sort((a, b) => b.n - a.n);
  }

  // ───────────── Kennzahlen ─────────────
  function stats(tr, o) {
    o = o || {}; const n = tr.length, pn = tr.map((t) => t.pnl), win = pn.filter((x) => x > 0), loss = pn.filter((x) => x <= 0);
    if (!n) return { n: 0 };
    const sum = pn.reduce((a, b) => a + b, 0), mean = sum / n, sd = Math.sqrt(pn.reduce((a, b) => a + (b - mean) ** 2, 0) / Math.max(1, n - 1));
    const dsd = Math.sqrt(pn.reduce((a, b) => a + Math.min(0, b) ** 2, 0) / n);
    let eq = 0, peak = 0, mdd = 0, run = 0, maxRun = 0; for (const x of pn) { eq += x; peak = Math.max(peak, eq); mdd = Math.max(mdd, peak - eq); run = x <= 0 ? run + 1 : 0; maxRun = Math.max(maxRun, run); }
    const gw = win.reduce((a, b) => a + b, 0), gl = -loss.reduce((a, b) => a + b, 0), h = n >> 1;
    const m1 = pn.slice(0, h).reduce((a, b) => a + b, 0) / Math.max(1, h), m2 = pn.slice(h).reduce((a, b) => a + b, 0) / Math.max(1, n - h);
    // Bootstrap: Anteil der Stichproben mit Mittel ≤ 0 (deterministischer Zufall, reproduzierbar)
    let seed = 12345; const rnd = () => ((seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff);
    let le0 = 0; const B = o.boot || 400; for (let k = 0; k < B; k++) { let s = 0; for (let q = 0; q < n; q++) s += pn[Math.floor(rnd() * n)]; if (s <= 0) le0++; }
    const days = n > 1 ? Math.max(1, (tr[n - 1].exitTime - tr[0].entryTime) / 86400) : 1;
    return { n, winRate: win.length / n, avgWin: win.length ? gw / win.length : 0, avgLoss: loss.length ? gl / loss.length : 0, expectancy: mean, sum, pf: gl > 0 ? gw / gl : gw > 0 ? Infinity : 0,
      sharpe: sd > 0 ? mean / sd : 0, sortino: dsd > 0 ? mean / dsd : 0, maxDd: mdd, maxConsecLosses: maxRun, mfe: tr.reduce((a, t) => a + (t.mfeUsd || 0), 0) / n, mae: tr.reduce((a, t) => a + (t.maeUsd || 0), 0) / n,
      cost: tr.reduce((a, t) => a + (t.cost || 0), 0), costPerTrade: tr.reduce((a, t) => a + (t.cost || 0), 0) / n, half1: m1, half2: m2, pLE0: le0 / B, perDay: n / days };
  }
  function byKey(tr, f) { const m = {}; for (const t of tr) { const k = f(t); (m[k] = m[k] || []).push(t); } return Object.fromEntries(Object.entries(m).map(([k, v]) => [k, stats(v, { boot: 200 })])); }

  return { MARKETS, DEFAULTS, STRATS, TIERS, LEGACY, LEGACY_TIERS, LEGACY_LIMITS, NT, FEATURES, KEYS, REGIMES, aggregate, prepare, ctxAt, regime, allowed, detect, grade, features, costOf, plan, stopDist, tierOf,
    newModel, modelOk, predict, learn, calibrate, signalsOf, expectancy, confidence, dedupe, vec, riskCheck, mainCat, openPos, manage, closePos, classify, simulate, freqStats, funnelShares, stats, byKey, ema, atrW };
});
