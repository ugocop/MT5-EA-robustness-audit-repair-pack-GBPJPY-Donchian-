//+------------------------------------------------------------------+
//|                                  GBPJPY_Donchian_AsReceived.mq5  |
//|            Donchian channel breakout for GBPJPY H1               |
//+------------------------------------------------------------------+
#property copyright "Client EA"
#property version   "1.00"
#property description "Donchian breakout. Buys a break of the channel high, sells a break of the channel low."

#include <Trade\Trade.mqh>

input double InpLots           = 0.10;  // Lot size
input int    InpDonchianPeriod = 20;    // Donchian period (bars)
input int    InpSlPips         = 20;    // Stop loss (pips)
input int    InpTpPips         = 20;    // Take profit (pips)
input bool   InpMartingale     = true;  // Double the lot after a losing trade

CTrade   trade;
datetime lastTradeBar = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   // magic number is left at 0 so the EA also sees manual trades
   trade.SetDeviationInPoints(30);
   trade.LogLevel(LOG_LEVEL_NO);   // keep the journal clean
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Lot for the next trade                                           |
//+------------------------------------------------------------------+
double GetLots()
  {
   double lots = InpLots;
   if(!InpMartingale)
      return(lots);

   // look at the last closed trade, double it if it lost
   if(HistorySelect(0, TimeCurrent()))
     {
      int total = HistoryDealsTotal();
      for(int i = total - 1; i >= 0; i--)
        {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0)
            continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol)
            continue;
         if(HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT)
            continue;
         double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                         + HistoryDealGetDouble(ticket, DEAL_SWAP)
                         + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         if(profit < 0)
            lots = HistoryDealGetDouble(ticket, DEAL_VOLUME) * 2.0;
         break;
        }
     }
   return(lots);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   datetime barTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(barTime == lastTradeBar)
      return;                                   // one trade per bar

   // Donchian channel over the last N bars
   int hiIdx = iHighest(_Symbol, PERIOD_CURRENT, MODE_HIGH, InpDonchianPeriod, 0);
   int loIdx = iLowest(_Symbol, PERIOD_CURRENT, MODE_LOW, InpDonchianPeriod, 0);
   if(hiIdx < 0 || loIdx < 0)
      return;
   double upper = iHigh(_Symbol, PERIOD_CURRENT, hiIdx);
   double lower = iLow(_Symbol, PERIOD_CURRENT, loIdx);

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   bool buySignal  = (bid >= upper);
   bool sellSignal = (bid <= lower);
   if(buySignal && sellSignal)
      return;

   if(buySignal)
     {
      double lots = GetLots();
      double sl = ask - InpSlPips * _Point;
      double tp = ask + InpTpPips * _Point;
      Print("Buy signal: bid ", DoubleToString(bid, _Digits), " channel high ", DoubleToString(upper, _Digits),
            " lots ", DoubleToString(lots, 2));
      trade.Buy(lots, _Symbol, ask, sl, tp, "Donchian buy");
      lastTradeBar = barTime;
     }
   else if(sellSignal)
     {
      double lots = GetLots();
      double sl = bid + InpSlPips * _Point;
      double tp = bid - InpTpPips * _Point;
      Print("Sell signal: bid ", DoubleToString(bid, _Digits), " channel low ", DoubleToString(lower, _Digits),
            " lots ", DoubleToString(lots, 2));
      trade.Sell(lots, _Symbol, bid, sl, tp, "Donchian sell");
      lastTradeBar = barTime;
     }
  }
//+------------------------------------------------------------------+
