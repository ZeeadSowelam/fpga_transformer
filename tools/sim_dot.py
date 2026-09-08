#!/usr/bin/env python3
"""Generate vectors and run the ternary primitive in Vivado XSim."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess

from tools.dot_vectors import generate
from tools.model_spec import ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--checkpoint', type=Path)
    parser.add_argument('--vivado-bin', type=Path,
                        default=Path(os.environ.get('VIVADO_BIN', '/tools/Xilinx/2025.2/Vivado/bin')))
    args = parser.parse_args()
    work = ROOT / 'build/sim'
    generate(work, args.checkpoint)
    counts = json.loads((work / 'dot_vectors.json').read_text())
    for command in [
        ['xvlog', '--sv', str(ROOT / 'rtl/ternary_dot.sv'), str(ROOT / 'tests/ternary_dot_tb.sv')],
        ['xelab', 'ternary_dot_tb', '-s', 'ternary_dot_tb_sim'],
        ['xsim', 'ternary_dot_tb_sim', '-runall', '-testplusarg', f'BEATS={counts["beats"]}',
         '-testplusarg', f'PACKETS={counts["packets"]}'],
    ]:
        executable = shutil.which(command[0]) or str(args.vivado_bin / command[0])
        result = subprocess.run([executable, *command[1:]], cwd=work, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(result.stdout, end='', flush=True)
        if result.returncode or 'Fatal:' in result.stdout or 'FATAL' in result.stdout:
            raise SystemExit(f'{command[0]} failed')
        if command[0] == 'xsim' and 'PASS:' not in result.stdout:
            raise SystemExit('Simulation did not report completion')


if __name__ == '__main__':
    main()
