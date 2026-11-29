# Architektur

## Warum eine einzige `.pine`-Datei?

Pine Script kennt keine Includes. Modularisierung über `library()` würde verlangen, dass jede Bibliothek separat **öffentlich auf TradingView veröffentlicht** und per `import user/lib/version` eingebunden wird – eine externe Abhängigkeit, die der Anforderung „keine unnötigen externen Abhängigkeiten“ widerspricht und die Installation verkompliziert. Deshalb ist TOI **eine Datei mit 16 klar getrennten Modulen**, benutzerdefinierten Typen (`type Zone`, `type Trade`, `type Stats`) und reinen Funktionen (`f_*`).

## Verzeichnisstruktur

```
ETOt/
├── src/TOI.pine              ← der Indikator (in TradingView einfügen)
├── tools/pine_lint.py        ← statischer Prüfer für Projektregeln (kein Compiler)
├── tests/toi_model.py        ← Python-Referenzmodell der Signal-Logik
├── tests/test_toi_model.py   ← 29 Unit-Tests (Kausalität, Symmetrie, Regeln, Lint)
├── run_tests.sh              ← Lint + Tests in einem Aufruf
├── README.md  SPEC.md  CHANGELOG.md
└── docs/ARCHITECTURE.md  INSTALLATION.md  REPAINTING.md  TESTING.md
```

## Datenfluss pro Bar

```
 OHLCV ─┬─► M3 Kernindikatoren (EMA, RSI, MACD, ATR, Regression)
        ├─► M4 Volumen-Validität ─► VWAP / RelVol (oder „n. v.“)
        ├─► M5 Pivots (bestätigt) ─► Swing-Zustand ─► Struktur (HH/HL, BOS)
        │                         └─► M6 S/R-Zonen (add/merge/break/flip) ─► nächste Zonen
        └─► M7 HTF-Richtung (abgeschlossene HTF-Kerze)
                          │
                          ▼
              M8 Score-Engine  ──►  Score Long / Short + Begründung
                          │
              M9 Trigger + Filter + Cooldown ──► BUY / SELL / WAIT
                          │
        ┌─────────────────┼─────────────────────────────┐
        ▼                 ▼                             ▼
  M10 Risiko-Level   M11 Statistik (Folgebars)     M15 Alerts
        │
        ▼
  M12 Visualisierung · M13 Projektion · M14 Dashboard  (nur Darstellung)
```

## Module in `src/TOI.pine`

| Modul | Inhalt | Zustand | Bestätigungs-Gate |
|---|---|---|---|
| 0 | Konstanten, Typen `Zone`, `Trade`, `Stats` | – | – |
| 1 | 90 Inputs in 12 Gruppen | – | – |
| 2 | Kontext: Symbol/TF-Validierung, Auto-Profil, Modus, Session | – | – |
| 3 | EMA 9/20/50/200, RSI, MACD, ATR + ATR-Regime, Regressionssteigung | Serien | – |
| 4 | Volumen-Validität, RelVol, VWAP | Serien | – |
| 5 | Pivots, Swing-Speicher, Struktur, BOS, HH/HL-Labels | `var` | `barstate.isconfirmed` |
| 6 | S/R-Zonen: `f_addZone`, `f_breakZones`, `f_nearestRes/Sup` | `var array<Zone>` | `barstate.isconfirmed` |
| 7 | HTF-Richtung via `request.security(expr[1], lookahead_on)` | – | HTF-Kerzenschluss |
| 8 | `f_score(dir)` → [Score, Begründung] | – | – |
| 9 | Trigger, Filter, Cooldown, Signale, Zustandsbegründung | `var int` | Modus „Bestätigt“ |
| 10 | `f_levels(dir)` → Entry/SL/TP1/TP2 | – | – |
| 11 | Vorwärtsstatistik TP1 vs. SL | `var array<Trade>`, `var Stats` | `barstate.isconfirmed` |
| 12 | Plots, Marker, Signal-Labels, Level-Linien, Zonen-Boxen | Zeichnungen | – |
| 13 | Szenario-Projektion (Polylines + Gewichts-Labels) | Zeichnungen | optional letzte bestätigte Kerze |
| 14 | Dashboard (Tabelle) | – | nur `barstate.islast` |
| 15 | `alertcondition` + `alert()` | – | Modus-abhängige Frequenz |

## Designentscheidungen

* **Score statt Regelkaskade:** jede Teilbedingung ist sichtbar (Tooltip), gewichtbar und abschaltbar (Gewicht 0). Fehlende Daten verzerren den Score nicht, weil sie aus der Normierung fallen.
* **Trigger getrennt vom Score:** der Score beschreibt das *Umfeld*, der Trigger den *Zeitpunkt*. Ohne Trigger bleibt der Zustand WAIT („Long-Bias, kein Trigger“).
* **Zonen als Daten, Boxen als Darstellung:** Zonen leben als `array<Zone>`; Boxen werden auf der letzten Bar komplett neu gezeichnet. So gibt es keine veralteten Box-Referenzen nach Echtzeit-Rollbacks und kein Box-Limit-Problem.
* **Auto-Profil:** auf 1m längere Swings (8/4) und längerer Cooldown (10) gegen Rauschen; auf 5m 5/3 und 4. Andere TFs → manuelle Werte.
* **Referenzmodell:** `tests/toi_model.py` bildet Modul 3–11 + 13 nach. Änderungen an der Pine-Logik müssen dort gespiegelt werden; `test_pine_mirrors_key_logic` prüft die wichtigsten Kernausdrücke grob auf Übereinstimmung.
