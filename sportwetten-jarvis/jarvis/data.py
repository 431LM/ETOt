"""Datenquellen: historische Ergebnisse + Quoten (football-data.co.uk) und synthetische Testdaten.

Einheitliches Schema (eine Zeile pro Spiel, nach Datum sortiert):
    date, league, season, home, away, hg, ag,
    open_h/d/a      Quote zum Zeitpunkt der Wettabgabe (je nach bet_price)
    pin_h/d/a       Pinnacle vor dem Spiel (falls vorhanden)
    avg_h/d/a, max_h/d/a
    close_h/d/a     Schlussquote (Pinnacle Closing, sonst Avg Closing)
    open_o25/u25, close_o25/u25
"""
from __future__ import annotations

import io
import time
from pathlib import Path

import numpy as np
import pandas as pd

from .config import DATA_DIR

FD_URL = "https://www.football-data.co.uk/mmz4281/{season}/{league}.csv"

_COLS = {
    "pin": ("PSH", "PSD", "PSA"),
    "avg": ("AvgH", "AvgD", "AvgA"),
    "b365": ("B365H", "B365D", "B365A"),
    "max": ("MaxH", "MaxD", "MaxA"),
    "pinc": ("PSCH", "PSCD", "PSCA"),
    "avgc": ("AvgCH", "AvgCD", "AvgCA"),
}
_OU = {
    "open": [("P>2.5", "P<2.5"), ("Avg>2.5", "Avg<2.5"), ("B365>2.5", "B365<2.5")],
    "close": [("PC>2.5", "PC<2.5"), ("AvgC>2.5", "AvgC<2.5"), ("B365C>2.5", "B365C<2.5")],
}


def season_codes(start_year: int, end_year: int) -> list[str]:
    """season_codes(2019, 2024) -> ['1920', '2021', ..., '2425']"""
    return [f"{y % 100:02d}{(y + 1) % 100:02d}" for y in range(start_year, end_year + 1)]


def _cache_path(league: str, season: str) -> Path:
    return DATA_DIR / "raw" / f"{league}_{season}.csv"


def fetch_season(league: str, season: str, refresh: bool = False, max_age_h: float = 12) -> pd.DataFrame:
    """Lädt eine Saison (mit lokalem Cache). Laufende Saison wird nach max_age_h neu geladen."""
    import requests

    path = _cache_path(league, season)
    fresh = path.exists() and (time.time() - path.stat().st_mtime) < max_age_h * 3600
    if path.exists() and not refresh and (fresh or not _is_current(season)):
        raw = pd.read_csv(path, encoding="latin-1")
    else:
        resp = requests.get(FD_URL.format(season=season, league=league), timeout=30)
        resp.raise_for_status()
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(resp.content)
        raw = pd.read_csv(io.BytesIO(resp.content), encoding="latin-1")
    return normalize(raw, league, season)


def _is_current(season: str) -> bool:
    today = pd.Timestamp.today()
    start = 2000 + int(season[:2])
    return start == (today.year if today.month >= 7 else today.year - 1)


def load_history(leagues: list[str], seasons: list[str], refresh: bool = False) -> pd.DataFrame:
    frames = []
    for lg in leagues:
        for s in seasons:
            try:
                frames.append(fetch_season(lg, s, refresh=refresh))
            except Exception as exc:  # fehlende Saison ist kein Abbruchgrund
                print(f"[data] {lg} {s} übersprungen: {exc}")
    if not frames:
        raise RuntimeError("Keine Daten geladen.")
    return pd.concat(frames, ignore_index=True).sort_values(["date", "league", "home"]).reset_index(drop=True)


def _first(raw: pd.DataFrame, cols: tuple[str, ...]) -> np.ndarray | None:
    if all(c in raw.columns for c in cols):
        return raw[list(cols)].to_numpy(dtype=float)
    return None


def normalize(raw: pd.DataFrame, league: str, season: str, bet_price: str | None = None) -> pd.DataFrame:
    import os

    bet_price = bet_price or os.getenv("JARVIS_BET_PRICE", "avg")
    raw = raw.dropna(subset=["HomeTeam", "AwayTeam"]).copy()
    out = pd.DataFrame({
        "date": pd.to_datetime(raw["Date"], dayfirst=True, errors="coerce"),
        "league": league,
        "season": season,
        "home": raw["HomeTeam"].astype(str).str.strip(),
        "away": raw["AwayTeam"].astype(str).str.strip(),
        "hg": pd.to_numeric(raw.get("FTHG"), errors="coerce"),
        "ag": pd.to_numeric(raw.get("FTAG"), errors="coerce"),
    })
    n = len(raw)
    nan3 = np.full((n, 3), np.nan)
    blocks = {k: _first(raw, v) for k, v in _COLS.items()}
    pin = blocks["pin"] if blocks["pin"] is not None else nan3
    avg = blocks["avg"] if blocks["avg"] is not None else (blocks["b365"] if blocks["b365"] is not None else nan3)
    mx = blocks["max"] if blocks["max"] is not None else avg
    close = blocks["pinc"] if blocks["pinc"] is not None else (blocks["avgc"] if blocks["avgc"] is not None else nan3)
    # fehlende Schlussquoten: Pinnacle-Eröffnung als Näherung
    close = np.where(np.isnan(close), pin, close)
    # Höchstquote mit Ausreißer-Deckel (wie live): max. 12 % über dem Durchschnitt
    tol = float(os.getenv("JARVIS_OUTLIER_TOL", "0.12"))
    mx = np.where(np.isnan(avg), mx, np.minimum(mx, avg * (1 + tol)))
    chosen = {"avg": avg, "pinnacle": np.where(np.isnan(pin), avg, pin), "max": mx}[bet_price]
    for name, arr in (("open", chosen), ("pin", pin), ("avg", avg), ("max", mx), ("close", close)):
        for i, s in enumerate("hda"):
            out[f"{name}_{s}"] = arr[:, i]
    for kind, options in _OU.items():
        arr = np.full((n, 2), np.nan)
        for cols in options:
            got = _first(raw, cols)
            if got is not None:
                arr = np.where(np.isnan(arr), got, arr)
        out[f"{kind}_o25"], out[f"{kind}_u25"] = arr[:, 0], arr[:, 1]
    out = out.dropna(subset=["date"])
    return out.reset_index(drop=True)


# --------------------------------------------------------------------------- synthetisch
def synthetic_league(
    n_teams: int = 20,
    seasons: int = 3,
    seed: int = 7,
    open_noise: float = 0.25,
    close_noise: float = 0.06,
    margin: float = 0.05,
    league: str = "SYN",
) -> pd.DataFrame:
    """Simulierte Liga mit bekannter Wahrheit.

    Die Eröffnungsquoten sind bewusst verrauscht (open_noise), die Schlussquoten
    nah an der Wahrheit. Damit lässt sich prüfen, ob die Pipeline Value findet,
    CLV korrekt misst und nichts aus der Zukunft liest. Ergebnisse auf
    synthetischen Daten sind KEIN Beleg für Gewinne im echten Markt.
    """
    from .models.dixon_coles import score_matrix, markets_from_matrix

    rng = np.random.default_rng(seed)
    teams = [f"Team {chr(65 + i)}" for i in range(n_teams)]
    att = rng.normal(0, 0.30, n_teams)
    dfn = rng.normal(0, 0.25, n_teams)
    home_adv, rho, base = 0.25, -0.06, 0.15
    rows = []
    day = pd.Timestamp("2021-08-07")
    for s in range(seasons):
        fixtures = [(h, a) for h in range(n_teams) for a in range(n_teams) if h != a]
        rng.shuffle(fixtures)
        per_round = n_teams // 2
        for r in range(0, len(fixtures), per_round):
            att += rng.normal(0, 0.015, n_teams)  # Form driftet
            dfn += rng.normal(0, 0.012, n_teams)
            for h, a in fixtures[r:r + per_round]:
                lam = np.exp(base + home_adv + att[h] - dfn[a])
                mu = np.exp(base + att[a] - dfn[h])
                m = score_matrix(lam, mu, rho)
                mk = markets_from_matrix(m)
                p = np.array([mk["H"], mk["D"], mk["A"]])
                idx = rng.choice(m.size, p=(m / m.sum()).ravel())
                hg, ag = divmod(idx, m.shape[1])
                open_odds = _noisy_odds(p, open_noise, margin, rng)
                pin_odds = _noisy_odds(p, open_noise * 0.8, margin / 2, rng)
                close_odds = _noisy_odds(p, close_noise, margin / 2, rng)
                pou = np.array([mk["O25"], mk["U25"]])
                o_ou = _noisy_odds(pou, open_noise, margin, rng)
                c_ou = _noisy_odds(pou, close_noise, margin / 2, rng)
                row = {"date": day, "league": league, "season": f"S{s + 1}", "home": teams[h],
                       "away": teams[a], "hg": int(hg), "ag": int(ag),
                       "true_h": p[0], "true_d": p[1], "true_a": p[2]}
                for i, x in enumerate("hda"):
                    row[f"open_{x}"] = open_odds[i]
                    row[f"avg_{x}"] = open_odds[i]
                    row[f"pin_{x}"] = pin_odds[i]
                    row[f"max_{x}"] = open_odds[i] * (1 + rng.uniform(0, 0.03))
                    row[f"close_{x}"] = close_odds[i]
                row.update(open_o25=o_ou[0], open_u25=o_ou[1], close_o25=c_ou[0], close_u25=c_ou[1])
                rows.append(row)
            day += pd.Timedelta(days=7)
        day += pd.Timedelta(days=70)
    return pd.DataFrame(rows)


def _noisy_odds(p: np.ndarray, noise: float, margin: float, rng: np.random.Generator) -> np.ndarray:
    logit = np.log(p) + rng.normal(0, noise, len(p))
    q = np.exp(logit)
    q = q / q.sum() * (1 + margin)
    return np.round(1.0 / q, 2).clip(1.01, 100)
