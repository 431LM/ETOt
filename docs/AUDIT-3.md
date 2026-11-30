# TOI – Phase-0-Audit (Master Development, Stand 2026-11-30)

## 1 Architektur (Ist)

| Schicht | Datei(en) | Rolle |
|---|---|---|
| Pine-Indikator | `src/TOI.pine` | TradingView v6, unverändert seit 1.0 |
| Engine | `web/toi-engine.js` | Indikatoren, Score, Signale, Paper-Konto (UMD: Browser, Worker, Node) |
| Daten | `web/js/data.js` | Binance REST/WebSocket, Validierung, Datenstatus |
| Radar/Selector | `web/js/radar.js` | Einträge, Governance-Status, Entscheidung |
| Strategy Lab | `web/js/lab.js`, `bot/lab-run.js` | Strategien, Backtest, Robustheit, Gate, Lebenszyklus |
| Risk Engine | `web/js/risk.js` | unabhängige Prüfung jedes Einstiegs |
| UI | `web/index.html`, `web/js/app.js` | iPad-Web-App (GitHub Pages) |
| 24/7-Runner | `bot/paper-runner.js`, `.github/workflows/demo-konto.yml` | Paper-Konten auf Branch `demo-konto-daten` |
| Python-Modell | `tests/toi_model.py` | Referenz für Paritätstests |

## 2 Funktionsstatus

| Funktion | Status |
|---|---|
| Engine-Signale, Score, TP1–TP4, Parität Python↔JS | FUNKTIONIERT UND GETESTET |
| Datenschicht (Stream, Reconnect, Validierung, Datenstatus LIVE…RECOVERING) | FUNKTIONIERT UND GETESTET |
| Paper-Trading Browser + 24/7 (Ausführungsmodell v2, Ablauf, Invalidierung) | FUNKTIONIERT UND GETESTET |
| Strategy Lab (OOS, WF, MC, Kosten, PBO, DSR, Trial-Log) | FUNKTIONIERT UND GETESTET |
| Strategy Registry + Lebenszyklus | FUNKTIONIERT UND GETESTET |
| Risk Engine + Kill-Switch | FUNKTIONIERT UND GETESTET (Browser + Runner) |
| Selector / KEIN TRADE | FUNKTIONIERT UND GETESTET (Unit + E2E) |
| Regime-Engine | TEILWEISE – im Lab (Auswertung je Regime), nicht als Live-Anzeige |
| EVENT_RISK | BLOCKIERT DURCH DATEN – kein lizenzierter Wirtschaftskalender ohne Schlüssel |
| eToro-Kurs | BLOCKIERT DURCH DATEN – keine offizielle öffentliche API; nur manueller Abgleich |
| Spot-Gold-Feed | BLOCKIERT DURCH DATEN – Pyth erfordert seit 2026-08 einen Schlüssel |
| Paper → PROVISIONAL | TEILWEISE – Kriterien definiert, Prüfung nicht automatisiert |
| Korrelation / Portfolio-Matrix | FEHLT (nur Summen-Exposure) |
| Drift-Monitoring | FEHLT |
| Python-Modell für neue Module | FEHLT (Lab/Risk nur in JS getestet) |
| Pine-Indikator auf eToro | BLOCKIERT DURCH ARCHITEKTUR – eToro bietet keine Skript-Einbindung |

## 3 Kritische Befunde

1. **Rückwirkende Einstiege (behoben, kritisch).** Der 24/7-Runner startet laut Beobachtung nur alle 60–90 min und füllte Signale zum Schlusskurs der Signalkerze – also zu einem Preis, der beim Lauf längst vergangen war. Die Ergebnisse waren dadurch zu günstig. Jetzt gilt: Einstieg zum Kurs bei Erkennung, alte Signale verfallen (EXPIRED), überholte werden INVALIDATED. Im Browser werden Signale aus der Zeit vor App-Start nicht mehr gefüllt.
2. **Keine Strategie-Validierung (behoben).** Signale wurden ohne Nachweis eines Edges als Kauf/Verkauf angezeigt. Jetzt Registry + Gate; TOI-Core ist REJECTED und wird im Radar BLOCKED.
3. **Keine unabhängige Risikoprüfung (behoben).** Positionsgröße lag in der Paper-Logik. Jetzt Risk Engine vor jedem Einstieg (automatisch und manuell).
4. **Frühere Backtests nicht reproduzierbar (behoben).** Daten jetzt in `research/data/` mit Quelle und Abrufzeit; alle Varianten im Trial-Log.

## 4 Daten- und Sicherheitsprobleme

* Datenquelle ist Binance-Marktdaten (öffentlich, ohne Schlüssel). PAXG/XAUT ≠ Spot-Gold ≠ eToro-Instrument – überall gekennzeichnet.
* `api.binance.com` antwortet aus US-Regionen mit 451; genutzt wird `data-api.binance.vision`.
* Keine Schlüssel im Repository. Twelve-Data-Schlüssel (optional) liegt nur im Browser-Speicher des Nutzers.
* Repository ist öffentlich: Paper-Konten und Ergebnisse sind einsehbar (gewollt, keine personenbezogenen Daten).
* Keine Echtgeld-Orders, kein eToro-Login, keine Scraper.

## 5 Teststatus (tatsächlich ausgeführt am 2026-11-30)

* Node: 87 Tests bestanden (`node --test web/test/*.test.js`)
* Python: 32 Tests bestanden (Modell + Parität)
* E2E (Chromium, Live-Daten, Desktop + iPad + iPhone): 24 Prüfungen bestanden
* Lab-Lauf: 26 Kombinationen, siehe `docs/GOVERNANCE.md` §6

## 6 Technische Schulden

* `web/js/app.js` ist groß (> 1300 Zeilen) – sollte in Ansichtsmodule zerlegt werden.
* Browser-Konten in `localStorage` (Größe begrenzt, gerätegebunden).
* GitHub-Cron unzuverlässig (60–90 min statt 15 min) – für 4h-Strategien ausreichend, für 1m/5m nicht.
* Radar rechnet Strategie-Einträge per Backtest-Replay über 900 Kerzen; bei vielen Strategien teuer.

## 7 Prioritäten und Plan

| Prio | Phase | Stand |
|---|---|---|
| 1 | Ausführung ehrlich machen (keine rückwirkenden Fills) | erledigt |
| 2 | Data Engine (Status, keine Signale bei schlechten Daten) | erledigt |
| 3 | Registry, Lab, Gate, Lebenszyklus | erledigt |
| 4 | Risk Engine + Kill-Switch | erledigt |
| 5 | Selector/Radar mit Governance, KEIN TRADE | erledigt |
| 6 | Regime-Anzeige live im Chart | offen |
| 7 | Paper-Auswertung (Vorwärts vs. Backtest), PROVISIONAL-Prüfung | offen |
| 8 | Drift-Monitoring (SUSPENDED) | offen |
| 9 | Korrelation/Portfolio-Matrix, Performance je Monat/Tag | offen |
| 10 | app.js modularisieren, weitere Katalog-Strategien rekonstruieren | offen |
