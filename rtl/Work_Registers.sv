`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 09:00:00 PM
// Design Name: 
// Module Name: Work_Registers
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


module Work_Registers(
    input logic clk,
    input logic rst_n,
    input logic work_we,
    input logic [255:0] work_d,
    output logic [255:0] work_q
    );
    
    always_ff @(posedge clk) begin
        if(!rst_n) begin
            work_q <= '0;
        end
        else if(work_we) begin
            work_q <= work_d;
        end
    end
    
endmodule
