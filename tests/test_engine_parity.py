"""
Parität: Die JavaScript-Engine der Web-App (web/toi-engine.js) muss Bar für Bar dieselben
Ergebnisse liefern wie das Python-Referenzmodell. Benötigt Node.js (sonst übersprungen).
"""
from __future__ import annotations

import json
import math
import shutil
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
import toi_model as m  # noqa: E402

NODE = shutil.which("node")
RUNNER = ROOT / "web" / "test" / "parity_runner.js"


def _close(a, b, tol=1e-9):
    if a is None or (isinstance(a, float) and math.isnan(a)):
        return b is None or (isinstance(b, float) and math.isnan(b))
    if b is None:
        return False
    if isinstance(a, bool) or isinstance(b, bool):
        return a == b
    return abs(a - b) <= tol * max(1.0, abs(a), abs(b))


@unittest.skipUnless(NODE, "Node.js nicht installiert")
class TestEngineParity(unittest.TestCase):
    def _compare(self, bars):
        payload = json.dumps([b.__dict__ for b in bars])
        out = subprocess.run([NODE, str(RUNNER)], input=payload, capture_output=True, text=True, check=True)
        js = json.loads(out.stdout)
        py = m.run(bars)
        self.assertEqual(len(js), len(py))
        for i, (j, p) in enumerate(zip(js, py)):
            exp = [p.score_l, p.score_s, p.buy, p.sell, p.struct_state, p.res_bot, p.sup_top,
                   p.sl_l, p.tp1_l, p.sl_s, p.tp1_s, list(p.stats)]
            for k, (a, b) in enumerate(zip(exp, j)):
                if isinstance(a, list):
                    self.assertEqual(a, b, f"Bar {i} Feld {k}")
                else:
                    self.assertTrue(_close(a, b), f"Bar {i} Feld {k}: Python {a} != JS {b}")
        return py

    def test_parity_random(self):
        py = self._compare(m.synthetic_gold(2500, seed=7))
        self.assertGreater(sum(r.buy or r.sell for r in py), 10)

    def test_parity_no_volume(self):
        self._compare(m.synthetic_gold(1200, seed=3, with_volume=False))

    def test_parity_trends(self):
        self._compare(m.trending(1200, direction=1))
        self._compare(m.trending(1200, direction=-1))


if __name__ == "__main__":
    unittest.main(verbosity=2)
