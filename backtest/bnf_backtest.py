"""Backtest do BNF_Kairi_PropEA (módulo 1, parâmetros padrão) em ticks reais Dukascopy.

Indicadores no D1 (fechamento 17:00 Nova York, como servidores MT5 GMT+2/+3);
entradas, SL, TP e regras da mesa executados tick a tick com bid/ask reais.

Uso: python3 bnf_backtest.py AAAA-MM-DD AAAA-MM-DD [--cache DIR]
"""
import argparse, datetime as dt, lzma, math, os, struct, sys, time, urllib.request
from zoneinfo import ZoneInfo

NY, UTC = ZoneInfo("America/New_York"), dt.timezone.utc
# símbolo: (escala de preço, conversão p/ USD: usd = cotado em USD, inv = base USD, eur = cotado em EUR, passo de unidades)
SYMS = {
    "EURUSD": (1e5, "usd", 1000), "GBPUSD": (1e5, "usd", 1000), "AUDUSD": (1e5, "usd", 1000),
    "USDJPY": (1e3, "inv", 1000), "USDCAD": (1e5, "inv", 1000), "XAUUSD": (1e3, "usd", 1),
    "USA500IDXUSD": (1e3, "usd", 0.1), "USATECHIDXUSD": (1e3, "usd", 0.1), "DEUIDXEUR": (1e3, "eur", 0.1),
    "BTCUSD": (10, "usd", 0.01),
}
REGIME = "USA500IDXUSD"
# parâmetros = defaults do EA
MA, HV_DAYS, HV_FACTOR, EXIT_FRAC, MAX_HOLD = 25, 252, 0.5, 0.0, 4
CRASH_PCT, CRASH_MULT, ATR_N, SL_ATR = 10.0, 2.0, 14, 2.0
RISK_PCT, MAX_OPEN, DAILY_PCT, DD_PCT, TARGET_PCT, BALANCE = 0.5, 3, 4.0, 8.0, 10.0, 100_000.0

CACHE = os.path.expanduser("~/.cache/dukascopy")


def fetch(path):
    f = os.path.join(CACHE, path)
    if os.path.exists(f):
        return open(f, "rb").read()
    for a in range(10):
        try:
            req = urllib.request.Request("https://datafeed.dukascopy.com/datafeed/" + path, headers={"User-Agent": "Mozilla/5.0"})
            b = urllib.request.urlopen(req, timeout=60).read()
            break
        except Exception as e:
            if getattr(e, "code", 0) == 404:
                b = b""
                break
            time.sleep(min(60, 3 * 2 ** a))
    else:
        raise RuntimeError("download falhou: " + path)
    os.makedirs(os.path.dirname(f), exist_ok=True)
    open(f, "wb").write(b)
    time.sleep(0.3)  # Dukascopy limita requisições
    return b


def unpack(b, fmt):
    if not b:
        return []
    d = lzma.decompress(b, format=lzma.FORMAT_ALONE)
    n = struct.calcsize(fmt)
    return [struct.unpack(fmt, d[i:i + n]) for i in range(0, len(d), n)]


def ny_day(t):  # dia de negociação: vira às 17:00 de Nova York
    return (t.astimezone(NY) + dt.timedelta(hours=7)).date()


def daily_bars(sym, first, last):
    scale = SYMS[sym][0]
    bars = {}
    y, m = first.year, first.month
    while (y, m) <= (last.year, last.month):
        base = dt.datetime(y, m, 1, tzinfo=UTC)
        for t, o, c, lo, hi, v in unpack(fetch(f"{sym}/{y}/{m - 1:02d}/BID_candles_hour_1.bi5"), ">5if"):
            if v == 0:  # hora sem negócio (fim de semana/feriado)
                continue
            day = ny_day(base + dt.timedelta(seconds=t))
            b = bars.get(day)
            if b is None:
                bars[day] = [o / scale, hi / scale, lo / scale, c / scale]
            else:
                b[1], b[2], b[3] = max(b[1], hi / scale), min(b[2], lo / scale), c / scale
        y, m = (y + 1, 1) if m == 12 else (y, m + 1)
    return bars


def day_ticks(sym, day):
    """Ticks (utc, bid, ask) do dia de negociação `day` (17:00 NY da véspera até 17:00 NY)."""
    scale = SYMS[sym][0]
    start = dt.datetime.combine(day - dt.timedelta(days=1), dt.time(17), NY).astimezone(UTC)
    out = []
    for h in range(24):
        hs = start + dt.timedelta(hours=h)
        for ms, ask, bid, _, _ in unpack(fetch(f"{sym}/{hs.year}/{hs.month - 1:02d}/{hs.day:02d}/{hs.hour:02d}h_ticks.bi5"), ">3i2f"):
            out.append((hs + dt.timedelta(milliseconds=ms), bid / scale, ask / scale))
    return out


class Ind:
    """Indicadores por símbolo calculados só com barras fechadas (shift 1 do MT5)."""

    def __init__(self, bars):
        self.days = sorted(bars)
        self.idx = {d: i for i, d in enumerate(self.days)}
        self.o = [bars[d][0] for d in self.days]
        self.h = [bars[d][1] for d in self.days]
        self.l = [bars[d][2] for d in self.days]
        self.c = [bars[d][3] for d in self.days]

    def sma(self, i):
        return sum(self.c[i - MA + 1:i + 1]) / MA

    def kairi(self, i):
        m = self.sma(i)
        return (self.c[i] - m) / m * 100

    def atr(self, i):  # iATR do MT5 = média simples do true range
        tr = [max(self.h[j], self.c[j - 1]) - min(self.l[j], self.c[j - 1]) for j in range(i - ATR_N + 1, i + 1)]
        return sum(tr) / ATR_N

    def hv_level(self, i):
        r = [math.log(self.c[j] / self.c[j - 1]) for j in range(i - HV_DAYS + 1, i + 1)]
        mean = sum(r) / len(r)
        var = sum((x - mean) ** 2 for x in r) / (len(r) - 1)
        return math.sqrt(var) * math.sqrt(252) * 100 * HV_FACTOR

    def ready(self, i):
        return i >= HV_DAYS + 1


def run(start, end):
    first = start - dt.timedelta(days=430)
    ind = {s: Ind(daily_bars(s, first, end)) for s in SYMS}
    eurusd = ind["EURUSD"]

    def usd_per_unit(sym, price, day):
        conv = SYMS[sym][1]
        if conv == "usd":
            return 1.0
        if conv == "inv":
            return 1.0 / price
        i = eurusd.idx.get(day) or max(j for j, d in enumerate(eurusd.days) if d <= day)
        return eurusd.c[i]

    bal = BALANCE
    peak, halt, trades, pos, marks = BALANCE, None, [], {}, {}
    daily_worst, min_eq, eq_curve = 0.0, BALANCE, []

    def equity(day):
        return bal + sum(p["dir"] * (marks[s] - p["entry"]) * p["units"] * usd_per_unit(s, marks[s], day) for s, p in pos.items())

    def close(s, price, t, why, day):
        nonlocal bal
        p = pos.pop(s)
        pnl = p["dir"] * (price - p["entry"]) * p["units"] * usd_per_unit(s, price, day)
        bal += pnl
        trades.append(dict(sym=s, side="BUY" if p["dir"] > 0 else "SELL", t_in=p["t"], t_out=t, entry=p["entry"],
                           exit=price, units=p["units"], pnl=pnl, why=why, kairi=p["k"], lvl=p["lvl"]))

    all_days = sorted({d for s in SYMS for d in ind[s].days if start <= d <= end})
    for day in all_days:
        if halt:
            break
        ticks = {}

        def tk(s):
            if s not in ticks:
                ticks[s] = day_ticks(s, day)
            return ticks[s]

        day_start = max(bal, equity(day))

        # 1) saídas na abertura (ManageExits) e 2) entradas (KairiModule), na ordem do EA
        for s in SYMS:
            I = ind[s]
            if day not in I.idx:
                continue
            i = I.idx[day] - 1  # barra fechada
            if not I.ready(i):
                continue
            t = tk(s)
            if not t:
                continue
            t0, bid0, ask0 = t[0]
            if s in pos:
                p = pos[s]
                held = I.idx[day] - I.idx[p["day"]]
                k = I.kairi(i)
                lvl = level(ind, s, i, day)
                hit = k >= -lvl * EXIT_FRAC if p["dir"] > 0 else k <= lvl * EXIT_FRAC
                if held >= MAX_HOLD or hit:
                    close(s, bid0 if p["dir"] > 0 else ask0, t0, "tempo" if held >= MAX_HOLD else "media", day)
            if s in pos or len(pos) >= MAX_OPEN:
                continue
            k, lvl = I.kairi(i), level(ind, s, i, day)
            if k <= -lvl or k >= lvl:
                d = 1 if k <= -lvl else -1
                price = ask0 if d > 0 else bid0
                dist = I.atr(i) * SL_ATR
                step = SYMS[s][2]
                eq = equity(day) if pos else bal
                units = math.floor(eq * RISK_PCT / 100 / (dist * usd_per_unit(s, price, day)) / step) * step
                if units <= 0:
                    continue
                tp = I.sma(i)
                tp = tp if (tp > price if d > 0 else tp < price) else None
                pos[s] = dict(dir=d, entry=price, units=units, sl=price - d * dist, tp=tp, t=t0, day=day, k=k, lvl=lvl)
                marks[s] = bid0 if d > 0 else ask0

        # 3) intradiário tick a tick: SL/TP e guarda da mesa
        stream = sorted((x[0], s, x[1], x[2]) for s in list(pos) for x in tk(s))
        for t, s, bid, ask in stream:
            if s not in pos:
                continue
            p = pos[s]
            px = bid if p["dir"] > 0 else ask
            marks[s] = px
            if p["dir"] > 0 and px <= p["sl"] or p["dir"] < 0 and px >= p["sl"]:
                close(s, px, t, "stop", day)
            elif p["tp"] and (p["dir"] > 0 and px >= p["tp"] or p["dir"] < 0 and px <= p["tp"]):
                close(s, px, t, "alvo", day)
            eq = equity(day)
            min_eq = min(min_eq, eq)
            peak = max(peak, eq)
            daily_worst = min(daily_worst, (eq - day_start) / day_start * 100)
            reason = None
            if eq <= BALANCE * (1 - DD_PCT / 100):
                reason = halt = "drawdown maximo"
            elif eq >= BALANCE * (1 + TARGET_PCT / 100):
                reason = halt = "meta atingida"
            elif day_start - eq >= day_start * DAILY_PCT / 100:
                reason = "perda diaria"
            if reason:
                for s2 in list(pos):
                    close(s2, marks[s2], t, reason, day)
                break
        eq_curve.append((day, equity(day)))
    for s in list(pos):  # fecha o que sobrou no último preço para reportar
        close(s, marks[s], None, "fim do teste", end)
    return dict(trades=trades, balance=bal, min_eq=min_eq, daily_worst=daily_worst, halt=halt, curve=eq_curve, days=len(all_days))


def level(ind, s, i, day):
    lvl = ind[s].hv_level(i)
    R = ind[REGIME]
    j = max((R.idx[d] for d in R.days if d < day), default=None)
    if j is not None and R.kairi(j) < -CRASH_PCT:
        lvl *= CRASH_MULT
    return lvl


def report(name, r):
    tr = r["trades"]
    wins = [t for t in tr if t["pnl"] > 0]
    gross_w, gross_l = sum(t["pnl"] for t in wins), -sum(t["pnl"] for t in tr if t["pnl"] <= 0)
    net = r["balance"] - BALANCE
    lines = [f"## {name}", "",
             f"- Dias de negociação: {r['days']}",
             f"- Trades: {len(tr)} | acertos: {len(wins)} ({len(wins) / len(tr) * 100:.0f}%)" if tr else f"- Trades: 0",
             f"- Resultado: {net:+,.2f} USD ({net / BALANCE * 100:+.2f}%) | saldo final {r['balance']:,.2f}",
             f"- Fator de lucro: {gross_w / gross_l:.2f}" if gross_l else "- Fator de lucro: n/a",
             f"- Pior equity: {r['min_eq']:,.2f} ({(r['min_eq'] - BALANCE) / BALANCE * 100:+.2f}% do inicial; limite -{DD_PCT}%)",
             f"- Pior dia: {r['daily_worst']:+.2f}% (limite -{DAILY_PCT}%)",
             f"- Parada da mesa: {r['halt'] or 'nenhuma'}", ""]
    if tr:
        lines += ["| Ativo | Lado | Entrada (UTC) | Saída (UTC) | Kairi / nível | Preço in → out | P/L USD | Motivo |", "|---|---|---|---|---|---|---|---|"]
        for t in tr:
            f = lambda x: x.strftime("%Y-%m-%d %H:%M") if x else "-"
            lines.append(f"| {t['sym']} | {t['side']} | {f(t['t_in'])} | {f(t['t_out'])} | {t['kairi']:+.2f}% / ±{t['lvl']:.2f}% "
                         f"| {t['entry']:.5g} → {t['exit']:.5g} | {t['pnl']:+,.2f} | {t['why']} |")
    lines.append("")
    return "\n".join(lines)


def self_check():
    bars = {dt.date(2020, 1, 1) + dt.timedelta(days=i): [100.0, 101.0, 99.0, 100.0 * 1.01 ** (i % 2)] for i in range(300)}
    I = Ind(bars)
    assert abs(I.kairi(299) - (I.c[299] / I.sma(299) - 1) * 100) < 1e-12
    assert 7 < I.hv_level(299) < 9, I.hv_level(299)  # |r|≈0.995% diário → ~15,8% a.a. → nível ~7,9
    assert abs(I.atr(299) - 2.0) < 0.02


if __name__ == "__main__":
    self_check()
    ap = argparse.ArgumentParser()
    ap.add_argument("start"), ap.add_argument("end"), ap.add_argument("--name", default="Teste"), ap.add_argument("--cache")
    a = ap.parse_args()
    if a.cache:
        CACHE = a.cache
    r = run(dt.date.fromisoformat(a.start), dt.date.fromisoformat(a.end))
    print(report(f"{a.name}: {a.start} a {a.end}", r))
