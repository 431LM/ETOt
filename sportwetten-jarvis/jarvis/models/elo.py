"""Elo mit Heimvorteil und Tordifferenz-Multiplikator (World-Football-Elo-Stil).

Wird Spiel für Spiel fortgeschrieben: vor dem Spiel vorhersagen, danach updaten.
1X2 nach Davidson: p_H ∝ 10^(d/800), p_A ∝ 10^(-d/800), p_D ∝ nu.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np


@dataclass
class Elo:
    k: float = 20.0
    home_adv: float = 60.0
    nu: float = 0.85
    start: float = 1500.0
    newcomer: float = 1420.0
    ratings: dict[str, float] = field(default_factory=dict)
    games: dict[str, int] = field(default_factory=dict)

    def rating(self, team: str) -> float:
        return self.ratings.get(team, self.newcomer if self.ratings else self.start)

    def diff(self, home: str, away: str) -> float:
        return self.rating(home) + self.home_adv - self.rating(away)

    def predict(self, home: str, away: str) -> dict[str, float]:
        d = self.diff(home, away)
        h, a = 10 ** (d / 800), 10 ** (-d / 800)
        s = h + a + self.nu
        return {"H": h / s, "D": self.nu / s, "A": a / s, "elo_diff": d}

    def update(self, home: str, away: str, hg: int, ag: int) -> None:
        d = self.diff(home, away)
        expected = 1 / (1 + 10 ** (-d / 400))
        result = 1.0 if hg > ag else 0.5 if hg == ag else 0.0
        gd = abs(hg - ag)
        mult = 1.0 if gd <= 1 else 1.5 if gd == 2 else (11 + gd) / 8
        # neue Teams lernen schneller
        k = self.k * (1.5 if min(self.games.get(home, 0), self.games.get(away, 0)) < 10 else 1.0)
        delta = k * mult * (result - expected)
        self.ratings[home] = self.rating(home) + delta
        self.ratings[away] = self.rating(away) - delta
        self.games[home] = self.games.get(home, 0) + 1
        self.games[away] = self.games.get(away, 0) + 1

    def regress_to_mean(self, factor: float = 0.2) -> None:
        """Zwischen Saisons: Ratings zum Mittel ziehen."""
        if not self.ratings:
            return
        mean = float(np.mean(list(self.ratings.values())))
        for t, r in self.ratings.items():
            self.ratings[t] = r + factor * (mean - r)
