# Sơ đồ chân trên Arty A7-35T

[Tệp ràng buộc gốc](Arty_A7_100_UART.xdc) dùng cho [SHA256_Arty_A7_Top](../../rtl/SHA256_Arty_A7_Top.sv). Cả bốn cổng dùng chuẩn LVCMOS33.

| Cổng | Hướng nhìn từ FPGA | Chân | Vai trò |
|---|---|---|---|
| `clk100` | Vào | E3 | Xung nhịp 100 MHz, chu kỳ 10 ns |
| `reset_btn` | Vào | D9 | Reset tích cực mức cao |
| `uart_rx` | Vào | A9 | Dữ liệu từ máy tính |
| `uart_tx` | Ra | D10 | Giá trị băm trả về máy tính |

MMCM tạo xung hệ thống theo công thức 100 MHz × 17 / (2 × 5) = 170 MHz. Các tên nội bộ `clk50_raw` và `clk50` trong phiên bản RTL này đều thuộc miền xung 170 MHz.

XDC khai báo ngoại lệ định thời cho đường vào bất đồng bộ `reset_btn`, `uart_rx` và đường ra `uart_tx`. Khi chuyển sang bo mạch khác, cần kiểm tra lại sơ đồ chân, mức điện áp, nguồn xung và ngoại lệ định thời.
