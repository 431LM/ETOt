"""Zentrale Konfiguration. Alles über Umgebungsvariablen oder .env überschreibbar."""
from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = Path(os.getenv("JARVIS_DATA_DIR", ROOT / "data"))


def _load_dotenv() -> None:
    """Minimaler .env-Loader (ohne Zusatzpaket). Bestehende Variablen gewinnen."""
    env = ROOT / ".env"
    if not env.exists():
        return
    for line in env.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        os.environ.setdefault(key.strip(), val.strip().strip('"').strip("'"))


_load_dotenv()

# football-data.co.uk Liga-Code -> (Name, The-Odds-API sport key)
LEAGUES: dict[str, tuple[str, str]] = {
    "D1": ("Bundesliga", "soccer_germany_bundesliga"),
    "D2": ("2. Bundesliga", "soccer_germany_bundesliga2"),
    "E0": ("Premier League", "soccer_epl"),
    "E1": ("Championship", "soccer_efl_champ"),
    "SP1": ("La Liga", "soccer_spain_la_liga"),
    "I1": ("Serie A", "soccer_italy_serie_a"),
    "F1": ("Ligue 1", "soccer_france_ligue_one"),
    "N1": ("Eredivisie", "soccer_netherlands_eredivisie"),
    "P1": ("Primeira Liga", "soccer_portugal_primeira_liga"),
}


@dataclass
class RiskConfig:
    kelly_fraction: float = 0.25      # Viertel-Kelly
    max_stake_pct: float = 0.02       # max. 2 % des Strategiekontos pro Wette
    min_stake_pct: float = 0.0025     # darunter keine Wette
    max_daily_exposure_pct: float = 0.10
    max_odds: float = 8.0             # Longshots sind schlecht kalibriert
    min_odds: float = 1.25


@dataclass
class StrategyConfig:
    min_edge: float = 0.03            # Mindest-Erwartungswert (3 %)
    single_max_odds: float = 2.60
    combo_min_leg_edge: float = 0.02
    acca_legs: int = 10
    system_legs: int = 3


@dataclass
class GateConfig:
    """Freigabe-Gate: eine Strategie bekommt nur Einsatz, wenn sie Evidenz hat."""
    min_bets: int = 150
    clv_ci_lower_gt: float = 0.0      # untere 95 %-Grenze des mittleren CLV > 0
    roi_ci_lower_gt: float = -0.02


@dataclass
class JarvisConfig:
    starting_bankroll: float = 1000.0
    accounts: int = 5
    bet_price: str = os.getenv("JARVIS_BET_PRICE", "avg")  # avg | pinnacle | max
    dc_half_life_days: float = 180.0
    refit_every_days: int = 7
    risk: RiskConfig = field(default_factory=RiskConfig)
    strategy: StrategyConfig = field(default_factory=StrategyConfig)
    gate: GateConfig = field(default_factory=GateConfig)


OPENAI_API_KEY = os.getenv("OPENAI_API_KEY", "")
OPENAI_MODEL = os.getenv("JARVIS_OPENAI_MODEL", "gpt-5-mini")
ODDS_API_KEY = os.getenv("ODDS_API_KEY", "")
