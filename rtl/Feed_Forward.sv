`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 10:03:51 PM
// Design Name: 
// Module Name: Feed_Forward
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


module Feed_Forward(
    input logic [255:0] hash_q,
    input logic [255:0] work_q,
    output logic [255:0] hash_next
    );
    
    assign hash_next = {
        hash_q[255:224] + work_q[255:224],
        hash_q[223:192] + work_q[223:192],
        hash_q[191:160] + work_q[191:160],
        hash_q[159:128] + work_q[159:128],
        hash_q[127:96] + work_q[127:96],
        hash_q[95:64] + work_q[95:64],
        hash_q[63:32] + work_q[63:32],
        hash_q[31:0] + work_q[31:0]
    };
endmodule
