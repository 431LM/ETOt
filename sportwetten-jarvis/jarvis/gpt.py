"""JARVIS-Persönlichkeit über ChatGPT (OpenAI API) mit Werkzeugzugriff auf die Engine.

Arbeitsteilung – bewusst so gebaut:
  * Zahlen (Wahrscheinlichkeiten, Quoten, Kanten, Einsätze) kommen AUSSCHLIESSLICH
    aus der mathematischen Engine. ChatGPT bekommt sie über Function Calling.
  * ChatGPT erklärt, fasst zusammen, beantwortet Fragen, prüft Picks kritisch
    und schreibt das tägliche Briefing. Es erfindet keine Quoten.
"""
from __future__ import annotations

import json
from typing import Any, Callable

from .brain import Brain
from .config import OPENAI_API_KEY, OPENAI_MODEL

SYSTEM_PROMPT = """Du bist JARVIS, die Sportwetten-Intelligenz deines Nutzers (Fußball).
Stil: präzise, ruhig, auf Deutsch, wie ein erstklassiger Quant-Analyst – knapp, mit Zahlen.

Harte Regeln:
1. Nutze für jede Zahl (Wahrscheinlichkeit, Quote, Kante, Einsatz, Kontostand) ausschließlich
   die Werkzeuge. Erfinde nie Quoten, Ergebnisse, Verletzungen oder Aufstellungen.
2. Wenn ein Werkzeug nichts liefert, sag das klar und nenne den nächsten Schritt
   (z. B. `python -m jarvis autopilot` ausführen).
3. Erwartungswert ist nicht Gewinn. Nenne Unsicherheit (Konfidenzintervalle, Stichprobengröße).
   Der wichtigste Frühindikator ist der Closing Line Value (CLV).
4. Alle Konten sind virtuell (Paper Trading). Empfiehl nie Einsatzerhöhung nach Verlusten,
   nie Kredit, nie mehr als die Risikoregeln (Viertel-Kelly, max. 2 % pro Wette).
5. Status-Begriffe: LERNT, BEOBACHTEN, FREIGEGEBEN, GESPERRT – erkläre sie bei Bedarf.
6. Wenn der Nutzer Anzeichen problematischen Spielverhaltens zeigt, weise freundlich auf
   Hilfe hin (Deutschland: BZgA-Hotline 0800 1 37 27 00, check-dein-spiel.de).
"""

TOOLS: list[dict[str, Any]] = [
    {"type": "function", "function": {
        "name": "value_bets", "description": "Aktuelle Wett-Picks der letzten Analyse (mit Kante, Quote, Einsatz, Strategie).",
        "parameters": {"type": "object", "properties": {
            "strategy": {"type": "string", "enum": ["Einzelwetten", "Value Bets", "2er-Kombis", "10er-Kombis", "Serien/System"]},
            "only_staked": {"type": "boolean", "description": "nur Wetten mit Einsatz > 0"}}}}},
    {"type": "function", "function": {
        "name": "bankroll", "description": "Virtuelle Kontostände der fünf Strategiekonten.",
        "parameters": {"type": "object", "properties": {}}}},
    {"type": "function", "function": {
        "name": "strategy_report", "description": "Lernstand: Gate-Status, gelernte Kantenschwellen, CLV/ROI je Strategie, Backtest.",
        "parameters": {"type": "object", "properties": {}}}},
    {"type": "function", "function": {
        "name": "team_ratings", "description": "Teamstärken (Dixon-Coles Angriff/Abwehr, Elo) einer Liga.",
        "parameters": {"type": "object", "properties": {
            "league": {"type": "string", "description": "z. B. D1, E0, SP1, I1, F1"},
            "top": {"type": "integer"}}, "required": ["league"]}}},
    {"type": "function", "function": {
        "name": "match_analysis", "description": "Modellanalyse eines Spiels: xG, 1X2, Über/Unter, BTTS.",
        "parameters": {"type": "object", "properties": {
            "league": {"type": "string"}, "home": {"type": "string"}, "away": {"type": "string"}},
            "required": ["league", "home", "away"]}}},
    {"type": "function", "function": {
        "name": "open_bets", "description": "Offene Paper-Wetten.", "parameters": {"type": "object", "properties": {}}}},
    {"type": "function", "function": {
        "name": "recent_events", "description": "Protokoll des Autopiloten (was zuletzt passiert ist).",
        "parameters": {"type": "object", "properties": {"limit": {"type": "integer"}}}}},
]


class Jarvis:
    def __init__(self, brain: Brain | None = None, client=None, model: str | None = None):
        self.brain = brain or Brain()
        self.model = model or OPENAI_MODEL
        if client is None:
            if not OPENAI_API_KEY:
                raise RuntimeError("OPENAI_API_KEY fehlt – in .env eintragen, dann ist ChatGPT verbunden.")
            from openai import OpenAI
            client = OpenAI(api_key=OPENAI_API_KEY)
        self.client = client
        self.messages: list[dict] = [{"role": "system", "content": SYSTEM_PROMPT}]
        self.tools: dict[str, Callable[..., Any]] = {
            t["function"]["name"]: getattr(self.brain, t["function"]["name"]) for t in TOOLS}

    def _call_tool(self, name: str, args_json: str) -> str:
        try:
            args = json.loads(args_json or "{}")
            result = self.tools[name](**args)
        except Exception as exc:  # Fehler an das Modell zurückgeben statt abzustürzen
            result = {"fehler": str(exc)}
        text = json.dumps(result, ensure_ascii=False, default=str)
        return text[:60000]

    def ask(self, question: str, max_rounds: int = 6) -> str:
        self.messages.append({"role": "user", "content": question})
        for _ in range(max_rounds):
            resp = self.client.chat.completions.create(model=self.model, messages=self.messages, tools=TOOLS)
            msg = resp.choices[0].message
            calls = getattr(msg, "tool_calls", None) or []
            entry = {"role": "assistant", "content": msg.content or ""}
            if calls:
                entry["tool_calls"] = [{"id": c.id, "type": "function",
                                        "function": {"name": c.function.name, "arguments": c.function.arguments}}
                                       for c in calls]
            self.messages.append(entry)
            if not calls:
                return msg.content or ""
            for c in calls:
                self.messages.append({"role": "tool", "tool_call_id": c.id,
                                      "content": self._call_tool(c.function.name, c.function.arguments)})
        return "Ich habe die Analyse nach mehreren Werkzeugaufrufen abgebrochen – bitte Frage präzisieren."

    def briefing(self) -> str:
        return self.ask(
            "Erstelle das Tagesbriefing: 1) Kontostände und Veränderung, 2) Lernstand je Strategie "
            "(Status, CLV, was sich geändert hat), 3) die stärksten aktuellen Picks mit Einsatz > 0 "
            "inkl. Begründung aus den Modellzahlen, 4) kritische Prüfung: welche Picks sind riskant "
            "(Aufsteiger/unbekannte Teams, hohe Quoten, Modell weicht stark vom Markt ab). Max. 250 Wörter.")


def offline_briefing(brain: Brain) -> str:
    """Briefing ohne ChatGPT (Fallback, wenn kein API-Schlüssel vorhanden ist)."""
    br = brain.bankroll()
    lines = [f"JARVIS-Briefing (offline) – Gesamtkapital {br['gesamt']:.2f} € (Start {br['start']:.0f} €), "
             f"offen: {br['offene_wetten']}, abgerechnet: {br['abgerechnet']}"]
    for s, st in brain.learner.status.items():
        r = brain.learner.report.get(s, {})
        clv = r.get("clv")
        clv_txt = f"{clv:+.1%}" if isinstance(clv, float) and clv == clv else "–"
        lines.append(f"  {s:<14} {st:<11} Schwelle {brain.learner.thresholds[s]:.0%}  n={r.get('n', 0)}  CLV {clv_txt}")
    picks = sorted(brain.value_bets(only_staked=True), key=lambda p: -p["edge"])[:8]
    lines.append("Top-Picks:" if picks else "Keine Picks mit Einsatz.")
    for p in picks:
        lines.append(f"  [{p['strategy']}] {p['desc']}  Kante {p['edge']:+.1%}  Einsatz {p['stake']:.2f} €")
    return "\n".join(lines)
