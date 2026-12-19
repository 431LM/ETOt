/*
 * bots-ui.js – Bot-Verwaltung in der bestehenden TOI-Seite: liest die API des TOI-Servers (server/worker.js),
 * zeigt bis zu 10 Bots (je eigenes 1.000-€-Paper-Konto) nach Marktart gruppiert (Gold, Forex, Rohstoffe, Indizes, Aktien) und steuert sie mit dem Token.
 * Server-Adresse und Token liegen NUR im Browser (localStorage) – nie im Repository.
 */
(function (root) {
  "use strict";
  const KEY = "toi.server.v1";
  let A = null, cfg = { url: "", token: "" }, ov = null, err = null, timer = null, sel = null, detail = null;
  let tc = null, tcKey = "", tcSel = 0; // Trade-Chart in der Bot-Ansicht
  const $ = (id) => document.getElementById(id);
  const sg = (x, d = 2) => (Number.isFinite(x) ? (x > 0 ? "+" : "") + x.toFixed(d).replace(".", ",") : "—");
  const f2 = (x, d = 2) => (Number.isFinite(x) ? x.toFixed(d).replace(".", ",") : "—");
  const tm = (t) => (t ? new Date(t * 1000).toLocaleString("de-DE", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }) : "—");
  const RANK = ["DATA ERROR", "PAPER TRADE ACTIVE", "MONITORING", "SETUP", "LEARNING", "PATTERN DETECTED", "ANALYZING", "SCANNING", "RISK BLOCKED", "MARKET CLOSED", "IDLE"];

  function load() { try { cfg = Object.assign(cfg, JSON.parse(localStorage.getItem(KEY) || "{}")); } catch (e) { /* leer */ } if (!cfg.url) cfg.url = (typeof location !== "undefined" && /(^|\.)github\.io$/.test(location.hostname) ? "https://167-172-98-150.sslip.io" : ""); } // veröffentlichte Website: eigener Server vorverbunden
  function store() { try { localStorage.setItem(KEY, JSON.stringify(cfg)); } catch (e) { A.toast("Speichern im Browser nicht möglich"); } }
  const base = () => cfg.url.replace(/\/+$/, "");
  /** eToro-Demokonto (virtuelles Geld): Status, Guthaben, gespiegelte Positionen, letzte Meldung. */
  function demoLine(dm) {
    const st = dm.realAccess === true ? '<b class="no">gesperrt: Schlüssel hat Echtgeld-Zugriff</b>' : dm.realAccess === false ? (dm.on ? '<b class="ok">aktiv</b>' : "aus") : "Prüfung läuft";
    const last = (dm.log || [])[dm.log.length - 1];
    const open = (dm.open || []).map((m) => `${A.esc(m.botName)} #${m.seq} ${m.dir === 1 ? "Long" : "Short"}${m.positionId ? " (Pos. " + A.esc(m.positionId) + ")" : " (Order läuft)"}`).join(", ");
    return `<br>eToro-Demokonto: ${st}${Number.isFinite(dm.credit) ? ` · Guthaben ${A.esc(dm.credit.toLocaleString("de-DE", { minimumFractionDigits: 2, maximumFractionDigits: 2 }))} $` : ""}${Number.isFinite(dm.spread) ? ` · Spread ${dm.spread.toFixed(2)}` : ""} · offen ${(dm.open || []).length}${open ? ": " + open : ""}${dm.lastError ? ` · <span class="no">${A.esc(dm.lastError)}</span>` : ""}${last ? `<br><small>${A.esc(last.msg)}</small>` : ""}${Number.isFinite(dm.equity) ? `<br>Kontowert ${f$(dm.equity)} $ · Kill-Grenze ${f$(dm.killBelow)} $${Number.isFinite(dm.startEquity) ? ` · seit Start ${f$(dm.equity - dm.startEquity, true)} $` : ""}` : ""}${dm.report ? reportBox(dm.report) : ""}`;
  }
  const f$ = (v, sign) => (sign && v > 0 ? "+" : "") + (+v).toLocaleString("de-DE", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  /** Auswertung nach dem Kill-Switch (Demokonto unter der Grenze): Ergebnis je Bot, Demo (USD) und Paper (€). */
  function reportBox(r) {
    const rows = Object.entries(r.bots || {}).sort((a, b) => (a[1].demoNet || 0) - (b[1].demoNet || 0)).map(([, b]) => `<tr><td>${A.esc(b.name)}</td><td>${A.esc(b.strategy || "")}</td><td>${b.demoTrades} · ${b.demoTrades ? Math.round(100 * b.demoWins / b.demoTrades) : 0} %</td><td class="${b.demoNet < 0 ? "no" : "ok"}">${f$(b.demoNet, true)} $</td><td>${b.paperTrades ?? "–"}</td><td>${Number.isFinite(b.paperPnlEur) ? f$(b.paperPnlEur, true) + " €" : "–"}</td></tr>`).join("");
    return `<div style="margin-top:8px;padding:8px;border:1px solid rgba(255,30,86,.5);border-radius:10px"><b class="no">Auswertung – ${A.esc(r.reason)}</b> (${A.esc(new Date(r.at * 1000).toLocaleString("de-DE"))})<br>Kontowert ${f$(r.equity)} $${Number.isFinite(r.startEquity) ? ` · Start ${f$(r.startEquity)} $ · Veränderung ${f$(r.change, true)} $` : ""} · ${r.demoTrades} Demo-Trades der Bots, netto ${f$(r.demoNet, true)} $${r.otherNet ? ` · andere Positionen ${f$(r.otherNet, true)} $` : ""}${r.error ? ` · ${A.esc(r.error)}` : ""}
      <div style="overflow-x:auto"><table style="width:100%;font-size:12px"><tr><th align="left">Bot</th><th align="left">Strategie</th><th align="left">Demo-Trades · Treffer</th><th align="left">Demo netto</th><th align="left">Paper-Trades</th><th align="left">Paper G/V</th></tr>${rows}</table></div>
      Alle Bots sind gestoppt. Weiter geht es erst, wenn du den Kill-Switch löst. Liegt das Demokonto dann noch unter der Grenze, greift er sofort wieder.</div>`;
  }
  async function api(path, opt) {
    const r = await fetch(base() + path, Object.assign({ cache: "no-store" }, opt || {}));
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(j.error || "HTTP " + r.status);
    return j;
  }
  let scan = null; // Ausbruch-Scanner Aktien (Server, alle 15 min)
  function scannerCard() {
    const S = scan, E = S && S.evidence;
    let h = `<div class="botCard" style="cursor:default" id="scanCard"><div class="hd"><b>Ausbruch-Scanner Aktien (5× Hebel)</b><span class="bt">SCAN</span></div><div class="mu" style="font-size:11.5px">${S && S.rows ? S.rows.length : 34} US-Aktien bei eToro · 1h-Kerzen · Regel wie die Bots: Schluss über dem 20-Kerzen-Hoch, nur Long, 3R-Ziel netto, Einstieg nur 10–15 Uhr New York · <b>handelt nicht</b> · eToro erlaubt bei Aktien höchstens 5× Hebel</div>`;
    if (!S || !S.rows || !S.rows.length) return h + `<div class="hint">${S && S.note ? A.esc(S.note) : "erster Scan ca. 1 Minute nach Serverstart, danach alle 15 Minuten"}</div></div>`;
    if (E) h += `<div class="${E.qualified ? "ok" : "no"}" style="font-size:12px;margin:6px 0">Beleg der Regel (alle Aktien zusammen, Backtest nach Kosten): ${E.n} Trades · Ø ${sg(E.meanR, 2)} R · t ${f2(E.t, 1)} · Trefferquote ${f2(E.winRate * 100, 0)} % · ×2 Kosten ${E.x2 == null ? "—" : sg(E.x2, 2)} R → ${E.qualified ? "qualifiziert" : "<b>NICHT qualifiziert</b> – Ausbrüche sind hier kein Kaufsignal"}</div><div class="mu" style="font-size:11px">${E.checks.map((c) => `${c.ok ? "✓" : "✗"} ${A.esc(c.k)}`).join(" · ")}</div>`;
    const hits = S.rows.filter((r) => r.hit);
    h += `<div style="font-size:12.5px;margin:6px 0"><b>${hits.length ? `Ausbruch jetzt: ${hits.map((r) => A.esc(r.sym)).join(", ")}` : "kein Ausbruch in der letzten abgeschlossenen Stunde"}</b></div>`;
    h += `<div style="overflow-x:auto"><table class="mmT" style="white-space:nowrap"><tr><th>Aktie</th><th>Kurs</th><th>zum 20er-Hoch</th><th>Tag</th><th>ATR 1h</th><th>Signal</th><th>Stop / Ziel bei 100 € × 5</th></tr>${S.rows.map((r) => `<tr${r.hit ? ' class="ok"' : ""}><td>${A.esc(r.sym)}</td><td>${f2(r.close, 2)}</td><td class="${r.abovePct > 0 ? "ok" : ""}">${r.abovePct == null ? "—" : sg(r.abovePct, 2) + " %"}</td><td class="${r.dayPct > 0 ? "ok" : r.dayPct < 0 ? "no" : ""}">${r.dayPct == null ? "—" : sg(r.dayPct, 2) + " %"}</td><td>${r.atrPct == null ? "—" : f2(r.atrPct, 2) + " %"}</td><td>${r.signal ? A.esc(r.signal) : "—"}</td><td>${r.eurAtStop != null ? `${f$(r.eurAtStop, true)} € / ${r.eurAtTarget == null ? "—" : f$(r.eurAtTarget, true) + " €"}` : "—"}</td></tr>`).join("")}</table></div>`;
    return h + `<div class="mu" style="font-size:11px">Scan ${A.esc(new Date(S.at * 1000).toISOString().slice(0, 16).replace("T", " "))} UTC · Stop/Ziel ohne Kosten und ohne Kurslücken · ein Treffer ist ein Signal, keine Gewinnwahrscheinlichkeit</div></div>`;
  }
  async function refresh() {
    if (!cfg.url) { ov = null; render(); return; }
    try { ov = await api("/api/overview"); err = null; } catch (e) { err = String(e.message || e); }
    if (ov && ov.scanner && (!scan || scan.at !== ov.scanner.at)) { try { scan = await api("/api/scanner"); } catch (e) { /* nächster Versuch */ } }
    render(); if (sel && !$("botDetail").hidden) openDetail(sel, true);
    A.serverChanged && A.serverChanged();
  }
  async function control(body) {
    if (!cfg.token) { A.toast("Steuer-Token fehlt (Server-Verbindung)"); return; }
    try { await api("/api/control", { method: "POST", headers: { "Content-Type": "application/json", Authorization: "Bearer " + cfg.token }, body: JSON.stringify(body) }); A.toast("Server: " + body.cmd + " ausgeführt"); refresh(); }
    catch (e) { A.toast("Server lehnt ab: " + e.message); }
  }

  /** Zusammengefasster Roboter-Zustand aller Bots (für MEGAMIND). */
  function aggregate() {
    if (!ov || err) return null;
    const st = ov.bots.map((b) => (b.mode === "STOPPED" ? "IDLE" : b.robot)); st.sort((a, b) => RANK.indexOf(a) - RANK.indexOf(b));
    return { state: st[0] || "IDLE", bots: ov.bots, micro: ov.micro || [], swing: ov.swing || [], open: ov.bots.filter((b) => b.pos).length + (ov.micro || []).filter((m) => m.position).length, killSwitch: ov.killSwitch, ageS: ov.lastCycle ? Math.floor(Date.now() / 1000) - ov.lastCycle : null };
  }

  function spark(curve, up) {
    const c = (curve || []).filter((x) => x.t);
    if (c.length < 2) return '<div class="mu" style="font-size:11px;height:40px;display:grid;place-items:center">Kontoverlauf erscheint ab dem ersten Trade</div>';
    const vs = c.map((x) => x.v), lo = Math.min(...vs), hi = Math.max(...vs), W = 300, H = 40;
    const pts = c.map((x, k) => `${(k / (c.length - 1) * W).toFixed(1)},${(H - 3 - (x.v - lo) / Math.max(1e-9, hi - lo) * (H - 6)).toFixed(1)}`).join(" ");
    return `<svg class="bspark" viewBox="0 0 ${W} ${H}" preserveAspectRatio="none"><polyline points="${pts}" fill="none" stroke="${up ? "var(--buy)" : "var(--sell)"}" stroke-width="2"/></svg>`;
  }
  // Gruppen nach Marktart (Markt-ID → Gruppe); unbekannte Märkte landen unter „Weitere“
  const GROUPS = [["gold", "Gold"], ["forex", "Forex"], ["rohstoff", "Rohstoffe"], ["index", "Indizes"], ["aktie", "Aktien"], ["krypto", "Krypto"], ["andere", "Weitere"]];
  const KIND = { GOLD: "gold", XAUT: "gold", EURUSD: "forex", GBPUSD: "forex", USDJPY: "forex", OIL: "rohstoff", SILVER: "rohstoff", NATGAS: "rohstoff", NSDQ100: "index", SPX500: "index", GER40: "index", NVDA: "aktie", TSLA: "aktie", AAPL: "aktie", BTC: "krypto", ETH: "krypto" };
  const groupOf = (b) => KIND[b.market] || "andere";
  /** Übersichtstabelle je Gruppe: Bot, Markt, Einsatz × Hebel, Strategie, Status, Trades, G/V. */
  function groupTable(title, gb) {
    const pnl = gb.reduce((a, b) => a + (b.balance - b.start), 0), open = gb.reduce((a, b) => a + (b.positions ? b.positions.length : b.pos ? 1 : 0), 0);
    const st = (b) => { const r = ((b.decision || {}).reasons || [])[0] || ""; return b.mode !== "RUNNING" ? b.mode : /Wartet auf Beleg/.test(r) ? "wartet auf Beleg" : /Tagesende|keine Daten|NO DATA/i.test(r) ? "Markt zu / Tagesende" : (b.positions && b.positions.length) || b.pos ? "in Position" : "sucht Einstieg"; };
    return `<div class="card" style="grid-column:1/-1;padding:10px 12px"><div style="display:flex;justify-content:space-between;align-items:baseline;gap:8px;flex-wrap:wrap"><h3 style="margin:0">${A.esc(title)} <span class="mu" style="font-size:12px;font-weight:500">${gb.length} Bot${gb.length === 1 ? "" : "s"}</span></h3><span class="mu" style="font-size:12px">offen ${open} · G/V <b class="${pnl >= 0 ? "ok" : "no"}">${A.eur(pnl, true)}</b></span></div>
      <div style="overflow-x:auto"><table class="mmT" style="width:100%"><tr><th>Bot</th><th>Markt</th><th>Einsatz × Hebel</th><th>Strategie</th><th>Status</th><th>Trades</th><th>G/V</th></tr>${gb.map((b) => `<tr><td>${A.esc(b.name)}</td><td>${A.esc(b.instrument || b.market)}</td><td>${b.stake ? `${A.esc(String(b.stake.eur))} € × ${b.stake.levMin === b.stake.levMax ? b.stake.levMax : b.stake.levMin + "–" + b.stake.levMax}` : "—"}</td><td>${A.esc(b.strategyName || b.strategy || "")}</td><td>${A.esc(st(b))}</td><td>${b.trades}</td><td class="${b.balance >= b.start ? "ok" : "no"}">${A.eur(b.balance - b.start, true)}</td></tr>`).join("")}</table></div></div>`;
  }
  function card(b) {
    const w = b.w || {}, ratio = b.losses ? b.wins / b.losses : b.wins ? Infinity : NaN, robot = b.mode === "PAUSED" ? "PAUSED" : b.mode === "STOPPED" ? "IDLE" : b.robot;
    const plist = b.positions || (b.pos ? [b.pos] : []);
    const pos = plist.map((q) => `<div class="bpos"><b class="${q.dir === 1 ? "ok" : "no"}">${q.dir === 1 ? "LONG" : "SHORT"}</b> #${q.seq} · Entry ${A.px(q.entry)} · SL ${A.px(q.sl)} · TP ${q.targets.map((x) => A.px(x)).join(" / ") || "Regel"} · ${q.lev ? `Einsatz ${A.eur(q.margin)} · ${q.lev}× · ` : ""}max. Verlust ${A.eur(q.riskEur)} · <span class="${q.unrealR >= 0 ? "ok" : "no"}">${sg(q.unrealR)} R</span></div>`).join("");
    return `<div class="botCard ${b.market === "BTC" ? "btc" : ""}" data-bot="${b.id}"><div class="hd"><b>${A.esc(b.name)}</b><span class="bt bt-${robot.replace(/ /g, "_")}">${robot}</span></div>
      <div class="mu" style="font-size:11.5px">${A.esc(b.instrument)} · ${A.TF_LABEL[b.tf]} · ${A.esc(b.strategyName || b.strategy)} v${A.esc(b.version || "")} · Risiko ${f2(b.riskPct, 1)} %</div>
      ${b.data && b.data.status && b.data.status !== "LIVE" && b.data.reasons && b.data.reasons[0] ? `<div class="no" style="font-size:11.5px">Daten: ${A.esc(b.data.reasons[0])}</div>` : ""}
      ${spark(b.curve, b.pnl >= 0)}
      <div class="bkv"><div><span>Konto</span><b>${A.eur(b.balance)}</b></div><div><span>G/V</span><b class="${b.pnl >= 0 ? "ok" : "no"}">${sg(b.pnlPct, 1)} %</b></div><div><span>Trades G:V</span><b>${b.wins}:${b.losses}</b></div><div><span>Ø R</span><b>${sg(w.mean)}</b></div></div>
      <div class="mu" style="font-size:11px">${b.book === "ALWAYS" ? "Dauerbetrieb · " : "nur mit Evidenz · "}Lauf ${b.run || 1}${b.escLevel ? " · nach 1. Scheitern neu gestartet" : ""}${b.killed ? ' · <b class="no">gestoppt: alle Strategien gescheitert</b>' : ""}${(b.runs || []).length ? ` · Gesamt seit Start <b class="${b.totalPnl >= 0 ? "ok" : "no"}">${A.eur(b.totalPnl, true)}</b>` : ""}</div>
      ${pos}<div class="why">${b.evidenceState === "EXCLUDED" ? "⛔ " + A.esc(b.evidenceReason || "") : A.esc((b.decision && b.decision.reasons[0]) || (b.evidenceState ? "Strategie " + b.evidenceState : "—"))}</div>
      <div class="bctl" onclick="event.stopPropagation()"><button class="btn" data-c="${b.mode === "RUNNING" ? "PAUSE" : b.mode === "PAUSED" ? "RESUME" : "START"}">${b.mode === "RUNNING" ? "❚❚ Pause" : "▶ Start"}</button><button class="btn" data-c="STOP">■ Stop</button>
        ${b.stake ? `<span class="mu" style="font-size:11.5px;align-self:center">Einsatz ≤ ${A.eur(b.stake.eur)} · Hebel ${b.stake.levMin}–${b.stake.levMax}× · Verlust am Stop ≤ 90 % des Einsatzes</span>` : `<select data-risk aria-label="Risiko je Trade">${[1, 2, 3].map((r) => `<option value="${r}"${Math.round(b.riskPct) === r ? " selected" : ""}>Risiko ${r} % · SL ${Math.round(b.balance * r / 100)} € · TP ≥ ${Math.round(3 * b.balance * r / 100)} €</option>`).join("")}</select>`}</div>
      <div class="mu" style="font-size:10.5px">Quote Gewinner:Verlierer ${Number.isFinite(ratio) ? (ratio === Infinity ? "∞" : f2(ratio, 1)) + " : 1" : "—"} (Forschungsziel 10 : 1 – nur Anzeige, kein Optimierungsziel) · PF ${w.pf === Infinity ? "∞" : f2(w.pf)} · Max DD ${f2(b.ddPct, 1)} %</div></div>`;
  }
  // MEGAMIND Micro-Profit-Capture (1m-Scalping, Konto in USD, eigene Engine auf dem Server)
  const usd = (v, s) => (Number.isFinite(v) ? (s && v > 0 ? "+" : "") + v.toFixed(2).replace(".", ",") + " $" : "—");
  function microCard(m) {
    const k = m.konto || {}, d = m.signal || {}, ps = m.position, pf = (m.performance || {}).all || {}, X = (v) => A.px(v);
    const st = m.mode !== "RUNNING" ? m.mode : ps ? "PAPER TRADE ACTIVE" : "SCANNING";
    return `<div class="botCard" data-bot="${A.esc(m.id)}" data-micro="1"><div class="hd"><b>${A.esc(m.name)}</b><span class="bt bt-${st.replace(/ /g, "_")}">${A.esc(st)}</span></div>
      <div class="mu" style="font-size:11.5px">${A.esc(m.label || m.market)} · 1 min · Hebel ≤ ${k.levMax}× · Risiko ${f2(k.riskPct, 0)} % (${usd(k.riskUsd)}) · ${A.esc(m.exec || "")} · LIVE ${A.esc(m.live || "gesperrt")}</div>
      ${spark((m.curve || []).reduce((a, x) => { a.push({ t: x.t, v: (a.length ? a[a.length - 1].v : 0) + x.v }); return a; }, []), (k.total || 0) >= 0)}
      <div class="bkv"><div><span>Konto</span><b>${usd(k.balance)}</b></div><div><span>Heute</span><b class="${(k.day || 0) >= 0 ? "ok" : "no"}">${usd(k.day, true)}</b></div><div><span>Trades G:V</span><b>${pf.n ? pf.wins + ":" + pf.losses : "0:0"}</b></div><div><span>Ø netto</span><b>${pf.n ? usd(pf.expectancy, true) : "—"}</b></div></div>
      ${ps ? `<div class="bpos"><b class="${ps.dir === 1 ? "ok" : "no"}">${ps.dir === 1 ? "LONG" : "SHORT"}</b> #${ps.seq} ${A.esc(ps.strategyName)} · Entry ${X(ps.entry)} · SL ${X(ps.sl)} · TP ${X(ps.target)} · ${f2(ps.lev, 1)}× · max. Verlust ${usd(ps.lossUsd)} · offen ${usd(ps.upnl, true)}</div>` : ""}
      <div class="why">${A.esc(d.action === "NO TRADE" ? "NO TRADE (" + (d.catName || "—") + "): " + ((d.reasons || [])[0] || "—") : d.action ? d.action + " · " + (d.why || "") : "wartet auf den ersten Kerzenschluss")}</div>
      <div class="mu" style="font-size:11px">${(m.performance || {}).freq24 ? `${f2(m.performance.freq24.perHour, 2)} Trades/h (24 h)` : ""}${m.noTrade && m.noTrade.last24 && m.noTrade.last24[0] ? ` · häufigster Grund 24 h: ${A.esc(m.noTrade.last24[0].name)} (${Math.round(m.noTrade.last24[0].share * 100)} %)` : ""}</div>
      ${k.killed ? `<div class="no" style="font-size:11.5px">Kill-Switch: ${A.esc(k.killReason || "")} – Neustart nur per RESET</div>` : ""}
      <div class="bctl" onclick="event.stopPropagation()"><button class="btn" data-c="${m.mode === "RUNNING" ? "PAUSE" : "RESUME"}">${m.mode === "RUNNING" ? "❚❚ Pause" : "▶ Start"}</button><button class="btn" data-c="STOP">■ Stop</button><button class="btn" data-c="RESET">↺ Reset (neues 50-$-Konto)</button><button class="btn" data-mmmicro="1">Dashboard</button></div></div>`;
  }
  // MEGAMIND Multi-Markt (Forex + Rohstoffe, Daytrading 1h / Swingtrading 4h+1D, Konto in USD, eigene Engine auf dem Server)
  function swingCard(m) {
    const k = m.konto || {}, pf = (m.performance || {}).all || {}, ps = m.positions || [], rc = (m.research || {}).count, nt = ((m.noTrade || {}).last24 || [])[0];
    const st = m.mode !== "RUNNING" ? m.mode : ps.length ? "PAPER TRADE ACTIVE" : "SCANNING";
    return `<div class="botCard" data-bot="${A.esc(m.id)}" data-micro="1" data-swingc="1"><div class="hd"><b>${A.esc(m.name)}</b><span class="bt bt-${st.replace(/ /g, "_")}">${A.esc(st)}</span></div>
      <div class="mu" style="font-size:11.5px">${A.esc(m.horizonName)} · ${A.esc((m.tfs || []).join(" + "))} · 15 Forex-/Rohstoffmärkte · Risiko 1 % je Trade (Paper-Test 0,5 %) · ${A.esc(m.exec || "")}</div>
      <div class="bkv"><div><span>Konto</span><b>${usd(k.balance)}</b></div><div><span>Gesamt</span><b class="${(k.total || 0) >= 0 ? "ok" : "no"}">${usd(k.total, true)}</b></div><div><span>Trades G:V</span><b>${pf.n ? pf.wins + ":" + (pf.n - pf.wins) : "0:0"}</b></div><div><span>Ø R</span><b>${pf.n ? f2(pf.expR, 2) : "—"}</b></div></div>
      ${ps.map((p) => `<div class="bpos"><b class="${p.dir === 1 ? "ok" : "no"}">${p.dir === 1 ? "LONG" : "SHORT"}</b> ${A.esc(p.name)} ${A.esc(String(p.tf === 3600 ? "1h" : p.tf === 14400 ? "4h" : "1D"))} · ${A.esc(p.strategy)} · offen ${usd(p.upnl, true)}</div>`).join("")}
      <div class="why">${rc ? `Prüfung: ${rc.APPROVED} freigegeben · ${rc["PAPER-TEST"]} Paper-Test · ${rc.REJECTED} abgelehnt` : "wartet auf die erste Strategie-Prüfung"}${nt ? ` · häufigster Grund 24 h: ${A.esc(nt.name)} (${Math.round(nt.share * 100)} %)` : ""}</div>
      ${k.killed ? `<div class="no" style="font-size:11.5px">Notbremse: ${A.esc(k.killReason || "")} – Neustart nur per RESET</div>` : ""}
      <div class="bctl" onclick="event.stopPropagation()"><button class="btn" data-c="${m.mode === "RUNNING" ? "PAUSE" : "RESUME"}">${m.mode === "RUNNING" ? "❚❚ Pause" : "▶ Start"}</button><button class="btn" data-c="EXIT">Positionen schließen</button><button class="btn" data-c="RESET">↺ Reset (neues 1.000-$-Konto)</button><button class="btn" data-mmswing="1">Dashboard</button></div></div>`;
  }
  function render() {
    const host = $("botGrid"); if (!host) return;
    const area = A.area();
    $("botsTitle").textContent = "Alle Bots"; void area; // alle 10 Bots, nach Marktart gruppiert (Vorgabe 14.12.)
    if (!cfg.url) { $("botsSub").textContent = "Server nicht verbunden"; $("botsSetup").hidden = false; setupCard(); host.innerHTML = ""; $("botsTotals").innerHTML = ""; badge(); return; }
    $("botsSetup").hidden = !!ov && !err;
    if (err) { $("botsSub").innerHTML = `<span class="no">Server nicht erreichbar: ${A.esc(err)}</span> · ${A.esc(base())}`; setupCard(); }
    if (!ov) { host.innerHTML = '<div class="hint">Lade …</div>'; return; }
    const age = ov.lastCycle ? Math.floor(Date.now() / 1000) - ov.lastCycle : null;
    const dm = ov.etoroDemo;
    if (!err) $("botsSub").innerHTML = `Server ${A.esc(ov.version)} · letzter Zyklus vor ${A.ago(age)} · EUR/USD ${f2(ov.eurusd, 4)}${ov.killSwitch ? ' · <b class="no">KILL-SWITCH AKTIV</b>' : ""} · ${dm && dm.on ? "Paper + eToro-Demo" : "nur Paper"}` + (dm ? demoLine(dm) : "");
    const mine = ov.bots.slice().sort((a, b) => GROUPS.findIndex((g) => g[0] === groupOf(a)) - GROUPS.findIndex((g) => g[0] === groupOf(b)));
    const tot = mine.reduce((a, b) => ({ bal: a.bal + b.balance, start: a.start + b.start, open: a.open + (b.pos ? 1 : 0), tr: a.tr + b.trades }), { bal: 0, start: 0, open: 0, tr: 0 });
    $("botsTotals").innerHTML = `<div class="tile"><div class="k">Konten (${mine.length})</div><div class="v">${A.eur(tot.bal)}</div></div><div class="tile"><div class="k">G/V</div><div class="v ${tot.bal >= tot.start ? "ok" : "no"}">${A.eur(tot.bal - tot.start, true)}</div></div><div class="tile"><div class="k">Trades</div><div class="v">${tot.tr}</div></div><div class="tile"><div class="k">offen</div><div class="v">${tot.open}</div></div>`;
    $("botsKill").textContent = ov.killSwitch ? "Kill-Switch lösen" : "Kill-Switch";
    const R = ov.research;
    const MI = ov.micro || [], SWB = ov.swing || [];
    host.innerHTML = (SWB.length ? `<div class="card" style="grid-column:1/-1;padding:10px 12px"><h3 style="margin:0">MEGAMIND Multi-Markt <span class="mu" style="font-size:12px;font-weight:500">Forex & Rohstoffe · Daytrading und Swingtrading · Konten in USD · Paper + eToro-Demo, kein Echtgeld · keine Strategie ist gewinnsicher</span></h3></div>` + SWB.map(swingCard).join("") : "") + (MI.length ? `<div class="card" style="grid-column:1/-1;padding:10px 12px"><h3 style="margin:0">MEGAMIND Micro-Scalper <span class="mu" style="font-size:12px;font-weight:500">1-Minuten-Scalping · Konten in USD · Paper + eToro-Demo, kein Echtgeld</span></h3></div>` + MI.map(microCard).join("") : "") + GROUPS.map(([key, title]) => { const gb = mine.filter((b) => groupOf(b) === key); return gb.length ? groupTable(title, gb) + gb.map(card).join("") : ""; }).join("") + `<div class="botCard" style="cursor:default"><div class="hd"><b>Strategy Research Bot</b><span class="bt">LAB</span></div><div class="mu" style="font-size:11.5px">testet alle 6 h alle Kandidaten-Strategien je Bot auf frischen Daten (Walk-Forward, nach Kosten) · Bots wechseln zur besten qualifizierten · handelt nicht</div>` +
      (R && R.best ? `<table class="mmT"><tr><th>Bot</th><th>beste qualifizierte Strategie</th><th>WF n</th><th>WF E[R]</th><th>×2 Kosten</th></tr>${mine.map((b) => { const x = R.best[b.id]; return `<tr><td>${A.esc(b.name)}</td><td>${x ? A.esc(x.strategy) : '<span class="no">keine qualifiziert</span>'}</td><td>${x ? x.wfTrades : "—"}</td><td class="${x && x.wfExpR > 0 ? "ok" : ""}">${x ? sg(x.wfExpR, 3) : "—"}</td><td>${x ? sg(x.x2, 3) : "—"}</td></tr>`; }).join("")}</table><div class="mu" style="font-size:11px">Lauf ${A.esc(R.at.slice(0, 16).replace("T", " "))} UTC</div>` : '<div class="hint">erster Lauf ca. 3 Minuten nach Serverstart, danach alle 6 Stunden</div>') + `</div>` + scannerCard();
    badge();
  }
  function badge() { const b = $("botsBadge"); if (!b) return; if (!ov || err) { b.textContent = cfg.url ? "!" : ""; return; } b.textContent = `${ov.bots.filter((x) => x.mode === "RUNNING" && x.evidenceState !== "EXCLUDED").length + (ov.micro || []).filter((x) => x.mode === "RUNNING").length + (ov.swing || []).filter((x) => x.mode === "RUNNING").length}/${ov.bots.length + (ov.micro || []).length + (ov.swing || []).length + 1}`; }
  function setupCard() {
    $("botsSetup").innerHTML = `<h3>Server-Verbindung</h3><div class="hint">Die Bots laufen auf deinem eigenen Server rund um die Uhr (Anleitung: docs/SERVER.md). Adresse und Token stehen am Ende der Installation. Beides wird nur in diesem Browser gespeichert.</div>
      <div class="g2" style="margin-top:8px"><label>Server-Adresse<input id="srvUrl" type="url" placeholder="https://1-2-3-4.sslip.io" value="${A.esc(cfg.url)}"></label><label>Steuer-Token (geheim)<input id="srvTok" type="password" autocomplete="off" placeholder="nur für Start/Pause/Stop" value="${A.esc(cfg.token)}"></label></div>
      <div class="btnrow"><button class="btn pri" type="button" id="srvSave">Verbinden</button>${cfg.url ? '<button class="btn" type="button" id="srvForget">Trennen</button>' : ""}</div>`;
    $("srvSave").onclick = async () => { cfg.url = $("srvUrl").value.trim(); cfg.token = $("srvTok").value.trim(); store(); try { await api("/api/health"); A.toast("Server verbunden"); } catch (e) { A.toast("Keine Verbindung: " + e.message); } refresh(); };
    if ($("srvForget")) $("srvForget").onclick = () => { cfg = { url: "", token: "" }; store(); ov = null; render(); };
  }
  async function openDetail(id, quiet) {
    const box = $("botDetail"); box.hidden = false;
    if (sel !== id || !$("bdBody")) { dropChart(); tcSel = 0; box.innerHTML = '<div id="bdTrade"></div><div id="bdBody"><div class="hint">Lade Journal …</div></div>'; }
    sel = id;
    try { detail = await api("/api/bot/" + id); } catch (e) { $("bdBody").innerHTML = `<div class="no">${A.esc(e.message)}</div>`; return; }
    if (sel !== id) return;
    const s = detail.state, b = detail.summary, tr = s.acct.closed.slice().reverse();
    renderTrade(b);
    const hyp = (s.learn.hyps || []).slice().sort((x, y) => (y.updated || 0) - (x.updated || 0)).slice(0, 12);
    $("bdBody").innerHTML = `<h3><span>${A.esc(b.name)} · Journal & Lernen</span></h3>
      <div class="mu">${A.esc(b.instrument)} · ${A.TF_LABEL[b.tf]} · ${A.esc(b.strategyName)} v${A.esc(b.version)} · Evidenz: ${A.esc(b.evidenceState || "—")} ${b.evidence && Number.isFinite(b.evidence.e) ? `(OOS ${sg(b.evidence.e, 3)} R, n=${b.evidence.n}, ${A.esc(b.evidence.src || "")})` : ""}</div>
      <h4>Trades (${tr.length})</h4>${tr.length ? `<div class="tw"><table class="mmT"><tr><th>#</th><th>Ausstieg</th><th>Richtung</th><th>Entry → Exit</th><th>R</th><th>€</th><th>Grund</th><th>Analyse</th></tr>${tr.slice(0, 60).map((t) => `<tr><td>${t.seq}</td><td>${tm(t.exitTime)}</td><td>${t.dir === 1 ? "Long" : "Short"}</td><td>${A.px(t.entry)} → ${A.px(t.exitPrice)}</td><td class="${t.r >= 0 ? "ok" : "no"}">${sg(t.r)}</td><td class="${t.pnlEur >= 0 ? "ok" : "no"}">${A.eur(t.pnlEur, true)}</td><td>${A.esc(t.reason)}</td><td style="white-space:normal;max-width:360px">${t.analysis ? A.esc(t.analysis.entryQuality.label + " · " + t.analysis.exitQuality.label + " · " + (t.analysis.learnings[0] || "")) : ""}</td></tr>`).join("")}</table></div>` : '<div class="hint">Noch keine Trades – der Bot handelt nur bei frischem Signal, freigegebener/positiver Evidenz und bestandener Risikoprüfung.</div>'}
      <h4>Strategie-Suche (Research)</h4>${b.research ? `<table class="mmT"><tr><th>Strategie</th><th>qualifiziert</th><th>WF n</th><th>WF E[R]</th><th>Folds +</th><th>×2 Kosten</th><th>P(E≤0)</th><th>fehlt</th></tr>${b.research.ranking.map((r) => `<tr${r.strategy === b.strategy ? ' style="background:rgba(123,97,255,.08)"' : ""}><td>${A.esc(r.strategy)}</td><td>${r.qualified ? '<span class="ok">✓</span>' : '<span class="no">✗</span>'}</td><td>${r.wfTrades ?? "—"}</td><td class="${r.wfExpR > 0 ? "ok" : "no"}">${sg(r.wfExpR, 3)}</td><td>${r.wfFolds ?? "—"}/5</td><td>${sg(r.x2, 3)}</td><td>${f2(r.pMeanLE0)}</td><td style="white-space:normal">${A.esc((r.failed || []).join(", "))}</td></tr>`).join("")}</table><div class="mu">Aktuelle Feineinstellung: ${A.esc(JSON.stringify(b.params || {}))} · Lauf ${A.esc(b.research.at.slice(0, 16).replace("T", " "))} UTC</div>` : '<div class="hint">noch kein Research-Lauf</div>'}
      <h4>Läufe & Eskalation</h4>${(b.runs || []).length ? `<table class="mmT"><tr><th>Lauf</th><th>Strategie</th><th>Trades</th><th>G:V</th><th>G/V</th><th>Grund</th></tr>${b.runs.map((r) => `<tr><td>${r.n}</td><td>${A.esc(r.strategy)}</td><td>${r.trades}</td><td>${r.wins}:${r.losses}</td><td class="${r.pnl >= 0 ? "ok" : "no"}">${A.eur(r.pnl, true)}</td><td style="white-space:normal">${A.esc(r.reason)}</td></tr>`).join("")}<tr><td>${b.run}</td><td>${A.esc(b.strategy)} (aktuell)</td><td>${b.trades}</td><td>${b.wins}:${b.losses}</td><td class="${b.pnl >= 0 ? "ok" : "no"}">${A.eur(b.pnl, true)}</td><td>läuft</td></tr></table><div class="mu">Gesamt über alle Läufe: <b class="${b.totalPnl >= 0 ? "ok" : "no"}">${A.eur(b.totalPnl, true)}</b> – archivierte Läufe werden nie gelöscht.</div>` : '<div class="hint">Erster Lauf. Bei Scheitern (Drawdown ≥ 10 % oder nachhaltige Verschlechterung): 1. Lernen + Neustart, 2. Kill-Switch + nächste Strategie.</div>'}
      <h4>Hypothesen</h4>${hyp.length ? hyp.map((h) => `<div class="mmHyp"><div class="hd"><span>${A.esc(h.statement)}</span><span class="hs hs-${h.status}">${h.status}</span></div><div class="mu">${A.esc(h.why || "")} · nächste Prüfung: ${A.esc(h.next || "—")}</div></div>`).join("") : '<div class="hint">entstehen nach dem ersten geschlossenen Trade</div>'}
      <h4>Ereignisse (7 Tage: Signale, Risikoprüfungen, Trades, Lernen, Research)</h4>${(s.journal || []).length ? `<div class="mmLog" style="max-height:340px;overflow-y:auto">${s.journal.slice(-150).reverse().map((l) => `<div class="lv-${l.level}"><span class="t">${tm(l.t)}</span><span class="s">${A.esc(l.step)}</span><span>${A.esc(l.msg)}</span></div>`).join("")}</div>` : '<div class="hint">noch keine Ereignisse</div>'}
      <h4>Live-Log (Server)</h4><div class="mmLog">${s.log.slice(-60).reverse().map((l) => `<div class="lv-${l.level}"><span class="t">${new Date(l.t * 1000).toLocaleTimeString("de-DE")}</span><span class="s">${A.esc(l.step)}</span><span>${A.esc(l.msg)}</span></div>`).join("")}</div>`;
    $("bdClose").onclick = () => { box.hidden = true; sel = null; dropChart(); };
    if (!quiet) box.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  // ───────── Aktiver Trade im Chart (öffnet sich nur beim Antippen eines Bots): Wieso? Wohin? Stop-Loss ─────────
  // Kurze Begründung je Strategie (Regeln aus web/js/lab.js, in Worten)
  const WHY = {
    "toi-core": "TOI-Signal: EMA-Trend, Marktstruktur und Score über der Schwelle, Auslöser auf der geschlossenen Kerze.",
    "turtle-donchian": "Ausbruch: Schlusskurs über dem höchsten Hoch (Long) bzw. unter dem tiefsten Tief (Short) der letzten Kerzen – Turtle-Regel.",
    "rsi2-connors": "Rücksetzer im Trend: Kurs auf der Trendseite des 200er-Durchschnitts, RSI(2) extrem – Rücklauf erwartet.",
    "turtle-soup": "Liquiditäts-Sweep: Kurs stach unter ein älteres Tief (über ein älteres Hoch) und schloss wieder zurück – Fehlausbruch.",
    "momentum": "Momentum: Schluss auf dem 20er-Hoch/-Tief, Kursänderung und EMA50 zeigen in dieselbe Richtung.",
    "vwap-reversion": "Überdehnung: Kurs weit vom Tages-VWAP entfernt und RSI extrem – Rückkehr zum VWAP erwartet.",
    "orb-session": "Eröffnungs-Ausbruch: Kurs verlässt die Spanne der ersten Handelsminuten (London/New York).",
    "fib-ote": "Fibonacci (OTE): Strukturbruch nach einem Liquiditäts-Sweep, dann Rücklauf in die Zone 0,62–0,79 des Impulses und eine Bestätigungskerze. Stop hinter dem Ursprung des Impulses.",
    "kian-golden-ratio": "Kian Golden Ratio: prüft laufend 5 Hypothesen (Strukturbruch, Kalman-Trend, Orderfluss, Absorption) und handelt nur die, die sich auf den vorherigen Kerzen mit Kosten bewiesen haben. Ohne Beweis: nur beobachten.",
    "martin-triangle": "Martin-Strategie: Der Markt läuft auf 15m/10m/5m in eine Richtung, auf 1m hat sich ein Dreieck gebildet, der Kurs bricht in Marktrichtung aus (weiße Linien).",
  };
  function whyText(id, pattern) { const base = String(id || "").replace(/-3r$/, ""); return WHY[base] || (pattern ? `Formation „${pattern}“ ist bestätigt ausgebrochen.` : ""); }
  function dropChart() { if (tc) { try { tc.chart.remove(); } catch (e) { /* leer */ } } tc = null; tcKey = ""; }
  function renderTrade(b) {
    const host = $("bdTrade"), P = b.positions || [];
    const head = `<h3><span>${A.esc(b.name)}</span><span class="btnrow" style="margin:0"><button class="btn" type="button" id="bdClose">Schließen</button></span></h3>`;
    if (!P.length) {
      dropChart();
      host.innerHTML = head + `<div class="tcEmpty">Kein aktiver Trade. Der Chart mit Einstieg, Ziel und Stop-Loss erscheint, sobald ${A.esc(b.name)} eine Position eröffnet.${b.decision && b.decision.reasons && b.decision.reasons[0] ? `<div class="mu" style="margin-top:6px">Gerade: ${A.esc(b.decision.reasons[0])}</div>` : ""}</div>`;
      return;
    }
    if (tcSel >= P.length) tcSel = 0;
    const q = P[tcSel], tgt = q.targets && q.targets.length ? q.targets[q.targets.length - 1] : null, d = q.dir;
    const riskPx = Math.abs(q.entry - q.stop), tgtR = tgt != null && riskPx > 0 ? d * (tgt - q.entry) / riskPx : null;
    const key = `${b.id}|${q.seq}`, fresh = key !== tcKey;
    if (fresh || !$("bdChart")) {
      dropChart();
      host.innerHTML = head + (P.length > 1 ? `<div class="seg tcTabs" role="group" aria-label="Offene Trades">${P.map((x, k) => `<button type="button" data-tc="${k}" aria-pressed="${k === tcSel}">#${x.seq} ${x.dir === 1 ? "Long" : "Short"}</button>`).join("")}</div>` : "") +
        `<div class="tcHead"><span class="side ${d === 1 ? "buy" : "sell"}">${d === 1 ? "Long" : "Short"}</span><b>Trade #${q.seq}</b><span class="mu">${A.esc(b.instrument)} · ${A.TF_LABEL[b.tf]} · seit ${tm(q.fillTime)}</span><b id="tcLive" class="tcLive"></b></div>
        <div id="bdChart" class="tcChart"></div>
        <div class="why3">
          <div class="w3"><div class="k">Wieso?</div><b>${A.esc(q.strategyName || b.strategyName || q.strategy || "")}</b><div>${A.esc(whyText(q.strategy || b.strategy, q.pattern) || "Signal der Strategie auf der geschlossenen Kerze.")}</div>${q.tag ? `<div class="mu">Signal: ${A.esc(q.tag)}</div>` : ""}${q.regime && q.regime.length ? `<div class="mu">Markt beim Einstieg: ${A.esc(q.regime.join(", "))}</div>` : ""}</div>
          <div class="w3 to"><div class="k">Wohin?</div><b>${tgt != null ? "Ziel " + A.px(tgt) : "Ausstieg per Strategieregel"}</b><div>${tgt != null ? `${d === 1 ? "+" : "−"}${A.px(Math.abs(tgt - q.entry))} vom Einstieg ${A.px(q.entry)}${Number.isFinite(tgtR) ? ` · ${f2(tgtR, 1)} R` : ""}` : "kein festes Ziel"}</div><div class="mu">Gestrichelt: Weg zum Ziel – keine Vorhersage, nur das Ziel der Strategie.</div></div>
          <div class="w3 sl"><div class="k">Stop-Loss</div><b>${A.px(q.sl)}</b><div>${A.px(riskPx)} vom Einstieg · Verlust am Stop ≈ ${A.eur(q.riskEur)}</div>${q.margin ? `<div class="mu">Einsatz ${A.eur(q.margin)} · Hebel ${q.lev}×</div>` : ""}</div>
        </div>`;
      host.querySelectorAll("[data-tc]").forEach((x) => x.addEventListener("click", () => { tcSel = +x.dataset.tc; tcKey = ""; renderTrade(b); }));
      const chart = A.LWC.createChart($("bdChart"), A.chartOpts({ rightPriceScale: { borderColor: "#1A1D24", minimumWidth: 64, scaleMargins: { top: 0.1, bottom: 0.1 } }, timeScale: { borderColor: "#1A1D24", timeVisible: true, secondsVisible: false, rightOffset: 4 } }));
      const C = A.CANDLE, candles = chart.addCandlestickSeries({ upColor: C.up, downColor: C.down, borderVisible: false, wickUpColor: C.wickUp, wickDownColor: C.wickDown });
      tc = { chart, candles, extra: [], lines: [], b, q }; tcKey = key;
    }
    tc.b = b; tc.q = q;
    $("bdClose").onclick = () => { $("botDetail").hidden = true; sel = null; dropChart(); };
    const live = $("tcLive"); if (live) { live.textContent = Number.isFinite(q.unrealR) ? `aktuell ${sg(q.unrealR)} R` : ""; live.className = "tcLive " + (q.unrealR >= 0 ? "ok" : "no"); }
    drawTrade(fresh);
  }
  async function drawTrade(fit) {
    const T = tc; if (!T) return;
    const { b, q } = T, tf = b.tf, now = Math.floor(Date.now() / 1000), tz = A.tz || 0;
    const need = Math.min(1000, Math.max(120, Math.ceil((now - q.fillTime) / tf) + 80));
    let bars; // dieselben Kerzen wie der Bot (Server-Quelle, Gold = eToro); ältere Server ohne /api/bars: nur BTC über Binance
    try { bars = (await api(`/api/bars?market=${encodeURIComponent(b.market)}&tf=${tf}&n=${need}`)).bars; }
    catch (e) { if (b.market === "GOLD") { A.toast("Gold-Chart: " + e.message); return; } try { bars = await A.bars(b.market, tf, need); } catch (e2) { return; } }
    if (T !== tc || !bars || !bars.length) return;
    const ct = (t) => t + tz, snap = (t) => Math.floor(t / tf) * tf;
    T.candles.setData(bars.map((x) => ({ time: ct(x.time), open: x.open, high: x.high, low: x.low, close: x.close })));
    for (const l of T.lines) T.candles.removePriceLine(l); T.lines = [];
    for (const sx of T.extra) T.chart.removeSeries(sx); T.extra = [];
    const d = q.dir, tgt = q.targets && q.targets.length ? q.targets[q.targets.length - 1] : null, LS = A.LWC.LineStyle;
    T.lines.push(T.candles.createPriceLine({ price: q.entry, color: "#7B61FF", lineWidth: 1, lineStyle: LS.Solid, axisLabelVisible: true, title: "Einstieg" }));
    T.lines.push(T.candles.createPriceLine({ price: q.sl, color: "#FF1E56", lineWidth: 2, lineStyle: LS.Solid, axisLabelVisible: true, title: q.stepK ? `TP gesichert ${q.stepK} R` : q.sl !== q.stop ? "Stop-Loss (nachgezogen)" : "Stop-Loss" }));
    if (tgt != null) T.lines.push(T.candles.createPriceLine({ price: tgt, color: "#00FF66", lineWidth: 2, lineStyle: LS.Dashed, axisLabelVisible: true, title: "Ziel" }));
    const line = (pts, color, style, width) => { const sx = T.chart.addLineSeries({ color, lineWidth: width || 1, lineStyle: style, priceLineVisible: false, lastValueVisible: false, crosshairMarkerVisible: false }); sx.setData(pts); T.extra.push(sx); return sx; };
    // Begründung im Chart: Formation/Dreieck, sofern die Strategie sie mitliefert
    for (const g of q.draw || []) if (g.a && g.b && g.b.t > g.a.t) line([{ time: ct(snap(g.a.t)), value: g.a.p }, { time: ct(snap(g.b.t)), value: g.b.p }], "rgba(226,232,240,.75)", LS.Solid, 2);
    // Wohin: gestrichelter Weg vom aktuellen Kurs zum Ziel (keine Vorhersage)
    const last = bars[bars.length - 1], ahead = Math.max(8, Math.min(40, Math.round((last.time - q.fillTime) / tf) || 12));
    if (tgt != null) line([{ time: ct(last.time), value: last.close }, { time: ct(last.time + ahead * tf), value: tgt }], d === 1 ? "rgba(0,255,102,.85)" : "rgba(0,255,102,.85)", LS.Dashed, 2);
    line([{ time: ct(last.time), value: last.close }, { time: ct(last.time + ahead * tf), value: q.sl }], "rgba(255,30,86,.35)", LS.Dotted, 1);
    T.candles.setMarkers([{ time: ct(snap(q.fillTime)), position: d === 1 ? "belowBar" : "aboveBar", color: "#7B61FF", shape: d === 1 ? "arrowUp" : "arrowDown", text: `${d === 1 ? "Long" : "Short"} #${q.seq}` }]);
    if (fit) { const from = Math.max(bars[0].time, snap(q.fillTime) - 50 * tf); try { T.chart.timeScale().setVisibleRange({ from: ct(from), to: ct(last.time + ahead * tf) }); } catch (e) { T.chart.timeScale().fitContent(); } }
  }
  function init(hooks) {
    A = hooks; load();
    $("botGrid").addEventListener("click", (e) => {
      const c = e.target.closest("[data-c]"); if (c) { const id = e.target.closest("[data-bot]").dataset.bot; if (c.dataset.c === "RESET" && !confirm("Konto zurücksetzen? Der bisherige Lauf wird archiviert, eine offene Position geschlossen.")) return; if (c.dataset.c === "STOP" && !confirm("Bot stoppen? Eine offene Paper-Position wird zum aktuellen Kurs geschlossen.")) return; control({ cmd: c.dataset.c, bot: id }); return; }
      if (e.target.closest("[data-mmmicro]")) { if (A.openMicro) A.openMicro(); return; }
      if (e.target.closest("[data-mmswing]")) { if (A.openSwing) A.openSwing(); return; }
      const card = e.target.closest("[data-bot]"); if (card && !card.dataset.micro && !e.target.closest(".bctl")) openDetail(card.dataset.bot);
    });
    $("botGrid").addEventListener("change", (e) => { const r = e.target.closest("[data-risk]"); if (r) control({ cmd: "RISK", bot: e.target.closest("[data-bot]").dataset.bot, riskPct: +r.value }); });
    $("botsSrvBtn").addEventListener("click", () => { $("botsSetup").hidden = !$("botsSetup").hidden; setupCard(); });
    $("botsKill").addEventListener("click", () => { if (!ov) return; if (!ov.killSwitch || confirm("Kill-Switch lösen? Bots dürfen dann wieder einsteigen (nach Risikoprüfung).")) control({ cmd: ov.killSwitch ? "UNKILL" : "KILL" }); });
    refresh(); timer = setInterval(refresh, 15000);
    return { refresh, render, aggregate, fetchJSON: (p) => api(p), get overview() { return ov; }, get connected() { return !!ov && !err; }, get configured() { return !!cfg.url; } };
  }
  root.TOIBotsUI = { init };
})(typeof self !== "undefined" ? self : this);
