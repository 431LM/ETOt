# SPEC – Trading Overlay Intelligence (TOI) v1.0.0

Status: **Implementiert, statisch geprüft, Logik per Referenzmodell getestet – in TradingView noch nicht kompiliert/validiert** (siehe `docs/TESTING.md`).

## 1. Zweck und Abgrenzung

TOI ist ein **Analyse-Overlay** für TradingView (Pine Script v6), das auf dem Hauptchart

1. Trading-Setups erkennt und als **BUY / SELL / WAIT** bewertet,
2. die Bewertung nachvollziehbar begründet (Faktorliste, Scores),
3. Entry-/Stop-/Ziel-Level vorschlägt,
4. mögliche zukünftige Kursverläufe als **heuristische Szenarien** visualisiert.

TOI ist **kein Trading-Bot**: keine Orderausführung, keine Broker-Anbindung (auch nicht zu eToro), kein `strategy()`-Skript. Alle Ausgaben sind Entscheidungshilfen für manuelle Entscheidungen, keine Anlageberatung.

## 2. Zielmarkt

| Merkmal | V1 |
|---|---|
| Instrument | XAUUSD / Gold (Ticker enthält `XAUUSD` oder `GOLD`) |
| Timeframes (validiert) | 1 Minute, 5 Minuten |
| Andere Timeframes | lauffähig, aber als **„NICHT validiert“** gekennzeichnet (Dashboard + grauer Hintergrund) |
| Andere Symbole | lauffähig, aber als **„NICHT validiert“** gekennzeichnet |
| Plattform | TradingView, Pine Script v6, `overlay=true` |

„Validiert“ bedeutet hier: Die Parameter-Profile sind für diese Kombination ausgelegt. Es bedeutet **nicht**, dass eine Rentabilität nachgewiesen wurde.

## 3. Funktionale Anforderungen

### 3.1 Kernindikatoren
| ID | Komponente | Umsetzung |
|---|---|---|
| F-01 | EMA 9 / 20 / 50 / 200 | `ta.ema`, Längen und Farben als Input |
| F-02 | RSI | `ta.rsi`, Länge + Überkauft/Überverkauft als Input |
| F-03 | MACD | `ta.macd` (12/26/9 als Input), Histogramm-Seite und -Richtung |
| F-04 | ATR | `ta.atr`; zusätzlich ATR-Verhältnis zu `sma(ATR, 100)` als Volatilitätsregime |
| F-05 | VWAP | `ta.vwap(hlc3)` (Session-Anker von TradingView); **nur aktiv, wenn Volumendaten valide** |
| F-06 | Volumenanalyse | Validitätsprüfung (Anteil Bars mit Volumen > 0 im Fenster), relatives Volumen |
| F-07 | Swing Highs / Lows | `ta.pivothigh/low(L, R)`, nur bestätigte Pivots, nur auf geschlossenen Kerzen |
| F-08 | Trendstruktur | HH+HL → bullisch, LH+LL → bärisch, BOS (Close über/unter letztem Swing) setzt Zustand |
| F-09 | Dynamische S/R-Zonen | aus bestätigten Pivots, Breite = k·ATR, Zusammenführung bei Überlappung (Touch-Zähler), Bruch per Schlusskurs + Puffer, optional Rollentausch |
| F-10 | HTF-Trendfilter | `request.security` auf 15m (bei 1m) bzw. 60m (bei 5m), nur abgeschlossene HTF-Kerzen |

### 3.2 Signal-Engine
* **Score Long / Short (0–100)** aus 9 gewichteten Faktoren (alle Gewichte als Input):

  | Faktor | Default-Gewicht | Long erfüllt, wenn … (Short spiegelbildlich) |
  |---|---|---|
  | EMA-Stack | 20 | EMA9 > EMA20 > EMA50 (voll) bzw. nur EMA9 > EMA20 (halb) |
  | Preis vs. EMA 200 | 10 | Close > EMA200 |
  | Marktstruktur | 15 | structState = bullisch |
  | HTF-Trend | 10 | HTF: Close > EMA50 > EMA200 (nur wenn HTF aktiv) |
  | RSI-Regime | 10 | 50 < RSI < Überkauft |
  | MACD-Histogramm | 10 | > 0 (½) und steigend (½) |
  | VWAP | 10 | Close > VWAP (nur wenn Volumen valide) |
  | Volumen | 5 | RelVol ≥ Schwelle und bullische Kerze (nur wenn Volumen valide) |
  | Raum bis Gegenzone | 10 | Abstand zur nächsten Widerstandszone ≥ k·ATR (oder keine Zone) |

  Normierung: `Score = erreicht / verfügbar · 100`. Nicht verfügbare Faktoren (HTF aus, fehlendes Volumen) werden **aus der Normierung entfernt** statt als 0 gewertet.

* **Trigger** (mindestens einer nötig): Pullback-Reclaim der EMA20 (Berührung in den letzten N Bars + Schluss darüber + bullische Kerze), BOS, MACD-Kreuzung.
* **Filter**: Warm-up (≥ 200 Bars), Session (optional), ATR-Regime (min/max), Überdehnung (Abstand zur EMA20 > k·ATR blockiert).
* **BUY**, wenn Trigger ∧ Filter ∧ ScoreLong ≥ Schwelle (60) ∧ ScoreLong − ScoreShort ≥ Vorsprung (20) ∧ Cooldown abgelaufen. SELL spiegelbildlich; BUY hat bei Gleichstand Vorrang, nie beides in einer Bar.
* **WAIT** in allen anderen Fällen – mit Begründung im Dashboard („Score unter Schwelle“, „Long-Bias, kein Trigger“, …).

### 3.3 Risiko-Level
Stop hinter dem letzten bestätigten Gegen-Swing + Puffer (k·ATR); falls ungültig: ATR-Fallback. Stop-Abstand geklemmt auf [min, max]·ATR. TP1/TP2 als R-Vielfache. Linien + Labels für das jeweils letzte Signal.

### 3.4 Szenario-Projektion
Ab der letzten (Standard: **bestätigten**) Kerze über `N` Bars:
* **Basis**: gedämpfte lineare Regressionsdrift (`slope · damp^k`, Drift je Bar auf ±k·ATR begrenzt),
* **Bull / Bear**: Basis ± `ATR · Kegel · √k` (Random-Walk-Skalierung),
* optional an der nächsten S/R-Zone gebremst (Restbewegung jenseits der Zone · Faktor),
* Gewichte = Long-Score, Short-Score, neutrale Basis 50 – **heuristisch, keine Wahrscheinlichkeit**.

### 3.5 Dashboard, Statistik, Alerts
* Tabelle mit Kontext-Validierung, Signal/Begründung, Scores, allen Indikatorzuständen, nächster Zone, letztem Signal, Kerzenstatus und Modus.
* Chartinterne Vorwärtsstatistik: jedes Signal wird ab der Folgebar geprüft (TP1 vs. SL, Timeout nach N Bars). SL+TP1 in derselben Bar = Verlust (konservativ).
* `alertcondition` (BUY, SELL, beide) + optionale `alert()`-Detailmeldung (Entry/SL/TP).

## 4. Nicht-funktionale Anforderungen

| ID | Anforderung | Umsetzung |
|---|---|---|
| N-01 | Keine Zukunftsdaten | keine negativen History-Indizes, keine positiven Plot-Offsets (Linter E006/E007) |
| N-02 | Kein Lookahead-Bias | `lookahead_on` nur mit `[1]`-Verschiebung (Linter E003); Kausalitätstest im Referenzmodell |
| N-03 | Keine unbestätigten Pivots als bestätigt | Pivots erst nach R Bars **und** nur bei `barstate.isconfirmed` |
| N-04 | Repainting vermeiden / dokumentieren | Standardmodus „Bestätigt“; vollständige Matrix in `docs/REPAINTING.md` |
| N-05 | Alle wesentlichen Einstellungen als Input | 90 Inputs in 12 Gruppen |
| N-06 | Keine externen Abhängigkeiten | Einzeldatei, keine Libraries; Tests nur Python-Standardbibliothek |
| N-07 | TradingView-Limits | ≤ 500 Labels/Linien/Boxen, ≤ 100 Polylines, 12 Plot-Aufrufe |

## 5. Akzeptanzkriterien V1

| # | Kriterium | Status |
|---|---|---|
| A1 | Skript kompiliert fehlerfrei in TradingView (Pine v6) | **offen** – nur manuell prüfbar |
| A2 | Statischer Lint ohne Fehler/Warnungen | erfüllt (`tools/pine_lint.py`) |
| A3 | Referenzmodell: Kausalität, Pivot-Verzögerung, Symmetrie, Filter-Regeln | erfüllt (29 Tests) |
| A4 | Signale im Modus „Bestätigt“ verschwinden in Echtzeit nicht | **offen** – Bar-Replay/Live-Test nötig |
| A5 | Visuelle Prüfung auf XAUUSD 1m und 5m | **offen** – siehe Checkliste `docs/TESTING.md` |
| A6 | Aussagekraft der Signale auf echten Daten | **offen** – keine echten Marktdaten im Projekt |
