"""REST-API (FastAPI): python -m jarvis api  ->  http://127.0.0.1:8000/docs"""
from __future__ import annotations

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from . import __version__
from .brain import Brain
from .config import OPENAI_API_KEY

app = FastAPI(title="JARVIS Sportwetten-KI", version=__version__)
_brain = Brain()
_jarvis = None


class Question(BaseModel):
    text: str


@app.get("/health")
def health():
    return {"status": "ok", "mode": "paper_trading_only", "chatgpt": bool(OPENAI_API_KEY),
            "modell_trainiert": _brain.predictor is not None}


@app.get("/bankroll")
def bankroll():
    return _brain.bankroll()


@app.get("/picks")
def picks(strategy: str | None = None, only_staked: bool = False):
    return _brain.value_bets(strategy, only_staked)


@app.get("/strategies")
def strategies():
    return _brain.strategy_report()


@app.get("/ratings/{league}")
def ratings(league: str, top: int = 25):
    return _brain.team_ratings(league, top)


@app.get("/match/{league}")
def match(league: str, home: str, away: str):
    return _brain.match_analysis(league, home, away)


@app.get("/bets/open")
def open_bets():
    return _brain.open_bets()


@app.post("/ask")
def ask(q: Question):
    global _jarvis
    if not OPENAI_API_KEY:
        raise HTTPException(503, "OPENAI_API_KEY fehlt")
    if _jarvis is None:
        from .gpt import Jarvis
        _jarvis = Jarvis(_brain)
    return {"antwort": _jarvis.ask(q.text)}
