//+------------------------------------------------------------------+
//|                                   GBPJPY_Donchian_Repaired.mq5   |
//|   Closed-bar Donchian breakout, GBPJPY H1, with risk controls    |
//+------------------------------------------------------------------+
#property copyright "Ugo Coppola"
#property version   "2.00"
#property description "Repaired GBPJPY H1 Donchian breakout: closed-bar signals, ATR stops, risk-% lots,"
#property description "daily loss lock, max trades/day, spread filter, London session, Friday close, one position."
#property description "No martingale, no grid, no recovery lots."

#include <GBPJPY_Donchian_Repaired\Utils.mqh>
#include <GBPJPY_Donchian_Repaired\Session.mqh>
#include <GBPJPY_Donchian_Repaired\Signal.mqh>
#include <GBPJPY_Donchian_Repaired\RiskManager.mqh>
#include <GBPJPY_Donchian_Repaired\TradeExecutor.mqh>

input group "Execution"
input ulong  InpMagic             = 20261127; // Magic number (must not be 0)

input group "Signal"
input int    InpDonchianPeriod    = 20;       // Donchian period (closed bars, shifts 2..1+period)
input int    InpAtrPeriod         = 14;       // ATR period
input double InpSlAtrMult         = 2.0;      // SL distance = ATR(shift 1) x this
input double InpRR                = 1.0;      // TP = (widened) SL distance x this

input group "Risk"
input double InpRiskPercent       = 0.5;      // Risk per trade, % of equity at entry
input double InpDailyLossPercent  = 2.0;      // Daily max loss, % of start-of-day equity
input int    InpMaxTradesPerDay   = 3;        // Max entries per server day
input int    InpMaxSpreadPoints   = 40;       // Max spread in broker points (_Point); 40 = 4.0 pips on 3-digit GBPJPY

input group "Session (GMT)"
input int    InpServerGmtOffset   = 0;        // Hours to add to server time to get GMT (server GMT+2 -> -2)
input bool   InpUseSession        = true;     // Only open new trades inside the session
input string InpSessionStart      = "07:00";  // Session start, GMT, inclusive
input string InpSessionEnd        = "16:00";  // Session end, GMT, exclusive
input string InpFridayNoNew       = "16:00";  // Friday: no new entries from this time, GMT
input string InpFridayClose       = "16:30";  // Friday: close all positions from this time, GMT

CSessionFilter  g_session;
CDonchianSignal g_signal;
CRiskManager    g_risk;
CTradeExecutor  g_exec;

//+------------------------------------------------------------------+
bool ValidateInputs(void)
  {
   bool ok = true;
   if(InpMagic == 0)            { GdrLog("Init", "InpMagic must not be 0"); ok = false; }
   if(InpDonchianPeriod <= 0)   { GdrLog("Init", "InpDonchianPeriod must be > 0"); ok = false; }
   if(InpAtrPeriod <= 0)        { GdrLog("Init", "InpAtrPeriod must be > 0"); ok = false; }
   if(InpSlAtrMult <= 0.0)      { GdrLog("Init", "InpSlAtrMult must be > 0"); ok = false; }
   if(InpRR <= 0.0)             { GdrLog("Init", "InpRR must be > 0"); ok = false; }
   if(InpRiskPercent <= 0.0)    { GdrLog("Init", "InpRiskPercent must be > 0"); ok = false; }
   if(InpDailyLossPercent <= 0.0) { GdrLog("Init", "InpDailyLossPercent must be > 0"); ok = false; }
   if(InpMaxTradesPerDay < 1)   { GdrLog("Init", "InpMaxTradesPerDay must be >= 1"); ok = false; }
   if(InpMaxSpreadPoints < 0)   { GdrLog("Init", "InpMaxSpreadPoints must be >= 0"); ok = false; }
   return(ok);
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   if(_Period != PERIOD_H1)
     {
      GdrLog("Init", StringFormat("this EA runs on H1 only, chart is %s", EnumToString(_Period)));
      return(INIT_FAILED);
     }
   if(StringFind(_Symbol, "GBPJPY") < 0)
      GdrLog("Init", StringFormat("WARNING: symbol %s does not contain GBPJPY; rules were designed for GBPJPY", _Symbol));

   if(!ValidateInputs())
      return(INIT_FAILED);
   if(!g_session.Init(InpServerGmtOffset, InpUseSession, InpSessionStart, InpSessionEnd, InpFridayNoNew, InpFridayClose))
      return(INIT_FAILED);
   if(!g_signal.Init(_Symbol, PERIOD_H1, InpDonchianPeriod, InpAtrPeriod))
      return(INIT_FAILED);
   if(!g_risk.Init(_Symbol, InpMagic, InpRiskPercent, InpDailyLossPercent, InpMaxTradesPerDay))
      return(INIT_FAILED);
   if(!g_exec.Init(_Symbol, InpMagic, 30))
      return(INIT_FAILED);

   GdrLog("Init", StringFormat("%s H1 magic %I64u | Donchian %d ATR %d x%.2f RR %.2f | risk %.2f%% daily loss %.2f%% max trades %d | max spread %d pts | GMT offset %d | session %s %s-%s, Friday %s/%s",
                               _Symbol, InpMagic, InpDonchianPeriod, InpAtrPeriod, InpSlAtrMult, InpRR,
                               InpRiskPercent, InpDailyLossPercent, InpMaxTradesPerDay, InpMaxSpreadPoints,
                               InpServerGmtOffset, InpUseSession ? "on" : "off", InpSessionStart, InpSessionEnd,
                               InpFridayNoNew, InpFridayClose));
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   g_signal.Release();
   GdrLog("Deinit", StringFormat("reason %d", reason));
  }

//+------------------------------------------------------------------+
void SkipSignal(const SDonchianSignal &sig, const string reason)
  {
   GdrLog("Skip", StringFormat("%s signal on bar %s skipped: %s",
                               GdrDirText(sig.dir), TimeToString(sig.barTime, TIME_DATE | TIME_MINUTES), reason));
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   datetime now = TimeCurrent();

   //--- risk state and forced exits run on every tick
   g_risk.Update();
   if(g_risk.IsDailyLocked() && g_exec.PositionsCount() > 0)
      g_exec.CloseAll("daily loss limit");
   if(g_session.IsWeekendLock(now) && g_exec.PositionsCount() > 0)
      g_exec.CloseAll("Friday close");

   //--- new signals only on the first tick of a new H1 bar
   if(!g_signal.IsNewBar())
      return;

   SDonchianSignal sig;
   if(!g_signal.CheckClosedBar(sig) || sig.dir == 0)
      return;

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   GdrLog("Signal", StringFormat("%s on closed bar %s: close %s, channel %s / %s (shifts 2..%d), ATR %s",
                                 GdrDirText(sig.dir), TimeToString(sig.barTime, TIME_DATE | TIME_MINUTES),
                                 DoubleToString(sig.close1, digits), DoubleToString(sig.upper, digits),
                                 DoubleToString(sig.lower, digits), 1 + InpDonchianPeriod,
                                 DoubleToString(sig.atr, digits)));

   string reason = "";
   if(g_risk.IsDailyLocked())
     {
      SkipSignal(sig, "daily loss lock active until next server day");
      return;
     }
   if(!g_session.EntryAllowed(now, reason))
     {
      SkipSignal(sig, reason);
      return;
     }
   int tradesToday = 0;
   if(g_risk.MaxTradesReached(tradesToday))
     {
      SkipSignal(sig, StringFormat("max trades per day reached (%d/%d)", tradesToday, InpMaxTradesPerDay));
      return;
     }
   if(g_exec.PositionsCount() > 0)
     {
      SkipSignal(sig, "a position with this magic is already open");
      return;
     }
   int spread = GdrSpreadPoints(_Symbol);
   if(spread > InpMaxSpreadPoints)
     {
      SkipSignal(sig, StringFormat("spread %d pts > max %d pts", spread, InpMaxSpreadPoints));
      return;
     }

   double slDist = g_exec.ApplyMinStop(sig.atr * InpSlAtrMult);
   double entry  = (sig.dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double lots   = g_risk.CalcLots(sig.dir, entry, slDist);
   if(lots <= 0.0)
     {
      SkipSignal(sig, "lot size is zero after risk sizing");
      return;
     }

   GdrLog("Entry", StringFormat("%s spread %d pts, SL dist %s (%.1f pips), TP dist %s, lots %.2f, trades today %d",
                                GdrDirText(sig.dir), spread, DoubleToString(slDist, digits),
                                slDist / (SymbolInfoDouble(_Symbol, SYMBOL_POINT) * ((digits == 3 || digits == 5) ? 10.0 : 1.0)),
                                DoubleToString(slDist * InpRR, digits), lots, tradesToday));
   g_exec.Open(sig.dir, lots, slDist, InpRR, "GDR " + GdrDirText(sig.dir));
  }
//+------------------------------------------------------------------+
