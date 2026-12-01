`timescale 1ns/1ps

// Original 8N1 receiver. All timing uses clock enables on clk, not a baud clock.
module uart_rx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input  logic       clk,
    input  logic       rst,
    input  logic       rx,
    output logic [7:0] data,
    output logic       valid,
    output logic       frame_error
);
    localparam integer TIMER_W = $clog2(CLKS_PER_BIT);
    typedef enum logic [2:0] {IDLE, START, DATA_BITS, STOP, RECOVER} state_t;
    state_t state;
    logic [TIMER_W-1:0] timer;
    logic [2:0] bit_index;
    logic [7:0] sample_data;

    // Only this first stage touches the asynchronous board input.
    (* ASYNC_REG = "TRUE" *) logic rx_meta;
    (* ASYNC_REG = "TRUE" *) logic rx_sync;
    always_ff @(posedge clk) begin
        if (rst) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            timer <= '0;
            bit_index <= '0;
            sample_data <= '0;
            data <= '0;
            valid <= 1'b0;
            frame_error <= 1'b0;
        end else begin
            valid <= 1'b0;
            frame_error <= 1'b0;
            case (state)
                IDLE: if (!rx_sync) begin
                    timer <= TIMER_W'(CLKS_PER_BIT / 2 - 1);
                    state <= START;
                end
                START: if (timer != 0) timer <= timer - 1'b1;
                else if (rx_sync) state <= IDLE; // Reject a short low glitch.
                else begin
                    timer <= TIMER_W'(CLKS_PER_BIT - 1);
                    bit_index <= '0;
                    state <= DATA_BITS;
                end
                DATA_BITS: if (timer != 0) timer <= timer - 1'b1;
                else begin
                    // The UART sends the least significant bit first.
                    sample_data[bit_index] <= rx_sync;
                    timer <= TIMER_W'(CLKS_PER_BIT - 1);
                    if (bit_index == 3'd7) state <= STOP;
                    else bit_index <= bit_index + 1'b1;
                end
                STOP: if (timer != 0) timer <= timer - 1'b1;
                else if (rx_sync) begin
                    data <= sample_data;
                    valid <= 1'b1;
                    state <= IDLE;
                end else begin
                    frame_error <= 1'b1;
                    state <= RECOVER;
                end
                // A sustained break produces one error, never repeated bytes.
                RECOVER: if (rx_sync) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    // synthesis translate_off
    initial if (CLKS_PER_BIT < 4) $fatal(1, "CLKS_PER_BIT must be at least 4");
    // synthesis translate_on
endmodule
