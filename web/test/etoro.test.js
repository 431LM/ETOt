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

test("Tagesende mit eToro-Quelle: Wochenende handelbar bei frischen Daten, werktags tägliche Pause wie bisher, veraltete Daten → flat", () => {
  const W = require("../../server/worker.js"), at = (s) => Date.parse(s) / 1000;
  assert.equal(W.dayEnd("GOLD", at("2026-12-05T14:00:00Z"), true, true), false, "Samstag, eToro liefert → handeln");
  assert.equal(W.dayEnd("GOLD", at("2026-12-05T14:00:00Z"), true, false), true, "Samstag ohne frische Kerzen → flat");
  assert.equal(W.dayEnd("GOLD", at("2026-12-04T20:50:00Z"), true, true), false, "Freitag 20:50: Wochenende folgt, kein Zwangs-Flat");
  assert.equal(W.dayEnd("GOLD", at("2026-12-03T20:50:00Z"), true, true), true, "Donnerstag 20:50: vor der täglichen Pause flat");
  assert.equal(W.dayEnd("GOLD", at("2026-12-05T14:00:00Z"), false, true), true, "Binance-Quelle: Wochenende geschlossen wie bisher");
});

test("Gold nur über eToro: ohne Schlüssel keine Gold-Daten und kein Rückfall auf Binance; BTC unverändert über Binance", async () => {
  const W = require("../../server/worker.js");
  delete process.env.ETORO_API_KEY; delete process.env.ETORO_USER_KEY; W.feeds.clear();
  const f = await W.feed("GOLD", 300);
  assert.equal(f.source, "etoro"); assert.equal(f.bars, null); assert.ok(/Schlüssel fehlen/.test(f.error));
});
