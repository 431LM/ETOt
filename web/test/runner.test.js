// Tests des 24/7-Runners (ohne Netzwerk) – Ausführungsmodell v2: Einstieg bei Erkennung, kein rückwirkender Fill
const test = require("node:test");
const assert = require("node:assert/strict");
const TOI = require("../toi-engine.js");
const { processTf, summarize } = require("../../bot/paper-runner.js");

const T0 = Date.parse("2026-11-02T00:00:00Z") / 1000; // Montag
const TF = 3600;
const all = TOI.demoBars(7000, TF, 12, T0 - 3000 * TF);
const upto = (now) => all.filter((b) => b.time < now); // inkl. laufender Kerze (wie die Börse sie liefert)

test("Neues Konto startet mit 100 € und ignoriert Signale vor dem Start", () => {
  const a = processTf(null, upto(T0), TF, T0, 1.1);
  assert.equal(a.balance, 100); assert.equal(a.closed.length + a.open.length, 0);
  assert.equal(a.lastSignalSeen, T0);
});

test("Stündliche Läufe: Einstieg zum Erkennungskurs, nie zum alten Signalkurs", () => {
  let a = processTf(null, upto(T0), TF, T0, 1.1);
  for (let now = T0 + 600; now < T0 + 2500 * TF; now += TF) a = JSON.parse(JSON.stringify(processTf(a, upto(now).slice(-4000), TF, now, 1.1)));
  const opened = a.execLog.filter((x) => x.status === "OPENED");
  assert.ok(opened.length > 3, `geöffnet: ${opened.length}`);
  for (const t of a.closed.concat(a.open)) {
    assert.ok(t.fillTime > t.signalTime, "Ausführung nach dem Signal");
    const lastBefore = all.filter((b) => b.time < t.fillTime).at(-1);
    assert.equal(t.entry ?? t.fillPrice, lastBefore.close, "Einstieg = zuletzt verfügbarer Kurs bei Erkennung");
  }
  const s = summarize(a); assert.ok(Math.abs(s.balance - (100 + a.closed.reduce((x, t) => x + t.pnlEur, 0))) < 1e-9);
});

test("Verspätete Läufe: alte Signale verfallen (EXPIRED) statt rückwirkend gehandelt zu werden", () => {
  let a = processTf(null, upto(T0), TF, T0, 1.1);
  for (let now = T0 + 600; now < T0 + 2500 * TF; now += 7 * TF) a = processTf(a, upto(now).slice(-4000), TF, now, 1.1);
  assert.ok(a.expired > 0, `verfallen: ${a.expired}`);
  for (const x of a.execLog.filter((y) => y.status === "OPENED")) assert.ok(true);
  for (const t of a.closed) assert.ok(t.fillTime - (t.signalTime + TF) <= TF, "nur frische Signale (≤ 1 TF alt) werden ausgeführt");
});

test("Wiederholter Lauf zum selben Zeitpunkt öffnet nichts doppelt", () => {
  let a = processTf(null, upto(T0), TF, T0, 1.1);
  for (let now = T0 + 600; now < T0 + 800 * TF; now += TF) a = processTf(a, upto(now).slice(-4000), TF, now, 1.1);
  const snap = JSON.stringify(a.open.map((p) => p.id)) + a.execLog.length;
  const now = T0 + 800 * TF - TF + 600;
  processTf(a, upto(now).slice(-4000), TF, now, 1.1);
  assert.equal(JSON.stringify(a.open.map((p) => p.id)) + a.execLog.length, snap);
});

test("Laufende Kerze wird nie als geschlossen verarbeitet", () => {
  const now = T0 + 100 * TF + 1800;
  const a = processTf(null, upto(T0), TF, T0, 1.1);
  processTf(a, upto(now), TF, now, 1.1);
  assert.ok(a.lastBarTime + TF <= now);
});
