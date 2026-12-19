"""Dixon-Coles-Modell (1997) mit Zeitgewichtung.

Tore ~ Poisson(lambda) / Poisson(mu) mit Korrektur tau für 0:0, 1:0, 0:1, 1:1.
    log lambda = base + home + att[h] - def[a]
    log mu     = base + att[a] - def[h]
Gewicht eines Spiels: 0.5 ** (Alter / half_life). Fit per L-BFGS mit analytischem Gradienten.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import pandas as pd
from scipy.optimize import minimize
from scipy.stats import poisson

MAX_GOALS = 10


def tau_matrix(lam: float, mu: float, rho: float) -> np.ndarray:
    t = np.ones((2, 2))
    t[0, 0] = 1 - lam * mu * rho
    t[0, 1] = 1 + lam * rho
    t[1, 0] = 1 + mu * rho
    t[1, 1] = 1 - rho
    return t


def score_matrix(lam: float, mu: float, rho: float = 0.0, max_goals: int = MAX_GOALS) -> np.ndarray:
    g = np.arange(max_goals + 1)
    m = np.outer(poisson.pmf(g, lam), poisson.pmf(g, mu))
    m[:2, :2] *= np.clip(tau_matrix(lam, mu, rho), 1e-6, None)
    return m / m.sum()


def markets_from_matrix(m: np.ndarray) -> dict[str, float]:
    g = np.arange(m.shape[0])
    total = g[:, None] + g[None, :]
    return {
        "H": float(np.tril(m, -1).sum()),
        "D": float(np.trace(m)),
        "A": float(np.triu(m, 1).sum()),
        "O25": float(m[total > 2.5].sum()),
        "U25": float(m[total < 2.5].sum()),
        "BTTS": float(m[1:, 1:].sum()),
    }


@dataclass
class DixonColes:
    half_life_days: float = 180.0
    ridge: float = 0.5
    max_age_days: float = 3 * 365
    teams: list[str] = field(default_factory=list)
    att: np.ndarray | None = None
    dfn: np.ndarray | None = None
    home: float = 0.25
    base: float = 0.1
    rho: float = -0.05
    fitted_at: pd.Timestamp | None = None
    n_matches: int = 0

    # ------------------------------------------------------------------ fit
    def fit(self, df: pd.DataFrame, as_of: pd.Timestamp) -> "DixonColes":
        """Fit nur auf Spielen VOR as_of (kein Look-ahead)."""
        d = df[(df["date"] < as_of) & df["hg"].notna() & df["ag"].notna()]
        d = d[(as_of - d["date"]).dt.days <= self.max_age_days]
        if len(d) < 30:
            raise ValueError("zu wenige Spiele für Dixon-Coles")
        old_att = dict(zip(self.teams, self.att)) if self.att is not None else {}
        old_def = dict(zip(self.teams, self.dfn)) if self.dfn is not None else {}
        self.teams = sorted(set(d["home"]) | set(d["away"]))
        idx = {t: i for i, t in enumerate(self.teams)}
        hi = d["home"].map(idx).to_numpy()
        ai = d["away"].map(idx).to_numpy()
        x = d["hg"].to_numpy(dtype=float)
        y = d["ag"].to_numpy(dtype=float)
        age = (as_of - d["date"]).dt.days.to_numpy(dtype=float)
        w = 0.5 ** (age / self.half_life_days)
        n = len(self.teams)

        is00 = (x == 0) & (y == 0)
        is01 = (x == 0) & (y == 1)
        is10 = (x == 1) & (y == 0)
        is11 = (x == 1) & (y == 1)

        def unpack(p):
            return p[:n], p[n:2 * n], p[2 * n], p[2 * n + 1], p[2 * n + 2]

        def nll(p):
            att, dfn, home, base, rho = unpack(p)
            ll_lam = base + home + att[hi] - dfn[ai]
            ll_mu = base + att[ai] - dfn[hi]
            lam, mu = np.exp(ll_lam), np.exp(ll_mu)
            tau = np.ones_like(lam)
            tau[is00] = 1 - lam[is00] * mu[is00] * rho
            tau[is01] = 1 + lam[is01] * rho
            tau[is10] = 1 + mu[is10] * rho
            tau[is11] = 1 - rho
            tau = np.clip(tau, 1e-10, None)
            ll = np.log(tau) + x * ll_lam - lam + y * ll_mu - mu
            f = -np.sum(w * ll) + self.ridge * (np.sum(att ** 2) + np.sum(dfn ** 2))

            # Gradient
            g_lam = x - lam  # d ll / d log lam
            g_mu = y - mu
            g_rho = np.zeros_like(lam)
            g_lam[is00] += -lam[is00] * mu[is00] * rho / tau[is00]
            g_mu[is00] += -lam[is00] * mu[is00] * rho / tau[is00]
            g_rho[is00] = -lam[is00] * mu[is00] / tau[is00]
            g_lam[is01] += lam[is01] * rho / tau[is01]
            g_rho[is01] = lam[is01] / tau[is01]
            g_mu[is10] += mu[is10] * rho / tau[is10]
            g_rho[is10] = mu[is10] / tau[is10]
            g_rho[is11] = -1 / tau[is11]
            g_lam *= w
            g_mu *= w
            g_att = np.zeros(n)
            g_def = np.zeros(n)
            np.add.at(g_att, hi, g_lam)
            np.add.at(g_att, ai, g_mu)
            np.add.at(g_def, ai, -g_lam)
            np.add.at(g_def, hi, -g_mu)
            grad = -np.concatenate([g_att, g_def, [g_lam.sum(), g_lam.sum() + g_mu.sum(), np.sum(w * g_rho)]])
            grad[:n] += 2 * self.ridge * att
            grad[n:2 * n] += 2 * self.ridge * dfn
            return f, grad

        p0 = np.concatenate([  # Warmstart aus dem letzten Fit
            [old_att.get(t, 0.0) for t in self.teams],
            [old_def.get(t, 0.0) for t in self.teams],
            [self.home, self.base, self.rho],
        ])
        bounds = [(-3, 3)] * (2 * n) + [(-1, 1), (-2, 2), (-0.3, 0.3)]
        res = minimize(nll, p0, jac=True, method="L-BFGS-B", bounds=bounds)
        att, dfn, self.home, self.base, self.rho = unpack(res.x)
        self.att, self.dfn = att.copy(), dfn.copy()
        self.fitted_at, self.n_matches = as_of, len(d)
        return self

    # ------------------------------------------------------------------ predict
    def _newcomer(self) -> tuple[float, float]:
        """Unbekanntes Team (Aufsteiger): Stärke des unteren Viertels."""
        return float(np.quantile(self.att, 0.2)), float(np.quantile(self.dfn, 0.2))

    def strengths(self, team: str) -> tuple[float, float]:
        if team in self.teams:
            i = self.teams.index(team)
            return float(self.att[i]), float(self.dfn[i])
        return self._newcomer()

    def expected_goals(self, home: str, away: str) -> tuple[float, float]:
        ah, dh = self.strengths(home)
        aa, da = self.strengths(away)
        return float(np.exp(self.base + self.home + ah - da)), float(np.exp(self.base + aa - dh))

    def predict(self, home: str, away: str) -> dict[str, float]:
        lam, mu = self.expected_goals(home, away)
        out = markets_from_matrix(score_matrix(lam, mu, self.rho))
        out.update(xg_home=lam, xg_away=mu)
        return out

    def ratings(self) -> pd.DataFrame:
        df = pd.DataFrame({"team": self.teams, "angriff": self.att, "abwehr": self.dfn})
        df["staerke"] = df["angriff"] + df["abwehr"]
        return df.sort_values("staerke", ascending=False).reset_index(drop=True)
