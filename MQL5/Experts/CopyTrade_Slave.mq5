//+------------------------------------------------------------------+
//|                                           CopyTrade_Slave.mq5     |
//|  Gan vao tai khoan NHAN COPY. EA nay doc file tin hieu do          |
//|  CopyTrade_Master.mq5 ghi ra (trong Common\Files), map symbol,     |
//|  tinh khoi luong theo ty le, roi mo/dong/sua lenh tuong ung.       |
//+------------------------------------------------------------------+
#property copyright "CopyTrade EA"
#property version   "1.00"
#property description "Slave: doc tin hieu tu Master EA va copy lenh (co map symbol + ty le khoi luong)"

#include <CopyTrade/CopyTradeCommon.mqh>
#include <Trade/Trade.mqh>

enum ENUM_LOT_MODE
{
   LOT_MODE_RATIO = 0,   // Theo ty le so voi khoi luong Master
   LOT_MODE_FIXED = 1    // Khoi luong co dinh cho moi lenh
};

input group "=== Ket noi Master ==="
input string InpMasterID        = "M1";     // Master ID (phai trung voi Master EA)
input string InpSlaveID         = "S1";     // Slave ID (duy nhat cho moi Slave theo doi cung 1 Master)
input int    InpPollIntervalMs  = 300;      // Chu ky doc tin hieu (ms)

input group "=== Map Symbol (khac broker) ==="
input string InpSymbolMap       = "";       // "EURUSD:EURUSD.m,XAUUSD:GOLD" - de trong neu ten trung nhau
input string InpSymbolFilter    = "";       // Chi copy cac symbol Master nay, vd "EURUSD,GBPUSD". De trong = copy tat ca

input group "=== Ty le khoi luong ==="
input ENUM_LOT_MODE InpLotMode  = LOT_MODE_RATIO; // Kieu tinh khoi luong
input double InpCopyRatio       = 1.0;      // Ty le mac dinh (0.5 = copy 1/2 lot cua Master)
input string InpSymbolRatioMap  = "";       // Ty le rieng theo symbol Master, vd "XAUUSD:2,EURUSD:0.5"
input double InpFixedLot        = 0.01;     // Khoi luong co dinh (khi LotMode = FIXED)
input double InpMaxLotPerTrade  = 0;        // Gioi han lot toi da / lenh (0 = khong gioi han)
input int    InpMaxOpenTrades   = 0;        // So lenh mo toi da tren Slave (0 = khong gioi han)

input group "=== Khac ==="
input bool   InpCopySLTP        = true;     // Copy Stop Loss / Take Profit tu Master
input ulong  InpMagicNumber     = 990001;   // Magic number rieng cho lenh cua Slave EA
input int    InpSlippagePoints  = 30;       // Truot gia cho phep (points)

input group "=== Dashboard web ==="
input bool   InpAllowRemoteControl = true;  // Cho phep dashboard web doi ty le / pause / dong tat ca

CTrade trade;

string g_symbolMapKeys[];
string g_symbolMapValues[];
string g_ratioMapKeys[];
string g_ratioMapValues[];
string g_symbolFilter[];

string g_commentPrefix; // "CT" + MasterID + "#"

double g_effectiveRatio = 1.0; // InpCopyRatio, co the bi ghi de boi file config tu dashboard
bool   g_paused         = false; // true = tam dung mo lenh moi (dashboard dieu khien)
long   g_lastCloseAllTs = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   if(StringLen(InpMasterID) == 0)
   {
      Alert("CopyTrade Slave: MasterID khong duoc de trong");
      return INIT_PARAMETERS_INCORRECT;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);

   CT_ParsePairList(InpSymbolMap, g_symbolMapKeys, g_symbolMapValues);
   CT_ParsePairList(InpSymbolRatioMap, g_ratioMapKeys, g_ratioMapValues);

   ArrayResize(g_symbolFilter, 0);
   if(StringLen(InpSymbolFilter) > 0)
      StringSplit(InpSymbolFilter, ',', g_symbolFilter);

   g_commentPrefix  = "CT" + InpMasterID + "#";
   g_effectiveRatio = InpCopyRatio;
   g_paused         = false;

   // "Peek" lenh close-all dang co san trong file de khong replay lenh cu khi EA vua khoi dong lai
   g_lastCloseAllTs = CT_PeekCloseAllTs(CT_SlaveCmdFileName(InpMasterID, InpSlaveID));

   // Reset file config ve mac dinh cua EA (ratio=InpCopyRatio, paused=0). Neu khong lam vay,
   // 1 Slave moi gan/gan lai voi cung InpSlaveID se vo tinh "thua ke" ratio/paused cu do
   // dashboard ghi tu lan chay truoc (vd dang paused=1 tu lenh "Dong tat ca" cu), gay nham lan.
   ResetRemoteConfig();

   EventSetMillisecondTimer((int)MathMax(InpPollIntervalMs, 50));

   PrintFormat("CopyTrade Slave [%s] dang theo doi Master [%s]. LotMode=%s, Ratio=%.2f, CopySLTP=%s",
               InpSlaveID, InpMasterID,
               (InpLotMode == LOT_MODE_RATIO ? "RATIO" : "FIXED"),
               InpCopyRatio, (InpCopySLTP ? "true" : "false"));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
}

//+------------------------------------------------------------------+
void OnTimer()
{
   ApplyRemoteConfig();

   if(InpAllowRemoteControl && CT_CheckCloseAllCommand(CT_SlaveCmdFileName(InpMasterID, InpSlaveID), g_lastCloseAllTs))
      CloseAllManagedPositions();

   SPositionSignal masterPositions[];
   bool masterOnline = ReadSignalFile(InpMasterID, masterPositions);

   ulong trackedMasterTicket[];
   ulong trackedSlaveTicket[];
   BuildSlaveTrackingMap(trackedMasterTicket, trackedSlaveTicket);

   int openCount = ArraySize(trackedSlaveTicket);

   if(masterOnline)
   {
      //--- 1) Mo lenh moi (neu khong bi pause) / cap nhat SL-TP cho lenh da copy
      for(int i = 0; i < ArraySize(masterPositions); i++)
      {
         SPositionSignal sig = masterPositions[i];

         int idx = FindIndex(trackedMasterTicket, sig.ticket);
         if(idx >= 0)
         {
            if(InpCopySLTP)
               SyncSLTP(trackedSlaveTicket[idx], sig);
            continue;
         }

         if(g_paused)
            continue;

         if(!PassSymbolFilter(sig.symbol))
            continue;

         if(InpMaxOpenTrades > 0 && openCount >= InpMaxOpenTrades)
         {
            PrintFormat("CopyTrade Slave: da dat gioi han %d lenh mo, bo qua ticket Master #%I64u", InpMaxOpenTrades, sig.ticket);
            continue;
         }

         if(OpenMirrorTrade(sig))
            openCount++;
      }

      //--- 2) Dong lenh Slave khi lenh Master tuong ung da dong
      for(int i = 0; i < ArraySize(trackedMasterTicket); i++)
      {
         if(FindMasterIndex(masterPositions, trackedMasterTicket[i]) < 0)
         {
            if(trade.PositionClose(trackedSlaveTicket[i]))
               PrintFormat("CopyTrade Slave: da dong lenh #%I64u (Master #%I64u da dong)", trackedSlaveTicket[i], trackedMasterTicket[i]);
            else
               PrintFormat("CopyTrade Slave: dong lenh #%I64u that bai, loi=%d", trackedSlaveTicket[i], GetLastError());
         }
      }
   }

   WriteStatusFile();
}

//+------------------------------------------------------------------+
//| Ghi de file config ve mac dinh cua EA (goi 1 lan luc OnInit) -    |
//| dam bao Slave moi gan/gan lai luon bat dau tu InpCopyRatio va     |
//| khong bi paused, bat ke file config cu con sot lai gi.            |
//+------------------------------------------------------------------+
void ResetRemoteConfig()
{
   string finalName = CT_SlaveConfigFileName(InpMasterID, InpSlaveID);
   string tmpName   = finalName + ".tmp";

   int h = FileOpen(tmpName, FILE_WRITE | FILE_TXT | FILE_COMMON | FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("CopyTrade Slave: khong mo duoc file tam %s, loi=%d", tmpName, GetLastError());
      return;
   }

   FileWriteString(h, StringFormat("ratio=%.2f\r\npaused=0\r\n", InpCopyRatio));
   FileClose(h);

   if(!CT_MoveFileWithRetry(tmpName, finalName))
      PrintFormat("CopyTrade Slave: khong the reset file config, loi=%d", GetLastError());
}

//+------------------------------------------------------------------+
//| Doc file config do dashboard web ghi (ratio / paused), ap dung    |
//| ngay lap tuc ma khong can restart EA                              |
//+------------------------------------------------------------------+
void ApplyRemoteConfig()
{
   g_effectiveRatio = InpCopyRatio;
   g_paused         = false;

   if(!InpAllowRemoteControl)
      return;

   string keys[], values[];
   if(!CT_ReadKeyValueFile(CT_SlaveConfigFileName(InpMasterID, InpSlaveID), keys, values))
      return;

   g_effectiveRatio = CT_LookupDouble(keys, values, "ratio", InpCopyRatio);
   g_paused         = (CT_LookupString(keys, values, "paused", "0") == "1");
}

//+------------------------------------------------------------------+
//| Dong toan bo vi tri hien do Slave EA nay quan ly (theo lenh web)  |
//+------------------------------------------------------------------+
void CloseAllManagedPositions()
{
   ulong trackedMasterTicket[];
   ulong trackedSlaveTicket[];
   BuildSlaveTrackingMap(trackedMasterTicket, trackedSlaveTicket);

   for(int i = 0; i < ArraySize(trackedSlaveTicket); i++)
   {
      if(trade.PositionClose(trackedSlaveTicket[i]))
         PrintFormat("CopyTrade Slave: da dong lenh #%I64u theo lenh tu dashboard", trackedSlaveTicket[i]);
      else
         PrintFormat("CopyTrade Slave: dong lenh #%I64u that bai, loi=%d", trackedSlaveTicket[i], GetLastError());
   }
}

//+------------------------------------------------------------------+
//| Ghi trang thai hien tai (vi tri, so du, ty le, pause) ra file de  |
//| dashboard web doc va hien thi                                     |
//+------------------------------------------------------------------+
void WriteStatusFile()
{
   string finalName = CT_SlaveStatusFileName(InpMasterID, InpSlaveID);
   string tmpName   = finalName + ".tmp";

   int h = FileOpen(tmpName, FILE_WRITE | FILE_TXT | FILE_COMMON | FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("CopyTrade Slave: khong mo duoc file tam %s, loi=%d", tmpName, GetLastError());
      return;
   }

   FileWriteString(h, StringFormat("HEADER;%s;%s;%I64d;%.2f;%.2f;%.2f;%.2f;%d;%I64d\r\n",
                                    InpMasterID, InpSlaveID,
                                    (long)AccountInfoInteger(ACCOUNT_LOGIN),
                                    AccountInfoDouble(ACCOUNT_BALANCE),
                                    AccountInfoDouble(ACCOUNT_EQUITY),
                                    CT_ComputeDailyPL(InpMagicNumber),
                                    g_effectiveRatio,
                                    (g_paused ? 1 : 0),
                                    (long)TimeCurrent()));

   ulong trackedMasterTicket[];
   ulong trackedSlaveTicket[];
   BuildSlaveTrackingMap(trackedMasterTicket, trackedSlaveTicket);

   for(int i = 0; i < ArraySize(trackedSlaveTicket); i++)
   {
      ulong ticket = trackedSlaveTicket[i];
      if(!PositionSelectByTicket(ticket))
         continue;

      string line = StringFormat("POS;%I64u;%I64u;%s;%d;%.2f;%.5f;%.5f;%.5f;%.2f;%s\r\n",
                                  ticket,
                                  trackedMasterTicket[i],
                                  PositionGetString(POSITION_SYMBOL),
                                  (int)PositionGetInteger(POSITION_TYPE),
                                  PositionGetDouble(POSITION_VOLUME),
                                  PositionGetDouble(POSITION_PRICE_OPEN),
                                  PositionGetDouble(POSITION_SL),
                                  PositionGetDouble(POSITION_TP),
                                  PositionGetDouble(POSITION_PROFIT),
                                  PositionGetString(POSITION_COMMENT));
      FileWriteString(h, line);
   }

   FileClose(h);

   if(!CT_MoveFileWithRetry(tmpName, finalName))
      PrintFormat("CopyTrade Slave: khong the thay the file status sau nhieu lan thu, loi=%d", GetLastError());
}

//+------------------------------------------------------------------+
//| Doc file tin hieu cua Master, tra ve mang cac vi tri dang mo      |
//+------------------------------------------------------------------+
bool ReadSignalFile(const string masterId, SPositionSignal &out[])
{
   ArrayResize(out, 0);
   string fileName = CT_SignalFileName(masterId);

   int h = FileOpen(fileName, FILE_READ | FILE_TXT | FILE_COMMON | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE)
      return false;

   int count = 0;
   while(!FileIsEnding(h))
   {
      string line = FileReadString(h);
      if(StringLen(line) == 0)
         continue;

      string parts[];
      int n = StringSplit(line, ';', parts);
      if(n < 1)
         continue;

      if(parts[0] == "POS" && n >= 10)
      {
         SPositionSignal sig;
         sig.ticket  = (ulong)StringToInteger(parts[1]);
         sig.symbol  = parts[2];
         sig.type    = (long)StringToInteger(parts[3]);
         sig.volume  = StringToDouble(parts[4]);
         sig.price   = StringToDouble(parts[5]);
         sig.sl      = StringToDouble(parts[6]);
         sig.tp      = StringToDouble(parts[7]);
         sig.magic   = (long)StringToInteger(parts[8]);
         sig.comment = parts[9];

         ArrayResize(out, count + 1);
         out[count] = sig;
         count++;
      }
   }

   FileClose(h);
   return true;
}

//+------------------------------------------------------------------+
//| Quet cac vi tri hien co cua Slave da duoc EA nay mo (magic +      |
//| comment prefix), tach masterTicket tu comment                    |
//+------------------------------------------------------------------+
void BuildSlaveTrackingMap(ulong &masterTickets[], ulong &slaveTickets[])
{
   ArrayResize(masterTickets, 0);
   ArrayResize(slaveTickets, 0);

   int total = PositionsTotal();
   int count = 0;
   for(int i = 0; i < total; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if((long)PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
         continue;

      string comment = PositionGetString(POSITION_COMMENT);
      if(StringFind(comment, g_commentPrefix) != 0)
         continue;

      string ticketStr = StringSubstr(comment, StringLen(g_commentPrefix));
      ulong masterTicket = (ulong)StringToInteger(ticketStr);
      if(masterTicket == 0)
         continue;

      ArrayResize(masterTickets, count + 1);
      ArrayResize(slaveTickets, count + 1);
      masterTickets[count] = masterTicket;
      slaveTickets[count]  = ticket;
      count++;
   }
}

int FindIndex(const ulong &arr[], ulong value)
{
   for(int i = 0; i < ArraySize(arr); i++)
      if(arr[i] == value)
         return i;
   return -1;
}

int FindMasterIndex(const SPositionSignal &arr[], ulong masterTicket)
{
   for(int i = 0; i < ArraySize(arr); i++)
      if(arr[i].ticket == masterTicket)
         return i;
   return -1;
}

bool PassSymbolFilter(const string masterSymbol)
{
   int n = ArraySize(g_symbolFilter);
   if(n == 0)
      return true;
   for(int i = 0; i < n; i++)
   {
      string f = g_symbolFilter[i];
      StringTrimLeft(f);
      StringTrimRight(f);
      if(f == masterSymbol)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Map ten symbol ben Master sang ten symbol ben Slave (broker khac) |
//+------------------------------------------------------------------+
string MapSymbol(const string masterSymbol)
{
   return CT_LookupString(g_symbolMapKeys, g_symbolMapValues, masterSymbol, masterSymbol);
}

//+------------------------------------------------------------------+
//| Tinh khoi luong cho lenh Slave theo che do + ty le rieng symbol   |
//+------------------------------------------------------------------+
double ComputeVolume(const string masterSymbol, double masterVolume, const string slaveSymbol)
{
   double volume;
   if(InpLotMode == LOT_MODE_FIXED)
   {
      volume = InpFixedLot;
   }
   else
   {
      double ratio = CT_LookupDouble(g_ratioMapKeys, g_ratioMapValues, masterSymbol, g_effectiveRatio);
      volume = masterVolume * ratio;
   }

   if(InpMaxLotPerTrade > 0 && volume > InpMaxLotPerTrade)
      volume = InpMaxLotPerTrade;

   return CT_NormalizeVolume(slaveSymbol, volume);
}

//+------------------------------------------------------------------+
//| Mo lenh moi tren Slave de mirror 1 vi tri cua Master               |
//+------------------------------------------------------------------+
bool OpenMirrorTrade(const SPositionSignal &sig)
{
   string slaveSymbol = MapSymbol(sig.symbol);

   if(!SymbolSelect(slaveSymbol, true))
   {
      PrintFormat("CopyTrade Slave: khong tim thay symbol '%s' (map tu '%s') tren broker nay, bo qua ticket Master #%I64u",
                  slaveSymbol, sig.symbol, sig.ticket);
      return false;
   }

   double volume = ComputeVolume(sig.symbol, sig.volume, slaveSymbol);
   if(volume <= 0)
   {
      PrintFormat("CopyTrade Slave: khoi luong tinh duoc = 0 cho symbol '%s', bo qua ticket Master #%I64u", slaveSymbol, sig.ticket);
      return false;
   }

   double sl = 0, tp = 0;
   if(InpCopySLTP)
   {
      sl = sig.sl;
      tp = sig.tp;
   }

   string comment = g_commentPrefix + IntegerToString((long)sig.ticket);
   trade.SetTypeFillingBySymbol(slaveSymbol);

   bool ok;
   if(sig.type == POSITION_TYPE_BUY)
      ok = trade.Buy(volume, slaveSymbol, 0, sl, tp, comment);
   else
      ok = trade.Sell(volume, slaveSymbol, 0, sl, tp, comment);

   if(ok)
      PrintFormat("CopyTrade Slave: da mo lenh %s %.2f %s (Master #%I64u -> Slave #%I64u)",
                  (sig.type == POSITION_TYPE_BUY ? "BUY" : "SELL"), volume, slaveSymbol, sig.ticket, trade.ResultOrder());
   else
      PrintFormat("CopyTrade Slave: mo lenh that bai cho Master #%I64u, retcode=%d (%s)",
                  sig.ticket, trade.ResultRetcode(), trade.ResultRetcodeDescription());

   return ok;
}

//+------------------------------------------------------------------+
//| Cap nhat SL/TP cua lenh Slave khi Master thay doi SL/TP           |
//+------------------------------------------------------------------+
void SyncSLTP(ulong slaveTicket, const SPositionSignal &sig)
{
   if(!PositionSelectByTicket(slaveTicket))
      return;

   double curSl = PositionGetDouble(POSITION_SL);
   double curTp = PositionGetDouble(POSITION_TP);

   if(MathAbs(curSl - sig.sl) < _Point && MathAbs(curTp - sig.tp) < _Point)
      return; // khong doi

   if(!trade.PositionModify(slaveTicket, sig.sl, sig.tp))
      PrintFormat("CopyTrade Slave: sua SL/TP lenh #%I64u that bai, loi=%d", slaveTicket, GetLastError());
}
//+------------------------------------------------------------------+
