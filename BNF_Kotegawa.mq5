//+------------------------------------------------------------------+
//| BNF_Kotegawa.mq5                                                       |
//| Operacional BNF (Takashi Kotegawa): Kairi vs SMA25 calibrado     |
//| pela volatilidade + compra de retardatárias no bull market,      |
//| com gestão de risco para mesa proprietária. Ver OPERACIONAL_BNF.md|
//+------------------------------------------------------------------+
#property version   "1.00"
#include <Trade\Trade.mqh>

enum ENUM_LEVEL_MODE { LEVEL_HV = 0,        // Metade da vol. histórica anual (regra do vídeo)
                       LEVEL_PERCENTILE = 1,// Percentil do |Kairi| histórico (intraday)
                       LEVEL_MANUAL = 2 };  // Valor fixo (ex.: 35 do BNF 2001)

input group "Universo"
input string          InpSymbols        = "";        // Símbolos separados por vírgula (vazio = gráfico atual)

input group "Módulo 1 - Kairi (contra-tendência)"
input bool            InpKairiEnable    = true;
input ENUM_TIMEFRAMES InpTF             = PERIOD_D1;
input int             InpMAPeriod       = 25;
input ENUM_MA_METHOD  InpMAMethod       = MODE_SMA;
input ENUM_LEVEL_MODE InpLevelMode      = LEVEL_HV;
input int             InpHVDays         = 252;       // Dias para a vol. histórica (D1)
input double          InpHVFactor       = 0.5;       // Nível = vol. anual x fator (vídeo: metade)
input int             InpPctBars        = 1000;      // Barras para o percentil
input double          InpPercentile     = 97.0;      // Percentil do |Kairi|
input double          InpManualLevel    = 35.0;      // Nível fixo em %
input bool            InpAllowBuy       = true;      // Comprar esticado para baixo
input bool            InpAllowSell      = true;      // Vender esticado para cima
input double          InpExitFrac       = 0.0;       // Sai quando Kairi volta a nível x fração (0 = na média)
input int             InpMaxHoldBars    = 4;         // Stop no tempo (vídeo: 1-4 dias)
input string          InpRegimeSymbol   = "";        // Índice para filtro de crash (ex.: IBOV, US500)
input double          InpRegimeCrashPct = 10.0;      // Índice abaixo da SMA25 D1 em mais de X% = crash
input double          InpCrashMult      = 2.0;       // Em crash, nível x mult (vídeo: 35% -> 65%)

input group "Módulo 2 - Retardatárias no bull market"
input bool            InpLagEnable      = false;
input string          InpLagIndex       = "";        // Índice de referência (obrigatório se ativo)
input ENUM_TIMEFRAMES InpLagTF          = PERIOD_D1;
input int             InpLagIndexMA     = 25;        // Bull = índice acima desta SMA
input int             InpLagLookback    = 20;        // Barras para medir o atraso
input double          InpLagMinGap      = 5.0;       // Atraso mínimo (retorno índice - ação), em %
input int             InpLagHoldBars    = 15;        // Saída no tempo (dias/semanas)

input group "Risco / Mesa proprietária"
input double          InpRiskPct        = 0.5;       // Risco por trade (% da equity)
input double          InpSL_ATR         = 2.0;       // Stop = ATR(14) x mult
input int             InpMaxOpen        = 3;         // Máx. posições simultâneas
input double          InpInitialBalance = 0;         // Saldo inicial da conta da mesa (0 = saldo atual)
input double          InpDailyLossPct   = 4.0;       // Perda diária máx. (deixe abaixo da regra da mesa)
input double          InpMaxDDPct       = 8.0;       // Drawdown máx. (deixe abaixo da regra da mesa)
input bool            InpTrailingDD     = false;     // DD trailing (sobre pico de equity) em vez de estático
input double          InpTargetPct      = 10.0;      // Meta da fase (0 = sem meta); ao atingir, zera e para
input bool            InpEODClose       = false;     // Zerar no fim do dia (mesas day trade)
input int             InpEODHour        = 17;
input int             InpEODMinute      = 30;
input bool            InpFridayClose    = false;     // Zerar sexta antes do fim de semana
input int             InpFridayHour     = 20;
input long            InpMagic          = 250025;    // Módulo 2 usa InpMagic+1

CTrade   trade;
string   syms[];
int      hMA[], hATR[];
datetime lastBar[], lastLagBar = 0;
double   lvlCache[];
datetime lvlTime[];
int      hRegMA = INVALID_HANDLE, hLagMA = INVALID_HANDLE;
string   gv;

//--- estado persistente (sobrevive a reinício do terminal)
double GV(string k, double def) { return GlobalVariableCheck(gv + k) ? GlobalVariableGet(gv + k) : def; }
void   GVSet(string k, double v) { GlobalVariableSet(gv + k, v); }

int OnInit()
{
   string list = InpSymbols == "" ? _Symbol : InpSymbols;
   StringReplace(list, " ", "");
   int n = StringSplit(list, ',', syms);
   if(n <= 0) return INIT_PARAMETERS_INCORRECT;
   ArrayResize(hMA, n); ArrayResize(hATR, n); ArrayResize(lastBar, n);
   ArrayResize(lvlCache, n); ArrayResize(lvlTime, n);
   for(int i = 0; i < n; i++)
   {
      if(!SymbolSelect(syms[i], true)) { Print("Símbolo inválido: ", syms[i]); return INIT_PARAMETERS_INCORRECT; }
      hMA[i]  = iMA(syms[i], InpTF, InpMAPeriod, 0, InpMAMethod, PRICE_CLOSE);
      hATR[i] = iATR(syms[i], InpTF, 14);
      if(hMA[i] == INVALID_HANDLE || hATR[i] == INVALID_HANDLE) return INIT_FAILED;
      lastBar[i] = 0; lvlTime[i] = 0;
   }
   if(InpRegimeSymbol != "")
   {
      SymbolSelect(InpRegimeSymbol, true);
      hRegMA = iMA(InpRegimeSymbol, PERIOD_D1, 25, 0, MODE_SMA, PRICE_CLOSE);
   }
   if(InpLagEnable)
   {
      if(InpLagIndex == "") { Print("Módulo 2 precisa de InpLagIndex"); return INIT_PARAMETERS_INCORRECT; }
      SymbolSelect(InpLagIndex, true);
      hLagMA = iMA(InpLagIndex, InpLagTF, InpLagIndexMA, 0, MODE_SMA, PRICE_CLOSE);
      if(hLagMA == INVALID_HANDLE) return INIT_FAILED;
   }
   gv = "BNF_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + IntegerToString(InpMagic) + "_";
   if(MQLInfoInteger(MQL_TESTER)) GlobalVariablesDeleteAll(gv); // cada teste começa limpo
   if(!GlobalVariableCheck(gv + "init"))
      GVSet("init", InpInitialBalance > 0 ? InpInitialBalance : AccountInfoDouble(ACCOUNT_BALANCE));
   trade.SetDeviationInPoints(20);
   EventSetTimer(MQLInfoInteger(MQL_TESTER) ? 60 : 1); // multi-símbolo: OnTick só dispara para o símbolo do gráfico; 60s no testador (17x mais rápido, mesmo resultado)
   return INIT_SUCCEEDED;
}

void OnDeinit(const int r) { EventKillTimer(); Comment(""); }
void OnTick()  { Process(); }
void OnTimer() { Process(); }

//+------------------------------------------------------------------+
bool IsMine(long magic) { return magic == InpMagic || magic == InpMagic + 1; }

int CountOpen()
{
   int c = 0;
   for(int p = PositionsTotal() - 1; p >= 0; p--)
      if(PositionGetTicket(p) > 0 && IsMine(PositionGetInteger(POSITION_MAGIC))) c++;
   return c;
}

bool HasPos(string s)
{
   for(int p = PositionsTotal() - 1; p >= 0; p--)
      if(PositionGetTicket(p) > 0 && IsMine(PositionGetInteger(POSITION_MAGIC)) && PositionGetString(POSITION_SYMBOL) == s)
         return true;
   return false;
}

void CloseAll(string why)
{
   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      ulong t = PositionGetTicket(p);
      if(t > 0 && IsMine(PositionGetInteger(POSITION_MAGIC)))
      {
         trade.SetTypeFillingBySymbol(PositionGetString(POSITION_SYMBOL));
         if(!trade.PositionClose(t)) Print("Falha ao fechar ", t, " (", why, "): ", trade.ResultRetcodeDescription());
      }
   }
}

//--- Guarda da mesa. Retorna false se não pode abrir novas posições.
bool RiskGuard()
{
   double eq = AccountInfoDouble(ACCOUNT_EQUITY), bal = AccountInfoDouble(ACCOUNT_BALANCE);
   MqlDateTime t; TimeCurrent(t);
   double today = t.year * 10000 + t.mon * 100 + t.day;
   double init  = GV("init", bal);

   if(GV("halt", 0) > 0) { if(CountOpen() > 0) CloseAll("parado"); Comment("BNF KOTEGAWA PARADO: ", GV("halt", 0) == 1 ? "drawdown máximo" : "meta atingida"); return false; }

   if(GV("day", 0) != today) { GVSet("day", today); GVSet("dayStart", MathMax(bal, eq)); }
   double dayStart = GV("dayStart", bal);
   double peak = MathMax(GV("peak", init), eq); GVSet("peak", peak);

   double ddBase = InpTrailingDD ? peak : init;
   if(eq <= ddBase * (1 - InpMaxDDPct / 100)) { CloseAll("DD máximo"); GVSet("halt", 1); return false; }
   if(InpTargetPct > 0 && eq >= init * (1 + InpTargetPct / 100)) { CloseAll("meta"); GVSet("halt", 2); return false; }
   if(dayStart - eq >= dayStart * InpDailyLossPct / 100) { if(CountOpen() > 0) CloseAll("perda diária"); GVSet("blockDay", today); }
   if(GV("blockDay", 0) == today) { Comment("BNF KOTEGAWA: perda diária atingida, volta amanhã"); return false; }

   int mins = t.hour * 60 + t.min;
   if(InpEODClose && mins >= InpEODHour * 60 + InpEODMinute) { if(CountOpen() > 0) CloseAll("fim do dia"); return false; }
   if(InpFridayClose && t.day_of_week == 5 && t.hour >= InpFridayHour) { if(CountOpen() > 0) CloseAll("sexta"); return false; }

   Comment(StringFormat("BNF KOTEGAWA | equity %.2f | dia %.2f%% (lim %.1f) | DD %.2f%% (lim %.1f) | meta %.2f%%/%.1f",
           eq, (eq - dayStart) / dayStart * 100, InpDailyLossPct, (eq - ddBase) / ddBase * 100, InpMaxDDPct,
           (eq - init) / init * 100, InpTargetPct));
   return true;
}

//+------------------------------------------------------------------+
bool Kairi(int i, int shift, double &k)
{
   double ma[1];
   if(CopyBuffer(hMA[i], 0, shift, 1, ma) != 1 || ma[0] <= 0) return false;
   double c = iClose(syms[i], InpTF, shift);
   if(c <= 0) return false;
   k = (c - ma[0]) / ma[0] * 100;
   return true;
}

double HVLevel(string s)
{
   int n = InpHVDays + 1;
   double cl[];
   // no testador o histórico antes da data inicial pode ser curto: usa o que houver (mín. 60 dias)
   n = CopyClose(s, PERIOD_D1, 1, n, cl);
   if(n < 61) { PrintFormat("%s: histórico D1 insuficiente para a volatilidade (%d barras)", s, n); return -1; }
   if(n < InpHVDays + 1) PrintFormat("%s: volatilidade calculada com %d dias (pedido %d)", s, n - 1, InpHVDays);
   double sum = 0, sq = 0;
   for(int j = 1; j < n; j++) { double r = MathLog(cl[j] / cl[j - 1]); sum += r; sq += r * r; }
   int m = n - 1;
   double mean = sum / m, var = (sq - m * mean * mean) / (m - 1);
   return MathSqrt(MathMax(var, 0)) * MathSqrt(252.0) * 100 * InpHVFactor;
}

double PctLevel(int i)
{
   int n = InpPctBars;
   double ma[], cl[], a[];
   if(CopyBuffer(hMA[i], 0, 1, n, ma) != n || CopyClose(syms[i], InpTF, 1, n, cl) != n) return -1;
   ArrayResize(a, n);
   for(int j = 0; j < n; j++) a[j] = MathAbs((cl[j] - ma[j]) / ma[j] * 100);
   ArraySort(a);
   return a[MathMin(n - 1, (int)MathFloor(n * InpPercentile / 100.0))];
}

double Level(int i)
{
   datetime bar = iTime(syms[i], InpTF, 0);
   if(lvlTime[i] != bar)
   {
      double v = InpLevelMode == LEVEL_HV ? HVLevel(syms[i]) : InpLevelMode == LEVEL_PERCENTILE ? PctLevel(i) : InpManualLevel;
      if(v <= 0) return -1;
      lvlCache[i] = v; lvlTime[i] = bar;
   }
   double lvl = lvlCache[i];
   if(hRegMA != INVALID_HANDLE) // crash generalizado: só os casos extremos (vídeo 09:21-10:10)
   {
      double ma[1], c = iClose(InpRegimeSymbol, PERIOD_D1, 1);
      if(CopyBuffer(hRegMA, 0, 1, 1, ma) == 1 && ma[0] > 0 && c > 0 && (c - ma[0]) / ma[0] * 100 < -InpRegimeCrashPct)
         lvl *= InpCrashMult;
   }
   return lvl;
}

//--- sessão de negociação aberta agora? Evita ordens no candle das 00:00 com o mercado fechado (perdia o sinal)
bool SessionOpen(string s)
{
   MqlDateTime t; TimeToStruct(TimeCurrent(), t);
   datetime now = (datetime)(t.hour * 3600 + t.min * 60 + t.sec), from, to;
   uint k = 0;
   for(; SymbolInfoSessionTrade(s, (ENUM_DAY_OF_WEEK)t.day_of_week, k, from, to); k++)
      if(now >= from && now < to) return true;
   return k == 0 && t.day_of_week != SATURDAY && t.day_of_week != SUNDAY; // corretora sem sessões cadastradas: não trava o robô
}

double Lots(string s, double slDist)
{
   double tv = SymbolInfoDouble(s, SYMBOL_TRADE_TICK_VALUE_LOSS), ts = SymbolInfoDouble(s, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || ts <= 0 || slDist <= 0) return 0;
   double risk = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPct / 100;
   double step = SymbolInfoDouble(s, SYMBOL_VOLUME_STEP), mn = SymbolInfoDouble(s, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(s, SYMBOL_VOLUME_MAX);
   double lots = MathFloor(risk / (slDist / ts * tv) / step) * step;
   if(lots < mn) return 0; // lote mínimo já estoura o risco: não entra
   return MathMin(lots, mx);
}

bool Open(int i, bool buy, double tp, long magic, string tag)
{
   string s = syms[i];
   double atr[1];
   if(CopyBuffer(hATR[i], 0, 1, 1, atr) != 1 || atr[0] <= 0) return false;
   double price = buy ? SymbolInfoDouble(s, SYMBOL_ASK) : SymbolInfoDouble(s, SYMBOL_BID);
   double dist = atr[0] * InpSL_ATR;
   double lots = Lots(s, dist);
   if(lots <= 0) { Print(s, ": lote abaixo do mínimo para o risco configurado"); return false; }
   int dg = (int)SymbolInfoInteger(s, SYMBOL_DIGITS);
   double sl = NormalizeDouble(buy ? price - dist : price + dist, dg);
   tp = (tp > 0 && (buy ? tp > price : tp < price)) ? NormalizeDouble(tp, dg) : 0;
   trade.SetExpertMagicNumber(magic);
   trade.SetTypeFillingBySymbol(s);
   bool ok = buy ? trade.Buy(lots, s, price, sl, tp, tag) : trade.Sell(lots, s, price, sl, tp, tag);
   if(!ok) Print(s, " ", tag, " falhou: ", trade.ResultRetcodeDescription());
   return ok;
}

//--- saídas: retorno à média (Kairi) e stop no tempo
void ManageExits()
{
   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      ulong t = PositionGetTicket(p);
      if(t == 0) continue;
      long magic = PositionGetInteger(POSITION_MAGIC);
      if(!IsMine(magic)) continue;
      string s = PositionGetString(POSITION_SYMBOL);
      if(!SessionOpen(s)) continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      ENUM_TIMEFRAMES tf = magic == InpMagic ? InpTF : InpLagTF;
      int held = iBarShift(s, tf, (datetime)PositionGetInteger(POSITION_TIME));
      bool close = held >= (magic == InpMagic ? InpMaxHoldBars : InpLagHoldBars);

      if(magic == InpMagic && !close)
      {
         int i = -1;
         for(int j = 0; j < ArraySize(syms); j++) if(syms[j] == s) i = j;
         double k, lvl;
         if(i >= 0 && Kairi(i, 1, k) && (lvl = Level(i)) > 0)
            close = buy ? k >= -lvl * InpExitFrac : k <= lvl * InpExitFrac;
      }
      else if(magic == InpMagic + 1 && !close) // retardatária alcançou o índice
         close = LagGap(s) <= 0;

      if(close) { trade.SetTypeFillingBySymbol(s); trade.PositionClose(t); }
   }
}

//+------------------------------------------------------------------+
double Ret(string s, ENUM_TIMEFRAMES tf, int bars)
{
   double a = iClose(s, tf, 1), b = iClose(s, tf, 1 + bars);
   return (a > 0 && b > 0) ? (a / b - 1) * 100 : EMPTY_VALUE;
}

// atraso da ação vs índice, em pontos percentuais (positivo = atrasada)
double LagGap(string s)
{
   double ri = Ret(InpLagIndex, InpLagTF, InpLagLookback), rs = Ret(s, InpLagTF, InpLagLookback);
   return (ri == EMPTY_VALUE || rs == EMPTY_VALUE) ? 0 : ri - rs;
}

void LaggardModule()
{
   datetime bar = iTime(InpLagIndex, InpLagTF, 0);
   if(bar == lastLagBar) return;
   lastLagBar = bar;
   double ma[1], c = iClose(InpLagIndex, InpLagTF, 1);
   if(CopyBuffer(hLagMA, 0, 1, 1, ma) != 1 || c <= ma[0]) return; // só em bull market
   int best = -1; double bestGap = InpLagMinGap;
   for(int i = 0; i < ArraySize(syms); i++)
   {
      if(HasPos(syms[i])) continue;
      double g = LagGap(syms[i]);
      if(g >= bestGap) { bestGap = g; best = i; }
   }
   if(best >= 0 && CountOpen() < InpMaxOpen && SessionOpen(syms[best])) Open(best, true, 0, InpMagic + 1, StringFormat("BNF Lag %.1f%%", bestGap));
}

void KairiModule()
{
   for(int i = 0; i < ArraySize(syms); i++)
   {
      datetime bar = iTime(syms[i], InpTF, 0);
      if(bar == 0 || bar == lastBar[i] || !SessionOpen(syms[i])) continue; // fechado: tenta de novo no próximo tick
      lastBar[i] = bar;
      if(HasPos(syms[i]) || CountOpen() >= InpMaxOpen) continue;
      double k, lvl = Level(i);
      if(lvl <= 0 || !Kairi(i, 1, k)) continue;
      double ma[1];
      if(CopyBuffer(hMA[i], 0, 1, 1, ma) != 1) continue;
      string tag = StringFormat("BNF K%.1f/%.1f", k, lvl);
      if(InpAllowBuy && k <= -lvl)      Open(i, true,  ma[0], InpMagic, tag);
      else if(InpAllowSell && k >= lvl) Open(i, false, ma[0], InpMagic, tag);
   }
}

void Process()
{
   static bool busy = false; // OnTick e OnTimer não se sobrepõem
   if(busy) return;
   busy = true;
   if(RiskGuard())
   {
      ManageExits();
      if(InpKairiEnable) KairiModule();
      if(InpLagEnable)   LaggardModule();
   }
   busy = false;
}
//+------------------------------------------------------------------+
