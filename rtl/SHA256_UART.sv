`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/16/2026 10:41:59 AM
// Design Name: 
// Module Name: SHA256_UART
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



module SHA256_UART #(
    parameter integer CLK_HZ = 170_000_000,
    parameter integer BAUD   = 115_200
) (
    input  wire clk,
    input  wire rst_n,
    input  wire uart_rx,
    output wire uart_tx
);
    localparam integer CLKS_PER_BIT = (CLK_HZ + BAUD/2) / BAUD;

    typedef enum logic [1:0] {
        HEADER, START_FRAME, PROCESS_FRAME, SEND_DIGEST
    } state_t;
    state_t state;

    wire [7:0] rx_data;
    wire rx_valid, tx_ready, msg_ready;
    wire tx_valid = (state == SEND_DIGEST);
    wire msg_valid = (state == START_FRAME);
    wire payload_valid = rx_valid && (state == PROCESS_FRAME);
    wire core_start, block_valid, block_ready, last_block, core_done;
    wire [511:0] block_in;
    wire [255:0] digest;

    logic [1:0]   header_index;
    logic [31:0]  msg_length;
    logic [255:0] tx_shift;
    logic [4:0]   tx_index;

    SHA256_UART_RX #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk),
        .rst_n(rst_n),
        .rx(uart_rx),
        .data(rx_data),
        .valid(rx_valid)
    );
    SHA256_UART_TX #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk),
        .rst_n(rst_n), 
        .tx(uart_tx), 
        .data(tx_shift[255:248]),
        .valid(tx_valid), 
        .ready(tx_ready)
    );

    SHA256_Padding u_padding (
        .clk(clk), 
        .rst_n(rst_n), 
        .msg_length(msg_length),
        .msg_valid(msg_valid), 
        .msg_ready(msg_ready),
        .byte_data(rx_data), 
        .byte_valid(payload_valid),
        .byte_ready(), 
        .core_start(core_start), 
        .block_in(block_in),
        .block_valid(block_valid), 
        .block_ready(block_ready),
        .last_block(last_block), 
        .core_done(core_done)
    );
    SHA256_Core u_core (
        .clk(clk), 
        .rst_n(rst_n), 
        .start(core_start), 
        .block_in(block_in),
        .block_valid(block_valid), 
        .block_ready(block_ready),
        .last_block(last_block), 
        .busy(), 
        .done(core_done), 
        .digest(digest)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= HEADER;
            header_index <= 2'd0;
            msg_length   <= 32'd0;
            tx_shift     <= 256'd0;
            tx_index     <= 5'd0;
        end else begin
            case (state)
                HEADER: if (rx_valid) begin
                    msg_length   <= {msg_length[23:0], rx_data};
                    header_index <= header_index + 2'd1;
                    if (header_index == 2'd3)
                        state <= START_FRAME;
                end

                START_FRAME: if (msg_ready)
                    state <= PROCESS_FRAME;

                PROCESS_FRAME: if (core_done) begin
                    tx_shift <= digest;
                    tx_index <= 5'd0;
                    state    <= SEND_DIGEST;
                end

                SEND_DIGEST: if (tx_ready) begin
                    tx_shift <= {tx_shift[247:0], 8'h00};
                    tx_index <= tx_index + 5'd1;
                    if (tx_index == 5'd31)
                        state <= HEADER;
                end

                default: state <= HEADER;
            endcase
        end
    end
endmodule

module SHA256_UART_RX #(
    parameter integer CLKS_PER_BIT = 434
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rx,
    output logic [7:0] data,
    output logic       valid
);
    localparam integer TIMER_WIDTH = $clog2(CLKS_PER_BIT);
    typedef enum logic [1:0] {IDLE, START_BIT, DATA_BITS, STOP_BIT} state_t;
    state_t state;
    (* ASYNC_REG = "TRUE" *) logic rx_meta, rx_sync;
    logic [TIMER_WIDTH-1:0] timer;
    logic [2:0] bit_index;
    logic [7:0] rx_shift;

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= IDLE;
            timer     <= '0;
            bit_index <= '0;
            rx_shift  <= '0;
            data      <= '0;
            valid     <= 1'b0;
        end else begin
            valid <= 1'b0;
            if (timer != 0)
                timer <= timer - 1'b1;

            case (state)
                IDLE: if (!rx_sync) begin
                    timer <= TIMER_WIDTH'(CLKS_PER_BIT/2 - 1);
                    state <= START_BIT;
                end

                START_BIT: if (timer == 0) begin
                    if (!rx_sync) begin
                        timer     <= TIMER_WIDTH'(CLKS_PER_BIT - 1);
                        bit_index <= 3'd0;
                        state     <= DATA_BITS;
                    end else begin
                        state <= IDLE;
                    end
                end

                DATA_BITS: if (timer == 0) begin
                    rx_shift  <= {rx_sync, rx_shift[7:1]};
                    timer     <= TIMER_WIDTH'(CLKS_PER_BIT - 1);
                    bit_index <= bit_index + 3'd1;
                    if (bit_index == 3'd7)
                        state <= STOP_BIT;
                end

                STOP_BIT: if (timer == 0) begin
                    if (rx_sync) begin
                        data  <= rx_shift;
                        valid <= 1'b1;
                    end
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule

module SHA256_UART_TX #(
    parameter integer CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] data,
    input  wire       valid,
    output wire       ready,
    output wire       tx
);
    localparam integer TIMER_WIDTH = $clog2(CLKS_PER_BIT);
    logic [TIMER_WIDTH-1:0] timer;
    logic [3:0] bits_left;
    logic [9:0] tx_frame;

    assign ready = (bits_left == 0);
    assign tx    = tx_frame[0];

    always @(posedge clk) begin
        if (!rst_n) begin
            timer     <= '0;
            bits_left <= '0;
            tx_frame  <= '1;
        end else if (ready) begin
            if (valid) begin
                tx_frame  <= {1'b1, data, 1'b0};
                timer     <= TIMER_WIDTH'(CLKS_PER_BIT - 1);
                bits_left <= 4'd10;
            end
        end else if (timer == 0) begin
            tx_frame  <= {1'b1, tx_frame[9:1]};
            timer     <= TIMER_WIDTH'(CLKS_PER_BIT - 1);
            bits_left <= bits_left - 4'd1;
        end else begin
            timer <= timer - 1'b1;
        end
    end
endmodule

