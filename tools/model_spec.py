"""Target tensor contract and relocatable accelerator DDR layout, version 1."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ALIGNMENT = 4096
REGION_BYTES = 2 * 1024**3


def config():
    data = (ROOT / 'model/config.json').read_bytes()
    lock = json.loads((ROOT / 'model/source.lock.json').read_text())
    expected = next(f for f in lock['files'] if f['name'] == 'config.json')
    if hashlib.sha256(data).hexdigest() != expected['sha256']:
        raise ValueError('Model configuration does not match source.lock.json')
    return json.loads(data)


def align(n):
    return (n + ALIGNMENT - 1) // ALIGNMENT * ALIGNMENT


def tensor_contract(cfg):
    """Yield (checkpoint name, source dtype, logical shape, storage format)."""
    h, f = cfg['hidden_size'], cfg['intermediate_size']
    k = cfg['num_key_value_heads'] * (h // cfg['num_attention_heads'])
    yield 'model.embed_tokens.weight', 'BF16', [cfg['vocab_size'], h], 'bf16_le'
    for layer in range(cfg['num_hidden_layers']):
        prefix = f'model.layers.{layer}.'
        for name, size in [('input_layernorm', h), ('post_attention_layernorm', h),
                           ('self_attn.attn_sub_norm', h), ('mlp.ffn_sub_norm', f)]:
            yield prefix + name + '.weight', 'BF16', [size], 'bf16_le'
        for name, rows, cols in [('self_attn.q_proj', h, h), ('self_attn.k_proj', k, h),
                                 ('self_attn.v_proj', k, h), ('self_attn.o_proj', h, h),
                                 ('mlp.gate_proj', f, h), ('mlp.up_proj', f, h),
                                 ('mlp.down_proj', h, f)]:
            yield prefix + name + '.weight_scale', 'BF16', [1], 'bf16_le'
            yield prefix + name + '.weight', 'U8', [rows, cols], 'ternary_u2_rowmajor'
    yield 'model.norm.weight', 'BF16', [h], 'bf16_le'


def validate_header(header, cfg):
    expected = set()
    for name, dtype, shape, fmt in tensor_contract(cfg):
        expected.add(name)
        source_shape = [shape[0] // 4, shape[1]] if fmt == 'ternary_u2_rowmajor' else shape
        if fmt == 'ternary_u2_rowmajor' and (shape[0] % 4 or shape[1] % 4):
            raise ValueError(f'Unaligned ternary matrix: {name}')
        actual = header.get(name, {})
        if actual.get('dtype') != dtype or actual.get('shape') != source_shape:
            raise ValueError(f'Checkpoint tensor mismatch: {name}: {actual}')
    if set(header) - {'__metadata__'} != expected:
        raise ValueError('Unexpected or missing checkpoint tensors')
    # Reject overlapping, gapped, negative, or incorrectly sized payload ranges.
    end = 0
    for name, entry in sorted(((n, e) for n, e in header.items() if n != '__metadata__'),
                              key=lambda item: item[1]['data_offsets'][0]):
        elements = 1
        for dim in entry['shape']:
            elements *= dim
        size = elements * (2 if entry['dtype'] == 'BF16' else 1)
        if entry['data_offsets'] != [end, end + size]:
            raise ValueError(f'Invalid checkpoint payload range: {name}')
        end += size
    return end


def layout(cfg=None):
    cfg = config() if cfg is None else cfg
    tensors, offset = [], ALIGNMENT  # first page: image header
    for name, dtype, shape, fmt in tensor_contract(cfg):
        elements = 1
        for dim in shape:
            elements *= dim
        size = elements // 4 if fmt == 'ternary_u2_rowmajor' else elements * 2
        tensors.append(dict(name=name, offset=offset, bytes=size, shape=shape, format=fmt))
        offset = align(offset + size)
    model_bytes = offset
    hd = cfg['hidden_size'] // cfg['num_attention_heads']
    kv_shape = [cfg['num_hidden_layers'], 2, cfg['num_key_value_heads'],
                cfg['max_position_embeddings'], hd]
    kv_bytes = 2
    for dim in kv_shape:
        kv_bytes *= dim
    kv = dict(offset=offset, bytes=kv_bytes, shape=kv_shape, format='bf16_le',
              axes=['layer', 'key_or_value', 'kv_head', 'position', 'head_element'])
    offset = align(offset + kv_bytes)
    # Explicit scratch reservation; the compute engine will refine its sublayout.
    scratch = dict(offset=offset, bytes=16 * 1024**2)
    used = offset + scratch['bytes']
    if used > REGION_BYTES:
        raise ValueError('Model and KV cache exceed accelerator DDR reservation')
    return dict(abi_version=1, alignment=ALIGNMENT, region_bytes=REGION_BYTES,
                address_mode='relative_to_runtime_ddr_base', model_bytes=model_bytes,
                used_bytes=used, tensors=tensors, kv_cache=kv, scratch=scratch,
                aliases={'lm_head.weight': 'model.embed_tokens.weight'})


def sv_package(cfg, memory):
    values = dict(N_LAYERS=cfg['num_hidden_layers'], HIDDEN_DIM=cfg['hidden_size'],
                  FFN_DIM=cfg['intermediate_size'], N_HEADS=cfg['num_attention_heads'],
                  N_KV_HEADS=cfg['num_key_value_heads'],
                  HEAD_DIM=cfg['hidden_size'] // cfg['num_attention_heads'],
                  VOCAB_SIZE=cfg['vocab_size'], MAX_CONTEXT_LEN=cfg['max_position_embeddings'],
                  TOKEN_W=32, MODEL_BYTES=memory['model_bytes'],
                  KV_OFFSET=memory['kv_cache']['offset'], KV_BYTES=memory['kv_cache']['bytes'],
                  SCRATCH_OFFSET=memory['scratch']['offset'], DDR_USED_BYTES=memory['used_bytes'])
    return ('// Generated by tools.pack_model; do not edit.\npackage bitnet_model_pkg;\n' +
            ''.join(f'    localparam int {k} = {v};\n' for k, v in values.items()) +
            'endpackage\n')
