# CPE 4280 — Part 3 UART register

SystemVerilog implementation of the Part 3 UART register with optional
per-board factory recovery. Builds without a recovery key use the Part 3 protocol.
Target: Digilent Basys 3, `xc7a35tcpg236-1`, 100 MHz clock, 115200 baud / 8N1.
No processor, firmware, software BSP, or generated IP is required.

The original [Part 3 bitstream](release/uart_register_top.bit) and
[recorded validation reports](VALIDATION.md) are included. Physical board testing
and the professor demonstration remain pending.

## Build and test

For the recovery-enabled Basys 3, run these commands in order. Close tio
before the hardware tests.

```sh
just build   # Build and check the image, then publish build/recovery.bit
just flash   # Program the connected FPGA over JTAG for this power session
just test    # Exercise PIN login, register writes/readback, recovery, and logout
```

Run `just test-recovery` for the sequence alone. It checks for the `KEY: `
prompt and cancels with `*`, leaving the board in guest mode without sending a password.

The recipes use `build/board-recovery.key` and `/dev/ttyUSB1` by default.
On another checkout, set `RECOVERY_KEY_FILE` to your existing board key
and `UART_PORT` to its serial device. The register test writes a test byte
and finishes in guest mode. Use `make test` for simulation without a board.

From this directory:

```sh
make lint       # Strict full-design Verilator lint
make test       # Independent self-checking UART, controller, reply, system tests
make bitstream  # Vivado synthesis, placement, routing, checks, and .bit
```

Python 3 and Verilator with `--binary --timing` support are required for tests.
The build defaults to `/tools/Xilinx/Vivado/2024.1/bin/vivado`; set `VIVADO` to
an executable path to override it. `make synth` stops after synthesis.
Each invocation creates a new directory under `build/`, with logs and a JSON
result. A successful simulation requires its PASS marker and a zero exit code.
Bitstream generation requires routed setup/hold timing to pass, complete
internal timing coverage, and no implementation DRC errors.

To rebuild a recovery-enabled image for an existing board, pass its key file:

```sh
python3 scripts/build.py --recovery-key-file ~/basys3-001.key
```

After Vivado passes the checks, the script prints `Bitstream ready` with the
absolute path to the image to select in Hardware Manager.

To load a tested image into
volatile FPGA configuration, connect the Basys 3's PROG micro-USB port and run:

```sh
/tools/Xilinx/Vivado/2024.1/bin/vivado -mode batch \
  -source scripts/program.tcl -tclargs /absolute/path/uart_register_top.bit
```

For a factory recovery build, use the bitstream generated for that board as
described below. The programming script requires exactly one connected target and xc7a35t device.
Power cycling removes the programmed image; this script does not write flash.

## Factory recovery

Generate one 128-bit key per board and keep the key file with its board ID.
For example, run these commands from the project directory in Bash, choosing a
new filename for each board. The first command creates a private key file and
fails if the file already exists.

```sh
(umask 077; set -o noclobber; openssl rand -hex 16 > ~/basys3-001.key)
RECOVERY_KEY_FILE="$HOME/basys3-001.key" make bitstream
```

Program that board with `uart_register_top.bit` from the build directory printed
by the command. The key is embedded in the bitstream. Treat the key file and
the entire build directory, including Vivado logs and checkpoints, as private.
Omitting `RECOVERY_KEY_FILE` disables recovery. An unreadable, malformed or
all-zero key file fails the build.

1. In guest mode or at the PIN prompt, send the eight raw bytes
   `1B 16 16 10 02 15 03 04` using a serial tool's hex-send mode. Use raw
   115200 8N1 with flow control off so all eight bytes reach the board.
2. Wait for `KEY: `. Switch to text mode and send the board's 32 hexadecimal
   key digits, most significant first, followed by Enter. Letter case is ignored.
3. On success the board sends `OK\r\n`, lights LED15 and preserves the register.
   A wrong key returns `ERR\r\n` and leaves the board in guest mode. Send the
   prefix again for another attempt. Logout (`*`), a framing error or reset
   cancels a partial entry.

Recovery grants an admin session. It does not change the normal PIN. The
recovery credential travels over UART in cleartext, so use a trusted serial link.

To test recovery from a shell, close tio and run the board tester with the
serial port and the same key file used to build the programmed image:

```sh
python3 scripts/test_board.py /dev/ttyUSB1 --recovery-key-file ~/basys3-001.key
```

The script checks prompt cancellation, rejection of an empty key, successful
login with the supplied key, and logout. It preserves the register value.

## Terminal operation

For an automated PIN and register check, program the board, close any serial
terminal, and use the Python 3 board tester (requires pySerial). Run the first
command to find the UART port, then substitute its path in the second command.

```sh
python3 scripts/test_board.py --list
python3 scripts/test_board.py /dev/ttyUSB1
```

The test overwrites the register, checks guest write protection before and
after login, and finishes in guest mode. It prints the expected display value
for visual inspection. The factory recovery procedure above can be tested
separately.

Open the board serial device at **115200, 8 data bits, no parity, 1 stop bit**.
Disable software and hardware flow control. Local echo is optional; the FPGA
does not echo typed characters. Start with Enter and wait for `PIN: `.

| Input/state | Result |
| --- | --- |
| Power-up or center button | Guest, register `00`, diagnostic LEDs cleared |
| Enter in guest | `PIN: `; begin an empty PIN entry |
| `4280` then Enter | `OK\r\n`; admin, register preserved |
| Wrong, short, or long PIN then Enter | `ERR\r\n`; remain in PIN entry, ready for another attempt |
| Ordinary byte in admin | Store the byte immediately; no reply |
| `*` in any state | `LOCK\r\n`; guest, register preserved, partial PIN cleared |
| `?` in guest, outside PIN entry | Return two uppercase hexadecimal digits plus CRLF |
| Other guest input | Ignored except for the factory recovery prefix on provisioned boards |

CR or LF means Enter; a CRLF pair is one event. CR/LF never write the register
in admin mode. In admin, `?` is ordinary data (`3F`), and `*` is reserved for
logout. Backspace editing is not supported; use `*`, Enter to restart an entry.
These rules clarify details omitted from the original submitted manual.

A framing error discards the bad byte and aborts an in-progress PIN entry back
to guest. Press Enter to start again. A framing error while already admin does
not log out or modify the register. A held-low line produces one framing error
until it returns high. After reset during external traffic, let the line idle
before starting a new command; UART has no packet-level resynchronization.

Replies have one active slot and one pending slot. Additional response requests
are dropped when both are occupied; input processing and register protection
continue. Scripts should wait for each command's reply before sending another
reply-producing command. Register writes in admin do not consume reply slots.
Read replies contain the register value when the request was processed.

## Board indicators

| Indicator | Meaning |
| --- | --- |
| LED7..0 | 8-bit register, LED0 is the least significant bit |
| LED15 | Admin mode |
| LED14 | Framing error seen since reset |
| LED13 | Reply overflow seen since reset |
| LED12..8 | Off |
| Seven-segment digits, left to right | Register high hex, register low hex, `0`, mode (`A` admin / `0` guest) |

Example: typing `Z` in admin shows `5A0A` and LED7..0 = `01011010`.
Sending `*` changes the display to `5A00` and prevents further guest writes.
The center button resets the entire design. Debouncing is unnecessary for this
level-sensitive reset: repeated resets while the button bounces are harmless.

## Design and provenance

`rtl/uart_rx.sv` and `rtl/uart_tx.sv` are original implementations informed by
UART behavior and prior inspection of
[Alex Forencich's UART reference](https://github.com/alexforencich/verilog-uart).
No upstream RTL was vendored or copied. This is not a formal clean-room claim.
`hex_display.sv` adapts the existing lab decoder's hexadecimal glyph convention
(using uppercase C), replacing its generated clock with a scan enable on the
100 MHz board clock. Build/programming helpers adapt the existing Lab 1 scripts.
Pin assignments follow
[Digilent's master constraints](https://github.com/Digilent/digilent-xdc/blob/master/Basys-3-Master.xdc).

All sequential logic uses one clock. Two-register synchronizers protect RX and
the reset button. Only asynchronous input-to-first-stage paths and outputs
without a synchronous external timing contract are cut; internal UART and
controller timing remains checked. FPGA configuration INIT values provide a
15-clock startup reset. The display scans each digit for 1 ms by default, so a
complete display refresh is 4 ms.

See [WALKTHROUGH.md](WALKTHROUGH.md) for the critical code and data flow, and
[VALIDATION.md](VALIDATION.md) for the recorded test/build results.
The preserved clean source and bitstream are in [part3-clean.zip](release/part3-clean.zip).

## Demo checklist

1. Program the clean bitstream and open the terminal with the settings above.
2. Show initial `0000`, LED15 off, and that guest typing cannot change the value.
3. Enter, type a wrong PIN, Enter: show `ERR` and no admin access.
4. Type `4280`, Enter: show `OK` and the rightmost `A`.
5. Type `Z`: show `5A0A` and the corresponding LEDs.
6. Send `*`, then other characters: show preserved `5A00` and LED15 off.
7. Send `?`: show `5A` in the terminal.
8. Press center: show guest mode and `00` again.

This is a classroom access-control demonstration with a documented fixed PIN
and unlimited attempts. Part 3 correctness means adherence to that specification,
not resistance to someone who knows or guesses the PIN.
