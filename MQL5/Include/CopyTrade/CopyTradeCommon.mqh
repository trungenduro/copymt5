//+------------------------------------------------------------------+
//|                                          CopyTradeCommon.mqh      |
//|  Ham va cau truc dung chung cho Master EA / Slave EA              |
//|  Trao doi tin hieu qua file trong thu muc Common (Files\Common)   |
//+------------------------------------------------------------------+
#ifndef __COPYTRADE_COMMON_MQH__
#define __COPYTRADE_COMMON_MQH__

#define CT_FOLDER "CopyTrade\\"

//+------------------------------------------------------------------+
//| Doi ten file tam thanh file chinh, thu lai vai lan neu that bai   |
//| (vd file dang bi 1 process khac doc dung luc rename - hiem gap,   |
//| tu het sau vai chuc ms). Dung cho moi thao tac ghi file dung      |
//| chung giua Master/Slave/dashboard.                                |
//+------------------------------------------------------------------+
bool CT_MoveFileWithRetry(const string tmpName, const string finalName,
                           const int maxRetries = 3, const int retryDelayMs = 15)
{
   for(int attempt = 0; attempt < maxRetries; attempt++)
   {
      if(FileMove(tmpName, FILE_COMMON, finalName, FILE_COMMON | FILE_REWRITE))
         return true;

      if(attempt < maxRetries - 1)
         Sleep(retryDelayMs);
   }
   return false;
}

//--- Ten file tin hieu cua 1 Master, dat trong Common\Files
string CT_SignalFileName(const string masterId)
{
   return CT_FOLDER + masterId + "_signal.csv";
}

//--- Lenh dieu khien tu xa gui cho Master (vd dashboard bam "Dong tat ca")
string CT_MasterCmdFileName(const string masterId)
{
   return CT_FOLDER + masterId + "_master_cmd.txt";
}

//--- File trang thai (vi tri dang mo, so du, ty le hien hanh...) cua 1 Slave
string CT_SlaveStatusFileName(const string masterId, const string slaveId)
{
   return CT_FOLDER + masterId + "_" + slaveId + "_status.csv";
}

//--- File cau hinh do dashboard ghi de len (ratio, paused) de Slave doc moi tick
string CT_SlaveConfigFileName(const string masterId, const string slaveId)
{
   return CT_FOLDER + masterId + "_" + slaveId + "_config.txt";
}

//--- Lenh dieu khien tu xa gui cho 1 Slave cu the
string CT_SlaveCmdFileName(const string masterId, const string slaveId)
{
   return CT_FOLDER + masterId + "_" + slaveId + "_cmd.txt";
}

//--- 1 dong du lieu vi tri (position) doc duoc tu file tin hieu cua Master
struct SPositionSignal
{
   ulong  ticket;
   string symbol;
   long   type;     // POSITION_TYPE_BUY (0) / POSITION_TYPE_SELL (1)
   double volume;
   double price;
   double sl;
   double tp;
   long   magic;
   string comment;
};

//+------------------------------------------------------------------+
//| Tach chuoi dang "A:B,C:D,E:F" thanh 2 mang key[] / value[]        |
//| Dung cho: map symbol (Master:Local) va map ty le theo symbol      |
//+------------------------------------------------------------------+
int CT_ParsePairList(const string inputStr, string &keys[], string &values[])
{
   ArrayResize(keys, 0);
   ArrayResize(values, 0);
   if(StringLen(inputStr) == 0)
      return 0;

   string pairs[];
   int n = StringSplit(inputStr, ',', pairs);
   int count = 0;
   for(int i = 0; i < n; i++)
   {
      string p = pairs[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(StringLen(p) == 0)
         continue;

      string kv[];
      int m = StringSplit(p, ':', kv);
      if(m != 2)
         continue;

      string k = kv[0]; StringTrimLeft(k); StringTrimRight(k);
      string v = kv[1]; StringTrimLeft(v); StringTrimRight(v);
      if(StringLen(k) == 0 || StringLen(v) == 0)
         continue;

      ArrayResize(keys, count + 1);
      ArrayResize(values, count + 1);
      keys[count]   = k;
      values[count] = v;
      count++;
   }
   return count;
}

//--- Tim value (string) theo key, tra ve defaultValue neu khong tim thay
string CT_LookupString(const string &keys[], const string &values[], const string key, const string defaultValue)
{
   int n = ArraySize(keys);
   for(int i = 0; i < n; i++)
      if(keys[i] == key)
         return values[i];
   return defaultValue;
}

//--- Tim value (double) theo key, tra ve defaultValue neu khong tim thay
double CT_LookupDouble(const string &keys[], const string &values[], const string key, const double defaultValue)
{
   int n = ArraySize(keys);
   for(int i = 0; i < n; i++)
      if(keys[i] == key)
         return StringToDouble(values[i]);
   return defaultValue;
}

//--- Chuan hoa khoi luong theo step/min/max cua symbol
double CT_NormalizeVolume(const string symbol, double volume)
{
   double step   = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   double minVol = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);

   if(step <= 0) step = 0.01;
   double steps = MathRound(volume / step);
   double normalized = steps * step;

   if(normalized < minVol) normalized = minVol;
   if(maxVol > 0 && normalized > maxVol) normalized = maxVol;

   int digits = 2;
   if(step < 0.01) digits = 3;
   return NormalizeDouble(normalized, digits);
}

//+------------------------------------------------------------------+
//| Doc file cau hinh dang "key=value" (1 dong / cap), do dashboard   |
//| web ghi de moi lan nguoi dung doi ratio / bat-tat pause           |
//+------------------------------------------------------------------+
bool CT_ReadKeyValueFile(const string fileName, string &keys[], string &values[])
{
   ArrayResize(keys, 0);
   ArrayResize(values, 0);

   int h = FileOpen(fileName, FILE_READ | FILE_TXT | FILE_COMMON | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE)
      return false;

   int count = 0;
   while(!FileIsEnding(h))
   {
      string line = FileReadString(h);
      StringTrimLeft(line);
      StringTrimRight(line);
      if(StringLen(line) == 0)
         continue;

      int eq = StringFind(line, "=");
      if(eq <= 0)
         continue;

      string k = StringSubstr(line, 0, eq);
      string v = StringSubstr(line, eq + 1);
      StringTrimLeft(k); StringTrimRight(k);
      StringTrimLeft(v); StringTrimRight(v);

      ArrayResize(keys, count + 1);
      ArrayResize(values, count + 1);
      keys[count]   = k;
      values[count] = v;
      count++;
   }
   FileClose(h);
   return true;
}

//+------------------------------------------------------------------+
//| Doc timestamp (ms) trong file lenh dang "CLOSE_ALL;<timestamp>"   |
//| Dung de "danh dau da doc" (peek) luc OnInit, tranh replay lenh cu |
//+------------------------------------------------------------------+
long CT_PeekCloseAllTs(const string fileName)
{
   int h = FileOpen(fileName, FILE_READ | FILE_TXT | FILE_COMMON | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE)
      return 0;

   string line = "";
   if(!FileIsEnding(h))
      line = FileReadString(h);
   FileClose(h);

   string parts[];
   int n = StringSplit(line, ';', parts);
   if(n < 2 || parts[0] != "CLOSE_ALL")
      return 0;

   return (long)StringToInteger(parts[1]);
}

//+------------------------------------------------------------------+
//| Kiem tra file lenh co lenh CLOSE_ALL moi (timestamp > lastTs)     |
//| khong. Neu co, cap nhat lastTs va tra ve true (EA se thuc thi).   |
//+------------------------------------------------------------------+
bool CT_CheckCloseAllCommand(const string fileName, long &lastProcessedTs)
{
   long ts = CT_PeekCloseAllTs(fileName);
   if(ts <= 0 || ts <= lastProcessedTs)
      return false;

   lastProcessedTs = ts;
   return true;
}

//+------------------------------------------------------------------+
//| Lai/lo trong ngay = tong lai/lo cac deal mua/ban da dong hom nay   |
//| (server time) + lai/lo tha noi hien tai cua cac lenh dang mo.      |
//| magicFilter = 0: tinh toan bo tai khoan (dung cho Master).         |
//| magicFilter != 0: chi tinh deal/lenh co magic tuong ung (dung cho  |
//| Slave, de khong lan lenh tay/EA khac tren cung tai khoan).         |
//+------------------------------------------------------------------+
double CT_ComputeDailyPL(const ulong magicFilter)
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime dayStart = StructToTime(dt);

   double realizedToday = 0;
   if(HistorySelect(dayStart, TimeCurrent()))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong dealTicket = HistoryDealGetTicket(i);
         if(dealTicket == 0)
            continue;

         // Chi tinh deal mua/ban thuc su - bo qua nap/rut tien, credit,... (DEAL_TYPE_BALANCE v.v.)
         long dealType = HistoryDealGetInteger(dealTicket, DEAL_TYPE);
         if(dealType != DEAL_TYPE_BUY && dealType != DEAL_TYPE_SELL)
            continue;

         if(magicFilter != 0 && (ulong)HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != magicFilter)
            continue;

         realizedToday += HistoryDealGetDouble(dealTicket, DEAL_PROFIT)
                         + HistoryDealGetDouble(dealTicket, DEAL_SWAP)
                         + HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
      }
   }

   double floating = 0;
   int total = PositionsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(magicFilter != 0 && (ulong)PositionGetInteger(POSITION_MAGIC) != magicFilter)
         continue;
      floating += PositionGetDouble(POSITION_PROFIT);
   }

   return realizedToday + floating;
}

#endif // __COPYTRADE_COMMON_MQH__
