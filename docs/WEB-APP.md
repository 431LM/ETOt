# TOI Web-App (eigenständig, ohne TradingView)

Die Web-App zeigt dieselbe Analyse wie der Pine-Indikator in einer eigenen Seite. Sie läuft komplett im Browser, braucht keinen Server und keine Installation.

## Starten am iPad / Handy (GitHub Pages)
Die App liegt zusätzlich unter `docs/app/index.html`. Einmalig in GitHub einschalten: **Settings → Pages → Source: Deploy from a branch → Branch `claude/toi-pine-script-indicator-my1f1t`, Ordner `/docs` → Save**. Danach ist sie unter `https://431lm.github.io/ETOt/app/` erreichbar. In Safari über **Teilen → Zum Home-Bildschirm** als App-Symbol ablegen.

## Starten am PC
1. `dist/TOI-App.html` herunterladen.
2. Doppelklick, die Datei öffnet sich im Browser (Chrome, Edge, Firefox, Safari).
3. Oben Datenquelle und Timeframe wählen (1m, 5m, 15m, 1h, 4h, 1D).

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


## Version 1.3: Timeframes, Live-Stream, Muster, Inspektor
**Timeframes 1m · 5m · 15m · 1h · 4h · 1D** mit eigenem Profil je Timeframe:
| TF | Swing L/R | Cooldown | HTF-Filter | Timeout Demo-Konto |
|---|---|---|---|---|
| 1m | 8/4 | 10 | 15m | 60 Kerzen |
| 5m | 5/3 | 4 | 1h | 60 |
| 15m | 5/3 | 3 | 4h | 48 |
| 1h | 5/3 | 3 | 4h | 48 |
| 4h | 4/2 | 2 | 1D | 30 |
| 1D | 3/2 | 2 | 1 Woche (EMA 10/40, Wochenbeginn Montag) | 20 |

**Live statt Abfrage:** Mit Binance läuft ein WebSocket-Stream. Die laufende Kerze bewegt sich bei jedem Handel, ihre vorläufige Bewertung wird höchstens einmal pro Sekunde neu berechnet. Bei Kerzenschluss folgt sofort die volle Neuberechnung. Eine Abfrage alle 30 s dient als Sicherheitsnetz. Bricht der Stream ab, verbindet die App neu, und der Status zeigt „Abfrage“. Ein bereits geladener Timeframe öffnet sich sofort aus dem Zwischenspeicher (~150 ms).

**Inspektor:** Fährst du über eine Kerze oder tippst sie auf dem iPad an, zeigt die App ihre Analyse: OHLC, Score Long/Short, Signal oder Grund, erkannte Muster, RSI, Struktur und HTF.

**Gold-Handelszeiten:** Wochenend- und Pausen-Kerzen werden ausgeblendet. Der Chart sieht damit aus wie ein XAUUSD-Chart. Während der Markt geschlossen ist, zeigt der Status „Gold-Markt geschlossen“.

**Bekannte Muster** (nur geschlossene Kerzen, symmetrisch Long/Short, Mindestgröße relativ zur ATR):
* Kerzen: Bullish/Bearish Engulfing, Hammer / Shooting Star (nur am lokalen Tief/Hoch der letzten 5 Kerzen), Morning/Evening Star, Three White Soldiers / Three Black Crows, Doji und Inside Bar (neutral, nur Info).
* Chartmuster: **Doppelboden / Doppeltop** aus zwei bestätigten Swings innerhalb von 0,5 ATR. Gemeldet wird erst beim Schlusskurs jenseits der Nackenlinie, nie vorher.
* Im Chart erscheinen sie als grüne/rote Punkte. Namen zeigt der Inspektor, auf Wunsch auch direkt im Chart (Einstellungen).
* **In Score/Trigger standardmäßig AUS.** Im Test auf echten Kursen brachten die Muster keinen konsistenten Vorteil (siehe unten). Schaltbar unter Einstellungen als „experimentell“.

**Demo-Konto je Timeframe:** Jeder Timeframe hat sein eigenes Konto. Ein bestehendes Konto aus Version 1.2 wird automatisch übernommen. **Übernachtgebühren** sind neu: Abrechnung 22:00 UTC, freitags dreifach. Standard 0,02 % des Positionswerts je Nacht, ein Platzhalter. Den echten Satz findest du auf eToro bei Gold unter Gebühren und stellst ihn unter „Konto-Regeln“ ein.

### Backtest auf echten PAXG-Kursen (29.11.2026; Standardregeln, Spread 0,45, Übernacht 0,02 %, nur Gold-Handelszeiten)
| TF | Zeitraum | Muster | Trades | Quote | Profit-Faktor | Konto | 1. Hälfte | 2. Hälfte |
|---|---|---|---|---|---|---|---|---|
| 1m | 2 Tage | aus | 50 | 34 % | 0,48 | 73 € | 83 € | 88 € |
| 5m | 15 Tage | aus | 86 | 52 % | 1,01 | 101 € | 103 € | 100 € |
| 15m | 2 Monate | aus | 137 | 45 % | 0,71 | 67 € | 72 € | 95 € |
| 1h | 8 Monate | aus | 128 | 46 % | 0,87 | 84 € | 87 € | 99 € |
| **4h** | **16 Monate** | aus | **80** | **56 %** | **1,51** | **134 €** | **112 €** | **120 €** |
| 1D | 6 Jahre | aus | 76 | 53 % | 1,20 | 112 € | 97 € | 115 € |
| 5m / 15m / 1h / 4h / 1D | | **an** | | | 0,91 / 0,63 / 0,98 / 1,44 / 1,18 | 93 / 60 / 98 / 130 / 110 € | | |

Die Hälften-Spalten sind jeweils ein frisches 100-€-Konto nur für diese Hälfte. Einordnung:
* **4h ist der einzige Timeframe, der in beiden Hälften klar positiv ist.** Kürzere Timeframes verlieren nach Kosten.
* Die Muster verbessern das Ergebnis nicht verlässlich. Sie bleiben ein visuelles Hilfsmittel.
* In der App kann das 4h-Konto abweichen (z. B. +46 %), weil das Fenster etwas anders abgegrenzt ist (Wochenend-Kerzen, Historienbeginn).
* Alles beruht auf PAXG, nicht auf eToro-Kursen. Vergangene Ergebnisse sind keine Garantie.


## Version 1.4: 24/7-Demo-Konto (läuft auch bei geschlossener App)
Ein GitHub-Actions-Workflow (`.github/workflows/demo-konto.yml`) startet **alle 15 Minuten** `bot/paper-runner.js`. Der Runner lädt die aktuellen Kurse, berechnet mit **derselben Engine wie die App** die Signale und führt die Demo-Konten fort. Es gibt **ein Konto je Timeframe (1m–1D), jedes mit 100 € Start** ab dem ersten Lauf. Gerechnet wird nur vorwärts, nichts wird rückwirkend gebucht.

* **Wann wird gekauft?** Wenn auf einer geschlossenen Kerze alle Kriterien erfüllt sind (Trigger + Score ≥ 60 + Vorsprung ≥ 20 + Filter), der **Gold-Markt offen** ist und das Konto **keine offene Position** hat. Dann wird ein Demo-Trade nach den Konto-Regeln eröffnet (2 % Risiko, ½ TP1 + Rest TP2, Spread, Übernachtgebühren).
* **Speicherort:** Branch `demo-konto-daten` (`konto-1m.json` … `konto-1D.json`, `uebersicht.json`). Jeder Lauf ist ein Commit, die Historie ist damit nachvollziehbar.
* **Anzeige:** Gedächtnis-Zentrum → **„24/7-Server“** (Standard). Oben eine Übersicht aller Konten, darunter das Konto des gewählten Timeframes. Neue Trades melden sich als Hinweis, die Daten werden jede Minute neu abgerufen. „Browser“ zeigt weiterhin das lokale Konto.
* **Einstellungen:** Das Server-Konto nutzt die **Standard-Einstellungen**. Änderungen in der App (Schwelle, Muster …) wirken nur auf Anzeige und Browser-Konto.
* **Verzögerung:** GitHub startet geplante Läufe oft einige Minuten später. Gebucht wird trotzdem zum Schlusskurs der Signalkerze, genau wie im Backtest. Für 4h/1D ist das realistisch. Bei 1m/5m ist es optimistisch, weil man real erst später einsteigen könnte.
* **Robustheit:** Fällt ein Lauf aus, holt der nächste alle verpassten Kerzen nach. Getestet: viele Einzelläufe ergeben exakt dasselbe Konto wie ein Lauf am Ende. Längere Ausfälle (1m > ~5 Tage) erscheinen als Lücke.
* **Grenzen von GitHub:** Bei öffentlichen Repositories ist Actions kostenlos. GitHub pausiert geplante Workflows nach 60 Tagen ohne Repository-Aktivität. Dann unter Actions wieder aktivieren.

**Einmalig nötig:** In GitHub unter **Actions** prüfen, dass Workflows erlaubt sind, und den Workflow „Demo-Konto 24/7“ einmal per **Run workflow** starten (danach läuft er automatisch). Unter *Settings → Actions → General → Workflow permissions* muss „Read and write permissions“ erlaubt sein, falls der Lauf beim Speichern scheitert.


## Version 1.5: flüssiger und früher
* **Keine Hänger mehr durch Rechnen:** Die Analyse läuft im Hintergrund (Web Worker). Die Oberfläche zeichnet nur noch. Gemessen mit 4× gedrosselter CPU und Live-Ticks sank die Auslastung des Haupt-Threads bei 1m von 95 % auf 32 %, bei 4h von 47 % auf 28 %. Auf dem iPad übernimmt zusätzlich die GPU das Zeichnen. Im Testbrowser lief das ohne GPU, die echten Werte dürften also besser sein.
* **Projektion live:** Der Szenario-Kegel startet an der laufenden Kerze und bewegt sich mit jedem Tick sofort mit. Abschaltbar unter Einstellungen → „Projektion live“.
* **Vorschau statt Warten:** Was sich auf der laufenden Kerze abzeichnet, erscheint sofort und ist klar als vorläufig markiert: „BUY?“/„SELL?“-Pfeil, Muster mit „?“, im Panel „⏳ Mögliches BUY bei Kerzenschluss“. Erst bei Kerzenschluss wird daraus ein echtes Signal (das kein Repainting hat). Fällt die Vorschau weg, war es eben kein Signal.
* **Live-Kurs und Countdown** oben im Panel: Der Kurs blitzt grün/rot auf, der Balken zeigt die verbleibende Zeit bis Kerzenschluss.
* **Bewusst geblieben:** Swing-Punkte (und damit Doppelboden/-top) sind systembedingt erst einige Kerzen nach dem Hoch/Tief bestätigt. Würde man das abkürzen, verschwänden Swings wieder (Repainting).
