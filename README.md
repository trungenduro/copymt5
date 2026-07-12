# MT5 CopyTrade EA

EA copy trade cho MetaTrader 5, gồm 2 EA chạy trên 2 (hoặc nhiều) terminal MT5 **trên cùng một máy tính/VPS**, cộng thêm 1 web dashboard Node.js để theo dõi và điều khiển:

- `CopyTrade_Master.mq5` — gắn vào tài khoản **nguồn** (account bạn muốn copy theo). Ghi danh sách lệnh đang mở ra file dùng chung; đồng thời có thể nhận lệnh "đóng tất cả" từ dashboard.
- `CopyTrade_Slave.mq5` — gắn vào tài khoản **nhận copy** (có thể chạy nhiều bản trên nhiều terminal/broker khác nhau, mỗi bản đọc cùng 1 Master). Đọc file tín hiệu, **map symbol** theo broker, tính khối lượng theo **tỷ lệ copy**, rồi tự mở/đóng/sửa lệnh tương ứng. Đồng thời ghi trạng thái (vị thế, balance/equity, tỷ lệ đang áp dụng) và nhận lệnh đổi tỷ lệ / tạm dừng / đóng tất cả từ dashboard.
- `dashboard/` — web Node.js (Express) hiển thị vị thế của Master + từng Slave theo thời gian thực, cho phép đổi tỷ lệ copy và đóng tất cả lệnh ngay trên trình duyệt.

Cơ chế trao đổi dữ liệu dùng thư mục `Files\Common` (thư mục dùng chung cho mọi terminal MT5 cài trên cùng máy) nên **không cần DLL, không cần mở port, không cần server ngoài**. Dashboard cũng chạy trên chính máy đó và đọc/ghi trực tiếp các file này.

## Cấu trúc thư mục

```
MT5_CopyTradeEA/
  MQL5/
    Experts/
      CopyTrade_Master.mq5
      CopyTrade_Slave.mq5
    Include/
      CopyTrade/
        CopyTradeCommon.mqh
  build/                     # .ex5 da bien dich san (tham khao)
  dashboard/                 # Web Node.js
    server.js
    package.json
    public/
      index.html
      app.js
      style.css
```

## Cài đặt

1. Mở Data Folder của **từng terminal MT5** liên quan (File → Open Data Folder).
2. Copy đè thư mục `MQL5` trong project này vào Data Folder đó (giữ nguyên cấu trúc `MQL5/Experts/...` và `MQL5/Include/CopyTrade/...`).
3. Mở MetaEditor, Compile lại cả `CopyTrade_Master.mq5` và `CopyTrade_Slave.mq5` (F7) ở từng terminal — không có lỗi là được.
4. Bật **AutoTrading** (Algo Trading) trên tất cả các terminal.

> Vì dùng chung `Files\Common`, chỉ cần cài Master vào terminal nguồn và Slave vào (các) terminal đích — miễn tất cả các terminal đó cài trên cùng 1 Windows user / cùng máy.

## Cách dùng

### Bước 1 — Master

Kéo `CopyTrade_Master` vào 1 chart bất kỳ trên tài khoản nguồn. Input quan trọng:

| Input | Ý nghĩa |
|---|---|
| `InpMasterID` | Mã định danh Master, ví dụ `"M1"`. **Chỉ dùng chữ/số** (không dấu, không khoảng trắng, không gạch dưới `_`) vì dashboard web dựa vào ký tự `_` trong tên file để tách ID. Slave phải nhập đúng ID này để khớp. |
| `InpUpdateIntervalMs` | Chu kỳ ghi file tín hiệu (mặc định 250ms). EA cũng ghi ngay lập tức mỗi khi có lệnh mở/đóng/sửa. |
| `InpAllowRemoteCloseAll` | Cho phép dashboard web gửi lệnh "đóng tất cả" tới tài khoản Master này (mặc định bật). Tắt nếu không muốn dashboard có quyền đóng lệnh Master. |

### Bước 2 — Slave

Kéo `CopyTrade_Slave` vào 1 chart trên (các) tài khoản muốn nhận copy. Input quan trọng:

| Input | Ý nghĩa |
|---|---|
| `InpMasterID` | Phải **trùng** với `InpMasterID` bên Master. |
| `InpSlaveID` | Mã định danh riêng của Slave này, ví dụ `"S1"`. **Chỉ dùng chữ/số**, không trùng với Slave khác cùng theo dõi 1 Master (để dashboard phân biệt). |
| `InpSymbolMap` | Map symbol khi 2 broker đặt tên khác nhau. Cú pháp: `"EURUSD:EURUSD.m,XAUUSD:GOLD"` (Master:Slave). Để trống nếu tên symbol giống hệt nhau. |
| `InpSymbolFilter` | Chỉ copy các symbol Master này, ví dụ `"EURUSD,GBPUSD"`. Để trống = copy tất cả. |
| `InpLotMode` | `RATIO` (theo tỷ lệ so với lot Master) hoặc `FIXED` (lot cố định mỗi lệnh). |
| `InpCopyRatio` | Tỷ lệ mặc định, ví dụ `0.5` = copy bằng nửa khối lượng Master, `2` = gấp đôi. Có thể đổi trực tiếp từ dashboard web mà không cần khởi động lại EA. |
| `InpSymbolRatioMap` | Ghi đè tỷ lệ riêng theo từng symbol Master, ví dụ `"XAUUSD:2,EURUSD:0.5"` (ưu tiên cao hơn tỷ lệ dashboard đặt). |
| `InpFixedLot` | Khối lượng cố định khi `InpLotMode = FIXED`. |
| `InpMaxLotPerTrade` | Chặn lot tối đa mỗi lệnh (0 = không giới hạn). |
| `InpMaxOpenTrades` | Chặn số lệnh Slave tự mở tối đa (0 = không giới hạn). |
| `InpCopySLTP` | Copy SL/TP từ Master (copy theo mức giá tuyệt đối). |
| `InpMagicNumber` | Magic riêng cho lệnh do Slave EA mở — dùng để Slave tự nhận diện đâu là lệnh nó quản lý, tránh đụng lệnh tay/EA khác. |
| `InpSlippagePoints` | Trượt giá cho phép khi khớp lệnh. |
| `InpPollIntervalMs` | Chu kỳ đọc file tín hiệu / ghi trạng thái (mặc định 300ms). |
| `InpAllowRemoteControl` | Cho phép dashboard web đổi tỷ lệ, tạm dừng, hoặc đóng tất cả lệnh của Slave này (mặc định bật). |

Có thể chạy **nhiều Slave EA cùng lúc** (trên nhiều terminal broker khác nhau) trỏ về cùng 1 `InpMasterID`, mỗi Slave có `InpSlaveID` / `InpSymbolMap` / `InpCopyRatio` / `InpMagicNumber` riêng — dashboard sẽ hiển thị tất cả thành các thẻ (card) riêng biệt.

## Dashboard web

Dashboard đọc/ghi trực tiếp các file trong `Common\Files\CopyTrade` (không cần MT5 API/DLL gì thêm), nên **phải chạy trên cùng máy/VPS** với các terminal MT5.

### Cài đặt & chạy

```bash
cd dashboard
npm install
npm start
```

Mặc định chạy ở cổng `3003` → mở trình duyệt `http://localhost:3003`. Đổi cổng bằng biến môi trường `PORT` (xem `.env.example`). Nếu chạy dashboard trên máy/user Windows khác với terminal MT5, set thêm `COPYTRADE_DIR` trỏ thẳng tới thư mục `...\Common\Files\CopyTrade` của máy chạy MT5.

### Tính năng

- **Xem vị thế Master**: bảng lệnh đang mở (ticket, symbol, loại, volume, giá, SL, TP), badge Online/Offline theo thời gian EA cập nhật lần cuối (quá 10s không cập nhật = Offline).
- **Xem vị thế từng Slave**: kèm balance/equity, số lệnh, lãi/lỗ từng lệnh (đổi màu xanh/đỏ), trạng thái Đang copy / Tạm dừng / Offline.
- **Đổi tỷ lệ copy**: sửa số trong ô "Tỷ lệ copy" → bấm "Lưu tỷ lệ" → Slave EA áp dụng ngay ở lần đọc tiếp theo (không cần khởi động lại EA hay đổi input trong MT5).
- **Tạm dừng / Tiếp tục copy**: Slave ngừng mở lệnh mới nhưng vẫn tự đóng lệnh khi Master đóng và vẫn đồng bộ SL/TP — dùng khi muốn tạm ngưng nhận tín hiệu mới mà không phải gỡ EA.
- **Đóng tất cả lệnh**: có nút riêng cho từng Master (đóng toàn bộ lệnh trên tài khoản Master) và từng Slave (đóng các lệnh Slave đó đang quản lý). Đều có hộp thoại xác nhận vì là hành động không thể hoàn tác.

Dashboard tự làm mới mỗi 2 giây qua `GET /api/state`; các lệnh điều khiển gọi `POST /api/slave/:masterId/:slaveId/config`, `POST /api/slave/:masterId/:slaveId/close-all`, `POST /api/master/:masterId/close-all`.

### Đăng nhập (Basic Auth)

Dashboard bắt buộc đăng nhập bằng HTTP Basic Auth — user/pass đọc từ `dashboard/.env` (biến `DASHBOARD_USER` / `DASHBOARD_PASS`). File `.env` hiện tại có mật khẩu đã được tạo ngẫu nhiên; đổi lại nếu muốn (sửa `.env` rồi `pm2 restart copytrade-dashboard`). Nếu bỏ trống 2 biến này, dashboard sẽ chạy **không xác thực** và tự in cảnh báo ra log — chỉ nên làm vậy khi chạy hoàn toàn nội bộ (localhost).

### Đang chạy qua PM2 + Cloudflare Tunnel

Dashboard được chạy như 1 tiến trình PM2 (`copytrade-dashboard`, cổng 3003) và public ra Internet qua **Cloudflare Tunnel dùng chung** đã có sẵn trên máy (tunnel phục vụ cả `xau.trung1081.com`), thêm route:

```
https://copy.trung1081.com  →  http://localhost:3003
```

Cấu hình ingress nằm ở `C:\Users\Administrator\.cloudflared\config.yml`, tunnel chạy qua PM2 process `cloudflare-tunnel` (định nghĩa trong `AIFX/ecosystem.config.cjs`). Lệnh hữu ích:

```bash
pm2 list                          # xem trang thai cac tien trinh
pm2 logs copytrade-dashboard      # xem log dashboard
pm2 restart copytrade-dashboard   # restart sau khi doi .env/code
pm2 restart cloudflare-tunnel     # ap dung lai sau khi sua config.yml
pm2 save                          # luu danh sach tien trinh de tu khoi dong lai khi may reboot
```

**Lưu ý:** vì dashboard dùng chung tunnel với app khác (`xau.trung1081.com`), khi sửa `config.yml` hãy giữ nguyên các rule khác, chỉ thêm/sửa rule của `copy.trung1081.com`.

## Cơ chế hoạt động

- Master ghi toàn bộ vị thế đang mở (ticket, symbol, loại lệnh, khối lượng, SL, TP...) vào `Common\Files\CopyTrade\<MasterID>_signal.csv`, ghi qua file `.tmp` rồi đổi tên (atomic) để Slave không bao giờ đọc phải file dở dang.
- Slave đọc file này mỗi `InpPollIntervalMs`, so sánh với các lệnh nó đang quản lý (nhận diện qua `Magic` + comment dạng `CT<MasterID>#<ticket-Master>`):
  - Ticket Master mới xuất hiện → Slave mở lệnh mirror (map symbol, tính lot theo tỷ lệ).
  - Ticket Master đã có, SL/TP đổi → Slave sửa SL/TP theo.
  - Ticket Master biến mất (đã đóng) → Slave tự đóng lệnh tương ứng.
- Vì Slave nhận diện lệnh của mình qua comment/magic trên chính vị thế đang mở (không lưu state riêng), nó **tự phục hồi đúng trạng thái** kể cả khi bị restart giữa chừng.
- Slave còn ghi trạng thái của chính nó ra `Common\Files\CopyTrade\<MasterID>_<SlaveID>_status.csv` (vị thế, balance/equity, tỷ lệ đang áp dụng, có đang tạm dừng hay không) để dashboard đọc.
- Dashboard ghi lệnh điều khiển ra 2 loại file mà EA đọc mỗi tick: file cấu hình `..._config.txt` (`ratio=`, `paused=`) và file lệnh một lần `..._cmd.txt` / `<MasterID>_master_cmd.txt` (`CLOSE_ALL;<timestamp>`) — EA nhớ timestamp đã xử lý nên không lặp lại lệnh cũ khi khởi động lại.
- Mọi thao tác ghi-đè file dùng chung (Master/Slave) đều theo mẫu: ghi ra file `.tmp` → `FileMove` sang file chính, và **tự thử lại tối đa 3 lần** nếu `FileMove` thất bại (trường hợp hiếm gặp do 1 process khác đang đọc đúng lúc rename) trước khi bỏ qua và ghi log lỗi.
- Slave EA **tự reset file `..._config.txt` về mặc định** (`ratio=InpCopyRatio`, `paused=0`) mỗi khi khởi động (`OnInit`) — tránh trường hợp gắn lại/cài lại Slave với cùng `InpSlaveID` mà vô tình kế thừa `ratio`/`paused` cũ còn sót lại từ lần chạy trước (vd đang "tạm dừng" từ 1 lần bấm "Đóng tất cả" trước đó) mà người dùng không hay biết. Không cần tự tay xoá file cũ.

## Giới hạn & lưu ý

- Chỉ hoạt động khi các terminal **cùng máy tính/VPS** (dùng chung `Files\Common`). Muốn copy qua mạng giữa các máy khác nhau cần thêm 1 server trung gian (không nằm trong bản này).
- Bản v1 chỉ copy **lệnh thị trường đang mở (position)**, chưa copy pending order.
- `InpCopySLTP` copy theo **mức giá tuyệt đối**, không quy đổi theo pip. Với symbol map 1-1 giữa 2 broker cùng loại (VD `EURUSD` ↔ `EURUSD.m`) giá gần như giống nhau nên ổn định; với symbol map khác tên gọi nhưng giá chênh lệch (VD `XAUUSD` ↔ `GOLD` nếu 2 broker yết giá khác nhau) SL/TP tuyệt đối copy sang có thể lệch — nên kiểm tra kỹ hoặc tắt `InpCopySLTP` cho các symbol này.
- Comment gắn lên lệnh Slave có dạng `CT<MasterID>#<ticket>` — nên đặt `InpMasterID` ngắn gọn (khuyến nghị ≤ 8 ký tự) để không vượt giới hạn độ dài comment lệnh của MT5.
- Cần bật Algo Trading và cho phép EA giao dịch tự động trên tất cả terminal liên quan.
- `InpMasterID`/`InpSlaveID` chỉ nên dùng chữ và số (không `_`, không khoảng trắng/dấu) — dashboard tách ID dựa vào ký tự `_` trong tên file, ID chứa `_` sẽ làm sai lệch việc nhận diện.
- Bấm "Đóng tất cả lệnh" của 1 Slave trên dashboard sẽ **tự động chuyển Slave đó sang Tạm dừng** (để lệnh không bị Master "mirror" mở lại ngay tick kế tiếp). Muốn copy lại, bấm "Tiếp tục copy". Riêng nút "Đóng tất cả lệnh" của **Master** chỉ đóng lệnh trên tài khoản Master, không có khái niệm pause (Master không tự mở lệnh, EA chỉ theo dõi).

## Hướng mở rộng (nếu cần sau này)

- Copy qua mạng giữa các máy khác nhau (thêm server trung gian dùng `WebRequest`/socket).
- Copy pending order.
- Đảo chiều lệnh (reverse copy).
- Giới hạn rủi ro theo % drawdown / equity của tài khoản Slave.
