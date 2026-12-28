`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 10:31:19 PM
// Design Name: 
// Module Name: SHA256_Datapath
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


module SHA256_Datapath(
    input logic clk,
    input logic rst_n,
    input logic [511:0] block_in,
    
    input logic capture_en,
    input logic last_block,
    output logic last_block_q,
    
    input logic sched_load,
    input logic sched_step,
    
    
    input logic round_clr,
    input logic round_en,
    
    input logic work_we,
    input logic work_sel,
    
    input logic hash_sel,
    input logic hash_we,
    output logic [255:0] digest,
    output logic round_last
    );
    logic [511:0] B_reg;
    logic [31:0] W_t, W_next, K_next;
    logic [31:0] P_reg;
    logic [31:0] pre_h, pre_w, pre_k, pre_s, pre_c;
    logic [5:0] t_next;
    logic [5:0] t;
    logic [255:0] work_q , hash_q , work_next , hash_next;
    logic [255:0] work_d;
    logic [255:0] hash_d;
    localparam logic [255:0] SHA256_IV = {
    32'h6a09e667,  // H0
    32'hbb67ae85,  // H1
    32'h3c6ef372,  // H2
    32'ha54ff53a,  // H3
    32'h510e527f,  // H4
    32'h9b05688c,  // H5
    32'h1f83d9ab,  // H6
    32'h5be0cd19   // H7
    };
    
    
    assign work_d = work_next;
    assign hash_d = (hash_sel)? hash_next : SHA256_IV;
    
    Input_Capture u_input_capture(
        .clk(clk),
        .rst_n(rst_n),
        .block_in(block_in),
        .last_block(last_block),
        .capture_en(capture_en),
        .B_reg(B_reg),
        .last_block_q(last_block_q)
    );
    
    Message_Schedule u_message_schedule(
        .clk(clk),
        .rst_n(rst_n),
        .sched_load(sched_load),
        .sched_step(sched_step),
        .B_reg(B_reg),
        .W_t(W_t),
        .W_next(W_next)
    );
    
    Round_Counter u_round_counter(
        .clk(clk),
        .rst_n(rst_n),
        .round_clr(round_clr),
        .round_en(round_en),
        .t(t)
    );
    
    assign t_next = t + 6'd1;
    K_ROM u_k_rom(
        .t(t_next),
        .K_t(K_next)
    );

    assign pre_h = work_sel ? work_q[63:32] : hash_q[31:0];
    assign pre_w = work_sel ? W_next : B_reg[511:480];
    assign pre_k = work_sel ? K_next : 32'h428a2f98;
    assign pre_s = pre_h ^ pre_w ^ pre_k;
    assign pre_c = ((pre_h & pre_w) | (pre_h & pre_k)
                  | (pre_w & pre_k)) << 1;

    always_ff @(posedge clk) begin
        if (!rst_n)
            P_reg <= 32'd0;
        else if (work_we && !work_sel)
            P_reg <= pre_s + pre_c;
        else if (work_we && work_sel && round_en && sched_step && !round_last)
            P_reg <= pre_s + pre_c;
    end

    Round_Datapath_Precompute u_round_datapath(
        .P_t(P_reg),
        .work_sel(work_sel),
        .hash_q(hash_q),
        .work_q(work_q),
        .work_next(work_next)
    );
    
    Work_Registers u_work_registers(
        .clk(clk),
        .rst_n(rst_n),
        .work_we(work_we),
        .work_d(work_d),
        .work_q(work_q)
    );
    
    Hash_Registers u_hash_registers(
        .clk(clk),
        .rst_n(rst_n),
        .hash_we(hash_we),
        .hash_d(hash_d),
        .hash_q(hash_q)
    );
    
    Feed_Forward u_feed_forward(
        .hash_q(hash_q),
        .work_q(work_q),
        .hash_next(hash_next)
    );
    
    assign digest = hash_q;
    assign round_last = (t == 6'd63);
endmodule

