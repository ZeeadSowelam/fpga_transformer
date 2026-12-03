"""Generate real tokens from the full packed model through public AXI-Lite control.

The whole 2 GB reservation (model image, KV cache, scratch) is one simulated
memory; generation runs embedding, all 30 decoder layers, final norm and the
LM head, and each generated token is checked against the CPU reference
(build/reference/full_model, from tools.model_reference).

Default prompt [128000, 9906] with two generated tokens: the reference predicts
11, and with 11 appended the reference's own next prefix predicts 358.
Needs build/model (tools.pack_model) and build/reference/full_model. Expect hours.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

import numpy as np

from tools.fetch_model import sha256
from tools.model_spec import ROOT

# Same compile list as tools.sim_layer --control.
CONTROL_SOURCES = ['rtl/' + n for n in (
    'bitnet_board_pkg.sv bitnet_model_pkg.sv bitnet_layer_pkg.sv kv_cache_controller.sv '
    'multihead_attention_controller.sv layer_controller.sv bitnet_float_pkg.sv bitnet_fp32_pkg.sv '
    'fp32_divide.sv fp32_sqrt.sv fp32_cascade_sum.sv bf16_vector_core.sv bitnet_rope_pkg.sv '
    'rope_coefficients.sv bf16_rope_pair.sv rope_head_engine.sv axi_read_stream.sv axi_write_stream.sv '
    'vector_dma.sv fp32_fma.sv fp32_exp_negative.sv bf16_attention_score.sv attention_qk_engine.sv '
    'softmax_row_engine.sv attention_probability_engine.sv attention_weighted_v.sv attention_head_engine.sv '
    'attention_dma.sv bf16_quant_params.sv bf16_quant_element.sv bf16_quantizer.sv bf16_mul.sv '
    'bf16_projection_scale.sv ternary_dot.sv ternary_matvec.sv matvec_dma.sv radix3_decode.sv '
    'radix3_matvec.sv attention_group_qk.sv attention_group_v.sv attention_group_head.sv '
    'attention_group_dma.sv quantized_activation_fanout.sv bf16_shared_quantizer.sv '
    'matvec_partition_controller.sv matvec_parallel_dma.sv ddr_test_engine.sv embedding_controller.sv '
    'decoder_controller.sv decoder_engine.sv lm_head_round.sv lm_head_dot.sv lm_head_stream_dot.sv '
    'lm_head_engine.sv lm_head_dma.sv lm_head_partition_controller.sv lm_head_parallel_dma.sv '
    'generation_controller.sv axi_bandwidth_monitor.sv bitnet_control.sv').split()] + \
    ['tests/axi_test_memory.sv', 'tests/axi_multiport_test_memory.sv']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--mvm-ports', type=int, choices=(2, 4, 16, 32), default=4)
    parser.add_argument('--group-heads', type=int, choices=(1, 2, 4), default=2)
    parser.add_argument('--no-shared-quant', action='store_true')
    parser.add_argument('--prompt-len', type=int, default=2, help='Prompt = first N reference tokens')
    parser.add_argument('--tokens', type=int, default=2, help='Tokens to generate')
    parser.add_argument('--vivado-bin', type=Path,
                        default=Path(os.environ.get('VIVADO_BIN', '/tools/Xilinx/2025.2/Vivado/bin')))
    args = parser.parse_args()
    shared = not args.no_shared_quant
    ref = json.loads((ROOT / 'build/reference/full_model/results.json').read_text())
    tokens, nexts = ref['tokens'], ref['streamed_next_token_ids']
    if not ref.get('passed') or not 1 <= args.prompt_len or args.prompt_len + args.tokens - 1 > len(tokens):
        raise SystemExit('Prompt/tokens must stay inside the reference token sequence')
    prompt = tokens[:args.prompt_len]
    expected = nexts[args.prompt_len - 1:args.prompt_len - 1 + args.tokens]
    # Generated tokens are only checkable while they equal the reference's teacher-forced tokens.
    for i in range(args.tokens - 1):
        if expected[i] != tokens[args.prompt_len + i]:
            raise SystemExit(f'Generated token {i} ({expected[i]}) leaves the reference sequence; shorten --tokens')
    manifest = json.loads((ROOT / 'build/model/manifest.json').read_text())
    out = ROOT / f'build/full_token_sim-mvm{args.mvm_ports}-group{args.group_heads}' \
        f'{"-shared" if shared else ""}'
    out.mkdir(parents=True, exist_ok=True)
    (out / 'results.json').unlink(missing_ok=True)
    image, stamp = out / 'model_be.bin', out / 'model_be.sha256'
    if not image.exists() or not stamp.exists() or stamp.read_text() != manifest['image_sha256']:
        data = np.fromfile(ROOT / 'build/model/model.bin', dtype=np.uint8)
        data.reshape(-1, 16)[:, ::-1].tofile(image)  # byte-reverse each 16-byte beat for $fread
        stamp.write_text(manifest['image_sha256'])
    (out / 'prompt.hex').write_text(''.join(f'{t:08x}\n' for t in prompt))
    (out / 'expected.hex').write_text(''.join(f'{t:08x}\n' for t in expected))
    sources = CONTROL_SOURCES + ['tests/full_token_tb.sv']
    for name in ['rope_frequency.mem', 'rope_atan.mem', 'quant_scale.mem', 'quant_coeff.mem']:
        (out / name).write_bytes((ROOT / 'rtl' / name).read_bytes())
    hashes = {p: sha256(ROOT / p) for p in sources + ['tools/sim_full_token.py']}
    defines = ['-d', 'BITNET_CHANNEL_PORTS'] if args.mvm_ports >= 8 else []
    log = (out / 'sim.log').open('w')
    print(f'prompt {prompt}, expecting {expected}; log {out / "sim.log"}', flush=True)
    output = ''
    for command in [['xvlog', '--sv', '-i', str(ROOT / 'tests'), *defines, *[str(ROOT / p) for p in sources]],
                    ['xelab', 'full_token_tb', '-generic_top', f'GROUP_HEADS={args.group_heads}',
                     '-generic_top', f'MVM_PORTS={args.mvm_ports}', '-generic_top', f'SHARED_QUANT={int(shared)}',
                     '-s', 'token_sim', '--timescale', '1ns/1ps'],
                    ['xsim', 'token_sim', '-runall', '-testplusarg', f'PROMPT_LEN={len(prompt)}',
                     '-testplusarg', f'MAX_TOKENS={args.tokens}']]:
        process = subprocess.Popen([str(args.vivado_bin / command[0]), *command[1:]], cwd=out,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        text = []
        for line in process.stdout:  # stream so progress is visible in sim.log while it runs
            log.write(line); log.flush(); text.append(line)
            if line.startswith(('PROGRESS', 'TOKEN', 'LOADED', 'PASS', 'Fatal', 'ERROR', 'COUNT', 'CYCLES', 'STOP')):
                print(line, end='', flush=True)
        process.wait()
        output = ''.join(text)
        if process.returncode or 'Fatal:' in output or 'FATAL' in output:
            raise SystemExit(f'{command[0]} failed')
    passed = re.search(r'PASS: (\d+) generated tokens', output)
    if not passed:
        raise SystemExit('Generation did not complete')
    if any(sha256(ROOT / p) != h for p, h in hashes.items()):
        raise SystemExit('Simulation sources changed during the run')
    record = dict(passed=True, mvm_ports=args.mvm_ports, group_heads=args.group_heads, shared_quant=shared,
                  prompt=prompt, expected=expected,
                  generated=[int(t) for t in re.findall(r'TOKEN: (\d+)', output)],
                  operation_cycles=int(re.search(r'CYCLES: (\d+)', output)[1]),
                  progress=re.findall(r'PROGRESS: .*', output), sources=hashes,
                  scope='Full packed model through public AXI-Lite generation in simulation; one shared memory '
                        'model with stalls, not DDR/HBM timing and not hardware')
    (out / 'results.json').write_text(json.dumps(record, indent=2) + '\n')


if __name__ == '__main__':
    main()
