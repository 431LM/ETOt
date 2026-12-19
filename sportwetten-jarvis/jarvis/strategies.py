"""Aus Vorhersagen werden Wett-Kandidaten (Legs) und daraus Wetten der fünf Strategien.

Strategien (je ein eigenes virtuelles Konto, wie im MVP):
    Einzelwetten   – 1X2, moderate Quoten, beste Kante pro Spiel
    Value Bets     – alle Märkte (1X2, Über/Unter 2,5) mit positiver Kante
    2er-Kombis     – zwei Value-Legs aus verschiedenen Spielen
    10er-Kombis    – zehn Value-Legs (hohe Varianz, Mini-Einsatz)
    Serien/System  – System 2 aus 3 über die drei besten Legs
Einsatz: Bruchteil-Kelly, gedeckelt. Kein Martingale, keine Erhöhung nach Verlust.
"""
from __future__ import annotations

from itertools import combinations

import numpy as np
import pandas as pd

from .config import JarvisConfig
from .market import devig, kelly_fraction

STRATEGIES = ["Einzelwetten", "Value Bets", "2er-Kombis", "10er-Kombis", "Serien/System"]

SELECTIONS = {
    "H": ("p_h", "open_h", ("close_h", "close_d", "close_a"), 0, "1x2"),
    "D": ("p_d", "open_d", ("close_h", "close_d", "close_a"), 1, "1x2"),
    "A": ("p_a", "open_a", ("close_h", "close_d", "close_a"), 2, "1x2"),
    "O25": ("p_o25", "open_o25", ("close_o25", "close_u25"), 0, "ou"),
    "U25": ("p_u25", "open_u25", ("close_o25", "close_u25"), 1, "ou"),
}
LABEL = {"H": "Heimsieg", "D": "Remis", "A": "Auswärtssieg", "O25": "Über 2,5", "U25": "Unter 2,5"}


def _won(sel: str, hg, ag) -> float:
    if pd.isna(hg) or pd.isna(ag):
        return np.nan
    return float({"H": hg > ag, "D": hg == ag, "A": hg < ag, "O25": hg + ag > 2.5, "U25": hg + ag < 2.5}[sel])


def build_legs(preds: pd.DataFrame, cfg: JarvisConfig) -> pd.DataFrame:
    """Alle Auswahlmöglichkeiten mit Modell-Wahrscheinlichkeit, Quote, Kante, fairer Schlusswahrscheinlichkeit."""
    rows = []
    r = cfg.risk
    for _, m in preds.iterrows():
        match_id = f"{m['date']:%Y-%m-%d}|{m['league']}|{m['home']}|{m['away']}"
        for sel, (pcol, ocol, ccols, ci, market) in SELECTIONS.items():
            p, odds = m.get(pcol), m.get(ocol)
            if p is None or odds is None or not np.isfinite(odds) or not np.isfinite(p):
                continue
            if not (r.min_odds <= odds <= r.max_odds):
                continue
            close_p = np.nan
            try:
                co = [float(m[c]) for c in ccols]
                if all(np.isfinite(co)) and min(co) > 1:
                    close_p = devig(co, "power")[ci]
            except (KeyError, ValueError):
                pass
            rows.append({
                "match_id": match_id, "date": m["date"], "league": m["league"],
                "home": m["home"], "away": m["away"], "selection": sel, "market": market,
                "p": float(p), "odds": float(odds), "edge": float(p * odds - 1),
                "close_p": close_p, "won": _won(sel, m.get("hg"), m.get("ag")),
                "book": m.get(f"book_{sel.lower()}") if market == "1x2" else None,
            })
    return pd.DataFrame(rows)


def _stake(p: float, odds: float, balance: float, cfg: JarvisConfig, mult: float = 1.0) -> float:
    r = cfg.risk
    f = kelly_fraction(p, odds) * r.kelly_fraction * mult
    f = min(f, r.max_stake_pct)
    if f < r.min_stake_pct * mult or f <= 0:
        return 0.0
    return round(balance * f, 2)


def _bet(strategy: str, legs: list[dict], stake: float) -> dict:
    odds = float(np.prod([l["odds"] for l in legs]))
    p = float(np.prod([l["p"] for l in legs]))
    cps = [l["close_p"] for l in legs]
    close_p = float(np.prod(cps)) if all(np.isfinite(cps)) else np.nan
    won = [l["won"] for l in legs]
    result = np.nan if any(pd.isna(w) for w in won) else float(all(w == 1 for w in won))
    return {
        "strategy": strategy, "date": legs[0]["date"], "n_legs": len(legs),
        "legs": [{k: l.get(k) for k in ("match_id", "league", "home", "away", "selection", "odds", "p", "edge", "book")}
                 for l in legs],
        "desc": " + ".join(f"{l['home']}–{l['away']}: {LABEL[l['selection']]} @{l['odds']:.2f}"
                           + (f" ({l['book']})" if isinstance(l.get("book"), str) else "") for l in legs),
        "odds": odds, "p": p, "edge": p * odds - 1, "stake": stake,
        "clv": odds * close_p - 1 if np.isfinite(close_p) else np.nan,
        "won": result,
    }


def generate_bets(legs: pd.DataFrame, balances: dict[str, float], cfg: JarvisConfig,
                  multipliers: dict[str, float] | None = None, edge_thresholds: dict[str, float] | None = None) -> list[dict]:
    """Wetten eines Tages für alle Strategien. `multipliers` (0..1) kommen vom Lern-/Gate-Modul."""
    if legs.empty:
        return []
    s = cfg.strategy
    mult = {k: 1.0 for k in STRATEGIES} | (multipliers or {})
    thr = {k: s.min_edge for k in STRATEGIES} | (edge_thresholds or {})
    bets: list[dict] = []
    legs = legs.sort_values("edge", ascending=False)

    def best_per_match(df):
        return df.drop_duplicates("match_id")

    def add(strategy, leg_list, stake_fn):
        stake = stake_fn()
        bets.append(_bet(strategy, leg_list, stake))

    # 1) Einzelwetten
    st = "Einzelwetten"
    cand = best_per_match(legs[(legs.market == "1x2") & (legs.odds <= s.single_max_odds) & (legs.edge >= thr[st])])
    for l in cand.to_dict("records"):
        add(st, [l], lambda l=l: _stake(l["p"], l["odds"], balances[st], cfg, mult[st]))

    # 2) Value Bets: beste Kante je Spiel und Markt
    st = "Value Bets"
    cand = legs[legs.edge >= thr[st]].drop_duplicates(["match_id", "market"])
    for l in cand.to_dict("records"):
        add(st, [l], lambda l=l: _stake(l["p"], l["odds"], balances[st], cfg, mult[st]))

    combo_pool = best_per_match(legs[legs.edge >= max(s.combo_min_leg_edge, 0)]).to_dict("records")

    # 3) 2er-Kombis: disjunkte Paare der besten Legs, max. 2 pro Tag
    st = "2er-Kombis"
    for i in range(0, min(len(combo_pool) // 2, 2) * 2, 2):
        pair = combo_pool[i:i + 2]
        p, o = pair[0]["p"] * pair[1]["p"], pair[0]["odds"] * pair[1]["odds"]
        if p * o - 1 >= thr[st]:
            add(st, pair, lambda p=p, o=o: _stake(p, o, balances[st], cfg, mult[st]))

    # 4) 10er-Kombi
    st = "10er-Kombis"
    if len(combo_pool) >= s.acca_legs:
        acc = combo_pool[:s.acca_legs]
        p, o = float(np.prod([l["p"] for l in acc])), float(np.prod([l["odds"] for l in acc]))
        if p * o - 1 >= thr[st]:
            add(st, acc, lambda: round(balances[st] * cfg.risk.min_stake_pct * mult[st], 2))

    # 5) System 2 aus 3
    st = "Serien/System"
    if len(combo_pool) >= s.system_legs:
        trio = combo_pool[:s.system_legs]
        for a, b in combinations(trio, 2):
            p, o = a["p"] * b["p"], a["odds"] * b["odds"]
            if p * o - 1 >= thr[st]:
                add(st, [a, b], lambda p=p, o=o: _stake(p, o, balances[st], cfg, mult[st]) / 3)

    # Tages-Exposure je Konto begrenzen
    for st in STRATEGIES:
        own = [b for b in bets if b["strategy"] == st]
        total = sum(b["stake"] for b in own)
        cap = balances[st] * cfg.risk.max_daily_exposure_pct
        if total > cap > 0:
            for b in own:
                b["stake"] = round(b["stake"] * cap / total, 2)
    return bets


def settle(bet: dict) -> float:
    """Gewinn/Verlust einer abgerechneten Wette (0 bei offen)."""
    if pd.isna(bet["won"]) or bet["stake"] <= 0:
        return 0.0
    return bet["stake"] * (bet["odds"] - 1) if bet["won"] == 1 else -bet["stake"]
