/*
 * radar.js – Setup-Radar: macht aus der letzten Engine-Zeile + letzten Signalen eines Markts/Timeframes
 * einen Radar-Eintrag und sortiert alle Einträge. Reine Funktionen (Browser: window.TOIRadar, Node: module.exports).
 *
 * Status (in dieser Rangfolge):
 *   NEU     – bestätigtes Signal auf der zuletzt geschlossenen Kerze
 *   AKTIV   – bestätigtes Signal der letzten Kerzen, weder Stop noch Ziel 4 erreicht
 *   SETUP   – Kriterien auf der letzten Kerze erfüllt, aber Cooldown (kein neues Signal)
 *   BIAS    – Score über Schwelle mit Vorsprung, aber noch kein Trigger
 *   WAIT    – keine ausreichende Lage
 * Der Score ist eine Summe erfüllter Kriterien (0–100), KEINE Trefferwahrscheinlichkeit.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIRadar = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  const na = (x) => x === null || x === undefined || Number.isNaN(x);
  const STATUS_RANK = { NEU: 0, AKTIV: 1, SETUP: 2, BIAS: 3, WAIT: 4, ERLEDIGT: 5 };

  /** Verlauf eines Signals über die Kerzen NACH dem Signal (konservativ: Stop vor Ziel in derselben Kerze). */
  function trackSignal(sig, barsAfter) {
    let tpHit = 0, stopped = false, stopTime = null, maxFav = 0;
    const tps = [sig.tp1, sig.tp2, sig.tp3, sig.tp4];
    let sl = sig.sl;
    for (const b of barsAfter) {
      const hitSL = sig.dir === 1 ? b.low <= sl : b.high >= sl;
      if (hitSL) { stopped = true; stopTime = b.time; break; }
      while (tpHit < 4 && (sig.dir === 1 ? b.high >= tps[tpHit] : b.low <= tps[tpHit])) tpHit++;
      if (tpHit >= 1) sl = sig.entry; // ab TP1 gilt der Stop als auf Einstand gezogen
      const fav = sig.dir === 1 ? b.high - sig.entry : sig.entry - b.low;
      maxFav = Math.max(maxFav, fav);
      if (tpHit >= 4) break;
    }
    return { tpHit, stopped, stopTime, stopAtEntry: stopped && tpHit >= 1, maxFavR: maxFav / Math.abs(sig.entry - sig.sl) };
  }

  /**
   * @param o { market, tf, tfLabel, last (vollständige letzte Zeile), signals, closedBars, livePrice, now, params, activeBars }
   */
  function buildEntry(o) {
    const r = o.last, p = o.params || {};
    if (!r) return null;
    const threshold = p.threshold || 60, minEdge = p.minEdge || 20;
    const price = !na(o.livePrice) ? o.livePrice : r.close;
    let status = "WAIT", dir = r.scoreL >= r.scoreS ? 1 : -1, sig = null, track = null;
    const recent = (o.signals || []).filter((s) => o.closedBars.length && s.time >= o.closedBars[Math.max(0, o.closedBars.length - (o.activeBars || 20))].time);
    const lastSig = recent.length ? recent[recent.length - 1] : null;
    if (lastSig) {
      const after = o.closedBars.filter((b) => b.time > lastSig.time);
      track = trackSignal(lastSig, after);
      if (!track.stopped && track.tpHit < 4) { status = lastSig.time === r.time ? "NEU" : "AKTIV"; sig = lastSig; dir = lastSig.dir; }
    }
    if (!sig) {
      if (r.rawBuy || r.rawSell) { status = "SETUP"; dir = r.rawBuy ? 1 : -1; }
      else if (Math.max(r.scoreL, r.scoreS) >= threshold && Math.abs(r.scoreL - r.scoreS) >= minEdge) status = "BIAS";
    }
    const lv = sig ? sig : dir === 1 ? r.levelsL : r.levelsS;
    const risk = Math.abs(lv.entry - lv.sl);
    const zoneHalf = na(r.atr) ? 0 : 0.15 * r.atr;
    const progressR = sig && risk > 0 ? dir * (price - sig.entry) / risk : NaN;
    const setup = dir === 1 ? r.setupL : r.setupS;
    const grade = sig ? sig.grade : status === "SETUP" ? r.grade : status === "BIAS" ? (dir === 1 ? "BIAS LONG" : "BIAS SHORT") : "WAIT";
    return {
      key: `${o.market.id}|${o.tf}`, market: o.market.id, marketName: o.market.name, symbol: o.market.symbol, tf: o.tf, tfLabel: o.tfLabel,
      status, statusRank: STATUS_RANK[status], dir, grade, score: dir === 1 ? r.scoreL : r.scoreS, scoreOpp: dir === 1 ? r.scoreS : r.scoreL,
      price, entry: lv.entry, entryLo: lv.entry - zoneHalf, entryHi: lv.entry + zoneHalf, sl: lv.sl, tp1: lv.tp1, tp2: lv.tp2, tp3: lv.tp3, tp4: lv.tp4,
      riskAbs: risk, riskPct: risk / lv.entry * 100, roomR: (dir === 1 ? r.levelsL : r.levelsS).roomR,
      trend: { struct: r.structState, htf: r.htfActive ? r.htfDir : null },
      trigger: status === "NEU" || status === "AKTIV" ? sig.trigger || "" : r.rawBuy || r.rawSell ? r.why : "—",
      why: r.why, setup, signalTime: sig ? sig.time : null, barTime: r.time, progressR, tpHit: track && sig ? track.tpHit : 0,
      hypothetical: !sig && status !== "SETUP",
    };
  }

  const CATEGORIES = {
    alle: () => true,
    long: (e) => e.dir === 1 && e.status !== "WAIT",
    short: (e) => e.dir === -1 && e.status !== "WAIT",
    signale: (e) => e.status === "NEU" || e.status === "AKTIV",
    momentum: (e) => e.setup.includes("Momentum"),
    breakout: (e) => e.setup.includes("Breakout") || e.setup.includes("Retest"),
    pullback: (e) => e.setup.includes("Pullback"),
    trendwechsel: (e) => e.setup.includes("Trendwechsel"),
    wait: (e) => e.status === "WAIT",
  };
  function filterEntries(list, cat, opts) {
    const f = CATEGORIES[cat] || CATEGORIES.alle;
    return list.filter((e) => f(e) && (!opts || !opts.market || e.market === opts.market) && (!opts || !opts.tf || e.tf === opts.tf));
  }
  /** Sortierung: Standard = Status, dann Score, dann Raum bis Gegenzone. */
  function rankEntries(list, sortKey) {
    const by = {
      beste: (a, b) => a.statusRank - b.statusRank || b.score - a.score || (b.roomR === Infinity ? 99 : b.roomR) - (a.roomR === Infinity ? 99 : a.roomR),
      score: (a, b) => b.score - a.score || a.statusRank - b.statusRank,
      risiko: (a, b) => a.riskPct - b.riskPct || b.score - a.score,
      markt: (a, b) => a.market.localeCompare(b.market) || a.tf - b.tf,
      timeframe: (a, b) => a.tf - b.tf || a.statusRank - b.statusRank || b.score - a.score,
    };
    return list.slice().sort(by[sortKey] || by.beste);
  }
  return { buildEntry, trackSignal, filterEntries, rankEntries, CATEGORIES, STATUS_RANK };
});
