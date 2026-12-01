# Part 3 validation — 2026-12-01

The clean implementation passes digital simulation and a routed Vivado build.
Physical board validation is pending: neither `/dev/bus/usb` nor
`/dev/serial/by-id` was exposed in this execution environment. No board was
programmed. The Part 4 Trojan is not present.

## Checks completed

| Check | Result |
| --- | --- |
| Full RTL lint | PASS, Verilator 5.052, `-Wall -Wno-PINCONNECTEMPTY` |
| UART test | PASS: all 256 RX/TX bytes, adjacent RX frames, ±2% source bit periods, false start, bad stop, break, reset |
| Controller test | PASS: exact PIN, invalid lengths/suffixes, count saturation, CRLF, writable bytes, guest isolation, logout/error/reset, inactive Trojan sequence |
| Reply test | PASS: fixed messages, value snapshots, stalled handshake stability, overflow, simultaneous retire/promote/enqueue |
| Serial integration | PASS: actual UART modules plus controller/replies with independent host wire driver/decoder |
| Board top/display | PASS: startup/button reset, all 16 glyphs and digit positions, LEDs, serial protocol, receive during transmit, error/overflow flags |
| Synthesis/place/route/bitstream | PASS, Vivado 2024.1, xc7a35tcpg236-1 |
| Routed setup | Worst slack **+5.267 ns**, zero failing endpoints |
| Routed hold | Worst slack **+0.160 ns**, zero failing endpoints |
| Routed pulse width | Worst slack **+4.500 ns**, zero failing endpoints |
| Internal timing coverage | Zero unclocked registers; zero unconstrained internal endpoints |
| Routed DRC | **Zero violations** |
| CDC | Two informational findings: recognized 2-register RX and button synchronizers; no warning/critical crossings |
| Routed resource use | **147 LUTs, 151 registers**, no BRAM or DSP |

## Evidence

- [Full five-case results](validation/tests-jipzdp28/results.json)
- [Additional held-low-reset UART test results](validation/tests-bkwzl1s6/results.json)
- [Build result](validation/bitstream-1qd15rxu/result.json)
- [Routed timing](validation/bitstream-1qd15rxu/timing_routed.rpt)
- [Timing coverage](validation/bitstream-1qd15rxu/check_timing_routed.rpt)
- [Routed DRC](validation/bitstream-1qd15rxu/drc_routed.rpt)
- [CDC](validation/bitstream-1qd15rxu/cdc_routed.rpt)
- [Resource use](validation/bitstream-1qd15rxu/utilization_routed.rpt)
- [Bitstream](release/uart_register_top.bit)

The full suite passed before an additional held-low-reset case was added to the
UART testbench; the UART test was then rerun successfully. RTL did not change.
An earlier UART test timed out because its signed/unsigned time calculation
produced an enormous delay. Correcting the test calculation resolved that failure;
the UART RTL needed no change.

## Review findings and limits

Independent agents implemented UART, developed tests, and reviewed the source.
The review found no blocking implementation defect or accidental PIN bypass.
The tests are directed, not a formal proof. The UART tests use independent timing
stimulus and output decoding rather than treating an RX/TX loopback as an oracle.

The two asynchronous inputs and asynchronous external outputs intentionally have
no synchronous I/O delay contract; their exceptions are narrowly scoped in XDC.
Internal logic remains timed. Build logs contain expected constant-output
warnings (unused LEDs/decimal point), a parallel-synthesis eligibility warning,
and an environment warning about the unwritable local Tcl store falling back to
the installed store. Routed DRC has no violations. Testbench compilation allows
warnings for simulation bookkeeping; the separate full-RTL lint command passes.

The documented behavior remains: reply overload can drop text but not block RX;
reset during live serial traffic may expose a residual frame fragment after
release; the PIN is fixed and attempts unlimited. These do not represent hidden
permissions or unimplemented defenses. See README.md for the board demo that
still needs to be performed.

## Preserved clean snapshot

`release/part3-clean.zip` contains the source, tests, documentation, selected
validation reports/logs, and `uart_register_top.bit`. `MANIFEST.json` inside it
records SHA-256 hashes of the included files. This preserves the clean baseline
for comparison before any Part 4 changes.
