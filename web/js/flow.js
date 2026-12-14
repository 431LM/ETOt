/*
 * flow.js – MEGAMIND v2 (Gen 2): Order Flow, Auction Market Theory, Liquidity Intelligence. Reine Funktionen.
 * Browser: window.TOIFlow · Node: module.exports. Benötigt lab.js (Strategie-Registry) und toi-engine.js (ATR).
 *
 * EHRLICH:
 *  · eToro liefert für Gold (Non Expiry) und EUR/USD nur Kerzen OHNE Volumen, ohne Orderbuch, ohne Trades.
 *    Order Flow kommt deshalb von gekennzeichneten Stellvertretern mit echten Daten (Binance, öffentlich):
 *    Gold → PAXG/USDT + XAUT/USDT (tokenisiertes Gold), EUR/USD → EUR/USDT. Das sind NICHT dieselben Märkte.
 *  · Aggressor-Seite je Trade ist echt (Binance „m“-Flag). Orderbuch = echte sichtbare Limit-Orders.
 *  · Stopp- und Liquidationszonen sind GESCHÄTZT (Swings, gleiche Hochs/Tiefs, runde Zahlen, Open-Interest-Zuwachs × Hebel).
 *  · Die Vorhersage ist eine Wahrscheinlichkeit aus einem lernenden Modell – keine Gewinnzusage.
 */
(function (root, factory) {
  const api = factory(root.TOILab || (typeof require === "function" ? require("./lab.js") : null), root.TOI || (typeof require === "function" ? require("../toi-engine.js") : null));
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIFlow = api;
})(typeof self !== "undefined" ? self : this, function (Lab, TOI) {
  "use strict";
  const I = TOI && TOI._internals;
  const fin = Number.isFinite, clip = (x, a) => (fin(x) ? Math.max(-a, Math.min(a, x)) : 0), sgn = (x) => (x > 0 ? 1 : x < 0 ? -1 : 0);
  const median = (a) => { const b = a.filter(fin).slice().sort((x, y) => x - y); return b.length ? b[b.length >> 1] : NaN; };
  const sd = (a) => { const b = a.filter(fin); if (b.length < 2) return NaN; const m = b.reduce((x, y) => x + y, 0) / b.length; return Math.sqrt(b.reduce((x, y) => x + (y - m) ** 2, 0) / (b.length - 1)); };

  // Stellvertreter (Proxy) je Markt und Raster der Preisstufen
  const PROXY = {
    GOLD: { spot: ["PAXGUSDT", "XAUTUSDT"], futures: ["XAUUSDT", "PAXGUSDT"], fpTick: 0.5, bookTick: 1, round: [10, 50], label: "PAXG + XAUT (Binance, tokenisiertes Gold) – Stellvertreter, nicht identisch mit eToro-Gold" },
    EURUSD: { spot: ["EURUSDT"], futures: ["EURUSDT"], fpTick: 0.0001, bookTick: 0.0002, round: [0.0025, 0.01], label: "EUR/USDT (Binance) – Stellvertreter, nicht identisch mit dem Interbanken-EUR/USD von eToro" },
  };
  const OPTIONS_NOTE = "Options-Flow/Gamma: keine freie, autorisierte Quelle für Gold- oder EUR/USD-Optionen (CME-Daten kostenpflichtig) – nicht berechnet, nicht geschätzt.";

  // ───────────── Kerzen mit Aggressor-Volumen ─────────────
  /** Binance-Kline-Zeilen → Kerzen mit buy (Taker-Kauf), sell, delta (in Quote-Währung = USD) */
  function klineBars(rows, tf) {
    return rows.map((r) => { const qv = +r[7], qbuy = +r[10]; return { time: Math.floor(+r[0] / 1000), open: +r[1], high: +r[2], low: +r[3], close: +r[4], volume: qv, buy: qbuy, sell: qv - qbuy, delta: 2 * qbuy - qv, trades: +r[8], tf }; });
  }
  /** mehrere Stellvertreter (PAXG + XAUT) je Zeitstempel zusammenführen: Volumen/Delta summiert, Preis vom ersten */
  function mergeBars(lists) {
    const m = new Map();
    lists.forEach((L, k) => { for (const b of L) { const e = m.get(b.time); if (!e) { if (k === 0) m.set(b.time, Object.assign({}, b)); } else { e.volume += b.volume; e.buy += b.buy; e.sell += b.sell; e.delta += b.delta; e.trades += b.trades; } } });
    return [...m.values()].sort((a, b) => a.time - b.time);
  }
  function cvd(bars) { let c = 0; return bars.map((b) => (c += b.delta || 0)); }

  // ───────────── Volume Profile / Auction Market Theory ─────────────
  /** Volumen je Preisstufe; Kerzenvolumen gleichmäßig über Hoch–Tief verteilt (Näherung), Trades exakt (profileTrades) */
  function profile(bars, tick, va = 0.7) {
    const bins = new Map();
    for (const b of bars) {
      if (!(b.volume > 0)) continue;
      const k0 = Math.floor(b.low / tick), k1 = Math.floor(b.high / tick), n = k1 - k0 + 1, f = 1 / n;
      for (let k = k0; k <= k1; k++) { const e = bins.get(k) || { v: 0, buy: 0, sell: 0 }; e.v += b.volume * f; e.buy += (b.buy || 0) * f; e.sell += (b.sell || 0) * f; bins.set(k, e); }
    }
    return finishProfile(bins, tick, va);
  }
  function profileTrades(trades, tick, va = 0.7) {
    const bins = new Map();
    for (const t of trades) { const k = Math.floor(t.p / tick), e = bins.get(k) || { v: 0, buy: 0, sell: 0 }, q = t.p * t.q; e.v += q; if (t.m) e.sell += q; else e.buy += q; bins.set(k, e); }
    return finishProfile(bins, tick, va);
  }
  function finishProfile(bins, tick, va) {
    const ks = [...bins.keys()].sort((a, b) => a - b); if (!ks.length) return null;
    const arr = ks.map((k) => Object.assign({ k, p: (k + 0.5) * tick }, bins.get(k))), tot = arr.reduce((x, e) => x + e.v, 0);
    let pi = 0; arr.forEach((e, i) => { if (e.v > arr[pi].v) pi = i; });
    // Value Area: vom POC aus abwechselnd die volumenstärkere Nachbarseite anfügen bis va × Gesamtvolumen
    let lo = pi, hi = pi, acc = arr[pi].v;
    while (acc < va * tot && (lo > 0 || hi < arr.length - 1)) { const dn = lo > 0 ? arr[lo - 1].v : -1, up = hi < arr.length - 1 ? arr[hi + 1].v : -1; if (up >= dn) acc += arr[++hi].v; else acc += arr[--lo].v; }
    // HVN/LVN: lokale Maxima/Minima des geglätteten Profils
    const sm = arr.map((_, i) => { let s = 0, c = 0; for (let j = i - 2; j <= i + 2; j++) if (arr[j]) { s += arr[j].v; c++; } return s / c; }), mean = tot / arr.length;
    const hvn = [], lvn = [];
    for (let i = 2; i < arr.length - 2; i++) { if (sm[i] > sm[i - 1] && sm[i] >= sm[i + 1] && sm[i] > 1.3 * mean) hvn.push(arr[i].p); if (sm[i] < sm[i - 1] && sm[i] <= sm[i + 1] && sm[i] < 0.6 * mean && i > lo && i < hi) lvn.push(arr[i].p); }
    return { tick, bins: arr, total: tot, poc: arr[pi].p, vah: arr[hi].p + tick / 2, val: arr[lo].p - tick / 2, hvn, lvn, buyShare: arr.reduce((x, e) => x + e.buy, 0) / (tot || 1) };
  }

  // ───────────── Footprint / Cluster ─────────────
  /** trades: [{t(ms), p, q, m}] (m = Käufer war Maker → Verkäufer aggressiv, trifft das Bid) */
  function footprint(trades, tf, tick, minRatio = 3) {
    const bars = new Map();
    for (const t of trades) {
      const bt = Math.floor(t.t / 1000 / tf) * tf, b = bars.get(bt) || { time: bt, lv: new Map(), delta: 0, vol: 0 }, k = Math.floor(t.p / tick), e = b.lv.get(k) || { bid: 0, ask: 0 }, q = t.p * t.q;
      if (t.m) { e.bid += q; b.delta -= q; } else { e.ask += q; b.delta += q; } b.vol += q; b.lv.set(k, e); bars.set(bt, b);
    }
    return [...bars.values()].sort((a, b) => a.time - b.time).map((b) => {
      const ks = [...b.lv.keys()].sort((x, y) => y - x), levels = ks.map((k) => ({ p: (k + 0.5) * tick, k, bid: b.lv.get(k).bid, ask: b.lv.get(k).ask }));
      const minV = b.vol / Math.max(4, levels.length) * 0.25, imb = [];
      for (const L of levels) {
        const below = b.lv.get(L.k - 1), above = b.lv.get(L.k + 1);
        if (below && L.ask >= minV && L.ask >= minRatio * Math.max(below.bid, 1e-9)) imb.push({ p: L.p, side: 1 }); // Käufer-Imbalance (diagonal: Ask hier vs. Bid eine Stufe tiefer)
        if (above && L.bid >= minV && L.bid >= minRatio * Math.max(above.ask, 1e-9)) imb.push({ p: L.p, side: -1 }); // Verkäufer-Imbalance
      }
      let stacked = 0; for (const s of [1, -1]) { const ps = imb.filter((x) => x.side === s).map((x) => Math.round(x.p / tick)).sort((x, y) => x - y); let run = 1; for (let i = 1; i < ps.length; i++) { run = ps[i] === ps[i - 1] + 1 ? run + 1 : 1; if (run >= 3) stacked = s; } }
      let poc = levels[0]; for (const L of levels) if (L.bid + L.ask > poc.bid + poc.ask) poc = L;
      return { time: b.time, levels, delta: b.delta, vol: b.vol, poc: poc ? poc.p : null, imbalances: imb, stacked };
    });
  }

  // ───────────── Ereignisse je Kerze (kausal: nur Daten bis i) ─────────────
  function deltaZ(bars, i, n = 50) { const s = sd(bars.slice(Math.max(0, i - n), i).map((b) => b.delta)); return fin(s) && s > 0 ? bars[i].delta / s : 0; }
  /** Preis-/Delta-Divergenz: neues n-Hoch ohne neues CVD-Hoch → −1 (Käufer erschöpft); neues Tief ohne CVD-Tief → +1 */
  function divergence(bars, cv, i, n = 20) {
    if (i < n) return 0; let ph = -Infinity, pl = Infinity, ch = -Infinity, cl = Infinity;
    for (let j = i - n; j < i; j++) { ph = Math.max(ph, bars[j].high); pl = Math.min(pl, bars[j].low); ch = Math.max(ch, cv[j]); cl = Math.min(cl, cv[j]); }
    if (bars[i].high > ph && cv[i] < ch) return -1; if (bars[i].low < pl && cv[i] > cl) return 1; return 0;
  }
  /** Absorption: hohes Volumen + starkes Delta, aber der Preis folgt nicht (schließt gegen das Delta / kleine Spanne) */
  function absorption(bars, atr, i, n = 50) {
    if (i < 20 || !fin(atr[i])) return 0; const b = bars[i], mv = median(bars.slice(Math.max(0, i - n), i).map((x) => x.volume)), z = deltaZ(bars, i, n);
    if (!(b.volume >= 1.5 * mv)) return 0; const rng = b.high - b.low, pos = rng > 0 ? (b.close - b.low) / rng : 0.5;
    if (z <= -1 && (pos >= 0.6 || (rng < 0.6 * atr[i] && b.close >= b.open))) return 1;  // Verkäufer aggressiv, Preis hält → Käufer absorbieren
    if (z >= 1 && (pos <= 0.4 || (rng < 0.6 * atr[i] && b.close <= b.open))) return -1; // Käufer aggressiv, Preis kommt nicht weiter → Verkäufer absorbieren
    return 0;
  }
  /** Wechsel aggressiver Käufer ↔ Verkäufer: Summen-Delta der letzten 3 Kerzen dreht deutlich gegenüber den 3 davor */
  function flip(bars, i, n = 50) {
    if (i < 6) return 0; const s = sd(bars.slice(Math.max(0, i - n), i).map((b) => b.delta)); if (!(s > 0)) return 0;
    let a = 0, b = 0; for (let j = i - 5; j <= i - 3; j++) a += bars[j].delta; for (let j = i - 2; j <= i; j++) b += bars[j].delta;
    return sgn(a) !== sgn(b) && sgn(b) !== 0 && Math.abs(b) >= s * Math.sqrt(3) && Math.abs(a) >= 0.5 * s * Math.sqrt(3) ? sgn(b) : 0;
  }
  /** vermutete Stopp-Cluster: unberührte Swing-Hochs (Buy-Stops darüber) / -Tiefs (Sell-Stops darunter), gleiche Hochs/Tiefs, runde Zahlen */
  function stopZones(bars, atr, i, opt = {}) {
    const k = opt.k || 3, look = opt.look || 150, a = atr[i], out = []; if (!fin(a)) return out;
    let hiAfter = -Infinity, loAfter = Infinity;
    for (let j = i; j >= Math.max(k, i - look); j--) {
      const b = bars[j];
      if (j <= i - k) {
        let isH = true, isL = true; for (let d = 1; d <= k; d++) { if (!bars[j - d] || !bars[j + d]) { isH = isL = false; break; } if (bars[j - d].high >= b.high || bars[j + d].high > b.high) isH = false; if (bars[j - d].low <= b.low || bars[j + d].low < b.low) isL = false; }
        if (isH && hiAfter < b.high) out.push({ p: b.high, side: 1, w: 1, age: i - j, why: "Swing-Hoch – Buy-Stops/Short-Stops darüber vermutet" });
        if (isL && loAfter > b.low) out.push({ p: b.low, side: -1, w: 1, age: i - j, why: "Swing-Tief – Sell-Stops/Long-Stops darunter vermutet" });
      }
      hiAfter = Math.max(hiAfter, b.high); loAfter = Math.min(loAfter, b.low);
    }
    // gleiche Hochs/Tiefs (±0,15 ATR) verstärken
    const merged = [];
    for (const z of out.sort((x, y) => x.p - y.p)) { const m = merged.find((q) => q.side === z.side && Math.abs(q.p - z.p) <= 0.15 * a); if (m) { m.w += 1; m.p = z.side > 0 ? Math.max(m.p, z.p) : Math.min(m.p, z.p); m.why = z.side > 0 ? "gleiche Hochs – Buy-Stops-Cluster" : "gleiche Tiefs – Sell-Stops-Cluster"; } else merged.push(Object.assign({}, z)); }
    const c = bars[i].close;
    // runde Zahlen auf der Skala des gehandelten Markts (eToro): Stellvertreter-Preis × ratio
    const ra = opt.ratio || 1, seen = new Set();
    for (const r of (opt.round || []).slice().sort((x, y) => y - x)) { const up = Math.ceil(c * ra / r) * r, dn = Math.floor(c * ra / r) * r;
      for (const [lv, sd] of [[up, 1], [dn, -1]]) { const key = lv.toFixed(6); if (seen.has(key) || lv === c * ra || Math.abs(lv / ra - c) > 2 * a) continue; seen.add(key); merged.push({ p: lv / ra, side: sd, w: r === Math.max(...opt.round) ? 0.8 : 0.5, age: 0, why: "runde Zahl – Stopps/Orders vermutet" }); } }
    return merged.map((z) => Object.assign(z, { w: z.w / (1 + z.age / 200), dist: (z.p - c) / a })).filter((z) => (z.side > 0 ? z.p > c : z.p < c));
  }
  /** geschätzte Liquidationszonen aus Open-Interest-Zuwachs: neue Longs (Delta > 0) bei P → Liquidation bei P·(1 − 0,9/L) */
  function liqZones(bars, oi, i, tick) {
    const LEV = [[10, 0.2], [25, 0.3], [50, 0.3], [100, 0.2]], bins = new Map(), c = bars[i].close;
    for (let j = Math.max(1, i - 300); j <= i; j++) {
      const d = oi[j] - oi[j - 1]; if (!(fin(d) && d > 0)) continue; const P = bars[j].close, side = sgn(bars[j].delta) || 1;
      for (const [L, w] of LEV) { const lp = side > 0 ? P * (1 - 0.9 / L) : P * (1 + 0.9 / L); let hit = false; for (let q = j + 1; q <= i; q++) if (side > 0 ? bars[q].low <= lp : bars[q].high >= lp) { hit = true; break; } if (hit) continue; const k = Math.round(lp / tick), e = bins.get(k) || { p: k * tick, long: 0, short: 0 }; if (side > 0) e.long += d * w * P; else e.short += d * w * P; bins.set(k, e); }
    }
    return [...bins.values()].map((e) => ({ p: e.p, side: e.short > e.long ? 1 : -1, usd: e.long + e.short, why: e.short > e.long ? "geschätzte Short-Liquidationen (Kauf-Druck, wenn erreicht)" : "geschätzte Long-Liquidationen (Verkaufs-Druck, wenn erreicht)" })).filter((z) => (z.side > 0 ? z.p > c : z.p < c)).sort((a, b) => b.usd - a.usd).slice(0, 12);
  }
  /** Liquidity Sweep: Kerze sticht durch ein Stopp-Cluster und schließt zurück; Delta bestätigt die Umkehr */
  function sweep(bars, atr, i, zonesBefore) {
    const b = bars[i];
    for (const z of zonesBefore) {
      if (z.side > 0 && b.high > z.p && b.close < z.p && (b.delta <= 0 || (b.high - b.close) > 0.5 * (b.high - b.low))) return { dir: -1, p: z.p, why: "Buy-Stops über dem Hoch abgeholt, Schluss darunter" };
      if (z.side < 0 && b.low < z.p && b.close > z.p && (b.delta >= 0 || (b.close - b.low) > 0.5 * (b.high - b.low))) return { dir: 1, p: z.p, why: "Sell-Stops unter dem Tief abgeholt, Schluss darüber" };
    }
    return null;
  }

  // ───────────── Orderbuch (DOM) / Heatmap ─────────────
  /** Snapshot aus Binance-Depth: Mengen je Preisstufe in USD */
  function bookSnap(depth, tick, t) {
    const b = {}, a = {}; for (const [p, q] of depth.bids || []) { const k = Math.floor(+p / tick); b[k] = (b[k] || 0) + +p * +q; } for (const [p, q] of depth.asks || []) { const k = Math.floor(+p / tick); a[k] = (a[k] || 0) + +p * +q; }
    const bb = depth.bids && depth.bids[0] ? +depth.bids[0][0] : NaN, ba = depth.asks && depth.asks[0] ? +depth.asks[0][0] : NaN;
    return { t, mid: (bb + ba) / 2, spread: ba - bb, tick, b, a };
  }
  /** Wände (große, beständige Limit-Orders), entfernte Wände (mögliches Spoofing), Ungleichgewicht nahe am Kurs */
  function bookZones(snaps, opt = {}) {
    if (!snaps.length) return null; const last = snaps[snaps.length - 1], tick = last.tick, mid = last.mid, range = opt.range || 0.015, win = snaps.slice(-(opt.n || 30));
    const side = (s, key) => { const q = Object.entries(s[key]).filter(([k]) => Math.abs((+k + 0.5) * tick / mid - 1) <= range).map(([k, v]) => [+k, v]); return q; };
    const walls = [];
    for (const key of ["b", "a"]) {
      const avg = new Map(), cnt = new Map(), meds = win.map((s) => median(side(s, key).map((x) => x[1])));
      win.forEach((s, j) => { for (const [k, v] of side(s, key)) { avg.set(k, (avg.get(k) || 0) + v / win.length); if (v >= 2 * meds[j]) cnt.set(k, (cnt.get(k) || 0) + 1); } });
      const med = median([...avg.values()]);
      for (const [k, v] of avg) if (v >= 3 * med) walls.push({ p: (k + 0.5) * tick, side: key === "b" ? 1 : -1, usd: v, strength: v / med, persist: (cnt.get(k) || 0) / win.length });
    }
    walls.sort((x, y) => y.usd - x.usd);
    // entfernte Wände: in einem früheren Snapshot ≥ 4× Median, im letzten < 30 %, Preis hat die Stufe nicht erreicht
    const pulled = [];
    if (win.length > 3) for (const key of ["b", "a"]) { const first = win[0], med0 = median(side(first, key).map((x) => x[1])); let lo = Infinity, hi = -Infinity; for (const s of win) { lo = Math.min(lo, s.mid); hi = Math.max(hi, s.mid); }
      for (const [k, v] of side(first, key)) { const p = (k + 0.5) * tick, now = last[key][k] || 0; if (v >= 4 * med0 && now < 0.3 * v && (key === "b" ? lo > p + tick : hi < p - tick)) pulled.push({ p, side: key === "b" ? 1 : -1, usd: v, why: "große Order entfernt, ohne dass der Preis sie erreichte (mögliches Spoofing)" }); } }
    const near = (key) => Object.entries(last[key]).reduce((x, [k, v]) => x + (Math.abs((+k + 0.5) * tick / mid - 1) <= 0.0025 ? v : 0), 0), nb = near("b"), na = near("a");
    return { mid, spread: last.spread, walls: walls.slice(0, 12), pulled: pulled.slice(0, 6), imbalance: nb + na > 0 ? (nb - na) / (nb + na) : 0, bidUsd: nb, askUsd: na };
  }
  /** Heatmap: Zeit × Preisstufe, Intensität 0–9 relativ zum Maximum (für die Anzeige) */
  function heatmap(snaps, cols = 120, rows = 80) {
    if (!snaps.length) return null; const step = Math.max(1, Math.floor(snaps.length / cols)), pick = snaps.filter((_, i) => (snaps.length - 1 - i) % step === 0).slice(-cols);
    const last = pick[pick.length - 1], tick = last.tick, k0 = Math.floor(last.mid / tick) - (rows >> 1); let mx = 0;
    const grid = pick.map((s) => { const r = new Array(rows).fill(0); for (let j = 0; j < rows; j++) { const k = k0 + j, v = (s.b[k] || 0) + (s.a[k] || 0); r[j] = v; if (v > mx) mx = v; } return r; });
    return { tick, k0, rows, t: pick.map((s) => s.t), mid: pick.map((s) => s.mid), z: grid.map((r) => r.map((v) => (mx > 0 ? Math.min(9, Math.round(9 * Math.sqrt(v / mx))) : 0)).join("")) };
  }

  // ───────────── Time & Sales / Tape ─────────────
  function tape(trades, nowMs, opt = {}) {
    if (!trades.length) return { large: [], series: [], buyPct5m: null, n: 0 };
    const usd = trades.map((t) => t.p * t.q).sort((a, b) => a - b), thr = Math.max(usd[Math.floor(usd.length * 0.99)] || 0, opt.minUsd || 0);
    const large = trades.filter((t) => t.p * t.q >= thr).map((t) => ({ t: t.t, p: t.p, usd: t.p * t.q, side: t.m ? -1 : 1 }));
    const series = []; let run = [];
    for (const x of large) { if (run.length && (x.side !== run[0].side || x.t - run[run.length - 1].t > 30000)) { if (run.length >= 3) series.push({ side: run[0].side, n: run.length, usd: run.reduce((a, y) => a + y.usd, 0), from: run[0].t, to: run[run.length - 1].t }); run = []; } run.push(x); }
    if (run.length >= 3) series.push({ side: run[0].side, n: run.length, usd: run.reduce((a, y) => a + y.usd, 0), from: run[0].t, to: run[run.length - 1].t });
    const r5 = trades.filter((t) => t.t >= nowMs - 300000), b5 = r5.reduce((a, t) => a + (t.m ? 0 : t.p * t.q), 0), v5 = r5.reduce((a, t) => a + t.p * t.q, 0);
    const r15 = large.filter((x) => x.t >= nowMs - 900000), net = r15.reduce((a, x) => a + x.side * x.usd, 0), tot = r15.reduce((a, x) => a + x.usd, 0);
    return { thresholdUsd: thr, large: large.slice(-30), series: series.slice(-10), buyPct5m: v5 > 0 ? b5 / v5 * 100 : null, largeNet15m: tot > 0 ? net / tot : 0, n: trades.length };
  }
  /** Open Interest × Preis: wer baut auf, wer wird hinausgedrängt */
  function oiRegime(dp, doi) {
    if (!fin(dp) || !fin(doi) || doi === 0) return { v: 0, text: "keine Open-Interest-Daten" };
    if (dp > 0 && doi > 0) return { v: 1, text: "Preis ↑ + OI ↑: neue Longs bauen auf (Trend getragen)" };
    if (dp < 0 && doi > 0) return { v: -1, text: "Preis ↓ + OI ↑: neue Shorts bauen auf" };
    if (dp > 0 && doi < 0) return { v: 0.5, text: "Preis ↑ + OI ↓: Short-Eindeckung (Shorts werden hinausgedrängt)" };
    return { v: -0.5, text: "Preis ↓ + OI ↓: Long-Abbau / Long-Liquidationen" };
  }

  // ───────────── Merkmale + lernendes Vorhersagemodell (Gen 2 → Gen 3) ─────────────
  const FEATURES = [
    ["deltaZ", "Delta der Kerze (z)"], ["cvdSlope", "CVD-Steigung 5 Kerzen"], ["div", "Preis/CVD-Divergenz"], ["absorb", "Absorption"], ["flip", "Käufer↔Verkäufer-Wechsel"],
    ["sweep", "Liquidity Sweep"], ["pocDist", "Abstand zum POC (ATR)"], ["vaPos", "Lage in der Value Area"], ["book", "Orderbuch-Ungleichgewicht"], ["walls", "Wände Bid vs. Ask"],
    ["stopPull", "Sog zum nächsten Stopp-Cluster"], ["oi", "Open-Interest-Regime"], ["tape", "Große Trades netto"], ["mom", "Momentum 4 Kerzen (ATR)"],
  ];
  const PRIOR = { deltaZ: 0.1, cvdSlope: 0.15, div: 0.35, absorb: 0.45, flip: 0.2, sweep: 0.5, pocDist: -0.08, vaPos: 0, book: 0.3, walls: 0.15, stopPull: 0.2, oi: 0.15, tape: 0.2, mom: 0.05 };

  /** Kerzen-Merkmale (Historie verfügbar): Delta, CVD, Divergenz, Absorption, Wechsel, Sweep, Profil, Stopp-Sog, Momentum */
  function barFeatures(bars, opt = {}) {
    const n = bars.length, atr = I.atr(bars, 14), cv = cvd(bars), tick = opt.tick, win = opt.profileBars || 96, out = new Array(n).fill(null);
    for (let i = 30; i < n; i++) {
      const a = atr[i]; if (!fin(a) || a <= 0) continue;
      const s = sd(bars.slice(Math.max(0, i - 50), i).map((b) => b.delta)), pr = profile(bars.slice(Math.max(0, i - win + 1), i + 1), tick);
      const zones = stopZones(bars, atr, i - 1, { round: opt.round, ratio: opt.ratio }), sw = sweep(bars, atr, i, zones);
      const zNow = stopZones(bars, atr, i, { round: opt.round, ratio: opt.ratio }), up = zNow.filter((z) => z.side > 0 && z.dist <= 2).reduce((x, z) => x + z.w / Math.max(0.3, z.dist), 0), dn = zNow.filter((z) => z.side < 0 && -z.dist <= 2).reduce((x, z) => x + z.w / Math.max(0.3, -z.dist), 0);
      const c = bars[i].close;
      const f = { deltaZ: clip(fin(s) && s > 0 ? bars[i].delta / s : 0, 3), cvdSlope: clip(fin(s) && s > 0 ? (cv[i] - cv[i - 5]) / (s * Math.sqrt(5)) : 0, 3), div: divergence(bars, cv, i), absorb: absorption(bars, atr, i), flip: flip(bars, i),
        sweep: sw ? sw.dir : 0, pocDist: pr ? clip((c - pr.poc) / a, 3) : 0, vaPos: pr && pr.vah > pr.val ? clip((c - (pr.vah + pr.val) / 2) / (pr.vah - pr.val), 2) : 0,
        book: 0, walls: 0, stopPull: clip(up - dn, 2), oi: 0, tape: 0, mom: clip((c - bars[i - 4].close) / a, 3) };
      out[i] = { f, atr: a, poc: pr ? pr.poc : null, vah: pr ? pr.vah : null, val: pr ? pr.val : null, sweep: sw, zones: zNow.slice(0, 8) };
    }
    return out;
  }
  const vec = (f) => FEATURES.map(([k]) => (fin(f[k]) ? f[k] : 0));
  /** Online-logistische Regression (SGD, L2) – startet mit Gen-2-Vorwissen (PRIOR), lernt aus jedem Ergebnis nach */
  function newModel() { return { v: 1, w: FEATURES.map(([k]) => PRIOR[k] || 0), b: 0, lr: 0.03, l2: 0.002, n: 0, hits: 0, brier: 0, recent: [], perFeature: Object.fromEntries(FEATURES.map(([k]) => [k, { n: 0, hit: 0 }])) }; }
  function predict(m, f) { const x = vec(f); let z = m.b; for (let j = 0; j < x.length; j++) z += m.w[j] * x[j]; const p = 1 / (1 + Math.exp(-z)); return { p, contrib: FEATURES.map(([k, name], j) => ({ k, name, x: x[j], c: m.w[j] * x[j] })).filter((c) => Math.abs(c.c) > 0.02).sort((a, b) => Math.abs(b.c) - Math.abs(a.c)) }; }
  /** y = 1 (stieg über die Kostenschwelle), 0 (fiel); Treffer zählt die Vorhersage VOR dem Lernen (prequential = echt außerhalb der Stichprobe) */
  function learn(m, f, y) {
    const x = vec(f), { p } = predict(m, f), g = p - y;
    m.n++; if ((p >= 0.5) === (y === 1)) m.hits++; m.brier += (p - y) ** 2; m.recent.push((p >= 0.5) === (y === 1) ? 1 : 0); if (m.recent.length > 200) m.recent.shift();
    FEATURES.forEach(([k], j) => { if (x[j] !== 0) { const pf = m.perFeature[k]; pf.n++; if (sgn(x[j]) === (y === 1 ? 1 : -1)) pf.hit++; } });
    for (let j = 0; j < x.length; j++) m.w[j] -= m.lr * (g * x[j] + m.l2 * m.w[j]); m.b -= m.lr * g;
    return p;
  }
  function stats(m) { return { n: m.n, hitRate: m.n ? m.hits / m.n : null, brier: m.n ? m.brier / m.n : null, recentHit: m.recent.length ? m.recent.reduce((a, b) => a + b, 0) / m.recent.length : null, weights: Object.fromEntries(FEATURES.map(([k], j) => [k, +m.w[j].toFixed(3)])),
    perFeature: Object.fromEntries(Object.entries(m.perFeature).map(([k, v]) => [k, { n: v.n, hit: v.n ? v.hit / v.n : null }])) }; }

  /** Vorhersagehorizont H Kerzen; Label nur, wenn die Bewegung die Kosten übersteigt (sonst kein Lernschritt) */
  function label(closes, i, H, minMove) { if (i + H >= closes.length) return null; const d = closes[i + H] - closes[i]; return Math.abs(d) < minMove ? null : d > 0 ? 1 : 0; }

  // ───────────── Strategie für die Bots: handelt die Vorhersage ─────────────
  // Kerzen tragen b.g2 = { p, stop, target, why } (vom Server angehängt). Long bei p ≥ thr, Short bei p ≤ 1 − thr.
  // Stop hinter dem abgeholten Stopp-Cluster (1,2–2,5 ATR) bzw. 2 ATR, Ziel 3R netto, höchstens maxBars Kerzen (= Vorhersagehorizont).
  if (Lab && Lab.STRATEGIES) Lab.STRATEGIES["gen2-flow"] = {
    id: "gen2-flow", version: "1.0", name: "MEGAMIND v2 · Order Flow (Gen 2)", exemptShortRule: true,
    defaults: { thr: 0.58, exitThr: 0, targetR: 3, maxBars: 4, stopAtr: 2 }, grid: { thr: [0.58] }, // getestet 1h: Haltedauer = Vorhersagehorizont 4 Kerzen
    prepare(bars, p) { return { bars, atr: I.atr(bars, 14), p }; },
    decide(st, i, pos) {
      const b = st.bars[i], g = b && b.g2, p = st.p; if (!g || !fin(g.p)) return null;
      if (pos) { if (pos.dir === 1 && g.p < p.exitThr) return { side: "exit", reason: `Order Flow dreht (Long ${Math.round(g.p * 100)} %)` }; if (pos.dir === -1 && g.p > 1 - p.exitThr) return { side: "exit", reason: `Order Flow dreht (Short ${Math.round((1 - g.p) * 100)} %)` }; return null; }
      const a = st.atr[i]; if (!fin(a) || a <= 0) return null; const dir = g.p >= p.thr ? 1 : g.p <= 1 - p.thr ? -1 : 0; if (!dir) return null;
      let dist = p.stopAtr * a; if (fin(g.stop)) dist = Math.min(2.5 * a, Math.max(1.2 * a, dir * (b.close - g.stop) + 0.1 * a)); // hinter dem abgeholten Cluster, mind. 1,2 ATR (Kosten)
      return { side: "entry", dir, stop: b.close - dir * dist, targets: [{ r: p.targetR, frac: 1 }], maxBars: p.maxBars, tag: `Gen 2 · ${dir > 0 ? "Long" : "Short"} ${Math.round((dir > 0 ? g.p : 1 - g.p) * 100)} %${g.why ? " · " + g.why : ""}` };
    },
  };
  // Bots: wie alle Bots mit 3R-netto-Ziel (Risk Engine verlangt ≥ 3R), Short ohne Bären-Pflicht (Order Flow entscheidet die Richtung)
  if (Lab && Lab.with3R) Lab.STRATEGIES["gen2-flow-3r"] = Lab.with3R(Lab.STRATEGIES["gen2-flow"]);

  return { PROXY, OPTIONS_NOTE, FEATURES, PRIOR, klineBars, mergeBars, cvd, profile, profileTrades, footprint, deltaZ, divergence, absorption, flip, stopZones, liqZones, sweep, bookSnap, bookZones, heatmap, tape, oiRegime, barFeatures, newModel, predict, learn, stats, label, median };
});
