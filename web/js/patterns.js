/*
 * patterns.js – Chart-Pattern-Erkennung (Formationen aus Swingpunkten). Browser: window.TOIPatterns · Node: module.exports
 *
 * Grundsätze (überprüft in web/test/patterns-geo.test.js):
 *  · KAUSAL: Ein Swingpunkt gilt erst als bekannt, wenn k Kerzen rechts von ihm geschlossen sind (Bestätigungskerze).
 *    Eine Formation wird auf der Bestätigungskerze ihres letzten Swingpunkts erkannt (detIdx) – nie früher.
 *  · KEIN REPAINT: Punkte, Linien, Ziel, Stop und Regeln einer erkannten Formation werden danach nie verändert.
 *    Nur der Status entwickelt sich vorwärts (FORMING → CONFIRMED → TARGET_HIT/FAILED/TIMEOUT, oder INVALIDATED/EXPIRED),
 *    jeweils mit Zeitstempel. Prüfung: scan(bars[0..t]) liefert dieselben Formationen wie scan(bars) bis t.
 *  · Erkennung ≠ Profitabilität. Ob eine Formation nach Kosten einen Vorteil hat, prüft ausschließlich das Strategy Lab.
 *
 * Definitionen: klassische Lehrbuch-Formationen (Edwards & Magee, „Technical Analysis of Stock Trends“;
 * Bulkowski, „Encyclopedia of Chart Patterns“), hier in messbare Regeln übersetzt. Toleranzen in ATR(14).
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.TOIPatterns = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  const VERSION = "1.0";

  function atr(bars, n) {
    const out = new Array(bars.length).fill(NaN); let a = NaN;
    for (let i = 0; i < bars.length; i++) {
      const b = bars[i], tr = i ? Math.max(b.high - b.low, Math.abs(b.high - bars[i - 1].close), Math.abs(b.low - bars[i - 1].close)) : b.high - b.low;
      a = i < n ? (i === 0 ? tr : (a * i + tr) / (i + 1)) : (a * (n - 1) + tr) / n; out[i] = a;
    }
    return out;
  }
  const lineAt = (L, i) => (L.i2 === L.i1 ? L.p1 : L.p1 + (L.p2 - L.p1) * (i - L.i1) / (L.i2 - L.i1));
  const mkLine = (a, b, role, label) => ({ i1: a.i, t1: a.t, p1: a.p, i2: b.i, t2: b.t, p2: b.p, role, label });
  const hLine = (a, i2, t2, p, role, label) => ({ i1: a.i, t1: a.t, p1: p, i2, t2, p2: p, role, label });
  const R = (name, ok, value, required = true) => ({ name, ok: !!ok, value, required });
  const f2 = (x) => (Number.isFinite(x) ? x.toFixed(2) : "—");

  /** Katalog: Name, Kategorie, Richtung, Beschreibung, Bestätigung, Invalidierung, Trigger, Ziel (für Bibliothek und Doku). */
  const CATALOG = {
    "double-top": { name: "Double Top", category: "Umkehr · bärisch", dir: -1, family: "top",
      geometry: "Zwei Hochs auf ähnlichem Niveau, dazwischen ein Tal (Nackenlinie). Vorher Anstieg.",
      confirm: "Schlusskurs unter der Nackenlinie (Tief zwischen den Hochs).", invalid: "Schlusskurs über dem höheren der beiden Hochs vor dem Ausbruch.",
      trigger: "Short bei Schluss unter der Nackenlinie.", target: "Nackenlinie minus Formationshöhe (Hoch bis Nackenlinie).", stop: "Über dem höheren Hoch (+0,1 ATR)." },
    "double-bottom": { name: "Double Bottom", category: "Umkehr · bullisch", dir: 1, family: "bottom",
      geometry: "Zwei Tiefs auf ähnlichem Niveau, dazwischen ein Hoch (Nackenlinie). Vorher Abwärtsbewegung.",
      confirm: "Schlusskurs über der Nackenlinie.", invalid: "Schlusskurs unter dem tieferen Tief vor dem Ausbruch.",
      trigger: "Long bei Schluss über der Nackenlinie.", target: "Nackenlinie plus Formationshöhe.", stop: "Unter dem tieferen Tief (−0,1 ATR)." },
    "triple-top": { name: "Triple Top", category: "Umkehr · bärisch", dir: -1, family: "top",
      geometry: "Drei Hochs auf ähnlichem Niveau, zwei Täler dazwischen; Nackenlinie = tieferes Tal.",
      confirm: "Schlusskurs unter der Nackenlinie.", invalid: "Schlusskurs über dem höchsten Hoch.", trigger: "Short bei Schluss unter der Nackenlinie.",
      target: "Nackenlinie minus Formationshöhe.", stop: "Über dem höchsten Hoch (+0,1 ATR)." },
    "triple-bottom": { name: "Triple Bottom", category: "Umkehr · bullisch", dir: 1, family: "bottom",
      geometry: "Drei Tiefs auf ähnlichem Niveau, zwei Hochs dazwischen; Nackenlinie = höheres Hoch.",
      confirm: "Schlusskurs über der Nackenlinie.", invalid: "Schlusskurs unter dem tiefsten Tief.", trigger: "Long bei Schluss über der Nackenlinie.",
      target: "Nackenlinie plus Formationshöhe.", stop: "Unter dem tiefsten Tief (−0,1 ATR)." },
    "head-shoulders": { name: "Head and Shoulders", category: "Umkehr · bärisch", dir: -1, family: "top",
      geometry: "Linke Schulter, höherer Kopf, rechte Schulter auf ähnlicher Höhe wie die linke; Nackenlinie durch die beiden Täler (darf geneigt sein).",
      confirm: "Schlusskurs unter der Nackenlinie.", invalid: "Schlusskurs über der rechten Schulter vor dem Ausbruch.", trigger: "Short bei Schluss unter der Nackenlinie.",
      target: "Nackenlinie minus Kopfhöhe über der Nackenlinie.", stop: "Über der rechten Schulter (+0,1 ATR)." },
    "inverse-head-shoulders": { name: "Inverse Head and Shoulders", category: "Umkehr · bullisch", dir: 1, family: "bottom",
      geometry: "Spiegelbild: linke Schulter, tieferer Kopf, rechte Schulter; Nackenlinie durch die beiden Hochs.",
      confirm: "Schlusskurs über der Nackenlinie.", invalid: "Schlusskurs unter der rechten Schulter vor dem Ausbruch.", trigger: "Long bei Schluss über der Nackenlinie.",
      target: "Nackenlinie plus Kopftiefe unter der Nackenlinie.", stop: "Unter der rechten Schulter (−0,1 ATR)." },
    "ascending-triangle": { name: "Ascending Triangle", category: "Fortsetzung · bullisch", dir: 1, family: "triangle",
      geometry: "Waagerechte Widerstandslinie (zwei Hochs) und steigende Unterstützungslinie (zwei höhere Tiefs).",
      confirm: "Schlusskurs über der Widerstandslinie.", invalid: "Schlusskurs unter der steigenden Unterstützungslinie.", trigger: "Long bei Schluss über dem Widerstand.",
      target: "Ausbruchsniveau plus Höhe am Formationsbeginn.", stop: "Unter dem letzten Tief (−0,1 ATR)." },
    "descending-triangle": { name: "Descending Triangle", category: "Fortsetzung · bärisch", dir: -1, family: "triangle",
      geometry: "Waagerechte Unterstützung (zwei Tiefs) und fallende Widerstandslinie (zwei tiefere Hochs).",
      confirm: "Schlusskurs unter der Unterstützung.", invalid: "Schlusskurs über der fallenden Widerstandslinie.", trigger: "Short bei Schluss unter der Unterstützung.",
      target: "Ausbruchsniveau minus Höhe am Formationsbeginn.", stop: "Über dem letzten Hoch (+0,1 ATR)." },
    "symmetrical-triangle": { name: "Symmetrical Triangle", category: "Fortsetzung · neutral (Ausbruchsrichtung)", dir: 0, family: "triangle",
      geometry: "Fallende Hochs und steigende Tiefs laufen zusammen.",
      confirm: "Schlusskurs außerhalb einer der beiden Linien – bestimmt die Richtung.", invalid: "Kein Ausbruch innerhalb der Formationsbreite (verfällt).",
      trigger: "Long/Short in Ausbruchsrichtung.", target: "Ausbruchsniveau ± Höhe am Formationsbeginn.", stop: "Gegenüberliegende Linie zum Ausbruchszeitpunkt." },
    "rising-wedge": { name: "Rising Wedge", category: "Umkehr/Fortsetzung · bärisch", dir: -1, family: "wedge",
      geometry: "Hochs und Tiefs steigen, die Tiefs steiler – die Linien laufen nach oben zusammen.",
      confirm: "Schlusskurs unter der unteren Linie.", invalid: "Schlusskurs über der oberen Linie.", trigger: "Short bei Schluss unter der unteren Linie.",
      target: "Ausbruchsniveau minus Höhe am Formationsbeginn.", stop: "Über dem letzten Hoch (+0,1 ATR)." },
    "falling-wedge": { name: "Falling Wedge", category: "Umkehr/Fortsetzung · bullisch", dir: 1, family: "wedge",
      geometry: "Hochs und Tiefs fallen, die Hochs steiler – die Linien laufen nach unten zusammen.",
      confirm: "Schlusskurs über der oberen Linie.", invalid: "Schlusskurs unter der unteren Linie.", trigger: "Long bei Schluss über der oberen Linie.",
      target: "Ausbruchsniveau plus Höhe am Formationsbeginn.", stop: "Unter dem letzten Tief (−0,1 ATR)." },
    "rectangle": { name: "Rectangle (Range)", category: "Fortsetzung · neutral (Ausbruchsrichtung)", dir: 0, family: "rectangle",
      geometry: "Zwei Hochs und zwei Tiefs jeweils auf ähnlichem Niveau – waagerechter Kanal.",
      confirm: "Schlusskurs außerhalb des Kanals – bestimmt die Richtung.", invalid: "Kein Ausbruch innerhalb der Formationsbreite (verfällt).",
      trigger: "Long/Short in Ausbruchsrichtung.", target: "Ausbruchsniveau ± Kanalhöhe.", stop: "Gegenüberliegende Kanalgrenze." },
    "bull-flag": { name: "Bull Flag", category: "Fortsetzung · bullisch", dir: 1, family: "flag",
      geometry: "Steiler Anstieg (Fahnenstange, ≥ 4 ATR), danach kurzer, leicht fallender paralleler Kanal (Flagge), Rücksetzer ≤ 50 % der Stange.",
      confirm: "Schlusskurs über der oberen Flaggenlinie.", invalid: "Schlusskurs unter dem Flaggentief.", trigger: "Long bei Schluss über der Flagge.",
      target: "Ausbruchsniveau plus Länge der Fahnenstange.", stop: "Unter dem letzten Flaggentief (−0,1 ATR)." },
    "bear-flag": { name: "Bear Flag", category: "Fortsetzung · bärisch", dir: -1, family: "flag",
      geometry: "Steiler Abfall (Fahnenstange), danach kurzer, leicht steigender paralleler Kanal, Erholung ≤ 50 % der Stange.",
      confirm: "Schlusskurs unter der unteren Flaggenlinie.", invalid: "Schlusskurs über dem Flaggenhoch.", trigger: "Short bei Schluss unter der Flagge.",
      target: "Ausbruchsniveau minus Länge der Fahnenstange.", stop: "Über dem letzten Flaggenhoch (+0,1 ATR)." },
    "bull-pennant": { name: "Bull Pennant", category: "Fortsetzung · bullisch", dir: 1, family: "flag",
      geometry: "Fahnenstange nach oben, danach kleines zusammenlaufendes Dreieck (Wimpel).",
      confirm: "Schlusskurs über der oberen Wimpellinie.", invalid: "Schlusskurs unter dem Wimpeltief.", trigger: "Long bei Schluss über dem Wimpel.",
      target: "Ausbruchsniveau plus Länge der Fahnenstange.", stop: "Unter dem letzten Wimpeltief (−0,1 ATR)." },
    "bear-pennant": { name: "Bear Pennant", category: "Fortsetzung · bärisch", dir: -1, family: "flag",
      geometry: "Fahnenstange nach unten, danach kleines zusammenlaufendes Dreieck.",
      confirm: "Schlusskurs unter der unteren Wimpellinie.", invalid: "Schlusskurs über dem Wimpelhoch.", trigger: "Short bei Schluss unter dem Wimpel.",
      target: "Ausbruchsniveau minus Länge der Fahnenstange.", stop: "Über dem letzten Wimpelhoch (+0,1 ATR)." },
    "cup-handle": { name: "Cup and Handle", category: "Fortsetzung · bullisch", dir: 1, family: "cup",
      geometry: "Gerundete Untertasse zwischen zwei Rändern auf ähnlicher Höhe (Tiefe ≥ 3 ATR, Breite ≥ 15 Kerzen, U-Form statt V), danach kleiner Rücksetzer (Henkel, ≤ 50 % der Tiefe).",
      confirm: "Schlusskurs über dem rechten Rand.", invalid: "Schlusskurs unter dem Henkeltief.", trigger: "Long bei Schluss über dem Rand.",
      target: "Rand plus Tassentiefe.", stop: "Unter dem Henkeltief (−0,1 ATR)." },
    "inverse-cup-handle": { name: "Inverse Cup and Handle", category: "Fortsetzung · bärisch", dir: -1, family: "cup",
      geometry: "Spiegelbild: gerundete umgedrehte Tasse, danach kleine Erholung (Henkel).",
      confirm: "Schlusskurs unter dem rechten Rand.", invalid: "Schlusskurs über dem Henkelhoch.", trigger: "Short bei Schluss unter dem Rand.",
      target: "Rand minus Tassentiefe.", stop: "Über dem Henkelhoch (+0,1 ATR)." },
  };
  const TYPES = Object.keys(CATALOG);

  /** Bestimmtheitsmaß einer quadratischen Anpassung (für „gerundet“) – a > 0 heißt nach oben geöffnet. */
  function quadFit(ys) {
    const n = ys.length; if (n < 5) return { a: 0, r2: 0, vx: 0.5 };
    let s = [0, 0, 0, 0, 0], t = [0, 0, 0];
    for (let k = 0; k < n; k++) { const x = k / (n - 1), y = ys[k]; let xp = 1; for (let e = 0; e <= 4; e++) { s[e] += xp; if (e <= 2) t[e] += xp * y; xp *= x; } }
    const M = [[s[0], s[1], s[2]], [s[1], s[2], s[3]], [s[2], s[3], s[4]]];
    const det = (m) => m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
    const D = det(M); if (Math.abs(D) < 1e-12) return { a: 0, r2: 0, vx: 0.5 };
    const col = (j) => M.map((row, r) => row.map((v, c) => (c === j ? t[r] : v)));
    const c0 = det(col(0)) / D, c1 = det(col(1)) / D, c2 = det(col(2)) / D;
    const mean = ys.reduce((a, b) => a + b, 0) / n; let ssr = 0, sst = 0;
    for (let k = 0; k < n; k++) { const x = k / (n - 1), f = c0 + c1 * x + c2 * x * x; ssr += (ys[k] - f) ** 2; sst += (ys[k] - mean) ** 2; }
    return { a: c2, r2: sst > 0 ? 1 - ssr / sst : 0, vx: c2 !== 0 ? -c1 / (2 * c2) : 0.5 };
  }

  /**
   * Formationen erkennen und ihren Verlauf verfolgen.
   * @param bars [{time, open, high, low, close, volume}] – geschlossene Kerzen, aufsteigend
   * @param opts { k: Swing-Stärke (Kerzen links/rechts, Standard 4), types: [..] }
   * @returns { patterns, pivots, atr }
   */
  function scan(bars, opts) {
    opts = opts || {};
    const k = opts.k || 4, n = bars.length, A = atr(bars, 14), types = new Set(opts.types || TYPES);
    const H = bars.map((b) => b.high), Lo = bars.map((b) => b.low), C = bars.map((b) => b.close);
    const piv = [], out = [], seen = new Set();
    const pt = (i, type, conf) => ({ i, t: bars[i].time, p: type === 1 ? H[i] : Lo[i], type, conf });
    function addPivot(p) {
      const last = piv[piv.length - 1];
      if (last && last.type === p.type) { if ((p.type === 1 && p.p > last.p) || (p.type === -1 && p.p < last.p)) { piv[piv.length - 1] = p; return true; } return false; }
      piv.push(p); return true;
    }
    function contained(i1, i2, up, lo, tol) { for (let j = i1; j <= i2; j++) if (C[j] > lineAt(up, j) + tol || C[j] < lineAt(lo, j) - tol) return false; return true; }
    function emit(inst, i) {
      const id = `${inst.type}:${inst.points.map((q) => q.t).join("-")}`;
      if (seen.has(id) || !types.has(inst.type)) return false;
      seen.add(id);
      Object.assign(inst, { id, version: VERSION, name: CATALOG[inst.type].name, family: CATALOG[inst.type].family, detIdx: i, detTime: bars[i].time, status: "FORMING",
        events: [{ i, t: bars[i].time, status: "FORMING", note: "Formation vollständig – Swingpunkt bestätigt" }], k });
      out.push(inst); return true;
    }

    function detect(i) {
      const a = A[i]; if (!(a > 0)) return;
      const tol = 0.5 * a, P = piv, m = P.length, last = P[m - 1];
      const found = new Set();
      const take = (inst) => { if (!found.has(inst.family || CATALOG[inst.type].family) && emit(inst, i)) found.add(CATALOG[inst.type].family); };
      // ── Umkehr oben/unten: Triple vor H&S vor Double (eine Formation je Familie und Swingpunkt)
      for (const sgn of [1, -1]) {
        if (last.type !== sgn || m < 4) continue;
        const ext = (q) => sgn * q.p; // „Höhe“ in Richtung der Extrempunkte
        if (m >= 6) {
          const [L0, X1, L2, X3, L4, X5] = P.slice(-6);
          // Triple
          const xs = [X1, X3, X5], hi = Math.max(...xs.map(ext)), lo = Math.min(...xs.map(ext)), neck = sgn === 1 ? Math.min(L2.p, L4.p) : Math.max(L2.p, L4.p);
          const h = sgn === 1 ? Math.max(X1.p, X3.p, X5.p) - neck : neck - Math.min(X1.p, X3.p, X5.p);
          const ttRules = [R("Drei Extrempunkte innerhalb ±0,6 ATR", hi - lo <= 1.2 * tol, f2((hi - lo) / a) + " ATR"), R("Formationshöhe ≥ 1,5 ATR", h >= 1.5 * a, f2(h / a) + " ATR"),
            R(sgn === 1 ? "Vorheriger Anstieg (Start unter der Nackenlinie)" : "Vorheriger Abfall (Start über der Nackenlinie)", sgn === 1 ? L0.p < neck : L0.p > neck, f2(L0.p)), R("Breite ≥ 15 Kerzen", X5.i - X1.i >= 15, X5.i - X1.i + " Kerzen")];
          if (ttRules.every((r) => r.ok)) {
            const extreme = sgn === 1 ? Math.max(X1.p, X3.p, X5.p) : Math.min(X1.p, X3.p, X5.p);
            take({ type: sgn === 1 ? "triple-top" : "triple-bottom", dir: -sgn, points: [{ ...L0, label: "Start" }, { ...X1, label: "1" }, { ...L2, label: "T" }, { ...X3, label: "2" }, { ...L4, label: "T" }, { ...X5, label: "3" }],
              lines: [hLine(L2, X5.i, X5.t, neck, "breakout", "Nackenlinie"), hLine(X1, X5.i, X5.t, extreme, "boundary", sgn === 1 ? "Widerstand" : "Unterstützung")],
              breakout: { kind: "h", level: neck }, invalid: extreme, stop: extreme + sgn * 0.1 * a, target: neck - sgn * h, height: h, width: X5.i - L0.i, rules: ttRules });
          }
          // Kopf-Schulter
          const neckL = mkLine(L2, L4, "breakout", "Nackenlinie"), headH = sgn * (X3.p - lineAt(neckL, X3.i));
          const hsRules = [R("Kopf ≥ 0,5 ATR über beiden Schultern", ext(X3) - Math.max(ext(X1), ext(X5)) >= 0.5 * a, f2((ext(X3) - Math.max(ext(X1), ext(X5))) / a) + " ATR"),
            R("Schultern ähnlich hoch (Differenz ≤ 50 % der Kopfhöhe)", Math.abs(X1.p - X5.p) <= 0.5 * headH, f2(Math.abs(X1.p - X5.p) / a) + " ATR"),
            R("Kopfhöhe über Nackenlinie ≥ 2 ATR", headH >= 2 * a, f2(headH / a) + " ATR"),
            R(sgn === 1 ? "Vorheriger Anstieg" : "Vorheriger Abfall", sgn === 1 ? L0.p < Math.min(L2.p, L4.p) : L0.p > Math.max(L2.p, L4.p), f2(L0.p)),
            R("Schultern liegen jenseits der Nackenlinie", ext(X1) > sgn * lineAt(neckL, X1.i) && ext(X5) > sgn * lineAt(neckL, X5.i), "")];
          if (!found.has("top") && !found.has("bottom") && hsRules.every((r) => r.ok)) {
            take({ type: sgn === 1 ? "head-shoulders" : "inverse-head-shoulders", dir: -sgn, points: [{ ...X1, label: "LS" }, { ...L2, label: "N1" }, { ...X3, label: "Kopf" }, { ...L4, label: "N2" }, { ...X5, label: "RS" }],
              lines: [neckL], breakout: { kind: "line", line: neckL }, invalid: X5.p, stop: X5.p + sgn * 0.1 * a, targetFromBreakout: -sgn * headH, height: headH, width: X5.i - X1.i, rules: hsRules });
          }
        }
        if (!found.has("top") && !found.has("bottom")) {
          const [L0, X1, L2, X3] = P.slice(-4);
          const h = sgn * (sgn === 1 ? Math.max(X1.p, X3.p) - L2.p : L2.p - Math.min(X1.p, X3.p)) * sgn;
          const dRules = [R("Zwei Extrempunkte innerhalb ±0,5 ATR", Math.abs(X1.p - X3.p) <= tol, f2(Math.abs(X1.p - X3.p) / a) + " ATR"),
            R("Zwischenbewegung ≥ 1,5 ATR", sgn === 1 ? Math.min(X1.p, X3.p) - L2.p >= 1.5 * a : L2.p - Math.max(X1.p, X3.p) >= 1.5 * a, f2(h / a) + " ATR"),
            R(sgn === 1 ? "Vorheriger Anstieg (Start unter dem Tal)" : "Vorheriger Abfall (Start über dem Hoch)", sgn === 1 ? L0.p < L2.p : L0.p > L2.p, f2(L0.p)),
            R("Abstand der Extrempunkte ≥ 8 Kerzen", X3.i - X1.i >= 8, X3.i - X1.i + " Kerzen"),
            R("Volumen am 2. Extrempunkt niedriger (Edwards & Magee, informativ)", (bars[X3.i].volume || 0) < (bars[X1.i].volume || 0), "", false)];
          if (dRules.filter((r) => r.required).every((r) => r.ok)) {
            const extreme = sgn === 1 ? Math.max(X1.p, X3.p) : Math.min(X1.p, X3.p);
            take({ type: sgn === 1 ? "double-top" : "double-bottom", dir: -sgn, points: [{ ...L0, label: "Start" }, { ...X1, label: "1" }, { ...L2, label: "Nacken" }, { ...X3, label: "2" }],
              lines: [hLine(L2, X3.i, X3.t, L2.p, "breakout", "Nackenlinie"), hLine(X1, X3.i, X3.t, extreme, "boundary", "")],
              breakout: { kind: "h", level: L2.p }, invalid: extreme, stop: extreme + sgn * 0.1 * a, target: L2.p - sgn * h, height: h, width: X3.i - L0.i, rules: dRules });
          }
        }
      }
      // ── Flaggen und Wimpel: Fahnenstange + Konsolidierung (Spitze, 3 Swingpunkte; der letzte liegt gegen die Stange)
      if (m >= 5) {
        const [A0, B, c1, c2, c3] = P.slice(-5), c4 = c3;
        for (const sgn of [1, -1]) {
          if (B.type !== sgn || A0.type !== -sgn) continue;
          const pole = sgn * (B.p - A0.p), poleBars = B.i - A0.i, cons = [B, c1, c2, c3];
          const hsx = cons.filter((x) => x.type === 1), lsx = cons.filter((x) => x.type === -1);
          const up = mkLine(hsx[0], hsx[hsx.length - 1], "upper", "obere Linie"), lw = mkLine(lsx[0], lsx[lsx.length - 1], "lower", "untere Linie");
          const dU = lineAt(up, c4.i) - lineAt(up, B.i), dL = lineAt(lw, c4.i) - lineAt(lw, B.i);
          const extremeCons = sgn === 1 ? Math.min(...lsx.map((x) => x.p)) : Math.max(...hsx.map((x) => x.p));
          const retr = sgn * (B.p - extremeCons) / pole;
          const parallel = Math.abs(dU - dL) <= tol, converging = dU < -tol * 0.5 && dL > tol * 0.5;
          const counter = sgn === 1 ? dU <= tol && dL <= tol : dU >= -tol && dL >= -tol;
          const base = [R("Fahnenstange ≥ 4 ATR", pole >= 4 * a, f2(pole / a) + " ATR"), R("Fahnenstange steil (≤ 20 Kerzen)", poleBars <= 20 && poleBars > 0, poleBars + " Kerzen"),
            R("Rücksetzer ≤ 50 % der Stange", retr <= 0.5 && retr > 0, Math.round(retr * 100) + " %"), R("Konsolidierung ≤ 30 Kerzen", c4.i - B.i <= 30, c4.i - B.i + " Kerzen"),
            R("Schlusskurse innerhalb der Linien (±0,5 ATR)", contained(B.i, c4.i, up, lw, tol), "")];
          let type = null, shape = [];
          if (parallel && counter && !converging) { type = sgn === 1 ? "bull-flag" : "bear-flag"; shape = [R("Linien parallel (±0,5 ATR)", true, f2((dU - dL) / a) + " ATR"), R("Kanal gegen die Stange geneigt oder waagerecht", true, "")]; }
          else if (converging) { type = sgn === 1 ? "bull-pennant" : "bear-pennant"; shape = [R("Linien laufen zusammen", true, f2((dL - dU) / a) + " ATR")]; }
          const rules = base.concat(shape);
          if (type && rules.every((r) => r.ok)) {
            const lastOpp = sgn === 1 ? lsx[lsx.length - 1] : hsx[hsx.length - 1];
            take({ type, dir: sgn, points: [{ ...A0, label: "Stange" }, { ...B, label: "Spitze" }, ...[c1, c2, c3].map((x) => ({ ...x, label: x.type === 1 ? "H" : "T" }))],
              lines: [mkLine(A0, B, "pole", "Fahnenstange"), up, lw], breakout: { kind: "line", line: sgn === 1 ? up : lw }, invalidLine: null,
              invalid: extremeCons, stop: lastOpp.p - sgn * 0.1 * a, targetFromBreakout: sgn * pole, height: pole, width: c4.i - A0.i, rules });
          }
        }
      }
      // ── Dreiecke, Keile, Rechteck (letzte 4 Swingpunkte: 2 Hochs, 2 Tiefs)
      if (m >= 4 && !found.has("flag")) {
        const q = P.slice(-4), hs = q.filter((x) => x.type === 1), ls = q.filter((x) => x.type === -1);
        const up = mkLine(hs[0], hs[1], "upper", "obere Linie"), lw = mkLine(ls[0], ls[1], "lower", "untere Linie");
        const i0 = q[0].i, i3 = q[3].i, w = i3 - i0;
        const dU = lineAt(up, i3) - lineAt(up, i0), dL = lineAt(lw, i3) - lineAt(lw, i0);
        const h0 = lineAt(up, i0) - lineAt(lw, i0), h3 = lineAt(up, i3) - lineAt(lw, i3);
        const flat = (d) => Math.abs(d) <= tol, rising = (d) => d > tol, falling = (d) => d < -tol;
        const base = [R("Breite ≥ 10 Kerzen", w >= 10, w + " Kerzen"), R("Höhe am Beginn ≥ 1,5 ATR", h0 >= 1.5 * a, f2(h0 / a) + " ATR"), R("Schlusskurse innerhalb der Linien (±0,5 ATR)", contained(i0, i3, up, lw, tol), ""), R("Linien noch nicht gekreuzt", h3 > 0, f2(h3 / a) + " ATR")];
        let type = null, shape = [];
        if (flat(dU) && rising(dL)) { type = "ascending-triangle"; shape = [R("Obere Linie waagerecht (±0,5 ATR)", true, f2(dU / a) + " ATR"), R("Untere Linie steigt", true, f2(dL / a) + " ATR")]; }
        else if (falling(dU) && flat(dL)) { type = "descending-triangle"; shape = [R("Obere Linie fällt", true, f2(dU / a) + " ATR"), R("Untere Linie waagerecht", true, f2(dL / a) + " ATR")]; }
        else if (falling(dU) && rising(dL)) { type = "symmetrical-triangle"; shape = [R("Obere Linie fällt", true, f2(dU / a) + " ATR"), R("Untere Linie steigt", true, f2(dL / a) + " ATR")]; }
        else if (rising(dU) && rising(dL) && dL > dU + tol) { type = "rising-wedge"; shape = [R("Beide Linien steigen", true, ""), R("Untere Linie steiler (laufen zusammen)", true, f2((dL - dU) / a) + " ATR")]; }
        else if (falling(dU) && falling(dL) && dU < dL - tol) { type = "falling-wedge"; shape = [R("Beide Linien fallen", true, ""), R("Obere Linie steiler (laufen zusammen)", true, f2((dL - dU) / a) + " ATR")]; }
        else if (flat(dU) && flat(dL)) { type = "rectangle"; shape = [R("Beide Linien waagerecht (±0,5 ATR)", true, ""), R("Kanalhöhe ≥ 1,5 ATR", h0 >= 1.5 * a, f2(h0 / a) + " ATR")]; }
        const rules = base.concat(shape);
        if (type && rules.every((r) => r.ok)) {
          const dir = CATALOG[type].dir, lastL = ls[1], lastH = hs[1];
          take({ type, dir, points: q.map((x) => ({ ...x, label: x.type === 1 ? "H" : "T" })), lines: [up, lw],
            breakout: dir === 1 ? { kind: "line", line: up } : dir === -1 ? { kind: "line", line: lw } : { kind: "both", up, lw },
            invalidLine: dir === 1 ? lw : dir === -1 ? up : null,
            invalid: dir === 1 ? lastL.p : dir === -1 ? lastH.p : NaN, stop: dir === 1 ? lastL.p - 0.1 * a : dir === -1 ? lastH.p + 0.1 * a : NaN,
            targetFromBreakout: dir === 0 ? h0 : dir * h0, height: h0, width: w, rules });
        }
      }
      // ── Tasse mit Henkel: letzter Punkt = Henkel-Extrem, davor rechter Rand; linker Rand wird zurück gesucht
      if (m >= 3) {
        const handle = last, rimR = P[m - 2];
        for (const sgn of [1, -1]) {
          if (rimR.type !== sgn || handle.type !== -sgn) continue;
          for (let j = m - 3; j >= 0; j--) {
            const rimL = P[j]; if (rimL.type !== sgn) continue;
            const wid = rimR.i - rimL.i; if (wid > 200) break; if (wid < 15) continue;
            if (Math.abs(rimL.p - rimR.p) > 1.5 * tol) continue;
            let inside = true, bottom = sgn === 1 ? Infinity : -Infinity, bIdx = rimL.i;
            for (let x = rimL.i + 1; x < rimR.i; x++) {
              if (sgn === 1 ? H[x] > Math.min(rimL.p, rimR.p) + 0.25 * tol : Lo[x] < Math.max(rimL.p, rimR.p) - 0.25 * tol) { inside = false; break; }
              if (sgn === 1 ? Lo[x] < bottom : H[x] > bottom) { bottom = sgn === 1 ? Lo[x] : H[x]; bIdx = x; }
            }
            if (!inside) continue;
            const rim = sgn === 1 ? Math.min(rimL.p, rimR.p) : Math.max(rimL.p, rimR.p), depth = sgn * (rim - bottom);
            const qf = quadFit(C.slice(rimL.i, rimR.i + 1).map((v) => sgn * v));
            const hDepth = sgn * (rimR.p - handle.p);
            const rules = [R("Ränder auf ähnlicher Höhe (±0,75 ATR)", true, f2(Math.abs(rimL.p - rimR.p) / a) + " ATR"), R("Tassentiefe ≥ 3 ATR", depth >= 3 * a, f2(depth / a) + " ATR"), R("Tassenbreite ≥ 15 Kerzen", true, wid + " Kerzen"),
              R("Gerundet: quadratische Anpassung R² ≥ 0,5", qf.a > 0 && qf.r2 >= 0.5, "R² " + f2(qf.r2)), R("Tiefpunkt im mittleren Drittel", qf.vx >= 0.25 && qf.vx <= 0.75, Math.round(qf.vx * 100) + " %"),
              R("Henkel ≤ 50 % der Tiefe", hDepth > 0 && hDepth <= 0.5 * depth, f2(hDepth / a) + " ATR"), R("Henkel kürzer als halbe Tasse", handle.i - rimR.i <= wid / 2, handle.i - rimR.i + " Kerzen")];
            if (rules.every((r) => r.ok)) {
              take({ type: sgn === 1 ? "cup-handle" : "inverse-cup-handle", dir: sgn, points: [{ ...rimL, label: "Rand L" }, { i: bIdx, t: bars[bIdx].time, p: bottom, type: -sgn, label: "Boden" }, { ...rimR, label: "Rand R" }, { ...handle, label: "Henkel" }],
                lines: [hLine(rimL, rimR.i, rimR.t, rim, "breakout", "Rand"), mkLine(rimR, handle, "handle", "Henkel")], breakout: { kind: "h", level: rimR.p },
                invalid: handle.p, stop: handle.p - sgn * 0.1 * a, target: rimR.p + sgn * depth, height: depth, width: handle.i - rimL.i, rules });
            }
            break; // nur der nächstgelegene passende linke Rand
          }
        }
      }
    }

    function step(inst, j) {
      if (inst.closedStatus) return;
      const b = bars[j], a = A[j], ev = (status, note) => { inst.status = status; inst.events.push({ i: j, t: b.time, status, note }); };
      if (inst.status === "FORMING") {
        const maxWait = Math.max(10, inst.width);
        let brk = 0, lvl = NaN;
        if (inst.breakout.kind === "h") { lvl = inst.breakout.level; if (inst.dir * (C[j] - lvl) > 0) brk = inst.dir; }
        else if (inst.breakout.kind === "line") { lvl = lineAt(inst.breakout.line, j); if (inst.dir * (C[j] - lvl) > 0) brk = inst.dir; }
        else { const u = lineAt(inst.breakout.up, j), l = lineAt(inst.breakout.lw, j); if (C[j] > u) { brk = 1; lvl = u; } else if (C[j] < l) { brk = -1; lvl = l; } }
        const invHit = Number.isFinite(inst.invalid) && inst.dir !== 0 && (inst.dir === 1 ? C[j] < inst.invalid : C[j] > inst.invalid) || (inst.invalidLine && inst.dir * (C[j] - lineAt(inst.invalidLine, j)) < 0 && !brk);
        if (brk) {
          inst.dir = brk; inst.bIdx = j; inst.bTime = b.time; inst.bPrice = C[j]; inst.bLevel = lvl;
          if (inst.breakout.kind === "both") { const opp = brk === 1 ? lineAt(inst.breakout.lw, j) : lineAt(inst.breakout.up, j); inst.stop = opp - brk * 0.1 * a; inst.invalid = opp; }
          if (!Number.isFinite(inst.target)) inst.target = lvl + (inst.breakout.kind === "both" ? brk * inst.targetFromBreakout : inst.targetFromBreakout);
          ev("CONFIRMED", `Schluss ${f2(C[j])} ${brk === 1 ? "über" : "unter"} ${f2(lvl)}`);
        } else if (invHit) { ev("INVALIDATED", `Schluss ${f2(C[j])} jenseits der Invalidierung vor dem Ausbruch`); inst.closedStatus = true; inst.endIdx = j; }
        else if (j - inst.detIdx > maxWait) { ev("EXPIRED", `kein Ausbruch innerhalb von ${maxWait} Kerzen`); inst.closedStatus = true; inst.endIdx = j; }
        return;
      }
      if (inst.status === "CONFIRMED" || inst.status === "RETEST") {
        if (j === inst.bIdx) return;
        const d = inst.dir;
        const stopHit = d === 1 ? b.low <= inst.stop : b.high >= inst.stop, tgtHit = d === 1 ? b.high >= inst.target : b.low <= inst.target;
        if (stopHit) { ev("FAILED", "Stop-Niveau erreicht (Stop zählt zuerst, falls Ziel in derselben Kerze)"); inst.closedStatus = true; inst.endIdx = j; return; }
        if (tgtHit) { ev("TARGET_HIT", "Kursziel erreicht"); inst.closedStatus = true; inst.endIdx = j; return; }
        if (!inst.retest && (d === 1 ? b.low <= inst.bLevel + 0.2 * a : b.high >= inst.bLevel - 0.2 * a)) { inst.retest = { i: j, t: b.time }; inst.events.push({ i: j, t: b.time, status: "RETEST", note: "Rücklauf an das Ausbruchsniveau" }); }
        if (j - inst.bIdx > 2 * Math.max(10, inst.width)) { ev("TIMEOUT", "weder Ziel noch Stop in 2× Formationsbreite"); inst.closedStatus = true; inst.endIdx = j; }
      }
    }

    for (let i = 0; i < n; i++) {
      for (const inst of out) if (!inst.closedStatus && inst.detIdx < i) step(inst, i);
      const c = i - k;
      if (c - k >= 0) {
        let isH = true, isL = true;
        for (let j = c - k; j < c && (isH || isL); j++) { if (!(H[c] > H[j])) isH = false; if (!(Lo[c] < Lo[j])) isL = false; }
        for (let j = c + 1; j <= i && (isH || isL); j++) { if (!(H[c] >= H[j])) isH = false; if (!(Lo[c] <= Lo[j])) isL = false; }
        let changed = false;
        // beide gleichzeitig (Außenkerze): zuerst den, der die Abwechslung fortsetzt
        const lastT = piv.length ? piv[piv.length - 1].type : 0;
        const order = isH && isL ? (lastT === 1 ? [-1, 1] : [1, -1]) : isH ? [1] : isL ? [-1] : [];
        for (const t of order) changed = addPivot(pt(c, t, i)) || changed;
        if (changed && piv.length >= 3) detect(i);
      }
    }
    for (const inst of out) if (inst.endIdx === undefined) inst.endIdx = n - 1;
    return { patterns: out, pivots: piv, atr: A };
  }

  /** Kennzahlen der reinen Erkennung je Typ (keine Handelsergebnisse). */
  function detectionStats(patterns) {
    const s = {};
    for (const p of patterns) {
      const x = s[p.type] = s[p.type] || { detected: 0, confirmed: 0, invalidated: 0, expired: 0, targetHit: 0, failed: 0, timeout: 0, open: 0, retest: 0 };
      x.detected++;
      const st = p.events.map((e) => e.status);
      if (st.includes("CONFIRMED")) x.confirmed++;
      if (p.retest) x.retest++;
      if (p.status === "INVALIDATED") x.invalidated++; else if (p.status === "EXPIRED") x.expired++; else if (p.status === "TARGET_HIT") x.targetHit++;
      else if (p.status === "FAILED") x.failed++; else if (p.status === "TIMEOUT") x.timeout++; else x.open++;
    }
    return s;
  }

  /** Zustand einer Formation zu einem Zeitpunkt (für Anzeige ohne Zukunftsdaten). */
  function statusAt(p, i) { let s = null; for (const e of p.events) if (e.i <= i) s = e.status; return s === "RETEST" ? "CONFIRMED" : s; }

  // ───────────── Lehrbeispiele (rauschfreie Wegpunkte, ATR ≈ 1): Bibliotheks-Diagramme und Geometrie-Tests ─────────────
  /** waypoints: [[Kerzenindex, Preis], ...] – lineare Interpolation, Docht ±wick */
  function path(waypoints, opts) {
  opts = opts || {}; const wick = opts.wick ?? 0.15, t0 = opts.t0 ?? 1700000000, tf = opts.tf ?? 3600;
  const bars = []; let prev = waypoints[0][1];
  for (let w = 0; w < waypoints.length - 1; w++) {
    const [i1, p1] = waypoints[w], [i2, p2] = waypoints[w + 1];
    for (let i = i1; i < i2; i++) {
      const c = p1 + (p2 - p1) * (i + 1 - i1) / (i2 - i1), o = prev;
      bars.push({ time: t0 + bars.length * tf, open: o, high: Math.max(o, c) + wick, low: Math.min(o, c) - wick, close: c, volume: opts.vol ? opts.vol(bars.length) : 100 });
      prev = c;
    }
  }
  return bars;
}
// Jeder Verlauf: Vorlauf (für ATR), Formation, Ausbruch und Ziel. Schrittweite ≈ 0,5–1 pro Kerze → ATR ≈ 1.
const EXAMPLES = {
  "double-top": [[0, 104], [30, 100], [50, 115], [62, 107], [74, 115.2], [90, 99], [110, 92]],
  "double-bottom": [[0, 116], [30, 120], [50, 105], [62, 113], [74, 104.8], [90, 121], [110, 128]],
  "triple-top": [[0, 104], [30, 100], [45, 112], [55, 106], [65, 112.2], [75, 106.2], [85, 111.9], [100, 100], [120, 95]],
  "triple-bottom": [[0, 116], [30, 120], [45, 108], [55, 114], [65, 107.8], [75, 113.8], [85, 108.1], [100, 120], [120, 125]],
  "head-shoulders": [[0, 104], [30, 100], [42, 110], [50, 105], [62, 116], [74, 105.2], [84, 110.3], [100, 98], [120, 92]],
  "inverse-head-shoulders": [[0, 116], [30, 120], [42, 110], [50, 115], [62, 104], [74, 114.8], [84, 109.7], [100, 122], [120, 128]],
  "ascending-triangle": [[0, 100], [30, 100], [40, 110], [52, 103], [64, 110.1], [74, 106], [86, 110.05], [96, 118], [110, 124]],
  "descending-triangle": [[0, 120], [30, 120], [40, 110], [52, 117], [64, 109.9], [74, 114], [86, 109.95], [96, 102], [110, 96]],
  "symmetrical-triangle": [[0, 104], [30, 104], [40, 114], [52, 103], [64, 112], [76, 105], [86, 111], [96, 117], [110, 124]],
  "rising-wedge": [[0, 100], [30, 100], [40, 108], [50, 103], [62, 111], [72, 109], [82, 113], [94, 104], [110, 98]],
  "falling-wedge": [[0, 120], [30, 120], [40, 112], [50, 117], [62, 109], [72, 111], [82, 107], [94, 116], [110, 122]],
  "rectangle": [[0, 100], [30, 100], [40, 110], [52, 104], [64, 110.1], [76, 103.9], [88, 109.9], [100, 116], [114, 122]],
  "bull-flag": [[0, 100], [30, 100], [36, 99], [46, 112], [50, 109.5], [54, 111.3], [58, 108.8], [66, 117], [84, 127]],
  "bear-flag": [[0, 120], [30, 120], [36, 121], [46, 108], [50, 110.5], [54, 108.7], [58, 111.2], [66, 103], [84, 93]],
  "bull-pennant": [[0, 100], [30, 100], [36, 99], [46, 112], [50, 108.5], [54, 111.0], [58, 109.6], [66, 117], [84, 127]],
  "bear-pennant": [[0, 120], [30, 120], [36, 121], [46, 108], [50, 111.5], [54, 109.0], [58, 110.4], [66, 103], [84, 93]],
};
// Tasse: gerundeter Boden per Sinus-Wegpunkte
(function () {
  const w = [[0, 100], [30, 100], [40, 112]];
  for (let k = 1; k <= 9; k++) w.push([40 + k * 4, 112 - 7 * Math.sin(Math.PI * k / 10)]);
  w.push([80, 112.1], [86, 109.5], [92, 113], [100, 117], [120, 124]);
  EXAMPLES["cup-handle"] = w;
  EXAMPLES["inverse-cup-handle"] = w.map(([i, p]) => [i, 230 - p]);
})();
  /** Beispielverlauf + Erkennung eines Typs (für Diagramme). */
  function example(type) { const bars = path(EXAMPLES[type]); const r = scan(bars, { k: 3 }); return { bars, pattern: r.patterns.filter((p) => p.type === type).pop() || null, pivots: r.pivots }; }

  return { VERSION, CATALOG, TYPES, scan, detectionStats, statusAt, lineAt, quadFit, atr, path, EXAMPLES, example };
});
