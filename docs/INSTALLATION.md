# Installation in TradingView

## Voraussetzungen
* TradingView-Konto (kostenloses Konto genügt für eigene Indikatoren).
* Chart mit Gold, z. B. `OANDA:XAUUSD`, `FOREXCOM:XAUUSD`, `FX:XAUUSD` oder `TVC:GOLD`.

## Schritte
1. Datei `src/TOI.pine` öffnen und den **gesamten** Inhalt kopieren.
2. In TradingView unten **Pine Editor** öffnen.
3. Menü im Editor → **Neu / Create new → Indikator**, den Platzhaltercode vollständig löschen.
4. TOI-Code einfügen, **Speichern** (Name z. B. „TOI“).
5. **Zum Chart hinzufügen / Add to chart** klicken.
6. Timeframe auf **1m** oder **5m** stellen. Im Dashboard muss „Kontext: ✓ validiert“ stehen.
7. Falls Fehler gemeldet werden: Zeilennummer + Meldung notieren (siehe „Fehlerbehebung“).

## Empfohlene Grundeinstellungen
* **Parameter-Profil:** Auto.
* **Signalmodus:** Bestätigt (Kerzenschluss) – keine verschwindenden Signale.
* **Datenquelle:** Eine Quelle mit Tick-Volumen (z. B. OANDA, FOREXCOM) aktiviert VWAP und Volumen-Faktor. Ohne Volumen arbeitet TOI weiter, zeigt aber „VWAP n. v.“ und rechnet beide Faktoren aus dem Score heraus.

## Alerts einrichten
1. Rechtsklick auf den Chart → **Alarm hinzufügen**.
2. Bedingung: **TOI** → entweder
   * `TOI · BUY`, `TOI · SELL`, `TOI · BUY oder SELL` (feste Texte), oder
   * **„Beliebiger alert()-Funktionsaufruf“** für die Detailmeldung mit Score, Entry, SL, TP1, TP2.
3. Im Modus „Bestätigt“ feuern die Alerts nur bei Kerzenschluss.

## Hinweis zu eToro
TOI hat keine Verbindung zu eToro und führt keine Orders aus. Beachte beim Übertragen von Leveln:
* Die Gold-Kurse von eToro (CFD) stammen nicht aus derselben Datenquelle wie der TradingView-Chart; Preise, Hochs/Tiefs und Kerzen können abweichen.
* eToro-Spreads und Übernachtgebühren sind in den Leveln **nicht** berücksichtigt. Stop-Abstände ggf. um den Spread erweitern.
* Mindest-Stop-Abstände und Hebel-Grenzen der Plattform können die vorgeschlagenen Level unmöglich machen.

## Fehlerbehebung
| Symptom | Ursache / Lösung |
|---|---|
| „Kontext: NICHT validiert“ | Symbol enthält nicht `XAUUSD`/`GOLD` oder TF ≠ 1m/5m. Skript läuft trotzdem; Ergebnisse sind nicht auf diesen Kontext abgestimmt. |
| „HTF n. v.“ | HTF ist nicht größer als Chart-TF (z. B. manuell 15 auf einem 30m-Chart) oder noch keine HTF-Historie. |
| Keine Signale | Warm-up (< 200 Bars), Volatilitätsfilter, Session-Filter oder zu strenge Schwelle. Grund steht im Dashboard. |
| Compiler-Fehler | Bitte Zeile + Meldung melden; der Code wurde nur statisch geprüft (siehe `docs/TESTING.md`). |
