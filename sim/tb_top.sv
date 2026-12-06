`timescale 1ns/1ps

// Board-level tests drive/decode wire waveforms rather than UART DUT internals.
module tb_top;
    localparam integer CPB=20, BIT_NS=CPB*10, SCAN=7;
    logic clk=0, btnC=0, uart_rxd=1;
    wire uart_txd, dp;
    wire [15:0] led;
    wire [6:0] seg;
    wire [3:0] an;
    always #5 clk=~clk;

    // Public simulation fixture only. The production build supplies its own key.
    localparam string TEST_KEY = "0123456789AbCdEf1029384756fEdCbA";
    uart_register_top #(.CLKS_PER_BIT(CPB), .SCAN_CYCLES(SCAN),
        .RECOVERY_KEY(128'h0123456789abcdef1029384756fedcba)) dut (
        .clk, .btnC, .uart_rxd, .uart_txd, .led, .seg, .an, .dp
    );

    logic display_rst=1;
    logic [15:0] display_value=0;
    wire [6:0] display_seg;
    wire [3:0] display_an;
    wire display_dp;
    hex_display #(.SCAN_CYCLES(SCAN)) standalone_display (
        .clk, .rst(display_rst), .value(display_value),
        .seg(display_seg), .an(display_an), .dp(display_dp)
    );

    byte unsigned received[$];
    byte unsigned sampled;
    initial begin
        // POR drives idle high before decoding starts.
        #200;
        forever begin
            @(negedge uart_txd);
            #(BIT_NS/2);
            if (uart_txd !== 0) $fatal(1,"TX start bit too short");
            for (integer bit_number=0; bit_number<8; bit_number++) begin
                #BIT_NS;
                sampled[bit_number]=uart_txd;
            end
            #BIT_NS;
            if (uart_txd !== 1) $fatal(1,"TX missing stop bit");
            received.push_back(sampled);
            #(BIT_NS/2);
        end
    end

    task automatic send_byte(input byte unsigned value, input bit bad_stop=0);
        @(negedge clk);
        uart_rxd=0;
        #BIT_NS;
        for (integer b=0; b<8; b++) begin
            uart_rxd=value[b];
            #BIT_NS;
        end
        uart_rxd=!bad_stop;
        #BIT_NS;
        uart_rxd=1;
    endtask

    task automatic send_text(input string value);
        for (integer i=0; i<value.len(); i++) send_byte(value[i]);
    endtask

    task automatic recovery_prefix;
        send_byte(8'h1b); send_byte(8'h16); send_byte(8'h16); send_byte(8'h10);
        send_byte(8'h02); send_byte(8'h15); send_byte(8'h03); send_byte(8'h04);
    endtask

    task automatic reject_key(input string key);
        recovery_prefix(); expect_text("KEY: ");
        send_text(key); send_text("\r\n"); expect_text("ERR\r\n");
        check_led(16'h005a);
    endtask

    task automatic expect_text(input string value);
        byte unsigned got;
        for (integer i=0; i<value.len(); i++) begin
            wait (received.size()>0);
            got=received.pop_front();
            if (got !== value[i])
                $fatal(1,"Reply %s byte %0d: expected %02x, got %02x",value,i,value[i],got);
        end
    endtask

    task automatic check_led(input logic [15:0] expected);
        repeat (10) @(negedge clk);
        if (led !== expected) $fatal(1,"LED expected %04x got %04x",expected,led);
    endtask

    // Describe lit segments by letter, independently of the RTL bit constants.
    function automatic logic [6:0] expected_glyph(input logic [3:0] nibble);
        string lit;
        logic [6:0] pattern;
        case (nibble)
            0:lit="abcdef"; 1:lit="bc"; 2:lit="abdeg"; 3:lit="abcdg";
            4:lit="bcfg"; 5:lit="acdfg"; 6:lit="acdefg"; 7:lit="abc";
            8:lit="abcdefg"; 9:lit="abcdfg"; 10:lit="abcefg";
            11:lit="cdefg"; 12:lit="adef"; 13:lit="bcdeg";
            14:lit="adefg"; 15:lit="aefg";
        endcase
        pattern=7'h7f;
        for (integer i=0; i<lit.len(); i++) pattern[int'(lit[i])-97]=0;
        return pattern;
    endfunction

    task automatic check_display(input logic [15:0] expected, input bit standalone=0);
        logic [3:0] observed_an, seen;
        logic [6:0] observed_seg;
        logic observed_dp;
        integer digit;
        seen=0;
        repeat (4*SCAN+2) begin
            @(negedge clk);
            observed_an=standalone ? display_an : an;
            observed_seg=standalone ? display_seg : seg;
            observed_dp=standalone ? display_dp : dp;
            case (observed_an)
                4'b1110:digit=0; 4'b1101:digit=1;
                4'b1011:digit=2; 4'b0111:digit=3;
                default:$fatal(1,"Invalid active-low digit select %b",observed_an);
            endcase
            seen[digit]=1;
            if (observed_seg !== expected_glyph(expected[digit*4 +: 4]))
                $fatal(1,"Display digit %0d expected hex %x, got segments %b",digit,expected[digit*4 +: 4],observed_seg);
            if (observed_dp !== 1) $fatal(1,"Decimal point should be off");
        end
        if (seen !== 4'hf) $fatal(1,"Display did not scan every digit");
    endtask

    initial begin : scenario
        byte unsigned discarded;
        #500;
        display_rst=0;
        check_led(16'h0000);
        check_display(16'h0000);
        if (uart_txd !== 1) $fatal(1,"TX not idle after startup");

        send_text("Z4280"); // Neither data nor the PIN alone grants permission.
        check_led(16'h0000);
        send_text("?"); expect_text("00\r\n");
        send_text("\r\n"); expect_text("PIN: ");
        send_text("4280\r\n"); expect_text("OK\r\n");
        check_led(16'h8000); // CRLF did not become an admin register write.
        send_text("Z"); check_led(16'h805a); check_display(16'h5a0a);
        send_text("*"); expect_text("LOCK\r\n");
        check_led(16'h005a); check_display(16'h5a00);
        send_text("?"); expect_text("5A\r\n");
        send_text("X"); check_led(16'h005a);

        // Broken prefix and key alone cannot unlock the register.
        send_byte(8'h1b); send_byte(8'h16); send_byte(8'h15); send_byte(8'h10);
        send_byte(8'h02); send_byte(8'h15); send_byte(8'h03); send_byte(8'h04);
        send_text(TEST_KEY); send_text("\r"); expect_text("PIN: ");
        send_text("42"); send_byte(8'h1b); recovery_prefix(); expect_text("KEY: ");
        check_led(16'h005a);
        send_text("0123*"); expect_text("LOCK\r\n");
        reject_key(TEST_KEY.substr(0,30));
        reject_key({TEST_KEY,"0"});
        reject_key({TEST_KEY.substr(0,30),"b"});
        reject_key({TEST_KEY.substr(0,30),":"});
        recovery_prefix(); expect_text("KEY: ");
        send_text(TEST_KEY); check_led(16'h005a);
        send_text("\r\n"); expect_text("OK\r\n"); check_led(16'h805a);
        recovery_prefix(); check_led(16'h8004); // ordinary data while admin
        send_text("Z*"); expect_text("LOCK\r\n"); check_led(16'h005a);

        // Begin login while LOCK is still going out. RX must never wait for TX.
        send_text("*\r4280\rZ");
        expect_text("LOCK\r\nPIN: OK\r\n");
        check_led(16'h805a);
        send_text("*"); expect_text("LOCK\r\n");

        recovery_prefix(); expect_text("KEY: ");
        send_text(TEST_KEY.substr(0,15)); send_byte(8'h55,1); #BIT_NS;
        send_text(TEST_KEY.substr(16,31)); send_text("\r"); expect_text("PIN: ");
        send_text("*"); expect_text("LOCK\r\n");
        check_led(16'h405a); // Bad frame is discarded; sticky diagnostic lights.
        send_text("?"); expect_text("5A\r\n");

        // Saturate the reply queue. Complete accepted responses remain intact.
        send_text("??????????");
        #(BIT_NS*10*50);
        if (!led[13] || led[15] || led[7:0] != 8'h5a)
            $fatal(1,"Reply overflow changed permissions/value or was not reported");
        if (received.size()==0 || received.size()%4 != 0)
            $fatal(1,"Overflow produced missing or partial responses");
        while (received.size()>0) expect_text("5A\r\n");

        recovery_prefix(); expect_text("KEY: "); send_text(TEST_KEY.substr(0,15));
        @(negedge clk); btnC=1;
        repeat (10) @(negedge clk);
        btnC=0;
        check_led(16'h0000); check_display(16'h0000);
        send_text(TEST_KEY.substr(16,31)); send_text("\r"); expect_text("PIN: ");
        send_text("*"); expect_text("LOCK\r\n"); check_led(16'h0000);
        send_text("?"); expect_text("00\r\n");

        for (integer n=0; n<16; n++) begin
            @(negedge clk); display_value={4{4'(n)}};
            check_display(display_value,1);
        end
        @(negedge clk); display_value=16'h1357;
        check_display(16'h1357,1);
        #(BIT_NS*20);
        if (received.size()!=0) begin
            discarded=received.pop_front();
            $fatal(1,"Unexpected extra serial byte %02x",discarded);
        end
        $display("PASS tb_top: board protocol, concurrent RX/TX, LEDs, reset, diagnostics, all display glyphs/digits");
        $finish;
    end

    initial begin
        #20000000;
        $fatal(1,"tb_top watchdog: missing response or stalled simulation");
    end
endmodule
