# Thiết kế và kiểm chứng lõi SHA-256

Lõi SHA-256 thực hiện **một vòng nén mỗi chu kỳ xung nhịp** trên FPGA Artix-7. Máy tính gửi thông điệp qua UART. Bo mạch Arty A7-35T thực hiện đệm, xử lý lần lượt các khối 512 bit rồi trả về giá trị băm 256 bit. Ứng dụng Python đối chiếu kết quả với `hashlib.sha256`.

[Đọc báo cáo 70 trang](docs/Bao_cao_SHA256.pdf) · [Sơ đồ khối draw.io](docs/SHA256_ArtyA7_1Round_1Clock.drawio) · [Dựng dự án](vivado/README.md) · [Chạy ứng dụng PC](sw/README.md)

## 1. Kiến trúc

```mermaid
flowchart TD
    PC["PC · Python và Tkinter"] -->|"4 byte độ dài và dữ liệu UTF-8"| RX["UART RX"]
    RX --> PAD["Đệm và ghép khối 512 bit"]
    subgraph CORE["SHA256_Core"]
        CTRL["Bộ điều khiển"] -->|"Điều khiển 64 vòng"| DP["Đường dữ liệu"]
        W["Lịch từ thông điệp"] --> DP
        DP --> ADD["Cộng hồi tiếp"]
        ADD --> H["Thanh ghi băm"]
        H -->|"Trạng thái cho khối kế tiếp"| DP
    end
    PAD --> W
    PAD -->|"Bắt tay và báo khối cuối"| CTRL
    H -->|"Kết quả khối cuối"| TX["UART TX"]
    TX -->|"32 byte"| PC
```

| Thông số | Giá trị |
|---|---|
| Bo mạch | Digilent Arty A7-35T, FPGA `xc7a35ticsg324-1L` |
| Thiết kế | SystemVerilog, Vivado 2025.2, XSim |
| Top | [SHA256_Arty_A7_Top](rtl/SHA256_Arty_A7_Top.sv) |
| Xung nhịp | 100 MHz đầu vào, 170 MHz sau MMCM |
| Giao tiếp | UART 115200 baud, 8N1, trường độ dài 4 byte big-endian |
| Độ trễ mô hình | 68 chu kỳ cho khối đầu, thêm 67 chu kỳ mỗi khối tiếp theo khi dữ liệu sẵn sàng |

## 2. Cấu trúc thư mục

| Thư mục | Nội dung |
|---|---|
| [rtl/](rtl/) | 14 tệp SystemVerilog chứa 16 mô-đun. Các khối chính gồm [Core](rtl/SHA256_Core.sv), [Controller](rtl/SHA256_Controller.sv), [Datapath](rtl/SHA256_Datapath.sv), [Padding](rtl/SHA256_Padding.sv) và [UART](rtl/SHA256_UART.sv). |
| [tb/](tb/) | 14 testbench và ba bộ [véc-tơ NIST](tb/vectors/). Dự án tạo bằng Tcl chọn ba testbench có nhật ký đối chiếu. |
| [vivado/](vivado/) | [Tạo dự án](vivado/create_project.tcl), [tạo bitstream](vivado/build.tcl), [xuất báo cáo](vivado/collect_files.tcl) và [ràng buộc XDC](vivado/constraints/Arty_A7_100_UART.xdc). |
| [sw/](sw/) | [Ứng dụng Python](sw/sha256_gui.py) dùng Tkinter, pySerial và [danh sách thư viện](sw/requirements.txt). |
| [scripts/](scripts/) | [Đối chiếu giá trị băm](scripts/verify.py) và [kiểm tra số liệu triển khai](scripts/metrics.py). |
| [reports/](reports/) | [Tài nguyên](reports/SHA256_Utilization.rpt), [định thời](reports/SHA256_Timing_Summary.rpt), [công suất](reports/SHA256_Power.rpt) và [DRC](reports/SHA256_DRC.rpt). |
| [results/](results/) | [Nhật ký XSim](results/xsim/), [dạng sóng và giao diện PC](results/figures/), [kết quả 129 ca](results/uart_comparison.csv) và [mô hình độ trễ](results/latency_model.csv). |
| [docs/](docs/) | [Báo cáo PDF](docs/Bao_cao_SHA256.pdf) và [sơ đồ kiến trúc](docs/SHA256_ArtyA7_1Round_1Clock.drawio). |

## 3. Kiểm tra nhanh bằng Python

Từ thư mục gốc, chạy hai lệnh sau với Python 3.8 trở lên. Bước này chỉ cần thư viện chuẩn.

```shell
python scripts/verify.py
python scripts/metrics.py
```

`verify.py` tính lại các giá trị băm và kiểm tra những nhật ký đã lưu. `metrics.py` đọc bốn báo cáo Vivado, đối chiếu các chỉ tiêu và tính lại mô hình thời gian. Có thể thêm `--csv uart_check.csv` vào lệnh thứ nhất hoặc `--csv latency_check.csv` vào lệnh thứ hai. Để chạy lại mô phỏng RTL, xem [hướng dẫn XSim](vivado/README.md).

## 4. Kiểm chứng chức năng

| Phạm vi | Kết quả | Minh chứng |
|---|---|---|
| Lõi tích hợp | 37/37 ca | [Nhật ký](results/xsim/core.log) · [Dạng sóng](results/figures/core.png) |
| NIST Monte Carlo | 100/100 mốc sau 100 000 lần băm | [Nhật ký](results/xsim/monte_carlo.log) · [Dạng sóng](results/figures/mct.png) |
| NIST ShortMsg qua UART | 65/65 ca, từ 0 đến 64 byte | [Nhật ký UART](results/xsim/uart_nist.log) |
| NIST LongMsg qua UART | 64/64 ca, từ 163 đến 6 400 byte | [Đối chiếu từng ca](results/uart_comparison.csv) |
| Bo mạch Arty A7-35T | Thông điệp 70 byte, 256 bit trùng với Python | [Giao dịch trên PC](results/figures/uart_pc.png) |

XSim ghi nhận **129/129 ca UART đạt**. [Dạng sóng](results/figures/uart_nist.png) minh họa lúc bộ đếm đạt 68 và ca LongMsg thứ tư đang chạy. Dòng tổng kết trong nhật ký xác nhận kết quả cuối phiên. Phép thử 70 byte trên bo mạch được thống kê riêng.

Véc-tơ theo byte thuộc [bộ thử SHA của NIST](https://csrc.nist.gov/projects/cryptographic-algorithm-validation-program/secure-hashing), trích từ `cryptography_vectors/hashes/SHA2/` trong [cryptography-vectors 46.0.3](https://pypi.org/project/cryptography-vectors/46.0.3/). Đây là kết quả kiểm chứng chức năng của đề tài, chưa phải chứng nhận CAVP.

## 5. Kết quả triển khai trên FPGA

| Chỉ tiêu | Lõi SHA-256 | Toàn hệ thống |
|---|---:|---:|
| LUT theo báo cáo tài nguyên | 1 927 | 2 123 |
| FF | 1 607 | 2 584 |
| BRAM | 0 | 0 |
| DSP | 0 | 0 |
| Công suất động ước tính | 31 mW | 135 mW |

- **Định thời.** Tại 170 MHz, WNS đạt 0,209 ns và WHS đạt 0,034 ns. Báo cáo DRC sau định tuyến ghi nhận 0 vi phạm theo bộ quy tắc mặc định.
- **Công suất.** Vivado ước tính tổng công suất trên chip là 197 mW, gồm 135 mW động và 62 mW tĩnh. Trong phần động, MMCM chiếm 98 mW. Mức tin cậy là Medium và báo cáo không dùng tệp hoạt động mô phỏng. [Xem thông tin công suất](reports/vivado_power.png).
- **Hiệu năng.** Khi luôn có khối sẵn sàng, giới hạn lý thuyết của lõi là 1,299 Gbit/s. Tốc độ dữ liệu hữu ích của phiên mô phỏng UART gồm 129 ca là 90,18 kbit/s, tính cả thời gian gửi độ dài và nhận phản hồi.

Tài nguyên và định thời lấy từ các báo cáo ngày 19/12/2026. Công suất và DRC được xuất ngày 28/12/2026. Bảng trên dùng cột LUT của `report_utilization -hierarchical`. Mục `LUT as Logic` trong `report_power` ghi 2 249, khác số 2 123 của báo cáo tài nguyên. Các tệp gốc không đủ để xác định nguyên nhân chênh lệch.

## 6. Chạy trên kit

1. Mở terminal có môi trường Vivado 2025.2 tại thư mục gốc. Với thư mục mới, chạy `vivado -mode batch -source vivado/build.tcl`. Để tạo dự án theo từng bước, xem [hướng dẫn Vivado](vivado/README.md).
2. Kiểm tra định thời và DRC. Nạp bitstream qua **Hardware Manager → Program Device** rồi nhấn reset trên kit.
3. Trên Windows, chạy hai lệnh sau với Python có Tkinter.

```powershell
py -m pip install -r sw/requirements.txt
py sw/sha256_gui.py
```

4. Chọn cổng COM của bo mạch, nhấn **Kết nối** rồi **Gửi và tính SHA-256**. Với chuỗi `abc`, kết quả bắt đầu bằng `ba7816bf` và kết thúc bằng `f20015ad`. [Xem toàn bộ giá trị băm và hướng dẫn UART](sw/README.md).

## 7. Ghi chú về mã nguồn và dữ liệu

- RTL, XDC và ứng dụng PC được giữ nguyên. Hai testbench NIST dùng đường dẫn mặc định tương đối. Để chạy đủ 129 ca, script tạo dự án bật `RUN_LONG=1` trên bản sao mô phỏng.
- Các tệp nhật ký và báo cáo văn bản đã được thay đường dẫn cục bộ và tên máy. Nhật ký `simulate(3).log` trong báo cáo PDF tương ứng với `results/xsim/uart_nist.log`.
- Kho mã nguồn không kèm bitstream. Các báo cáo tham chiếu thuộc dự án gốc. Script Tcl tạo lại dự án cần được xác nhận trên Vivado 2025.2.
