# TOI 2.0 – Trading-Intelligence-Plattform (Web-App)

Läuft vollständig im Browser, ohne Server und ohne Installation.
* **Online:** https://431lm.github.io/ETOt/app/ (GitHub Pages; Quelle Branch `claude/toi-pine-script-indicator-my1f1t`, Ordner `/docs`)
* **Als Datei:** `dist/TOI-App.html` doppelklicken

Analysewerkzeug: **kein Trading-Bot, keine Anlageberatung, keine echten Orders.** Das Demo-Konto handelt nur mit virtuellem Geld.

## Bereiche (Navigation oben, auf iPad hochkant und Handy unten)
| Bereich | Inhalt |
|---|---|
| **Übersicht** | Stärkstes Setup mit Level und Begründung, aktueller Chart-Zustand, Top-Setups, 24/7-Konten, Datenlage |
| **Radar** | Alle Märkte × Timeframes. Status, Signalstufe, Score, Kurs, Entry-Zone, Stop, TP1–TP4, Risiko, Raum, Trend, Setup/Trigger, Aktualität. Filter: Alle, Aktive Signale, Long, Short, Momentum, Breakout/Retest, Pullback, Trendwechsel, WAIT. Sortierung: Beste, Score, Risiko, Markt, Timeframe. Antippen öffnet Chart und Detail. |
| **Chart** | Kerzen 1m–1W, 13 schaltbare Ebenen: EMA 9/20/50/200, VWAP, Volumen, Struktur (HH/HL/LH/LL, BOS, Retest), S/R-Zonen, Trendband, Muster, Signale, Trade-Level, Projektion. Unterfenster RSI/MACD/ATR. Panel mit Live-Kurs, Countdown, Signalstufe, Scores, Vorschau der laufenden Kerze, Level Entry/SL/TP1–TP4 (mit eToro-Spalte, R-Abstand, Kopierknopf), Begründung, Indikatoren. |
| **Konto** | 24/7-Server-Konten (Gold, alle TFs) und Browser-Konten (je Markt + TF): Kennzahlen, Equity-Kurve, offene Positionen (Browser: manuell schließen), Journal, CSV, Backup, Regeln; Signal-Historie des Charts |
| **Statistik** | Trefferquote, Netto, Brutto, Profit-Faktor, Erwartungswert, Ø R, Ø Gewinn/Verlust, Serien, Drawdown, Kosten; Aufteilung nach Setup, Signalstärke, Session, Richtung; Vergleich der 24/7-Konten nach Timeframe |
| **Daten** | Verbindung und Aktualität, Kerzenprüfung (fehlend, ungültig, Duplikate, Qualität), PAXG↔XAUT-Vergleich, eToro-Referenz mit angepassten Leveln, Fehlerprotokoll |

## Datenquellen (tatsächlich verwendet)
| Quelle | Wofür | Schlüssel | Verbindung |
|---|---|---|---|
| Binance-Marktdaten `data-api.binance.vision` (REST) | Historie, Abfrage-Rückfall, 24h-Ticker, EUR/USD | keiner | Timeout 15 s, 2 Wiederholungen mit Backoff |
| Binance-Marktdaten `data-stream.binance.vision` (WebSocket) | Live-Kerzen des Charts + 24h-Mini-Ticker aller Radar-Märkte | keiner | **eine** Verbindung; Abo-Wechsel per SUBSCRIBE/UNSUBSCRIBE ohne Neuaufbau; Reconnect mit Backoff (1 s → 30 s); Watchdog baut nach 90 s Stille neu auf; „online“/„Tab sichtbar“ → sofort neu |
| Twelve Data (optional, nur Gold XAU/USD) | Spot-Gold | eigener kostenloser Schlüssel | Abfrage alle 2 min; **nicht getestet** (kein Schlüssel) |
| GitHub (raw) Branch `demo-konto-daten` | 24/7-Konten | keiner | Abruf alle 2 min |

**Märkte:** Gold = PAXG/USDT (Gold-Token, 1 Token = 1 Feinunze, Proxy für XAUUSD), Gold (XAUT) = XAUT/USDT (zweiter Gold-Token), Bitcoin = BTC/USDT, Ethereum = ETH/USDT. **Keine** eToro-Daten: Den Kurs von eToros „Gold (Non Expiry)“ gibst du unter *Daten → eToro-Referenz* von Hand ein, dann rechnet die App alle Level um.

**Aktualität (ehrlich):** „live“ nur bei einem Tick < 20 s. „aktuell (REST)“, wenn nur die Abfrage frisch ist (ruhiger Markt). „verzögert“ ab 20 s, „veraltet“ ab 90 s. „Markt geschlossen“ außerhalb der Gold-Handelszeiten. Die Simulation ist rot markiert und nie „live“.

## Signale
* **Stufen:** STRONG BUY, BUY, WAIT, SELL, STRONG SELL.
  * **BUY/SELL** = bestehende, getestete Regel: Trigger, Score ≥ 60, Vorsprung ≥ 20, Filter.
  * **STRONG** zusätzlich nur, wenn alle drei Bedingungen gelten (alle einstellbar):
    * Score ≥ 80
    * der höhere Timeframe zeigt in Signalrichtung
    * mindestens 1,5 R Raum bis zur Gegenzone
* **Score:** Anteil erfüllter Kriterien (0–100). **Keine Wahrscheinlichkeit.**
* **Begründung** zu jedem Zustand:
  * Dafür, Dagegen und ohne Daten
  * Risiken: RSI-Extrem, Gegenzone nah, Volatilität, HTF dagegen, keine Volumendaten, Überdehnung, Markt geschlossen
  * Trigger, Invalidierung (Stop + Swing) und warum noch kein Einstieg
* **Setup-Typen** (beschreibend): Breakout, Retest (BOS → Rückkehr zum gebrochenen Niveau → Schluss darüber), Pullback, Momentum, Trendwechsel, Muster, Trend, Range.
* **Level:** Entry, Stop (hinter dem letzten bestätigten Swing, sonst ATR), TP1–TP4 = 1–4 R (einstellbar). Ohne bestätigtes Signal sind die Level als **hypothetisch** markiert.
* **Bestätigt vs. vorläufig:**
  * Bestätigte Signale entstehen nur bei Kerzenschluss und verschwinden nie.
  * Die laufende Kerze zeigt „BUY?“ und gestrichelte Level, klar als vorläufig markiert.

## Paper-Trading
| | 24/7-Server-Konto | Browser-Konto |
|---|---|---|
| Läuft | immer (GitHub Actions, ~alle 15–90 min) | nur bei geöffneter App (holt nach) |
| Märkte/TF | Gold, 1m–1W (8 Konten) | jeder Markt × TF |
| Trades | automatisch aus Signalen | automatisch aus Signalen + manuell aus dem Chart-Panel |
| Regeln | Standard bei Kontostart | einstellbar (unten) |

**Regeln (Browser, einstellbar):**
* Startkapital 100 €, Risiko 2 % je Trade.
* Ausstieg: ½ TP1 + Rest TP2 (Stop → Einstand), ¼ je TP1–TP4 mit nachgezogenem Stop, alles TP1 oder alles TP2.
* Kosten: Spread 0,45, Slippage 0,10 (Einstieg und Stop-Ausstieg), Kommission % je Seite, Übernachtgebühr 22:00 UTC (freitags ×3).
* Hebel max. 1:20, max. Positionen.
* **Positionsgröße = Risiko ÷ Stop-Abstand.** Der Hebel begrenzt die Größe nur nach oben und erhöht nie das Risiko. Margin wird angezeigt.

## Bekannte Einschränkungen
* PAXG/XAUT sind Gold-Token, kein Spot-XAUUSD; eToro-Kurse weichen ab (manueller Abgleich).
* GitHub startet die 24/7-Läufe verzögert (beobachtet 60–90 min). Gebucht wird zum Schlusskurs der Signalkerze, für 1m/5m ist das zu optimistisch.
* Die Browser-Speicher von Safari-Tab und Home-Bildschirm-App sind auf dem iPad getrennt.
* Twelve Data ist ungetestet.
* Mehrere Märkte nur aus Binance-Marktdaten; keine Aktien oder Indizes ohne Schlüssel.
* Live-Performance (Messung siehe `docs/TESTING.md`): rund 36–43 % Hauptthread-Auslastung bei 4-fach gedrosselter CPU und laufendem Live-Markt.

## Aufbau
```
web/index.html       Layout + Design (Dark-Terminal, responsive, Bottom-Navigation < 1000 px)
web/js/app.js        Oberfläche: Navigation, Chart + Overlay, Panel, Radar, Konto, Statistik, Daten
web/js/data.js       Märkte, REST (Timeout/Retry), StreamClient (1 WebSocket, Reconnect, Watchdog, SUBSCRIBE), Validierung, Aktualität
web/js/radar.js      Radar-Einträge, Signalverfolgung, Ranking, Filter (rein, getestet)
web/toi-engine.js    Signal-Engine, Stufen, Begründung, Retest, Paper-Trading, Statistik (rein, getestet)
web/build.py         → dist/TOI-App.html + docs/app/index.html (alles eingebettet)
bot/paper-runner.js  24/7-Konten (GitHub Actions)
```
