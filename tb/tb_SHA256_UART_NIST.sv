`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/22/2026 08:11:13 PM
// Design Name: 
// Module Name: tb_SHA256_UART_NIST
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


module tb_SHA256_UART_NIST;
    parameter VECTOR_DIR = "tb/vectors";
    parameter integer RUN_LONG = 0;
    parameter integer CLK_HZ = 170_000_000;
    parameter integer BAUD = 115_200;
    
    localparam realtime CLK_HALF_PERIOD_NS = 500_000_000.0 / CLK_HZ;
    localparam integer PC_BIT_NS = (1_000_000_000 + BAUD/2) / BAUD;
    localparam integer MAX_BYTES = 8192; 

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic pc_tx = 1'b1;
    wire pc_rx;
    logic [7:0] message [0:MAX_BYTES-1];

    integer total_pass = 0;
    bit transaction_active = 1'b0;
    time transaction_deadline;
    integer current_case_number = 0;

    always #(CLK_HALF_PERIOD_NS) clk = ~clk;

    SHA256_UART #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) dut (
        .clk(clk), .rst_n(rst_n), .uart_rx(pc_tx), .uart_tx(pc_rx)
    );

    
    function automatic logic [3:0] hex_digit(input byte character);
        if (character >= "0" && character <= "9")
            hex_digit = 4'(character - "0");
        else if (character >= "a" && character <= "f")
            hex_digit = 4'(int'(character) - 97 + 10);
        else if (character >= "A" && character <= "F")
            hex_digit = 4'(int'(character) - 65 + 10);
        else begin
            $fatal(1, "Invalid hexadecimal character 0x%02h", character);
            hex_digit = 4'd0;
        end
    endfunction

    task automatic send_byte(input logic [7:0] data);
        pc_tx = 1'b0;
        #PC_BIT_NS;
        for (int i = 0; i < 8; i++) begin
            pc_tx = data[i];
            #PC_BIT_NS;
        end
        pc_tx = 1'b1;
        #PC_BIT_NS;
    endtask

    task automatic receive_byte(output logic [7:0] data);
        @(negedge pc_rx);
        #(PC_BIT_NS + PC_BIT_NS / 2);
        for (int i = 0; i < 8; i++) begin
            data[i] = pc_rx;
            #PC_BIT_NS;
        end
        if (pc_rx !== 1'b1)
            $fatal(1, "Case %0d: missing UART stop bit", current_case_number);
    endtask

    
    task automatic check_message(
        input logic [31:0] length,
        input logic [255:0] expected
    );
        logic [7:0] rx_byte;
        logic [255:0] response;

        response = 256'd0;
        
        
        transaction_deadline = $time +
            (64'd36 + {32'd0, length}) * 64'd10 * PC_BIT_NS + 64'd5_000_000;
        transaction_active = 1'b1;

        fork
            begin
                send_byte(length[31:24]);
                send_byte(length[23:16]);
                send_byte(length[15:8]);
                send_byte(length[7:0]);
                for (int i = 0; i < length; i++)
                    send_byte(message[i]);
            end
            begin
                for (int i = 0; i < 32; i++) begin
                    receive_byte(rx_byte);
                    response[255 - 8*i -: 8] = rx_byte;
                end
       
                #PC_BIT_NS;
            end
        join

        transaction_active = 1'b0;
        if (response !== expected) begin
            $display("Expected: %064h", expected);
            $display("Received: %064h", response);
            $fatal(1, "FAIL case=%0d: %0d bytes", current_case_number, length);
        end
        total_pass++;
        $display("PASS case=%0d bytes=%0d digest=%064h", current_case_number, length, response);
    endtask


    function automatic bit is_space(input integer character);
        is_space = (character == 32 || character == 9 ||
                    character == 10 || character == 13);
    endfunction

    function automatic bit is_hex(input integer character);
        is_hex = ((character >= 48 && character <= 57) ||
                  (character >= 65 && character <= 70) ||
                  (character >= 97 && character <= 102));
    endfunction

    task next_nonspace(input integer fd, output integer character);
        character = $fgetc(fd);
        while (is_space(character))
            character = $fgetc(fd);
    endtask

    task finish_line(input integer fd, input integer first_character);
        integer character;
        character = first_character;
        while (character != -1 && character != 10) begin
            if (!is_space(character))
                $fatal(1, "Unexpected extra data at the end of an RSP field.");
            character = $fgetc(fd);
        end
    endtask

    task read_field(input integer fd, output reg [31:0] field);
        integer character;
        integer count;
        field = 32'd0;
        next_nonspace(fd, character);

        while (character == 35 || character == 91) begin
            while (character != -1 && character != 10)
                character = $fgetc(fd);
            next_nonspace(fd, character);
        end

        if (character != -1) begin
            count = 0;
            while (character != -1 && !is_space(character)) begin
                count = count + 1;
                if (count > 3)
                    $fatal(1, "Unexpected field name in RSP file.");
                field = {field[23:0], 8'(character)};
                character = $fgetc(fd);
            end
        end
    endtask

    task expect_equal(input integer fd);
        integer character;
        next_nonspace(fd, character);
        if (character != 61)  
            $fatal(1, "Expected '=' after RSP field name.");
    endtask

    task read_length(input integer fd, output integer bit_length);
        integer character;
        integer digit_count;
        bit_length = 0;
        digit_count = 0;
        next_nonspace(fd, character);
        while (character >= 48 && character <= 57) begin
            bit_length = bit_length * 10 + character - 48;
            digit_count = digit_count + 1;
            if (bit_length > MAX_BYTES * 8)
                $fatal(1, "NIST message exceeds testbench MAX_BYTES.");
            character = $fgetc(fd);
        end
        if (digit_count == 0 || (character != -1 && !is_space(character)) ||
            bit_length % 8 != 0)
            $fatal(1, "Invalid byte-oriented Len in RSP file.");
        // If the delimiter was CR or a space, consume the rest of this line.
        if (character != -1 && character != 10)
            finish_line(fd, character);
    endtask

    task read_hex_byte(
        input integer fd, input integer high_character, output logic [7:0] value
    );
        integer low_character;
        low_character = $fgetc(fd);
        if (!is_hex(high_character) || !is_hex(low_character))
            $fatal(1, "Invalid or truncated Msg/MD hexadecimal data.");
        value = {hex_digit(8'(high_character)), hex_digit(8'(low_character))};
    endtask

    task run_rsp(input string filename, input integer expected_count);
        integer fd;
        integer character;
        integer bit_length;
        integer byte_length;
        integer file_cases;
        integer i;
        integer phase;
        reg [31:0] field;
        logic [7:0] value;
        logic [255:0] expected;

        $display("Opening file: %s", filename);
        fd = $fopen(filename, "r");
        if (fd == 0) begin
            $fatal(1, "Cannot open %s. Check VECTOR_DIR.", filename);
        end
        $display("Opened successfully. Reading Len / Msg / MD.");

        file_cases = 0;
        phase = 0; 
        read_field(fd, field);
        while (field != 32'd0) begin
            expect_equal(fd);
            case (field)
                "Len": begin
                    if (phase != 0)
                        $fatal(1, "Incomplete vector before Len.");
                    read_length(fd, bit_length);
                    byte_length = bit_length / 8;
                    phase = 1;
                end
                "Msg": begin
                    if (phase != 1)
                        $fatal(1, "Unexpected Msg field.");
                    // Consume horizontal whitespace before the hex bytes.
                    character = $fgetc(fd);
                    while (character == 32 || character == 9)
                        character = $fgetc(fd);
                    if (!is_hex(character))
                        $fatal(1, "Missing Msg hexadecimal data.");

                    if (byte_length == 0) begin
                        // NIST's Msg = 00 placeholder represents ZERO bytes.
                        read_hex_byte(fd, character, value);
                        character = $fgetc(fd);
                        if (value != 8'h00)
                            $fatal(1, "Invalid empty-message placeholder.");
                    end else begin
                        for (i = 0; i < byte_length; i = i + 1) begin
                            read_hex_byte(fd, character, message[i]);
                            character = $fgetc(fd);
                        end
                    end
                    finish_line(fd, character);
                    phase = 2;
                end
                "MD": begin
                    if (phase != 2)
                        $fatal(1, "MD without complete Len/Msg.");
                    character = $fgetc(fd);
                    while (character == 32 || character == 9)
                        character = $fgetc(fd);
                    if (!is_hex(character))
                        $fatal(1, "Missing MD hexadecimal data.");

                    expected = 256'd0;
                    for (i = 0; i < 32; i = i + 1) begin
                        read_hex_byte(fd, character, value);
                        character = $fgetc(fd);
                        expected = {expected[247:0], value};
                    end
                    finish_line(fd, character);
                    file_cases = file_cases + 1;
                    current_case_number = file_cases;
                    check_message(32'(byte_length), expected);
                    phase = 0;
                end
                default: $fatal(1, "Expected Len, Msg or MD in RSP file.");
            endcase
            read_field(fd, field);
        end

        $fclose(fd);
        if (phase != 0 || file_cases != expected_count)
            $fatal(1, "%s: expected %0d complete vectors, got %0d",
                   filename, expected_count, file_cases);
        $display("FILE PASS %s cases=%0d", filename, file_cases);
    endtask

    initial begin
        if (CLK_HZ <= 0 || BAUD <= 0)
            $fatal(1, "CLK_HZ and BAUD must be positive.");
        if (CLK_HZ / BAUD < 8)
            $fatal(1, "UART requires at least 8 clock cycles per bit in this testbench.");
        $display("TB clock=%0d Hz, period=%0.3f ns, UART=%0d baud",
                 CLK_HZ, 2.0 * CLK_HALF_PERIOD_NS, BAUD);
        $display("RUN_LONG=%0d (ShortMsg always runs; LongMsg runs when enabled)", RUN_LONG);
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        run_rsp({VECTOR_DIR, "/SHA256ShortMsg.rsp"}, 65);
        if (RUN_LONG != 0)
            run_rsp({VECTOR_DIR, "/SHA256LongMsg.rsp"}, 64);

        $display("ALL SELECTED NIST VECTORS PASSED: %0d", total_pass);
        $finish;
    end

    initial forever begin
        #1_000_000;
        if (transaction_active && $time > transaction_deadline)
            $fatal(1, "UART timeout in case %0d", current_case_number);
    end
endmodule


