#!/usr/bin/env python3
"""Baut dist/TOI-App.html: index.html mit eingebetteter Chart-Bibliothek und Engine (eine Datei)."""
from pathlib import Path

WEB = Path(__file__).resolve().parent
OUT = WEB.parent / "dist" / "TOI-App.html"


def main() -> None:
    html = (WEB / "index.html").read_text(encoding="utf-8")
    for src in ("vendor/lightweight-charts.standalone.production.js", "toi-engine.js"):
        tag = f'<script src="{src}"></script>'
        if tag not in html:
            raise SystemExit(f"Script-Tag fehlt: {tag}")
        code = (WEB / src).read_text(encoding="utf-8").replace("</script", "<\\/script")
        html = html.replace(tag, f"<script>/* {src} */\n{code}\n</script>")
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text(html, encoding="utf-8")
    print(f"{OUT} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
