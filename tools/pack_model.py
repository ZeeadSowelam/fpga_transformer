#!/usr/bin/env python3
"""Pack the pinned Microsoft checkpoint into a relocatable accelerator DDR image."""
import argparse
import hashlib
import json
from pathlib import Path
import struct

import numpy as np

from tools.fetch_model import sha256
from tools.model_spec import ROOT, MODEL_ABI, config, layout, sv_package, layer_sv_package, validate_header
from tools.model_image import image_header
from tools.radix3 import pack_codes


def read_header(path):
    with path.open('rb') as f:
        size_bytes = f.read(8)
        if len(size_bytes) != 8:
            raise ValueError('Truncated safetensors header')
        size, = struct.unpack('<Q', size_bytes)
        if not 2 <= size <= 16 * 1024**2:
            raise ValueError('Invalid safetensors header length')
        return json.loads(f.read(size)), size + 8


def repack_ternary(source):
    """HF packs four output-row planes; hardware packs four consecutive columns.

    Both formats encode -1,0,+1 as 0,1,2; low bits hold the first weight.
    Codes 3 are invalid. Work one matrix at a time, preserving exact values.
    """
    if source.ndim != 2 or source.shape[1] % 4 or source.dtype != np.uint8:
        raise ValueError('Expected U8 matrix with column count divisible by four')
    rows, cols = source.shape
    output = np.empty((rows * 4, cols // 4), dtype=np.uint8)
    for plane in range(4):
        codes = (source >> (2 * plane)) & 3
        if np.any(codes == 3):
            raise ValueError('Reserved ternary code 3 in checkpoint')
        groups = codes.reshape(rows, cols // 4, 4)
        output[plane * rows:(plane + 1) * rows] = (
            groups[:, :, 0] | (groups[:, :, 1] << 2) |
            (groups[:, :, 2] << 4) | (groups[:, :, 3] << 6))
    return output


def unpack_hardware(packed):
    return np.stack([(packed >> (2 * i)) & 3 for i in range(4)], axis=-1).reshape(
        packed.shape[0], -1).astype(np.int8) - 1


def repack_radix3(source):
    """Encode checkpoint row planes as padded five-trit output rows."""
    if source.ndim != 2 or source.dtype != np.uint8:
        raise ValueError('Expected a U8 checkpoint matrix')
    return np.concatenate([pack_codes((source>>(2*plane))&3) for plane in range(4)])


def pack(source, output, abi_version=MODEL_ABI):
    cfg = config()
    lock = json.loads((ROOT / 'model/source.lock.json').read_text())
    checkpoint = next(f for f in lock['files'] if f['name'] == 'model.safetensors')
    if source.stat().st_size != checkpoint['bytes'] or sha256(source) != checkpoint['sha256']:
        raise ValueError('Checkpoint does not match model/source.lock.json')
    header, data_start = read_header(source)
    payload_size = validate_header(header, cfg)
    if data_start + payload_size != source.stat().st_size:
        raise ValueError('Safetensors payload length mismatch')
    manifest = layout(cfg,abi_version=abi_version)
    manifest['source'] = lock
    manifest['config'] = cfg
    output.mkdir(parents=True, exist_ok=True)
    partial = output / 'model.bin.partial'
    try:
        with source.open('rb') as src, partial.open('wb') as dst:
            dst.truncate(manifest['model_bytes'])
            # LE header: magic, ABI, tensor count, image bytes, KV offset, KV bytes.
            dst.write(image_header(manifest))
            for tensor in manifest['tensors']:
                entry = header[tensor['name']]
                src.seek(data_start + entry['data_offsets'][0])
                dst.seek(tensor['offset'])
                digest = hashlib.sha256()
                if tensor['format'] in ('ternary_u2_rowmajor','ternary_radix3_5_rowmajor'):
                    data = src.read(entry['data_offsets'][1]-entry['data_offsets'][0])
                    matrix = np.frombuffer(data, dtype=np.uint8).reshape(entry['shape'])
                    data = (repack_radix3(matrix) if abi_version==2 else repack_ternary(matrix)).tobytes()
                    dst.write(data)
                    digest.update(data)
                else:
                    remaining = tensor['bytes']
                    while remaining:
                        data = src.read(min(remaining, 8 * 1024**2))
                        if not data:
                            raise ValueError('Truncated tensor')
                        dst.write(data)
                        digest.update(data)
                        remaining -= len(data)
                tensor['sha256'] = digest.hexdigest()
        manifest['image_sha256'] = sha256(partial)
        partial.replace(output / 'model.bin')
        (output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        (output / 'bitnet_model_pkg.sv').write_text(sv_package(cfg, manifest))
        (output / 'bitnet_layer_pkg.sv').write_text(layer_sv_package(cfg, manifest))
        print(f'Packed {len(manifest["tensors"])} tensors; model {manifest["model_bytes"]:,} bytes; '
              f'model/KV/scratch {manifest["used_bytes"]:,} / {manifest["region_bytes"]:,} bytes')
    finally:
        partial.unlink(missing_ok=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=ROOT / '.cache/model/model.safetensors')
    parser.add_argument('--output', type=Path, default=ROOT / 'build/model')
    parser.add_argument('--abi-version',type=int,choices=(1,2),default=MODEL_ABI)
    args = parser.parse_args()
    pack(args.source, args.output,args.abi_version)
