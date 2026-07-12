//+------------------------------------------------------------------+
//|                                          CopyTrade_Master.mq5     |
//|  Gan vao tai khoan NGUON. EA nay khong tu dat lenh, chi ghi lai   |
//|  danh sach vi tri dang mo ra file dung chung (Common\Files) de    |
//|  CopyTrade_Slave.mq5 (chay tren terminal khac) doc va copy theo.  |
//+------------------------------------------------------------------+
#property copyright "CopyTrade EA"
#property version   "1.00"
#property description "Master: ghi tin hieu lenh dang mo ra file dung chung cho Slave EA"

#include <CopyTrade/CopyTradeCommon.mqh>
#include <Trade/Trade.mqh>

input group "=== Master Settings ==="
input string InpMasterID           = "M1";  // Master ID (Slave phai nhap dung ID nay)
input int    InpUpdateIntervalMs   = 250;    // Chu ky ghi tin hieu (ms)
input bool   InpAllowRemoteCloseAll = true;  // Cho phep dashboard web dong tat ca lenh tren tai khoan nay

CTrade trade;
long   g_lastCloseAllTs = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   if(StringLen(InpMasterID) == 0)
   {
      Alert("CopyTrade Master: MasterID khong duoc de trong");
      return INIT_PARAMETERS_INCORRECT;
   }

   // "Peek" lenh close-all dang co san trong file de khong replay lenh cu khi EA vua khoi dong lai
   g_lastCloseAllTs = CT_PeekCloseAllTs(CT_MasterCmdFileName(InpMasterID));

   EventSetMillisecondTimer((int)MathMax(InpUpdateIntervalMs, 50));
   WriteSignalFile();

   PrintFormat("CopyTrade Master [%s] da khoi dong. File tin hieu: %s (trong thu muc Common\\Files)",
               InpMasterID, CT_SignalFileName(InpMasterID));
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
   if(InpAllowRemoteCloseAll && CT_CheckCloseAllCommand(CT_MasterCmdFileName(InpMasterID), g_lastCloseAllTs))
      CloseAllPositions();

   WriteSignalFile();
}

//+------------------------------------------------------------------+
//| Dong toan bo vi tri dang mo tren tai khoan Master (lenh tu web)   |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   int total = PositionsTotal();
   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;

      if(trade.PositionClose(ticket))
         PrintFormat("CopyTrade Master: da dong lenh #%I64u theo lenh tu dashboard", ticket);
      else
         PrintFormat("CopyTrade Master: dong lenh #%I64u that bai, loi=%d", ticket, GetLastError());
   }
}

//+------------------------------------------------------------------+
//| Ghi lai ngay khi co thay doi lenh (mo/dong/sua) de giam do tre    |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                         const MqlTradeRequest      &request,
                         const MqlTradeResult       &result)
{
   WriteSignalFile();
}

//+------------------------------------------------------------------+
//| Ghi toan bo vi tri dang mo ra file tam, roi thay the file chinh   |
//| (ghi qua file tam + FileMove de Slave khong bao gio doc phai      |
//| file dang ghi do)                                                 |
//+------------------------------------------------------------------+
void WriteSignalFile()
{
   string finalName = CT_SignalFileName(InpMasterID);
   string tmpName   = finalName + ".tmp";

   int h = FileOpen(tmpName, FILE_WRITE | FILE_TXT | FILE_COMMON | FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("CopyTrade Master: khong mo duoc file tam %s, loi=%d", tmpName, GetLastError());
      return;
   }

   FileWriteString(h, StringFormat("HEADER;%s;%I64d;%.2f;%.2f;%.2f;%I64d\r\n",
                                    InpMasterID,
                                    (long)AccountInfoInteger(ACCOUNT_LOGIN),
                                    AccountInfoDouble(ACCOUNT_BALANCE),
                                    AccountInfoDouble(ACCOUNT_EQUITY),
                                    CT_ComputeDailyPL(0),
                                    (long)TimeCurrent()));

   int total = PositionsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      string line = StringFormat("POS;%I64u;%s;%d;%.2f;%.5f;%.5f;%.5f;%I64d;%s;%.2f\r\n",
                                  ticket,
                                  PositionGetString(POSITION_SYMBOL),
                                  (int)PositionGetInteger(POSITION_TYPE),
                                  PositionGetDouble(POSITION_VOLUME),
                                  PositionGetDouble(POSITION_PRICE_OPEN),
                                  PositionGetDouble(POSITION_SL),
                                  PositionGetDouble(POSITION_TP),
                                  PositionGetInteger(POSITION_MAGIC),
                                  PositionGetString(POSITION_COMMENT),
                                  PositionGetDouble(POSITION_PROFIT));
      FileWriteString(h, line);
   }

   FileClose(h);

   if(!CT_MoveFileWithRetry(tmpName, finalName))
      PrintFormat("CopyTrade Master: khong the thay the file signal sau nhieu lan thu, loi=%d", GetLastError());
}
//+------------------------------------------------------------------+
