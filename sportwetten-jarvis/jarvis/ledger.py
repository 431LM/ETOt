"""Paper-Trading-Ledger (SQLite): virtuelle Konten, offene und abgerechnete Wetten."""
from __future__ import annotations

import json
import sqlite3
from datetime import datetime
from pathlib import Path

import numpy as np
import pandas as pd

from .config import DATA_DIR, JarvisConfig
from .strategies import STRATEGIES

SCHEMA = """
CREATE TABLE IF NOT EXISTS bets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    created_at TEXT, strategy TEXT, match_date TEXT, description TEXT, legs TEXT,
    odds REAL, p REAL, edge REAL, stake REAL, status TEXT DEFAULT 'offen',
    profit REAL DEFAULT 0, clv REAL, gate_status TEXT, won REAL
);
CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY AUTOINCREMENT, ts TEXT, kind TEXT, text TEXT
);
"""


class Ledger:
    def __init__(self, path: Path | None = None, cfg: JarvisConfig | None = None):
        self.path = path or DATA_DIR / "state" / "ledger.sqlite"
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.cfg = cfg or JarvisConfig()
        self.con = sqlite3.connect(self.path, check_same_thread=False)
        self.con.executescript(SCHEMA)

    # ------------------------------------------------------------- write
    def place(self, bets: list[dict]) -> int:
        """Speichert Wetten. Doppelte (gleiche Strategie + Beschreibung + Datum) werden ignoriert."""
        n = 0
        for b in bets:
            date = pd.Timestamp(b["date"]).strftime("%Y-%m-%d")
            dup = self.con.execute("SELECT 1 FROM bets WHERE strategy=? AND description=? AND match_date=?",
                                   (b["strategy"], b["desc"], date)).fetchone()
            if dup:
                continue
            self.con.execute(
                "INSERT INTO bets (created_at, strategy, match_date, description, legs, odds, p, edge, stake, gate_status)"
                " VALUES (?,?,?,?,?,?,?,?,?,?)",
                (datetime.now().isoformat(timespec="seconds"), b["strategy"], date, b["desc"],
                 json.dumps(b["legs"], default=float), b["odds"], b["p"], b["edge"], b["stake"],
                 b.get("status_bei_abgabe", "")))
            n += 1
        self.con.commit()
        return n

    def settle_with_results(self, results: pd.DataFrame) -> int:
        """Rechnet offene Wetten mit Ergebnissen (league/home/away/date ±2 Tage) ab; CLV aus Schlussquoten."""
        from .market import devig
        from .strategies import SELECTIONS, _won

        open_bets = pd.read_sql("SELECT * FROM bets WHERE status='offen'", self.con)
        done = 0
        res = results.dropna(subset=["hg", "ag"])
        for _, b in open_bets.iterrows():
            legs = json.loads(b["legs"])
            outcomes, close_ps = [], []
            for leg in legs:
                d = pd.Timestamp(leg["match_id"].split("|")[0])
                m = res[(res.league == leg["league"]) & (res.home == leg["home"]) & (res.away == leg["away"])
                        & ((res.date - d).abs() <= pd.Timedelta(days=2))]
                if m.empty:
                    break
                m = m.iloc[0]
                outcomes.append(_won(leg["selection"], m.hg, m.ag))
                _, _, ccols, ci, _ = SELECTIONS[leg["selection"]]
                try:
                    co = [float(m[c]) for c in ccols]
                    close_ps.append(devig(co)[ci] if all(np.isfinite(co)) else np.nan)
                except (KeyError, ValueError):
                    close_ps.append(np.nan)
            if len(outcomes) != len(legs):
                continue
            won = float(all(o == 1 for o in outcomes))
            profit = b["stake"] * (b["odds"] - 1) if won else -b["stake"]
            cp = float(np.prod(close_ps)) if close_ps and all(np.isfinite(close_ps)) else np.nan
            clv = b["odds"] * cp - 1 if np.isfinite(cp) else None
            self.con.execute("UPDATE bets SET status=?, profit=?, won=?, clv=? WHERE id=?",
                             ("gewonnen" if won else "verloren", profit, won, clv, int(b["id"])))
            done += 1
        self.con.commit()
        return done

    def log(self, kind: str, text: str) -> None:
        self.con.execute("INSERT INTO events (ts, kind, text) VALUES (?,?,?)",
                         (datetime.now().isoformat(timespec="seconds"), kind, text))
        self.con.commit()

    # ------------------------------------------------------------- read
    def bets(self, status: str | None = None) -> pd.DataFrame:
        q = "SELECT * FROM bets" + (" WHERE status=?" if status else "") + " ORDER BY id DESC"
        return pd.read_sql(q, self.con, params=(status,) if status else None)

    def balances(self) -> dict[str, float]:
        start = self.cfg.starting_bankroll / len(STRATEGIES)
        rows = dict(self.con.execute("SELECT strategy, SUM(profit) FROM bets GROUP BY strategy").fetchall())
        return {s: start + float(rows.get(s) or 0.0) for s in STRATEGIES}

    def settled_for_learning(self) -> pd.DataFrame:
        """Abgerechnete Wetten im Format, das StrategyLearner erwartet."""
        df = pd.read_sql("SELECT strategy, match_date AS date, odds, edge, won, clv, stake, profit FROM bets "
                         "WHERE status IN ('gewonnen','verloren')", self.con)
        df["date"] = pd.to_datetime(df["date"])
        df["clv"] = pd.to_numeric(df["clv"], errors="coerce")
        return df

    def events(self, limit: int = 50) -> pd.DataFrame:
        return pd.read_sql("SELECT * FROM events ORDER BY id DESC LIMIT ?", self.con, params=(limit,))
