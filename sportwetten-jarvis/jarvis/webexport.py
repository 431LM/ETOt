"""Erzeugt site.json für die JARVIS-Webseite (GitHub Pages): Portfolio, Spiele, Quoten, Prognosen, Picks, Surebets."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pandas as pd

from .brain import Brain, _clean
from .config import LEAGUES
from .strategies import LABEL, STRATEGIES


def _thought(f: dict, picks: list[dict], status: dict[str, str]) -> str:
    """Ein Satz, wie JARVIS das Spiel sieht – aus den Modellzahlen, nicht erfunden."""
    h, a = f["home"], f["away"]
    names = {"h": h, "d": "Remis", "a": a}
    fav = max("hda", key=lambda k: f.get(f"p_{k}") or 0)
    parts = [f"Markt und Modell sehen {names[fav] if fav != 'd' else 'ein Remis'} vorn "
             f"({f.get(f'p_{fav}', 0):.0%})."]
    if f.get("xg_h") is not None:
        parts.append(f"Erwartete Tore {f['xg_h']:.1f}:{f['xg_a']:.1f}.")
    dc, mk = f.get(f"dc_{fav}"), f.get(f"mkt_{fav}")
    if dc and mk and abs(dc - mk) > 0.04:
        parts.append(f"Dixon-Coles weicht ab ({dc:.0%} statt {mk:.0%}) – zählt aber kaum, der Markt war historisch genauer.")
    mine = [p for p in picks if any(l["home"] == h and l["away"] == a for l in p["legs"]) and p["n_legs"] == 1]
    if mine:
        p = max(mine, key=lambda x: x["edge"])
        l = p["legs"][0]
        parts.append(f"Bestquote {l['odds']:.2f} für {LABEL[l['selection']]} liegt {p['edge']:+.1%} über fair "
                     f"→ {p['strategy']} ({status.get(p['strategy'], '')}).")
    else:
        best = max("hda", key=lambda k: (f.get(f"edge_{k}") or -9))
        e = f.get(f"edge_{best}")
        parts.append("Keine Quote mit genug Vorsprung – kein Tipp." if e is None or e < 0.02 else
                     f"Leichter Vorteil bei {names[best]} ({e:+.1%}), unter der gelernten Schwelle.")
    return " ".join(parts)


def build_site(brain: Brain, leagues: list[str]) -> dict:
    fixtures = [f for f in brain.load_json("latest_fixtures.json", []) if f["league"] in leagues]
    picks = [p for p in brain.value_bets() if all(l["league"] in leagues for l in p["legs"])]
    status = dict(brain.learner.status)
    for f in fixtures:
        for k in "hda":
            p, o = f.get(f"p_{k}"), f.get(f"max_{k}")
            f[f"edge_{k}"] = p * o - 1 if p and o else None
            f[f"fair_{k}"] = 1 / p if p else None
        f["gedanke"] = _thought(f, picks, status)
    fixtures.sort(key=lambda f: f.get("kickoff") or "")

    bets = brain.ledger.bets()
    if len(bets):
        bets = bets[bets["legs"].map(lambda s: all(l["league"] in leagues for l in json.loads(s)))]
    open_b = bets[bets.status == "offen"] if len(bets) else bets
    done_b = bets[bets.status != "offen"].head(40) if len(bets) else bets
    cols = ["strategy", "match_date", "description", "odds", "p", "edge", "stake", "status", "profit", "clv", "gate_status"]

    bal = brain.ledger.balances()
    hist = brain.load_json("portfolio_history.json", [])
    now = pd.Timestamp.now(tz="Europe/Berlin")
    hist.append({"t": now.isoformat(timespec="minutes"), "gesamt": round(sum(bal.values()), 2)})
    hist = hist[-400:]
    brain.save_json("portfolio_history.json", hist)

    ratings = {lg: brain.team_ratings(lg, 25) for lg in leagues}
    surebets = [s for s in brain.load_json("latest_surebets.json", []) if s.get("liga") in leagues]
    return _clean({
        "stand": now.isoformat(timespec="minutes"),
        "ligen": {lg: LEAGUES[lg][0] for lg in leagues},
        "portfolio": {"konten": bal, "gesamt": sum(bal.values()), "start": brain.cfg.starting_bankroll,
                      "verlauf": hist, "offen": len(open_b), "abgerechnet": int((bets.status != "offen").sum()) if len(bets) else 0,
                      "einsatz_offen": float(open_b["stake"].sum()) if len(open_b) else 0.0},
        "gate": {s: {"status": status.get(s), "schwelle": brain.learner.thresholds.get(s),
                     **{k: v for k, v in brain.learner.report.get(s, {}).items() if k != "status"}} for s in STRATEGIES},
        "offene_wetten": open_b[cols].to_dict("records") if len(open_b) else [],
        "letzte_wetten": done_b[cols].to_dict("records") if len(done_b) else [],
        "spiele": fixtures,
        "picks": [p for p in picks if p["stake"] > 0],
        "surebets": surebets,
        "backtest": brain.load_json("backtest_summary.json", {}),
        "backtest_verlauf": brain.load_json("backtest_equity.json", []),
        "ratings": ratings,
        "blend": brain.predictor.blend_1x2.describe() if brain.predictor else None,
    })


def export(path: Path, leagues: list[str], brain: Brain | None = None) -> Path:
    brain = brain or Brain()
    site = build_site(brain, leagues)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(site, ensure_ascii=False, separators=(",", ":"), default=str), encoding="utf-8")
    return path
