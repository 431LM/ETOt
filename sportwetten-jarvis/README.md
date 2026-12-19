# J.A.R.V.I.S. – Sportwetten-KI (Fußball)

Ausbau des *Football Betting Intelligence MVP* zu einem selbstlernenden Analyse- und Paper-Trading-System.
**Läuft komplett kostenlos.** Es wird nie automatisch echtes Geld gesetzt.

## Was JARVIS kann

| Baustein | Inhalt |
|---|---|
| Modelle | Dixon-Coles (zeitgewichtet, analytischer Gradient), Elo mit Tordifferenz, Markt ohne Marge (Power/Shin) |
| Lernen | Blend-Gewichte Modell ↔ Markt werden walk-forward gelernt; Kantenschwellen und Strategie-Gate lernen aus CLV |
| Strategien | 5 virtuelle Konten à 200 €: Einzel, Value, 2er-Kombi, 10er-Kombi, System 2/3 – Viertel-Kelly, max. 2 %/Wette |
| Gate | LERNT → FREIGEGEBEN / BEOBACHTEN / GESPERRT. Gesperrte Strategien laufen als Schattenwetten (0 €) weiter |
| **Surebets** | Arbitrage über alle Buchmacher: bei Σ 1/Quote < 1 Gewinn bei jedem Ausgang, Einsatzplan inkl. Rundung |
| Backtest | Walk-forward ohne Look-ahead (per Test bewiesen), CLV, Log-Loss vs. Markt, Konfidenzintervalle |
| Autopilot | Daten → neu lernen → abrechnen → Gate → Live-Quoten → Picks + Surebets → Briefing |
| JARVIS-Chat | Offline (kostenlos), lokales Sprachmodell via Ollama (kostenlos) oder OpenAI (kostenpflichtig) |
| Oberflächen | Streamlit-Cockpit, FastAPI, Kommandozeile |

## Online-Betrieb über GitHub (Bundesliga)

* Seite: `docs/jarvis/` → https://431lm.github.io/ETOt/jarvis/ (GitHub Pages)
* Workflow `.github/workflows/jarvis.yml`: 2–3× täglich lernen, abrechnen, Quoten holen, Prognosen + Surebets,
  Ergebnis als `site.json` im Branch `jarvis-daten`; die Seite lädt es live.
* Einmalig nötig: Repository-Secret `ODDS_API_KEY` anlegen (Settings → Secrets and variables → Actions).

## Kostenlos starten (Windows)

```powershell
py -m venv .venv; .venv\Scripts\Activate.ps1
py -m pip install -r requirements.txt
copy .env.example .env          # ODDS_API_KEY eintragen (gratis: the-odds-api.com, 500 Abfragen/Monat)
py -m jarvis demo               # Pipeline-Test ohne Internet
py -m jarvis backtest --leagues D1 E0 --from 2019 --to 2025
py -m jarvis surebets           # aktuelle Surebets mit Einsatzplan
py -m jarvis autopilot          # täglicher Zyklus (Taskplaner: 1×/Tag reicht für das Gratis-Kontingent)
streamlit run dashboard.py      # Cockpit
py -m jarvis chat
```

Kostenloses Sprachmodell (optional): [Ollama](https://ollama.com) installieren, `ollama pull qwen3:8b`, dann in `.env`:
`JARVIS_LLM_BASE_URL=http://localhost:11434/v1` und `JARVIS_LLM_MODEL=qwen3:8b`.

Nur Buchmacher, bei denen du ein Konto hast: `JARVIS_BOOKMAKERS=tipico_de,bet365,...` (Schlüssel wie bei The Odds API).

## Ehrliche Ergebnisse (echte Daten, Stand Dezember 2026)

Walk-forward über ca. 30.000 Spiele aus 10 Ligen (2019/20–2025/26):

* **Der Markt ist genauer als jedes eigene Modell** – in allen 10 getesteten Ligen (Log-Loss Bundesliga + PL: JARVIS 0,9717 vs. Markt 0,9702).
  JARVIS hat das selbst gelernt und gibt dem eigenen Modell ~0 % Gewicht. Das ist gewollt: Das System soll kein Geld auf eine Scheinkante setzen.
* Value-Strategien zu Durchschnittsquoten: **negativer CLV (−2 % bis −10 %) → GESPERRT.**
* Mit Bestquote (Line-Shopping): Einzelwetten CLV **+1,6 %** (KI +1,1 … +2,1 %) in Bundesliga/PL, **+1,4 %** in La Liga → FREIGEGEBEN; der Geld-ROI ist nach ~200 Wetten noch reines Rauschen.
* Surebets: in der Historie oft vorhanden, aber mit **Median +0,4–0,5 %** pro Surebet sehr klein (überschätzt, weil Höchstquoten aus verschiedenen Zeitpunkten stammen).

## Was „sicher“ heißt – und was nicht

Ein garantierter Gewinn ist mit Sportwetten nicht möglich – außer rechnerisch bei Surebets, und auch dort nur, wenn
alle Quoten beim Platzieren noch gelten, kein Buchmacher storniert und Konten nicht limitiert werden (das tun sie bei
Surebet-Spielern regelmäßig). Value-Wetten haben positiven Erwartungswert, aber hohe Varianz. Kombiwetten vervielfachen
die Buchmachermarge. Wetten nur mit Geld, dessen Verlust du verkraftest. Hilfe: BZgA 0800 1 37 27 00, check-dein-spiel.de.

## Tests

`python -m pytest` – 21 Tests (u. a. kein Look-ahead, Risikolimits, Surebet-Garantie, Offline-Betrieb).
