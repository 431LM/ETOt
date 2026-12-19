/*
 * End-to-End-Test der gebauten App (docs/app/index.html) im echten Browser mit LIVE-Marktdaten.
 * Benötigt Playwright + Chromium und Netzzugang zu data-api.binance.vision / data-stream.binance.vision.
 * Gold kommt in der App nur über den TOI-Server (/api/bars, eToro). Der Test startet dafür einen lokalen Test-Server,
 * der /api/bars mit echten Binance-PAXG-Kerzen beantwortet (nur Test-Infrastruktur, keine eToro-Daten).
 * Aufruf:  node web/test/e2e/ui.e2e.js          (Exit-Code 1 bei Fehler)
 * Nicht Teil von run_tests.sh, weil Netz und Browser nötig sind.
 */
const { chromium, devices } = require("playwright");
const path = require("path"), http = require("http");
const IV = { 60: "1m", 300: "5m", 900: "15m", 1800: "30m", 3600: "1h", 14400: "4h", 86400: "1d", 604800: "1w" };
// Micro-Scalper-Daten aus der echten Engine (synthetische Kerzen, eine offene Paper-Position) – nur Test-Infrastruktur
async function microFixture() {
  const fs = require("fs"), os = require("os"), ENG = require("../../../server/micro-engine.js"), MC = require("../../js/micro.js");
  const DATA = fs.mkdtempSync(path.join(os.tmpdir(), "e2e-micro-")), t0 = Math.floor(Date.now() / 1000 / 60) * 60 - 402 * 60;
  const bars = []; let px = 2000; for (let i = 0; i < 402; i++) { const d = Math.sin(i / 7) * 0.4, o = px, c = px + d; bars.push({ time: t0 + i * 60, open: o, high: Math.max(o, c) + 0.3, low: Math.min(o, c) - 0.3, close: c }); px = c; }
  const eng = ENG.create({ DATA, log: () => {}, fetchJson: async () => [], now: () => t0 + 402 * 60 + 5 });
  eng.load([{ id: "megamind-gold", market: "GOLD", name: "MEGAMIND Micro-Scalper · Gold 1m", capitalUsd: 50, mk: { lev: 20 } }, { id: "megamind-eurusd", market: "EURUSD", name: "MEGAMIND Micro-Scalper · EUR/USD 1m", capitalUsd: 50, mk: { lev: 30 } }]);
  await eng.tick({ feed: (m) => (m === "GOLD" ? { bars } : null), flat: () => false });
  eng.state("megamind-gold").acct.position = MC.openPos({ dir: 1, entry: px, stop: px - 1, target: px + 2, units: 0.2, costPerUnit: 0.35, lossUsd: 0.3, targetUsd: 0.6, hold: 15, margin: 20, lev: 8, notional: 400 }, { strategy: "B", why: "Test", regime: "RANGE" }, { id: "T-1", seq: 1, entryTime: t0 + 400 * 60 });
  const d = eng.dashboard(); fs.rmSync(DATA, { recursive: true, force: true });
  return { micro: d.bots.map(({ journal, trades, ...x }) => x), detail: Object.fromEntries(d.bots.map((b) => [b.id, { summary: b, journal: b.journal, trades: [], shadow: [], runs: [] }])) };
}
let MICRO = { micro: [], detail: {} }, SWING = { bots: [] };
async function swingFixture() { // MEGAMIND Multi-Markt: echte Engine mit synthetischen Kerzen und einer freigegebenen Strategie (nur Test)
  const fs = require("fs"), os = require("os"), SE = require("../../../server/swing-engine.js"), SW = require("../../js/swing.js");
  const DATA = fs.mkdtempSync(path.join(os.tmpdir(), "e2e-swing-")), T0 = Math.floor(Date.now() / 1000 / 86400) * 86400 - 400 * 14400;
  const bars = Array.from({ length: 400 }, (_, i) => 1 + 0.004 * Math.sin(i / 5) + 0.0006 * i).map((c, i, a) => { const o = i ? a[i - 1] : c; return { time: T0 + i * 14400, open: o, high: Math.max(o, c) + 0.0004, low: Math.min(o, c) - 0.0004, close: c }; });
  let T = bars[300].time + 14430;
  const et = { enabled: () => true, instrumentId: async (s) => { if (s !== "EURUSD") throw new Error("nf"); return 1; }, candles: async (tf, n) => (tf === 14400 ? bars : []).filter((b) => b.time <= T).slice(-n), rates: async () => { const h = bars.filter((b) => b.time <= T), c = h[h.length - 1].close; return { 1: { bid: c - 0.00005, ask: c + 0.00005 } }; } };
  fs.writeFileSync(path.join(DATA, "swing-research.json"), JSON.stringify({ at: new Date().toISOString(), version: "1.0", count: { APPROVED: 6, "PAPER-TEST": 0, REJECTED: 0 }, nTests: 6, pooled: {}, results: { "SWING|14400": { EURUSD: Object.fromEntries(SW.stratsFor("SWING", 14400).map((k) => [k, { status: "APPROVED", live: SW.STRATS[k].grid[0], oos: { n: 30, E: 0.2 }, oos2: { E: 0.1 }, why: [] }])) } } }));
  const e = SE.create({ DATA, log: () => {}, et, now: () => T, closed: () => false });
  e.load([{ id: "megamind-day", name: "MEGAMIND Daytrader · Forex & Rohstoffe 1h", horizon: "DAY", markets: ["EURUSD"], capitalUsd: 1000 }, { id: "megamind-swing", name: "MEGAMIND Swingtrader · Forex & Rohstoffe 4h/1D", horizon: "SWING", markets: ["EURUSD"], capitalUsd: 1000 }]);
  for (let i = 0; i < 60; i++) { T += 14400; await e.tick(); }
  const d = e.dashboard(); fs.rmSync(DATA, { recursive: true, force: true });
  return { bots: d.bots, overview: d.bots.map((x) => ({ id: x.id, name: x.name, horizon: x.horizon, horizonName: x.horizonName, tfs: x.tfs, mode: x.mode, exec: x.exec, konto: x.konto, positions: x.positions, performance: { all: x.performance.all }, noTrade: { last24: x.noTrade.last24.slice(0, 3) }, research: { at: x.research && x.research.at, count: x.research && x.research.count } })), detail: { journal: e.state("megamind-swing").journal, trades: e.state("megamind-swing").acct.closed } };
}
function testServer() {
  return new Promise((ok) => {
    const srv = http.createServer(async (req, res) => {
      const u = new (require("url").URL)(req.url, "http://x"), h = { "content-type": "application/json", "access-control-allow-origin": "*" };
      try {
        if (u.pathname === "/api/overview") { res.writeHead(200, h); return res.end(JSON.stringify({ version: "test", now: Math.floor(Date.now() / 1000), killSwitch: false, bots: [], micro: MICRO.micro, swing: SWING.overview })); }
        if (u.pathname === "/api/swing") { res.writeHead(200, h); return res.end(JSON.stringify({ now: Math.floor(Date.now() / 1000), bots: SWING.bots })); }
        if (u.pathname.startsWith("/api/swing/")) { res.writeHead(200, h); return res.end(JSON.stringify(SWING.detail)); }
        if (u.pathname.startsWith("/api/micro/")) { const x = MICRO.detail[u.pathname.split("/").pop()]; res.writeHead(x ? 200 : 404, h); return res.end(JSON.stringify(x || { error: "unbekannt" })); }
        if (u.pathname === "/api/trades") { res.writeHead(200, h); return res.end(JSON.stringify({ trades: [], bots: [] })); }
        if (u.pathname === "/api/flow") { res.writeHead(200, h); return res.end(JSON.stringify({ error: "Order Flow nicht im Test-Server" })); }
        if (u.pathname !== "/api/bars") { res.writeHead(404, h); return res.end('{"error":"nicht im Test-Server"}'); }
        const k = await (await fetch(`https://data-api.binance.vision/api/v3/klines?symbol=PAXGUSDT&interval=${IV[u.searchParams.get("tf")]}&limit=${Math.min(1000, +u.searchParams.get("n") || 300)}`)).json();
        res.writeHead(200, h); res.end(JSON.stringify({ source: "Test (PAXG)", bars: k.map((a) => ({ time: a[0] / 1000, open: +a[1], high: +a[2], low: +a[3], close: +a[4], volume: +a[5] })) }));
      } catch (e) { res.writeHead(502, h); res.end(JSON.stringify({ error: String(e.message || e) })); }
    }).listen(0, () => ok(srv));
  });
}
const URL = "file://" + path.resolve(__dirname, "../../../docs/app/index.html");
let failed = 0;
const check = (name, ok, info) => { console.log(`${ok ? "✓" : "✗"} ${name}${info ? " – " + info : ""}`); if (!ok) failed++; };

(async () => {
  const browser = await chromium.launch(process.env.HTTPS_PROXY ? { proxy: { server: process.env.HTTPS_PROXY, bypass: "localhost,127.0.0.1" } } : {});
  MICRO = await microFixture(); SWING = await swingFixture();
  const srv = await testServer(), SRV = `http://localhost:${srv.address().port}`;
  const withServer = (c) => c.addInitScript((u) => { try { if (!localStorage.getItem("toi.server.v1")) localStorage.setItem("toi.server.v1", JSON.stringify({ url: u, token: "" })); } catch (e) { /* leer */ } }, SRV);
  // ── Desktop ──
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" }); await withServer(ctx);
  const page = await ctx.newPage(); const errs = [];
  page.on("pageerror", (e) => errs.push(e.message)); page.on("console", (m) => m.type() === "error" && errs.push(m.text()));
  page.on("dialog", (d) => d.accept());
  await page.goto(URL + "#chart");
  await page.waitForFunction(() => window.__TOI_APP__ && window.__TOI_APP__.lastRun, null, { timeout: 90000 });
  const a = await page.evaluate(() => { const x = window.__TOI_APP__; const r = x.lastRun.rows.at(-1); return { worker: x.worker, rows: x.lastRun.rows.length, grade: r.grade, levels: r.levelsL, valid: x.valid }; });
  check("Chart lädt echte Kerzen und rechnet im Web Worker", a.rows > 300 && a.worker, `${a.rows} Kerzen`);
  check("Signalstufe ist eine der fünf Stufen", ["STRONG BUY", "BUY", "WAIT", "SELL", "STRONG SELL"].includes(a.grade), a.grade);
  check("TP1–TP4 vorhanden", ["tp1", "tp2", "tp3", "tp4"].every((k) => Number.isFinite(a.levels[k])));
  check("Kerzen-Prüfung ohne ungültige OHLC", a.valid && a.valid.invalid === 0 && a.valid.duplicates === 0, `fehlend ${a.valid && a.valid.missing}`);
  await page.waitForFunction(() => ["open"].includes(window.__TOI_APP__.conn.state), null, { timeout: 30000 }).catch(() => {});
  const pill = await page.textContent("#dataTxt");
  check("Datenstatus sichtbar und ehrlich", /LIVE|DELAYED|STALE|OFFLINE|INVALID|RECOVERING/.test(pill), pill);
  check("Begründung zeigt Dafür/Dagegen/Ungültig", /Dafür/.test(await page.textContent("#explain")) && /Ungültig/.test(await page.textContent("#explain")));
  // Indikator-Schalter
  await page.click("#btnLayers"); await page.waitForTimeout(200);
  check("Ebenen-Knopf öffnet die Indikator-Auswahl", await page.evaluate(() => document.getElementById("indChips").classList.contains("open")));
  await page.click('[data-ind="ema9"]'); await page.waitForTimeout(300);
  check("Indikator-Schalter speichert Zustand", (await page.evaluate(() => window.__TOI_APP__.settings.ind.ema9)) === false);
  await page.click('[data-ind="ema9"]');
  // Timeframe-Wechsel 1W
  await page.click('#tfSeg [data-tf="604800"]');
  await page.waitForFunction(() => { const r = window.__TOI_APP__.lastRun.rows; return r.length > 2 && r.at(-1).time - r.at(-2).time >= 604800; }, null, { timeout: 60000 });
  check("Timeframe 1W lädt", true);
  await page.click('#tfSeg [data-tf="300"]');
  await page.waitForFunction(() => { const r = window.__TOI_APP__.lastRun.rows; return r.at(-1).time - r.at(-2).time === 300; }, null, { timeout: 60000 });
  // Live-Tick (simuliert NUR für die Darstellung, keine Daten werden verändert gespeichert)
  const before = await page.evaluate(() => window.__TOI_APP__.bars.length);
  // Radar
  await page.evaluate(() => window.__TOI_APP__.go("radar"));
  await page.waitForFunction(() => window.__TOI_APP__.radar.length >= 8, null, { timeout: 240000 }).catch(() => {});
  const radar = await page.evaluate(() => window.__TOI_APP__.radar.map((e) => ({ s: e.status, g: e.grade, sc: e.score, sl: e.sl, en: e.entry, d: e.dir })));
  check("Radar liefert Einträge", radar.length >= 8, `${radar.length} Einträge`);
  check("Radar: Stop auf der richtigen Seite", radar.every((e) => !Number.isFinite(e.sl) || (e.d === 1 ? e.sl < e.en : e.sl > e.en)));
  const gov = await page.evaluate(() => window.__TOI_APP__.radar.map((e) => ({ gov: e.gov, st: e.strategyStatus, id: e.strategyId, tradable: e.tradable })));
  check("Radar: jeder Eintrag hat Governance-Status", gov.every((g) => ["TRIGGERED", "ACTIVE", "SETUP", "WATCH", "WAIT", "BLOCKED", "INVALIDATED", "EXPIRED"].includes(g.gov)));
  check("Radar: nicht validierte Strategien sind nie handelbar", gov.every((g) => !g.tradable || ["PAPER_TEST", "PROVISIONAL"].includes(g.st)), gov.filter((g) => g.tradable).map((g) => g.id + ":" + g.st).join(","));
  await page.click("#rBody tr[data-k]");
  await page.waitForTimeout(1500);
  check("Radar-Eintrag öffnet Chart + Detail", (await page.evaluate(() => document.querySelector("#v-chart").classList.contains("on"))));
  // Konto, Statistik, Daten
  for (const v of ["konto", "stats", "data", "strat", "risk", "dash"]) { await page.evaluate((v) => window.__TOI_APP__.go(v), v); await page.waitForTimeout(700); }
  check("Übersicht zeigt Entscheidung (Kandidat oder KEIN TRADE)", /KEIN TRADE|Paper-Kandidat/.test(await page.textContent("#dHero")), (await page.textContent("#dHero")).slice(0, 80));
  await page.evaluate(() => window.__TOI_APP__.go("strat")); await page.waitForTimeout(500);
  check("Strategien: Registry und Lab-Ergebnisse sichtbar", (await page.$$("#regBody tr")).length >= 5 && (await page.$$("#labBody tr[data-lab]")).length >= 20);
  await page.click("#labBody tr[data-lab]"); await page.waitForTimeout(300);
  check("Strategien: Lab-Detail mit Gate", /Gate/.test(await page.textContent("#labDetail")));
  await page.evaluate(() => window.__TOI_APP__.go("risk")); await page.waitForTimeout(300);
  check("Risiko: Grenzen sichtbar", /Drawdown-Limit/.test(await page.textContent("#riskLimits")));
  await page.click("#ksBtn"); const ks1 = await page.evaluate(() => window.__TOI_APP__.settings.killSwitch);
  await page.click("#ksBtn"); const ks2 = await page.evaluate(() => window.__TOI_APP__.settings.killSwitch);
  check("Risiko: Kill-Switch schaltet", ks1 === true && ks2 === false);
  // ── MEGAMIND ──
  await page.evaluate(() => window.__TOI_APP__.go("chart")); await page.waitForTimeout(500);
  await page.click("#mmFab"); await page.waitForTimeout(200);
  check("MEGAMIND: Roboter öffnet das Panel", await page.isVisible("#mmPanel"));
  await page.click('#mmPanel [data-mm="START"]');
  await page.waitForFunction(() => window.__TOI_APP__.megamind.state.log.some((l) => l.step === "NEXT SCAN"), null, { timeout: 120000 });
  const mm = await page.evaluate(() => { const s = window.__TOI_APP__.megamind.state; return { mode: s.mode, steps: [...new Set(s.log.map((l) => l.step))], ranked: s.learn.ranking.filter((r) => r.rank).length, logTimes: s.log.every((l) => l.t > 1.7e9) }; });
  check("MEGAMIND: START → echter Scan-Zyklus mit allen Kernschritten", mm.mode === "RUNNING" && ["DATA CHECK", "MARKET SCAN", "REGIME DETECTION", "PATTERN DETECTION", "POSITION MANAGEMENT", "STRATEGY SELECTION", "STRATEGY RE-RANKING", "NEXT SCAN"].every((x) => mm.steps.includes(x)), mm.steps.join(","));
  check("MEGAMIND: Rangliste und echte Zeitstempel im Log", mm.ranked > 0 && mm.logTimes, `${mm.ranked} Strategien im Ranking`);
  await page.click('#mmPanel [data-mm="PAUSE"]');
  check("MEGAMIND: PAUSE", (await page.evaluate(() => window.__TOI_APP__.megamind.state.mode)) === "PAUSED");
  await page.reload(); await page.waitForFunction(() => window.__TOI_APP__ && window.__TOI_APP__.lastRun, null, { timeout: 90000 });
  const rs = await page.evaluate(() => { const s = window.__TOI_APP__.megamind.state; return { mode: s.mode, restart: s.log.some((l) => /Neustart/.test(l.msg)) }; });
  check("MEGAMIND: Zustand übersteht Neuladen (Persistenz)", rs.mode === "PAUSED" && rs.restart, JSON.stringify(rs));
  await page.click("#mmFab"); await page.click('#mmPanel [data-mm="STOP"]'); await page.waitForTimeout(200);
  check("MEGAMIND: STOP", (await page.evaluate(() => window.__TOI_APP__.megamind.state.mode)) === "STOPPED");
  for (const tab of ["setup", "trade", "perf", "strat", "risk", "analysis", "learn"]) { await page.click(`#mmPanel [data-tab="${tab}"]`); await page.waitForTimeout(80); }
  await page.click('#mmPanel [data-tab="micro"]'); await page.waitForTimeout(400);
  const mt = await page.textContent("#mmBody");
  check("MEGAMIND Micro-Scalper: Konto, Markt, Signal, Performance, Learning; LIVE gesperrt", ["Konto", "Markt", "Signal", "Performance", "Learning", "Offene Position", "gesperrt", "Protokoll", "Warum (kein) Trade", "Handelsfrequenz", "FORMING", "Vergleich Stand 4.23", "5 / 10 / 15 Trades"].every((w) => mt.includes(w)), mt.slice(0, 80));
  await page.click('#mmPanel [data-micro="1"]'); await page.waitForTimeout(200);
  check("MEGAMIND Micro-Scalper: Wechsel auf EUR/USD (vor Multi-Markt-Prüfung)", /EUR\/USD/.test(await page.textContent("#mmBody")));
  await page.click('#mmPanel [data-tab="swing"]'); await page.waitForTimeout(800);
  const st = await page.textContent("#mmBody");
  check("MEGAMIND Multi-Markt: Konto, Positionen, NO-TRADE-Gründe, Prüfung, Märkte; gesperrt; nicht gewinnsicher", ["Konto", "Offene Positionen", "Warum (kein) Trade", "Strategie-Prüfung", "Märkte und Daten", "Daytrading", "Swingtrading", "GESPERRT", "keine Strategie ist gewinnsicher", "Donchian-Trend"].every((w) => st.includes(w)), ["Konto", "Offene Positionen", "Warum (kein) Trade", "Strategie-Prüfung", "Märkte und Daten", "Daytrading", "Swingtrading", "GESPERRT", "keine Strategie ist gewinnsicher", "Donchian-Trend"].filter((w) => !st.includes(w)).join(", ") + " fehlt");
  await page.click('#mmPanel [data-swing="1"]'); await page.waitForTimeout(800);
  const st2 = await page.textContent("#mmBody"); check("MEGAMIND Multi-Markt: Wechsel auf Swingtrader mit Trade-Journal", /Trade-Journal/.test(st2) && /4h/.test(st2), st2.slice(0, 200));
  await page.click('#mmPanel [data-tab="micro"]'); await page.waitForTimeout(200);
  await page.click('#mmPanel [data-tab="learn"]'); await page.waitForTimeout(80);
  check("MEGAMIND: ADAPTIVE LEARNING sichtbar", /ADAPTIVE LEARNING/.test(await page.textContent("#mmBody")));
  await page.click('#mmPanel [data-mm="DRAW"]'); await page.waitForTimeout(1500);
  const dw = await page.evaluate(() => { const d = window.__TOI_APP__.drawings; if (!d) return null; const p = d.patterns[0]; const q = p ? p.points[Math.min(1, p.points.length - 1)] : null; return { n: d.patterns.length, first: q ? { i: q.i, p: q.p } : null }; });
  check("MEGAMIND: Formationen im Chart gezeichnet (max. 3, nicht überladen)", dw && dw.n >= 1 && dw.n <= 3, dw && dw.n + " Formationen");
  await page.click("#mmClose");
  if (dw && dw.first) {
    const pt = await page.evaluate((q) => window.__TOI_APP__.screenPoint(q.i, q.p), dw.first);
    if (pt) { await page.mouse.click(pt.x, pt.y); await page.waitForTimeout(400); }
    const open = await page.evaluate(() => document.getElementById("dlgPat").open);
    const txt = open ? await page.textContent("#patDlgBody") : "";
    check("MEGAMIND: Klick auf Formation im Chart zeigt Regeln und Trade-Begründung", open && /Regeln/.test(txt) && /Trade ausgelöst oder blockiert/.test(txt), pt ? "" : "Punkt außerhalb des sichtbaren Bereichs");
    if (open) await page.click("#dlgPat button");
  }
  await page.evaluate(() => window.__TOI_APP__.go("pat")); await page.waitForTimeout(600);
  check("Pattern Library: 18 Formationen mit Diagramm", (await page.$$("#patLib .patCard svg")).length === 18);
  await page.click('#patLib .patCard[data-type="double-top"]'); await page.waitForTimeout(300);
  const det = await page.textContent("#patDetail");
  check("Pattern Library: Detailkarte mit Regeln, Erkennung und Lab-Ergebnis", /Erkennungsregeln/.test(det) && /Historische Erkennung/.test(det) && /Als Strategie getestet/.test(det));
  // ── Seitenleiste, Bereichsumschalter, Bots ──
  check("Seitenleiste als Icon-Schiene mit Logo (Desktop)", await page.evaluate(() => { const n = document.getElementById("nav").getBoundingClientRect(); return n.left >= 0 && n.width >= 60 && n.width <= 100 && !!document.querySelector("#nav .logoSvg"); }));
  await page.click("#navToggle"); await page.waitForTimeout(400);
  check("Seitenleiste lässt sich breit ausklappen", await page.evaluate(() => document.getElementById("nav").getBoundingClientRect().width > 200));
  await page.click("#navToggle"); await page.waitForTimeout(400);
  await page.evaluate(() => window.__TOI_APP__.go("dash")); await page.waitForTimeout(800);
  check("Startseite: Konto-Übersicht mit Kontostand, 8 Kennzahlen und Historie", await page.evaluate(() => !document.getElementById("dtAcct").hidden && /€/.test(document.getElementById("dhBal").textContent) && document.querySelectorAll("#dhKpis .kpi").length === 8 && !!document.querySelector("#dhHist th")));
  await page.click('#dhTabs [data-dt="trade"]'); await page.waitForTimeout(400);
  check("Startseite: Tab Trading-Übersicht zeigt die bisherigen Karten", await page.evaluate(() => document.getElementById("dtAcct").hidden && !document.getElementById("dtTrade").hidden));
  await page.click('#dhTabs [data-dt="acct"]'); await page.evaluate(() => window.__TOI_APP__.go("pat")); await page.waitForTimeout(600);
  await page.click('#areaSw [data-area="BTC"]'); await page.waitForTimeout(1500);
  const btc = await page.evaluate(() => ({ m: window.__TOI_APP__.settings.market, chips: [...document.querySelectorAll("#mkts [data-m]")].map((b) => b.dataset.m), view: document.querySelector(".view.on") && document.querySelector(".view.on").id }));
  check("Umschalter BITCOIN: nur Krypto-Instrumente, Ansicht bleibt", btc.m === "BTC" && btc.chips.every((x) => x === "BTC" || x === "ETH") && btc.view === "v-pat", JSON.stringify(btc));
  await page.click('#areaSw [data-area="GOLD"]'); await page.waitForTimeout(1500);
  check("Umschalter GOLD: Gold-Instrumente (PAXG/XAUT getrennt) + EUR/USD (Vorgabe 14.12.)", await page.evaluate(() => window.__TOI_APP__.settings.market === "GOLD" && [...document.querySelectorAll("#mkts [data-m]")].every((b) => ["GOLD", "XAUT", "EURUSD"].includes(b.dataset.m)) && !!document.querySelector("#mkts [data-m=EURUSD]")));
  await page.click('#nav [data-view="bots"]'); await page.waitForTimeout(500);
  check("Bots-Seite: mit (Test-)Server verbunden, Bot-Liste wird angezeigt", (await page.$("#botGrid")) !== null && !(await page.isVisible("#botsSetup")));
  check("Bots-Seite: zwei Micro-Scalper-Karten in USD", await page.evaluate(() => document.querySelectorAll('#botGrid [data-micro="1"]:not([data-swingc])').length === 2 && /50,00 \$/.test(document.getElementById("botGrid").textContent)));
  check("Bots-Seite: zwei MEGAMIND-Multi-Markt-Karten (Daytrader, Swingtrader)", await page.evaluate(() => document.querySelectorAll('#botGrid [data-swingc="1"]').length === 2 && /Swingtrading/.test(document.getElementById("botGrid").textContent)));
  await page.evaluate(() => window.__TOI_APP__.go("data")); await page.waitForTimeout(300);
  check("Datenlage zeigt Gold-Quellenvergleich", /PAXG/.test(await page.textContent("#dqCross")) || /Warte/.test(await page.textContent("#dqCross")));
  check("Keine Konsolenfehler (Desktop)", errs.length === 0, errs.join(" | "));
  await ctx.close();
  // ── Mobil / iPad ──
  for (const [name, dev] of [["iPad hoch", devices["iPad Pro 11"]], ["iPhone", devices["iPhone 13"]]]) {
    const c = await browser.newContext({ ...dev, reducedMotion: "reduce" }); await withServer(c); const p = await c.newPage(); const e2 = [];
    p.on("pageerror", (e) => e2.push(e.message));
    await p.goto(URL + "#dash");
    await p.waitForFunction(() => window.__TOI_APP__.lastRun, null, { timeout: 90000 });
    let overflow = false;
    for (const v of ["dash", "chart", "radar", "konto", "stats", "data", "strat", "risk", "pat", "bots"]) { await p.evaluate((v) => window.__TOI_APP__.go(v), v); await p.waitForTimeout(400); overflow = overflow || (await p.evaluate(() => document.documentElement.scrollWidth > innerWidth + 1)); }
    const hidden = await p.evaluate(() => document.getElementById("nav").getBoundingClientRect().right <= 1);
    await p.click("#btnMenu"); await p.waitForTimeout(450);
    const shown = await p.evaluate(() => { const r = document.getElementById("nav").getBoundingClientRect(); return r.left >= -1 && r.right > 150; });
    await p.click('#nav [data-view="radar"]'); await p.waitForTimeout(450);
    const closed = await p.evaluate(() => document.getElementById("nav").getBoundingClientRect().right <= 1 && document.getElementById("v-radar").classList.contains("on"));
    check(`${name}: kein horizontaler Überlauf; Seitenleiste als ausklappbares Menü`, !overflow && hidden && shown && closed, JSON.stringify({ overflow, hidden, shown, closed }));
    await p.click("#mmFab"); await p.waitForTimeout(200);
    const lay = await p.evaluate(() => { const f = document.getElementById("mmFab").getBoundingClientRect(), pn = document.getElementById("mmPanel").getBoundingClientRect(); return { fabInside: f.right <= innerWidth && f.bottom <= innerHeight, panelInside: pn.left >= 0 && pn.right <= innerWidth + 1 && pn.bottom <= f.top + 1 }; });
    check(`${name}: MEGAMIND-Roboter sichtbar, Panel passt auf den Bildschirm`, lay.fabInside && lay.panelInside, JSON.stringify(lay));
    check(`${name}: keine Fehler`, e2.length === 0, e2.join(" | "));
    await c.close();
  }
  await browser.close(); srv.close();
  console.log(failed ? `\n${failed} Prüfung(en) fehlgeschlagen` : "\nAlle E2E-Prüfungen bestanden");
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
