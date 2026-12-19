"""JARVIS-Cockpit:  streamlit run dashboard.py"""
from __future__ import annotations

import pandas as pd
import streamlit as st

from jarvis.brain import Brain
from jarvis.config import LLM_BASE_URL, LLM_ENABLED, ODDS_API_KEY
from jarvis.strategies import STRATEGIES

st.set_page_config(page_title="JARVIS · Sportwetten-KI", page_icon="🤖", layout="wide")
st.markdown("""<style>
.block-container {padding-top: 1.5rem}
.jarvis-head {font-size: 2rem; font-weight: 700; letter-spacing: .08em}
.jarvis-sub {opacity: .7}
</style>""", unsafe_allow_html=True)


@st.cache_resource
def brain() -> Brain:
    return Brain()


b = brain()
st.markdown('<div class="jarvis-head">J.A.R.V.I.S.</div>'
            '<div class="jarvis-sub">Fußball-Wettintelligenz · Dixon-Coles + Elo + Markt-Blend · '
            'selbstlernendes Strategie-Gate · ausschließlich Paper Trading</div>', unsafe_allow_html=True)
c1, c2, c3 = st.columns(3)
c1.metric("Sprachmodell", "lokal (kostenlos)" if LLM_BASE_URL else "OpenAI" if LLM_ENABLED else "Offline (kostenlos)")
c2.metric("Live-Quoten", "verbunden" if ODDS_API_KEY else "kein Schlüssel")
c3.metric("Modell", "trainiert" if b.predictor else "nicht trainiert")

tab_over, tab_sure, tab_picks, tab_learn, tab_bt, tab_chat, tab_match = st.tabs(
    ["Übersicht", "Surebets", "Picks", "Lernstand", "Backtest", "JARVIS fragen", "Spielanalyse"])

with tab_sure:
    from jarvis.surebets import stake_plan
    st.caption("Surebet = auf alle Ausgänge bei verschiedenen Buchmachern setzen; Σ 1/Quote < 1 -> Gewinn in jedem Fall. "
               "Sicher NUR, wenn alle Quoten beim Platzieren noch gelten und kein Anbieter storniert/limitiert.")
    total = st.number_input("Gesamteinsatz je Surebet (€)", 10.0, 10000.0, 100.0, 10.0)
    arbs = b.load_json("latest_surebets.json", [])
    if not arbs:
        st.info("Keine aktuellen Surebets. Scan: `python -m jarvis surebets` (oder Autopilot).")
    for a in arbs:
        plan = stake_plan([l["quote_netto"] for l in a["beine"]], total)
        with st.expander(f"+{a['gewinn_pct']:.2%} · {a['spiel']} · {a['markt']} · {a['anstoss']}"):
            st.table(pd.DataFrame([{"Ausgang": l["ausgang"], "Quote": l["quote"], "Buchmacher": l["buchmacher"],
                                    "Einsatz €": e} for l, e in zip(a["beine"], plan["einsaetze"])]))
            st.success(f"Sicherer Gewinn mindestens {plan['gewinn_min']:+.2f} € bei {plan['gesamteinsatz']:.2f} € Einsatz")

with tab_over:
    br = b.bankroll()
    st.metric("Virtuelles Gesamtkapital", f"{br['gesamt']:,.2f} €", f"{br['gesamt'] - br['start']:+.2f} €")
    cols = st.columns(len(STRATEGIES))
    for col, s in zip(cols, STRATEGIES):
        bal = br["konten"][s]
        col.metric(s, f"{bal:,.2f} €", b.learner.status.get(s, "LERNT"))
    st.subheader("Autopilot-Protokoll")
    ev = b.ledger.events(20)
    if len(ev):
        for _, e in ev.iterrows():
            with st.expander(f"{e.ts} · {e.kind}"):
                st.text(e.text)
    else:
        st.info("Noch kein Lauf. Start: `python -m jarvis autopilot`")

with tab_picks:
    picks = pd.DataFrame(b.value_bets())
    if picks.empty:
        st.info("Keine aktuellen Picks. Autopilot mit ODDS_API_KEY ausführen.")
    else:
        only = st.toggle("Nur Wetten mit Einsatz", value=True)
        if only:
            picks = picks[picks.stake > 0]
        show = picks[["strategy", "date", "desc", "odds", "p", "edge", "stake", "status_bei_abgabe"]].rename(columns={
            "strategy": "Strategie", "date": "Datum", "desc": "Auswahl", "odds": "Quote", "p": "Modell-p",
            "edge": "Kante", "stake": "Einsatz €", "status_bei_abgabe": "Gate"})
        st.dataframe(show.style.format({"Quote": "{:.2f}", "Modell-p": "{:.1%}", "Kante": "{:+.1%}",
                                        "Einsatz €": "{:.2f}"}), use_container_width=True, hide_index=True)
    st.subheader("Offene Paper-Wetten")
    st.dataframe(pd.DataFrame(b.open_bets()), use_container_width=True, hide_index=True)

with tab_learn:
    st.caption("Einsatz folgt Evidenz: LERNT (½ Einsatz) → FREIGEGEBEN (CLV-Konfidenz > 0) · "
               "BEOBACHTEN (½) · GESPERRT (nur Schattenwetten).")
    rep = b.learner.report
    if rep:
        df = pd.DataFrame([{"Strategie": s, **{k: v for k, v in r.items() if not isinstance(v, tuple)}}
                           for s, r in rep.items()])
        st.dataframe(df, use_container_width=True, hide_index=True)
    if b.predictor and b.predictor.blend_log:
        st.subheader("Wie viel vertraut Jarvis seinem Modell vs. dem Markt?")
        bl = pd.DataFrame(b.predictor.blend_log).set_index("date")
        st.line_chart(bl[[c for c in bl.columns if c.startswith("w_")]])

with tab_bt:
    bt = b.load_json("backtest_summary.json")
    if not bt:
        st.info("Noch kein Backtest. `python -m jarvis autopilot` oder `python -m jarvis backtest`.")
    else:
        st.write(f"Stand: {bt.get('stand')}")
        st.dataframe(pd.DataFrame(bt["model_quality"]), use_container_width=True, hide_index=True)
        st.dataframe(pd.DataFrame(bt["summary"]), use_container_width=True, hide_index=True)
        for n in bt.get("notes", []):
            st.info(n)

with tab_chat:
    if True:
        from jarvis.gpt import make_jarvis
        if not LLM_ENABLED:
            st.caption("Offline-Modus (kostenlos): Konto · Picks · Strategien · Surebets · 'Team A vs Team B'.")
        if "jarvis" not in st.session_state:
            st.session_state.jarvis = make_jarvis(b)
            st.session_state.chat = []
        for role, text in st.session_state.chat:
            st.chat_message(role).write(text)
        if q := st.chat_input("Frag JARVIS … z. B. 'Welche Picks heute und warum?'"):
            st.session_state.chat.append(("user", q))
            st.chat_message("user").write(q)
            with st.spinner("JARVIS analysiert …"):
                a = st.session_state.jarvis.ask(q)
            st.session_state.chat.append(("assistant", a))
            st.chat_message("assistant").write(a)

with tab_match:
    lg = st.selectbox("Liga", list(b.leagues()), format_func=lambda k: f"{k} · {b.leagues()[k]}")
    teams = b.predictor.dc[lg].teams if b.predictor and lg in b.predictor.dc else []
    if not teams:
        st.info("Für diese Liga ist noch kein Modell trainiert.")
    else:
        h = st.selectbox("Heim", teams)
        a = st.selectbox("Auswärts", [t for t in teams if t != h])
        r = b.match_analysis(lg, h, a)
        dc = r["dixon_coles"]
        m = st.columns(6)
        for col, (k, lab) in zip(m, [("H", "Heim"), ("D", "Remis"), ("A", "Auswärts"),
                                     ("O25", "Über 2,5"), ("BTTS", "Beide treffen"), ("xg_home", "xG Heim")]):
            col.metric(lab, f"{dc[k]:.1%}" if k != "xg_home" else f"{dc[k]:.2f} : {dc['xg_away']:.2f}")
        st.caption("Faire Quote = 1 / Wahrscheinlichkeit. Nur wetten, wenn die angebotene Quote deutlich darüber liegt.")
        st.subheader(f"Teamstärken {b.leagues()[lg]}")
        st.dataframe(pd.DataFrame(b.team_ratings(lg)), use_container_width=True, hide_index=True)
