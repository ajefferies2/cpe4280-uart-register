export RECOVERY_KEY_FILE := env("RECOVERY_KEY_FILE", "build/board-recovery.key")
export UART_PORT := env("UART_PORT", "/dev/ttyUSB1")

# Build and validate the recovery image for the Basys 3.
build:
    python3 scripts/build.py --recovery-key-file "$RECOVERY_KEY_FILE"

# Load the last successful recovery build into the FPGA over JTAG.
flash:
    @test -s build/recovery.bit || { echo 'Run just build first.' >&2; exit 1; }
    "${VIVADO:-$(command -v vivado || echo /tools/Xilinx/Vivado/2024.1/bin/vivado)}" -mode batch -nolog -nojournal -source scripts/program.tcl -tclargs build/recovery.bit

# Check PIN login, register access, and recovery on the connected board.
test:
    python3 scripts/test_board.py "$UART_PORT"
    python3 scripts/test_board.py "$UART_PORT" --recovery-key-file "$RECOVERY_KEY_FILE"

# Check the recovery prompt and cancel without sending a password.
test-recovery:
    python3 scripts/test_board.py "$UART_PORT" --recovery-sequence
