/* eToro-DEMO-Spiegel: Die Papier-Positionen der Bots werden 1:1 als Orders auf dem eToro-Demokonto (virtuelles Geld)
 * eröffnet und geschlossen. Die Bot-Logik (Einstieg, Stop, R-Stufen, Ziel, Tagesende) bleibt im Paper-System;
 * eToro führt nur aus.
 *
 * Sicherheit:
 *  · Schreibende Aufrufe gehen nur an …/demo/… (server/etoro.js wirft bei jedem anderen Pfad, bevor gesendet wird).
 *  · Vor jeder Eröffnung muss bestätigt sein, dass der Schlüssel KEINEN Echtgeld-Zugriff hat
 *    (GET /trading/info/portfolio → 401/403). Antwortet das Echtgeld-Portfolio, sind alle Orders gesperrt.
 *  · Nur Gold (eToro-Instrument der Gold-Bots), nur Positionen, die nach dem Einschalten eröffnet wurden und frisch sind.
 *  · Kein Eröffnen bei zu großem Spread (Markt zu/Wochenende) oder Kill-Switch. Schließen ist immer erlaubt.
 *  · Fremde Positionen auf dem Demokonto werden nie angefasst – nur die, die dieser Spiegel eröffnet hat.
 *  · Fällt der Kontowert (Guthaben + investiert + offener G/V) unter killBelow (Vorgabe 50.000 $), lösen alle Bots den
 *    Kill-Switch aus, offene Positionen werden geschlossen und eine Auswertung (report) gespeichert.
 *  · Höchstens 15 schreibende Aufrufe je Minute (eToro-Grenze 20/60 s).
 */
"use strict";
const ET = require("./etoro.js");

const OPEN = "/api/v1/trading/execution/demo/market-open-orders/by-amount";
const closePath = (pid) => `/api/v1/trading/execution/demo/market-close-orders/positions/${encodeURIComponent(pid)}`;
const cancelPath = (oid) => `/api/v1/trading/execution/demo/market-open-orders/${encodeURIComponent(oid)}`;
const DEMO_PF = "/api/v1/trading/info/demo/pnl", REAL_PF = "/api/v1/trading/info/portfolio";
const HISTORY = (d) => `/api/v1/trading/info/trade/demo/history?minDate=${d}`;
const RATES = (id) => `/api/v1/market-data/instruments/rates?instrumentIds=${id}`;

function create(opts) {
  const o = Object.assign({ killBelow: 50000, maxSpread: 1.5, freshS: 120, recheckRealS: 6 * 3600, maxWritesPerMin: 15, pendingTimeoutS: 600 }, opts || {});
  const st = Object.assign({ enabledAt: null, map: {}, log: [], realAccess: null, realCheckedAt: 0, credit: null, lastSync: null, lastError: null, spread: null, equity: null, startEquity: null, report: null }, o.state || {});
  let writes = [];
  const note = (now, msg, level) => { st.log.push({ t: now, msg, level: level || "info" }); st.log = st.log.slice(-60); if (o.log) o.log("eToro-Demo: " + msg); };
  const canWrite = (now) => { writes = writes.filter((t) => now - t < 60); return writes.length < o.maxWritesPerMin; };
  const wrote = (now) => writes.push(now);
  const idOf = (j, re) => { if (!j || typeof j !== "object") return null; for (const k of Object.keys(j)) { const v = j[k]; if (re.test(k) && (typeof v === "number" || typeof v === "string") && String(v) !== "0") return String(v); } for (const k of Object.keys(j)) { const v = j[k]; if (v && typeof v === "object") { const r = idOf(v, re); if (r) return r; } } return null; };

  async function checkReal(now, f) {
    if (st.realAccess === false && now - st.realCheckedAt < o.recheckRealS) return;
    try { await ET.request("GET", REAL_PF, undefined, f); st.realAccess = true; note(now, "Schlüssel hat Echtgeld-Zugriff – Demo-Orders GESPERRT. Bitte einen Schlüssel nur für Demo/Virtuell anlegen.", "bad"); }
    catch (e) { if (e.status === 401 || e.status === 403) { if (st.realAccess !== false) note(now, "Schlüssel geprüft: nur Demo (Echtgeld-Konto verweigert)", "ok"); st.realAccess = false; } else throw e; }
    st.realCheckedAt = now;
  }

  /** papers: [{ id, bot, botName, seq, dir, entry, sl, tp, fillTime, stakeEur, lev, fx }] = alle offenen Papier-Positionen der Gold-Bots. */
  async function sync({ now, enabled, killSwitch, instrumentId, papers, onKill, paperStats, fetchImpl: f }) {
    if (!ET.enabled() || !instrumentId) return st;
    const hasOpen = Object.values(st.map).some((m) => m.state === "pending" || m.state === "open" || m.state === "closing");
    if (!enabled && !hasOpen) return st;
    if (enabled && !st.enabledAt) { st.enabledAt = now; note(now, "eingeschaltet – neue Bot-Positionen werden auf dem Demokonto ausgeführt", "ok"); }
    if (!enabled && st.enabledAt) { st.enabledAt = null; note(now, "ausgeschaltet – keine neuen Orders, offene werden mit den Bots geschlossen", "warn"); }
    try {
      await checkReal(now, f);
      const pf = await ET.request("GET", DEMO_PF, undefined, f), cp = (pf && pf.clientPortfolio) || pf || {};
      st.credit = Number.isFinite(+cp.credit) ? +cp.credit : st.credit;
      const pos = (cp.positions || []).map(ET.lc), pend = (cp.ordersForOpen || []).map(ET.lc);
      // Kontowert = verfügbares Guthaben + investierte Beträge + offener Gewinn/Verlust (eToro-Demo, USD)
      const invested = pos.reduce((a, p) => a + (+p.amount || 0), 0), upnl = Number.isFinite(+cp.unrealizedpnl) ? +cp.unrealizedpnl : Number.isFinite(+cp.unrealizedPnL) ? +cp.unrealizedPnL : 0;
      if (Number.isFinite(st.credit)) { st.equity = Math.round((st.credit + invested + upnl) * 100) / 100; if (st.startEquity === null) st.startEquity = st.equity; }
      if (o.killBelow > 0 && st.realAccess === false && Number.isFinite(st.equity) && st.equity < o.killBelow && !killSwitch) {
        note(now, `Demokonto ${st.equity.toFixed(2)} $ unter ${o.killBelow} $ – KILL-SWITCH für alle Bots, Positionen werden geschlossen`, "bad");
        st.report = await report(now, f, paperStats);
        if (onKill) onKill(st.report);
      }
      const byOrder = new Map(pos.map((p) => [String(p.orderid), p])), byPid = new Map(pos.map((p) => [String(p.positionid), p]));
      const pendIds = new Set(pend.map((x) => String(x.orderid)));
      // 1. Zuordnung Order → Position, von eToro geschlossene erkennen
      for (const [pid, m] of Object.entries(st.map)) {
        if ((m.state === "pending" || m.state === "open" || m.state === "closing") && !m.positionId && m.orderId && byOrder.has(m.orderId)) {
          const p = byOrder.get(m.orderId); m.positionId = String(p.positionid); m.openRate = +p.openrate || null; m.units = +p.units || null;
          if (m.state === "pending") m.state = "open";
          note(now, `${m.botName} #${m.seq}: Demo-Position ${m.positionId} eröffnet @ ${m.openRate}`, "ok");
        }
        if ((m.state === "open" || m.state === "closing") && m.positionId && !byPid.has(m.positionId)) {
          m.state = "closed"; m.closedAt = now; m.closeReason = m.closeReason || "bei eToro geschlossen (Stop/Ziel auf dem Demokonto)";
          note(now, `${m.botName} #${m.seq}: Demo-Position ${m.positionId} geschlossen – ${m.closeReason}`, "info");
        }
        if (m.state === "pending" && !m.positionId && now - m.t > o.pendingTimeoutS && !(m.orderId && pendIds.has(m.orderId))) {
          m.state = "failed"; m.error = "Order nach 10 min nicht ausgeführt"; note(now, `${m.botName} #${m.seq}: ${m.error}`, "warn");
        }
      }
      const live = new Set(papers.map((p) => p.id));
      // 2. Schließen: Bot-Position zu → Demo-Position schließen (immer erlaubt, auch ausgeschaltet/Kill-Switch)
      for (const [pid, m] of Object.entries(st.map)) {
        if (live.has(pid) || !(m.state === "open" || m.state === "pending")) continue;
        if (!canWrite(now)) break;
        try {
          if (m.positionId) { wrote(now); await ET.request("POST", closePath(m.positionId), { InstrumentId: m.instrumentId || instrumentId, UnitsToDeduct: null }, f); m.state = "closing"; m.closeReason = "Bot hat geschlossen"; note(now, `${m.botName} #${m.seq}: Schließen gesendet (Demo-Position ${m.positionId})`, "info"); }
          else if (m.orderId && pendIds.has(m.orderId)) { wrote(now); await ET.request("DELETE", cancelPath(m.orderId), undefined, f); m.state = "cancelled"; note(now, `${m.botName} #${m.seq}: offene Order ${m.orderId} storniert`, "info"); }
          else if (now - m.t > o.pendingTimeoutS) { m.state = "failed"; m.error = "keine Position zur Order gefunden"; }
        } catch (e) {
          if (e.status === 404) { m.state = "closed"; m.closeReason = "bei eToro nicht mehr offen"; }
          else { m.error = String(e.message || e).slice(0, 300); note(now, `${m.botName} #${m.seq}: Schließen fehlgeschlagen – ${m.error}`, "bad"); }
        }
      }
      // 3. Eröffnen: neue Bot-Positionen
      if (enabled) {
        const rates = {};
        for (const p of papers) {
          if (st.map[p.id]) continue;
          const skip = (why) => { st.map[p.id] = { state: "skipped", bot: p.bot, botName: p.botName, seq: p.seq, dir: p.dir, t: now, error: why }; note(now, `${p.botName} #${p.seq}: nicht auf Demo ausgeführt – ${why}`, "warn"); };
          if (p.fillTime < st.enabledAt) { st.map[p.id] = { state: "before", bot: p.bot, botName: p.botName, seq: p.seq, t: now }; continue; }
          if (now - p.fillTime > o.freshS) { skip(`Signal älter als ${o.freshS} s`); continue; }
          if (st.realAccess !== false) { skip("Echtgeld-Prüfung des Schlüssels nicht bestanden"); continue; }
          if (killSwitch) { skip("Kill-Switch aktiv"); continue; }
          const iid = p.instrumentId || instrumentId;
          if (!iid) { skip("eToro-Instrument unbekannt"); continue; }
          if (!canWrite(now)) break;
          if (!rates[iid]) { const r = await ET.request("GET", RATES(iid), undefined, f); rates[iid] = ET.lc(((r && r.rates) || [])[0] || {}); }
          const rt = rates[iid], spread = +rt.ask - +rt.bid, spreadPct = spread / +rt.bid * 100;
          if (iid === instrumentId) st.spread = spread;
          // Gold: absolute Grenze (USD je Unze); andere Märkte: Grenze in % vom Kurs (bots.json markets.*.maxSpreadPct)
          const tooWide = Number.isFinite(p.maxSpreadPct) ? !(spreadPct >= 0) || spreadPct > p.maxSpreadPct : !(spread >= 0) || spread > o.maxSpread;
          if (tooWide) { skip(`Spread ${Number.isFinite(spread) ? spread.toFixed(4) : "?"}${Number.isFinite(spreadPct) ? ` (${spreadPct.toFixed(3)} %)` : ""} zu groß (Markt zu oder zu teuer)`); continue; }
          const amount = Math.round(p.stakeEur * p.fx * 100) / 100;
          const body = { InstrumentID: iid, IsBuy: p.dir === 1, Leverage: p.lev, Amount: amount, IsTslEnabled: false };
          const dp = +rt.bid < 20 ? 5 : 2; // Forex mit 5 Nachkommastellen
          if (Number.isFinite(p.sl)) body.StopLossRate = +p.sl.toFixed(dp);
          if (Number.isFinite(p.tp)) body.TakeProfitRate = +p.tp.toFixed(dp); else body.IsNoTakeProfit = true;
          const m = st.map[p.id] = { state: "pending", instrumentId: iid, market: p.market || null, bot: p.bot, botName: p.botName, seq: p.seq, dir: p.dir, amount, lev: p.lev, sl: body.StopLossRate, tp: body.TakeProfitRate, paperEntry: p.entry, t: now, orderId: null, positionId: null };
          try {
            wrote(now); const r = await ET.request("POST", OPEN, body, f);
            m.orderId = idOf(r, /^orderid$/i); m.positionId = idOf(r, /^positionid$/i); if (m.positionId) m.state = "open";
            note(now, `${p.botName} #${p.seq}: ${p.dir === 1 ? "Long" : "Short"} ${amount} USD × ${p.lev} gesendet · Stop ${body.StopLossRate} · Ziel ${body.TakeProfitRate ?? "–"}${m.orderId ? " · Order " + m.orderId : ""}`, "ok");
          } catch (e) { m.state = "failed"; m.error = String(e.message || e).slice(0, 300); note(now, `${p.botName} #${p.seq}: Order abgelehnt – ${m.error}`, "bad"); }
        }
      }
      // alte abgeschlossene Einträge aufräumen (Verlauf bleibt im Log)
      const keep = Object.entries(st.map).filter(([, m]) => ["pending", "open", "closing"].includes(m.state) || now - m.t < 7 * 86400);
      st.map = Object.fromEntries(keep.slice(-300));
      st.lastSync = now; st.lastError = null;
    } catch (e) { st.lastError = String(e.message || e).slice(0, 300); }
    return st;
  }

  /** Auswertung beim Kill: Demo-Ergebnis je Bot (eToro-Historie der gespiegelten Positionen) + Paper-Ergebnis der Bots. */
  async function report(now, f, paperStats) {
    const rep = { at: now, reason: `Demokonto unter ${o.killBelow} $`, equity: st.equity, startEquity: st.startEquity, change: st.startEquity !== null ? Math.round((st.equity - st.startEquity) * 100) / 100 : null, bots: {}, demoTrades: 0, demoNet: 0, otherNet: 0, error: null };
    const own = new Map(Object.values(st.map).filter((m) => m.positionId).map((m) => [String(m.positionId), m]));
    try {
      const since = new Date(((st.enabledAt || now) - 86400) * 1000).toISOString().slice(0, 10);
      const h = await ET.request("GET", HISTORY(since), undefined, f), rows = (Array.isArray(h) ? h : ET.findArray(h, (x) => "positionId" in x || "positionID" in x) || []).map(ET.lc);
      for (const t of rows) {
        const m = own.get(String(t.positionid)), net = +t.netprofit || 0;
        if (!m) { rep.otherNet += net; continue; }
        const b = rep.bots[m.bot] = rep.bots[m.bot] || { name: m.botName, demoTrades: 0, demoWins: 0, demoNet: 0 };
        b.demoTrades++; if (net > 0) b.demoWins++; b.demoNet = Math.round((b.demoNet + net) * 100) / 100; rep.demoTrades++; rep.demoNet += net;
      }
    } catch (e) { rep.error = "Demo-Historie: " + String(e.message || e).slice(0, 200); }
    rep.demoNet = Math.round(rep.demoNet * 100) / 100; rep.otherNet = Math.round(rep.otherNet * 100) / 100;
    for (const p of (paperStats ? paperStats() : [])) { const b = rep.bots[p.id] = rep.bots[p.id] || { name: p.name, demoTrades: 0, demoWins: 0, demoNet: 0 }; Object.assign(b, { strategy: p.strategy, paperTrades: p.trades, paperWins: p.wins, paperPnlEur: p.pnl }); }
    rep.ranking = Object.entries(rep.bots).map(([id, b]) => ({ id, name: b.name, net: b.demoNet, trades: b.demoTrades })).sort((a, b) => a.net - b.net);
    note(now, `Auswertung: ${rep.demoTrades} Demo-Trades, netto ${rep.demoNet.toFixed(2)} $${rep.ranking.length ? ` · schwächster Bot ${rep.ranking[0].name} (${rep.ranking[0].net.toFixed(2)} $)` : ""}`, "warn");
    return rep;
  }

  function summary() {
    const ms = Object.entries(st.map);
    return { killBelow: o.killBelow, equity: st.equity, startEquity: st.startEquity, report: st.report, enabledAt: st.enabledAt, realAccess: st.realAccess, credit: st.credit, spread: st.spread, lastSync: st.lastSync, lastError: st.lastError,
      open: ms.filter(([, m]) => ["pending", "open", "closing"].includes(m.state)).map(([id, m]) => Object.assign({ paperId: id }, m)),
      recent: ms.filter(([, m]) => !["pending", "open", "closing", "before"].includes(m.state)).slice(-20).map(([id, m]) => Object.assign({ paperId: id }, m)),
      log: st.log.slice(-30) };
  }
  return { sync, summary, state: st };
}

module.exports = { HISTORY, create, OPEN, closePath, cancelPath };
