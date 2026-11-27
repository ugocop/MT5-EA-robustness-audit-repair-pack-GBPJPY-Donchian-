//+------------------------------------------------------------------+
//|                                                  RiskManager.mqh |
//|   Risk-% sizing, daily max loss, max trades per day              |
//+------------------------------------------------------------------+
#ifndef GDR_RISKMANAGER_MQH
#define GDR_RISKMANAGER_MQH

#include "Utils.mqh"

class CRiskManager
  {
private:
   string            m_symbol;
   ulong             m_magic;
   double            m_riskPct;
   double            m_dailyLossPct;
   int               m_maxTrades;

   datetime          m_sodDate;      // server date the SOD equity belongs to
   double            m_sodEquity;
   datetime          m_lockDate;     // server date on which the daily loss was hit

   string            m_gvPrefix;

   void              Save(void)
     {
      GlobalVariableSet(m_gvPrefix + "SOD_DATE", (double)m_sodDate);
      GlobalVariableSet(m_gvPrefix + "SOD_EQUITY", m_sodEquity);
      GlobalVariableSet(m_gvPrefix + "LOCK_DATE", (double)m_lockDate);
      if(!GdrIsTester())
         GlobalVariablesFlush();
     }

   void              Load(void)
     {
      if(GlobalVariableCheck(m_gvPrefix + "SOD_DATE"))
         m_sodDate = (datetime)(long)GlobalVariableGet(m_gvPrefix + "SOD_DATE");
      if(GlobalVariableCheck(m_gvPrefix + "SOD_EQUITY"))
         m_sodEquity = GlobalVariableGet(m_gvPrefix + "SOD_EQUITY");
      if(GlobalVariableCheck(m_gvPrefix + "LOCK_DATE"))
         m_lockDate = (datetime)(long)GlobalVariableGet(m_gvPrefix + "LOCK_DATE");
     }

public:
                     CRiskManager(void) : m_symbol(""), m_magic(0), m_riskPct(0.0), m_dailyLossPct(0.0),
                     m_maxTrades(0), m_sodDate(0), m_sodEquity(0.0), m_lockDate(0), m_gvPrefix("") {}

   bool              Init(const string symbol, const ulong magic, const double riskPct,
                          const double dailyLossPct, const int maxTrades)
     {
      m_symbol       = symbol;
      m_magic        = magic;
      m_riskPct      = riskPct;
      m_dailyLossPct = dailyLossPct;
      m_maxTrades    = maxTrades;
      m_gvPrefix     = StringFormat("GDR_%I64u_%s_", magic, symbol);

      Load();
      datetime today = GdrDayStart(TimeCurrent());
      if(m_sodDate != today || m_sodEquity <= 0.0)
        {
         m_sodDate   = today;
         m_sodEquity = AccountInfoDouble(ACCOUNT_EQUITY);
         Save();
         GdrLog("Risk", StringFormat("start-of-day equity set to %.2f for %s",
                                     m_sodEquity, TimeToString(today, TIME_DATE)));
        }
      else
         GdrLog("Risk", StringFormat("restored start-of-day equity %.2f for %s%s",
                                     m_sodEquity, TimeToString(today, TIME_DATE),
                                     IsDailyLocked() ? " (daily loss lock active)" : ""));
      return(true);
     }

   //--- Call on every tick. Returns true on the tick the daily loss limit is hit.
   bool              Update(void)
     {
      datetime today  = GdrDayStart(TimeCurrent());
      double   equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(today != m_sodDate)
        {
         m_sodDate   = today;
         m_sodEquity = equity;
         Save();
         GdrLog("Risk", StringFormat("new server day %s, start-of-day equity %.2f",
                                     TimeToString(today, TIME_DATE), m_sodEquity));
        }
      if(IsDailyLocked())
         return(false);

      double lossFloor = m_sodEquity * (1.0 - m_dailyLossPct / 100.0);
      if(equity <= lossFloor)
        {
         m_lockDate = today;
         Save();
         GdrLog("Risk", StringFormat("DAILY LOSS LIMIT hit: equity %.2f <= %.2f (SOD %.2f, %.2f%%). "
                                     "Closing positions, no new entries until next server day",
                                     equity, lossFloor, m_sodEquity, m_dailyLossPct));
         return(true);
        }
      return(false);
     }

   bool              IsDailyLocked(void) const
     {
      return(m_lockDate != 0 && m_lockDate == GdrDayStart(TimeCurrent()));
     }

   double            StartOfDayEquity(void) const { return(m_sodEquity); }

   //--- Entry deals of this EA on this symbol since server midnight
   int               TradesToday(void) const
     {
      datetime from = GdrDayStart(TimeCurrent());
      if(!HistorySelect(from, TimeCurrent() + 60))
         return(m_maxTrades);   // fail closed
      int count = 0;
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
        {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0)
            continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != m_symbol)
            continue;
         if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != m_magic)
            continue;
         if(HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN)
            count++;
        }
      return(count);
     }

   bool              MaxTradesReached(int &tradesToday) const
     {
      tradesToday = TradesToday();
      return(tradesToday >= m_maxTrades);
     }

   //--- Lots from current equity and SL distance only; no previous lot is stored,
   //--- so a loss can never scale the next position up.
   //--- Returns 0 when the minimum volume would exceed the risk budget.
   double            CalcLots(const int dir, const double entry, const double slDist) const
     {
      double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney = equity * m_riskPct / 100.0;
      double slPrice   = (dir > 0) ? entry - slDist : entry + slDist;
      ENUM_ORDER_TYPE type = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

      double lossPerLot = 0.0;
      double profit     = 0.0;
      if(OrderCalcProfit(type, m_symbol, 1.0, entry, slPrice, profit))
         lossPerLot = MathAbs(profit);
      if(lossPerLot <= 0.0)
        {
         double tickSize  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
         double tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
         if(tickSize > 0.0)
            lossPerLot = slDist / tickSize * tickValue;
        }
      if(lossPerLot <= 0.0)
        {
         GdrLog("Risk", "cannot value 1 lot at the stop, skipping");
         return(0.0);
        }

      double step   = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      double minVol = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double maxVol = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      if(step <= 0.0)
         step = minVol;

      double raw  = riskMoney / lossPerLot;
      double lots = MathFloor(raw / step + 1e-9) * step;
      while(lots > 0.0 && lots * lossPerLot > riskMoney + 1e-6)
         lots -= step;
      if(lots > maxVol)
         lots = MathFloor(maxVol / step + 1e-9) * step;

      int volDigits = (int)MathMax(0.0, MathCeil(-MathLog10(step) - 1e-9));
      lots = NormalizeDouble(lots, volDigits);

      GdrLog("Risk", StringFormat("sizing: equity %.2f x %.2f%% = risk %.2f | SL dist %s | loss/lot %.2f | raw %.4f -> lots %s (step %s, min %s, max %s) | risk used %.2f",
                                  equity, m_riskPct, riskMoney,
                                  DoubleToString(slDist, (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS)),
                                  lossPerLot, raw, DoubleToString(lots, volDigits),
                                  DoubleToString(step, volDigits), DoubleToString(minVol, volDigits),
                                  DoubleToString(maxVol, volDigits), lots * lossPerLot));

      if(lots < minVol - 1e-9)
        {
         GdrLog("Risk", StringFormat("minimum volume %s would exceed the risk budget, skipping",
                                     DoubleToString(minVol, volDigits)));
         return(0.0);
        }
      return(lots);
     }
  };

#endif
//+------------------------------------------------------------------+
