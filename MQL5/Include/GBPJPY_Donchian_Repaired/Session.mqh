//+------------------------------------------------------------------+
//|                                                      Session.mqh |
//|   London session window and Friday rules, all in GMT             |
//+------------------------------------------------------------------+
#ifndef GDR_SESSION_MQH
#define GDR_SESSION_MQH

#include "Utils.mqh"

class CSessionFilter
  {
private:
   int               m_gmtOffsetHours;   // hours added to server time to get GMT
   bool              m_useSession;
   int               m_startMin;         // inclusive
   int               m_endMin;           // exclusive
   int               m_fridayNoNewMin;
   int               m_fridayCloseMin;

   int               MinuteOfDay(const MqlDateTime &dt) const { return(dt.hour * 60 + dt.min); }

public:
                     CSessionFilter(void) : m_gmtOffsetHours(0), m_useSession(true),
                     m_startMin(0), m_endMin(0), m_fridayNoNewMin(0), m_fridayCloseMin(0) {}

   bool              Init(const int gmtOffsetHours, const bool useSession,
                          const string sessionStart, const string sessionEnd,
                          const string fridayNoNew, const string fridayClose)
     {
      m_gmtOffsetHours = gmtOffsetHours;
      m_useSession     = useSession;
      if(gmtOffsetHours < -12 || gmtOffsetHours > 14)
        {
         GdrLog("Init", StringFormat("InpServerGmtOffset %d is outside -12..14", gmtOffsetHours));
         return(false);
        }
      if(!GdrParseHHMM(sessionStart, m_startMin) || !GdrParseHHMM(sessionEnd, m_endMin))
        {
         GdrLog("Init", "Session start/end must be HH:MM");
         return(false);
        }
      if(m_startMin == m_endMin)
        {
         GdrLog("Init", "Session start and end are equal");
         return(false);
        }
      if(!GdrParseHHMM(fridayNoNew, m_fridayNoNewMin) || !GdrParseHHMM(fridayClose, m_fridayCloseMin))
        {
         GdrLog("Init", "Friday times must be HH:MM");
         return(false);
        }
      if(m_fridayCloseMin < m_fridayNoNewMin)
        {
         GdrLog("Init", "Friday close must not be earlier than Friday no-new-entries time");
         return(false);
        }
      return(true);
     }

   datetime          ToGmt(const datetime serverTime) const
     {
      return(serverTime + (datetime)(m_gmtOffsetHours * 3600));
     }

   //--- From Friday close until Monday 00:00 GMT: flat and no entries.
   //--- Derived from the clock, so it survives a reattach without stored state.
   bool              IsWeekendLock(const datetime serverTime) const
     {
      MqlDateTime dt;
      TimeToStruct(ToGmt(serverTime), dt);
      if(dt.day_of_week == 6 || dt.day_of_week == 0)
         return(true);
      return(dt.day_of_week == 5 && MinuteOfDay(dt) >= m_fridayCloseMin);
     }

   //--- Entry gate. reason is filled when entries are blocked.
   bool              EntryAllowed(const datetime serverTime, string &reason) const
     {
      MqlDateTime dt;
      datetime gmt = ToGmt(serverTime);
      TimeToStruct(gmt, dt);
      int minute = MinuteOfDay(dt);

      if(IsWeekendLock(serverTime))
        {
         reason = StringFormat("weekend lock (GMT %s)", TimeToString(gmt, TIME_DATE | TIME_MINUTES));
         return(false);
        }
      if(dt.day_of_week == 5 && minute >= m_fridayNoNewMin)
        {
         reason = StringFormat("Friday no new entries after %s GMT (GMT %s)",
                               GdrMinutesToText(m_fridayNoNewMin), TimeToString(gmt, TIME_DATE | TIME_MINUTES));
         return(false);
        }
      if(m_useSession)
        {
         bool inside = (m_startMin < m_endMin)
                       ? (minute >= m_startMin && minute < m_endMin)
                       : (minute >= m_startMin || minute < m_endMin);
         if(!inside)
           {
            reason = StringFormat("outside session %s-%s GMT (GMT %s)",
                                  GdrMinutesToText(m_startMin), GdrMinutesToText(m_endMin),
                                  TimeToString(gmt, TIME_DATE | TIME_MINUTES));
            return(false);
           }
        }
      return(true);
     }
  };

#endif
//+------------------------------------------------------------------+
