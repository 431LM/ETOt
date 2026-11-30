/*
 * End-to-End-Test der gebauten App (docs/app/index.html) im echten Browser mit LIVE-Marktdaten.
 * Benötigt Playwright + Chromium und Netzzugang zu data-api.binance.vision / data-stream.binance.vision.
 * Aufruf:  node web/test/e2e/ui.e2e.js          (Exit-Code 1 bei Fehler)
 * Nicht Teil von run_tests.sh, weil Netz und Browser nötig sind.
 */
const { chromium, devices } = require("playwright");
const path = require("path");
const URL = "file://" + path.resolve(__dirname, "../../../docs/app/index.html");
let failed = 0;
const check = (name, ok, info) => { console.log(`${ok ? "✓" : "✗"} ${name}${info ? " – " + info : ""}`); if (!ok) failed++; };

(async () => {
  const browser = await chromium.launch(process.env.HTTPS_PROXY ? { proxy: { server: process.env.HTTPS_PROXY } } : {});
  // ── Desktop ──
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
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
  check("Datenlage zeigt Gold-Quellenvergleich", /PAXG/.test(await page.textContent("#dqCross")) || /Warte/.test(await page.textContent("#dqCross")));
  check("Keine Konsolenfehler (Desktop)", errs.length === 0, errs.join(" | "));
  await ctx.close();
  // ── Mobil / iPad ──
  for (const [name, dev] of [["iPad hoch", devices["iPad Pro 11"]], ["iPhone", devices["iPhone 13"]]]) {
    const c = await browser.newContext({ ...dev }); const p = await c.newPage(); const e2 = [];
    p.on("pageerror", (e) => e2.push(e.message));
    await p.goto(URL + "#dash");
    await p.waitForFunction(() => window.__TOI_APP__.lastRun, null, { timeout: 90000 });
    let overflow = false;
    for (const v of ["dash", "chart", "radar", "konto", "stats", "data", "strat", "risk"]) { await p.evaluate((v) => window.__TOI_APP__.go(v), v); await p.waitForTimeout(400); overflow = overflow || (await p.evaluate(() => document.documentElement.scrollWidth > innerWidth + 1)); }
    const nav = await p.evaluate(() => getComputedStyle(document.getElementById("nav")).position);
    check(`${name}: kein horizontaler Überlauf, untere Navigation`, !overflow && nav === "fixed");
    check(`${name}: keine Fehler`, e2.length === 0, e2.join(" | "));
    await c.close();
  }
  await browser.close();
  console.log(failed ? `\n${failed} Prüfung(en) fehlgeschlagen` : "\nAlle E2E-Prüfungen bestanden");
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
