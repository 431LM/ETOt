#!/usr/bin/env python3
"""Baut dist/TOI-App.html (eine Datei) und docs/app/index.html (GitHub Pages) aus web/index.html.

Alle lokalen <script src="…"> werden eingebettet; die Engine bekommt id="toi-engine-src",
damit der Web Worker sie verwenden kann.
"""
import re
from pathlib import Path

WEB = Path(__file__).resolve().parent
OUT = WEB.parent / "dist" / "TOI-App.html"
PAGES = WEB.parent / "docs" / "app" / "index.html"


def main() -> None:
    html = (WEB / "index.html").read_text(encoding="utf-8")

    def inline(m: re.Match) -> str:
        src = m.group(1)
        code = (WEB / src).read_text(encoding="utf-8").replace("</script", "<\\/script")
        sid = ' id="toi-engine-src"' if src == "toi-engine.js" else ""
        return f"<script{sid}>/* {src} */\n{code}\n</script>"

    html, n = re.subn(r'<script src="((?:vendor|js)/[^"]+\.js|toi-engine\.js)"></script>', inline, html)
    if n < 5:
        raise SystemExit(f"Erwartet ≥ 5 Skripte, gefunden {n}")
    for p in (OUT, PAGES):
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(html, encoding="utf-8")
    (PAGES.parent.parent / ".nojekyll").write_text("", encoding="utf-8")
    print(f"{OUT} ({OUT.stat().st_size // 1024} KB), {n} Skripte eingebettet")
    print(f"{PAGES} (GitHub Pages)")


if __name__ == "__main__":
    main()
