# Changelog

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
