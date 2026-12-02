# Trading Overlay Intelligence (TOI)

> **Version 4.0 – Bots & Server:** Seitenleiste mit GOLD|BITCOIN-Umschalter, 10 Paper-Bots (je 1.000 €) auf eigenem Server rund um die Uhr, Risiko 1–3 % am SL, Ziel ≥ 3 R nach Kosten. Doku: [`docs/BOTS.md`](docs/BOTS.md), Server einrichten: [`docs/SERVER.md`](docs/SERVER.md).
>
> **Version 3.1 – MEGAMIND:** schwebender Roboter (unten rechts) mit autonomem Paper-Loop, sofortiger +/- Analyse und sichtbarem Lernen nach jedem Trade, Pattern Library mit 18 Formationen und Live-Zeichnungen im Chart. Doku: [`docs/MEGAMIND.md`](docs/MEGAMIND.md), [`docs/PATTERNS.md`](docs/PATTERNS.md).
>
> **Version 3.0:** Trading-Intelligence-Plattform im Browser – https://431lm.github.io/ETOt/app/ · Beschreibung: [`docs/WEB-APP.md`](docs/WEB-APP.md) · Audit: [`docs/AUDIT-3.md`](docs/AUDIT-3.md) · Strategie-Governance: [`docs/GOVERNANCE.md`](docs/GOVERNANCE.md)
>
> **Stand der Evidenz (Lab-Lauf 2026-11-30, nach Kosten):** Von 26 getesteten Strategie×Markt×TF-Kombinationen hat nur **Turtle/Donchian auf Gold 4h** das vorab festgelegte Gate bestanden (→ Paper-Test, keine Echtgeldfreigabe; deutlich regimeabhängig). Die eigene TOI-Core-Logik ist überall **abgelehnt** und wird im Radar als BLOCKED angezeigt. Ohne validierten, frischen Kandidaten zeigt die App „KEIN TRADE“.

Ein Pine-Script-v6-Overlay für **TradingView**, das auf dem Hauptchart Trading-Setups erkennt, sie als **BUY / SELL / WAIT** mit nachvollziehbarer Begründung bewertet, Entry/Stop/Ziel-Level vorschlägt und mögliche Kursverläufe als Szenario-Kegel einzeichnet.

> **Kein Trading-Bot und keine Anlageberatung.** TOI führt keine Orders aus und hat keine Verbindung zu eToro oder anderen Brokern. Es ist eine Analysehilfe für manuelle Entscheidungen.

**Zielmarkt V1:** XAUUSD / Gold · 1-Minuten- und 5-Minuten-Chart. Andere Symbole/Timeframes laufen, werden aber deutlich als „NICHT validiert“ gekennzeichnet.

## Was du auf dem Chart siehst

| Element | Bedeutung |
|---|---|
| EMA 9 / 20 / 50 / 200, VWAP | Trend- und Fair-Value-Linien (VWAP nur bei validen Volumendaten) |
| ▲ / ▼ kleine Dreiecke | bestätigte Swing Lows / Highs (erscheinen R Bars nach dem Extrem) |
| HH · HL · LH · LL | Marktstruktur |
| ◆ BOS | Break of Structure (Schluss über/unter letztem Swing) |
| rote / grüne Boxen „R ×n“ / „S ×n“ | dynamische Widerstands-/Unterstützungszonen mit Anzahl Berührungen |
| **BUY nn** / **SELL nn** | Signal mit Score; Tooltip zeigt alle Faktoren + Entry/SL/TP1/TP2 |
| gestrichelte Linien rechts | Entry / SL / TP1 / TP2 des letzten Signals |
| grauer Kegel mit 3 Pfaden | Szenario-Projektion Bull / Basis / Bear mit heuristischen Gewichten |
| Tabelle | Dashboard: Kontext, Signal + Grund, Scores, alle Indikatorzustände, Zonen, Statistik, Kerzenstatus |

## Zwei Varianten
| Variante | Datei | Wofür |
|---|---|---|
| **Pine-Indikator** | `src/TOI.pine` | direkt im TradingView-Chart |
| **Web-App** | `dist/TOI-App.html` bzw. https://431lm.github.io/ETOt/app/ | eigenständig im Browser, ohne TradingView, mit eToro-Abgleich. Details: [`docs/WEB-APP.md`](docs/WEB-APP.md) |

## Schnellstart (Pine)
1. Inhalt von [`src/TOI.pine`](src/TOI.pine) in den TradingView **Pine Editor** kopieren → Speichern → **Zum Chart hinzufügen**.
2. Chart: `OANDA:XAUUSD` (o. ä.) auf **1m** oder **5m**.
3. Ausführlich: [`docs/INSTALLATION.md`](docs/INSTALLATION.md).

## Wie ein Signal entsteht (Kurzfassung)
1. **Score** Long und Short (0–100) aus 9 gewichteten Faktoren: EMA-Stack, Preis vs. EMA 200, Marktstruktur, HTF-Trend, RSI-Regime, MACD-Histogramm, VWAP, Volumen, Raum bis zur nächsten Gegenzone. Fehlende Daten fallen aus der Normierung.
2. **Trigger**: Pullback-Reclaim der EMA 20, Break of Structure oder MACD-Kreuzung.
3. **Filter**: Warm-up, Volatilitätsregime (ATR/ATR-Mittel), Überdehnung, optional Session.
4. **BUY**, wenn Trigger + Filter + Score ≥ 60 + Vorsprung ≥ 20 vor Short + Cooldown. SELL spiegelbildlich. Sonst **WAIT** mit Begründung.

Details: [`SPEC.md`](SPEC.md).

## Repainting in einem Satz
Im Standardmodus **„Bestätigt“** erscheinen Signale nur bei Kerzenschluss und verschwinden nie; Swings, Struktur, Zonen und Statistik werden nur auf geschlossenen Kerzen berechnet; der HTF-Filter nutzt nur abgeschlossene HTF-Kerzen. Linien wie EMA/VWAP und das Dashboard bewegen sich während der laufenden Kerze – vollständige Matrix: [`docs/REPAINTING.md`](docs/REPAINTING.md).

## Projektstruktur
```
src/TOI.pine             Indikator (einzige Datei, 16 Module)
tools/pine_lint.py       statischer Regel-Prüfer (kein Compiler)
tests/toi_model.py       Python-Referenzmodell der Signal-Logik
tests/test_toi_model.py  29 Unit-Tests
tests/test_engine_parity.py  Parität Python ↔ JS-Engine
web/                     Web-App (Oberfläche, Engine, Chart-Bibliothek, Tests)
dist/TOI-App.html        fertige Web-App in einer Datei
run_tests.sh             Lint + Tests
docs/                    ARCHITECTURE · INSTALLATION · REPAINTING · TESTING
```
Architektur: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Tests
```bash
./run_tests.sh
```
Benötigt Python ≥ 3.9 und für die Web-Engine Node.js ≥ 18 (keine Pakete). Ergebnisse und Grenzen: [`docs/TESTING.md`](docs/TESTING.md).

## Status V1.0.0 – ehrlich

**Funktioniert nachweislich (automatisiert geprüft):**
* Statischer Lint ohne Fehler/Warnungen (Projektregeln: v6, Overlay, kein Lookahead, keine Zukunftsreferenzen, v6-Fallen).
* Die Signal-Logik im Python-Referenzmodell: kausal (Ergebnisse vergangener Bars ändern sich nicht durch zukünftige Daten), Pivots erst nach Bestätigung, exakte Long/Short-Symmetrie, Schwellen/Cooldown/Warm-up eingehalten, plausible Richtung in synthetischen Trends.

**Offen / nicht verifiziert:**
* **Kompilierung in TradingView** – in dieser Umgebung gibt es keinen Pine-Compiler. Der Code wurde sorgfältig gegen die v6-Sprachregeln geschrieben, aber erst der Pine Editor gibt Gewissheit (Checkliste T1–T13 in `docs/TESTING.md`).
* Echtzeit-/Bar-Replay-Verhalten und visuelle Abnahme auf XAUUSD 1m/5m.
* Aussagekraft der Signale auf echten Marktdaten – es gibt im Projekt keine echten Kursdaten und keinen Backtest. Die chartinterne Statistik (TP1 vs. SL) ist eine grobe Orientierung ohne Spread, Slippage und Gebühren.

## Technische Einschränkungen
* Pine hat keine Includes; Modularität nur innerhalb einer Datei (Libraries würden eine Veröffentlichung voraussetzen).
* XAUUSD liefert bei den meisten Anbietern nur **Tick-Volumen**, manche gar keins – VWAP/Volumen sind entsprechend eingeschränkt bzw. deaktiviert.
* Die Szenario-Projektion ist ein **heuristisches** Modell (Drift + √t-Volatilitätskegel), keine Prognose; die Prozentwerte sind Gewichte, keine Wahrscheinlichkeiten.
* Swings sind systembedingt um R Bars verzögert (1m: 4 Bars, 5m: 3 Bars im Auto-Profil).
* Kurse auf eToro können von der TradingView-Datenquelle abweichen; Spreads sind nicht berücksichtigt.
* TradingView-Limits: max. 500 Labels (alte HH/HL-Labels verschwinden), max. 500 Bars Zeichnung in die Zukunft (Projektion ≤ 200, Linien ≤ 400 Bars).
