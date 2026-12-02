# TOI 4.0 – Integrationsplan MEGAMIND, 10 Bots, Gold/Bitcoin-Bereiche (zur Freigabe)

Stand 2026-12-02. **Noch keine größeren Änderungen am Code.** Dieses Dokument ist die Bestandsaufnahme (Punkt 10 des Auftrags) und der Plan. Umgesetzt wird erst nach Freigabe. Ein visueller Entwurf für Seitenleiste, Gold/Bitcoin-Umschalter, Logo und Bot-Karten liegt im Chat bei.

## 1 Projektstruktur (Ist)

| Bereich | Dateien | Zeilen |
|---|---|---|
| Pine-Indikator | `src/TOI.pine` | 739 |
| Engine (Indikatoren, Score, Signale, Paper) | `web/toi-engine.js` | 834 |
| App-Oberfläche | `web/index.html`, `web/js/app.js` | 478 + 1395 |
| Daten | `web/js/data.js` | 252 |
| Radar / Selector | `web/js/radar.js` | 144 |
| Strategy Lab | `web/js/lab.js`, `bot/lab-run.js` | 515 + 141 |
| Risk Engine | `web/js/risk.js` | 104 |
| Formationen | `web/js/patterns.js` | 405 |
| MEGAMIND (Agent, Lernen, UI) | `web/js/megamind.js`, `learn.js`, `megamind-ui.js` | 347 + 228 + 359 |
| 24/7-Runner | `bot/paper-runner.js`, `.github/workflows/demo-konto.yml` | 184 |
| Build | `web/build.py` → `docs/app/index.html` (GitHub Pages), `dist/TOI-App.html` | – |
| Forschung | `research/` (Daten-Cache, Ergebnisse, Trials, Formationen), `strategies/registry.json` | – |

## 2 Bestehende Komponenten (bleiben alle erhalten)

* **Ansichten:** Übersicht (Entscheidung, KEIN TRADE), Radar, Chart (Lightweight Charts + eigenes Overlay), Strategien, Patterns, Konto, Statistik, Risiko, Daten.
* **MEGAMIND:** schwebender Roboter mit Panel, Agenten-Loop, Lernen, Live-Zeichnungen.
* **Strategy Registry** mit Lebenszyklus und Gate; **Risk Engine** mit Kill-Switch.

## 3 Signal- und Chartlogik (Ist)

* **TOI-Core:** Score aus 9 Faktoren, Trigger, Stufen STRONG BUY…STRONG SELL, Entry/SL/TP1–TP4, Begründung.
* **Strukturelemente:** Swingpunkte (HH/HL/LH/LL), BOS, Retest, S/R-Zonen, Trendband, Kerzenmuster. Dazu 18 Formationen, Trendlinien und Liquidität (gleiche Hochs/Tiefs).
* **Kausalität:** alles kausal, Signale nur auf geschlossenen Kerzen. Die Formationserkennung ist auf Echtdaten repaint-frei geprüft (0 Abweichungen in 14.784 Vergleichen).
* **Fehlt noch:**
  * CHoCH (Change of Character) und Liquidity Sweeps als eigene Chart-Elemente; im Lab existiert der Sweep als Strategie „Turtle Soup“.
  * TP-Darstellung auf genau 3 Stufen mit 3-R-Mindestziel.

## 4 Datenanbieter

| Quelle | Instrumente | Zugang | Status |
|---|---|---|---|
| Binance-Marktdaten `data-api.binance.vision` (REST) + `data-stream.binance.vision` (WebSocket) | PAXG/USDT, XAUT/USDT, BTC/USDT, ETH/USDT, EUR/USDT | ohne Schlüssel | **funktioniert live** (E2E: „LIVE · Stream“) |
| Twelve Data | XAU/USD (Spot) | Schlüssel des Nutzers, nur im Browser gespeichert | optional, nicht eingerichtet |
| Pyth | XAU/USD | seit 2026-08 nur mit API-Schlüssel | nicht nutzbar ohne Schlüssel |
| `api.binance.com` | – | aus US-Regionen HTTP 451 | nicht genutzt |

## 5 Tatsächlich funktionierende Live-Daten

Gold als **PAXG/USDT** (Token, Proxy) und XAUT/USDT, Bitcoin als **BTC/USDT**, jeweils live per WebSocket. **Kein** Spot-XAU/USD ohne Schlüssel. **Kein** eToro-Kurs, weil eToro keine öffentliche Schnittstelle hat; es gibt nur den manuellen Abgleich in der App.

## 6 Backend (Ist)

* **Kein dauerhaft laufendes Backend.** GitHub Pages liefert nur statische Dateien.
* Der GitHub-Actions-Cron (geplant alle 15 min, tatsächlich alle 60–150 min) rechnet die 24/7-Konten und schreibt JSON in den Branch `demo-konto-daten`. Für 1m-Bots ist das ungeeignet.
* MEGAMIND läuft im Browser, nur solange die App geöffnet ist.

## 7 Tests (Ist)

113 Node-Tests, 32 Python-Tests (Modell und Parität), Pine-Lint und 37 E2E-Prüfungen (Chromium, Live-Daten, Desktop/iPad/iPhone) – alle bestanden.

## 8 Wiederverwendbar

* `megamind.js` ist eine reine, persistierbare Zustandsmaschine. **Ein Bot = eine MEGAMIND-Instanz mit fester Strategie, eigenem Konto und Journal.** Sie läuft unverändert im Browser und in Node (Server).
* `risk.js` (um Hebel, Margin und Liquidation erweitern), `learn.js` (Analyse, Hypothesen, Ranking), `lab.js` (Strategien, neue Versionen testen), `patterns.js`.
* `radar.js` (Governance, Ranking), `data.js` (Datenstatus, Signalsperre), Chart-Overlay in `app.js`.
* Die Runner-Logik aus `bot/paper-runner.js` (Ausführungsmodell v2) dient als Vorlage für den Server-Worker.

## 9 Notwendige Erweiterungen

1. **Oberfläche:** Seitenleiste wie bei eToro mit den Gruppen Handel / Forschung / Konto, darin alle bestehenden Ansichten plus **Bots**. Ein Umschalter **GOLD | BITCOIN** setzt den Kontext der ganzen Seite (Radar, Chart, Bots, Risiko). Dazu ein neues Logo (Sechseck mit Chartlinie und „Auge“). Auf dem iPad hochkant wird die Seitenleiste zur ausklappbaren Leiste.
2. **Bot-Verwaltung:**
   * 10 Bot-Instanzen mit je 1.000 € virtuellem Konto, eigener Strategie und Version, eigenem Journal, eigener Lernhistorie und eigenen Positionen.
   * Risikoeinstellungen je Bot nur innerhalb der zentralen Grenzen. Zuordnung von Markt und Strategie konfigurierbar.
   * Status: RUNNING, SCANNING, PAUSED, ARCHIVED.
3. **Risikoregeln (neu):**
   * Verlust am SL: 1 % Standard, 2 % optional, 3 % absolute Obergrenze. Ziel ≥ 3 R **nach** geschätzten Kosten; ohne realistisches 3-R-Ziel kein Trade.
   * Hebel: BTC ≤ 2×, Gold ≤ 100× (dynamisch, nie erzwungen). Margin- und Liquidationsprüfung: Der Liquidationsabstand muss deutlich jenseits des Stops liegen.
   * Bestehend: Tagesverlust, Drawdown, Spread, Slippage, Cooldown, Kill-Switch.
4. **Chart:** CHoCH, Liquidity Sweeps, TP1–TP3, Invalidierungslinie und Bot-Zuordnung im bestehenden Overlay. Keine zweite Chart-Implementierung.
5. **Radar:** je Signal Bot-Zuordnung, Begründung, Datenqualität, Risikoberechnung, Setup-Status und Bot-Performance. Dazu eine Rangliste der validierten Strategien. Gesperrt bei schlechten Daten (bereits vorhanden).
6. **MEGAMIND:**
   * Wird Assistent über allen Bots. Roboterzustände: IDLE, SCANNING, ANALYZING, PATTERN DETECTED, SETUP, PAPER TRADE ACTIVE, MONITORING, LEARNING, RISK BLOCKED, DATA ERROR – jeweils aus echten Zuständen abgeleitet.
   * Panel mit Markt, Trend, Regime, Mustern, Setups, aktiven Bots, offenen Trades, Entry/SL/TP, Risiko, Performance, letzter Analyse und Begründung.
7. **Strategie-Lernen:** Verbesserungen entstehen als **neue Strategieversion**, durchlaufen das Lab (IS/OOS, Walk-Forward, PBO, DSR) und ersetzen die alte Version erst nach bestandenem Gate. Pausieren und Archivieren mit vollständiger Historie.
8. **Online-Betrieb:** Worker-Backend (Abschnitt 10).

## 10 Anbindung der Online-Bot-Worker

| Option | Kosten | 1m-tauglich | Aufwand/Risiko |
|---|---|---|---|
| GitHub Actions (Ist) | 0 € | **nein** (60–150 min Takt) | bleibt als Notfall/Backup |
| Cloudflare Workers (Paid) + Cron 1/min + D1 | ca. 5 $/Monat | ja (Takt 1 min) | kein Server zu warten; Free-Plan reicht nicht (10 ms CPU je Lauf); Erreichbarkeit der Binance-Daten von dort noch zu prüfen |
| **Kleiner VPS in der EU** (z. B. 2 vCPU/4 GB), Node + WebSocket + SQLite + HTTPS-JSON-API | ca. 4–6 €/Monat | **ja (echtzeit)** | Code läuft 1:1 (Node), robust; einmalige Einrichtung und Updates nötig |

**Empfehlung: VPS in der EU.**
* **Worker:** ein Node-Prozess (systemd), WebSocket auf PAXG/BTC und 10 MEGAMIND-Instanzen.
* **Speicherung:** Zustand in SQLite, tägliche Sicherung.
* **API:** schreibgeschützte JSON-API (Konten, Journale, Log, Rangliste) mit CORS für `431lm.github.io`. Steuerbefehle (Start/Pause/Stop/Kill-Switch) über ein Token, das nur im Browser des Nutzers liegt – **nicht im Repository**.
* **Website:** bleibt die zentrale Oberfläche. Ist der Server nicht erreichbar, zeigt sie das an und kann Bots ersatzweise im Browser laufen lassen.

Für Konto, Server und Kosten braucht es dich: Ich kann weder Accounts anlegen noch bezahlen.

## 11 Fachliche Konflikte im Auftrag (ehrlich, vor der Umsetzung zu klären)

1. **Bitcoin-Kosten bei eToro (1 % je Seite)** – gemessen am 02.12. mit Stop = 1,5 ATR:

   | Bitcoin | Kosten in R | 3-R-Netto-Ziel braucht |
   |---|---|---|
   | 1m | **21,7 R** | 37 ATR |
   | 5m | 6,5 R | 14 ATR |
   | 15m | 3,5 R | 10 ATR |
   | 1h | 1,7 R | 7 ATR |

   Mit der Kostengrenze (≤ 0,25 R) und dem 3-R-Ziel würden **alle fünf BTC-Bots praktisch nie handeln**. Bitcoin-Scalping auf 1m ist mit eToro-Kryptogebühren unmöglich. Zu entscheiden: anderes Kostenmodell (welches Instrument und welche Gebühren genau?) oder BTC-Bots auf 4h/1D.

2. **Gold 1m als Hauptchart:** Die Kosten (Spread 0,45 + Slippage) betragen auf 1m **0,40 R**, auf 5m 0,10 R, auf 15m 0,05 R. Vorschlag: 1m bleibt Hauptchart und Feinsteuerung des Einstiegs. Die Signale kommen aus 5m/15m, sonst blockiert die Kostengrenze fast alles.

3. **„10 Gewinner je Verlierer“ zusammen mit „≥ 3 R Ziel“:** Bei 3 R reicht rechnerisch schon eine Trefferquote von rund 25–30 %. Eine Quote von 10:1 bei 3-R-Zielen würde etwa +2,6 R pro Trade bedeuten – das ist auf Dauer unrealistisch. Wird darauf optimiert, entsteht fast zwangsläufig Überanpassung. Vorschlag: Die Quote wird **angezeigt**, ist aber **kein** Optimierungsziel. Freigaben bleiben am Gate (Erwartungswert, PF, Drawdown, OOS, DSR).

4. **Gold 100×:** Technisch als Obergrenze umsetzbar. Der Hebel ändert **nicht** den Verlust am SL – der bleibt bei 1–3 %; er bestimmt nur die Margin. Bei 1.000 € und 1 % Risiko ergibt ein typischer 15m-Stop rechnerisch nur etwa 3× Hebel. Hinweis: Für EU-Privatkunden begrenzt eToro Gold auf 20× – 100× wäre dort real nicht verfügbar.

5. **3-R-Mindestziel verändert bestehende Strategien.** TOI-Core (TP1 bei 1 R), Turtle (ohne festes Ziel) und RSI(2) erfüllen es so nicht. Sie würden als neue Versionen mit 3-R-Ziel im Lab neu getestet. Die bisherigen Ergebnisse gelten dafür nicht.

6. **Instrumente:** Gold-Bots handeln eindeutig **PAXG/USDT (Proxy)**. XAUT bleibt getrennt; XAU/USD Spot gibt es nur mit Schlüssel (Twelve Data oder Pyth). Keine Vermischung.

## 12 Phasen (nach Freigabe)

| Phase | Inhalt | Prüfung |
|---|---|---|
| 1 | Seitenleiste, Logo, GOLD/BITCOIN-Umschalter, Roboterzustände; alle bestehenden Ansichten unverändert erreichbar | E2E Desktop/iPad/iPhone |
| 2 | Bot-Kern: 10 Instanzen (MEGAMIND-Kern je Bot), Risikoregeln 1–3 % / 3 R netto / Hebel / Margin / Liquidation | Unit-Tests je Regel, Rechenbeispiele 10/30 €, 20/60 €, 30/90 € |
| 3 | Bots-Ansicht (kompakte Karten, Journal, Lernhistorie), Radar-Erweiterung, Rangliste | E2E |
| 4 | Chart: CHoCH, Liquidity Sweeps, TP1–TP3, Invalidierung, Bot-Zuordnung; Repaint-Prüfung | Präfix-Tests auf Echtdaten |
| 5 | Server-Worker + API (nach deiner Wahl in § 10); die Website liest und steuert | Integrationstest, Ausfallanzeige |
| 6 | Versionierte Strategie-Verbesserung über das Lab, Pausieren/Archivieren | Lab-Läufe, Trial-Log |
| 7 | Dokumentation, Gesamttest, Bericht | – |
