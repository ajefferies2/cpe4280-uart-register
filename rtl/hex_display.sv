`timescale 1ns/1ps
// Basys 3 active-low display. Segment bit 0=a ... bit 6=g.
// Hex glyphs adapt the existing lab decoder (using uppercase C); scanning uses
// a clock enable so every register stays in the 100 MHz clock domain.
module hex_display #(
    parameter integer SCAN_CYCLES = 100000
) (
    input logic clk, rst,
    input logic [15:0] value,
    output logic [6:0] seg,
    output logic [3:0] an,
    output logic dp
);
    localparam integer COUNT_WIDTH = $clog2(SCAN_CYCLES) < 1 ? 1 : $clog2(SCAN_CYCLES);
    logic [COUNT_WIDTH-1:0] count;
    logic [1:0] digit;
    logic [3:0] nibble;
    always_ff @(posedge clk) begin
        if (rst) begin count<=0; digit<=0; end
        else if (count == COUNT_WIDTH'(SCAN_CYCLES-1)) begin
            count<=0;
            digit<=digit+1'b1;
        end else count<=count+1'b1;
    end
    always_comb begin
        case (digit)
            0: begin nibble=value[3:0]; an=4'b1110; end
            1: begin nibble=value[7:4]; an=4'b1101; end
            2: begin nibble=value[11:8]; an=4'b1011; end
            3: begin nibble=value[15:12]; an=4'b0111; end
        endcase
        case (nibble)
            0: seg=7'b1000000; 1: seg=7'b1111001;
            2: seg=7'b0100100; 3: seg=7'b0110000;
            4: seg=7'b0011001; 5: seg=7'b0010010;
            6: seg=7'b0000010; 7: seg=7'b1111000;
            8: seg=7'b0000000; 9: seg=7'b0010000;
            10: seg=7'b0001000; 11: seg=7'b0000011;
            12: seg=7'b1000110; 13: seg=7'b0100001;
            14: seg=7'b0000110; 15: seg=7'b0001110;
        endcase
    end
    assign dp=1'b1;
endmodule
