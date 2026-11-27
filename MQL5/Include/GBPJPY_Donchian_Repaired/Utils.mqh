//+------------------------------------------------------------------+
//|                                                        Utils.mqh |
//|          GBPJPY Donchian Repaired - shared helpers               |
//+------------------------------------------------------------------+
#ifndef GDR_UTILS_MQH
#define GDR_UTILS_MQH

#define GDR_TAG "GDR"

//+------------------------------------------------------------------+
void GdrLog(const string area, const string msg)
  {
   PrintFormat("[%s][%s] %s", GDR_TAG, area, msg);
  }

//+------------------------------------------------------------------+
bool GdrIsTester()
  {
   return(MQLInfoInteger(MQL_TESTER) != 0 || MQLInfoInteger(MQL_OPTIMIZATION) != 0);
  }

//+------------------------------------------------------------------+
//| "HH:MM" -> minutes after midnight. False on malformed input.     |
//+------------------------------------------------------------------+
bool GdrParseHHMM(const string text, int &minutes)
  {
   string parts[];
   if(StringSplit(text, ':', parts) != 2)
      return(false);
   string hh = parts[0];
   string mm = parts[1];
   StringTrimLeft(hh);
   StringTrimRight(hh);
   StringTrimLeft(mm);
   StringTrimRight(mm);
   if(StringLen(hh) < 1 || StringLen(hh) > 2 || StringLen(mm) != 2)
      return(false);
   for(int i = 0; i < StringLen(hh); i++)
      if(StringGetCharacter(hh, i) < '0' || StringGetCharacter(hh, i) > '9')
         return(false);
   for(int i = 0; i < StringLen(mm); i++)
      if(StringGetCharacter(mm, i) < '0' || StringGetCharacter(mm, i) > '9')
         return(false);
   int h = (int)StringToInteger(hh);
   int m = (int)StringToInteger(mm);
   if(h > 23 || m > 59)
      return(false);
   minutes = h * 60 + m;
   return(true);
  }

//+------------------------------------------------------------------+
string GdrMinutesToText(const int minutes)
  {
   return(StringFormat("%02d:%02d", minutes / 60, minutes % 60));
  }

//+------------------------------------------------------------------+
//| Midnight (00:00) of the day that contains t                      |
//+------------------------------------------------------------------+
datetime GdrDayStart(const datetime t)
  {
   return(t - (t % 86400));
  }

//+------------------------------------------------------------------+
//| Round a price to the symbol tick size                            |
//+------------------------------------------------------------------+
double GdrRoundToTick(const string symbol, const double price)
  {
   double tick = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   if(tick <= 0.0)
      return(NormalizeDouble(price, digits));
   return(NormalizeDouble(MathRound(price / tick) * tick, digits));
  }

//+------------------------------------------------------------------+
//| Current spread in broker points (_Point units)                   |
//+------------------------------------------------------------------+
int GdrSpreadPoints(const string symbol)
  {
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   if(point <= 0.0 || ask <= 0.0 || bid <= 0.0)
      return(INT_MAX);
   return((int)MathRound((ask - bid) / point));
  }

//+------------------------------------------------------------------+
string GdrDirText(const int dir)
  {
   if(dir > 0)
      return("BUY");
   if(dir < 0)
      return("SELL");
   return("NONE");
  }

#endif
//+------------------------------------------------------------------+
