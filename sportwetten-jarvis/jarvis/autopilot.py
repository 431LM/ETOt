"""Autopilot: der tägliche, voll autonome Zyklus.

    1. Daten aktualisieren (Ergebnisse + Schlussquoten)
    2. Neu lernen: Walk-Forward über die gesamte Historie (Modelle, Blend-Gewichte)
    3. Offene Paper-Wetten abrechnen (Gewinn/Verlust + CLV)
    4. Strategie-Gate aktualisieren (Backtest-Evidenz + Live-Ergebnisse)
    5. Live-Quoten holen, Spiele bewerten, Paper-Wetten platzieren
    6. Briefing (ChatGPT, sonst offline)

Per Cron/Taskplaner z. B. täglich 09:00 und 17:00 starten.
Es werden NIE echte Wetten platziert.
"""
from __future__ import annotations

import pandas as pd

from .backtest import run_backtest
from .brain import Brain
from .config import LLM_ENABLED, JarvisConfig, ODDS_API_KEY
from .data import load_history, season_codes
from .learning import EDGE_GRID
from .strategies import STRATEGIES, build_legs, generate_bets


def current_season_start() -> int:
    t = pd.Timestamp.today()
    return t.year if t.month >= 7 else t.year - 1


def run_cycle(leagues: list[str], seasons_back: int = 7, horizon_days: int = 4, show_days: int = 21, brain: Brain | None = None,
              history: pd.DataFrame | None = None, fixtures: pd.DataFrame | None = None, say=print) -> dict:
    cfg = JarvisConfig()
    brain = brain or Brain(cfg)
    log = brain.ledger.log

    # 1) Daten
    if history is None:
        cur = current_season_start()
        history = load_history(leagues, season_codes(cur - seasons_back, cur))
    played = history.dropna(subset=["hg", "ag"])
    say(f"[1/6] Daten: {len(played)} gespielte Spiele, letzte {played['date'].max():%d.%m.%Y}")

    # 2) Lernen (Walk-Forward = zugleich ehrlicher Backtest)
    res = run_backtest(played, cfg)
    brain.predictor = res.predictor
    brain.predictor.save(brain.dir / "predictor.pkl")
    brain.save_json("backtest_summary.json", {
        "summary": res.summary.to_dict("records"), "model_quality": res.model_quality.to_dict("records"),
        "notes": res.notes, "blend": res.predictor.blend_log[-1] if res.predictor.blend_log else None,
        "stand": str(played["date"].max().date())})
    eq = res.equity.set_index("date").resample("W").last().dropna().reset_index()
    brain.save_json("backtest_equity.json", [{"t": str(d.date()), "gesamt": round(g, 2), "einzel": round(e, 2)}
                                             for d, g, e in zip(eq["date"], eq["Gesamt"], eq["Einzelwetten"])])
    say(f"[2/6] Gelernt. Blend-Gewichte 1X2: {res.predictor.blend_1x2.describe()}  " + " ".join(res.notes))

    # 3) Abrechnen
    n_settled = brain.ledger.settle_with_results(history)
    say(f"[3/6] {n_settled} Paper-Wetten abgerechnet")

    # 4) Gate: Backtest-Evidenz + Live-Paper-Ergebnisse
    live = brain.ledger.settled_for_learning()
    bt = res.bets[["strategy", "date", "odds", "edge", "won", "clv", "stake", "profit"]] if len(res.bets) else pd.DataFrame()
    brain.learner.update(pd.concat([bt, live], ignore_index=True))
    brain.save_learner()
    say("[4/6] Gate: " + ", ".join(f"{s}={brain.learner.status[s]}" for s in STRATEGIES))

    # 5) Live-Picks
    picks: list[dict] = []
    if fixtures is None and ODDS_API_KEY:
        from .odds_api import fetch_odds
        frames = []
        for lg in leagues:
            known = sorted(set(history.loc[history.league == lg, "home"]))
            try:
                frames.append(fetch_odds(lg, known))
            except Exception as exc:
                say(f"      Quoten {lg} nicht geladen: {exc}")
        fixtures = pd.concat(frames, ignore_index=True) if frames else pd.DataFrame()
    if fixtures is not None and len(fixtures):
        now = pd.Timestamp.now().normalize()
        fixtures = fixtures[(fixtures["date"] >= now) & (fixtures["date"] <= now + pd.Timedelta(days=show_days))]
        if "kickoff" in fixtures:  # laufende Spiele haben Live-Quoten -> nur Spiele vor Anpfiff
            fixtures = fixtures[fixtures["kickoff"] > pd.Timestamp.now(tz="Europe/Berlin")]
        preds = brain.predictor.predict_upcoming(played, fixtures) if len(fixtures) else pd.DataFrame()
        if len(preds):
            keep = [c for c in preds.columns if c.split("_")[0] in (
                "kickoff", "date", "league", "home", "away", "p", "avg", "max", "book", "pin", "xg", "n", "elo", "dc", "mkt")]
            brain.save_json("latest_fixtures.json", preds[keep].assign(
                kickoff=preds["kickoff"].astype(str) if "kickoff" in preds else None).to_dict("records"))
            preds = preds[preds["date"] <= now + pd.Timedelta(days=horizon_days)]
        if len(preds):
            legs = build_legs(preds, cfg)
            picks = brain.learner.apply(generate_bets(
                legs, brain.ledger.balances(), cfg, brain.learner.multipliers(), {s: min(EDGE_GRID) for s in STRATEGIES}))
            placed = brain.ledger.place([p for p in picks if p["stake"] > 0])
            say(f"[5/6] {len(fixtures)} Spiele bewertet, {len(picks)} Kandidaten, {placed} neue Paper-Wetten")
            log("picks", f"{len(picks)} Kandidaten, {placed} platziert")
    else:
        say("[5/6] Keine Live-Quoten (ODDS_API_KEY fehlt oder keine Spiele) – nur Lernen/Abrechnen")
    brain.save_json("latest_picks.json", picks)
    if ODDS_API_KEY and fixtures is not None:
        try:
            from .odds_api import LAST_EVENTS
            from .surebets import scan
            arbs = scan(leagues, say=lambda *_: None, events=LAST_EVENTS)
            brain.save_json("latest_surebets.json", arbs)
            say(f"      Surebets: {len(arbs)} gefunden")
            if arbs:
                log("surebets", "\n".join(f"{a['spiel']} {a['markt']} +{a['gewinn_pct']:.2%}" for a in arbs))
        except Exception as exc:
            say(f"      Surebet-Scan fehlgeschlagen: {exc}")

    # 6) Briefing
    if LLM_ENABLED:
        try:
            from .gpt import Jarvis
            text = Jarvis(brain).briefing()
        except Exception as exc:
            from .gpt import offline_briefing
            text = offline_briefing(brain) + f"\n(Sprachmodell nicht erreichbar: {exc})"
    else:
        from .gpt import offline_briefing
        text = offline_briefing(brain)
    log("briefing", text)
    say("[6/6] Briefing:\n" + text)
    return {"picks": picks, "settled": n_settled, "briefing": text, "backtest": res}
