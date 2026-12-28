`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 09:17:24 PM
// Design Name: 
// Module Name: tb_Work_Registers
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


module tb_Work_Registers;

    logic         clk = 1'b0;
    logic         rst_n;
    logic         work_we;
    logic [255:0] work_d;
    logic [255:0] work_q;

    logic [255:0] expected_q;
    logic [255:0] random_data;
    logic [255:0] one_hot_data;
    bit           initialized = 1'b0;
    int           check_count = 0;

    localparam logic [255:0] SHA256_IV = {
        32'h6a09e667, 32'hbb67ae85,
        32'h3c6ef372, 32'ha54ff53a,
        32'h510e527f, 32'h9b05688c,
        32'h1f83d9ab, 32'h5be0cd19
    };

    Work_Registers dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .work_we (work_we),
        .work_d  (work_d),
        .work_q  (work_q)
    );

    // Clock period: 10 ns
    always #5 clk = ~clk;

    // Each test drives inputs at negedge, checks synchronous behavior
    // before posedge, then compares the registered output after posedge.
    task automatic check_cycle (
        input logic         rst_i,
        input logic         we_i,
        input logic [255:0] data_i,
        input string        test_name
    );
        @(negedge clk);
        rst_n   = rst_i;
        work_we = we_i;
        work_d  = data_i;

        // Even after inputs change, Q must not change before posedge.
        #1;
        if (initialized && work_q !== expected_q) begin
            $fatal(1,
                "FAIL before posedge: %s | actual=%064h | expected=%064h",
                test_name, work_q, expected_q);
        end

        @(posedge clk);
        if (!rst_i)
            expected_q = '0;
        else if (we_i)
            expected_q = data_i;
        // Otherwise, expected_q retains the previous value.

        #1; // Wait for nonblocking assignments to update work_q.
        initialized = 1'b1;
        check_count++;

        if (work_q !== expected_q) begin
            $fatal(1,
                "FAIL after posedge: %s | actual=%064h | expected=%064h",
                test_name, work_q, expected_q);
        end
    endtask

    initial begin
        rst_n      = 1'b1;
        work_we    = 1'b0;
        work_d     = '0;
        expected_q = '0;

        // TC01: Synchronous reset
        check_cycle(0, 0, 256'h1234, "TC01: reset");
        $display("PASS TC01: Synchronous reset");

        // TC02: Load SHA-256 initial hash values
        check_cycle(1, 1, SHA256_IV, "TC02: load IV");
        $display("PASS TC02: Write SHA-256 IV");
        $display("work_q = %064h", work_q);

        // TC03: No write when work_we=0, even if work_d changes
        repeat (4)
            check_cycle(1, 0, {8{$urandom}}, "TC03: hold");
        $display("PASS TC03: Hold while work_we=0");

        // TC04: Overwrite current value
        check_cycle(1, 1, {256{1'b1}}, "TC04: overwrite all-ones");
        check_cycle(1, 1, '0, "TC04: overwrite all-zeros");
        $display("PASS TC04: Overwrite data");

        // TC05: Reset has priority over write enable
        check_cycle(1, 1, SHA256_IV, "TC05: preload");
        check_cycle(0, 1, {256{1'b1}}, "TC05: reset priority");
        $display("PASS TC05: Reset priority over work_we");

        // TC06: Write again after reset
        check_cycle(1, 1, {8{32'ha5a55a5a}}, "TC06: write after reset");
        $display("PASS TC06: Write after reset");

        // TC07: Alternating word patterns
        check_cycle(1, 1,
            {32'haaaaaaaa,32'h55555555,32'haaaaaaaa,32'h55555555,
             32'haaaaaaaa,32'h55555555,32'haaaaaaaa,32'h55555555},
            "TC07: alternating words");
        $display("PASS TC07: Alternating word patterns");

        // TC08: Check that every one of 256 register bits can be written
        for (int i = 0; i < 256; i++) begin
            one_hot_data = '0;
            one_hot_data[i] = 1'b1;
            check_cycle(1, 1, one_hot_data, "TC08: one-hot bit");
        end
        $display("PASS TC08: 256 one-hot bit cases");

        // TC09: Reset during activity, then hold and resume
        check_cycle(1, 1, SHA256_IV, "TC09: preload");
        check_cycle(0, 0, {256{1'b1}}, "TC09: reset while busy");
        check_cycle(1, 0, SHA256_IV, "TC09: hold after reset");
        check_cycle(1, 1, SHA256_IV, "TC09: resume");
        $display("PASS TC09: Reset, hold, resume");

        // TC10: Random stress test with independent expected-state model
        for (int i = 0; i < 300; i++) begin
            for (int j = 0; j < 8; j++)
                random_data[255 - j*32 -: 32] = $urandom;

            check_cycle(
                ($urandom_range(0, 19) != 0), // ~5% resets
                ($urandom_range(0, 1) == 1),  // write or hold
                random_data,
                "TC10: random stress"
            );
        end
        $display("PASS TC10: 300 random cycles");

        $display("=======================================");
        $display("ALL WORK REGISTERS TESTS PASSED!");
        $display("Total checked cycles = %0d", check_count);
        $display("=======================================");
        $finish;
    end

endmodule

