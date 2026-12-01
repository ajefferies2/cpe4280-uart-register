#!/usr/bin/env python3
"""Compile and run independent, self-checking RTL simulations with Verilator."""
import argparse
import json
import pathlib
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
CASES = {
    "uart": ["uart_rx", "uart_tx"],
    "app": ["uart_app"],
    "replies": ["uart_replies"],
    "integration": ["uart_rx", "uart_tx", "uart_app", "uart_replies"],
    "top": ["uart_rx", "uart_tx", "uart_app", "uart_replies", "hex_display", "uart_register_top"],
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", action="append", choices=CASES)
    args = parser.parse_args()
    base = ROOT / "build"
    base.mkdir(exist_ok=True)
    out = pathlib.Path(tempfile.mkdtemp(prefix="tests-", dir=base))
    results = []
    print(f"Logs: {out}", flush=True)
    for case in args.case or CASES:
        start = time.monotonic()
        case_dir = out / case
        case_dir.mkdir()
        top = f"tb_{case}"
        command = ["verilator", "--binary", "--timing", "--assert", "-Wall",
                   "-Wno-fatal", "--top-module", top, "--Mdir", str(case_dir / "obj"),
                   "-j", "2", "-o", "simulate"]
        command += [str(ROOT / "rtl" / f"{name}.sv") for name in CASES[case]]
        command += [str(ROOT / "sim" / f"{top}.sv")]
        result = {"case": case, "passed": False}
        try:
            with (case_dir / "compile.log").open("w") as log:
                subprocess.run(command, stdout=log, stderr=subprocess.STDOUT,
                               check=True, timeout=180)
            with (case_dir / "run.log").open("w") as log:
                subprocess.run([str(case_dir / "obj" / "simulate")], cwd=case_dir,
                               stdout=log, stderr=subprocess.STDOUT,
                               check=True, timeout=90)
            output = (case_dir / "run.log").read_text()
            if f"PASS {case}" not in output and f"PASS tb_{case}:" not in output:
                raise RuntimeError("Simulation exited without its PASS marker")
            result["passed"] = True
        except (subprocess.SubprocessError, OSError, RuntimeError) as error:
            result["error"] = str(error)
            for name in ("compile.log", "run.log"):
                path = case_dir / name
                if path.exists():
                    print(f"--- {name} (last 30 lines) ---")
                    print("\n".join(path.read_text().splitlines()[-30:]))
        result["seconds"] = round(time.monotonic() - start, 3)
        results.append(result)
        print(f"{'PASS' if result['passed'] else 'FAIL'} {case}", flush=True)
    (out / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    return 0 if all(result["passed"] for result in results) else 1


if __name__ == "__main__":
    sys.exit(main())
