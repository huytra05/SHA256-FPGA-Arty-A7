`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 10:18:19 PM
// Design Name: 
// Module Name: tb_Feed_Forward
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


module tb_Feed_Forward;

    logic [255:0] hash_q;
    logic [255:0] work_q;
    logic [255:0] hash_next;

    logic [255:0] one_hot;
    logic [255:0] random_hash;
    logic [255:0] random_work;
    int check_count = 0;

    // SHA-256 initial hash values (H0 .. H7).
    localparam logic [255:0] SHA256_IV = {
        32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
        32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19
    };

    // Working variables after round 63 for padded message "abc".
    localparam logic [255:0] ABC_FINAL_WORK = {
        32'h506e3058, 32'hd39a2165, 32'h04d24d6c, 32'hb85e2ce9,
        32'h5ef50f24, 32'hfb121210, 32'h948d25b6, 32'h961f4894
    };

    // Standard SHA-256("abc") digest.
    localparam logic [255:0] ABC_DIGEST =
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;

    Feed_Forward dut (
        .hash_q    (hash_q),
        .work_q    (work_q),
        .hash_next (hash_next)
    );

    // Independent reference: eight separate 32-bit modulo additions.
    function automatic logic [255:0] feed_forward_ref(
        input logic [255:0] h,
        input logic [255:0] w
    );
        logic [255:0] result;
        for (int j = 0; j < 8; j++) begin
            result[32*j +: 32] = h[32*j +: 32] + w[32*j +: 32];
        end
        return result;
    endfunction

    task automatic check_case(
        input string name,
        input logic [255:0] h,
        input logic [255:0] w
    );
        logic [255:0] expected;
        hash_q = h;
        work_q = w;
        expected = feed_forward_ref(h, w);
        #1;  // Allow combinational output to settle in simulation.

        if (hash_next !== expected) begin
            $display("FAIL: %s", name);
            $display("hash_q    = %064h", hash_q);
            $display("work_q    = %064h", work_q);
            $display("hash_next = %064h", hash_next);
            $display("expected  = %064h", expected);
            for (int j = 0; j < 8; j++) begin
                $display("word %0d: actual=%08h expected=%08h", 7-j,
                    hash_next[32*j +: 32], expected[32*j +: 32]);
            end
            $fatal(1, "Feed_Forward mismatch");
        end
        check_count++;
    endtask

    initial begin
        hash_q = '0;
        work_q = '0;

        // TC01: Zero inputs.
        check_case("All zero", '0, '0);
        $display("PASS TC01: All-zero inputs");

        // TC02: Adding zero must preserve all eight hash words.
        check_case("Hash IV + zero", SHA256_IV, '0);
        $display("PASS TC02: SHA-256 IV plus zero");

        // TC03: All-one operands (FFFFFFFF + FFFFFFFF = FFFFFFFE per word).
        check_case("All ones", {256{1'b1}}, {256{1'b1}});
        if (hash_next !== {8{32'hfffffffe}})
            $fatal(1, "TC03 known-value failure");
        $display("PASS TC03: All-one inputs");

        // TC04: Prove there is NO carry propagation between 32-bit words.
        check_case("Carry in all words", {8{32'hffffffff}}, {8{32'h00000001}});
        if (hash_next !== 256'd0)
            $fatal(1, "TC04 carry isolation failure (all words)");

        check_case("Carry in lowest word only",
                   {{7{32'h12345678}}, 32'hffffffff},
                   {{7{32'h00000000}}, 32'h00000001});
        if (hash_next !== {{7{32'h12345678}}, 32'h00000000})
            $fatal(1, "TC04 carry isolation failure (lowest word)");
        $display("PASS TC04: Carry isolation across 32-bit words");

        // TC05: Known SHA-256("abc") feed-forward result.
        check_case("ABC standard vector", SHA256_IV, ABC_FINAL_WORK);
        if (hash_next !== ABC_DIGEST) begin
            $display("Actual   = %064h", hash_next);
            $display("Expected = %064h", ABC_DIGEST);
            $fatal(1, "TC05 known ABC digest mismatch");
        end
        $display("PASS TC05: SHA-256 abc reference digest");
        $display("hash_next = %064h", hash_next);

        // TC06: Alternating bit patterns.
        check_case("Alternating A/5", {8{32'haaaaaaaa}}, {8{32'h55555555}});
        check_case("Alternating 5/A", {8{32'h55555555}}, {8{32'haaaaaaaa}});
        $display("PASS TC06: Alternating bit patterns");

        // TC07: Each of 256 input bit positions separately.
        for (int i = 0; i < 256; i++) begin
            one_hot = '0;
            one_hot[i] = 1'b1;
            check_case("Walking one on hash_q", one_hot, '0);
            check_case("Walking one on work_q", '0, one_hot);
        end
        $display("PASS TC07: Walking-one on both 256-bit input buses");

        // TC08: 500 random input pairs.
        for (int i = 0; i < 500; i++) begin
            for (int j = 0; j < 8; j++) begin
                random_hash[32*j +: 32] = $urandom;
                random_work[32*j +: 32] = $urandom;
            end
            check_case("Random pair", random_hash, random_work);
        end
        $display("PASS TC08: 500 random pairs");

        $display("============================================");
        $display("ALL FEED_FORWARD TESTS PASSED!");
        $display("Total checked cases = %0d", check_count);
        $display("============================================");
        $finish;
    end

endmodule

