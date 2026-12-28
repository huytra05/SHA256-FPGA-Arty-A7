`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/16/2026 05:05:43 PM
// Design Name: 
// Module Name: SHA256_Arty_A7_Top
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




module SHA256_Arty_A7_Top (
    input  wire clk100,
    input  wire reset_btn,
    input  wire uart_rx,
    output wire uart_tx
);
    wire feedback, feedback_buf, clk50_raw, clk50, locked;
    wire reset_request = reset_btn || !locked;
    (* ASYNC_REG = "TRUE" *) logic [1:0] reset_sync = 2'b00;

    
    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0),
        .DIVCLK_DIVIDE(2),
        .CLKFBOUT_MULT_F(17.0),
        .CLKOUT0_DIVIDE_F(5.0)
    ) u_mmcm (
        .CLKIN1(clk100), .CLKFBIN(feedback_buf), .CLKFBOUT(feedback),
        .CLKOUT0(clk50_raw), .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG u_feedback (.I(feedback), .O(feedback_buf));
    BUFG u_clk50    (.I(clk50_raw), .O(clk50));

    always @(posedge clk50 or posedge reset_request) begin
        if (reset_request)
            reset_sync <= 2'b00;
        else
            reset_sync <= {reset_sync[0], 1'b1};
    end

    SHA256_UART u_sha256_uart (
        .clk(clk50), .rst_n(reset_sync[1]), .uart_rx(uart_rx), .uart_tx(uart_tx)
    );
endmodule

