"""Mede se as zonas do ZonasEscadaV3 (3.02, parâmetros padrão) seguram o preço.

Refaz as zonas a cada vela só com velas já fechadas, como o indicador faz ao vivo, e
acompanha cada toque na zona mais próxima (a que o painel mostra):
  segurou = o preço voltou REACAO x ATR a partir da borda antes de uma vela fechar além da zona
  rompeu  = uma vela fechou além da zona primeiro
Cada toque é comparado com níveis aleatórios: mesma distância e largura em ATR, mesmo lado e
mesma hora do dia, em outra data, também tocados na vela seguinte e fora de zona real.

Uso: python3 zonas_teste.py velas.csv [--reacao 1.0]
     python3 zonas_teste.py --baixar XAUUSD 2024-01-01 2026-12-24   (M1 da Dukascopy -> CSVs M5, M15 e H1)
     python3 zonas_teste.py --autoteste
CSV: colunas time, open, high, low, close (ordem qualquer; a última vela é tratada como em formação).
"""
import argparse, csv, datetime as dt, json, random
import numpy as np

CONF, HIST, IDADE_MAX, TOL, LARG_MIN, LARG_MAX, ATR_N = 2, 600, 400, 0.50, 0.35, 2.50, 14
TOQUES_FORTE, IDADE_FRACA = 3, 200
HORIZONTE, CONTROLES, APROX = 96, 20, 8


def ler_csv(caminho):
    with open(caminho, encoding="utf-8-sig") as f:
        linhas = {r["time"]: r for r in csv.DictReader(f)}  # tira velas repetidas
    linhas = [linhas[k] for k in sorted(linhas)][:-1]
    t = [dt.datetime.fromisoformat(r["time"].replace(".", "-")) for r in linhas]
    return t, *(np.array([float(r[k]) for r in linhas]) for k in ("open", "high", "low", "close"))


def calc_atr(h, l, c):  # iATR do MT5: média simples do true range
    ant = np.r_[c[0], c[:-1]]
    s = np.cumsum(np.r_[0, np.maximum(h, ant) - np.minimum(l, ant)])
    atr = np.full(len(c), np.nan)
    atr[ATR_N - 1:] = (s[ATR_N:] - s[:-ATR_N]) / ATR_N
    return atr


def swings(o, h, l, c):
    out = []
    for i in range(CONF, len(c) - CONF):
        viz = [k for k in range(i - CONF, i + CONF + 1) if k != i]
        if all(h[k] < h[i] for k in viz):
            out.append((i, True, h[i], max(o[i], c[i])))
        if all(l[k] > l[i] for k in viz):
            out.append((i, False, l[i], min(o[i], c[i])))
    return out


def zonas_em(t, sw, c, atr):
    """Zonas válidas logo após fechar a vela t: [oferta, baixo, alto, toques, índice do último swing]."""
    a, ini = atr[t], max(CONF, t + 2 - HIST)
    zonas = []
    for i, oferta, ponta, corpo in sw:  # sw já vem limitado à janela e aos swings confirmados
        if oferta:
            alto, baixo = ponta, min(corpo, ponta - a * LARG_MIN)
        else:
            baixo, alto = ponta, max(corpo, ponta + a * LARG_MIN)
        for z in reversed(zonas):
            if z[0] == oferta and abs((baixo + alto) - (z[1] + z[2])) * 0.5 <= a * TOL:
                z[1], z[2], z[3], z[4] = min(z[1], baixo), max(z[2], alto), z[3] + 1, i
                break
        else:
            zonas.append([oferta, baixo, alto, 1, i])
    jan = c[ini:t + 1][::-1]
    mx, mn = np.maximum.accumulate(jan)[::-1], np.minimum.accumulate(jan)[::-1]
    return [z for z in zonas if t - z[4] <= IDADE_MAX and z[2] - z[1] <= a * LARG_MAX
            and (mx[z[4] + CONF - ini] <= z[2] if z[0] else mn[z[4] + CONF - ini] >= z[1])]


def desfecho(b, venda, perto, longe, a, reacao, h, l, c):
    """(+1 segurou / -1 rompeu / 0 indefinido, resultado em ATR, vela final) de um toque na vela b."""
    s = -1 if venda else 1
    alvo = perto + s * reacao * a
    for j in range(b, min(b + HORIZONTE, len(c))):
        # na vela do toque a extrema pode ter vindo antes do toque: só o fechamento serve
        melhor = c[j] if j == b else (l[j] if venda else h[j])
        if (melhor - alvo) * s >= 0:
            return 1, reacao, j
        if (c[j] - longe) * s < 0:
            return -1, (c[j] - perto) * s / a, j
    return 0, (c[j] - perto) * s / a, j


def nota(toques, idade):
    if toques >= TOQUES_FORTE and idade <= IDADE_FRACA:
        return "FORTE"
    return "MEDIA" if toques >= 2 or idade <= IDADE_FRACA else "FRACA"


def rodar(t, o, h, l, c, reacao=1.0, semente=1):
    n, atr, sw = len(c), calc_atr(h, l, c), swings(o, h, l, c)
    pos = [x[0] for x in sw]
    lo = hi = 0
    perto_de = [None] * n  # zona mais próxima de cada lado, vista na abertura da vela b
    eventos, livre = [], {True: 0, False: 0}
    inicio = HIST + ATR_N
    for b in range(inicio, n):
        f = b - 1
        while hi < len(sw) and pos[hi] <= f - CONF:
            hi += 1
        while pos[lo] < f + 2 - HIST:
            lo += 1
        zs, preco, par = zonas_em(f, sw[lo:hi], c, atr), o[b], {}
        for oferta in (True, False):
            cand = [z for z in zs if z[0] == oferta and (z[2] >= preco if oferta else z[1] <= preco)]
            if cand:
                par[oferta] = min(cand, key=lambda z: max(0.0, z[1] - preco if oferta else preco - z[2]))
        perto_de[b] = par
        for oferta, z in par.items():
            perto, longe = (z[1], z[2]) if oferta else (z[2], z[1])
            d = (perto - preco) if oferta else (preco - perto)
            if d <= 0 or b < livre[oferta] or (h[b] < perto if oferta else l[b] > perto):
                continue
            r, ganho, fim = desfecho(b, oferta, perto, longe, atr[f], reacao, h, l, c)
            livre[oferta] = fim + 1
            eventos.append(dict(b=b, oferta=oferta, d=d / atr[f], w=(z[2] - z[1]) / atr[f], r=r, ganho=ganho,
                                nota=nota(z[3], f - z[4]), atr=atr[f], perto=perto, longe=longe))

    # Níveis aleatórios. "simples" = mesma hora; "aprox" = também o mesmo movimento anterior.
    rng = random.Random(semente)
    mov = np.full(n, np.nan)
    mov[APROX + 1:] = (o[APROX + 1:] - c[:-APROX - 1]) / atr[:-1][APROX:]
    faixa = np.digitize(mov, np.nanquantile(mov, [.1, .25, .5, .75, .9]))
    grupos = {"simples": {}, "aprox": {}}
    for b in range(inicio, n):
        grupos["simples"].setdefault(t[b].hour, []).append(b)
        grupos["aprox"].setdefault((t[b].hour // 4, faixa[b]), []).append(b)
    for e in eventos:
        for nome, chave in (("simples", t[e["b"]].hour), ("aprox", (t[e["b"]].hour // 4, faixa[e["b"]]))):
            grupo, achados = grupos[nome][chave], []
            for _ in range(4000):
                if len(achados) == CONTROLES:
                    break
                b, s = rng.choice(grupo), 1 if e["oferta"] else -1
                a = atr[b - 1]
                perto = o[b] + s * e["d"] * a
                longe = perto + s * e["w"] * a
                if h[b] < perto if e["oferta"] else l[b] > perto:
                    continue
                z = perto_de[b].get(e["oferta"])
                if z and min(perto, longe) <= z[2] and max(perto, longe) >= z[1]:
                    continue
                achados.append(desfecho(b, e["oferta"], perto, longe, a, reacao, h, l, c)[:2])
            e[nome] = achados
    return eventos


def resumo(evs, t, nome="simples", semente=2):
    """Taxas e diferença zona - aleatório, com intervalo de 95% reamostrando semanas inteiras."""
    evs = [e for e in evs if e[nome]]
    if len(evs) < 30:
        return dict(toques=len(evs))
    dados = np.array([[e["r"] == 1, e["r"] == -1, np.mean([x[0] == 1 for x in e[nome]]),
                       e["ganho"], np.mean([x[1] for x in e[nome]]), 1] for e in evs], float)
    sem = np.unique([t[e["b"]].strftime("%G-%V") for e in evs], return_inverse=True)[1]
    blocos = np.zeros((sem.max() + 1, 6))
    np.add.at(blocos, sem, dados)
    rng = np.random.default_rng(semente)
    bs = blocos[rng.integers(0, len(blocos), (4000, len(blocos)))].sum(1)
    bs = bs[:, :5] / bs[:, 5:]
    m = dados.mean(0)
    ic = lambda x: [float(v) for v in np.quantile(x, [.025, .975])]
    return dict(toques=len(evs), segurou=m[0], rompeu=m[1], aleatorio=m[2], dif=m[0] - m[2], dif_ic=ic(bs[:, 0] - bs[:, 2]),
                ganho=m[3], ganho_aleatorio=m[4], ganho_dif=m[3] - m[4], ganho_dif_ic=ic(bs[:, 3] - bs[:, 4]))


def tabela(evs, t):
    grupos = {"todas": evs, "teto": [e for e in evs if e["oferta"]], "chao": [e for e in evs if not e["oferta"]]}
    grupos |= {q: [e for e in evs if e["nota"] == q] for q in ("FORTE", "MEDIA", "FRACA")}
    out = {k: resumo(v, t) for k, v in grupos.items()}
    out["todas, mesmo movimento anterior"] = resumo(evs, t, "aprox")
    meio = t[len(t) // 2]
    out["1a metade"] = resumo([e for e in evs if t[e["b"]] < meio], t)
    out["2a metade"] = resumo([e for e in evs if t[e["b"]] >= meio], t)
    return out


def baixar(sym, de, ate, pasta, so_h1):
    from bnf_backtest import NY, SYMS, UTC, fetch, unpack
    # a Dukascopy limita downloads: um arquivo M1 por dia é lento, um H1 por mês é rápido
    if so_h1:
        bases = [dt.datetime(a, m, 1, tzinfo=UTC) for a in range(de.year, ate.year + 1) for m in range(1, 13)
                 if (de.year, de.month) <= (a, m) <= (ate.year, ate.month)]
        nome, barras = "{0.year}/{1:02d}/BID_candles_hour_1.bi5", {60: {}}
    else:
        bases = [dt.datetime.combine(de + dt.timedelta(days=i), dt.time(), UTC) for i in range((ate - de).days + 1)]
        bases = [b for b in bases if b.weekday() != 5]  # sábado não tem pregão
        nome, barras = "{0.year}/{1:02d}/{0.day:02d}/BID_candles_min_1.bi5", {5: {}, 15: {}, 60: {}}
    brutos = {b: fetch(f"{sym}/" + nome.format(b, b.month - 1)) for b in reversed(bases)}
    for base in bases:
        for s, *ohlc, v in unpack(brutos[base], ">5if"):
            if v == 0:
                continue
            o, c, l, h = (x / SYMS[sym][0] for x in ohlc)
            # hora de servidor MT5 (fechamento de Nova York = meia-noite)
            hora = (base + dt.timedelta(seconds=s)).astimezone(NY).replace(tzinfo=None) + dt.timedelta(hours=7)
            for m, bs in barras.items():
                k = hora.replace(minute=0) + dt.timedelta(minutes=hora.minute // m * m)
                b = bs.setdefault(k, [o, h, l, c])
                b[1:] = max(b[1], h), min(b[2], l), c
    for m, bs in barras.items():
        with open(f"{pasta}/{sym}_{m}.csv", "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["time", "open", "high", "low", "close"])
            w.writerows([k, *bs[k]] for k in sorted(bs))
        print(sym, m, "min:", len(bs), "velas")


def autoteste():
    def passeio(n, semente, ima=0.0):
        rng, p, topo, v = np.random.default_rng(semente), 2000.0, None, []
        for i in range(n):
            passos = []
            for x in rng.normal(0, 0.3, 30):
                # ima > 0: preços redondos (múltiplos de 5) empurram de volta
                k = round(p / 5) * 5
                if ima and abs(p - k) < 0.6:
                    x += ima * np.sign(p - k)
                p += x
                passos.append(p)
            v.append((passos[0], max(passos), min(passos), passos[-1]))
        t = [dt.datetime(2024, 1, 1) + dt.timedelta(minutes=15 * i) for i in range(n)]
        return t, *np.array(v).T
    d = passeio(12000, 7)
    evs = rodar(*d)
    # sem olhar o futuro: cortar o histórico não muda os toques anteriores já resolvidos
    corte = 8000
    evs2 = rodar(d[0][:corte], *(x[:corte] for x in d[1:]))
    chave = lambda es: [(e["b"], e["oferta"], e["perto"], e["longe"], e["r"]) for e in es if e["b"] < corte - HORIZONTE]
    assert chave(evs) == chave(evs2) and len(evs) > 200
    # média de 6 sorteios: num só, o acaso sozinho já dá uns 1 a 2 pontos
    difs = [resumo(evs, d[0])["dif"]]
    for semente in range(100, 105):
        x = passeio(12000, semente)
        difs.append(resumo(rodar(*x), x[0])["dif"])
    print("preço aleatório (esperado: perto de 0):", round(np.mean(difs), 4), np.round(difs, 4))
    assert abs(np.mean(difs)) < 0.015
    d = passeio(12000, 7, 0.12)
    r = resumo(rodar(*d), d[0])
    print("preço com barreiras de verdade (esperado: positivo):", json.dumps(r))
    assert r["dif_ic"][0] > 0
    print("autoteste ok")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("csv", nargs="?")
    ap.add_argument("--reacao", type=float, default=1.0)
    ap.add_argument("--baixar", nargs=3, metavar=("ATIVO", "DE", "ATE"))
    ap.add_argument("--so-h1", action="store_true", help="baixa só H1, bem mais rápido")
    ap.add_argument("--pasta", default=".")
    ap.add_argument("--autoteste", action="store_true")
    a = ap.parse_args()
    if a.autoteste:
        autoteste()
    elif a.baixar:
        baixar(a.baixar[0], *map(dt.date.fromisoformat, a.baixar[1:]), a.pasta, a.so_h1)
    else:
        d = ler_csv(a.csv)
        print(json.dumps(dict(de=str(d[0][0]), ate=str(d[0][-1]), velas=len(d[0]), reacao=a.reacao,
                              grupos=tabela(rodar(*d, reacao=a.reacao), d[0])), indent=1))
