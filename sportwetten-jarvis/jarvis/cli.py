"""Kommandozeile:  python -m jarvis <befehl>

  demo        Backtest auf synthetischen Daten (funktioniert ohne Internet)
  backtest    Echter Walk-Forward-Backtest mit football-data.co.uk
  autopilot   Täglicher autonomer Zyklus (lernen, abrechnen, Picks, Briefing)
  chat        Mit JARVIS (ChatGPT) sprechen
  briefing    Nur das Briefing erzeugen
  api         REST-API starten (FastAPI)
"""
from __future__ import annotations

import argparse

import pandas as pd

from .config import LEAGUES


def _print_result(res) -> None:
    pd.set_option("display.width", 220)
    pd.set_option("display.max_columns", 20)
    fmt = res.summary.copy()
    for c in ("ROI echt", "ROI flat (alle)", "CLV Ø", "Max. Drawdown", "Kantenschwelle"):
        fmt[c] = fmt[c].map(lambda v: f"{v:+.1%}" if pd.notna(v) else "–")
    for c in ("Einsatz €", "Gewinn €", "Endsaldo €"):
        fmt[c] = fmt[c].map(lambda v: f"{v:,.2f}")
    print("\n== Modellqualität (niedriger = besser)")
    print(res.model_quality.to_string(index=False, float_format=lambda v: f"{v:.4f}"))
    print("\n== Strategien (Walk-Forward, nach Marge, nur Vergangenheitswissen)")
    print(fmt.to_string(index=False))
    if res.predictor.blend_log:
        print("\n== Gelernte Gewichte (zuletzt):", res.predictor.blend_log[-1])
    for n in res.notes:
        print("Hinweis:", n)


def main(argv: list[str] | None = None) -> None:
    ap = argparse.ArgumentParser(prog="jarvis", description="JARVIS Sportwetten-KI (Paper Trading)")
    sub = ap.add_subparsers(dest="cmd", required=True)
    d = sub.add_parser("demo")
    d.add_argument("--seasons", type=int, default=3)
    b = sub.add_parser("backtest")
    b.add_argument("--leagues", nargs="+", default=["D1"], choices=list(LEAGUES))
    b.add_argument("--from", dest="start", type=int, default=2019)
    b.add_argument("--to", dest="end", type=int, default=2024)
    b.add_argument("--price", choices=["avg", "pinnacle", "max"], default=None)
    b.add_argument("--csv", help="Wetten als CSV speichern")
    a = sub.add_parser("autopilot")
    a.add_argument("--leagues", nargs="+", default=["D1", "E0", "SP1", "I1", "F1"], choices=list(LEAGUES))
    a.add_argument("--seasons-back", type=int, default=4)
    sub.add_parser("chat")
    sub.add_parser("briefing")
    s = sub.add_parser("api")
    s.add_argument("--port", type=int, default=8000)
    args = ap.parse_args(argv)

    if args.cmd == "demo":
        from .backtest import run_backtest
        from .data import synthetic_league
        print("Synthetische Liga (bekannte Wahrheit, verrauschte Eröffnungsquoten) – prüft die Pipeline, "
              "NICHT den echten Markt.")
        _print_result(run_backtest(synthetic_league(seasons=args.seasons)))

    elif args.cmd == "backtest":
        import os
        if args.price:
            os.environ["JARVIS_BET_PRICE"] = args.price
        from .backtest import run_backtest
        from .data import load_history, season_codes
        df = load_history(args.leagues, season_codes(args.start, args.end))
        df = df.dropna(subset=["hg", "ag"])
        print(f"{len(df)} Spiele geladen ({', '.join(args.leagues)}, {args.start}–{args.end + 1})")
        res = run_backtest(df, progress=True)
        _print_result(res)
        if args.csv:
            res.bets.to_csv(args.csv, index=False)
            print("Wetten gespeichert:", args.csv)

    elif args.cmd == "autopilot":
        from .autopilot import run_cycle
        run_cycle(args.leagues, seasons_back=args.seasons_back)

    elif args.cmd == "chat":
        from .gpt import Jarvis
        j = Jarvis()
        print("JARVIS online. (Leere Zeile beendet)")
        while True:
            q = input("\nDu: ").strip()
            if not q:
                break
            print("\nJARVIS:", j.ask(q))

    elif args.cmd == "briefing":
        from .brain import Brain
        from .config import OPENAI_API_KEY
        from .gpt import Jarvis, offline_briefing
        brain = Brain()
        print(Jarvis(brain).briefing() if OPENAI_API_KEY else offline_briefing(brain))

    elif args.cmd == "api":
        import uvicorn
        uvicorn.run("jarvis.api:app", host="127.0.0.1", port=args.port)


if __name__ == "__main__":
    main()
