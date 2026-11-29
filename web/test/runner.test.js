// Tests des 24/7-Runners (ohne Netzwerk)
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");
const { processTf, summarize } = require("../../bot/paper-runner.js");

const T0 = Date.parse("2026-11-02T00:00:00Z") / 1000; // Montag
const all = TOI.demoBars(6000, 3600, 12, T0 - 3000 * 3600);

test("Neues Konto startet mit 100 € und bucht nur Signale NACH dem ersten Lauf", () => {
  const now = T0;
  const acct = processTf(null, all.filter((b) => b.time < now), 3600, now, 1.1);
  assert.equal(acct.balance, 100); assert.equal(acct.closed.length, 0); assert.equal(acct.open.length, 0);
  assert.equal(acct.server.startedAt, now);
});

test("Fortlaufende Läufe = ein Lauf am Ende (Neustart-/Verzögerungs-sicher, nichts doppelt)", () => {
  const start = T0;
  let a = processTf(null, all.filter((b) => b.time < start), 3600, start, 1.1);
  for (let now = start + 4 * 3600 + 900; now <= start + 2900 * 3600; now += 7 * 3600 + 123) {
    a = JSON.parse(JSON.stringify(processTf(a, all.filter((b) => b.time < now).slice(-4000), 3600, now, 1.1)));
  }
  const end = start + 2900 * 3600 + 7;
  a = processTf(a, all.filter((b) => b.time < end).slice(-4000), 3600, end, 1.1);
  const b = processTf(null, all.filter((x) => x.time < start), 3600, start, 1.1);
  processTf(b, all.filter((x) => x.time < end).slice(-4000), 3600, end, 1.1);
  const strip = (x) => { const y = JSON.parse(JSON.stringify(x)); delete y.server; return y; };
  assert.deepEqual(strip(a), strip(b));
  assert.ok(a.closed.length > 3, `Trades: ${a.closed.length}`);
  assert.ok(a.closed.every((t) => t.time >= start));
  const ids = a.closed.map((t) => t.id); assert.equal(new Set(ids).size, ids.length);
  const s = summarize(a); assert.ok(Math.abs(s.balance - (100 + a.closed.reduce((x, t) => x + t.pnlEur, 0))) < 1e-9);
});

test("Laufende (noch offene) Kerze wird nie verarbeitet", () => {
  const now = T0 + 100 * 3600 + 1800; // mitten in einer Kerze
  const a = processTf(null, all.filter((b) => b.time < T0), 3600, T0, 1.1);
  processTf(a, all.filter((b) => b.time < now), 3600, now, 1.1);
  assert.ok(a.lastBarTime + 3600 <= now);
});
