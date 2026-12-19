"""Quoten-Mathematik: implizite Wahrscheinlichkeit, Marge entfernen, EV, Kelly, CLV."""
from __future__ import annotations

import math
from typing import Sequence

import numpy as np
from scipy.optimize import brentq


def implied_probability(decimal_odds: float) -> float:
    if decimal_odds <= 1:
        raise ValueError("Dezimalquote muss größer als 1 sein.")
    return 1.0 / decimal_odds


def overround(odds: Sequence[float]) -> float:
    return float(sum(1.0 / o for o in odds) - 1.0)


def devig(odds: Sequence[float], method: str = "power") -> np.ndarray:
    """Faire Wahrscheinlichkeiten aus Buchmacherquoten.

    proportional: einfache Normierung (unterschätzt Favoriten-Longshot-Bias)
    power:        p_i = (1/o_i)^k, k so dass Summe = 1 (robust, Standard)
    shin:         Shin-Modell (Insider-Anteil z)
    """
    o = np.asarray(odds, dtype=float)
    if np.any(~np.isfinite(o)) or np.any(o <= 1):
        raise ValueError(f"ungültige Quoten: {odds}")
    q = 1.0 / o
    if method == "proportional" or q.sum() <= 1.0:
        return q / q.sum()
    if method == "power":
        k = brentq(lambda k: np.sum(q ** k) - 1.0, 1.0, 50.0)
        p = q ** k
        return p / p.sum()
    if method == "shin":
        s = q.sum()
        n = len(q)

        def probs(z: float) -> np.ndarray:
            return (np.sqrt(z * z + 4 * (1 - z) * q * q / s) - z) / (2 * (1 - z))

        z = brentq(lambda z: probs(z).sum() - 1.0, 0.0, 0.4) if probs(0.4).sum() < 1 else 0.0
        p = probs(z) if z > 0 else q / s
        return p / p.sum()
    raise ValueError(f"unbekannte Methode {method}")


def expected_value(probability: float, decimal_odds: float) -> float:
    if not 0 <= probability <= 1:
        raise ValueError("Wahrscheinlichkeit muss zwischen 0 und 1 liegen.")
    if decimal_odds <= 1:
        raise ValueError("Dezimalquote muss größer als 1 sein.")
    return probability * decimal_odds - 1.0


def kelly_fraction(probability: float, decimal_odds: float) -> float:
    """Volle Kelly-Quote (Anteil des Kapitals). 0, wenn kein positiver EV."""
    b = decimal_odds - 1.0
    f = (probability * decimal_odds - 1.0) / b
    return max(0.0, f)


def clv(odds_taken: float, fair_close_prob: float) -> float:
    """Closing Line Value: EV der genommenen Quote gemessen an der fairen Schlusslinie.

    Der beste bekannte Frühindikator für langfristigen Erfolg – viel weniger
    Rauschen als der tatsächliche Gewinn.
    """
    if not (fair_close_prob > 0 and math.isfinite(odds_taken)):
        return float("nan")
    return odds_taken * fair_close_prob - 1.0
