`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/10/2026 10:18:54 PM
// Design Name: 
// Module Name: tb_Input_Capture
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


module tb_Input_Capture;

    // =====================================================
    // 1. SIGNAL DECLARATION
    // =====================================================

    logic clk;
    logic rst_n;

    logic [511:0] block_in;
    logic last_block;
    logic capture_en;

    logic [511:0] B_reg;
    logic last_block_q;

    logic [511:0] expected_B;
    logic expected_last;

    integer i, j;

    // =====================================================
    // 2. TEST DATA
    // =====================================================

    localparam logic [511:0] BLOCK_A =
        {16{32'h61626380}};

    localparam logic [511:0] BLOCK_B =
        {16{32'hdeadbeef}};

    localparam logic [511:0] BLOCK_C =
        {16{32'h12345678}};

    localparam logic [511:0] BLOCK_D =
        {16{32'habcdef01}};

    // =====================================================
    // 3. DUT INSTANTIATION
    // =====================================================

    Input_Capture dut (
        .clk(clk),
        .rst_n(rst_n),
        .block_in(block_in),
        .last_block(last_block),
        .capture_en(capture_en),
        .B_reg(B_reg),
        .last_block_q(last_block_q)
    );

    // =====================================================
    // 4. CLOCK GENERATION
    // =====================================================

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // =====================================================
    // 5. CHECK TASK
    // =====================================================

    task automatic check_output(
        input logic [511:0] exp_B,
        input logic exp_last,
        input string test_name
    );
    begin
        if (B_reg !== exp_B ||
            last_block_q !== exp_last) begin

            $display("FAIL: %s", test_name);
            $display("Expected B_reg       = %h", exp_B);
            $display("Actual B_reg         = %h", B_reg);
            $display("Expected last_block_q = %b", exp_last);
            $display("Actual last_block_q   = %b", last_block_q);

            $fatal(1, "INPUT CAPTURE TEST FAILED");
        end

        $display("PASS: %s", test_name);
    end
    endtask

    // =====================================================
    // 6. MAIN TEST SEQUENCE
    // =====================================================

    initial begin

        // Initial values
        rst_n      = 1'b0;
        capture_en = 1'b1;
        block_in   = BLOCK_A;
        last_block = 1'b1;

        expected_B    = '0;
        expected_last = 1'b0;

        // -------------------------------------------------
        // TC01: Synchronous reset
        // -------------------------------------------------

        @(posedge clk);
        #1;

        check_output(
            512'b0,
            1'b0,
            "TC01: Synchronous reset"
        );

        // -------------------------------------------------
        // TC02: Hold after reset
        // -------------------------------------------------

        @(negedge clk);

        rst_n      = 1'b1;
        capture_en = 1'b0;
        block_in   = BLOCK_B;
        last_block = 1'b1;

        @(posedge clk);
        #1;

        check_output(
            512'b0,
            1'b0,
            "TC02: Hold after reset"
        );

        // -------------------------------------------------
        // TC03: Capture BLOCK_A, last_block = 0
        // -------------------------------------------------

        @(negedge clk);

        capture_en = 1'b1;
        block_in   = BLOCK_A;
        last_block = 1'b0;

        @(posedge clk);
        #1;

        expected_B    = BLOCK_A;
        expected_last = 1'b0;

        check_output(
            expected_B,
            expected_last,
            "TC03: Capture BLOCK_A"
        );

        // -------------------------------------------------
        // TC04: Capture BLOCK_B, last_block = 1
        // -------------------------------------------------

        @(negedge clk);

        block_in   = BLOCK_B;
        last_block = 1'b1;

        @(posedge clk);
        #1;

        expected_B    = BLOCK_B;
        expected_last = 1'b1;

        check_output(
            expected_B,
            expected_last,
            "TC04: Capture BLOCK_B with last_block = 1"
        );

        // -------------------------------------------------
        // TC05: Hold when capture_en = 0
        // -------------------------------------------------

        @(negedge clk);

        capture_en = 1'b0;
        block_in   = BLOCK_C;
        last_block = 1'b0;

        @(posedge clk);
        #1;

        check_output(
            BLOCK_B,
            1'b1,
            "TC05: Hold data when capture_en = 0"
        );

        // -------------------------------------------------
        // TC06: Overwrite old block
        // -------------------------------------------------

        @(negedge clk);

        capture_en = 1'b1;
        block_in   = BLOCK_C;
        last_block = 1'b0;

        @(posedge clk);
        #1;

        expected_B    = BLOCK_C;
        expected_last = 1'b0;

        check_output(
            expected_B,
            expected_last,
            "TC06: Overwrite BLOCK_B with BLOCK_C"
        );

        // -------------------------------------------------
        // TC07: Consecutive capture
        // -------------------------------------------------

        @(negedge clk);

        block_in   = BLOCK_A;
        last_block = 1'b0;

        @(posedge clk);
        #1;

        expected_B    = BLOCK_A;
        expected_last = 1'b0;

        if (B_reg !== expected_B ||
            last_block_q !== expected_last)
            $fatal(1, "FAIL TC07: First consecutive capture");

        @(negedge clk);

        block_in   = BLOCK_D;
        last_block = 1'b1;

        @(posedge clk);
        #1;

        expected_B    = BLOCK_D;
        expected_last = 1'b1;

        check_output(
            expected_B,
            expected_last,
            "TC07: Consecutive capture"
        );

        // -------------------------------------------------
        // TC08: Reset priority over capture_en
        // -------------------------------------------------

        @(negedge clk);

        rst_n      = 1'b0;
        capture_en = 1'b1;
        block_in   = BLOCK_B;
        last_block = 1'b1;

        @(posedge clk);
        #1;

        expected_B    = '0;
        expected_last = 1'b0;

        check_output(
            expected_B,
            expected_last,
            "TC08: Reset priority over capture_en"
        );

        // -------------------------------------------------
        // TC09: Capture after reset
        // -------------------------------------------------

        @(negedge clk);

        rst_n      = 1'b1;
        capture_en = 1'b1;
        block_in   = BLOCK_C;
        last_block = 1'b1;

        @(posedge clk);
        #1;

        expected_B    = BLOCK_C;
        expected_last = 1'b1;

        check_output(
            expected_B,
            expected_last,
            "TC09: Capture after reset"
        );

        // -------------------------------------------------
        // TC10: Random stress testing
        // -------------------------------------------------

        for (i = 0; i < 200; i = i + 1) begin

            @(negedge clk);

            rst_n = 1'b1;

            // Generate random 512-bit block
            for (j = 0; j < 16; j = j + 1) begin
                block_in[j*32 +: 32] = $urandom;
            end

            last_block = $urandom_range(0, 1);
            capture_en = $urandom_range(0, 1);

            // Update reference model
            if (capture_en) begin
                expected_B    = block_in;
                expected_last = last_block;
            end

            @(posedge clk);
            #1;

            if (B_reg !== expected_B ||
                last_block_q !== expected_last) begin

                $display("FAIL TC10 at cycle %0d", i);
                $display("Expected B_reg = %h", expected_B);
                $display("Actual B_reg   = %h", B_reg);

                $fatal(1, "RANDOM STRESS TEST FAILED");
            end

        end

        $display("PASS TC10: 200 random cycles");

        // -------------------------------------------------
        // FINAL SUMMARY
        // -------------------------------------------------

        $display("");
        $display("============================================");
        $display("ALL INPUT CAPTURE TESTS PASSED!");
        $display("Total random cycles = 200");
        $display("============================================");

        $finish;

    end

    // =====================================================
    // 7. TIMEOUT WATCHDOG
    // =====================================================

    initial begin : timeout_watchdog
        #10000;
        $fatal(1, "TIMEOUT: tb_Input_Capture did not finish");
    end

endmodule
