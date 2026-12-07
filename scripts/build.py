#!/usr/bin/env python3
"""Build the UART register in an isolated directory; never programs the board."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stage', choices=['synth', 'bitstream'], default='bitstream')
    parser.add_argument('--timeout', type=int, default=600)
    parser.add_argument('--recovery-key-file', type=Path, metavar='FILE',
                        help="build with the board's existing recovery key")
    args = parser.parse_args()
    env = os.environ.copy()
    if args.recovery_key_file is not None:
        env['RECOVERY_KEY_FILE'] = str(args.recovery_key_file)
    if 'RECOVERY_KEY_FILE' in env:
        key_file = Path(env['RECOVERY_KEY_FILE']).expanduser().resolve()
        if not key_file.is_file():
            parser.error(f'recovery key file not found: {key_file}')
        env['RECOVERY_KEY_FILE'] = str(key_file)
        os.umask(0o077)
    vivado = os.environ.get('VIVADO', shutil.which('vivado') or
                            '/tools/Xilinx/Vivado/2024.1/bin/vivado')
    (ROOT / 'build').mkdir(exist_ok=True)
    output = Path(tempfile.mkdtemp(prefix=args.stage + '-', dir=ROOT / 'build'))
    log = output / 'build.log'
    print(f'Build directory: {output}', flush=True)
    start = time.monotonic()
    error = None
    try:
        with log.open('w') as stream:
            result = subprocess.run([vivado, '-mode', 'batch', '-nojournal',
                '-source', str(ROOT / 'scripts/build.tcl'), '-tclargs', args.stage],
                cwd=output, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=args.timeout)
        code = result.returncode
    except (OSError, subprocess.TimeoutExpired) as exc:
        code, error = 1, str(exc)
    text = log.read_text(errors='replace') if log.exists() else ''
    passed = code == 0 and f'BUILD_PASS {args.stage}' in text and 'ERROR:' not in text
    bitstream = output / 'uart_register_top.bit'
    if args.stage == 'bitstream':
        passed = passed and bitstream.is_file() and bitstream.stat().st_size > 0
    summary = {'passed': passed, 'stage': args.stage, 'exit_code': code,
               'elapsed_seconds': round(time.monotonic()-start, 2), 'error': error}
    (output / 'result.json').write_text(json.dumps(summary, indent=2)+'\n')
    print(json.dumps(summary, indent=2))
    print(f'Log: {log}')
    if passed and args.stage == 'bitstream':
        if 'RECOVERY_KEY_FILE' in env:
            # Each run owns its temporary link; concurrent successful builds
            # can publish without exposing a partial link or bitstream.
            pending = output / 'publish-link'
            pending.symlink_to(bitstream.relative_to(output.parent))
            pending.replace(output.parent / 'recovery.bit')
        print(f'Bitstream ready: {bitstream}')
    # Vivado may include the synthesis generic in diagnostics.
    if not passed and 'RECOVERY_KEY_FILE' not in env:
        print('\n'.join(text.splitlines()[-35:]))
    return 0 if passed else 1

if __name__ == '__main__':
    raise SystemExit(main())
