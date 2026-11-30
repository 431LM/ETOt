# Tests und Validierung

## Was automatisiert geprüft wird – und was nicht

| Ebene | Werkzeug | Prüft | Prüft **nicht** |
|---|---|---|---|
| Statisch | `tools/pine_lint.py` | `//@version=6`, `overlay=true`, kein `strategy()`, Klammerbalance, `lookahead_on` nur mit `[1]`, keine `[-n]`-Referenzen, keine positiven Plot-Offsets, kein `bool = na`, `request.*`/`plot*` nur global, `ta.*` nicht in bedingten Blöcken oder rechts von `and`/`or`, `f_*`-Funktionen deklariert und vor Verwendung definiert, Plot-Limit | Pine-Typsystem, Signaturen der Built-ins, Laufzeitfehler – **es ist kein Compiler** |
| Logik | `tests/toi_model.py` + `tests/test_toi_model.py` | Kausalität (kein Lookahead), Pivot-Bestätigungsverzögerung, Long/Short-Symmetrie, Score-Grenzen, Warm-up, Schwelle/Vorsprung/Cooldown, SL/TP-Geometrie, Statistik-Regel, Projektionseigenschaften, Verhalten ohne Volumen | Dass der Pine-Code exakt dasselbe tut wie das Modell (Nachbildung, nicht Transpilation) |
| Plattform | TradingView (manuell) | Kompilierung, Darstellung, Echtzeitverhalten | – |

## Ausführen

```bash
./run_tests.sh
# oder einzeln:
python3 tools/pine_lint.py src/TOI.pine
python3 -m unittest discover -s tests -v
```

## Tatsächliche Ergebnisse (Stand dieses Commits, Python 3.13)

```
pine_lint: 0 Fehler, 0 Warnungen  (90 Inputs, 12 Plot-Aufrufe, 739 Zeilen)
unittest : Ran 29 tests – OK
```

Zusätzliche Beobachtungen aus dem Referenzmodell (synthetische Daten, **keine echten Marktdaten**):
* Gespiegelte Preisreihe: 0 Abweichungen bei Scores und Signalen (Long ↔ Short exakt symmetrisch).
* Synthetischer Aufwärtstrend (1500 Bars): 28 BUY / 0 SELL; Abwärtstrend: 0 BUY / 29 SELL.
* Zufallsreihe mit Trend-Regimes (3000 Bars): 181 Signale, Statistik 104 W / 76 L / 1 Timeout.
  **Diese Zahl ist kein Performance-Nachweis.** Synthetische Daten haben keine Marktmikrostruktur, keine Spreads, keine News. Sie dient nur als Funktionsprüfung der Statistik-Logik.

## Bekannte Abweichungen Modell ↔ Pine
* `ta.pivothigh/low`: Tie-Handling bei gleich hohen Hochs ist im Modell „links strikt, rechts ≥“; TradingView kann abweichen.
* VWAP: Modell verankert am UTC-Kalendertag, TradingView an der Session des Symbols.
* HTF-Filter und Session-Filter sind im Modell nicht nachgebildet (inaktiv).
* `ta.ema`/`ta.rma`: Modell verwendet den SMA-Startwert laut Pine-Referenz; die ersten Werte können minimal abweichen.

## Manuelle Abnahme-Checkliste in TradingView (offen)

| # | Test | Erwartung | Ergebnis |
|---|---|---|---|
| T1 | Skript einfügen und speichern | keine Compiler-Fehler/Warnungen | ☐ |
| T2 | OANDA:XAUUSD, 1m | Dashboard „✓ validiert“, EMAs, VWAP, Zonen, Projektion sichtbar | ☐ |
| T3 | OANDA:XAUUSD, 5m | wie T2, HTF zeigt „(60)“ | ☐ |
| T4 | XAUUSD, 15m | „⚠ NICHT validiert“, grauer Hintergrund | ☐ |
| T5 | EURUSD, 1m | „⚠ NICHT validiert“ | ☐ |
| T6 | Quelle ohne Volumen (z. B. FX_IDC:XAUUSD) | „VWAP n. v.“, „Volumen: keine validen Daten“, Scores weiterhin 0–100 | ☐ |
| T7 | Bar-Replay 1m, 200 Kerzen abspielen, Screenshot; danach Chart neu laden | Signale im Modus „Bestätigt“ identisch an denselben Kerzen | ☐ |
| T8 | Live-Markt, Modus „Bestätigt“, 30 min beobachten | kein Signal verschwindet nach Erscheinen | ☐ |
| T9 | Swing-Marker | erscheinen erst R Bars nach dem Extrem | ☐ |
| T10 | Signal-Tooltip | Faktorliste, Entry/SL/TP plausibel, SL auf der richtigen Seite | ☐ |
| T11 | Alert „Beliebiger alert()-Aufruf“ | Detailmeldung mit Score/Entry/SL/TP | ☐ |
| T12 | Alle Anzeigen ausschalten | keine Laufzeitfehler | ☐ |
| T13 | Performance (Chart mit 20 000 1m-Bars) | kein „Script takes too long“-Fehler | ☐ |

## TOI 2.0 – Tests (ausgeführt am 30.11.2026)

**Ausführen:**
```bash
./run_tests.sh                                   # Lint + Python + alle Node-Tests (ohne Netz)
node web/test/e2e/ui.e2e.js                      # Browser-E2E mit LIVE-Daten (Playwright + Chromium + Netz nötig)
```

| Suite | Inhalt | Ergebnis |
|---|---|---|
| Pine-Lint | Projektregeln Pine v6 | 0 Fehler, 0 Warnungen |
| Python (32) | Referenzmodell, Lint-Regeln, Parität Python ↔ JS-Engine | OK |
| `engine.test.js` (7) | HTF ohne Lookahead, Kausalität, Regeln, Projektion, echte PAXG-Kerzen, Gold-Zeiten | OK |
| `paper.test.js` (9) | Buchhaltung, Same-Bar-Regel, Split, Hebel, Idempotenz, schrittweise = auf einmal | OK |
| `patterns.test.js` (8) | Muster, Symmetrie/Kausalität mit Mustern, Profile, Wochen-HTF, Übernachtgebühren | OK |
| `runner.test.js` (3) | 24/7-Runner: Start, viele Läufe = ein Lauf, nur geschlossene Kerzen | OK |
| `intel.test.js` (12) | TP1–TP4, Signalstufen, Signale unverändert, Retest kausal, Begründung = Faktoren, Setup-Typen, Staffelausstieg, Slippage/Kommission, Positionsgröße/Hebel, manuelle Trades, Statistik, 30m/1W | OK |
| `data.test.js` (14) | Validierung (OHLC, Duplikate, Reihenfolge, Lücken, Handelszeiten), Aktualität, Backoff, **eine** Verbindung, Reconnect, Watchdog, alte Verbindung ignoriert, SUBSCRIBE-Wechsel ohne Neuaufbau, Nachrichten-Parser, Retry/kein Retry bei 4xx, gebundenes fetch | OK |
| `radar.test.js` (4) | Signalverfolgung (Stop vor Ziel), Status NEU/AKTIV/SETUP/BIAS/WAIT, hypothetische Level, Ranking/Filter | OK |
| **Node gesamt** | | **57 / 57** |
| E2E Desktop (1440×900) | echte Daten; Worker; Stufen; TP1–TP4; Kerzenprüfung; Datenstatus; Begründung; Indikator-Schalter; 1W; Radar ≥ 8 Einträge; Stop-Seite; Radar → Chart; keine Konsolenfehler | 13 / 13 |
| E2E iPad hochkant, iPhone 13 | alle 6 Ansichten ohne horizontalen Überlauf, untere Navigation, keine Fehler | 4 / 4 |

**Durch Tests gefundene und behobene Fehler:**
* `fetch` und `setTimeout` als Objekteigenschaft aufgerufen → „Illegal invocation“ im Browser (Node-Tests hatten das nicht gezeigt).
* Das Unterfenster überschrieb den Zoom des Hauptcharts.
* Der Zoom ging verloren, wenn der Chart verborgen geladen wurde.
* Die Fußzeile verdeckte Inhalte auf Tablet und Handy.
* 404-Abruf nicht vorhandener Server-Konten.
* WebSocket-Neuaufbau bei jedem Markt-/TF-Wechsel → jetzt SUBSCRIBE/UNSUBSCRIBE.

**Performance (Chromium ohne GPU, CPU 4× gedrosselt, iPad-Viewport, 40 Ticks in 10 s, offener Live-Markt):**
* Auslastung des Hauptthreads: 1m 43 %, 4h 36 %.
* Ohne Unterfenster: 37 %.
* Version 1.5 lag bei 28–32 %. Dort lief die Messung mit Simulationsdaten ohne echten Stream, die Werte sind also nicht direkt vergleichbar.
* Der Großteil ist Zeichnen der Chart-Flächen; auf echten Geräten übernimmt das teilweise die GPU.
* Die Berechnung läuft im Web Worker.

**Nicht getestet:** Twelve Data (kein Schlüssel), echtes iPad-Gerät, Browser-Benachrichtigungen auf iOS, Langzeitbetrieb über Tage.

## 3.0 – Governance (2026-11-30, tatsächlich ausgeführt)

| Suite | Ergebnis |
|---|---|
| `node --test web/test/*.test.js` (engine, paper, patterns, runner, intel, data, radar, lab, risk) | 87 bestanden, 0 fehlgeschlagen |
| Python `tests/` (Modell + Parität) | 32 bestanden |
| E2E `web/test/e2e/ui.e2e.js` (Chromium, Live-Daten; Desktop, iPad hoch, iPhone) | 24 Prüfungen bestanden |

Neu geprüft: Datenstatus-Übergänge, Signalsperre bei schlechten Daten, Ablauf/Invalidierung verspäteter Signale (kein rückwirkender Fill), Risk-Engine-Regeln inkl. Tagesgrenze, Lebenszyklus ohne Überspringen, Backtest ohne Lookahead (Einstieg nächste Kerze), PBO/DSR-Plausibilität, Governance-Status und „KEIN TRADE“, Kill-Switch in der UI.

Nicht geprüft: Vorwärts-Paper-Ergebnisse (zu früh), PROVISIONAL-Übergang, Drift.

## 3.1 – MEGAMIND (2026-11-30, tatsächlich ausgeführt)

| Suite | Ergebnis |
|---|---|
| `node --test web/test/*.test.js` | 113 bestanden, 0 fehlgeschlagen |
| `patterns-geo.test.js` | 18/18 Lehrbeispiele · Negativbeispiele · Invalidierung · Verfall · Präfix-Invarianz (kein Repaint/Lookahead) · Swing-Bestätigung · Statistik |
| `learn.test.js` | +/- Analyse · Lernfenster · 6 Einordnungen · Hypothesen GESTÜTZT/BESTÄTIGT/VERWORFEN · Filter nur einschränkend · Ranking |
| `megamind.test.js` | Einstieg zum Erkennungskurs · Verfall · Daten/Kill-Switch/gestoppt · keine Doppelausführung · Ziel/Stop/Gap/Intrabar · Kosten und Slippage in € · Lern-Pipeline · PAUSE/STOP · Persistenz und Neustart · „nur validiert“ |
| E2E (Chromium, Live-Daten; Desktop, iPad, iPhone) | 37 Prüfungen bestanden, u. a. Roboter → START → echter Zyklus, PAUSE, Neuladen (Zustand bleibt), STOP, Zeichnungen (≤ 3), echter Klick auf eine Formation im Chart, Pattern Library (18 Karten), Layout mobil |
| Repaint-Audit auf Echtdaten (`bot/lab-run.js`) | 0 Abweichungen in 14 784 Vergleichen |

Nicht geprüft: Ergebnisse echter MEGAMIND-Vorwärtstrades (laufen ab jetzt), Verhalten bei mehrtägigem Dauerbetrieb im Browser.
