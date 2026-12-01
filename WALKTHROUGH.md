# Understanding the Part 3 implementation

Read these files in this order: `uart_register_top.sv`, `uart_rx.sv`,
`uart_app.sv`, `uart_replies.sv`, `uart_tx.sv`, `hex_display.sv`.

## 1. Clock, registers, and startup

The FPGA runs at 100 MHz: a rising clock edge occurs every 10 ns. An
`always_ff @(posedge clk)` block updates registers on that edge. Nonblocking
assignments (`<=`) compute their right-hand sides from the old state and commit
their new values together. That is why setting admin and processing the next
character happen on different receive events.

In the top module:

```systemverilog
wire rst = !(&startup_count) || reset_sync;
```

`&startup_count` is true only when all four bits are one (`15`). Configuration
initializes the counter to zero; it counts to 15 and stops. Until then the entire
design is synchronously held in reset. The center button passes through two
registers and can also assert `rst`. These configuration initial values are a
deliberate FPGA feature, not assumptions about uninitialized registers.

## 2. Turning a wire into a byte

UART idle is high. A frame is one low start bit, eight data bits least-significant
first, and one high stop bit. At 115200 baud a bit lasts approximately 8.68 us;
868 board clocks is close to that period (actual baud about 115207.37).

The RX wire is asynchronous to the board clock:

```systemverilog
rx_meta <= rx;
rx_sync <= rx_meta;
```

Only the first register sees the external wire. The second samples the first
one a clock later, allowing metastability extra settling time. `ASYNC_REG`
attributes help Vivado recognize and place these registers. Simulation cannot
prove metastability reliability; the synchronizer and physical implementation
address that hardware concern.

The receiver detects low, waits half a bit to confirm it is still a start, then
samples each data bit one bit period apart:

```systemverilog
sample_data[bit_index] <= rx_sync;
```

The final stop sample must be high before the receiver publishes the byte:

```systemverilog
data <= sample_data;
valid <= 1'b1;
```

`valid` is a one-clock pulse: the application processes the byte once. A bad
stop produces `frame_error` instead and waits for the line to return high.

## 3. Authentication is a state machine

The controller has three states:

```text
GUEST --Enter--> PIN_ENTRY --exact 4280 + Enter--> ADMIN
  ^                 |                               |
  +-----------------*-------------------------------+
```

`admin` is derived from the state; it is not a second independently maintained
flag. PIN entry counts characters and remembers whether any character was wrong:

```systemverilog
if (pin_count >= 4 || rx_data != expected_digit(pin_count))
    pin_bad <= 1;
if (pin_count < 5) pin_count <= pin_count + 1'b1;
```

The count saturates at five. It cannot wrap around after a long input and make
that input look four characters long. `pin_bad` stays true for the rest of the
attempt. Enter evaluates the complete attempt:

```systemverilog
if (pin_count == 4 && !pin_bad) begin
    state <= ADMIN;
    reply_kind <= OK_REPLY;
end
```

That rejects a correct PIN embedded inside a larger string. Neither collecting
the PIN nor successful authentication writes the protected register.

## 4. The write permission check

The only ordinary write is inside the ADMIN state:

```systemverilog
ADMIN: begin
    if (!newline) register_value <= rx_data;
end
```

The `*` branch is handled before the state switch, so logout cannot also write
the asterisk byte. Reset is the only other assignment that changes the register;
it sets zero. A wrong PIN, guest input, or framing error cannot write it.

CRLF requires care: terminals may transmit both bytes for one Enter. The
controller records whether the preceding received byte was CR and suppresses
an immediately following LF. This works even when the CR changes state from
PIN_ENTRY to ADMIN. Admin ignores CR and LF individually as well.

## 5. Sending replies without stalling input

UART transmission is slow compared with the controller: a byte takes about
86.8 us, while the controller can process an event each 10 ns. Incoming commands
therefore must not wait for a printed reply to finish.

The reply sequencer owns one active message and one pending message. Each holds
a message kind and a snapshot of the value. It offers the next character to TX:

```systemverilog
assign tx_valid = active;
assign tx_data = character(kind, position, value);
```

It advances only when the transmitter accepts the byte (`tx_valid && tx_ready`).
When stalled, the byte stays stable. At a message boundary, it retires the old
message before accepting a new request, so simultaneous dequeue/enqueue cannot
lose an available slot. A third outstanding response request is dropped and
sets the overflow indicator; the RX/controller path continues normally.

The TX module constructs the serial frame:

```systemverilog
frame <= {1'b1, data, 1'b0};
```

The rightmost bit is sent first: start zero, eight data bits, then stop one.
The transmitter stays busy for the full stop period. This handshake prevents
the reply sequencer from overwriting a byte still being transmitted.

## 6. Seeing the result

The display input is:

```systemverilog
.value({register_value, 4'h0, admin ? 4'ha : 4'h0})
```

An 8-bit register occupies two hex digits; the next digit is zero; the final
digit is A for admin or zero for guest. The display selects one active-low anode
at a time and supplies that digit's active-low segment pattern. Scanning uses a
counter enable, not a second clock. LEDs show the register directly, plus admin
and sticky diagnostic flags.

## 7. What the tests establish

UART tests drive and decode wire-level frames independently of the DUT. They
exercise all byte values, sender baud mismatch, invalid starts/stops, break, and
reset. Controller tests attack PIN boundaries and stale partial state. Reply
tests hold ready low and stress simultaneous requests and message completion.
System tests connect the actual modules and check observable serial responses,
LEDs, display, and reset behavior.

Passing tests establishes those digital behaviors. Vivado checks whether the
mapped circuit meets the 100 MHz timing requirement and can produce a legal
bitstream. Physical USB connectivity, actual terminal settings, and real display
appearance still require the board demo.
