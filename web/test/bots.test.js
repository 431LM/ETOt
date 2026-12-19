/* Bot-Regeln (Risiko am SL, 3 R netto, Hebel/Margin/Liquidation), Evidenz-Modus und Server-API (node --test) */
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const path = require("path"), os = require("os"), fs = require("fs"), http = require("http");
const R = require("../js/risk.js");
const Lab = require("../js/lab.js");
const MM = require("../js/megamind.js");
const TOI = require("../toi-engine.js");

const T = Date.UTC(2026, 11, 2, 12) / 1000;
const acct = (bal) => ({ balance: bal, peak: bal, open: [], closed: [], eurusd: 1.08 });
const BOT = (lev, riskPct) => ({ riskPct, maxRiskPct: 3, minRR: 2.999, maxLeverage: lev, maxExposurePct: lev * 100, isolatedMargin: true });

test("Verlust am SL: 1 % = 10 €, 2 % = 20 €, 3 % = 30 € bei 1.000 €; mehr als 3 % wird auf 3 % begrenzt", () => {
  for (const [rp, eur] of [[1, 10], [2, 20], [3, 30], [5, 30], [10, 30]]) {
    const r = R.evaluate({ dir: 1, entry: 3650, sl: 3636, targets: [3700], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(1000), BOT(100, rp));
    assert.ok(r.ok, r.reasons.join(";")); assert.ok(Math.abs(r.sizing.riskEur - eur) < 1e-9, `${rp} % → ${r.sizing.riskEur}`);
  }
});

test("Ziel muss ≥ 3 R NACH Kosten sein – sonst kein Trade", () => {
  const dist = 14, cpu = 0.45 + 0.2, ok3 = 3650 + 3 * (dist + cpu) + cpu, below = 3650 + 2.9 * (dist + cpu) + cpu;
  assert.ok(R.evaluate({ dir: 1, entry: 3650, sl: 3650 - dist, targets: [ok3], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(1000), BOT(100, 1)).ok);
  const r = R.evaluate({ dir: 1, entry: 3650, sl: 3650 - dist, targets: [below], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(1000), BOT(100, 1));
  assert.ok(!r.ok && r.reasons.some((x) => /Chance\/Risiko/.test(x)));
});

test("Hebel dynamisch: Gold nie über 100×, BTC nie über 2×; Liquidation ≥ 2× Stopabstand jenseits des Einstiegs; Risiko sinkt, steigt nie", () => {
  // enger Gold-Stop (1m): hoher Hebel nötig → begrenzt durch Liquidationsabstand, nicht erzwungen
  const g = R.evaluate({ dir: 1, entry: 3650, sl: 3648, targets: [3700], time: T, dataStatus: "LIVE" }, acct(1000), Object.assign(BOT(100, 3), { maxCostR: 9 }));
  assert.ok(g.sizing.leverageSet <= 100); assert.ok(3650 - g.sizing.liqPrice >= 2 * 2 - 1e-9, "Liquidation weit genug weg");
  assert.ok(g.sizing.riskEur <= 30 + 1e-9);
  // BTC: enger Stop würde > 2× brauchen → Position verkleinert, Risiko < Vorgabe
  const b = R.evaluate({ dir: 1, entry: 60000, sl: 59900, targets: [61000], commissionPct: 0, time: T, dataStatus: "LIVE" }, acct(1000), Object.assign(BOT(2, 1), { maxCostR: 9 }));
  assert.ok(b.sizing.leverageSet <= 2); assert.ok(b.sizing.riskEur < 10, "Risiko gesunken"); assert.ok(b.warnings.length > 0);
  // Short: Liquidation liegt über dem Einstieg
  const s = R.evaluate({ dir: -1, entry: 3650, sl: 3664, targets: [3600], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(1000), BOT(100, 1));
  assert.ok(s.ok && s.sizing.liqPrice > 3664);
});

test("3R-Strategieversionen: Ziel ergibt nach Kosten genau 3 R", () => {
  const bars = TOI.demoBars(3000, 3600, 4, 1_700_006_400), cost = { spread: 0.45, slippage: 0.1 };
  const st = Lab.STRATEGIES["turtle-donchian-3r"], w = st.prepare(bars, st.defaults, { tf: 3600, cost });
  let checked = 0;
  for (let i = 60; i < bars.length && checked < 5; i++) {
    const o = st.decide(w, i, null); if (!o || o.side !== "entry") continue;
    const dist = Math.abs(bars[i].close - o.stop), cpu = 0.45 + 0.2, move = o.targets[0].r * dist;
    assert.ok(Math.abs((move - cpu) / (dist + cpu) - 3) < 1e-9); checked++;
  }
  assert.ok(checked > 0);
  for (const id of ["toi-core-3r", "turtle-donchian-3r", "rsi2-connors-3r", "turtle-soup-3r", "momentum-3r", "vwap-reversion-3r"]) assert.ok(Lab.STRATEGIES[id] && Lab.STRATEGIES[id].base);
});

test("Evidenz-Modus: Bot handelt nur bei Freigabe oder belegt positiver Evidenz nach doppelten Kosten", () => {
  assert.equal(MM.evidenceOk({ status: "PAPER_TEST" }), true);
  assert.equal(MM.evidenceOk({ n: 93, x2: 0.19, pMeanLE0: 0.07 }), true);
  assert.equal(MM.evidenceOk({ n: 94, x2: -0.04, pMeanLE0: 0.53 }), false);
  assert.equal(MM.evidenceOk({ n: 13, x2: 0.5, pMeanLE0: 0.1 }), false, "zu wenige Trades");
  assert.equal(MM.evidenceOk(null), false);
  const s = MM.newState({ tf: 3600, balance: 1000 }); s.book = "EVIDENCE"; s.only = ["turtle-donchian-3r"];
  MM.rerank(s, { now: T, evidence: { "turtle-donchian-3r": { expR: -0.2, n: 100, x2: -0.3, pMeanLE0: 0.6 } } }, "RANGE", "Test");
  assert.equal(s.learn.ranking.length, 1, "nur die Strategie des Bots");
  assert.equal(s.learn.ranking[0].state, "EXCLUDED"); assert.match(s.learn.ranking[0].stateReason, /keine positive Evidenz/);
  MM.rerank(s, { now: T, evidence: { "turtle-donchian-3r": { expR: 0.4, n: 109, x2: 0.4, pMeanLE0: 0.01, status: "PAPER_TEST" } } }, "RANGE", "Test");
  assert.equal(s.learn.ranking[0].state, "ACTIVE");
  assert.equal(MM.robotState(MM.newState({}), T), "IDLE");
});

test("Server-API: Gesundheit/Übersicht ohne Token, Steuerung nur mit Token, CORS nur für die eigene Seite", async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "toi-"));
  process.env.TOI_DATA = dir; process.env.TOI_TOKEN = "geheim123"; process.env.TOI_ORIGINS = "https://431lm.github.io";
  const W = require("../../server/worker.js");
  await new Promise((r) => W.server.listen(0, "127.0.0.1", r));
  const port = W.server.address().port;
  const req = (method, p, body, headers) => new Promise((res, rej) => {
    const q = http.request({ host: "127.0.0.1", port, method, path: p, headers: Object.assign({ "Content-Type": "application/json" }, headers || {}) }, (r) => { let d = ""; r.on("data", (c) => (d += c)); r.on("end", () => res({ code: r.statusCode, headers: r.headers, body: d ? JSON.parse(d) : null })); });
    q.on("error", rej); if (body) q.write(JSON.stringify(body)); q.end();
  });
  try {
    const h = await req("GET", "/api/health"); assert.equal(h.code, 200); assert.equal(h.body.bots, 10);
    const o = await req("GET", "/api/overview", null, { Origin: "https://431lm.github.io" });
    assert.equal(o.headers["access-control-allow-origin"], "https://431lm.github.io");
    assert.equal(o.body.bots.length, 10); assert.ok(o.body.bots.every((b) => b.balance === 100000 && b.start === 100000 && b.book === "ALWAYS" && b.tf <= 14400), "10 Bots mit 100.000 €");
    assert.equal(o.body.micro.length, 2); assert.ok(o.body.micro.every((m) => m.konto.start === 50 && m.ccy === "USD" && /gesperrt/.test(m.live)), "2 Micro-Scalper mit 50 USD, Echtgeld gesperrt");
    assert.ok(o.body.bots.every((b) => /^(GOLD|EURUSD|OIL|NSDQ100|NVDA|TSLA|AAPL)$/.test(b.market)) && o.body.markets.BTC.maxLeverage === 2 && o.body.markets.GOLD.maxLeverage === 100);
    const tr = await req("GET", "/api/trades?limit=50"); assert.equal(tr.code, 200);
    assert.equal(tr.body.bots.length, 10); assert.ok(Array.isArray(tr.body.trades) && tr.body.bots.every((b) => Number.isFinite(b.run)), "Trade-Historie mit Lauf-Nummer je Bot");
    const evil = await req("GET", "/api/overview", null, { Origin: "https://evil.example" }); assert.equal(evil.headers["access-control-allow-origin"], undefined);
    assert.equal((await req("POST", "/api/control", { cmd: "PAUSE", bot: "gold-trend" })).code, 401);
    assert.equal((await req("POST", "/api/control", { cmd: "PAUSE", bot: "gold-trend" }, { Authorization: "Bearer falsch" })).code, 401);
    const ok = await req("POST", "/api/control", { cmd: "PAUSE", bot: "gold-trend" }, { Authorization: "Bearer geheim123" }); assert.equal(ok.code, 200);
    assert.equal(W.bots.get("gold-trend").s.mode, "PAUSED");
    await req("POST", "/api/control", { cmd: "RISK", bot: "gold-trend", riskPct: 7 }, { Authorization: "Bearer geheim123" });
    assert.equal(W.bots.get("gold-trend").s.riskPct, 3, "Risiko auf 3 % begrenzt");
    await req("POST", "/api/control", { cmd: "KILL" }, { Authorization: "Bearer geheim123" }); assert.equal(W.worker.killSwitch, true);
    { // GO: offenen Trade manuell verlassen, Bot läuft weiter
      const g = W.bots.get("gold-sweep"), f = W.feeds && W.feeds.get ? W.feeds.get("GOLD|300") : null;
      assert.equal((await req("POST", "/api/control", { cmd: "EXIT", bot: "gold-sweep" })).code, 401, "GO nur mit Token");
      const ex = await req("POST", "/api/control", { cmd: "EXIT", bot: "gold-sweep" }, { Authorization: "Bearer geheim123" }); assert.equal(ex.code, 200);
      assert.ok(g.s.log.some((l) => /GO:/.test(l.msg)), "GO protokolliert"); void f;
    }
    const d = await req("GET", "/api/bot/gold-trend"); assert.equal(d.code, 200); assert.ok(Array.isArray(d.body.state.log));
    assert.ok(fs.existsSync(path.join(dir, "bot-gold-trend.json")), "Zustand persistiert");
  } finally { W.server.close(); }
});

test("Eskalation: 1. Scheitern → Lernen + Neustart, 2. Scheitern → Kill-Switch + neue Strategie, ohne Kandidaten → Bot gestoppt; Historie und Gesamt-G/V bleiben", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-momentum"), s = b.s, now = Math.floor(Date.now() / 1000);
  assert.equal(s.book, "ALWAYS", "Scalping-Bot im Dauerbetrieb");
  assert.equal(W.bots.get("gold-breakout").s.book, "ALWAYS", "alle Bots im Dauerbetrieb");
  assert.equal(W.escalate(b, now), null, "ohne Scheitern keine Eskalation");
  s.acct.positions = [{ dir: 1, riskEur: 1 }]; s.acct.balance = 85000; assert.equal(W.escalate(b, now), null, "offene Position → keine Eskalation"); s.acct.positions = [];
  s.acct.closed = [{ fillTime: now - 100, r: -1, pnlEur: -15000 }];
  assert.equal(W.escalate(b, now), "restart");
  assert.equal(s.acct.balance, 100000); assert.equal(s.esc.level, 1); assert.equal(s.esc.runs.length, 1); assert.equal(s.esc.runs[0].pnl, -15000);
  assert.equal(s.only[0], "rsi2-connors-3r", "Neustart mit derselben Strategie");
  s.acct.balance = 88000; assert.equal(W.escalate(b, now), "switch");
  assert.equal(s.only[0], "toi-core-3r"); assert.equal(s.esc.level, 0); assert.equal(s.acct.balance, 100000);
  const sum = W.botSummary(b); assert.equal(sum.run, 3); assert.equal(sum.totalPnl, -15000 - 12000, "Gesamt-G/V über alle Läufe"); assert.equal(sum.strategy, "toi-core-3r");
  assert.ok(s.log.some((l) => /Bot-Kill-Switch/.test(l.msg)));
  let guard = 0; while (!s.esc.killed && guard++ < 30) { s.acct.balance = 85000; W.escalate(b, now); }
  assert.ok(s.esc.killed); assert.equal(s.mode, "STOPPED");
  assert.equal(new Set(s.esc.tried).size, 6, "alle 6 Strategien versucht"); assert.ok(s.esc.runs.length >= 11, "jeder Lauf archiviert");
});

test("Daytrading-Tagesende: Gold 15 min vor Handelspause, Krypto ab 23:45 UTC", () => {
  const W = require("../../server/worker.js");
  const wed = Date.UTC(2026, 11, 2, 12, 0) / 1000;
  assert.equal(W.dayEnd("BTC", wed), false); assert.equal(W.dayEnd("BTC", Date.UTC(2026, 11, 2, 23, 50) / 1000), true);
  assert.equal(W.dayEnd("GOLD", wed), false, "Mittwoch Mittag offen");
  assert.equal(W.dayEnd("GOLD", Date.UTC(2026, 11, 5, 20, 50) / 1000), true, "Freitagabend vor Wochenschluss");
});

test("Research-Übernahme: beste qualifizierte (freie) Strategie + Feineinstellung, alter Lauf archiviert", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("btc-trend"), now = Math.floor(Date.now() / 1000);
  b.s.acct.positions = []; b.s.acct.closed = [{ fillTime: now - 50, r: 1, pnlEur: 1000 }]; b.s.acct.balance = 101000; b.s.esc.killed = false; b.s.only = ["toi-core-3r"];
  W.setResearch({ at: new Date().toISOString(), bots: { "btc-trend": { best: null, ranking: [{ strategy: "momentum-3r", qualified: true, params: { roc: 20 } }, { strategy: "toi-core-3r", qualified: false, failed: ["x"], params: {} }] } } });
  W.applyResearch(now);
  assert.equal(b.s.only[0], "momentum-3r"); assert.deepEqual(b.s.params["momentum-3r"], { roc: 20 });
  assert.equal(b.s.acct.balance, 100000); assert.ok(b.s.esc.runs.some((r) => r.pnl === 1000 && /Research/.test(r.reason)));
});

test("Research: keine Doppelbelegung derselben Strategie auf demselben Markt/TF", () => {
  const W = require("../../server/worker.js"), now = Math.floor(Date.now() / 1000), a = W.bots.get("gold-donchian"), b = W.bots.get("btc-breakout");
  const am = a.cfg.market; a.cfg.market = b.cfg.market; // beide Bots auf demselben Markt/TF (Test)
  a.s.only = ["toi-core-3r"]; b.s.only = ["momentum-3r"]; b.s.acct.positions = []; b.s.esc.killed = false;
  const rank = [{ strategy: "toi-core-3r", qualified: true, params: {} }, { strategy: "momentum-3r", qualified: false, failed: ["x"], params: {} }];
  W.setResearch({ at: new Date().toISOString(), bots: { "btc-breakout": { best: rank[0], ranking: rank } } });
  W.applyResearch(now);
  a.cfg.market = am;
  assert.equal(b.s.only[0], "momentum-3r", "bleibt, weil toi-core-3r auf demselben Markt/TF schon von einem anderen Bot gehandelt wird");
});

test("Einsatz-Modus (Gold): Einsatz ≤ 100 €, Hebel 20–100×, Verlust am Stop inkl. Kosten ≤ 90 % des Einsatzes, sonst kein Trade", () => {
  const L = { stakeEur: 100, levMin: 20, levMax: 100, maxLeverage: 100, maxExposurePct: 100000, minRR: 2.999 };
  for (const dist of [3, 6.4, 14, 40, 80, 160]) {
    const r = R.evaluate({ dir: 1, entry: 3650, sl: 3650 - dist, targets: [3650 + 3 * (dist + 0.65) + 0.65], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(100000), L);
    assert.ok(r.ok, `${dist}: ${r.reasons.join(";")}`);
    const k = r.sizing.stake; assert.equal(k.stakeEur, 100);
    assert.ok(k.leverage >= 20 && k.leverage <= 100, `Hebel ${k.leverage}`);
    assert.ok(k.lossAtStopEur <= 90 + 1e-9, `Verlust ${k.lossAtStopEur}`);
    assert.ok(Math.abs(r.sizing.riskEur - k.lossAtStopEur) < 1e-9);
  }
  const wide = R.evaluate({ dir: 1, entry: 3650, sl: 3450, targets: [4400], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(100000), L);
  assert.ok(!wide.ok && wide.reasons.some((x) => /Stop zu weit/.test(x)));
  const tight = R.evaluate({ dir: 1, entry: 3650, sl: 3648.5, targets: [3660], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(100000), L);
  assert.ok(!tight.ok && tight.reasons.some((x) => /Kosten/.test(x)), "Spread-Filter: zu enger Stop für die Kosten");
  const sh = R.evaluate({ dir: -1, entry: 3650, sl: 3656, targets: [3620], spread: 0.45, slippage: 0.1, time: T, dataStatus: "LIVE" }, acct(100000), L);
  assert.ok(sh.ok && sh.sizing.liqPrice > 3656, "Short: Liquidation oberhalb des Stops");
});

test("Konfiguration (13.12.): 4 Gold-Bots (Martin, Kian, RSI(2), Fibonacci), 6 Multi-Markt-Bots nur Long mit Höchst-Hebel und Beleg", () => {
  const cfg = require("../../server/bots.json"), D = require("../js/data.js"), all = cfg.bots.filter((b) => b.role !== "research"), bots = all.filter((b) => !/^megamind-/.test(b.id));
  // 17.12.: MEGAMIND Micro-Profit-Capture (ersetzt Gen 2 1h): 1m, 50 USD, Hebel ≤ 20×/30×, eigene Engine
  const mm = all.filter((b) => /^megamind-/.test(b.id) && b.engine === "micro"); assert.deepEqual(mm.map((b) => b.market).sort(), ["EURUSD", "GOLD"]);
  // 19.12.: MEGAMIND Multi-Markt (Forex + Rohstoffe): Daytrader 1h und Swingtrader 4h/1D, eigene Engine, 1.000 USD
  const sw = all.filter((b) => b.engine === "swing"); assert.deepEqual(sw.map((b) => b.horizon).sort(), ["DAY", "SWING"]); assert.ok(sw.every((b) => /^megamind-/.test(b.id) && b.capitalUsd === 1000));
  assert.ok(mm.every((b) => b.engine === "micro" && b.tf === 60 && b.capitalUsd === 50 && b.mk.lev === (b.market === "GOLD" ? 20 : 30)));
  assert.equal(bots.length, 10); assert.ok(bots.every((b) => b.stakeEur === 100 && b.levMin === b.levMax && b.mode === "always" && b.tf <= 3600));
  const gold = bots.filter((b) => b.market === "GOLD").map((b) => b.strategy).sort();
  assert.deepEqual(gold, ["fib-ote-3r", "kian-golden-ratio-3r", "martin-triangle-3r", "rsi2-connors-3r"]);
  assert.ok(bots.filter((b) => b.market === "GOLD").every((b) => b.levMax === 20 && !b.longOnly));
  const multi = bots.filter((b) => b.market !== "GOLD"); assert.deepEqual(multi.map((b) => b.market).sort(), ["AAPL", "EURUSD", "NSDQ100", "NVDA", "OIL", "TSLA"]);
  const eur = multi.find((b) => b.id === "gold-trend"); // 14.12. „aggressiver“: RSI(2) Long & Short, 100 € × 30
  assert.ok(eur.market === "EURUSD" && eur.strategy === "rsi2-connors-3r" && !eur.longOnly && eur.stakeEur === 100 && eur.levMax === 30 && eur.tf === 900 && eur.params.rsiLo === 20 && eur.lockStrategy); // 14.12. „aktiv handeln“: 15m
  for (const b of multi) {
    assert.ok(D.MARKETS[b.market] && D.MARKETS[b.market].etoro, b.market + " ist ein eToro-Markt");
    assert.ok((b.longOnly || b.id === "gold-trend") && (b.requireQualified || b.id === "gold-trend") && (b.tf === 3600 || b.id === "gold-trend") && b.resetRev === "2026-12-13-maerkte" && b.resetClearTotals, b.id);
    assert.equal(b.levMax, cfg.markets[b.market].maxLeverage, b.id + ": Höchst-Hebel des Markts");
    assert.ok(!(b.candidates || []).includes("vwap-reversion-3r") && !(b.candidates || []).includes("kian-golden-ratio-3r"), "keine Strategien, die eToro-Volumen brauchen");
  }
  assert.deepEqual(Object.fromEntries(multi.map((b) => [b.market, b.levMax])), { EURUSD: 30, OIL: 10, NSDQ100: 20, NVDA: 5, TSLA: 5, AAPL: 5 });
  assert.equal(cfg.dayTrade, true); assert.equal(cfg.stepR, true); assert.ok(bots.every((b) => b.stepR !== false));
  const keys = bots.map((b) => b.market + "|" + b.strategy + "|" + b.tf); assert.equal(new Set(keys).size, keys.length);
  const m = bots.find((b) => b.id === "gold-martin"); assert.equal(m.strategy, "martin-triangle-3r"); assert.equal(m.tf, 60); assert.ok(m.lockStrategy);
  const trade = bots.filter((b) => !b.requireQualified).map((b) => b.id).sort(); assert.deepEqual(trade, ["gold-martin", "gold-rsi", "gold-sweep", "gold-trend", "gold-vwap"], "Gold-Bots + EUR/USD (14.12.: handelt ohne Beleg)");
});

test("Golden Martin Ratio: 1m-Bot mit fester Martin-Strategie – Research tauscht nicht, 2. Scheitern → Kill-Switch ohne Strategiewechsel", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-martin"), s = b.s, now = Math.floor(Date.now() / 1000);
  assert.equal(b.cfg.name, "Golden Martin Ratio"); assert.equal(b.cfg.tf, 60); assert.equal(s.only[0], "martin-triangle-3r"); assert.equal(b.cfg.stakeEur, 100);
  const rank = [{ strategy: "toi-core-3r", qualified: true, params: {} }, { strategy: "martin-triangle-3r", qualified: false, failed: ["x"], params: { k: 2, hk: 2 } }];
  W.setResearch({ at: new Date().toISOString(), bots: { "gold-martin": { best: rank[0], ranking: rank } } });
  s.acct.positions = []; W.applyResearch(now);
  assert.equal(s.only[0], "martin-triangle-3r", "kein Wechsel trotz qualifizierter anderer Strategie"); assert.deepEqual(s.params["martin-triangle-3r"], { k: 2, hk: 2 }, "nur Feinjustierung");
  s.acct.closed = [{ fillTime: now - 100, r: -1, pnlEur: -3000 }]; s.acct.balance = 97000;
  assert.equal(W.escalate(b, now), "restart"); assert.equal(s.only[0], "martin-triangle-3r");
  s.acct.balance = 97000; assert.equal(W.escalate(b, now), "killed");
  assert.equal(s.only[0], "martin-triangle-3r", "Strategie bleibt fest"); assert.ok(s.esc.killed); assert.equal(s.mode, "STOPPED");
  assert.ok(s.log.some((l) => /Strategie ist fest/.test(l.msg)));
});

test("Reset per Konfiguration (resetRev): wartet auf offene Position, archiviert den Lauf, neues Konto, nur einmal je Revision", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-vwap"), s = b.s, now = Math.floor(Date.now() / 1000);
  assert.ok(b.cfg.resetRev, "gold-vwap hat eine Reset-Revision"); s.esc.resetRev = null;
  s.acct.closed = [{ fillTime: now - 500, r: -1.2, pnlEur: -37 }]; s.acct.balance = s.acct.start - 37; s.acct.positions = [{ seq: 9 }];
  assert.equal(W.applyReset(b, now), false, "offene Position → noch kein Reset"); assert.ok(s.log.some((l) => /angefordert/.test(l.msg)));
  s.acct.positions = []; const runs = s.esc.runs.length;
  const arch = (s.esc.archive || []).length;
  assert.equal(W.applyReset(b, now), true); assert.equal(s.esc.runs.length, 0, "Zahlen auf 0 (resetClearTotals)"); assert.equal(s.esc.archive.length, arch + runs + 1, "Läufe ins Archiv, nicht gelöscht");
  assert.equal(s.esc.archive[s.esc.archive.length - 1].trades, 1); assert.equal(W.botSummary(b).totalPnl, 0); assert.equal(s.acct.balance, s.acct.start); assert.equal(s.acct.closed.length, 0);
  assert.equal(W.applyReset(b, now), false, "dieselbe Revision nur einmal");
  for (const b of W.bots.values()) assert.ok(!b.cfg.beR && b.cfg.stepR !== false, b.cfg.id + ": R-Stufen-Regel statt Break-even");
});

test("Reset setzt die konfigurierte Strategie, auch wenn das Research vorher eine andere gewählt hatte", () => {
  const W = require("../../server/worker.js"), w = W.bots.get("gold-sweep"), s = w.s, now = Math.floor(Date.now() / 1000);
  s.esc.resetRev = null; s.esc.strategy = "toi-core-3r"; s.only = ["toi-core-3r"]; s.acct.positions = [];
  assert.equal(W.applyReset(w, now), true); assert.equal(s.only[0], "rsi2-connors-3r"); assert.equal(s.esc.strategy, undefined);
  assert.ok(s.log.some((l) => /Strategie toi-core-3r → rsi2-connors-3r/.test(l.msg)));
});

test("requireQualified: wartet ohne Beleg (keine Einstiege), handelt sobald das Research die Strategie qualifiziert", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-momentum");
  W.setResearch({ at: new Date().toISOString(), bots: {} });
  assert.match(W.waitReason(b), /Wartet auf Beleg: .*noch nicht vom Research geprüft/);
  W.setResearch({ at: new Date().toISOString(), bots: { "gold-momentum": { ranking: [{ strategy: b.s.only[0], qualified: false, failed: ["WF-Erwartungswert > 0 R"] }] } } });
  assert.match(W.waitReason(b), /besteht den Research-Test nicht \(WF-Erwartungswert > 0 R\)/);
  W.setResearch({ at: new Date().toISOString(), bots: { "gold-momentum": { ranking: [{ strategy: b.s.only[0], qualified: true, failed: [] }] } } });
  assert.equal(W.waitReason(b), null); assert.equal(W.waitReason(W.bots.get("gold-sweep")), null, "Bots ohne requireQualified handeln");
});

test("Research testet wie live: Gold ohne Sitzungsfilter (24/7) und mit R-Stufen", () => {
  const src = require("fs").readFileSync(require("path").join(__dirname, "../../server/research.js"), "utf8");
  assert.match(src, /allDay = b\.market === "GOLD" && !!cfg\.goldSource/); assert.match(src, /live\(Lab\.STRATEGIES\[id\], cfg\.stepR && b\.stepR !== false\)/);
});

test("Kian Golden Ratio: ersetzt den VWAP-Scalper, Strategie fest, keine Kandidaten, Reset", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-vwap");
  assert.equal(b.cfg.name, "Kian Golden Ratio"); assert.equal(b.cfg.strategy, "kian-golden-ratio-3r"); assert.ok(b.cfg.lockStrategy); assert.equal(b.cfg.tf, 900);
  assert.deepEqual(b.cfg.candidates, []);
  assert.ok(Lab.STRATEGIES["kian-golden-ratio-3r"] && Lab.STRATEGIES["kian-golden-ratio-3r"].base === "kian-golden-ratio");
});

test("Kian: Merkmale kausal (Kerze i ändert sich nicht durch spätere Kerzen), Fluss nur mit Taker-Volumen", () => {
  const K = Lab.STRATEGIES["kian-golden-ratio"], bars = []; let px = 3000, seed = 7; const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
  for (let i = 0; i < 800; i++) { const o = px; px *= 1 + (rnd() - 0.5) * 0.004; const v = 100 + rnd() * 50; bars.push({ time: i * 300, open: o, high: Math.max(o, px) * 1.0005, low: Math.min(o, px) * 0.9995, close: px, volume: v, tbv: v * rnd() }); }
  const a = K.features(bars.slice(0, 500)), b = K.features(bars);
  for (const k of ["sig", "kZ", "imbE", "vPct"]) assert.ok(Math.abs(a[k][499] - b[k][499]) < 1e-12, k + " ohne Vorgriff");
  assert.equal(b.flow, true); const c = K.features(bars.map(({ tbv, ...x }) => x)); assert.equal(c.flow, false);
  const st = K.prepare(bars.map(({ tbv, ...x }) => x), K.defaults, { cost: { spread: 0.45, slippage: 0.1 } });
  assert.equal(st.sigs["fluss-trend"].length + st.sigs["absorption"].length, 0, "ohne Taker-Volumen keine Fluss-Hypothesen (nichts geschätzt)");
});

test("Kian: handelt nur bewiesene Hypothesen – Beweis nur aus Signalen, deren Ausgang vorher feststand", () => {
  const K = Lab.STRATEGIES["kian-golden-ratio"], p = Object.assign({}, K.defaults), mk = (rs, doneOff) => rs.map((r, k) => ({ i: 300 + k * 10, dir: 1, stop: 99, r, done: 300 + k * 10 + doneOff }));
  const good = [], bad = []; for (let k = 0; k < 40; k++) { good.push(k % 3 === 2 ? -1 : 1.5); bad.push(k % 2 ? -1 : 0.9); }
  const st = { p, bars: [], sigs: { "bruch-fortsetzung": mk(good, 5), "bruch-umkehr": [], "kalman-ruhig": [], "fluss-trend": [], "absorption": [] } };
  const i = 300 + 40 * 10; st.sigs["bruch-fortsetzung"].push({ i, dir: 1, stop: 99, r: NaN, done: Infinity });
  const ev = K.evidence(st, "bruch-fortsetzung", i); assert.ok(ev.ok && ev.n === 40 && ev.t >= p.tMin, JSON.stringify(ev));
  const o = K.decide(st, i, null); assert.equal(o.side, "entry"); assert.match(o.tag, /bewiesen/); assert.equal(o.stepR, true);
  st.sigs["bruch-fortsetzung"] = mk(bad, 5).concat([{ i, dir: 1, stop: 99, r: NaN, done: Infinity }]);
  const o2 = K.decide(st, i, null); assert.equal(o2.side, "observe"); assert.match(o2.tag, /nicht bewiesen/);
  st.sigs["bruch-fortsetzung"] = mk(good, 1e6).concat([{ i, dir: 1, stop: 99, r: NaN, done: Infinity }]);
  assert.equal(K.evidence(st, "bruch-fortsetzung", i).n, 0, "Ausgang noch offen → zählt nicht (kein Vorgriff)");
  assert.equal(K.decide(st, i, null).side, "observe");
});

test("Fibonacci-Bot: OTE 1h mit Sweep, Strategie fest, Reset", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-rsi");
  assert.equal(b.cfg.name, "Fibonacci"); assert.equal(b.cfg.strategy, "fib-ote-3r"); assert.equal(b.cfg.tf, 3600); assert.ok(b.cfg.lockStrategy);
  assert.equal(Lab.STRATEGIES["fib-ote"].defaults.sweep, 1);
});

test("Fibonacci OTE: Einstieg nur nach Strukturbruch + Rücklauf in 0,62–0,79 mit Bestätigung, Stop hinter dem Ursprung, kein Vorgriff", () => {
  const F = Lab.STRATEGIES["fib-ote"], bars = []; let t = 0; const P = (o, h, l, c) => bars.push({ time: (t += 3600), open: o, high: h, low: l, close: c, volume: 1 });
  for (let i = 0; i < 20; i++) P(100, 100.5, 99.5, 100);            // ruhig (ATR ≈ 1)
  P(100, 103, 99.8, 102.5); P(102.5, 103.2, 101, 101.5); P(101.5, 101.8, 98, 98.5); P(98.5, 99.5, 98.2, 99); P(99, 99.6, 98.6, 99.2); P(99.2, 99.8, 98.9, 99.5); // Swing-Hoch 103,2, Tief 98
  P(99.5, 99.7, 96.5, 97.2); P(97.2, 98, 96.9, 97.8); P(97.8, 98.5, 97.5, 98.2); P(98.2, 98.8, 97.9, 98.4); // Sweep unter das Swing-Tief 98 → Ursprung 96,5
  P(98.4, 102, 98.3, 101.8); P(101.8, 105, 101.5, 104.8);           // Bruch über 103,2 (BOS), Impulshoch 105
  const bos = bars.length - 1;
  P(104.8, 104.9, 103, 103.2); P(103.2, 103.4, 99.5, 101.3);         // Rücklauf: 0,62 = 105 − 0,62·8,5 = 99,73 berührt, Schluss 101,3 ≥ 0,79-Level, aber rot → noch kein Einstieg
  P(101.3, 102.5, 100.2, 102.3);                                     // grüne Kerze: Low 100,2 > 0,62-Level → keine Berührung, kein Signal
  P(102.3, 102.4, 99.6, 100.9);                                      // berührt 0,62, schließt grün? nein (100,9 < 102,3) → kein Signal
  P(100.9, 101.6, 99.4, 101.5);                                      // berührt Zone, grün, Schluss über 0,79 → Signal
  const st = F.prepare(bars, Object.assign({}, F.defaults, { k: 2, imp: 2 }), {}), sigs = st.sig.map((x, i) => (x ? i : -1)).filter((i) => i >= 0);
  assert.deepEqual(sigs, [bars.length - 1], "genau ein Signal, erst mit Bestätigung");
  const o = st.sig[bars.length - 1]; assert.equal(o.dir, 1); assert.ok(o.stop < 96.5, "Stop unter dem Ursprung"); assert.match(o.tag, /Sweep/);
  for (let i = 0; i < bars.length; i++) { const s2 = F.prepare(bars.slice(0, i + 1), Object.assign({}, F.defaults, { k: 2, imp: 2 }), {}); assert.equal(!!s2.sig[i], !!st.sig[i], "Kerze " + i + " ohne Blick in die Zukunft"); }
  assert.ok(bos > 0);
});

test("Backtest-Daytrading (ctx.dayFlat): Position wird 21:30 UTC zur Eröffnung geschlossen, im Fenster kein Einstieg", () => {
  const bars = []; const t0 = Date.parse("2026-12-03T18:00:00Z") / 1000;
  for (let i = 0; i < 40; i++) bars.push({ time: t0 + i * 900, open: 100 + i * 0.01, high: 100.2 + i * 0.01, low: 99.9 + i * 0.01, close: 100.1 + i * 0.01, volume: 1 });
  const S = { id: "x", defaults: {}, prepare: (b) => ({ b }), decide: (st, i, pos) => (!pos && i === 2 ? { side: "entry", dir: 1, stop: 95, targets: [], maxBars: 0 } : !pos && i === 15 ? { side: "entry", dir: 1, stop: 95, targets: [], maxBars: 0 } : null) };
  const tr = Lab.backtest(S, bars, {}, { tf: 900, dayFlat: Lab.dayFlat }, {}).trades;
  assert.equal(tr.length, 1, "Einstieg um 22:00 UTC (Signal 21:45) verfällt"); assert.match(tr[0].reason, /Tagesende/);
  assert.equal(new Date(tr[0].exitTime * 1000).toISOString().slice(11, 16), "21:30");
  assert.ok(Lab.dayFlat(Date.parse("2026-12-03T21:30:00Z") / 1000) && !Lab.dayFlat(Date.parse("2026-12-03T23:00:00Z") / 1000) && !Lab.dayFlat(Date.parse("2026-12-03T21:29:00Z") / 1000));
});

test("Martin: POC/Volumenprofil nur als Messung – Käufer/Verkäufer aus Taker-Volumen, ohne Taker-Daten nichts geschätzt", () => {
  const bars = []; for (let i = 0; i < 300; i++) bars.push({ time: i * 60, open: 100, high: 100.05, low: 99.95, close: i % 2 ? 100.02 : 99.98, volume: 10, tbv: i >= 60 ? 7 : 5 });
  bars[250] = Object.assign({}, bars[250], { volume: 5000, tbv: 4000, high: 101.05, low: 100.95, close: 101 });
  const vp = Lab.volumeProfile(bars, 240), v = vp[299];
  assert.ok(Math.abs(v.poc - 101) < 0.05, "POC = Preis mit dem meisten Volumen"); assert.ok(Math.abs(v.pocBuyShare - 0.8) < 1e-9);
  assert.equal(v.bias, 1); assert.match(v.text, /Käufer \d+ % → bullish/);
  const nt = Lab.volumeProfile(bars.map(({ tbv, ...x }) => x), 240)[299]; assert.equal(nt.bias, 0); assert.match(nt.text, /keine Taker-Daten/);
});

test("Gemeinsames Konto: hält ein Bot Gold long, sind Shorts für alle Bots gesperrt (und umgekehrt); gleiche Richtung erlaubt", () => {
  const W = require("../../server/worker.js"), a = W.bots.get("gold-sweep"), b = W.bots.get("gold-rsi"), all = [...W.bots.values()];
  const saved = all.map((x) => x.s.acct.positions); for (const x of all) x.s.acct.positions = [];
  assert.equal(W.opposing(b), null, "nichts offen → nichts gesperrt");
  a.s.acct.positions = [{ dir: 1, riskEur: 5 }];
  const o = W.opposing(b); assert.equal(o.dir, -1); assert.match(o.reason, /Gold RSI Daytrader 1h long .* keine Gegenposition/);
  a.s.acct.positions = [{ dir: -1, riskEur: 5 }]; assert.equal(W.opposing(b).dir, 1, "Short offen → Long gesperrt");
  b.s.acct.positions = [{ dir: 1, riskEur: 5 }]; assert.ok(W.opposing(W.bots.get("gold-martin")).both, "Altbestand beide Richtungen → keine neuen Einstiege");
  all.forEach((x, k) => (x.s.acct.positions = saved[k]));
  // Megamind: gesperrte Richtung wird nicht eröffnet
  const MM = require("../js/megamind.js"); assert.match(require("fs").readFileSync(require("path").join(__dirname, "../js/megamind.js"), "utf8"), /ctx\.blockDir && cd\.order\.dir === ctx\.blockDir\.dir/); assert.ok(MM);
});

test("Multi-Markt-Bots: US-Aktien nur zu Börsenzeiten (New York), Long-only im Research, Marktwechsel erst nach Schließen", () => {
  const L = require("../js/lab.js"), D = require("../js/data.js"), at = (x) => Date.parse(x) / 1000;
  assert.equal(L.dayFlatFor(D.MARKETS.NVDA), L.usFlat); assert.equal(L.dayFlatFor(D.MARKETS.EURUSD), L.dayFlat);
  assert.equal(L.usFlat(at("2026-12-14T15:00:00Z")), false, "Winter: 10:00 New York → handeln");
  assert.equal(L.usFlat(at("2026-12-14T20:00:00Z")), true, "15:00 New York → flat");
  assert.equal(L.usFlat(at("2026-07-14T14:00:00Z")), false, "Sommer: 10:00 New York = 14:00 UTC");
  assert.equal(L.usFlat(at("2026-12-13T16:00:00Z")), true, "Sonntag zu");
  const W = require("../../server/worker.js"), b = W.bots.get("gold-breakout");
  assert.equal(b.cfg.market, "NVDA"); assert.equal(b.s.market, "NVDA", "ohne offene Position sofort auf dem neuen Markt");
  assert.ok(require("fs").readFileSync(require("path").join(__dirname, "../../server/research.js"), "utf8").includes("b.longOnly ? longOnly(S0) : S0"));
});

test("Multi-Markt-Bots: Research testet 1h und 15m – qualifiziert nur 15m, wechselt der Bot dorthin (ohne offene Position)", () => {
  const W = require("../../server/worker.js"), cfg = require("../../server/bots.json"), b = W.bots.get("gold-donchian"), now = Math.floor(Date.now() / 1000);
  assert.deepEqual(cfg.researchTfs, [900]);
  const tf0 = b.cfg.tf, saved = { pos: b.s.acct.positions, only: b.s.only.slice(), tf: b.s.tf };
  b.s.acct.positions = []; b.s.esc.killed = false; b.s.only = ["rsi2-connors-3r"];
  const rank = [{ strategy: "turtle-soup-3r", tf: 900, qualified: true, wfTrades: 40, wfExpR: 0.2, params: {} }, { strategy: "rsi2-connors-3r", tf: 3600, qualified: false, failed: ["WF-Trades ≥ 30"], params: {} }];
  W.setResearch({ at: new Date().toISOString(), bots: { "gold-donchian": { best: rank[0], ranking: rank } } });
  assert.match(W.waitReason(b), /Wartet auf Beleg/, "1h-Zeile zählt für den 1h-Bot");
  W.applyResearch(now);
  assert.equal(b.cfg.tf, 900); assert.equal(b.s.tf, 900); assert.equal(b.s.only[0], "turtle-soup-3r", "danach beste qualifizierte Strategie im neuen Zeitrahmen");
  assert.equal(W.waitReason(b), null, "15m-Zeile qualifiziert → handelt");
  b.cfg.tf = tf0; b.s.tf = saved.tf; b.s.acct.positions = saved.pos; b.s.only = saved.only; W.setResearch(null);
});

test("Research-Ergebnis eines anderen Markts gilt nicht (Marktwechsel 13.12.: EUR/USD-Bot darf nicht mit altem Gold-Beleg handeln)", () => {
  const W = require("../../server/worker.js"), b = W.bots.get("gold-momentum");
  assert.equal(b.cfg.market, "OIL");
  const row = { strategy: b.s.only[0], qualified: true, params: { a: 1 } };
  W.setResearch({ at: new Date().toISOString(), bots: { "gold-momentum": { market: "GOLD", tf: b.cfg.tf, best: row, ranking: [row] } } });
  assert.match(W.waitReason(b), /noch nicht vom Research geprüft/);
  W.setResearch({ at: new Date().toISOString(), bots: { "gold-momentum": { market: "OIL", tf: b.cfg.tf, best: row, ranking: [row] } } });
  assert.equal(W.waitReason(b), null, "Beleg für denselben Markt/TF zählt");
  W.setResearch(null);
});
