"""Walk-Forward-Backtest: Modell, Strategien, Lernen und Konten – Tag für Tag, ohne Blick in die Zukunft."""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from .config import JarvisConfig
from .learning import EDGE_GRID, StrategyLearner, flat_returns, mean_ci
from .predictor import Predictor
from .strategies import STRATEGIES, build_legs, generate_bets, settle


@dataclass
class BacktestResult:
    predictions: pd.DataFrame
    bets: pd.DataFrame
    equity: pd.DataFrame
    summary: pd.DataFrame
    model_quality: pd.DataFrame
    calibration: pd.DataFrame
    learner: StrategyLearner
    predictor: Predictor
    notes: list[str] = field(default_factory=list)


def _logloss(P: np.ndarray, y: np.ndarray) -> float:
    return float(-np.mean(np.log(np.clip(P[np.arange(len(y)), y], 1e-12, 1))))


def _brier(P: np.ndarray, y: np.ndarray) -> float:
    Y = np.zeros_like(P)
    Y[np.arange(len(y)), y] = 1
    return float(np.mean(np.sum((P - Y) ** 2, axis=1)))


def model_quality(preds: pd.DataFrame) -> pd.DataFrame:
    d = preds.dropna(subset=["hg", "ag", "mkt_h"])
    if d.empty:
        return pd.DataFrame()
    y = np.where(d.hg > d.ag, 0, np.where(d.hg == d.ag, 1, 2))
    rows = []
    for name, cols in {"Jarvis (Blend)": ["p_h", "p_d", "p_a"], "Dixon-Coles": ["dc_h", "dc_d", "dc_a"],
                       "Elo": ["elo_h", "elo_d", "elo_a"], "Markt (ohne Marge)": ["mkt_h", "mkt_d", "mkt_a"]}.items():
        P = d[cols].to_numpy(dtype=float)
        rows.append({"Modell": name, "Log-Loss": _logloss(P, y), "Brier": _brier(P, y), "Spiele": len(d)})
    return pd.DataFrame(rows)


def calibration_table(preds: pd.DataFrame, bins: int = 10) -> pd.DataFrame:
    d = preds.dropna(subset=["hg", "ag"])
    p = np.concatenate([d.p_h, d.p_d, d.p_a])
    hit = np.concatenate([d.hg > d.ag, d.hg == d.ag, d.hg < d.ag]).astype(float)
    cut = pd.cut(p, np.linspace(0, 1, bins + 1))
    t = pd.DataFrame({"bin": cut, "p": p, "hit": hit}).groupby("bin", observed=True).agg(
        vorhergesagt=("p", "mean"), eingetreten=("hit", "mean"), anzahl=("p", "size"))
    return t.reset_index().assign(bin=lambda x: x["bin"].astype(str))


def _max_drawdown(series: np.ndarray) -> float:
    peak = np.maximum.accumulate(series)
    return float(np.max((peak - series) / peak)) if len(series) else 0.0


def run_backtest(df: pd.DataFrame, cfg: JarvisConfig | None = None, warmup_days: int = 120,
                 learn: bool = True, progress: bool = False) -> BacktestResult:
    cfg = cfg or JarvisConfig()
    predictor = Predictor(cfg=cfg)
    preds = predictor.walk_forward(df, warmup_days=warmup_days, progress=progress)
    learner = StrategyLearner(cfg=cfg)
    per_acc = cfg.starting_bankroll / len(STRATEGIES)
    balances = {s: per_acc for s in STRATEGIES}
    all_bets: list[dict] = []
    equity = []
    if preds.empty:
        raise RuntimeError("Keine Vorhersagen – zu wenig Historie?")
    legs_all = build_legs(preds, cfg)
    base_thr = {s: min(EDGE_GRID) for s in STRATEGIES}
    for day, legs in legs_all.groupby("date", sort=True):
        if learn and all_bets:
            settled = pd.DataFrame(all_bets)
            learner.update(settled[settled["date"] < day])
        bets = generate_bets(legs, balances, cfg, learner.multipliers() if learn else None,
                             base_thr if learn else None)
        if learn:
            bets = learner.apply(bets)
        for b in bets:
            b["profit"] = settle(b)
            balances[b["strategy"]] += b["profit"]
        all_bets.extend(bets)
        equity.append({"date": day, **balances, "Gesamt": sum(balances.values())})
    bets_df = pd.DataFrame(all_bets)
    eq = pd.DataFrame(equity)
    if learn and len(bets_df):
        learner.update(bets_df)

    rows = []
    for s in STRATEGIES:
        b = bets_df[bets_df["strategy"] == s] if len(bets_df) else pd.DataFrame()
        real = b[b["stake"] > 0] if len(b) else b
        staked = float(real["stake"].sum()) if len(real) else 0.0
        profit = float(real["profit"].sum()) if len(real) else 0.0
        clv, clv_lo, clv_hi = mean_ci(b["clv"].to_numpy()) if len(b) else (np.nan,) * 3
        roi_f = mean_ci(flat_returns(b)) if len(b) else (np.nan,) * 3
        rows.append({
            "Strategie": s, "Status": learner.status[s], "Kantenschwelle": learner.thresholds[s],
            "Wetten (Einsatz>0)": len(real), "Schattenwetten": len(b) - len(real),
            "Einsatz €": staked, "Gewinn €": profit, "ROI echt": profit / staked if staked else np.nan,
            "ROI flat (alle)": roi_f[0], "ROI flat 95%-KI": f"[{roi_f[1]:+.1%}, {roi_f[2]:+.1%}]" if len(b) > 1 else "–",
            "CLV Ø": clv, "CLV 95%-KI": f"[{clv_lo:+.1%}, {clv_hi:+.1%}]" if np.isfinite(clv_lo) else "–",
            "Endsaldo €": balances[s], "Max. Drawdown": _max_drawdown(eq[s].to_numpy()) if len(eq) else 0.0,
        })
    notes = []
    mq = model_quality(preds)
    if len(mq):
        jl = mq.loc[mq.Modell == "Jarvis (Blend)", "Log-Loss"].iloc[0]
        ml = mq.loc[mq.Modell == "Markt (ohne Marge)", "Log-Loss"].iloc[0]
        notes.append(f"Log-Loss Jarvis {jl:.4f} vs. Markt {ml:.4f} – "
                     + ("Jarvis ist genauer als der Markt." if jl < ml else
                        "der Markt ist genauer: echte Kanten sind selten, Gate bleibt streng."))
    return BacktestResult(preds, bets_df, eq, pd.DataFrame(rows), mq, calibration_table(preds),
                          learner, predictor, notes)
