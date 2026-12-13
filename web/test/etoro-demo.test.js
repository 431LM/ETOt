"use strict";
const test = require("node:test"), assert = require("node:assert");
process.env.ETORO_API_KEY = "test-a"; process.env.ETORO_USER_KEY = "test-u";
const ET = require("../../server/etoro.js"), DEMO = require("../../server/etoro-demo.js");

function mock(world) {
  const calls = [];
  const f = async (url, init) => {
    const u = new URL(url), p = u.pathname + u.search, m = (init && init.method) || "GET", body = init && init.body ? JSON.parse(init.body) : undefined;
    calls.push({ m, p, body });
    const res = (code, j) => ({ ok: code < 300, status: code, text: async () => JSON.stringify(j), json: async () => j });
    if (p === "/api/v1/trading/info/portfolio") return res(world.real ? 200 : 403, {});
    if (p === "/api/v1/trading/info/demo/pnl") return res(200, { clientPortfolio: { credit: 1000, positions: world.positions, ordersForOpen: [] } });
    if (p.startsWith("/api/v1/market-data/instruments/rates")) return res(200, { rates: [{ instrumentID: 18, bid: 3700, ask: 3700 + world.spread }] });
    if (m === "POST" && p.endsWith("/by-amount")) { world.positions.push({ positionID: 555, orderID: 77, instrumentID: 18, isBuy: body.IsBuy, openRate: 3700.4, units: 0.5 }); return res(200, { orderForOpen: { orderID: 77 } }); }
    if (m === "POST" && p.includes("/market-close-orders/positions/")) { world.positions = world.positions.filter((x) => String(x.positionID) !== p.split("/").pop()); return res(200, {}); }
    return res(404, {});
  };
  return { f, calls };
}
const paper = (now) => ({ id: "GOLD-3600-1-1", bot: "gold-sweep", botName: "Gold RSI", seq: 1, dir: 1, entry: 3700.2, sl: 3690, tp: 3730, fillTime: now, stakeEur: 100, lev: 20, fx: 1.1 });

test("eToro-Demo: Eröffnen, Zuordnen, Schließen – nur Demo-Pfade", async () => {
  const w = { real: false, positions: [], spread: 0.4 }, { f, calls } = mock(w), d = DEMO.create({}), now = 1000;
  await d.sync({ now, enabled: true, instrumentId: 18, papers: [], fetchImpl: f }); // einschalten
  await d.sync({ now: now + 5, enabled: true, instrumentId: 18, papers: [paper(now + 4)], fetchImpl: f });
  const open = calls.find((c) => c.m === "POST");
  assert.strictEqual(open.p, "/api/v1/trading/execution/demo/market-open-orders/by-amount");
  assert.deepStrictEqual(open.body, { InstrumentID: 18, IsBuy: true, Leverage: 20, Amount: 110, IsTslEnabled: false, StopLossRate: 3690, TakeProfitRate: 3730 });
  await d.sync({ now: now + 20, enabled: true, instrumentId: 18, papers: [paper(now + 4)], fetchImpl: f });
  assert.strictEqual(d.summary().open[0].positionId, "555");
  await d.sync({ now: now + 40, enabled: true, instrumentId: 18, papers: [], fetchImpl: f }); // Bot hat geschlossen
  assert.ok(calls.some((c) => c.m === "POST" && c.p === "/api/v1/trading/execution/demo/market-close-orders/positions/555" && c.body.InstrumentId === 18 && c.body.UnitsToDeduct === null));
  await d.sync({ now: now + 60, enabled: true, instrumentId: 18, papers: [], fetchImpl: f });
  assert.strictEqual(d.summary().open.length, 0);
  assert.ok(calls.filter((c) => c.m !== "GET").every((c) => c.p.includes("/demo/")));
});

test("eToro-Demo: Echtgeld-Zugriff, Spread, alte Positionen, Kill-Switch → keine Order", async () => {
  const cases = [[{ real: true, spread: 0.4 }, {}], [{ real: false, spread: 10 }, {}], [{ real: false, spread: 0.4 }, { old: true }], [{ real: false, spread: 0.4 }, { kill: true }]];
  for (const [wv, o] of cases) {
    const w = Object.assign({ positions: [] }, wv), { f, calls } = mock(w), d = DEMO.create({});
    await d.sync({ now: 1000, enabled: true, instrumentId: 18, papers: [], fetchImpl: f });
    await d.sync({ now: 1500, enabled: true, killSwitch: !!o.kill, instrumentId: 18, papers: [paper(o.old ? 1100 : 1490)], fetchImpl: f });
    assert.ok(!calls.some((c) => c.m === "POST"), JSON.stringify(wv) + JSON.stringify(o));
  }
});

test("eToro: schreibende Aufrufe nur auf Demo-Pfaden", async () => {
  for (const p of ["/api/v1/trading/execution/market-open-orders/by-amount", "/api/v1/trading/execution/market-close-orders/positions/1", "/api/v2/trading/positions/1", "/api/v1/trading/execution/demo/../market-open-orders/by-amount"])
    await assert.rejects(ET.request("POST", p, {}, async () => { throw new Error("darf nicht senden"); }), /gesperrt/);
  ET.assertDemoWrite("POST", "/api/v1/trading/execution/demo/market-open-orders/by-amount");
});

test("eToro-Demo: Kontowert unter 50.000 $ → Kill-Switch + Auswertung je Bot", async () => {
  const w = { real: false, positions: [], spread: 0.4 }, { f } = mock(w), d = DEMO.create({ killBelow: 50000 });
  let killed = null;
  const f2 = async (url, init) => {
    const u = new URL(url);
    if (u.pathname === "/api/v1/trading/info/demo/pnl") return { ok: true, status: 200, text: async () => JSON.stringify({ clientPortfolio: { credit: w.credit, unrealizedPnL: w.upnl || 0, positions: w.positions, ordersForOpen: [] } }) };
    if (u.pathname === "/api/v1/trading/info/trade/demo/history") return { ok: true, status: 200, text: async () => JSON.stringify([{ positionId: 555, netProfit: -40000, instrumentId: 18 }, { positionId: 999, netProfit: -7000 }]) };
    return f(url, init);
  };
  w.credit = 97000;
  const args = (now, papers) => ({ now, enabled: true, instrumentId: 18, papers, fetchImpl: f2, onKill: (r) => (killed = r), paperStats: () => [{ id: "gold-sweep", name: "Gold RSI", strategy: "RSI(2)", trades: 3, wins: 1, pnl: -12.5 }] });
  await d.sync(args(1000, []));
  assert.strictEqual(d.summary().equity, 97000); assert.strictEqual(killed, null);
  await d.sync(args(1005, [paper(1004)])); await d.sync(args(1010, [paper(1004)]));
  w.positions = []; w.credit = 49000;
  await d.sync(args(1020, [paper(1004)]));
  assert.ok(killed, "Kill ausgelöst"); assert.strictEqual(killed.equity, 49000); assert.strictEqual(killed.startEquity, 97000);
  assert.strictEqual(killed.bots["gold-sweep"].demoNet, -40000); assert.strictEqual(killed.bots["gold-sweep"].paperTrades, 3); assert.strictEqual(killed.otherNet, -7000);
  killed = null; await d.sync(Object.assign(args(1030, []), { killSwitch: true })); assert.strictEqual(killed, null, "kein zweiter Kill, solange der Switch aktiv ist");
});
