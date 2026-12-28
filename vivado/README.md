# Dự án Vivado 2025.2

Cài hỗ trợ Artix-7. Các script dùng mã linh kiện `xc7a35ticsg324-1L` và [ràng buộc chân](constraints/Arty_A7_100_UART.xdc) của Arty A7-35T. Chạy từ thư mục gốc trong terminal đã nạp môi trường Vivado. Chọn **một** trong hai cách sau cho mỗi thư mục dự án mới.

## 1. Tạo dự án để mô phỏng hoặc triển khai bằng giao diện

```shell
vivado -mode batch -source vivado/create_project.tcl
```

Mở `build/sha256/sha256.xpr`. Trong **Simulation Sources**, chọn **Set as Top** cho một testbench, rồi chọn **Run Behavioral Simulation**. Chọn **Run All** nếu phiên mô phỏng đang tạm dừng.

| Testbench | Kiểm tra | Kết quả tham chiếu |
|---|---|---|
| `tb_SHA256_Core` | Lõi nhận các khối đã đệm | 37 ca |
| `tb_SHA256_MonteCarlo` | Khối đệm và lõi, `RUN_CHECKPOINTS=100` | 100 mốc |
| `tb_SHA256_UART_NIST` | UART, khối đệm và lõi, `RUN_LONG=1` | 65 ShortMsg + 64 LongMsg |

Hai testbench NIST dùng bản sao trong `build/sha256/nist_tb/`. Script đặt `VECTOR_DIR` tới [tb/vectors](../tb/vectors/) theo đường dẫn tuyệt đối và bật LongMsg trong bản sao UART. Tệp trong `tb/` vẫn giữ mặc định `RUN_LONG=0`. Nếu di chuyển dự án hoặc sửa testbench NIST, tạo lại bản sao bằng cách chạy script trong một thư mục dự án mới.

Để triển khai từ giao diện, kiểm tra top `SHA256_Arty_A7_Top` và XDC trong **Constraints**. Chạy **Run Synthesis → Run Implementation**, kiểm tra Timing và DRC rồi chọn **Generate Bitstream**.

## 2. Tạo bitstream tự động từ thư mục mới

```shell
vivado -mode batch -source vivado/build.tcl
```

Lệnh này tự gọi `create_project.tcl`, tổng hợp, triển khai và tạo bitstream. Hai cách cùng sử dụng `build/sha256/` và đều dừng nếu thư mục đó đã tồn tại để giữ nguyên công việc trước. Khi đã có dự án, mở tệp XPR và tiếp tục trên giao diện.

Tệp đầu ra dự kiến là `build/sha256/sha256.runs/impl_1/SHA256_Arty_A7_Top.bit`. Trong **Hardware Manager**, kết nối bo mạch rồi chọn **Program Device**. Xem [hướng dẫn ứng dụng PC](../sw/README.md).

## 3. Xuất số liệu của lần triển khai mới

Script build tự gọi `collect_files.tcl`. Nếu dùng giao diện, chọn **Open Implemented Design** rồi chạy lệnh dưới đây trong Tcl Console sau khi sửa đường dẫn theo máy.

```tcl
source {D:/sha256-arty-a7/vivado/collect_files.tcl}
```

Bốn tệp tài nguyên, định thời, công suất và DRC được ghi trong thư mục mới theo thời gian dưới `build/reports/`. Các tệp tham chiếu trong [reports/](../reports/) được giữ nguyên. Xem lại WNS, WHS, DRC và ràng buộc chân trước khi nạp kit.

Dự án dựng lại dùng chiến lược `Performance_ExplorePostRoutePhysOpt`, không kèm checkpoint của lần triển khai gốc. Kết quả định tuyến có thể khác giữa các lần chạy. Cần xác nhận các script trên Vivado 2025.2 khi sử dụng lần đầu.
