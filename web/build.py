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
    if n < 13:
        raise SystemExit(f"Erwartet ≥ 13 Skripte, gefunden {n}")
    # Forschungsdaten einbetten (Registry, kompakte Lab-Ergebnisse, Katalog) – reproduzierbare Datenbasis
    import json
    root = WEB.parent
    res = json.loads((root / "research" / "results.json").read_text(encoding="utf-8"))
    keep = ["strategy", "version", "market", "tf", "from", "to", "cut", "bars", "full", "is", "oos", "exposure", "costSensitivity", "monteCarlo", "dsr", "pbo",
            "paramStability", "regime", "sessions", "trials", "gate", "dataSource", "fetchedAt", "validation", "costNote"]
    compact = [{k: r[k] for k in keep if k in r} | {"walkForward": {"metrics": r["walkForward"]["metrics"], "positiveFolds": r["walkForward"]["positiveFolds"],
               "folds": [{"test": f["test"], "testTrades": f["testTrades"], "testExpR": f["testExpR"], "params": f["params"]} for f in r["walkForward"]["folds"]]}} for r in res["results"]]
    payload = {"registry": json.loads((root / "strategies" / "registry.json").read_text(encoding="utf-8")),
               "results": {"run": res["run"], "generated": res["generated"], "gate": res["gate"], "results": compact},
               "catalog": json.loads((root / "research" / "catalog.json").read_text(encoding="utf-8")),
               "patterns": json.loads((root / "research" / "patterns.json").read_text(encoding="utf-8"))}
    # Größe begrenzen: Gate-Details stehen in den Ergebnissen (nicht doppelt), Zahlen auf 4 Nachkommastellen
    for st in payload["registry"]["strategies"]:
        for dep in st.get("deployments", {}).values():
            dep.pop("gate", None)
    def rnd(x):
        if isinstance(x, float):
            return round(x, 4) if x == x and abs(x) != float("inf") else None
        if isinstance(x, list):
            return [rnd(v) for v in x]
        if isinstance(x, dict):
            return {k: rnd(v) for k, v in x.items()}
        return x
    payload = rnd(payload)
    blob = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    html = html.replace("</head>", f'<script id="toi-research" type="application/json">{blob}</script>\n</head>', 1)  # vor den App-Skripten, damit beim Start lesbar
    for p in (OUT, PAGES):
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(html, encoding="utf-8")
    (PAGES.parent.parent / ".nojekyll").write_text("", encoding="utf-8")
    print(f"{OUT} ({OUT.stat().st_size // 1024} KB), {n} Skripte eingebettet")
    print(f"{PAGES} (GitHub Pages)")


if __name__ == "__main__":
    main()
