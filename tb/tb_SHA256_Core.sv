`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/12/2026 10:52:12 PM
// Design Name: 
// Module Name: tb_SHA256_Core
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


module tb_SHA256_Core;
    localparam integer CLK_HALF_NS = 5;
    localparam integer MAX_BYTES   = 4096;
    localparam integer MAX_WAIT_EDGES = 300;
    localparam integer MAX_DONE_EDGES = 300000;

    logic clk = 1'b0;
    logic rst_n;
    logic start;
    logic block_valid;
    logic [511:0] block_in;
    logic last_block;
    logic block_ready;
    logic busy;
    logic done;
    logic [255:0] digest;

    SHA256_Core dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .block_valid(block_valid),
        .block_in   (block_in),
        .last_block (last_block),
        .block_ready(block_ready),
        .busy       (busy),
        .done       (done),
        .digest     (digest)
    );

    always #CLK_HALF_NS clk = ~clk;

    // Message bytes for testbench-generated SHA-256 padding.
    logic [7:0] message [0:MAX_BYTES-1];

    int unsigned test_count = 0;
    int unsigned pass_count = 0;
    int unsigned check_count = 0;
    int unsigned capture_count = 0;
    int unsigned round_count = 0;
    int unsigned feed_count = 0;
    int unsigned done_count = 0;
    int unsigned first_load_count = 0;
    int unsigned next_load_count = 0;
    int unsigned init_work_count = 0;
    int unsigned reset_count = 0;
    int unsigned round_in_block = 0;
    bit last_is_known = 1'b0;
    logic saved_last = 1'b0;
    bit tests_finished = 1'b0;

    // Watchdog: avoid an unnoticed infinite loop. Remains harmless if the
    // user issues a second 'run all' after the successful $finish.
    initial begin : watchdog
        #2000000;
        if (!tests_finished)
            $fatal(1, "TIMEOUT (global): Core testbench did not finish");
    end

    task automatic fail(input string why);
        $display("============================================================");
        $display("FAIL @ %0t: %s", $time, why);
        $display("rst_n=%b start=%b valid=%b ready=%b busy=%b done=%b last=%b last_q=%b",
                 rst_n, start, block_valid, block_ready, busy, done,
                 last_block, dut.last_block_q);
        $display("capture=%b s_load=%b s_step=%b r_clr=%b r_en=%b r_last=%b",
                 dut.capture_en, dut.sched_load, dut.sched_step,
                 dut.round_clr, dut.round_en, dut.round_last);
        $display("w_we=%b w_sel=%b h_we=%b h_sel=%b digest=%h",
                 dut.work_we, dut.work_sel, dut.hash_we, dut.hash_sel, digest);
        $fatal(1, "SHA256_Core integration check failed");
    endtask

    // message patterns:
    // 0 = ASCII 'a', 1 = "abc" repeat, 2 = byte counter,
    // 3 = zero bytes, 4 = FF, 5 = AA/55, 6 = deterministic mixed.
    task automatic prepare_message(input integer byte_len, input integer pattern);
        integer j;
        if ((byte_len < 0) || (byte_len > MAX_BYTES))
            fail("prepare_message: unsupported length");
        for (j = 0; j < byte_len; j = j + 1) begin
            case (pattern)
                0: message[j] = 8'h61;
                1: begin
                    case (j % 3)
                        0: message[j] = 8'h61;
                        1: message[j] = 8'h62;
                        2: message[j] = 8'h63;
                    endcase
                end
                2: message[j] = j & 8'hff;
                3: message[j] = 8'h00;
                4: message[j] = 8'hff;
                5: message[j] = (j % 2) ? 8'h55 : 8'haa;
                6: message[j] = ((j * 73 + ((j >> 3) * 29) + 165) ^ (j * 17)) & 8'hff;
                default: fail("prepare_message: unsupported pattern");
            endcase
        end
    endtask

    // SHA-256 preprocessing for a byte-stream: 0x80, zeros, 64-bit bit length.
    // block_no is zero-based. Big-endian mapping: data byte 0 -> [511:504].
    function automatic logic [511:0] padded_block(
        input integer byte_len,
        input integer block_no
    );
        integer padded_len;
        integer pos;
        integer k;
        integer bit_shift;
        logic [63:0] bit_length;
        logic [7:0] b;
        logic [511:0] result;
        padded_len = ((byte_len + 9 + 63) / 64) * 64;
        bit_length = byte_len;
        bit_length = bit_length * 64'd8;
        result = '0;
        for (k = 0; k < 64; k = k + 1) begin
            pos = block_no * 64 + k;
            b = 8'h00;
            if (pos < byte_len)
                b = message[pos];
            else if (pos == byte_len)
                b = 8'h80;
            else if (pos >= padded_len - 8 && pos < padded_len) begin
                bit_shift = 8 * (padded_len - 1 - pos);
                b = (bit_length >> bit_shift) & 8'hff;
            end
            result[511 - 8*k -: 8] = b;
        end
        return result;
    endfunction

    // Passive monitor: checks actual Controller <-> Datapath wiring and
    // every round edge. Samples before the nonblocking updates at posedge.
    always @(posedge clk) begin
        if (rst_n === 1'b0) begin
            round_in_block = 0;
            last_is_known = 1'b0;
            reset_count++;
        end
        else if (rst_n === 1'b1) begin
            if (block_ready !== 1'b0 && block_ready !== 1'b1)
                fail("block_ready is X/Z");
            if (done !== 1'b0 && done !== 1'b1)
                fail("done is X/Z");
            if (busy !== 1'b0 && busy !== 1'b1)
                fail("busy is X/Z");
            if (dut.capture_en !== (block_valid & block_ready))
                fail("capture_en != (block_valid & block_ready)");
            check_count++;

            if (done && (busy || block_ready || dut.capture_en))
                fail("DONE must have busy=0, block_ready=0, capture_en=0");
            if (block_ready && !busy)
                fail("block_ready high when busy low");
            if (dut.sched_load && dut.sched_step)
                fail("sched_load and sched_step asserted simultaneously");
            if (dut.round_clr && dut.round_en)
                fail("round_clr and round_en asserted simultaneously");
            if (dut.hash_we && dut.work_we)
                fail("hash_we and work_we asserted simultaneously");

            // Capture alignment. Verify the stored last flag on all later
            // edges, until the next accepted block or reset.
            if (dut.capture_en) begin
                if (!(block_valid && block_ready))
                    fail("capture without valid/ready");
                saved_last = last_block;
                last_is_known = 1'b1;
                capture_count++;
            end
            else if (last_is_known && (dut.last_block_q !== saved_last))
                fail("last_block_q changed without capture or reset");

            // LOAD_FIRST must initialize IV, reset counter and load schedule.
            if (dut.hash_we && !dut.hash_sel) begin
                if (!(dut.sched_load && dut.round_clr && !dut.work_we))
                    fail("LOAD_FIRST controls incorrect");
                first_load_count++;
            end
            // LOAD_NEXT must retain hash and copy it to work registers.
            if (dut.sched_load && !dut.hash_we) begin
                if (!(dut.work_we && !dut.work_sel && dut.round_clr))
                    fail("LOAD_NEXT controls incorrect");
                next_load_count++;
            end
            if (dut.work_we && !dut.work_sel && !dut.sched_load) begin
                if (dut.hash_we || dut.round_en || dut.sched_step)
                    fail("INIT_WORK controls incorrect");
                init_work_count++;
            end

            if (dut.round_en || dut.sched_step || dut.work_sel) begin
                if (!(dut.round_en && dut.sched_step && dut.work_we && dut.work_sel))
                    fail("ROUND enable signals not aligned");
            end
            if (dut.round_en) begin
                if (round_in_block >= 64)
                    fail("more than 64 round edges for one block");
                if (dut.round_last !== (round_in_block == 63))
                    fail($sformatf("round_last incorrect at round index %0d", round_in_block));
                round_in_block++;
                round_count++;
            end

            // Feedforward must follow exactly 64 committed round edges.
            if (dut.hash_we && dut.hash_sel) begin
                if (round_in_block != 64)
                    fail($sformatf("feedforward after %0d rounds; expected 64", round_in_block));
                if (dut.work_we || dut.sched_step || dut.round_en)
                    fail("round still active during ACCUM");
                round_in_block = 0;
                feed_count++;
            end
            if (done)
                done_count++;
        end
    end

    // Call this task at a falling edge to interrupt the CURRENT state.
    task automatic reset_core;
        rst_n = 1'b0;
        start = 1'b0;
        block_valid = 1'b0;
        block_in = '0;
        last_block = 1'b0;
        @(posedge clk);
        #1;
        if (block_ready !== 1'b0 || busy !== 1'b0 || done !== 1'b0)
            fail("synchronous reset did not return Core to idle");
        if (digest !== 256'b0)
            fail("synchronous reset did not clear digest/hash registers");
        if (dut.last_block_q !== 1'b0)
            fail("synchronous reset did not clear last_block_q");
        @(negedge clk);
        rst_n = 1'b1;
    endtask

    task automatic start_message;
        @(negedge clk);
        if (busy !== 1'b0 || done !== 1'b0 || block_ready !== 1'b0)
            fail("start_message called when Core not IDLE");
        block_valid = 1'b0;
        start = 1'b1;
        @(posedge clk);
        #1;
        if (busy !== 1'b1 || block_ready !== 1'b1 || done !== 1'b0)
            fail("IDLE + start did not enter WAIT_FIRST");
        @(negedge clk);
        start = 1'b0;
    endtask

    // Assert valid then withdraw it BEFORE the next posedge.
    // No block can be captured without a handshake edge.
    task automatic test_short_valid_glitch;
        integer before_count;
        before_count = capture_count;
        if (block_ready !== 1'b1)
            fail("glitch test requires WAIT_FIRST ready high");
        @(negedge clk);
        block_valid = 1'b1;
        last_block = 1'b1;
        block_in = 512'hfedcba9876543210;
        #2;
        if (dut.capture_en !== 1'b1)
            fail("capture_en should follow valid midcycle while ready");
        block_valid = 1'b0;
        #1;
        if (dut.capture_en !== 1'b0)
            fail("capture_en did not drop when valid dropped");
        @(posedge clk);
        #1;
        if (capture_count != before_count || block_ready !== 1'b1)
            fail("a no-edge valid pulse was incorrectly accepted");
    endtask

    // One upstream transfer. Valid/data/last are held stable until the edge
    // where ready is observed, including when valid is presented very early.
    task automatic send_block(
        input integer byte_len,
        input integer block_no,
        input integer n_blocks,
        input integer stall_cycles,
        input bit present_early
    );
        integer waits;
        integer j;
        bit got_it;
        logic [511:0] current_block;
        logic current_last;
        current_block = padded_block(byte_len, block_no);
        current_last = (block_no == n_blocks - 1);

        if (!present_early) begin
            waits = 0;
            while (block_ready !== 1'b1) begin
                @(negedge clk);
                waits++;
                if (waits > MAX_WAIT_EDGES)
                    fail("Core never asserted block_ready before block transfer");
            end
            for (j = 0; j < stall_cycles; j = j + 1) begin
                @(negedge clk);
                if (block_ready !== 1'b1)
                    fail("block_ready went low during an upstream valid stall");
                if (dut.capture_en !== 1'b0)
                    fail("capture_en high even though block_valid=0");
            end
        end

        @(negedge clk);
        block_in = current_block;
        last_block = current_last;
        block_valid = 1'b1;
        got_it = 1'b0;
        for (waits = 0; waits < MAX_WAIT_EDGES && !got_it; waits = waits + 1) begin
            @(posedge clk);
            if (block_ready === 1'b1) begin
                if (dut.capture_en !== 1'b1)
                    fail("ready and valid high but capture_en not high");
                got_it = 1'b1;
            end
            else if (dut.capture_en !== 1'b0)
                fail("Input Capture enabled when ready low");
        end
        if (!got_it)
            fail($sformatf("block %0d was never accepted", block_no));

        // Change external data/last immediately after the accepted edge.
        // Datapath MUST keep the accepted block and its own last_block_q.
        @(negedge clk);
        block_valid = 1'b0;
        block_in = ~current_block;
        last_block = ~current_last;
    endtask

    // Try a start pulse while the Core is busy; it must be ignored.
    task automatic pulse_start_while_busy;
        @(negedge clk);
        if (busy !== 1'b1)
            fail("busy was low during busy-start test");
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
    endtask

    task automatic await_done(input string case_name, input logic [255:0] expected);
        integer waits;
        bit observed;
        observed = 1'b0;
        for (waits = 0; waits < MAX_DONE_EDGES && !observed; waits = waits + 1) begin
            @(negedge clk);
            if (done === 1'b1)
                observed = 1'b1;
            else if (block_ready === 1'b1)
                fail($sformatf("%s: unexpected request for another block after final", case_name));
        end
        if (!observed)
            fail($sformatf("%s: timeout waiting for done", case_name));
        if (busy !== 1'b0 || block_ready !== 1'b0)
            fail($sformatf("%s: busy/ready incorrect during DONE", case_name));
        if (digest !== expected) begin
            $display("EXPECTED %s SHA256 = %064h", case_name, expected);
            $display("ACTUAL   %s SHA256 = %064h", case_name, digest);
            fail($sformatf("%s: SHA-256 DIGEST MISMATCH", case_name));
        end
        @(posedge clk);
        #1;
        if (done !== 1'b0 || busy !== 1'b0 || block_ready !== 1'b0)
            fail($sformatf("%s: DONE did not return to IDLE after 1 cycle", case_name));
        if (digest !== expected)
            fail($sformatf("%s: digest changed after DONE->IDLE", case_name));
        repeat (2) begin
            @(posedge clk);
            #1;
            if (digest !== expected || done !== 1'b0)
                fail($sformatf("%s: final digest not retained in IDLE", case_name));
        end
    endtask

    task automatic run_case(
        input string case_name,
        input integer byte_len,
        input integer pattern,
        input logic [255:0] expected,
        input integer stall_cycles,
        input bit early_valid,
        input bit inject_busy_start
    );
        integer n_blocks;
        integer j;
        integer baseline_cap;
        integer baseline_round;
        integer baseline_feed;
        integer baseline_done;
        integer baseline_first;
        integer baseline_next;
        integer baseline_init;
        n_blocks = (byte_len + 9 + 63) / 64;
        prepare_message(byte_len, pattern);
        baseline_cap = capture_count;
        baseline_round = round_count;
        baseline_feed = feed_count;
        baseline_done = done_count;
        baseline_first = first_load_count;
        baseline_next = next_load_count;
        baseline_init = init_work_count;
        test_count++;
        start_message();
        if (test_count == 1)
            test_short_valid_glitch();
        for (j = 0; j < n_blocks; j = j + 1) begin
            send_block(byte_len, j, n_blocks, stall_cycles, early_valid);
            if (j == 0 && inject_busy_start)
                pulse_start_while_busy();
        end
        await_done(case_name, expected);
        if (capture_count - baseline_cap != n_blocks)
            fail($sformatf("%s: expected %0d captures; got %0d", case_name,
                            n_blocks, capture_count - baseline_cap));
        if (round_count - baseline_round != 64*n_blocks)
            fail($sformatf("%s: expected %0d round edges; got %0d", case_name,
                            64*n_blocks, round_count - baseline_round));
        if (feed_count - baseline_feed != n_blocks)
            fail($sformatf("%s: expected %0d feedforwards; got %0d", case_name,
                            n_blocks, feed_count - baseline_feed));
        if (done_count - baseline_done != 1)
            fail($sformatf("%s: expected exactly 1 DONE pulse", case_name));
        if (first_load_count - baseline_first != 1)
            fail($sformatf("%s: expected 1 LOAD_FIRST edge", case_name));
        if (next_load_count - baseline_next != n_blocks - 1)
            fail($sformatf("%s: expected %0d LOAD_NEXT edges", case_name, n_blocks-1));
        if (init_work_count - baseline_init != 1)
            fail($sformatf("%s: expected one INIT_WORK edge", case_name));
        if (round_in_block != 0)
            fail($sformatf("%s: round counter model did not end at block boundary", case_name));
        pass_count++;
        $display("PASS %02d %-26s bytes=%0d blocks=%0d rounds=%0d digest=%064h",
                 pass_count, case_name, byte_len, n_blocks, 64*n_blocks, digest);
    endtask

    // Interrupt computation inside ROUND, before the message finishes.
    task automatic abort_during_round;
        integer j;
        prepare_message(3,1);
        start_message();
        send_block(3,0,1,0,1'b1);
        j = 0;
        while (dut.round_en !== 1'b1) begin
            @(negedge clk);
            j++;
            if (j > 8)
                fail("abort_during_round: never entered ROUND");
        end
        repeat (17) @(posedge clk);
        @(negedge clk);
        reset_core();
        $display("PASS reset during ROUND (17 rounds interrupted)");
    endtask

    // Interrupt right in ACCUM *before* the feedforward register edge.
    task automatic abort_during_accum;
        integer j;
        prepare_message(3,1);
        start_message();
        send_block(3,0,1,0,1'b1);
        j = 0;
        while (!(dut.hash_we && dut.hash_sel)) begin
            @(negedge clk);
            j++;
            if (j > 100)
                fail("abort_during_accum: never reached ACCUM");
        end
        reset_core();
        $display("PASS reset during ACCUM (pending feedforward abandoned)");
    endtask

    task automatic abort_while_waiting_next;
        integer j;
        // 56 bytes have exactly TWO padded SHA-256 blocks.
        prepare_message(56,0);
        start_message();
        send_block(56,0,2,0,1'b1);
        j = 0;
        while (block_ready !== 1'b1) begin
            @(negedge clk);
            j++;
            if (j > 100)
                fail("abort_while_waiting_next: no WAIT_NEXT");
        end
        if (done !== 1'b0)
            fail("unexpected done before next block");
        reset_core();
        $display("PASS reset during WAIT_NEXT");
    endtask

    task automatic abort_during_done;
        integer j;
        prepare_message(3,1);
        start_message();
        send_block(3,0,1,0,1'b1);
        j = 0;
        while (done !== 1'b1) begin
            @(negedge clk);
            j++;
            if (j > 100)
                fail("abort_during_done: no DONE");
        end
        reset_core();
        $display("PASS reset during DONE");
    endtask

    initial begin : main_test
        rst_n = 1'b0;
        start = 1'b0;
        block_valid = 1'b0;
        block_in = '0;
        last_block = 1'b0;
        repeat (3) @(posedge clk);
        #1;
        if (digest !== 256'b0 || busy !== 1'b0 || done !== 1'b0)
            fail("power-on synchronous reset failed");
        @(negedge clk);
        rst_n = 1'b1;

        $display("============================================================");
        $display("START tb_SHA256_Core - REAL Controller + REAL Datapath");
        $display("Clock: 100 MHz simulated; padding is generated in testbench");
        $display("Expected digests are independent Python hashlib.sha256 KATs");
        $display("============================================================");

        // All run_case tests are back-to-back WITHOUT resetting the design.
        run_case("EMPTY", 0, 3, 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855, 0, 0, 0);
        run_case("ABC", 3, 1, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad, 2, 0, 0);
        run_case("A_1", 1, 0, 256'hca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb, 0, 0, 0);
        run_case("A_55_PADDING_EDGE", 55, 0, 256'h9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318, 4, 0, 0);
        run_case("A_56_TWO_BLOCK", 56, 0, 256'hb35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a, 0, 1, 1);
        run_case("A_63", 63, 0, 256'h7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34, 3, 1, 0);
        run_case("A_64", 64, 0, 256'hffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb, 2, 0, 0);
        run_case("A_65", 65, 0, 256'h635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0, 3, 1, 0);
        run_case("A_119", 119, 0, 256'h31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb, 3, 0, 0);
        run_case("A_120_THREE_BLOCK", 120, 0, 256'h2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c, 0, 1, 1);
        run_case("A_127", 127, 0, 256'hc57e9278af78fa3cab38667bef4ce29d783787a2f731d4e12200270f0c32320a, 2, 0, 0);
        run_case("A_128", 128, 0, 256'h6836cf13bac400e9105071cd6af47084dfacad4e5e302c94bfed24e013afb73e, 1, 1, 0);
        run_case("A_129", 129, 0, 256'hc12cb024a2e5551cca0e08fce8f1c5e314555cc3fef6329ee994a3db752166ae, 0, 1, 0);
        run_case("A_1000", 1000, 0, 256'h41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3, 2, 1, 1);
        run_case("A_1024", 1024, 0, 256'h2edc986847e209b4016e141a6dc8716d3207350f416969382d431539bf292e4a, 0, 1, 0);
        run_case("ZERO_1", 1, 3, 256'h6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d, 2, 0, 0);
        run_case("ALL_FF_64", 64, 4, 256'h8667e718294e9e0df1d30600ba3eeb201f764aad2dad72748643e4a285e1d1f7, 1, 1, 1);
        run_case("COUNTER_256", 256, 2, 256'h40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880, 2, 0, 1);
        run_case("COUNTER_511", 511, 2, 256'h8a6b2159bcb392e9050f093d7cea1010993973eb3164d0099d2961c3610fb4d7, 1, 1, 0);
        run_case("ALTERNATE_257", 257, 5, 256'h8fd813f8f9e6e8ec3e5d55e7084e043252726d66b9f2c7ddd62c7c570800b127, 3, 1, 1);
        run_case("MIXED_2048", 2048, 6, 256'ha66fe2acc1878779bc81ba23f92928c87c06af12db5c73e46df3fbafae1ccc88, 0, 1, 1);
        run_case("ABC_AGAIN", 3, 1, 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad, 2, 0, 0);
        run_case("EMPTY_AGAIN", 0, 3, 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855, 1, 0, 0);
        run_case("STRESS_01_17B", 17, 6, 256'h2fa08c97928e3aa4cc8be91307526612888f0c594f97f5c15555f30788d9fd72, 0, 0, 1);
        run_case("STRESS_02_54B", 54, 2, 256'h675f28acc0b90a72d1c3a570fe83ac565555db358cf01826dc8eefb2bf7ca0f3, 1, 1, 0);
        run_case("STRESS_03_57B", 57, 5, 256'h21aee6442d09c50befa1232925b13d2530aaf4548b72323957fb048bda059b34, 2, 0, 1);
        run_case("STRESS_04_191B", 191, 4, 256'h9362c6ea998bd95bc34e9c71a5ecdb7631aa390d3263fc547a8e78d15c227d95, 3, 1, 0);
        run_case("STRESS_05_253B", 253, 6, 256'haa7596064ee66af068305c3fb5d4088ef4a0e2543bbef09f30d6d30e9dad92a8, 0, 0, 1);
        run_case("STRESS_06_321B", 321, 3, 256'h838f48e7795289411a2511787e131da15058f7df2745cffd3c9a3f4210aea7f1, 1, 1, 0);
        run_case("STRESS_07_512B", 512, 2, 256'h110009dcee21620b166f3abfecb5eff7a873be729d1c2d53822e7acc5f34eb9b, 2, 0, 1);
        run_case("STRESS_08_777B", 777, 6, 256'h3df44372518bf91e4ddccf2f8eef324e8cb68d2ed2b419778d4d47d25e8ca420, 3, 1, 0);
        run_case("STRESS_09_1535B", 1535, 5, 256'h9724f52017e522ca4caf20468183a1303287d8f1fa30f0953a50137652efb174, 0, 0, 1);
        run_case("STRESS_10_4096B", 4096, 6, 256'h4fc654d82916e2ebefc0a48ed6fde216df3ab7bacccb808da003551d81a357ed, 1, 1, 0);

        // Additional RESET interruption/recovery scenarios (real datapath).
        abort_during_round();
        run_case("RECOVERY_AFTER_ROUND_RESET", 3, 1,
                 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad,
                 2, 1, 1);
        abort_during_accum();
        run_case("RECOVERY_AFTER_ACCUM_RESET", 56, 0,
                 256'hb35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a,
                 2, 1, 1);
        abort_while_waiting_next();
        run_case("RECOVERY_AFTER_WAIT_RESET", 3, 1,
                 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad,
                 3, 0, 0);
        abort_during_done();
        run_case("RECOVERY_AFTER_DONE_RESET", 56, 0,
                 256'hb35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a,
                 0, 1, 0);

        $display("============================================================");
        $display("ALL SHA256_CORE INTEGRATION TESTS PASSED");
        $display("Completed message tests  : %0d", pass_count);
        $display("Clock/invariant checks    : %0d", check_count);
        $display("Accepted padded blocks   : %0d", capture_count);
        $display("ROUND edges tested       : %0d", round_count);
        $display("Feedforward edges tested : %0d", feed_count);
        $display("DONE pulses              : %0d", done_count);
        $display("LOAD_FIRST edges         : %0d", first_load_count);
        $display("LOAD_NEXT edges          : %0d", next_load_count);
        $display("INIT_WORK edges          : %0d", init_work_count);
        $display("Reset edges              : %0d", reset_count);
        $display("============================================================");
        tests_finished = 1'b1;
        $finish;
    end
endmodule

