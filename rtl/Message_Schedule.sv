`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 03:55:33 PM
// Design Name: 
// Module Name: Message_Schedule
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


module Message_Schedule(
    input logic clk,
    input logic rst_n,
    input logic sched_load,
    input logic sched_step,
    input logic [511:0] B_reg,
    
    output logic [31:0] W_t,
    output logic [31:0] W_next
    );
    
    logic [31:0]Q[0:15];
    logic [31:0] W_new;
    
    function automatic logic [31:0] sigma0(input logic [31:0] x);
        return {x[6:0],x[31:7]}^{x[17:0],x[31:18]}^(x >> 3);
    endfunction
    function automatic logic [31:0] sigma1(input logic [31:0] x);
        return {x[16:0],x[31:17]}^{x[18:0], x[31:19]}^(x >> 10);
    endfunction
    
    assign W_new = sigma1(Q[14]) + Q[9] + sigma0(Q[1]) + Q[0];
    assign W_t = Q[0];
    assign W_next = Q[1];
    
    always_ff @(posedge clk) begin
        if(!rst_n) begin
            for(int i = 0 ; i < 16 ; i++) begin
                Q[i] <= 32'h00;
            end
        end
        else if(sched_load) begin
            for(int i = 0 ; i < 16 ; i++) begin
                Q[i] <= B_reg[511 - i*32 -: 32];
            end
        end
        else if(sched_step) begin
            for(int i = 0 ; i < 15 ; i++) begin
                Q[i] <= Q[i+1];
            end
            Q[15] <= W_new;
        end
    end
    
    
endmodule
