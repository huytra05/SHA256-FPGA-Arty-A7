`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 09:51:08 PM
// Design Name: 
// Module Name: Hash_Registers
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


module Hash_Registers(
    input logic clk,
    input logic rst_n,
    input logic hash_we,
    input logic [255:0] hash_d,
    output logic [255:0] hash_q
    );
    
    always_ff @(posedge clk) begin
        if(!rst_n) begin
            hash_q <= '0;
        end
        else if(hash_we) begin
            hash_q <= hash_d;
        end
    end
endmodule
