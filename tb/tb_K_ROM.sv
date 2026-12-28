`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 02:28:55 PM
// Design Name: 
// Module Name: tb_K_ROM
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


module tb_K_ROM;
    logic [5:0] t;
    logic [31:0] K_t;
    
    K_ROM dut(
        .t(t),
        .K_t(K_t)
    );
    
    initial begin
        for(int i = 0 ; i < 64 ; i++) begin
            t = 6'(i);
            #1;
            $display("t = %0d | K_t = %08h",t,K_t);
        end
        $finish;
    end
    
endmodule
