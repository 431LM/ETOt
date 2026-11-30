# Bestands-Audit vor TOI 2.0 (30.11.2026)

Ausgangsstand: Version 1.5 (Commit 99a664f). Geprüft wurden Code, laufende Dienste und das Verhalten mit echten Daten.

## Bestand

| Bereich | Befund vor 2.0 | Bewertung |
|---|---|---|
| Frontend | eine HTML-Datei (~1140 Zeilen) mit Chart, Panel, Konto, Einstellungen; keine Navigation | funktionsfähig, aber unstrukturiert; keine Übersicht und kein Radar |
| Backend / APIs | kein eigenes Backend; Binance-Marktdaten (REST + WebSocket, ohne Schlüssel); Twelve Data optional (ungetestet); GitHub Actions als 24/7-Runner | angemessen; keine Geheimnisse im Frontend |
| Datenquellen | nur Gold (PAXG/USDT) | eindimensional, keine Gegenprüfung der Kurse |
| Live-Daten | 1 WebSocket je Chart, Neuaufbau bei jedem TF-Wechsel; Abfrage als Sicherheitsnetz | Reconnect vorhanden, aber kein Watchdog, keine Erkennung veralteter Daten, kein Datenstatus |
| Charts | Lightweight Charts 4.2.3, Overlay-Primitive für Zonen und Projektion | gut; RSI/MACD/ATR nicht sichtbar, Volumen fehlte |
| Signalengine | getestet (Parität mit Python, Kausalität); nur TP1/TP2; keine Stufen; Begründung nur als Faktorliste | solide Basis, aber zu wenig Erklärung |
| Paper-Trading | Browser-Konto je TF + 24/7-Server-Konto; Spread und Übernachtgebühr | keine Slippage, keine Kommission, kein TP3/TP4, keine manuellen Trades |
| Statistik | Trefferquote, PF, Drawdown | kein Erwartungswert, keine Serien, keine Aufschlüsselung |
| Persistenz | localStorage (Browser), Git-Branch `demo-konto-daten` (Server) | ok; iPad-Speicher getrennt zwischen Safari und Home-Bildschirm |
| Mobile | eine Ansicht mit Panel unter dem Chart | ok, aber ohne Navigation |
| Fehlerbehandlung | Statuszeile; Fehler nicht gesammelt | kein Fehlerprotokoll |
| Performance | Worker-Rechenkern, Bündelung der Ticks (v1.5) | gut |
| Sicherheit | keine Schlüssel im Code; Twelve-Schlüssel nur im lokalen Speicher; innerHTML mit Werten aus eigener Engine | Escaping für Texte fehlte teilweise → in 2.0 durchgehend `esc()` |

## Beobachtungen im Betrieb
* **24/7-Runner:** Geplante Läufe kommen statt alle 15 Minuten nur etwa alle 60–90 Minuten (GitHub-Drosselung). Gebucht wird zum Schlusskurs der Signalkerze. Für 1m/5m ist das zu optimistisch, für 4h/1D unkritisch.
* **Server-Konten am 30.11.2026, 07:11 UTC:** 1m 92,36 € (8 Trades), 5m 99,74 € (3 Trades), übrige 100 €.
* **Pyth** (Quelle des TradingView-Charts des Nutzers) verlangt seit 26.08.2026 einen API-Schlüssel, daher nicht nutzbar.

## Entscheidungen für 2.0
* Nichts Funktionierendes entfernen. Die einzige Ausnahme ist die frühere „Demo“-Quelle: Sie heißt jetzt „Simulation – KEINE Marktdaten“, ist nur noch über die Einstellungen wählbar, wird rot markiert und nie als live angezeigt.
* Die Signalregeln bleiben unverändert (Parität mit dem getesteten Modell). Neues (Stufen, Setup-Typ, Retest, TP3/TP4, Begründung) beschreibt die Lage, ändert aber standardmäßig keine Signale.
* Weitere Märkte nur, wenn sie echt und schlüsselfrei verfügbar sind: XAUT/USDT (zweiter Gold-Token, auch zur Gegenprüfung), BTC/USDT, ETH/USDT.
