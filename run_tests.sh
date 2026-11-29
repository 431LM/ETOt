#!/usr/bin/env bash
# Führt statischen Pine-Lint und alle Unit-Tests aus. Nur Python-Standardbibliothek nötig.
set -euo pipefail
cd "$(dirname "$0")"
echo "== Pine-Lint"
python3 tools/pine_lint.py src/TOI.pine
echo
echo "== Unit-Tests (Referenzmodell + Lint-Regeln)"
python3 -m unittest discover -s tests -v
