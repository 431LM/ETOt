# TOI Web-App (eigenständig, ohne TradingView)

Die Web-App zeigt dieselbe Analyse wie der Pine-Indikator in einer eigenen Seite. Sie läuft komplett im Browser, braucht keinen Server und keine Installation.

## Starten am iPad / Handy (GitHub Pages)
Die App liegt zusätzlich unter `docs/app/index.html`. Einmalig in GitHub einschalten: **Settings → Pages → Source: Deploy from a branch → Branch `claude/toi-pine-script-indicator-my1f1t`, Ordner `/docs` → Save**. Danach ist sie unter `https://431lm.github.io/ETOt/app/` erreichbar. In Safari über **Teilen → Zum Home-Bildschirm** als App-Symbol ablegen.

## Starten am PC
1. `dist/TOI-App.html` herunterladen.
2. Doppelklick, die Datei öffnet sich im Browser (Chrome, Edge, Firefox, Safari).
3. Oben Datenquelle und Timeframe (1m / 5m) wählen.

Die Datei enthält Chart-Bibliothek und Engine. Eine Internetverbindung braucht sie nur für die Kursdaten.

## Datenquellen
| Quelle | Instrument | Schlüssel | Aktualisierung | Status |
|---|---|---|---|---|
| **Binance** (Standard) | PAXG/USDT, ein Gold-Token (1 Token = 1 Feinunze) | keiner | alle 10 s | getestet (live, 1m und 5m) |
| **Twelve Data** | XAU/USD (Spot-Gold) | kostenloser Schlüssel von twelvedata.com, eintragen unter *Einstellungen* | alle 120 s (Free-Tarif: 800 Abrufe/Tag) | **nicht getestet**, kein Schlüssel vorhanden |
| **Demo** | synthetische Zufallsdaten | keiner | alle 2 s | getestet, nur zum Ausprobieren |

**PAXG ist nicht dasselbe wie XAUUSD.** Der Token folgt dem Goldpreis eng, wird aber rund um die Uhr gehandelt. Am Wochenende bewegt sich PAXG, Spot-Gold nicht. Kleine Auf- oder Abschläge sind normal. Für Abweichungen gegenüber eToro gibt es den **eToro-Abgleich**.

Pyth (wie `PYTH:XAUUSD` auf TradingView) verlangt seit August 2026 einen API-Schlüssel und ist deshalb nicht eingebaut.

## eToro-Abgleich
Trage den aktuellen eToro-Kurs ein und klicke „Übernehmen“. Die App merkt sich die Differenz zur Datenquelle und zeigt alle Level zusätzlich in der Spalte **eToro** an. Die Differenz ändert sich mit der Zeit (Spread, Token-Aufschlag), also regelmäßig neu abgleichen. Nach 60 Minuten weist die App darauf hin.

## Was angezeigt wird
* **Chart:** Kerzen, EMA 9/20/50/200, VWAP (nur bei gültigem Volumen), bestätigte Swings (HH/HL/LH/LL), BUY-/SELL-Pfeile mit Score, S/R-Zonen als Rechtecke, Entry/SL/TP-Linien des letzten Signals, Szenario-Kegel (Bull/Basis/Bear mit heuristischen Gewichten).
* **Signal-Karte:** BUY / SELL / WAIT der letzten **geschlossenen** Kerze mit Begründung. Darunter der vorläufige Zustand der laufenden Kerze, der nicht als Signal zählt.
* **Level:** Entry, SL, TP1, TP2 für die führende Seite, als Quellpreis und eToro-angepasst, mit Kopier-Knopf.
* **Faktoren:** alle 9 Score-Faktoren mit ✓ / ◐ / ✗ / – (keine Daten).
* **Signal-Historie:** alle Signale der geladenen Historie mit Auswertung „TP1 zuerst / SL zuerst / Timeout“. SL und TP1 in derselben Kerze zählen als SL. Spread und Gebühren sind nicht enthalten.
* **Alarm:** Ton und Browser-Benachrichtigung bei neuem Signal (Knopf „Alarm“, Tab muss offen bleiben).

## Repainting
Wie im Pine-Modus „Bestätigt“: Signale, Swings, Struktur, Zonen und Statistik werden **nur aus geschlossenen Kerzen** berechnet. Ein Signal-Pfeil verschwindet nicht mehr. Der HTF-Filter (1m → 15m, 5m → 60m) nutzt nur abgeschlossene HTF-Perioden. Die laufende Kerze erscheint nur als „vorläufig“.

## Aufbau
```
web/index.html          Oberfläche (lädt vendor/ + toi-engine.js)
web/toi-engine.js       Rechen-Engine (ohne DOM), Port des Python-Referenzmodells + HTF-Filter
web/vendor/             TradingView Lightweight Charts 4.2.3 (Apache-2.0, Lizenz beiliegend)
web/build.py            baut dist/TOI-App.html (alles in einer Datei)
web/test/               Node-Tests + Fixtures mit echten PAXG-Kerzen
tests/test_engine_parity.py   prüft JS-Engine ↔ Python-Modell Bar für Bar
```
Nach Änderungen an `web/`: `python3 web/build.py` ausführen.

## Getestet (tatsächlich ausgeführt)
* Parität: Die JS-Engine liefert auf 4 Datensätzen **Bar für Bar identische** Scores, Signale, Struktur, Zonen, Level und Statistik wie das Python-Modell.
* Node-Tests: HTF ohne Lookahead (Abschneiden ändert keine früheren Werte), Kausalität der gesamten Engine mit HTF, Signalregeln, Projektion, Lauf auf echten PAXG-Kerzen (1m/5m).
* Headless-Chromium (Playwright) mit `dist/TOI-App.html`: Demo, Binance 1m und Binance 5m laden live ohne Konsolenfehler. Mobilansicht 390 px ohne horizontalen Überlauf. eToro-Abgleich, Einstellungen und fehlender Twelve-Schlüssel funktionieren.

## Offen
* Twelve-Data-Anbindung ungetestet (kein Schlüssel).
* Binance kann in manchen Ländern oder Netzen gesperrt sein (in den USA HTTP 451). In Deutschland ist der Marktdaten-Endpunkt normalerweise erreichbar.
* Browser-Benachrichtigungen erlauben manche Browser für lokal geöffnete Dateien (`file://`) nicht. Der Ton funktioniert trotzdem.
* Keine Aussage über die Qualität der Signale auf echten Märkten (siehe `docs/TESTING.md`).

## Gedächtnis-Zentrum · Demo-Konto (virtuell)
Ein virtuelles Konto handelt **jedes Signal der App automatisch** und merkt sich jeden Trade. Es wird kein echtes Geld bewegt und keine Order gesendet.

**Starten**
* **Neues Konto ab jetzt:** startet mit 100 € und handelt ab dem nächsten Signal.
* **Konto rückwirkend ab Historie:** handelt sofort alle Signale der geladenen Historie nach (1m ≈ 3 Tage, 5m ≈ 11 Tage) und läuft danach live weiter.

**Regeln** (unter „Konto-Regeln“ einstellbar, gelten ab dem nächsten neuen Konto)
| Regel | Standard |
|---|---|
| Startkapital | 100 € |
| Risiko je Trade | 2 % des aktuellen Kontostands (Verlust bis SL) |
| Positionsgröße | Risiko ÷ Stop-Abstand, begrenzt durch Hebel 1:20 |
| Einstieg | Schlusskurs der Signalkerze |
| Ausstieg | ½ bei TP1, dann Stop auf Einstand, Rest bei TP2 (alternativ: alles TP1 / alles TP2) |
| Timeout | nach 60 Kerzen zum Schlusskurs |
| Kosten | Spread 0,45 USD je Unze, sofort abgezogen; keine Übernachtgebühren |
| Gleichzeitige Positionen | 1. Signale während einer offenen Position werden übersprungen und gezählt |
| Gleiche Kerze trifft SL und Ziel | zählt als SL (konservativ) |
| Währung | Gewinne in USD, umgerechnet mit dem aktuellen EUR/USD-Kurs (Binance EURUSDT, Ersatzwert 1,09) |

**Kennzahlen:** Kontostand, Equity inkl. offener Position, Gewinn/Verlust, W/L/BE, Trefferquote, Profit-Faktor, Ø Gewinn/Verlust, maximaler Drawdown, übersprungene Signale, Equity-Kurve, Journal aller Trades (als CSV exportierbar).

**Gedächtnis / Speicherung**
* Das Konto liegt im Speicher **dieses Browsers auf diesem Gerät** (localStorage). Neuladen der Seite ändert nichts, kein Trade wird doppelt gezählt.
* Ist die App geschlossen, läuft das Konto nicht. Beim nächsten Öffnen werden die verpassten Kerzen aus der Historie nachgeholt, soweit sie noch geladen werden können (1m ≈ 3 Tage, 5m ≈ 11 Tage). Längere Pausen erscheinen als **Lücke**.
* Safari-Tab und Home-Bildschirm-App haben **getrennte Speicher**. Nutze immer denselben Weg. „Backup speichern“ / „Backup laden“ sichert das Konto als Datei.
* Das Konto gehört zu Datenquelle und Timeframe, mit denen es gestartet wurde. Bei anderer Auswahl pausiert es.

**Gold-Handelszeiten:** Standardmäßig entstehen keine Signale, wenn Gold (und damit Gold auf eToro) geschlossen ist: Freitag 21:00 bis Sonntag 23:00 UTC sowie täglich 21:00–23:00 UTC (Einstellungen → „Nur Gold-Handelszeiten“). PAXG läuft in dieser Zeit weiter, aber mit winzigen Kerzen, in denen der Spread jeden Trade zunichtemacht.

**Ehrliche Einordnung der ersten Ergebnisse** (echte PAXG-Kurse, Stand 29.11.2026, Standardregeln inkl. Spread, mit Gold-Handelszeiten):
| Timeframe | Zeitraum | Trades | Trefferquote | Profit-Faktor | Konto |
|---|---|---|---|---|---|
| 5m | 17 Tage | 95 | 55 % | 1,11 | 109,96 € |
| 1m | 3,5 Tage (davon ~2,5 Handelstage) | 49 | 35 % | 0,48 | 73,74 € |

Ohne Spread: 5m 119 €, 1m 81 €. Auf **1m frisst der Spread einen großen Teil der Bewegung**, und auch ohne Kosten ist das Ergebnis negativ. Die Stichproben sind **viel zu klein** für eine belastbare Aussage. Das Demo-Konto ist genau dafür da, über Wochen echte Daten zu sammeln.
