`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/10/2026 02:57:17 PM
// Design Name: 
// Module Name: tb_SHA256_Datapath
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




module tb_SHA256_Datapath;

    // =====================================================
    // 1. SIGNAL DECLARATION
    // =====================================================

    logic clk;
    logic rst_n;

    logic [511:0] block_in;
    logic capture_en;
    logic last_block;
    logic last_block_q;

    logic sched_load;
    logic sched_step;

    logic round_clr;
    logic round_en;

    logic work_we;
    logic work_sel;

    logic hash_sel;
    logic hash_we;

    logic [255:0] digest;
    logic round_last;

    logic [255:0] hash_after_block1;

    integer i;
    integer n;

    // =====================================================
    // 2. REFERENCE DATA
    // =====================================================

    localparam logic [255:0] SHA256_IV = {
        32'h6a09e667,
        32'hbb67ae85,
        32'h3c6ef372,
        32'ha54ff53a,
        32'h510e527f,
        32'h9b05688c,
        32'h1f83d9ab,
        32'h5be0cd19
    };

    // SHA256("abc")

    localparam logic [511:0] ABC_BLOCK = {
        32'h61626380,
        {14{32'h00000000}},
        32'h00000018
    };

    localparam logic [255:0] ABC_DIGEST =
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;

    // SHA256("aaaaaaaa...") - 56 characters 'a'
    // Message requires two 512-bit blocks.

    localparam logic [511:0] MSG56_BLOCK0 = {
        {14{32'h61616161}},
        32'h80000000,
        32'h00000000
    };

    localparam logic [511:0] MSG56_BLOCK1 = {
        {15{32'h00000000}},
        32'h000001c0
    };

    localparam logic [255:0] MSG56_DIGEST =
        256'hb35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a;

    // =====================================================
    // 3. DUT
    // =====================================================

    SHA256_Datapath dut (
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

        .digest(digest),
        .round_last(round_last)
    );

    // =====================================================
    // 4. CLOCK GENERATION
    // =====================================================

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // =====================================================
    // 5. RESET TASK
    // =====================================================

    task automatic reset_dut;
    begin

        @(negedge clk);

        rst_n = 1'b0;

        capture_en = 1'b0;

        sched_load = 1'b0;
        sched_step = 1'b0;

        round_clr = 1'b0;
        round_en  = 1'b0;

        work_we  = 1'b0;
        work_sel = 1'b0;

        hash_we  = 1'b0;
        hash_sel = 1'b0;

        block_in  = '0;
        last_block = 1'b0;

        repeat (2) begin
            @(posedge clk);
        end

        #1;

        if (digest !== 256'b0)
            $fatal(1, "FAIL: Hash Registers reset");

        if (dut.work_q !== 256'b0)
            $fatal(1, "FAIL: Work Registers reset");

        if (dut.B_reg !== 512'b0)
            $fatal(1, "FAIL: Input Capture reset");

        if (last_block_q !== 1'b0)
            $fatal(1, "FAIL: last_block_q reset");

        if (dut.t !== 6'd0)
            $fatal(1, "FAIL: Round Counter reset");

        $display("PASS TC01: Synchronous reset");

        @(negedge clk);

        rst_n = 1'b1;

    end
    endtask

    // =====================================================
    // 6. CAPTURE BLOCK TASK
    // =====================================================

    task automatic capture_block(
        input logic [511:0] data,
        input logic last,
        input string test_name
    );
    begin

        @(negedge clk);

        block_in   = data;
        last_block = last;
        capture_en = 1'b1;

        @(posedge clk);
        #1;

        if (dut.B_reg !== data)
            $fatal(1, "FAIL: B_reg capture error");

        if (last_block_q !== last)
            $fatal(1, "FAIL: last_block_q capture error");

        $display("PASS %s", test_name);

        // External input changes after capture.
        // B_reg must keep the original data.

        @(negedge clk);

        capture_en = 1'b0;
        block_in   = ~data;
        last_block = ~last;

    end
    endtask

    // =====================================================
    // 7. LOAD FIRST BLOCK
    // =====================================================

    task automatic load_first_block(
        input logic [31:0] expected_W0
    );
    begin

        // Load Message Schedule
        // Load SHA256 IV
        // Clear Round Counter

        sched_load = 1'b1;
        round_clr  = 1'b1;

        hash_we  = 1'b1;
        hash_sel = 1'b0;

        @(posedge clk);
        #1;

        if (dut.hash_q !== SHA256_IV)
            $fatal(1, "FAIL: SHA256 IV loading");

        if (dut.t !== 6'd0)
            $fatal(1, "FAIL: Round counter initialization");

        if (dut.W_t !== expected_W0)
            $fatal(1, "FAIL: Message Schedule W0");

        $display("PASS TC: Load IV and Message Schedule");

        // Initialize Work Registers from hash_q

        @(negedge clk);

        sched_load = 1'b0;
        round_clr  = 1'b0;

        hash_we = 1'b0;

        work_we  = 1'b1;
        work_sel = 1'b0;

        @(posedge clk);
        #1;

        if (dut.work_q !== SHA256_IV)
            $fatal(1, "FAIL: Initialize Work Registers");

        $display("PASS TC: Initialize Work Registers");

        @(negedge clk);

        work_we = 1'b0;

    end
    endtask

    // =====================================================
    // 8. LOAD NEXT BLOCK
    // =====================================================

    task automatic load_next_block(
        input logic [255:0] expected_hash,
        input logic [31:0] expected_W0
    );
    begin

        // Load next block into Message Schedule.
        // Load previous hash into Work Registers.
        // Clear Round Counter.

        sched_load = 1'b1;
        round_clr  = 1'b1;

        work_we  = 1'b1;
        work_sel = 1'b0;

        hash_we = 1'b0;

        @(posedge clk);
        #1;

        if (dut.work_q !== expected_hash)
            $fatal(1, "FAIL: Chaining hash into Work Registers");

        if (dut.hash_q !== expected_hash)
            $fatal(1, "FAIL: Hash Registers changed unexpectedly");

        if (dut.t !== 6'd0)
            $fatal(1, "FAIL: Round counter not cleared");

        if (dut.W_t !== expected_W0)
            $fatal(1, "FAIL: Next block W0");

        $display("PASS TC: Load next block and chaining hash");

        @(negedge clk);

        sched_load = 1'b0;
        round_clr  = 1'b0;
        work_we    = 1'b0;

    end
    endtask

    // =====================================================
    // 9. RUN 64 ROUNDS
    // =====================================================

    task automatic run_64_rounds(
        input logic [255:0] expected_hash,
        input string test_name
    );

        logic [5:0] expected_t;

    begin

        sched_step = 1'b1;
        round_en   = 1'b1;

        work_we  = 1'b1;
        work_sel = 1'b1;

        for (i = 0; i < 64; i = i + 1) begin

            // Check current round before clock edge.

            expected_t = i;

            if (dut.t !== expected_t)
                $fatal(1, "FAIL: Wrong round before round %0d", i);

            if (round_last !== (i == 63))
                $fatal(1, "FAIL: round_last at round %0d", i);

            // All sequential modules update together.

            @(posedge clk);
            #1;

            expected_t = (i + 1) % 64;

            if (dut.t !== expected_t)
                $fatal(1, "FAIL: Wrong counter after round %0d", i);

            // Hash must remain unchanged during rounds.

            if (digest !== expected_hash)
                $fatal(1, "FAIL: Hash changed during round %0d", i);

            @(negedge clk);

        end

        sched_step = 1'b0;
        round_en   = 1'b0;
        work_we    = 1'b0;

        $display("PASS %s", test_name);

    end
    endtask

    // =====================================================
    // 10. FEED FORWARD
    // =====================================================

    task automatic feed_forward(
        input logic [255:0] expected_digest,
        input string test_name
    );
    begin

        hash_we  = 1'b1;
        hash_sel = 1'b1;

        @(posedge clk);
        #1;

        if (digest !== expected_digest) begin

            $display("Expected = %064h", expected_digest);
            $display("Actual   = %064h", digest);

            $fatal(1, "FAIL: Feed Forward");

        end

        $display("PASS %s", test_name);
        $display("digest = %064h", digest);

        @(negedge clk);

        hash_we = 1'b0;

    end
    endtask

    // =====================================================
    // 11. MAIN TEST SEQUENCE
    // =====================================================

    initial begin

        rst_n = 1'b0;

        block_in = '0;
        last_block = 1'b0;

        capture_en = 1'b0;

        sched_load = 1'b0;
        sched_step = 1'b0;

        round_clr = 1'b0;
        round_en  = 1'b0;

        work_we  = 1'b0;
        work_sel = 1'b0;

        hash_we  = 1'b0;
        hash_sel = 1'b0;

        hash_after_block1 = '0;

        // ================================================
        // TC01: RESET
        // ================================================

        reset_dut();

        // ================================================
        // TC02: SINGLE BLOCK - SHA256("abc")
        // ================================================

        capture_block(
            ABC_BLOCK,
            1'b1,
            "TC02: Capture ABC block"
        );

        // ================================================
        // TC03: LOAD IV + MESSAGE SCHEDULE
        // ================================================

        load_first_block(32'h61626380);

        // ================================================
        // TC04: RUN 64 ROUNDS
        // ================================================

        run_64_rounds(
            SHA256_IV,
            "TC04: Completed 64 rounds for ABC"
        );

        // ================================================
        // TC05: FEED FORWARD
        // ================================================

        feed_forward(
            ABC_DIGEST,
            "TC05: ABC final digest"
        );

        // ================================================
        // TC06: HOLD DIGEST
        // ================================================

        block_in   = 512'hdeadbeef;
        last_block = 1'b0;
        capture_en = 1'b0;

        repeat (2) begin

            @(posedge clk);
            #1;

            if (digest !== ABC_DIGEST)
                $fatal(1, "FAIL TC06: Digest hold");

            if (dut.B_reg !== ABC_BLOCK)
                $fatal(1, "FAIL TC06: B_reg hold");

            if (last_block_q !== 1'b1)
                $fatal(1, "FAIL TC06: last_block_q hold");

            @(negedge clk);

        end

        $display("PASS TC06: Hold digest and Input Capture");

        // ================================================
        // TC07: RESET FOR TWO-BLOCK TEST
        // ================================================

        reset_dut();

        // ================================================
        // TC08: CAPTURE FIRST BLOCK
        // ================================================

        capture_block(
            MSG56_BLOCK0,
            1'b0,
            "TC08: Capture first block of 56-byte message"
        );

        load_first_block(32'h61616161);

        // ================================================
        // TC09: PROCESS FIRST BLOCK
        // ================================================

        run_64_rounds(
            SHA256_IV,
            "TC09: Completed 64 rounds of block 1"
        );

        // Feed-forward block 1.
        // Save intermediate hash H1.

        hash_we  = 1'b1;
        hash_sel = 1'b1;

        @(posedge clk);
        #1;

        hash_after_block1 = digest;

        if (hash_after_block1 === SHA256_IV)
            $fatal(1, "FAIL TC09: Intermediate hash not updated");

        if (last_block_q !== 1'b0)
            $fatal(1, "FAIL TC09: Block 1 incorrectly marked final");

        $display("PASS TC09: Feed-forward block 1");
        $display("Intermediate hash = %064h", hash_after_block1);

        @(negedge clk);

        hash_we = 1'b0;

        // ================================================
        // TC10: CAPTURE SECOND BLOCK
        // ================================================

        capture_block(
            MSG56_BLOCK1,
            1'b1,
            "TC10: Capture second block"
        );

        // ================================================
        // TC11: CHAINING + SECOND BLOCK
        // ================================================

        load_next_block(
            hash_after_block1,
            32'h00000000
        );

        run_64_rounds(
            hash_after_block1,
            "TC11: Completed 64 rounds of block 2"
        );

        feed_forward(
            MSG56_DIGEST,
            "TC11: Final two-block SHA256 digest"
        );

        // ================================================
        // FINAL SUMMARY
        // ================================================

        $display("");
        $display("================================================");
        $display("ALL SHA256 DATAPATH TESTS PASSED!");
        $display("ABC single-block test       : PASS");
        $display("56-byte two-block test      : PASS");
        $display("Input Capture               : PASS");
        $display("Round execution             : PASS");
        $display("Hash chaining               : PASS");
        $display("Feed Forward                : PASS");
        $display("================================================");

        disable timeout_watchdog;

        $finish;

    end

    // =====================================================
    // 12. TIMEOUT WATCHDOG
    // =====================================================

    initial begin : timeout_watchdog

        #20000;

        $fatal(
            1,
            "TIMEOUT: tb_SHA256_Datapath did not finish"
        );

    end

endmodule

