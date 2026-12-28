`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/09/2026 02:50:41 PM
// Design Name: 
// Module Name: tb_Round_Counter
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


module tb_Round_Counter;
    logic clk;
    logic rst_n;
    logic round_clr;
    logic round_en;
    logic [5:0] t;
    
    // Reference model
    logic [5:0] expected_t;

    int test_count = 0;
    bit initialized = 0;
    int random_value;

    // DUT
    Round_Counter dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .round_clr (round_clr),
        .round_en  (round_en),
        .t         (t)
    );

    // Clock: period = 10 ns
    initial clk = 0;
    always #5 clk = ~clk;

    // Task: drive inputs and check output
    task automatic check_cycle(
        input logic rst_i,
        input logic clr_i,
        input logic en_i,
        input string test_name
    );
        // Change controls at falling edge
        @(negedge clk);
        rst_n     = rst_i;
        round_clr = clr_i;
        round_en  = en_i;

        // Synchronous counter must not change
        // immediately when controls change
        #1;
        if (initialized && t !== expected_t) begin
            $fatal(1,
                "FAIL before clock: %s | t=%0d expected=%0d",
                test_name, t, expected_t);
        end

        // Calculate expected output at rising edge
        @(posedge clk);

        if (!rst_i)
            expected_t = 6'd0;
        else if (clr_i)
            expected_t = 6'd0;
        else if (en_i)
            expected_t = expected_t + 6'd1;

        // Wait for nonblocking assignments
        #1;

        test_count++;

        if (t !== expected_t) begin
            $fatal(1,
                "FAIL: %s | t=%0d expected=%0d",
                test_name, t, expected_t);
        end
    endtask

    initial begin
        rst_n     = 1;
        round_clr = 0;
        round_en  = 0;
        expected_t = 0;

        // TC01: Initial reset
        check_cycle(0, 0, 0, "Initial reset");
        initialized = 1;
        $display("PASS TC01: Reset");

        // TC02: Hold at zero
        repeat (3)
            check_cycle(1, 0, 0, "Hold");
        $display("PASS TC02: Hold");

        // TC03: Count
        repeat (5)
            check_cycle(1, 0, 1, "Counting");
        $display("PASS TC03: Count to 5");

        // TC04: Pause counter
        repeat (3)
            check_cycle(1, 0, 0, "Pause");
        $display("PASS TC04: Pause at t=5");

        // TC05: Resume counter
        repeat (2)
            check_cycle(1, 0, 1, "Resume");
        $display("PASS TC05: Resume to t=7");

        // TC06: Clear while disabled
        check_cycle(1, 1, 0, "Clear without enable");
        $display("PASS TC06: Clear without enable");

        // TC07: Clear has priority over enable
        repeat (3)
            check_cycle(1, 0, 1, "Count before clear");

        check_cycle(1, 1, 1, "Clear priority");
        $display("PASS TC07: Clear priority");

        // TC08: Reset during counting
        repeat (4)
            check_cycle(1, 0, 1, "Count before reset");

        check_cycle(0, 1, 1, "Reset priority");
        $display("PASS TC08: Reset priority");

        // TC09: Count from 0 to 63
        for (int i = 1; i <= 63; i++) begin
            check_cycle(1, 0, 1, "Full counting");
        end
        $display("PASS TC09: Count 0 to 63");

        // TC10: Hold at 63
        repeat (3)
            check_cycle(1, 0, 0, "Hold at 63");
        $display("PASS TC10: Hold at 63");

        // TC11: Overflow 63 -> 0
        check_cycle(1, 0, 1, "Overflow");
        $display("PASS TC11: Overflow 63 to 0");

        // TC12: Synchronous control behavior
        // Already checked before each rising edge
        check_cycle(1, 0, 1, "Synchronous update");
        check_cycle(0, 0, 0, "Synchronous reset");
        $display("PASS TC12: Synchronous behavior");

        // TC13: Multiple full counting cycles
        repeat (3) begin
            repeat (64)
                check_cycle(1, 0, 1, "Continuous counting");
        end
        $display("PASS TC13: Multiple counting cycles");

        // TC14: Random stress testing
        for (int i = 0; i < 200; i++) begin
            random_value = $urandom_range(0, 99);

            check_cycle(
                random_value >= 5,
                (random_value >= 5) &&
                (random_value < 15),
                (random_value % 2 == 0),
                "Random stress"
            );
        end
        $display("PASS TC14: Random stress test");

        $display("==============================");
        $display("ALL TESTS PASSED!");
        $display("Total checked cycles = %0d", test_count);
        $display("==============================");

        $finish;
    end
    
endmodule
