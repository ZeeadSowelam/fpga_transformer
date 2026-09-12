"""Exercise query reuse, cached K streaming, and causal score framing in RTL."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import numpy as np
import torch
from tools.attention_reference import rotate
from tools.numerical import bf16_bits, bf16_float
from tools.fetch_model import sha256
from tools.model_spec import ROOT


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference',type=Path,default=ROOT/'build/reference/layer0_norm')
    parser.add_argument('--vivado-bin',type=Path,
                        default=Path(os.environ.get('VIVADO_BIN','/tools/Xilinx/2025.2/Vivado/bin')))
    args=parser.parse_args()
    torch.set_num_threads(1)
    rng=np.random.default_rng(4096128)
    cases=[]
    for length,position,flags in [(1,0,0),(5,0,0),(17,8,0),(128,127,0),
                                  (4096,4095,0),(4096,0,0),
                                  (5,4,1),(5,4,2),(5,4,4),(5,4,8)]:
        q=bf16_bits(rng.normal(size=128).astype(np.float32))
        k=bf16_bits(rng.normal(size=(length,128)).astype(np.float32))
        cases.append((q,k,position,flags,False))
    q=np.full(128,0x3f80,dtype=np.uint16); q[7]=0x7fc1
    cases.append((q,np.full((2,128),0x3f80,dtype=np.uint16),0,0,False))
    source=args.reference/'layer_vectors.npz'
    record=json.loads((args.reference/'results.json').read_text())
    if not record['passed'] or sha256(source)!=record['vectors_sha256']:
        raise ValueError('Reference trace provenance mismatch')
    with np.load(source) as trace:
        def heads(name):
            x=trace['self_attn.'+name+'_proj.output'][0]
            return x.reshape(len(x),-1,128).transpose(1,0,2)
        q=rotate(heads('q'),trace['rope_cos'][0],trace['rope_sin'][0])
        k=rotate(heads('k'),trace['rope_cos'][0],trace['rope_sin'][0])
    for h in (0,7,19):
        for position in (0,4): cases.append((q[h,position],k[h//4],position,0,True))
    out=ROOT/'build/attention_qk_sim'; out.mkdir(parents=True,exist_ok=True)
    commands=[]; q_beats=[]; k_beats=[]; scores=[]; metadata=[]
    def pack(bits):
        return [sum(int(v)<<(16*j) for j,v in enumerate(row)) for row in bits.reshape(-1,8)]
    for q,k,position,flags,checkpoint in cases:
        qf,kf=bf16_float(q),bf16_float(k)
        total=np.zeros(len(k),dtype=np.float32)
        nonfinite=not np.isfinite(qf).all() or not np.isfinite(kf).all()
        with np.errstate(all='ignore'):
            for column in range(128):
                product=qf[column]*kf[:,column]
                total=(total+product).astype(np.float32)
                nonfinite|=not np.isfinite(product).all() or not np.isfinite(total).all()
            dot=bf16_bits(total)
            result=bf16_bits(bf16_float(dot)*np.float32(128**-0.5))
        nonfinite|=bool(np.any((result&0x7f80)==0x7f80))
        if checkpoint:
            expected=(torch.from_numpy(qf).to(torch.bfloat16) @
                      torch.from_numpy(kf).to(torch.bfloat16).T)*(128**-0.5)
            if not np.array_equal(result,expected.view(torch.uint16).numpy()):
                raise ValueError('Checkpoint score arithmetic mismatch')
        result[np.arange(len(k))>position]=0xff7f
        errors=(2 if flags else 0)|(4 if nonfinite else 0)
        commands.append(len(k)|(position<<13)|(flags<<26)|(errors<<30))
        q_beats.extend(pack(q)); k_beats.extend(pack(k)); scores.extend(result)
        metadata.append(dict(tokens=len(k),position=position,marker_faults=flags,
                             expected_errors=errors,checkpoint=checkpoint))
    for name,values,width in [('commands',commands,9),('q',q_beats,32),('k',k_beats,32),('scores',scores,4)]:
        (out/(name+'.hex')).write_text(''.join(f'{int(value):0{width}x}\n' for value in values))
    sources=['rtl/bitnet_float_pkg.sv','rtl/bitnet_fp32_pkg.sv',
             'rtl/bf16_attention_score.sv','rtl/attention_qk_engine.sv','tests/attention_qk_tb.sv']
    for command in [
        ['xvlog','--sv',*[str(ROOT/p) for p in sources]],
        ['xelab','attention_qk_tb','-s','attention_qk_sim'],
        ['xsim','attention_qk_sim','-runall','-testplusarg',f'CASES={len(cases)}',
         '-testplusarg',f'TOKENS={len(scores)}'],
    ]:
        result=subprocess.run([str(args.vivado_bin/command[0]),*command[1:]],cwd=out,
                              stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        print(result.stdout,end='',flush=True)
        if result.returncode or 'Fatal:' in result.stdout or 'FATAL' in result.stdout:
            raise SystemExit(f'{command[0]} failed')
        if command[0]=='xsim' and 'PASS:' not in result.stdout:
            raise SystemExit('Simulation did not complete')
    record=dict(passed=True,commands=len(cases),scores=len(scores),records=metadata,
                reference_sha256=sha256(source),
                sources={p:sha256(ROOT/p) for p in sources+['tools/sim_attention_qk.py']})
    (out/'results.json').write_text(json.dumps(record,indent=2)+'\n')


if __name__=='__main__': main()
