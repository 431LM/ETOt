# Changelog

## 1.4.0 – 2026-11-29
* 24/7-Demo-Konto: GitHub-Actions-Runner (`bot/paper-runner.js`, alle 15 min) führt je Timeframe ein Konto mit 100 € Start, Daten im Branch `demo-konto-daten`.
* App: Umschalter „24/7-Server / Browser“, Übersicht aller Server-Konten, Hinweise bei neuen Server-Trades.
* Fix: Konto-Umschalter löste fälschlich einen Timeframe-Wechsel aus.
* 3 Runner-Tests (Start ab erstem Lauf, viele Läufe = ein Lauf, nur geschlossene Kerzen).

## 1.3.0 – 2026-11-29
* Timeframes 15m, 1h, 4h, 1D mit eigenen Profilen; HTF für 1D = Wochenkerzen (Montag).
* Live-WebSocket-Stream (Binance) mit sekündlicher Bewertung der laufenden Kerze, Zwischenspeicher für sofortigen TF-Wechsel, Kerzenschluss-Erkennung per Uhr.
* Kerzen- und Chartmuster (Engulfing, Hammer/Shooting Star, Morning/Evening Star, Three Soldiers/Crows, Doji, Inside Bar, Doppelboden/-top); optional in Score/Trigger (Standard aus).
* Inspektor beim Darüberfahren/Antippen, Wochenend-Kerzen ausgeblendet.
* Demo-Konto je Timeframe, Übernachtgebühren (22:00 UTC, freitags ×3).
* 8 neue Tests (Muster, Symmetrie/Kausalität mit Mustern, Profile, Wochen-HTF, Gebühren).

## 1.2.0 – 2026-11-29
* Gedächtnis-Zentrum: virtuelles Demo-Konto (100 €) handelt alle Signale automatisch, mit Journal, Kennzahlen, Equity-Kurve, CSV-Export und Backup.
* Filter für Gold-Handelszeiten (kein Wochenende, keine Tagespause), Standard an.
* Konto-Logik `paperUpdate` in der Engine mit 9 Tests (Buchhaltung, konservative Regeln, Idempotenz, schrittweise = auf einmal).

## 1.1.0 – 2026-11-29
* Eigenständige Web-App `dist/TOI-App.html` (ohne TradingView): Chart mit allen TOI-Elementen, Signal-Karte, Level mit eToro-Abgleich, Faktoren, Signal-Historie, Alarm.
* Datenquellen: Binance PAXG/USDT (ohne Schlüssel), Twelve Data XAU/USD (Schlüssel, ungetestet), Demo.
* JS-Engine `web/toi-engine.js` inkl. HTF-Filter ohne Lookahead; Paritätstest gegen das Python-Modell; Node-Tests.

## 1.0.0 – 2026-11-29
Erste Version.
* Pine-Script-v6-Overlay `src/TOI.pine` mit 16 Modulen: EMA 9/20/50/200, RSI, MACD, ATR-Regime, VWAP/Volumen mit Validitätsprüfung, bestätigte Swings, Marktstruktur + BOS, dynamische S/R-Zonen, HTF-Filter, Score-Engine (9 Faktoren), Trigger/Filter, BUY/SELL/WAIT, Risiko-Level, Vorwärtsstatistik, Szenario-Projektion, Dashboard, Alerts.
* Statischer Prüfer `tools/pine_lint.py`.
* Python-Referenzmodell + 29 Unit-Tests.
* Dokumentation: README, SPEC, Architektur, Installation, Repainting, Tests.
