/*
 * risk.js – Risk Engine (unabhängig von Signal- und Strategie-Engine). Browser: window.TOIRisk · Node: module.exports
 *
 * evaluate() prüft JEDEN Trade-Vorschlag gegen feste Grenzen und lehnt ab, sobald eine Regel verletzt ist.
 * Reihenfolge = Priorität: Kill-Switch → Drawdown-Limit → Tagesverlust → Daten → Stop → Kosten → R/R → Limits.
 * Keine Martingale, kein Nachkaufen, keine Risikoerhöhung nach Verlusten: Risiko ist ein fester Anteil
 * des AKTUELLEN Kontostands; nach Verlustserien gibt es Pausen statt größerer Positionen.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIRisk = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  const ABS_MAX_RISK_PCT = 3;  // absolute Obergrenze: Verlust am Stop höchstens 3 % des aktuellen Kontostands
  const LIMITS = Object.freeze({
    riskPct: 1,               // Risiko je Trade in % des Kontostands (inkl. Kosten bis Stop)
    maxRiskPct: 2,            // harte Obergrenze, auch wenn ein Konto mehr einstellt
    dailyLossPct: 3,          // Tagesverlust (realisiert) → keine neuen Trades bis UTC-Tageswechsel
    maxDrawdownPct: 15,       // Abstand zum Höchststand → Kill-Switch (manuelle Freigabe nötig)
    maxExposurePct: 500,      // Summe Nominalwerte offener Positionen in % des Kontostands
    maxLeverage: 20,          // Nominal / Kontostand
    maxPositions: 2,
    maxTradesPerDay: 6,
    minRR: 1.5,               // Haupt-Ziel (TP2, sonst letztes Ziel) mindestens 1,5 R
    maxSpreadPct: 0.05,       // Spread in % des Kurses
    maxCostR: 0.25,           // Kosten (Spread + 2× Slippage + Kommission) höchstens 0,25 R
    cooldownMin: 30,          // Pause nach einem Verlust-Trade
    maxConsecLosses: 3,       // danach Pause bis zum nächsten UTC-Tag
    minDataStatus: ["LIVE", "DELAYED"],
  });

  const dayOf = (t) => Math.floor(t / 86400);

  /**
   * @param p  Vorschlag { dir, entry, sl, targets:[tp1..], noTarget (Trendfolge ohne festes Ziel), spread, slippage, commissionPct, time (Sek.), market, tf, dataStatus }
   * @param a  Konto { balance, peak, open:[{units, entry, riskEur}], closed:[{exitTime, pnlEur}], killSwitch, eurusd }
   * @param L  Grenzen (LIMITS überschreibbar)
   * @returns { ok, reasons:[...], warnings:[...], sizing }
   */
  function evaluate(p, a, L) {
    L = Object.assign({}, LIMITS, L || {});
    const reasons = [], warnings = [], fx = a.eurusd > 0 ? a.eurusd : 1;
    const bal = a.balance, peak = Math.max(a.peak || bal, bal), today = dayOf(p.time);
    const closed = a.closed || [], open = a.open || [];
    // 1) Kill-Switch / Drawdown
    if (a.killSwitch) reasons.push("Kill-Switch aktiv – manuelle Freigabe nötig");
    const dd = peak > 0 ? (peak - bal) / peak * 100 : 0;
    if (dd >= L.maxDrawdownPct) reasons.push(`Drawdown ${dd.toFixed(1)} % ≥ Limit ${L.maxDrawdownPct} % – Kill-Switch`);
    // 2) Tagesverlust, Verlustserie, Cooldown
    const todays = closed.filter((t) => dayOf(t.exitTime) === today);
    const dayPnl = todays.reduce((x, t) => x + t.pnlEur, 0);
    if (-dayPnl >= L.dailyLossPct / 100 * (bal - dayPnl)) reasons.push(`Tagesverlust ${(-dayPnl).toFixed(2)} € ≥ ${L.dailyLossPct} % – Pause bis morgen (UTC)`);
    let streak = 0; for (let k = closed.length - 1; k >= 0 && closed[k].pnlEur < 0; k--) streak++;
    if (streak >= L.maxConsecLosses && dayOf(closed[closed.length - 1].exitTime) === today) reasons.push(`${streak} Verluste in Folge – Pause bis morgen (kein Revenge-Trading)`);
    const lastLoss = [...closed].reverse().find((t) => t.pnlEur < 0);
    if (lastLoss && p.time - lastLoss.exitTime < L.cooldownMin * 60) reasons.push(`Cooldown nach Verlust: noch ${Math.ceil((L.cooldownMin * 60 - (p.time - lastLoss.exitTime)) / 60)} min`);
    // 3) Daten
    if (!L.minDataStatus.includes(p.dataStatus)) reasons.push(`Datenstatus ${p.dataStatus || "unbekannt"} – keine Signale bei unzureichender Datenqualität`);
    // 4) Stop & Geometrie
    const dist = Math.abs(p.entry - p.sl);
    if (!Number.isFinite(p.sl) || !(dist > 0)) reasons.push("Kein gültiger Stop – kein Trade ohne Stop");
    else if (p.dir === 1 ? p.sl >= p.entry : p.sl <= p.entry) reasons.push("Stop auf der falschen Seite");
    // 5) Kosten
    const spread = p.spread || 0, slip = p.slippage || 0, comm = (p.commissionPct || 0) / 100 * p.entry * 2;
    const costPerUnit = spread + 2 * slip + comm, costR = dist > 0 ? costPerUnit / dist : Infinity;
    if (spread / p.entry * 100 > L.maxSpreadPct) reasons.push(`Spread ${(spread / p.entry * 100).toFixed(3)} % > ${L.maxSpreadPct} %`);
    if (costR > L.maxCostR) reasons.push(`Kosten ${costR.toFixed(2)} R > ${L.maxCostR} R – Stop zu eng für die Kosten`);
    // 6) Chance/Risiko (nach Kosten)
    const tgts = (p.targets || []).filter(Number.isFinite), main = tgts.length >= 2 ? tgts[1] : tgts[tgts.length - 1];
    const rr = Number.isFinite(main) && dist > 0 ? (p.dir * (main - p.entry) - costPerUnit) / (dist + costPerUnit) : NaN;
    if (p.noTarget) warnings.push("Kein festes Ziel (Ausstieg per Strategieregel) – Chance/Risiko-Prüfung entfällt, Stop und Kosten werden geprüft");
    else if (!(rr >= L.minRR)) reasons.push(`Chance/Risiko nach Kosten ${Number.isFinite(rr) ? rr.toFixed(2) : "—"} < ${L.minRR}`);
    // 7) Anzahl Positionen / Trades
    if (open.length >= L.maxPositions) reasons.push(`${open.length} offene Positionen ≥ Limit ${L.maxPositions}`);
    const tradesToday = closed.filter((t) => dayOf(t.entryTime ?? t.time) === today).length + open.filter((o) => dayOf(o.fillTime ?? o.time) === today).length;
    if (tradesToday >= L.maxTradesPerDay) reasons.push(`${tradesToday} Trades heute ≥ Limit ${L.maxTradesPerDay}`);
    // 8) Positionsgröße (Risiko inkl. Kosten bis Stop) + Exposure/Hebel
    const riskPct = Math.min(L.riskPct, L.maxRiskPct, ABS_MAX_RISK_PCT);
    let units = dist > 0 ? bal * riskPct / 100 * fx / (dist + costPerUnit) : 0;
    const openNotional = open.reduce((x, o) => x + (o.unitsLeft ?? o.units) * o.entry / fx, 0);
    const room = Math.max(0, Math.min(L.maxExposurePct / 100 * bal, L.maxLeverage * bal) - openNotional);
    const maxUnits = room * fx / p.entry, capped = units > maxUnits;
    if (capped) { units = maxUnits; warnings.push("Größe durch Exposure-/Hebellimit reduziert (Risiko sinkt, steigt nie)"); }
    if (!(units > 0)) reasons.push("Kein Spielraum für weiteres Exposure");
    let notional = units * p.entry / fx;
    // 8b) Einsatz-Modus (eToro-Logik): fester Einsatz (Margin) je Trade, Hebel levMin…levMax.
    //     Hebel so hoch wie möglich, aber der Verlust am Stop (inkl. Kosten) bleibt ≤ stakeLossShare des Einsatzes
    //     (Standard 0,9 → Puffer vor der Liquidation bei 100 %). Hebel unter levMin nötig → kein Trade.
    let stakeInfo = null;
    if (L.stakeEur > 0 && dist > 0) {
      const share = L.stakeLossShare || 0.9, levFit = Math.floor(share * p.entry / (dist + costPerUnit));
      const lev = Math.min(L.levMax || 100, levFit), stake = Math.min(L.stakeEur, bal);
      if (lev < (L.levMin || 1)) { reasons.push(`Stop zu weit: selbst ${L.levMin}× Hebel würde mehr als ${Math.round(share * 100)} % des Einsatzes riskieren`); units = 0; notional = 0; }
      else {
        notional = stake * lev; units = notional * fx / p.entry;
        const lossEur = units * (dist + costPerUnit) / fx;
        stakeInfo = { stakeEur: stake, leverage: lev, lossAtStopEur: lossEur, lossShare: lossEur / stake, liqPrice: p.entry - p.dir * p.entry / lev, costEur: units * costPerUnit / fx };
        if (lossEur > stake + 1e-9) reasons.push("Verlust am Stop wäre größer als der Einsatz");
      }
    }
    // 9) Isolierte Margin (Bots): eingestellter Hebel so klein wie möglich, Liquidation weit jenseits des Stops.
    //    Der Hebel bestimmt nur die Margin – der Verlust am Stop bleibt riskPct. Höchsthebel wird nie erzwungen.
    let levSet = null, liqPrice = null, liqDist = null;
    if (L.isolatedMargin && units > 0 && !stakeInfo) {
      const share = L.maxMarginShare || 0.5, buf = L.liqBuffer || 2;
      levSet = Math.max(1, notional / (share * bal));                       // nötig, damit Margin ≤ share × Konto
      const levLiq = (0.9 * p.entry) / (buf * dist);                         // höchster Hebel, bei dem Liquidation ≥ buf × Stopabstand entfernt ist
      if (levSet > levLiq) {                                                 // Liquidation zu nah → Position verkleinern
        const f = Math.max(0, levLiq) / levSet; units *= f; notional *= f; levSet = Math.max(1, notional / (share * bal));
        warnings.push(`Größe reduziert: Liquidationsabstand muss ≥ ${buf}× Stopabstand sein (Risiko sinkt, steigt nie)`);
      }
      if (levSet > L.maxLeverage) { const f = L.maxLeverage / levSet; units *= f; notional *= f; levSet = L.maxLeverage; warnings.push(`Hebel auf ${L.maxLeverage}× begrenzt (Risiko sinkt)`); }
      levSet = Math.ceil(levSet * 10) / 10;
      liqDist = 0.9 * p.entry / levSet; liqPrice = p.entry - p.dir * liqDist;
      if (!(units > 0)) reasons.push("Positionsgröße nach Hebel-/Liquidationsprüfung = 0");
    }
    const sizing = {
      units, riskPct, riskEur: units * (dist + costPerUnit) / fx, riskWithSlippageEur: units * (dist + spread / 2 + 2 * slip) / fx,
      costEur: units * costPerUnit / fx, notionalEur: notional, marginEur: stakeInfo ? stakeInfo.stakeEur : notional / (levSet || L.maxLeverage), leverage: bal > 0 ? (openNotional + notional) / bal : Infinity, leverageSet: stakeInfo ? stakeInfo.leverage : levSet, liqPrice: stakeInfo ? stakeInfo.liqPrice : liqPrice, liqDist, stake: stakeInfo,
      exposurePct: bal > 0 ? (openNotional + notional) / bal * 100 : Infinity, rr, costR, drawdownPct: dd, dayPnlEur: dayPnl,
    };
    return { ok: reasons.length === 0, reasons, warnings, sizing };
  }

  /** Portfolio-Sicht über mehrere Konten/Positionen (gleiche Basiswerte zählen zusammen). */
  function portfolio(accounts, fx) {
    let notional = 0, risk = 0; const byMarket = {};
    for (const a of accounts) for (const o of a.open || []) {
      const n = (o.unitsLeft ?? o.units) * o.entry / (fx || 1); notional += n; risk += o.riskEur || 0;
      const k = a.market || "GOLD"; byMarket[k] = (byMarket[k] || 0) + n;
    }
    return { notionalEur: notional, openRiskEur: risk, byMarket };
  }
  return { LIMITS, ABS_MAX_RISK_PCT, evaluate, portfolio };
});
