`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/16/2026 10:53:10 AM
// Design Name: 
// Module Name: tb_SHA256_UART
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////



module tb_SHA256_UART;
    localparam integer PC_BIT_NS = 8681;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic pc_tx = 1'b1;
    wire pc_rx;

    always #10 clk = ~clk;

    SHA256_UART dut (
        .clk(clk), .rst_n(rst_n), .uart_rx(pc_tx), .uart_tx(pc_rx)
    );

    task automatic send_byte(input logic [7:0] data);
        pc_tx = 1'b0;
        #PC_BIT_NS;
        for (int i = 0; i < 8; i++) begin
            pc_tx = data[i];
            #PC_BIT_NS;
        end
        pc_tx = 1'b1;
        #PC_BIT_NS;
    endtask

    task automatic receive_byte(output logic [7:0] data);
        @(negedge pc_rx);
        #(PC_BIT_NS + PC_BIT_NS / 2);
        for (int i = 0; i < 8; i++) begin
            data[i] = pc_rx;
            #PC_BIT_NS;
        end
        if (pc_rx !== 1'b1)
            $fatal(1, "Missing UART stop bit");
    endtask

    task automatic check_message(
        input logic [31:0] length,
        input logic [255:0] expected
    );
        logic [7:0] rx_byte;
        logic [255:0] response;
        fork
            begin
                send_byte(length[31:24]);
                send_byte(length[23:16]);
                send_byte(length[15:8]);
                send_byte(length[7:0]);
                for (int i = 0; i < length; i++) begin
                    if (length == 3)
                        send_byte(8'h61 + 8'(i));
                    else
                        send_byte(8'h61);
                end
            end
            begin
                // Full duplex: the response can start during the final stop bit.
                for (int i = 0; i < 32; i++) begin
                    receive_byte(rx_byte);
                    response[255 - 8*i -: 8] = rx_byte;
                end
            end
        join

        if (response !== expected)
            $fatal(1, "%0d bytes: expected %064h, got %064h", length, expected, response);
        $display("PASS %0d bytes: %064h", length, response);
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        check_message(0,   256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);
        check_message(3,   256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
        check_message(55,  256'h9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318);
        check_message(56,  256'hb35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a);
        check_message(63,  256'h7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34);
        check_message(64,  256'hffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb);
        check_message(65,  256'h635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0);
        check_message(120, 256'h2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c);
        check_message(3,   256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
        $display("PASS all UART SHA-256 vectors");
        $finish;
    end

    initial #100_000_000 $fatal(1, "UART SHA-256 testbench timeout");
endmodule

