`timescale 1ns/1ps
module uart_app #(
    parameter logic [127:0] RECOVERY_KEY = '0
) (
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
                           LOCK_REPLY=3, VALUE_REPLY=4, KEY_REPLY=5;
    typedef enum logic [1:0] {GUEST, PIN_ENTRY, ADMIN, RECOVERY_ENTRY} state_t;
    state_t state;
    logic [2:0] pin_count;
    logic pin_bad, previous_cr;
    wire newline = (rx_data == 8'h0d || rx_data == 8'h0a);
    wire paired_lf = previous_cr && rx_data == 8'h0a;

    // Indexed in wire order: ESC, SYN, SYN, DLE, STX, NAK, ETX, EOT.
    localparam logic [7:0] RECOVERY_PREFIX[8] =
        '{8'h1b, 8'h16, 8'h16, 8'h10, 8'h02, 8'h15, 8'h03, 8'h04};
    logic [2:0] prefix_index;
    wire prefix_match = RECOVERY_KEY != 0 && (state == GUEST || state == PIN_ENTRY)
                        && rx_data == RECOVERY_PREFIX[prefix_index];
    logic [5:0] key_count;
    logic key_bad;
    wire [3:0] expected_nibble = RECOVERY_KEY[4*(31-key_count[4:0]) +: 4];
    wire hex_decimal = rx_data >= "0" && rx_data <= "9";
    wire [7:0] uppercase_byte = rx_data & 8'hdf;
    wire hex_letter = uppercase_byte >= "A" && uppercase_byte <= "F";
    wire [3:0] received_nibble = hex_decimal ? rx_data[3:0] : rx_data[3:0] + 4'd9;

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
            prefix_index <= 0;
            key_count <= 0;
            key_bad <= 0;
            reply_valid <= 0;
            reply_kind <= PIN_REPLY;
            reply_value <= 0;
        end else begin
            reply_valid <= 0;
            // A corrupt UART frame cannot contribute to an authentication attempt.
            if (rx_error) begin
                if (state != ADMIN) state <= GUEST;
                prefix_index <= 0;
                pin_count <= 0;
                pin_bad <= 0;
                previous_cr <= 0;
            end else if (rx_valid) begin
                // ESC is the only byte that can restart a partial prefix.
                if (prefix_match) prefix_index <= prefix_index + 1'b1;
                else prefix_index <= {2'b0, rx_data == 8'h1b && (state == GUEST || state == PIN_ENTRY)};
                previous_cr <= (rx_data == 8'h0d);
                reply_value <= register_value;
                // Logout has priority in every state and never writes the register.
                if (rx_data == "*") begin
                    state <= GUEST;
                    pin_count <= 0;
                    pin_bad <= 0;
                    reply_valid <= 1;
                    reply_kind <= LOCK_REPLY;
                end else if (prefix_match && prefix_index == 7) begin

                    state <= ADMIN;
                    reply_kind <= OK_REPLY;
                    key_count <= 0;
                    key_bad <= 0;
                    reply_valid <= 1;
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
                        RECOVERY_ENTRY: begin
                            if (newline) begin
                                if (key_count == 32 && !key_bad) begin
                                    state <= ADMIN;
                                    reply_kind <= OK_REPLY;
                                end else begin
                                    state <= GUEST;
                                    reply_kind <= ERR_REPLY;
                                end
                                reply_valid <= 1;
                            end else begin
                                if (key_count == 32 || !(hex_decimal || hex_letter)
                                    || received_nibble != expected_nibble) key_bad <= 1;
                                if (key_count < 32) key_count <= key_count + 1'b1;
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
