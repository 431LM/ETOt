"use strict";
/**
 * Ausbruch-Scanner Aktien (eToro, 1h) – reine Funktionen, ohne Netz und ohne Orders.
 *
 * Regel: dieselbe wie bei den Bots – Turtle/Donchian-Ausbruch (Schluss über dem 20-Kerzen-Hoch) mit 3R-netto-Ziel
 * und R-Stufen-Stop (Lab "turtle-donchian-3r"), nur Long, Einstieg nur 10:00–15:00 New York, flat vor Börsenschluss
 * (Lab.usFlat), Kosten wie die Aktien-Bots (0,075 % + 0,02 % je Seite).
 *
 * Treffer = die letzte ABGESCHLOSSENE 1h-Kerze liefert ein Long-Einstiegssignal (Ausführung zur nächsten Eröffnung).
 * Beleg = alle Backtest-Trades der Regel über alle Aktien zusammen (gepoolt). Ein Treffer ist ein Signal, keine
 * Gewinnwahrscheinlichkeit – „qualifiziert“ heißt nur, dass die Regel in den vorhandenen Daten nach Kosten positiv war.
 * Hebel: eToro erlaubt bei Aktien-CFDs höchstens 5×.
 */
const path = require("path");
const ROOT = path.join(__dirname, "..");
const Lab = require(path.join(ROOT, "web/js/lab.js"));

const UNIVERSE = ["NVDA", "TSLA", "AAPL", "AMD", "META", "AMZN", "MSFT", "GOOG", "NFLX", "PLTR", "COIN", "MSTR", "SMCI", "AVGO", "MU", "INTC", "UBER", "SHOP", "SNOW", "CRWD",
  "ARM", "RIVN", "NIO", "BABA", "BA", "JPM", "XOM", "DIS", "PYPL", "HOOD", "SOFI", "MARA", "RIOT", "ORCL"];
const RULE = "turtle-donchian-3r";
const COST = { spread: 0, slippage: 0, commissionPct: 0.075, slipPct: 0.02 };
const TF = 3600, LEV = 5, STAKE = 100;
// Mindestbeleg (gepoolt): genug Trades, Mittel > 0 nach Kosten, beide Zeithälften > 0, t ≥ 2 und bei doppelten Kosten noch > 0
const GATE = { minTrades: 60, minT: 2 };

const longOnly = (S) => Object.assign({}, S, { decide(w, i, pos) { const o = S.decide(w, i, pos); return o && o.side === "entry" && o.dir === -1 ? null : o; } });
const STRAT = longOnly(Lab.STRATEGIES[RULE]);

/** nur abgeschlossene Kerzen (eToro liefert die laufende Stunde mit) */
function closed(bars, nowS, tf = TF) { const out = bars.filter((b) => b && Number.isFinite(b.close)); while (out.length && out[out.length - 1].time + tf > nowS) out.pop(); return out; }

function atrPct(bars, n = 14) {
  if (bars.length < n + 1) return null; let s = 0;
  for (let i = bars.length - n; i < bars.length; i++) { const b = bars[i], pc = bars[i - 1].close; s += Math.max(b.high - b.low, Math.abs(b.high - pc), Math.abs(b.low - pc)); }
  return (s / n) / bars[bars.length - 1].close * 100;
}
/** Veränderung seit dem letzten Schluss des Vortags (New-York-Kalendertag) */
const NY = typeof Intl !== "undefined" ? new Intl.DateTimeFormat("en-US", { timeZone: "America/New_York", year: "numeric", month: "2-digit", day: "2-digit" }) : null;
function dayPct(bars) {
  if (!NY || bars.length < 2) return null; const last = bars[bars.length - 1], d = NY.format(new Date(last.time * 1000));
  for (let i = bars.length - 2; i >= 0; i--) if (NY.format(new Date(bars[i].time * 1000)) !== d) return (last.close / bars[i].close - 1) * 100;
  return null;
}

/** Eine Aktie scannen. bars = abgeschlossene 1h-Kerzen. */
function scanOne(sym, bars, opts = {}) {
  const cost = Object.assign({}, COST, opts.cost || {}), lev = opts.lev || LEV, stake = opts.stake || STAKE;
  const bt = Lab.backtest(STRAT, bars, null, { tf: TF, dayFlat: Lab.usFlat }, cost);
  const last = bars[bars.length - 1], prev = bars.length > 21 ? bars.slice(-21, -1) : [];
  const level = prev.length ? Math.max(...prev.map((b) => b.high)) : null;
  const o = bt.lastOrder, nextOpen = last ? last.time + TF : 0;
  const inHours = last ? !Lab.usFlat(nextOpen) : false;
  const hit = !!(o && o.side === "entry" && o.dir === 1 && inHours && !bt.openPos);
  const out = { sym, time: last ? last.time : null, close: last ? last.close : null, level, abovePct: level ? (last.close / level - 1) * 100 : null,
    atrPct: atrPct(bars), dayPct: dayPct(bars), bars: bars.length, hit, signal: o && o.side === "entry" && o.dir === 1 ? (inHours ? "Ausbruch" : "Ausbruch außerhalb 10–15 Uhr NY") : null,
    trades: bt.trades.map((t) => ({ t: t.entryTime, r: t.r })) };
  if (o && o.side === "entry" && o.dir === 1) {
    const e = last.close, risk = e - o.stop, tgt = o.targets && o.targets[0] ? e + o.targets[0].r * risk : null;
    Object.assign(out, { stop: o.stop, target: tgt, stopPct: risk / e * 100, targetPct: tgt ? (tgt / e - 1) * 100 : null,
      // Ergebnis in % des Einsatzes bei 5× Hebel (ohne Kosten; Kosten stecken im 3R-netto-Ziel)
      stakeAtStopPct: -risk / e * 100 * lev, stakeAtTargetPct: tgt ? (tgt / e - 1) * 100 * lev : null, eurAtStop: -risk / e * lev * stake, eurAtTarget: tgt ? (tgt / e - 1) * lev * stake : null });
  }
  return out;
}

const mean = (a) => (a.length ? a.reduce((x, y) => x + y, 0) / a.length : NaN);
function sd(a) { if (a.length < 2) return NaN; const m = mean(a); return Math.sqrt(a.reduce((x, y) => x + (y - m) ** 2, 0) / (a.length - 1)); }

/** Gepoolter Beleg über alle Aktien; costR2 = R-Kosten je Trade für die Doppelkosten-Prüfung (Schätzung aus den Trades). */
function pooled(rows, x2 = null) {
  const tr = rows.flatMap((r) => r.trades || []).sort((a, b) => a.t - b.t), rs = tr.map((t) => t.r);
  const n = rs.length, m = mean(rs), s = sd(rs), t = n > 1 && s > 0 ? m / (s / Math.sqrt(n)) : NaN;
  const h = Math.floor(n / 2), m1 = mean(rs.slice(0, h)), m2 = mean(rs.slice(h)), win = n ? rs.filter((r) => r > 0).length / n : NaN;
  const checks = [[`≥ ${GATE.minTrades} Trades`, n >= GATE.minTrades], ["Mittel > 0 R nach Kosten", m > 0], ["beide Zeithälften > 0 R", m1 > 0 && m2 > 0], [`t-Wert ≥ ${GATE.minT}`, t >= GATE.minT]];
  if (x2 !== null) checks.push(["bei doppelten Kosten > 0 R", x2 > 0]);
  return { n, meanR: m, sdR: s, t, firstHalfR: m1, secondHalfR: m2, winRate: win, sumR: rs.reduce((a, b) => a + b, 0), x2, checks: checks.map(([k, ok]) => ({ k, ok })), qualified: checks.every((c) => c[1]),
    from: tr.length ? tr[0].t : null, to: tr.length ? tr[tr.length - 1].t : null };
}

/** Kompletter Scan: barsBySym = { SYM: [Kerzen] } */
function scan(barsBySym, nowS, opts = {}) {
  const rows = [], errors = [];
  for (const [sym, raw] of Object.entries(barsBySym)) {
    try { const b = closed(raw || [], nowS); if (b.length < 60) { errors.push({ sym, error: `zu wenige Kerzen (${b.length})` }); continue; } rows.push(scanOne(sym, b, opts)); }
    catch (e) { errors.push({ sym, error: String(e.message || e) }); }
  }
  // Doppelkosten: dieselben Daten mit doppelter Gebühr
  let x2 = null;
  if (opts.x2 !== false) { const c2 = { commissionPct: COST.commissionPct * 2, slipPct: COST.slipPct * 2 }; const r2 = [];
    for (const [sym, raw] of Object.entries(barsBySym)) { try { const b = closed(raw || [], nowS); if (b.length >= 60) r2.push(...Lab.backtest(STRAT, b, null, { tf: TF, dayFlat: Lab.usFlat }, Object.assign({}, COST, c2)).trades.map((t) => t.r)); } catch (e) { /* oben gemeldet */ } }
    x2 = r2.length ? mean(r2) : null; }
  const evidence = pooled(rows, x2);
  const perSym = rows.map((r) => ({ sym: r.sym, n: r.trades.length, sumR: r.trades.reduce((a, t) => a + t.r, 0) }));
  const strip = rows.map(({ trades, ...r }) => r);
  strip.sort((a, b) => (b.hit - a.hit) || ((b.abovePct ?? -1e9) - (a.abovePct ?? -1e9)));
  return { at: nowS, rule: RULE, ruleName: STRAT.name + " · nur Long", tf: TF, lev: LEV, stake: STAKE, cost: COST, gate: GATE, hits: strip.filter((r) => r.hit).map((r) => r.sym), rows: strip, perSym, evidence, errors };
}

module.exports = { UNIVERSE, RULE, COST, TF, LEV, STAKE, GATE, closed, scanOne, pooled, scan, atrPct, dayPct };
