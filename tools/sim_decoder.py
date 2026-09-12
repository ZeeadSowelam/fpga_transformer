"""Verify embedding/all-layer/final-norm token sequencing with stalled peers."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

from tools.fetch_model import sha256
from tools.model_spec import ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--vivado-bin', type=Path, default=Path(os.environ.get(
        'VIVADO_BIN', '/tools/Xilinx/2025.2/Vivado/bin')))
    args = parser.parse_args()
    out = ROOT / 'build/decoder_sim'
    out.mkdir(parents=True, exist_ok=True)
    (out / 'results.json').unlink(missing_ok=True)
    sources = ['rtl/bitnet_board_pkg.sv', 'rtl/bitnet_model_pkg.sv',
               'rtl/bitnet_layer_pkg.sv', 'rtl/decoder_controller.sv',
               'tests/decoder_controller_tb.sv']
    hashes = {p: sha256(ROOT / p) for p in sources + ['tools/sim_decoder.py']}
    completed = None
    for command in [['xvlog', '--sv', *[str(ROOT / p) for p in sources]],
                    ['xelab', 'decoder_controller_tb', '-s', 'decoder_sim', '--timescale', '1ns/1ps'],
                    ['xsim', 'decoder_sim', '-runall']]:
        result = subprocess.run([str(args.vivado_bin / command[0]), *command[1:]],
                                cwd=out, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True)
        print(result.stdout, end='', flush=True)
        if result.returncode or 'Fatal:' in result.stdout or 'FATAL' in result.stdout:
            raise SystemExit(f'{command[0]} failed')
        if command[0] == 'xsim':
            completed = re.search(r'PASS: (\d+) decoder commands', result.stdout)
    if not completed or any(sha256(ROOT / p) != h for p, h in hashes.items()):
        raise SystemExit('Simulation incomplete or sources changed during execution')
    record = dict(passed=True, commands=int(completed[1]), sources=hashes,
                  scope='Token embedding/all-layer/final-norm sequencing with behavioral child peers; '
                        'not arithmetic/DMA integration, full-model numerical verification or deployment')
    (out / 'results.json').write_text(json.dumps(record, indent=2) + '\n')


if __name__ == '__main__':
    main()
