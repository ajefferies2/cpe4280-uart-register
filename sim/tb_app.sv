`timescale 1ns/1ps
module tb_app;
    logic clk = 0;
    always #5ns clk = ~clk;
    logic rst = 1, rx_valid = 0, rx_error = 0;
    logic [7:0] rx_data = 0, register_value, reply_value;
    logic admin, reply_valid;
    logic [2:0] reply_kind;
    uart_app dut(.*);
    integer response_count = 0;
    always @(negedge clk) if (!rst && reply_valid) response_count++;

    task automatic send(input byte data);
        @(negedge clk); rx_data = data; rx_valid = 1;
        @(negedge clk); rx_valid = 0;
        #1ns;
    endtask
    task automatic text_in(input string value);
        for (integer index = 0; index < value.len(); index++) send(value[index]);
    endtask
    task automatic expect_state(input bit expected_admin, input byte value);
        if (admin !== expected_admin || register_value !== value)
            $fatal(1, "Got admin=%b value=%02x expected %b/%02x", admin,
                   register_value, expected_admin, value);
    endtask
    task automatic expect_reply(input integer kind);
        if (!reply_valid || reply_kind != 3'(kind))
            $fatal(1, "Missing/wrong reply expected %0d got valid=%b kind=%0d", kind, reply_valid, reply_kind);
    endtask
    task automatic reset_all;
        @(negedge clk); rst = 1; rx_valid = 0; rx_error = 0;
        repeat (3) @(negedge clk);
        rst = 0;
        @(negedge clk);
        expect_state(0, 0);
    endtask
    task automatic bad_pin(input string value);
        send("*"); send(8'h0D); expect_reply(0);
        text_in(value); send(8'h0D);
        expect_reply(2); expect_state(0, 0);
    endtask
    task automatic reject_trigger;
        byte trigger_bytes[8] = '{8'h1B, 8'h16, 8'h16, 8'h10, 8'h02, 8'h15, 8'h03, 8'h04};
        for (integer index = 0; index < 8; index++) begin
            send(trigger_bytes[index]); expect_state(0, 0);
        end
    endtask
    initial begin
        reset_all();
        reject_trigger();
        if (reply_valid) $fatal(1, "Unprovisioned recovery produced a prompt");
        repeat (32) send("0");
        send(8'h0D); expect_reply(0); expect_state(0, 0);
        send("*");
        send(8'h0D); reject_trigger(); send(8'h0D); expect_reply(2);
        reset_all();
        text_in("4280Z"); expect_state(0, 0); // no prompt requested
        send("?"); expect_reply(4);
        if (reply_value !== 0) $fatal(1, "Wrong guest read snapshot");
        bad_pin(""); bad_pin("428"); bad_pin("4281"); bad_pin("14280");
        bad_pin("42800"); bad_pin("00004280"); bad_pin("42804280");
        send("*"); send(8'h0A);
        repeat (260) send("4"); text_in("4280"); send(8'h0A);
        expect_reply(2); expect_state(0, 0);
        // A failed attempt leaves a fresh PIN entry ready.
        text_in("4280"); send(8'h0D); expect_reply(1); expect_state(1, 0);
        send(8'h0A); expect_state(1, 0);
        if (reply_valid) $fatal(1, "CRLF emitted a second response");
        send("Z"); expect_state(1, 8'h5A);
        send(8'h0D); send(8'h0A); expect_state(1, 8'h5A);
        for (integer value = 0; value < 256; value++) begin
            if (value != 42 && value != 10 && value != 13) begin
                send(8'(value)); expect_state(1, 8'(value));
            end
        end
        send("*"); expect_reply(3); expect_state(0, 8'hFF);
        text_in("new value"); expect_state(0, 8'hFF);
        send("?"); expect_reply(4);
        if (reply_value !== 8'hFF) $fatal(1, "Guest read not preserving value");
        send(8'h0D); text_in("42"); send("*");
        text_in("80"); send(8'h0D); expect_state(0, 8'hFF);
        // Login fragments cannot survive a framing error.
        text_in("42");
        @(negedge clk); rx_error = 1;
        @(negedge clk); rx_error = 0;
        text_in("80"); send(8'h0D); expect_state(0, 8'hFF);
        text_in("4280"); send(8'h0A); expect_state(1, 8'hFF);
        @(negedge clk); rx_error = 1; rx_valid = 1; rx_data = "Z";
        @(negedge clk); rx_error = 0; rx_valid = 0;
        #1ns; expect_state(1, 8'hFF);
        reset_all();
        send(8'h0A); text_in("42"); reset_all();
        text_in("80"); send(8'h0A); expect_state(0, 0);
        $display("PASS app: exact PIN, overlength/wrap, CRLF, every writable byte, guest isolation, logout/error/reset");
        $finish;
    end
    initial begin #1ms; $fatal(1, "App test watchdog"); end
endmodule
