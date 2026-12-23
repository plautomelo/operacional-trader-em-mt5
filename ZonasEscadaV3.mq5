//+------------------------------------------------------------------+
//| ZonasEscadaV3.mq5                                                  |
//| Indicador proprio do Plauto - zonas + linha de virada + escada         |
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
//|  1 linha de virada (historico, velas fechadas; SUAVIZADA se      |
//|    InpViradaSuavizacao > 1)                                      |
//|  2 cor da linha (0 verde/alta, 1 vermelha/queda)                 |
//|  3 zona de oferta: borda inferior                                |
//|  4 zona de oferta: borda superior                                |
//|  5 zona de demanda: borda inferior                               |
//|  6 zona de demanda: borda superior                               |
//|  7 entrada 1 sugerida                                            |
//|  8 entrada 2 sugerida                                            |
//|  9 entrada 3 sugerida                                            |
//| 10 stop sugerido                                                 |
//| 11 meta sugerida                                                 |
//| 12 estado da virada (-1 queda, 0 sem leitura, +1 alta)           |
//| 13 evento de virada (+1 virou alta, -1 virou queda, 0 nada)      |
//| 14 estado operacional (0 aguardando, 1 na zona, 2 virada ok,    |
//|    3 lugar errado, 4 invalidado/sem permissao)                   |
//| 15 qualidade da zona da escada (0 fraca, 1 media, 2 forte)       |
//| Atencao: os buffers guardam a sugestao atual, nao um historico   |
//| ponto a ponto do passado. Nao usar como backtest do indicador.   |
//+------------------------------------------------------------------+
#property copyright "Su + Plauto"
#property version   "3.01"
#property indicator_chart_window
#property indicator_buffers 16
#property indicator_plots   2
#property indicator_type1   DRAW_NONE
#property indicator_label1  "ZonasEscada direcao"
#property indicator_type2   DRAW_COLOR_LINE
#property indicator_color2  clrLimeGreen,clrIndianRed
#property indicator_width2  2
#property indicator_label2  "Linha de virada"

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

input group "Linha de virada"
input int    InpViradaPeriodo      = 5;        // Velas da media de topos/fundos da virada
input double InpViradaFolgaATR     = 1.50;     // Multiplicador ATR da linha de virada
input int    InpViradaSuavizacao   = 8;        // Suavizacao da linha em velas (1 = sem suavizar)
input bool   InpMostrarVirada      = true;     // Mostrar linha de virada
input bool   InpMostrarHistorico   = true;     // Mostrar zonas e setas do passado
input int    InpMaxZonasHistorico  = 12;       // Maximo de zonas historicas por lado

input group "Conhecimento do robo"
input double InpRiscoPrincipalPct = 0.50;    // Risco escada principal (% da conta)
input double InpRiscoRepiquePct   = 0.25;    // Risco repique contra tendencia (%)
input int    InpToquesZonaForte   = 3;       // Toques para zona forte
input int    InpIdadeZonaFraca    = 200;     // Idade em velas para zona fraca

input group "Tela e alertas"
input bool   InpMostrarPainel      = true;     // Mostrar painel em portugues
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
double BufViradaLinha[];
double BufViradaCor[];
double BufViradaEstado[];
double BufViradaEvento[];
double BufEstadoOperacional[];
double BufQualidadeZona[];
int    g_viradaEstado = 0;       // +1 alta/verde, -1 queda/vermelha
double g_viradaLinha = EMPTY_VALUE;
int    g_viradaEvento = 0;       // evento da ultima vela fechada

int    g_handleATR = INVALID_HANDLE;
int    g_handleEMARapida = INVALID_HANDLE;
int    g_handleEMALenta = INVALID_HANDLE;
datetime g_ultimaVelaDesenhada = 0;
datetime g_ultimoAlertaVela = 0;
string g_prefixo = "ZE_";

struct Zona
  {
   bool     oferta;       // true = teto/oferta; false = chao/demanda
   double   baixo;
   double   alto;
   int      toques;       // swings agrupados nesta zona
   datetime primeira;
   datetime ultima;
   int      indiceUltimo; // indice cronologico do ultimo swing
   bool     valida;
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
                   double preco, color cor, ENUM_LINE_STYLE estilo)
  {
   if(ObjectFind(0, nome) < 0)
      ObjectCreate(0, nome, OBJ_TREND, 0, t1, preco, t2, preco);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 0, preco);
   ObjectSetInteger(0, nome, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, nome, OBJPROP_PRICE, 1, preco);
   ObjectSetInteger(0, nome, OBJPROP_COLOR, cor);
   ObjectSetInteger(0, nome, OBJPROP_STYLE, estilo);
   ObjectSetInteger(0, nome, OBJPROP_WIDTH, 1);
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
      (InpLote1 + InpLote2 + InpLote3) <= 0.0 ||
      InpViradaPeriodo < 2 || InpViradaFolgaATR < 0.0 ||
      InpViradaSuavizacao < 1)
     {
      Print("ZonasEscadaV3: parametros invalidos. Confira confirmacao, historico, EMAs, lotes e suavizacao.");
      return INIT_PARAMETERS_INCORRECT;
     }

   // Ordem importante: o plot da linha colorida usa os buffers 1 e 2.
   SetIndexBuffer(0, BufDirecao, INDICATOR_DATA);
   SetIndexBuffer(1, BufViradaLinha, INDICATOR_DATA);
   SetIndexBuffer(2, BufViradaCor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(3, BufOfertaBaixo, INDICATOR_DATA);
   SetIndexBuffer(4, BufOfertaAlto, INDICATOR_DATA);
   SetIndexBuffer(5, BufDemandaBaixo, INDICATOR_DATA);
   SetIndexBuffer(6, BufDemandaAlto, INDICATOR_DATA);
   SetIndexBuffer(7, BufEntrada1, INDICATOR_DATA);
   SetIndexBuffer(8, BufEntrada2, INDICATOR_DATA);
   SetIndexBuffer(9, BufEntrada3, INDICATOR_DATA);
   SetIndexBuffer(10, BufStop, INDICATOR_DATA);
   SetIndexBuffer(11, BufMeta, INDICATOR_DATA);
   SetIndexBuffer(12, BufViradaEstado, INDICATOR_DATA);
   SetIndexBuffer(13, BufViradaEvento, INDICATOR_DATA);
   SetIndexBuffer(14, BufEstadoOperacional, INDICATOR_DATA);
   SetIndexBuffer(15, BufQualidadeZona, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, InpMostrarVirada ? DRAW_COLOR_LINE : DRAW_NONE);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   IndicatorSetString(INDICATOR_SHORTNAME, "ZonasEscadaV3");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   g_handleATR = iATR(_Symbol, PERIOD_CURRENT, InpPeriodoATR);
   g_handleEMARapida = iMA(_Symbol, InpTempoDirecao, InpEMARapida, 0, MODE_EMA, PRICE_CLOSE);
   g_handleEMALenta = iMA(_Symbol, InpTempoDirecao, InpEMALenta, 0, MODE_EMA, PRICE_CLOSE);
   if(g_handleATR == INVALID_HANDLE || g_handleEMARapida == INVALID_HANDLE ||
      g_handleEMALenta == INVALID_HANDLE)
     {
      Print("ZonasEscadaV3: nao consegui criar ATR/EMA. Codigo ", GetLastError());
      return INIT_FAILED;
     }
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   ApagarDesenhos();
   Comment("");
   if(g_handleATR != INVALID_HANDLE)
      IndicatorRelease(g_handleATR);
   if(g_handleEMARapida != INVALID_HANDLE)
      IndicatorRelease(g_handleEMARapida);
   if(g_handleEMALenta != INVALID_HANDLE)
      IndicatorRelease(g_handleEMALenta);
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
   zonas[n].valida = true;
  }

//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Linha de virada propria, somente velas fechadas                  |
//| Conceito aberto inspirado na leitura visual do Plauto:           |
//| - bandas pelo meio da vela mais/menos multiplicador de ATR;      |
//| - banda final so anda a favor, sem saltos descompassados;        |
//| - vira alta quando a vela fecha acima da banda superior anterior;|
//| - vira queda quando fecha abaixo da banda inferior anterior.     |
//| A linha so anda a favor depois da virada. Evento so em vela      |
//| fechada; a vela em formacao nao confirma virada.                 |
//| Suavizacao (InpViradaSuavizacao > 1): so o DESENHO e arredondado |
//| por uma EMA que reinicia a cada virada; a decisao de virar usa   |
//| sempre a banda crua.                                             |
//+------------------------------------------------------------------+
void CalcularVirada(const int rates_total,
                    const double &high[],
                    const double &low[],
                    const double &close[],
                    double atrAtual)
  {
   ArrayInitialize(BufViradaLinha, EMPTY_VALUE);
   ArrayInitialize(BufViradaCor, 0.0);
   ArrayInitialize(BufViradaEstado, EMPTY_VALUE);
   ArrayInitialize(BufViradaEvento, 0.0);
   g_viradaEstado = 0;
   g_viradaLinha = EMPTY_VALUE;
   g_viradaEvento = 0;

   int ultimaFechada = rates_total - 2;
   int inicio = MathMax(InpPeriodoATR + 2, InpViradaPeriodo + 2);
   if(ultimaFechada < inicio || atrAtual <= 0.0)
      return;

   double atrHistorico[];
   int copiados = CopyBuffer(g_handleATR, 0, 0, rates_total, atrHistorico);
   bool temAtrHistorico = (copiados >= rates_total - 1);

   int estado = 0;
   double bandaSuperiorFinal = EMPTY_VALUE;
   double bandaInferiorFinal = EMPTY_VALUE;

   for(int i = inicio; i <= ultimaFechada; i++)
     {
      double atr = atrAtual;
      if(temAtrHistorico && atrHistorico[i] > 0.0 && atrHistorico[i] != EMPTY_VALUE)
         atr = atrHistorico[i];
      double meio = (high[i] + low[i]) * 0.5;
      double bandaSuperiorBasica = meio + InpViradaFolgaATR * atr;
      double bandaInferiorBasica = meio - InpViradaFolgaATR * atr;

      if(bandaSuperiorFinal == EMPTY_VALUE || bandaInferiorFinal == EMPTY_VALUE)
        {
         bandaSuperiorFinal = bandaSuperiorBasica;
         bandaInferiorFinal = bandaInferiorBasica;
         estado = (close[i] >= meio ? 1 : -1);
        }
      else
        {
         double superiorAnterior = bandaSuperiorFinal;
         double inferiorAnterior = bandaInferiorFinal;
         if(bandaSuperiorBasica < superiorAnterior || close[i - 1] > superiorAnterior)
            bandaSuperiorFinal = bandaSuperiorBasica;
         else
            bandaSuperiorFinal = superiorAnterior;
         if(bandaInferiorBasica > inferiorAnterior || close[i - 1] < inferiorAnterior)
            bandaInferiorFinal = bandaInferiorBasica;
         else
            bandaInferiorFinal = inferiorAnterior;

         int novoEstado = estado;
         if(close[i] > superiorAnterior)
            novoEstado = 1;
         else if(close[i] < inferiorAnterior)
            novoEstado = -1;
         int evento = 0;
         if(novoEstado != estado)
           {
            evento = novoEstado;
            estado = novoEstado;
           }
         double linha = (estado > 0 ? bandaInferiorFinal : bandaSuperiorFinal);
         BufViradaLinha[i] = linha;
         BufViradaCor[i] = (estado > 0 ? 0.0 : 1.0);
         BufViradaEstado[i] = estado;
         BufViradaEvento[i] = evento;
         if(i == ultimaFechada)
           {
            g_viradaEstado = estado;
            g_viradaLinha = linha;
            g_viradaEvento = evento;
           }
         continue;
        }

      double linhaInicial = (estado > 0 ? bandaInferiorFinal : bandaSuperiorFinal);
      BufViradaLinha[i] = linhaInicial;
      BufViradaCor[i] = (estado > 0 ? 0.0 : 1.0);
      BufViradaEstado[i] = estado;
      BufViradaEvento[i] = 0;
      if(i == ultimaFechada)
        {
         g_viradaEstado = estado;
         g_viradaLinha = linhaInicial;
         g_viradaEvento = 0;
        }
     }

   // Arredonda a linha: EMA dentro de cada tendencia, reiniciando a cada virada.
   // A decisao de virar continua usando a banda crua; so o desenho muda.
   if(InpViradaSuavizacao > 1)
     {
      double k = 2.0 / (InpViradaSuavizacao + 1.0), s = EMPTY_VALUE;
      for(int i = inicio; i <= ultimaFechada; i++)
        {
         if(BufViradaLinha[i] == EMPTY_VALUE)
            continue;
         s = (s == EMPTY_VALUE || BufViradaEvento[i] != 0.0)
             ? BufViradaLinha[i] : s + k * (BufViradaLinha[i] - s);
         BufViradaLinha[i] = s;
        }
      g_viradaLinha = BufViradaLinha[ultimaFechada];
     }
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
   CalcularVirada(rates_total, high, low, close, atr);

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

   // Validade: idade, largura e fechamento alem da zona depois da confirmacao.
   for(int i = 0; i < ArraySize(zonas); i++)
     {
      zonas[i].valida = true;
      if(ultimaFechada - zonas[i].indiceUltimo > InpIdadeMaximaVelas)
         zonas[i].valida = false;
      if(Largura(zonas[i]) > atr * InpLarguraMaximaATR)
         zonas[i].valida = false;
      int confirmadoEm = zonas[i].indiceUltimo + InpVelasConfirmacao;
      for(int j = MathMax(confirmadoEm, 0); j <= ultimaFechada && zonas[i].valida; j++)
        {
         if(zonas[i].oferta && close[j] > zonas[i].alto)
            zonas[i].valida = false;
         if(!zonas[i].oferta && close[j] < zonas[i].baixo)
            zonas[i].valida = false;
        }
     }

   // Zona de oferta mais proxima acima (ou contendo) o preco; demanda abaixo.
   int idxOferta = -1, idxDemanda = -1;
   double distOferta = DBL_MAX, distDemanda = DBL_MAX;
   for(int i = 0; i < ArraySize(zonas); i++)
     {
      if(!zonas[i].valida)
         continue;
      if(zonas[i].oferta && zonas[i].alto >= precoAtual)
        {
         double d = MathMax(0.0, zonas[i].baixo - precoAtual);
         if(d < distOferta)
           {
            distOferta = d;
            idxOferta = i;
           }
        }
      if(!zonas[i].oferta && zonas[i].baixo <= precoAtual)
        {
         double d = MathMax(0.0, precoAtual - zonas[i].alto);
         if(d < distDemanda)
           {
            distDemanda = d;
            idxDemanda = i;
           }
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

   if(temEscada && idxEscada >= 0)
     {
      Zona z = zonas[idxEscada];
      double w = Largura(z);
      if(escadaVenda)
        {
         entrada1 = z.baixo;
         entrada2 = z.alto;
         entrada3 = z.alto + w * InpExtensaoEntrada3;
         stop = entrada3 + w * InpFolgaStopLarguras;
         meta = entrada1 - w * InpMetaLarguras;
        }
      else
        {
         entrada1 = z.alto;
         entrada2 = z.baixo;
         entrada3 = z.baixo - w * InpExtensaoEntrada3;
         stop = entrada3 - w * InpFolgaStopLarguras;
         meta = entrada1 + w * InpMetaLarguras;
        }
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


   // Estado operacional do conhecimento Plauto + Su:
   // zona diz onde olhar, virada diz quando entrar, risco manda no tamanho.
   int estadoOperacional = 0;
   int qualidadeEscada = 0;
   string veredito = "AGUARDANDO ZONA";
   bool precoNoTeto = (idxOferta >= 0 && PrecoDentro(precoAtual, zonas[idxOferta].baixo, zonas[idxOferta].alto));
   bool precoNoChao = (idxDemanda >= 0 && PrecoDentro(precoAtual, zonas[idxDemanda].baixo, zonas[idxDemanda].alto));
   if(idxEscada >= 0)
      qualidadeEscada = QualidadeZona(zonas[idxEscada], ultimaFechada);
   if(precoNoTeto || precoNoChao)
     {
      estadoOperacional = 1;
      veredito = "DENTRO DA ZONA - aguardando virada";
     }
   if(temEscada && idxEscada >= 0)
     {
      bool naZonaEscada = escadaVenda ? precoNoTeto : precoNoChao;
      bool viradaFavor = escadaVenda ? (g_viradaEstado < 0) : (g_viradaEstado > 0);
      if(naZonaEscada && viradaFavor)
        {
         estadoOperacional = 2;
         veredito = escadaVenda ? "VIRADA VERMELHA NO TETO - primeira camada permitida"
                                : "VIRADA VERDE NO CHAO - primeira camada permitida";
        }
      else if(naZonaEscada && !viradaFavor && g_viradaEstado != 0)
        {
         estadoOperacional = 1;
         veredito = "NA ZONA, SEM VIRADA A FAVOR - nao entrar ainda";
        }
     }
   // Lugar errado: virada verde dentro do teto ou vermelha dentro do chao.
   if((precoNoTeto && g_viradaEstado > 0) || (precoNoChao && g_viradaEstado < 0))
     {
      estadoOperacional = 3;
      veredito = "LUGAR ERRADO - virada contra a zona, nao resgatar";
     }
   if(!temEscada && estadoOperacional == 0)
     {
      estadoOperacional = 4;
      veredito = "SEM PERMISSAO AUTOMATICA - direcao lateral ou sem zona";
     }
   BufEstadoOperacional[barra] = estadoOperacional;
   BufQualidadeZona[barra] = qualidadeEscada;

   if(velaNova)
     {
      g_ultimaVelaDesenhada = time[rates_total - 1];
      ApagarDesenhos();
      datetime fim = time[rates_total - 1] + PeriodSeconds() * 24;

      if(InpMostrarHistorico)
        {
         int histOferta = 0, histDemanda = 0;
         for(int i = ArraySize(zonas) - 1; i >= 0; i--)
           {
            Zona zh = zonas[i];
            if(zh.oferta && histOferta >= InpMaxZonasHistorico) continue;
            if(!zh.oferta && histDemanda >= InpMaxZonasHistorico) continue;
            if(zh.oferta) histOferta++; else histDemanda++;
            datetime fimHist = zh.valida ? fim : zh.ultima + PeriodSeconds() * 12;
            string nomeHist = g_prefixo + "HIST_" + IntegerToString(i);
            DesenharRetangulo(nomeHist, zh.primeira, fimHist, zh.baixo, zh.alto,
                              zh.oferta ? clrMaroon : clrDarkGreen);
            ObjectSetInteger(0, nomeHist, OBJPROP_FILL, false);
            ObjectSetInteger(0, nomeHist, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(0, nomeHist, OBJPROP_WIDTH, 1);
            string rotuloHist = (zh.oferta ? "hist teto " : "hist chao ") +
                                IntegerToString(zh.toques) + " toque(s)" +
                                (zh.valida ? " valida" : " rompida/velha");
            DesenharTexto(nomeHist + "_TXT", zh.primeira, zh.alto, rotuloHist,
                          zh.oferta ? clrIndianRed : clrSeaGreen);
           }
         for(int i = MathMax(0, rates_total - InpHistoricoVelas); i < rates_total - 1; i++)
           {
            if(BufViradaEvento[i] == 0.0 || BufViradaEvento[i] == EMPTY_VALUE)
               continue;
            bool alta = BufViradaEvento[i] > 0;
            string nomeSeta = g_prefixo + "SETA_" + IntegerToString(i);
            if(ObjectFind(0, nomeSeta) < 0)
               ObjectCreate(0, nomeSeta, alta ? OBJ_ARROW_UP : OBJ_ARROW_DOWN, 0,
                            time[i], alta ? low[i] - atr * 0.25 : high[i] + atr * 0.25);
            ObjectSetInteger(0, nomeSeta, OBJPROP_COLOR, alta ? clrLimeGreen : clrIndianRed);
            ObjectSetInteger(0, nomeSeta, OBJPROP_WIDTH, 2);
            ObjectSetInteger(0, nomeSeta, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, nomeSeta, OBJPROP_HIDDEN, true);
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
            DesenharRetangulo(base, z.primeira, fim, z.baixo, z.alto,
                              oferta ? InpCorOferta : InpCorDemanda);
            int idade = ultimaFechada - z.indiceUltimo;
            string rotulo = (oferta ? "TETO " : "CHAO ") +
                            DoubleToString(z.baixo, _Digits) + "-" +
                            DoubleToString(z.alto, _Digits) +
                            " | toques " + IntegerToString(z.toques) +
                            " | idade " + IntegerToString(idade);
            DesenharTexto(base + "_TXT", time[rates_total - 1], z.alto, rotulo,
                          oferta ? InpCorOferta : InpCorDemanda);
            desenhadas++;
           }
        }

      if(temEscada)
        {
         datetime ini = time[MathMax(0, rates_total - 30)];
         DesenharLinha(g_prefixo + "E1", ini, fim, entrada1, InpCorEntrada, STYLE_SOLID);
         DesenharLinha(g_prefixo + "E2", ini, fim, entrada2, InpCorEntrada, STYLE_DASH);
         DesenharLinha(g_prefixo + "E3", ini, fim, entrada3, InpCorEntrada, STYLE_DOT);
         DesenharLinha(g_prefixo + "STOP", ini, fim, stop, InpCorStop, STYLE_SOLID);
         DesenharLinha(g_prefixo + "META", ini, fim, meta, InpCorMeta, STYLE_SOLID);
         DesenharTexto(g_prefixo + "E1_TXT", ini, entrada1,
                       "E1 " + DoubleToString(InpLote1, 2) + " " + DoubleToString(entrada1, _Digits), InpCorEntrada);
         DesenharTexto(g_prefixo + "E2_TXT", ini, entrada2,
                       "E2 " + DoubleToString(InpLote2, 2) + " " + DoubleToString(entrada2, _Digits), InpCorEntrada);
         DesenharTexto(g_prefixo + "E3_TXT", ini, entrada3,
                       "E3 " + DoubleToString(InpLote3, 2) + " " + DoubleToString(entrada3, _Digits), InpCorEntrada);
         DesenharTexto(g_prefixo + "STOP_TXT", ini, stop,
                       "STOP " + DoubleToString(stop, _Digits), InpCorStop);
         DesenharTexto(g_prefixo + "META_TXT", ini, meta,
                       "META " + DoubleToString(meta, _Digits), InpCorMeta);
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
      string dirTexto = (direcao > 0 ? "ALTA" : direcao < 0 ? "QUEDA" : "LATERAL / sem leitura");
      string painel = "ZonasEscada - mapa, nao e ordem\n";
      painel += "Direcao maior (" + EnumToString(InpTempoDirecao) + " EMA " +
                IntegerToString(InpEMARapida) + "/" + IntegerToString(InpEMALenta) + "): " + dirTexto + "\n";
      painel += "Preco: " + DoubleToString(precoAtual, _Digits) +
                " | ATR: " + DoubleToString(atr, _Digits) + "\n";
      if(idxOferta >= 0)
         painel += "Teto perto: " + DoubleToString(zonas[idxOferta].baixo, _Digits) + "-" +
                   DoubleToString(zonas[idxOferta].alto, _Digits) +
                   " (toques " + IntegerToString(zonas[idxOferta].toques) + ")\n";
      else
         painel += "Teto perto: nenhum valido\n";
      if(idxDemanda >= 0)
         painel += "Chao perto: " + DoubleToString(zonas[idxDemanda].baixo, _Digits) + "-" +
                   DoubleToString(zonas[idxDemanda].alto, _Digits) +
                   " (toques " + IntegerToString(zonas[idxDemanda].toques) + ")\n";
      else
         painel += "Chao perto: nenhum valido\n";
      if(temEscada)
        {
         painel += "Escada sugerida: " + (escadaVenda ? "VENDA" : "COMPRA") + "\n";
         painel += "E1 " + DoubleToString(InpLote1, 2) + " em " + DoubleToString(entrada1, _Digits) +
                   " | E2 " + DoubleToString(InpLote2, 2) + " em " + DoubleToString(entrada2, _Digits) +
                   " | E3 " + DoubleToString(InpLote3, 2) + " em " + DoubleToString(entrada3, _Digits) + "\n";
         painel += "Stop " + DoubleToString(stop, _Digits) +
                   " | Meta " + DoubleToString(meta, _Digits) +
                   " | Preco medio " + DoubleToString(precoMedio, _Digits) + "\n";
         painel += "Se TODAS abrirem: risco aprox. " + DoubleToString(risco, 2) +
                   " | ganho na meta aprox. " + DoubleToString(ganho, 2) + "\n";
        }
      else
         painel += "Escada: sem permissao automatica agora (direcao lateral ou sem zona).\n";
      string viradaTexto = (g_viradaEstado > 0 ? "VERDE / ALTA" :
                            g_viradaEstado < 0 ? "VERMELHA / QUEDA" : "sem leitura");
      painel += "Linha de virada (vela fechada): " + viradaTexto;
      if(g_viradaLinha != EMPTY_VALUE)
         painel += " em " + DoubleToString(g_viradaLinha, _Digits);
      if(g_viradaEvento > 0)
         painel += " | VIROU ALTA na ultima vela fechada";
      else if(g_viradaEvento < 0)
         painel += " | VIROU QUEDA na ultima vela fechada";
      painel += "\n";

      double saldoConta = AccountInfoDouble(ACCOUNT_EQUITY);
      if(saldoConta <= 0.0)
         saldoConta = AccountInfoDouble(ACCOUNT_BALANCE);
      double riscoPrincipal = saldoConta * InpRiscoPrincipalPct / 100.0;
      double riscoRepique = saldoConta * InpRiscoRepiquePct / 100.0;
      painel += "Veredito: " + veredito + "\n";
      painel += "Qualidade zona escada: " + QualidadeTexto(qualidadeEscada) +
                " | Risco max principal " + DoubleToString(riscoPrincipal, 2) +
                " | repique " + DoubleToString(riscoRepique, 2) + "\n";
      if(temEscada && risco > riscoPrincipal)
         painel += "ALERTA: risco da escada sugerida acima da trava principal. Reduzir lote ou nao entrar.\n";
      if(estadoOperacional == 3)
         painel += "ALERTA: nao adicionar para resgatar entrada no lugar errado.\n";
      painel += "Zona confirmada com atraso de " + IntegerToString(InpVelasConfirmacao) +
                " velas. Confira antes de clicar. Somente demo ate validar.";
      Comment(painel);
     }

   return rates_total;
  }
//+------------------------------------------------------------------+
