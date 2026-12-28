`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/13/2026 05:25:57 PM
// Design Name: 
// Module Name: SHA256_Padding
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


module SHA256_Padding (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [31:0]  msg_length,       
    input  wire         msg_valid,
    output wire         msg_ready,
    input  wire [7:0]   byte_data,
    input  wire         byte_valid,
    output wire         byte_ready,
    output wire         core_start,
    output wire [511:0] block_in,
    output wire         block_valid,
    input  wire         block_ready,
    output logic        last_block,
    input  wire         core_done
);
    typedef enum logic [2:0] {
        IDLE, RECEIVE, PAD_MARK, PAD_ZERO, PAD_LENGTH, SEND_BLOCK, WAIT_DONE
    } state_t;
    state_t state, resume_state;

    logic [31:0] remaining;
    logic [63:0] length_shift;
    logic [5:0]  byte_pos;
    logic [511:0] block_buffer;
    logic        append_byte;
    logic [7:0]  next_byte;

    assign msg_ready   = (state == IDLE);
    assign byte_ready  = (state == RECEIVE);
    assign core_start  = msg_valid && msg_ready;
    assign block_in    = block_buffer;
    assign block_valid = (state == SEND_BLOCK);

    always @* begin
        append_byte = 1'b0;
        next_byte   = 8'h00;
        case (state)
            RECEIVE: begin
                append_byte = byte_valid;
                next_byte   = byte_data;
            end
            PAD_MARK: begin
                append_byte = 1'b1;
                next_byte   = 8'h80;
            end
            PAD_ZERO: append_byte = 1'b1;
            PAD_LENGTH: begin
                append_byte = 1'b1;
                next_byte   = length_shift[63:56];
            end
            default: begin end
        endcase
    end

    
    always @(posedge clk)
        if (rst_n && append_byte)
            block_buffer <= {block_buffer[503:0], next_byte};

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= IDLE;
            resume_state <= IDLE;
            remaining    <= 32'd0;
            length_shift <= 64'd0;
            byte_pos     <= 6'd0;
            last_block   <= 1'b0;
        end else begin
            if (append_byte)
                byte_pos <= byte_pos + 6'd1;

            case (state)
                IDLE: if (core_start) begin
                    remaining    <= msg_length;
                    length_shift <= {29'd0, msg_length, 3'b000};
                    byte_pos     <= 6'd0;
                    last_block   <= 1'b0;
                    state        <= (msg_length == 0) ? PAD_MARK : RECEIVE;
                end

                RECEIVE: if (byte_valid) begin
                    remaining <= remaining - 32'd1;
                    if (byte_pos == 6'd63) begin
                        resume_state <= (remaining == 32'd1) ? PAD_MARK : RECEIVE;
                        state        <= SEND_BLOCK;
                    end else if (remaining == 32'd1) begin
                        state <= PAD_MARK;
                    end
                end

                PAD_MARK: begin
                    if (byte_pos == 6'd63) begin
                        resume_state <= PAD_ZERO;
                        state        <= SEND_BLOCK;
                    end else begin
                        state <= (byte_pos == 6'd55) ? PAD_LENGTH : PAD_ZERO;
                    end
                end

                PAD_ZERO: begin
                    if (byte_pos == 6'd63) begin
                        resume_state <= PAD_ZERO;
                        state        <= SEND_BLOCK;
                    end else if (byte_pos == 6'd55) begin
                        state <= PAD_LENGTH;
                    end
                end

                PAD_LENGTH: begin
                    length_shift <= {length_shift[55:0], 8'h00};
                    if (byte_pos == 6'd63) begin
                        last_block <= 1'b1;
                        state      <= SEND_BLOCK;
                    end
                end

                SEND_BLOCK: if (block_ready)
                    state <= last_block ? WAIT_DONE : resume_state;

                WAIT_DONE: if (core_done)
                    state <= IDLE;

                default: state <= IDLE;
            endcase
        end
    end
endmodule

