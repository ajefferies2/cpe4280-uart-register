`timescale 1ns/1ps
module tb_integration;
    localparam integer CPB = 100;
    localparam time BIT_TIME = CPB*10ns;
    logic clk = 0;
    always #5ns clk = ~clk;
    logic rst = 1, rx = 1, tx;
    logic [7:0] rx_data, register_value, reply_value, tx_data;
    logic rx_valid, rx_error, admin, reply_valid, tx_valid, tx_ready, overflow, busy;
    logic [2:0] reply_kind;
    uart_rx #(.CLKS_PER_BIT(CPB)) receiver(.clk, .rst, .rx, .data(rx_data),
        .valid(rx_valid), .frame_error(rx_error));
    uart_app app(.clk, .rst, .rx_data, .rx_valid, .rx_error, .register_value,
        .admin, .reply_valid, .reply_kind, .reply_value);
    uart_replies replies(.clk, .rst, .request_valid(reply_valid),
        .request_kind(reply_kind), .request_value(reply_value),
        .tx_data, .tx_valid, .tx_ready, .overflow);
    uart_tx #(.CLKS_PER_BIT(CPB)) transmitter(.clk, .rst, .data(tx_data),
        .valid(tx_valid), .ready(tx_ready), .tx, .busy);
    string output_text = "";
    integer overflows = 0;
    always @(posedge clk) if (!rst && overflow) overflows++;
    // Independent host decoder, not the implementation's own RX module.
    initial forever begin : host_receiver
        byte value;
        @(negedge tx);
        #(BIT_TIME/2);
        if (!rst) begin
            if (tx !== 0) $fatal(1, "Host saw invalid start");
            for (integer index = 0; index < 8; index++) begin
                #(BIT_TIME); value[index] = tx;
            end
            #(BIT_TIME);
            if (tx !== 1) $fatal(1, "Host saw invalid stop");
            output_text = {output_text, value};
            #(BIT_TIME/2);
        end
    end
    task automatic send(input byte value, input bit stop_ok = 1);
        rx = 0; #(BIT_TIME);
        for (integer index = 0; index < 8; index++) begin
            rx = value[index]; #(BIT_TIME);
        end
        rx = stop_ok; #(BIT_TIME);
    endtask
    task automatic text_in(input string value);
        for (integer index = 0; index < value.len(); index++) send(value[index]);
    endtask
    task automatic expect_text(input string expected);
        integer timeout_count = 0;
        while (output_text.len() < expected.len() && timeout_count < 200) begin
            #(BIT_TIME); timeout_count++;
        end
        #(BIT_TIME*15);
        if (output_text != expected)
            $fatal(1, "Host response '%s', expected '%s'", output_text, expected);
        output_text = "";
    endtask
    task automatic expect_state(input bit mode, input byte value);
        if (admin !== mode || register_value !== value)
            $fatal(1, "Integration mode/register mismatch: %b/%02x expected %b/%02x",
                   admin, register_value, mode, value);
    endtask
    initial begin
        repeat (5) @(negedge clk); rst = 0;
        #3ns; // host asynchronous to board clock
        text_in("4280Z"); expect_state(0, 0);
        text_in("\r\n"); expect_text("PIN: ");
        text_in("14280\r\n"); expect_text("ERR\r\n"); expect_state(0, 0);
        text_in("4280\r\nZ"); expect_text("OK\r\n"); expect_state(1, 8'h5A);
        send("*"); expect_text("LOCK\r\n"); expect_state(0, 8'h5A);
        text_in("no write"); expect_state(0, 8'h5A);
        send("?"); expect_text("5A\r\n");
        send(8'h0A); expect_text("PIN: "); text_in("42");
        send(8'h80, 0); rx = 1; #(BIT_TIME*2);
        text_in("80\r"); expect_text("PIN: "); expect_state(0, 8'h5A);
        text_in("4280\n"); expect_text("OK\r\n");
        send("?"); expect_state(1, 8'h3F); // question mark is normal admin data
        send("*"); expect_text("LOCK\r\n");

        // Flood replies while continuing to consume RX. Overflow must never grant admin.
        repeat (20) send("?"); expect_state(0, 8'h3F);
        #(BIT_TIME*200); output_text = "";
        if (overflows == 0) $fatal(1, "Reply flood did not exercise overflow");
        text_in("\r4280\r\nZ");
        expect_text("PIN: OK\r\n"); expect_state(1, 8'h5A);
        $display("PASS integration: actual serial login/write/read/lock, malformed frame, CRLF, response flooding");
        $finish;
    end
    initial begin #10ms; $fatal(1, "Integration test watchdog"); end
endmodule
