`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 05:36:07 PM
// Design Name: 
// Module Name: tb_Message_Schedule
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


module tb_Message_Schedule;

    logic clk = 0;
    logic rst_n;
    logic sched_load;
    logic sched_step;
    logic [511:0] B_reg;
    logic [31:0] W_t;

    // Golden reference: 64 words
    logic [31:0] golden [0:63];
    logic [31:0] expected_w;

    int round_idx = 0;
    int check_count = 0;
    bit initialized = 0;
    bit block_loaded = 0;

    logic [511:0] random_block;

    // Standard padded block for "abc"
    localparam logic [511:0] ABC_BLOCK = {
        32'h61626380,
        {14{32'h00000000}},
        32'h00000018
    };

    // DUT
    Message_Schedule dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .sched_load (sched_load),
        .sched_step (sched_step),
        .B_reg   (B_reg),
        .W_t        (W_t)
    );

    // Clock period = 10 ns
    always #5 clk = ~clk;

    // Reference ROTR
    function automatic logic [31:0] rotr32(
        input logic [31:0] x,
        input int n
    );
        return (x >> n) | (x << (32 - n));
    endfunction

    function automatic logic [31:0] sigma0_ref(
        input logic [31:0] x
    );
        return rotr32(x, 7)
             ^ rotr32(x, 18)
             ^ (x >> 3);
    endfunction

    function automatic logic [31:0] sigma1_ref(
        input logic [31:0] x
    );
        return rotr32(x, 17)
             ^ rotr32(x, 19)
             ^ (x >> 10);
    endfunction

    // Generate all 64 expected words
    task automatic build_reference(
        input logic [511:0] msg
    );
        for (int i = 0; i < 16; i++) begin
            golden[i] = msg[511 - 32*i -: 32];
        end

        for (int i = 16; i < 64; i++) begin
            golden[i] = sigma1_ref(golden[i-2])
                      + golden[i-7]
                      + sigma0_ref(golden[i-15])
                      + golden[i-16];
        end
    endtask

    // Drive signals and automatically check output
    task automatic apply_cycle(
        input logic rst_i,
        input logic load_i,
        input logic step_i,
        input logic [511:0] msg_i,
        input string test_name
    );
        // Set inputs on falling clock edge
        @(negedge clk);

        rst_n      = rst_i;
        sched_load = load_i;
        sched_step = step_i;
        B_reg   = msg_i;

        // Output must not change before rising edge
        #1;
        if (initialized && W_t !== expected_w) begin
            $fatal(1,
                "FAIL before clock: %s | W_t=%08h expected=%08h",
                test_name, W_t, expected_w);
        end

        @(posedge clk);

        // Update golden model
        if (!rst_i) begin
            expected_w  = 32'd0;
            round_idx   = 0;
            block_loaded = 0;
        end
        else if (load_i) begin
            build_reference(msg_i);
            round_idx    = 0;
            expected_w   = golden[0];
            block_loaded = 1;
        end
        else if (step_i && block_loaded) begin
            if (round_idx >= 63) begin
                $fatal(1,
                    "Testbench attempted STEP beyond W63");
            end

            round_idx++;
            expected_w = golden[round_idx];
        end

        // Wait for DUT nonblocking assignments
        #1;
        initialized = 1;
        check_count++;

        if (W_t !== expected_w) begin
            $fatal(1,
                "FAIL: %s | round=%0d | W_t=%08h expected=%08h",
                test_name, round_idx, W_t, expected_w);
        end
    endtask

    initial begin
        rst_n      = 1;
        sched_load = 0;
        sched_step = 0;
        B_reg  = '0;
        expected_w = '0;

        // TC01: Reset priority
        apply_cycle(0, 1, 1, ABC_BLOCK, "Reset priority");
        $display("PASS TC01: Synchronous reset");

        // TC02: Hold after reset
        repeat (3)
            apply_cycle(1, 0, 0, ABC_BLOCK, "Hold");
        $display("PASS TC02: Hold after reset");

        // TC03: Load ABC block
        apply_cycle(1, 1, 0, ABC_BLOCK, "Load ABC");

        if (W_t !== 32'h61626380)
            $fatal(1, "ABC W0 incorrect");

        $display("PASS TC03: Load ABC");
        $display("W[0] = %08h", W_t);

        // TC04 + TC05: Verify W1 to W63
        for (int i = 1; i <= 63; i++) begin

            // TC06: Pause at several rounds
            if (i == 7 || i == 16 || i == 40) begin
                repeat (2)
                    apply_cycle(1, 0, 0, ABC_BLOCK, "Pause");
            end

            apply_cycle(1, 0, 1, ABC_BLOCK, "Schedule STEP");

            $display("W[%0d] = %08h", i, W_t);

            // Independent known values for ABC
            if (i == 15 && W_t !== 32'h00000018)
                $fatal(1, "ABC W15 incorrect");

            if (i == 16 && W_t !== 32'h61626380)
                $fatal(1, "ABC W16 incorrect");

            if (i == 17 && W_t !== 32'h000f0000)
                $fatal(1, "ABC W17 incorrect");

            if (i == 63 && W_t !== 32'h12b1edeb)
                $fatal(1, "ABC W63 incorrect");
        end

        $display("PASS TC04: W0 to W15");
        $display("PASS TC05: W16 to W63");
        $display("PASS TC06: Pause and resume");

        // TC07: Hold at W63
        repeat (3)
            apply_cycle(1, 0, 0, ABC_BLOCK, "Hold W63");

        $display("PASS TC07: Hold at W63");

        // TC08: Reload during active processing
        for (int j = 0; j < 16; j++)
            random_block[511 - 32*j -: 32] = $urandom;

        apply_cycle(1, 1, 0, random_block, "Load new block");

        repeat (10)
            apply_cycle(1, 0, 1, random_block, "Partial processing");

        apply_cycle(1, 1, 0, ABC_BLOCK, "Reload midway");

        $display("PASS TC08: Reload midway");

        // TC09: LOAD and STEP asserted together
        // LOAD must take priority
        apply_cycle(1, 1, 1, ABC_BLOCK, "LOAD priority");

        if (W_t !== 32'h61626380)
            $fatal(1, "LOAD priority incorrect");

        $display("PASS TC09: LOAD priority over STEP");

        // TC10: Consecutive LOAD cycles
        repeat (3)
            apply_cycle(1, 1, 1, ABC_BLOCK, "Consecutive LOAD");

        $display("PASS TC10: Consecutive LOAD");

        // TC11: Reset in the middle of processing
        repeat (5)
            apply_cycle(1, 0, 1, ABC_BLOCK, "Before reset");

        apply_cycle(0, 0, 1, ABC_BLOCK, "Reset midway");

        $display("PASS TC11: Reset midway");

        // TC12: Random block stress testing
        for (int test = 0; test < 5; test++) begin

            for (int j = 0; j < 16; j++) begin
                random_block[511 - 32*j -: 32] = $urandom;
            end

            apply_cycle(1, 1, 0, random_block, "Random LOAD");

            for (int i = 1; i <= 63; i++) begin
                if (i % 13 == 0)
                    apply_cycle(1, 0, 0, random_block, "Random pause");

                apply_cycle(1, 0, 1, random_block, "Random STEP");
            end
        end

        $display("PASS TC12: Random block stress testing");

        $display("==================================");
        $display("ALL MESSAGE SCHEDULE TESTS PASSED!");
        $display("Total checked cycles = %0d", check_count);
        $display("==================================");

        $finish;
    end

endmodule
