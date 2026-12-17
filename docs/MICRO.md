# MEGAMIND Micro-Profit-Capture (4.23, 2026-12-17)

Ersetzt die Primärlogik der beiden MEGAMIND-Bots (`megamind-gold`, `megamind-eurusd`). Bisher handelten sie die Gen-2-Vorhersage auf 1h mit 3R-Ziel. Jetzt handeln sie 1-Minuten-Scalping, Long und Short, mit einem festen Netto-Gewinnziel je Trade.

**Kurzfassung:**
* Bisher ist keine Strategie qualifiziert und kein positiver Erwartungswert belegt.
* Die Bots handeln auf Papier und spiegeln die Trades auf das eToro-**Demo**konto.
* LIVE mit Echtgeld ist gesperrt.

## 1. Was geändert wurde

| Bereich | vorher (Gen 2) | jetzt (Micro) |
|---|---|---|
| Zeitrahmen | 1h | 1m Ausführung, 5m lokaler Kontext, 15m Kontext (kein harter Block) |
| Konto | 100 € je Bot | 50 USD je Bot |
| Hebel | 20× / 30× | höchstens 20× Gold / 30× EUR/USD (Obergrenze, kein Ziel) |
| Ziel | 3R netto | 0,60 USD netto je Trade; Research testet 0,40 / 0,60 / 0,80 / 1,00 |
| Risiko | Einsatz-Modus | Verlust am Stop inkl. Kosten ≤ 1 % des aktuellen Kontos (anfangs 0,50 USD) |
| Entscheidung | Wahrscheinlichkeit ≥ 58 % | Erwartungswert netto > 0,02 USD, getrennte LONG- und SHORT-Modelle; NO TRADE ist gültig |

### Neue Module

* `web/js/micro.js`: Kern ohne Seiteneffekte (Browser + Node).
  * Indikatoren und 5m/15m-Aggregation (nur abgeschlossene Fenster).
  * Regime: Aufwärtsimpuls, Abwärtsimpuls, Seitwärts, Volatilitätsausbruch, unklar.
  * Strategien A–E und 14 Faktoren.
  * Kosten- und Positionsrechnung.
  * Modell: logistische Regression je Richtung mit Platt-Kalibrierung.
  * Erwartungswert, Risk Engine, Exit-Engine, Fehleranalyse, Backtest und Kennzahlen.
* `server/micro-engine.js`: Betrieb auf dem Server.
  * Daten: eToro-1m-Kerzen, Live-Spread aus den eToro-Kursen, Binance-Order-Flow, Orderbuch.
  * Entscheidung je Kerzenschluss.
  * Positionsverwaltung alle 15 s.
  * Schatten-Lernen, Journal, Dashboard.
  * Steuerung: PAUSE, RESUME, STOP, EXIT, RESET.
  * `liveExecute()` wirft immer.
* `server/micro-research.js`: Validierung (alle 12 h auf dem Server), Ergebnis in `TOI_DATA/micro-research.json`. Der Startwert liegt in `research/micro-results.json`.

### Ersetzt und angepasst

* `server/bots.json`: Die beiden MEGAMIND-Einträge haben jetzt `engine: "micro"`.
* `server/worker.js`:
  * Bindet die Micro-Engine ein, mit eigenen 1m-Feeds.
  * Spiegelt die Micro-Trades auf das eToro-Demokonto.
  * Neue Endpunkte `/api/micro` und `/api/micro/<id>`.
* `server/research.js`: überspringt die Micro-Bots.

Die Gen-2-Order-Flow-Vorhersage (1h) läuft weiter als Vergleichsmodell und Chart-Ebene. Sie handelt nicht mehr. Der alte Bot-Zustand bleibt in `bot-megamind-*.json` erhalten.

### Oberfläche

* MEGAMIND-Panel, neuer Reiter „Micro-Scalper“ (Standard) mit den Bereichen KONTO, MARKT, SIGNAL, PERFORMANCE und LEARNING, dazu Trade-Journal und Protokoll.
* Bots-Seite: zwei Micro-Karten in USD mit Pause, Stop und Reset.

Andere Bots und Plattformen hat dieser Umbau nicht verändert, auch TOI nicht.

## 2. Ablauf je Kerzenschluss

1. Datenprüfung (frischer eToro-Kurs, Order Flow, Spread). Bei Datenausfall gibt es keine Einstiege. Offene Positionen werden notfalls geschlossen.
2. Das Regime wird aus 5m und 15m bestimmt.
3. Die erlaubten Strategien laufen: Momentum nur in Richtung des Impulses, Range nur seitwärts, Breakout nur bei Kompression oder Ausbruch, Sweep und Absorption immer.
4. Plan: Stop aus der Struktur (0,6–2,5 ATR), Größe aus 1 % Risiko inkl. Spread, Slippage und Stop-Slippage. Das Ziel ist 0,60 USD netto. Ist die nötige Bewegung größer als 1,25 × ATR × √Haltedauer, gibt es keinen Trade.
5. Modell LONG oder SHORT liefert eine kalibrierte Wahrscheinlichkeit. Erwartungswert = p × Ø Gewinn − (1 − p) × Ø Verlust, gemessen je Strategie.
6. Risk Engine, siehe Abschnitt 4.
7. Einstieg auf Papier zum aktuellen eToro-Kurs, gespiegelt auf das Demokonto.
8. Exit: Notfall → Stop zuerst → Ziel → Einstand (ab 60 % des Zielwegs) → Trailing (ab 80 %, sichert 50 % des besten Buchgewinns) → Invalidierung → Zeit-Exit (15–25 min). Der Stop wird nie weiter gesetzt.
9. Journal mit Regime, Strategie, Einstieg, Ausstieg, Spread, Kosten, Prognose, Ergebnis, MFE/MAE und Fehlerursache.
10. Lernen: Jedes Signal mit gültigem Plan wird im Schatten zu Ende simuliert, auch nicht gehandelte. Das Modell lernt aus diesen Ergebnissen. Regeln ändern sich nie wegen eines einzelnen Trades.

## 3. Daten

| Daten | Quelle | Stand |
|---|---|---|
| Kurs, Kerzen 1m | eToro (Instrument des Bots) | ✓ (je Abruf höchstens 1000 Kerzen; der Server speichert die Historie fortlaufend in `bars-MICRO-<Markt>-60.json`) |
| Spread | eToro-Kurse Bid/Ask, alle 60 s | ✓ gemessen: Gold 0,20–0,38 USD, EUR/USD 0,00001 |
| Order Flow (Delta, CVD, Volumen, Absorption) | Binance-Spot 1m mit Taker-Kaufvolumen: Gold = PAXG + XAUT, EUR/USD = EUR/USDT | ✓, aber **Stellvertreter**, kein eToro-Order-Flow |
| Orderbuch-Ungleichgewicht | Binance-Orderbuch des Stellvertreters (flow-engine) | nur live; in der Historie fehlt es, deshalb im Research stummgeschaltet |
| Volume Profile, Liquiditätszonen | flow-engine (Gen 2, 1h) | im Chart; im 1m-Modell nur indirekt (Sweep, Raum zur Gegenzone) |
| eToro-Orderbuch, eToro-Volumen | gibt es nicht | fehlt, wird nicht erfunden |
| Finanzierung über Nacht | — | 0: keine Einstiege 30 min vor der Tagespause, offene Positionen schließen vor der Pause |

Tokenisiertes Gold (PAXG, XAUT) ist nicht identisch mit dem eToro-Gold. Gemessen über 1000 gemeinsame 1m-Kerzen:

| Stellvertreter | Korrelation 1m | 5m | 15m | Spanne | Docht |
|---|---|---|---|---|---|
| XAUT | 0,88 | 0,97 | 0,98 | × 0,64 | × 0,21 |
| PAXG | 0,81 | | | | |
| EUR/USDT | 0,44 | 0,82 | 0,92 | | |

Die 1m-Pfade der Stellvertreter sind damit **nicht repräsentativ** für eToro. Ein Backtest auf ihnen kann eine Strategie weder freigeben noch endgültig ablehnen.

## 4. Risikoregeln (Risk Engine, vor jeder Order)

| Regel | Wert |
|---|---|
| Verlust am Stop inkl. Kosten | ≤ 1 % des Kontos |
| Hebel | ≤ 20× Gold, ≤ 30× EUR/USD |
| Positionen | eine je Bot, Trades nacheinander |
| Tagesverlust | ab 3 % Pause bis zum UTC-Tageswechsel |
| Verlustserie | 4 Verluste in Folge → 60 min Pause |
| Cooldown | 2 min nach jedem Verlust |
| Trades je Tag | höchstens 60 |
| Kill-Switch | ab 10 % Drawdown vom Höchststand; Neustart nur per RESET |
| Spread | > 3 × normal → kein Einstieg |
| Datenausfall | kein Kurs seit > 150 s → Notfall-Exit |

* Erwartungswert ≤ 0,02 USD → NO TRADE.
* Strategien mit Status REJECTED handeln nicht. Sie laufen nur im Schatten weiter.
* Korrelation Gold ↔ EUR/USD: Hat der andere Bot eine Position in derselben USD-Richtung offen, halbiert sich das Risiko. Long Gold und Long EUR/USD sind beide „Short USD“.
* Kein Martingale. Die Größe sinkt nach Verlusten, weil sie am aktuellen Konto hängt, und steigt nie nach einem Verlust.

## 5. Validierung (Research, 45 Tage 1m, Stand 2026-12-17)

**Methode:**
* Teilung In-Sample / Out-of-Sample 50/50. Ziel und Stop-Modell je Strategie werden nur auf In-Sample gewählt.
* Gemeldet wird Out-of-Sample.
* Stresstests: Kosten × 1,5, Kosten × 2, eine Kerze Verzögerung, je Regime, Bootstrap P(E ≤ 0), beide Hälften.
* Kontosimulation sequentiell mit dem Modell (prequential: lernt nur aus abgeschlossenen Signalen).
* Kosten Gold: Spread 0,25 + 2 × 0,05 Slippage, Stop-Slippage 0,10 USD.

**Bedingungen für QUALIFIED:**
* ≥ 100 Trades Out-of-Sample
* E > 0, auch bei Kosten × 1,5
* beide Hälften positiv
* P(E ≤ 0) ≤ 0,10
* repräsentativer Datenpfad

Die Daten für Phase 10 kamen aus einem lokalen Lauf. Der XAUUSDT-Future ist im Sandbox-Netz nicht erreichbar, auf dem Server wird er mitgeprüft.

### Gold (Pfad XAUT, Order Flow PAXG + XAUT), Out-of-Sample

| Strategie | Ziel / Stop | n | Treffer | E netto | PF | Kosten × 1,5 | Status |
|---|---|---|---|---|---|---|---|
| A Momentum | 0,40 / Struktur | 41 | 49 % | +0,033 | 1,25 | −0,005 | PAPER-TEST |
| B Sweep | 1,00 / Struktur | 262 | 19 % | −0,078 | 0,63 | −0,096 | PAPER-TEST (auf dem Stellvertreter: abgelehnt) |
| C Absorption | 0,80 / Struktur | 169 | 35 % | −0,060 | 0,77 | −0,070 | PAPER-TEST (auf dem Stellvertreter: abgelehnt) |
| D Breakout | 1,00 / 1 ATR | 245 | 28 % | −0,001 | 1,00 | +0,010 | PAPER-TEST |
| E Range | 1,00 / 1 ATR | 340 | 20 % | −0,042 | 0,77 | −0,039 | PAPER-TEST (auf dem Stellvertreter: abgelehnt) |

Konto Gold:

| Variante | Trades | E netto | Summe | PF |
|---|---|---|---|---|
| nur Regeln | 169 | −0,067 | −11,29 USD | |
| mit Modell | 139 | −0,048 | −6,71 USD | 0,78 |

* Mit Modell lag der Max-Drawdown bei 29 %; der Kill-Switch hätte live gestoppt.
* Kalibrierung: vorhergesagt p ≈ 0,34, tatsächlich 0,24 Treffer. Das Modell war zu optimistisch, Brier 0,19.

### EUR/USD (Pfad EUR/USDT), Out-of-Sample

| Strategie | n | E netto | PF | Kosten × 1,5 | Status |
|---|---|---|---|---|---|
| A Momentum | 11 | +0,042 | 1,29 | −0,086 | PAPER-TEST |
| B Sweep | 46 | −0,082 | 0,63 | −0,159 | PAPER-TEST (auf dem Stellvertreter: abgelehnt) |
| C Absorption | 57 | −0,132 | 0,52 | −0,198 | PAPER-TEST (auf dem Stellvertreter: abgelehnt) |
| D Breakout | 13 | +0,010 | 1,07 | −0,066 | PAPER-TEST |
| E Range | 43 | +0,114 | 1,65 | +0,061 | PAPER-TEST (bester Kandidat; P(E ≤ 0) 0,07; aber n < 100) |

Konto EUR/USD:

| Variante | Trades | E netto | Summe |
|---|---|---|---|
| nur Regeln | 112 | −0,085 | −9,48 USD |
| mit Modell | 75 | −0,014 | −1,07 USD |

Rechnung EUR/USD: 50 USD × 30 = 1500 USD Nominal, das sind 0,15 USD je Pip. Für 0,60 USD netto braucht es etwa 4–5 Pips, die mittlere eToro-1m-Spanne ist 0,7 Pip. Deshalb gibt es selten gültige Pläne.

### Gegenprobe auf echten eToro-1m-Kerzen (nur ≈ 16 h)

* Gold: 74 Signale, E +0,128 USD.
* EUR/USD: 9 Signale, E +0,128 USD.

Das widerspricht dem Stellvertreter-Ergebnis. Die Stichprobe ist aber viel zu klein, um daraus etwas zu folgern.

### Positiv, abgelehnt, offen

* **Noch positiv (nicht belegt):** Gold A Momentum, Gold D Breakout (≈ 0), EUR/USD E Range, EUR/USD A und D (n sehr klein).
* **Auf Stellvertreter-Daten negativ:** Sweep (B) und Absorption (C) auf beiden Märkten, Range (E) auf Gold. Wegen der nicht repräsentativen 1m-Pfade ist die Ablehnung ausgesetzt. Sie bleiben PAPER-TEST, bis genug eToro-1m-Historie da ist.
* **Häufigste Fehler im Research:**
  * Marktregime falsch eingeschätzt / Gegenbewegung.
  * Liquidity Sweep falsch gelesen (Level nicht gehalten).
  * Spread und Kosten fressen den Vorteil auf.
* **Vom Modell stummgeschaltet:**
  * „Marktstruktur EMA 9/21“ bei Gold (korreliert −0,87 mit „Abstand Gegenzone“).
  * „Orderbuch“ (in der Historie keine Daten).

## 6. Betrieb: was live möglich ist und was noch fehlt

**Live möglich:**
* Paper-Handel auf eToro-Kursen mit Live-Spread.
* Spiegel auf das eToro-**Demo**konto (virtuelles Geld).
* Dashboard und Journal.
* Schatten-Lernen.
* Validierung alle 12 h.

**Gesperrt: LIVE mit Echtgeld.**
* Es gibt keinen Echtgeld-Pfad, `liveExecute()` wirft immer.
* Eine Freigabe bräuchte eine ausdrückliche Entscheidung und eine QUALIFIED-Strategie auf eToro-Daten (≥ 100 Out-of-Sample-Trades, robust bei Kosten × 1,5, P(E ≤ 0) ≤ 0,10).

**Braucht noch Validierung:**
* Alle Strategien.
* Das Research wechselt automatisch auf eToro-Kerzen, sobald der Server ≥ 4320 eToro-1m-Kerzen (3 Handelstage) gesammelt hat.
* Ab dann gilt Ablehnen und Qualifizieren wieder ohne Vorbehalt.

**Risiken:**
* Kleine Ziele (0,60 USD) gegen Spread (Gold ≈ 0,25–0,38 USD je Unze). Kosten sind der größte Einzelfaktor.
* Die Demo-Ausführung weicht ab: Gold ≈ 0,3 USD ungünstiger als der Paper-Einstieg, inklusive Verzögerung.
* Der Order Flow kommt vom Stellvertreter. Das Orderbuch fehlt in der Historie.
* Mindestgröße: Eine Margin unter 10 USD ergibt keinen Plan.
* Kein Ergebnis hier ist ein Gewinnversprechen. Scores und Wahrscheinlichkeiten sind Modellwerte, keine Gewinnwahrscheinlichkeiten.

## 7. Steuerung und API

* `GET /api/micro`: Dashboard beider Bots (Konto, Markt, Signal, Performance, Learning).
* `GET /api/micro/<id>`: Dazu Journal, Trades, Schatten-Ergebnisse und archivierte Läufe.
* `POST /api/control {bot, cmd}` mit Token. Befehle:
  * PAUSE: keine neuen Einstiege.
  * RESUME / START.
  * STOP: schließt die Position und hält an.
  * EXIT: schließt nur die Position.
  * RESET: neues 50-USD-Konto, der alte Lauf wird archiviert.
* Research von Hand: `node server/micro-research.js <out.json> <TOI_DATA>`.
