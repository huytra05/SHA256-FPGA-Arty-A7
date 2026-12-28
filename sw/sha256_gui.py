"""PC GUI for SHA256_UART: 4-byte big-endian byte count + payload -> 32 bytes.

Windows: py -m pip install pyserial
         py sha256_gui.py
Requires Python 3 with Tkinter and a programmed FPGA at 115200 baud, 8N1.
The FPGA computes the displayed digest. hashlib only supplies a comparison.
"""

import hashlib
import queue
import threading
import time
import tkinter as tk
from tkinter import messagebox, ttk
from tkinter.scrolledtext import ScrolledText

try:
    import serial
    from serial.tools import list_ports
except ImportError:
    raise SystemExit("Thiếu pyserial. Chạy: py -m pip install pyserial")

BAUD = 115200  # Must match SHA256_UART.BAUD in the bitstream.


def sha256_via_uart(port, payload, response_timeout=5.0):
    """One transaction; caller must serialize requests and reset FPGA after errors.

    port.read must have a finite, short timeout, e.g. 0.1 seconds.
    Do not clear RX after writing: the FPGA may have already returned its digest.
    """
    if len(payload) > 0xFFFFFFFF:
        raise ValueError("Message vượt giới hạn header 32 bit.")
    port.reset_input_buffer()
    start = time.monotonic()
    header = len(payload).to_bytes(4, "big")
    # Short chunks bound each write's blocking time. Short writes are supported.
    for part in (header, memoryview(payload)):
        offset = 0
        while offset < len(part):
            count = port.write(part[offset:offset + 4096])
            if not count:
                raise TimeoutError("Không gửi được dữ liệu qua UART.")
            offset += count
    # write() may return while bytes remain in the USB/UART output queue.
    # Account for the complete 8N1 wire time as well as response latency.
    deadline = time.monotonic() + (len(payload) + 4) * 10 / BAUD + response_timeout
    result = bytearray()
    while len(result) < 32:
        if time.monotonic() >= deadline:
            raise TimeoutError(f"Hết thời gian chờ: nhận {len(result)}/32 byte digest.")
        result.extend(port.read(32 - len(result)))
    return bytes(result), time.monotonic() - start


class SHA256App:
    def __init__(self, root):
        self.root = root
        self.port = None
        self.busy = False
        self.events = queue.Queue()
        root.title("SHA-256 FPGA • UART")
        root.geometry("880x650")
        root.minsize(740, 580)
        root.protocol("WM_DELETE_WINDOW", self.close)
        panel = ttk.Frame(root, padding=18)
        panel.pack(fill="both", expand=True)

        ttk.Label(panel, text="SHA-256 trên FPGA", font=("Segoe UI", 19, "bold")).pack(anchor="w")
        ttk.Label(panel, text="PC gửi message  •  FPGA tính digest  •  PC hiển thị và đối chiếu").pack(anchor="w", pady=(4, 14))
        row = ttk.Frame(panel)
        row.pack(fill="x")
        ttk.Label(row, text="Cổng COM").pack(side="left")
        self.com = ttk.Combobox(row, width=15)
        self.com.pack(side="left", padx=8)
        self.refresh_button = ttk.Button(row, text="Quét cổng", command=self.refresh)
        self.refresh_button.pack(side="left")
        self.connect_button = ttk.Button(row, text="Kết nối", command=self.connect)
        self.connect_button.pack(side="left", padx=8)
        ttk.Label(row, text=f"{BAUD} baud • 8N1").pack(side="left", padx=8)

        ttk.Label(panel, text="Message — văn bản UTF-8, giữ nguyên khoảng trắng và xuống dòng").pack(anchor="w", pady=(16, 5))
        self.message = ScrolledText(panel, height=7, wrap="word", font=("Consolas", 11), undo=True)
        self.message.pack(fill="both", expand=True)
        self.message.insert("1.0", "abc")
        self.message.bind("<<Modified>>", self.message_changed)
        self.length = tk.StringVar()
        ttk.Label(panel, textvariable=self.length).pack(anchor="w", pady=4)

        buttons = ttk.Frame(panel)
        buttons.pack(fill="x", pady=(3, 10))
        self.send_button = ttk.Button(buttons, text="Gửi và tính SHA-256", command=self.send)
        self.send_button.pack(side="left")
        self.copy_button = ttk.Button(buttons, text="Sao chép digest FPGA", command=self.copy_digest, state="disabled")
        self.copy_button.pack(side="left", padx=8)

        self.digest = tk.StringVar()
        self.reference = tk.StringVar()
        self.verdict = tk.StringVar(value="Chưa có kết quả")
        for title, value in (("Digest FPGA — 64 ký tự hex", self.digest),
                             ("Digest Python — dùng để đối chiếu", self.reference)):
            ttk.Label(panel, text=title).pack(anchor="w", pady=(7, 4))
            ttk.Entry(panel, textvariable=value, state="readonly", font=("Consolas", 10)).pack(fill="x")
        self.result_label = ttk.Label(panel, textvariable=self.verdict, font=("Segoe UI", 11, "bold"))
        self.result_label.pack(anchor="w", pady=(9, 4))
        self.status = tk.StringVar(value="Nạp bitstream, reset bo và kết nối đúng cổng COM. Đóng kết nối Hercules trước.")
        ttk.Label(panel, textvariable=self.status, wraplength=800).pack(anchor="w", pady=(4, 0))
        self.update_length()
        self.refresh()
        self.set_controls()
        root.after(60, self.poll)

    def payload(self):
        # Tk adds one implicit final newline. Exclude only that newline.
        return self.message.get("1.0", "end-1c").encode("utf-8")

    def update_length(self):
        self.length.set(f"Độ dài gửi: {len(self.payload())} byte  |  Để trống để thử message rỗng")

    def message_changed(self, _event):
        if self.message.edit_modified():
            self.update_length()
            if self.digest.get():
                self.verdict.set("Message đã thay đổi — hãy gửi lại để cập nhật kết quả")
                self.result_label.configure(foreground="#805600")
            self.message.edit_modified(False)

    def refresh(self):
        devices = [item.device for item in list_ports.comports()]
        self.com["values"] = devices
        if not self.com.get() and devices:
            self.com.set(devices[0])

    def set_controls(self):
        connected = self.port is not None
        self.com.configure(state="disabled" if connected or self.busy else "normal")
        self.refresh_button.configure(state="disabled" if connected or self.busy else "normal")
        self.connect_button.configure(text="Ngắt kết nối" if connected else "Kết nối",
                                      state="disabled" if self.busy else "normal")
        self.send_button.configure(state="normal" if connected and not self.busy else "disabled")
        self.message.configure(state="disabled" if self.busy else "normal")

    def connect(self):
        if self.port is not None:
            self.disconnect()
            self.status.set("Đã ngắt kết nối.")
            return
        name = self.com.get().strip()
        if not name:
            messagebox.showinfo("Chọn cổng", "Chọn hoặc nhập cổng COM của bo FPGA.")
            return
        try:
            self.port = serial.Serial(name, BAUD, bytesize=serial.EIGHTBITS,
                                      parity=serial.PARITY_NONE, stopbits=serial.STOPBITS_ONE,
                                      timeout=0.1, write_timeout=2,
                                      xonxoff=False, rtscts=False, dsrdtr=False)
            self.status.set(f"Đã kết nối {name}. Có thể gửi message.")
        except (serial.SerialException, OSError, ValueError) as exc:
            self.port = None
            messagebox.showerror("Không mở được cổng COM", f"{exc}\n\nHãy đóng kết nối Hercules và chọn đúng cổng COM.")
        self.set_controls()

    def disconnect(self):
        if self.port is not None:
            try:
                self.port.close()
            except (serial.SerialException, OSError):
                pass
            self.port = None
        self.set_controls()

    def send(self):
        if self.busy or self.port is None:
            return
        # Capture immutable input on the Tk thread; worker never accesses widgets.
        payload = self.payload()
        self.busy = True
        self.message.edit_modified(False)
        self.digest.set("")
        self.reference.set("")
        self.verdict.set("Đang chờ FPGA…")
        self.result_label.configure(foreground="#805600")
        self.copy_button.configure(state="disabled")
        self.status.set(f"Đang gửi {len(payload)} byte và nhận 32 byte digest…")
        self.set_controls()
        threading.Thread(target=self.worker, args=(self.port, payload), daemon=True).start()

    def worker(self, port, payload):
        try:
            digest, seconds = sha256_via_uart(port, payload)
            reference = hashlib.sha256(payload).hexdigest()
            self.events.put(("ok", (digest.hex(), reference, seconds, len(payload))))
        except Exception as exc:
            self.events.put(("error", str(exc)))

    def poll(self):
        try:
            kind, result = self.events.get_nowait()
        except queue.Empty:
            pass
        else:
            self.busy = False
            if kind == "ok":
                digest, reference, seconds, length = result
                self.digest.set(digest)
                self.reference.set(reference)
                match = digest == reference
                self.verdict.set("PASS — digest FPGA khớp Python" if match else "FAIL — digest FPGA khác Python")
                self.result_label.configure(foreground="#18723b" if match else "#b52222")
                self.status.set(f"Hoàn tất {length} byte trong {seconds:.3f} s (gồm truyền UART). Có thể gửi message tiếp theo.")
                self.copy_button.configure(state="normal")
            else:
                self.disconnect()
                self.verdict.set("Lỗi giao tiếp — chưa có digest FPGA hợp lệ")
                self.result_label.configure(foreground="#b52222")
                self.status.set("Hãy reset FPGA rồi kết nối lại trước khi gửi message mới.")
                messagebox.showerror("Lỗi UART", result + "\n\nReset FPGA rồi kết nối lại. Giao thức hiện tại không tự đồng bộ lại sau khi mất dữ liệu.")
            self.set_controls()
        self.root.after(60, self.poll)

    def copy_digest(self):
        if self.digest.get():
            self.root.clipboard_clear()
            self.root.clipboard_append(self.digest.get())

    def close(self):
        if self.busy:
            messagebox.showinfo("Đang xử lý", "Hãy chờ nhận digest hoặc thông báo lỗi rồi đóng cửa sổ.")
            return
        self.disconnect()
        self.root.destroy()


if __name__ == "__main__":
    window = tk.Tk()
    SHA256App(window)
    window.mainloop()
