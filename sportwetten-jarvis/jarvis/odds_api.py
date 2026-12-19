"""Live-Quoten über The Odds API (https://the-odds-api.com, kostenloser Schlüssel: 500 Abfragen/Monat).

Liefert kommende Spiele im selben Schema wie data.normalize() – Teamnamen werden
auf die football-data-Schreibweise abgebildet, damit Modell und Abrechnung passen.
"""
from __future__ import annotations

import difflib
import re
import unicodedata

import numpy as np
import pandas as pd

from .config import LEAGUES, ODDS_API_KEY

BASE = "https://api.the-odds-api.com/v4"
LAST_EVENTS: dict[str, list[dict]] = {}  # Rohdaten des letzten Abrufs (für Surebets, spart Kontingent)

ALIASES = {
    "bayern munich": "Bayern Munich", "borussia monchengladbach": "M'gladbach", "eintracht frankfurt": "Ein Frankfurt",
    "1. fc koln": "FC Koln", "fc koln": "FC Koln", "bayer leverkusen": "Leverkusen", "borussia dortmund": "Dortmund",
    "vfb stuttgart": "Stuttgart", "tsg hoffenheim": "Hoffenheim", "fsv mainz 05": "Mainz", "vfl wolfsburg": "Wolfsburg",
    "sc freiburg": "Freiburg", "fc st. pauli": "St Pauli", "1. fc heidenheim": "Heidenheim", "fc augsburg": "Augsburg",
    "vfl bochum": "Bochum", "hamburger sv": "Hamburg", "1. fc union berlin": "Union Berlin",
    "manchester united": "Man United", "manchester city": "Man City", "wolverhampton wanderers": "Wolves",
    "nottingham forest": "Nott'm Forest", "tottenham hotspur": "Tottenham", "newcastle united": "Newcastle",
    "brighton and hove albion": "Brighton", "west ham united": "West Ham", "leeds united": "Leeds",
    "atletico madrid": "Ath Madrid", "athletic bilbao": "Ath Bilbao", "real betis": "Betis", "celta vigo": "Celta",
    "rayo vallecano": "Vallecano", "real sociedad": "Sociedad", "espanyol": "Espanol",
    "inter milan": "Inter", "ac milan": "Milan", "as roma": "Roma", "paris saint germain": "Paris SG",
}


def _norm(name: str) -> str:
    s = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode().lower()
    return re.sub(r"\s+", " ", s.replace("-", " ")).strip()


def match_team(name: str, known: list[str]) -> str:
    n = _norm(name)
    if n in ALIASES:
        return ALIASES[n]
    by_norm = {_norm(k): k for k in known}
    if n in by_norm:
        return by_norm[n]
    stripped = re.sub(r"\b(fc|cf|sc|afc|ac|ssc|vfl|vfb|tsg|1\.|sv|us|rc|cd|ud|sd)\b", "", n).strip()
    hit = difflib.get_close_matches(stripped, list(by_norm), n=1, cutoff=0.6)
    return by_norm[hit[0]] if hit else name


def fetch_odds(league: str, known_teams: list[str], api_key: str | None = None) -> pd.DataFrame:
    import requests

    key = api_key or ODDS_API_KEY
    if not key:
        raise RuntimeError("ODDS_API_KEY fehlt (in .env eintragen).")
    sport = LEAGUES[league][1]
    import os
    # Gratis-Tarif (500 Abfragen/Monat): jede Region × jeder Markt kostet 1 Abfrage pro Liga
    resp = requests.get(f"{BASE}/sports/{sport}/odds", timeout=30, params={
        "apiKey": key, "regions": os.getenv("JARVIS_ODDS_REGIONS", "eu"),
        "markets": os.getenv("JARVIS_ODDS_MARKETS", "h2h"), "oddsFormat": "decimal"})
    resp.raise_for_status()
    LAST_EVENTS[league] = resp.json()
    return parse_events(resp.json(), league, known_teams)


def parse_events(events: list[dict], league: str, known_teams: list[str]) -> pd.DataFrame:
    rows = []
    for ev in events:
        home, away = ev["home_team"], ev["away_team"]
        from .surebets import _medians, effective_odds, plausible
        med = _medians(ev)
        mkey = {"h": ("1X2", "1"), "d": ("1X2", "X"), "a": ("1X2", "2")}
        h2h: dict[str, list[float]] = {"h": [], "d": [], "a": []}
        best: dict[str, tuple[float, str]] = {}
        pin: dict[str, float] = {}
        ou: dict[str, list[float]] = {"o25": [], "u25": []}
        for bm in ev.get("bookmakers", []):
            for mk in bm.get("markets", []):
                if mk["key"] == "h2h":
                    for o in mk["outcomes"]:
                        k = "h" if o["name"] == home else "a" if o["name"] == away else "d"
                        h2h[k].append(float(o["price"]))
                        eff = effective_odds(float(o["price"]), bm["key"])  # Börsen nach Kommission
                        if mkey[k] in med and not plausible(float(o["price"]), med[mkey[k]]):
                            continue  # Ausreißer (veraltet/Fehlquote)
                        if k not in best or eff > best[k][0]:
                            best[k] = (eff, bm.get("title", bm["key"]))
                        if bm["key"] == "pinnacle":
                            pin[k] = float(o["price"])
                elif mk["key"] == "totals":
                    for o in mk["outcomes"]:
                        if abs(float(o.get("point", 0)) - 2.5) < 1e-9:
                            ou["o25" if o["name"] == "Over" else "u25"].append(float(o["price"]))
        if not all(h2h.values()):
            continue
        commence = pd.Timestamp(ev["commence_time"]).tz_convert("Europe/Berlin")
        row = {
            "event_id": ev["id"], "kickoff": commence, "date": commence.tz_localize(None).normalize(),
            "league": league, "season": "live",
            "home": match_team(home, known_teams), "away": match_team(away, known_teams),
            "home_raw": home, "away_raw": away, "hg": np.nan, "ag": np.nan,
            "n_books": len(ev.get("bookmakers", [])),
        }
        import os
        use_max = os.getenv("JARVIS_BET_PRICE", "avg") == "max"
        for k in "hda":
            row[f"avg_{k}"] = float(np.mean(h2h[k]))
            row[f"max_{k}"] = round(best[k][0], 3)
            row[f"book_{k}"] = best[k][1]
            row[f"open_{k}"] = row[f"max_{k}"] if use_max else row[f"avg_{k}"]
            row[f"pin_{k}"] = pin.get(k, np.nan)
            row[f"close_{k}"] = np.nan
        row["open_o25"] = float(np.mean(ou["o25"])) if ou["o25"] else np.nan
        row["open_u25"] = float(np.mean(ou["u25"])) if ou["u25"] else np.nan
        row["close_o25"] = row["close_u25"] = np.nan
        rows.append(row)
    return pd.DataFrame(rows)
