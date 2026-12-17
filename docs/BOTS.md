# TOI 4.2 – Bots (Scalper/Daytrader, gewinnorientiert, nur Paper)

## MEGAMIND Micro-Scalper (4.23, 2026-12-17)

`megamind-gold` und `megamind-eurusd` handeln jetzt 1-Minuten-Scalping. Sie laufen in einer eigenen Engine (`server/micro-engine.js`, `engine: "micro"` in `server/bots.json`).

* Konto: 50 USD je Bot.
* Hebel: höchstens 20× Gold, 30× EUR/USD.
* Risiko: 1 % je Trade.
* Ziel: 0,60 USD netto.
* Ausführung: Paper und eToro-Demo, keine Echtgeld-Orders.

Bisher ist keine Strategie qualifiziert. Vollständiger Bericht, Regeln und Zahlen: `docs/MICRO.md`.

Der Abschnitt zu Gen 2 unten beschreibt den alten Stand dieser beiden Bots.

## MEGAMIND v2 · Gen 2 Order Flow (4.22, 2026-12-14)

Es gibt zwei neue Bots, die die Order-Flow-Vorhersage handeln: `megamind-gold` (Gold, 100 € × 20) und `megamind-eurusd` (EUR/USD, 100 € × 30). Beide laufen auf 1h im Dauerbetrieb und verwenden die Strategie `gen2-flow-3r`, fest eingestellt.

* **Daten:** Binance-Spot-Stellvertreter, nicht das eToro-Instrument.
  * Gold: PAXG/USDT + XAUT/USDT.
  * EUR/USD: EUR/USDT.
  * Kerzen mit Taker-Buy-Volumen, aggTrades und Orderbuch-Tiefe.
  * Futures (Open Interest, Funding, Long/Short, Liquidationen) nur, wenn der Server `fapi.binance.com` erreicht. Er prüft das alle 6 h.
* **Modell:** logistische Regression, 14 Merkmale (Delta-z, CVD-Steigung, Divergenz, Absorption, Wechsel, Sweep, POC-Abstand, Lage in der Value Area, Orderbuch, Wände, Stopp-Sog, OI, Tape, Momentum).
  * Ziel: Richtung über 4 Kerzen, nur Bewegungen über den Kosten.
  * Lernt nach jeder Stunde aus dem eToro-Schluss.
  * Zustand liegt in `TOI_DATA/flow-<Markt>-3600.json`, die Stellvertreter-Kerzen in `bars-FLOW-<Symbol>-3600.json`.
* **Handel:** Einstieg ab 58 % für eine Richtung. Stop hinter dem abgeholten Stopp-Cluster (1,2–2,5 ATR), sonst 2 ATR. Ziel 3R netto, höchstens 4 Kerzen. Ohne aktuelle Vorhersage gibt es keinen Einstieg.
* **Messung vor dem Start (nach Kosten, kein Beleg):**
  * Gold 1h: Ø +0,07 R bei 60–61 % richtiger Richtung, etwa 7 Trades je Handelstag.
  * EUR/USD 1h: Ø −0,04 R bei 63,5 %.
* **Ehrlich:** Die Wahrscheinlichkeiten sind Modellwerte, keine Gewinnwahrscheinlichkeiten. Für Options-Flow und Gamma gibt es keine freie, erlaubte Datenquelle, deshalb fehlen sie.

## Ausbruch-Scanner Aktien (4.21, 2026-12-14)

- `server/scanner.js`, Takt 15 min, 34 US-Aktien bei eToro, 1h. API: `/api/scanner`, Kurzfassung in `/api/overview` (`scanner`).
- Regel: `turtle-donchian-3r`, nur Long, `Lab.usFlat`, Kosten 0,075 % + 0,02 % je Seite. Treffer = Long-Signal auf der letzten abgeschlossenen Kerze mit Ausführung im Fenster 10–15 Uhr New York.
- Beleg (gepoolt über alle Aktien): ≥ 60 Trades, Mittel > 0 R, beide Hälften > 0, t ≥ 2, ×2 Kosten > 0.
- Handelt nicht. Erste Messung (14.12.): 444 Trades, Ø −0,19 R, t −5,1, also nicht qualifiziert.
- Ein Bot, der Scanner-Treffer handelt, wäre erst sinnvoll, wenn der Beleg qualifiziert ist. Das muss der Nutzer freigeben.

## Stand 4.20 (2026-12-13) – 4 Gold-Bots, 6 Bots auf weiteren eToro-Märkten

**Vorgaben des Nutzers:**
- Nur noch 4 Bots handeln Gold: Golden Martin Ratio, Kian und zwei weitere Strategien. Gewählt: RSI(2) 1h und Fibonacci 1h, die einzigen mit Research-Beleg nach Kosten.
- Die anderen 6 Bots werden zurückgesetzt und spezialisieren sich auf Forex, Rohstoffe, Indizes und Aktien. Gewählt: „Mehr Aktien“.
- Sie suchen hohen Hebel und hohe Prozente. Einstieg nur, wenn es nach oben geht, mit 100 € Einsatz und höchstem Hebel. Entscheidung: nur Long, nur mit Beleg.

**Umsetzung:**

| Bot (id) | Markt (eToro) | Hebel | Strategie (Start) |
|---|---|---|---|
| gold-martin | Gold (Non Expiry) | 20× | Golden Martin Ratio 1m (fest) |
| gold-vwap | Gold (Non Expiry) | 20× | Kian Golden Ratio 15m (fest) |
| gold-sweep | Gold (Non Expiry) | 20× | RSI(2) 1h |
| gold-rsi | Gold (Non Expiry) | 20× | Fibonacci OTE 1h (fest) |
| gold-trend | EUR/USD | 30× | RSI(2) 1h, Research wählt aus 6 Kandidaten |
| gold-momentum | Öl (Non Expiry) | 10× | wie oben |
| gold-donchian | NASDAQ100 (Non Expiry) | 20× | wie oben |
| gold-breakout | NVIDIA | 5× | wie oben |
| btc-trend | Tesla | 5× | wie oben |
| btc-breakout | Apple | 5× | wie oben |

- **Hebel:** jeweils der Höchst-Hebel, den eToro Privatkunden erlaubt (Forex 30, Index 20, Rohstoff 10, Aktie 5). Der Einsatz ist immer 100 €. Die Risk-Engine verlangt weiterhin: Verlust am Stop ≤ 90 % des Einsatzes.
- **Nur Long:** Live sperrt `ctx.blockDir` Shorts, im Research verwirft `longOnly()` Short-Einstiege. Gemessen wird also genau das, was gehandelt wird.
- **Nur mit Beleg:** Mit `requireQualified` steigt ein Bot erst ein, wenn eine Kandidaten-Strategie auf genau diesem Markt den Research-Test besteht. Dafür nötig: WF ≥ 30 Trades, E > 0, ≥ 3/5 Folds positiv, ×2 Kosten > 0, P(E ≤ 0) < 0,5. Der Bot wechselt dann automatisch zu ihr. „Sicher“ ist dabei nichts. Ein bestandener Test heißt nur: Auf den vergangenen Daten war die Strategie nach Kosten positiv.
- **Daten:** eToro-Kerzen über den Server. eToro liefert je Abruf höchstens 1000 Kerzen (1h ≈ 6 Wochen Forex/Index, ≈ 5 Monate Aktien). Der Worker speichert deshalb die Historie (`TOI_DATA/bars-<Markt>-3600.json`) und erweitert sie laufend, damit das Research mit der Zeit mehr Trades sieht. Strategien, die Volumen brauchen (VWAP, Kian), sind ausgeschlossen, weil eToro kein Volumen liefert.
- **Daytrading:**
  - Aktien: Einstiege nur bei Kerzen zwischen 10:00 und 15:00 New Yorker Zeit, ab 15:00 New York flat (`Lab.usFlat`, Sommer- und Winterzeit über die Zeitzone).
  - Forex, Öl, Index: wie Gold, flat 21:30–23:00 UTC.
- **Erster Research-Lauf (13.12., 1000 Kerzen 1h):** auf keinem der 6 Märkte eine Strategie qualifiziert. Fast überall fehlen Trades (< 30). Am nächsten dran: NASDAQ100 Turtle Soup (+0,36 R bei 14 Trades) und RSI(2) (+0,24 R bei 20 Trades). Die 6 Bots warten deshalb vorerst.
- **15m zusätzlich (Vorgabe):** Der Server sammelt 15m- und 1h-Kerzen aller 6 Märkte, das Research testet beide Zeitrahmen. Qualifiziert nur 15m, wechselt der Bot ohne offene Position auf 15m (`tf-override.json`). Test am 13.12.: Auf 15m reicht die eToro-Historie nur 10 bis 18 Tage zurück. Das ergab weniger Trades als 1h und keinen Beleg.
- **eToro-Demo-Spiegel:** gilt für alle 10 Bots, mit Instrument je Markt und Spread-Grenze in % (`markets.*.maxSpreadPct`). Die Kill-Grenze von 50.000 $ gilt für das ganze Demokonto.
- **Website:** Der Bereich „BITCOIN“ zeigt auf der Bots-Seite und der Startseite die 6 Multi-Markt-Bots.

## Stand 4.18 (2026-12-12) – Neustart: alle Zahlen auf 0, 100 € × 20, nur Daytrading

**Vorgaben des Nutzers:**
- Alle Bots handeln mit 100 € Einsatz und festem Hebel 20×, Spread inklusive.
- Hauptregel: Ziel 3:1. Ab 1 R sichert der Stop die zuletzt erreichte volle R-Stufe (R-Stufen-Regel, `stepR`).
- Alle Bots werden zurückgesetzt, alle Zahlen auf 0.
- Neue Strategien, ausschließlich Daytrading, Trades über mehrere Stunden.
- Golden Martin Ratio bleibt unverändert, neu ist nur der POC.

**Umsetzung:**
- **Daytrading-Fenster** (`Lab.dayFlat`, gleich im Backtest, im Research und live):
  - Ab 21:30 UTC werden alle Positionen geschlossen. Das liegt vor der täglichen Gold-Pause um 22:00 UTC.
  - Bis 23:00 UTC gibt es keine Einstiege. Sonst wird rund um die Uhr gehandelt, auch am Wochenende.
- **Einsatz:** `stakeEur 100`, `levMin = levMax = 20` für alle Bots. Die Risk Engine lehnt Trades ab, bei denen der Verlust am Stop mehr als 90 % des Einsatzes wäre (Stop > 4,5 %).
- **Zahlen auf 0** (`resetClearTotals`): Frühere Läufe wandern in das Archiv der Bot-Datei (`esc.archive`). Sie werden nicht gelöscht, zählen aber nicht mehr ins Gesamt-G/V und erscheinen nicht mehr auf der Website.
- **Nur mit Beleg** (`requireQualified`, Entscheidung des Nutzers):
  - Diese Bots scannen, eröffnen aber erst, wenn das Research ihre Strategie wie live qualifiziert (Daytrading, R-Stufen, Kosten).
  - Das Research wechselt automatisch auf eine qualifizierte freie Strategie. Begründung im Protokoll: „Wartet auf Beleg: …“.
- **BTC-Bots → Gold** (Entscheidung des Nutzers):
  - Bei eToro sind für Krypto nur 2× Hebel möglich.
  - Bei 1 % Gebühr je Seite verlor jede Strategie etwa 4 € pro Trade, allein an Kosten.
  - Die Bot-IDs `btc-trend`/`btc-breakout` bleiben (Statusdateien), der Markt ist Gold.

**Messung als Daytrader** (Tagesende, R-Stufen, Spread 0,45 + Slippage 0,10, Ergebnis in € bei 100 € × 20; PAXG 15m Feb.–Dez. 2026, 1h Nov. 2022–Dez. 2026):

| Strategie | TF | WF-Trades | WF Ø R | Folds + | Σ € (alle Trades) | Halten Ø | qualifiziert |
|---|---|---|---|---|---|---|---|
| RSI(2)-Connors | 1h | 946 | +0,054 | 5/5 | +555 € (Hälften +277 / +279) | 3,1 h | **ja** |
| Fibonacci OTE | 1h | 102 | +0,105 | 4/5 | +242 € (−37 / +278) | 6,2 h | **ja** |
| Turtle/Donchian | 1h | 511 | +0,046 | 2/5 | −145 € | 5,8 h | nein |
| RSI(2)-Connors | 30m | 301 | +0,005 | 2/5 | −141 € | 1,7 h | nein |
| Turtle Soup | 30m | 173 | +0,010 | 2/5 | −185 € | 1,0 h | nein |
| VWAP-Reversion | 15m | 371 | −0,052 | 2/5 | −70 € | 0,9 h | nein |
| RSI(2)-Connors | 15m | 571 | −0,009 | 2/5 | −55 € | 0,8 h | nein |
| TOI-Core | 30m | 277 | −0,047 | 2/5 | −278 € | 5,1 h | nein |
| übrige (Momentum, TOI-Core 15m/1h …) | | | negativ | | | | nein |

Das Research auf dem Server bestätigt das mit dem neuen Aufbau: Nur RSI(2) 1h (WF +0,047 R) und Fibonacci 1h (WF +0,35 R, 30 Trades) bestehen.

**Bots ab 12.12.:**

| Bot | Strategie | TF | Status |
|---|---|---|---|
| Gold RSI Daytrader 1h (`gold-sweep`) | RSI(2)-Connors | 1h | handelt |
| Fibonacci (`gold-rsi`) | Fibonacci OTE | 1h | handelt (Strategie fest) |
| Kian Golden Ratio (`gold-vwap`) | Kian | 15m | handelt nur bewiesene Hypothesen (Strategie fest) |
| Golden Martin Ratio (`gold-martin`) | Martin 2.0 + POC | 1m | handelt (Strategie fest) |
| Gold Breakout Daytrader 1h (`gold-trend`) | Turtle/Donchian | 1h | wartet auf Beleg |
| Gold RSI Daytrader 30m (`gold-momentum`) | RSI(2)-Connors | 30m | wartet auf Beleg |
| Gold VWAP Daytrader 15m (`gold-donchian`) | VWAP-Reversion | 15m | wartet auf Beleg |
| Gold Turtle Soup Daytrader 30m (`gold-breakout`) | Turtle Soup | 30m | wartet auf Beleg |
| Gold TOI Daytrader 30m (`btc-trend`) | TOI-Core | 30m | wartet auf Beleg |
| Gold RSI Daytrader 15m (`btc-breakout`) | RSI(2)-Connors | 15m | wartet auf Beleg |

**Golden Martin Ratio – POC/Volumenprofil** (`Lab.volumeProfile`): Der POC ist nur Messung und Begründung, die Regeln bleiben unverändert.
- **Fenster:** die letzten 240 Kerzen (4 h auf 1m).
- **Volumen je Preisstufe:** Stufe = 0,02 % des Kurses. POC = Stufe mit dem meisten Volumen.
- **Käufer/Verkäufer:** aus dem Taker-Kaufvolumen, also aggressive Käufer gegen aggressive Verkäufer, je Stufe und im ganzen Fenster.
- **Volumen-Richtung:** Käuferanteil ≥ 55 % = bullish, ≤ 45 % = bearish.
- **Anzeige:** Jeder Martin-Trade bekommt den POC als Linie im Chart und den Text in der Begründung.
- **Ohne Taker-Daten** (eToro) wird nichts geschätzt.

Messung auf PAXG 1m (26.10.–06.12., 391 Trades), Ø R:
- **alle Trades:** −0,12
- **Volumen-Richtung = Ausbruchsrichtung:** −0,04 (n 139), dagegen −0,19 (n 129), neutral −0,14 (n 123)
- **Kurs auf der Ausbruchsseite des POC:** −0,05 (n 214), andere Seite −0,20 (n 177)

Der POC trennt die Trades also. Auch die bessere Gruppe bleibt aber negativ. Als Filter ist er nicht eingeschaltet, weil die Strategie unverändert bleiben soll.

## Stand 4.17 (2026-12-10) – Bot „Fibonacci“ (OTE), ersetzt den Gold RSI Scalper

**Quellenlage.** Eine öffentlich dokumentierte Methode von „Pew Trades“ war nicht auffindbar: keine Videos, Transkripte, Regeln oder GEX-Angaben. Umgesetzt ist deshalb die allgemein beschriebene ICT-OTE-Methode. Das ist Lehrbuchwissen und wird **nicht** Pew Trades zugeschrieben. Mit Material von Pew Trades (Videos, Transkripte, Screenshots) lassen sich die Regeln gezielt anpassen.

**Regeln** (`fib-ote` in `web/js/lab.js`, alles kausal):
1. Swing-Hoch/-Tief = Pivot mit k Kerzen links und rechts. Es zählt erst nach Bestätigung.
2. Strukturbruch (BOS/MSS): Schluss über dem letzten bestätigten Swing-Hoch (Long) bzw. unter dem Swing-Tief (Short).
3. Impuls gültig: Das Bein vom Ursprung bis zum Bruch ist ≥ 2 ATR lang.
4. Liquiditäts-Sweep (Standard an): Der Ursprung liegt unter dem vorigen Swing-Tief (Long) bzw. über dem vorigen Swing-Hoch (Short).
5. Dealing Range: Ursprung (100 %) bis Impulshoch (0 %). Das Hoch wächst mit, bis der Rücklauf die Zone erreicht.
6. Einstieg: Der Rücklauf berührt 0,62, die Kerze schließt nicht hinter 0,79 und in Trade-Richtung (Bestätigung). Ausführung zur nächsten Eröffnung. 0,705 steht nur im Protokoll.
7. Stop: hinter dem Ursprung + 0,1 ATR.
8. Ungültig, wenn der Kurs hinter den Ursprung läuft oder das Setup älter als 48 Kerzen ist.
9. Ziel und Stop-Nachzug wie alle Bots: 3R netto und R-Stufen. Shorts nur im bearischen Markt.

**Nicht enthalten** (keine Daten, nichts geschätzt):
- GEX/Gamma
- DXY, US-Renditen
- News-Kalender (FOMC/CPI)
- GC-Futures

**Messung (Backtest wie live: 24/7, R-Stufen, Spread 0,45 + Slippage 0,10).**
- **24 Varianten getestet:** 1m/5m/15m/1h, jeweils mit und ohne Sweep, FVG und Kill Zones.
- **1m und 15m:** alle Varianten negativ.
- **5m:** um 0.
- **1h mit Sweep:** einzige Variante, die den Research-Filter besteht (WF 30 Trades, +0,54 R, 4/5 Folds; Dez. 2025–Dez. 2026).
- **Gegenprobe auf nie getesteten Daten** (PAXG 1h, Nov. 2022–Nov. 2025):

| Variante 1h | n | Ø R | t | bei ×2 Kosten |
|---|---|---|---|---|
| Basis | 259 | −0,07 | −1,05 | −0,14 |
| **+ Sweep (Bot)** | 110 | **+0,02** | 0,18 | −0,05 |
| + Sweep + FVG | 56 | −0,06 | −0,43 | −0,13 |

Der gute Wert im Testzeitraum (+0,51 R) stammt fast ganz aus 2026 und hält über die Jahre nicht: 2023 −0,8 R, 2024 −7,0 R, 2025 +8,5 R. Bei 24 Varianten ist ein Treffer auch durch Zufall zu erwarten. **Ergebnis: kein belastbarer Vorteil.** Der Bot läuft auf Wunsch des Nutzers mit der am wenigsten schlechten Variante (1h + Sweep) und fester Strategie (`lockStrategy`). Das Research stellt nur die Parameter nach.

## Stand 4.16 (2026-12-09) – Auswertung, zwei Bots neu gestartet, Research wie live

**Live seit 03.12.** (PAXG-Übergang, je 100 € Einsatz):

| Bot | Trades | Σ R | G/V | Befund |
|---|---|---|---|---|
| Gold Trend Scalper (TOI-Core 5m) | 20 | −12,4 | −432 € | 14 volle Stops, Ø −0,62 R; dazu −4,38 R am 04.12. (Nachrichten-Gap) |
| Gold RSI Daytrader 15m (lief per Research auf TOI-Core 15m) | 10 | −4,2 | −358 € | zuletzt 6 volle Stops in Folge, Trades bis 11 h offen |
| Gold Momentum Scalper (5m) | 27 | −0,3 | +18 € | ausgeglichen |
| Gold Breakout Scalper 5m | 16 | +5,8 | +140 € | bester Bot |
| übrige Gold-Bots | | | | um 0 |

**Ursache 1: Das Research hat etwas anderes getestet als live gehandelt wird.**
- Es filterte Gold noch auf die alten Handelszeiten. Die Bots handeln seit 4.14 rund um die Uhr.
- Es rechnete ohne R-Stufen-Regel. Die Bots handeln mit ihr.

Deshalb galt TOI-Core 5m als „qualifiziert“ (WF +0,17 R). Live-gleich gerechnet (24/7, R-Stufen, PAXG 24.10.–09.12.) besteht auf 5m, 15m und 30m **keine** Strategie:
- TOI-Core 5m: WF −0,07 R
- Momentum 5m: −0,14 R
- Donchian 5m: −0,12 R

Behoben: `server/research.js` testet Gold mit `goldSource` jetzt ohne Sitzungsfilter und mit R-Stufen (`stepR` aus bots.json).

**Ursache 2: Einstiege außerhalb der Gold-Handelszeiten.** Im Backtest waren sie bei jeder Strategie klar negativ (−0,2 bis −0,8 R pro Trade). Live waren es bisher nur 8 Trades (−1,6 R), die Verluste entstanden überwiegend in den Handelszeiten. Das wird beobachtet, die 24/7-Vorgabe bleibt.

**Neu (Entscheidung des Nutzers 09.12.):** Beide Bots per `resetRev 2026-12-09-a` zurückgesetzt, alte Läufe archiviert.

| Bot | Strategie | Beleg (Research live-gleich) |
|---|---|---|
| Gold Momentum Swing 4h (`gold-trend`) | Momentum · 3R, 4h | 4 Jahre PAXG: WF 280 Trades +0,12 R, 3/5 Folds, ×2 Kosten +0,16 R, P(E≤0) 0,04 – PBO 0,90 (hohe Überanpassungsgefahr) |
| Gold RSI Swing 1h (`gold-sweep`) | RSI(2)-Connors · 3R, 1h | 1 Jahr PAXG: WF 156 Trades +0,07 R, 4/5 Folds, ×2 Kosten +0,12 R, P(E≤0) 0,005 – PBO 0,74 |

- Beide sind Swing-Bots, keine Daytrader: Trades laufen über Stunden bzw. Tage.
- Ein Reset startet jetzt immer mit der konfigurierten Strategie. Eine vorher vom Research gewählte Strategie wird verworfen.
- Momentum 5m wurde **nicht** neu gestartet: live ausgeglichen (+18 €). Der Backtest auf 5m ist allerdings negativ, das gilt derzeit für alle 5m-Bots.

## Stand 4.15 (2026-12-06) – Kian Golden Ratio (ersetzt den Gold VWAP Scalper)

**Warum dieser Bot.** Der Gold VWAP Scalper (`gold-vwap`) war über alle Läufe der schwächste Gold-Bot mit eigener Strategie (−130 €). Er wird per `resetRev 2026-12-06-kian` zurückgesetzt. Der alte Lauf wird archiviert, nicht gelöscht.

**Grundsatz (aus dem Lernmuster).** Eine Hypothese wird erst gehandelt, wenn sie sich auf den vorherigen Kerzen mit Kosten bewiesen hat. Eine gute Erklärung reicht nicht. Ohne Beweis beobachtet der Bot nur („nicht bewiesen … – kein Trade“ im Protokoll).

**Merkmale.** Alle kausal, also nur aus Daten bis zur aktuellen Kerze:
- EWMA-Volatilität (λ 0,94) und ihr Perzentil über einen Tag
- Kalman-Filter (lokaler linearer Trend) mit dem z-Wert der Steigung
- CUSUM-Strukturbruch auf vola-standardisierten Renditen
- Orderfluss-Imbalance aus dem Taker-Kaufvolumen, nur wenn die Quelle es liefert (Binance PAXG ja, eToro nein)

**Hypothesen**, jede einzeln geprüft:
1. Strukturbruch-Fortsetzung
2. Strukturbruch-Umkehr
3. Kalman-Trend bei ruhiger Vola
4. Fluss-bestätigter Kalman-Trend
5. Absorption

**Beweis-Schwelle je Kerze.** Gezählt werden alle früheren Signale der Hypothese der letzten 2.000 Kerzen, deren Ausgang schon feststand. Nachgerechnet wird mit denselben Ausstiegen wie live: 3R netto, R-Stufen, Zeit-Stop nach 24 Kerzen, Spread und Slippage. Freigabe nur, wenn alle Bedingungen erfüllt sind:
- n ≥ 30
- Ø R > 0
- t ≥ 2,3 (strenger wegen 5 Hypothesen)
- beide Hälften der Stichprobe im Plus

Die Strategie ist fest (`lockStrategy`, keine Kandidaten).

**Messung, keine Prognose.** PAXG/USDT 5m, 28.09.–06.12.2026, 20.000 Kerzen, Spread 0,45 + Slippage 0,10:

| Hypothese | Signale | letztes Fenster: n / Ø R / t | freigegeben |
|---|---|---|---|
| Strukturbruch-Fortsetzung | 172 | 14 / −0,07 / −0,27 | nie |
| Strukturbruch-Umkehr | 172 | 14 / −0,63 / −1,53 | nie |
| Kalman-Trend ruhig | 15 | 1 / – / – | nie |
| Fluss-Trend | 209 | 42 / +0,03 / +0,21 | nie |
| Absorption | 181 | 10 / +0,24 / +0,59 | nie |

**Ergebnis: 0 Trades in 10 Wochen.** Auf diesen Daten hat keine Hypothese einen belastbaren Vorteil gezeigt. Auch die Vorstudie fand nichts Stabiles:
- Der IC der Orderfluss-Imbalance war in Hälfte 1 schwach positiv und in Hälfte 2 bei null.
- Das Vorzeichen der Kalman-Steigung wechselte zwischen den Hälften.

Der Bot handelt also erst, wenn sich das ändert. Das ist beabsichtigt. Auf einem Zufallspfad darf ebenfalls kein Beweis entstehen; ein Test prüft das.

**Weitere Zeiteinheiten (Messung 06.12., gleiche Regeln und Kosten).** Ø R über alle nachgerechneten Signale, Kian-Trades nach Beweis-Schwelle:

| TF | Daten | Kian-Trades | Auffällig |
|---|---|---|---|
| 1m | 60.000 Kerzen, 26.10.–06.12. | 0 | Alle Hypothesen negativ, die Kosten dominieren (Umkehr Ø −1,58 R, Absorption −0,46 R, Fortsetzung −0,34 R) |
| 5m | 20.000 Kerzen, 28.09.–06.12. | 0 | siehe oben |
| 15m | 20.000 Kerzen, 12.05.–06.12. | 16, Σ −3,6 R, 7 Gewinner | siehe unten |

Zum 15m-Lauf:
- Der Fluss-Trend war im Juni kurz „bewiesen“ (n 75–89, t 2,3–3,0), danach brach der Vorteil weg. Über alle 498 Signale: Ø +0,03 R, Hälften +36 / −22 R.
- Das Beispiel zeigt: Auch eine bestandene Schwelle garantiert nichts.
- Die Strukturbruch-Umkehr ist auf 15m schwach positiv (Ø +0,12 R, t 0,9), aber nicht signifikant.

Der Live-Bot bleibt auf 5m.

**Nicht angebunden.** Dafür gibt es ohne neue Quellen oder Schlüssel keine zugänglichen Daten:
- Optionen/GEX
- CFTC-COT
- Makro/Realzinsen
- ETF-Flüsse
- Nachrichten

Nichts davon wird geschätzt. Mit eToro-Kerzen (ohne Taker-Volumen) entfallen außerdem die beiden Fluss-Hypothesen.

## Stand 4.12 (2026-12-03) – R-Stufen-Regel, Gold Sweep ersetzt, GO-Knopf entfernt

**R-Stufen-Regel (Vorgabe des Nutzers, gilt für alle Bots; `stepR` in `bots.json`).**

- Sobald eine volle R-Stufe erreicht ist (1 R, 2 R, …), liegt der Stop als gesicherter TP auf der zuletzt erreichten Stufe.
- Beispiel: Der Kurs erreicht 2,34 R und fällt Richtung 1,80 R. Der Trade wird bei 2 R geschlossen, aber nur, wenn der Kurs wirklich wieder unter 2 R fällt.
- Der Stop wird nur nachgezogen, nie zurückgesetzt. Das 3R-Ziel bleibt bestehen.
- Die Regel gilt auch für bereits offene Positionen.
- Sie ersetzt das Break-even aus 4.11.

Messung auf PAXG mit Kosten, durchschnittliches Ergebnis je Trade:

| Strategie (Bot) | ohne | mit R-Stufen | Break-even 1 R (4.11) |
|---|---|---|---|
| TOI-Core 5m (Trend) | +0,058 | +0,047 | +0,042 |
| Momentum 5m | −0,140 | −0,125 | −0,101 |
| VWAP 5m | +0,060 | +0,041 (beide Hälften positiv: +7,9 / +4,3) | −0,042 |
| RSI(2) 5m | −0,041 | −0,036 | −0,014 |
| Donchian 5m | −0,112 | −0,113 | −0,038 |
| Donchian 15m | −0,056 | −0,085 | −0,057 |
| Martin 1m | +0,109 | **−0,111** | −0,115 |
| RSI(2) 15m (neu) | — | +0,008 | — |

Die Trefferquote steigt überall auf etwa 40–52 %, weil Trades öfter mit +1 bis +2 R enden. Der Durchschnitt je Trade sinkt aber bei mehreren Strategien, weil Trades, die später das 3R-Ziel erreicht hätten, vorher bei einer Stufe geschlossen werden.

Bei Martin ist der Unterschied am größten. Die Regel lässt sich je Bot mit `"stepR": false` abschalten.

**Gold Sweep ersetzt (Vorgabe des Nutzers):**

- Turtle Soup 5m wurde ersetzt; sie lag im Backtest bei −0,45 R je Trade.
- Neu läuft RSI(2) Connors auf 15m. Kandidaten, die auf 5m frei wären, gibt es nicht: alle sechs 3R-Strategien sind dort schon belegt.

Ergebnisse der übrigen Kandidaten mit der R-Stufen-Regel:

| Gruppe | Ergebnis je Trade |
|---|---|
| ORB 5m | −0,17 |
| ORB 15m | +0,01, aber nur 82 Trades und Hälfte 2 negativ |
| Formationen | überwiegend −0,08 bis −0,33 |
| Martin 5m | −0,06 |
| Alle Strategien auf 1m | −0,16 bis −0,70 (Kosten) |

RSI(2) 15m liegt mit +0,008 R je Trade (400 Trades, beide Hälften positiv) praktisch bei null. Das ist besser als Turtle Soup, aber kein nachgewiesener Vorteil.

Durch den Wechsel des Timeframes wird der bisherige Lauf (+29 €) archiviert, und der Bot startet mit neuem Konto.

**GO-Knopf** in der Oberfläche entfernt (Wunsch des Nutzers). Der Server-Befehl `EXIT` bleibt bestehen, ist aber nur noch mit Token und ohne Knopf erreichbar.

## Stand 4.11 (2026-12-03) – Auswertung des ersten Live-Tages, Reset, Break-even

**Live-Auswertung 03.12.2026 (Paper, 25 abgeschlossene Trades, 8 Gold-Bots; BTC-Bots ohne Trade, weil die Kosten-Prüfung die Signale abgelehnt hat).** Bei 1–6 Trades je Bot ist das kein statistischer Beleg.

| Bot | Trades | € | Befund |
|---|---|---|---|
| Gold Trend (toi-core) | 2 | +6 | #1: lag bei +1,96 R, wurde aber erst per Zeit-Stop bei +0,27 R geschlossen. #2: Tagesende-Schließung bei −0,27 R |
| Gold Sweep (turtle-soup) | 3 | +29 | 2 Gewinne per Zeit-Stop, 1 Verlust: Stop sofort getroffen, Kosten 0,29 R. Backtest 2 Monate: −0,51 R/Trade, deutlich negativ |
| Gold Momentum | 3 | +74 | +1,78 R; +0,13 R (lag bei +1,53 R); −0,79 R |
| Gold VWAP | 2 | −67 | **Fehler:** beide Trades waren Shorts gegen einen steigenden Markt (3.640 → 3.750). Gestoppt nach 0 bzw. 1 Kerze. Beide liegen vor der Short-Regel (4.8.0), die seitdem 11 solche Signale gesperrt hat |
| Gold RSI | 6 | +41 | Viele kleine Ergebnisse (−0,37 bis +0,79 R), Ausstieg jeweils über die Strategie-Regel (Schluss über SMA5) |
| Gold Donchian 5m | 6 | +92 | 2× Ziel 3R (+197 €). #4 lag bei +0,67 R, #5 bei +1,19 R, beide endeten mit vollem Stop |
| Gold Breakout 15m | 2 | +98 | +3,09 R Ziel; −1,04 R |
| Golden Martin Ratio | 1 | +92 | +3,18 R Ziel |

**Maßnahmen:**

1. **Reset `gold-vwap`.** Konfiguration in `bots.json`: `resetRev` + `resetReason`. Der Worker setzt den Bot erst zurück, wenn keine Position offen ist. Der Lauf wird archiviert, nicht gelöscht, und das Gesamt-G/V über alle Läufe bleibt sichtbar. Danach startet ein neues Konto; Lernfilter bleiben erhalten. Jede Revision wird nur einmal ausgeführt.
2. **Break-even ab +1 R (`beR: 1`)** nur für Momentum, RSI und Donchian 5m. Ab +1 R wird der Stop auf den Einstieg gezogen; das 3R-Ziel bleibt.

   Gemessen auf PAXG 5m vom 24.09. bis 02.12.2026, mit Kosten:

   | Strategie | ohne BE | mit BE ab 1 R | Hälfte 1 | Hälfte 2 |
   |---|---|---|---|---|
   | Momentum | −0,140 R | −0,101 R | −63 → −51 | −7 → −1 |
   | RSI(2) | −0,041 R | −0,014 R | −12 → −7 | −4 → +1 |
   | Donchian 5m | −0,112 R | −0,038 R | −44 → −27 | +1 → +12 |

   Alle drei Strategien bleiben im Backtest **negativ**. Break-even verringert nur die Verluste und macht sie nicht profitabel.

   Kein Break-even, weil es dort schlechter war: TOI-Core (+0,058 → +0,042), Sweep, VWAP (+0,060 → −0,042), Donchian 15m und Martin (+0,109 → −0,115). Diese Strategien brauchen den vollen Rücklauf-Spielraum bis zum 3R-Ziel.
3. **Nicht geändert:**
   * Spread-Modell und Long-Regel: die Entscheidung des Nutzers steht noch aus.
   * Turtle-Soup (`gold-sweep`) ist im Backtest klar negativ. Das ist gemeldet, aber nicht ausgetauscht, weil ein Strategiewechsel eine Entscheidung des Nutzers ist.

## Stand 4.10 (2026-12-03) – Golden Martin Ratio 2.0: große Dreiecke, jeder Ausbruch

Entscheidung des Nutzers nach Messung (Martin-Strategie `martin-triangle` Version 2.0):

* **Große Dreiecke:** Hochs und Tiefs werden auf vier Swing-Größen gesucht: 5, 8, 13 und 21 Kerzen links und rechts bestätigt. So entstehen Dreiecke über Stunden wie in den eToro-Charts des Nutzers. Gesucht wird von klein nach groß, der erste Ausbruch zählt.
* **Jeder Ausbruch wird gehandelt**, nach oben wie nach unten. Die Marktrichtung (15m/10m/5m) steht nur noch in der Begründung („mit dem Markt“ / „gegen die Marktrichtung“).
* **Ausnahme:** Dieser Bot ist von der Regel „Short nur im bearischen Markt“ ausgenommen (`exemptShortRule`). Für alle anderen Bots gilt sie weiter.
* Stop hinter dem Dreieck, Ziel 3 R nach Kosten. Der Kostenfilter der Risk Engine (Kosten ≤ 0,25 R) bleibt aktiv.

Messung auf PAXG/USDT 1m, 04.10.–03.12.2026 (ca. 42 Handelstage), mit Kostenfilter wie live:

| | Trades | pro Tag | Treffer | nach Kosten | Summe |
|---|---|---|---|---|---|
| Version 1.0 (kleine Dreiecke, nur mit Trend) | 111 | 2,6 | 23 % | −0,11 R | −11,7 R |
| **Version 2.0** (große Dreiecke, jeder Ausbruch) | 207 | 4,9 | 29 % | **+0,16 R** | **+33,8 R** |

* Vorbehalt: Die erste Datenhälfte liegt bei etwa ±0 R (−0,02 R), die zweite bei +0,32 R. Das Ergebnis hängt von der Marktphase ab.
* Die Variante wurde aus 96 getesteten Varianten ausgewählt, ein Teil des Vorsprungs kann Zufall sein.
* Ob sie trägt, zeigt erst der laufende Paper-Betrieb.

## Stand 4.8 (2026-12-03) – Regel: Short nur im bearischen Markt

Gilt für alle Bot-Strategien (alle 3R-Versionen in `web/js/lab.js`, Version `…-3R.2`), im Backtest, im Research und live:

* Ein **Short** wird nur eröffnet, wenn der übergeordnete Markt **bearish** ist: auf mindestens 2 von 3 höheren Zeiteinheiten tiefere Hochs **und** tiefere Tiefs, keine Zeiteinheit bullish.
* Es zählen nur bestätigte Hochs/Tiefs und abgeschlossene Kerzen.
* Zeiteinheiten: 1m-Bot → 5m/10m/15m · 5m-Bots → 15m/30m/1h · 15m-Bots → 1h/2h/4h.
* Ein Short-Signal außerhalb eines bearischen Markts wird nicht gehandelt und steht als „Beobachtet“ im Journal (mit Richtung je Zeiteinheit).
* Longs sind davon nicht betroffen.

**Wirkung auf echten Daten** (PAXG 5m, 24.09.–02.12.2026, Standardparameter, Kosten 0,45 + 0,10 USD; Messung, keine Prognose):

| Strategie | Shorts vorher | Shorts nachher | Bot gesamt vorher → nachher |
|---|---|---|---|
| TOI-Core 3R | 167 · +0,17 R | 68 · +0,30 R | +0,08 R (Σ +23,6) → +0,06 R (Σ +12,9) |
| Turtle Soup 3R | 144 · −0,24 R | 26 · −0,11 R | −0,42 R → −0,51 R |
| Momentum 3R | 421 · −0,15 R | 128 · +0,14 R | −0,19 R (Σ −153) → −0,14 R (Σ −70) |
| VWAP-Reversion 3R | 172 · −0,13 R | 28 · +0,17 R | −0,02 R → +0,06 R |
| RSI(2) 3R | 320 · −0,01 R | 135 · +0,00 R | −0,03 R → −0,04 R |
| Donchian 3R | 321 · −0,08 R | 96 · +0,19 R | −0,14 R (Σ −88) → −0,11 R (Σ −43) |

* Die verbleibenden Shorts sind bei allen sechs Strategien je Trade besser als vorher.
* Bei TOI-Core fallen auch gewinnbringende Shorts weg: Die Summe sinkt von +23,6 R auf +12,9 R.
* Golden Martin Ratio handelte schon vorher nur mit der Marktrichtung, dort ändert sich nichts.

## Stand 4.6 (2026-12-03) – Golden Martin Ratio (11. Eintrag, 10. handelnder Bot)

Neuer Gold-Bot mit der **Martin-Strategie** (Vorgabe des Nutzers): `martin-triangle-3r` auf PAXG/USDT **1m**. Einsatz und Grenzen wie bei den anderen Gold-Bots (100 €, Hebel 20–100×, 100.000 € Konto, Daytrading).

**Übersetzung der visuellen Regeln** (`web/js/lab.js`, keine Prozentwerte, keine festen Kerzengrößen):
1. **Hoch/Tief:** Eine Kerze, deren Hoch über den k Kerzen links liegt und von den k Kerzen rechts nicht übertroffen wird (Tief entsprechend). Es zählt erst, wenn die k Kerzen rechts geschlossen sind.
2. **Marktrichtung** je 5m, 10m und 15m. Die Kerzen werden aus 1m gebildet, es zählen nur abgeschlossene. Sind die letzten zwei Hochs und Tiefs höher, ist der Markt bullish; sind beide tiefer, bearish. „Überwiegend“ heißt: mindestens 2 von 3 Zeiteinheiten gleich, keine dagegen.
3. **Dreieck auf 1m:**
   * Die obere Linie läuft durch die letzten zwei Hochs, die untere durch die letzten zwei Tiefs; die Berührungen greifen ineinander.
   * Die Linien laufen aufeinander zu.
   * Seit der ersten Berührung schließen alle Kerzen innerhalb.
   * Die Spitze ist noch nicht erreicht. Danach gilt das Dreieck als verworfen.
4. **Ausbruch:** Eine Kerze schließt außerhalb einer Linie, der Einstieg erfolgt zur nächsten Eröffnung.
   * Gehandelt wird **nur in Richtung des übergeordneten Marktes**.
   * Ausbrüche gegen die Richtung oder ohne klare Richtung werden nur beobachtet und im Journal festgehalten.
5. **Ausstieg:** Der Stop liegt hinter der gegenüberliegenden Dreieckslinie bzw. dem letzten Tief/Hoch (der weiter entfernte Wert). Das Ziel liegt bei 3 R nach Kosten.
6. **Strategie fest** (`lockStrategy`):
   * Research und Eskalation tauschen die Strategie nicht aus, sie stellen nur die Parameter k und hk fein.
   * 1. Scheitern: Neustart.
   * 2. Scheitern: Kill-Switch. Ein Neustart geht nur manuell.

**Kein Blick in die Zukunft:** Ein Test (`web/test/martin.test.js`) prüft, dass jede Entscheidung auf der abgeschnittenen Historie gleich ausfällt wie auf der vollen.

**Erster Test auf echten Daten** (PAXG/USDT 1m, 04.10.–03.12.2026, 57.402 Kerzen, Kosten Spread 0,45 + Slippage 0,10 USD je Seite). Das ist eine Messung, keine Prognose:

| Variante (k = 2) | Trades | Treffer | brutto | netto |
|---|---|---|---|---|
| Ausbruch **mit** der Marktrichtung (gehandelt) | 203 | 25 % | +0,22 R | −0,07 R |
| Ausbruch **gegen** die Marktrichtung | 216 | 21 % | +0,03 R | −0,24 R |
| ohne klare Richtung | 394 | 25 % | +0,21 R | −0,08 R |

* Mit der Richtung ist es brutto besser als gegen die Richtung. Die Kosten (Ø 0,2–0,3 R je Trade auf 1m) verbrauchen den Vorteil.
* Walk-Forward (Standardwerte k = 3, hk = 2): 114 Trades, −0,34 R, 1/5 Folds positiv. **Nicht qualifiziert.** Der Bot handelt als Paper-Test im Dauerbetrieb.

## Stand 4.3 (2026-12-03) – Gold im Einsatz-Modus

* **7 Gold-Bots** (6 × 5m mit je einer eigenen Strategie, 1 × 15m), **2 BTC-Bots** (15m).
* **Einsatz-Modus (nur Gold), eToro-Logik:**
  * **Einsatz (Margin) höchstens 100 € je Trade, Hebel 20–100×.** Gewählt wird der höchste Hebel, bei dem der **Verlust am Stop inklusive Spread/Slippage ≤ 90 % des Einsatzes** bleibt. Das sind 10 % Puffer zur Liquidation bei 100 %.
  * Bräuchte ein Stop weniger als 20× Hebel, gibt es keinen Trade.
  * Beispiel bei Gold 3.650 und 5m-Stop 6,4 USD: Hebel 100×, Verlust am Stop 19 €, Kosten 1,78 €, Ziel ≥ 3 R ≈ +58 €.
* **Spread:** Kosten (Spread + 2× Slippage) ≤ 0,25 R. Zu enge Stops werden abgelehnt, weil der Spread sonst den Vorteil auffrisst.
* **Viele Trades für schnelles Lernen:** bis 10 Positionen je Bot (offenes Risiko zusammen ≤ 1 % des Kontos = 1.000 €), 100 Trades/Tag, Pause nach Verlust 5 min, Tagespause erst nach 8 Verlusten in Folge. **Tagesverlust-Limit 3 % (3.000 €)** bleibt als Kapitalschutz.
* **Scheitern** (Gold) ab 2.000 € Drawdown im laufenden Lauf (≈ 20 volle Einsätze) → Eskalation wie unten.
* Hinweis: Bei eToro EU sind für Privatkunden auf Gold höchstens 20× möglich. 20–100× ist hier eine Paper-Simulation.

## Stand 4.2 (2026-12-03)

* **Alle 9 Bots** sind Scalper bzw. Daytrader (Gold 5m/15m, BTC 15m), jeder mit **100.000 € virtuell**, **Dauerbetrieb**, **bis zu 3 Positionen gleichzeitig**. Das offene Gesamtrisiko je Bot ist auf 3 % gedeckelt (Summe der Verluste am SL), höchstens 30 Trades pro Tag.
* **Daytrading:** Gold schließt 15 min vor der Handelspause bzw. dem Wochenschluss alles, Krypto ab 23:45 UTC. Danach keine neuen Einstiege bis zur Öffnung.
* **Strategie-Suche** (`server/research.js`, eigener Prozess, alle 6 h): Jeder Bot testet alle Kandidaten-Strategien mit ihren Parametern auf frischen Daten (Walk-Forward, Kosten ×1/×2, Bootstrap).
  * „Qualifiziert“ heißt: WF ≥ 30 Trades, WF-E > 0 R, ≥ 3/5 Folds positiv, ×2 Kosten > 0 R, P(E ≤ 0) < 0,5.
  * Der Bot wechselt zur besten qualifizierten Strategie und übernimmt die Parameter des jüngsten Walk-Forward-Fensters (Feinnachstellung).
  * Dieselbe Strategie auf demselben Markt/TF bekommt nur EIN Bot, sonst gäbe es doppeltes Risiko auf dasselbe Signal.
* **Eskalation** wie bisher: 10 % Drawdown oder nachhaltige Verschlechterung → 1. Neustart mit Feinnachstellung, 2. Kill-Switch + nächste Strategie (Reihenfolge nach Research).
* **Erster Suchlauf (2026-12-03, echte Daten):** Qualifiziert hat sich nur **TOI-Core · 3R auf Gold 5m** (Walk-Forward 143 Trades, +0,28 R pro Trade nach Kosten, 4/5 Folds positiv, ×2 Kosten +0,30 R). Auf Gold 15m keine Strategie, auf BTC 15m alle stark negativ (−3 bis −12 R pro Trade wegen 1 % Gebühr je Seite). Die übrigen Bots handeln im Dauerbetrieb trotzdem mit ihrer besten verfügbaren Strategie, BTC blockiert der Kostenfilter.

---


## Prinzip „maximal gewinnorientiert“

Gewinnorientiert heißt hier: **Kapital und Trades nur dort, wo nach Kosten ein positiver Erwartungswert belegt ist.** Strategien ohne Beleg handeln nicht, die Begründung steht im Bot. Belegt bedeutet:
* entweder ein Einsatz mit Registry-Status PAPER_TEST/PROVISIONAL (Gate bestanden),
* oder OOS ≥ 30 Trades, Erwartungswert > 0 **bei doppelten Kosten** und Bootstrap-P(E ≤ 0) < 0,5 (Modus `EVIDENCE`, `web/js/megamind.js`).

Keine Gewinnzusage. Freigaben bleiben am vorab festgelegten Gate.

## Regeln je Trade (Risk Engine, `web/js/risk.js`)

| Regel | Wert |
|---|---|
| Verlust am SL | 1 % Standard, 2 % optional, absolute Obergrenze 3 % des aktuellen Bot-Kontos |
| Beispiel 1.000 € | 1 % → 10 € SL / 30 € TP · 2 % → 20 € / 60 € · 3 % → 30 € / 90 € |
| Ziel | ≥ 3 R **nach** geschätzten Kosten (Spread, 2× Slippage, Kommission). Ohne realistisches 3-R-Ziel kein Trade. |
| Hebel | BTC ≤ 2×, Gold ≤ 100× – dynamisch so klein wie möglich (Margin ≤ 50 % des Kontos); nie erzwungen |
| Liquidation | isolierte Margin: Liquidationsabstand ≥ 2× Stopabstand, sonst wird die Position verkleinert (Risiko sinkt) |
| Kosten | ≤ 0,25 R, Spread ≤ 0,05 % |
| Weitere | Tagesverlust 3 %, Drawdown 15 %, Cooldown 30 min, 3 Verluste in Folge → Tagespause, Kill-Switch, Datenstatus LIVE/DELAYED |

Der Hebel bestimmt nur die Margin. Der Verlust am SL bleibt bei 1–3 %. Gold 15m mit 1 % Risiko ergibt etwa 5× Hebel.

## Neue Strategieversionen mit 3-R-Ziel (Lab-Lauf 2026-12-02, nach Kosten)

| Strategie | Markt/TF | OOS Trades | OOS E[R] | ×2 Kosten | Ergebnis |
|---|---|---|---|---|---|
| Turtle/Donchian · 3R | Gold 4h | 109 | **+0,41** | +0,40 | **Gate bestanden → PAPER_TEST** |
| TOI-Core · 3R | Gold 4h | 105 | **+0,29** | +0,28 | **Gate bestanden → PAPER_TEST** |
| TOI-Core · 3R | Gold 5m | 93 | +0,25 | +0,19 | Gate verfehlt (WF 2/5, DSR 0,66) – positive Evidenz, Exploration |
| Momentum · 3R | Gold 4h | 165 | +0,19 | +0,18 | Gate verfehlt (PBO 0,87) – positive Evidenz |
| VWAP-Reversion · 3R | Gold 15m | 126 | +0,11 | +0,03 | Gate verfehlt |
| Turtle Soup · 3R | Gold 4h | 94 | 0,00 | −0,04 | keine positive Evidenz |
| alle | BTC 1h/4h/1D | – | −0,1 bis −5,7 | – | klar negativ (eToro 1 % je Seite) |

## Zuordnung der 10 Bots (`server/bots.json`, konfigurierbar)

| Bot | Instrument | TF | Strategie | Status beim Start |
|---|---|---|---|---|
| Gold Trend Scalper | PAXG/USDT | 5m (Chart 1m) | TOI-Core · 3R | **Dauerbetrieb** + Eskalation |
| Gold Breakout | PAXG/USDT | 4h | Turtle/Donchian · 3R | handelt (validiert) |
| Gold Liquidity Sweep | PAXG/USDT | 4h | Turtle Soup · 3R | wartet: keine positive Evidenz |
| Gold Momentum | PAXG/USDT | 4h | Momentum · 3R | handelt (positive Evidenz) |
| BTC Trend Scalper | BTC/USDT | 1h | TOI-Core · 3R | **Dauerbetrieb** + Eskalation – praktisch durch den Kostenfilter blockiert (1 % je Seite) |
| BTC Breakout | BTC/USDT | 4h | Turtle/Donchian · 3R | wartet: klar negativ |
| BTC Liquidity Sweep | BTC/USDT | 1h | Turtle Soup · 3R | wartet: klar negativ |
| Gold Trend Swing (ersetzt BTC VWAP Reversion, 2026-12-02) | PAXG/USDT | 4h | TOI-Core · 3R | handelt (validiert) |
| BTC Momentum | BTC/USDT | 4h | Momentum · 3R | wartet: klar negativ |
| Strategy Research Bot | – | – | validiert täglich alle Bot-Strategien auf frischen Daten | handelt nicht |

**Empfehlung:**
* Den validierten Einsatz **TOI-Core · 3R Gold 4h** einem eigenen Bot geben.
* Ein BTC-Slot, der wegen der Gebühren nicht handeln kann, ließe sich dafür umwidmen. Das ist eine Zeile in `server/bots.json`.

## Dauerbetrieb und Eskalation (Scalping-Bots, `mode: "always"`)

Scalping-Bots handeln ohne Evidenz-Sperre. Es gilt weiter jede Regel der Risk Engine: Stop, 1–3 % am SL, 3 R netto, Kosten ≤ 0,25 R, Tagesverlust, Drawdown, Kill-Switch. Die Schwellen sind vorab festgelegt:

| Ereignis | Bedingung | Folge |
|---|---|---|
| Scheitern | Drawdown im laufenden Lauf ≥ 10 % **oder** die Lern-Engine meldet „nachhaltige Verschlechterung“ (n ≥ 20, z ≤ −2,5 oder CUSUM); nur ohne offene Position | – |
| 1. Scheitern | – | **Lernen + Neustart:** Lauf archivieren, neues Konto 1.000 €, Hypothesen und Lernfilter bleiben aktiv |
| 2. Scheitern | – | **Bot-Kill-Switch** für diese Strategie → **nächste Kandidaten-Strategie** (Reihenfolge nach Lab-Evidenz), neues Konto |
| keine Kandidaten mehr | – | Bot gestoppt, Begründung im Log |

**Ehrlichkeit:** Archivierte Läufe werden nie gelöscht. Die Karte zeigt das **Gesamt-G/V über alle Läufe**. Ein Neustart verschiebt keine Verluste.

## Lernen

Wie MEGAMIND (`docs/MEGAMIND.md`): Nach jedem Trade laufen +/- Analyse, Lernfenster, Hypothesen (IS/OOS, Mehrfachtest-Korrektur) und nur einschränkende Filter.
* **Strategieänderungen** entstehen als neue Version (z. B. `-3r`), werden im Lab validiert und dann dem Bot zugewiesen. Die Historie bleibt in der Bot-Datei erhalten.
* **Quote Gewinner:Verlierer** wird angezeigt. Das Forschungsziel 10:1 ist **kein** Optimierungsziel: Bei 3-R-Zielen ist es unrealistisch, und darauf zu optimieren erzeugt Überanpassung.
