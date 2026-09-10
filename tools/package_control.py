#!/usr/bin/env python3
"""Create an xmutil firmware package from the timing-checked control build."""
import argparse
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--vivado-bin', type=Path, default=Path(os.environ.get('VIVADO_BIN', '/tools/Xilinx/2025.2/Vivado/bin')))
    args = parser.parse_args()
    cfg = json.loads((ROOT / 'boards/kv260/memory.json').read_text())
    build = ROOT / 'build/control'
    timing = (build / 'timing.rpt').read_text()
    if 'All user specified timing constraints are met.' not in timing:
        raise SystemExit('Control build has not passed timing')
    if not re.search(r'^clk_pl_0\s+\{[^}]+\}\s+10\.000\s+100\.000\s*$', timing, re.MULTILINE):
        raise SystemExit('Control timing report must constrain the physical PL clock to 100 MHz')
    output = ROOT / 'build/firmware/bitnet-control'
    output.mkdir(parents=True, exist_ok=True)
    bit = output / 'bitnet-control.bit'
    shutil.copyfile(build / bit.name, bit)
    bif = output / 'bitnet-control.bif'
    bif.write_text('all:\n{\n    bitnet-control.bit\n}\n')
    subprocess.run([str(args.vivado_bin / 'bootgen'), '-arch', 'zynqmp', '-image', bif.name,
                    '-process_bitstream', 'bin', '-w', 'on'], cwd=output, check=True)
    base, size = cfg['control_base'], cfg['control_bytes']
    dts = output / 'bitnet-control.dts'
    dts.write_text(f'''/dts-v1/;
/plugin/;
/ {{
    fragment@0 {{
        target = <&fpga_full>;
        __overlay__ {{
            #address-cells = <2>;
            #size-cells = <2>;
            firmware-name = "bitnet-control.bit.bin";
            resets = <&zynqmp_reset 116>, <&zynqmp_reset 117>,
                     <&zynqmp_reset 118>, <&zynqmp_reset 119>;
        }};
    }};
    fragment@1 {{
        target = <&amba>;
        __overlay__ {{
            #address-cells = <2>;
            #size-cells = <2>;
            bitnet_control: bitnet-control@{base:x} {{
                compatible = "generic-uio";
                linux,uio-name = "bitnet-control";
                reg = <0x{base >> 32:x} 0x{base & 0xffffffff:x} 0x{size >> 32:x} 0x{size & 0xffffffff:x}>;
                interrupt-parent = <&gic>;
                interrupts = <0 89 4>;
                clocks = <&zynqmp_clk 71>;
                clock-names = "s_axi_aclk";
                status = "okay";
            }};
        }};
    }};
}};
''')
    subprocess.run([str(args.vivado_bin / 'dtc'), '-@', '-I', 'dts', '-O', 'dtb',
                    '-o', str(output / 'bitnet-control.dtbo'), str(dts)], check=True)
    (output / 'shell.json').write_text(json.dumps({'shell_type': 'XRT_FLAT', 'num_slots': '1'}, indent=2) + '\n')
    files = ['bitnet-control.bit.bin', 'bitnet-control.dtbo', 'shell.json']
    manifest = dict(application='bitnet-control', board=cfg,
                    files={f: dict(bytes=(output / f).stat().st_size, sha256=sha(output / f)) for f in files},
                    sources={f: sha(ROOT / f) for f in ['rtl/bitnet_board_pkg.sv', 'rtl/bitnet_model_pkg.sv', 'rtl/ternary_dot.sv',
                                                       'rtl/ternary_matvec.sv', 'rtl/matvec_dma.sv',
                                                       'rtl/bitnet_float_pkg.sv', 'rtl/bf16_mul.sv', 'rtl/bf16_projection_scale.sv',
                                                       'rtl/bf16_quant_params.sv','rtl/bf16_quant_element.sv','rtl/bf16_quantizer.sv',
                                                       'rtl/quant_scale.mem','rtl/quant_coeff.mem','model/quant_tables.json',
                                                       'rtl/axi_read_stream.sv', 'rtl/axi_write_stream.sv',
                                                       'rtl/ddr_test_engine.sv', 'rtl/bitnet_control.sv',
                                                       'rtl/bitnet_control_wrapper.v', 'scripts/build_control.tcl',
                                                       'boards/kv260/pl_clock.xdc', 'boards/kv260/board_config.tcl']},
                    timing_sha256=sha(build / 'timing.rpt'))
    (output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'PASS: firmware package at {output}')


if __name__ == '__main__':
    main()
