"""
toi_model.py – Python-Referenzmodell der TOI-Signal-Logik (src/TOI.pine).

Zweck: Die Pine-Logik ist in TradingView nicht automatisiert testbar. Dieses Modell bildet
Modul 3–11 und 13 des Indikators Bar für Bar nach, damit Eigenschaften wie
  * Kausalität (kein Lookahead / keine Zukunftsdaten),
  * Pivot-Bestätigungsverzögerung,
  * Long/Short-Symmetrie,
  * Score-Grenzen, Filter, Statistik-Regeln
mit synthetischen Daten automatisiert geprüft werden können.

Abgrenzung (ehrlich): Das Modell ist eine Nachbildung, kein Bit-für-Bit-Klon von TradingView.
Bekannte Abweichungen: Tie-Handling von ta.pivothigh/low, Session-Anker des VWAP (hier UTC-Tag),
HTF-Filter und Session-Filter sind nicht nachgebildet (gelten als inaktiv). Siehe docs/TESTING.md.
Nur Standardbibliothek.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field, replace

NA = float("nan")


def na(x) -> bool:
    return x is None or (isinstance(x, float) and math.isnan(x))


# ─────────────────────────────── Parameter (Defaults = Pine-Inputs) ───────────────────────
@dataclass(frozen=True)
class Params:
    ema_fast: int = 9
    ema_mid: int = 20
    ema_slow: int = 50
    ema_trend: int = 200
    rsi_len: int = 14
    rsi_ob: float = 70.0
    rsi_os: float = 30.0
    macd_fast: int = 12
    macd_slow: int = 26
    macd_sig: int = 9
    atr_len: int = 14
    use_vola: bool = True
    atr_base_len: int = 100
    atr_min: float = 0.6
    atr_max: float = 2.8
    ext_atr: float = 2.5
    sl_atr: float = 1.5
    sl_buf_atr: float = 0.2
    sl_min_atr: float = 0.75
    sl_max_atr: float = 3.0
    tp1_r: float = 1.0
    tp2_r: float = 2.0
    vol_len: int = 20
    rel_vol_thr: float = 1.3
    vol_valid_pct: float = 90.0
    # Profil "Auto" auf 1m: swingL 8, swingR 4, cooldown 10
    swing_l: int = 8
    swing_r: int = 4
    cooldown: int = 10
    zone_width: float = 0.6
    max_zones: int = 4
    break_atr: float = 0.25
    flip_zones: bool = True
    min_room: float = 1.0
    threshold: float = 60.0
    min_edge: float = 20.0
    trig_pb: bool = True
    pb_lookback: int = 3
    trig_bos: bool = True
    trig_macd: bool = True
    w_stack: float = 20.0
    w_trend: float = 10.0
    w_struct: float = 15.0
    w_htf: float = 10.0
    w_rsi: float = 10.0
    w_macd: float = 10.0
    w_vwap: float = 10.0
    w_vol: float = 5.0
    w_room: float = 10.0
    eval_bars: int = 60
    proj_reg: int = 20
    proj_bars: int = 30
    proj_damp: float = 0.93
    drift_cap: float = 0.35
    proj_cone: float = 1.0
    proj_sr: bool = True
    proj_sr_k: float = 0.35


@dataclass
class Bar:
    time: int  # Unix-Sekunden (UTC)
    open: float
    high: float
    low: float
    close: float
    volume: float


# ─────────────────────────────── Serien-Primitive (Pine-Semantik) ──────────────────────────
def sma(src: list[float], n: int) -> list[float]:
    out = []
    for i in range(len(src)):
        if i + 1 < n:
            out.append(NA)
            continue
        w = src[i + 1 - n : i + 1]
        out.append(NA if any(na(v) for v in w) else sum(w) / n)
    return out


def _ma_seeded(src: list[float], n: int, alpha: float) -> list[float]:
    """Pine ta.ema / ta.rma: Startwert = SMA der ersten n Werte, danach rekursiv."""
    seed = sma(src, n)
    out: list[float] = []
    prev = NA
    for i, v in enumerate(src):
        if na(prev):
            cur = seed[i]
        else:
            cur = alpha * v + (1 - alpha) * prev if not na(v) else prev
        out.append(cur)
        prev = cur
    return out


def ema(src, n):
    return _ma_seeded(src, n, 2.0 / (n + 1))


def rma(src, n):
    return _ma_seeded(src, n, 1.0 / n)


def rsi(src, n):
    up, dn = [NA], [NA]
    for i in range(1, len(src)):
        ch = src[i] - src[i - 1]
        up.append(max(ch, 0.0))
        dn.append(-min(ch, 0.0))
    u, d = rma(up, n), rma(dn, n)
    out = []
    for a, b in zip(u, d):
        if na(a) or na(b):
            out.append(NA)
        elif b == 0:
            out.append(100.0)
        elif a == 0:
            out.append(0.0)
        else:
            out.append(100.0 - 100.0 / (1.0 + a / b))
    return out


def atr(bars: list[Bar], n: int) -> list[float]:
    tr = []
    for i, b in enumerate(bars):
        if i == 0:
            tr.append(b.high - b.low)
        else:
            pc = bars[i - 1].close
            tr.append(max(b.high - b.low, abs(b.high - pc), abs(b.low - pc)))
    return rma(tr, n)


def linreg(src: list[float], n: int, offset: int) -> list[float]:
    out = []
    xs = list(range(n))
    xm = (n - 1) / 2.0
    sxx = sum((x - xm) ** 2 for x in xs)
    for i in range(len(src)):
        if i + 1 < n:
            out.append(NA)
            continue
        ys = src[i + 1 - n : i + 1]
        ym = sum(ys) / n
        slope = sum((x - xm) * (y - ym) for x, y in zip(xs, ys)) / sxx
        intercept = ym - slope * xm
        out.append(intercept + slope * (n - 1 - offset))
    return out


def rolling_sum(src, n):
    out = []
    for i in range(len(src)):
        if i + 1 < n:
            out.append(NA)
        else:
            out.append(sum(src[i + 1 - n : i + 1]))
    return out


def pivot(src: list[float], left: int, right: int, high: bool) -> list[float]:
    """Wert am Bestätigungsbar i für Kandidat c = i - right (sonst NA).
    Links strikt, rechts >= bzw. <= (Tie-Handling ggf. abweichend von TradingView)."""
    out = [NA] * len(src)
    for i in range(len(src)):
        c = i - right
        if c - left < 0:
            continue
        v = src[c]
        lefts = src[c - left : c]
        rights = src[c + 1 : i + 1]
        if high:
            ok = all(v > x for x in lefts) and all(v >= x for x in rights)
        else:
            ok = all(v < x for x in lefts) and all(v <= x for x in rights)
        if ok:
            out[i] = v
    return out


def vwap_daily(bars: list[Bar]) -> list[float]:
    out = []
    cpv = cv = 0.0
    day = None
    for b in bars:
        d = b.time // 86400
        if d != day:
            day, cpv, cv = d, 0.0, 0.0
        v = 0.0 if na(b.volume) else b.volume
        cpv += (b.high + b.low + b.close) / 3.0 * v
        cv += v
        out.append(cpv / cv if cv > 0 else NA)
    return out


def crossover(a_now, b_now, a_prev, b_prev) -> bool:
    if any(na(x) for x in (a_now, b_now, a_prev, b_prev)):
        return False
    return a_now > b_now and a_prev <= b_prev


def crossunder(a_now, b_now, a_prev, b_prev) -> bool:
    if any(na(x) for x in (a_now, b_now, a_prev, b_prev)):
        return False
    return a_now < b_now and a_prev >= b_prev


# ─────────────────────────────── Zonen ────────────────────────────────────────────────────
@dataclass
class Zone:
    top: float
    bottom: float
    left: int
    touches: int = 1


def add_zone(zones: list[Zone], top, bottom, left, max_n) -> bool:
    merged = False
    for z in zones:
        if not merged and top >= z.bottom and bottom <= z.top:
            z.top = (z.top + top) / 2.0
            z.bottom = (z.bottom + bottom) / 2.0
            z.touches += 1
            merged = True
    if not merged:
        zones.append(Zone(top, bottom, left, 1))
    while len(zones) > max_n:
        zones.pop(0)
    return merged


def break_zones(zones, opposite, is_res, close, buf, flip, max_n, bar_index) -> int:
    broken = 0
    for i in range(len(zones) - 1, -1, -1):
        z = zones[i]
        is_broken = close > z.top + buf if is_res else close < z.bottom - buf
        if is_broken:
            zones.pop(i)
            broken += 1
            if flip:
                opposite.append(Zone(z.top, z.bottom, bar_index, 1))
                while len(opposite) > max_n:
                    opposite.pop(0)
    return broken


def nearest_res(zones, price):
    bot = top = NA
    for z in zones:
        if z.top >= price and (na(bot) or z.bottom < bot):
            bot, top = z.bottom, z.top
    return bot, top


def nearest_sup(zones, price):
    top = bot = NA
    for z in zones:
        if z.bottom <= price and (na(top) or z.top > top):
            top, bot = z.top, z.bottom
    return top, bot


# ─────────────────────────────── Statistik-Regel (Modul 11) ───────────────────────────────
def eval_trade(d: int, sl: float, tp1: float, low: float, high: float) -> str:
    """'loss' | 'win' | 'open'. SL wird zuerst geprüft: SL+TP1 in einer Bar = Verlust (konservativ)."""
    hit_sl = low <= sl if d == 1 else high >= sl
    hit_tp = high >= tp1 if d == 1 else low <= tp1
    if hit_sl:
        return "loss"
    if hit_tp:
        return "win"
    return "open"


# ─────────────────────────────── Projektion (Modul 13) ────────────────────────────────────
def soft_cap(v, lvl, d, k):
    if d == 1 and v > lvl:
        return lvl + (v - lvl) * k
    if d == -1 and v < lvl:
        return lvl - (lvl - v) * k
    return v


def project(p0, a, slope, p: Params, res_bot=NA, sup_top=NA):
    s = max(-p.drift_cap * a, min(p.drift_cap * a, slope))
    base, up, dn = [p0], [p0], [p0]
    cum = 0.0
    for k in range(1, p.proj_bars + 1):
        cum += s * p.proj_damp ** k
        b = p0 + cum
        w = a * p.proj_cone * math.sqrt(k)
        u, d = b + w, b - w
        if p.proj_sr and not na(res_bot) and res_bot > p0:
            u = max(b, soft_cap(u, res_bot, 1, p.proj_sr_k))
        if p.proj_sr and not na(sup_top) and sup_top < p0:
            d = min(b, soft_cap(d, sup_top, -1, p.proj_sr_k))
        base.append(b)
        up.append(u)
        dn.append(d)
    return base, up, dn


# ─────────────────────────────── Engine (Modul 3–11) ──────────────────────────────────────
@dataclass
class BarResult:
    score_l: float
    score_s: float
    raw_buy: bool
    raw_sell: bool
    buy: bool
    sell: bool
    struct_state: int
    new_ph: bool
    new_pl: bool
    last_sh: float
    last_sl: float
    bos_up: bool
    bos_dn: bool
    res_bot: float
    sup_top: float
    n_res: int
    n_sup: int
    sl_l: float
    tp1_l: float
    sl_s: float
    tp1_s: float
    stats: tuple = field(default=(0, 0, 0, 0))  # signals, wins, losses, timeouts


def run(bars: list[Bar], p: Params = Params()) -> list[BarResult]:
    o = [b.open for b in bars]
    h = [b.high for b in bars]
    lo = [b.low for b in bars]
    c = [b.close for b in bars]
    v = [b.volume for b in bars]

    e_fast, e_mid, e_slow, e_trend = (ema(c, n) for n in (p.ema_fast, p.ema_mid, p.ema_slow, p.ema_trend))
    r = rsi(c, p.rsi_len)
    m_fast, m_slow = ema(c, p.macd_fast), ema(c, p.macd_slow)
    m_line = [NA if na(a) or na(b) else a - b for a, b in zip(m_fast, m_slow)]
    m_sig = ema(m_line, p.macd_sig)
    m_hist = [NA if na(a) or na(b) else a - b for a, b in zip(m_line, m_sig)]
    a = atr(bars, p.atr_len)
    a_base = sma(a, p.atr_base_len)
    vol_flag = [1.0 if (not na(x) and x > 0) else 0.0 for x in v]
    vol_cov = [NA if na(s) else s / p.vol_len * 100.0 for s in rolling_sum(vol_flag, p.vol_len)]
    vol_avg = sma(v, p.vol_len)
    vw = vwap_daily(bars)
    ph = pivot(h, p.swing_l, p.swing_r, True)
    pl = pivot(lo, p.swing_l, p.swing_r, False)

    last_sh = prev_sh = last_sl = prev_sl = NA
    last_sh_bar = last_sl_bar = None
    struct_state = 0
    res_zones: list[Zone] = []
    sup_zones: list[Zone] = []
    last_buy = last_sell = None
    bs_touch_l = bs_touch_s = None  # Bar-Index der letzten Berührung
    trades: list[list] = []
    stats = [0, 0, 0, 0]
    prev_last_sh = prev_last_sl = NA
    out: list[BarResult] = []

    for i in range(len(bars)):
        atr_i = a[i]
        atr_ratio = a[i] / a_base[i] if (not na(a_base[i]) and a_base[i] > 0) else NA
        vol_valid = not na(vol_cov[i]) and vol_cov[i] >= p.vol_valid_pct
        rel_vol = v[i] / vol_avg[i] if (vol_valid and not na(vol_avg[i]) and vol_avg[i] > 0) else NA
        vwap_valid = vol_valid and not na(vw[i])

        # Modul 5 – Struktur (historisch: jede Bar bestätigt)
        new_ph, new_pl = not na(ph[i]), not na(pl[i])
        if new_ph:
            prev_sh, last_sh, last_sh_bar = last_sh, ph[i], i - p.swing_r
        if new_pl:
            prev_sl, last_sl, last_sl_bar = last_sl, pl[i], i - p.swing_r
        if new_ph or new_pl:
            have = not na(prev_sh) and not na(prev_sl)
            if have and last_sh > prev_sh and last_sl > prev_sl:
                struct_state = 1
            elif have and last_sh < prev_sh and last_sl < prev_sl:
                struct_state = -1
        x_up = i > 0 and crossover(c[i], last_sh, c[i - 1], prev_last_sh)
        x_dn = i > 0 and crossunder(c[i], last_sl, c[i - 1], prev_last_sl)
        if x_up:
            struct_state = 1
        if x_dn:
            struct_state = -1

        # Modul 6 – Zonen
        if new_ph and not na(atr_i):
            add_zone(res_zones, ph[i], ph[i] - atr_i * p.zone_width, last_sh_bar, p.max_zones)
        if new_pl and not na(atr_i):
            add_zone(sup_zones, pl[i] + atr_i * p.zone_width, pl[i], last_sl_bar, p.max_zones)
        if not na(atr_i):
            break_zones(res_zones, sup_zones, True, c[i], atr_i * p.break_atr, p.flip_zones, p.max_zones, i)
            break_zones(sup_zones, res_zones, False, c[i], atr_i * p.break_atr, p.flip_zones, p.max_zones, i)
        res_bot, _ = nearest_res(res_zones, c[i])
        sup_top, _ = nearest_sup(sup_zones, c[i])
        dist_res = NA if na(res_bot) else max(0.0, res_bot - c[i])
        dist_sup = NA if na(sup_top) else max(0.0, c[i] - sup_top)

        # Modul 8 – Score (HTF inaktiv)
        def score(d: int) -> float:
            earned = avail = 0.0
            st_full = (e_fast[i] > e_mid[i] and e_mid[i] > e_slow[i]) if d == 1 else (e_fast[i] < e_mid[i] and e_mid[i] < e_slow[i])
            st_half = e_fast[i] > e_mid[i] if d == 1 else e_fast[i] < e_mid[i]
            avail += p.w_stack
            earned += p.w_stack if st_full else (p.w_stack * 0.5 if st_half else 0.0)
            tr_ok = c[i] > e_trend[i] if d == 1 else c[i] < e_trend[i]
            avail += p.w_trend
            earned += p.w_trend if tr_ok else 0.0
            avail += p.w_struct
            earned += p.w_struct if struct_state == d else 0.0
            r_ok = (r[i] > 50 and r[i] < p.rsi_ob) if d == 1 else (r[i] < 50 and r[i] > p.rsi_os)
            avail += p.w_rsi
            earned += p.w_rsi if r_ok else 0.0
            hp = m_hist[i - 1] if i > 0 else NA
            m_side = m_hist[i] > 0 if d == 1 else m_hist[i] < 0
            m_rise = (m_hist[i] > hp if d == 1 else m_hist[i] < hp) if not na(hp) and not na(m_hist[i]) else False
            if na(m_hist[i]):
                m_side = False
            avail += p.w_macd
            earned += (p.w_macd * 0.5 if m_side else 0.0) + (p.w_macd * 0.5 if m_rise else 0.0)
            if vwap_valid:
                v_ok = c[i] > vw[i] if d == 1 else c[i] < vw[i]
                avail += p.w_vwap
                earned += p.w_vwap if v_ok else 0.0
            if vol_valid and not na(rel_vol):
                vol_ok = rel_vol >= p.rel_vol_thr and (c[i] > o[i] if d == 1 else c[i] < o[i])
                avail += p.w_vol
                earned += p.w_vol if vol_ok else 0.0
            room = dist_res if d == 1 else dist_sup
            room_ok = na(room) or (not na(atr_i) and room >= p.min_room * atr_i)
            avail += p.w_room
            earned += p.w_room if room_ok else 0.0
            return earned / avail * 100.0 if avail > 0 else 0.0

        sc_l, sc_s = score(1), score(-1)

        # Modul 9 – Trigger, Filter, Signale
        warm = i >= max(p.ema_trend, p.atr_base_len)
        vola_ok = (not p.use_vola) or (not na(atr_ratio) and p.atr_min <= atr_ratio <= p.atr_max)
        ext_l = not na(atr_i) and not na(e_mid[i]) and c[i] - e_mid[i] > p.ext_atr * atr_i
        ext_s = not na(atr_i) and not na(e_mid[i]) and e_mid[i] - c[i] > p.ext_atr * atr_i
        if not na(e_mid[i]) and lo[i] <= e_mid[i]:
            bs_touch_l = i
        if not na(e_mid[i]) and h[i] >= e_mid[i]:
            bs_touch_s = i
        mx_up = i > 0 and crossover(m_line[i], m_sig[i], m_line[i - 1], m_sig[i - 1])
        mx_dn = i > 0 and crossunder(m_line[i], m_sig[i], m_line[i - 1], m_sig[i - 1])
        mid = e_mid[i]
        trig_pb_l = p.trig_pb and bs_touch_l is not None and i - bs_touch_l <= p.pb_lookback and not na(mid) and c[i] > mid and c[i] > o[i]
        trig_pb_s = p.trig_pb and bs_touch_s is not None and i - bs_touch_s <= p.pb_lookback and not na(mid) and c[i] < mid and c[i] < o[i]
        trig_l = trig_pb_l or (p.trig_bos and x_up) or (p.trig_macd and mx_up)
        trig_s = trig_pb_s or (p.trig_bos and x_dn) or (p.trig_macd and mx_dn)
        raw_buy = warm and vola_ok and trig_l and not ext_l and sc_l >= p.threshold and sc_l - sc_s >= p.min_edge
        raw_sell = warm and vola_ok and trig_s and not ext_s and sc_s >= p.threshold and sc_s - sc_l >= p.min_edge and not raw_buy
        cd = max(p.cooldown, 1)
        buy = raw_buy and (last_buy is None or i - last_buy >= cd)
        sell = raw_sell and (last_sell is None or i - last_sell >= cd)
        if buy:
            last_buy = i
        if sell:
            last_sell = i

        # Modul 10 – Levels
        def levels(d: int):
            entry = c[i]
            swing = last_sl if d == 1 else last_sh
            stop_s = NA if na(swing) or na(atr_i) else swing - d * p.sl_buf_atr * atr_i
            s_valid = not na(stop_s) and (stop_s < entry if d == 1 else stop_s > entry)
            risk = abs(entry - stop_s) if s_valid else p.sl_atr * atr_i
            risk = min(max(risk, p.sl_min_atr * atr_i), p.sl_max_atr * atr_i)
            return entry - d * risk, entry + d * risk * p.tp1_r

        sl_l, tp1_l = levels(1) if not na(atr_i) else (NA, NA)
        sl_s, tp1_s = levels(-1) if not na(atr_i) else (NA, NA)

        # Modul 11 – Statistik
        for k in range(len(trades) - 1, -1, -1):
            d, sl, tp1, b0 = trades[k]
            if i > b0:
                outcome = eval_trade(d, sl, tp1, lo[i], h[i])
                if outcome == "loss":
                    stats[2] += 1
                    trades.pop(k)
                elif outcome == "win":
                    stats[1] += 1
                    trades.pop(k)
                elif i - b0 >= p.eval_bars:
                    stats[3] += 1
                    trades.pop(k)
        if buy and not na(atr_i):
            trades.append([1, sl_l, tp1_l, i])
            stats[0] += 1
        if sell and not na(atr_i):
            trades.append([-1, sl_s, tp1_s, i])
            stats[0] += 1
        while len(trades) > 200:
            trades.pop(0)
            stats[3] += 1

        out.append(BarResult(sc_l, sc_s, raw_buy, raw_sell, buy, sell, struct_state, new_ph, new_pl,
                             last_sh, last_sl, x_up, x_dn, res_bot, sup_top, len(res_zones), len(sup_zones),
                             sl_l, tp1_l, sl_s, tp1_s, tuple(stats)))
        prev_last_sh, prev_last_sl = last_sh, last_sl
    return out


# ─────────────────────────────── Synthetische Daten ───────────────────────────────────────
def synthetic_gold(n: int = 3000, seed: int = 7, start_price: float = 2650.0, tf_sec: int = 60,
                   with_volume: bool = True, drift_regimes: bool = True) -> list[Bar]:
    """Deterministische Zufallsreihe (keine echten Marktdaten!) mit Trend-Regimes."""
    import random

    rnd = random.Random(seed)
    bars: list[Bar] = []
    price = start_price
    t0 = 1_735_689_600  # 2025-01-01 00:00 UTC
    drift = 0.0
    for i in range(n):
        if drift_regimes and i % 250 == 0:
            drift = rnd.choice([-0.12, -0.06, 0.0, 0.06, 0.12])
        sigma = 0.55 * (1.0 + 0.5 * math.sin(i / 90.0) ** 2)
        op = price
        path = [op]
        for _ in range(4):
            path.append(path[-1] + drift / 4 + rnd.gauss(0, sigma / 2))
        cl = path[-1]
        hi = max(path) + abs(rnd.gauss(0, sigma / 4))
        lo = min(path) - abs(rnd.gauss(0, sigma / 4))
        vol = float(int(50 + abs(rnd.gauss(0, 1)) * 120 * (1 + abs(cl - op) / sigma))) if with_volume else 0.0
        bars.append(Bar(t0 + i * tf_sec, round(op, 2), round(hi, 2), round(lo, 2), round(cl, 2), vol))
        price = cl
    return bars


def mirror(bars: list[Bar], center: float = 5300.0) -> list[Bar]:
    """Preisspiegelung: P' = center - P (High/Low vertauscht). Für Symmetrie-Tests."""
    return [Bar(b.time, center - b.open, center - b.low, center - b.high, center - b.close, b.volume) for b in bars]


def trending(n: int = 1200, step: float = 0.15, seed: int = 3, direction: int = 1) -> list[Bar]:
    """Klarer Trend mit Pullbacks (für Plausibilitätstests)."""
    import random

    rnd = random.Random(seed)
    bars = []
    price = 2650.0
    t0 = 1_735_689_600
    for i in range(n):
        wave = 1.2 * math.sin(i / 7.0)
        op = price
        cl = op + direction * step + (wave - 1.2 * math.sin((i - 1) / 7.0)) + rnd.gauss(0, 0.08)
        hi = max(op, cl) + abs(rnd.gauss(0, 0.15))
        lo = min(op, cl) - abs(rnd.gauss(0, 0.15))
        bars.append(Bar(t0 + i * 60, op, hi, lo, cl, 100.0 + 50 * abs(cl - op)))
        price = cl
    return bars


if __name__ == "__main__":
    data = synthetic_gold()
    res = run(data)
    print("Bars:", len(res), "BUY:", sum(r.buy for r in res), "SELL:", sum(r.sell for r in res),
          "Stats (sig,win,loss,timeout):", res[-1].stats)
