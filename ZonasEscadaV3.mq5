//+------------------------------------------------------------------+
//| ZonasEscadaV3.mq5                                                  |
//| Indicador proprio do Plauto - zonas de suporte e resistencia + escada |
//|                                                                  |
//| O que faz:                                                       |
//| - detecta zonas de oferta (teto) e demanda (chao) a partir de   |
//|   swings confirmados somente em velas fechadas;                  |
//| - desenha poucas zonas limpas, com preco, toques e idade;        |
//| - le a direcao maior por EMA em tempo grafico maior;             |
//| - sugere entradas 0,01 / 0,02 / 0,06, stop e meta para a zona   |
//|   escolhida, com preco medio, risco e ganho estimados.           |
//|                                                                  |
//| O que NAO faz: nao coloca ordem, nao cancela ordem, nao usa DLL, |
//| nao acessa internet e nao envia telemetria. E so um mapa.        |
//|                                                                  |
//| Atraso honesto: um swing so vira zona depois de confirmado por   |
//| InpVelasConfirmacao velas fechadas a direita dele. A zona nasce  |
//| com atraso; ela nao repinta o passado, mas tambem nao adivinha.  |
//|                                                                  |
//| Buffers para um EA futuro ler com iCustom (shift 0 = sugestao    |
//| atual; valores EMPTY_VALUE quando nao ha zona valida):           |
//|  0 direcao maior (-1 queda, 0 lateral, +1 alta)                  |
//|  1 zona de oferta: borda inferior                                |
//|  2 zona de oferta: borda superior                                |
//|  3 zona de demanda: borda inferior                               |
//|  4 zona de demanda: borda superior                               |
//|  5 entrada 1 sugerida                                            |
//|  6 entrada 2 sugerida                                            |
//|  7 entrada 3 sugerida                                            |
//|  8 stop sugerido                                                 |
//|  9 meta sugerida                                                 |
//| 10 estado operacional (0 aguardando, 1 na zona,                  |
//|    4 sem permissao automatica)                                   |
//| 11 qualidade da zona da escada (0 fraca, 1 media, 2 forte)       |
//| Atencao: os buffers guardam a sugestao atual, nao um historico   |
//| ponto a ponto do passado. Nao usar como backtest do indicador.   |
//+------------------------------------------------------------------+
#property copyright "Su + Plauto"
#property version   "3.10"
#property indicator_chart_window
#property indicator_buffers 12
#property indicator_plots   1
#property indicator_type1   DRAW_NONE
#property indicator_label1  "ZonasEscada direcao"

enum ModoLadoEscada
  {
   LADO_AUTOMATICO,  // Automatico pela direcao maior
   LADO_VENDA,       // Forcar escada de venda na zona de oferta
   LADO_COMPRA       // Forcar escada de compra na zona de demanda
  };

input group "Zonas"
input int    InpVelasConfirmacao   = 2;        // Velas fechadas p/ confirmar swing (atraso)
input int    InpHistoricoVelas     = 600;      // Velas do grafico examinadas
input int    InpMaxZonasPorLado    = 2;        // Zonas desenhadas por lado
input int    InpIdadeMaximaVelas   = 400;      // Idade maxima da zona (velas)
input double InpToleranciaATR      = 0.50;     // Juntar swings proximos (x ATR)
input double InpLarguraMinimaATR   = 0.35;     // Largura minima da zona (x ATR)
input double InpLarguraMaximaATR   = 2.50;     // Largura maxima aceita (x ATR)
input int    InpPeriodoATR         = 14;       // Periodo do ATR

input group "Direcao maior"
input ENUM_TIMEFRAMES InpTempoDirecao = PERIOD_H1; // Tempo da direcao maior
input int    InpEMARapida          = 20;       // EMA rapida da direcao
input int    InpEMALenta           = 50;       // EMA lenta da direcao

input group "Escada sugerida"
input ModoLadoEscada InpLado       = LADO_AUTOMATICO; // Lado da escada
input double InpLote1              = 0.01;     // Lote da entrada 1 (borda da zona)
input double InpLote2              = 0.02;     // Lote da entrada 2 (outra borda)
input double InpLote3              = 0.06;     // Lote da entrada 3 (uma largura alem)
input double InpExtensaoEntrada3   = 1.00;     // Entrada 3: larguras alem da zona
input double InpFolgaStopLarguras  = 0.50;     // Stop: larguras alem da entrada 3
input double InpMetaLarguras       = 1.50;     // Meta: larguras a partir da entrada 1
input double InpEspacoMinATR       = 0.40;     // Espacamento minimo entre as entradas (x ATR)
input int    InpToquesMinEscada    = 2;        // Visitas minimas da zona para sugerir a escada
input double InpRRMinimo           = 1.00;     // R:R minimo da E1 sozinha (abaixo = NAO COMPENSA)

input group "Precisao (teste das recomendacoes)"
input bool   InpModoPrecisao       = true;     // Zona fina: mediana dos swings (false = uniao, como antes)
input double InpMetadeMinATR       = 0.15;     // Meia-largura minima da zona (x ATR)
input double InpMetadeMaxATR       = 0.25;     // Meia-largura maxima da zona (x ATR)
input bool   InpMostrarDiaAnterior = true;     // Linhas: max/min/fech/ajuste do dia anterior

input group "Gatilho Renko (opcional - use no grafico do simbolo Renko do RenkoGerador)"
input bool   InpGatilhoRenko       = false;    // Detectar FC / RC / caixa / martelo nos tijolos
input double InpEstocCompraMax     = 85.0;     // Estocastico (sinal) acima disso: veta COMPRA nova
input double InpEstocVendaMin      = 15.0;     // Estocastico (sinal) abaixo disso: veta VENDA nova
input double InpDistanciaZonaBox   = 2.00;     // Gatilho vale ate X boxes da zona
input int    InpStopBoxes          = 3;        // Stop de referencia do gatilho (boxes)
input double InpAlvoRR             = 2.00;     // Alvo de referencia (x o stop)

input group "Historico de zonas"
input bool   InpMostrarHistorico   = true;     // Mostrar zonas e setas do passado
input int    InpMaxZonasHistorico  = 12;       // Maximo de zonas historicas por lado
input int    InpMaxZonasRompidas   = 3;        // Faixas rompidas esmaecidas por lado (so as fortes)
input bool   InpTextoHistorico     = false;    // Escrever rotulo nas zonas do passado

input group "Conhecimento do robo"
input double InpRiscoPrincipalPct = 0.50;    // Risco escada principal (% da conta)
input double InpRiscoRepiquePct   = 0.25;    // Risco repique contra tendencia (%)
input int    InpToquesZonaForte   = 3;       // Toques para zona forte
input int    InpIdadeZonaFraca    = 200;     // Idade em velas para zona fraca

input group "Tela e alertas"
input bool   InpMostrarPainel      = true;     // Mostrar painel (botao -/+ minimiza)
input int    InpPainelX            = 8;        // Painel: distancia da esquerda (px)
input int    InpPainelY            = 90;       // Painel: distancia do topo (px)
input bool   InpAlertas            = false;    // Alertar ao entrar na zona (desligado)
input color  InpCorOferta          = clrIndianRed;   // Cor da zona de oferta (teto)
input color  InpCorDemanda         = clrSeaGreen;    // Cor da zona de demanda (chao)
input color  InpCorEntrada         = clrGold;        // Cor das entradas
input color  InpCorStop            = clrRed;         // Cor do stop
input color  InpCorMeta            = clrLimeGreen;   // Cor da meta

double BufDirecao[];
double BufOfertaBaixo[];
double BufOfertaAlto[];
double BufDemandaBaixo[];
double BufDemandaAlto[];
double BufEntrada1[];
double BufEntrada2[];
double BufEntrada3[];
double BufStop[];
double BufMeta[];
double BufEstadoOperacional[];
double BufQualidadeZona[];
int    g_handleATR = INVALID_HANDLE;
int    g_handleEMARapida = INVALID_HANDLE;
int    g_handleEMALenta = INVALID_HANDLE;
int    g_handleEstoc = INVALID_HANDLE;
datetime g_ultimaVelaDesenhada = 0;
datetime g_ultimoAlertaVela = 0;
string g_prefixo = "ZE_";
string g_painelPre = "ZEP_";   // prefixo proprio: o painel nao some a cada vela nova
bool   g_painelMin = false;
string g_pResumo = "";
color  g_pCorResumo = clrWhite;
string g_pLinhas[16];
color  g_pCores[16];
int    g_pN = 0;

struct Zona
  {
   bool     oferta;       // true = teto/oferta; false = chao/demanda
   double   baixo;
   double   alto;
   int      toques;       // visitas do preco a zona (ver contagem abaixo)
   int      indicePrimeiro; // indice cronologico do primeiro swing
   int      fimIdx;       // indice em que a zona foi rompida (ou ultima vela)
   bool     rompida;      // preco fechou alem da zona
   datetime primeira;
   datetime ultima;
   int      indiceUltimo; // indice cronologico do ultimo swing
   bool     valida;
   double   uniBaixo;     // uniao de todos os swings (usada para decidir ruptura)
   double   uniAlto;
   double   ext[16];      // extremos dos ultimos swings (topo p/ teto, fundo p/ chao)
   int      nExt;
  };

//+------------------------------------------------------------------+
double Largura(const Zona &z)
  {
   return MathMax(0.0, z.alto - z.baixo);
  }

//+------------------------------------------------------------------+
void ApagarDesenhos()
  {
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
     {
      string nome = ObjectName(0, i);
      if(StringFind(nome, g_prefixo) == 0)
         ObjectDelete(0, nome);
     }
  }

//+------------------------------------------------------------------+
void DesenharRetangulo(const string nome, datetime t1, datetime t2,
                      double p1, double p2, color cor)
  {
   if(ObjectFind(0, nome) < 0)
      ObjectCreate(0, nome, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, nome, OBJPROP_COLOR, cor);
   ObjectSetInteger(0, nome, OBJPROP_FILL, true);
   ObjectSetInteger(0, nome, OBJPROP_BACK, true);
   ObjectSetInteger(0, nome, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nome, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
void DesenharLinha(const string nome, datetime t1, datetime t2,
                   double preco, color cor, ENUM_LINE_STYLE estilo, int largura = 1)
  {
   if(ObjectFind(0, nome) < 0)
      ObjectCreate(0, nome, OBJ_TREND, 0, t1, preco, t2, preco);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 0, preco);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 1, preco);
   ObjectSetInteger(0, nome, OBJPROP_COLOR, cor);
   ObjectSetInteger(0, nome, OBJPROP_STYLE, estilo);
   ObjectSetInteger(0, nome, OBJPROP_WIDTH, largura);
   ObjectSetInteger(0, nome, OBJPROP_BACK, false); // por cima das faixas
   ObjectSetInteger(0, nome, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, nome, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nome, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
void DesenharTexto(const string nome, datetime t, double preco,
                   const string texto, color cor)
  {
   if(ObjectFind(0, nome) < 0)
      ObjectCreate(0, nome, OBJ_TEXT, 0, t, preco);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 0, t);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 0, preco);
   ObjectSetString(0, nome, OBJPROP_TEXT, texto);
   ObjectSetInteger(0, nome, OBJPROP_COLOR, cor);
   ObjectSetInteger(0, nome, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, nome, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, nome, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, nome, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nome, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
// Escurece uma cor (fator 0..1) para a faixa virar so moldura; a linha central brilha.
color Escurecer(color c, double fator)
  {
   int r = (int)((c & 0xFF) * fator);
   int g = (int)(((c >> 8) & 0xFF) * fator);
   int b = (int)(((c >> 16) & 0xFF) * fator);
   return (color)(r | (g << 8) | (b << 16));
  }

//+------------------------------------------------------------------+
void PainelObj(const string nome, ENUM_OBJECT tipo)
  {
   if(ObjectFind(0, nome) >= 0)
      return;
   ObjectCreate(0, nome, tipo, 0, 0, 0);
   ObjectSetInteger(0, nome, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   if(tipo == OBJ_LABEL)
      ObjectSetInteger(0, nome, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, nome, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nome, OBJPROP_HIDDEN, true);
  }

void PainelLinha(const string texto, color cor = clrSilver)
  {
   if(g_pN >= 16)
      return;
   g_pLinhas[g_pN] = texto;
   g_pCores[g_pN] = cor;
   g_pN++;
  }

//+------------------------------------------------------------------+
//| Painel com fundo. Linha de resumo sempre visivel; botao -/+      |
//| esconde ou mostra o corpo.                                       |
//+------------------------------------------------------------------+
void DesenharPainel()
  {
   if(!InpMostrarPainel)
      return;
   const int larg = 450, alt = 14, topo = 26;
   int n = (g_painelMin ? 0 : g_pN);
   string bg = g_painelPre + "BG", btn = g_painelPre + "BTN", res = g_painelPre + "RES";

   PainelObj(bg, OBJ_RECTANGLE_LABEL);
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpPainelX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpPainelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, larg);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, topo + n * alt + (n > 0 ? 6 : 0));
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'18,22,30');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, C'70,80,95');

   PainelObj(res, OBJ_LABEL);
   ObjectSetInteger(0, res, OBJPROP_XDISTANCE, InpPainelX + 8);
   ObjectSetInteger(0, res, OBJPROP_YDISTANCE, InpPainelY + 7);
   ObjectSetString(0, res, OBJPROP_TEXT, g_pResumo);
   ObjectSetInteger(0, res, OBJPROP_COLOR, g_pCorResumo);
   ObjectSetInteger(0, res, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, res, OBJPROP_FONT, "Arial Bold");

   PainelObj(btn, OBJ_BUTTON);
   ObjectSetInteger(0, btn, OBJPROP_XDISTANCE, InpPainelX + larg - 26);
   ObjectSetInteger(0, btn, OBJPROP_YDISTANCE, InpPainelY + 4);
   ObjectSetInteger(0, btn, OBJPROP_XSIZE, 20);
   ObjectSetInteger(0, btn, OBJPROP_YSIZE, 18);
   ObjectSetString(0, btn, OBJPROP_TEXT, g_painelMin ? "+" : "-");
   ObjectSetInteger(0, btn, OBJPROP_FONTSIZE, 10);
   ObjectSetInteger(0, btn, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, btn, OBJPROP_BGCOLOR, C'45,55,70');
   ObjectSetInteger(0, btn, OBJPROP_BORDER_COLOR, C'90,100,115');
   ObjectSetInteger(0, btn, OBJPROP_STATE, false);

   for(int i = 0; i < 16; i++)
     {
      string nome = g_painelPre + "L" + IntegerToString(i);
      if(i >= n)
        {
         ObjectDelete(0, nome);
         continue;
        }
      PainelObj(nome, OBJ_LABEL);
      ObjectSetInteger(0, nome, OBJPROP_XDISTANCE, InpPainelX + 8);
      ObjectSetInteger(0, nome, OBJPROP_YDISTANCE, InpPainelY + topo + i * alt);
      ObjectSetString(0, nome, OBJPROP_TEXT, g_pLinhas[i]);
      ObjectSetInteger(0, nome, OBJPROP_COLOR, g_pCores[i]);
      ObjectSetInteger(0, nome, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, nome, OBJPROP_FONT, "Arial");
     }
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_CLICK && sparam == g_painelPre + "BTN")
     {
      g_painelMin = !g_painelMin;
      DesenharPainel();
      ChartRedraw(0);
     }
  }

//+------------------------------------------------------------------+
//| Valor em moeda da conta por 1,00 de movimento de preco, 1 lote   |
//+------------------------------------------------------------------+
double ValorPorPrecoPorLote()
  {
   double tickValor = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickTamanho = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickValor > 0.0 && tickTamanho > 0.0)
      return tickValor / tickTamanho;
   double contrato = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
   if(contrato > 0.0)
      return contrato;
   return 100.0; // XAUUSD conhecido: contrato 100
  }

//+------------------------------------------------------------------+
//| Direcao maior: +1 alta, -1 queda, 0 lateral/sem dados            |
//+------------------------------------------------------------------+
int DirecaoMaior()
  {
   double rapida[], lenta[];
   // shift 1 e 2: somente velas fechadas do tempo maior
   if(CopyBuffer(g_handleEMARapida, 0, 1, 2, rapida) < 2)
      return 0;
   if(CopyBuffer(g_handleEMALenta, 0, 1, 2, lenta) < 2)
      return 0;
   // CopyBuffer sem as_series: [0] = mais antiga (shift 2), [1] = shift 1
   double r = rapida[1], l = lenta[1];
   double rAnterior = rapida[0];
   if(r > l && r >= rAnterior)
      return 1;
   if(r < l && r <= rAnterior)
      return -1;
   return 0;
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpVelasConfirmacao < 1 || InpHistoricoVelas < 50 ||
      InpEMARapida < 2 || InpEMALenta <= InpEMARapida ||
      InpLote1 < 0.0 || InpLote2 < 0.0 || InpLote3 < 0.0 ||
      (InpLote1 + InpLote2 + InpLote3) <= 0.0)
     {
      Print("ZonasEscadaV3: parametros invalidos. Confira confirmacao, historico, EMAs e lotes.");
      return INIT_PARAMETERS_INCORRECT;
     }

   SetIndexBuffer(0, BufDirecao, INDICATOR_DATA);
   SetIndexBuffer(1, BufOfertaBaixo, INDICATOR_DATA);
   SetIndexBuffer(2, BufOfertaAlto, INDICATOR_DATA);
   SetIndexBuffer(3, BufDemandaBaixo, INDICATOR_DATA);
   SetIndexBuffer(4, BufDemandaAlto, INDICATOR_DATA);
   SetIndexBuffer(5, BufEntrada1, INDICATOR_DATA);
   SetIndexBuffer(6, BufEntrada2, INDICATOR_DATA);
   SetIndexBuffer(7, BufEntrada3, INDICATOR_DATA);
   SetIndexBuffer(8, BufStop, INDICATOR_DATA);
   SetIndexBuffer(9, BufMeta, INDICATOR_DATA);
   SetIndexBuffer(10, BufEstadoOperacional, INDICATOR_DATA);
   SetIndexBuffer(11, BufQualidadeZona, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE);
   IndicatorSetString(INDICATOR_SHORTNAME, "ZonasEscadaV3");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   g_handleATR = iATR(_Symbol, PERIOD_CURRENT, InpPeriodoATR);
   g_handleEMARapida = iMA(_Symbol, InpTempoDirecao, InpEMARapida, 0, MODE_EMA, PRICE_CLOSE);
   g_handleEMALenta = iMA(_Symbol, InpTempoDirecao, InpEMALenta, 0, MODE_EMA, PRICE_CLOSE);
   if(InpGatilhoRenko)
      g_handleEstoc = iStochastic(_Symbol, PERIOD_CURRENT, 14, 3, 3, MODE_SMA, STO_LOWHIGH);
   if(g_handleATR == INVALID_HANDLE || g_handleEMARapida == INVALID_HANDLE ||
      g_handleEMALenta == INVALID_HANDLE || (InpGatilhoRenko && g_handleEstoc == INVALID_HANDLE))
     {
      Print("ZonasEscadaV3: nao consegui criar ATR/EMA/Estocastico. Codigo ", GetLastError());
      return INIT_FAILED;
     }
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   ApagarDesenhos();
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
     {
      string nome = ObjectName(0, i);
      if(StringFind(nome, g_painelPre) == 0)
         ObjectDelete(0, nome);
     }
   if(g_handleATR != INVALID_HANDLE)
      IndicatorRelease(g_handleATR);
   if(g_handleEMARapida != INVALID_HANDLE)
      IndicatorRelease(g_handleEMARapida);
   if(g_handleEMALenta != INVALID_HANDLE)
      IndicatorRelease(g_handleEMALenta);
   if(g_handleEstoc != INVALID_HANDLE)
      IndicatorRelease(g_handleEstoc);
  }

//+------------------------------------------------------------------+
//| Junta um swing a uma zona proxima ou cria zona nova              |
//+------------------------------------------------------------------+
void AdicionarSwing(Zona &zonas[], bool oferta, double baixo, double alto,
                    datetime tempo, int indice, double tolerancia)
  {
   for(int i = ArraySize(zonas) - 1; i >= 0; i--)
     {
      if(zonas[i].oferta != oferta)
         continue;
      double centroNovo = (baixo + alto) * 0.5;
      double centroZona = (zonas[i].baixo + zonas[i].alto) * 0.5;
      if(MathAbs(centroNovo - centroZona) <= tolerancia)
        {
         zonas[i].baixo = MathMin(zonas[i].baixo, baixo);
         zonas[i].alto = MathMax(zonas[i].alto, alto);
         zonas[i].uniBaixo = zonas[i].baixo;
         zonas[i].uniAlto = zonas[i].alto;
         if(zonas[i].nExt >= 16)
           {
            for(int k = 1; k < 16; k++)
               zonas[i].ext[k - 1] = zonas[i].ext[k];
            zonas[i].nExt = 15;
           }
         zonas[i].ext[zonas[i].nExt++] = oferta ? alto : baixo;
         zonas[i].toques++;
         zonas[i].ultima = tempo;
         zonas[i].indiceUltimo = indice;
         return;
        }
     }
   int n = ArraySize(zonas);
   ArrayResize(zonas, n + 1);
   zonas[n].oferta = oferta;
   zonas[n].baixo = baixo;
   zonas[n].alto = alto;
   zonas[n].toques = 1;
   zonas[n].primeira = tempo;
   zonas[n].ultima = tempo;
   zonas[n].indiceUltimo = indice;
   zonas[n].uniBaixo = baixo;
   zonas[n].uniAlto = alto;
   zonas[n].ext[0] = oferta ? alto : baixo;
   zonas[n].nExt = 1;
   zonas[n].indicePrimeiro = indice;
   zonas[n].fimIdx = indice;
   zonas[n].rompida = false;
   zonas[n].valida = true;
  }

//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Gatilhos Renko. MESMAS regras do backtest_renko.py (pacote Muse),|
//| aplicadas aos tijolos ja fechados (cada barra do grafico Renko). |
//|  martelo: 1o tijolo contra uma corrida de 3+;                    |
//|  RC: 3o tijolo de retomada, apos pullback de 1-2 e corrida de 3+;|
//|  FC: 1o tijolo de reversao apos retomada de 1-2 que falhou em    |
//|      superar o extremo da corrida anterior;                      |
//|  caixa: 20 tijolos com 4+ reversoes e faixa <= 6 boxes, tijolo   |
//|      que fecha fora da faixa.                                    |
//| APROXIMACOES: nao sao as definicoes visuais dos videos.          |
//| Retorna o nome do gatilho ("" = nenhum) e o lado (+1/-1).        |
//+------------------------------------------------------------------+
string DetectarGatilhoRenko(const double &open[], const double &close[], int n,
                            double &box, int &lado)
  {
   lado = 0;
   box = 0.0;
   if(n < 30)
      return "";
   box = MathAbs(close[n] - open[n]);
   if(box <= 0.0)
      return "";
   int len[4], dirs[4], ns = 0;
   double ext[4];
   for(int i = n; i >= MathMax(0, n - 80); i--)
     {
      int di = (close[i] > open[i] ? 1 : -1);
      if(ns == 0 || di != dirs[ns - 1])
        {
         if(ns == 4)
            break;
         dirs[ns] = di;
         len[ns] = 0;
         ext[ns] = close[i];
         ns++;
        }
      len[ns - 1]++;
      ext[ns - 1] = (di > 0 ? MathMax(ext[ns - 1], close[i]) : MathMin(ext[ns - 1], close[i]));
     }
   int dr = dirs[0];
   string lt = (dr > 0 ? " COMPRA" : " VENDA");
   // FC
   if(len[0] == 1 && ns >= 4 && len[1] >= 1 && len[1] <= 2 && len[2] >= 1 && len[2] <= 2 && len[3] >= 3)
     {
      bool falhou = (dirs[3] > 0 ? ext[1] <= ext[3] : ext[1] >= ext[3]);
      if(falhou)
        { lado = dr; return "FC" + lt; }
     }
   // RC
   if(len[0] == 3 && ns >= 3 && len[1] >= 1 && len[1] <= 2 && len[2] >= 3)
     { lado = dr; return "RC" + lt; }
   // caixa
   if(n >= 20)
     {
      double mx = -DBL_MAX, mn = DBL_MAX;
      int rev = 0;
      for(int k = n - 20; k < n; k++)
        {
         mx = MathMax(mx, close[k]);
         mn = MathMin(mn, close[k]);
         if(k > n - 20 && ((close[k] > open[k]) != (close[k - 1] > open[k - 1])))
            rev++;
        }
      if(rev >= 4 && mx - mn <= 6.0 * box &&
         ((dr > 0 && close[n] > mx) || (dr < 0 && close[n] < mn)))
        { lado = dr; return "CAIXA" + lt; }
     }
   // martelo (fraco sozinho)
   if(len[0] == 1 && ns >= 2 && len[1] >= 3)
     { lado = dr; return "MARTELO" + lt; }
   return "";
  }

//+------------------------------------------------------------------+
//| Qualidade simples da zona: toques e idade                        |
//| 2 forte, 1 media, 0 fraca. Nao e promessa, e filtro de tamanho.  |
//+------------------------------------------------------------------+
int QualidadeZona(const Zona &z, int ultimaFechada)
  {
   int idade = ultimaFechada - z.indiceUltimo;
   if(z.toques >= InpToquesZonaForte && idade <= InpIdadeZonaFraca)
      return 2;
   if(z.toques >= 2 || idade <= InpIdadeZonaFraca)
      return 1;
   return 0;
  }

string QualidadeTexto(int q)
  {
   if(q >= 2) return "FORTE";
   if(q == 1) return "MEDIA";
   return "FRACA";
  }

bool PrecoDentro(double preco, double baixo, double alto)
  {
   return preco >= baixo && preco <= alto;
  }

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   if(rates_total < 80)
      return 0;

   // Arrays em ordem cronologica (padrao do OnCalculate sem as_series).
   int ultimaFechada = rates_total - 2; // exclui a vela em formacao
   double precoAtual = close[rates_total - 1];

   // So redesenha quando nasce uma vela nova; o painel atualiza a distancia.
   bool velaNova = (time[rates_total - 1] != g_ultimaVelaDesenhada);

   double atrArray[];
   if(CopyBuffer(g_handleATR, 0, 1, 1, atrArray) < 1 || atrArray[0] <= 0.0)
      return prev_calculated;
   double atr = atrArray[0];
   int direcao = DirecaoMaior();

   int inicio = MathMax(InpVelasConfirmacao, rates_total - InpHistoricoVelas);
   int fimSwing = ultimaFechada - InpVelasConfirmacao;
   Zona zonas[];
   ArrayResize(zonas, 0);

   double larguraMinima = atr * InpLarguraMinimaATR;
   double tolerancia = atr * InpToleranciaATR;

   for(int i = inicio; i <= fimSwing; i++)
     {
      bool topo = true, fundo = true;
      for(int k = i - InpVelasConfirmacao; k <= i + InpVelasConfirmacao; k++)
        {
         if(k == i)
            continue;
         if(high[k] >= high[i])
            topo = false;
         if(low[k] <= low[i])
            fundo = false;
        }
      if(topo)
        {
         double alto = high[i];
         double baixo = MathMax(open[i], close[i]); // borda inferior = topo do corpo
         if(alto - baixo < larguraMinima)
            baixo = alto - larguraMinima;
         AdicionarSwing(zonas, true, baixo, alto, time[i], i, tolerancia);
        }
      if(fundo)
        {
         double baixo = low[i];
         double alto = MathMin(open[i], close[i]); // borda superior = base do corpo
         if(alto - baixo < larguraMinima)
            alto = baixo + larguraMinima;
         AdicionarSwing(zonas, false, baixo, alto, time[i], i, tolerancia);
        }
     }

   // Modo precisao: a zona vira o NUCLEO do agrupamento = mediana dos extremos dos
   // swings, com meia-largura = metade da dispersao, limitada a [min, max] x ATR.
   // A uniao antiga continua em uniBaixo/uniAlto e decide a ruptura.
   if(InpModoPrecisao)
      for(int i = 0; i < ArraySize(zonas); i++)
        {
         double v[];
         ArrayResize(v, zonas[i].nExt);
         for(int k = 0; k < zonas[i].nExt; k++)
            v[k] = zonas[i].ext[k];
         ArraySort(v);
         int m = zonas[i].nExt;
         double centro = (m % 2 == 1) ? v[m / 2] : (v[m / 2 - 1] + v[m / 2]) * 0.5;
         double meia = (v[m - 1] - v[0]) * 0.5;
         meia = MathMax(InpMetadeMinATR * atr, MathMin(InpMetadeMaxATR * atr, meia));
         zonas[i].baixo = centro - meia;
         zonas[i].alto = centro + meia;
        }

   // Validade: idade, largura e fechamento alem da zona depois da confirmacao.
   // Toques = quantas vezes o preco ENTROU na zona (uma visita = varias velas
   // seguidas dentro dela), do primeiro swing ate a ruptura. Faixa lateral longa
   // tem muitas visitas mesmo com poucos swings.
   for(int i = 0; i < ArraySize(zonas); i++)
     {
      zonas[i].rompida = false;
      zonas[i].fimIdx = ultimaFechada;
      for(int j = MathMax(zonas[i].indiceUltimo + InpVelasConfirmacao, 0); j <= ultimaFechada; j++)
        {
         if((zonas[i].oferta && close[j] > zonas[i].uniAlto) ||
            (!zonas[i].oferta && close[j] < zonas[i].uniBaixo))
           {
            zonas[i].rompida = true;
            zonas[i].fimIdx = j;
            break;
           }
        }
      zonas[i].valida = !zonas[i].rompida &&
                        ultimaFechada - zonas[i].indiceUltimo <= InpIdadeMaximaVelas &&
                        (zonas[i].uniAlto - zonas[i].uniBaixo) <= atr * InpLarguraMaximaATR;

      int visitas = 0;
      bool dentro = false;
      for(int j = MathMax(zonas[i].indicePrimeiro, 0); j <= zonas[i].fimIdx; j++)
        {
         bool toca = (low[j] <= zonas[i].alto && high[j] >= zonas[i].baixo);
         if(toca && !dentro)
            visitas++;
         dentro = toca;
        }
      zonas[i].toques = MathMax(zonas[i].toques, visitas);
     }

   // Zona de oferta mais proxima acima (ou contendo) o preco; demanda abaixo.
   // idxOferta/idxDemanda = mais proxima COM visitas suficientes (base da escada);
   // idxOfertaAny/idxDemandaAny = mais proxima de qualquer forca (so informativa).
   int idxOferta = -1, idxDemanda = -1, idxOfertaAny = -1, idxDemandaAny = -1;
   double distOferta = DBL_MAX, distDemanda = DBL_MAX, distOfertaAny = DBL_MAX, distDemandaAny = DBL_MAX;
   for(int i = 0; i < ArraySize(zonas); i++)
     {
      if(!zonas[i].valida)
         continue;
      bool forte = (zonas[i].toques >= InpToquesMinEscada);
      if(zonas[i].oferta && zonas[i].alto >= precoAtual)
        {
         double d = MathMax(0.0, zonas[i].baixo - precoAtual);
         if(d < distOfertaAny) { distOfertaAny = d; idxOfertaAny = i; }
         if(forte && d < distOferta) { distOferta = d; idxOferta = i; }
        }
      if(!zonas[i].oferta && zonas[i].baixo <= precoAtual)
        {
         double d = MathMax(0.0, precoAtual - zonas[i].alto);
         if(d < distDemandaAny) { distDemandaAny = d; idxDemandaAny = i; }
         if(forte && d < distDemanda) { distDemanda = d; idxDemanda = i; }
        }
     }

   // Lado da escada.
   bool escadaVenda = false, temEscada = false;
   if(InpLado == LADO_VENDA)
     {
      escadaVenda = true;
      temEscada = (idxOferta >= 0);
     }
   else if(InpLado == LADO_COMPRA)
     {
      escadaVenda = false;
      temEscada = (idxDemanda >= 0);
     }
   else if(direcao < 0 && idxOferta >= 0)
     {
      escadaVenda = true;
      temEscada = true;
     }
   else if(direcao > 0 && idxDemanda >= 0)
     {
      escadaVenda = false;
      temEscada = true;
     }

   double entrada1 = EMPTY_VALUE, entrada2 = EMPTY_VALUE, entrada3 = EMPTY_VALUE;
   double stop = EMPTY_VALUE, meta = EMPTY_VALUE;
   double precoMedio = 0.0, risco = 0.0, ganho = 0.0;
   int idxEscada = escadaVenda ? idxOferta : idxDemanda;
   bool zonaFraca = false, metaLimitada = false, stopEmZona = false;
   double rr1 = 0.0;
   if(temEscada && idxEscada >= 0 && zonas[idxEscada].toques < InpToquesMinEscada)
     {
      temEscada = false;
      zonaFraca = true;
     }

   if(temEscada && idxEscada >= 0)
     {
      Zona z = zonas[idxEscada];
      // Espacamento = largura da zona, nunca menos que InpEspacoMinATR x ATR
      // (zona fina nao pode espremer a escada dentro do ruido).
      double w = MathMax(Largura(z), InpEspacoMinATR * atr);
      if(escadaVenda)
        {
         entrada1 = z.baixo;
         entrada2 = entrada1 + w;
         entrada3 = entrada2 + w * InpExtensaoEntrada3;
         stop = entrada3 + w * InpFolgaStopLarguras;
         meta = entrada1 - w * InpMetaLarguras;
        }
      else
        {
         entrada1 = z.alto;
         entrada2 = entrada1 - w;
         entrada3 = entrada2 - w * InpExtensaoEntrada3;
         stop = entrada3 - w * InpFolgaStopLarguras;
         meta = entrada1 + w * InpMetaLarguras;
        }
      for(int j = 0; j < ArraySize(zonas); j++)
        {
         if(!zonas[j].valida || j == idxEscada)
            continue;
         // stop dentro de outra zona valida = aviso
         if(stop >= zonas[j].baixo && stop <= zonas[j].alto)
            stopEmZona = true;
         // meta nao passa do inicio da proxima zona contraria (espaco livre)
         if(zonas[j].oferta == escadaVenda)
            continue;
         if(!escadaVenda && zonas[j].baixo > entrada1 && zonas[j].baixo < meta)
           { meta = zonas[j].baixo; metaLimitada = true; }
         if(escadaVenda && zonas[j].alto < entrada1 && zonas[j].alto > meta)
           { meta = zonas[j].alto; metaLimitada = true; }
        }
      rr1 = MathAbs(meta - entrada1) / MathMax(MathAbs(stop - entrada1), _Point);
      double loteTotal = InpLote1 + InpLote2 + InpLote3;
      precoMedio = (InpLote1 * entrada1 + InpLote2 * entrada2 + InpLote3 * entrada3) / loteTotal;
      double valor = ValorPorPrecoPorLote();
      double sinal = escadaVenda ? -1.0 : 1.0;
      risco = (InpLote1 * (stop - entrada1) + InpLote2 * (stop - entrada2) +
               InpLote3 * (stop - entrada3)) * sinal * valor;
      ganho = (InpLote1 * (meta - entrada1) + InpLote2 * (meta - entrada2) +
               InpLote3 * (meta - entrada3)) * sinal * valor;
      // risco/ganho acima saem negativos pela convencao; apresentar positivos
      risco = MathAbs(risco);
      ganho = MathAbs(ganho);
     }

   // Buffers: somente a sugestao atual (ultima barra).
   ArrayInitialize(BufDirecao, EMPTY_VALUE);
   ArrayInitialize(BufOfertaBaixo, EMPTY_VALUE);
   ArrayInitialize(BufOfertaAlto, EMPTY_VALUE);
   ArrayInitialize(BufDemandaBaixo, EMPTY_VALUE);
   ArrayInitialize(BufDemandaAlto, EMPTY_VALUE);
   ArrayInitialize(BufEntrada1, EMPTY_VALUE);
   ArrayInitialize(BufEntrada2, EMPTY_VALUE);
   ArrayInitialize(BufEntrada3, EMPTY_VALUE);
   ArrayInitialize(BufStop, EMPTY_VALUE);
   ArrayInitialize(BufMeta, EMPTY_VALUE);
   ArrayInitialize(BufEstadoOperacional, EMPTY_VALUE);
   ArrayInitialize(BufQualidadeZona, EMPTY_VALUE);
   int barra = rates_total - 1;
   BufDirecao[barra] = direcao;
   if(idxOferta >= 0)
     {
      BufOfertaBaixo[barra] = zonas[idxOferta].baixo;
      BufOfertaAlto[barra] = zonas[idxOferta].alto;
     }
   if(idxDemanda >= 0)
     {
      BufDemandaBaixo[barra] = zonas[idxDemanda].baixo;
      BufDemandaAlto[barra] = zonas[idxDemanda].alto;
     }
   if(temEscada)
     {
      BufEntrada1[barra] = entrada1;
      BufEntrada2[barra] = entrada2;
      BufEntrada3[barra] = entrada3;
      BufStop[barra] = stop;
      BufMeta[barra] = meta;
     }


   // Estado operacional: a zona diz onde olhar; o risco manda no tamanho.
   int estadoOperacional = 0;
   int qualidadeEscada = 0;
   string veredito = "AGUARDANDO ZONA", curto = "AGUARDANDO ZONA";
   bool precoNoTeto = (idxOferta >= 0 && PrecoDentro(precoAtual, zonas[idxOferta].baixo, zonas[idxOferta].alto));
   bool precoNoChao = (idxDemanda >= 0 && PrecoDentro(precoAtual, zonas[idxDemanda].baixo, zonas[idxDemanda].alto));
   if(idxEscada >= 0)
      qualidadeEscada = QualidadeZona(zonas[idxEscada], ultimaFechada);
   if(!temEscada)
     {
      estadoOperacional = 4;
      if(zonaFraca)
        {
         veredito = "ZONA FRACA (" + IntegerToString(zonas[idxEscada].toques) + "t): sem escada";
         curto = "ZONA FRACA " + IntegerToString(zonas[idxEscada].toques) + "t";
        }
      else
        {
         veredito = "SEM PERMISSAO";
         curto = veredito;
        }
     }
   else
     {
      // Distancia do preco ate E1 (positiva = ainda falta andar ate a entrada).
      double faltaE1 = escadaVenda ? entrada1 - precoAtual : precoAtual - entrada1;
      bool naZonaEscada = escadaVenda ? precoNoTeto : precoNoChao;
      bool naZonaContra = escadaVenda ? precoNoChao : precoNoTeto;
      string nomeEscada = escadaVenda ? "VENDA" : "COMPRA";
      if(naZonaEscada)
        {
         estadoOperacional = 1;
         veredito = "NA ZONA: " + nomeEscada + " (observe rejeicao)";
         curto = "NA ZONA " + nomeEscada;
        }
      else if(naZonaContra)
        {
         veredito = "EM " + (escadaVenda ? "CHAO" : "TETO") + " (contra a escada): aguardar";
         curto = "EM " + (escadaVenda ? "CHAO" : "TETO") + ": aguardar";
        }
      else if(faltaE1 > 0.0)
        {
         veredito = "AGUARDAR " + nomeEscada + ": faltam " + DoubleToString(faltaE1, _Digits) +
                    " ate E1 (" + DoubleToString(faltaE1 / atr, 1) + " ATR)";
         curto = "AGUARDAR " + nomeEscada + " " + DoubleToString(faltaE1, _Digits) +
                 " (" + DoubleToString(faltaE1 / atr, 1) + " ATR)";
        }
      else
        {
         veredito = "PRECO ALEM DE E1: zona pode estar rompendo";
         curto = "ALEM DE E1";
        }
      if(rr1 < InpRRMinimo)
        {
         estadoOperacional = 4;
         veredito = "NAO COMPENSA: R:R da E1 " + DoubleToString(rr1, 2) + " (" + veredito + ")";
         curto = "NAO COMPENSA R:R " + DoubleToString(rr1, 2);
        }
     }
   BufEstadoOperacional[barra] = estadoOperacional;
   BufQualidadeZona[barra] = qualidadeEscada;

   // Gatilho Renko (opcional): regiao + gatilho fechado + veto de estocastico.
   string gatNome = "", gatStatus = "";
   int gatLado = 0;
   double gatBox = 0.0, gatStop = 0.0, gatAlvo = 0.0, gatRef = 0.0;
   bool gatCandidata = false;
   bool graficoRenko = (bool)SymbolInfoInteger(_Symbol, SYMBOL_CUSTOM);
   int nTij = (graficoRenko ? rates_total - 1 : rates_total - 2); // grafico Renko: toda barra ja e tijolo fechado
   if(InpGatilhoRenko)
     {
      gatNome = DetectarGatilhoRenko(open, close, nTij, gatBox, gatLado);
      if(gatNome != "")
        {
         double ev[];
         double estoc = EMPTY_VALUE;
         if(CopyBuffer(g_handleEstoc, 1, graficoRenko ? 0 : 1, 1, ev) >= 1)
            estoc = ev[0];
         bool veto = (estoc != EMPTY_VALUE &&
                      ((gatLado > 0 && estoc >= InpEstocCompraMax) || (gatLado < 0 && estoc <= InpEstocVendaMin)));
         double distMax = InpDistanciaZonaBox * gatBox;
         bool perto = false;
         if(gatLado > 0 && idxDemanda >= 0)
            perto = MathAbs(precoAtual - zonas[idxDemanda].alto) <= distMax + Largura(zonas[idxDemanda]);
         if(gatLado < 0 && idxOferta >= 0)
            perto = MathAbs(precoAtual - zonas[idxOferta].baixo) <= distMax + Largura(zonas[idxOferta]);
         gatRef = close[nTij];
         gatStop = gatRef - gatLado * InpStopBoxes * gatBox;
         gatAlvo = gatRef + gatLado * InpStopBoxes * gatBox * InpAlvoRR;
         if(veto)
            gatStatus = "BLOQUEADO (estocastico " + DoubleToString(estoc, 0) + ")";
         else if(!perto)
            gatStatus = "LONGE DA ZONA";
         else
           {
            gatStatus = "CANDIDATA";
            gatCandidata = true;
            curto = gatNome + " CANDIDATA";
           }
        }
     }

   if(velaNova)
     {
      g_ultimaVelaDesenhada = time[rates_total - 1];
      ApagarDesenhos();
      datetime fim = time[rates_total - 1] + PeriodSeconds() * 24;

      if(InpMostrarHistorico)
        {
         int histOferta = 0, histDemanda = 0, rompOferta = 0, rompDemanda = 0;
         double rompBaixo[], rompAlto[];
         ArrayResize(rompBaixo, 0);
         ArrayResize(rompAlto, 0);
         for(int i = ArraySize(zonas) - 1; i >= 0; i--)
           {
            Zona zh = zonas[i];
            if(!zh.valida)
              {
               // Faixa rompida so entra se for forte, se sobrar vaga e se nao
               // cobrir zona valida nem outra faixa ja desenhada (evita a "parede").
               if(zh.toques < InpToquesZonaForte) continue;
               if(zh.oferta && rompOferta >= InpMaxZonasRompidas) continue;
               if(!zh.oferta && rompDemanda >= InpMaxZonasRompidas) continue;
               bool cobre = false;
               for(int j = 0; j < ArraySize(zonas) && !cobre; j++)
                  if(zonas[j].valida && zonas[j].baixo <= zh.alto && zonas[j].alto >= zh.baixo)
                     cobre = true;
               for(int j = 0; j < ArraySize(rompBaixo) && !cobre; j++)
                  if(rompBaixo[j] <= zh.alto && rompAlto[j] >= zh.baixo)
                     cobre = true;
               if(cobre) continue;
               int m = ArraySize(rompBaixo);
               ArrayResize(rompBaixo, m + 1);
               ArrayResize(rompAlto, m + 1);
               rompBaixo[m] = zh.baixo;
               rompAlto[m] = zh.alto;
               if(zh.oferta) rompOferta++; else rompDemanda++;
              }
            else
              {
               if(zh.oferta && histOferta >= InpMaxZonasHistorico) continue;
               if(!zh.oferta && histDemanda >= InpMaxZonasHistorico) continue;
               if(zh.oferta) histOferta++; else histDemanda++;
              }
            datetime fimHist = zh.valida ? fim :
                               (zh.rompida ? time[zh.fimIdx] : zh.ultima + PeriodSeconds() * 12);
            string nomeHist = g_prefixo + "HIST_" + IntegerToString(i);
            if(zh.valida)
              {
               DesenharRetangulo(nomeHist, zh.primeira, fimHist, zh.baixo, zh.alto,
                                 zh.oferta ? C'70,30,30' : C'25,60,40');
               ObjectSetInteger(0, nomeHist, OBJPROP_FILL, false);
               ObjectSetInteger(0, nomeHist, OBJPROP_STYLE, STYLE_DOT);
               ObjectSetInteger(0, nomeHist, OBJPROP_WIDTH, 1);
              }
            else // rompida/velha: so uma linha pontilhada no centro (ex-teto / ex-chao)
               DesenharLinha(nomeHist, zh.primeira, fimHist, (zh.baixo + zh.alto) * 0.5,
                             zh.oferta ? C'150,70,70' : C'60,140,90', STYLE_DOT);
            // rotulo: sempre nas zonas fortes (ex.: faixa lateral com muitas visitas)
            if(InpTextoHistorico || zh.toques >= InpToquesZonaForte)
              {
               string rotuloHist = (zh.valida ? "" : "ex-") + (zh.oferta ? "T " : "C ") +
                                   IntegerToString(zh.toques) + "t";
               DesenharTexto(nomeHist + "_TXT", zh.primeira, zh.alto, rotuloHist,
                             zh.oferta ? clrIndianRed : clrSeaGreen);
              }
           }
        }


      // Desenha ate InpMaxZonasPorLado de cada lado, as mais proximas.
      for(int lado = 0; lado < 2; lado++)
        {
         bool oferta = (lado == 0);
         int desenhadas = 0;
         bool usados[];
         ArrayResize(usados, ArraySize(zonas));
         ArrayInitialize(usados, false);
         while(desenhadas < InpMaxZonasPorLado)
           {
            int melhor = -1;
            double melhorDist = DBL_MAX;
            for(int i = 0; i < ArraySize(zonas); i++)
              {
               if(usados[i] || !zonas[i].valida || zonas[i].oferta != oferta)
                  continue;
               double centro = (zonas[i].baixo + zonas[i].alto) * 0.5;
               double d = MathAbs(centro - precoAtual);
               if(d < melhorDist)
                 {
                  melhorDist = d;
                  melhor = i;
                 }
              }
            if(melhor < 0)
               break;
            usados[melhor] = true;
            Zona z = zonas[melhor];
            string base = g_prefixo + (oferta ? "OFERTA_" : "DEMANDA_") + IntegerToString(desenhadas);
            color corZona = oferta ? InpCorOferta : InpCorDemanda;
            DesenharRetangulo(base, z.primeira, fim, z.baixo, z.alto,
                              InpModoPrecisao ? Escurecer(corZona, 0.45) : corZona);
            if(InpModoPrecisao)
               DesenharLinha(base + "_L", z.primeira, fim, (z.baixo + z.alto) * 0.5,
                             clrWhiteSmoke, STYLE_SOLID, 1);
            int idade = ultimaFechada - z.indiceUltimo;
            string rotulo = (oferta ? "T " : "C ") +
                            DoubleToString(z.baixo, _Digits) + "-" +
                            DoubleToString(z.alto, _Digits) +
                            " | " + IntegerToString(z.toques) + "t | " +
                            IntegerToString(idade) + "v";
            // rotulo no meio do grafico (45 velas atras): nao colide com os rotulos da escada
            // escalonado por lado/ordem para zonas proximas em preco nao empilharem texto
            int voltaVelas = 45 + 35 * desenhadas + (oferta ? 0 : 17);
            DesenharTexto(base + "_TXT", time[MathMax(0, rates_total - voltaVelas)], z.alto, rotulo, corZona);
            desenhadas++;
           }
        }

      if(temEscada)
        {
         datetime ini = time[MathMax(0, rates_total - 30)];
         // linhas por cima das faixas; rotulos na borda direita, onde o olho ja esta
         DesenharLinha(g_prefixo + "E1", ini, fim, entrada1, InpCorEntrada, STYLE_SOLID, 2);
         DesenharLinha(g_prefixo + "E2", ini, fim, entrada2, InpCorEntrada, STYLE_DASH);
         DesenharLinha(g_prefixo + "E3", ini, fim, entrada3, InpCorEntrada, STYLE_DOT);
         DesenharLinha(g_prefixo + "STOP", ini, fim, stop, InpCorStop, STYLE_SOLID, 2);
         DesenharLinha(g_prefixo + "META", ini, fim, meta, InpCorMeta, STYLE_SOLID, 2);
         datetime tr = time[rates_total - 1] + PeriodSeconds() * 3;
         DesenharTexto(g_prefixo + "E1_TXT", tr, entrada1,
                       "E1 " + DoubleToString(InpLote1, 2) + " @" + DoubleToString(entrada1, _Digits), InpCorEntrada);
         DesenharTexto(g_prefixo + "E2_TXT", tr, entrada2,
                       "E2 " + DoubleToString(InpLote2, 2) + " @" + DoubleToString(entrada2, _Digits), InpCorEntrada);
         DesenharTexto(g_prefixo + "E3_TXT", tr, entrada3,
                       "E3 " + DoubleToString(InpLote3, 2) + " @" + DoubleToString(entrada3, _Digits), InpCorEntrada);
         DesenharTexto(g_prefixo + "STOP_TXT", tr, stop,
                       "STOP @" + DoubleToString(stop, _Digits), InpCorStop);
         DesenharTexto(g_prefixo + "META_TXT", tr, meta,
                       "META @" + DoubleToString(meta, _Digits), InpCorMeta);
        }
      if(gatCandidata)
        {
         string nomeSeta = g_prefixo + "GAT";
         ObjectCreate(0, nomeSeta, gatLado > 0 ? OBJ_ARROW_BUY : OBJ_ARROW_SELL, 0, time[nTij],
                      gatLado > 0 ? low[nTij] : high[nTij]);
         ObjectSetInteger(0, nomeSeta, OBJPROP_COLOR, gatLado > 0 ? clrLimeGreen : clrTomato);
         ObjectSetInteger(0, nomeSeta, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, nomeSeta, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nomeSeta, OBJPROP_HIDDEN, true);
        }
      if(InpMostrarDiaAnterior)
        {
         datetime inicioDia = iTime(_Symbol, PERIOD_D1, 0);
         datetime trDia = time[rates_total - 1] + PeriodSeconds() * 8;
         double pd[4];
         string nd[4] = {"MAX D-1", "MIN D-1", "FECH D-1", "AJUSTE"};
         pd[0] = iHigh(_Symbol, PERIOD_D1, 1);
         pd[1] = iLow(_Symbol, PERIOD_D1, 1);
         pd[2] = iClose(_Symbol, PERIOD_D1, 1);
         pd[3] = SymbolInfoDouble(_Symbol, SYMBOL_SESSION_PRICE_SETTLEMENT);
         for(int k = 0; k < 4; k++)
           {
            if(pd[k] <= 0.0 || inicioDia <= 0)
               continue;
            DesenharLinha(g_prefixo + "DIA" + IntegerToString(k), inicioDia, fim, pd[k], clrSilver, STYLE_DASHDOT);
            DesenharTexto(g_prefixo + "DIA" + IntegerToString(k) + "_TXT", trDia, pd[k],
                          nd[k] + " " + DoubleToString(pd[k], _Digits), clrSilver);
           }
        }
      ChartRedraw(0);
     }

   // Alerta opcional, uma vez por vela, ao entrar na zona da escada.
   if(InpAlertas && temEscada && idxEscada >= 0 &&
      g_ultimoAlertaVela != time[rates_total - 1])
     {
      Zona z = zonas[idxEscada];
      if(precoAtual >= z.baixo && precoAtual <= z.alto)
        {
         g_ultimoAlertaVela = time[rates_total - 1];
         Alert("ZonasEscadaV3: preco entrou na zona de ", escadaVenda ? "venda" : "compra",
               " em ", _Symbol, ". Confira direcao, risco e meta antes de qualquer clique.");
        }
     }

   if(InpMostrarPainel)
     {
      string dirTexto = (direcao > 0 ? "ALTA" : direcao < 0 ? "QUEDA" : "LATERAL");
      color corDir = (direcao > 0 ? clrLimeGreen : direcao < 0 ? clrTomato : clrSilver);
      g_pN = 0;
      g_pResumo = "Zonas Escada | " + dirTexto + " | " + curto;
      g_pCorResumo = (estadoOperacional == 1 ? clrGold : corDir);
      PainelLinha("Dir " + StringSubstr(EnumToString(InpTempoDirecao), 7) + " EMA " +
                  IntegerToString(InpEMARapida) + "/" + IntegerToString(InpEMALenta) + ": " + dirTexto, corDir);
      PainelLinha("Preco " + DoubleToString(precoAtual, _Digits) + " | ATR " + DoubleToString(atr, _Digits));
      PainelLinha(idxOferta >= 0 ? "Teto  " + DoubleToString(zonas[idxOferta].baixo, _Digits) + "-" +
                  DoubleToString(zonas[idxOferta].alto, _Digits) + " (" + IntegerToString(zonas[idxOferta].toques) + "t)"
                  : "Teto: nenhum valido", InpCorOferta);
      PainelLinha(idxDemanda >= 0 ? "Chao  " + DoubleToString(zonas[idxDemanda].baixo, _Digits) + "-" +
                  DoubleToString(zonas[idxDemanda].alto, _Digits) + " (" + IntegerToString(zonas[idxDemanda].toques) + "t)"
                  : "Chao: nenhum valido", InpCorDemanda);
      if(idxOfertaAny >= 0 && idxOfertaAny != idxOferta)
         PainelLinha("  perto (fraca): Teto " + DoubleToString(zonas[idxOfertaAny].baixo, _Digits) + "-" +
                     DoubleToString(zonas[idxOfertaAny].alto, _Digits) + " (" +
                     IntegerToString(zonas[idxOfertaAny].toques) + "t)", clrDimGray);
      if(idxDemandaAny >= 0 && idxDemandaAny != idxDemanda)
         PainelLinha("  perto (fraca): Chao " + DoubleToString(zonas[idxDemandaAny].baixo, _Digits) + "-" +
                     DoubleToString(zonas[idxDemandaAny].alto, _Digits) + " (" +
                     IntegerToString(zonas[idxDemandaAny].toques) + "t)", clrDimGray);
      if(InpGatilhoRenko)
        {
         if(!graficoRenko)
            PainelLinha("ATENCAO: grafico nao e Renko (simbolo do RenkoGerador).", clrOrange);
         if(gatNome != "")
           {
            PainelLinha("Gatilho: " + gatNome + " | " + gatStatus,
                        gatCandidata ? clrGold : clrSilver);
            PainelLinha("  ref " + DoubleToString(gatRef, _Digits) + " | stop " + DoubleToString(gatStop, _Digits) +
                        " | alvo " + DoubleToString(gatAlvo, _Digits) + " (box " + DoubleToString(gatBox, _Digits) + ")");
           }
         else
            PainelLinha("Gatilho Renko: nenhum no ultimo tijolo", clrDimGray);
         PainelLinha("Backtest do pacote: box 1-2 reprovou; box 5 sem prova.", clrDimGray);
        }
      double saldoConta = AccountInfoDouble(ACCOUNT_EQUITY);
      if(saldoConta <= 0.0)
         saldoConta = AccountInfoDouble(ACCOUNT_BALANCE);
      double riscoPrincipal = saldoConta * InpRiscoPrincipalPct / 100.0;
      double riscoRepique = saldoConta * InpRiscoRepiquePct / 100.0;
      if(temEscada)
        {
         PainelLinha("Escada " + (escadaVenda ? "VENDA" : "COMPRA") + " | zona " + QualidadeTexto(qualidadeEscada), InpCorEntrada);
         PainelLinha("E1 " + DoubleToString(InpLote1, 2) + "@" + DoubleToString(entrada1, _Digits) +
                     "  E2 " + DoubleToString(InpLote2, 2) + "@" + DoubleToString(entrada2, _Digits) +
                     "  E3 " + DoubleToString(InpLote3, 2) + "@" + DoubleToString(entrada3, _Digits));
         PainelLinha("Stop " + DoubleToString(stop, _Digits) + " | Meta " + DoubleToString(meta, _Digits) +
                     (metaLimitada ? " (limitada)" : "") + " | PM " + DoubleToString(precoMedio, _Digits));
         PainelLinha("R:R so E1 " + DoubleToString(rr1, 2) + " | se as 3 abrirem " +
                     DoubleToString(risco > 0.0 ? ganho / risco : 0.0, 2) +
                     " | risco " + DoubleToString(risco, 2), rr1 < InpRRMinimo ? clrOrange : clrSilver);
         if(stopEmZona)
            PainelLinha("ALERTA: stop dentro de outra zona valida.", clrOrange);
        }
      else
         PainelLinha(zonaFraca ? "Escada: zona fraca (" + IntegerToString(zonas[idxEscada].toques) + "t, minimo " +
                     IntegerToString(InpToquesMinEscada) + ")" : "Escada: sem permissao (lateral ou sem zona)");
      PainelLinha("Risco max: princ. " + DoubleToString(riscoPrincipal, 2) +
                  " | repique " + DoubleToString(riscoRepique, 2));
      if(temEscada && risco > riscoPrincipal)
         PainelLinha("ALERTA: risco acima da trava. Reduza o lote.", clrRed);
      PainelLinha("T=teto C=chao t=visitas v=velas ex-=rompida", clrDimGray);
      PainelLinha("Atraso de " + IntegerToString(InpVelasConfirmacao) + " velas. So demo ate validar.", clrDimGray);
      DesenharPainel();
     }

   return rates_total;
  }
//+------------------------------------------------------------------+
