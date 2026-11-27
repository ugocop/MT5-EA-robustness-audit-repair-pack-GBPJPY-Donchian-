//+------------------------------------------------------------------+
//|                                                TradeExecutor.mqh |
//|   Order send / modify / close with retcode logging               |
//+------------------------------------------------------------------+
#ifndef GDR_TRADEEXECUTOR_MQH
#define GDR_TRADEEXECUTOR_MQH

#include <Trade\Trade.mqh>
#include "Utils.mqh"

class CTradeExecutor
  {
private:
   CTrade            m_trade;
   string            m_symbol;
   ulong             m_magic;
   int               m_digits;

   bool              IsRetryable(const uint rc) const
     {
      return(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_TIMEOUT);
     }

   bool              IsDone(const uint rc) const
     {
      return(rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
     }

   string            Px(const double price) const { return(DoubleToString(price, m_digits)); }

   string            ResultText(void)
     {
      return(StringFormat("retcode %u (%s)", m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription()));
     }

   //--- Market fills can differ from the requested price; re-anchor SL/TP on the fill.
   void              AnchorStopsToFill(const int dir, const double requested, const double slDist, const double tpDist)
     {
      double fill = m_trade.ResultPrice();
      double tick = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      if(fill <= 0.0 || MathAbs(fill - requested) < tick * 0.5)
         return;
      ulong ticket = m_trade.ResultOrder();
      if(!PositionSelectByTicket(ticket))
         return;
      double sl = GdrRoundToTick(m_symbol, dir > 0 ? fill - slDist : fill + slDist);
      double tp = GdrRoundToTick(m_symbol, dir > 0 ? fill + tpDist : fill - tpDist);
      bool ok = m_trade.PositionModify(ticket, sl, tp);
      GdrLog("Trade", StringFormat("modify #%I64u to fill %s: SL %s TP %s -> %s%s",
                                   ticket, Px(fill), Px(sl), Px(tp), ResultText(), ok ? "" : " FAILED"));
     }

public:
                     CTradeExecutor(void) : m_symbol(""), m_magic(0), m_digits(0) {}

   bool              Init(const string symbol, const ulong magic, const ulong deviationPoints)
     {
      m_symbol = symbol;
      m_magic  = magic;
      m_digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      m_trade.SetExpertMagicNumber(magic);
      m_trade.SetDeviationInPoints(deviationPoints);
      m_trade.SetTypeFillingBySymbol(symbol);
      m_trade.SetMarginMode();
      m_trade.LogLevel(LOG_LEVEL_NO);   // every result is logged below with its retcode
      return(true);
     }

   int               PositionsCount(void) const
     {
      int count = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) == m_symbol &&
            (ulong)PositionGetInteger(POSITION_MAGIC) == m_magic)
            count++;
        }
      return(count);
     }

   //--- Broker minimum distance for SL/TP from the current price, in price units
   double            MinStopDistance(void) const
     {
      double point  = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      long   stops  = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);
      long   freeze = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      return((double)MathMax(stops, freeze) * point);
     }

   //--- Widen the ATR stop to the broker minimum (plus one tick) when needed
   double            ApplyMinStop(const double slDist) const
     {
      double minDist = MinStopDistance();
      if(minDist <= 0.0 || slDist > minDist)
         return(slDist);
      double tick = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      double widened = minDist + tick;
      GdrLog("Trade", StringFormat("ATR stop %s below broker minimum %s, widened to %s (TP follows the widened stop)",
                                   Px(slDist), Px(minDist), Px(widened)));
      return(widened);
     }

   bool              Open(const int dir, const double lots, const double slDist, const double rr, const string comment)
     {
      double tpDist = slDist * rr;
      for(int attempt = 1; attempt <= 2; attempt++)
        {
         double price = (dir > 0) ? SymbolInfoDouble(m_symbol, SYMBOL_ASK) : SymbolInfoDouble(m_symbol, SYMBOL_BID);
         double sl = GdrRoundToTick(m_symbol, dir > 0 ? price - slDist : price + slDist);
         double tp = GdrRoundToTick(m_symbol, dir > 0 ? price + tpDist : price - tpDist);

         bool sent = (dir > 0) ? m_trade.Buy(lots, m_symbol, price, sl, tp, comment)
                     : m_trade.Sell(lots, m_symbol, price, sl, tp, comment);
         uint rc = m_trade.ResultRetcode();
         GdrLog("Trade", StringFormat("send %s %.2f @ %s SL %s TP %s (attempt %d) -> %s, deal #%I64u fill %s",
                                      GdrDirText(dir), lots, Px(price), Px(sl), Px(tp), attempt,
                                      ResultText(), m_trade.ResultDeal(), Px(m_trade.ResultPrice())));
         if(sent && IsDone(rc))
           {
            AnchorStopsToFill(dir, price, slDist, tpDist);
            return(true);
           }
         if(attempt == 1 && IsRetryable(rc))
            continue;
         break;
        }
      GdrLog("Trade", "entry skipped after failed send");
      return(false);
     }

   //--- Close every position of this EA on this symbol
   int               CloseAll(const string reason)
     {
      int closed = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != m_magic)
            continue;
         for(int attempt = 1; attempt <= 2; attempt++)
           {
            bool ok = m_trade.PositionClose(ticket);
            uint rc = m_trade.ResultRetcode();
            GdrLog("Trade", StringFormat("close #%I64u (%s, attempt %d) -> %s",
                                         ticket, reason, attempt, ResultText()));
            if(ok && IsDone(rc))
              {
               closed++;
               break;
              }
            if(!IsRetryable(rc))
               break;
           }
        }
      return(closed);
     }
  };

#endif
//+------------------------------------------------------------------+
