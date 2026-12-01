`timescale 1ns/1ps
module tb_uart;
    localparam integer CPB = 868;
    localparam time PERIOD = 10ns;
    logic clk = 0;
    always #(PERIOD/2) clk = ~clk;
    logic rst = 1, rx = 1;
    logic [7:0] rx_data, tx_data = 0;
    logic rx_valid, frame_error, tx_valid = 0, tx_ready, tx, busy;
    uart_rx #(.CLKS_PER_BIT(CPB)) receiver
        (.clk, .rst, .rx, .data(rx_data), .valid(rx_valid), .frame_error);
    uart_tx #(.CLKS_PER_BIT(CPB)) transmitter
        (.clk, .rst, .data(tx_data), .valid(tx_valid), .ready(tx_ready), .tx, .busy);
    byte received[$];
    integer errors = 0;
    logic previous_valid = 0, previous_error = 0;
    always @(negedge clk) begin
        if (!rst) begin
            if (rx_valid) received.push_back(rx_data);
            if (frame_error) errors++;
            if (rx_valid && previous_valid) $fatal(1, "RX valid is not a pulse");
            if (frame_error && previous_error) $fatal(1, "RX error is not a pulse");
            if (rx_valid && frame_error) $fatal(1, "Valid byte accompanied by frame error");
        end
        previous_valid = rx_valid;
        previous_error = frame_error;
    end

    task automatic send_byte(input byte value, input time bit_time = CPB*PERIOD,
                             input bit stop_ok = 1);
        rx = 0; #(bit_time);
        for (integer index = 0; index < 8; index++) begin
            rx = value[index]; #(bit_time);
        end
        rx = stop_ok; #(bit_time);
    endtask

    task automatic expect_byte(input byte expected);
        byte actual;
        repeat (5) @(negedge clk);
        if (received.size() == 0) $fatal(1, "Missing byte %02x", expected);
        actual = received.pop_front();
        if (actual !== expected) $fatal(1, "RX got %02x expected %02x", actual, expected);
    endtask

    task automatic reset_all;
        @(negedge clk); rst = 1; rx = 1; tx_valid = 0;
        repeat (5) @(negedge clk);
        rst = 0;
        repeat (5) @(negedge clk);
        received.delete();
        errors = 0;
    endtask

    // Decode the output with a timing model independent of the DUT receiver.
    task automatic transmit_and_check(input byte value);
        fork
            begin
                @(negedge clk);
                while (!tx_ready) @(negedge clk);
                tx_data = value; tx_valid = 1;
                @(negedge clk); tx_valid = 0;
            end
            begin
                @(negedge tx);
                #(CPB*PERIOD/2);
                if (tx !== 0) $fatal(1, "TX start bit missing");
                for (integer bit_index = 0; bit_index < 8; bit_index++) begin
                    #(CPB*PERIOD);
                    if (tx !== value[bit_index])
                        $fatal(1, "TX byte %02x bit %0d incorrect", value, bit_index);
                end
                #(CPB*PERIOD);
                if (tx !== 1) $fatal(1, "TX stop bit missing");
                // The core cannot accept another byte halfway through its stop bit.
                if (tx_ready) $fatal(1, "TX ready before full stop bit elapsed");
                #(CPB*PERIOD/2);
            end
        join
        repeat (3) @(negedge clk);
        if (!tx_ready || busy || !tx) $fatal(1, "TX did not return to idle");
    endtask

    initial begin : test
        integer count_before, errors_before;
        reset_all();
        // Every possible byte, no extra gap between frames.
        #3ns;
        for (integer value = 0; value < 256; value++) send_byte(8'(value));
        for (integer value = 0; value < 256; value++) expect_byte(8'(value));
        if (received.size() != 0 || errors != 0) $fatal(1, "Unexpected RX events after byte sweep");

        $display("UART nominal RX passed at %t", $time);
        // Independent source is deliberately faster/slower than DUT baud.
        for (integer direction = 0; direction < 2; direction++) begin
            for (integer value = 0; value < 256; value++) begin
                send_byte(8'(value), direction == 0 ? CPB*PERIOD*98/100 : CPB*PERIOD*102/100);
            end
            for (integer value = 0; value < 256; value++) expect_byte(8'(value));
        end
        if (errors != 0) $fatal(1, "Framing errors in +/-2%% bit period sweep");

        $display("UART baud sweep passed at %t", $time);
        // A short low glitch must not create a frame.
        rx = 0; #(CPB*PERIOD/4); rx = 1; #(CPB*PERIOD*11);
        if (received.size() != 0 || errors != 0) $fatal(1, "False start produced an RX event");
        send_byte(8'hA5); expect_byte(8'hA5);

        // Bad stop / sustained break produces an error, never repeated valid zeros.
        count_before = received.size(); errors_before = errors;
        send_byte(8'h00, CPB*PERIOD, 0);
        #(CPB*PERIOD*30);
        if (received.size() != count_before || errors != errors_before + 1)
            $fatal(1, "Break must create one frame error and no bytes");
        rx = 1; #(CPB*PERIOD*2);
        send_byte(8'h5A); expect_byte(8'h5A);

        // Reset aborts partially received and partially transmitted frames.
        rx = 0; #(CPB*PERIOD*3);
        reset_all(); #(CPB*PERIOD*12);
        if (received.size() != 0) $fatal(1, "Partial RX survived reset");
        send_byte(8'h81); expect_byte(8'h81);
        // Reset while the wire remains low must not manufacture a valid zero byte.
        @(negedge clk); rst = 1; rx = 0;
        repeat (5) @(negedge clk);
        rst = 0;
        #(CPB*PERIOD*30);
        if (received.size() != 0 || errors != 1)
            $fatal(1, "Reset during break created bytes or failed to recover");
        rx = 1; #(CPB*PERIOD*2);
        send_byte(8'h96); expect_byte(8'h96);
        $display("UART recovery passed at %t", $time);
        for (integer value = 0; value < 256; value++) transmit_and_check(8'(value));
        @(negedge clk); tx_data = 8'h00; tx_valid = 1;
        @(negedge clk); tx_valid = 0;
        #(CPB*PERIOD*3);
        reset_all();
        if (!tx || !tx_ready || busy) $fatal(1, "TX reset did not restore idle");
        transmit_and_check(8'hC3);
        $display("PASS uart: RX/TX all 256 bytes, adjacent RX frames, +/-2%% timing, glitches, break, reset");
        $finish;
    end
    initial begin #200ms; $fatal(1, "UART test watchdog"); end
endmodule
