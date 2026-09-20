"""Run 80-term matvec against baseline integer/checkpoint vectors and tail cases."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import shutil
import numpy as np
from tools.model_spec import ROOT
from tools.fetch_model import sha256
from tools.matvec_vectors import generate
from tools.radix3 import pack_codes


def vectors(work,checkpoint,extra=True):
    metadata=generate(work,checkpoint)
    words=(work/'matvec_weights.hex').read_text().splitlines()
    cursor=0;packed_lines=[]
    for case in metadata['matrices']:
        rows,cols=case['rows'],case['cols']
        count=rows*cols//64
        raw=b''.join(int(word,16).to_bytes(16,'little') for word in words[cursor:cursor+count])
        cursor+=count
        old=np.frombuffer(raw,np.uint8).reshape(rows,-1)
        codes=np.stack([(old>>shift)&3 for shift in (0,2,4,6)],axis=-1).reshape(rows,cols)
        bad=codes==3
        if bad.any() and not bad.all(): raise ValueError('Fixture invalid-byte neutralization needs an independent updated oracle')
        packed=pack_codes(np.where(bad,1,codes).astype(np.uint8))
        if bad.any(): packed[:,:]=255
        raw=packed.tobytes()
        packed_lines.extend(f'{int.from_bytes(raw[i:i+16],"little"):032x}' for i in range(0,len(raw),16))
    if cursor!=len(words): raise ValueError('Unconsumed baseline weight vectors')
    (work/'matvec_weights.hex').write_text('\n'.join(packed_lines)+'\n')
    if not extra: return metadata
    rng=np.random.default_rng(8016)
    with (work/'matvec_cases.txt').open('a') as cases, (work/'matvec_core_activations.hex').open('a') as activations, \
         (work/'matvec_weights.hex').open('a') as weights, (work/'matvec_results.hex').open('a') as results:
        for int16 in (False,True):
            for cols in (16,80,96,144,176,640,6912):
                rows=3
                a=rng.integers(-32768 if int16 else -128,32768 if int16 else 128,cols,dtype=np.int32).astype('<i2' if int16 else 'i1')
                codes=rng.integers(0,3,(rows,cols),dtype=np.uint8)
                packed=pack_codes(codes)
                expected=(codes.astype(np.int64)-1)@a.astype(np.int64)
                cases.write(f'{cols} {rows} 0 0 0 {int(int16)} 0 0 0 0 0\n')
                for file,data in [(activations,a.tobytes()),(weights,packed.tobytes())]:
                    for i in range(0,len(data),16): file.write(f'{int.from_bytes(data[i:i+16],"little"):032x}\n')
                for value in expected: results.write(f'{int(value)&0xffffffff:08x}\n')
                metadata['cases']+=1;metadata['rows']+=rows
                metadata['matrices'].append(dict(name='radix3_tail',rows=rows,cols=cols,int16=int16))
        # Nonzero padding must raise an error even with zero activations/results.
        cases.write('16 1 8 0 0 0 0 0 0 0 0\n')
        activations.write('0'*32+'\n')
        weights.write('00'+'79'*15+'\n');results.write('00000000\n')
        metadata['cases']+=1;metadata['rows']+=1
        metadata['matrices'].append(dict(name='nonzero_padding',rows=1,cols=16))
    return metadata


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dma',action='store_true')
    args=parser.parse_args()
    work=ROOT/('build/radix3-dma-sim' if args.dma else 'build/radix3-matvec-sim');work.mkdir(parents=True,exist_ok=True)
    receipt=work/'results.json';receipt.unlink(missing_ok=True)
    checkpoint=ROOT/'.cache/model/model.safetensors'
    lock=json.loads((ROOT/'model/source.lock.json').read_text())
    source_hash=next(x['sha256'] for x in lock['files'] if x['name']=='model.safetensors')
    if sha256(checkpoint)!=source_hash: raise ValueError('Checkpoint hash mismatch')
    names=['rtl/ternary_dot.sv','rtl/ternary_matvec.sv','rtl/radix3_decode.sv','rtl/radix3_matvec.sv']
    if args.dma:
        names += ['rtl/'+name for name in ['bitnet_float_pkg.sv','bf16_quant_params.sv','bf16_quant_element.sv',
                  'bf16_quantizer.sv','bf16_mul.sv','bf16_projection_scale.sv','bitnet_board_pkg.sv','bitnet_model_pkg.sv',
                  'axi_read_stream.sv','axi_write_stream.sv','matvec_dma.sv']]
        names += ['tests/axi_test_memory.sv']
    top='matvec_dma_tb' if args.dma else 'ternary_matvec_tb'
    names += [f'tests/{top}.sv']
    sources=list(names)
    names += ['tools/sim_radix3_matvec.py','tools/matvec_vectors.py','tools/radix3.py']
    if args.dma:
        for name in ['quant_scale.mem','quant_coeff.mem']:
            shutil.copyfile(ROOT/'rtl'/name,work/name)
            names.append('rtl/'+name)
    hashes={name:sha256(ROOT/name) for name in names}
    metadata=vectors(work,checkpoint,extra=not args.dma)
    vivado=Path(os.environ.get('VIVADO_BIN','/tools/Xilinx/2025.2/Vivado/bin'))
    log=''
    for command in [['xvlog','--sv',*[str(ROOT/name) for name in sources]],
                    ['xelab',top,'-generic_top','RADIX3=1','-s','radix3_matvec_sim'],
                    ['xsim','radix3_matvec_sim','-runall','-testplusarg',f'CASES={metadata["cases"]}']]:
        result=subprocess.run([str(vivado/command[0]),*command[1:]],cwd=work,
                              stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        log+=result.stdout;print(result.stdout,end='',flush=True)
        (work/'simulation.log').write_text(log)
        if result.returncode or 'Fatal:' in result.stdout or 'FATAL' in result.stdout: raise RuntimeError(f'{command[0]} failed')
        if command[0]=='xsim' and 'PASS:' not in result.stdout: raise RuntimeError('No completion')
    if any(sha256(ROOT/name)!=value for name,value in hashes.items()): raise RuntimeError('Sources changed')
    receipt.write_text(json.dumps(dict(passed=True,**metadata,sources=hashes,checkpoint_sha256=source_hash,
                                      log_sha256=sha256(work/'simulation.log'),
                                      vectors={name:sha256(work/name) for name in ['matvec_cases.txt','matvec_core_activations.hex','matvec_weights.hex','matvec_results.hex']},
                                      scope=('Radix-3 projection DMA, BF16 quantization/scaling, DDR model faults/bounds/canaries; no board integration' if args.dma else
                                             '80-term integer matvec core with radix-3 weights, signed int8/int16 and checkpoint-derived inputs; no DMA/scaling or board integration')),indent=2)+'\n')


if __name__=='__main__': main()
