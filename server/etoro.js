/* eToro Public API – Kursdaten für „GOLD (Non Expiry)“ (nur LESEN, keine Orders).
 *
 * Schlüssel kommen ausschließlich aus der Server-Umgebung (/etc/toi/env), nie aus dem Repository:
 *   ETORO_API_KEY=…   ETORO_USER_KEY=…   (in eToro mit reinen Leserechten anlegen)
 * Optional: ETORO_GOLD_ID / ETORO_BTC_ID / ETORO_ETH_ID=<instrumentId> (überspringt die Instrument-Suche), ETORO_BASE=<Basis-URL>
 * Website-Charts: GOLD, BTC und ETH kommen über /api/bars von eToro, sobald die Schlüssel gesetzt sind.
 *
 * Endpunkte (eToro Public API, Market Data):
 *   GET {BASE}/api/v1/market-data/search?internalSymbolFull=GOLD
 *   GET {BASE}/api/v1/market-data/instruments/{id}/history/candles/{direction}/{interval}/{count}
 * Header: x-api-key, x-user-key, x-request-id (UUID je Anfrage).
 * Die Antwortformate werden tolerant gelesen; bei jedem Fehler meldet das Modul den Grund und der Worker fällt auf
 * Binance (PAXG) zurück. Keine erfundenen Daten: Kerzen ohne gültige OHLC-Werte werden verworfen.
 */
"use strict";
const crypto = require("crypto");

const BASE = (process.env.ETORO_BASE || "https://public-api.etoro.com").replace(/\/+$/, "");
const INTERVAL = { 60: "OneMinute", 300: "FiveMinutes", 600: "TenMinutes", 900: "FifteenMinutes", 1800: "ThirtyMinutes", 3600: "OneHour", 14400: "FourHours", 86400: "OneDay", 604800: "OneWeek" };

const state = { instrumentId: process.env.ETORO_GOLD_ID ? +process.env.ETORO_GOLD_ID : null, instrument: null, lastOk: null, lastError: null, lastShape: null, calls: 0 };
const enabled = () => !!(process.env.ETORO_API_KEY && process.env.ETORO_USER_KEY);

/** Schreibende Aufrufe sind NUR auf Demo-Pfaden erlaubt (…/demo/…). Echtgeld-Pfade werfen, bevor etwas gesendet wird. */
const DEMO_WRITE = /^\/api\/v[123]\/trading\/(execution\/demo|demo)\/[A-Za-z0-9\-\/]+$/;
function assertDemoWrite(method, pathQ) {
  if (method === "GET") return;
  if (!DEMO_WRITE.test(pathQ) || pathQ.includes("..")) throw new Error(`eToro: ${method} ${pathQ} gesperrt – nur Demo-Orders erlaubt`);
}
async function request(method, pathQ, body, fetchImpl) {
  method = String(method || "GET").toUpperCase(); assertDemoWrite(method, pathQ);
  const f = fetchImpl || fetch, ctl = new AbortController(), to = setTimeout(() => ctl.abort(), 15000);
  state.calls++;
  try {
    const headers = { "x-api-key": process.env.ETORO_API_KEY, "x-user-key": process.env.ETORO_USER_KEY, "x-request-id": crypto.randomUUID(), accept: "application/json" };
    if (body !== undefined) headers["content-type"] = "application/json";
    const r = await f(BASE + pathQ, { method, headers, body: body === undefined ? undefined : JSON.stringify(body), signal: ctl.signal });
    if (!r.ok) {
      let detail = ""; try { detail = typeof r.text === "function" ? String(await r.text()).slice(0, 300) : ""; } catch (e) { /* leer */ }
      const e = new Error(`eToro HTTP ${r.status}${r.status === 401 || r.status === 403 ? " (Schlüssel/Rechte prüfen)" : ""}${detail ? " – " + detail : ""}`); e.status = r.status; throw e;
    }
    if (typeof r.text !== "function") return await r.json();
    const txt = await r.text(); return txt ? JSON.parse(txt) : {};
  } catch (e) { throw e.name === "AbortError" ? new Error("eToro: Zeitüberschreitung") : e; }
  finally { clearTimeout(to); }
}
const get = (pathQ, fetchImpl) => request("GET", pathQ, undefined, fetchImpl);

/** Sucht rekursiv das erste Array, dessen Elemente die Felder pick(o) erfüllen. */
function findArray(x, pick, depth = 0) {
  if (!x || depth > 5) return null;
  if (Array.isArray(x)) { if (x.length && typeof x[0] === "object" && pick(x[0])) return x; for (const y of x) { const r = findArray(y, pick, depth + 1); if (r) return r; } return null; }
  if (typeof x === "object") for (const k of Object.keys(x)) { const r = findArray(x[k], pick, depth + 1); if (r) return r; }
  return null;
}
const lc = (o) => { const m = {}; for (const k of Object.keys(o)) m[k.toLowerCase()] = o[k]; return m; };
const num = (v) => (v === null || v === undefined || v === "" ? NaN : +v);
function toTime(v) {
  if (v === null || v === undefined) return NaN;
  if (typeof v === "number") return v > 1e12 ? Math.floor(v / 1000) : v;
  const s = String(v), t = Date.parse(/[zZ]|[+-]\d\d:?\d\d$/.test(s) ? s : s + "Z"); return Number.isFinite(t) ? Math.floor(t / 1000) : NaN;
}

/** eToro-Kerzen → { time, open, high, low, close, volume }, aufsteigend, nur gültige Kerzen. */
function parseCandles(json, tf) {
  const arr = findArray(json, (o) => { const m = lc(o); return "open" in m && "close" in m && "high" in m && "low" in m; });
  if (!arr) { state.lastShape = shapeOf(json); throw new Error("eToro: keine Kerzen in der Antwort erkannt (Format: " + state.lastShape + ")"); }
  const out = [];
  for (const o of arr) {
    const m = lc(o), time = toTime(m.fromdate ?? m.date ?? m.time ?? m.timestamp ?? m.opentime ?? m.start), b = { time: Math.floor(time / tf) * tf, open: num(m.open), high: num(m.high), low: num(m.low), close: num(m.close), volume: num(m.volume ?? 0) || 0 };
    if ([b.time, b.open, b.high, b.low, b.close].every(Number.isFinite) && b.high >= b.low && b.high >= Math.max(b.open, b.close) - 1e-9 && b.low <= Math.min(b.open, b.close) + 1e-9) out.push(b);
  }
  out.sort((a, b) => a.time - b.time);
  const dedup = []; for (const b of out) { if (dedup.length && dedup[dedup.length - 1].time === b.time) dedup[dedup.length - 1] = b; else dedup.push(b); }
  if (!dedup.length) throw new Error("eToro: Antwort ohne gültige Kerzen");
  return dedup;
}
function shapeOf(x, d = 0) {
  if (Array.isArray(x)) return "[" + (x.length ? shapeOf(x[0], d + 1) : "") + "]";
  if (x && typeof x === "object") return d > 2 ? "{…}" : "{" + Object.keys(x).slice(0, 8).map((k) => k + ":" + shapeOf(x[k], d + 1)).join(",") + "}";
  return typeof x;
}

/** Instrument per eToro-Symbol finden (GOLD = „Gold (Non Expiry)“, BTC, ETH) – oder ETORO_<SYMBOL>_ID verwenden. */
const ids = {};
async function instrumentId(sym, fetchImpl) {
  sym = String(sym || "GOLD").toUpperCase();
  if (sym === "GOLD" && state.instrumentId) return state.instrumentId;
  if (ids[sym]) return ids[sym];
  const env = process.env[`ETORO_${sym}_ID`]; if (env) return (ids[sym] = +env);
  const j = await get(`/api/v1/market-data/search?internalSymbolFull=${encodeURIComponent(sym)}`, fetchImpl);
  const arr = findArray(j, (o) => { const m = lc(o); return "instrumentid" in m; }) || [];
  const hit = arr.map(lc).find((m) => String(m.internalsymbolfull ?? m.symbolfull ?? m.symbol ?? "").toUpperCase() === sym) || null;
  if (!hit) throw new Error(`eToro: Instrument ${sym} nicht gefunden – ETORO_${sym}_ID setzen`);
  ids[sym] = +hit.instrumentid;
  if (sym === "GOLD") { state.instrumentId = ids[sym]; state.instrument = { id: ids[sym], name: hit.instrumentdisplayname ?? hit.displayname ?? hit.name ?? "GOLD" }; }
  return ids[sym];
}
const goldId = (fetchImpl) => instrumentId("GOLD", fetchImpl);

/** Letzte `count` Kerzen (max. 1000 je Abruf) im Raster tf; sym = eToro-Symbol (Standard GOLD). */
async function candles(tf, count, fetchImpl, sym) {
  const iv = INTERVAL[tf]; if (!iv) throw new Error(`eToro: kein Intervall für ${tf} s`);
  try {
    const id = await instrumentId(sym || "GOLD", fetchImpl);
    const bars = parseCandles(await get(`/api/v1/market-data/instruments/${id}/history/candles/desc/${iv}/${Math.max(1, Math.min(1000, count))}`, fetchImpl), tf);
    state.lastOk = Date.now(); state.lastError = null; return bars;
  } catch (e) { state.lastError = String(e.message || e); throw e; }
}

module.exports = { request, assertDemoWrite, findArray, lc, enabled, candles, goldId, instrumentId, parseCandles, INTERVAL, state, BASE };
