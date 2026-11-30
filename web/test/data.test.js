// Tests der Datenschicht: Validierung, Aktualität, Reconnect/Watchdog (Test-WebSocket), Retry
const test = require("node:test");
const assert = require("node:assert/strict");
const D = require("../js/data.js");

const bar = (t, o, h, l, c, v = 1) => ({ time: t, open: o, high: h, low: l, close: c, volume: v });

test("validateBars erkennt ungültige OHLC, Duplikate, Reihenfolge und fehlende Kerzen", () => {
  const bars = [bar(0, 10, 11, 9, 10), bar(60, 10, 11, 9, 10), bar(60, 10, 11, 9, 10), bar(240, 10, 9, 11, 10), bar(180, 10, 11, 9, 10)];
  const r = D.validateBars(bars, 60);
  assert.equal(r.duplicates, 1); assert.equal(r.outOfOrder, 1); assert.equal(r.invalid, 1);
  assert.equal(r.missing, 2); // 120 und 180 fehlen zwischen 60 und 240
  assert.equal(r.ok, false);
  const ok = D.validateBars([bar(0, 1, 2, 0.5, 1.5), bar(60, 1.5, 2, 1, 1.2)], 60);
  assert.equal(ok.ok, true); assert.equal(ok.missing, 0); assert.equal(ok.quality, 100);
});

test("validateBars zählt Lücken nur in Handelszeiten (sessionFn)", () => {
  const r = D.validateBars([bar(0, 1, 2, 0.5, 1), bar(600, 1, 2, 0.5, 1)], 60, (t) => t < 300);
  assert.equal(r.missing, 4); // 60,120,180,240 – ab 300 kein Handel erwartet
});

test("cleanBars entfernt Duplikate (letzte Version gewinnt) und sortiert", () => {
  const c = D.cleanBars([bar(120, 1, 1, 1, 1), bar(60, 2, 2, 2, 2), bar(120, 3, 3, 3, 3)]);
  assert.deepEqual(c.map((b) => [b.time, b.close]), [[60, 2], [120, 3]]);
});

test("freshness: nie 'live' bei alten Daten; geschlossener Markt eindeutig", () => {
  const now = 1_000_000_000;
  assert.equal(D.freshness({ now, lastTickMs: now - 5000, marketOpen: true }).status, "live");
  assert.equal(D.freshness({ now, lastTickMs: now - 200000, lastRestMs: now - 10000, marketOpen: true }).label, "aktuell (REST)");
  assert.equal(D.freshness({ now, lastTickMs: now - 60000, marketOpen: true }).status, "delayed");
  assert.equal(D.freshness({ now, lastTickMs: now - 600000, lastRestMs: now - 300000, marketOpen: true }).status, "stale");
  assert.equal(D.freshness({ now, marketOpen: true }).status, "none");
  assert.equal(D.freshness({ now, lastTickMs: now, marketOpen: false }).status, "closed");
});

test("backoffDelay wächst exponentiell und ist gedeckelt", () => {
  assert.deepEqual([0, 1, 2, 3, 10].map((a) => D.backoffDelay(a)), [1000, 2000, 4000, 8000, 30000]);
});

// ---- Test-WebSocket + manuelle Uhr ----
function harness() {
  let now = 0; const timers = []; const sockets = [];
  class FakeWS { constructor(url) { this.url = url; this.closed = false; this.sent = []; this.readyState = 1; sockets.push(this); } send(m) { this.sent.push(JSON.parse(m)); } close() { this.closed = true; if (this.onclose) this.onclose(); } }
  const setTimer = (fn, ms) => { const t = { at: now + ms, fn, live: true }; timers.push(t); return t; };
  const clearTimer = (t) => { if (t) t.live = false; };
  const advance = (ms) => { const end = now + ms; for (;;) { const due = timers.filter((t) => t.live && t.at <= end).sort((a, b) => a.at - b.at)[0]; if (!due) break; now = due.at; due.live = false; due.fn(); } now = end; };
  const states = [], msgs = [];
  const c = new D.StreamClient({ WebSocketImpl: FakeWS, staleMs: 30000, now: () => now, setTimer, clearTimer, onState: (s) => states.push(s), onMessage: (s, d) => msgs.push([s, d]) });
  return { c, sockets, states, msgs, advance, get now() { return now; } };
}

test("StreamClient: genau eine Verbindung, Wechsel schließt die alte", () => {
  const h = harness();
  h.c.connect(["paxgusdt@kline_1m"]); h.sockets[0].onopen();
  h.c.connect(["btcusdt@kline_5m", "btcusdt@miniTicker"]); h.sockets[1].onopen();
  assert.equal(h.sockets[0].closed, true);
  assert.equal(h.sockets.filter((s) => !s.closed).length, 1);
  assert.ok(h.sockets[1].url.endsWith("btcusdt@kline_5m/btcusdt@miniTicker"));
});

test("StreamClient: Abbruch → Reconnect mit Backoff, Nachrichten kommen an", () => {
  const h = harness();
  h.c.connect(["x@kline_1m"]); h.sockets[0].onopen();
  h.sockets[0].onmessage({ data: JSON.stringify({ stream: "x@kline_1m", data: { e: "kline" } }) });
  assert.equal(h.msgs.length, 1);
  h.sockets[0].onclose(); // Verbindung bricht ab
  assert.equal(h.c.state, "reconnecting");
  h.advance(999); assert.equal(h.sockets.length, 1);
  h.advance(1); assert.equal(h.sockets.length, 2); // nach 1 s neuer Versuch
  h.sockets[1].onclose(); h.advance(2000); assert.equal(h.sockets.length, 3); // dann 2 s
  h.sockets[2].onopen(); assert.equal(h.c.state, "open"); assert.equal(h.c.attempt, 0);
});

test("StreamClient: Watchdog baut eine stumme Verbindung neu auf", () => {
  const h = harness();
  h.c.connect(["x@kline_1m"]); h.sockets[0].onopen();
  h.advance(29000); assert.equal(h.sockets.length, 1);
  h.advance(16000); // > 30 s ohne Nachricht
  assert.ok(h.states.includes("stale")); assert.equal(h.sockets.length, 2); assert.equal(h.sockets[0].closed, true);
});

test("StreamClient: Nachrichten einer alten Verbindung werden ignoriert", () => {
  const h = harness();
  h.c.connect(["a"]); const old = h.sockets[0]; old.onopen();
  h.c.connect(["b"]); h.sockets[1].onopen();
  if (old.onmessage) old.onmessage({ data: JSON.stringify({ stream: "a", data: {} }) });
  assert.equal(h.msgs.length, 0);
});

test("parseStreamMsg: Kline und Mini-Ticker", () => {
  const k = D.parseStreamMsg("s", { e: "kline", E: 5, s: "PAXGUSDT", k: { t: 60000, i: "1m", o: "1", h: "2", l: "0.5", c: "1.5", v: "3", x: true } });
  assert.deepEqual(k.bar, { time: 60, open: 1, high: 2, low: 0.5, close: 1.5, volume: 3 }); assert.equal(k.closed, true);
  const t = D.parseStreamMsg("s", { e: "24hrMiniTicker", E: 9, s: "BTCUSDT", c: "100", o: "90", h: "110", l: "80", v: "1", q: "100" });
  assert.equal(t.type, "ticker"); assert.equal(t.last, 100);
});

test("fetchJSON: wiederholt bei Netzfehler, nicht bei 4xx", async () => {
  let n = 0;
  const flaky = async () => { n++; if (n < 2) throw new Error("netz"); return { ok: true, json: async () => ({ v: 1 }) }; };
  assert.deepEqual(await D.fetchJSON("u", { fetchImpl: flaky, retries: 2 }), { v: 1 }); assert.equal(n, 2);
  let m = 0;
  const bad = async () => { m++; return { ok: false, status: 400 }; };
  await assert.rejects(D.fetchJSON("u", { fetchImpl: bad, retries: 3 }), /HTTP 400/); assert.equal(m, 1);
});

test("fetchJSON ruft das globale fetch gebunden auf (Browser: sonst 'Illegal invocation')", async () => {
  const orig = global.fetch;
  global.fetch = function (url) { if (this !== undefined && this !== globalThis) throw new TypeError("Illegal invocation"); return Promise.resolve({ ok: true, json: async () => ({ url }) }); };
  try { assert.deepEqual(await D.fetchJSON("x", { retries: 0 }), { url: "x" }); } finally { global.fetch = orig; }
});

test("StreamClient.update: Abo-Wechsel über dieselbe Verbindung (kein Neuaufbau)", () => {
  const h = harness();
  h.c.connect(["a@kline_1m", "t@miniTicker"]); h.sockets[0].onopen();
  assert.equal(h.c.update(["a@kline_5m", "t@miniTicker"]), "update");
  assert.equal(h.sockets.length, 1);
  assert.deepEqual(h.sockets[0].sent.map((m) => [m.method, m.params]), [["UNSUBSCRIBE", ["a@kline_1m"]], ["SUBSCRIBE", ["a@kline_5m"]]]);
  assert.equal(h.c.update(["a@kline_5m", "t@miniTicker"]), "same");
  h.sockets[0].onclose(); h.advance(1000); // Reconnect nutzt die aktuellen Abos
  assert.ok(h.sockets[1].url.endsWith("a@kline_5m/t@miniTicker"));
});
test("StreamClient.update ohne offene Verbindung verbindet regulär", () => {
  const h = harness();
  assert.equal(h.c.update(["x@kline_1m"]), "connect"); assert.equal(h.sockets.length, 1);
});

test("dataStatus: alle sechs Zustände und Priorität", () => {
  const now = 1_000_000_000, ok = { invalid: 0, duplicates: 0, outOfOrder: 0, missing: 0, count: 1000 };
  const S = (o) => D.dataStatus(Object.assign({ now, validation: ok, streamState: "open", marketOpen: true }, o)).status;
  assert.equal(S({ lastTickMs: now - 3000 }), "LIVE");
  assert.equal(S({ lastTickMs: now - 45000 }), "DELAYED");
  assert.equal(S({ lastTickMs: now - 200000 }), "STALE");
  assert.equal(S({ lastTickMs: now - 3000, streamState: "reconnecting" }), "RECOVERING");
  assert.equal(S({ lastTickMs: now - 3000, validation: Object.assign({}, ok, { duplicates: 1 }) }), "INVALID");
  assert.equal(S({ lastTickMs: now - 3000, validation: Object.assign({}, ok, { missing: 30 }) }), "INVALID");
  assert.equal(S({ lastTickMs: now - 3000, online: false }), "OFFLINE");
  assert.equal(S({ lastError: "HTTP 503" }), "OFFLINE");
});
test("signalsAllowed: nur LIVE, DELAYED erst ab 5m, nie bei geschlossenem Markt", () => {
  assert.equal(D.signalsAllowed({ status: "LIVE", reasons: [] }, 60).ok, true);
  assert.equal(D.signalsAllowed({ status: "DELAYED", reasons: [] }, 60).ok, false);
  assert.equal(D.signalsAllowed({ status: "DELAYED", reasons: [] }, 300).ok, true);
  for (const s of ["STALE", "OFFLINE", "INVALID", "RECOVERING"]) assert.equal(D.signalsAllowed({ status: s, reasons: [] }, 3600).ok, false);
  assert.equal(D.signalsAllowed({ status: "LIVE", reasons: [], marketClosed: true }, 3600).ok, false);
});
