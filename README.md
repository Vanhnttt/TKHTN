# Thiết kế Custom IP `dmacopy_ip` — Bộ sao chép khối nội bộ (2 BRAM nhỏ), có so sánh khối

**Báo cáo Thiết kế Hệ thống nhúng:** [Bao_Cao_TKHTN.pdf](https://cdn.jsdelivr.net/gh/Vanhnttt/TKHTN@main/Bao_Cao_TKHTN.pdf)<br>
**Video demo kết quả:** [Google Drive — Video sản phẩm](https://drive.google.com/drive/folders/1Sd2n7FubdiH0se3yeLIglY8ANl-6y4Bo?usp=drive_link)

Custom IP phần cứng viết bằng Verilog, giao tiếp chuẩn **AMBA AXI4-Lite Slave** (32-bit, không gian địa chỉ 4 KB), tích hợp sẵn **2 khối True Dual-Port BRAM** (`256 x 32-bit = 1 KB` mỗi khối) và máy trạng thái **FSM pipeline** đạt thông lượng **1 từ 32-bit / chu kỳ xung nhịp** trên nền tảng FPGA Digilent Arty A7-35T (`xc7a35ticsg324-1L`, 100 MHz).

---

## 1. Kiến trúc hệ thống

```text
  +--------------------+       AXI4-Lite (32-bit, 4 KB)      +--------------------------------------------------+
  |   MicroBlaze CPU   | <=================================> |  dmacopy_ip  (Base: 0x44A0_0000 .. 0x44A0_0FFF)  |
  | (64 KB Local Mem)  |         (AXI Interconnect)          |                                                  |
  |                    |                                     |  +-------------------+   Port A   +-----------+  |
  |  axi_uartlite_0    | ---> USB-UART (9600 bps) ---> PC    |  |  AXI4-Lite Slave  | <========> |   BRAM0   |  |
  +--------------------+                                     |  |  & 9 thanh ghi CSR|            | (256x32b) |  |
                                                             |  |  (0x000 - 0x03F)  |   Port A   +-----------+  |
                                                             |  |   + khóa ip_busy  | <========> |   BRAM1   |  |
                                                             |  +---------+---------+            | (256x32b) |  |
                                                             |            |                      +-----+-----+  |
                                                             |            v                            | Port B |
                                                             |  +--------------------------------------+-----+  |
                                                             |  |  dmacopy_engine (FSM Pipeline 1 word/clk)  |  |
                                                             |  |  COPY (0<->1) | COMPARE | COPY+VERIFY      |  |
                                                             |  |  MISMATCH_CNT | FIRST_ERR_IDX | CYCLE_CNT  |  |
                                                             |  +--------------------------------------------+  |
                                                             +--------------------------------------------------+
```

### Tính năng chính
- **Sao chép hai chiều (`COPY`):** Sao chép khối dữ liệu 32-bit giữa `BRAM0` và `BRAM1` (`DIR = 0`: `0 -> 1`, `DIR = 1`: `1 -> 0`) với độ trễ $N + 1$ chu kỳ.
- **So sánh khối (`COMPARE`):** Quét song song từng cặp từ giữa hai khối BRAM, trả về cờ `MATCH`, tổng số từ sai khác (`MISMATCH_CNT`) và vị trí lỗi đầu tiên (`FIRST_ERR_IDX`).
- **Sao chép kèm kiểm chứng (`COPY + VERIFY`):** Tự động sao chép và chạy pha so sánh kiểm tra toàn vẹn trong một lệnh duy nhất ($2N + 2$ chu kỳ).
- **An toàn giao thức & bộ nhớ:** Tự động phát hiện lỗi biên (`ERR_RANGE` khi `LENGTH = 0`, tràn vùng nhớ `> 256`, tràn số 32-bit hoặc `MODE` không hợp lệ), khóa ghi cấu hình/BRAM khi đang bận (`BUSY = 1`), xóa cờ chọn lọc W1C, chống xung đột đọc–ghi Port A và hỗ trợ ngõ ra ngắt `irq`.

---

## 2. Cấu trúc thư mục

```text
TKHTN/
├── src/                        # Mã nguồn Verilog của Custom IP
│   ├── bram_tdp.v              # True Dual-Port BRAM (suy luận 2x RAMB36E1)
│   ├── dmacopy_engine.v        # FSM pipeline 6 trạng thái + Comparator + Cycle Counter
│   └── dmacopy_ip.v            # Top module AXI4-Lite Slave + 9 thanh ghi CSR
├── tb/
│   └── tb_dmacopy_ip.v         # Testbench tự kiểm tra 8 kịch bản trên Vivado XSim
├── sw/                         # Driver & ứng dụng kiểm thử C trên Vitis
│   ├── dmacopy.h               # Định nghĩa offset thanh ghi, cửa sổ BRAM và bitfields
│   ├── dmacopy.c               # Trình điều khiển phần cứng dùng Xil_In32 / Xil_Out32
│   └── main.c                  # Chương trình tương tác 11 phím UART + Speed Race
├── component.xml & xgui/       # Gói IP chuẩn IP-XACT cho Vivado IP Integrator
├── reports/                    # Báo cáo tổng hợp và định tuyến từ Vivado
├── outputs/                    # Tệp thực thi đã build sẵn (.bit, .xsa, .elf)
├── Bao_Cao_TKHTN.pdf           # Báo cáo cuối kỳ Thiết kế Hệ thống nhúng
├── RUN_SIM.bat                 # Chạy nhanh mô phỏng Vivado XSim bằng 1 cú nhấp
└── README.md                   # Tài liệu tổng quan dự án
```

---

## 3. Bản đồ địa chỉ & Hệ thống thanh ghi

Không gian địa chỉ **4 KB** tại `Base Address = 0x44A0_0000` được chia theo 2 bit cao `addr[11:10]`:

| Phân vùng | Offset | Địa chỉ vật lý | Chức năng |
| :--- | :---: | :---: | :--- |
| CSR (`00`) | `0x000 - 0x03F` | `0x44A0_0000 - 0x44A0_003F` | 9 thanh ghi điều khiển & trạng thái |
| BRAM0 (`01`) | `0x400 - 0x7FF` | `0x44A0_0400 - 0x44A0_07FF` | Bộ nhớ nội bộ 0 (256 x 32-bit = 1 KB) |
| BRAM1 (`10`) | `0x800 - 0xBFF` | `0x44A0_0800 - 0x44A0_0BFF` | Bộ nhớ nội bộ 1 (256 x 32-bit = 1 KB) |

Chi tiết 9 thanh ghi CSR:

| Offset | Thanh ghi | Quyền | Mô tả các trường bit chính |
| :---: | :--- | :---: | :--- |
| `0x00` | `CTRL` | R/W | `[0]` START; `[2:1]` MODE (`00` Copy, `01` Compare, `10` Copy+Verify); `[3]` DIR (`0`: 0->1, `1`: 1->0); `[4]` SOFT_RST; `[5]` IRQ_EN |
| `0x04` | `STATUS` | R/W1C | `[0]` BUSY (RO); `[1]` DONE (W1C); `[2]` MATCH (RO); `[3]` ERR_RANGE (W1C) |
| `0x08` | `SRC_ADDR` | R/W | Chỉ số từ bắt đầu ở BRAM nguồn (`0..255`) |
| `0x0C` | `DST_ADDR` | R/W | Chỉ số từ bắt đầu ở BRAM đích (`0..255`) |
| `0x10` | `LENGTH` | R/W | Số từ 32-bit cần xử lý (`1..256`) |
| `0x14` | `MISMATCH_CNT` | RO | Tổng số từ sai khác trong lần so sánh gần nhất |
| `0x18` | `FIRST_ERR_IDX` | RO | Vị trí offset lỗi đầu tiên (`0..LENGTH-1`) |
| `0x1C` | `CYCLE_CNT` | RO | Số chu kỳ xung nhịp 100 MHz đã tiêu tốn |
| `0x20` | `IP_ID` | RO | Mã nhận dạng cố định `0xDC01_0100` |

---

## 4. Hướng dẫn chạy kiểm thử

### Mô phỏng RTL
Chạy trực tiếp `RUN_SIM.bat` để biên dịch và kiểm chứng 8 kịch bản trong `tb/tb_dmacopy_ip.v`:
```text
ALL TESTS PASSED SUCCESSFULLY (0 ERRORS)!
```

### Chạy thực tế trên kit Arty A7-35T
1. Tạo Platform từ `outputs/design_1_wrapper.xsa` và Application C với 3 tệp nguồn trong `sw/`.
2. Kết nối cổng USB-UART của Arty A7-35T ở cấu hình `9600 bps, 8-N-1`, nạp `outputs/dmacopyapp.elf` và điều khiển qua menu tương tác:
   - `[1]` Auto-Test 7/7 | `[2]` Nạp mẫu BRAM0 & xóa BRAM1 | `[3]` Đối chiếu bảng BRAM0/BRAM1
   - `[4]` / `[5]` Copy xuôi / ngược | `[6]` Compare | `[7]` Tiêm lỗi vị trí tùy chọn (`0..255`)
   - `[8]` Copy + Verify | `[9]` Test lỗi tràn địa chỉ & Soft Reset | `[0]` Speed Race 15 MB (HW vs CPU)
