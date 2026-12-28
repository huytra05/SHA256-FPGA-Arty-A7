`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 10:00:56 PM
// Design Name: 
// Module Name: tb_Hash_Registers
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


module tb_Hash_Registers;

    logic         clk = 1'b0;
    logic         rst_n;
    logic         hash_we;
    logic [255:0] hash_d;
    logic [255:0] hash_q;

    logic [255:0] expected_q = '0;
    logic [255:0] test_data;
    bit           initialized = 1'b0;
    int           check_count = 0;

    localparam logic [255:0] SHA256_IV = {
        32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
        32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19
    };

    localparam logic [255:0] SAMPLE_HASH =
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;

    Hash_Registers dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .hash_we (hash_we),
        .hash_d  (hash_d),
        .hash_q  (hash_q)
    );

    // 10 ns clock period
    always #5 clk = ~clk;

    // Drive DUT on falling edge and check after rising edge.
    // Also verify that controls do not change hash_q before a rising edge.
    task automatic check_cycle(
        input logic         rst_i,
        input logic         we_i,
        input logic [255:0] d_i,
        input string        test_name
    );
        @(negedge clk);
        rst_n   = rst_i;
        hash_we = we_i;
        hash_d  = d_i;

        #1;
        if (initialized && hash_q !== expected_q) begin
            $fatal(1,
                "FAIL before posedge (%s): got=%064h expected=%064h",
                test_name, hash_q, expected_q);
        end

        @(posedge clk);
        if (!rst_i)
            expected_q = '0;
        else if (we_i)
            expected_q = d_i;
        // Otherwise the reference register holds its previous value.

        #1;  // Wait for nonblocking assignments in DUT to update hash_q
        initialized = 1'b1;
        check_count++;

        if (hash_q !== expected_q) begin
            $fatal(1,
                "FAIL after posedge (%s): got=%064h expected=%064h",
                test_name, hash_q, expected_q);
        end
    endtask

    initial begin
        rst_n   = 1'b1;
        hash_we = 1'b0;
        hash_d  = '0;

        // TC01: Synchronous active-low reset, even when write is enabled.
        check_cycle(1'b0, 1'b1, SHA256_IV, "TC01 reset priority");
        $display("PASS TC01: Synchronous reset");

        // TC02: Load the SHA-256 initial hash constants.
        check_cycle(1'b1, 1'b1, SHA256_IV, "TC02 write SHA256 IV");
        $display("PASS TC02: Write SHA-256 IV");

        // TC03: With hash_we=0, changing hash_d must not change hash_q.
        repeat (3)
            check_cycle(1'b1, 1'b0, '1, "TC03 hold despite input changes");
        $display("PASS TC03: Hold while hash_we=0");

        // TC04: Overwrite old contents with a different full 256-bit value.
        check_cycle(1'b1, 1'b1, SAMPLE_HASH, "TC04 overwrite");
        $display("PASS TC04: Overwrite with a new 256-bit value");

        // TC05: Reset must override write enable.
        check_cycle(1'b0, 1'b1, SHA256_IV, "TC05 reset vs write");
        $display("PASS TC05: Reset priority over hash_we");

        // TC06: Write after reset, then hold the value.
        check_cycle(1'b1, 1'b1, SHA256_IV, "TC06 write after reset");
        check_cycle(1'b1, 1'b0, SAMPLE_HASH, "TC06 hold after write");
        $display("PASS TC06: Write and hold after reset");

        // TC07: Alternating bit patterns.
        check_cycle(1'b1, 1'b1, {8{32'haaaaaaaa}}, "TC07 A pattern");
        check_cycle(1'b1, 1'b1, {8{32'h55555555}}, "TC07 5 pattern");
        $display("PASS TC07: Alternating bit patterns");

        // TC08: Walking-one over all 256 bit positions.
        for (int i = 0; i < 256; i++) begin
            test_data = '0;
            test_data[i] = 1'b1;
            check_cycle(1'b1, 1'b1, test_data, "TC08 walking one");
        end
        $display("PASS TC08: 256 walking-one patterns");

        // TC09: Reset while register has nonzero data; keep cleared state.
        check_cycle(1'b1, 1'b1, SAMPLE_HASH, "TC09 pre-reset write");
        check_cycle(1'b0, 1'b0, SHA256_IV, "TC09 reset in operation");
        check_cycle(1'b1, 1'b0, SAMPLE_HASH, "TC09 hold zero");
        $display("PASS TC09: Reset during operation and hold zero");

        // TC10: Random write, hold, and reset stress test.
        for (int i = 0; i < 300; i++) begin
            for (int j = 0; j < 8; j++)
                test_data[255 - j*32 -: 32] = $urandom;

            // About 10% reset cycles; otherwise randomly write/hold.
            if ($urandom_range(0, 9) == 0)
                check_cycle(1'b0, $urandom_range(0, 1), test_data, "TC10 random reset");
            else
                check_cycle(1'b1, $urandom_range(0, 1), test_data, "TC10 random write/hold");
        end
        $display("PASS TC10: 300 random cycles");

        $display("========================================");
        $display("ALL HASH REGISTERS TESTS PASSED!");
        $display("Total checked cycles = %0d", check_count);
        $display("========================================");
        $finish;
    end

endmodule

