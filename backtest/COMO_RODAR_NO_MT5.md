# Como rodar o backtest no MT5 (histórico 100% de qualidade)

O robô é o `BNF_Kairi_PropEA.mq5` da raiz do repositório. "100% de qualidade" no MT5 é o modelo
**"Cada tick com base em ticks reais"** (*Every tick based on real ticks*), que usa os ticks reais da corretora.

## 1. Instalar o robô
1. No MT5: **Arquivo → Abrir pasta de dados → MQL5 → Experts**. Copie `BNF_Kairi_PropEA.mq5` para lá.
2. Abra no **MetaEditor** (F4) e compile (F7). Deve terminar com **0 erros**. Avisos podem ser ignorados.
   Se der erro, mande o texto da aba "Erros" que eu corrijo.
3. Copie `BNF_mesa_forex.set` para **MQL5 → Profiles → Tester**.

## 2. Configurar o testador (Ctrl+R)
| Campo | Valor |
|---|---|
| Expert | `BNF_Kairi_PropEA` |
| Símbolo | `EURUSD` (o gráfico só "hospeda" o robô; a cesta vem do `InpSymbols`) |
| Período | `D1` |
| Datas | Personalizado — ver tabela abaixo |
| Atrasos | Sem atrasos (ou "Atraso aleatório" para ser mais rigoroso) |
| Modelagem | **Cada tick com base em ticks reais** |
| Depósito | 100000 USD (o tamanho da conta da mesa) |
| Alavancagem | a da mesa (ex.: 1:100) |
| Otimização | Desativada |

Na aba **Parâmetros**: botão direito → **Carregar** → `BNF_mesa_forex.set`. Ajuste:
- `InpSymbols` e `InpRegimeSymbol` para os **nomes exatos** da sua corretora (ex.: `US500.cash`, `GER40.cash`, `EURUSD.raw`).
  Confira em **Observação do Mercado → Símbolos**. Nome errado = o robô não inicia ("Símbolo inválido" no Diário).
- Para ações da B3, troque a lista (ex.: `PETR4,VALE3,ITUB4,BBDC4,ABEV3,AZUL4,TAEE11`) e `InpRegimeSymbol=IBOV` (ou `WIN$`).

## 3. Os três testes
Rode **um de cada vez**, mesmas configurações, só mudando as datas:

| Teste | Data inicial | Data final |
|---|---|---|
| 1 mês | 01/11/2026 | 30/11/2026 |
| 6 meses | 01/06/2026 | 30/11/2026 |
| 1 ano | 01/12/2025 | 30/11/2026 |

O MT5 baixa os ticks na primeira vez (pode demorar). Confira na aba **Diário** do testador se aparece
`real ticks` / qualidade **100%** no relatório. Se algum símbolo não tiver ticks reais naquele período, o MT5 avisa no Diário.

## 4. O que conferir no resultado
- **Relatório (Backtest)**: lucro líquido, *drawdown* de patrimônio máximo (%), fator de lucro, nº de trades, qualidade do histórico.
- **Diário**: mensagens do robô (`volatilidade calculada com N dias`, `histórico D1 insuficiente`, `lote abaixo do mínimo`).
  Se aparecer *histórico insuficiente*, nos primeiros dias o robô fica sem nível e não opera — normal no teste de 1 mês.
- Regras da mesa: o robô zera e para sozinho ao bater perda diária (4%), drawdown (8%) ou meta (10%).

Para eu analisar: botão direito no relatório → **Relatório → HTML** e mande o arquivo (ou um print da aba Backtest + Diário).

## O que esperar (antes de rodar)
O nível de entrada é **metade da volatilidade anual**. Em forex isso é ~3–5% de distância da média de 25 dias,
o que acontece poucas vezes por ano. **Zero trades no teste de 1 mês é um resultado plausível** — é o BNF esperando
o exagero. Se quiser mais operações para mesa, os ajustes a testar depois são `InpHVFactor` (0.3–0.4) ou
`InpLevelMode=1` (percentil) no M15 com `InpEODClose=true`.

## Alternativa sem MT5: `bnf_backtest.py`
Réplica das regras em Python sobre ticks reais da Dukascopy. Não rodou até o fim aqui porque a conexão com a
Dukascopy caía neste ambiente; no seu computador deve funcionar (`python3 bnf_backtest.py 2026-11-01 2026-11-30 --name "1 mês"`).
Não foi validada de ponta a ponta — o testador do MT5 é a referência.
