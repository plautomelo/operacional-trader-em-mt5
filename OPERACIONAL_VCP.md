# Operacional Mark Minervini — VCP (Volatility Contraction Pattern)

Fonte: vídeo https://www.youtube.com/watch?v=POgCaHQgIHQ — arquivo do vídeo enviado pelo usuário (quadros
analisados de 8:40 a 18:30) + transcrição.

Robô: `Minervini_VCP.mq5` (só compra, multi-ativo, mesma gestão de mesa do `BNF_Kotegawa`).

## 1. Regras extraídas

| # | Regra | Minuto | No robô |
|---|---|---|---|
| 1 | Operar só o **estágio 2** (tendência de alta estabelecida), comprando perto das máximas, não depois de quedas | 2:51–4:36 | `TrendTemplate()` |
| 2 | Preço acima da MA50 | 4:58 | `c > MA50` |
| 3 | Preço acima da MA150 e da MA200 | 5:07 | `c > MA150 && c > MA200` |
| 4 | MA50 acima da MA150 e da MA200; MA150 acima da MA200 | 5:22, 14:43 | `MA50 > MA150 > MA200` |
| 5 | MA200 subindo há pelo menos 1 mês | 5:32, 14:51 | `MA200[1] > MA200[22]` (`InpSlowRiseBars=21`) |
| 6 | MA50 ascendente | 14:33 | `MA50[1] > MA50[6]` |
| 7 | Preço ≥ 30% acima da mínima de 52 semanas | 5:51 | `InpAboveLowPct=30` |
| 8 | Preço no máximo 25% abaixo da máxima de 52 semanas | 6:05 | `InpBelowHighPct=25` |
| 9 | **Força relativa** alta: retorno em 3 meses maior que o da referência (ex.: Apple +30% vs S&P +10%) | 6:30–7:38 | `InpBenchmark`, `InpRSBars=63` |
| 10 | Fundamentos: lucro e receita crescendo/acelerando, margens fortes | 7:38–8:15 | **Não implementável no MT5** (sem dados): filtre a lista `InpSymbols` antes |
| 11 | Esperar correções dentro da alta: **2 a 4 contrações** | 8:41–9:12, 13:45 | `InpMinContr=2`, `InpMaxContr=4` |
| 12 | Cada correção **menor** que a anterior (ex.: 25% → 15% → 8% → 4%); não é valor fixo, é progressivo. Medida do **pavio do topo ao pavio do fundo** (print: 254,76 → 210,30 = −17,45%) | 9:56–10:45, 15:21 | máxima → mínima; recuos menores no meio da base são ignorados (exemplo: 17,45% → 12,5% → aperto final) |
| 13 | Última contração bem apertada (stop curto) | 10:52–11:32 | `InpMaxLastPct=10` |
| 14 | Volume **caindo** durante a formação, especialmente baixo perto do pivô | 9:23, 11:32–12:21 | volume médio da última contração < da primeira (`InpVolDryUp`) |
| 15 | Resistência da contração final = **pivô**; gatilho é a superação | 12:35–12:50, 15:29–15:47 | `pivot` = topo da pausa final, logo abaixo do rompimento |
| 16 | Rompimento de qualidade: candle forte, corpo amplo, **volume alto** (o maior). Print: volume com média de 21; rompimento 1,06M vs média 776k (1,37×) | 12:50–13:14, 16:09–16:26 | corpo ≥ 50% do range, volume ≥ 1,2× média de 21 e o maior das últimas 21 barras |
| 17 | **Entrada na superação da máxima do candle de rompimento** (forma do apresentador). O slide do esquema marca a entrada no próprio rompimento da resistência (forma clássica do Minervini) | 16:26–16:35 | compra quando o ask passa a máxima do candle, válido por `InpTriggerBars=2` |
| 18 | Stop **abaixo do último fundo** (estrutura), não na mínima do candle antes do rompimento — evita stop no pullback. No vídeo: linha "STOP PROTEGIDO" em 253,9 (mínima 5 candles antes), e não 261,5 (candle vermelho logo antes) | 16:35–17:06 | mínima das `InpStopBars=5` barras antes do rompimento − 0,1 ATR |
| 19 | Condução: subir o stop para baixo de cada novo fundo (no vídeo: 253,9 → 281/288 → 345,7 → 373); alternativa MA50 | 17:37–18:24 | `InpTrailSwings=true`, `InpExitMA50` |
| 20 | Acerto ~50–54%; o lucro vem do stop curto contra alvos grandes (3:1 ou mais) | 11:13–11:32, 18:32 | sem alvo fixo: deixa o trailing conduzir |
| 21 | Só compra | 9:32 | só `Buy` |

**Lacunas do vídeo (viraram parâmetros):** tamanho mínimo/máximo da 1ª contração (`InpMaxFirstPct=35`), quanto o
volume precisa subir no rompimento (`InpBreakVolMult=1.2`), o que é "corpo amplo" (`InpMinBodyPct=50`),
quantas barras definem um topo/fundo (`InpSwing=3`), janela da base (`InpBaseBars=120`).

## 2. Como o robô detecta o VCP (a cada candle fechado)
1. Passa no Trend Template (+ força relativa se `InpBenchmark` preenchido).
2. Marca topos e fundos dos últimos `InpBaseBars` candles (fractal de `InpSwing` barras de cada lado).
3. Lê as contrações de trás para frente: topo → fundo, cada uma mais funda que a seguinte; para na primeira que quebra a regra.
4. Exige 2–4 contrações, última ≤ 10%, primeira ≤ 35%, volume secando.
5. O candle que acabou de fechar é o **primeiro** a fechar acima do pivô, de alta, com corpo e volume.
6. Arma a compra na máxima desse candle; stop abaixo do último fundo. Escreve no Diário: `VCP 3 contr: 17.0% 12.5% 4.1% | pivô ...`.

## 3. Cuidados
- **Foi feito para ações** (B3/EUA), que têm volume real. Em forex/CFD o robô usa tick volume, que é uma aproximação.
- Mesas que exigem day trade não combinam com essa condução (trades de semanas). Use em mesas que permitem swing.
- Poucos sinais por ativo por ano: rode numa lista grande de ações (20–100) para ter amostra.
- **Não compilado aqui** (sem MT5 neste ambiente). Compile (F7) e me mande os erros, se houver.

## 4. Validação contra o exemplo do vídeo
Exemplo do vídeo: **Marathon Petroleum (MPC), diário, candle de rompimento em 08/07/2026**.
- Contrações medidas por ele: 254,76 → 210,30 (−17,45%, 13 candles) e 272,18 → 238,19 (−12,49%, 11 candles), mais a pausa curta na zona 261,5–266/268,6.
- Rompimento: fechamento ~280,6, volume 1,06M vs média 21 de 775,9k (1,37×), maior volume da tela.
- MA50 253,9 > MA150 218,5 > MA200 211,8.
- Entrada: acima da máxima do candle de rompimento (~280,6). Stop: 253,9.

No testador do MT5 (modo visual), rode o robô em MPC de 01/01/2026 a 31/08/2026. Esperado no Diário em 08/07/2026:
`VCP ... contr: 17.x% ... 12.x% ... | entrada acima de ~281 | stop ~253` e a compra no dia seguinte.
Se não aparecer, mande o Diário: ele mostra o que bloqueou.
A lógica de contrações foi conferida numa réplica em Python com uma série no mesmo formato
(resultado 17,7% → 12,7% → 3,6%, pivô na zona). O código MQL5 em si não foi compilado aqui.
