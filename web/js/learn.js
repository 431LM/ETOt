/*
 * learn.js – MEGAMIND Rapid Adaptive Learning. Browser: window.TOILearn · Node: module.exports
 *
 * Nach JEDEM geschlossenen Trade (aufgerufen vom Agenten, web/js/megamind.js):
 *   analyze()      +/- Analyse des Trades (nur gemessene Werte, keine erfundenen Zahlen)
 *   windows()      Kennzahlen über 5/10/20/50/100/alle Trades
 *   classify()     Schwankung vs. Anzeichen vs. nachhaltige Verschlechterung vs. Drawdown vs. Datenfehler vs. Regimewechsel
 *   hypotheses()   Hypothesen je Strategie × Merkmal, quantitativ geprüft (Welch-t, IS/OOS getrennt, Mehrfachtest-Korrektur)
 *   rank()         Strategie-Rangliste (Evidenz-gewichtet, mit Unsicherheitsabschlag)
 *
 * Leitplanken:
 *  · Ein einzelner Trade ändert keine Regel. Anpassungen sind nur EINSCHRÄNKEND (Filter, WATCH, PAUSED) und brauchen
 *    statistische Evidenz, die außerhalb der Stichprobe bestätigt ist, in der sie entdeckt wurde.
 *  · Nichts erhöht das Risiko. Kein Status hier ändert die Strategy Registry (Lebenszyklus bleibt beim Lab).
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOILearn = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  const WINDOWS = [5, 10, 20, 50, 100];
  const mean = (a) => (a.length ? a.reduce((x, y) => x + y, 0) / a.length : NaN);
  const sd = (a) => { if (a.length < 2) return NaN; const m = mean(a); return Math.sqrt(a.reduce((x, y) => x + (y - m) ** 2, 0) / (a.length - 1)); };
  const f2 = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d) : "—");
  const sgnTxt = (x, d = 2) => (Number.isFinite(x) ? (x > 0 ? "+" : "") + x.toFixed(d) : "—");
  function normInv(p) { // Acklam
    const a = [-39.6968302866538, 220.946098424521, -275.928510446969, 138.357751867269, -30.6647980661472, 2.50662827745924];
    const b = [-54.4760987982241, 161.585836858041, -155.698979859887, 66.8013118877197, -13.2806815528857];
    const c = [-0.00778489400243029, -0.322396458041136, -2.40075827716184, -2.54973253934373, 4.37466414146497, 2.93816398269878];
    const d = [0.00778469570904146, 0.32246712907004, 2.445134137143, 3.75440866190742];
    if (p < 0.02425) { const q = Math.sqrt(-2 * Math.log(p)); return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1); }
    if (p > 1 - 0.02425) return -normInv(1 - p);
    const q = p - 0.5, r = q * q; return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
  }

  // ───────────── Merkmale eines Einstiegs (aus Daten bis zur Signalkerze) ─────────────
  function sessionOf(t) { const h = new Date(t * 1000).getUTCHours(); return h < 7 ? "Asien" : h < 13 ? "London" : h < 21 ? "New York" : "Spät"; }
  /** @param ctx { bars, i (Signalkerze), atr[], ema200[], regime{labels}, volSma[] } */
  function features(ctx, dir, stop, entry) {
    const b = ctx.bars[ctx.i], a = ctx.atr[ctx.i], e = ctx.ema200 ? ctx.ema200[ctx.i] : NaN, vs = ctx.volSma ? ctx.volSma[ctx.i] : NaN;
    const reg = (ctx.regime && ctx.regime.labels) || ["UNKNOWN"];
    return {
      regime: reg.filter((x) => ["TRENDING", "RANGE", "TRANSITION", "UNKNOWN"].includes(x))[0] || "UNKNOWN",
      vol: reg.includes("HIGH_VOL") ? "HIGH_VOL" : reg.includes("LOW_VOL") ? "LOW_VOL" : "NORMAL_VOL",
      session: sessionOf(b.time), dir: dir === 1 ? "Long" : "Short",
      trend: Number.isFinite(e) ? (dir * (b.close - e) > 0 ? "mit EMA200" : "gegen EMA200") : "unbekannt",
      volume: Number.isFinite(vs) && vs > 0 && b.volume > 0 ? (b.volume / vs >= 1.2 ? "Volumen hoch" : "Volumen normal") : "Volumen n. v.",
      stopWidth: a > 0 ? (Math.abs(entry - stop) / a < 1 ? "Stop < 1 ATR" : Math.abs(entry - stop) / a <= 2.5 ? "Stop 1–2,5 ATR" : "Stop > 2,5 ATR") : "unbekannt",
    };
  }
  const FEATURE_KEYS = ["regime", "vol", "session", "dir", "trend", "volume", "stopWidth"];
  const FEATURE_NAME = { regime: "Marktregime", vol: "Volatilität", session: "Session", dir: "Richtung", trend: "Trendlage", volume: "Volumen", stopWidth: "Stop-Abstand" };

  // ───────────── +/- Analyse eines Trades ─────────────
  /**
   * @param t geschlossener Trade des Agenten (megamind.js): { id, seq, strategy, strategyName, pattern, dir, signalTime, signalPrice, fillTime, entry, stop,
   *          exitTime, exitPrice, reason, r, grossR, costR, pnlEur, costEur, slipEur, riskEur, balanceBefore, mfeR, maeR, bars, dataStatus, riskOk, features, tf }
   * @param hist  { segmentStats(strategy, key, value) → {n, mean} | null }  optional, historische Vergleichswerte
   */
  function analyze(t, hist) {
    const res = t.pnlEur > 0 ? "GEWINN" : t.pnlEur < 0 ? "VERLUST" : "NEUTRAL";
    const slipR = Number.isFinite(t.signalPrice) && t.entry && t.stop ? t.dir * (t.entry - t.signalPrice) / Math.abs(t.entry - t.stop) : NaN;
    const delayS = t.fillTime - (t.signalTime + (t.tf || 0));
    const entryQ = !Number.isFinite(slipR) ? "unbekannt" : slipR <= 0.05 ? "gut (Einstieg nahe am Signalkurs)" : slipR <= 0.15 ? "akzeptabel" : "schwach (Einstieg deutlich schlechter als Signalkurs)";
    let exitQ;
    if (/Ziel|TP/.test(t.reason)) exitQ = "Ziel erreicht";
    else if (/Stop/.test(t.reason) && t.mfeR >= 1) exitQ = `Gewinn von ${f2(t.mfeR)} R zwischenzeitlich wieder abgegeben`;
    else if (/Stop/.test(t.reason) && t.mfeR < 0.3) exitQ = "Kurs lief fast sofort gegen die Position";
    else if (/Stop/.test(t.reason)) exitQ = "Stop nach zwischenzeitlichem Plus";
    else if (/Zeit/.test(t.reason)) exitQ = "Zeitlimit der Strategie";
    else if (/Manuell|STOP/.test(t.reason)) exitQ = "manuell / Agent gestoppt";
    else exitQ = "Ausstiegsregel der Strategie";
    const checks = [
      { name: "Datenstatus beim Einstieg LIVE/DELAYED", ok: ["LIVE", "DELAYED"].includes(t.dataStatus) },
      { name: "Risk-Engine hat den Einstieg freigegeben", ok: t.riskOk !== false },
      { name: "Stop vorhanden", ok: Number.isFinite(t.stop) },
      { name: "Einstieg innerhalb der Frist nach Kerzenschluss", ok: !Number.isFinite(delayS) || delayS <= Math.max(t.tf || 0, 900) },
    ];
    const errors = [], pos = [], neg = [];
    if (!checks[0].ok) errors.push("Einstieg trotz unzureichender Datenqualität");
    if (t.costR > 0.2) neg.push(`Kosten ${f2(t.costR)} R – hoher Anteil am Risiko`);
    else pos.push(`Kosten ${f2(t.costR)} R`);
    if (Number.isFinite(slipR) && slipR > 0.15) errors.push(`Ausführung ${f2(slipR)} R vom Signalkurs entfernt`);
    if (/Stop/.test(t.reason) && t.bars <= 2) neg.push(`Stop nach ${t.bars} Kerze(n) – Einstieg ohne Rückenwind`);
    if (/Stop/.test(t.reason) && t.mfeR >= 1) neg.push(`MFE ${f2(t.mfeR)} R nicht gesichert – Ausstiegsregel prüfen (nicht aufgrund eines Trades ändern)`);
    if (t.mfeR >= 1 && t.r > 0) pos.push(`maximaler Vorlauf ${f2(t.mfeR)} R`);
    if (t.maeR <= -0.8 && t.r > 0) neg.push(`Position lag zwischenzeitlich ${f2(t.maeR)} R im Minus`);
    // historischer Vergleich je Merkmal
    if (hist && t.features) for (const k of FEATURE_KEYS) {
      const v = t.features[k]; const s = hist.segmentStats ? hist.segmentStats(t.strategy, k, v) : null;
      if (!s || s.n < 10) continue;
      const line = `${FEATURE_NAME[k]} „${v}“: historisch ${sgnTxt(s.mean)} R (n=${s.n})`;
      (s.mean > 0 ? pos : neg).push(line);
    }
    const learnings = [], who = t.pattern && !String(t.strategyName).includes(t.pattern) ? `${t.strategyName} / ${t.pattern}` : t.strategyName;
    if (res === "GEWINN") learnings.push(`${who} war in diesem beobachteten Kontext (${t.features ? t.features.regime + ", " + t.features.session : "—"}) günstig.`);
    else if (res === "VERLUST") learnings.push(`${who} war in diesem beobachteten Kontext (${t.features ? t.features.regime + ", " + t.features.session : "—"}) ungünstig.`);
    if (neg.length && res === "VERLUST") learnings.push("Auffällig: " + neg[0] + ".");
    learnings.push("Das Ergebnis ist ein einzelner Datenpunkt und kein Beweis.");
    learnings.push("Die Merkmale dieses Trades fließen in die Hypothesen ein; Regeln werden nicht allein aufgrund dieses Trades verändert.");
    return {
      result: res, netEur: t.pnlEur, grossEur: t.pnlEur + (t.costEur || 0), pct: t.balanceBefore > 0 ? t.pnlEur / t.balanceBefore * 100 : NaN, r: t.r, grossR: t.grossR,
      feesEur: t.costEur, slippageEur: t.slipEur, durationS: t.exitTime - t.fillTime, bars: t.bars,
      entryQuality: { label: entryQ, slipR, delayS }, exitQuality: { label: exitQ, reason: t.reason, mfeR: t.mfeR, maeR: t.maeR, captured: t.mfeR > 0 ? t.r / t.mfeR : NaN },
      conformity: { ok: checks.every((c) => c.ok), checks }, errors, positives: pos, negatives: neg, learnings,
    };
  }

  // ───────────── Lernfenster ─────────────
  function stats(rs) {
    const n = rs.length, w = rs.filter((x) => x > 0), l = rs.filter((x) => x < 0);
    const gl = -l.reduce((a, b) => a + b, 0);
    let eq = 0, pk = 0, dd = 0; for (const r of rs) { eq += r; pk = Math.max(pk, eq); dd = Math.max(dd, pk - eq); }
    return { n, mean: mean(rs), sd: sd(rs), sum: rs.reduce((a, b) => a + b, 0), winRate: n ? w.length / n : NaN, pf: gl > 0 ? w.reduce((a, b) => a + b, 0) / gl : w.length ? Infinity : NaN, maxDD: dd };
  }
  function windows(rs) { const o = {}; for (const w of WINDOWS) o[w] = stats(rs.slice(-w)); o.all = stats(rs); return o; }

  /**
   * Einordnung der jüngsten Ergebnisse einer Strategie gegenüber ihrer Basis (Lab-OOS oder Replay).
   * @param trades  Trades dieser Strategie (chronologisch) mit r, dataStatus, features
   * @param base    { expR, sd, n, mddP95, regimeExp: {LABEL: {n, expR}} }
   * @param curRegime aktuelles Regime-Label
   */
  function classify(trades, base, curRegime) {
    const rs = trades.map((t) => t.r), n = rs.length, b = base || {}, mu = Number.isFinite(b.expR) ? b.expR : 0, s = Number.isFinite(b.sd) && b.sd > 0 ? b.sd : 1.2;
    const out = { n, base: mu, label: "", detail: "", z10: NaN, z20: NaN, cusum: 0, ddR: 0 };
    const last5 = trades.slice(-5);
    if (last5.some((t) => t.dataStatus && !["LIVE", "DELAYED"].includes(t.dataStatus))) { out.label = "DATENFEHLER"; out.detail = "mindestens ein jüngster Trade mit unzureichendem Datenstatus – Ergebnisse nicht bewertbar"; return out; }
    let S = 0, alarm = false; for (const r of rs) { S = Math.max(0, S + (mu - r) - 0.5 * s); if (S > 4 * s) alarm = true; }
    out.cusum = S;
    let eq = 0, pk = 0; for (const r of rs) { eq += r; pk = Math.max(pk, eq); } out.ddR = pk - eq;
    const zOf = (w) => { const x = rs.slice(-w); return x.length >= Math.min(w, 5) ? (mean(x) - mu) / (s / Math.sqrt(x.length)) : NaN; };
    out.z10 = zOf(10); out.z20 = zOf(20);
    const regBad = curRegime && b.regimeExp && b.regimeExp[curRegime] && b.regimeExp[curRegime].n >= 15 && b.regimeExp[curRegime].expR < 0 && mu > 0;
    if (n < 5) { out.label = "ZU WENIGE DATEN"; out.detail = `${n} Trades – mindestens 5 für eine erste Einordnung`; }
    else if (n >= 20 && (out.z20 <= -2.5 || alarm) && mean(rs.slice(-20)) < 0) { out.label = "NACHHALTIGE VERSCHLECHTERUNG"; out.detail = `letzte 20: ${sgnTxt(mean(rs.slice(-20)))} R vs. Basis ${sgnTxt(mu)} R (z ${f2(out.z20)}${alarm ? ", CUSUM-Alarm" : ""})`; }
    else if (n >= 10 && out.z10 <= -2) { out.label = "ANZEICHEN EINER VERÄNDERUNG"; out.detail = `letzte 10: ${sgnTxt(mean(rs.slice(-10)))} R vs. Basis ${sgnTxt(mu)} R (z ${f2(out.z10)})`; }
    else if (regBad) { out.label = "REGIMEWECHSEL"; out.detail = `aktuelles Regime ${curRegime}: historisch ${sgnTxt(b.regimeExp[curRegime].expR)} R (n=${b.regimeExp[curRegime].n})`; }
    else if (out.ddR >= 2 && out.ddR <= (b.mddP95 || 8)) { out.label = "NORMALER DRAWDOWN"; out.detail = `Drawdown ${f2(out.ddR)} R innerhalb des historischen 95-%-Bereichs (${f2(b.mddP95 || 8)} R)`; }
    else { out.label = "NORMALE SCHWANKUNG"; out.detail = `z10 ${f2(out.z10)} · z20 ${f2(out.z20)} – im Rahmen der Basis ${sgnTxt(mu)} R`; }
    return out;
  }

  // ───────────── Hypothesen ─────────────
  function welch(a, b) {
    if (a.length < 2 || b.length < 2) return { t: NaN, diff: NaN };
    const va = sd(a) ** 2 / a.length, vb = sd(b) ** 2 / b.length, se = Math.sqrt(va + vb);
    const diff = mean(a) - mean(b); return { t: se > 0 ? diff / se : NaN, diff };
  }
  /**
   * Hypothesen für eine Strategie neu bewerten.
   * @param list     bestehende Hypothesen (werden aktualisiert, nie gelöscht)
   * @param strat    Strategie-ID
   * @param histTrades  historische Replay-Trades MIT features (chronologisch) – IS = erste 70 %, OOS = letzte 30 %
   * @param fwdTrades   Vorwärts-Trades des Agenten MIT features
   * @param focus    Merkmale des gerade geschlossenen Trades (es werden Hypothesen für genau diese Segmente angelegt)
   * @param now      Zeit (Sek.)
   * @returns { list, changed: [ids] }
   */
  function updateHypotheses(list, strat, histTrades, fwdTrades, focus, now) {
    const changed = [];
    if (focus) for (const k of FEATURE_KEYS) {
      const v = focus[k]; if (!v || v === "unbekannt" || v === "Volumen n. v.") continue;
      const id = `${strat}|${k}|${v}`;
      if (!list.some((h) => h.id === id)) { list.push({ id, strategy: strat, key: k, value: v, created: now, status: "BEOBACHTEN", history: [], statement: `${FEATURE_NAME[k]} „${v}“ beeinflusst das Ergebnis von ${strat} möglicherweise.` }); changed.push(id); }
    }
    const mine = list.filter((h) => h.strategy === strat);
    const m = Math.max(1, mine.length), tCrit = normInv(1 - 0.05 / (2 * m)); // Bonferroni über alle Hypothesen dieser Strategie
    const cut = Math.floor(histTrades.length * 0.7), IS = histTrades.slice(0, cut), OOS = histTrades.slice(cut);
    for (const h of mine) {
      const seg = (arr) => arr.filter((t) => t.features && t.features[h.key] === h.value).map((t) => t.r);
      const rest = (arr) => arr.filter((t) => t.features && t.features[h.key] !== h.value).map((t) => t.r);
      const a = welch(seg(IS), rest(IS)), o = welch(seg(OOS), rest(OOS)), fs = seg(fwdTrades), fr = rest(fwdTrades), fw = welch(fs, fr);
      const nSeg = seg(histTrades).length;
      const prev = h.status;
      let status = "BEOBACHTEN", why;
      if (nSeg < 20) why = `zu wenige historische Trades im Segment (${nSeg}/20)`;
      else if (Number.isFinite(a.t) && Math.abs(a.t) >= tCrit && Number.isFinite(o.t) && Math.sign(o.diff) === Math.sign(a.diff) && Math.abs(o.t) >= 1) {
        status = fs.length >= 10 && Math.sign(fw.diff) === Math.sign(a.diff) ? "BESTÄTIGT" : "GESTÜTZT";
        why = `IS t=${f2(a.t)} (Schwelle ${f2(tCrit)} nach Mehrfachtest-Korrektur), OOS t=${f2(o.t)} gleiche Richtung` + (status === "BESTÄTIGT" ? `, vorwärts ${fs.length} Trades gleiche Richtung` : `; Vorwärtsbestätigung: ${fs.length}/10 Trades im Segment`);
      } else if (nSeg >= 40 && (!Number.isFinite(a.t) || Math.abs(a.t) < 1 || (Number.isFinite(o.t) && Math.sign(o.diff) !== Math.sign(a.diff)))) { status = "VERWORFEN"; why = `IS t=${f2(a.t)}, OOS t=${f2(o.t)} – kein stabiler Unterschied`; }
      else why = `IS t=${f2(a.t)} (Schwelle ${f2(tCrit)}), OOS t=${f2(o.t)} – noch nicht eindeutig`;
      const segMeanIS = mean(seg(IS)), restMeanIS = mean(rest(IS));
      const weaker = Number.isFinite(a.diff) ? a.diff < 0 : null;
      h.statement = weaker === null ? `${FEATURE_NAME[h.key]} „${h.value}“ beeinflusst das Ergebnis von ${strat} möglicherweise.`
        : `${strat} ist bei ${FEATURE_NAME[h.key]} „${h.value}“ möglicherweise ${weaker ? "schwächer" : "stärker"} (Segment ${sgnTxt(segMeanIS)} R vs. Rest ${sgnTxt(restMeanIS)} R).`;
      h.evidence = { nSeg, nHist: histTrades.length, isT: a.t, isDiff: a.diff, oosT: o.t, oosDiff: o.diff, fwdN: fs.length, fwdDiff: fw.diff, segMeanIS, restMeanIS, segMeanFwd: mean(fs), tCrit };
      h.why = why; h.weaker = weaker;
      h.next = status === "BEOBACHTEN" ? (nSeg < 20 ? `${20 - nSeg} weitere historische Trades im Segment nötig` : "mehr Daten / größerer Unterschied nötig")
        : status === "GESTÜTZT" ? `Vorwärtsbestätigung: noch ${Math.max(0, 10 - fs.length)} Paper-Trades im Segment` : status === "BESTÄTIGT" ? "laufend weiter beobachten" : "keine – verworfen (bleibt dokumentiert)";
      if (status !== prev) { h.history.push({ t: now, from: prev, to: status, why }); h.status = status; h.updated = now; if (!changed.includes(h.id)) changed.push(h.id); }
      else if (focus && focus[h.key] === h.value) { h.updated = now; if (!changed.includes(h.id)) changed.push(h.id); }
    }
    return { list, changed, tCrit };
  }
  /** Aktive Filter: nur aus GESTÜTZTEN/BESTÄTIGTEN Hypothesen mit negativem Segment – ausschließlich einschränkend. */
  function filtersFrom(list) {
    return list.filter((h) => (h.status === "GESTÜTZT" || h.status === "BESTÄTIGT") && h.weaker && h.evidence && h.evidence.segMeanIS < 0)
      .map((h) => ({ id: h.id, strategy: h.strategy, key: h.key, value: h.value, reason: h.statement, status: h.status }));
  }

  // ───────────── Ranking ─────────────
  /**
   * @param items [{ id, name, version, state, stateReason, hist: { expR, n, sd, pMeanLE0, regimeExp }, fwd: [r...], hasSignal, costR }]
   * @param ctx  { regime, dataOk, prev: [{id, rank}] }
   */
  function rank(items, ctx) {
    const rows = items.map((x) => {
      const h = x.hist || {}, nh = Math.min(h.n || 0, 50), eh = Number.isFinite(h.expR) ? h.expR : 0;
      const nf = (x.fwd || []).length, ef = nf ? mean(x.fwd) : 0;
      const post = nh + nf > 0 ? (nh * eh + nf * ef) / (nh + nf) : 0;
      // Streuung aus kleinen Stichproben ist unzuverlässig → konservativ 1,2 R, sonst mindestens 0,5 R
      const s = (h.n || 0) >= 10 && Number.isFinite(h.sd) ? Math.max(h.sd, 0.5) : 1.2, se = s / Math.sqrt(Math.max(1, nh + nf));
      const reg = h.regimeExp && ctx.regime && h.regimeExp[ctx.regime] && h.regimeExp[ctx.regime].n >= 10 ? h.regimeExp[ctx.regime] : null;
      const eUse = reg ? 0.5 * post + 0.5 * reg.expR : post;
      const penalty = x.state === "WATCH" ? 0.1 : 0;
      const score = eUse - se - penalty;
      return Object.assign({}, x, { post, se, regAdj: reg ? reg.expR : null, eUse, penalty, score, eligible: !["PAUSED", "EXCLUDED"].includes(x.state) && ctx.dataOk !== false });
    });
    const ranked = rows.filter((r) => r.eligible).sort((a, b) => b.score - a.score);
    ranked.forEach((r, k) => { r.rank = k + 1; const p = (ctx.prev || []).find((q) => q.id === r.id); r.delta = p && p.rank ? p.rank - r.rank : null; });
    const out = rows.filter((r) => !r.eligible).map((r) => Object.assign(r, { rank: null, delta: null }));
    return ranked.concat(out);
  }

  return { analyze, features, sessionOf, windows, stats, classify, updateHypotheses, filtersFrom, rank, welch, normInv, FEATURE_KEYS, FEATURE_NAME, WINDOWS };
});
