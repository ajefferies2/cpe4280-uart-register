`timescale 1ns/1ps
module uart_register_top #(
    parameter integer CLKS_PER_BIT = 868,
    parameter integer SCAN_CYCLES = 100000,
    parameter logic [127:0] RECOVERY_KEY = '0
) (
    input logic clk, btnC, uart_rxd,
    output logic uart_txd,
    output logic [15:0] led,
    output logic [6:0] seg,
    output logic [3:0] an,
    output logic dp
);
    // FPGA configuration initializes this counter; release reset synchronously.
    // Vivado implements declaration initialization as FPGA configuration INIT.
    // These are intentional power-on values, not a second runtime driver.
    /* verilator lint_off PROCASSINIT */
    logic [3:0] startup_count = 0;
    (* ASYNC_REG = "TRUE" *) logic reset_meta = 1'b0, reset_sync = 1'b0;
    /* verilator lint_on PROCASSINIT */
    wire rst = !(&startup_count) || reset_sync;
    always_ff @(posedge clk) begin
        if (!(&startup_count)) startup_count <= startup_count+1'b1;
        reset_meta <= btnC;
        reset_sync <= reset_meta;
    end

    logic [7:0] rx_data, register_value, reply_value, tx_data;
    logic rx_valid, rx_error, admin, reply_valid, tx_valid, tx_ready;
    logic [2:0] reply_kind;
    logic reply_overflow;
    logic error_seen, overflow_seen;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) receiver (
        .clk(clk), .rst(rst), .rx(uart_rxd), .data(rx_data),
        .valid(rx_valid), .frame_error(rx_error)
    );
    uart_app #(.RECOVERY_KEY(RECOVERY_KEY)) application (
        .clk(clk), .rst(rst), .rx_data(rx_data), .rx_valid(rx_valid),
        .rx_error(rx_error), .register_value(register_value), .admin(admin),
        .reply_valid(reply_valid), .reply_kind(reply_kind), .reply_value(reply_value)
    );
    uart_replies replies (
        .clk(clk), .rst(rst), .request_valid(reply_valid),
        .request_kind(reply_kind), .request_value(reply_value),
        .tx_data(tx_data), .tx_valid(tx_valid), .tx_ready(tx_ready),
        .overflow(reply_overflow)
    );
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) transmitter (
        .clk(clk), .rst(rst), .data(tx_data), .valid(tx_valid),
        .ready(tx_ready), .tx(uart_txd), .busy()
    );
    hex_display #(.SCAN_CYCLES(SCAN_CYCLES)) display (
        .clk(clk), .rst(rst),
        .value({register_value,4'h0,admin ? 4'ha : 4'h0}),
        .seg(seg), .an(an), .dp(dp)
    );

    always_ff @(posedge clk) begin
        if (rst) begin error_seen<=0; overflow_seen<=0; end
        else begin
            if (rx_error) error_seen<=1;
            if (reply_overflow) overflow_seen<=1;
        end
    end
    // Extra LEDs expose transport problems during a demo without affecting access.
    assign led = {admin, error_seen, overflow_seen, 5'b0, register_value};
endmodule
