//+------------------------------------------------------------------+
//| Minervini_VCP.mq5                                                   |
//| Operacional Mark Minervini: Trend Template (estágio 2) + VCP     |
//| (Volatility Contraction Pattern), só compra, com gestão de risco |
//| para mesa proprietária. Ver OPERACIONAL_VCP.md                   |
//+------------------------------------------------------------------+
#property version   "1.00"
#include <Trade\Trade.mqh>

input group "Universo"
input string          InpSymbols      = "";        // Símbolos separados por vírgula (vazio ou * = todos da Observação do Mercado)
input string          InpBenchmark    = "";        // Referência p/ força relativa (ex.: US500, IBOV). Vazio = ignora
input ENUM_TIMEFRAMES InpTF           = PERIOD_D1; // Vídeo: diário

input group "Trend Template (estágio 2)"
input int             InpMAFast       = 50;
input int             InpMAMid        = 150;
input int             InpMASlow       = 200;
input int             InpSlowRiseBars = 21;        // MA200 subindo há pelo menos 1 mês
input int             InpYearBars     = 252;       // 52 semanas em barras do InpTF
input double          InpAboveLowPct  = 30.0;      // Preço >= 30% acima da mínima de 52 semanas
input double          InpBelowHighPct = 25.0;      // Preço no máx. 25% abaixo da máxima de 52 semanas
input int             InpRSBars       = 63;        // Força relativa: retorno de 3 meses
input double          InpRSMinPct     = 0.0;       // Ação deve superar a referência em X pontos %

input group "VCP"
input int             InpBaseBars     = 120;       // Janela máxima da base
input int             InpSwing        = 3;         // Barras de cada lado p/ marcar topo/fundo
input int             InpMinContr     = 2;         // Vídeo: 2 a 4 contrações
input int             InpMaxContr     = 4;
input double          InpMaxFirstPct  = 35.0;      // Maior correção aceita na 1ª contração
input double          InpMaxLastPct   = 10.0;      // Última contração tem que ser apertada
input bool            InpUseVolume    = true;      // Volume seca na base e expande no rompimento
input double          InpBreakVolMult = 1.2;       // Volume do rompimento >= X * média (exemplo do vídeo: 1,37x)
input int             InpVolMA        = 21;        // Vídeo: média de 21 do volume
input bool            InpVolHighest   = true;      // Rompimento com o maior volume das últimas InpVolMA barras
input bool            InpVolDryUp     = true;      // Volume da última contração menor que o da primeira
input double          InpMinBodyPct   = 50.0;      // Corpo do candle de rompimento >= X% do range
input int             InpTriggerBars  = 2;         // Barras de validade da entrada na máxima do candle de rompimento

input group "Saída"
input bool            InpStopLastLow  = true;      // Stop abaixo do último fundo antes do rompimento (false = mínima do candle de rompimento)
input int             InpStopBars     = 5;         // "Último fundo" = mínima das N barras antes do candle de rompimento (vídeo: 253,9 no MPC)
input double          InpStopBufATR   = 0.1;       // Folga do stop em ATR(14)
input bool            InpTrailSwings  = true;      // Sobe o stop para baixo de cada novo fundo
input bool            InpExitMA50     = false;     // Sai no fechamento abaixo da MA50

input group "Risco / Mesa proprietária"
input double          InpRiskPct        = 0.5;     // Risco por trade (% da equity)
input int             InpMaxOpen        = 3;       // Máx. posições simultâneas
input double          InpInitialBalance = 0;       // Saldo inicial da conta da mesa (0 = saldo atual)
input double          InpDailyLossPct   = 4.0;     // Perda diária máx. (deixe abaixo da regra da mesa)
input double          InpMaxDDPct       = 8.0;     // Drawdown máx. (deixe abaixo da regra da mesa)
input bool            InpTrailingDD     = false;   // DD trailing (sobre pico de equity) em vez de estático
input double          InpTargetPct      = 10.0;    // Meta da fase (0 = sem meta); ao atingir, zera e para
input bool            InpEODClose       = false;   // Zerar no fim do dia (mesas day trade)
input int             InpEODHour        = 17;
input int             InpEODMinute      = 30;
input bool            InpFridayClose    = false;   // Zerar sexta antes do fim de semana
input int             InpFridayHour     = 20;
input long            InpMagic          = 260050;

CTrade   trade;
string   syms[];
int      hFast[], hMid[], hSlow[], hATR[];
datetime lastBar[], trigTime[];
double   trigPrice[], trigSL[];
string   gv;

double GV(string k, double def) { return GlobalVariableCheck(gv + k) ? GlobalVariableGet(gv + k) : def; }
void   GVSet(string k, double v) { GlobalVariableSet(gv + k, v); }

int OnInit()
{
   int n = 0;
   if(InpSymbols == "" || InpSymbols == "*")     // varre todos os ativos da Observação do Mercado
   {
      n = SymbolsTotal(true);
      if(n <= 0) return INIT_PARAMETERS_INCORRECT;
      ArrayResize(syms, n);
      for(int i = 0; i < n; i++) syms[i] = SymbolName(i, true);
   }
   else
   {
      string list = InpSymbols;
      StringReplace(list, " ", "");
      n = StringSplit(list, ',', syms);
   }
   if(n <= 0) return INIT_PARAMETERS_INCORRECT;
   PrintFormat("Minervini VCP: %d ativos carregados", n);
   ArrayResize(hFast, n); ArrayResize(hMid, n); ArrayResize(hSlow, n); ArrayResize(hATR, n);
   ArrayResize(lastBar, n); ArrayResize(trigTime, n); ArrayResize(trigPrice, n); ArrayResize(trigSL, n);
   for(int i = 0; i < n; i++)
   {
      if(!SymbolSelect(syms[i], true)) { Print("Símbolo inválido: ", syms[i]); return INIT_PARAMETERS_INCORRECT; }
      hFast[i] = iMA(syms[i], InpTF, InpMAFast, 0, MODE_SMA, PRICE_CLOSE);
      hMid[i]  = iMA(syms[i], InpTF, InpMAMid,  0, MODE_SMA, PRICE_CLOSE);
      hSlow[i] = iMA(syms[i], InpTF, InpMASlow, 0, MODE_SMA, PRICE_CLOSE);
      hATR[i]  = iATR(syms[i], InpTF, 14);
      if(hFast[i] == INVALID_HANDLE || hMid[i] == INVALID_HANDLE || hSlow[i] == INVALID_HANDLE || hATR[i] == INVALID_HANDLE)
         return INIT_FAILED;
      lastBar[i] = 0; trigPrice[i] = 0;
   }
   if(InpBenchmark != "" && !SymbolSelect(InpBenchmark, true)) { Print("Referência inválida: ", InpBenchmark); return INIT_PARAMETERS_INCORRECT; }
   gv = "VCP_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_" + IntegerToString(InpMagic) + "_";
   if(MQLInfoInteger(MQL_TESTER)) GlobalVariablesDeleteAll(gv); // cada teste começa limpo
   if(!GlobalVariableCheck(gv + "init"))
      GVSet("init", InpInitialBalance > 0 ? InpInitialBalance : AccountInfoDouble(ACCOUNT_BALANCE));
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(20);
   EventSetTimer(MQLInfoInteger(MQL_TESTER) ? 60 : 1); // multi-símbolo: OnTick só dispara para o símbolo do gráfico; 60s no testador (17x mais rápido, mesmo resultado)
   return INIT_SUCCEEDED;
}

void OnDeinit(const int r) { EventKillTimer(); Comment(""); }
void OnTick()  { Process(); }
void OnTimer() { Process(); }

//+------------------------------------------------------------------+
int CountOpen()
{
   int c = 0;
   for(int p = PositionsTotal() - 1; p >= 0; p--)
      if(PositionGetTicket(p) > 0 && PositionGetInteger(POSITION_MAGIC) == InpMagic) c++;
   return c;
}

ulong PosTicket(string s)
{
   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      ulong t = PositionGetTicket(p);
      if(t > 0 && PositionGetInteger(POSITION_MAGIC) == InpMagic && PositionGetString(POSITION_SYMBOL) == s) return t;
   }
   return 0;
}

void CloseAll(string why)
{
   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      ulong t = PositionGetTicket(p);
      if(t > 0 && PositionGetInteger(POSITION_MAGIC) == InpMagic)
      {
         trade.SetTypeFillingBySymbol(PositionGetString(POSITION_SYMBOL));
         if(!trade.PositionClose(t)) Print("Falha ao fechar ", t, " (", why, "): ", trade.ResultRetcodeDescription());
      }
   }
}

//--- Guarda da mesa (mesma lógica do plauto). Retorna false se não pode abrir novas posições.
bool RiskGuard()
{
   double eq = AccountInfoDouble(ACCOUNT_EQUITY), bal = AccountInfoDouble(ACCOUNT_BALANCE);
   MqlDateTime t; TimeCurrent(t);
   double today = t.year * 10000 + t.mon * 100 + t.day;
   double init  = GV("init", bal);

   if(GV("halt", 0) > 0) { if(CountOpen() > 0) CloseAll("parado"); Comment("MINERVINI VCP PARADO: ", GV("halt", 0) == 1 ? "drawdown máximo" : "meta atingida"); return false; }

   if(GV("day", 0) != today) { GVSet("day", today); GVSet("dayStart", MathMax(bal, eq)); }
   double dayStart = GV("dayStart", bal);
   double peak = MathMax(GV("peak", init), eq); GVSet("peak", peak);

   double ddBase = InpTrailingDD ? peak : init;
   if(eq <= ddBase * (1 - InpMaxDDPct / 100)) { CloseAll("DD máximo"); GVSet("halt", 1); return false; }
   if(InpTargetPct > 0 && eq >= init * (1 + InpTargetPct / 100)) { CloseAll("meta"); GVSet("halt", 2); return false; }
   if(dayStart - eq >= dayStart * InpDailyLossPct / 100) { if(CountOpen() > 0) CloseAll("perda diária"); GVSet("blockDay", today); }
   if(GV("blockDay", 0) == today) { Comment("MINERVINI VCP: perda diária atingida, volta amanhã"); return false; }

   int mins = t.hour * 60 + t.min;
   if(InpEODClose && mins >= InpEODHour * 60 + InpEODMinute) { if(CountOpen() > 0) CloseAll("fim do dia"); return false; }
   if(InpFridayClose && t.day_of_week == 5 && t.hour >= InpFridayHour) { if(CountOpen() > 0) CloseAll("sexta"); return false; }

   Comment(StringFormat("MINERVINI VCP | equity %.2f | dia %.2f%% (lim %.1f) | DD %.2f%% (lim %.1f) | meta %.2f%%/%.1f",
           eq, (eq - dayStart) / dayStart * 100, InpDailyLossPct, (eq - ddBase) / ddBase * 100, InpMaxDDPct,
           (eq - init) / init * 100, InpTargetPct));
   return true;
}

//+------------------------------------------------------------------+
double Buf(int i, int shift) { double b[1]; return CopyBuffer(i, 0, shift, 1, b) == 1 ? b[0] : 0; }

double Ret(string s, int bars)
{
   double a = iClose(s, InpTF, 1), b = iClose(s, InpTF, 1 + bars);
   return (a > 0 && b > 0) ? (a / b - 1) * 100 : EMPTY_VALUE;
}

//--- Trend Template do Minervini (vídeo 4:52-6:30 e 14:33-15:08)
bool TrendTemplate(int i)
{
   string s = syms[i];
   double c = iClose(s, InpTF, 1);
   double f = Buf(hFast[i], 1), fOld = Buf(hFast[i], 6), m = Buf(hMid[i], 1);
   double sl = Buf(hSlow[i], 1), slOld = Buf(hSlow[i], 1 + InpSlowRiseBars);
   if(c <= 0 || f <= 0 || fOld <= 0 || m <= 0 || sl <= 0 || slOld <= 0) return false;
   if(!(c > f && c > m && c > sl)) return false;   // preço acima das 3 médias
   if(!(f > m && m > sl)) return false;            // 50 > 150 > 200
   if(!(sl > slOld && f > fOld)) return false;     // 200 subindo há 1 mês, 50 ascendente
   int hi = iHighest(s, InpTF, MODE_HIGH, InpYearBars, 1), lo = iLowest(s, InpTF, MODE_LOW, InpYearBars, 1);
   if(hi < 0 || lo < 0) return false;
   if(c < iLow(s, InpTF, lo) * (1 + InpAboveLowPct / 100)) return false;
   if(c < iHigh(s, InpTF, hi) * (1 - InpBelowHighPct / 100)) return false;
   if(InpBenchmark != "")                          // força relativa vs referência
   {
      double rs = Ret(s, InpRSBars), rb = Ret(InpBenchmark, InpRSBars);
      if(rs == EMPTY_VALUE || rb == EMPTY_VALUE || rs - rb < InpRSMinPct) return false;
   }
   return true;
}

void Push(double &sp[], int &ss[], int &st[], int &cnt, double px, int sh, int type)
{
   ArrayResize(sp, cnt + 1); ArrayResize(ss, cnt + 1); ArrayResize(st, cnt + 1);
   sp[cnt] = px; ss[cnt] = sh; st[cnt] = type; cnt++;
}

//--- VCP na barra fechada 1 (= candle de rompimento). Arrays em série: índice = shift.
//    Preenche pivot (resistência da contração final).
bool FindVCP(int i, double &pivot, string &desc)
{
   string s = syms[i];
   int n = InpBaseBars + 2, k = InpSwing;
   double h[], l[], o[], c[];
   long v[];
   ArraySetAsSeries(h, true); ArraySetAsSeries(l, true); ArraySetAsSeries(o, true); ArraySetAsSeries(c, true); ArraySetAsSeries(v, true);
   if(CopyHigh(s, InpTF, 0, n, h) != n || CopyLow(s, InpTF, 0, n, l) != n || CopyOpen(s, InpTF, 0, n, o) != n || CopyClose(s, InpTF, 0, n, c) != n)
      return false;
   if(CopyRealVolume(s, InpTF, 0, n, v) != n || v[1] == 0)  // forex/CFD não têm volume real: usa tick volume
      if(CopyTickVolume(s, InpTF, 0, n, v) != n) return false;

   //--- topos e fundos (fractal de k barras), da barra mais antiga para a mais nova, alternando
   //    medidos no pavio: máxima do topo até mínima do fundo (régua do vídeo, 15:21)
   double sp[]; int ss[], st[]; // preço, shift, tipo (1 topo, -1 fundo)
   int cnt = 0;
   for(int j = n - 1 - k; j >= 2; j--)
   {
      int type = 0;
      bool isH = j - k >= 2, isL = j - k >= 1; // o candle de rompimento (1) não pode "desmarcar" o último topo
      for(int q = 1; q <= k && (isH || isL); q++)
      {
         if(isH && (h[j] <= h[j + q] || h[j] < h[j - q])) isH = false;
         if(isL && (l[j] >= l[j + q] || l[j] > l[j - q])) isL = false;
      }
      if(isH) type = 1; else if(isL) type = -1; else continue;
      double px = type == 1 ? h[j] : l[j];
      if(cnt > 0 && st[cnt - 1] == type)        // dois topos seguidos: fica o mais extremo
      {
         if(type == 1 ? px > sp[cnt - 1] : px < sp[cnt - 1]) { sp[cnt - 1] = px; ss[cnt - 1] = j; }
         continue;
      }
      Push(sp, ss, st, cnt, px, j, type);
   }
   if(cnt < 1) return false;
   //--- contração final: a pausa curta logo abaixo da resistência, que ainda não tem topo/fundo confirmado
   int span = ss[cnt - 1] - 2;                   // barras 2 .. (último swing - 1)
   if(st[cnt - 1] == 1)                          // termina em topo: o fundo é a mínima depois dele
   {
      if(span < 1) return false;
      int lo = ArrayMinimum(l, 2, span);
      Push(sp, ss, st, cnt, l[lo], lo, -1);
   }
   else if(span >= 1)                            // termina em fundo: topo mais alto depois dele e o recuo seguinte
   {
      int hi = ArrayMaximum(h, 2, span);
      if(hi > 2)
      {
         int lo = ArrayMinimum(l, 2, hi - 2);
         Push(sp, ss, st, cnt, h[hi], hi, 1);
         Push(sp, ss, st, cnt, l[lo], lo, -1);
      }
   }
   if(cnt < 2 || st[cnt - 1] != -1) return false;

   //--- contrações de trás para frente, cada uma MAIOR que a seguinte (vídeo 9:56-10:52).
   //    Recuos menores no meio da base são ruído e ficam de fora (exemplo do vídeo: 17,45% -> 12,5% -> aperto final)
   int nC = 0, firstH = -1, maxC = MathMin(InpMaxContr, 10);
   double depths[10];
   for(int p = cnt - 1; p >= 1 && nC < maxC; p -= 2)
   {
      double d = (sp[p - 1] - sp[p]) / sp[p - 1] * 100;
      if(nC > 0 && d <= depths[nC - 1]) continue;
      depths[nC] = d; firstH = p - 1; nC++;
   }
   if(nC < InpMinContr) return false;
   if(depths[0] > InpMaxLastPct || depths[nC - 1] > InpMaxFirstPct) return false;

   pivot   = sp[cnt - 2];                        // topo da contração final = resistência (vídeo 12:35, print do gatilho)
   int lastH = ss[cnt - 2];

   //--- rompimento: candle 1 fecha acima do pivô, é o primeiro a fazer isso, com corpo e volume
   if(c[1] <= pivot) return false;
   for(int j = 2; j < lastH; j++) if(c[j] > pivot) return false;
   double range = h[1] - l[1];
   if(range <= 0 || c[1] <= o[1] || (c[1] - o[1]) < range * InpMinBodyPct / 100) return false;

   if(InpUseVolume)
   {
      double avg = 0;
      for(int j = 2; j < 2 + InpVolMA && j < n; j++) avg += (double)v[j];
      avg /= MathMin(InpVolMA, n - 2);
      if(avg <= 0 || v[1] < avg * InpBreakVolMult) return false;          // expansão no rompimento
      if(InpVolHighest)                                                   // "olha como é o maior volume" (16:17)
         for(int j = 2; j < 2 + InpVolMA && j < n; j++) if(v[j] > v[1]) return false;
      if(InpVolDryUp)   // volume menor no resto da base do que na 1ª contração (no exemplo do vídeo o volume sobe nos 2-3 candles antes do rompimento, por isso não se mede só a pausa final)
      {
         double vFirst = 0, vRest = 0; int nF = 0, nR = 0;
         for(int j = ss[firstH]; j >= ss[firstH + 1]; j--)  { vFirst += (double)v[j]; nF++; }
         for(int j = ss[firstH + 1] - 1; j >= 2; j--)       { vRest  += (double)v[j]; nR++; }
         if(nF == 0 || nR == 0 || vRest / nR >= vFirst / nF) return false;
      }
   }

   desc = StringFormat("VCP %d contr:", nC);
   for(int q = nC - 1; q >= 0; q--) desc += StringFormat(" %.1f%%", depths[q]);
   return true;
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

//--- novo candle: procura VCP e arma a entrada na superação da máxima do candle de rompimento
void Scan(int i)
{
   string s = syms[i];
   if(PosTicket(s) > 0 || !TrendTemplate(i)) return;
   double pivot; string desc;
   if(!FindVCP(i, pivot, desc)) return;
   double buf = Buf(hATR[i], 1) * InpStopBufATR;
   trigPrice[i] = iHigh(s, InpTF, 1);            // entrada na superação da máxima do candle de rompimento (vídeo 16:26-16:45)
   // stop "protegido" abaixo do último fundo, não na mínima do candle anterior ao rompimento (vídeo 16:35-17:06)
   trigSL[i]    = (InpStopLastLow ? iLow(s, InpTF, iLowest(s, InpTF, MODE_LOW, InpStopBars, 2)) : iLow(s, InpTF, 1)) - buf;
   trigTime[i]  = iTime(s, InpTF, 0);
   PrintFormat("%s: %s | pivô %.5g | entrada acima de %.5g | stop %.5g", s, desc, pivot, trigPrice[i], trigSL[i]);
}

void TryEntry(int i)
{
   if(trigPrice[i] <= 0) return;
   string s = syms[i];
   if(iBarShift(s, InpTF, trigTime[i]) >= InpTriggerBars || PosTicket(s) > 0) { trigPrice[i] = 0; return; }
   double ask = SymbolInfoDouble(s, SYMBOL_ASK);
   if(ask <= trigPrice[i] || CountOpen() >= InpMaxOpen) return;
   double lots = Lots(s, ask - trigSL[i]);
   trigPrice[i] = 0;                             // uma tentativa por sinal
   if(lots <= 0 || trigSL[i] >= ask) { Print(s, ": stop inválido ou lote abaixo do mínimo para o risco"); return; }
   trade.SetTypeFillingBySymbol(s);
   if(!trade.Buy(lots, s, ask, NormalizeDouble(trigSL[i], (int)SymbolInfoInteger(s, SYMBOL_DIGITS)), 0, "Minervini VCP"))
      Print(s, " compra falhou: ", trade.ResultRetcodeDescription());
}

//--- condução (vídeo 17:37-18:24): stop abaixo de cada novo fundo e/ou saída na MA50
void Manage(int i)
{
   string s = syms[i];
   ulong t = PosTicket(s);
   if(t == 0 || !PositionSelectByTicket(t)) return;
   if(InpExitMA50 && iClose(s, InpTF, 1) < Buf(hFast[i], 1)) { trade.SetTypeFillingBySymbol(s); trade.PositionClose(t); return; }
   if(!InpTrailSwings) return;
   int k = InpSwing, held = iBarShift(s, InpTF, (datetime)PositionGetInteger(POSITION_TIME));
   for(int j = k + 1; j <= held; j++)            // fundo confirmado mais recente desde a entrada
   {
      double lj = iLow(s, InpTF, j);
      bool isL = true;
      for(int q = 1; q <= k && isL; q++) if(lj >= iLow(s, InpTF, j + q) || lj > iLow(s, InpTF, j - q)) isL = false;
      if(!isL) continue;
      double nsl = NormalizeDouble(lj - Buf(hATR[i], 1) * InpStopBufATR, (int)SymbolInfoInteger(s, SYMBOL_DIGITS));
      if(nsl > PositionGetDouble(POSITION_SL) && nsl < SymbolInfoDouble(s, SYMBOL_BID))
         trade.PositionModify(t, nsl, PositionGetDouble(POSITION_TP));
      return;
   }
}

void Process()
{
   static bool busy = false; // OnTick e OnTimer não se sobrepõem
   if(busy) return;
   busy = true;
   if(RiskGuard())
      for(int i = 0; i < ArraySize(syms); i++)
      {
         if(!SessionOpen(syms[i])) continue;     // fechado: não gasta o sinal nem a saída, tenta no próximo tick
         datetime bar = iTime(syms[i], InpTF, 0);
         if(bar != 0 && bar != lastBar[i]) { lastBar[i] = bar; Manage(i); Scan(i); }
         TryEntry(i);
      }
   else ArrayInitialize(trigPrice, 0);
   busy = false;
}
//+------------------------------------------------------------------+
