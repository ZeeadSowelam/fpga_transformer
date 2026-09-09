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


def generate(checkpoint, image, manifest_path, output):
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

    def emit(name,cols,rows,activation,weights,expected,errors=0,tensor=None):
        if len(activation)!=cols or len(weights)!=rows*cols//4 or len(expected)!=rows:
            raise ValueError('Fixture geometry mismatch')
        path=output/(name+'.bin')
        path.write_bytes(struct.pack('<8s6I',b'BNTMVM1\0',cols,rows,cols,len(weights),errors,0)+
                         activation+weights+np.asarray(expected,dtype='<i4').tobytes())
        records.append(dict(file=path.name,tensor=tensor,cols=cols,rows=rows,errors=errors,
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
    if len(records)!=7: raise ValueError('Expected seven layer-zero projections')
    # A partial result beat and the -128 negation extreme, then reserved code 3.
    emit('partial_rows_int8_min',64,5,bytes([128])*64,bytes(5*16),[8192]*5)
    emit('invalid_trit',64,1,bytes([128])*64,bytes([255])*16,[0],errors=64)
    result=dict(checkpoint_sha256=locked['sha256'],packed_image_sha256=manifest['image_sha256'],
                fixtures=records)
    (output/'manifest.json').write_text(json.dumps(result,indent=2)+'\n')
    print(f'PASS: {len(records)} hardware matrices, {sum(r["rows"] for r in records)} rows')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--checkpoint',type=Path,default=ROOT/'.cache/model/model.safetensors')
    parser.add_argument('--image',type=Path,default=ROOT/'build/model/model.bin')
    parser.add_argument('--manifest',type=Path,default=ROOT/'build/model/manifest.json')
    parser.add_argument('--output',type=Path,default=ROOT/'build/matvec_fixtures')
    args=parser.parse_args()
    generate(args.checkpoint,args.image,args.manifest,args.output)


if __name__=='__main__':
    main()
