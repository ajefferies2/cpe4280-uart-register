`timescale 1ns/1ps
// Clean Part 3 application. All state changes use the board clock.
module uart_app (
    input  logic       clk, rst,
    input  logic [7:0] rx_data,
    input  logic       rx_valid, rx_error,
    output logic [7:0] register_value,
    output logic       admin,
    output logic       reply_valid,
    output logic [2:0] reply_kind,
    output logic [7:0] reply_value
);
    localparam logic [2:0] PIN_REPLY=0, OK_REPLY=1, ERR_REPLY=2,
                           LOCK_REPLY=3, VALUE_REPLY=4;
    typedef enum logic [1:0] {GUEST, PIN_ENTRY, ADMIN} state_t;
    state_t state;
    logic [2:0] pin_count;
    logic pin_bad, previous_cr;
    wire newline = (rx_data == 8'h0d || rx_data == 8'h0a);
    wire paired_lf = previous_cr && rx_data == 8'h0a;

    function automatic logic [7:0] expected_digit(input logic [2:0] index);
        case (index)
            0: expected_digit = "4";
            1: expected_digit = "2";
            2: expected_digit = "8";
            3: expected_digit = "0";
            default: expected_digit = 0;
        endcase
    endfunction

    assign admin = (state == ADMIN);

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= GUEST;
            register_value <= 0;
            pin_count <= 0;
            pin_bad <= 0;
            previous_cr <= 0;
            reply_valid <= 0;
            reply_kind <= PIN_REPLY;
            reply_value <= 0;
        end else begin
            reply_valid <= 0;
            // A corrupt UART frame cannot contribute to an authentication attempt.
            if (rx_error) begin
                if (state == PIN_ENTRY) state <= GUEST;
                pin_count <= 0;
                pin_bad <= 0;
                previous_cr <= 0;
            end else if (rx_valid) begin
                previous_cr <= (rx_data == 8'h0d);
                reply_value <= register_value;
                // Logout has priority in every state and never writes the register.
                if (rx_data == "*") begin
                    state <= GUEST;
                    pin_count <= 0;
                    pin_bad <= 0;
                    reply_valid <= 1;
                    reply_kind <= LOCK_REPLY;
                end else if (!paired_lf) begin
                    case (state)
                        GUEST: begin
                            if (newline) begin
                                state <= PIN_ENTRY;
                                pin_count <= 0;
                                pin_bad <= 0;
                                reply_valid <= 1;
                                reply_kind <= PIN_REPLY;
                            end else if (rx_data == "?") begin
                                reply_valid <= 1;
                                reply_kind <= VALUE_REPLY;
                            end
                        end
                        PIN_ENTRY: begin
                            if (newline) begin
                                // Exact whole-entry comparison, not a suffix match.
                                if (pin_count == 4 && !pin_bad) begin
                                    state <= ADMIN;
                                    reply_kind <= OK_REPLY;
                                end else begin
                                    reply_kind <= ERR_REPLY;
                                end
                                reply_valid <= 1;
                                pin_count <= 0;
                                pin_bad <= 0;
                            end else begin
                                if (pin_count >= 4 || rx_data != expected_digit(pin_count))
                                    pin_bad <= 1;
                                // Saturation prevents long inputs from wrapping to 4.
                                if (pin_count < 5) pin_count <= pin_count + 1'b1;
                            end
                        end
                        ADMIN: begin
                            if (!newline) register_value <= rx_data;
                        end
                        default: begin
                            state <= GUEST;
                            pin_count <= 0;
                            pin_bad <= 0;
                        end
                    endcase
                end
            end
        end
    end
endmodule
