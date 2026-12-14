/*
 * home.js – Startseite „Konto-Übersicht“ (Dashboard): Kontostand mit Kurve, Gewinn/Verlust, Trading-Ziele (Kennzahlen),
 * Trading-Historie. Datenquelle: TOI-Server (/api/overview + /api/trades) – sonst der Browser-Agent (MEGAMIND).
 * Alle Werte stammen aus echten Paper-Trades; ohne Trades zeigt die Seite das ehrlich an.
 */
(function (root) {
  "use strict";
  let A = null, failAt = 0, chart = null, area = null, bars = null, tradesData = null, tradesAt = 0, range = "all", sel = "all", q = "", busy = false;
  const $ = (id) => document.getElementById(id);
  const f2 = (x, d = 2) => (Number.isFinite(x) ? x.toLocaleString("de-DE", { minimumFractionDigits: d, maximumFractionDigits: d }) : "—");
  const sg = (x, d = 2) => (Number.isFinite(x) ? (x > 0 ? "+" : "") + f2(x, d) : "—");
  const DAY = 86400;
  function load() { try { const o = JSON.parse(localStorage.getItem("toi.home") || "{}"); range = o.range || "all"; sel = o.sel || "all"; } catch (e) { /* leer */ } }
  function store() { try { localStorage.setItem("toi.home", JSON.stringify({ range, sel })); } catch (e) { /* leer */ } }

  /** Datenbasis: Server-Bots des aktuellen Bereichs (oder ein einzelner Bot) bzw. Browser-Agent. */
  function dataset() {
    const B = A.bots(), ov = B && B.connected ? B.overview : null, ar = A.area();
    if (ov) {
      const trades = tradesData || { trades: [], bots: ov.bots.map((b) => ({ id: b.id, run: b.run, since: null })) };
      const G = { GOLD: 1, EURUSD: 1 }, inAr = (b) => (ar === "GOLD" ? !!G[b.market] : !G[b.market]); // GOLD-Bereich: Gold- und EUR/USD-Bots (Vorgabe 14.12.); BITCOIN-Bereich: alle übrigen Märkte
      const bots = ov.bots.filter((b) => inAr(b) && (sel === "all" || b.id === sel));
      const ids = new Set(bots.map((b) => b.id));
      const tr = trades.trades.filter((t) => ids.has(t.bot)), cur = new Map(trades.bots.map((b) => [b.id, b.run]));
      return { source: "server", bots, all: ov.bots.filter(inAr), closed: tr.filter((t) => !t.open && t.run === cur.get(t.bot)), hist: tr, open: tr.filter((t) => t.open),
        start: bots.reduce((x, b) => x + b.start, 0), balance: bots.reduce((x, b) => x + b.balance, 0),
        unreal: bots.reduce((x, b) => x + (b.positions || []).reduce((y, p) => y + (Number.isFinite(p.unrealR) ? p.unrealR * p.riskEur : 0), 0), 0),
        openRisk: bots.reduce((x, b) => x + (b.openRiskEur || 0), 0), kill: ov.killSwitch, cycleAge: ov.lastCycle ? Math.floor(Date.now() / 1000) - ov.lastCycle : null };
    }
    const s = A.mmState && A.mmState(); if (!s) return null;
    const c = s.acct.closed.map((t) => Object.assign({ botName: "Browser-Agent", symbol: A.symbol(s.market), open: false, run: 1, margin: t.margin, lev: t.lev }, t));
    const o = s.acct.positions.map((p) => ({ botName: "Browser-Agent", symbol: A.symbol(s.market), open: true, seq: p.seq, dir: p.dir, fillTime: p.fillTime, entry: p.entry, sl: p.sl, target: p.targets.length ? p.targets[p.targets.length - 1].price : null, reason: "offen", margin: p.margin, lev: p.lev, riskEur: p.riskEur }));
    return { source: "browser", bots: [], all: [], closed: c, hist: o.concat(c.slice().reverse()), open: o, start: s.acct.start, balance: s.acct.balance, unreal: 0, openRisk: s.acct.positions.reduce((x, p) => x + p.riskEur, 0), kill: A.killSwitch(), cycleAge: null };
  }

  async function fetchTrades(force) {
    const B = A.bots(); if (!B || !B.connected || busy) return;
    if (!force && Date.now() - tradesAt < 25000) return;
    busy = true;
    try { tradesData = await B.fetchJSON("/api/trades?limit=1500"); tradesAt = Date.now(); } catch (e) { failAt = Date.now(); /* Anzeige zeigt den letzten Stand */ }
    busy = false; render();
  }

  function ensureChart() {
    if (chart || !$("dhEq")) return;
    chart = A.LWC.createChart($("dhEq"), { autoSize: true, layout: { background: { type: "solid", color: "transparent" }, textColor: "rgba(226,232,240,.6)", fontSize: 11 },
      grid: { vertLines: { visible: false }, horzLines: { color: "#12141A" } }, rightPriceScale: { borderVisible: false, scaleMargins: { top: 0.12, bottom: 0.28 } },
      timeScale: { borderVisible: false, timeVisible: true }, crosshair: { mode: A.LWC.CrosshairMode.Magnet }, handleScroll: false, handleScale: false,
      localization: { locale: "de-DE", priceFormatter: (v) => v.toLocaleString("de-DE", { maximumFractionDigits: 0 }) + " €" } });
    area = chart.addAreaSeries({ lineColor: "#7B61FF", lineWidth: 2, topColor: "rgba(123,97,255,.32)", bottomColor: "rgba(123,97,255,0)", priceLineVisible: false, lastValueVisible: true });
    bars = chart.addHistogramSeries({ priceScaleId: "pnl", priceLineVisible: false, lastValueVisible: false });
    chart.priceScale("pnl").applyOptions({ scaleMargins: { top: 0.78, bottom: 0 }, visible: false });
  }

  function render() {
    if (!$("dtAcct") || $("dtAcct").hidden) return;
    const B = A.bots(), d = dataset(), now = Math.floor(Date.now() / 1000), ar = A.area();
    if (!tradesData && B && B.connected && !busy && Date.now() - failAt > 20000) setTimeout(() => fetchTrades(true), 0);
    $("dhDate").textContent = new Date().toLocaleDateString("de-DE", { weekday: "long", day: "numeric", month: "long" });
    // Konto-Auswahl wie „Account 1 · Active“
    const opts = d && d.source === "server" ? [["all", `Alle ${ar === "GOLD" ? "Gold" : "Bitcoin"}-Bots (${d.all.length})`]].concat(d.all.map((b) => [b.id, b.name])) : [["all", "Browser-Agent (MEGAMIND)"]];
    if (!opts.some((o) => o[0] === sel)) sel = "all";
    $("dhAcct").innerHTML = `<span class="dhAv">${ar === "GOLD" ? "Au" : "₿"}</span><div><select id="dhSel" aria-label="Konto">${opts.map(([v, l]) => `<option value="${v}"${v === sel ? " selected" : ""}>${A.esc(l)}</option>`).join("")}</select>` +
      `<div class="dhChips">${d && d.source === "server" ? `<span class="chip on">${d.kill ? "Kill-Switch" : "Aktiv"}</span><span class="chip">Paper</span><span class="chip">${d.cycleAge !== null ? "vor " + A.ago(d.cycleAge) : "—"}</span>` : `<span class="chip">${B && B.configured ? "Server nicht erreichbar" : "Server nicht verbunden"}</span>`}</div></div>`;
    $("dhSel").onchange = (e) => { sel = e.target.value; store(); render(); };
    if (!d) { $("dhBal").textContent = "—"; return; }
    // Kurve: Kontostand nach jedem abgeschlossenen Trade (aktueller Lauf)
    const cl = d.closed.slice().sort((a, b) => a.exitTime - b.exitTime);
    const from = range === "1d" ? now - DAY : range === "1w" ? now - 7 * DAY : range === "1m" ? now - 30 * DAY : 0;
    let eq = d.start; const pts = [], pnl = new Map();
    const since = Math.min(...(d.bots.length ? d.bots.map((b) => (tradesData && tradesData.bots.find((x) => x.id === b.id) || {}).since || now) : [cl.length ? cl[0].fillTime : now]), cl.length ? cl[0].exitTime : now) - 60;
    pts.push({ time: since, value: d.start });
    for (const t of cl) { eq += t.pnlEur; const k = Math.max(t.exitTime, pts[pts.length - 1].time + 1); pts.push({ time: k, value: eq }); pnl.set(k, t.pnlEur); }
    pts.push({ time: Math.max(now, pts[pts.length - 1].time + 1), value: d.balance });
    const vis = pts.filter((p) => p.time >= from);
    const first = vis.length ? vis[0].value : d.start, chg = d.balance - (from ? (pts.filter((p) => p.time < from).pop() || pts[0]).value : d.start);
    $("dhBal").textContent = f2(d.balance) + " €";
    $("dhChg").innerHTML = `<span class="${chg >= 0 ? "ok" : "no"}">${sg(chg)} € (${sg(chg / Math.max(1, d.start) * 100)} %)</span>`;
    document.querySelectorAll("#dhRange [data-r]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.r === range)));
    ensureChart();
    if (area) {
      const shown = vis.length >= 2 ? vis : pts.slice(-2);
      area.setData(shown.map((p) => ({ time: p.time + A.tz(), value: p.value })));
      bars.setData([...pnl.entries()].filter(([k]) => k >= from).map(([k, v]) => ({ time: k + A.tz(), value: Math.abs(v), color: v >= 0 ? "rgba(0,255,102,.55)" : "rgba(255,30,86,.55)" })));
      chart.timeScale().fitContent();
    }
    $("dhEqNote").textContent = cl.length ? `${cl.length} ${cl.length === 1 ? "abgeschlossener Trade" : "abgeschlossene Trades"} seit Kontostart · Balken = Ergebnis je Trade` : "Noch keine abgeschlossenen Trades im aktuellen Lauf – die Kurve startet beim ersten Trade.";
    // Gewinn/Verlust
    const wins = cl.filter((t) => t.pnlEur > 0), losses = cl.filter((t) => t.pnlEur < 0), net = cl.reduce((x, t) => x + t.pnlEur, 0);
    const lossPct = cl.length ? losses.length / cl.length * 100 : 0, winPct = cl.length ? wins.length / cl.length * 100 : 0;
    const peak = pts.reduce((m, p) => Math.max(m, p.value), d.start), ddPct = peak > 0 ? (peak - d.balance) / peak * 100 : 0, riskPct = d.balance > 0 ? d.openRisk / d.balance * 100 : 0;
    const badge = d.kill ? ["bad", "Kill-Switch aktiv"] : ddPct >= 5 || riskPct >= 2 ? ["warn", "Erhöhtes Risiko"] : ["ok", "Niedriges Risiko"];
    const stripes = (n, cls) => Array.from({ length: n }, () => `<i class="${cls}"></i>`).join("");
    const nL = Math.round(lossPct / 100 * 36), nW = Math.round(winPct / 100 * 36);
    $("dhPl").innerHTML = `<div class="plHead"><div><div class="k">Gewinn/Verlust</div><div class="dhMid ${net >= 0 ? "ok" : "no"}">${sg(net)} €</div></div><span class="riskBadge rb-${badge[0]}"><i></i>${badge[1]}</span></div>
      <div class="plBody"><div class="plBars"><div class="plCol"><span>Verlierer</span><b>${f2(lossPct, 1)} %</b><div class="stripes">${stripes(nL, "l")}${stripes(36 - nL - nW, "n")}</div></div><div class="plCol"><span>Gewinner</span><b>${f2(winPct, 1)} %</b><div class="stripes">${stripes(nW, "w")}</div></div></div>
      <dl class="plList"><dt>Kontostand</dt><dd>${f2(d.balance)} €</dd><dt>Equity</dt><dd>${f2(d.balance + d.unreal)} €</dd><dt>Kontogröße</dt><dd>${f2(d.start, 0)} €</dd><dt>Offenes Risiko</dt><dd>${f2(d.openRisk)} € <span class="mu">(${f2(riskPct, 2)} %)</span></dd></dl></div>`;
    // Trading-Ziele (Kennzahlen)
    const today = Math.floor(now / DAY), days = new Set(cl.map((t) => Math.floor(t.exitTime / DAY))), tToday = cl.filter((t) => Math.floor(t.exitTime / DAY) === today).length;
    const gw = wins.reduce((x, t) => x + t.pnlEur, 0), gl = -losses.reduce((x, t) => x + t.pnlEur, 0), avgR = cl.length ? cl.reduce((x, t) => x + t.r, 0) / cl.length : NaN;
    const perDay = Array.from({ length: 7 }, (_, k) => cl.filter((t) => Math.floor(t.exitTime / DAY) === today - 6 + k).length), mx = Math.max(1, ...perDay);
    const mini = `<span class="mini">${perDay.map((v) => `<i style="height:${Math.max(8, v / mx * 100)}%"></i>`).join("")}</span>`;
    const K = [["Trades", cl.length, `+${tToday} heute`, mini], ["Offene Positionen", d.open.length, "", ""], ["Ø R je Trade", sg(avgR), "nach Kosten", ""], ["Trefferquote", cl.length ? f2(winPct, 1) + " %" : "—", "", ""],
      ["Handelstage", days.size, "", ""], ["Profit-Faktor", gl > 0 ? f2(gw / gl) : wins.length ? "∞" : "—", "", ""], ["Ø Gewinner", wins.length ? sg(gw / wins.length) + " €" : "—", "", ""], ["Ø Verlierer", losses.length ? sg(-gl / losses.length) + " €" : "—", "", ""]];
    $("dhKpis").innerHTML = K.map(([k, v, s2, m]) => `<div class="kpi"><div class="k">${k}</div><div class="kv2"><b class="${/Verlierer/.test(k) && losses.length ? "no" : /Gewinner/.test(k) && wins.length ? "ok" : ""}">${v}</b>${s2 ? `<small class="${/heute/.test(s2) && tToday > 0 ? "up" : ""}">${s2}</small>` : ""}${m}</div></div>`).join("");
    // Trading-Historie
    const needle = q.trim().toLowerCase();
    const rows = d.hist.filter((t) => !needle || [t.botName, t.symbol, t.strategy, t.dir === 1 ? "buy long" : "sell short", t.reason].join(" ").toLowerCase().includes(needle)).slice(0, 80);
    $("dhHist").innerHTML = `<thead><tr><th class="l">#</th><th class="l">Bot</th><th class="l">Eröffnet</th><th>Entry</th><th class="l">Geschlossen</th><th>Exit</th><th class="l">Seite</th><th class="l">Symbol</th><th>Einsatz · Hebel</th><th>Stop</th><th>Ziel</th><th>Netto</th></tr></thead><tbody>` +
      (rows.length ? rows.map((t) => `<tr${t.open ? ' class="openRow"' : ""}><td class="l mu">${t.seq}${t.run > 1 ? `<small> L${t.run}</small>` : ""}</td><td class="l">${A.esc(t.botName)}</td><td class="l mu">${A.fmtT(t.fillTime)}</td><td>${A.px(t.entry)}</td><td class="l mu">${t.open ? '<span class="chip on">offen</span>' : A.fmtT(t.exitTime)}</td><td>${t.open ? "—" : A.px(t.exitPrice)}</td>` +
        `<td class="l"><span class="side ${t.dir === 1 ? "buy" : "sell"}">${t.dir === 1 ? "Buy" : "Sell"}</span></td><td class="l mu">${A.esc(t.symbol || "")}</td><td>${t.margin ? f2(t.margin, 0) + " € · " + t.lev + "×" : "—"}</td><td class="mu">${A.px(t.sl)}</td><td class="mu">${A.px(t.target)}</td>` +
        `<td class="${t.open ? "mu" : t.pnlEur >= 0 ? "ok" : "no"}">${t.open ? "läuft" : sg(t.pnlEur) + " €"}</td></tr>`).join("") : `<tr><td class="l" colspan="12">${d.source === "server" ? "Noch keine Trades in diesem Bereich." : "Noch keine Trades – Server verbinden (Bots) oder MEGAMIND starten."}</td></tr>`) + `</tbody>`;
    // Handy: jeder Trade als kleine Karte
    $("dhHistCards").innerHTML = rows.length ? rows.map((t) => `<div class="hc${t.open ? " openRow" : ""}"><div class="hcTop"><span class="side ${t.dir === 1 ? "buy" : "sell"}">${t.dir === 1 ? "Buy" : "Sell"}</span><span class="hcBot">${A.esc(t.botName)}</span>` +
      `<b class="hcRes ${t.open ? "mu" : t.pnlEur >= 0 ? "ok" : "no"}">${t.open ? "läuft" : sg(t.pnlEur) + " €"}</b></div>` +
      `<div class="hcDet"><span>#${t.seq}${t.run > 1 ? " · L" + t.run : ""} · ${A.esc(t.symbol || "")}</span><span>${t.margin ? f2(t.margin, 0) + " € · " + t.lev + "×" : ""}</span>` +
      `<span>${A.fmtT(t.fillTime)} @ ${A.px(t.entry)}</span><span>${t.open ? "offen" : A.fmtT(t.exitTime) + " @ " + A.px(t.exitPrice)}</span>` +
      `<span>Stop ${A.px(t.sl)}</span><span>Ziel ${A.px(t.target)}</span></div></div>`).join("")
      : `<div class="hint">${d.source === "server" ? "Noch keine Trades in diesem Bereich." : "Noch keine Trades – Server verbinden (Bots) oder MEGAMIND starten."}</div>`;
  }

  function init(api) {
    A = api; load();
    $("dhTabs").addEventListener("click", (e) => { const b = e.target.closest("[data-dt]"); if (!b) return; show(b.dataset.dt); });
    $("dhRange").addEventListener("click", (e) => { const b = e.target.closest("[data-r]"); if (!b) return; range = b.dataset.r; store(); render(); });
    $("dhSearch").addEventListener("input", (e) => { q = e.target.value; render(); });
    setInterval(() => { if (A.curView() === "dash") fetchTrades(false); }, 30000);
    return { render: () => { render(); fetchTrades(false); }, refresh: () => fetchTrades(true), show };
  }
  function show(tab) {
    document.querySelectorAll("#dhTabs [data-dt]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.dt === tab)));
    $("dtAcct").hidden = tab !== "acct"; $("dtTrade").hidden = tab !== "trade";
    try { localStorage.setItem("toi.homeTab", tab); } catch (e) { /* leer */ }
    if (tab === "acct") { render(); fetchTrades(false); } else A.renderTradeTab();
  }
  root.TOIHome = { init };
})(typeof self !== "undefined" ? self : this);
