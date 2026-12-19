"""Surebets (Arbitrage): das Einzige im Sportwetten-Bereich, das rechnerisch sicheren Gewinn liefert.

Prinzip: Für jeden Ausgang die beste Quote über alle Buchmacher nehmen.
Ist  S = Σ 1/Quote_i < 1,  ergibt der Einsatz  T · (1/Quote_i) / S  auf jeden Ausgang
in JEDEM Fall die Auszahlung T / S  ->  Gewinn T · (1/S − 1), egal wie das Spiel ausgeht.

Rechnerisch sicher ist das nur unter diesen Bedingungen (die Software prüft, was sie kann,
den Rest musst du beachten):
  * Alle Einsätze werden zu genau diesen Quoten angenommen (Quoten ändern sich in Minuten).
  * Kein Buchmacher storniert ("palpable error") oder begrenzt den Einsatz.
  * Gleiche Abrechnungsregeln (90 Minuten, Verschiebung/Abbruch) bei allen Anbietern.
  * Börsen-Kommission ist eingerechnet (Betfair, Smarkets, Matchbook).
Buchmacher limitieren Konten, die regelmäßig Surebets spielen. Margen liegen meist bei 0,5–3 %.
"""
from __future__ import annotations

import math
import os
from itertools import product

import pandas as pd

from .config import LEAGUES, ODDS_API_KEY

EXCHANGE_COMMISSION = {"betfair_ex_eu": 0.05, "betfair_ex_uk": 0.05, "betfair_ex_au": 0.05,
                       "matchbook": 0.02, "smarkets": 0.02}


def effective_odds(price: float, bookmaker: str) -> float:
    """Quote nach Börsen-Kommission auf den Nettogewinn."""
    c = EXCHANGE_COMMISSION.get(bookmaker, 0.0)
    return 1 + (price - 1) * (1 - c)


OUTLIER_TOL = float(os.getenv("JARVIS_OUTLIER_TOL", "0.12"))


def plausible(price: float, median: float, tol: float = OUTLIER_TOL) -> bool:
    """Quoten weit über dem Median aller Buchmacher sind fast immer veraltet oder Fehler (werden storniert)."""
    return price <= median * (1 + tol)


def allowed_bookmakers() -> set[str] | None:
    """JARVIS_BOOKMAKERS=bet365,tipico_de,... -> nur Buchmacher, bei denen du ein Konto hast."""
    raw = os.getenv("JARVIS_BOOKMAKERS", "").strip()
    return {b.strip() for b in raw.split(",") if b.strip()} or None


def stake_plan(odds: list[float], total: float, step: float = 0.5) -> dict:
    """Einsätze auf `step` € gerundet, so dass der schlechteste Fall maximal ist."""
    s = sum(1 / o for o in odds)
    ideal = [total / (o * s) for o in odds]
    best = None
    # jede Rundung (ab/auf) je Ausgang testen – bei 2–3 Ausgängen trivial
    for choice in product(*[(math.floor(x / step) * step, math.ceil(x / step) * step) for x in ideal]):
        if min(choice) <= 0:
            continue
        stake = sum(choice)
        worst = min(c * o for c, o in zip(choice, odds)) - stake
        if best is None or worst > best["gewinn_min"]:
            best = {"einsaetze": list(choice), "gesamteinsatz": stake, "gewinn_min": worst,
                    "gewinn_max": max(c * o for c, o in zip(choice, odds)) - stake}
    return best


def _medians(ev: dict) -> dict[tuple, float]:
    import statistics
    home, away = ev["home_team"], ev["away_team"]
    vals: dict[tuple, list[float]] = {}
    for bm in ev.get("bookmakers", []):
        for mk in bm.get("markets", []):
            for o in mk.get("outcomes", []):
                if mk["key"] == "h2h":
                    key = ("1X2", "1" if o["name"] == home else "2" if o["name"] == away else "X")
                elif mk["key"] == "totals":
                    key = (f"Tore {o.get('point')}", "Über" if o["name"] == "Over" else "Unter")
                else:
                    continue
                vals.setdefault(key, []).append(float(o["price"]))
    return {k: statistics.median(v) for k, v in vals.items() if len(v) >= 3}


def find_in_event(ev: dict, books: set[str] | None = None, min_profit: float = 0.0) -> list[dict]:
    home, away = ev["home_team"], ev["away_team"]
    best: dict[tuple, tuple[float, float, str]] = {}  # (markt, ausgang) -> (eff. quote, quote, buchmacher)
    med = _medians(ev)
    for bm in ev.get("bookmakers", []):
        if books and bm["key"] not in books:
            continue
        for mk in bm.get("markets", []):
            for o in mk.get("outcomes", []):
                if mk["key"] == "h2h":
                    key = ("1X2", "1" if o["name"] == home else "2" if o["name"] == away else "X")
                elif mk["key"] == "totals":
                    key = (f"Tore {o.get('point')}", "Über" if o["name"] == "Over" else "Unter")
                else:
                    continue
                eff = effective_odds(float(o["price"]), bm["key"])
                if key in med and not plausible(float(o["price"]), med[key]):
                    continue
                if key not in best or eff > best[key][0]:
                    best[key] = (eff, float(o["price"]), bm.get("title", bm["key"]))
    out = []
    markets = {"1X2": ["1", "X", "2"]}
    for k in best:
        if k[0].startswith("Tore"):
            markets[k[0]] = ["Über", "Unter"]
    for market, outcomes in markets.items():
        if not all((market, x) in best for x in outcomes):
            continue
        legs = [best[(market, x)] for x in outcomes]
        s = sum(1 / l[0] for l in legs)
        profit = 1 / s - 1
        if profit > min_profit:
            out.append({
                "spiel": f"{home} – {away}", "anstoss": ev.get("commence_time"), "markt": market,
                "gewinn_pct": profit, "summe_implizit": s,
                "beine": [{"ausgang": x, "quote": l[1], "quote_netto": l[0], "buchmacher": l[2]}
                          for x, l in zip(outcomes, legs)],
            })
    return out


def scan(leagues: list[str], api_key: str | None = None, regions: str | None = None,
         min_profit: float = 0.0, say=print, events: dict[str, list[dict]] | None = None) -> list[dict]:
    """Live-Scan über The Odds API. Kosten im Gratis-Tarif: 1 Abfrage je Liga × Region × Markt."""
    import requests

    key = api_key or ODDS_API_KEY
    if not key and not events:
        raise RuntimeError("ODDS_API_KEY fehlt (kostenlos auf the-odds-api.com).")
    regions = regions or os.getenv("JARVIS_ODDS_REGIONS", "eu")
    markets = os.getenv("JARVIS_ODDS_MARKETS", "h2h")
    books = allowed_bookmakers()
    found = []
    for lg in leagues:
        if events and lg in events:  # bereits geladene Quoten wiederverwenden
            for ev in events[lg]:
                for a in find_in_event(ev, books, min_profit):
                    found.append({"liga": lg, **a})
            continue
        r = requests.get(f"https://api.the-odds-api.com/v4/sports/{LEAGUES[lg][1]}/odds", timeout=30, params={
            "apiKey": key, "regions": regions, "markets": markets, "oddsFormat": "decimal"})
        if r.status_code != 200:
            say(f"  {lg}: HTTP {r.status_code} {r.text[:120]}")
            continue
        say(f"  {lg}: {len(r.json())} Spiele, Restkontingent: {r.headers.get('x-requests-remaining', '?')}")
        for ev in r.json():
            for a in find_in_event(ev, books, min_profit):
                found.append({"liga": lg, **a})
    return sorted(found, key=lambda a: -a["gewinn_pct"])


def historical_frequency(df: pd.DataFrame) -> dict:
    """Wie oft gab es in football-data-Historie eine 1X2-Surebet über die Höchstquoten (MaxH/D/A)?

    Hinweis: Höchstquoten stammen aus verschiedenen Zeitpunkten – die echte Häufigkeit ist geringer.
    """
    d = df.dropna(subset=["max_h", "max_d", "max_a"])
    s = 1 / d.max_h + 1 / d.max_d + 1 / d.max_a
    arb = s < 1
    return {"spiele": int(len(d)), "surebets": int(arb.sum()), "anteil": float(arb.mean()) if len(d) else 0.0,
            "median_gewinn": float((1 / s[arb] - 1).median()) if arb.any() else 0.0}
