"""Exhaustively verify PL RoPE coefficient generation against pinned PyTorch."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
from types import SimpleNamespace
import torch
from tools.model_spec import ROOT,config
from tools.reference_oracle import definitions


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--vivado-bin',type=Path,
                        default=Path(os.environ.get('VIVADO_BIN','/tools/Xilinx/2025.2/Vivado/bin')))
    args=parser.parse_args()
    output=ROOT/'build/rope_coefficients_sim';output.mkdir(parents=True,exist_ok=True)
    (output/'results.json').unlink(missing_ok=True)
    torch.set_num_threads(1)
    rope=definitions()['BitNetRotaryEmbedding'](SimpleNamespace(**config()))
    cos,sin=rope(torch.zeros((1,4096,1),dtype=torch.bfloat16),torch.arange(4096)[None])
    c=cos[0,:,:64].contiguous().view(torch.uint16).numpy().reshape(-1)
    s=sin[0,:,:64].contiguous().view(torch.uint16).numpy().reshape(-1)
    (output/'coefficients.hex').write_text(''.join(f'{int(y):04x}{int(x):04x}\n' for x,y in zip(c,s)))
    for name in ['rope_frequency.mem','rope_atan.mem']:
        shutil.copyfile(ROOT/'rtl'/name,output/name)
    sources=['rtl/bitnet_float_pkg.sv','rtl/bitnet_fp32_pkg.sv','rtl/bitnet_rope_pkg.sv',
             'rtl/rope_coefficients.sv','tests/rope_coefficients_tb.sv']
    for command in [
        ['xvlog','--sv',*[str(ROOT/p) for p in sources]],
        ['xelab','rope_coefficients_tb','-s','coefficients_sim'],
        ['xsim','coefficients_sim','-runall'],
    ]:
        result=subprocess.run([str(args.vivado_bin/command[0]),*command[1:]],cwd=output,
                              stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        print(result.stdout,end='',flush=True)
        if result.returncode or 'Fatal:' in result.stdout or 'FATAL' in result.stdout:
            raise SystemExit(f'{command[0]} failed')
        if command[0]=='xsim' and 'PASS:' not in result.stdout:
            raise SystemExit('Simulation did not complete')
    (output/'results.json').write_text(json.dumps(dict(passed=True,positions=4096,dimensions=64,
        coefficients=524288,torch=torch.__version__,deployed=False),indent=2)+'\n')


if __name__=='__main__':
    main()
