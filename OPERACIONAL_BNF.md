# Operacional BNF (Takashi Kotegawa) — extraído do vídeo "ELE GANHOU U$15 MILHÕES (do seu quarto)" — Fabrício Lorenz

Fonte: legenda automática PT do vídeo (22:33). Minutagem entre colchetes.

## 1. Regras extraídas, uma por uma

| # | Regra do vídeo | Minuto | Implementação no EA (`BNF_Kairi_PropEA.mq5`) |
|---|---|---|---|
| 1 | Operar **contra a tendência** quando o mercado vende **em excesso** (medo); depois do exagero vem um repique | 05:25–06:17 | Módulo 1 (Kairi): compra no esticado para baixo |
| 2 | Referência: **média de 25 períodos** | 06:22, 16:53 | `InpMAPeriod=25` |
| 3 | Média **aritmética/simples** (não há dado oficial se era exponencial; o apresentador prefere simples) | 16:49–17:04 | `InpMAMethod=MODE_SMA` (pode trocar p/ EMA) |
| 4 | Tempo gráfico **diário** | 16:46 | `InpTF=PERIOD_D1` |
| 5 | Indicador **Kairi Relative Index** = distância % do preço até a média | 17:07–17:44 | `Kairi = (Close − SMA25) / SMA25 × 100` |
| 6 | Linha zero: acima = preço acima da média; abaixo = abaixo | 17:44–17:58 | Saída "retorno à média" = Kairi volta a 0 |
| 7 | Bear 2001 (BNF): monitorar ações −20% da média, **entrar só abaixo de −35%** | 06:19–06:34 | Nível manual (`InpLevelMode=LEVEL_MANUAL`, `InpManualLevel=35`) |
| 8 | Alvo: **alta rápida, retorno à média** → fecha com lucro | 06:37–06:42 | TP no valor da SMA na entrada + fechamento quando Kairi cruza `InpExitFrac × nível` (0 = na média) |
| 9 | **Operações setorizadas**: cada setor tem seu próprio limiar (Serviços 22–30%, Tecnologia 25–45%, Emergentes 28–60%) | 07:06–07:59 | Limiar **por ativo** (o EA calcula um nível para cada símbolo da lista) |
| 10 | Limiar proporcional à **volatilidade** do ativo (AZUL 62% vs TAESA 11%; IMOB 22% vs IEE 13%) | 08:13–09:16 | `LEVEL_HV`: volatilidade histórica anualizada calculada no diário |
| 11 | **Calibragem: nível = metade da volatilidade histórica média** (AZUL 62 → ±31; TAESA 12 → ±6) | 18:33–20:04 | `InpHVFactor=0.5`, `InpHVDays=252` |
| 12 | Em **crash generalizado**, quedas de 20–30% viram "o novo normal" → só os casos extremos (−65% da média) | 09:21–10:10 | Filtro de regime: se o índice (`InpRegimeSymbol`) estiver com Kairi < `−InpRegimeCrashPct`, nível × `InpCrashMult` |
| 13 | Repique esperado em **1–2 dias**, às vezes 2–3 dias | 10:13–10:23 | Stop no tempo `InpMaxHoldBars=4` |
| 14 | Segurar o repique "**1, 2, 3, 4 dias**" — teste o que funciona melhor | 19:14–19:28 | `InpMaxHoldBars` (otimizável no Strategy Tester) |
| 15 | **Também funciona para cima**: Kairi acima de +nível → correção/retorno à média | 19:28–19:41 | Venda (`InpAllowSell=true`) |
| 16 | Alvos muito curtos | 19:41 | Saída na média, não segura tendência |
| 17 | Em tendência forte o preço corrige pouco e retoma → **stop sempre** | 20:29–20:38 | Stop por ATR (`InpSL_ATR=2.0`) + risco % por trade |
| 18 | Bull market: o método contra-tendência para de funcionar | 10:35–10:58 | Módulo 2 assume no bull (abaixo) |
| 19 | Bull: grandes empresas sobem com o índice; comprar as **retardatárias** e vender com lucro em dias/semanas | 11:05–11:40 | Módulo 2 (Laggard): índice acima da SMA → compra a ação da lista com maior atraso de retorno vs. índice |
| 20 | Poucos trades por mês, paciência | 11:40–11:57 | `InpLagHoldBars=15`, 1 entrada por barra |
| 21 | Prejuízo com Lehman (2008): crise sistêmica não repica | 15:00–15:22 | Coberto por stop + limite diário/total da mesa |
| 22 | 2008: comprou 90+ ações em queda livre de **setores diferentes** (diversificação) | 15:49–16:30 | Lista de símbolos multi-setor + `InpMaxOpen` |
| 23 | Mentalidade: silenciar ruído, frieza no pânico/euforia | 15:36, 21:52 | É isso que o robô resolve (execução sem emoção) |

**Fora do operacional (não implementável/não é setup):** trade da J-Com (erro de digitação de um operador, evento único, 50% do patrimônio num trade — proibido em qualquer mesa), recusa ao Masayoshi Son, patrimônio especulado.

**Lacunas do vídeo (o EA deixa como parâmetro):** stop exato (não informado, só "stops sempre a postos"), SMA vs EMA (não oficial), tamanho de posição, critério exato de "retardatária" (lookback e tamanho do atraso).

## 2. MT5 dá conta? Sim.

Tudo acima é implementável em MQL5: indicador por ativo, multi-símbolo num EA só, volatilidade, filtro de índice, gestão de risco de mesa. **Não precisa de outra plataforma.** Alternativa só se vocês quiserem pesquisa estatística pesada antes (Python + `MetaTrader5` lib / vectorbt) — opcional.

## 3. Ponto crítico para mesa proprietária (leia antes de usar)

1. **Mesas brasileiras** (B3) costumam ser **day trade em WIN/WDO**, com zeragem obrigatória no fim do dia. O BNF é **swing no diário** (1–4 dias). Para essas mesas use o EA no **intraday** (`InpTF=M5/M15`), `InpLevelMode=LEVEL_PERCENTILE` (a regra "metade da vol. anual" não faz sentido no intraday) e `InpEODClose=true`.
2. **Mesas de forex/CFD** (estilo FTMO) normalmente permitem overnight: o EA roda como no vídeo, no D1. Mas FX tem vol. baixa (EURUSD ~7% → nível ~3,5%), então gera **poucos trades** — confira se a mesa tem prazo/mínimo de dias operados.
3. As regras de cada mesa variam (perda diária sobre saldo ou equity, drawdown estático ou trailing, regra de consistência, notícias). Configure os limites do EA **abaixo** dos da mesa (padrão: 4% diário vs 5%; 8% total vs 10%).

## 4. Gestão de mesa no EA

- Risco fixo por trade (`InpRiskPct`, lote calculado pela distância do stop).
- Perda diária: zera tudo e bloqueia até o próximo dia (base = maior entre saldo e equity no início do dia).
- Drawdown máximo (estático ou trailing): zera tudo e bloqueia de vez.
- Meta da fase atingida: zera tudo e para (não arrisca devolver).
- Fechamento fim de dia / sexta-feira opcional.
- Estado salvo em variáveis globais do terminal → reiniciar o MT5 não zera os limites.
- Uma instância por conta; `InpMagic` diferente se rodar mais de um EA na mesma conta.

## 5. Como validar (obrigatório antes de conta real)

1. Compilar no MetaEditor (o código **não foi compilado aqui** — não há MT5 neste ambiente).
2. Strategy Tester, modo "Cada tick baseado em ticks reais", multi-símbolo, 5+ anos incluindo 2008, 2020 e 2022.
3. Otimizar `InpHVFactor` (0.3–0.7), `InpMaxHoldBars` (1–6), `InpSL_ATR` (1–4). Validar fora da amostra.
4. Rodar 2–4 semanas em demo com as regras da mesa antes do desafio pago.
