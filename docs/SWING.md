# MEGAMIND Multi-Markt – Daytrading und Swingtrading auf Forex und Rohstoffen

Stand 4.25.0 (19.12.2026). Zwei neue MEGAMIND-Bots auf dem Server, je 1.000 USD Paper-Konto, Spiegel auf das eToro-Demokonto (virtuelles Geld). **Echtgeld bleibt gesperrt. Keine Strategie ist gewinnsicher** – eine bestandene Prüfung ist nur ein Beleg auf vergangenen Daten.

| Bot | Zeiteinheit | Haltedauer |
|---|---|---|
| MEGAMIND Daytrader · Forex & Rohstoffe 1h (`megamind-day`) | 1h | innerhalb des Tages, keine Einstiege nach 18:59 UTC, flat ab 20 UTC |
| MEGAMIND Swingtrader · Forex & Rohstoffe 4h/1D (`megamind-swing`) | 4h und 1D | Tage bis Wochen, auch über Nacht und Wochenende |

## Märkte (15, alle direkt von eToro)

Forex: EUR/USD, GBP/USD, USD/JPY, AUD/USD, USD/CAD, USD/CHF, NZD/USD, EUR/GBP, EUR/JPY, GBP/JPY.
Rohstoffe: Gold, Silber, Öl (WTI), Erdgas, Platin.

Brent, Kupfer und Palladium waren geplant, die eToro-Instrumentsuche fand sie unter den getesteten Symbolen aber nicht (ein Treffer „HG“ war kein Kupfer) – sie sind deshalb nicht enthalten.

## Daten und Kosten

* Kerzen: eToro-API je Instrument (höchstens 1000 je Abruf). Der Server sammelt ab jetzt jede Kerze (`TOI_DATA/bars-SW-<Markt>-<tf>.json`), die Historie wächst.
  Heute verfügbar: 1D ≈ 3,7 Jahre, 4h ≈ 6 Monate, **1h nur ≈ 6 Wochen** – für Daytrading ist die Stichprobe noch klein.
* Kurse für Stop/Ziel zwischen den Kerzen: eToro Geld/Brief aller Märkte in einem Abruf alle 30 s. Daraus wird der Spread gemessen (Median, `TOI_DATA/swing-spreads.json`); ab 30 Messungen ersetzt er die Annahme.
* Kosten im Test: Spread + 25 % Slippage je Seite, Stop-Ausführung + 50 % Spread. Swing zusätzlich **Übernachtfinanzierung: Annahme 6 % p. a. auf den Nominalwert, für Long und Short** (Rollover 21 UTC, freitags ×3). Das ist eine vorsichtige Annahme, keine gemessene eToro-Gebühr; die Prüfung zeigt zusätzlich das Ergebnis ohne Finanzierung.

## Strategien (klassisch, wenige Parameter)

| Strategie | Familie | Horizont |
|---|---|---|
| Donchian-Trend (Ausbruch über n-Hoch in Richtung EMA200, Chandelier-Trailing) | Trend | Day + Swing |
| Trend-Pullback (RSI(3)-Rücksetzer im EMA50/200-Trend) | Trend | Day + Swing |
| Zeitreihen-Momentum (Vorzeichenwechsel der n-Kerzen-Rendite) | Trend | Swing |
| RSI(2)-Reversion (Connors, SMA200-Filter, Ausstieg über SMA5) | Mean Reversion | Day + Swing |
| Fehlausbruch / Turtle Soup | Mean Reversion | Day + Swing |
| Volatilitäts-Ausbruch nach Bollinger-Squeeze | Ausbruch | Day + Swing |
| London-Ausbruch der Asien-Spanne | Ausbruch | nur Day (1h) |

## Prüfung (`server/swing-research.js`, alle 12 h)

Je Horizont × Zeiteinheit × Markt × Strategie:
1. Verankerter Walk-Forward: die ersten 40 % nur zum Lernen, dann 4 Out-of-Sample-Abschnitte. Vor jedem Abschnitt werden die Parameter **nur aus den Trades davor** gewählt (höchste untere Schranke E − sd/√n).
2. OOS bei Kosten ×1 und ×2, Bootstrap P(E ≤ 0), Anteil positiver Abschnitte.
3. Gegenprobe über alle Märkte derselben Klasse (Forex bzw. Rohstoffe) – schützt vor Rosinenpicken aus 270 Kombinationen.

| Status | Bedingung | Handel |
|---|---|---|
| APPROVED | ≥ 25 OOS-Trades (1D: 20), Ø ≥ 0,05 R, ×2 Kosten > 0, Bootstrap ≤ 0,10, ≥ 60 % Abschnitte positiv, Klasse positiv | 1 % Risiko |
| PAPER-TEST | ≥ 10 OOS-Trades, Ø > 0, ×2 Kosten > −0,05 R, Klasse positiv | 0,5 % Risiko |
| REJECTED | sonst | handelt nicht, Signale werden nur protokolliert |

## Risiko (unabhängig von der Strategie, `TOISwing.riskCheck`)

1 % Risiko je Trade inkl. Kosten (Paper-Test 0,5 %), Marge ≤ 30 % des Kontos, eToro-Höchsthebel (Forex-Majors 30, AUD/NZD 20, Gold 20, übrige Rohstoffe 10), höchstens 6 Positionen, offenes Risiko ≤ 4 %, je Rohstoffgruppe (Edelmetalle, Energie) ≤ 2, höchstens 3 Positionen in dieselbe USD-Richtung, ein Markt nur einmal, Tagesverlust 3 %, Pause 12 h nach 4 Verlusten in Folge, Notbremse bei 10 % Drawdown (nur RESET hebt sie auf), Spread > 3× Median → kein Einstieg, kein frischer Kurs → kein Einstieg. Stops werden nur enger gezogen, nie weiter.

## Erstes Ergebnis (lokaler Lauf auf eToro-Kerzen, 19.12.2026, Spread-Annahmen)

**Keine Strategie ist freigegeben (0 APPROVED), 12 PAPER-TEST, 258 REJECTED.** Ø Ergebnis je Trade out-of-sample, alle Märkte der Klasse zusammen:

| | Trend | Pullback | Momentum | RSI(2) | Turtle Soup | Squeeze | London |
|---|---|---|---|---|---|---|---|
| 1h Forex | −0,06 R | −0,28 | – | −0,12 | −0,40 | −0,29 | −0,13 |
| 1h Rohstoffe | −0,15 | −0,33 | – | −0,11 | −0,42 | −0,30 | −0,20 |
| 4h Forex | +0,01 | +0,01 | −0,09 | −0,04 | −0,36 | −0,39 | – |
| 4h Rohstoffe | +0,10 | −0,09 | +0,15 | −0,06 | −0,19 | +0,27 | – |
| 1D Forex | −0,65 | −0,17 | −0,27 | −0,03 | −0,22 | −0,56 | – |
| 1D Rohstoffe | **+0,32** (56 Trades) | −0,31 | +0,25 | +0,01 | −0,13 | −0,10 | – |

* **Daytrading (1h):** auf 6 Wochen Daten ist keine Strategie nach Kosten positiv. Der Daytrader handelt deshalb vorerst **nicht** – er sammelt Daten und prüft alle 12 h neu.
* **Swingtrading:** Trendfolge auf Rohstoffen ist der einzige Bereich mit positivem Ergebnis (1D +0,32 R, Bootstrap P(E ≤ 0) 0,13 – noch kein belastbarer Beleg). PAPER-TEST (0,5 % Risiko) u. a. Silber und Platin Trend 1D, Öl Momentum 4h, EUR/USD und EUR/JPY Pullback 4h.
* **Finanzierung entscheidet:** Ohne Übernachtkosten wäre Trend 4h über alle Märkte +27 R statt +6 R, Trend 1D −6 R statt −54 R. Die tatsächlichen eToro-Gebühren je Instrument sollten geprüft werden; ist die Annahme zu streng, wird die Prüfung mit dem echten Satz besser.

Die Server-Läufe ersetzen diese Zahlen (Endpunkt `GET /api/swing-research`, Dashboard MEGAMIND → Multi-Markt).

## API

* `GET /api/swing` – beide Bots: Konto, Positionen, Entscheidungen, NO-TRADE-Gründe, Prüfung, Märkte und Spreads
* `GET /api/swing/<id>` – Journal und Trades
* `GET /api/swing-research` – vollständiges Prüfungsergebnis
* `GET /api/swing/symbols` – aufgelöste eToro-Instrumente
* Steuerung über `POST /api/control` (Token): START, PAUSE, RESUME, STOP, EXIT (alle Positionen schließen), RESET
