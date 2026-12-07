#!/usr/bin/env python3
"""Check the Basys 3 UART register over its USB serial port (requires pyserial)."""
import argparse
from pathlib import Path
import re
import sys

import serial
from serial.tools import list_ports


def exchange(port, label, command, expected):
    port.write(command)
    reply = port.read(len(expected))
    if reply != expected:
        raise ValueError(f"{label}: expected {expected!r}, received {reply!r}")
    print(f"PASS {label}")


def test_board(port):
    port.reset_input_buffer()
    exchange(port, "start in guest mode", b"*", b"LOCK\r\n")
    port.write(b"?")
    initial = port.read(4)
    if not re.fullmatch(rb"[0-9A-F]{2}\r\n", initial):
        raise ValueError(f"initial read: expected two hex digits and CRLF, received {initial!r}")
    print(f"PASS initial register read ({initial[:2].decode()})")

    # Use a different byte on repeat runs so a dropped write cannot pass.
    data = b"Y" if initial == b"5A\r\n" else b"Z"
    expected = data.hex().upper().encode() + b"\r\n"
    exchange(port, "guest write ignored", data + b"?", initial)
    exchange(port, "PIN prompt", b"\r", b"PIN: ")
    exchange(port, "incorrect PIN rejected", b"0000\r", b"ERR\r\n")
    exchange(port, "correct PIN accepted", b"4280\r", b"OK\r\n")
    exchange(port, "write and log out", data + b"*", b"LOCK\r\n")
    exchange(port, "written byte retained after logout", b"?", expected)
    exchange(port, "guest cannot overwrite it", b"X?", expected)
    print(f"Board should display {expected[:2].decode()}00 with LED15 off.")


def test_recovery(port, key=None):
    prefix = bytes.fromhex("1B 16 16 10 02 15 03 04")
    port.reset_input_buffer()
    exchange(port, "start in guest mode", b"*", b"LOCK\r\n")
    # Verify the key prompt and cancellation together before submitting a credential.
    exchange(port, "recovery prompt and cancellation", prefix + b"*", b"KEY: LOCK\r\n")
    if key is None:
        return
    try:
        exchange(port, "recovery prompt", prefix, b"KEY: ")
        exchange(port, "empty key rejected", b"\r", b"ERR\r\n")
        exchange(port, "recovery prompt after rejection", prefix, b"KEY: ")
        port.write(key + b"\r")
        # The device could echo input. Keep its raw reply out of diagnostics.
        if port.read_until(b"\n", size=64) != b"OK\r\n":
            raise ValueError("recovery login failed (expected OK)")
        print("PASS board recovery key accepted")
    finally:
        port.write(b"*")
        if port.read(6) != b"LOCK\r\n":
            raise ValueError("could not confirm logout; press the board's center button")
        print("PASS log out")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", help="serial device, e.g. /dev/ttyUSB1")
    parser.add_argument("--list", action="store_true", help="list available serial ports")
    recovery = parser.add_mutually_exclusive_group()
    recovery.add_argument("--recovery-sequence", action="store_true",
                          help="check the KEY prompt and cancel without sending a key")
    recovery.add_argument("--recovery-key-file", type=Path, metavar="FILE",
                          help="test recovery login and logout using the board's key file")
    args = parser.parse_args()
    if args.list:
        ports = sorted(list_ports.comports())
        for port in ports:
            print(f"{port.device}  {port.description}")
        if not ports:
            print("No serial ports detected.")
        return 0
    if not args.port:
        parser.error("supply the board's UART port or use --list")
    try:
        key = None
        if args.recovery_key_file is not None:
            key = args.recovery_key_file.read_bytes().strip()
            if not re.fullmatch(rb"[0-9A-Fa-f]{32}", key) or key == b"0" * 32:
                raise ValueError("expected a nonzero 32-digit hexadecimal board key")
        with serial.Serial(args.port, baudrate=115200, timeout=2, write_timeout=2,
                           exclusive=True) as port:
            if args.recovery_sequence or key is not None:
                test_recovery(port, key)
            else:
                test_board(port)
    except (OSError, ValueError) as error:
        print(f"FAIL {args.port}: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
