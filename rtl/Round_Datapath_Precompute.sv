`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/29/2026 02:29:21 PM
// Design Name: 
// Module Name: Round_Datapath_Precompute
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


module Round_Datapath_Precompute (
    input  logic [31:0]  P_t,
    input  logic         work_sel, 
    input  logic [255:0] hash_q,
    input  logic [255:0] work_q,
    output logic [255:0] work_next
);
    logic [31:0] a, b, c, d, e, f, g, h;
    logic [31:0] sigma0_a, sigma1_e, choose_efg, majority_abc;
    logic [31:0] a0_s, a0_c, a1_s, a1_c, a2_s, a2_c;
    logic [31:0] e0_s, e0_c, e1_s, e1_c;
    logic [31:0] a_next, e_next;
    
    (* keep = "true" *) logic [31:0] a_add_x, a_add_y;
    (* keep = "true" *) logic [31:0] e_add_x, e_add_y;

    function automatic logic [31:0] SIGMA0(input logic [31:0] x);
        return {x[1:0], x[31:2]} ^ {x[12:0], x[31:13]}
             ^ {x[21:0], x[31:22]};
    endfunction
    function automatic logic [31:0] SIGMA1(input logic [31:0] x);
        return {x[5:0], x[31:6]} ^ {x[10:0], x[31:11]}
             ^ {x[24:0], x[31:25]};
    endfunction
    function automatic logic [31:0] csa_sum(input logic [31:0] x, y, z);
        return x ^ y ^ z;
    endfunction
    function automatic logic [31:0] csa_carry(input logic [31:0] x, y, z);
        return ((x & y) | (x & z) | (y & z)) << 1;
    endfunction

    assign {a, b, c, d, e, f, g, h} = work_q;
    assign sigma0_a = SIGMA0(a);
    assign sigma1_e = SIGMA1(e);
    assign choose_efg = (e & f) ^ (~e & g);
    assign majority_abc = (a & b) ^ (a & c) ^ (b & c);

    
    assign a0_s = csa_sum  (P_t, sigma0_a, majority_abc);
    assign a0_c = csa_carry(P_t, sigma0_a, majority_abc);
    assign a1_s = csa_sum  (a0_s, a0_c, choose_efg);
    assign a1_c = csa_carry(a0_s, a0_c, choose_efg);
    assign a2_s = csa_sum  (a1_s, a1_c, sigma1_e);
    assign a2_c = csa_carry(a1_s, a1_c, sigma1_e);
    assign a_add_x = work_sel ? a2_s : hash_q[255:224];
    assign a_add_y = work_sel ? a2_c : 32'd0;
    assign a_next = a_add_x + a_add_y;

    
    assign e0_s = csa_sum  (P_t, d, choose_efg);
    assign e0_c = csa_carry(P_t, d, choose_efg);
    assign e1_s = csa_sum  (e0_s, e0_c, sigma1_e);
    assign e1_c = csa_carry(e0_s, e0_c, sigma1_e);
    assign e_add_x = work_sel ? e1_s : hash_q[127:96];
    assign e_add_y = work_sel ? e1_c : 32'd0;
    assign e_next = e_add_x + e_add_y;

    
    assign work_next = {
        a_next,
        work_sel ? a : hash_q[223:192],
        work_sel ? b : hash_q[191:160],
        work_sel ? c : hash_q[159:128],
        e_next,
        work_sel ? e : hash_q[95:64],
        work_sel ? f : hash_q[63:32],
        work_sel ? g : hash_q[31:0]
    };
endmodule


