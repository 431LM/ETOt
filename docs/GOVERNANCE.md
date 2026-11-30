# TOI – Strategie-Governance (3.0)

Dieses Dokument legt fest, **wie eine Strategie in TOI Signale erzeugen darf**. Die Kriterien wurden **vor** dem ersten Lab-Lauf festgelegt (`web/js/lab.js`, `GATE`) und werden nicht nachträglich an Ergebnisse angepasst. Eine Änderung der Kriterien ist eine neue Version dieses Dokuments und gilt nur für künftige Läufe; alle Läufe bleiben im Trial-Log.

> Scores sind keine Gewinnwahrscheinlichkeiten. Keine Strategie in TOI ist „gewinnsicher“. PAPER_TEST und PROVISIONAL sind **keine** Echtgeldfreigabe – TOI führt keine echten Orders aus.

## 1 Lebenszyklus

```
RESEARCH → RECONSTRUCTED → BACKTESTED → ROBUSTNESS_TEST → PAPER_TEST → PROVISIONAL
                                     ↘ REJECTED      ↘ REJECTED      ↘ SUSPENDED / REJECTED
```

| Stufe | Bedeutung | Wer/was setzt sie |
|---|---|---|
| RESEARCH | Idee aus dem Katalog (`research/catalog.json`), Quelle und Evidenzklasse dokumentiert | Katalog |
| RECONSTRUCTED | Regeln messbar und eindeutig in `web/js/lab.js` umgesetzt | `bot/lab-run.js` |
| BACKTESTED | Backtest auf echten, zwischengespeicherten Daten mit Kosten | `bot/lab-run.js` |
| ROBUSTNESS_TEST | OOS, Walk-Forward, Monte-Carlo, Kostenstress, PBO, DSR berechnet | `bot/lab-run.js` |
| PAPER_TEST | alle Gate-Kriterien bestanden → Vorwärtstest im 24/7-Runner, Signale im Radar handelbar (Paper) | `bot/lab-run.js` |
| PROVISIONAL | Paper-Test über Mindestdauer bestanden (Kriterien §4) | noch nicht automatisiert – manuelle Entscheidung mit Begründung |
| REJECTED | Gate verfehlt; Grund protokolliert | `bot/lab-run.js` |
| SUSPENDED | Vorwärtstest weicht deutlich ab (Drift) | geplant (Phase 10) |

* `transition()` wirft einen Fehler, wenn eine Stufe übersprungen würde. Jeder Wechsel steht mit Grund und Zeit in `strategies/registry.json` (`history`).
* Der Status gilt **je Einsatz** (Strategie × Markt × Timeframe). Eine Strategie, die auf Gold 4h besteht, ist auf Gold 1h nicht freigegeben.
* Ein abgelehnter Einsatz wird bei einem neuen Lab-Lauf erneut geprüft (REJECTED → RECONSTRUCTED → …); auch das ist protokolliert und zählt im Trial-Log als weiterer Versuch (geht in DSR ein).

## 2 Gate (vorab festgelegt)

| Kriterium | Schwelle | Begründung |
|---|---|---|
| OOS-Trades | ≥ 30 | darunter ist der Mittelwert kaum belastbar |
| Walk-Forward-Trades | ≥ 30 | dito |
| OOS-Erwartungswert | > 0 R nach Basiskosten | Mindestanforderung |
| OOS bei doppelten Kosten | > 0 R | eToro-Spread schwankt, Slippage unbekannt |
| Walk-Forward-Erwartungswert | > 0 R | Parameter nur auf früheren Daten gewählt |
| positive WF-Folds | ≥ 60 % (3 von 5) | Edge nicht nur in einer Phase |
| Bootstrap P(E ≤ 0) | < 10 % | Stichprobenunsicherheit |
| PBO (CSCV, 8 Blöcke) | < 50 % | Überanpassung bei der Parameterwahl |
| Deflated Sharpe | ≥ 0,8 | berücksichtigt alle getesteten Varianten (Trial-Log) |

Datenaufteilung: erste 70 % In-Sample (Parameterwahl), letzte 30 % Out-of-Sample (nie zur Wahl verwendet). Ausführung im Backtest: Signal auf geschlossener Kerze, Einstieg zur **Eröffnung der nächsten Kerze**; Stop vor Ziel, wenn beide in derselben Kerze liegen.

## 3 Kostenmodelle (Annahmen)

| Markt | Annahme | Quelle der Annahme |
|---|---|---|
| Gold (PAXG/XAUT als Proxy) | Spread 0,45 USD/oz + 0,10 USD Slippage je Seite | eToro-ähnlicher Gold-Spread; nicht vom Anbieter bestätigt |
| BTC | 1 % Gebühr je Seite + 0,02 % Slippage | eToro-Krypto-Gebühr |

Tokenisiertes Gold (PAXG/XAUT) ist **nicht identisch** mit Spot-Gold oder dem eToro-Instrument „Gold (non expiry)“. Abweichungen in Kurs, Handelszeiten und Wochenenden sind möglich; die Ergebnisse gelten für die Token-Daten.

## 4 PAPER_TEST → PROVISIONAL (Kriterien für später)

Frühestens nach **30 abgeschlossenen Vorwärts-Trades** und mindestens 3 Monaten:
* Vorwärts-Erwartungswert > 0 R und innerhalb des 5–95-%-Bootstrap-Bands des Backtests,
* Max. Drawdown ≤ p95-Drawdown des Bootstraps,
* keine Ausführungsabweichung > 0,25 R im Mittel (Signalpreis vs. Fill).

Wird ein Kriterium deutlich verfehlt → SUSPENDED mit Begründung.

## 5 Selector-Regeln

Ein Radar-Eintrag ist nur dann ein Paper-Kandidat, wenn **alle** gelten:
1. Einsatz (Strategie × Markt × TF) steht auf PAPER_TEST oder PROVISIONAL,
2. Datenstatus LIVE (oder DELAYED ab 5-Minuten-Kerzen), Markt offen,
3. frisches Signal (TRIGGERED) – eine bereits laufende Position (ACTIVE) ist **kein** neuer Einstieg,
4. die Risk-Engine akzeptiert den Vorschlag (`web/js/risk.js`).

Sonst zeigt die Übersicht **KEIN TRADE** mit den Gründen. Nicht validierte Strategien (z. B. TOI-Core) bleiben sichtbar, aber BLOCKED.

## 6 Ergebnisse des ersten Laufs (2026-11-30) – mit Vorbehalten

Vollständige Zahlen: `research/results.json`, App → Strategien. 26 Kombinationen getestet, **eine** bestanden:

**Turtle/Donchian · Gold 4h → PAPER_TEST**: OOS 81 Trades, E +0,43 R, PF 2,06; WF 141 Trades, E +0,24 R, 5/5 Folds; ×2 Kosten +0,42 R; P(E≤0) 0,03; PBO 0,14; DSR 0,85.

Bekannte Schwächen (bewusst **nicht** zum nachträglichen Ablehnen benutzt, weil das Gate vorab feststand – aber zu beobachten):
* **Regimeabhängigkeit:** der OOS-Edge stammt fast vollständig aus Long-Trades (40 Trades, +0,96 R) im Gold-Aufwärtstrend 2025/26; Shorts −0,08 R. In-Sample war E nur +0,03 R. Ein Trendbruch kann den Edge beseitigen.
* Regime-Aufteilung OOS: RANGE −0,07 R, TRENDING +0,56 R – erwartbar für ein Trendfolgesystem.
* DSR 0,85 knapp über der Schwelle.

**TOI-Core (eigene Logik)** besteht auf keinem Markt/TF: Gold 4h OOS +0,21 R, aber PBO 0,54 (Überanpassungsrisiko); Gold 1D nur 25 OOS-Trades. Alle BTC-Kombinationen scheitern an 1 % Gebühr je Seite.

## 7 MEGAMIND-Explorationsbuch (ab 3.1)

MEGAMIND (`docs/MEGAMIND.md`) führt ein **getrenntes, virtuelles Explorationskonto**. Dort werden auf Papier auch Strategien und Formationen gehandelt, die das Gate nicht bestanden haben. Der Zweck ist, Vorwärtsdaten zu sammeln und das Lernen sichtbar zu machen. Regeln:

* nur Paper, eigenes Konto (Browser), getrennt von den 24/7-Konten und der Registry;
* ausgeschlossen bleiben Strategien mit klar negativer Evidenz (n ≥ 30 und Bootstrap-P(E ≤ 0) ≥ 0,95) und falsche Timeframes;
* jede Position durchläuft die Risk Engine (Kill-Switch, Drawdown, Tagesverlust, Kosten, Stop);
* Ergebnisse des Explorationsbuchs ändern **keinen** Lebenszyklus-Status. Eine Freigabe bleibt allein Sache des Lab-Gates und der Paper-Test-Kriterien (§ 4);
* im Modus „nur validiert“ handelt MEGAMIND ausschließlich Einsätze im Status PAPER_TEST/PROVISIONAL.

## 8 Chart-Formationen (3.1)

18 Formationen wurden als Strategien geprüft: 126 Kombinationen, **0 bestanden** (`docs/PATTERNS.md` § 5). Alle stehen auf REJECTED.
