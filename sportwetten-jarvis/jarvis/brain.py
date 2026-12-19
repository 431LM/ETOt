"""Gemeinsamer Zustand für Chat, API und Dashboard: was weiß Jarvis gerade?"""
from __future__ import annotations

import json
import pickle
from pathlib import Path

import numpy as np
import pandas as pd

from .config import DATA_DIR, LEAGUES, JarvisConfig
from .ledger import Ledger
from .learning import StrategyLearner
from .predictor import Predictor

STATE = DATA_DIR / "state"


def _clean(o):
    if isinstance(o, dict):
        return {k: _clean(v) for k, v in o.items()}
    if isinstance(o, (list, tuple)):
        return [_clean(v) for v in o]
    if isinstance(o, (np.floating, float)):
        return None if not np.isfinite(o) else round(float(o), 4)
    if isinstance(o, np.integer):
        return int(o)
    if isinstance(o, pd.Timestamp):
        return o.isoformat()
    return o


class Brain:
    def __init__(self, cfg: JarvisConfig | None = None, state_dir: Path | None = None):
        self.cfg = cfg or JarvisConfig()
        self.dir = state_dir or STATE
        self.dir.mkdir(parents=True, exist_ok=True)
        self.ledger = Ledger(self.dir / "ledger.sqlite", self.cfg)
        self.predictor = Predictor.load(self.dir / "predictor.pkl")
        self.learner = self._load_pickle("learner.pkl") or StrategyLearner(cfg=self.cfg)

    def _load_pickle(self, name):
        p = self.dir / name
        if p.exists():
            with open(p, "rb") as fh:
                return pickle.load(fh)
        return None

    def save_learner(self) -> None:
        with open(self.dir / "learner.pkl", "wb") as fh:
            pickle.dump(self.learner, fh)

    def save_json(self, name: str, obj) -> None:
        (self.dir / name).write_text(json.dumps(_clean(obj), ensure_ascii=False, indent=1), encoding="utf-8")

    def load_json(self, name: str, default=None):
        p = self.dir / name
        return json.loads(p.read_text(encoding="utf-8")) if p.exists() else default

    # ---------------------------------------------------------------- tools (auch für ChatGPT)
    def value_bets(self, strategy: str | None = None, only_staked: bool = False) -> list[dict]:
        picks = self.load_json("latest_picks.json", [])
        if strategy:
            picks = [p for p in picks if p["strategy"] == strategy]
        if only_staked:
            picks = [p for p in picks if p["stake"] > 0]
        return picks

    def bankroll(self) -> dict:
        bal = self.ledger.balances()
        b = self.ledger.bets()
        return _clean({
            "konten": bal, "gesamt": sum(bal.values()), "start": self.cfg.starting_bankroll,
            "offene_wetten": int((b.status == "offen").sum()) if len(b) else 0,
            "abgerechnet": int((b.status != "offen").sum()) if len(b) else 0,
        })

    def strategy_report(self) -> dict:
        return _clean({"live": self.learner.report, "status": self.learner.status,
                       "schwellen": self.learner.thresholds,
                       "backtest": self.load_json("backtest_summary.json", None)})

    def team_ratings(self, league: str = "D1", top: int = 25) -> list[dict]:
        if not self.predictor or league not in self.predictor.dc:
            return []
        dc = self.predictor.dc[league].ratings().head(top)
        elo = self.predictor.elo.get(league)
        dc["elo"] = dc["team"].map(lambda t: elo.rating(t) if elo else np.nan)
        return _clean(dc.to_dict("records"))

    def match_analysis(self, league: str, home: str, away: str) -> dict:
        if not self.predictor or league not in self.predictor.dc:
            return {"fehler": f"Kein trainiertes Modell für {league}. Erst 'python -m jarvis train' ausführen."}
        dc = self.predictor.dc[league]
        known = dc.teams
        from .odds_api import match_team
        h, a = match_team(home, known), match_team(away, known)
        p = dc.predict(h, a)
        e = self.predictor.elo[league].predict(h, a) if league in self.predictor.elo else {}
        return _clean({"heim": h, "auswaerts": a, "bekannt": [h in known, a in known],
                       "dixon_coles": p, "elo": e, "blend_gewichte": self.predictor.blend_1x2.describe()})

    def recent_events(self, limit: int = 20) -> list[dict]:
        return _clean(self.ledger.events(limit).to_dict("records"))

    def open_bets(self) -> list[dict]:
        return _clean(self.ledger.bets("offen").drop(columns=["legs"]).to_dict("records"))

    def leagues(self) -> dict:
        return {k: v[0] for k, v in LEAGUES.items()}
