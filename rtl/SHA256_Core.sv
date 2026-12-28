`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/12/2026 09:57:02 PM
// Design Name: 
// Module Name: SHA256_Core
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


module SHA256_Core(
    input logic clk,
    input logic rst_n,
    input logic start,
    input logic block_valid,
    input logic [511:0] block_in,
    input logic last_block,
    
    output logic block_ready,
    output logic busy,
    output logic done,
    output logic [255:0] digest
    );
    
    logic last_block_q;
    logic round_last;
    logic capture_en;
    logic sched_load;
    logic sched_step;
    logic round_clr;
    logic round_en;
    logic work_we;
    logic work_sel;
    logic hash_we;
    logic hash_sel;
    
    SHA256_Controller u_sha256_controller(
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .block_valid(block_valid),
        .last_block_q(last_block_q),
        .round_last(round_last),
        .block_ready(block_ready),
        .capture_en(capture_en),
        .sched_load(sched_load),
        .sched_step(sched_step),
        .round_clr(round_clr),
        .round_en(round_en),
        .work_we(work_we),
        .work_sel(work_sel),
        .hash_we(hash_we),
        .hash_sel(hash_sel),
        .busy(busy),
        .done(done)
    );
    
    SHA256_Datapath u_sha256_datapath(
        .clk(clk),
        .rst_n(rst_n),
        .block_in(block_in),
        .capture_en(capture_en),
        .last_block(last_block),
        .last_block_q(last_block_q),
        .sched_load(sched_load),
        .sched_step(sched_step),
        .round_clr(round_clr),
        .round_en(round_en),
        .work_we(work_we),
        .work_sel(work_sel),
        .hash_sel(hash_sel),
        .hash_we(hash_we),
        .round_last(round_last),
        .digest(digest)
    );
endmodule
