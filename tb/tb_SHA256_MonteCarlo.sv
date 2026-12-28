`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/24/2026 11:13:32 AM
// Design Name: 
// Module Name: tb_SHA256_MonteCarlo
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


module tb_SHA256_MonteCarlo;
    parameter VECTOR_DIR = "tb/vectors";
    parameter integer RUN_CHECKPOINTS = 100;
    parameter integer MAX_WAIT_CYCLES = 2000;
    localparam integer HASHES_PER_CHECKPOINT = 1000;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [31:0] msg_length = 32'd96;
    logic msg_valid = 1'b0;
    wire msg_ready;
    logic [7:0] byte_data = 8'd0;
    logic byte_valid = 1'b0;
    wire byte_ready, core_start, block_valid, block_ready, last_block;
    wire core_done, core_busy;
    wire [511:0] block_in;
    wire [255:0] digest;

    logic [255:0] initial_seed;
    logic [255:0] expected [0:99];
    logic [255:0] seed, md0, md1, md2, result_digest;
    logic [767:0] payload;
    logic [1023:0] expected_padded;
    integer checkpoint_index = -1;
    integer hash_index = -1;
    integer hashes_completed = 0;
    integer accepted_blocks = 0;
    integer message_cycles = 0;
    bit transaction_active = 1'b0;

    always #2.941176 clk = ~clk; 

    SHA256_Padding u_padding (
        .clk(clk), .rst_n(rst_n), .msg_length(msg_length),
        .msg_valid(msg_valid), .msg_ready(msg_ready),
        .byte_data(byte_data), .byte_valid(byte_valid), .byte_ready(byte_ready),
        .core_start(core_start), .block_in(block_in), .block_valid(block_valid),
        .block_ready(block_ready), .last_block(last_block), .core_done(core_done)
    );
    SHA256_Core u_core (
        .clk(clk), .rst_n(rst_n), .start(core_start),
        .block_in(block_in), .block_valid(block_valid),
        .block_ready(block_ready), .last_block(last_block),
        .busy(core_busy), .done(core_done), .digest(digest)
    );

    // Sample handshakes at the active clock edge, before nonblocking updates.
    always @(posedge clk) begin
        if (rst_n && transaction_active) begin
            message_cycles = message_cycles + 1;
            if (message_cycles > MAX_WAIT_CYCLES)
                $fatal(1, "MCT timeout: COUNT=%0d hash=%0d blocks=%0d busy=%b",
                       checkpoint_index, hash_index, accepted_blocks, core_busy);
            if (block_valid && block_ready) begin
                if (accepted_blocks == 0) begin
                    if (block_in !== expected_padded[1023:512] || last_block !== 1'b0)
                        $fatal(1, "Wrong first padded block: COUNT=%0d hash=%0d",
                               checkpoint_index, hash_index);
                end else if (accepted_blocks == 1) begin
                    if (block_in !== expected_padded[511:0] || last_block !== 1'b1)
                        $fatal(1, "Wrong final padded block: COUNT=%0d hash=%0d",
                               checkpoint_index, hash_index);
                end else
                    $fatal(1, "More than two blocks for one 96-byte MCT message");
                accepted_blocks = accepted_blocks + 1;
            end
        end
    end

    // Fixed-width $fgetc parser, avoiding formatted reads into dynamic strings.
    function automatic bit is_space(input integer c);
        is_space = (c == 32 || c == 9 || c == 10 || c == 13);
    endfunction
    function automatic integer hex_value(input integer c);
        if (c >= 48 && c <= 57) hex_value = c - 48;
        else if (c >= 65 && c <= 70) hex_value = c - 65 + 10;
        else if (c >= 97 && c <= 102) hex_value = c - 97 + 10;
        else hex_value = -1;
    endfunction
    task automatic next_nonspace(input integer fd, output integer c);
        c = $fgetc(fd);
        while (is_space(c)) c = $fgetc(fd);
    endtask
    task automatic finish_line(input integer fd, input integer first_c);
        integer c;
        c = first_c;
        while (c != -1 && c != 10) begin
            if (!is_space(c)) $fatal(1, "Unexpected extra data in Monte RSP field");
            c = $fgetc(fd);
        end
    endtask
    task automatic read_field(input integer fd, output reg [63:0] field);
        integer c, n;
        field = 64'd0;
        next_nonspace(fd, c);
        while (c == 35 || c == 91) begin // # comment or [L = 32]
            while (c != -1 && c != 10) c = $fgetc(fd);
            next_nonspace(fd, c);
        end
        n = 0;
        while (c != -1 && !is_space(c)) begin
            n = n + 1;
            if (n > 8) $fatal(1, "Invalid Monte RSP field name");
            field = {field[55:0], 8'(c)};
            c = $fgetc(fd);
        end
    endtask
    task automatic expect_equal(input integer fd);
        integer c;
        next_nonspace(fd, c);
        if (c != 61) $fatal(1, "Expected '=' in Monte RSP");
    endtask
    task automatic read_hex256(input integer fd, output logic [255:0] value);
        integer c, h, digits;
        value = 256'd0;
        digits = 0;
        next_nonspace(fd, c);
        h = hex_value(c);
        while (h >= 0) begin
            digits = digits + 1;
            if (digits > 64) $fatal(1, "Monte RSP digest/seed exceeds 64 hex digits");
            value = {value[251:0], 4'(h)};
            c = $fgetc(fd);
            h = hex_value(c);
        end
        if (digits != 64) $fatal(1, "Monte RSP digest/seed needs exactly 64 hex digits");
        finish_line(fd, c);
    endtask
    task automatic read_count(input integer fd, output integer value);
        integer c, digits;
        value = 0;
        digits = 0;
        next_nonspace(fd, c);
        while (c >= 48 && c <= 57) begin
            digits = digits + 1;
            if (digits > 3) $fatal(1, "Invalid Monte COUNT");
            value = value * 10 + c - 48;
            c = $fgetc(fd);
        end
        if (digits == 0) $fatal(1, "Missing Monte COUNT value");
        finish_line(fd, c);
    endtask
    task automatic load_vectors;
        integer fd, count_value, j;
        reg [63:0] field;
        logic [255:0] parsed_digest;
        $display("Opening file: %s/SHA256Monte.rsp", VECTOR_DIR);
        fd = $fopen({VECTOR_DIR, "/SHA256Monte.rsp"}, "r");
        if (fd == 0) begin
            $fatal(1, "Cannot open SHA256Monte.rsp: check VECTOR_DIR and unzip first");
        end else begin
            read_field(fd, field);
            if (field != "Seed") $fatal(1, "Expected Seed in Monte RSP");
            expect_equal(fd);
            read_hex256(fd, initial_seed);
            for (j = 0; j < 100; j = j + 1) begin
                read_field(fd, field);
                if (field != "COUNT") $fatal(1, "Expected COUNT=%0d in Monte RSP", j);
                expect_equal(fd);
                read_count(fd, count_value);
                if (count_value != j) $fatal(1, "Monte COUNT out of order: expected %0d", j);
                read_field(fd, field);
                if (field != "MD") $fatal(1, "Missing MD for COUNT=%0d", j);
                expect_equal(fd);
                read_hex256(fd, parsed_digest);
                expected[j] = parsed_digest;
            end
            read_field(fd, field);
            if (field != 0) $fatal(1, "Unexpected field after COUNT=99");
            $fclose(fd);
            $display("Loaded seed and all 100 NIST checkpoints.");
        end
    endtask

    task automatic hash_message96(
        input logic [767:0] message_bits,
        output logic [255:0] hash_result
    );
        integer i, waited;
        // All stimulus changes on falling edges to avoid races with the DUT.
        @(negedge clk);
        waited = 0;
        while (msg_ready !== 1'b1 || core_busy !== 1'b0 || core_done !== 1'b0) begin
            @(negedge clk);
            waited = waited + 1;
            if (waited >= MAX_WAIT_CYCLES)
                $fatal(1, "DUT not ready: COUNT=%0d hash=%0d", checkpoint_index, hash_index);
        end
        // SHA-256 padding of a 96-byte message: two 64-byte blocks, 768 bits.
        expected_padded = {message_bits, 8'h80, 184'd0, 64'd768};
        accepted_blocks = 0;
        message_cycles = 0;
        transaction_active = 1'b1;
        msg_length = 32'd96;
        msg_valid = 1'b1;
        @(posedge clk);
        if (msg_ready !== 1'b1) $fatal(1, "Message header handshake failed");
        @(negedge clk);
        msg_valid = 1'b0;

        for (i = 0; i < 96; i = i + 1) begin
            byte_data = message_bits[767 - 8*i -: 8];
            byte_valid = 1'b1;
            @(posedge clk);
            while (byte_ready !== 1'b1) @(posedge clk);
            @(negedge clk);
        end
        byte_valid = 1'b0;
        byte_data = 8'd0;
        while (core_done !== 1'b1) @(negedge clk);
        hash_result = digest;
        if ((^hash_result) === 1'bx) $fatal(1, "Digest contains X/Z");
        if (accepted_blocks != 2)
            $fatal(1, "Expected two accepted blocks, got %0d", accepted_blocks);
        hashes_completed = hashes_completed + 1;
        transaction_active = 1'b0;
    endtask

    initial begin
        if (RUN_CHECKPOINTS < 1 || RUN_CHECKPOINTS > 100)
            $fatal(1, "RUN_CHECKPOINTS must be 1..100");
        if (MAX_WAIT_CYCLES < 1) $fatal(1, "MAX_WAIT_CYCLES must be positive");
        load_vectors();
        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);
        seed = initial_seed;
        $display("Starting MCT: %0d checkpoints, 1000 hashes each; reset only once.", RUN_CHECKPOINTS);
        for (checkpoint_index = 0; checkpoint_index < RUN_CHECKPOINTS;
             checkpoint_index = checkpoint_index + 1) begin
            md0 = seed;
            md1 = seed;
            md2 = seed;
            for (hash_index = 0; hash_index < HASHES_PER_CHECKPOINT;
                 hash_index = hash_index + 1) begin
                payload = {md0, md1, md2};
                hash_message96(payload, result_digest);
                md0 = md1;
                md1 = md2;
                md2 = result_digest;
            end
            if (md2 !== expected[checkpoint_index]) begin
                $display("Expected: %064h", expected[checkpoint_index]);
                $display("Received: %064h", md2);
                $fatal(1, "MONTE CARLO FAIL COUNT=%0d after %0d hashes",
                       checkpoint_index, hashes_completed);
            end
            $display("PASS COUNT=%0d hashes=%0d MD=%064h",
                     checkpoint_index, hashes_completed, md2);
            seed = md2;
        end
        if (RUN_CHECKPOINTS == 100)
            $display("ALL NIST MONTE CARLO CHECKPOINTS PASSED: 100 checkpoints, 100000 hashes");
        else
            $display("PARTIAL MCT PASSED: %0d/100 checkpoints, %0d hashes; full MCT not completed",
                     RUN_CHECKPOINTS, hashes_completed);
        $finish;
    end
endmodule

