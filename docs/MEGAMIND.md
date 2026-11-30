# MEGAMIND – adaptiver Paper-Trading-Agent (1.0)

> Nur Paper. Keine Echtgeld-Orders, keine Broker-Anbindung, keine Gewinnzusage. Alle Zahlen im Panel stammen aus echten Schritten des Agenten.

## 1 Architektur

| Datei | Rolle |
|---|---|
| `web/js/megamind.js` | Zustandsmaschine und Agenten-Loop (rein, testbar, JSON-persistierbar) |
| `web/js/learn.js` | +/- Analyse, Lernfenster, Einordnung, Hypothesen, Filter, Ranking |
| `web/js/patterns.js` | Formationserkennung (siehe `docs/PATTERNS.md`) |
| `web/js/megamind-ui.js` | Schwebender Roboter, Kontroll-Panel, Pattern Library, Browser-Schleife (alle 10 s) |
| `web/js/app.js` | Chart-Zeichnungen (Live Drawing Mode), Klick auf Formationen, Anbindung |
| bestehend | `lab.js` (Strategien und Backtests), `risk.js` (Risk Engine), `data.js` (Daten und Datenstatus) |

## 2 Loop (jeder Schritt erzeugt einen Log-Eintrag mit Systemzeit)

```
DATA CHECK → MARKET SCAN → REGIME DETECTION → PATTERN DETECTION → POSITION MANAGEMENT → STRATEGY SELECTION
→ SETUP EVALUATION → RISK CHECK → PAPER EXECUTION → [TRADE CLOSED → +/- ANALYSIS → ADAPTIVE LEARNING → STRATEGY RE-RANKING] → NEXT SCAN
```

* **Je geschlossener Kerze** läuft der volle Zyklus. **Zwischen den Kerzen** prüft der aktuelle Kurs alle 10 s Stop und Ziele (`onTick`).
* **Einstieg:** zum Kurs bei Erkennung, nie zum Signal-Schlusskurs. Zu späte Signale (> max(TF, 15 min) nach Kerzenschluss) verfallen. Dieselbe Kerze wird nie zweimal ausgeführt.
* **Maximal eine Position.** Stop und Ziel in derselben Kerze → Stop zählt. Gap über den Stop → Ausführung zur Eröffnung.
* **Risk Engine** vor jedem Einstieg: Kill-Switch, Drawdown, Tagesverlust, Verlustserie, Cooldown, Datenstatus, Stop, Kosten ≤ 0,25 R, 1 % Risiko.
  * Abweichend für den Agenten: höchstens 1 Position und Chance/Risiko ≥ 1,0 R nach Kosten bei festem Ziel. Trendfolge ohne festes Ziel wird nicht auf Chance/Risiko geprüft (Stop und Kosten schon).
* **Kosten:**
  * Gold: Spread und Slippage wie im Browser-Konto (Standard 0,45 + 0,10 USD je Seite).
  * BTC/ETH: 1 % je Seite + 0,02 % Slippage.

## 3 Modi

| Modus | Handelt | Zweck |
|---|---|---|
| **Exploration (Standard)** | alle rekonstruierten Strategien und Formationen ohne klar negative Evidenz | Vorwärtsdaten sammeln, Lernen sichtbar machen |
| **Nur validiert** | nur Einsätze mit Registry-Status PAPER_TEST/PROVISIONAL | konservativ – derzeit nur Turtle Gold 4h |

* Explorations-Trades sind **keine** Validierung und ändern die Strategy Registry nicht.
* Hart ausgeschlossen (EXCLUDED) werden Strategien mit n ≥ 30 und Bootstrap-P(E ≤ 0) ≥ 0,95, Strategien für einen nicht vorgesehenen Timeframe und im Modus „nur validiert“ alle nicht freigegebenen.

**Steuerung:**
* START, PAUSE/FORTSETZEN, STOP: STOP schließt eine offene Position zum aktuellen Kurs.
* PAUSE: keine neuen Einstiege, die offene Position wird weiter verwaltet.
* ANALYZE NOW: sofortiger Zyklus. Auf einer bereits ausgewerteten Kerze nur Analyse, keine Ausführung.
* DRAW PATTERNS, CLEAR/HIDE DRAWINGS.
* Tabs Setup, Trade, Learning, Performance, Strategien, Risiken, Analyse; dazu Patterns → (Pattern Library).

## 4 Rapid Adaptive Learning (nach JEDEM geschlossenen Trade, sofort)

1. **+/- Analyse:**
   * Ergebnis: Gewinn oder Verlust, brutto und netto in €, %, R, Gebühren, Slippage, Dauer.
   * Kontext: Strategie, Pattern, Regime.
   * Entry-Qualität: Abstand des Einstiegs vom Signalkurs in R. Exit-Qualität: Grund, MFE/MAE, abgegebener Gewinn.
   * Regelkonformität: Datenstatus, Risk-Freigabe, Stop, Frist. Dazu Fehler, positive und negative Faktoren (historischer Vergleich je Merkmal ab n ≥ 10) und Learnings.
   * Jede Analyse enthält „einzelner Datenpunkt, kein Beweis“.
2. **Lernfenster:** 5, 10, 20, 50, 100 Trades und alle, nur zur Beobachtung.
3. **Einordnung je Strategie** gegen ihre Basis (Lab-OOS, sonst Replay auf geladener Historie):
   * ZU WENIGE DATEN: n < 5.
   * DATENFEHLER: ein jüngster Trade mit schlechtem Datenstatus. → PAUSED
   * NACHHALTIGE VERSCHLECHTERUNG: n ≥ 20, z(letzte 20) ≤ −2,5 oder CUSUM-Alarm, Mittelwert < 0. → PAUSED (Prüfung nach 50 Kerzen → WATCH)
   * ANZEICHEN EINER VERÄNDERUNG: n ≥ 10, z(letzte 10) ≤ −2. → WATCH
   * REGIMEWECHSEL: Strategie historisch im aktuellen Regime negativ (n ≥ 15). → WATCH
   * NORMALER DRAWDOWN: innerhalb des 95-%-Bootstrap-Bereichs.
   * NORMALE SCHWANKUNG.
   * WATCH → ACTIVE nach 5 weiteren unauffälligen Trades.
4. **Hypothesen:** Für jedes Merkmal des Trades (Regime, Volatilität, Session, Richtung, Trendlage, Volumen, Stop-Abstand) wird geprüft, ob die Strategie in diesem Segment anders abschneidet als außerhalb.
   * Test: Welch-t, getrennt auf In-Sample (erste 70 %) und Out-of-Sample (letzte 30 %) des historischen Replays, plus Vorwärts-Trades.
   * Schwelle nach Bonferroni über alle Hypothesen der Strategie (`|t| ≥ Φ⁻¹(1 − 0,05/2m)`).
   * Status:
     * BEOBACHTEN: < 20 Segment-Trades oder unklar.
     * GESTÜTZT: IS über der Schwelle und OOS gleiche Richtung mit |t| ≥ 1.
     * BESTÄTIGT: zusätzlich ≥ 10 Vorwärts-Trades im Segment mit gleicher Richtung.
     * VERWORFEN: ≥ 40 Segment-Trades ohne stabilen Unterschied.
   * Jeder Statuswechsel wird mit Begründung protokolliert. Die nächste Testanforderung wird angezeigt.
5. **Filter:** Nur aus GESTÜTZTEN oder BESTÄTIGTEN Hypothesen mit negativem Segment, und **nur einschränkend**: Die Strategie handelt in diesem Segment nicht mehr. Ein Filter wird aufgehoben, wenn die Hypothese nicht mehr gestützt ist.
6. **Re-Ranking:**
   * Score = Evidenz-gewichteter Erwartungswert aus Lab/Replay (Gewicht ≤ 50 Trades) und Vorwärts-Trades, bei bekanntem Regime-Wert zur Hälfte regimebezogen.
   * Davon abgezogen: Unsicherheit (Streuung/√n, bei kleinen Stichproben konservativ 1,2 R) und 0,1 bei WATCH.
   * Die Veränderung gegenüber der vorherigen Rangliste wird angezeigt. Der Score ist keine Gewinnwahrscheinlichkeit.

**Nicht erlaubt:** Regeländerung wegen eines Trades, Risikoerhöhung nach Verlusten oder Gewinnen, Änderungen der Strategy Registry durch den Agenten.

## 5 Live Drawing Mode

DRAW PATTERNS oder ANALYZE NOW untersucht den geöffneten Chart:
* Datenqualität, Marktstruktur, Swingpunkte, Formationen, Trendlinien, S/R, Liquidität (gleiche Hochs/Tiefs), Trigger mit ATR-Abstand.
* Entry-, Stop- und Ziel-Szenario sowie Risiken.

Gezeichnet werden höchstens 3 Formationen und 2 Liquiditätszonen, damit der Chart nicht überladen wird:
* laufende Formationen zuerst,
* beendete nur bis 60 Kerzen zurück, höchstens eine invalidierte oder gescheiterte (grau gestrichelt).

**Antippen einer Formation im Chart** zeigt:
* erfüllte und nicht erfüllte Regeln, verwendete Punkte, den Statusverlauf mit Zeiten,
* und warum MEGAMIND gehandelt hat oder blockiert wurde (Agenten-Trades und Log mit Formations-Bezug).

## 6 Persistenz, Neustart, Grenzen

* Der Zustand liegt im Browser (`localStorage`, Schlüssel `toi.megamind.v1`, etwa 100–400 KB). Nach dem Neuladen wird er fortgesetzt; das Log vermerkt „Neustart“.
* Die Schleife läuft **nur bei geöffneter App**. iPad und Safari halten Hintergrund-Tabs an.
  * Nach der Rückkehr werden offene Positionen gegen die inzwischen geschlossenen Kerzen geprüft (Stop zuerst).
  * Neue Einstiege gibt es nie rückwirkend.
  * Ein serverseitiger 24/7-MEGAMIND fehlt noch: GitHub-Cron läuft nur alle 60–90 min.
* Kein Ereigniskalender: EVENT_RISK wird nicht erkannt.
* PAXG/XAUT ≠ Spot-Gold ≠ eToro-Instrument „Gold (non expiry)“.
