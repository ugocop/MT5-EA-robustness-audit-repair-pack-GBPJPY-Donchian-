//+------------------------------------------------------------------+
//|                                                       Signal.mqh |
//|   Closed-bar Donchian breakout. Reads shift 1 and older only.    |
//+------------------------------------------------------------------+
#ifndef GDR_SIGNAL_MQH
#define GDR_SIGNAL_MQH

#include "Utils.mqh"

struct SDonchianSignal
  {
   int               dir;        // +1 buy, -1 sell, 0 none
   datetime          barTime;    // open time of the signal bar (shift 1)
   double            close1;
   double            upper;      // highest high of shifts 2..1+period
   double            lower;      // lowest low of shifts 2..1+period
   double            atr;        // ATR of shift 1
  };

class CDonchianSignal
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_tf;
   int               m_period;
   int               m_atrHandle;
   datetime          m_lastBar;

public:
                     CDonchianSignal(void) : m_symbol(""), m_tf(PERIOD_H1), m_period(20),
                     m_atrHandle(INVALID_HANDLE), m_lastBar(0) {}
                    ~CDonchianSignal(void) { Release(); }

   bool              Init(const string symbol, const ENUM_TIMEFRAMES tf, const int period, const int atrPeriod)
     {
      m_symbol = symbol;
      m_tf     = tf;
      m_period = period;
      m_atrHandle = iATR(symbol, tf, atrPeriod);
      if(m_atrHandle == INVALID_HANDLE)
        {
         GdrLog("Init", StringFormat("iATR handle failed, error %d", GetLastError()));
         return(false);
        }
      // the bar that is forming at attach time is never traded
      m_lastBar = iTime(symbol, tf, 0);
      return(true);
     }

   void              Release(void)
     {
      if(m_atrHandle != INVALID_HANDLE)
        {
         IndicatorRelease(m_atrHandle);
         m_atrHandle = INVALID_HANDLE;
        }
     }

   //--- True once, on the first tick of a new bar
   bool              IsNewBar(void)
     {
      datetime t = iTime(m_symbol, m_tf, 0);
      if(t == 0 || t == m_lastBar)
         return(false);
      m_lastBar = t;
      return(true);
     }

   //--- Evaluate the bar that just closed. False if data is not ready.
   bool              CheckClosedBar(SDonchianSignal &sig)
     {
      ZeroMemory(sig);
      double highs[], lows[], closes[], atr[];
      datetime times[];
      if(CopyHigh(m_symbol, m_tf, 2, m_period, highs) != m_period ||
         CopyLow(m_symbol, m_tf, 2, m_period, lows) != m_period ||
         CopyClose(m_symbol, m_tf, 1, 1, closes) != 1 ||
         CopyTime(m_symbol, m_tf, 1, 1, times) != 1 ||
         CopyBuffer(m_atrHandle, 0, 1, 1, atr) != 1)
        {
         GdrLog("Signal", StringFormat("history not ready, error %d", GetLastError()));
         return(false);
        }

      sig.barTime = times[0];
      sig.close1  = closes[0];
      sig.upper   = highs[ArrayMaximum(highs)];
      sig.lower   = lows[ArrayMinimum(lows)];
      sig.atr     = atr[0];

      bool buy  = (sig.close1 > sig.upper);
      bool sell = (sig.close1 < sig.lower);
      if(buy && !sell)
         sig.dir = 1;
      else
         if(sell && !buy)
            sig.dir = -1;
      return(true);
     }
  };

#endif
//+------------------------------------------------------------------+
