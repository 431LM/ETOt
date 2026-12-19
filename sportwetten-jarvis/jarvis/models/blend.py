"""Lernende Ensemble-Schicht: wie sehr vertraut Jarvis dem eigenen Modell vs. dem Markt?

    logit_k = sum_m w_m * log p_{m,k} + c_k        (k = Heim/Remis/Auswärts, c_A = 0)

Die Gewichte w (>= 0) und Biases c werden walk-forward nur auf bereits
abgeschlossenen Spielen geschätzt (Log-Loss, Zeitgewichtung, Ridge zum Prior).
Damit lernt das System selbst, wo sein Modell dem Markt etwas hinzufügt –
und wo nicht (dann geht w_markt -> 1 und es entstehen kaum Value-Signale).
Analog für Über/Unter 2,5 (zwei Ausgänge).
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
from scipy.optimize import minimize

EPS = 1e-9


def _softmax(z: np.ndarray) -> np.ndarray:
    z = z - z.max(axis=-1, keepdims=True)
    e = np.exp(z)
    return e / e.sum(axis=-1, keepdims=True)


@dataclass
class Blender:
    members: list[str]
    n_outcomes: int = 3
    prior: dict[str, float] = field(default_factory=dict)
    ridge: float = 2.0
    half_life_days: float = 365.0
    w: np.ndarray | None = None
    c: np.ndarray | None = None
    n_fit: int = 0

    def __post_init__(self):
        if self.w is None:
            self.w = np.array([self.prior.get(m, 1.0 / len(self.members)) for m in self.members])
        if self.c is None:
            self.c = np.zeros(self.n_outcomes)

    def combine(self, probs: dict[str, np.ndarray]) -> np.ndarray:
        """probs[m]: Array (..., n_outcomes). Fehlende Member (z. B. keine Marktquote) werden ausgelassen."""
        logit = np.zeros(self.n_outcomes) + self.c
        used = 0.0
        for wi, m in zip(self.w, self.members):
            p = probs.get(m)
            if p is None or not np.all(np.isfinite(p)):
                continue
            logit = logit + wi * np.log(np.clip(p, EPS, 1))
            used += wi
        if used == 0:
            # alle verfügbaren Member haben Gewicht 0 -> gleichgewichteter Mittelwert der vorhandenen
            avail = [np.log(np.clip(probs[m], EPS, 1)) for m in self.members
                     if probs.get(m) is not None and np.all(np.isfinite(probs[m]))]
            if not avail:
                raise ValueError("keine Wahrscheinlichkeiten zum Kombinieren")
            return _softmax(np.mean(avail, axis=0))
        # renormiert, damit fehlende Member die Schärfe nicht verändern
        total = self.w.sum()
        return _softmax(self.c + (logit - self.c) * (total / used))

    def fit(self, P: dict[str, np.ndarray], y: np.ndarray, age_days: np.ndarray | None = None) -> "Blender":
        """P[m]: (n, k) Wahrscheinlichkeiten, y: (n,) Index des eingetretenen Ausgangs."""
        n = len(y)
        if n < 100:
            return self
        L = np.stack([np.log(np.clip(P[m], EPS, 1)) for m in self.members])  # (M, n, k)
        sw = np.ones(n) if age_days is None else 0.5 ** (age_days / self.half_life_days)
        prior_w = np.array([self.prior.get(m, 1.0 / len(self.members)) for m in self.members])
        M, k = len(self.members), self.n_outcomes

        def loss(theta):
            w, c = theta[:M], np.append(theta[M:], 0.0)
            z = np.tensordot(w, L, axes=1) + c
            z = z - z.max(axis=1, keepdims=True)
            logp = z - np.log(np.exp(z).sum(axis=1, keepdims=True))
            nll = -np.sum(sw * logp[np.arange(n), y]) / sw.sum()
            return nll + self.ridge / n * (np.sum((w - prior_w) ** 2) + np.sum(c ** 2))

        theta0 = np.concatenate([self.w, self.c[:-1]])
        bounds = [(0.0, 3.0)] * M + [(-1.0, 1.0)] * (k - 1)
        res = minimize(loss, theta0, method="L-BFGS-B", bounds=bounds)
        self.w, self.c = res.x[:M], np.append(res.x[M:], 0.0)
        self.n_fit = n
        return self

    def describe(self) -> dict[str, float]:
        return {m: round(float(w), 3) for m, w in zip(self.members, self.w)}
