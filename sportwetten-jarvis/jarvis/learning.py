"""Selbstlernende Steuerung: welche Strategie bekommt wie viel Einsatz, ab welcher Kante?

Grundsatz (wie das Strategie-Gate im ETOt-Hauptprojekt): Einsatz folgt Evidenz.
Jede Strategie spielt immer mit – gesperrte Strategien als "Schattenwetten" mit
Einsatz 0. So sammelt Jarvis weiter Belege und kann eine Strategie später
wieder freigeben, ohne Geld zu riskieren.

Primäre Kennzahl ist der Closing Line Value (CLV): Er ist nach ~150 Wetten
aussagekräftig, der reine Gewinn erst nach vielen Tausend.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from .config import JarvisConfig
from .strategies import STRATEGIES

EDGE_GRID = [0.02, 0.03, 0.05, 0.08, 0.12]
STATUS_MULT = {"LERNT": 0.5, "BEOBACHTEN": 0.5, "FREIGEGEBEN": 1.0, "GESPERRT": 0.0}


def mean_ci(x: np.ndarray, z: float = 1.96) -> tuple[float, float, float]:
    x = np.asarray(x, dtype=float)
    x = x[np.isfinite(x)]
    if len(x) < 2:
        return (float(x.mean()) if len(x) else np.nan, np.nan, np.nan)
    m, se = x.mean(), x.std(ddof=1) / np.sqrt(len(x))
    return float(m), float(m - z * se), float(m + z * se)


def flat_returns(bets: pd.DataFrame) -> np.ndarray:
    """Rendite je 1 € Einsatz – unabhängig vom tatsächlichen (evtl. 0) Einsatz."""
    return np.where(bets["won"] == 1, bets["odds"] - 1, -1.0)


@dataclass
class StrategyLearner:
    cfg: JarvisConfig = field(default_factory=JarvisConfig)
    thresholds: dict[str, float] = field(default_factory=dict)
    status: dict[str, str] = field(default_factory=dict)
    report: dict[str, dict] = field(default_factory=dict)

    def __post_init__(self):
        for s in STRATEGIES:
            self.thresholds.setdefault(s, self.cfg.strategy.min_edge)
            self.status.setdefault(s, "LERNT")

    def multipliers(self) -> dict[str, float]:
        return {s: STATUS_MULT[self.status[s]] for s in STRATEGIES}

    def update(self, settled: pd.DataFrame) -> None:
        """settled: alle bisher abgerechneten Wetten (inkl. Schattenwetten)."""
        g = self.cfg.gate
        for s in STRATEGIES:
            b = settled[settled["strategy"] == s] if len(settled) else settled
            n = len(b)
            if n == 0:
                self.report[s] = {"n": 0, "status": self.status[s], "schwelle": self.thresholds[s]}
                continue
            ret = flat_returns(b)
            roi, roi_lo, roi_hi = mean_ci(ret)
            clv, clv_lo, clv_hi = mean_ci(b["clv"].to_numpy())
            # Kantenschwelle lernen: höchste untere CLV-Grenze (sonst ROI) über das Raster
            best_t, best_score = self.thresholds[s], -np.inf
            for t in EDGE_GRID:
                sub = b[b["edge"] >= t]
                if len(sub) < 40:
                    continue
                c = mean_ci(sub["clv"].to_numpy())[1]
                score = c if np.isfinite(c) else mean_ci(flat_returns(sub))[1]
                if score > best_score:
                    best_t, best_score = t, score
            self.thresholds[s] = best_t
            # Gate
            has_clv = np.isfinite(clv_lo)
            if n < g.min_bets:
                st = "LERNT"
            elif (has_clv and clv_lo > g.clv_ci_lower_gt) or (not has_clv and roi_lo > g.roi_ci_lower_gt):
                st = "FREIGEGEBEN"
            elif (has_clv and clv_hi < 0) or roi_hi < 0:
                st = "GESPERRT"
            else:
                st = "BEOBACHTEN"
            self.status[s] = st
            self.report[s] = {
                "n": n, "roi_flat": roi, "roi_ci": (roi_lo, roi_hi), "clv": clv, "clv_ci": (clv_lo, clv_hi),
                "trefferquote": float((b["won"] == 1).mean()), "schwelle": best_t, "status": st,
            }

    def apply(self, bets: list[dict]) -> list[dict]:
        """Gelernte Schwellen + Gate-Multiplikatoren auf frisch generierte Wetten anwenden."""
        mult = self.multipliers()
        for b in bets:
            s = b["strategy"]
            b["status_bei_abgabe"] = self.status[s]
            if b["edge"] < self.thresholds[s] or mult[s] == 0:
                b["stake"] = 0.0  # Schattenwette
        return bets
