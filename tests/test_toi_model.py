"""
Automatisierte Tests für das TOI-Referenzmodell und den Pine-Linter.
Aufruf (Projektwurzel):  python3 -m unittest discover -s tests -v
Nur Standardbibliothek.
"""
from __future__ import annotations

import math
import sys
import unittest
from dataclasses import replace
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
sys.path.insert(0, str(ROOT / "tools"))

import toi_model as m  # noqa: E402
import pine_lint  # noqa: E402

PINE = ROOT / "src" / "TOI.pine"


def same(a, b, tol=1e-9) -> bool:
    if m.na(a) and m.na(b):
        return True
    if isinstance(a, float) or isinstance(b, float):
        if m.na(a) or m.na(b):
            return False
        return abs(a - b) <= tol * max(1.0, abs(a), abs(b))
    return a == b


class TestPrimitives(unittest.TestCase):
    def test_ema_of_constant_is_constant(self):
        e = m.ema([5.0] * 50, 9)
        self.assertTrue(all(m.na(x) for x in e[:8]))
        self.assertTrue(all(abs(x - 5.0) < 1e-12 for x in e[8:]))

    def test_rsi_extremes(self):
        up = m.rsi([float(i) for i in range(60)], 14)
        dn = m.rsi([float(-i) for i in range(60)], 14)
        self.assertEqual(up[-1], 100.0)
        self.assertEqual(dn[-1], 0.0)

    def test_atr_constant_range(self):
        bars = [m.Bar(i * 60, 10, 11, 9, 10, 1) for i in range(60)]
        self.assertAlmostEqual(m.atr(bars, 14)[-1], 2.0)

    def test_linreg_slope_on_line(self):
        src = [3.0 + 0.5 * i for i in range(40)]
        lr0, lr1 = m.linreg(src, 20, 0), m.linreg(src, 20, 1)
        self.assertAlmostEqual(lr0[-1] - lr1[-1], 0.5)
        self.assertAlmostEqual(lr0[-1], src[-1])

    def test_crossover_needs_prev_values(self):
        self.assertFalse(m.crossover(2, 1, m.NA, 1))
        self.assertTrue(m.crossover(2, 1, 0.5, 1))
        self.assertFalse(m.crossover(2, 1, 1.5, 1))


class TestNoLookahead(unittest.TestCase):
    """Kausalität: Ergebnisse für Bar i dürfen nicht von Bars > i abhängen."""

    @classmethod
    def setUpClass(cls):
        cls.data = m.synthetic_gold(1600, seed=11)
        cls.full = m.run(cls.data)

    def test_prefix_equals_full(self):
        for cut in (350, 777, 1200, 1599):
            pref = m.run(self.data[:cut])
            for i in range(cut):
                a, b = pref[i], self.full[i]
                for fld in a.__dataclass_fields__:
                    self.assertTrue(same(getattr(a, fld), getattr(b, fld)),
                                    f"Bar {i}, Feld {fld}: {getattr(a, fld)} != {getattr(b, fld)} (cut={cut})")

    def test_future_shock_does_not_change_past(self):
        data = list(self.data)
        k = 1000
        shocked = data[:k] + [m.Bar(b.time, b.open + 80, b.high + 80, b.low + 80, b.close + 80, b.volume) for b in data[k:]]
        res = m.run(shocked)
        for i in range(k):
            self.assertEqual(res[i].buy, self.full[i].buy)
            self.assertEqual(res[i].sell, self.full[i].sell)
            self.assertTrue(same(res[i].score_l, self.full[i].score_l))


class TestPivotConfirmation(unittest.TestCase):
    def test_pivot_reported_exactly_r_bars_later(self):
        highs = [1, 2, 3, 4, 5, 9, 5, 4, 3, 2, 1, 1, 1]
        ph = m.pivot([float(x) for x in highs], 3, 3, True)
        idx = [i for i, v in enumerate(ph) if not m.na(v)]
        self.assertEqual(idx, [8])          # Pivot-Bar 5 + R(3)
        self.assertEqual(ph[8], 9.0)

    def test_no_pivot_before_confirmation(self):
        highs = [1.0, 2, 3, 4, 5, 9, 5, 4]   # nur 2 Bars nach dem Hoch – bei R=3 unbestätigt
        ph = m.pivot(highs, 3, 3, True)
        self.assertTrue(all(m.na(v) for v in ph))

    def test_engine_swings_only_after_confirmation(self):
        data = m.synthetic_gold(800, seed=5)
        p = m.Params()
        res = m.run(data, p)
        for i, r in enumerate(res):
            if r.new_ph:
                c = i - p.swing_r
                self.assertEqual(r.last_sh, data[c].high)
                self.assertGreaterEqual(i - c, p.swing_r)


class TestSymmetry(unittest.TestCase):
    def test_mirrored_series_swaps_long_and_short(self):
        data = m.synthetic_gold(1500, seed=21)
        a = m.run(data)
        b = m.run(m.mirror(data))
        mism_score = sum(1 for x, y in zip(a, b) if abs(x.score_l - y.score_s) > 1e-6 or abs(x.score_s - y.score_l) > 1e-6)
        mism_sig = sum(1 for x, y in zip(a, b) if x.buy != y.sell or x.sell != y.buy)
        # Gleitkomma-Rundung bei exakten Gleichheiten kann vereinzelt abweichen
        self.assertLessEqual(mism_score, len(a) * 0.005, f"{mism_score} Score-Abweichungen")
        self.assertLessEqual(mism_sig, 2, f"{mism_sig} Signal-Abweichungen")


class TestSignalLogic(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.p = m.Params()
        cls.data = m.synthetic_gold(3000, seed=7)
        cls.res = m.run(cls.data, cls.p)

    def test_scores_bounded(self):
        for r in self.res:
            self.assertGreaterEqual(r.score_l, 0.0)
            self.assertLessEqual(r.score_l, 100.0)
            self.assertGreaterEqual(r.score_s, 0.0)
            self.assertLessEqual(r.score_s, 100.0)

    def test_no_signal_during_warmup(self):
        warm = max(self.p.ema_trend, self.p.atr_base_len)
        self.assertFalse(any(r.buy or r.sell for r in self.res[:warm]))

    def test_never_buy_and_sell_same_bar(self):
        self.assertFalse(any(r.buy and r.sell for r in self.res))

    def test_signals_respect_threshold_and_edge(self):
        for r in self.res:
            if r.buy:
                self.assertGreaterEqual(r.score_l, self.p.threshold)
                self.assertGreaterEqual(r.score_l - r.score_s, self.p.min_edge)
            if r.sell:
                self.assertGreaterEqual(r.score_s, self.p.threshold)
                self.assertGreaterEqual(r.score_s - r.score_l, self.p.min_edge)

    def test_cooldown(self):
        last = None
        for i, r in enumerate(self.res):
            if r.buy:
                if last is not None:
                    self.assertGreaterEqual(i - last, self.p.cooldown)
                last = i

    def test_stop_and_target_geometry(self):
        for r in self.res:
            if r.buy:
                self.assertLess(r.sl_l, r.tp1_l)
            if r.sell:
                self.assertGreater(r.sl_s, r.tp1_s)

    def test_stats_consistent(self):
        sig, win, loss, to = self.res[-1].stats
        self.assertEqual(sig, sum(1 for r in self.res if r.buy or r.sell))
        self.assertLessEqual(win + loss + to, sig)

    def test_some_signals_produced(self):
        self.assertGreater(sum(r.buy for r in self.res), 0)
        self.assertGreater(sum(r.sell for r in self.res), 0)

    def test_uptrend_bias(self):
        up = m.run(m.trending(1500, direction=1))
        dn = m.run(m.trending(1500, direction=-1))
        self.assertGreater(sum(r.buy for r in up), sum(r.sell for r in up))
        self.assertGreater(sum(r.sell for r in dn), sum(r.buy for r in dn))

    def test_missing_volume_is_excluded_not_penalised(self):
        """Ohne Volumen fallen VWAP/Volumen aus der Normierung – Score bleibt 0–100."""
        res = m.run(m.synthetic_gold(1200, seed=7, with_volume=False))
        self.assertTrue(all(0.0 <= r.score_l <= 100.0 for r in res))
        self.assertGreater(max(r.score_l for r in res), 60.0)


class TestStatsRules(unittest.TestCase):
    def test_same_bar_sl_and_tp_counts_as_loss(self):
        """Konservativ: SL und TP1 in derselben Bar → Verlust (Long und Short)."""
        self.assertEqual(m.eval_trade(1, 99.0, 101.0, 98.0, 102.0), "loss")
        self.assertEqual(m.eval_trade(-1, 101.0, 99.0, 98.0, 102.0), "loss")

    def test_win_and_open(self):
        self.assertEqual(m.eval_trade(1, 99.0, 101.0, 99.5, 101.0), "win")
        self.assertEqual(m.eval_trade(-1, 101.0, 99.0, 99.0, 100.5), "win")
        self.assertEqual(m.eval_trade(1, 99.0, 101.0, 99.5, 100.5), "open")


class TestProjection(unittest.TestCase):
    def test_cone_ordering_and_widening(self):
        p = m.Params()
        b, u, d = m.project(2650.0, 1.2, 0.05, p)
        self.assertEqual(len(b), p.proj_bars + 1)
        for k in range(len(b)):
            self.assertGreaterEqual(u[k], b[k])
            self.assertLessEqual(d[k], b[k])
        widths = [u[k] - d[k] for k in range(len(b))]
        self.assertTrue(all(widths[k + 1] > widths[k] for k in range(len(widths) - 1)))

    def test_drift_cap(self):
        p = m.Params()
        b, _, _ = m.project(100.0, 1.0, 50.0, p)   # absurde Steigung wird begrenzt
        max_total = p.drift_cap * sum(p.proj_damp ** k for k in range(1, p.proj_bars + 1))
        self.assertLessEqual(b[-1] - 100.0, max_total + 1e-9)

    def test_sr_dampening(self):
        p = m.Params()
        _, u_free, _ = m.project(100.0, 1.0, 0.2, p)
        _, u_cap, _ = m.project(100.0, 1.0, 0.2, p, res_bot=101.0)
        self.assertLess(u_cap[-1], u_free[-1])
        self.assertGreater(u_cap[-1], 101.0)


class TestPineLint(unittest.TestCase):
    def test_project_file_has_no_lint_errors(self):
        res = pine_lint.lint(PINE.read_text(encoding="utf-8"))
        errors = [str(f) for f in res if f.severity in ("ERROR", "WARN")]
        self.assertEqual(errors, [])

    def test_linter_detects_violations(self):
        bad = "\n".join([
            "//@version=5",
            'indicator("x", overlay = false)',
            "a = close[-1]",
            'b = request.security(syminfo.tickerid, "15", close, lookahead = barmerge.lookahead_on)',
            'plot(close, offset = 3)',
            "bool c = na",
            "if true",
            "    x = ta.sma(close, 10)",
        ])
        codes = {f.code for f in pine_lint.lint(bad)}
        for c in ("E001", "E002", "E003", "E006", "E007", "E008", "W001"):
            self.assertIn(c, codes)

    def test_pine_mirrors_key_logic(self):
        """Grobe Konsistenzprüfung: Kernausdrücke, die das Modell nachbildet, stehen im Pine-Code."""
        src = PINE.read_text(encoding="utf-8")
        for needle in (
            "bool  newPH = confBar and not na(phRaw)",
            "f_htfDir(iHtfFast, iHtfSlow)[1], lookahead = barmerge.lookahead_on",
            "scoreL - scoreS >= iMinEdge",
            "and not rawBuy",
            "math.max(cooldown, 1)",
            "if hitSL",
            "float score = avail > 0 ? earned / avail * 100.0 : 0.0",
        ):
            self.assertIn(needle, src)


if __name__ == "__main__":
    unittest.main(verbosity=2)
