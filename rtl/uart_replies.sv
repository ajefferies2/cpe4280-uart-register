`timescale 1ns/1ps
// Fixed-message transmitter: one active response and one pending response.
// Response congestion cannot backpressure the receive/authentication path.
module uart_replies (
    input logic clk, rst,
    input logic request_valid,
    input logic [2:0] request_kind,
    input logic [7:0] request_value,
    output logic [7:0] tx_data,
    output logic tx_valid,
    input logic tx_ready,
    output logic overflow
);
    logic active, pending, active_next, pending_next;
    logic [2:0] kind, pending_kind, kind_next, pending_kind_next;
    logic [7:0] value, pending_value, value_next, pending_value_next;
    logic [2:0] position, position_next;
    logic overflow_next;

    function automatic logic [2:0] length(input logic [2:0] k);
        case (k)
            0, 2, 5: length = 5; // "PIN: ", "ERR\r\n", or "KEY: "
            3:    length = 6; // "LOCK\r\n"
            default: length = 4; // "OK\r\n" or "XX\r\n"
        endcase
    endfunction

    function automatic logic [7:0] hex_digit(input logic [3:0] nibble);
        hex_digit = nibble < 10 ? 8'h30 + {4'b0,nibble}
                               : 8'h41 + {4'b0,nibble} - 8'd10;
    endfunction

    function automatic logic [7:0] character(
        input logic [2:0] k, p, input logic [7:0] v
    );
        character = 8'h0a;
        case (k)
            0: case (p)
                0: character="P"; 1: character="I"; 2: character="N";
                3: character=":"; default: character=" ";
            endcase
            1: case (p)
                0: character="O"; 1: character="K"; 2: character=8'h0d;
                default: character=8'h0a;
            endcase
            2: case (p)
                0: character="E"; 1,2: character="R"; 3: character=8'h0d;
                default: character=8'h0a;
            endcase
            3: case (p)
                0: character="L"; 1: character="O"; 2: character="C";
                3: character="K"; 4: character=8'h0d; default: character=8'h0a;
            endcase
            5: case (p)
                0: character="K"; 1: character="E"; 2: character="Y";
                3: character=":"; default: character=" ";
            endcase
            default: case (p)
                0: character=hex_digit(v[7:4]); 1: character=hex_digit(v[3:0]);
                2: character=8'h0d; default: character=8'h0a;
            endcase
        endcase
    endfunction

    assign tx_valid = active;
    assign tx_data = character(kind, position, value);

    always_comb begin
        active_next=active; pending_next=pending;
        kind_next=kind; pending_kind_next=pending_kind;
        value_next=value; pending_value_next=pending_value;
        position_next=position;
        overflow_next=0;
        // Retire first, so a same-cycle request can use the newly freed slot.
        if (active && tx_ready) begin
            if (position == length(kind)-1'b1) begin
                active_next=pending;
                kind_next=pending_kind;
                value_next=pending_value;
                pending_next=0;
                position_next=0;
            end else position_next=position+1'b1;
        end
        if (request_valid) begin
            if (!active_next) begin
                active_next=1;
                kind_next=request_kind;
                value_next=request_value;
                position_next=0;
            end else if (!pending_next) begin
                pending_next=1;
                pending_kind_next=request_kind;
                pending_value_next=request_value;
            end else overflow_next=1;
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            active<=0; pending<=0; kind<=0; pending_kind<=0;
            value<=0; pending_value<=0; position<=0; overflow<=0;
        end else begin
            active<=active_next; pending<=pending_next;
            kind<=kind_next; pending_kind<=pending_kind_next;
            value<=value_next; pending_value<=pending_value_next;
            position<=position_next; overflow<=overflow_next;
        end
    end
endmodule
