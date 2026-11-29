#!/usr/bin/env bash
# Führt alle Prüfungen aus: Pine-Lint, Python-Referenzmodell, JS-Engine (Node) und Parität Python ↔ JS.
set -euo pipefail
cd "$(dirname "$0")"
echo "== Pine-Lint"
python3 tools/pine_lint.py src/TOI.pine
echo
echo "== Python: Referenzmodell, Lint-Regeln, Parität mit Web-Engine"
python3 -m unittest discover -s tests -v
echo
if command -v node >/dev/null; then
  echo "== Node: Web-Engine"
  node --test web/test/engine.test.js web/test/paper.test.js web/test/patterns.test.js web/test/runner.test.js
else
  echo "== Node nicht installiert – Web-Engine-Tests übersprungen"
fi
