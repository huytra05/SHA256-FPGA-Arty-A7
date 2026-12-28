`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 02:40:16 PM
// Design Name: 
// Module Name: Round_Counter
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


module Round_Counter(
    input logic clk,
    input logic rst_n,
    input logic round_clr,
    input logic round_en,
    output logic [5:0] t
    );
    
    always_ff @(posedge clk) begin
        if(!rst_n) begin
            t <= 6'b0;
        end
        else if(round_clr) begin
            t <= 6'b0;
        end
        else if(round_en) begin
            t <= t + 6'd1;
        end
    end
endmodule
