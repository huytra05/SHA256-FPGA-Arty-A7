`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/10/2026 09:53:36 PM
// Design Name: 
// Module Name: Input_Capture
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


module Input_Capture(
    input logic clk,
    input logic rst_n,
    
    input logic [511:0] block_in,
    input logic last_block,
    
    input logic capture_en,
    output logic [511:0] B_reg,
    output logic last_block_q
    );
    
    always_ff @(posedge clk) begin
        if(!rst_n) begin
            B_reg <= 512'b0;
            last_block_q <= 1'b0;
        end
        else if(capture_en) begin
            B_reg <= block_in;
            last_block_q <= last_block;
        end
    end
    
endmodule
