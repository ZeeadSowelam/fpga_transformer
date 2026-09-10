#!/usr/bin/env python3
"""Hardware fixtures: packed image weights plus independent HF integer results."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import numpy as np
from tools.fetch_model import sha256
from tools.model_spec import ROOT, config, validate_header
from tools.pack_model import read_header
from tools.numerical import bf16_bits, bf16_float, projection


def generate(checkpoint, image, manifest_path, output, reference=None):
    lock = json.loads((ROOT/'model/source.lock.json').read_text())
    locked = next(f for f in lock['files'] if f['name']=='model.safetensors')
    if checkpoint.stat().st_size != locked['bytes'] or sha256(checkpoint) != locked['sha256']:
        raise ValueError('Checkpoint differs from the pinned source')
    header,start = read_header(checkpoint)
    validate_header(header,config())
    manifest = json.loads(manifest_path.read_text())
    rng = np.random.default_rng(260128)
    output.mkdir(parents=True,exist_ok=True)
    records = []
    trace = None
    reference_record = None
    if reference is not None:
        reference_record=json.loads((reference/'results.json').read_text())
        if (not reference_record['passed'] or reference_record['layer']!=0 or
            reference_record['checkpoint_sha256']!=locked['sha256'] or
            reference_record['reference_revision']!=lock['reference_revision'] or
            sha256(reference/'layer_vectors.npz')!=reference_record['vectors_sha256']):
            raise ValueError('Reference trace provenance mismatch; regenerate the layer reference')
        trace=np.load(reference/'layer_vectors.npz',allow_pickle=False)

    def emit(name,cols,rows,activation,weights,expected,errors=0,tensor=None,int16=False,token=None,
             bf16_output=False,shift=0,scale=0):
        if len(activation)!=cols*(1+int16) or len(weights)!=rows*cols//4 or len(expected)!=rows:
            raise ValueError('Fixture geometry mismatch')
        path=output/(name+'.bin')
        path.write_bytes(struct.pack('<8s8I',b'BNTMVM3\0',cols,rows,len(activation),len(weights),errors,
                                    int(int16)|(int(bf16_output)<<1),shift&511,scale)+
                         activation+weights+np.asarray(expected,dtype='<i4').tobytes())
        records.append(dict(file=path.name,tensor=tensor,cols=cols,rows=rows,errors=errors,
                            activation_bits=16 if int16 else 8,reference_token=token,
                            output_bits=16 if bf16_output else 32,shift=shift,weight_scale_bits=scale,
                            bytes=path.stat().st_size,sha256=sha256(path)))

    with checkpoint.open('rb') as source,image.open('rb') as packed:
        for tensor in manifest['tensors']:
            name=tensor['name']
            if tensor['format']!='ternary_u2_rowmajor' or '.layers.0.' not in name:
                continue
            entry=header[name]; quarter,cols=entry['shape']; rows=quarter*4
            activation=rng.integers(-128,128,size=cols,dtype=np.int16).astype(np.int8)
            source.seek(start+entry['data_offsets'][0])
            hf=np.frombuffer(source.read(tensor['bytes']),dtype=np.uint8).reshape(quarter,cols)
            expected=[]
            for plane in range(4):
                codes=(hf>>(2*plane))&3
                if np.any(codes==3): raise ValueError('Invalid checkpoint trit')
                expected.extend(((codes.astype(np.int32)-1)@activation.astype(np.int32)).tolist())
            packed.seek(tensor['offset']); weights=packed.read(tensor['bytes'])
            if hashlib.sha256(weights).hexdigest()!=tensor['sha256']:
                raise ValueError('Packed tensor hash mismatch')
            emit(name.replace('.','_'),cols,rows,activation.tobytes(),weights,expected,tensor=name)
            if trace is not None:
                module=name.removeprefix('model.layers.0.').removesuffix('.weight')
                signed=np.concatenate([((hf>>(2*plane))&3).astype(np.int8)-1 for plane in range(4)])
                scale_entry=header[name+'_scale']
                source.seek(start+scale_entry['data_offsets'][0])
                scale=bf16_float(np.frombuffer(source.read(2),dtype='<u2'))[0]
                activations=bf16_float(trace[module+'.input']).reshape(-1,cols)
                outputs=trace[module+'.output'].reshape(-1,rows)
                if len(activations)!=len(reference_record['tokens']):
                    raise ValueError('Reference token count mismatch')
                for token,(a,want) in enumerate(zip(activations,outputs)):
                    predicted,detail=projection(a,signed,scale)
                    key=f'{module}.token{token}'
                    if (not np.array_equal(bf16_bits(predicted),want) or
                        not np.array_equal(detail['accumulators'],trace[key+'.accumulators']) or
                        not np.array_equal(detail['coefficients'],trace[key+'.coefficients']) or
                        detail['shift']!=trace[key+'.shift']):
                        raise ValueError('Independent projection differs from the pinned BF16 trace')
                    emit(name.replace('.','_')+f'_shared_token{token}',cols,rows,
                         detail['coefficients'].astype('<i2').tobytes(),weights,detail['accumulators'],
                         tensor=name,int16=True,token=token)
                    emit(name.replace('.','_')+f'_bf16_token{token}',cols,rows,
                         detail['coefficients'].astype('<i2').tobytes(),weights,want,
                         tensor=name,int16=True,token=token,bf16_output=True,
                         shift=detail['shift'],scale=int(bf16_bits(scale)))
    if sum(r['activation_bits']==8 for r in records)!=7: raise ValueError('Expected seven layer-zero projections')
    # A partial result beat and the -128 negation extreme, then reserved code 3.
    emit('partial_rows_int8_min',64,5,bytes([128])*64,bytes(5*16),[8192]*5)
    emit('invalid_trit',64,1,bytes([128])*64,bytes([255])*16,[0],errors=64)
    emit('partial_rows_int16_min',64,5,np.full(64,-32768,dtype='<i2').tobytes(),bytes(5*16),[2097152]*5,int16=True)
    emit('int16_max_columns',6912,3,np.full(6912,-32768,dtype='<i2').tobytes(),bytes(3*6912//4),[226492416]*3,int16=True)
    emit('invalid_trit_int16',64,1,np.full(64,-32768,dtype='<i2').tobytes(),bytes([255])*16,[0],errors=64,int16=True)
    one=np.zeros(64,dtype='<i2'); one[0]=1
    emit('bf16_subnormal',64,9,one.tobytes(),bytes([0xaa])*(9*16),[1]*9,
         int16=True,bf16_output=True,shift=-133,scale=0x3f80)
    emit('bf16_negative_zero',64,5,bytes(128),bytes([0xaa])*(5*16),[0x8000]*5,
         int16=True,bf16_output=True,scale=0xbf80)
    emit('bf16_overflow',6912,3,np.full(6912,-32768,dtype='<i2').tobytes(),bytes(3*6912//4),[0x7f80]*3,
         errors=128,int16=True,bf16_output=True,shift=113,scale=0x3f80)
    tie=np.zeros(1024,dtype='<i2'); quotient,remainder=divmod(16842753,32767)
    tie[:quotient]=32767; tie[quotient]=remainder
    emit('bf16_integer_rounding_tie',1024,5,tie.tobytes(),bytes([0xaa])*(5*256),[0x4b80]*5,
         int16=True,bf16_output=True,scale=0x3f80)
    emit('bf16_invalid_trit_nan',64,5,bytes(128),bytes([255])*(5*16),[0x7fc0]*5,
         errors=192,int16=True,bf16_output=True,scale=0x7f80)
    result=dict(checkpoint_sha256=locked['sha256'],packed_image_sha256=manifest['image_sha256'],
                reference_vectors_sha256=reference_record['vectors_sha256'] if reference_record else None,fixtures=records)
    (output/'manifest.json').write_text(json.dumps(result,indent=2)+'\n')
    print(f'PASS: {len(records)} hardware matrices, {sum(r["rows"] for r in records)} rows')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--checkpoint',type=Path,default=ROOT/'.cache/model/model.safetensors')
    parser.add_argument('--image',type=Path,default=ROOT/'build/model/model.bin')
    parser.add_argument('--manifest',type=Path,default=ROOT/'build/model/manifest.json')
    parser.add_argument('--output',type=Path,default=ROOT/'build/matvec_fixtures')
    parser.add_argument('--reference',type=Path,help='Verified layer-0 trace directory; add shared-int16 projections for every token')
    args=parser.parse_args()
    generate(args.checkpoint,args.image,args.manifest,args.output,args.reference)


if __name__=='__main__':
    main()
