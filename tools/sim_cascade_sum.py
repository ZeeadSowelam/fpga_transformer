"""Compare RTL RMSNorm sums with pinned PyTorch across every supported length."""
import json
import re
import subprocess

import numpy as np
import torch

from tools.fetch_model import sha256
from tools.model_spec import ROOT
from tools.numerical import bf16_bits, bf16_float


def main():
    torch.set_num_threads(1)
    torch.set_flush_denormal(False)
    if torch.__version__ != '2.8.0+cpu':
        raise ValueError('Use pinned PyTorch')
    out = ROOT / 'build/cascade_sum_sim'
    out.mkdir(parents=True, exist_ok=True)
    (out / 'results.json').unlink(missing_ok=True)
    rng = np.random.default_rng(17260)
    rows = []
    for length in range(8, 6913, 8):
        rows.append(bf16_bits(np.ldexp(rng.uniform(-1, 1, length).astype(np.float32),
                                     rng.integers(-20, 20, length))))
    trace = ROOT / 'build/reference/full_model/model_vectors.npz'
    with np.load(trace) as data:
        rows.extend(data['embeddings'])
        for layer in range(30):
            rows.extend(data[f'layer{layer}.streamed'][0])
    rows.extend([np.zeros(6912, dtype=np.uint16), np.full(6912, 0x3f80, dtype=np.uint16)])
    with (out / 'vectors.txt').open('w') as f:
        f.write(f'{len(rows)}\n')
        for row in rows:
            x = torch.from_numpy(bf16_float(row).copy())
            squares = x*x
            expected = int(squares.sum().numpy().view(np.uint32))
            f.write(f'{len(row)} {expected:08x}\n')
            f.writelines(f'{int(v):08x}\n' for v in squares.numpy().view(np.uint32))
    sources = ['rtl/bitnet_fp32_pkg.sv', 'rtl/fp32_cascade_sum.sv',
               'tests/fp32_cascade_sum_tb.sv', 'tools/sim_cascade_sum.py']
    hashes = {p: sha256(ROOT/p) for p in sources}
    completed = None
    for command in [['xvlog', '--sv', *[str(ROOT/p) for p in sources[:3]]],
                    ['xelab', 'fp32_cascade_sum_tb', '-s', 'cascade_sim'],
                    ['xsim', 'cascade_sim', '-runall']]:
        result = subprocess.run(['/tools/Xilinx/2025.2/Vivado/bin/'+command[0], *command[1:]],
                                cwd=out, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(result.stdout, end='', flush=True)
        if result.returncode or 'Fatal:' in result.stdout or 'FATAL' in result.stdout:
            raise SystemExit(f'{command[0]} failed')
        if command[0] == 'xsim':
            completed = re.search(r'PASS: (\d+) cascade reductions', result.stdout)
    if not completed or int(completed[1]) != len(rows):
        raise SystemExit('Incomplete simulation')
    if any(sha256(ROOT/p) != h for p, h in hashes.items()):
        raise SystemExit('Sources changed during simulation')
    record = dict(passed=True, cases=len(rows), sources=hashes,
                  trace_sha256=sha256(trace), vectors_sha256=sha256(out/'vectors.txt'),
                  scope='Standalone FP32 square reduction against pinned Torch sum; every aligned '
                        'length 8..6912, 155 full-model hidden rows, zero/constant rows, input stalls, '
                        'busy command rejection and active reset. Not vector integration or hardware deployment.')
    (out/'results.json').write_text(json.dumps(record, indent=2)+'\n')


if __name__ == '__main__':
    main()
