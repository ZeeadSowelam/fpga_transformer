"""Generate the Vitis RTL-kernel files for the 16-channel U55C build.

usage: python -m tools.gen_u55c_kernel [--check]

Writes boards/u55c/vitis/:
  bitnet_u55c.sv        kernel top: ap_clk, ap_rst_n, s_axi_control, interrupt,
                        m_axi_ch00..ch15 (one per HBM pseudo-channel), m_axi_vec, m_axi_attn
  kernel.xml            user-managed RTL kernel description for package_xo
  package_kernel.tcl    Vivado batch script: IP-package the RTL and run package_xo
  connectivity.cfg      v++ --link config for the per-channel images: lane i enters the
                        HBM switch at port 16+i, next to its image in HBM[16+i], and can
                        still reach scratch and the KV cache in HBM[0..2]
  connectivity_global.cfg  every master -> HBM[0:31], switch ports chosen by v++ (fallback)

Per-channel images: tools.pack_model --channels 16 writes build/model/channelNN.bin and
the host loads channel i at CHANNEL_BASE + i*CHANNEL_STRIDE, the base of HBM[16+i]. The
contiguous model.bin, KV cache and scratch stay at HBM address 0 (HBM[0..2]).

The kernel is user-managed (no ap_ctrl_hs): bitnet_control already owns registers
0x00-0x1c, which ap_ctrl_hs would claim. Host code drives it with xrt::ip register
reads/writes, exactly as the KV260 PS code drives the AXI-Lite map today.
"""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'boards/u55c/vitis'
CHANNELS = 16
# Channel i's image starts at the base of pseudo-channel FIRST_IMAGE_PC+i, clear of
# the contiguous model, KV cache and scratch in HBM[0..2].
FIRST_IMAGE_PC, PC_BYTES = 16, 512 * 2**20
CHANNEL_BASE, CHANNEL_STRIDE = FIRST_IMAGE_PC * PC_BYTES, PC_BYTES
# VECTOR_LANES: vector core elements per cycle (bf16_vector_core_wide). WEIGHT_PREFETCH:
# per-lane matvec weight FIFO in beats (2 URAM per lane). HEAD_INT8: exact two-pass LM
# head; needs channel images packed with tools.pack_model --channels 16 --int8-head.
VECTOR_LANES, WEIGHT_PREFETCH, HEAD_INT8 = 4, 4096, 1
GENERICS = dict(GROUP_HEADS=2, MVM_PORTS=CHANNELS, SHARED_QUANT=1,
                CHANNEL_BASE=f"40'h{CHANNEL_BASE:x}", CHANNEL_STRIDE=f"40'h{CHANNEL_STRIDE:x}",
                VECTOR_LANES=VECTOR_LANES, WEIGHT_PREFETCH=WEIGHT_PREFETCH, HEAD_INT8=HEAD_INT8)
MUL_STYLE = 'lut'
KERNEL = 'bitnet_u55c'
# (field, width, direction from the master)
FIELDS = [('araddr', 40, 'o'), ('arlen', 8, 'o'), ('arsize', 3, 'o'), ('arburst', 2, 'o'), ('arid', 6, 'o'),
          ('arcache', 4, 'o'), ('arprot', 3, 'o'), ('arlock', 1, 'o'), ('arqos', 4, 'o'), ('arvalid', 1, 'o'),
          ('arready', 1, 'i'), ('rdata', 128, 'i'), ('rresp', 2, 'i'), ('rid', 6, 'i'), ('rlast', 1, 'i'),
          ('rvalid', 1, 'i'), ('rready', 1, 'o'), ('awaddr', 40, 'o'), ('awlen', 8, 'o'), ('awsize', 3, 'o'),
          ('awburst', 2, 'o'), ('awid', 6, 'o'), ('awcache', 4, 'o'), ('awprot', 3, 'o'), ('awlock', 1, 'o'),
          ('awqos', 4, 'o'), ('awvalid', 1, 'o'), ('awready', 1, 'i'), ('wdata', 128, 'o'),
          ('wstrb', 16, 'o'), ('wlast', 1, 'o'), ('wvalid', 1, 'o'), ('wready', 1, 'i'), ('bresp', 2, 'i'),
          ('bid', 6, 'i'), ('bvalid', 1, 'i'), ('bready', 1, 'o')]
SLAVE = [('awaddr', 16, 'i'), ('awprot', 3, 'i'), ('awvalid', 1, 'i'), ('awready', 1, 'o'), ('wdata', 32, 'i'),
         ('wstrb', 4, 'i'), ('wvalid', 1, 'i'), ('wready', 1, 'o'), ('bresp', 2, 'o'), ('bvalid', 1, 'o'),
         ('bready', 1, 'i'), ('araddr', 16, 'i'), ('arprot', 3, 'i'), ('arvalid', 1, 'i'), ('arready', 1, 'o'),
         ('rdata', 32, 'o'), ('rresp', 2, 'o'), ('rvalid', 1, 'o'), ('rready', 1, 'i')]
MASTERS = [f'ch{i:02d}' for i in range(CHANNELS)] + ['vec', 'attn']
# Sources in create_control_project.tcl order, with the U55C board package in place of rtl/'s.
RTL = ('bitnet_model_pkg.sv bitnet_channel_pkg.sv bitnet_float_pkg.sv bf16_mul.sv bf16_projection_scale.sv bf16_quant_params.sv '
       'bf16_quant_element.sv bf16_quantizer.sv quantized_activation_fanout.sv bf16_shared_quantizer.sv '
       'quant_scale.mem quant_coeff.mem ternary_dot.sv ternary_matvec.sv axi_read_stream.sv axi_write_stream.sv '
       'ddr_test_engine.sv radix3_decode.sv radix3_matvec.sv stream_fifo.sv matvec_dma.sv matvec_partition_controller.sv '
       'matvec_parallel_dma.sv bitnet_fp32_pkg.sv fp32_divide.sv fp32_sqrt.sv fp32_cascade_sum.sv '
       'bf16_vector_core.sv fp32_cascade_sum_wide.sv bf16_vector_core_wide.sv bitnet_rope_pkg.sv rope_coefficients.sv bf16_rope_pair.sv rope_head_engine.sv '
       'rope_frequency.mem rope_atan.mem vector_dma.sv fp32_fma.sv fp32_exp_negative.sv bf16_attention_score.sv '
       'attention_qk_engine.sv softmax_row_engine.sv attention_probability_engine.sv attention_weighted_v.sv '
       'attention_head_engine.sv attention_dma.sv attention_group_qk.sv attention_group_v.sv '
       'attention_group_head.sv attention_group_dma.sv bitnet_layer_pkg.sv kv_cache_controller.sv '
       'multihead_attention_controller.sv layer_controller.sv embedding_controller.sv decoder_controller.sv '
       'decoder_engine.sv lm_head_round.sv lm_head_dot.sv lm_head_stream_dot.sv lm_head_engine.sv lm_head_dma.sv '
       'lm_head_int8_pass.sv lm_head_two_pass_lane.sv '
       'lm_head_partition_controller.sv lm_head_parallel_dma.sv generation_controller.sv '
       'axi_bandwidth_monitor.sv bitnet_control.sv').split()


def w(n):
    return f'[{n - 1}:0] ' if n > 1 else ''


def top():
    flip = {'o': 'output', 'i': 'input'}
    ports = ['    input  logic ap_clk,', '    input  logic ap_rst_n,', '    output logic interrupt,']
    ports += [f'    {flip[d]:6} logic {w(n)}s_axi_control_{f},' for f, n, d in SLAVE]
    for m in MASTERS:
        for f, n, d in FIELDS:
            n = 64 if f.endswith('addr') else n
            ports.append(f'    {flip[d]:6} logic {w(n)}m_axi_{m}_{f},')
    ports[-1] = ports[-1].rstrip(',')
    body = []
    for f, n, d in FIELDS:
        body.append(f'    logic {w(n)}ch_{f} [{CHANNELS}];')
    for i in range(CHANNELS):
        m = f'ch{i:02d}'
        for f, n, d in FIELDS:
            if d == 'o':
                body.append(f'    assign m_axi_{m}_{f}=' + (f"{{24'd0,ch_{f}[{i}]}};" if f.endswith('addr') else f'ch_{f}[{i}];'))
            else:
                body.append(f'    assign ch_{f}[{i}]=m_axi_{m}_{f};')
    for m in ('vec', 'attn'):
        for f, n, d in FIELDS:
            if d == 'o' and f.endswith('addr'):
                body.append(f'    logic [39:0] {m}_{f};')
                body.append(f"    assign m_axi_{m}_{f}={{24'd0,{m}_{f}}};")
    # m_axi (DDR test engine) and mvm_axi (unused in the per-channel mapping) are not
    # kernel ports: their outputs dangle and their response inputs are held idle.
    for m in ('m', 'mvm'):
        for f, n, d in FIELDS:
            body.append(f'    logic {w(n)}{m}_{f};')
            if d == 'i':
                body.append(f"    assign {m}_{f}='0;")
    conn = [f'        .{f}(s_axi_control_{f}),'.replace(f'.{f}(', f'.s_axi_{f}(') for f, n, d in SLAVE]
    for m in ('m', 'mvm'):
        conn += [f'        .{m}_axi_{f}({m}_{f}),' for f, n, d in FIELDS]
    for m in ('vec', 'attn'):
        conn += [f'        .{m}_axi_{f}(' + (f'{m}_{f}' if d == 'o' and f.endswith('addr') else f'm_axi_{m}_{f}') + '),'
                 for f, n, d in FIELDS]
    conn += [f'        .ch_axi_{f}(ch_{f}),' for f, n, d in FIELDS]
    conn[-1] = conn[-1].rstrip(',')
    generics = ','.join(f'.{k}({v})' for k, v in GENERICS.items()) + f',.MUL_STYLE("{MUL_STYLE}")'
    return ('// Generated by python -m tools.gen_u55c_kernel; do not edit.\n'
            '// Vitis RTL kernel top for the Alveo U55C: bitnet_control in the per-channel\n'
            f'// mapping, {CHANNELS} HBM masters plus dedicated vector and attention masters.\n'
            '// Compile with BITNET_CHANNEL_PORTS and BITNET_CHANNEL_IMAGES defined, boards/u55c/bitnet_board_pkg.sv and rtl/bitnet_channel_pkg.sv.\n'
            '`timescale 1ns / 1ps\n'
            f'module {KERNEL} (\n' + '\n'.join(ports) + '\n);\n' + '\n'.join(body) + '\n'
            f'    bitnet_control #({generics}) control (\n'
            '        .clk(ap_clk),\n        .resetn(ap_rst_n),\n        .irq(interrupt),\n' + '\n'.join(conn) +
            '\n    );\nendmodule\n')


def kernel_xml():
    ports = ['      <port name="s_axi_control" mode="slave" range="0x10000" dataWidth="32" portType="addressable" base="0x0"/>']
    ports += [f'      <port name="m_axi_{m}" mode="master" range="0xFFFFFFFFFFFFFFFF" dataWidth="128" portType="addressable" base="0x0"/>'
              for m in MASTERS]
    # One pointer argument per master so v++ can bind it to HBM banks. The kernel is
    # user-managed and takes its addresses from the compile-time HBM window, so these
    # offsets are placeholders in an unused part of the register map; the host never
    # writes them.
    args = [f'      <arg name="{m}" addressQualifier="1" id="{i}" port="m_axi_{m}" size="0x8" offset="0x{0xf000 + 8 * i:x}" '
            f'type="void*" hostOffset="0x0" hostSize="0x8"/>' for i, m in enumerate(MASTERS)]
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            '<!-- Generated by python -m tools.gen_u55c_kernel; do not edit. -->\n'
            '<root versionMajor="1" versionMinor="6">\n'
            f'  <kernel name="{KERNEL}" language="ip_c" vlnv="bitnet:kernel:{KERNEL}:1.0" attributes="" '
            'preferredWorkGroupSizeMultiple="0" workGroupSize="1" interrupt="true" hwControlProtocol="user_managed">\n'
            '    <ports>\n' + '\n'.join(ports) + '\n    </ports>\n'
            '    <args>\n' + '\n'.join(args) + '\n    </args>\n'
            '  </kernel>\n</root>\n')


def package_tcl():
    rtl = ' \\\n    '.join(f'$root/rtl/{n}' for n in RTL)
    assoc = '\n'.join(f'ipx::associate_bus_interfaces -busif m_axi_{m} -clock ap_clk $core' for m in MASTERS)
    # Register map for the packager: one 64-bit pointer register per master, at the
    # placeholder offsets kernel.xml uses, each tied to its m_axi interface.
    assoc += ('\nset mem_map [ipx::add_memory_map -quiet s_axi_control $core]'
              '\nset block [ipx::add_address_block -quiet reg0 $mem_map]'
              '\nset_property range 0x10000 $block'
              '\nset_property slave_memory_map_ref s_axi_control [ipx::get_bus_interfaces -of $core s_axi_control]')
    for i, m in enumerate(MASTERS):
        assoc += (f'\nset reg [ipx::add_register -quiet {m} $block]'
                  f'\nset_property address_offset 0x{0xf000 + 8 * i:x} $reg'
                  f'\nset_property size 64 $reg'
                  f'\nset_property value m_axi_{m} [ipx::add_register_parameter -quiet ASSOCIATED_BUSIF $reg]')
    return f'''# Generated by python -m tools.gen_u55c_kernel; do not edit.
# Package bitnet_u55c as a Vitis RTL kernel (.xo). Run from the repository root:
#   vivado -mode batch -source boards/u55c/vitis/package_kernel.tcl
# Output: build/u55c_kernel/{KERNEL}.xo. Then on the Vitis host:
#   v++ --link -t hw --platform xilinx_u55c_gen3x16_xdma_3_202210_1 --kernel_frequency 245 \\
#       --config boards/u55c/vitis/connectivity_global.cfg -o {KERNEL}.xclbin build/u55c_kernel/{KERNEL}.xo
# (Use the platform name `platforminfo -l` reports on that host.)
set root [file normalize [pwd]]
set work $root/build/u55c_kernel
file delete -force $work
create_project -force kernel_pack $work/project -part xcu55c-fsvh2892-2L-e
add_files -norecurse [list \\
    $root/boards/u55c/bitnet_board_pkg.sv \\
    {rtl} \\
    $root/boards/u55c/vitis/{KERNEL}.sv]
set_property verilog_define {{BITNET_CHANNEL_PORTS BITNET_CHANNEL_IMAGES}} [get_filesets sources_1]
set_property top {KERNEL} [get_filesets sources_1]
update_compile_order -fileset sources_1
ipx::package_project -root_dir $work/ip -vendor bitnet -library kernel -taxonomy /KernelIP -import_files -set_current false
ipx::unload_core $work/ip/component.xml
ipx::edit_ip_in_project -upgrade true -name edit_ip -directory $work/edit_ip $work/ip/component.xml
set core [ipx::current_core]
set_property core_revision 1 $core
set_property sdx_kernel true $core
set_property sdx_kernel_type rtl $core
set_property ipi_drc {{ignore_freq_hz true}} $core
set_property vitis_drc {{ctrl_protocol user_managed}} $core
ipx::associate_bus_interfaces -busif s_axi_control -clock ap_clk $core
{assoc}
ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity -kernel $core
ipx::save_core $core
close_project -delete
package_xo -force -xo_path $work/{KERNEL}.xo -kernel_name {KERNEL} -ip_directory $work/ip \\
    -kernel_xml $root/boards/u55c/vitis/kernel.xml -ctrl_protocol user_managed
puts "PACKAGED: $work/{KERNEL}.xo"
'''


def connectivity(global_map):
    lines = ['# Generated by python -m tools.gen_u55c_kernel; do not edit.']
    if global_map:
        lines += ['# Every master can reach every pseudo-channel; v++ picks each switch port.',
                  '# Fallback if the indexed map in connectivity.cfg is rejected. Lane i still',
                  '# streams its weights from HBM[16+i], but may enter the switch far from it.']
    else:
        lines += ['# Per-channel images: lane i streams weights from HBM[16+i] and enters the',
                  '# switch at port 16+i (the ".N" index), next to that pseudo-channel. Every',
                  '# master keeps the full range: matvec results, the LM head hidden vector and',
                  '# activations are in scratch (HBM[2]), so no lane may be limited to one PC.',
                  '# Vector and attention enter at ports 0 and 1, next to scratch and the KV cache.']
    lines += ['[connectivity]', f'nk={KERNEL}:1:{KERNEL}_1']
    for i in range(CHANNELS):
        lines.append(f'sp={KERNEL}_1.ch{i:02d}:HBM[0:31]' + ('' if global_map else f'.{FIRST_IMAGE_PC + i}'))
    lines += [f'sp={KERNEL}_1.vec:HBM[0:31]' + ('' if global_map else '.0'),
              f'sp={KERNEL}_1.attn:HBM[0:31]' + ('' if global_map else '.1'),
              f'slr={KERNEL}_1:SLR0', '']
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    outputs = {OUT / f'{KERNEL}.sv': top(), OUT / 'kernel.xml': kernel_xml(),
               OUT / 'package_kernel.tcl': package_tcl(),
               OUT / 'connectivity.cfg': connectivity(False), OUT / 'connectivity_global.cfg': connectivity(True)}
    OUT.mkdir(parents=True, exist_ok=True)
    for path, text in outputs.items():
        if args.check:
            if not path.exists() or path.read_bytes() != text.encode():
                raise SystemExit(f'Stale kernel file: {path}')
        else:
            path.write_bytes(text.encode())
    print('PASS: U55C kernel files are consistent')


if __name__ == '__main__':
    main()
