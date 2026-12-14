"use strict";
/**
 * MEGAMIND v2 – Order-Flow-Engine auf dem Server (Gen 2): sammelt echte, öffentliche Marktdaten der Stellvertreter
 * (Binance: Kerzen mit Taker-Volumen, Einzeltrades mit Aggressor-Seite, Orderbuch; Futures: Open Interest, Liquidationen,
 * Funding, Long/Short-Verhältnis – nur falls ein passender Kontrakt existiert), berechnet die Gen-2-Analyse (web/js/flow.js)
 * und eine lernende Vorhersage je eToro-Markt. Keine Orders, keine Schlüssel – nur Lesen öffentlicher Daten.
 *
 * Die Vorhersage wird den eToro-Kerzen als b.g2 angehängt; die Bots mit Strategie „gen2-flow-3r“ handeln sie.
 * Gelernt wird mit den eToro-Schlusskursen (Richtung über H Kerzen, nur Bewegungen über der Kostenschwelle).
 */
const fs = require("fs"), path = require("path");
const ROOT = path.join(__dirname, "..");
const F = require(path.join(ROOT, "web/js/flow.js"));

const SPOT = "https://data-api.binance.vision", FUT = "https://fapi.binance.com";
const IV = { 300: "5m", 900: "15m", 3600: "1h", 14400: "4h" };
const MIN_MOVE_PCT = { GOLD: 0.016, EURUSD: 0.014 }; // Kostenschwelle für Lern-Labels (% des Kurses ≈ Spread + Slippage)

function create(opts) {
  const { DATA, log, fetchJson } = opts, H = opts.H || 4, now = () => Date.now();
  const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, "utf8")); } catch (e) { return d; } };
  const write = (f, o) => { try { const t = f + ".tmp"; fs.writeFileSync(t, JSON.stringify(o)); fs.renameSync(t, f); } catch (e) { log("Flow: Speichern " + e.message); } };
  const M = {};
  const st = (market, tf) => {
    const key = market + "|" + tf; if (M[key]) return M[key];
    const P = F.PROXY[market]; if (!P) return null;
    const saved = readJson(path.join(DATA, `flow-${market}-${tf}.json`), {});
    return (M[key] = { market, tf, P, key, klines: {}, trades: {}, lastId: {}, snaps: [], at: {}, preds: new Map((saved.preds || []).map((x) => [x.time, x])), pending: saved.pending || [],
      model: saved.model || null, pre: saved.pre || null, live: saved.live || { n: 0, hits: 0, brier: 0, recent: [] }, fut: { checked: 0, sym: null, oi: [], liq: saved.liq || [], funding: null, ls: null, ws: null, error: null }, errors: [], savedAt: 0 });
  };

  // ───────────── Datenabruf ─────────────
  async function klines(sym, tf, limit, endTime) { return F.klineBars(await fetchJson(`${SPOT}/api/v3/klines?symbol=${sym}&interval=${IV[tf]}&limit=${limit}${endTime ? "&endTime=" + endTime : ""}`, { retries: 1 }), tf); }
  async function loadKlines(S) {
    for (const sym of S.P.spot) {
      let have = S.klines[sym];
      if (!have) { // erste Ladung: bis 4000 Kerzen Historie (für das Vortraining), gespeichert und fortgeschrieben
        const file = path.join(DATA, `bars-FLOW-${sym}-${S.tf}.json`); have = readJson(file, []);
        if (have.length < 3000) { let all = [], end = null; for (let k = 0; k < 4; k++) { const b = await klines(sym, S.tf, 1000, end); if (!b.length) break; all = b.concat(all.filter((x) => x.time > b[b.length - 1].time)); end = b[0].time * 1000 - 1; } const t0 = all.length ? all[0].time : Infinity; have = have.filter((x) => x.time < t0).concat(all); }
        S.klines[sym] = have;
      }
      const fr = await klines(sym, S.tf, 5), t0 = fr[0] ? fr[0].time : Infinity;
      S.klines[sym] = S.klines[sym].filter((x) => x.time < t0).concat(fr).slice(-6000);
      if (now() - (S.at["save" + sym] || 0) > 600000) { S.at["save" + sym] = now(); write(path.join(DATA, `bars-FLOW-${sym}-${S.tf}.json`), S.klines[sym]); }
    }
  }
  async function pollTrades(S) {
    for (const sym of S.P.spot) {
      const id = S.lastId[sym], url = `${SPOT}/api/v3/aggTrades?symbol=${sym}&limit=1000${id ? "&fromId=" + (id + 1) : ""}`;
      const rows = await fetchJson(url, { retries: 0 }), arr = (S.trades[sym] = S.trades[sym] || []);
      for (const r of rows) arr.push({ t: r.T, p: +r.p, q: +r.q, m: !!r.m, a: r.a });
      if (rows.length) S.lastId[sym] = rows[rows.length - 1].a;
      const cut = now() - 6 * 3600000; while (arr.length && arr[0].t < cut) arr.shift();
    }
  }
  async function pollBook(S) {
    const sym = S.P.spot[0], d = await fetchJson(`${SPOT}/api/v3/depth?symbol=${sym}&limit=1000`, { retries: 0 });
    S.snaps.push(F.bookSnap(d, S.P.bookTick, Math.floor(now() / 1000))); if (S.snaps.length > 1440) S.snaps.splice(0, S.snaps.length - 1440); // 15 s Takt → 6 h
  }
  async function pollFutures(S) {
    const f = S.fut;
    if (!f.sym && now() - f.checked > 6 * 3600000) { // Kontrakt suchen (Gold-Perpetual bzw. EUR/USDT-Perpetual), falls vorhanden
      f.checked = now();
      for (const sym of S.P.futures) { try { const x = await fetchJson(`${FUT}/fapi/v1/premiumIndex?symbol=${sym}`, { retries: 0 }); if (x && x.symbol === sym) { f.sym = sym; f.error = null; log(`Flow ${S.market}: Futures-Kontrakt ${sym} gefunden – Open Interest und Liquidationen aktiv`); break; } } catch (e) { f.error = `kein Futures-Kontrakt erreichbar (${S.P.futures.join(", ")}): ${String(e.message || e).slice(0, 80)}`; } }
    }
    if (!f.sym) return;
    const sym = f.sym;
    const hist = await fetchJson(`${FUT}/futures/data/openInterestHist?symbol=${sym}&period=${S.tf === 900 ? "15m" : "1h"}&limit=500`, { retries: 0 });
    f.oi = hist.map((x) => ({ t: Math.floor(x.timestamp / 1000), oi: +x.sumOpenInterest, usd: +x.sumOpenInterestValue }));
    const pi = await fetchJson(`${FUT}/fapi/v1/premiumIndex?symbol=${sym}`, { retries: 0 }); f.funding = { rate: +pi.lastFundingRate, mark: +pi.markPrice, next: pi.nextFundingTime };
    try { const ls = await fetchJson(`${FUT}/futures/data/globalLongShortAccountRatio?symbol=${sym}&period=1h&limit=24`, { retries: 0 }); f.ls = ls.map((x) => ({ t: Math.floor(x.timestamp / 1000), longPct: +x.longAccount * 100, ratio: +x.longShortRatio })); } catch (e) { /* optional */ }
    if (!f.ws && typeof WebSocket === "function") { // Liquidationen live (öffentlicher Stream)
      try { const ws = new WebSocket(`wss://fstream.binance.com/ws/${sym.toLowerCase()}@forceOrder`); f.ws = ws;
        ws.onmessage = (ev) => { try { const o = JSON.parse(ev.data).o; f.liq.push({ t: Math.floor(o.T / 1000), side: o.S === "SELL" ? -1 : 1, p: +o.ap || +o.p, usd: (+o.ap || +o.p) * +o.z, what: o.S === "SELL" ? "Long liquidiert" : "Short liquidiert" }); if (f.liq.length > 500) f.liq.shift(); } catch (e) { /* ignorieren */ } };
        ws.onclose = () => { f.ws = null; }; ws.onerror = () => { try { ws.close(); } catch (e) { /* */ } f.ws = null; };
      } catch (e) { f.ws = null; }
    }
  }
  /** Hintergrund-Takt: Trades 5 s, Orderbuch 15 s, Kerzen 60 s, Futures 60 s – je Markt */
  async function tick(markets) {
    for (const [market, tf] of markets) {
      const S = st(market, tf); if (!S) continue;
      const due = (k, ms) => { if (now() - (S.at[k] || 0) < ms) return false; S.at[k] = now(); return true; };
      const run = async (k, fn) => { try { await fn(S); } catch (e) { S.errors.push({ t: Math.floor(now() / 1000), k, msg: String(e.message || e).slice(0, 120) }); S.errors = S.errors.slice(-10); } };
      if (due("tr", 5000)) await run("trades", pollTrades);
      if (due("bk", 15000)) await run("book", pollBook);
      if (due("kl", 60000)) await run("klines", loadKlines);
      if (due("fu", 60000)) await run("futures", pollFutures);
      if (now() - S.savedAt > 300000) save(S);
    }
  }
  function save(S) { S.savedAt = now(); write(path.join(DATA, `flow-${S.market}-${S.tf}.json`), { model: S.model, pre: S.pre, live: S.live, pending: S.pending.slice(-200), preds: [...S.preds.values()].slice(-600), liq: S.fut.liq.slice(-500) }); }

  // ───────────── Analyse + Vorhersage ─────────────
  const proxyBars = (S) => F.mergeBars(S.P.spot.map((s) => S.klines[s] || []));
  const ratioOf = (S, etoroBars, pb) => { const e = etoroBars && etoroBars.length ? etoroBars[etoroBars.length - 1] : null, x = e ? pb.find((b) => b.time === e.time) || pb[pb.length - 1] : null; return e && x && x.close > 0 ? e.close / x.close : 1; };
  function pretrain(S, pb) { // prequential über die Stellvertreter-Historie (Labels aus Stellvertreter-Kursen) – nur Vorwissen
    const m = F.newModel(), feats = F.barFeatures(pb, { tick: S.P.fpTick * 2, round: S.P.round }), c = pb.map((b) => b.close);
    for (let i = 0; i < pb.length; i++) { const j = i - H; if (j >= 0 && feats[j]) { const y = F.label(c, j, H, c[j] * MIN_MOVE_PCT[S.market] / 100); if (y !== null) F.learn(m, feats[j].f, y); } }
    S.model = m; S.pre = { at: new Date().toISOString(), bars: pb.length, from: pb[0].time, to: pb[pb.length - 1].time, ...F.stats(m) };
    log(`Flow ${S.market}: Vortraining auf ${pb.length} Kerzen (${S.P.spot.join("+")}) – Trefferquote ${(S.pre.hitRate * 100).toFixed(1)} % bei ${S.pre.n} Vorhersagen (außerhalb der Stichprobe, Brier ${S.pre.brier.toFixed(3)})`);
  }
  function liveFeatures(S, f, atrNow, closeNow, prevClose) { // nur für die gerade geschlossene Kerze: Orderbuch, Wände, Tape, Open Interest
    const bz = F.bookZones(S.snaps.slice(-240)); if (bz) {
      f.book = bz.imbalance;
      const below = bz.walls.filter((w) => w.side > 0 && w.p < closeNow && closeNow - w.p <= atrNow).reduce((a, w) => a + w.strength * w.persist, 0), above = bz.walls.filter((w) => w.side < 0 && w.p > closeNow && w.p - closeNow <= atrNow).reduce((a, w) => a + w.strength * w.persist, 0);
      f.walls = below + above > 0 ? (below - above) / (below + above) : 0;
    }
    const tr = S.P.spot.flatMap((s) => S.trades[s] || []).sort((a, b) => a.t - b.t); if (tr.length) f.tape = F.tape(tr, now()).largeNet15m;
    const oi = S.fut.oi; if (oi.length > 2) { const a = oi[oi.length - 1], b = oi[oi.length - 2]; f.oi = F.oiRegime(closeNow - prevClose, a.oi - b.oi).v; }
    return f;
  }
  /** Für die Bots: Vorhersage für jede geschlossene eToro-Kerze bereitstellen und anhängen (b.g2); Lernen aus fälligen Ergebnissen. */
  async function ensure(market, tf, etoroClosed) {
    const S = st(market, tf); if (!S || !etoroClosed || !etoroClosed.length) return null;
    const lastT = etoroClosed[etoroClosed.length - 1].time;
    if (!S.preds.has(lastT)) {
      if (!S.klines[S.P.spot[0]] || !(proxyBars(S).some((b) => b.time === lastT))) { try { await loadKlines(S); } catch (e) { S.errors.push({ t: Math.floor(now() / 1000), k: "klines", msg: String(e.message || e).slice(0, 120) }); } }
      const pb = proxyBars(S).filter((b) => b.time + tf <= Math.floor(now() / 1000));
      if (pb.length > 300 && !S.model) pretrain(S, pb.slice(0, -1));
      const k = pb.findIndex((b) => b.time === lastT);
      if (S.model && k > 40) {
        const sub = pb.slice(Math.max(0, k - 400), k + 1), ratio = ratioOf(S, etoroClosed, sub), feats = F.barFeatures(sub, { tick: S.P.fpTick * 2, round: S.P.round, ratio }), fx = feats[sub.length - 1];
        if (fx) {
          const f = liveFeatures(S, Object.assign({}, fx.f), fx.atr, sub[sub.length - 1].close, sub[sub.length - 2].close);
          const pr = F.predict(S.model, f), top = pr.contrib.slice(0, 2).map((c) => `${c.name} ${c.c > 0 ? "↑" : "↓"}`).join(", ");
          const g = { time: lastT, p: pr.p, stop: fx.sweep ? fx.sweep.p * ratio : NaN, why: top, contrib: pr.contrib.slice(0, 6), f, ratio, sweep: fx.sweep, at: Math.floor(now() / 1000) };
          S.preds.set(lastT, g); while (S.preds.size > 600) S.preds.delete(S.preds.keys().next().value);
          S.pending.push({ time: lastT, f, p: pr.p });
        }
      }
      // fällige Ergebnisse lernen: Richtung der eToro-Kurse über H Kerzen
      const idx = new Map(etoroClosed.map((b, i) => [b.time, i])), keep = [];
      for (const q of S.pending) { const i = idx.get(q.time); if (i === undefined) { if (lastT - q.time < 7 * 86400) keep.push(q); continue; } if (i + H > etoroClosed.length - 1) { keep.push(q); continue; }
        const c0 = etoroClosed[i].close, y = F.label(etoroClosed.map((b) => b.close), i, H, c0 * MIN_MOVE_PCT[market] / 100); if (y === null) continue;
        const hit = (q.p >= 0.5) === (y === 1); S.live.n++; if (hit) S.live.hits++; S.live.brier += (q.p - y) ** 2; S.live.recent.push(hit ? 1 : 0); if (S.live.recent.length > 200) S.live.recent.shift();
        F.learn(S.model, q.f, y); }
      S.pending = keep;
    }
    for (const b of etoroClosed) { const g = S.preds.get(b.time); if (g) b.g2 = g; }
    return S.preds.get(lastT) || null;
  }

  /** Alles für die Anzeige (Chart-Ebene „Order Flow“, MEGAMIND-Gen-2-Tab), Preise auf eToro umgerechnet (× Verhältnis) */
  function analysis(market, tf, etoroClosed) {
    const S = st(market, tf); if (!S) return { error: "kein Order-Flow-Stellvertreter für " + market };
    const pb = proxyBars(S).filter((b) => b.time + tf <= Math.floor(now() / 1000)); if (pb.length < 60) return { market, tf, proxy: S.P.label, note: "Daten werden gesammelt …", errors: S.errors };
    const r = ratioOf(S, etoroClosed, pb), X = (p) => (Number.isFinite(p) ? +(p * r).toFixed(market === "EURUSD" ? 5 : 2) : null);
    const tail = pb.slice(-400), feats = F.barFeatures(tail, { tick: S.P.fpTick * 2, round: S.P.round, ratio: r }), cv = F.cvd(tail), last = feats[feats.length - 1];
    const prof = F.profile(pb.slice(-120), S.P.fpTick * 2), trades = S.P.spot.flatMap((s) => S.trades[s] || []).sort((a, b) => a.t - b.t);
    const ptr = trades.length ? F.profileTrades(trades, S.P.fpTick) : null, bz = F.bookZones(S.snaps.slice(-240)), hm = F.heatmap(S.snaps);
    const atrN = last ? last.atr : null, events = [];
    for (let i = Math.max(0, feats.length - 60); i < feats.length; i++) { const x = feats[i]; if (!x) continue; const t = tail[i].time;
      if (x.f.div) events.push({ t, kind: "Divergenz", dir: x.f.div, text: x.f.div > 0 ? "neues Tief ohne neues CVD-Tief – Verkäufer erschöpft" : "neues Hoch ohne neues CVD-Hoch – Käufer erschöpft" });
      if (x.f.absorb) events.push({ t, kind: "Absorption", dir: x.f.absorb, text: x.f.absorb > 0 ? "aggressive Verkäufe absorbiert – Käufer halten den Preis" : "aggressive Käufe absorbiert – Verkäufer deckeln den Preis" });
      if (x.f.flip) events.push({ t, kind: "Wechsel", dir: x.f.flip, text: x.f.flip > 0 ? "Wechsel zu aggressiven Käufern" : "Wechsel zu aggressiven Verkäufern" });
      if (x.sweep) events.push({ t, kind: "Sweep", dir: x.sweep.dir, p: X(x.sweep.p), text: x.sweep.why }); }
    const oi = S.fut.oi, oiZones = oi.length > 10 ? (() => { const m = new Map(oi.map((o) => [o.t, o.oi])), arr = tail.map((b) => m.get(b.time)); return F.liqZones(tail, arr, tail.length - 1, S.P.bookTick * 2); })() : [];
    const lp = [...S.preds.values()].slice(-1)[0] || null, tp = F.tape(trades, now()), fp = F.footprint(trades.filter((t) => t.t >= now() - 2 * 3600000), 900, S.P.fpTick).slice(-8);
    const live = S.live, lastBar = tail[tail.length - 1], b24 = tail.slice(-24), buy24 = b24.reduce((a, b) => a + b.buy, 0), vol24 = b24.reduce((a, b) => a + b.volume, 0);
    return { market, tf, H, proxy: S.P.label, symbols: S.P.spot, ratio: r, at: Math.floor(now() / 1000),
      who: { lastBarBuyPct: lastBar.volume > 0 ? lastBar.buy / lastBar.volume * 100 : null, buyPct24: vol24 > 0 ? buy24 / vol24 * 100 : null, aggrBuyPct5m: tp.buyPct5m, delta: lastBar.delta, cvd: cv[cv.length - 1] },
      prediction: lp ? { time: lp.time, p: lp.p, dir: lp.p >= 0.58 ? 1 : lp.p <= 0.42 ? -1 : 0, why: lp.why, contrib: lp.contrib, horizonH: H } : null,
      model: { pre: S.pre, live: { n: live.n, hitRate: live.n ? live.hits / live.n : null, brier: live.n ? live.brier / live.n : null, recentHit: live.recent.length ? live.recent.reduce((a, b) => a + b, 0) / live.recent.length : null }, weights: S.model ? F.stats(S.model).weights : null, perFeature: S.model ? F.stats(S.model).perFeature : null },
      profile: prof ? { span: "120 Kerzen", poc: X(prof.poc), vah: X(prof.vah), val: X(prof.val), hvn: prof.hvn.map(X), lvn: prof.lvn.map(X), buyShare: prof.buyShare, bins: prof.bins.map((b) => [X(b.p), Math.round(b.v), Math.round(b.buy)]) } : null,
      profileTrades: ptr ? { span: "6 h Einzeltrades (exakt)", poc: X(ptr.poc), vah: X(ptr.vah), val: X(ptr.val) } : null,
      cvd: tail.slice(-200).map((b, i, a) => ({ t: b.time, d: Math.round(b.delta), c: Math.round(cv[cv.length - a.length + i]) })),
      events: events.slice(-25), stops: last ? last.zones.map((z) => ({ p: X(z.p), side: z.side, w: +z.w.toFixed(2), why: z.why })) : [],
      liquidations: { zones: oiZones.map((z) => ({ p: X(z.p), side: z.side, usd: Math.round(z.usd), why: z.why })), recent: S.fut.liq.slice(-20).map((l) => Object.assign({}, l, { p: X(l.p) })) },
      book: bz ? { mid: X(bz.mid), imbalance: bz.imbalance, bidUsd: Math.round(bz.bidUsd), askUsd: Math.round(bz.askUsd), walls: bz.walls.map((w) => ({ p: X(w.p), side: w.side, usd: Math.round(w.usd), strength: +w.strength.toFixed(1), persist: +w.persist.toFixed(2) })), pulled: bz.pulled.map((w) => Object.assign({}, w, { p: X(w.p), usd: Math.round(w.usd) })) } : null,
      heatmap: hm ? { t: hm.t, z: hm.z, rows: hm.rows, p0: X(hm.k0 * hm.tick), step: hm.tick * r } : null,
      footprint: fp.map((b) => ({ time: b.time, delta: Math.round(b.delta), vol: Math.round(b.vol), poc: X(b.poc), stacked: b.stacked, levels: b.levels.map((L) => [X(L.p), Math.round(L.bid), Math.round(L.ask)]), imb: b.imbalances.map((x) => [X(x.p), x.side]) })),
      tape: { thresholdUsd: Math.round(tp.thresholdUsd || 0), buyPct5m: tp.buyPct5m, largeNet15m: tp.largeNet15m, large: tp.large.slice(-15).map((x) => Object.assign({}, x, { p: X(x.p), usd: Math.round(x.usd) })), series: tp.series, trades6h: tp.n },
      futures: S.fut.sym ? { symbol: S.fut.sym, oi: oi.length ? oi[oi.length - 1] : null, oiChange24h: oi.length > 24 ? (oi[oi.length - 1].oi / oi[oi.length - 25].oi - 1) * 100 : null, regime: oi.length > 2 ? F.oiRegime(lastBar.close - tail[tail.length - 2].close, oi[oi.length - 1].oi - oi[oi.length - 2].oi).text : null, funding: S.fut.funding, longShort: S.fut.ls ? S.fut.ls.slice(-1)[0] : null, liqStream: !!S.fut.ws } : { symbol: null, note: S.fut.error || "Futures-Suche läuft …" },
      options: F.OPTIONS_NOTE, errors: S.errors.slice(-5), atr: X(atrN) };
  }
  const brief = (market, tf) => { const S = M[market + "|" + tf]; if (!S) return null; const lp = [...S.preds.values()].slice(-1)[0]; return { market, tf, p: lp ? lp.p : null, time: lp ? lp.time : null, why: lp ? lp.why : null, live: { n: S.live.n, hitRate: S.live.n ? S.live.hits / S.live.n : null }, pre: S.pre ? { n: S.pre.n, hitRate: S.pre.hitRate } : null, futures: S.fut.sym }; };
  return { tick, ensure, analysis, brief, state: M, save: () => Object.values(M).forEach(save) };
}

module.exports = { create };
