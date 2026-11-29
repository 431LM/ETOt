# Repainting, Lookahead und Bestätigung

**Begriffe**
* *Repainting*: Ein auf dem Chart gezeigter historischer Wert/Marker unterscheidet sich von dem, was in Echtzeit zu diesem Zeitpunkt sichtbar war.
* *Intrabar-Änderung*: Ein Wert der **laufenden** Kerze ändert sich mit jedem Tick, bis die Kerze schließt. Das ist kein Repainting im engeren Sinn, kann aber zu Signalen führen, die erscheinen und wieder verschwinden.
* *Lookahead*: Verwendung von Daten, die zum Berechnungszeitpunkt noch nicht existierten.

## Matrix aller Komponenten

| Komponente | Ändert sich während der laufenden Kerze? | Ändert sich nach Kerzenschluss? | Anmerkung |
|---|---|---|---|
| EMA 9/20/50/200, RSI, MACD, ATR | **ja** | nein | Standardverhalten jedes Indikators auf `close` |
| VWAP, relatives Volumen | **ja** | nein | Tick-Volumen ändert sich laufend |
| Swing High / Low | nein | nein | erst nach R Bars bestätigt **und** nur auf geschlossener Kerze ausgewertet. Marker wird *nachträglich* an der Pivot-Kerze gezeichnet (offset −R) – das ist eine dokumentierte Verzögerung, keine Vorschau |
| HH/HL/LH/LL-Labels | nein | nein | wie Swings |
| Struktur-Zustand, BOS | nein | nein | nur bei `barstate.isconfirmed` aktualisiert |
| S/R-Zonen (Anlage, Merge, Bruch, Flip) | nein | nein | nur bei `barstate.isconfirmed`; Boxen werden auf der letzten Bar neu gezeichnet (nur Darstellung) |
| „Nächste Zone“, „Raum bis Gegenzone“ | **ja** | nein | Abstand zum aktuellen `close` |
| HTF-Trend | nein | nein | `request.security(…, f()[1], lookahead_on)`: liefert ausschließlich die zuletzt **abgeschlossene** HTF-Kerze – historisch und in Echtzeit identisch |
| Score Long/Short | **ja** | nein | Funktion der obigen Werte |
| BUY/SELL – Modus „Bestätigt“ (Standard) | **nein** | nein | Signal erst bei `barstate.isconfirmed`; ein gesetzter Marker verschwindet nie |
| BUY/SELL – Modus „Live“ | **ja (repaintet)** | nein | kann intrabar erscheinen und wieder verschwinden; Alert feuert `once_per_bar` |
| Dashboard „Signal“ | **ja** | – | zeigt auf laufender Kerze „(vorläufig)“ |
| Entry/SL/TP-Linien | nein (Modus „Bestätigt“) | nein | werden nur bei einem Signal gesetzt |
| Szenario-Projektion | Standard: **nein** | wird bei jeder neuen Kerze neu berechnet | Option „Nur von bestätigter Kerze projizieren“ (Standard an): Start an der letzten geschlossenen Kerze. Die Projektion ist per Definition ein Blick nach vorn und wird mit jeder Kerze neu gezeichnet – sie ist **keine** historische Aussage |
| Signal-Statistik | nein | nein | nur auf geschlossenen Kerzen, Auswertung ab der Folgebar |

## Warum `lookahead_on` im HTF-Filter kein Lookahead-Bias ist

```pine
request.security(syminfo.tickerid, htfTf, f_htfDir(iHtfFast, iHtfSlow)[1], lookahead = barmerge.lookahead_on)
```

Durch `[1]` wird der Wert der **vorherigen**, bereits abgeschlossenen HTF-Kerze angefordert. `lookahead_on` sorgt nur dafür, dass dieser Wert ab der ersten LTF-Kerze der neuen HTF-Periode verfügbar ist – exakt so, wie es auch in Echtzeit wäre. Ohne `[1]` wäre `lookahead_on` ein echter Lookahead-Bias; der Linter (`E003`) verbietet diese Kombination. Dies ist das von TradingView dokumentierte Idiom für nicht-repaintende HTF-Daten.

## Bekannte verbleibende Effekte

1. **Historische vs. Echtzeit-Datenbasis:** Historische Kerzen kennen nur OHLC; in Echtzeit sieht das Skript jeden Tick. Im Modus „Bestätigt“ wird nur der Schlusszustand ausgewertet, daher sind beide Fälle konsistent. Im Modus „Live“ nicht.
2. **Daten-Nachlieferungen des Anbieters** (korrigierte Kerzen, nachträglich ergänztes Volumen) können historische Werte ändern – außerhalb der Kontrolle des Skripts.
3. **Neuladen des Charts** ändert den Berechnungsbeginn (verfügbare Historie). Zustände mit Gedächtnis (Zonen, Struktur, Statistik) können sich dadurch am Anfang der Historie unterscheiden; nach dem Warm-up konvergieren sie.
4. **Label-Limit (500):** sehr alte HH/HL- und Signal-Labels werden von TradingView automatisch entfernt. Das ist ein Darstellungs-, kein Logikeffekt.
