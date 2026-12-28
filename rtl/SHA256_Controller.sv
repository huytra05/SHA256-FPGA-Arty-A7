`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/10/2026 10:50:17 PM
// Design Name: 
// Module Name: SHA256_Controller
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


module SHA256_Controller(
    input logic clk,
    input logic rst_n,
    input logic start,
    input logic block_valid,
    input logic last_block_q,
    input logic round_last,
    
    output logic block_ready,
    output logic capture_en,
    output logic sched_load,
    output logic sched_step,
    output logic round_clr,
    output logic round_en,
    output logic work_we,
    output logic work_sel,
    output logic hash_we,
    output logic hash_sel,
    output logic busy,
    output logic done
    );
    
    logic accept ;
    assign accept = block_valid & block_ready;
    
    assign capture_en = accept;
    
    typedef enum logic [3:0] {
        IDLE,
        WAIT_FIRST,
        LOAD_FIRST,
        INIT_WORK,
        ROUND,
        ACCUM,
        WAIT_NEXT,
        LOAD_NEXT,
        DONE
    } state_t;
    
    state_t state , next_state;
    
    always_comb begin
        next_state = state;
        case(state)
            IDLE: begin
                if(start) next_state = WAIT_FIRST;
                else next_state = IDLE;
            end
            WAIT_FIRST: begin 
                if(accept) next_state = LOAD_FIRST;
                else next_state = WAIT_FIRST;
            end
            LOAD_FIRST: begin
                next_state = INIT_WORK;
            end
            INIT_WORK: begin
                next_state = ROUND;
            end
            ROUND: begin
                if(round_last) next_state = ACCUM;
                else next_state = ROUND;
            end
            ACCUM: begin
                if(last_block_q) next_state = DONE;
                else next_state = WAIT_NEXT;
            end
            WAIT_NEXT: begin
                if(accept) next_state = LOAD_NEXT;
                else next_state = WAIT_NEXT;
            end
            LOAD_NEXT: begin
                next_state = ROUND;
            end
            DONE: begin
                next_state = IDLE;
            end
            default: next_state = IDLE;
        endcase
    end
    
    always_ff @(posedge clk) begin
        if(!rst_n) begin
            state <= IDLE;
        end
       else begin
            state <= next_state;
       end
    end
    
    always_comb begin
         block_ready = 1'b0;
         sched_load = 1'b0;
         sched_step = 1'b0;
         round_clr = 1'b0;
         round_en = 1'b0;
         work_we = 1'b0;
         work_sel = 1'b0;
         hash_we = 1'b0;
         hash_sel = 1'b0;
         busy = 1'b0;
         done = 1'b0;
         
         case(state)
            IDLE: begin
            end
            WAIT_FIRST: begin
                block_ready = 1'b1;
                busy = 1'b1;
            end
            LOAD_FIRST: begin
                busy = 1'b1;
                sched_load = 1'b1;
                round_clr = 1'b1;
                hash_sel = 1'b0;
                hash_we = 1'b1;
            end
            INIT_WORK: begin
                busy = 1'b1;
                work_sel = 1'b0;
                work_we = 1'b1;
            end
            ROUND: begin
                busy = 1'b1;
                work_sel = 1'b1;
                work_we = 1'b1;
                round_en = 1'b1;
                sched_step = 1'b1;
            end
            ACCUM: begin
                hash_we = 1'b1;
                hash_sel = 1'b1;
                busy = 1'b1;
            end
            WAIT_NEXT: begin
                busy = 1'b1;
                block_ready = 1'b1;
            end
            LOAD_NEXT: begin
                sched_load = 1'b1;
                round_clr = 1'b1;
                work_sel = 1'b0;
                work_we = 1'b1;
                busy = 1'b1;
            end
            DONE: begin
                done = 1'b1;
            end
            default: begin
            end
         endcase
    end
    
endmodule
