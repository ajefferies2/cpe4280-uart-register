`timescale 1ns/1ps

// Original 8N1 transmitter. A byte is accepted only on valid && ready.
module uart_tx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input  logic       clk,
    input  logic       rst,
    input  logic [7:0] data,
    input  logic       valid,
    output logic       ready,
    output logic       tx,
    output logic       busy
);
    localparam integer TIMER_W = $clog2(CLKS_PER_BIT);
    logic [TIMER_W-1:0] timer;
    logic [9:0] frame;
    logic [3:0] bit_index;

    assign ready = !busy && !rst;
    assign tx = busy ? frame[0] : 1'b1;

    always_ff @(posedge clk) begin
        if (rst) begin
            timer <= '0;
            frame <= '1;
            bit_index <= '0;
            busy <= 1'b0;
        end else if (!busy) begin
            if (valid) begin
                // Shifting toward bit zero sends start, data[0:7], then stop.
                frame <= {1'b1, data, 1'b0};
                timer <= TIMER_W'(CLKS_PER_BIT - 1);
                bit_index <= '0;
                busy <= 1'b1;
            end
        end else if (timer != 0) timer <= timer - 1'b1;
        else if (bit_index == 4'd9) begin
            // Remain busy for the entire stop bit, not just its leading edge.
            busy <= 1'b0;
        end else begin
            frame <= {1'b1, frame[9:1]};
            timer <= TIMER_W'(CLKS_PER_BIT - 1);
            bit_index <= bit_index + 1'b1;
        end
    end

    // synthesis translate_off
    initial if (CLKS_PER_BIT < 4) $fatal(1, "CLKS_PER_BIT must be at least 4");
    // synthesis translate_on
endmodule
