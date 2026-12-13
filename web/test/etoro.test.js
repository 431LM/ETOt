/* eToro-Datenquelle (Gold Non Expiry): tolerantes Lesen, Wochenend-Regeln, keine Schlüssel im Repository */
"use strict";
const test = require("node:test");
const assert = require("node:assert");
const fs = require("fs"), path = require("path");
const ET = require("../../server/etoro.js");

test("Kerzen in verschiedenen Antwortformen → aufsteigend, auf das Raster gelegt, ungültige verworfen", () => {
  const a = ET.parseCandles({ interval: "OneMinute", candles: [{ instrumentId: 18, candles: [
    { fromDate: "2026-12-05T14:12:00Z", open: 3780.1, high: 3781, low: 3780, close: 3780.5, volume: 3 },
    { fromDate: "2026-12-05T14:11:00Z", open: 3779.5, high: 3780.2, low: 3779.4, close: 3780.1, volume: 2 },
    { fromDate: "2026-12-05T14:10:00Z", open: 3779, high: 3778, low: 3779.5, close: 3779.5 } ] }] }, 60);
  assert.equal(a.length, 2, "Kerze mit High < Low verworfen");
  assert.ok(a[0].time < a[1].time); assert.equal(a[1].time % 60, 0); assert.equal(a[1].close, 3780.5);
  const b = ET.parseCandles([{ Date: 1796479860000, Open: "1", High: "2", Low: "0.5", Close: "1.5" }], 60);
  assert.equal(b[0].time, 1796479860); assert.equal(b[0].high, 2);
  assert.throws(() => ET.parseCandles({ foo: [{ bar: 1 }] }, 60), /keine Kerzen/);
});

test("Instrument-Suche: GOLD wird per internalSymbolFull gefunden, Header mit beiden Schlüsseln und Request-ID", async () => {
  process.env.ETORO_API_KEY = "test-a"; process.env.ETORO_USER_KEY = "test-b"; ET.state.instrumentId = null;
  const seen = [];
  const f = async (url, o) => { seen.push({ url, h: o.headers }); return { ok: true, json: async () => ({ items: [{ instrumentId: 17, internalSymbolFull: "GOLDX" }, { instrumentId: 18, internalSymbolFull: "GOLD", instrumentDisplayName: "Gold (Non Expiry)" }] }) }; };
  assert.equal(await ET.goldId(f), 18);
  assert.ok(/market-data\/search\?internalSymbolFull=GOLD/.test(seen[0].url));
  assert.equal(seen[0].h["x-api-key"], "test-a"); assert.equal(seen[0].h["x-user-key"], "test-b"); assert.ok(/^[0-9a-f-]{36}$/.test(seen[0].h["x-request-id"]));
  delete process.env.ETORO_API_KEY; delete process.env.ETORO_USER_KEY; ET.state.instrumentId = null;
});

test("Ohne Schlüssel bleibt eToro aus; keine eToro-Schlüssel im Repository", () => {
  assert.equal(ET.enabled(), false);
  for (const f of ["server/bots.json", "deploy/install.sh", "server/etoro.js", "server/worker.js"]) assert.ok(!/ETORO_(API|USER)_KEY=\S{8,}/.test(fs.readFileSync(path.join(__dirname, "../..", f), "utf8")), f);
});

test("Tagesende mit eToro-Quelle (24/7): Daytrading – flat 21:30–23:00 UTC (wie im Backtest), sonst handeln, solange frische Kerzen kommen", () => {
  const W = require("../../server/worker.js"), at = (s) => Date.parse(s) / 1000;
  assert.equal(W.dayEnd("GOLD", at("2026-12-05T14:00:00Z"), true, true), false, "Samstag, eToro liefert → handeln");
  assert.equal(W.dayEnd("GOLD", at("2026-12-03T21:30:00Z"), true, true), true, "21:30 UTC → Tagesende (Daytrading)");
  assert.equal(W.dayEnd("GOLD", at("2026-12-03T22:59:00Z"), true, true), true, "bis 23:00 UTC keine Einstiege");
  assert.equal(W.dayEnd("GOLD", at("2026-12-03T23:00:00Z"), true, true), false, "ab 23:00 UTC neuer Handelstag");
  assert.equal(W.dayEnd("GOLD", at("2026-12-03T20:00:00Z"), true, true), false, "werktags 20:00 → handeln");
  assert.equal(W.dayEnd("GOLD", at("2026-12-05T14:00:00Z"), true, false), true, "keine frischen Kerzen → flat");
  assert.equal(W.dayEnd("GOLD", at("2026-12-05T14:00:00Z"), false, true), true, "Binance-Quelle (nur auf Wunsch): Wochenende geschlossen wie bisher");
});

test("Gold ohne eToro-Schlüssel: Übergang über PAXG (24/7, gekennzeichnet); mit Schlüsseln eToro", async () => {
  const W = require("../../server/worker.js");
  delete process.env.ETORO_API_KEY; delete process.env.ETORO_USER_KEY; W.feeds.clear();
  const f = await W.feed("GOLD", 300); assert.equal(f.source, "paxg");
  process.env.ETORO_API_KEY = "x"; process.env.ETORO_USER_KEY = "y";
  const ET = require("../../server/etoro.js"); ET.state.instrumentId = 18;
  const orig = global.fetch; global.fetch = async () => ({ ok: true, json: async () => ({ candles: [{ candles: [{ fromDate: new Date(Math.floor(Date.now() / 300000) * 300000).toISOString(), open: 1, high: 2, low: 0.5, close: 1.5 }] }] }) });
  try { const g = await W.feed("GOLD", 300); assert.equal(g.source, "etoro", "Schlüssel da → automatisch eToro"); assert.equal(g.bars.length, 1, "Historie neu, keine PAXG-Kerzen gemischt"); }
  finally { global.fetch = orig; delete process.env.ETORO_API_KEY; delete process.env.ETORO_USER_KEY; ET.state.instrumentId = null; W.feeds.clear(); }
});

test("Alle Charts über eToro: BTC/ETH werden per Symbol gesucht, Kerzen je Instrument abgerufen", async () => {
  process.env.ETORO_API_KEY = "test-a"; process.env.ETORO_USER_KEY = "test-b";
  const seen = [];
  const f = async (url) => { seen.push(url); if (/search/.test(url)) return { ok: true, json: async () => ({ items: [{ instrumentId: 100000, internalSymbolFull: "BTC" }, { instrumentId: 100001, internalSymbolFull: "ETH" }] }) };
    return { ok: true, json: async () => ({ candles: [{ fromDate: "2026-12-13T10:00:00Z", open: 1, high: 2, low: 0.5, close: 1.5 }] }) }; };
  const b = await ET.candles(3600, 10, f, "BTC"); assert.equal(b.length, 1);
  assert.ok(/internalSymbolFull=BTC/.test(seen[0])); assert.ok(/instruments\/100000\/history\/candles\/desc\/OneHour\/10/.test(seen[1]));
  await ET.candles(3600, 10, f, "ETH"); assert.ok(seen.some((u) => /instruments\/100001\//.test(u)));
  delete process.env.ETORO_API_KEY; delete process.env.ETORO_USER_KEY;
  const app = fs.readFileSync(path.join(__dirname, "../js/app.js"), "utf8");
  assert.match(app, /\(mid === "BTC" \|\| mid === "ETH"\) && serverUrl\(\)\) return etoroSource\(m\)/, "Website: BTC/ETH über den TOI-Server");
});
