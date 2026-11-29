# Tests und Validierung

## Was automatisiert geprüft wird – und was nicht

| Ebene | Werkzeug | Prüft | Prüft **nicht** |
|---|---|---|---|
| Statisch | `tools/pine_lint.py` | `//@version=6`, `overlay=true`, kein `strategy()`, Klammerbalance, `lookahead_on` nur mit `[1]`, keine `[-n]`-Referenzen, keine positiven Plot-Offsets, kein `bool = na`, `request.*`/`plot*` nur global, `ta.*` nicht in bedingten Blöcken oder rechts von `and`/`or`, `f_*`-Funktionen deklariert und vor Verwendung definiert, Plot-Limit | Pine-Typsystem, Signaturen der Built-ins, Laufzeitfehler – **es ist kein Compiler** |
| Logik | `tests/toi_model.py` + `tests/test_toi_model.py` | Kausalität (kein Lookahead), Pivot-Bestätigungsverzögerung, Long/Short-Symmetrie, Score-Grenzen, Warm-up, Schwelle/Vorsprung/Cooldown, SL/TP-Geometrie, Statistik-Regel, Projektionseigenschaften, Verhalten ohne Volumen | Dass der Pine-Code exakt dasselbe tut wie das Modell (Nachbildung, nicht Transpilation) |
| Plattform | TradingView (manuell) | Kompilierung, Darstellung, Echtzeitverhalten | – |

## Ausführen

```bash
./run_tests.sh
# oder einzeln:
python3 tools/pine_lint.py src/TOI.pine
python3 -m unittest discover -s tests -v
```

## Tatsächliche Ergebnisse (Stand dieses Commits, Python 3.13)

```
pine_lint: 0 Fehler, 0 Warnungen  (90 Inputs, 12 Plot-Aufrufe, 739 Zeilen)
unittest : Ran 29 tests – OK
```

Zusätzliche Beobachtungen aus dem Referenzmodell (synthetische Daten, **keine echten Marktdaten**):
* Gespiegelte Preisreihe: 0 Abweichungen bei Scores und Signalen (Long ↔ Short exakt symmetrisch).
* Synthetischer Aufwärtstrend (1500 Bars): 28 BUY / 0 SELL; Abwärtstrend: 0 BUY / 29 SELL.
* Zufallsreihe mit Trend-Regimes (3000 Bars): 181 Signale, Statistik 104 W / 76 L / 1 Timeout.
  **Diese Zahl ist kein Performance-Nachweis.** Synthetische Daten haben keine Marktmikrostruktur, keine Spreads, keine News. Sie dient nur als Funktionsprüfung der Statistik-Logik.

## Bekannte Abweichungen Modell ↔ Pine
* `ta.pivothigh/low`: Tie-Handling bei gleich hohen Hochs ist im Modell „links strikt, rechts ≥“; TradingView kann abweichen.
* VWAP: Modell verankert am UTC-Kalendertag, TradingView an der Session des Symbols.
* HTF-Filter und Session-Filter sind im Modell nicht nachgebildet (inaktiv).
* `ta.ema`/`ta.rma`: Modell verwendet den SMA-Startwert laut Pine-Referenz; die ersten Werte können minimal abweichen.

## Manuelle Abnahme-Checkliste in TradingView (offen)

| # | Test | Erwartung | Ergebnis |
|---|---|---|---|
| T1 | Skript einfügen und speichern | keine Compiler-Fehler/Warnungen | ☐ |
| T2 | OANDA:XAUUSD, 1m | Dashboard „✓ validiert“, EMAs, VWAP, Zonen, Projektion sichtbar | ☐ |
| T3 | OANDA:XAUUSD, 5m | wie T2, HTF zeigt „(60)“ | ☐ |
| T4 | XAUUSD, 15m | „⚠ NICHT validiert“, grauer Hintergrund | ☐ |
| T5 | EURUSD, 1m | „⚠ NICHT validiert“ | ☐ |
| T6 | Quelle ohne Volumen (z. B. FX_IDC:XAUUSD) | „VWAP n. v.“, „Volumen: keine validen Daten“, Scores weiterhin 0–100 | ☐ |
| T7 | Bar-Replay 1m, 200 Kerzen abspielen, Screenshot; danach Chart neu laden | Signale im Modus „Bestätigt“ identisch an denselben Kerzen | ☐ |
| T8 | Live-Markt, Modus „Bestätigt“, 30 min beobachten | kein Signal verschwindet nach Erscheinen | ☐ |
| T9 | Swing-Marker | erscheinen erst R Bars nach dem Extrem | ☐ |
| T10 | Signal-Tooltip | Faktorliste, Entry/SL/TP plausibel, SL auf der richtigen Seite | ☐ |
| T11 | Alert „Beliebiger alert()-Aufruf“ | Detailmeldung mit Score/Entry/SL/TP | ☐ |
| T12 | Alle Anzeigen ausschalten | keine Laufzeitfehler | ☐ |
| T13 | Performance (Chart mit 20 000 1m-Bars) | kein „Script takes too long“-Fehler | ☐ |
