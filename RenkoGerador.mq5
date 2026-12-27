//+------------------------------------------------------------------+
//| RenkoGerador.mq5                                                  |
//| Cria um simbolo customizado Renko COM PAVIO a partir do ativo.   |
//| Somente leitura do mercado: nao coloca ordem, nao usa DLL.       |
//|                                                                  |
//| Base: RenkoGeradorSu.mq5 (Muse/Su), corrigido por Plauto + Claude:|
//|  - pavio: high/low reais das barras M1 que formaram o tijolo;    |
//|  - tijolos so se formam no FECHAMENTO de barras M1 (historico e  |
//|    ao vivo usam a mesma regra, entao nada muda ao reiniciar);    |
//|  - CustomTicksAdd recebe array (a versao original nao compilava).|
//|                                                                  |
//| Regras do tijolo: abre no fechamento do anterior; continuacao =  |
//| 1 box; reversao = 2 boxes (novo tijolo abre na abertura do       |
//| anterior). Box em PRECO (ouro: 5.00; WIN 10R = 50 pontos).       |
//|                                                                  |
//| Limites: a ordem do preco DENTRO de um minuto e desconhecida, so |
//| o pavio e aproximado; varios tijolos no mesmo minuto ganham      |
//| horarios artificiais de +1 minuto cada.                          |
//| Uso: arrastar para um grafico M1 do ativo e abrir o simbolo      |
//| criado (ex.: XAUUSD.RENKO5) em M1.                               |
//+------------------------------------------------------------------+
#property copyright "Plauto"
#property version   "1.20"
#property strict

input double InpBoxRenko       = 5.00;       // Tamanho do box em preco
input int    InpHistoricoM1    = 20000;      // Barras M1 para reconstruir o historico
input string InpSufixoSimbolo  = ".RENKO5";  // Sufixo do simbolo customizado
input bool   InpAbrirGrafico   = true;       // Abrir/pintar o grafico Renko (M1) automaticamente

string   g_simbolo = "";
double   g_ancora = 0.0;      // fechamento do ultimo tijolo
int      g_dir = 0;           // 1 alta, -1 queda, 0 ainda sem tijolo
datetime g_tTijolo = 0;       // horario do ultimo tijolo gravado
datetime g_ultimoM1 = 0;      // ultima barra M1 FECHADA ja processada
double   g_runHi = 0.0, g_runLo = 0.0; // extremos acumulados desde o ultimo tijolo
bool     g_iniciado = false;

//+------------------------------------------------------------------+
bool CriarSimbolo()
  {
   g_simbolo = _Symbol + InpSufixoSimbolo;
   if(!SymbolInfoInteger(g_simbolo, SYMBOL_CUSTOM))
     {
      if(!CustomSymbolCreate(g_simbolo, "Renko", _Symbol))
        {
         Print("RenkoGerador: nao consegui criar ", g_simbolo, " erro ", GetLastError());
         return false;
        }
      CustomSymbolSetInteger(g_simbolo, SYMBOL_DIGITS, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
      CustomSymbolSetDouble(g_simbolo, SYMBOL_POINT, SymbolInfoDouble(_Symbol, SYMBOL_POINT));
      CustomSymbolSetDouble(g_simbolo, SYMBOL_TRADE_TICK_SIZE, SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE));
      CustomSymbolSetDouble(g_simbolo, SYMBOL_TRADE_CONTRACT_SIZE, SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE));
     }
   SymbolSelect(g_simbolo, true);
   return true;
  }

//+------------------------------------------------------------------+
void GravarTijolo(MqlRates &out[], int &n, double abertura, double fechamento,
                  double maxima, double minima, datetime tempo)
  {
   if(n >= ArraySize(out))
      ArrayResize(out, n + 1000);
   out[n].time = tempo;
   out[n].open = abertura;
   out[n].close = fechamento;
   out[n].high = MathMax(maxima, MathMax(abertura, fechamento));
   out[n].low = MathMin(minima, MathMin(abertura, fechamento));
   out[n].tick_volume = 1;
   out[n].spread = 0;
   out[n].real_volume = 0;
   n++;
  }

//+------------------------------------------------------------------+
// Processa UMA barra M1 fechada. Mesma funcao para historico e ao vivo.
//+------------------------------------------------------------------+
void ProcessarBarra(const MqlRates &b, MqlRates &out[], int &n)
  {
   if(!g_iniciado)
     {
      g_ancora = MathRound(b.close / InpBoxRenko) * InpBoxRenko;
      g_runHi = b.high;
      g_runLo = b.low;
      g_iniciado = true;
      return;
     }
   g_runHi = MathMax(g_runHi, b.high);
   g_runLo = MathMin(g_runLo, b.low);
   bool primeiro = true;
   while(true)
     {
      double ab, fe;
      int d;
      if(g_dir >= 0 && b.close >= g_ancora + InpBoxRenko)
        { ab = g_ancora; fe = ab + InpBoxRenko; d = 1; }
      else if(g_dir <= 0 && b.close <= g_ancora - InpBoxRenko)
        { ab = g_ancora; fe = ab - InpBoxRenko; d = -1; }
      else if(g_dir == 1 && b.close <= g_ancora - 2.0 * InpBoxRenko)
        { ab = g_ancora - InpBoxRenko; fe = ab - InpBoxRenko; d = -1; }
      else if(g_dir == -1 && b.close >= g_ancora + 2.0 * InpBoxRenko)
        { ab = g_ancora + InpBoxRenko; fe = ab + InpBoxRenko; d = 1; }
      else
         break;
      datetime t = b.time;
      if(t <= g_tTijolo)
         t = g_tTijolo + 60; // tempos repetidos quebram o simbolo customizado
      g_tTijolo = t;
      // pavio so no primeiro tijolo formado nesta barra; os demais saem sem pavio
      double mx = primeiro ? g_runHi : MathMax(ab, fe);
      double mn = primeiro ? g_runLo : MathMin(ab, fe);
      GravarTijolo(out, n, ab, fe, mx, mn, t);
      g_ancora = fe;
      g_dir = d;
      primeiro = false;
      g_runHi = g_runLo = b.close; // proximo tijolo comeca limpo
     }
  }

//+------------------------------------------------------------------+
int ReconstruirHistorico()
  {
   MqlRates m1[];
   int copiadas = CopyRates(_Symbol, PERIOD_M1, 0, InpHistoricoM1, m1); // cronologico
   if(copiadas < 100)
     {
      Print("RenkoGerador: historico M1 insuficiente: ", copiadas);
      return 0;
     }
   g_iniciado = false;
   g_dir = 0;
   g_tTijolo = 0;
   MqlRates tijolos[];
   ArrayResize(tijolos, 1000);
   int n = 0;
   for(int i = 0; i < copiadas - 1; i++) // a ultima barra ainda esta em formacao
     {
      ProcessarBarra(m1[i], tijolos, n);
      g_ultimoM1 = m1[i].time;
     }
   ArrayResize(tijolos, n);
   if(n < 10)
      return 0;
   int gravados = CustomRatesReplace(g_simbolo, 0, LONG_MAX, tijolos);
   Print("RenkoGerador: ", g_simbolo, " box ", InpBoxRenko, " tijolos ", n, " gravados ", gravados);
   return n;
  }

//+------------------------------------------------------------------+
void AtualizarAoVivo()
  {
   MqlRates m1[];
   int c = CopyRates(_Symbol, PERIOD_M1, 0, 300, m1);
   if(c < 3)
      return;
   if(m1[0].time > g_ultimoM1 + 60) // ficou tempo demais desligado: refaz tudo
     {
      ReconstruirHistorico();
      return;
     }
   MqlRates novos[];
   ArrayResize(novos, 100);
   int n = 0;
   for(int i = 0; i < c - 1; i++)
      if(m1[i].time > g_ultimoM1)
        {
         ProcessarBarra(m1[i], novos, n);
         g_ultimoM1 = m1[i].time;
        }
   if(n > 0)
     {
      ArrayResize(novos, n);
      CustomRatesUpdate(g_simbolo, novos);
     }
   // tick sintetico no fechamento do ultimo tijolo, para o grafico customizado respirar
   MqlTick tk[1];
   tk[0].time = TimeCurrent();
   tk[0].time_msc = (long)TimeCurrent() * 1000;
   tk[0].bid = g_ancora;
   tk[0].ask = g_ancora;
   tk[0].last = g_ancora;
   tk[0].volume = 1;
   tk[0].volume_real = 1.0;
   tk[0].flags = TICK_FLAG_BID | TICK_FLAG_ASK | TICK_FLAG_LAST;
   CustomTicksAdd(g_simbolo, tk);
  }

//+------------------------------------------------------------------+
// Pinta o grafico Renko: alta verde, queda vermelha, sem grade/volume.
// Todos os graficos abertos do simbolo Renko sao pintados; se nao houver
// nenhum, abre um em M1 (Renko em outro timeframe junta tijolos e distorce).
//+------------------------------------------------------------------+
void PintarGraficos()
  {
   bool achou = false;
   for(long id = ChartFirst(); id >= 0; id = ChartNext(id))
     {
      if(ChartSymbol(id) != g_simbolo)
         continue;
      achou = true;
      ChartSetInteger(id, CHART_MODE, CHART_CANDLES);
      ChartSetInteger(id, CHART_COLOR_BACKGROUND, clrBlack);
      ChartSetInteger(id, CHART_COLOR_FOREGROUND, clrSilver);
      ChartSetInteger(id, CHART_COLOR_CANDLE_BULL, clrLime);
      ChartSetInteger(id, CHART_COLOR_CANDLE_BEAR, clrRed);
      ChartSetInteger(id, CHART_COLOR_CHART_UP, clrLime);
      ChartSetInteger(id, CHART_COLOR_CHART_DOWN, clrRed);
      ChartSetInteger(id, CHART_COLOR_CHART_LINE, clrLime);
      ChartSetInteger(id, CHART_SHOW_GRID, false);
      ChartSetInteger(id, CHART_SHOW_VOLUMES, CHART_VOLUME_HIDE);
      if(ChartPeriod(id) != PERIOD_M1)
         Print("RenkoGerador: o grafico Renko deve ficar em M1 (esta em ", EnumToString(ChartPeriod(id)), ").");
      ChartRedraw(id);
     }
   if(!achou)
     {
      long novo = ChartOpen(g_simbolo, PERIOD_M1);
      if(novo > 0)
         PintarGraficos(); // agora existe: pinta
     }
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpBoxRenko <= 0.0)
      return INIT_PARAMETERS_INCORRECT;
   if(!CriarSimbolo())
      return INIT_FAILED;
   if(ReconstruirHistorico() < 10)
      return INIT_FAILED;
   if(InpAbrirGrafico)
      PintarGraficos();
   EventSetTimer(5);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
  }

void OnTick()  { AtualizarAoVivo(); }
void OnTimer() { AtualizarAoVivo(); }
//+------------------------------------------------------------------+
