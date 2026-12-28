`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/12/2026 09:45:54 PM
// Design Name: 
// Module Name: tb_SHA256_Controller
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


module tb_SHA256_Controller;

    // DUT inputs.
    logic clk;
    logic rst_n;
    logic start;
    logic block_valid;
    logic last_block_q;
    logic round_last;

    // DUT outputs.
    logic block_ready;
    logic capture_en;
    logic sched_load;
    logic sched_step;
    logic round_clr;
    logic round_en;
    logic work_we;
    logic work_sel;
    logic hash_we;
    logic hash_sel;
    logic busy;
    logic done;

    // Testbench-only upstream inputs / datapath response mock.
    logic last_block_in;
    logic [5:0] mock_t;
    logic round_last_override_en;
    logic round_last_override_value;

    SHA256_Controller dut (
        .clk         (clk),
        .rst_n       (rst_n),
        .start       (start),
        .block_valid (block_valid),
        .last_block_q(last_block_q),
        .round_last  (round_last),
        .block_ready (block_ready),
        .capture_en  (capture_en),
        .sched_load  (sched_load),
        .sched_step  (sched_step),
        .round_clr   (round_clr),
        .round_en    (round_en),
        .work_we     (work_we),
        .work_sel    (work_sel),
        .hash_we     (hash_we),
        .hash_sel    (hash_sel),
        .busy        (busy),
        .done        (done)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk; // 100 MHz simulation clock, independent of FPGA clock

    // ------------------------------------------------------------------------
    // Mock datapath: only the TWO feedback signals used by Controller.
    // These mimic the synchronous behavior of the real datapath modules.
    // ------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            mock_t       <= 6'd0;
            last_block_q <= 1'b0;
        end else begin
            if (round_clr)
                mock_t <= 6'd0;
            else if (round_en)
                mock_t <= mock_t + 6'd1;

            if (capture_en)
                last_block_q <= last_block_in;
        end
    end

    assign round_last = round_last_override_en ? round_last_override_value
                                               : (mock_t == 6'd63);

    // ------------------------------------------------------------------------
    // Independent REFERENCE FSM. Never inspect dut.state or dut.next_state:
    // this TB verifies externally observable behavior, not state encodings.
    // ------------------------------------------------------------------------
    typedef enum logic [3:0] {
        M_IDLE       = 4'd0,
        M_WAIT_FIRST = 4'd1,
        M_LOAD_FIRST = 4'd2,
        M_INIT_WORK  = 4'd3,
        M_ROUND      = 4'd4,
        M_ACCUM      = 4'd5,
        M_WAIT_NEXT  = 4'd6,
        M_LOAD_NEXT  = 4'd7,
        M_DONE       = 4'd8
    } model_state_t;

    model_state_t model_state;
    bit model_valid = 1'b0;

    // A named packed record makes mismatches easy to understand.
    typedef struct packed {
        logic block_ready;
        logic capture_en;
        logic sched_load;
        logic sched_step;
        logic round_clr;
        logic round_en;
        logic work_we;
        logic work_sel;
        logic hash_we;
        logic hash_sel;
        logic busy;
        logic done;
    } outputs_t;

    int unsigned checks = 0;
    int unsigned clock_checks = 0;
    int unsigned combinational_checks = 0;
    int unsigned round_edges = 0;
    int unsigned accepted_blocks = 0;
    int unsigned accumulated_blocks = 0;
    int unsigned done_pulses = 0;
    int unsigned reset_events = 0;
    int unsigned test_groups = 0;
    int unsigned state_visits[0:8];
    int round_index = 0;
    logic [31:0] random_word = 32'h1975a2c6;

    function automatic string state_name(input model_state_t s);
        case (s)
            M_IDLE:       return "IDLE";
            M_WAIT_FIRST: return "WAIT_FIRST";
            M_LOAD_FIRST: return "LOAD_FIRST";
            M_INIT_WORK:  return "INIT_WORK";
            M_ROUND:      return "ROUND";
            M_ACCUM:      return "ACCUM";
            M_WAIT_NEXT:  return "WAIT_NEXT";
            M_LOAD_NEXT:  return "LOAD_NEXT";
            M_DONE:       return "DONE";
            default:      return "INVALID";
        endcase
    endfunction

    // Pseudo-random generator, deterministic across runs (fixed initial seed).
    function automatic logic [31:0] xorshift32(input logic [31:0] x);
        logic [31:0] v;
        v = x ^ (x << 13);
        v = v ^ (v >> 17);
        v = v ^ (v << 5);
        return v;
    endfunction

    function automatic model_state_t reference_next(
        input model_state_t current,
        input logic start_i,
        input logic valid_i,
        input logic last_i,
        input logic final_round_i
    );
        model_state_t result;
        result = current;
        case (current)
            M_IDLE:       if (start_i)       result = M_WAIT_FIRST;
            M_WAIT_FIRST: if (valid_i)       result = M_LOAD_FIRST;
            M_LOAD_FIRST:                    result = M_INIT_WORK;
            M_INIT_WORK:                     result = M_ROUND;
            M_ROUND:      if (final_round_i) result = M_ACCUM;
            M_ACCUM:      if (last_i)        result = M_DONE;
                          else               result = M_WAIT_NEXT;
            M_WAIT_NEXT:  if (valid_i)       result = M_LOAD_NEXT;
            M_LOAD_NEXT:                     result = M_ROUND;
            M_DONE:                          result = M_IDLE;
            default:                         result = M_IDLE;
        endcase
        return result;
    endfunction

    function automatic outputs_t reference_outputs(
        input model_state_t current,
        input logic valid_i
    );
        outputs_t expected;
        expected = '0;
        case (current)
            M_IDLE: begin
            end
            M_WAIT_FIRST, M_WAIT_NEXT: begin
                expected.block_ready = 1'b1;
                expected.busy        = 1'b1;
            end
            M_LOAD_FIRST: begin
                expected.sched_load = 1'b1;
                expected.round_clr  = 1'b1;
                expected.hash_we    = 1'b1;
                expected.busy       = 1'b1;
                // hash_sel = 0 selects SHA256_IV.
            end
            M_INIT_WORK: begin
                expected.work_we = 1'b1;
                expected.busy    = 1'b1;
                // work_sel = 0 selects hash_q.
            end
            M_ROUND: begin
                expected.sched_step = 1'b1;
                expected.round_en   = 1'b1;
                expected.work_we    = 1'b1;
                expected.work_sel   = 1'b1;
                expected.busy       = 1'b1;
            end
            M_ACCUM: begin
                expected.hash_we  = 1'b1;
                expected.hash_sel = 1'b1;
                expected.busy     = 1'b1;
            end
            M_LOAD_NEXT: begin
                expected.sched_load = 1'b1;
                expected.round_clr  = 1'b1;
                expected.work_we    = 1'b1;
                expected.busy       = 1'b1;
                // work_sel = 0 uses previous hash; hash_we must remain 0.
            end
            M_DONE: begin
                expected.done = 1'b1;
                // busy = 0, ready = 0.
            end
            default: begin
            end
        endcase
        expected.capture_en = expected.block_ready & valid_i;
        return expected;
    endfunction

    task automatic check_outputs(input string check_label);
        outputs_t expected;
        outputs_t actual;
        expected = reference_outputs(model_state, block_valid);
        actual = {block_ready, capture_en, sched_load, sched_step,
                  round_clr, round_en, work_we, work_sel,
                  hash_we, hash_sel, busy, done};
        checks++;
        if (actual !== expected) begin
            $display("\n==================================================");
            $display("FAIL at t=%0t (%s), reference state=%s",
                     $time, check_label, state_name(model_state));
            $display("Inputs: rst_n=%b start=%b block_valid=%b last_block_q=%b round_last=%b",
                     rst_n, start, block_valid, last_block_q, round_last);
            $display("          ready cap s_load s_step r_clr r_en w_we w_sel h_we h_sel busy done");
            $display("Expected:  %b     %b    %b      %b      %b     %b    %b    %b     %b    %b    %b    %b",
                     expected.block_ready, expected.capture_en, expected.sched_load,
                     expected.sched_step, expected.round_clr, expected.round_en,
                     expected.work_we, expected.work_sel, expected.hash_we,
                     expected.hash_sel, expected.busy, expected.done);
            $display("Actual:    %b     %b    %b      %b      %b     %b    %b    %b     %b    %b    %b    %b",
                     actual.block_ready, actual.capture_en, actual.sched_load,
                     actual.sched_step, actual.round_clr, actual.round_en,
                     actual.work_we, actual.work_sel, actual.hash_we,
                     actual.hash_sel, actual.busy, actual.done);
            $display("==================================================\n");
            $fatal(1, "Controller outputs mismatch");
        end
    endtask

    // One independent checker after EVERY rising edge, even during long tests.
    // Old-state inputs are sampled BEFORE nonblocking registers update.
    always @(posedge clk) begin : monitor
        model_state_t previous;
        previous = model_state;

        if (!rst_n) begin
            model_state  = M_IDLE;
            model_valid  = 1'b1;
            round_index  = 0;
            reset_events++;
        end else if (model_valid) begin
            if (previous == M_LOAD_FIRST || previous == M_LOAD_NEXT)
                round_index = 0;

            if ((previous == M_WAIT_FIRST || previous == M_WAIT_NEXT) && block_valid)
                accepted_blocks++;

            if (previous == M_ROUND) begin
                // This is a CHECK of the mock timing as well as the controller's
                // use of the 64th round. It catches off-by-one stimulus mistakes.
                if (round_index >= 64 || mock_t !== round_index[5:0])
                    $fatal(1, "Mock round counter misaligned: t=%0d, index=%0d",
                           mock_t, round_index);
                if (round_last !== (round_index == 63))
                    $fatal(1, "round_last must assert only for round 63");
                round_index++;
                round_edges++;
            end

            if (previous == M_ACCUM) begin
                if (round_index != 64)
                    $fatal(1, "ACCUM occurred after %0d rounds, not 64", round_index);
                accumulated_blocks++;
            end

            model_state = reference_next(previous, start, block_valid,
                                         last_block_q, round_last);
        end

        #1; // Allow DUT always_ff NBAs and combinational outputs to settle.
        if (model_valid) begin
            check_outputs("after posedge");
            clock_checks++;
            state_visits[int'(model_state)]++;
            if (model_state == M_DONE)
                done_pulses++;
        end
    end

    // ------------------------------------------------------------------------
    // Stimulus helpers: drive on negedge, inspect combinational logic after #1.
    // ------------------------------------------------------------------------
    task automatic drive(
        input logic new_start,
        input logic new_valid,
        input logic new_last
    );
        @(negedge clk);
        start         = new_start;
        block_valid   = new_valid;
        last_block_in = new_last;
        #1;
        if (model_valid) begin
            check_outputs("after negedge input change");
            combinational_checks++;
        end
    endtask

    task automatic tick;
        @(posedge clk);
        #2;  // Monitor has already checked outputs at posedge + #1.
    endtask

    task automatic expect_state(input model_state_t expected, input string where);
        if (model_state != expected) begin
            $fatal(1, "TB sequence error in %s: reference state=%s, expected=%s",
                   where, state_name(model_state), state_name(expected));
        end
    endtask

    task automatic expect_latched_last(input logic expected, input string where);
        if (last_block_q !== expected)
            $fatal(1, "Mock Input_Capture failure in %s: last_block_q=%b expected=%b",
                   where, last_block_q, expected);
    endtask

    task automatic pass(input string label);
        test_groups++;
        $display("PASS %s", label);
    endtask

    task automatic reset_core(input string label);
        // Assert at negedge. Synchronous reset MUST NOT clear FSM until posedge.
        @(negedge clk);
        rst_n         = 1'b0;
        start         = 1'b0;
        block_valid   = 1'b0;
        last_block_in = 1'b0;
        #1;
        if (model_valid) begin
            check_outputs("reset asserted before rising edge");
            combinational_checks++;
        end
        tick();
        expect_state(M_IDLE, label);
        if (last_block_q !== 1'b0 || mock_t !== 6'd0)
            $fatal(1, "Reset failed in mock datapath: %s", label);
        @(negedge clk);
        rst_n = 1'b1;
        #1;
        check_outputs("reset released");
        combinational_checks++;
    endtask

    // Enter the first block's ROUND state from IDLE.
    task automatic reach_first_round(input logic is_final);
        expect_state(M_IDLE, "reach_first_round entry");
        drive(1'b1, 1'b0, 1'b0);
        tick();
        expect_state(M_WAIT_FIRST, "start");

        drive(1'b0, 1'b1, is_final);
        tick();
        expect_state(M_LOAD_FIRST, "first handshake");
        expect_latched_last(is_final, "first handshake");

        drive(1'b0, 1'b0, ~is_final); // Change raw last; registered last must hold.
        tick();
        expect_state(M_INIT_WORK, "after LOAD_FIRST");
        expect_latched_last(is_final, "LOAD_FIRST holds last flag");

        tick();
        expect_state(M_ROUND, "after INIT_WORK");
    endtask

    task automatic reach_accum(input logic is_final);
        reach_first_round(is_final);
        repeat (63) tick();
        expect_state(M_ROUND, "after rounds 0..62");
        tick();
        expect_state(M_ACCUM, "after round 63");
    endtask

    // Complete a message with any number of blocks. The outputs are checked
    // EVERY clock; noisy upstream inputs should never cause early capture.
    task automatic run_message(
        input int number_of_blocks,
        input int wait_first_cycles,
        input int wait_next_cycles,
        input bit noisy_inputs
    );
        logic is_final;
        if (number_of_blocks < 1)
            $fatal(1, "number_of_blocks must be >= 1");
        expect_state(M_IDLE, "run_message entry");

        drive(1'b1, 1'b0, 1'b0);
        tick();
        expect_state(M_WAIT_FIRST, "message start");

        drive(1'b0, 1'b0, 1'b0);
        repeat (wait_first_cycles) tick();
        expect_state(M_WAIT_FIRST, "WAIT_FIRST stall");

        for (int b = 0; b < number_of_blocks; b++) begin
            is_final = (b == number_of_blocks - 1);

            if (b != 0) begin
                expect_state(M_WAIT_NEXT, "before next block");
                drive(1'b0, 1'b0, 1'b0);
                repeat (wait_next_cycles) tick();
                expect_state(M_WAIT_NEXT, "WAIT_NEXT stall");
            end

            // Accept current block. last_block_q is updated at THIS edge.
            drive(1'b0, 1'b1, is_final);
            tick();
            if (b == 0)
                expect_state(M_LOAD_FIRST, "capture block 1");
            else
                expect_state(M_LOAD_NEXT, "capture later block");
            expect_latched_last(is_final, "captured block last flag");

            // Deliberately change raw last, keep valid/start high while busy.
            // No re-capture is permitted outside WAIT_FIRST / WAIT_NEXT.
            drive(1'b1, 1'b1, ~is_final);
            tick();
            expect_latched_last(is_final, "latched last unaffected by upstream");
            if (b == 0) begin
                expect_state(M_INIT_WORK, "initial work load");
                drive(1'b0, 1'b0, 1'b0);
                tick();
                expect_state(M_ROUND, "after INIT_WORK");
            end else begin
                expect_state(M_ROUND, "LOAD_NEXT directly to ROUND");
            end

            // Precisely 64 rising edges with ROUND outputs asserted.
            for (int r = 0; r < 64; r++) begin
                @(negedge clk);
                if (noisy_inputs) begin
                    random_word  = xorshift32(random_word);
                    start        = random_word[0];
                    block_valid  = random_word[3];
                    last_block_in= random_word[8];
                end else begin
                    start        = 1'b0;
                    block_valid  = 1'b0;
                    last_block_in= 1'b0;
                end
                #1;
                check_outputs("during ROUND, before posedge");
                combinational_checks++;
                if (last_block_q !== is_final)
                    $fatal(1, "last_block_q changed during ROUND");
                tick();
                if (r < 63)
                    expect_state(M_ROUND, "round 0..62");
                else
                    expect_state(M_ACCUM, "round 63 to ACCUM");
            end

            // Even if a block_valid is high in ACCUM, capture_en must be 0.
            drive(1'b1, 1'b1, ~is_final);
            tick();
            if (is_final)
                expect_state(M_DONE, "final ACCUM to DONE");
            else
                expect_state(M_WAIT_NEXT, "non-final ACCUM to WAIT_NEXT");
        end

        // DONE is a one-cycle pulse, then returns to IDLE.
        drive(1'b0, 1'b0, 1'b0);
        tick();
        expect_state(M_IDLE, "DONE auto-return to IDLE");
    endtask

    // ------------------------------------------------------------------------
    // Directed and randomized tests.
    // ------------------------------------------------------------------------
    initial begin : main_tests
        int blocks;
        int first_stall;
        int next_stall;

        rst_n = 1'b0;
        start = 1'b0;
        block_valid = 1'b0;
        last_block_in = 1'b0;
        round_last_override_en = 1'b0;
        round_last_override_value = 1'b0;
        // DUT feedback signals are driven ONLY by the mock datapath above.
        model_state = M_IDLE;
        for (int i = 0; i < 9; i++)
            state_visits[i] = 0;

        $display("======================================================");
        $display("START tb_SHA256_Controller: 9-state FSM / 100 MHz sim");
        $display("Independent output scoreboard + datapath feedback mocks");
        $display("======================================================");

        // TC01: Synchronous low-active reset and IDLE outputs.
        repeat (2) tick();
        expect_state(M_IDLE, "TC01 initial reset");
        if (done !== 1'b0 || busy !== 1'b0 || block_ready !== 1'b0)
            $fatal(1, "TC01: wrong outputs in IDLE");
        pass("TC01: synchronous reset => IDLE; default outputs zero");

        // TC02: IDLE hold without start.
        @(negedge clk);
        rst_n = 1'b1;
        #1;
        repeat (4) tick();
        expect_state(M_IDLE, "TC02 idle hold");
        pass("TC02: IDLE hold when start=0");

        // TC03: start then WAIT_FIRST stalls; valid pulse WITHOUT rising
        // clock must NOT be considered an accepted block.
        drive(1'b1, 1'b0, 1'b0);
        tick();
        expect_state(M_WAIT_FIRST, "TC03 start");
        drive(1'b0, 1'b0, 1'b0);
        repeat (4) tick();
        expect_state(M_WAIT_FIRST, "TC03 wait stall");
        pass("TC03: start and arbitrary WAIT_FIRST stalls");

        @(negedge clk);
        block_valid = 1'b1;
        #1;
        check_outputs("TC04: combinational accept goes high");
        if (capture_en !== 1'b1)
            $fatal(1, "TC04: capture_en should respond combinationally");
        block_valid = 1'b0;
        #1;
        check_outputs("TC04: short valid pulse removed before posedge");
        if (capture_en !== 1'b0)
            $fatal(1, "TC04: capture_en should return low");
        tick();
        expect_state(M_WAIT_FIRST, "TC04 no capture without posedge handshake");
        pass("TC04: pulse without rising-edge handshake is not accepted");

        // TC05: First handshake latches last; LOAD_FIRST output policy.
        drive(1'b0, 1'b1, 1'b1);
        tick();
        expect_state(M_LOAD_FIRST, "TC05 first capture");
        expect_latched_last(1'b1, "TC05 first capture");
        pass("TC05: WAIT_FIRST handshake; Input_Capture mock latched last=1");

        // TC06: Irrelevant input activity in LOAD_FIRST must not re-capture.
        drive(1'b1, 1'b1, 1'b0);
        tick();
        expect_state(M_INIT_WORK, "TC06 LOAD_FIRST to INIT_WORK");
        expect_latched_last(1'b1, "TC06 last remains 1");
        pass("TC06: LOAD_FIRST loads IV/schedule/clear; busy start ignored");

        // TC07: INIT_WORK -> ROUND, and all ROUND controls.
        drive(1'b0, 1'b0, 1'b0);
        tick();
        expect_state(M_ROUND, "TC07 INIT_WORK to ROUND");
        pass("TC07: INIT_WORK selects hash_q; enters ROUND");

        // TC08: Exact off-by-one behavior: 63 hold edges, 64th enters ACCUM.
        repeat (63) tick();
        expect_state(M_ROUND, "TC08 t=63 is still ROUND");
        if (round_last !== 1'b1 || work_we !== 1'b1 || sched_step !== 1'b1)
            $fatal(1, "TC08: last round must still have ROUND controls enabled");
        tick();
        expect_state(M_ACCUM, "TC08 completed final round");
        pass("TC08: 64 rounds, round 63 committed before ACCUM");

        // TC09: ACCUM final flag => DONE; correct feed-forward controls.
        tick();
        expect_state(M_DONE, "TC09 final block");
        pass("TC09: ACCUM final branch writes hash and reaches DONE");

        // TC10: done pulse lasts exactly one cycle.
        if (done !== 1'b1 || busy !== 1'b0 || block_ready !== 1'b0)
            $fatal(1, "TC10: DONE outputs invalid");
        tick();
        expect_state(M_IDLE, "TC10 done return");
        if (done !== 1'b0)
            $fatal(1, "TC10: done did not deassert in IDLE");
        pass("TC10: DONE one-cycle pulse; automatic return to IDLE");

        // TC11: Two-block message. No reinitialization of IV in LOAD_NEXT.
        run_message(2, 3, 5, 1'b1);
        pass("TC11: two blocks; WAIT_NEXT handshake; LOAD_NEXT preserves hash");

        // TC12: Five-block message, stalls, upstream noise, final-only done.
        run_message(5, 2, 3, 1'b1);
        pass("TC12: five blocks; repeated feed-forward and 64 rounds/block");

        // TC13: Reset mid-ROUND. Verify SYNC reset only takes effect at posedge.
        reach_first_round(1'b1);
        repeat (17) tick();
        expect_state(M_ROUND, "TC13 before reset");
        reset_core("TC13 reset in ROUND");
        pass("TC13: synchronous reset during ROUND");

        // TC14: Reset while ACCUM is active (before feed-forward edge).
        reach_accum(1'b1);
        reset_core("TC14 reset in ACCUM");
        pass("TC14: synchronous reset during ACCUM");

        // TC15: Reset while WAIT_NEXT (between two blocks).
        reach_accum(1'b0);
        tick();
        expect_state(M_WAIT_NEXT, "TC15 before reset");
        reset_core("TC15 reset in WAIT_NEXT");
        pass("TC15: synchronous reset while waiting for subsequent block");

        // TC16: Reset while DONE, before normal auto-return edge.
        reach_accum(1'b1);
        tick();
        expect_state(M_DONE, "TC16 before reset");
        reset_core("TC16 reset in DONE");
        pass("TC16: reset in DONE; no stuck done signal");

        // TC17: Reset in WAIT_FIRST and LOAD_FIRST.
        drive(1'b1, 1'b0, 1'b0);
        tick();
        expect_state(M_WAIT_FIRST, "TC17 WAIT_FIRST");
        reset_core("TC17 reset in WAIT_FIRST");
        drive(1'b1, 1'b0, 1'b0);
        tick();
        drive(1'b0, 1'b1, 1'b0);
        tick();
        expect_state(M_LOAD_FIRST, "TC17 LOAD_FIRST");
        reset_core("TC17 reset in LOAD_FIRST");
        pass("TC17: reset during WAIT_FIRST / LOAD_FIRST");

        // TC18: Reset in INIT_WORK, then reset in LOAD_NEXT.
        drive(1'b1, 1'b0, 1'b0);
        tick();
        drive(1'b0, 1'b1, 1'b1);
        tick();
        drive(1'b0, 1'b0, 1'b0);
        tick();
        expect_state(M_INIT_WORK, "TC18 INIT_WORK");
        reset_core("TC18 reset in INIT_WORK");
        reach_accum(1'b0);
        tick();
        expect_state(M_WAIT_NEXT, "TC18 WAIT_NEXT");
        drive(1'b0, 1'b1, 1'b1);
        tick();
        expect_state(M_LOAD_NEXT, "TC18 LOAD_NEXT");
        reset_core("TC18 reset in LOAD_NEXT");
        pass("TC18: reset during INIT_WORK / LOAD_NEXT");

        // TC19: Back-to-back messages, no reset between them.
        run_message(1, 0, 0, 1'b1);
        run_message(3, 1, 2, 1'b1);
        pass("TC19: consecutive independent messages without reset");

        // TC20: Reproducible randomized stress: 24 messages, 1..6 blocks,
        // 0..7 wait cycles, randomized start/valid/raw-last during ROUND.
        for (int m = 0; m < 24; m++) begin
            random_word = xorshift32(random_word);
            blocks = 1 + int'(random_word % 6);
            random_word = xorshift32(random_word);
            first_stall = int'(random_word % 8);
            random_word = xorshift32(random_word);
            next_stall = int'(random_word % 8);
            run_message(blocks, first_stall, next_stall, 1'b1);
        end
        pass("TC20: deterministic randomized multi-message stress");

        // TC21: An unexpected high round_last OUTSIDE ROUND must not
        // change WAIT_FIRST. This overrides the mock comparator briefly.
        drive(1'b1, 1'b0, 1'b0);
        tick();
        expect_state(M_WAIT_FIRST, "TC21 wait first");
        @(negedge clk);
        round_last_override_en = 1'b1;
        round_last_override_value = 1'b1;
        #1;
        check_outputs("TC21 unexpected round_last in WAIT_FIRST");
        tick();
        expect_state(M_WAIT_FIRST, "TC21 ignored early round_last");
        @(negedge clk);
        round_last_override_en = 1'b0;
        #1;
        check_outputs("TC21 override removed");
        reset_core("TC21 cleanup reset");
        pass("TC21: round_last outside ROUND cannot advance the FSM");

        // TC22: Sustained block_valid/start while BUSY must not produce
        // any extra capture. The stored last flag must also remain intact.
        reach_first_round(1'b1);
        begin
            int old_accepts;
            old_accepts = accepted_blocks;
            drive(1'b1, 1'b1, 1'b0);
            repeat (8) tick();
            expect_state(M_ROUND, "TC22 busy ROUND");
            if (accepted_blocks != old_accepts)
                $fatal(1, "TC22: invalid re-capture while busy");
            expect_latched_last(1'b1, "TC22 no overwrite of last_block_q");
        end
        reset_core("TC22 cleanup reset");
        pass("TC22: sustained valid/start while busy cannot re-capture");

        // --------------------------------------------------------------------
        // Coverage / results. No PASS unless all state types were exercised.
        // --------------------------------------------------------------------
        for (int i = 0; i < 9; i++) begin
            if (state_visits[i] == 0)
                $fatal(1, "COVERAGE FAILURE: reference state %0d was never visited", i);
        end
        if (round_edges < 64 || accepted_blocks < 2 ||
            accumulated_blocks < 2 || done_pulses < 2)
            $fatal(1, "COVERAGE FAILURE: too few completed operations");

        $display("======================================================");
        $display("ALL SHA256_CONTROLLER TESTS PASSED");
        $display("Test groups             : %0d", test_groups);
        $display("Output comparisons      : %0d", checks);
        $display("Rising-edge checks      : %0d", clock_checks);
        $display("Midcycle combin. checks : %0d", combinational_checks);
        $display("ROUND edges tested      : %0d", round_edges);
        $display("Block handshakes        : %0d", accepted_blocks);
        $display("Completed feed-forwards : %0d", accumulated_blocks);
        $display("DONE pulses             : %0d", done_pulses);
        $display("Reset edges             : %0d", reset_events);
        $display("All 9 FSM states covered: YES");
        $display("======================================================");
        disable watchdog;
        $finish;
    end

    // 1ms watchdog. Disable it before $finish so 'run all' won't hit a
    // late $fatal after successful completion in simulators.
    initial begin : watchdog
        #1000000;
        $fatal(1, "TIMEOUT: Controller TB failed to complete in 1 ms");
    end

endmodule


