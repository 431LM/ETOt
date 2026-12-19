# Changelog

## 4.25.0 – 2026-12-19 (MEGAMIND Multi-Markt: Forex und Rohstoffe, Daytrading und Swingtrading)
* Zwei neue MEGAMIND-Bots: Daytrader 1h und Swingtrader 4h/1D, je 1.000 USD Paper, Spiegel auf das eToro-Demokonto, Echtgeld gesperrt.
* 15 eToro-Märkte: 10 Forex-Paare, Gold, Silber, Öl (WTI), Erdgas, Platin (Kerzen und Geld/Brief direkt von eToro).
* 7 Strategie-Familien (Donchian-Trend, Trend-Pullback, Zeitreihen-Momentum, RSI(2)-Reversion, Turtle Soup, Squeeze-Ausbruch, London-Ausbruch).
* Prüfung alle 12 h: verankerter Walk-Forward, Kosten ×1/×2, Bootstrap, Klassen-Gegenprobe; APPROVED 1 %, PAPER-TEST 0,5 % Risiko, REJECTED handelt nicht.
* Portfolio-Risiko: offenes Risiko ≤ 4 %, max. 6 Positionen, Korrelationsgruppen, USD-Richtung, Tagesverlust 3 %, Notbremse 10 %, Spread-Filter mit gemessenem eToro-Spread.
* Swing-Kosten mit Übernachtfinanzierung (Annahme 6 % p. a.) und Gegenrechnung ohne Finanzierung.
* Dashboard: MEGAMIND → Multi-Markt (Konto, Positionen, Signale, NO-TRADE-Gründe, Prüfungsmatrix, Spreads); Bots-Seite mit zwei neuen Karten.
* Erstes Ergebnis: 0 freigegeben, 12 Paper-Test; Daytrading nach Kosten negativ (nur 6 Wochen 1h-Daten), Trendfolge auf Rohstoffen 1D leicht positiv. Siehe docs/SWING.md.

## 4.24.0 – 2026-12-17 (MEGAMIND Micro: kontinuierliches Micro-Scalping)
* Neue Micro-Setups F–M:
  * Micro-Pullback, EMA9-Reclaim, Momentum-Welle (3–5 Kerzen), lokaler Ausbruch.
  * Gegenbewegung, Range-Rotation, Fortsetzung nach Konsolidierung, Fehlausbruch mit Rückeroberung.
* Setups werden als FORMING angezeigt; gehandelt wird nur CONFIRMED.
* Signalstufen SCALP, STANDARD und PREMIUM mit eigenem Ziel, Einstand/Trailing, Kostenfilter, EV-Schwelle und Haltedauer.
* Frequenz-Regeln:
  * Nach einem Verlust zählt schon die nächste abgeschlossene Kerze statt 2 Minuten Cooldown.
  * Sperre für die Fortsetzung des Verlust-Trades (gleiche Richtung plus gleiches Setup binnen 10 min).
  * Dieselbe Kerze nie zweimal.
  * Höchstens 200 Trades je Tag.
* Risiko 1 %, Tagesverlust, Kill-Switch sowie Kosten- und Datenprüfung bleiben unverändert.
* Die Pause nach 4 Verlusten kommt aus dem Research-Test (60/30/15/5 min), nie unter 15 min.
* NO-TRADE-Gründe werden je Kerze in 10 Kategorien gezählt und im Dashboard getrennt gezeigt (24 h und seit Start).
* Neue Kennzahlen: Trades je Stunde, Ø Abstand, Ø Haltedauer, Gewinn und Kosten je Stunde, je Setup, Regime und Stufe.
* Research 2.0:
  * Ziele 0,20–1,00 USD, robust gewählt.
  * Pausen-Test.
  * Frequenz-Kurve 5/10/15 je Stunde.
  * Vergleich Stand 4.23 ↔ neu auf identischen Daten.
  * Neuer Endpunkt `GET /api/micro-research`.
* Ergebnis auf dem Server (Gold über den XAUUSDT-Future, repräsentativ):
  * Setups je Stunde 4,6 → 15,2.
  * Trades mit Modell und Risk Engine 0,26 → 0,25 je Stunde.
  * Ø netto −0,072 → −0,101 USD.
  * Alle Setups außer A abgelehnt.
  * Kein Gewinnziel ist nach Kosten positiv.
  * Details in `docs/MICRO.md`.
* EUR/USD-Kostenmodell: Spread 0,00002 (2× gemessen).

## 4.23.0 – 2026-12-17 (MEGAMIND Micro-Profit-Capture: 1-Minuten-Scalping)
* Vorgabe: Die MEGAMIND-Bots sollen auf 1m kleine Netto-Gewinne mitnehmen, Long und Short, auf Gold und EUR/USD. Rahmen: 50 USD Konto, Hebel höchstens 20× / 30×, 1 % Risiko je Trade.
* Die Gen-2-Logik (1h, 3R) der Bots `megamind-gold` und `megamind-eurusd` ist durch die neue Engine ersetzt. Die Gen-2-Vorhersage läuft weiter als Chart-Ebene und Vergleichsmodell.
* Neu:
  * `web/js/micro.js`: Kern mit Regime, Strategien A–E, 14 Faktoren, Kosten, Positionsgröße, LONG- und SHORT-Modell mit Kalibrierung, Erwartungswert, Risk Engine, Exit-Engine, Backtest.
  * `server/micro-engine.js`: Betrieb, Schatten-Lernen, Journal, Dashboard, `/api/micro`.
  * `server/micro-research.js`: Out-of-Sample-Validierung, Stresstests, Kalibrierung.
* Entscheidung nach Erwartungswert netto (> 0,02 USD); NO TRADE ist gültig. Ziel 0,60 USD netto. Stop wird nie weiter gesetzt. Zeit-, Invalidierungs- und Notfall-Exit.
* Grenzen:
  * Tagesverlust 3 %.
  * Kill-Switch bei 10 % Drawdown.
  * 4 Verluste in Folge → 60 min Pause; 2 min Cooldown nach jedem Verlust.
  * Eine Position je Bot.
  * Korrelationsschutz Gold ↔ EUR/USD.
* Ausführung: Paper mit Live-Spread von eToro und Spiegel auf das eToro-**Demo**konto. LIVE mit Echtgeld ist gesperrt.
* Ergebnis der Validierung (45 Tage 1m, Out-of-Sample, nach Kosten):
  * **Keine Strategie ist qualifiziert.**
  * Konto mit Modell: Gold −0,048 USD je Trade (139 Trades), EUR/USD −0,014 USD (75 Trades).
  * Die 1m-Pfade der Stellvertreter (XAUT, EUR/USDT) sind nicht repräsentativ für eToro. Deshalb bleiben alle Strategien PAPER-TEST, bis genug eToro-1m-Historie gesammelt ist.
  * Details in `docs/MICRO.md`.
* Oberfläche:
  * MEGAMIND-Reiter „Micro-Scalper“ mit KONTO, MARKT, SIGNAL, PERFORMANCE und LEARNING.
  * Micro-Karten auf der Bots-Seite.
* Tests: `web/test/micro.test.js` (8) sowie E2E-Prüfungen für Panel und Bots-Seite.

## 4.22.0 – 2026-12-14 (MEGAMIND v2 · Gen 2: Order Flow und lernende Vorhersage)
* Vorgabe: MEGAMIND soll Order Flow und Marktstruktur lernen und als „Vorhersager auf Gen-2-Stufe“ aktiv rechnen und handeln, für Gold und EUR/USD.
* Datenquelle: eToro liefert kein Volumen, kein Orderbuch und keine Trades. Deshalb nutzt der Server öffentliche Binance-Marktdaten von Stellvertretern: Gold = PAXG/USDT + XAUT/USDT (tokenisiertes Gold), EUR/USD = EUR/USDT. Das ist **nicht identisch** mit dem eToro-Instrument. Preise rechnet der Server mit dem Verhältnis zum eToro-Kurs auf die eToro-Skala um. Gehandelt und abgerechnet wird weiter auf eToro-Kursen.
* Neu: `web/js/flow.js` (Analyse) und `server/flow-engine.js` (Sammler und Modell). Gesammelt werden: 1h-Kerzen mit Käufer-/Verkäufer-Volumen, Einzeltrades alle 5 s (6 h), Orderbuch alle 15 s (bis 1000 Stufen, 6 h). Open Interest, Funding, Long/Short-Verhältnis und Liquidationen von Binance-Futures kommen nur dazu, wenn der Server sie erreicht.
* Was MEGAMIND v2 berechnet:
  * Volume Profile mit POC, VAH/VAL (70 %), HVN/LVN.
  * Footprint je 15 min: Bid/Ask je Preisstufe, Delta, diagonale Imbalances ≥ 3:1, gestapelte Imbalances.
  * CVD mit Divergenzen; Delta je Kerze als z-Wert.
  * Absorption (viel Volumen, kaum Bewegung) und Käufer↔Verkäufer-Wechsel.
  * Vermutete Stopp-Cluster an Swing-Hochs/-Tiefs, gleichen Hochs/Tiefs und runden Zahlen; Liquidity Sweeps (Cluster abgeholt, Schluss zurück).
  * Orderbuch: Wände (≥ 3× Median) mit Lebensdauer, gezogene Wände (möglicher Spoof), Ungleichgewicht ±0,25 %, Heatmap.
  * Tape: große Trades (oberstes 1 %), Serien, Käuferanteil 5 min.
  * Liquidationszonen aus dem Open-Interest-Anstieg × Hebel 10/25/50/100, sofern Futures-Daten da sind.
  * Options-Flow und Gamma: Dafür gibt es keine freie, erlaubte Quelle. Die App zeigt das offen an und erfindet nichts.
* Vorhersager: Eine logistische Regression mit 14 Merkmalen sagt die Richtung der nächsten 4 Stunden voraus. Sie lernt nach jeder Stunde aus dem eToro-Ergebnis. Bewegungen unter den Kosten zählen nicht. Beim Start trainiert sie vor, Kerze für Kerze ohne Blick in die Zukunft, auf etwa 4000 Stunden Stellvertreter-Historie. Die Ausgabe ist eine Modell-Wahrscheinlichkeit für die Richtung. Sie ist **keine Gewinnwahrscheinlichkeit**.
* Zwei neue Paper-Bots (Dauerbetrieb, 100 € Einsatz, Spiegel auf das eToro-**Demo**konto):
  * „MEGAMIND v2 · Gold Order Flow 1h“ mit 20× Hebel.
  * „MEGAMIND v2 · EUR/USD Order Flow 1h“ mit 30× Hebel.
  * Einstieg Long ab 58 %, Short ab 58 % für „fällt“. Stop hinter dem abgeholten Stopp-Cluster (1,2–2,5 ATR), sonst 2 ATR. Ziel 3R netto, spätestens nach 4 Kerzen raus.
  * Risikoregeln wie bei allen Bots: Risk Engine, höchstens 3 Positionen, Kill-Switch bei 8 Verlusten in Folge bzw. 2000 € Drawdown, 50.000-$-Grenze.
* Messung vor dem Start (1h, eToro-Kurse als Ergebnis, nach Kosten, ohne Blick in die Zukunft, etwa 6 Wochen):
  * Gold: 220 Trades (etwa 7 je Handelstag), 60–61 % richtige Richtung, Ø +0,07 R, beide Hälften positiv.
  * EUR/USD: 63,5 % richtige Richtung, aber Ø −0,04 R, weil die Kosten die kleinen Bewegungen auffressen.
  * Vortraining auf Stellvertreter-Historie: Gold 57,7 % (3665 Vorhersagen), EUR/USD 60 % (3194).
  * Auf 15m war beides negativ (Gold −0,1 R, EUR/USD −0,5 R), deshalb 1h.
  * Das ist **kein Beleg**: Der Zeitraum ist kurz, und die Futures-Merkmale (Open Interest, Liquidationen) und Orderbuch-Merkmale fehlen in der Historie. Sie kommen erst live dazu. Kein Bot ist gewinnsicher.
* Anzeige:
  * Chart (Ebene „Order Flow (Gen 2)“, für Gold und EUR/USD): Liquiditäts-Heatmap, Volume Profile rechts mit Käufer-/Verkäuferanteil, POC/VAH/VAL, Wände, Stopp- und Liquidationszonen, Ereignis-Symbole und das Vorhersage-Kästchen.
  * Unteres Fenster: neu „CVD (Order Flow)“ und „Delta“.
  * MEGAMIND-Panel: neuer erster Reiter „Gen 2 · Order Flow“. Er zeigt Vorhersage und Gründe, wer kauft und wer verkauft, Profil, Orderbuch, Stopps und Liquidationen, Footprint, Tape, Open Interest/Funding und die gelernten Gewichte.
  * Der Roboter unten rechts zeigt die aktuelle Vorhersage, z. B. „v2 ↓73%“.
  * Daten unter `/api/flow?market=GOLD|EURUSD&tf=3600`.
## 4.21.3 – 2026-12-14 (EUR/USD-Bot handelt aktiv: 15m)
* Vorgabe: „Der muss aktiv handeln, selbst wenn er nur 50 ct mitnimmt, Hauptsache Trades.“ Der EUR/USD-Bot handelt deshalb auf 15m-Kerzen mit RSI(2), Long und Short. Er steigt bei RSI(2) unter 20 bzw. über 80 ein (vorher 10/90). Einsatz bleibt 100 € × 30. Die Strategie ist fest, das Research wechselt sie nicht.
* Neu in `bots.json`: `params` legt feste Strategie-Parameter je Bot fest. Weder Research noch Neustart stellen sie nach.
* Messung (11 Handelstage 15m, nach Kosten): 39 Trades (etwa 5 je Handelstag), 54 % Gewinner, Ø −0,13 R, das sind etwa −0,26 € je Trade. Der Spread kostet etwa 0,28 € je Trade, damit ist die Strategie vor Kosten etwa bei null. Das ist kein Beleg und eher leicht negativ. Auf 5m wären es 13–30 Trades am Tag, aber nur 21–28 % Gewinner, deshalb 15m.
* Risikoregeln bleiben: Stop je Trade, Tagesende flat, Kill-Switch bei 8 Verlusten in Folge (erst Neustart, beim zweiten Mal Stopp), 50.000-$-Grenze des Demokontos.
## 4.21.2 – 2026-12-14 (EUR/USD-Bot aggressiver: RSI(2) Long & Short)
* Vorgabe „aggressiver“: Der EUR/USD-Bot handelt jetzt RSI(2) auf 1h, Long und Short. Short nur, wenn der Markt bearish ist (Regel aller 3R-Strategien). Einsatz bleibt 100 € × 30, das ist der höchste Hebel bei eToro für EUR/USD.
* Grund für RSI(2) (Messung der letzten 42 Tage, 1h, nach Kosten): Das ist die einzige Variante mit mehr Trades und Ø über 0: 24 Trades (~4 pro Woche), Ø +0,08 R. Das ist kein Beleg. Zum Vergleich: der bisherige Breakout nur Long hatte 18 Trades und Ø −0,27 R. Breakout Long & Short, 10er-Breakout und 15m brachten 5–25 Trades pro Woche, aber Ø −0,31 bis −0,53 R.
* Short-Positionen gehen wie Long über den Demo-Spiegel auf das eToro-Demokonto.
## 4.21.1 – 2026-12-14 (Hauptchart: Gold ↔ EUR/USD)
* Im Bereich GOLD gibt es im Hauptchart jetzt den Schalter „EUR/USD“ neben Gold (eToro) und Gold (XAUT). Die Kurse kommen von eToro über den Server, wie beim EUR/USD-Bot. Die Startseite zeigt im Bereich GOLD auch den EUR/USD-Bot.
* EUR/USD wird mit 5 Nachkommastellen angezeigt: Kurs, Preisachse, Entry/SL/TP-Beschriftungen.
* Fehler behoben: Bei Forex-, Index- und Aktienmärkten brach das Laden ab, weil eine Namenstabelle nur Gold, BTC und ETH kannte. Der Chart behielt dann die Gold-Kerzen unter neuem Namen. Bei einem Ladefehler leert sich der Chart jetzt, und der Kurs oben rechts wechselt mit dem Markt.
## 4.21.0 – 2026-12-14 (Ausbruch-Scanner Aktien)
* Neu: `server/scanner.js`. Der Server prüft alle 15 Minuten 34 US-Aktien bei eToro auf 1h-Kerzen, zum Beispiel NVIDIA, Tesla, AMD, Palantir, Coinbase, MicroStrategy, Super Micro, Robinhood, SoFi, Marathon und Riot. Die Kerzen speichert er in `TOI_DATA/bars-SCAN-<Aktie>-3600.json`.
* Regel wie bei den Bots: Schluss über dem 20-Kerzen-Hoch (`turtle-donchian-3r`), nur Long, 3R-Ziel netto, Einstieg nur 10–15 Uhr New York, flat vor Börsenschluss, Kosten wie die Aktien-Bots. Ein Treffer ist ein Ausbruch in der letzten abgeschlossenen Stunde.
* Beleg: alle Backtest-Trades der Regel über alle Aktien zusammen. Qualifiziert ist sie nur, wenn alle Punkte erfüllt sind: mindestens 60 Trades, Mittel > 0 R nach Kosten, beide Zeithälften > 0, t-Wert ≥ 2, bei doppelten Kosten > 0.
* Anzeige: Karte „Ausbruch-Scanner Aktien (5× Hebel)“ auf der Bots-Seite mit Treffern, allen Aktien (Abstand zum 20er-Hoch, Tagesveränderung, ATR) sowie Stop und Ziel in € bei 100 € × 5. Daten unter `/api/scanner`.
* Der Scanner handelt nicht. eToro erlaubt bei Aktien höchstens 5× Hebel.
* Erste Messung am 14.12. (1000 1h-Kerzen je Aktie, 13.10.–14.12.): 444 Trades, Ø −0,19 R nach Kosten, t −5,1, beide Hälften negativ. Auch ohne Kosten (−0,07 R) und mit 55er-Hoch (−0,22 R) ist das Ergebnis negativ. In diesen Daten waren 1h-Ausbrüche bei Aktien also im Schnitt Verlierer. Die Karte zeigt deshalb „NICHT qualifiziert“.
## 4.20.3 – 2026-12-14 (Alle Bots auf einer Seite; EUR/USD-Bot handelt sofort)
* Bots-Seite: Alle 10 Bots stehen auf einer Seite, gruppiert nach Gold, Forex, Rohstoffe, Indizes und Aktien. Jede Gruppe hat eine Übersichtstabelle (Bot, Markt, Einsatz × Hebel, Strategie, Status, Trades, G/V) und darunter die Bot-Karten. Vorher zeigte die Seite nur Gold oder „Bitcoin“, obwohl es keinen Bitcoin-Bot mehr gibt.
* EUR/USD-Bot (Vorgabe): handelt sofort, ohne Research-Beleg. 100 € × 30, nur Long, Strategie Breakout 1h (`turtle-donchian-3r`). Auf EUR/USD ist das bisher die beste Strategie (18 Walk-Forward-Trades, +0,13 R nach Kosten), aber sie ist nicht belegt. Das Research darf später zu einer belegten Strategie wechseln. Positionen gehen über den Demo-Spiegel auf das eToro-Demokonto.
## 4.20.2 – 2026-12-13 (Fehlerbehebung: altes Research nach Marktwechsel)
* Fehler: Nach dem Marktwechsel hat der EUR/USD-Bot das alte Research-Ergebnis vom Gold-Markt übernommen (RSI(2) war dort belegt) und hielt sich für freigegeben. Es gab keinen Trade, weil der Markt am Wochenende geschlossen war.
* Behoben: Research-Ergebnisse zählen nur noch für genau den Markt und Zeitrahmen, auf dem der Bot handelt. Passt das gespeicherte Ergebnis nicht zur Konfiguration, startet der Server 3 Minuten nach dem Start einen neuen Research-Lauf.
## 4.20.1 – 2026-12-13 (15m-Kerzen mitspeichern, Research testet 1h und 15m)
* Der Server speichert alle 5 Minuten die 15m- und 1h-Kerzen aller eToro-Märkte (EUR/USD, Öl, NASDAQ100, NVIDIA, Tesla, Apple) in `TOI_DATA/bars-<Markt>-<tf>.json`. Das passiert auch dann, wenn kein Bot auf diesem Zeitrahmen handelt. So wächst die Historie über die 1000-Kerzen-Grenze von eToro hinaus.
* Das Research testet bei diesen Bots beide Zeitrahmen (`researchTfs: [900]` in `bots.json`). Besteht eine Strategie nur auf dem anderen Zeitrahmen den Test, wechselt der Bot dorthin, und zwar nur ohne offene Position und nicht bei fester Strategie. Der Wechsel bleibt über Neustarts erhalten (`TOI_DATA/tf-override.json`) und wird im Bot-Protokoll vermerkt.
* Test am 13.12. (15m, 1000 Kerzen): auf keinem Markt ein Beleg. Die Kerzen reichen nur 10 bis 18 Tage zurück, das ergibt 1 bis 31 Trades. Der Beleg kommt erst mit wachsender Historie.
## 4.20.0 – 2026-12-13 (4 Gold-Bots, 6 Bots auf Forex, Rohstoff, Index, Aktien)
* Gold handeln nur noch Golden Martin Ratio, Kian, RSI(2) 1h und Fibonacci 1h.
* Sechs Bots wurden zurückgesetzt (Reset `2026-12-13-maerkte`, alte Läufe archiviert) und handeln jetzt eToro-Märkte: EUR/USD 30×, Öl 10×, NASDAQ100 20×, NVIDIA, Tesla und Apple je 5×. Für alle gilt: 100 € Einsatz, nur Long, Einstieg nur mit bestandenem Research-Test nach Kosten. Das Research wählt aus 6 Kandidaten-Strategien.
* Neue Märkte in `web/js/data.js` (Kurse nur von eToro über den Server). Der Worker speichert die eToro-Historie (`bars-<Markt>-<tf>.json`) fürs Research.
* US-Aktien handeln nur zu Börsenzeiten New York (10:00–15:00), danach flat (`Lab.usFlat`). Alle anderen Märkte nutzen das Tagesende 21:30–23:00 UTC.
* Wechselt ein Bot den Markt, während er noch eine Position hält, wird sie zuerst auf dem alten Markt geschlossen.
* Demo-Spiegel: Instrument je Markt, Spread-Grenze in % je Markt.
* Erster Research-Lauf: Auf den 6 neuen Märkten ist noch keine Strategie belegt, meist weniger als 30 Trades. Die Bots warten, bis die Historie reicht.
## 4.19.0 – 2026-12-13 (Bots handeln auf dem eToro-Demokonto)
* Neu: `server/etoro-demo.js`. Jede neue Gold-Position eines Bots wird zusätzlich auf dem eToro-Demokonto eröffnet: Market-Order nach Betrag (100 € in USD, Hebel 20, Stop und Ziel wie im Bot). Schließt der Bot (R-Stufe, Stop, Ziel, Tagesende, Kill), schließt der Server auch die Demo-Position.
* Sicherheit: Schreibende eToro-Aufrufe sind nur auf `…/demo/…`-Pfaden möglich (`server/etoro.js` sperrt alle anderen, bevor etwas gesendet wird). Vor jeder Order muss das Echtgeld-Portfolio den Schlüssel ablehnen, sonst ist alles gesperrt. Keine Order bei Spread über 1,5 $ (Markt zu), bei Kill-Switch oder bei Signalen älter als 2 min. Fremde Demo-Positionen werden nie angefasst. Höchstens 15 Order-Aufrufe je Minute.
* Kill-Grenze: Fällt der Kontowert des Demokontos (Guthaben + investiert + offener G/V) unter 50.000 $ (`etoroDemoKillBelow`), lösen alle Bots den Kill-Switch aus und schließen ihre Positionen. Der Server speichert eine Auswertung je Bot (Demo-Ergebnis aus der eToro-Historie, Paper-Ergebnis) und zeigt sie auf der Bots-Seite.
* Bekannte Grenze: Die R-Stufen verschiebt nur der Bot. Auf eToro bleibt der Anfangs-Stop als Sicherung stehen, geschlossen wird per Market-Order, sobald der Bot schließt (Takt 15 s).
## 4.18.4 – 2026-12-13 (Chart wie eToro)
* Kerzen, Hintergrund und Gitter in den eToro-Farben (gemessen aus der eToro-App): steigend #96FC97, fallend #ED7064, Hintergrund #0B0D10.
* Neu unter „Ebenen“: „eToro-Ansicht (nur Kerzen)“ blendet alle eigenen Ebenen aus. Nochmal tippen stellt die vorherige Auswahl wieder her.
## 4.18.3 – 2026-12-13 (eToro-Schlüssel versiegelt, Server vorverbunden)
* Neu: `server/keybox.js`. Der Server erzeugt ein eigenes Schlüsselpaar in `TOI_DATA/keybox.pem` und zeigt den öffentlichen Teil unter `/api/etoro` (`keybox.pub`). Die eToro-Schlüssel liegen nur versiegelt im Repository (`server/etoro-keys.sealed.json`, RSA-OAEP + AES-GCM). Nur der Server kann sie öffnen. Werte aus `/etc/toi/env` haben Vorrang.
* Website (GitHub Pages): Der TOI-Server ist vorverbunden. Gold (Non Expiry) und die Bots erscheinen ohne Einstellungen. Steuern geht weiter nur mit Token.
* Der Schlüssel gehört zum eToro-Demokonto (geprüft: Demo-Portfolio lesbar, Echtgeld-Konto verweigert). Orders sendet der Server weiterhin keine.
## 4.18.2 – 2026-12-13 (Alle Charts über eToro)
* Website: Gold, Bitcoin und Ethereum holen ihre Kerzen über den TOI-Server (`/api/bars`). Mit eToro-Schlüsseln auf dem Server kommen alle drei von eToro.
* Ohne Schlüssel liefert der Server Gold als PAXG-Übergang und BTC/ETH von Binance. Die Quelle steht jeweils dabei.
* XAUT gibt es bei eToro nicht und bleibt bei Binance.
* Ohne verbundenen Server laufen BTC/ETH weiter direkt über Binance.
## 4.18.1 – 2026-12-13 (Ein Konto, keine Gegenpositionen)
* `oneAccount`: Alle Bots gelten als ein gemeinsames Konto. Hält ein Bot Gold long, sind Shorts für alle Bots gesperrt, und umgekehrt. Einstiege in dieselbe Richtung bleiben erlaubt. Gesperrte Signale stehen im Protokoll („… gesperrt – gemeinsames Konto …“).
* Die Orderausführung auf dem eToro-Demokonto ist noch nicht angebunden. Es fehlen die bestätigten Demo-Endpunkte. Siehe docs/SERVER.md.
## 4.18.0 – 2026-12-12 (Neustart: 100 € × 20, nur Daytrading, alle Zahlen auf 0)
* Alle 10 Bots handeln Gold mit 100 € Einsatz und festem Hebel 20×. Die R-Stufen-Regel (3:1, ab 1 R wird die letzte volle R-Stufe gesichert) gilt für alle.
* Nur Daytrading:
  * Positionen schließen um 21:30 UTC, bis 23:00 UTC gibt es keine Einstiege.
  * Backtest, Research und live verwenden dieselbe Regel.
* Neustart aller Bots mit Zahlen auf 0. Frühere Läufe liegen im Archiv der Bot-Dateien und werden nicht mehr gezählt.
* Neue Daytrading-Strategien:
  * RSI(2) 1h und Fibonacci 1h handeln (beide qualifiziert).
  * Kian und Martin handeln mit fester Strategie.
  * 6 Bots warten, bis das Research ihre Strategie bestätigt („Wartet auf Beleg“).
* Die beiden BTC-Bots handeln jetzt Gold.
* Golden Martin Ratio: neuer POC mit Volumenprofil, Käufer/Verkäufer je Preis und Volumen-Richtung. Er dient als Begründung und Chart-Linie, die Regeln bleiben unverändert.
* Details und Messwerte: docs/BOTS.md 4.18.
## 4.17.0 – 2026-12-10 (Bot „Fibonacci“)
* Der Gold RSI Scalper ist jetzt **Fibonacci** mit der neuen Strategie `fib-ote-3r` (1h).
  * Ablauf: Strukturbruch nach Liquiditäts-Sweep, dann Rücklauf in die OTE-Zone 0,62–0,79 mit Bestätigungskerze.
  * Stop hinter dem Ursprung des Impulses.
  * Reset `2026-12-10-fib`.
* Eine dokumentierte Pew-Trades-Methode war nicht auffindbar. Umgesetzt ist die allgemeine ICT-OTE-Methode, GEX ist nicht enthalten.
* Messung: Auf nie getesteten Daten 2022–2025 liegt der Bot bei +0,02 R pro Trade, also ohne belastbaren Vorteil. Details: docs/BOTS.md 4.17.
## 4.16.0 – 2026-12-09 (Auswertung: zwei Bots neu, Research wie live)
* Gold Trend Scalper (TOI-Core 5m, −432 €) → **Gold Momentum Swing 4h**. Gold RSI Daytrader 15m (−358 €) → **Gold RSI Swing 1h** (RSI(2)-Connors). Beide zurückgesetzt, alte Läufe archiviert.
* Research testet Gold jetzt so, wie die Bots handeln: rund um die Uhr (ohne Sitzungsfilter) und mit R-Stufen. Vorher galt TOI-Core 5m fälschlich als qualifiziert.
* Ein Reset startet immer mit der konfigurierten Strategie.
* Details und Messwerte: docs/BOTS.md 4.16.
## 4.15.0 – 2026-12-06 (Kian Golden Ratio)
* Der Gold VWAP Scalper ist jetzt **Kian Golden Ratio**, eine forschungsgesteuerte Strategie (`kian-golden-ratio-3r`).
  * Sie prüft 5 Hypothesen: Strukturbruch, Kalman-Trend, Orderfluss, Absorption.
  * Sie handelt nur die, die sich auf den vorherigen Kerzen mit Kosten bewiesen haben (n ≥ 30, t ≥ 2,3, beide Hälften im Plus). Sonst beobachtet sie nur.
  * Reset `2026-12-06-kian`; der alte Lauf ist archiviert.
* Messung auf 10 Wochen PAXG 5m: keine Hypothese bewiesen, 0 Trades. Details in docs/BOTS.md.
* Binance-Kerzen tragen jetzt das Taker-Kaufvolumen (`tbv`).
## 4.14.2 – 2026-12-06 (Vergleichs-Chart Spot-Gold)
* Neuer Knopf „⇄ Spot-Gold“ im Chart (nur im Bereich Gold): Er öffnet den offiziellen TradingView-Chart von XAU/USD (OANDA) zum Vergleich. Der Chart dient nur zur Anzeige, die Bots lesen ihn nicht. Spot-Gold ist nicht identisch mit eToro „GOLD (Non Expiry)“ und steht am Wochenende still.
## 4.14.1 – 2026-12-05 (Übergang: PAXG 24/7 bis zum eToro-Schlüssel)
* Ohne eToro-Schlüssel handeln die Gold-Bots übergangsweise mit Binance PAXG, rund um die Uhr und ohne Gold-Pausen. Bots, Karten und Website kennzeichnen das als „PAXG – Übergang“.
* Mit eingetragenem Schlüssel wechseln Bots und Website automatisch auf eToro „GOLD (Non Expiry)“. Die Historie wird neu geladen, die Quellen werden nicht gemischt.
## 4.14.0 – 2026-12-05 (Gold 24/7 über eToro, auch auf der Website)
* Website: Gold kommt nur noch von eToro „GOLD (Non Expiry)“ über den eigenen TOI-Server (`/api/bars`). Das gilt für Haupt-Chart, Radar, Kurs-Anzeige und Trade-Chart; Binance PAXG wird für Gold nicht mehr abgefragt. XAUT, BTC und ETH bleiben bei Binance.
* Bots: Gold handelt 24/7, solange eToro frische Kerzen liefert. Die festen Gold-Pausen entfallen.
* Server: `/api/bars` liefert auch Zeiteinheiten ohne Bot (z. B. 1h, 4h, 1D) auf Abruf von eToro, 15 Sekunden zwischengespeichert.
* Kurs ohne laufende eToro-Kerze: Schluss der gerade geschlossenen Kerze, höchstens 60 Sekunden alt.
* Der Klick-Test der App startet einen eigenen Test-Server für `/api/bars`, der zum Testen Binance-PAXG-Kerzen ausliefert.
## 4.13.1 – 2026-12-05 (Gold nur über eToro)
* Gold-Bots rechnen ausschließlich mit eToro „GOLD (Non Expiry)“; der Rückfall auf Binance ist entfernt. Ohne Schlüssel oder eToro-Daten wird nicht gehandelt, die Bot-Karte zeigt den Grund.
* Neuer Endpunkt `/api/bars`: Der Trade-Chart in der Bot-Ansicht zeigt dieselben Kerzen, mit denen der Bot rechnet.
* Die Meldung „keine Daten“ erscheint höchstens bei einer Änderung oder alle 10 Minuten im Journal.
## 4.13.0 – 2026-12-05 (eToro GOLD Non Expiry als Datenquelle, Handel am Wochenende)
* Neue Datenquelle `server/etoro.js` für eToros „GOLD (Non Expiry)“ über die offizielle eToro Public API, nur Lesen. Die Schlüssel kommen aus `/etc/toi/env` auf dem Server.
* Mit eToro-Daten handeln die Gold-Bots auch am Wochenende. Werktags gilt die tägliche Pause wie bisher; liefert eToro keine neuen Kerzen mehr, wird flat gemacht.
* Bei Fehlern fällt der Worker 10 Minuten lang auf Binance PAXG zurück. Die Quellen werden nie gemischt.
* Diagnose über `/api/etoro`; jeder Bot zeigt seine Datenquelle (`data.source`).
* Nicht live getestet: Die eToro-Dokumentation war hier nicht abrufbar, und ohne Schlüssel gibt es keine echten Antworten. Das Antwortformat wird tolerant gelesen; Details in docs/SERVER.md.
## 4.12.2 – 2026-12-05 (Status „Markt geschlossen“)
* Gold-Bots zeigen am Wochenende und in Handelspausen „MARKET CLOSED“ statt „DATA ERROR“. Die Daten waren live, nur der Gold-Markt war geschlossen.
## 4.12.1 – 2026-12-04 (Fix R-Stufen-Regel)
* Fehler behoben: Wurde eine R-Stufe erst nachträglich aus einem Kerzen-Hoch erkannt, obwohl der Kurs schon darunter lag, landete der Stop hinter dem Kurs. Der Trade wurde dann sofort zum schlechteren Kurs geschlossen (Momentum #10: als „R-Stufe 1 R gesichert“ markiert, Ergebnis −0,43 R). Jetzt wird nur bis zu der Stufe nachgezogen, über der der aktuelle Kurs noch liegt.
## 4.12.0 – 2026-12-03 (R-Stufen-Regel, Gold Sweep ersetzt, GO entfernt)
* R-Stufen-Regel für alle Bots: Ab jeder erreichten vollen R-Stufe liegt der Stop bzw. gesicherte TP auf dieser Stufe. Beispiel: Hoch bei 2,34 R → Schluss bei 2 R, falls der Kurs wieder darunter fällt. Ersetzt das Break-even aus 4.11. Messung und Nachteile, besonders bei Martin, in docs/BOTS.md.
* `gold-sweep` heißt jetzt „Gold RSI Daytrader 15m“ und handelt RSI(2) auf 15m statt Turtle Soup auf 5m. Der alte Lauf wird archiviert.
* GO-Knopf aus der Oberfläche entfernt.
## 4.11.0 – 2026-12-03 (Live-Auswertung, Reset, Break-even)
* Erster Live-Tag ausgewertet: 25 Trades, Tabelle und Befunde in docs/BOTS.md.
* `gold-vwap` wird zurückgesetzt. Seine beiden Verlust-Shorts gegen den Aufwärtstrend lagen vor der Short-Regel. Der Lauf wird archiviert, neues Konto.
* Neuer Reset-Mechanismus per Konfiguration (`resetRev`): wartet auf eine offene Position, archiviert, wird nur einmal ausgeführt.
* Break-even ab +1 R (`beR`) für Momentum, RSI und Donchian 5m, nach Messung in beiden Datenhälften. Bei den übrigen Strategien schadete Break-even.
## 4.10.0 – 2026-12-03 (Golden Martin Ratio 2.0)
* Martin-Strategie 2.0:
  * große Dreiecke auf 1m (Swing-Größen 5/8/13/21)
  * jeder Ausbruch wird gehandelt, nach oben und unten
  * Ausnahme von der Short-Regel nur für diesen Bot
* Messung (2 Monate, mit Kosten): 4,9 Trades/Tag, +0,16 R statt 2,6/Tag und −0,11 R. Vorbehalte in docs/BOTS.md.
* Trade-Chart zeigt das Dreieck der Swing-Größe, die den Ausbruch ausgelöst hat.

## 4.9.0 – 2026-12-03 (GO-Knopf: Trade verlassen)
* Jeder Bot mit offenem Trade hat einen roten **GO**-Knopf („Get out“). Er sitzt auf der Bot-Karte und oben im Trade-Chart.
* GO schließt die offene Paper-Position nach Bestätigung sofort zum aktuellen Kurs, inklusive Kosten. Der Bot läuft danach weiter.
* Auf der Karte gilt GO für alle offenen Trades des Bots, im Trade-Chart für den gewählten Trade.
* Server-Befehl `EXIT` (nur mit Steuer-Token). Der Trade erscheint in der Historie mit dem Grund „GO – manuell verlassen“; ohne gültigen Kurs bleibt die Position offen.

## 4.8.0 – 2026-12-03 (Regel: Short nur im bearischen Markt)
* Alle Bot-Strategien (3R-Versionen, jetzt `…-3R.2`) eröffnen Shorts nur noch, wenn der übergeordnete Markt bearish ist: tiefere Hochs und Tiefs auf mindestens 2 von 3 höheren Zeiteinheiten (1m → 5/10/15m, 5m → 15m/30m/1h, 15m → 1h/2h/4h), keine bullish.
* Blockierte Short-Signale stehen als „Beobachtet“ im Journal des Bots. Longs unverändert.
* Wirkung auf echten Daten in docs/BOTS.md; Test, dass kein Short ohne bearischen Markt entsteht.

## 4.7.0 – 2026-12-03 (Aktiver Trade im Bot-Chart, neue Kerzenfarben)
* Antippen eines Bots öffnet oben den Chart seines aktiven Trades, ohne Indikatoren:
  * Einstieg mit Pfeil, Stop-Loss-Linie (rot) und Ziel (grün gestrichelt)
  * gestrichelter Weg zum Ziel – ausdrücklich keine Vorhersage
  * bei Golden Martin Ratio die Dreieckslinien
  * darunter „Wieso?“ (Regel der Strategie in Worten + Signal), „Wohin?“ (Ziel, Abstand, R) und „Stop-Loss“ (Kurs, Verlust am Stop, Einsatz · Hebel)
  * mehrere offene Trades per Umschalter
* Kerzenfarben in allen Charts: steigend Türkis/Mint (#22B58C, Docht #1E878C), fallend dunkles Indigo/Violett (#3B2E7E, Docht #343055).
* Server liefert je offener Position Strategie, Signal, Einstiegszeit, Markt-Regime und ggf. Zeichnung.

## 4.6.0 – 2026-12-03 (Golden Martin Ratio)
* Neuer Gold-Bot **Golden Martin Ratio** (1m, 100 € Einsatz, 20–100×, 100.000 € Konto) mit der Martin-Strategie: Marktrichtung 15m/10m/5m, Dreieck auf 1m, Ausbruch nur mit der Marktrichtung, Stop hinter dem Dreieck, Ziel 3 R nach Kosten.
* Strategie fest: kein Wechsel durch Research oder Eskalation, nur Feinjustierung; beim 2. Scheitern Kill-Switch.
* Ausbrüche gegen die Marktrichtung werden nicht gehandelt, aber im Journal des Bots festgehalten.
* Test gegen Blick in die Zukunft; erster Test auf echten Daten in docs/BOTS.md (nach Kosten nicht qualifiziert – Paper-Test).

## 4.5.0 – 2026-12-03 (Neue Struktur: Dashboard-Startseite)
* Startseite neu aufgebaut, Bedienung unverändert: Kopf „Dashboard + Datum“ mit Konto-Auswahl (alle Gold-/BTC-Bots oder ein einzelner Bot), Tabs „Konto-Übersicht“ / „Trading-Übersicht“.
* Konto-Übersicht: Kontostand-Karte mit Equity-Kurve und Ergebnis je Trade (1T/1W/1M/Alle), Gewinn/Verlust-Karte mit Gewinner/Verlierer-Streifen und Risiko-Ampel, Leiste „Trading-Ziele“ (8 Kennzahlen), Trading-Historie mit Suche (Einsatz · Hebel, Stop, Ziel, Netto nach Kosten).
* Datenquelle: Server-Bots (neuer Endpunkt /api/trades, nur lesend) – ohne Server der Browser-Agent. Keine Beispiel- oder Fülldaten.
* Bisherige Startseiten-Karten unverändert im Tab „Trading-Übersicht“.
* Seitenleiste als schmale Icon-Schiene (ausklappbar, Zustand gespeichert); GOLD/BITCOIN-Umschalter in der Kopfzeile; auf Handy/iPad weiterhin ausklappbares Menü.
* Chart: Werkzeugleiste als abgerundete Karte, Indikator-Ebenen hinter einem Knopf „Ebenen“.
* Handy: kompakte Kopfzeile in zwei Zeilen (Menü · GOLD/BITCOIN · Kurs; darunter Instrument, Datenstatus-Punkt, Ton, Einstellungen); 24h-Hoch/-Tief und Marktstatus nur auf dem Handy ausgeblendet.
* Handy: Trading-Historie als Karten je Trade (Seite, Bot, Ergebnis groß; Einstieg, Ausstieg, Einsatz · Hebel, Stop, Ziel klein).
* „nach Kosten“ in den Kennzahlen neutral grau statt grün.

## 4.4.0 – 2026-12-03 (OLED-Neon-Theme)
* Ganze Seite im OLED-Neon-Design, alle Funktionen unverändert: Hauptfläche #000000; Karten #0A0B0E mit 1px #1A1D24; Long/Bullish #00FF66; Short/Bearish #FF1E56; Chart-Gitter #12141A; Zahlen und Text #E2E8F0; Akzent Violett #7B61FF.
* Kerzen (Körper und Docht), Overlay-Zonen, Trade-Level, Muster und Bot-Karten in denselben Neon-Farben; leichter Glow auf Gewinn/Verlust-Zahlen; dunkle Eingabefelder mit violettem Fokus.

## 4.3.1 – 2026-12-03
* Ereignis-Journal je Bot: Signale, Risikoprüfungen, Einstiege/Ausstiege, Analysen, Lern-Anpassungen und Research-Wechsel bleiben 7 Tage erhalten (Detail-Log weiterhin kurz). Sichtbar in den Bot-Details.
* Research-Meldung korrigiert: Ist die qualifizierte Strategie schon von einem anderen Bot belegt, steht das jetzt so im Log (statt „keine Strategie qualifiziert“).

## 4.3.0 – 2026-12-03
* Gold-Bots im Einsatz-Modus: Einsatz ≤ 100 € je Trade, Hebel 20–100× (höchster Hebel, bei dem der Verlust am Stop inkl. Kosten ≤ 90 % des Einsatzes bleibt), Spread-Filter.
* 7 Gold-Bots (6 × 5m, je eigene Strategie; 1 × 15m), 2 BTC-Bots; bis 10 Positionen, 100 Trades/Tag, kürzere Verlustpausen, Scheitern ab 2.000 € Drawdown.
* Bot-Karten zeigen Einsatz und Hebel je Position. Tests: 126 Node-Tests.

## 4.2.0 – 2026-12-03
* Alle 9 Bots als Scalper/Daytrader (5m/15m) mit je 100.000 € virtuell, Dauerbetrieb, bis 3 Positionen gleichzeitig (Gesamtrisiko ≤ 3 %), flat zum Tagesende.
* Agent: mehrere Positionen (`acct.positions`, Migration alter Zustände), Tagesende-Regel, Parameter je Strategie.
* Neuer Research-Prozess (`server/research.js`, alle 6 h): Strategie-Suche je Bot mit Walk-Forward nach Kosten, Wechsel zur besten qualifizierten Strategie, Feinnachstellung, keine Doppelbelegung. Erster Lauf: nur TOI-Core · 3R Gold 5m qualifiziert.
* Bot-Karten: alle offenen Positionen, Research-Rangliste je Bot, aktuelle Feineinstellung.
* Tests: 124 Node-Tests (+4), 32 Python-Tests, 41 E2E-Prüfungen.

## 4.1.0 – 2026-12-02
* **Scalping-Bots im Dauerbetrieb** (Gold Trend Scalper, BTC Trend Scalper) mit **Eskalation**: 1. Scheitern → Lernen + Neustart, 2. Scheitern → Bot-Kill-Switch + nächste Strategie; alle Läufe archiviert, Gesamt-G/V sichtbar.
* **Gold Trend Swing (4h, TOI-Core · 3R, validiert)** ersetzt „BTC VWAP Reversion“.
* Installationsskript: Swap bei < 2 GB RAM. Worker: Betrieb ohne API möglich (GitHub-Variante vorbereitet, inaktiv).

## 4.0.0 – 2026-12-02 (Bots, Server, neue Oberfläche)
* **Oberfläche:** Seitenleiste wie bei eToro (Handel / Forschung / Konto), neues Logo, Umschalter **GOLD | BITCOIN** – trennt Instrumente, Radar, Übersicht und Bots. Auf iPad hochkant/Handy als ausklappbares Menü. Alle bisherigen Ansichten bleiben.
* **Bots:** bis zu 10 Bots mit je 1.000 € virtuellem Konto, Journal, Lernhistorie, Positionen und Risiko 1–3 % (Verlust am SL). Neue Ansicht **Bots** mit Karten, Journal, Hypothesen, Log und Steuerung (Token).
* **Server-Worker** (`server/worker.js`) mit JSON-API, Installationsskript (`deploy/install.sh`), systemd, HTTPS über sslip.io, Auto-Update – Anleitung `docs/SERVER.md`.
* **Risk Engine:** absolute Obergrenze 3 %, Ziel ≥ 3 R nach Kosten, isolierte Margin mit dynamischem Hebel (BTC ≤ 2×, Gold ≤ 100×, nie erzwungen), Liquidationsabstand ≥ 2× Stopabstand.
* **Strategien:** 3-R-Versionen aller Kernstrategien, neu Momentum und VWAP-Reversion. Lab-Lauf: **Turtle · 3R und TOI-Core · 3R auf Gold 4h bestehen das Gate** (OOS +0,41 R bzw. +0,29 R nach Kosten). BTC mit eToro-Gebühren überall klar negativ.
* **Gewinnorientierter Bot-Modus (EVIDENCE):** gehandelt wird nur bei Freigabe oder belegt positiver Evidenz nach doppelten Kosten, sonst wartet der Bot mit Begründung.
* **MEGAMIND:** neuer Roboter mit sichtbarem Zustand (IDLE, SCANNING, ANALYZING, PATTERN DETECTED, SETUP, PAPER TRADE ACTIVE, MONITORING, LEARNING, RISK BLOCKED, DATA ERROR), Panel-Übersicht mit Markt, Trend, Regime, Mustern, Setups, aktiven Bots, offenen Trades, letzter Analyse; Bot-Zuordnung im Radar.
* Fixes: Navigationstasten ohne Ziel leerten die Ansicht; Preisfeld zeigte nach Marktwechsel kurz den alten Kurs.
* Tests: 119 Node-Tests (+6), 32 Python-Tests, 41 E2E-Prüfungen.

## 3.1.0 – 2026-11-30 (MEGAMIND)
* **MEGAMIND-Agent** (`web/js/megamind.js`): autonomer Paper-Loop DATA CHECK → … → NEXT SCAN mit echtem Log. START/PAUSE/STOP/ANALYZE NOW, Persistenz und Neustart. Einstieg zum Kurs bei Erkennung, eine Position, Risk Engine vor jedem Einstieg. Modi Exploration und nur validiert.
* **Rapid Adaptive Learning** (`web/js/learn.js`), nach jedem geschlossenen Trade: +/- Analyse, Lernfenster 5–100, Einordnung (Schwankung, Anzeichen, Verschlechterung, Drawdown, Datenfehler, Regimewechsel), Hypothesen mit IS/OOS-Test und Bonferroni-Korrektur, ausschließlich einschränkende Filter, WATCH/PAUSED, Re-Ranking mit Unsicherheitsabschlag.
* **Pattern Intelligence** (`web/js/patterns.js`): 18 klassische Formationen, kausal und ohne Repaint (0 Abweichungen in 14 784 Vergleichen auf Echtdaten). Lebenszyklus FORMING → CONFIRMED → Ziel/Stop bzw. INVALIDATED/EXPIRED. Als Strategien im Lab getestet: 126 Kombinationen, 0 bestanden.
* **Pattern Library** (neue Ansicht „Patterns“): Karte je Formation mit Diagramm, Regeln, historischer Erkennung und Lab-Ergebnissen.
* **Live Drawing Mode:** Formationen, Trendlinien, Liquidität, Entry-/Stop-/Zielzonen im Chart (max. 3 Formationen). Antippen zeigt Regeln und warum ein Trade ausgelöst oder blockiert wurde.
* **Schwebender Roboter** mit Kontroll-Panel: Live, Setup, Trade, Learning, Performance, Strategien, Risiken, Analyse.
* Risk Engine: Option `noTarget` für Trendfolge ohne festes Ziel (keine erfundenen Ziele).
* TradingView-Cheat-Sheet: in dieser Umgebung nicht abrufbar, nicht ausgewertet (`docs/PATTERNS.md` § 1).
* Tests: 113 Node-Tests (+26), 32 Python-Tests, 37 E2E-Prüfungen.

## 3.0.0 – 2026-11-30 (Governance)
* **Audit** (`docs/AUDIT-3.md`): kritischer Befund behoben – 24/7-Runner und Browser füllten Signale rückwirkend zum Schlusskurs der Signalkerze. Neues Ausführungsmodell: Einstieg zum Kurs bei Erkennung, Signal- und Fill-Zeit/-Preis werden gespeichert, alte Signale EXPIRED, überholte INVALIDATED.
* **Data Engine:** Datenstatus LIVE/DELAYED/STALE/OFFLINE/INVALID/RECOVERING; Signale nur bei LIVE (DELAYED ab 5m), nie bei geschlossenem Markt.
* **Strategy Lab** (`web/js/lab.js`, `bot/lab-run.js`): 5 rekonstruierte Strategien, Backtest mit Kosten, IS/OOS 70/30, Walk-Forward (5 Folds), Bootstrap, Kostenstress, PBO, Deflated Sharpe, Regime-/Session-Auswertung, Trial-Log. Daten zwischengespeichert (reproduzierbar).
* **Strategy Registry + Lebenszyklus** (`strategies/registry.json`, `docs/GOVERNANCE.md`): vorab festgelegtes Gate, keine übersprungenen Stufen. Ergebnis erster Lauf: nur Turtle/Donchian Gold 4h → PAPER_TEST; TOI-Core überall REJECTED.
* **Risk Engine** (`web/js/risk.js`): Kill-Switch, Drawdown-/Tagesverlust-Limit, Verlustserien-Pause, Cooldown, kein Trade ohne Stop, Kosten- und R/R-Prüfung, Exposure/Hebel. Gilt für automatische und manuelle Paper-Trades (Browser) und den Runner.
* **Selector/Radar:** Governance-Status TRIGGERED/ACTIVE/SETUP/WATCH/WAIT/BLOCKED/INVALIDATED/EXPIRED, Strategie-Spalte; Übersicht zeigt „KEIN TRADE“ mit Gründen, wenn kein validierter, frischer Kandidat existiert.
* **Neue Ansichten:** Strategien (Registry, Lab-Ergebnisse mit Details, Vorwärts-Paper-Tests, Research-Katalog) und Risiko (Grenzen, Zustand, Portfolio, Kill-Switch, Ablehnungen).
* **24/7-Runner 3.0:** TOI-Core-Konten nur noch bei validiertem Einsatz; Vorwärts-Paper-Konten für Strategien im PAPER_TEST.
* Fix: Konsolenfehler „Cannot update oldest data“ nach Markt-/TF-Wechsel.
* Tests: 87 Node-Tests, 32 Python-Tests, 24 E2E-Prüfungen.

## 2.0.0 – 2026-11-30
* **Neue Oberfläche:** Dark-Terminal-Design mit Navigation (Übersicht, Radar, Chart, Konto, Statistik, Daten), Bottom-Navigation auf iPad hochkant/Handy, Marktleiste mit Live-Kurs, 24h-Werten, Volatilität, Marktstatus und Datenstatus.
* **Märkte:** Gold (PAXG), Gold (XAUT), Bitcoin, Ethereum – alle aus Binance-Marktdaten.
* **Trading-Radar:** alle Märkte × Timeframes mit Status (NEU/AKTIV/SETUP/BIAS/WAIT), Stufe, Score, Entry-Zone, SL, TP1–TP4, Risiko, Raum, Trend, Setup, Aktualität; Filter und Sortierung; Benachrichtigung bei neuen Signalen.
* **Chart:** Timeframes 1m–1W, 13 schaltbare Ebenen (u. a. Volumen, BOS, Retest, Trendband), Unterfenster RSI/MACD/ATR, Trade-Level-Overlay (Entry-Zone, SL, TP1–TP4 mit R), Inspektor erweitert.
* **Signal-Intelligence:** Stufen STRONG BUY…STRONG SELL (einstellbare Kriterien), Begründung (Dafür/Dagegen/Risiken/Trigger/Invalidierung/Warum WAIT), Setup-Typen, Retest-Erkennung, TP3/TP4. Bestehende Signale unverändert (Parität bestätigt).
* **Daten:** neue Datenschicht – eine WebSocket-Verbindung mit SUBSCRIBE-Wechsel, Reconnect, Watchdog, Aktualitätsstatus, Kerzen-Validierung, PAXG↔XAUT-Vergleich, eToro-Referenz mit angepassten Leveln, Fehlerprotokoll.
* **Paper-Trading:** TP1–TP4-Staffelausstieg, Slippage, Kommission, manuelle Paper-Trades aus dem Chart, manuelles Schließen, Margin-Anzeige, Konten je Markt + TF.
* **Statistik:** Erwartungswert, Ø R, Serien, Kosten, Aufteilung nach Setup/Stärke/Session/Richtung.
* **24/7-Runner:** zusätzlich 30m und 1W.
* **Tests:** 57 Node-Tests (+30), E2E-Browsertest mit Live-Daten (`web/test/e2e/ui.e2e.js`).
* „Demo“ heißt jetzt „Simulation – KEINE Marktdaten“ (nur über Einstellungen, rot markiert).

## 1.5.0 – 2026-11-29
* Flüssiger: Berechnung im Hintergrund (Web Worker, mit Rückfall auf den Haupt-Thread); der Worker behält die Historie, pro Live-Update wird nur die laufende Kerze übertragen.
* Projektion wird direkt auf die Zeichenfläche gemalt (kein Neuaufbau der Zeitachse) und folgt jedem Tick sofort; Form wird im Hintergrund nachgerechnet.
* Ticks werden pro Bildschirm-Frame gebündelt (max. ~8 Neuzeichnungen/s); Marker nur bei Änderung neu gesetzt; Swing-/Muster-Marker auf die letzten 800 Kerzen begrenzt; Bereiche per CSS-Containment isoliert, Animationen ohne erzwungenes Layout.
* Früher sichtbar: Vorschau auf der laufenden Kerze („BUY?“/„SELL?“, „Muster?“, „⏳ Mögliches BUY bei Kerzenschluss“), klar als vorläufig markiert; Live-Kurs mit Farbblitz und Countdown bis Kerzenschluss.
* Messung (Chromium, CPU 4× gedrosselt, Live-Ticks): Hauptthread-Auslastung 1m 95 % → 32 %, 4h 47 % → 28 %.

## 1.4.0 – 2026-11-29
* 24/7-Demo-Konto: GitHub-Actions-Runner (`bot/paper-runner.js`, alle 15 min) führt je Timeframe ein Konto mit 100 € Start, Daten im Branch `demo-konto-daten`.
* App: Umschalter „24/7-Server / Browser“, Übersicht aller Server-Konten, Hinweise bei neuen Server-Trades.
* Fix: Konto-Umschalter löste fälschlich einen Timeframe-Wechsel aus.
* 3 Runner-Tests (Start ab erstem Lauf, viele Läufe = ein Lauf, nur geschlossene Kerzen).

## 1.3.0 – 2026-11-29
* Timeframes 15m, 1h, 4h, 1D mit eigenen Profilen; HTF für 1D = Wochenkerzen (Montag).
* Live-WebSocket-Stream (Binance) mit sekündlicher Bewertung der laufenden Kerze, Zwischenspeicher für sofortigen TF-Wechsel, Kerzenschluss-Erkennung per Uhr.
* Kerzen- und Chartmuster (Engulfing, Hammer/Shooting Star, Morning/Evening Star, Three Soldiers/Crows, Doji, Inside Bar, Doppelboden/-top); optional in Score/Trigger (Standard aus).
* Inspektor beim Darüberfahren/Antippen, Wochenend-Kerzen ausgeblendet.
* Demo-Konto je Timeframe, Übernachtgebühren (22:00 UTC, freitags ×3).
* 8 neue Tests (Muster, Symmetrie/Kausalität mit Mustern, Profile, Wochen-HTF, Gebühren).

## 1.2.0 – 2026-11-29
* Gedächtnis-Zentrum: virtuelles Demo-Konto (100 €) handelt alle Signale automatisch, mit Journal, Kennzahlen, Equity-Kurve, CSV-Export und Backup.
* Filter für Gold-Handelszeiten (kein Wochenende, keine Tagespause), Standard an.
* Konto-Logik `paperUpdate` in der Engine mit 9 Tests (Buchhaltung, konservative Regeln, Idempotenz, schrittweise = auf einmal).

## 1.1.0 – 2026-11-29
* Eigenständige Web-App `dist/TOI-App.html` (ohne TradingView): Chart mit allen TOI-Elementen, Signal-Karte, Level mit eToro-Abgleich, Faktoren, Signal-Historie, Alarm.
* Datenquellen: Binance PAXG/USDT (ohne Schlüssel), Twelve Data XAU/USD (Schlüssel, ungetestet), Demo.
* JS-Engine `web/toi-engine.js` inkl. HTF-Filter ohne Lookahead; Paritätstest gegen das Python-Modell; Node-Tests.

## 1.0.0 – 2026-11-29
Erste Version.
* Pine-Script-v6-Overlay `src/TOI.pine` mit 16 Modulen: EMA 9/20/50/200, RSI, MACD, ATR-Regime, VWAP/Volumen mit Validitätsprüfung, bestätigte Swings, Marktstruktur + BOS, dynamische S/R-Zonen, HTF-Filter, Score-Engine (9 Faktoren), Trigger/Filter, BUY/SELL/WAIT, Risiko-Level, Vorwärtsstatistik, Szenario-Projektion, Dashboard, Alerts.
* Statischer Prüfer `tools/pine_lint.py`.
* Python-Referenzmodell + 29 Unit-Tests.
* Dokumentation: README, SPEC, Architektur, Installation, Repainting, Tests.
