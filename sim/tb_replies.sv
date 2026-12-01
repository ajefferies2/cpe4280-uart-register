`timescale 1ns/1ps
module tb_replies;
    logic clk = 0;
    always #5ns clk = ~clk;
    logic rst = 1, request_valid = 0, tx_valid, tx_ready = 0, overflow;
    logic [2:0] request_kind = 0;
    logic [7:0] request_value = 0, tx_data;
    uart_replies dut(.*);
    string output_text = "";
    integer overflows = 0;
    logic stalled = 0;
    logic [7:0] stalled_data;
    always @(posedge clk) begin
        if (!rst) begin
            if (tx_valid && tx_ready) output_text = {output_text, tx_data};
            if (overflow) overflows++;
            if (stalled && (!tx_valid || tx_data !== stalled_data))
                $fatal(1, "TX payload changed under backpressure");
        end
        stalled = !rst && tx_valid && !tx_ready;
        stalled_data = tx_data;
    end
    task automatic request(input integer kind, input byte value = 0);
        @(negedge clk); request_valid = 1; request_kind = 3'(kind); request_value = value;
        @(negedge clk); request_valid = 0; request_value = ~value;
    endtask
    task automatic reset_all;
        @(negedge clk); rst = 1; request_valid = 0; tx_ready = 0;
        repeat (3) @(negedge clk);
        rst = 0; output_text = ""; overflows = 0;
    endtask
    task automatic expect_text(input string expected);
        integer timeout_count = 0;
        while (output_text.len() < expected.len() && timeout_count < 200) begin
            @(negedge clk); timeout_count++;
        end
        repeat (4) @(negedge clk);
        if (output_text != expected) $fatal(1, "Reply mismatch got '%s' expected '%s'", output_text, expected);
        if (tx_valid) $fatal(1, "Unexpected extra response bytes");
    endtask
    initial begin
        reset_all(); tx_ready = 1;
        request(0); expect_text("PIN: ");
        request(1); expect_text("PIN: OK\r\n");
        request(2); expect_text("PIN: OK\r\nERR\r\n");
        request(3); expect_text("PIN: OK\r\nERR\r\nLOCK\r\n");
        request(4, 8'hAF); expect_text("PIN: OK\r\nERR\r\nLOCK\r\nAF\r\n");
        if (overflows != 0) $fatal(1, "Unexpected overflow with spaced requests");

        reset_all();
        request(0);
        repeat (12) @(negedge clk);
        request(4, 8'h3C); // pending response captures this value now
        request(2);       // third request must be discarded, not replace pending
        repeat (5) @(negedge clk);
        if (overflows != 1) $fatal(1, "Expected one overflow, got %0d", overflows);
        tx_ready = 1;
        expect_text("PIN: 3C\r\n");

        // Retire active, promote pending, and enqueue another request on SAME edge.
        reset_all(); request(1); request(4, 8'hA5);
        tx_ready = 1;
        while (output_text.len() < 3) @(negedge clk);
        request_valid = 1; request_kind = 3; request_value = 0;
        @(negedge clk); request_valid = 0;
        expect_text("OK\r\nA5\r\nLOCK\r\n");
        if (overflows != 0) $fatal(1, "Spurious overflow during simultaneous retire/request");

        // Reset cancels BOTH partially transmitted and pending responses.
        reset_all(); request(0); request(4, 8'h55);
        tx_ready = 1;
        repeat (2) @(negedge clk);
        reset_all(); tx_ready = 1;
        repeat (10) @(negedge clk);
        expect_text(""); request(4, 8'h00); expect_text("00\r\n");
        $display("PASS replies: all messages, snapshots, backpressure, overflow, concurrent retire/enqueue, reset");
        $finish;
    end
    initial begin #1ms; $fatal(1, "Reply test watchdog"); end
endmodule
