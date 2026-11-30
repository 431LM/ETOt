# MEGAMIND Pattern Intelligence (Formationen 1.0)

## 1 Quelle und Recherche-Status (ehrlich)

**Vorgegebene Referenz:** https://www.tradingview.com/chart/BTCUSD/SGUilTg3-TOP-20-TRADING-PATTERNS-cheat-sheet/

| Schritt | Ergebnis |
|---|---|
| Erreichbarkeit geprüft | Erster Abruf: DNS-Fehler – `www.tradingview.com` war im Netzwerk dieser Sitzung nicht freigegeben. |
| Netzwerkfreigabe | `www.tradingview.com` und `s3.tradingview.com` wurden der Umgebung hinzugefügt (mit Zustimmung). |
| Zweiter Abruf | Vom Berechtigungssystem der Sitzung **abgelehnt** (zweimal). Es wurde kein Umgehungsweg versucht. |
| Inhalt der Seite | **NICHT ausgewertet.** Titel, Liste, Bilder und Beschreibung der Seite sind unbekannt. |

**Daraus folgt:** Die implementierten Formationen sind **keine** Rekonstruktion des Cheat-Sheets. Sie folgen den Standardwerken
Edwards & Magee, „Technical Analysis of Stock Trends“, und Bulkowski, „Encyclopedia of Chart Patterns“, und sind in messbare Regeln übersetzt.
Ein Abgleich mit dem Cheat-Sheet steht aus. Er ist möglich, sobald die Seite abrufbar ist oder die Liste der 20 Formationen als Text vorliegt.
Bis dahin ist unklar, welche Formationen des Cheat-Sheets fehlen, zum Beispiel Rounding Bottom/Top, Broadening oder Diamond.

## 2 Erkennung (web/js/patterns.js)

* **Swingpunkte:** Ein Hoch oder Tief ist bestätigt, wenn k Kerzen links strikt niedriger bzw. höher sind und k Kerzen rechts nicht höher bzw. tiefer. Bekannt ist es erst auf der k-ten Kerze danach. Es entsteht eine abwechselnde Hoch-Tief-Folge (Zickzack).
* **Erkennung:** Eine Formation wird auf der Bestätigungskerze ihres letzten Swingpunkts erkannt (`detIdx`). Pro Swingpunkt und Familie (Umkehr oben, Umkehr unten, Flagge) gilt nur die spezifischste Formation (Triple vor Kopf-Schulter vor Double).
* **Toleranzen** in ATR(14) zum Erkennungszeitpunkt (Standard ±0,5 ATR).
* **Lebenszyklus:** FORMING → CONFIRMED (Schlusskurs jenseits der Ausbruchslinie) → TARGET_HIT, FAILED (Stop-Niveau; Stop zählt zuerst) oder TIMEOUT. Alternativ: FORMING → INVALIDATED (jenseits der Invalidierung vor dem Ausbruch) oder EXPIRED (kein Ausbruch innerhalb der Formationsbreite). Ein RETEST wird vermerkt.
* **Kein Repaint:** Punkte, Linien, Regeln, Höhe und Breite ändern sich nach der Erkennung nie. Ziel und Stop richtungsoffener Formationen (Symmetrisches Dreieck, Rechteck) und Ziele aus der Ausbruchslinie entstehen erst beim Ausbruch.

## 3 Implementierte Formationen (18)

| Formation | Richtung | Kernregeln (alle Pflicht, außer „informativ“) | Bestätigung | Ziel | Stop |
|---|---|---|---|---|---|
| Double Top / Bottom | ↓ / ↑ | 2 Extreme ±0,5 ATR · Zwischenbewegung ≥ 1,5 ATR · vorheriger Trend · Abstand ≥ 8 Kerzen · Volumen am 2. Extrem niedriger (informativ) | Schluss jenseits Nackenlinie | Nacken ∓ Höhe | jenseits Extrem ±0,1 ATR |
| Triple Top / Bottom | ↓ / ↑ | 3 Extreme ±0,6 ATR · Höhe ≥ 1,5 ATR · vorheriger Trend · Breite ≥ 15 | Schluss jenseits Nackenlinie | Nacken ∓ Höhe | jenseits höchstem/tiefstem Extrem |
| Head and Shoulders / Inverse | ↓ / ↑ | Kopf ≥ 0,5 ATR über Schultern · Schulterdifferenz ≤ 50 % Kopfhöhe · Kopfhöhe ≥ 2 ATR · vorheriger Trend · Schultern jenseits der (geneigten) Nackenlinie | Schluss jenseits Nackenlinie | Nacken ∓ Kopfhöhe | jenseits rechter Schulter |
| Ascending / Descending Triangle | ↑ / ↓ | Breite ≥ 10 · Höhe ≥ 1,5 ATR · Schlusskurse innerhalb · Linien nicht gekreuzt · eine Linie waagerecht, die andere steigend/fallend | Schluss jenseits der waagerechten Linie | Ausbruch ± Anfangshöhe | letztes Gegen-Extrem |
| Symmetrical Triangle | beide | wie oben · Hochs fallen, Tiefs steigen | Schluss jenseits einer Linie | Ausbruch ± Anfangshöhe | Gegenlinie beim Ausbruch |
| Rising / Falling Wedge | ↓ / ↑ | beide Linien steigen/fallen, laufen zusammen (Differenz > 0,5 ATR) | Schluss jenseits der unteren/oberen Linie | Ausbruch ∓ Anfangshöhe | letztes Gegen-Extrem |
| Rectangle | beide | beide Linien waagerecht · Kanalhöhe ≥ 1,5 ATR | Schluss außerhalb | Ausbruch ± Kanalhöhe | Gegengrenze |
| Bull / Bear Flag | ↑ / ↓ | Fahnenstange ≥ 4 ATR in ≤ 20 Kerzen · Rücksetzer ≤ 50 % · Konsolidierung ≤ 30 Kerzen · parallel, gegen die Stange geneigt | Schluss jenseits der Flaggenlinie | Ausbruch ± Stangenlänge | letztes Gegen-Extrem |
| Bull / Bear Pennant | ↑ / ↓ | wie Flagge, Linien laufen zusammen | Schluss jenseits der Wimpellinie | Ausbruch ± Stangenlänge | letztes Gegen-Extrem |
| Cup and Handle / Inverse | ↑ / ↓ | Ränder ±0,75 ATR · Tiefe ≥ 3 ATR · Breite ≥ 15 · gerundet (quadratische Anpassung R² ≥ 0,5, Tiefpunkt im mittleren Drittel) · Henkel ≤ 50 % der Tiefe und kürzer als halbe Tasse | Schluss jenseits des Rands | Rand ± Tiefe | jenseits Henkel-Extrem |

Jede Formation hat in der App eine eigene Karte (Ansicht **Patterns**). Sie zeigt ein Diagramm mit Swingpunkten, Linien, Ausbruch, Retest, Entry-, Stop- und Zielzone, dazu die Regeln, die historische Erkennung und die Lab-Ergebnisse.

## 4 Prüfung der Erkennung (Pattern Recognition Audit)

| Prüfung | Verfahren | Ergebnis (2026-11-30) |
|---|---|---|
| Positive Beispiele | 18 Lehrbeispiele (`EXAMPLES`), je Formation erkannt, bestätigt, Ziel erreicht | 18/18 ✓ |
| Negative Beispiele | Double Top mit 4 ATR Differenz, Flagge mit 80 % Rücksetzer, zu flache Tasse, gerader Trend | keine Fehlerkennung ✓ |
| Invalidierung / Verfall | Double Top bricht nach oben aus → INVALIDATED; Rechteck ohne Ausbruch → EXPIRED | ✓ |
| Lookahead | Swingpunkt-Bestätigung genau k Kerzen später; alle Punkte vor der Erkennung | ✓ (Unit-Test) |
| Repaint (synthetisch) | Scan auf gekürzten Daten = Scan auf allen Daten bis zum Schnitt (4 Schnitte) | ✓ |
| Repaint (Echtdaten) | dasselbe auf 7 Datensätzen (GOLD 15m/1h/4h/1D, BTC 1h/4h/1D), je 4 Schnitte | **0 Abweichungen in 14 784 Vergleichen** |
| False Positives / Negatives | Für Echtdaten gibt es keine „wahren“ Etiketten. Messbar ist nur das Verhalten auf konstruierten Beispielen (oben). | eingeschränkt messbar |
| Echtzeit-Paper | MEGAMIND handelt bestätigte Ausbrüche im Explorationsmodus | läuft ab jetzt, noch keine Ergebnisse |

## 5 Ergebnisse als Handelsstrategie (Strategy Lab, nach Kosten)

Jede Formation wurde als eigene Strategie getestet: Einstieg zur Eröffnung nach dem bestätigten Ausbruch, Stop und Ziel der Formation, Zeitlimit 2× Breite, Parameter Swing-Stärke k ∈ {3, 4, 6}. Gleiches Gate wie für alle Strategien (`docs/GOVERNANCE.md`).

* **126 Kombinationen (18 × 7), 0 bestanden.**
* Nur 9 Kombinationen erreichen überhaupt 30 OOS-Trades. Formationen sind auf diesen Zeitfenstern selten, wenn sich Trades nicht überlappen dürfen.
* Die besten Kandidaten, beide **abgelehnt:**
  * Rising Wedge Gold 15m: OOS +0,42 R bei 31 Trades, aber PBO und DSR verfehlt.
  * Symmetrical Triangle Gold 4h: OOS +0,29 R bei 40 Trades, aber Bootstrap, PBO und DSR verfehlt.
* BTC: an allen Formationen klar negativ (1 % Gebühr je Seite).

Folge: Alle Formationen stehen in der Registry auf **REJECTED**. Die Erkennung bleibt für Analyse und Chart verfügbar. Im MEGAMIND-Explorationsmodus werden Formationen nur auf Papier und nur ohne klar negative Evidenz gehandelt (§ GOVERNANCE 7).

## 6 Bekannte Grenzen

* Die Definitionen sind eine von vielen möglichen Übersetzungen der Lehrbuchbeschreibungen. Andere Toleranzen ergeben andere Erkennungen.
* Volumen wird nur informativ geprüft (PAXG/XAUT-Volumen ist nicht das Gold-Spotvolumen).
* Rounding Top/Bottom, Broadening, Diamond, Triangle-Varianten mit mehr als 4 Berührungen und Kanäle sind **nicht** implementiert.
* Mehrfachtests: 126 weitere getestete Kombinationen erhöhen die Gefahr zufälliger Treffer. Das Gate enthält deshalb PBO und Deflated Sharpe.
