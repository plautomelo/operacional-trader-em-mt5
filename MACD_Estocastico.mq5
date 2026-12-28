//+------------------------------------------------------------------+
//| MACD_Estocastico.mq5                                               |
//| MACD com dois niveis adaptativos (estilo estocastico)             |
//|                                                                  |
//| Ideia (do operacional do Humberto Brasil, video A Arte do Trade):|
//| usar o MACD como se fosse um estocastico, com uma linha de       |
//| "resistencia" e outra de "suporte" desenhadas nele. Quando o     |
//| MACD estica alem de uma linha e volta, e alerta de esgotamento.  |
//| NAO e gatilho de entrada, e so alerta.                           |
//|                                                                  |
//| Como os niveis sao calculados (interpretacao NOSSA, o video nao  |
//| diz os valores dele):                                            |
//| - nivel superior = percentil InpPercSup do MACD nas ultimas      |
//|   InpJanela barras ANTERIORES (nao usa a barra atual);           |
//| - nivel inferior = percentil InpPercInf da mesma janela.         |
//| Os niveis acompanham o ativo e o tamanho do tijolo/vela.         |
//|                                                                  |
//| Alerta de esgotamento (somente em barra fechada):                |
//| - VENDA (-1): MACD estava acima do nivel superior e voltou para  |
//|   dentro dele;                                                   |
//| - COMPRA (+1): MACD estava abaixo do nivel inferior e voltou.    |
//|                                                                  |
//| O que NAO faz: nao detecta divergencia, nao coloca ordem, nao    |
//| usa DLL nem internet. Funciona em qualquer grafico, inclusive    |
//| Renko em simbolo customizado (as barras sao os tijolos).         |
//|                                                                  |
//| Buffers para um EA ler com iCustom:                              |
//|  0 histograma (MACD - sinal)    1 cor do histograma              |
//|  2 MACD                         3 linha de sinal                 |
//|  4 nivel superior               5 nivel inferior                 |
//|  6 evento (+1 compra, -1 venda, 0 nada; barra fechada)           |
//+------------------------------------------------------------------+
#property copyright "Plauto"
#property version   "1.10"
#property indicator_separate_window
#property indicator_buffers 7
#property indicator_plots   6

#property indicator_label1  "Histograma"
#property indicator_type1   DRAW_COLOR_HISTOGRAM
#property indicator_color1  clrSeaGreen,clrIndianRed
#property indicator_width1  2

#property indicator_label2  "MACD"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrDodgerBlue
#property indicator_width2  1

#property indicator_label3  "Sinal"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrOrange
#property indicator_width3  1

#property indicator_label4  "Nivel superior"
#property indicator_type4   DRAW_LINE
#property indicator_color4  clrGold
#property indicator_style4  STYLE_DOT

#property indicator_label5  "Nivel inferior"
#property indicator_type5   DRAW_LINE
#property indicator_color5  clrGold
#property indicator_style5  STYLE_DOT

#property indicator_label6  "Evento"
#property indicator_type6   DRAW_NONE

input group "MACD"
input int                InpRapida   = 12;            // EMA rapida
input int                InpLenta    = 26;            // EMA lenta
input int                InpSinal    = 9;             // Media do sinal
input ENUM_APPLIED_PRICE InpPreco    = PRICE_CLOSE;   // Preco

input group "Niveis fixos (como no video: duas linhas horizontais)"
input bool   InpNiveisFixos = false;   // true = usa as duas linhas fixas abaixo
input double InpFixoSup     = 1.0;     // Linha superior (ouro M1: ajuste olhando o historico)
input double InpFixoInf     = -1.0;    // Linha inferior

input group "Niveis adaptativos"
input int    InpJanela     = 200;     // Barras anteriores usadas nos niveis
input double InpPercSup    = 85.0;    // Percentil do nivel superior (50-100)
input double InpPercInf    = 15.0;    // Percentil do nivel inferior (0-50)

input group "Alertas"
input bool   InpAlertas    = false;   // Alertar esgotamento (barra fechada)

double BufHist[];
double BufCor[];
double BufMacd[];
double BufSinal[];
double BufSup[];
double BufInf[];
double BufEvento[];

int      g_handle = INVALID_HANDLE;
int      g_primeiro = 0;            // primeira barra com nivel valido
datetime g_ultimoAlerta = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpRapida < 2 || InpLenta <= InpRapida || InpSinal < 1 ||
      InpJanela < 50 ||
      InpPercSup <= 50.0 || InpPercSup >= 100.0 ||
      InpPercInf <= 0.0  || InpPercInf >= 50.0)
     {
      Print("MACD_Estocastico: parametros invalidos. Confira periodos, janela (>=50) e percentis.");
      return INIT_PARAMETERS_INCORRECT;
     }

   SetIndexBuffer(0, BufHist,   INDICATOR_DATA);
   SetIndexBuffer(1, BufCor,    INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, BufMacd,   INDICATOR_DATA);
   SetIndexBuffer(3, BufSinal,  INDICATOR_DATA);
   SetIndexBuffer(4, BufSup,    INDICATOR_DATA);
   SetIndexBuffer(5, BufInf,    INDICATOR_DATA);
   SetIndexBuffer(6, BufEvento, INDICATOR_DATA);

   g_primeiro = InpLenta + InpSinal + InpJanela;
   for(int p = 0; p < 6; p++)
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(3, PLOT_DRAW_BEGIN, g_primeiro);
   PlotIndexSetInteger(4, PLOT_DRAW_BEGIN, g_primeiro);

   IndicatorSetString(INDICATOR_SHORTNAME, "MACD Estocastico(" +
                      IntegerToString(InpRapida) + "," + IntegerToString(InpLenta) + "," +
                      IntegerToString(InpSinal) + " | " + DoubleToString(InpPercSup, 0) + "/" +
                      DoubleToString(InpPercInf, 0) + " em " + IntegerToString(InpJanela) + ")");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits + 1);

   g_handle = iMACD(_Symbol, PERIOD_CURRENT, InpRapida, InpLenta, InpSinal, InpPreco);
   if(g_handle == INVALID_HANDLE)
     {
      Print("MACD_Estocastico: nao consegui criar o MACD. Codigo ", GetLastError());
      return INIT_FAILED;
     }
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(g_handle != INVALID_HANDLE)
      IndicatorRelease(g_handle);
  }

//+------------------------------------------------------------------+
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
   if(rates_total < g_primeiro + 5)
      return 0;
   if(BarsCalculated(g_handle) < rates_total)
      return prev_calculated;
   if(CopyBuffer(g_handle, 0, 0, rates_total, BufMacd) < rates_total ||
      CopyBuffer(g_handle, 1, 0, rates_total, BufSinal) < rates_total)
      return prev_calculated;

   int ini = (prev_calculated > 1 ? prev_calculated - 1 : 0);
   double janela[];
   ArrayResize(janela, InpJanela);
   int idxSup = (int)MathRound(InpPercSup / 100.0 * (InpJanela - 1));
   int idxInf = (int)MathRound(InpPercInf / 100.0 * (InpJanela - 1));

   for(int i = ini; i < rates_total; i++)
     {
      BufHist[i] = BufMacd[i] - BufSinal[i];
      BufCor[i]  = (BufHist[i] >= 0.0 ? 0.0 : 1.0);
      BufEvento[i] = 0.0;
      BufSup[i] = EMPTY_VALUE;
      BufInf[i] = EMPTY_VALUE;
      if(i < g_primeiro)
         continue;

      // Niveis usam so as barras ANTERIORES (i-InpJanela .. i-1): sem olhar o futuro.
      if(!InpNiveisFixos)
        {
         for(int k = 0; k < InpJanela; k++)
            janela[k] = BufMacd[i - 1 - k];
         ArraySort(janela);
        }
      if(InpNiveisFixos)
        {
         BufSup[i] = InpFixoSup;
         BufInf[i] = InpFixoInf;
        }
      else
        {
         BufSup[i] = janela[idxSup];
         BufInf[i] = janela[idxInf];
        }

      // Esgotamento: esticou alem do nivel na barra anterior e voltou para dentro agora.
      if(i > g_primeiro && BufSup[i - 1] != EMPTY_VALUE)
        {
         if(BufMacd[i - 1] > BufSup[i - 1] && BufMacd[i] <= BufSup[i])
            BufEvento[i] = -1.0;
         else if(BufMacd[i - 1] < BufInf[i - 1] && BufMacd[i] >= BufInf[i])
            BufEvento[i] = 1.0;
        }
     }

   // Alerta uma vez por barra fechada. Ao anexar, nao alerta o passado.
   int fechada = rates_total - 2;
   if(prev_calculated == 0)
      g_ultimoAlerta = time[fechada];
   if(InpAlertas && BufEvento[fechada] != 0.0 && time[fechada] != g_ultimoAlerta)
     {
      g_ultimoAlerta = time[fechada];
      Alert("MACD_Estocastico ", _Symbol, ": ",
            (BufEvento[fechada] < 0 ? "ESGOTAMENTO DE ALTA (MACD voltou do nivel superior)"
                                    : "ESGOTAMENTO DE BAIXA (MACD voltou do nivel inferior)"),
            ". E so alerta, confira o preco antes de agir.");
     }
   return rates_total;
  }
//+------------------------------------------------------------------+
