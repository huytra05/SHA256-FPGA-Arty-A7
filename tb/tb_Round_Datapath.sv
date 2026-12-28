`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 07:39:08 PM
// Design Name: 
// Module Name: tb_Round_Datapath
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




module tb_Round_Datapath;

    logic [31:0]  W_t, K_t;
    logic [255:0] work_q;
    logic [255:0] work_next;

    logic [255:0] random_state;
    logic [255:0] chain_state;
    logic [255:0] one_hot_state;

    int test_count = 0;

    // Initial hash values of SHA-256
    localparam logic [255:0] IV = {
        32'h6a09e667,
        32'hbb67ae85,
        32'h3c6ef372,
        32'ha54ff53a,
        32'h510e527f,
        32'h9b05688c,
        32'h1f83d9ab,
        32'h5be0cd19
    };

    // Independent known result of round 0 for "abc"
    localparam logic [255:0] ABC_ROUND0_EXPECTED = {
        32'h5d6aebcd,
        32'h6a09e667,
        32'hbb67ae85,
        32'h3c6ef372,
        32'hfa2a4622,
        32'h510e527f,
        32'h9b05688c,
        32'h1f83d9ab
    };

    // DUT
    Round_Datapath dut (
        .W_t       (W_t),
        .K_t       (K_t),
        .work_q    (work_q),
        .work_next (work_next)
    );

    // Reference ROTR function
    function automatic logic [31:0] rotr_ref(
        input logic [31:0] x,
        input int n
    );
        return (x >> n) | (x << (32 - n));
    endfunction

    // Independent reference model for one SHA-256 round
    function automatic logic [255:0] round_ref(
        input logic [255:0] state,
        input logic [31:0] w,
        input logic [31:0] k
    );

        logic [31:0] a, b, c, d, e, f, g, h;
        logic [31:0] s0, s1, choose_v, majority_v;
        logic [31:0] t1_ref, t2_ref;
        logic [31:0] a_next, e_next;

        {a, b, c, d, e, f, g, h} = state;

        s0 = rotr_ref(a, 2)
           ^ rotr_ref(a, 13)
           ^ rotr_ref(a, 22);

        s1 = rotr_ref(e, 6)
           ^ rotr_ref(e, 11)
           ^ rotr_ref(e, 25);

        // Equivalent Boolean formulations
        choose_v = (e & f) | (~e & g);

        majority_v = (a & b)
                   | (a & c)
                   | (b & c);

        t1_ref = h + s1 + choose_v + k + w;
        t2_ref = s0 + majority_v;

        a_next = t1_ref + t2_ref;
        e_next = d + t1_ref;

        round_ref = {
            a_next,
            a,
            b,
            c,
            e_next,
            e,
            f,
            g
        };

    endfunction

    // Self-checking task
    task automatic check_round(
        input string test_name,
        input logic [255:0] state_i,
        input logic [31:0] w_i,
        input logic [31:0] k_i
    );

        logic [255:0] expected;

        work_q = state_i;
        W_t    = w_i;
        K_t    = k_i;

        // Allow combinational logic to settle
        #1;

        expected = round_ref(state_i, w_i, k_i);

        if (work_next !== expected) begin
            $display("--------------------------------");
            $display("FAIL: %s", test_name);
            $display("W_t      = %08h", W_t);
            $display("K_t      = %08h", K_t);
            $display("work_q   = %064h", work_q);
            $display("Actual   = %064h", work_next);
            $display("Expected = %064h", expected);

            for (int j = 0; j < 8; j++) begin
                $display(
                    "Word %0d | Actual=%08h Expected=%08h",
                    j,
                    work_next[255-32*j -: 32],
                    expected[255-32*j -: 32]
                );
            end

            $fatal(1, "Round Datapath mismatch!");
        end

        test_count++;

    endtask

    initial begin

        W_t    = 0;
        K_t    = 0;
        work_q = 0;

        // TC01: SHA-256 "abc", round 0
        check_round(
            "ABC Round 0",
            IV,
            32'h61626380,
            32'h428a2f98
        );

        if (work_next !== ABC_ROUND0_EXPECTED)
            $fatal(1, "Known ABC round 0 mismatch");

        $display("PASS TC01: ABC Round 0");
        $display("work_next = %064h", work_next);

        // TC02: All zero
        check_round(
            "All zero",
            256'd0,
            32'd0,
            32'd0
        );
        $display("PASS TC02: All zero");

        // TC03: All one
        check_round(
            "All one",
            {256{1'b1}},
            32'hffffffff,
            32'hffffffff
        );
        $display("PASS TC03: All one");

        // TC04: Alternating patterns
        check_round(
            "Pattern A",
            {8{32'haaaaaaaa}},
            32'h55555555,
            32'haaaaaaaa
        );

        check_round(
            "Pattern 5",
            {8{32'h55555555}},
            32'haaaaaaaa,
            32'h55555555
        );
        $display("PASS TC04: Alternating patterns");

        // TC05: One-hot bit test
        for (int i = 0; i < 256; i++) begin
            one_hot_state = '0;
            one_hot_state[i] = 1'b1;

            check_round(
                "One-hot bit test",
                one_hot_state,
                32'h61626380,
                32'h428a2f98
            );
        end
        $display("PASS TC05: 256 one-hot cases");

        // TC06: Random stress testing
        for (int i = 0; i < 500; i++) begin

            for (int j = 0; j < 8; j++) begin
                random_state[255-32*j -: 32] = $urandom;
            end

            check_round(
                "Random test",
                random_state,
                $urandom,
                $urandom
            );
        end
        $display("PASS TC06: 500 random tests");

        // TC07: 64 chained rounds with random W and K
        chain_state = IV;

        for (int i = 0; i < 64; i++) begin

            check_round(
                "Chained round",
                chain_state,
                $urandom,
                $urandom
            );

            // Feed current result into next round
            chain_state = work_next;
        end

        $display("PASS TC07: 64 chained rounds");

        $display("==================================");
        $display("ALL ROUND DATAPATH TESTS PASSED!");
        $display("Total checked cases = %0d", test_count);
        $display("==================================");

        $finish;

    end

endmodule

