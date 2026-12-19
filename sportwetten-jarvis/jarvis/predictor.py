"""Walk-Forward-Vorhersage-Engine: Dixon-Coles + Elo + Markt -> lernender Blend.

Strikt zeitlich: Für Spiele an Tag T werden nur Ergebnisse vor T verwendet.
Elo wird erst NACH allen Vorhersagen eines Tages mit dessen Ergebnissen aktualisiert.
"""
from __future__ import annotations

import pickle
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
import pandas as pd

from .config import DATA_DIR, JarvisConfig
from .market import devig
from .models.blend import Blender
from .models.dixon_coles import DixonColes
from .models.elo import Elo

OUT3 = ("h", "d", "a")


def _market_probs(row, prefix: str, keys=OUT3) -> np.ndarray | None:
    try:
        odds = [float(row[f"{prefix}_{k}"]) for k in keys]
    except (KeyError, TypeError, ValueError):
        return None
    if not all(np.isfinite(odds)) or min(odds) <= 1.0:
        return None
    return devig(odds, "power")


@dataclass
class Predictor:
    cfg: JarvisConfig = field(default_factory=JarvisConfig)
    dc: dict[str, DixonColes] = field(default_factory=dict)
    elo: dict[str, Elo] = field(default_factory=dict)
    last_season: dict[str, str] = field(default_factory=dict)
    blend_1x2: Blender = field(default_factory=lambda: Blender(
        ["dc", "elo", "market"], 3, prior={"dc": 0.35, "elo": 0.1, "market": 0.55}))
    blend_ou: Blender = field(default_factory=lambda: Blender(
        ["dc", "market"], 2, prior={"dc": 0.4, "market": 0.6}))
    history: list[dict] = field(default_factory=list)   # abgeschlossene Vorhersagen fürs Blend-Training
    blend_log: list[dict] = field(default_factory=list)  # wie sich die Gewichte entwickeln (Lernkurve)
    _last_blend_fit: pd.Timestamp | None = None

    # ------------------------------------------------------------------ helpers
    def _elo(self, league: str) -> Elo:
        return self.elo.setdefault(league, Elo())

    def _dc(self, league: str) -> DixonColes:
        return self.dc.setdefault(league, DixonColes(half_life_days=self.cfg.dc_half_life_days))

    def _maybe_refit(self, df: pd.DataFrame, league: str, as_of: pd.Timestamp) -> bool:
        dc = self._dc(league)
        if dc.fitted_at is not None and (as_of - dc.fitted_at).days < self.cfg.refit_every_days:
            return True
        try:
            dc.fit(df[df["league"] == league], as_of)
            return True
        except ValueError:
            return dc.fitted_at is not None

    def _refit_blend(self, as_of: pd.Timestamp) -> None:
        if self._last_blend_fit is not None and (as_of - self._last_blend_fit).days < 28:
            return
        hist = [h for h in self.history if h["mkt_1x2"] is not None]
        if len(hist) >= 150:
            age = np.array([(as_of - h["date"]).days for h in hist], dtype=float)
            P = {m: np.array([h[f"{m}_1x2"] for h in hist]) for m in ("dc", "elo", "mkt")}
            P["market"] = P.pop("mkt")
            self.blend_1x2.fit(P, np.array([h["y_1x2"] for h in hist]), age)
        hist_ou = [h for h in self.history if h["mkt_ou"] is not None]
        if len(hist_ou) >= 150:
            age = np.array([(as_of - h["date"]).days for h in hist_ou], dtype=float)
            P = {"dc": np.array([h["dc_ou"] for h in hist_ou]), "market": np.array([h["mkt_ou"] for h in hist_ou])}
            self.blend_ou.fit(P, np.array([h["y_ou"] for h in hist_ou]), age)
        self._last_blend_fit = as_of
        self.blend_log.append({"date": as_of, **{f"w_{k}": v for k, v in self.blend_1x2.describe().items()},
                               **{f"ou_w_{k}": v for k, v in self.blend_ou.describe().items()},
                               "n": len(hist)})

    # ------------------------------------------------------------------ core
    def predict_match(self, row) -> dict | None:
        league = row["league"]
        dc = self.dc.get(league)
        if dc is None or dc.fitted_at is None:
            return None
        pdc = dc.predict(row["home"], row["away"])
        pelo = self._elo(league).predict(row["home"], row["away"])
        dc_1x2 = np.array([pdc["H"], pdc["D"], pdc["A"]])
        elo_1x2 = np.array([pelo["H"], pelo["D"], pelo["A"]])
        # Markt-Referenz: Pinnacle (scharf), sonst die Wettquote
        mkt_1x2 = _market_probs(row, "pin")
        if mkt_1x2 is None:
            mkt_1x2 = _market_probs(row, "open")
        mkt_ou = _market_probs(row, "open", ("o25", "u25"))
        dc_ou = np.array([pdc["O25"], pdc["U25"]])
        p = self.blend_1x2.combine({"dc": dc_1x2, "elo": elo_1x2, "market": mkt_1x2})
        pou = self.blend_ou.combine({"dc": dc_ou, "market": mkt_ou})
        return {
            "p_h": p[0], "p_d": p[1], "p_a": p[2], "p_o25": pou[0], "p_u25": pou[1],
            "dc_h": dc_1x2[0], "dc_d": dc_1x2[1], "dc_a": dc_1x2[2],
            "elo_h": elo_1x2[0], "elo_d": elo_1x2[1], "elo_a": elo_1x2[2], "elo_diff": pelo["elo_diff"],
            "mkt_h": np.nan if mkt_1x2 is None else mkt_1x2[0],
            "mkt_d": np.nan if mkt_1x2 is None else mkt_1x2[1],
            "mkt_a": np.nan if mkt_1x2 is None else mkt_1x2[2],
            "xg_h": pdc["xg_home"], "xg_a": pdc["xg_away"], "p_btts": pdc["BTTS"],
            "_dc_1x2": dc_1x2, "_elo_1x2": elo_1x2, "_mkt_1x2": mkt_1x2, "_dc_ou": dc_ou, "_mkt_ou": mkt_ou,
        }

    def learn_result(self, row, pred: dict | None) -> None:
        """Ergebnis verarbeiten: Elo-Update + Blend-Trainingsdaten."""
        if pd.isna(row["hg"]) or pd.isna(row["ag"]):
            return
        hg, ag = int(row["hg"]), int(row["ag"])
        if pred is not None:
            self.history.append({
                "date": row["date"],
                "dc_1x2": pred["_dc_1x2"], "elo_1x2": pred["_elo_1x2"], "mkt_1x2": pred["_mkt_1x2"],
                "dc_ou": pred["_dc_ou"], "mkt_ou": pred["_mkt_ou"],
                "y_1x2": 0 if hg > ag else 1 if hg == ag else 2,
                "y_ou": 0 if hg + ag > 2.5 else 1,
            })
        self._elo(row["league"]).update(row["home"], row["away"], hg, ag)

    def walk_forward(self, df: pd.DataFrame, warmup_days: int = 120, progress: bool = False) -> pd.DataFrame:
        """Vorhersagen für alle Spiele, jeweils nur mit Wissen bis zum Vortag."""
        df = df.sort_values("date").reset_index(drop=True)
        start = df["date"].min() + pd.Timedelta(days=warmup_days)
        out = []
        dates = df["date"].unique()
        for i, day in enumerate(dates):
            day = pd.Timestamp(day)
            today = df[df["date"] == day]
            for lg in today["league"].unique():
                season = today.loc[today["league"] == lg, "season"].iloc[0]
                if self.last_season.get(lg) not in (None, season):
                    self._elo(lg).regress_to_mean(0.2)
                self.last_season[lg] = season
                if day >= start:
                    self._maybe_refit(df, lg, day)
            if day >= start:
                self._refit_blend(day)
            preds = []
            for _, row in today.iterrows():
                pred = self.predict_match(row) if day >= start else None
                preds.append(pred)
                if pred is not None:
                    out.append({**row.to_dict(), **{k: v for k, v in pred.items() if not k.startswith("_")}})
            for (_, row), pred in zip(today.iterrows(), preds):
                self.learn_result(row, pred)
            if progress and i % 50 == 0:
                print(f"  {day.date()}  Vorhersagen: {len(out)}")
        return pd.DataFrame(out)

    def predict_upcoming(self, history: pd.DataFrame, fixtures: pd.DataFrame) -> pd.DataFrame:
        """Live: Modelle auf gesamte Historie bringen, dann kommende Spiele bewerten."""
        as_of = pd.Timestamp(fixtures["date"].min()) if len(fixtures) else pd.Timestamp.now()
        for lg in fixtures["league"].unique():
            try:
                self._dc(lg).fit(history[history["league"] == lg], as_of)
            except ValueError:
                pass  # zu wenig frische Daten: letzten Walk-Forward-Fit behalten
        rows = []
        for _, row in fixtures.iterrows():
            pred = self.predict_match(row)
            if pred is not None:
                rows.append({**row.to_dict(), **{k: v for k, v in pred.items() if not k.startswith("_")}})
        return pd.DataFrame(rows)

    # ------------------------------------------------------------------ persistence
    def save(self, path: Path | None = None) -> Path:
        path = path or DATA_DIR / "state" / "predictor.pkl"
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(path, "wb") as fh:
            pickle.dump(self, fh)
        return path

    @staticmethod
    def load(path: Path | None = None) -> "Predictor | None":
        path = path or DATA_DIR / "state" / "predictor.pkl"
        if not path.exists():
            return None
        with open(path, "rb") as fh:
            return pickle.load(fh)
