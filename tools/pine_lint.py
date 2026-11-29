#!/usr/bin/env python3
"""
pine_lint.py – statischer Prüfer für TOI-Pine-Script-Dateien (nur Python-Standardbibliothek).

WICHTIG: Dies ist KEIN Pine-Compiler. Er findet strukturelle Fehler und Verstöße gegen die
Projektregeln (Version, Overlay, Lookahead, Zukunftsreferenzen, v6-Fallen). Ob das Skript in
TradingView kompiliert, lässt sich nur im TradingView Pine Editor prüfen.

Aufruf:  python3 tools/pine_lint.py src/TOI.pine
Exit-Code 0 = keine Fehler (Warnungen möglich), 1 = Fehler gefunden.
"""
from __future__ import annotations

import re
import sys
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Finding:
    code: str
    severity: str  # "ERROR" | "WARN"
    line: int
    message: str

    def __str__(self) -> str:
        return f"{self.severity:5} {self.code} Zeile {self.line}: {self.message}"


def strip_strings_and_comments(line: str) -> str:
    """Ersetzt String-Inhalte durch Platzhalter und entfernt //-Kommentare."""
    out = []
    i = 0
    quote = None
    while i < len(line):
        ch = line[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
                out.append(ch)
            else:
                out.append("_")
            i += 1
            continue
        if ch in ("'", '"'):
            quote = ch
            out.append(ch)
            i += 1
            continue
        if line.startswith("//", i):
            break
        out.append(ch)
        i += 1
    return "".join(out)


FUNC_DEF = re.compile(r"^(method\s+)?[A-Za-z_][A-Za-z0-9_]*\s*\(.*\)\s*=>\s*$")
TYPE_DEF = re.compile(r"^(export\s+)?type\s+[A-Za-z_]")
TA_CALL = re.compile(r"\bta\.[a-z_]+\s*\(")
REQ_CALL = re.compile(r"\brequest\.[a-z_]+\s*\(")
NEG_HIST = re.compile(r"\[\s*-\s*\d")
POS_OFFSET = re.compile(r"\boffset\s*=\s*\+?\s*[1-9]")
LAZY_TA = re.compile(r"\b(and|or)\b.*\bta\.[a-z_]+\s*\(")
NA_ASSIGN_BOOL = re.compile(r"^\s*(var\s+)?bool\s+\w+\s*=\s*na\s*$")
PLOT_LIKE = re.compile(r"^\s*(plot|plotshape|plotchar|plotarrow|bgcolor|barcolor|fill|alertcondition|hline)\s*\(")
INPUT_CALL = re.compile(r"\binput\.[a-z]+\s*\(|\binput\s*\(")


def lint(text: str) -> list[Finding]:
    findings: list[Finding] = []
    lines = text.splitlines()

    # E001 – Versionskopf
    if not lines or lines[0].strip() != "//@version=6":
        findings.append(Finding("E001", "ERROR", 1, "Erste Zeile muss exakt '//@version=6' sein."))

    code_lines = [strip_strings_and_comments(l) for l in lines]
    joined = "\n".join(code_lines)

    # E002 – indicator(... overlay = true ...)
    m = re.search(r"^indicator\s*\((.*)\)\s*$", joined, re.M)
    if not m:
        findings.append(Finding("E002", "ERROR", 1, "Keine indicator()-Deklaration gefunden."))
    elif not re.search(r"\boverlay\s*=\s*true\b", m.group(1)):
        findings.append(Finding("E002", "ERROR", 1, "indicator() muss overlay = true setzen."))
    if re.search(r"^\s*strategy\s*\(", joined, re.M):
        findings.append(Finding("E002", "ERROR", 1, "strategy() ist nicht erlaubt – TOI ist ein Indikator."))

    # Klammer-Balance (global, ohne Strings/Kommentare)
    depth = {"(": 0, "[": 0}
    pairs = {")": "(", "]": "["}
    for n, cl in enumerate(code_lines, 1):
        for ch in cl:
            if ch in depth:
                depth[ch] += 1
            elif ch in pairs:
                depth[pairs[ch]] -= 1
                if depth[pairs[ch]] < 0:
                    findings.append(Finding("E004", "ERROR", n, f"Unerwartetes '{ch}'."))
                    depth[pairs[ch]] = 0
    for k, v in depth.items():
        if v != 0:
            findings.append(Finding("E004", "ERROR", len(lines), f"Unausgeglichene Klammer '{k}' (Differenz {v})."))

    func_body = False
    for n, (raw, cl) in enumerate(zip(lines, code_lines), 1):
        if "\t" in raw[: len(raw) - len(raw.lstrip())]:
            findings.append(Finding("E005", "ERROR", n, "Tab-Einrückung – bitte 4 Leerzeichen verwenden."))
        stripped = cl.strip()
        if not stripped:
            continue
        indent = len(cl) - len(cl.lstrip(" "))

        # Funktionskontext verfolgen (Funktionen/Typen nur auf oberster Ebene)
        if indent == 0:
            func_body = bool(FUNC_DEF.match(stripped)) or bool(TYPE_DEF.match(stripped))

        # E003 – lookahead_on nur zusammen mit [1] im selben Aufruf
        if "lookahead_on" in cl:
            if not re.search(r"\)\s*\[\s*1\s*\]|\w\s*\[\s*1\s*\]", cl):
                findings.append(Finding("E003", "ERROR", n, "barmerge.lookahead_on ohne [1]-Verschiebung = Lookahead-Bias."))
        # E006 – negative History-Referenz (Zukunft)
        if NEG_HIST.search(cl):
            findings.append(Finding("E006", "ERROR", n, "Negative History-Referenz ([-n]) greift auf Zukunftsdaten zu."))
        # E007 – positiver Plot-Offset verschiebt Daten in die Zukunft
        if PLOT_LIKE.match(cl) and POS_OFFSET.search(cl):
            findings.append(Finding("E007", "ERROR", n, "Positiver offset in Plot-Funktion verschiebt Werte nach rechts."))
        # E008 – bool darf in v6 nicht na sein
        if NA_ASSIGN_BOOL.search(cl):
            findings.append(Finding("E008", "ERROR", n, "bool-Variable mit na initialisiert (in Pine v6 unzulässig)."))
        # E009 – request.* nur auf oberster Ebene
        if REQ_CALL.search(cl) and indent > 0:
            findings.append(Finding("E009", "ERROR", n, "request.*-Aufruf in lokalem Block."))
        # E010 – Plot/Alert-Funktionen nur global
        if PLOT_LIKE.match(cl) and indent > 0:
            findings.append(Finding("E010", "ERROR", n, "plot*/bgcolor/alertcondition sind nur im globalen Scope erlaubt."))
        # W001 – ta.* in bedingtem Block (nicht Funktionskörper) → inkonsistente Historie
        if TA_CALL.search(cl) and indent > 0 and not func_body:
            findings.append(Finding("W001", "WARN", n, "ta.*-Aufruf in bedingtem Block – sollte jede Bar laufen."))
        # W002 – ta.* rechts von and/or (v6 wertet lazy aus)
        if LAZY_TA.search(cl):
            findings.append(Finding("W002", "WARN", n, "ta.*-Aufruf rechts von and/or wird in v6 evtl. nicht jede Bar ausgeführt."))
        # W003 – Echtzeit-Zeitstempel in Logik
        if re.search(r"\btimenow\b", cl):
            findings.append(Finding("W003", "WARN", n, "timenow ist nicht reproduzierbar (repaintet)."))
        # W004 – varip erlaubt Intrabar-Zustand
        if re.search(r"^\s*varip\b", cl):
            findings.append(Finding("W004", "WARN", n, "varip-Zustand ändert sich intrabar (Repainting-Risiko)."))

    # E011 – Aufruf von Funktionen, die nicht deklariert sind (nur f_*-Konvention)
    declared = set(re.findall(r"^(f_[A-Za-z0-9_]+)\s*\(.*\)\s*=>", joined, re.M))
    for n, cl in enumerate(code_lines, 1):
        for name in re.findall(r"\b(f_[A-Za-z0-9_]+)\s*\(", cl):
            if name not in declared:
                findings.append(Finding("E011", "ERROR", n, f"Funktion {name} wird verwendet, aber nicht deklariert."))
    # E012 – Verwendung vor Deklaration (f_*-Funktionen)
    first_decl: dict[str, int] = {}
    for n, cl in enumerate(code_lines, 1):
        md = re.match(r"^(f_[A-Za-z0-9_]+)\s*\(.*\)\s*=>", cl)
        if md and md.group(1) not in first_decl:
            first_decl[md.group(1)] = n
    for n, cl in enumerate(code_lines, 1):
        for name in re.findall(r"\b(f_[A-Za-z0-9_]+)\s*\(", cl):
            if name in first_decl and n < first_decl[name]:
                findings.append(Finding("E012", "ERROR", n, f"{name} wird vor der Deklaration (Zeile {first_decl[name]}) verwendet."))

    # I001 – Kennzahlen (informativ)
    n_inputs = sum(len(INPUT_CALL.findall(cl)) for cl in code_lines)
    n_plots = sum(1 for cl in code_lines if re.match(r"^\s*(plot|plotshape|plotchar|bgcolor)\s*\(", cl))
    if n_plots > 64:
        findings.append(Finding("E013", "ERROR", 1, f"{n_plots} Plot-Aufrufe – TradingView-Limit ist 64."))
    findings.append(Finding("I001", "INFO", 1, f"{n_inputs} Inputs, {n_plots} Plot-Aufrufe, {len(lines)} Zeilen."))
    return findings


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__)
        return 2
    rc = 0
    for path in argv[1:]:
        text = Path(path).read_text(encoding="utf-8")
        res = lint(text)
        print(f"== {path}")
        for f in res:
            print("  " + str(f))
        errors = [f for f in res if f.severity == "ERROR"]
        warns = [f for f in res if f.severity == "WARN"]
        print(f"  → {len(errors)} Fehler, {len(warns)} Warnungen")
        if errors:
            rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv))
