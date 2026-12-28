# Ứng dụng SHA-256 qua UART

[sha256_gui.py](sha256_gui.py) gửi văn bản UTF-8 đến Arty A7-35T qua cổng nối tiếp. Máy tính dùng `hashlib.sha256` để đối chiếu với 32 byte nhận từ FPGA.

## Khởi chạy trên Windows

Cài Python 3 có Tkinter. Mở PowerShell tại thư mục gốc của dự án rồi chạy các lệnh sau.

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r sw/requirements.txt
.\.venv\Scripts\python.exe sw/sha256_gui.py
```

Trên Linux, dùng Python 3 có Tkinter và bảo đảm tài khoản có quyền mở thiết bị nối tiếp. Mô-đun `serial` thuộc gói `pyserial`.

1. Nạp bitstream cho bo mạch và nhấn reset. Đóng các phần mềm khác đang giữ cổng COM.
2. Chọn **Quét cổng**, chọn cổng USB-UART của kit rồi nhấn **Kết nối**.
3. Giữ chuỗi mặc định `abc` hoặc nhập văn bản khác. Chọn **Gửi và tính SHA-256**.
4. Đối chiếu hai dòng giá trị băm. Ứng dụng hiển thị **PASS** khi cả 256 bit trùng nhau. Có thể xóa hết văn bản để thử thông điệp rỗng.

![Kết quả giao dịch 70 byte trên bo mạch](../results/figures/uart_pc.png)

## Giao thức

| Thuộc tính | Quy ước |
|---|---|
| UART | 115200 baud, 8 bit dữ liệu, không parity, 1 bit dừng, không điều khiển luồng |
| Máy tính gửi | Độ dài 4 byte không dấu theo thứ tự big-endian, tiếp theo là dữ liệu gốc |
| Độ dài thông điệp | Số byte sau khi mã hóa UTF-8, tính cả khoảng trắng và ký tự xuống dòng do người dùng nhập |
| FPGA trả về | 32 byte nhị phân, byte cao trước. Ứng dụng hiển thị 64 ký tự hex |

Với `abc`, PC gửi `00 00 00 03 61 62 63`. Khối đệm trên FPGA thực hiện padding. Kết quả mong đợi là

```text
ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
```

Nếu kết nối hết hạn hoặc thiếu byte, hãy reset FPGA và kết nối lại để bộ nhận trở về đầu khung. Chỉ gửi yêu cầu tiếp theo khi đã nhận đủ phản hồi. Thời gian trên giao diện bao gồm thời gian truyền và nhận qua UART.
