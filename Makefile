.PHONY: test lint synth bitstream
test:
	python3 scripts/test.py
lint:
	verilator --lint-only --top-module uart_register_top -Wall -Wno-PINCONNECTEMPTY rtl/*.sv
synth:
	python3 scripts/build.py --stage synth
bitstream:
	python3 scripts/build.py --stage bitstream
