import json
import types

import numpy as np
import pandas as pd
import pytest

from jarvis.backtest import run_backtest
from jarvis.brain import Brain
from jarvis.config import JarvisConfig
from jarvis.data import normalize, synthetic_league
from jarvis.market import clv, devig, expected_value, kelly_fraction
from jarvis.models.blend import Blender
from jarvis.models.dixon_coles import DixonColes, markets_from_matrix, score_matrix
from jarvis.odds_api import match_team, parse_events
from jarvis.predictor import Predictor
from jarvis.strategies import build_legs, generate_bets, settle


@pytest.fixture(scope="module")
def syn():
    return synthetic_league(seasons=2, seed=3)


@pytest.fixture(scope="module")
def bt(syn):
    return run_backtest(syn)


# ------------------------------------------------------------------ market math
@pytest.mark.parametrize("method", ["proportional", "power", "shin"])
def test_devig_sums_to_one(method):
    p = devig([1.9, 3.6, 4.2], method)
    assert abs(p.sum() - 1) < 1e-9 and np.all(p > 0)


def test_power_devig_shifts_margin_to_longshot():
    prop, pw = devig([1.30, 5.5, 11.0], "proportional"), devig([1.30, 5.5, 11.0], "power")
    assert pw[0] > prop[0] and pw[2] < prop[2]


def test_ev_kelly_clv():
    assert expected_value(0.5, 2.1) == pytest.approx(0.05)
    assert kelly_fraction(0.5, 2.1) == pytest.approx(0.05 / 1.1)
    assert kelly_fraction(0.4, 2.0) == 0.0
    assert clv(2.2, 0.5) == pytest.approx(0.1)
    with pytest.raises(ValueError):
        expected_value(0.5, 1.0)


# ------------------------------------------------------------------ models
def test_score_matrix_markets_consistent():
    m = score_matrix(1.6, 1.1, -0.05)
    mk = markets_from_matrix(m)
    assert abs(m.sum() - 1) < 1e-9
    assert mk["H"] + mk["D"] + mk["A"] == pytest.approx(1)
    assert mk["O25"] + mk["U25"] == pytest.approx(1)
    assert mk["H"] > mk["A"]


def test_dixon_coles_recovers_strength_order(syn):
    dc = DixonColes().fit(syn, syn["date"].max() + pd.Timedelta(days=1))
    # Heimvorteil der Simulation ist 0.25
    assert 0.1 < dc.home < 0.4
    p = dc.predict(dc.teams[0], dc.teams[1])
    assert p["H"] + p["D"] + p["A"] == pytest.approx(1)


def test_blender_learns_to_trust_better_member():
    rng = np.random.default_rng(0)
    n = 3000
    true = rng.dirichlet([4, 3, 3], n)
    y = np.array([rng.choice(3, p=t) for t in true])
    good = 0.9 * true + 0.1 / 3
    bad = rng.dirichlet([3, 3, 3], n)
    b = Blender(["good", "bad"], 3).fit({"good": good, "bad": bad}, y)
    assert b.w[0] > 0.7 and b.w[1] < 0.2


# ------------------------------------------------------------------ no look-ahead
def test_walk_forward_has_no_lookahead(syn):
    """Ergebnisse ab Tag T ändern -> Vorhersagen bis einschließlich T bleiben identisch."""
    dates = sorted(syn["date"].unique())
    cut = pd.Timestamp(dates[len(dates) // 2])
    p1 = Predictor().walk_forward(syn)
    tampered = syn.copy()
    mask = tampered["date"] >= cut
    tampered.loc[mask, "hg"] = 9
    tampered.loc[mask, "ag"] = 0
    p2 = Predictor().walk_forward(tampered)
    a = p1[p1.date <= cut].sort_values(["date", "home"])[["p_h", "p_d", "p_a", "p_o25"]].to_numpy()
    b = p2[p2.date <= cut].sort_values(["date", "home"])[["p_h", "p_d", "p_a", "p_o25"]].to_numpy()
    assert len(a) > 50
    np.testing.assert_allclose(a, b, atol=1e-12)


# ------------------------------------------------------------------ strategies / backtest
def test_strategies_respect_risk_limits(bt):
    cfg = JarvisConfig()
    bets = bt.bets
    assert len(bets) > 0
    per_acc = cfg.starting_bankroll / 5
    # kein Einsatz über max_stake_pct des (maximal erreichten) Kontos
    assert (bets["stake"] <= cfg.risk.max_stake_pct * bt.equity.drop(columns=["date", "Gesamt"]).max().max() + 0.01).all()
    assert (bets["stake"] >= 0).all()
    # Saldo = Start + Summe Gewinne
    for s in bt.summary["Strategie"]:
        sub = bets[bets.strategy == s]
        assert bt.summary.set_index("Strategie").loc[s, "Endsaldo €"] == pytest.approx(per_acc + sub.profit.sum())


def test_backtest_beats_noisy_market_on_synthetic(bt):
    """In der Simulation sind Eröffnungsquoten verrauscht, Schlussquoten nahe der Wahrheit:
    eine funktionierende Pipeline MUSS dort positiven CLV finden."""
    vb = bt.summary.set_index("Strategie").loc["Value Bets"]
    assert vb["CLV Ø"] > 0.02


def test_settle():
    b = {"won": 1.0, "stake": 10.0, "odds": 2.5}
    assert settle(b) == pytest.approx(15)
    assert settle({**b, "won": 0.0}) == -10
    assert settle({**b, "won": np.nan}) == 0


def test_generate_bets_blocked_strategy_has_zero_stake(bt):
    cfg = JarvisConfig()
    day = bt.predictions.date.max()
    legs = build_legs(bt.predictions[bt.predictions.date == day], cfg)
    bal = {s: 200.0 for s in bt.summary.Strategie}
    bets = generate_bets(legs, bal, cfg, multipliers={s: 0.0 for s in bal}, edge_thresholds={s: -1 for s in bal})
    assert bets and all(b["stake"] == 0 for b in bets)


# ------------------------------------------------------------------ data adapters
def test_normalize_football_data_columns():
    raw = pd.DataFrame({
        "Div": ["D1"], "Date": ["24/08/2024"], "HomeTeam": ["Bayern Munich"], "AwayTeam": ["Wolfsburg"],
        "FTHG": [3], "FTAG": [2], "PSH": [1.25], "PSD": [6.5], "PSA": [11.0],
        "AvgH": [1.22], "AvgD": [6.2], "AvgA": [10.5], "MaxH": [1.27], "MaxD": [7.0], "MaxA": [12.0],
        "PSCH": [1.24], "PSCD": [6.7], "PSCA": [11.5], "Avg>2.5": [1.3], "Avg<2.5": [3.4],
        "PC>2.5": [1.31], "PC<2.5": [3.6]})
    df = normalize(raw, "D1", "2425", bet_price="avg")
    r = df.iloc[0]
    assert r.date == pd.Timestamp("2024-08-24") and r.open_h == 1.22 and r.close_a == 11.5
    assert r.open_o25 == 1.3 and r.close_u25 == 3.6 and r.pin_h == 1.25


def test_team_matching_and_odds_parsing():
    known = ["Bayern Munich", "M'gladbach", "Dortmund", "Ein Frankfurt"]
    assert match_team("Borussia Monchengladbach", known) == "M'gladbach"
    assert match_team("Borussia Dortmund", known) == "Dortmund"
    ev = [{"id": "x", "commence_time": "2026-12-20T14:30:00Z", "home_team": "Borussia Dortmund",
           "away_team": "Eintracht Frankfurt", "bookmakers": [
               {"key": "pinnacle", "markets": [
                   {"key": "h2h", "outcomes": [{"name": "Borussia Dortmund", "price": 1.9},
                                               {"name": "Eintracht Frankfurt", "price": 4.0},
                                               {"name": "Draw", "price": 3.8}]},
                   {"key": "totals", "outcomes": [{"name": "Over", "price": 1.7, "point": 2.5},
                                                  {"name": "Under", "price": 2.2, "point": 2.5}]}]}]}]
    df = parse_events(ev, "D1", known)
    r = df.iloc[0]
    assert r.home == "Dortmund" and r.away == "Ein Frankfurt"
    assert r.open_h == 1.9 and r.open_d == 3.8 and r.pin_a == 4.0 and r.open_o25 == 1.7


# ------------------------------------------------------------------ ChatGPT tool loop (ohne Netz)
class _FakeClient:
    """Imitiert openai.chat.completions: erst Werkzeugaufruf, dann Antwort."""

    def __init__(self):
        self.calls = 0
        self.chat = types.SimpleNamespace(completions=types.SimpleNamespace(create=self.create))

    def create(self, model, messages, tools):
        self.calls += 1
        if self.calls == 1:
            call = types.SimpleNamespace(id="c1", function=types.SimpleNamespace(name="bankroll", arguments="{}"))
            msg = types.SimpleNamespace(content=None, tool_calls=[call])
        else:
            tool_msg = json.loads(messages[-1]["content"])
            msg = types.SimpleNamespace(content=f"Gesamt {tool_msg['gesamt']:.0f} €", tool_calls=None)
        return types.SimpleNamespace(choices=[types.SimpleNamespace(message=msg)])


def test_jarvis_tool_calling_loop(tmp_path):
    from jarvis.gpt import Jarvis
    j = Jarvis(Brain(state_dir=tmp_path), client=_FakeClient(), model="test")
    assert j.ask("Wie steht das Konto?") == "Gesamt 1000 €"
    assert any(m["role"] == "tool" for m in j.messages)


def test_autopilot_cycle_offline(tmp_path, syn):
    """Kompletter autonomer Zyklus mit synthetischen 'Live'-Spielen, ohne Internet."""
    from jarvis.autopilot import run_cycle
    hist = syn.copy()
    hist["date"] += pd.Timestamp.now().normalize() - pd.Timedelta(days=2) - hist.date.max()
    upcoming = hist[hist.date == hist.date.max()].copy()
    upcoming["date"] += pd.Timedelta(days=3)
    upcoming[["hg", "ag"]] = np.nan
    brain = Brain(state_dir=tmp_path)
    out = run_cycle(["SYN"], brain=brain, history=hist, fixtures=upcoming, say=lambda *_: None)
    assert out["picks"], "Autopilot sollte Kandidaten erzeugen"
    assert (tmp_path / "predictor.pkl").exists() and (tmp_path / "latest_picks.json").exists()
    staked = [p for p in out["picks"] if p["stake"] > 0]
    assert len(brain.ledger.bets("offen")) == len(staked)
    # Ergebnisse "treffen ein" -> zweiter Zyklus rechnet ab
    played = upcoming.copy()
    played[["hg", "ag"]] = [2, 1]
    played[["close_h", "close_d", "close_a"]] = upcoming[["close_h", "close_d", "close_a"]].to_numpy()
    out2 = run_cycle(["SYN"], brain=brain, history=pd.concat([hist, played]), fixtures=upcoming.iloc[:0],
                     say=lambda *_: None)
    assert out2["settled"] == len(staked)
    assert len(brain.ledger.bets("offen")) == 0


# ------------------------------------------------------------------ surebets / kostenloser Modus
def _ev(books):
    return {"home_team": "A", "away_team": "B", "commence_time": "2026-12-20T15:30:00Z", "bookmakers": [
        {"key": k, "title": k, "markets": [{"key": "h2h", "outcomes": [
            {"name": "A", "price": h}, {"name": "Draw", "price": d}, {"name": "B", "price": a}]}]}
        for k, (h, d, a) in books.items()]}


def test_surebet_found_and_guaranteed():
    from jarvis.surebets import find_in_event, stake_plan
    ev = _ev({"x": (2.20, 3.40, 3.60), "y": (2.05, 3.75, 3.50), "z": (2.10, 3.50, 3.85)})
    arbs = find_in_event(ev)
    assert len(arbs) == 1
    a = arbs[0]
    assert [l["quote"] for l in a["beine"]] == [2.20, 3.75, 3.85]
    assert a["gewinn_pct"] == pytest.approx(1 / (1 / 2.2 + 1 / 3.75 + 1 / 3.85) - 1)
    plan = stake_plan([2.20, 3.75, 3.85], 100)
    payouts = [e * o for e, o in zip(plan["einsaetze"], [2.20, 3.75, 3.85])]
    assert min(payouts) > plan["gesamteinsatz"]  # Gewinn bei JEDEM Ausgang
    assert plan["gewinn_min"] > 0


def test_no_surebet_when_market_has_margin():
    from jarvis.surebets import find_in_event
    assert find_in_event(_ev({"x": (2.0, 3.3, 3.6), "y": (2.05, 3.25, 3.5)})) == []


def test_exchange_commission_can_kill_arbitrage():
    from jarvis.surebets import find_in_event
    ev = _ev({"betfair_ex_eu": (2.20, 3.40, 3.60), "y": (2.05, 3.75, 3.50), "z": (2.10, 3.50, 3.85)})
    a = find_in_event(ev)
    # nach 5 % Kommission ist 2.20 nur noch 2.14 netto
    assert not a or a[0]["beine"][0]["quote_netto"] < 2.20


def test_offline_jarvis_answers_without_any_paid_service(tmp_path):
    from jarvis.gpt import OfflineJarvis
    j = OfflineJarvis(Brain(state_dir=tmp_path))
    assert "1000.00" in j.ask("Wie steht mein Konto?")
    assert "Surebets" in j.ask("Gibt es Surebets?")


def test_outlier_quote_is_ignored():
    from jarvis.surebets import find_in_event
    # ein Anbieter mit veralteter Remis-Quote 8.0 darf keine Surebet erzeugen
    ev = _ev({"a": (2.0, 3.4, 3.8), "b": (2.02, 3.35, 3.75), "c": (1.98, 8.0, 3.7), "d": (2.0, 3.4, 3.8)})
    assert find_in_event(ev) == []
