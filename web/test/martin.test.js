// Martin-Strategie (Golden Martin Ratio): kein Blick in die Zukunft, Handel nur mit der Marktrichtung, Stop hinter dem Dreieck.
"use strict";
const test = require("node:test"), assert = require("node:assert");
const L = require("../js/lab.js");
const S = L.STRATEGIES["martin-triangle"];

function walk(n, seed) { // deterministische 1m-Kerzen mit wechselnden Trends und Einengungen
  let x = seed >>> 0; const rnd = () => { x = (x * 1664525 + 1013904223) >>> 0; return x / 4294967296; };
  const out = []; let p = 3650, t = Date.UTC(2026, 10, 2, 0, 0) / 1000, drift = 0;
  for (let i = 0; i < n; i++) {
    if (i % 400 === 0) drift = (rnd() - 0.5) * 0.12;
    const vol = 0.4 + 0.8 * Math.abs(Math.sin(i / 37)), o = p, c = o + drift + (rnd() - 0.5) * vol;
    out.push({ time: t + i * 60, open: o, high: Math.max(o, c) + rnd() * vol * 0.5, low: Math.min(o, c) - rnd() * vol * 0.5, close: c, volume: 1 }); p = c;
  }
  return out;
}
const bars = walk(4000, 7);

test("Martin: Entscheidungen hängen nur von Kerzen bis i ab (Präfix = Gesamtreihe)", () => {
  const full = S.prepare(bars, S.defaults); let checked = 0, signals = 0;
  for (let i = 300; i < bars.length; i += 7) {
    const pre = S.prepare(bars.slice(0, i + 1), S.defaults);
    const a = S.decide(full, i, null), b = S.decide(pre, i, null);
    assert.deepEqual(a, b, `Kerze ${i}`); assert.equal(full.trend[i], pre.trend[i], `Richtung ${i}`); checked++; if (a) signals++;
  }
  assert.ok(checked > 400);
});

test("Martin: Einstieg nur mit der Marktrichtung, Gegen-Ausbrüche nur beobachtet, Stop hinter dem Dreieck", () => {
  const st = S.prepare(bars, S.defaults); let entries = 0, observed = 0;
  for (let i = 1; i < bars.length; i++) {
    const o = S.decide(st, i, null); if (!o) continue;
    const t = S.triangle(st, i - 1); assert.ok(t, "Signal nur bei intaktem Dreieck bis zur Vorkerze"); assert.ok(t.apex > i, "Spitze noch nicht überschritten");
    if (o.side === "observe") { observed++; assert.notEqual(o.dir, st.trend[i]); continue; }
    assert.equal(o.draw.length, 2, "Dreieckslinien zum Einzeichnen"); assert.ok(o.draw.every((g) => g.b.t === bars[i].time && g.a.t < g.b.t));
    entries++; assert.equal(o.side, "entry"); assert.equal(o.dir, st.trend[i], "nur mit der übergeordneten Richtung");
    const c = bars[i].close; assert.ok(o.dir === 1 ? o.stop < c && o.stop <= t.L2.v : o.stop > c && o.stop >= t.H2.v, "Stop hinter Dreieck/letztem Tief bzw. Hoch");
  }
  assert.ok(entries > 0 && observed > 0, `Einstiege ${entries}, beobachtet ${observed}`);
});

test("Martin 3R: Ziel = 3 R nach Kosten, Backtest läuft auf 1m", () => {
  const cost = { spread: 0.45, slippage: 0.1 }, bt = L.backtest(L.STRATEGIES["martin-triangle-3r"], bars, {}, { tf: 60 }, cost);
  assert.ok(bt.trades.length > 0); assert.deepEqual(L.STRATEGIES["martin-triangle-3r"].tfs, [60]);
  const S3 = L.STRATEGIES["martin-triangle-3r"], w = S3.prepare(bars, S3.defaults, { cost }), cpu = 0.45 + 0.2; let n = 0;
  for (let i = 1; i < bars.length; i++) { const o = S3.decide(w, i, null); if (!o || o.side !== "entry") continue; const dist = Math.abs(bars[i].close - o.stop);
    assert.ok(Math.abs((o.targets[0].r * dist - cpu) / (dist + cpu) - 3) < 1e-9, "Ziel = 3 R nach Kosten"); n++; }
  assert.ok(n > 0);
});

test("Regel für alle Bot-Strategien (3R): Short nur im bearischen Markt, sonst nur beobachtet", () => {
  const bars5 = walk(6000, 11).map((b, k) => Object.assign({}, b, { time: Date.UTC(2026, 10, 2) / 1000 + k * 300 }));
  let shorts = 0, blocked = 0, longs = 0;
  for (const id of Object.keys(L.STRATEGIES).filter((x) => /-3r$/.test(x))) {
    const S3 = L.STRATEGIES[id]; assert.ok(S3.shortOnlyBearish, id);
    const tf = id === "martin-triangle-3r" ? 60 : 300, bb = tf === 60 ? bars : bars5;
    const w = S3.prepare(bb, S3.defaults, { tf, cost: { spread: 0.45, slippage: 0.1 } });
    for (let i = 1; i < bb.length; i++) {
      const o = S3.decide(w, i, null); if (!o) continue;
      if (o.side === "entry" && o.dir === -1) { shorts++; assert.equal(w.mkt.dir[i], -1, `${id}: Short bei Kerze ${i} ohne bearischen Markt`); }
      if (o.side === "entry" && o.dir === 1) longs++;
      if (o.side === "observe" && /nicht bearish/.test(o.tag)) blocked++;
    }
  }
  assert.ok(shorts > 0 && blocked > 0 && longs > 0, `Shorts ${shorts}, blockiert ${blocked}, Longs ${longs}`);
});
