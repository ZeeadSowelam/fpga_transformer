# CLAUDE.md

Working notes for Zeead's contribution to this repo. Not committed upstream yet.

## What this repo is

`microsoft/bitnet-b1.58-2B-4T` running entirely in FPGA logic on a Kria KV260. The full
transformer, KV cache, LM head and argmax live in the PL; the ARM PS only does setup,
tokenization and text I/O. Current `main` is RC7 exp2 at 245 MHz, 9.479 tok/s at context 8,
setup slack -0.161 ns (board-validated, not timing-closed).

Owners: Kyle Stadler, Pratyay Gopal, Siddharth. IE 421 at UIUC, Prof. David Lariviere.

## What I am working on

Porting this design to the **AMD Alveo U55C** (part `xcu55c-fsvh2892-2L-e`), with the
memory/dataflow path as my lane. Also on the table is the 4-bit baseline the professor
asked for, as the control the ternary result gets measured against.

## Local environment

- Repo: `C:\fpga\fpga_transformer` (Windows)
- Vivado 2025.2 at `C:\AMDDesignTools\2025.2\Vivado` (NOT `C:\Xilinx`; 2022.2 lives there)
- Setup script: `C:\AMDDesignTools\2025.2\Vivado\settings64.bat` (run from cmd, not PowerShell)
- License: free **Vivado Alveo Edition** certificate, node-locked. Covers `xcu55c`. Verified
  working.
- Parts: Kria `xck26-sfvc784-2LV-c`, Alveo `xcu55c-fsvh2892-2L-e`

### Windows caveats

- `scripts/create_control_project.tcl` does NOT run on Windows. It calls
  `exec env -u PYTHONHOME` (a Unix command) and expects a `.venv`. Full board builds are
  Linux-only. Module-level out-of-context synthesis works fine on Windows.
- In the Vivado Tcl console use forward slashes in paths. Backslash is an escape character.

## Key facts about the design

### Memory is the bottleneck, and most of it is not ternary

From `model/layout.json`, total model is 1,076,318,208 bytes:

| | bytes | share |
|---|---|---|
| `model.embed_tokens.weight` (bf16, 128256 x 2560) | 656,670,720 | **61.0%** |
| all 210 ternary tensors | 417,546,240 | 38.8% |

`lm_head.weight` is aliased to `embed_tokens.weight` (tied embeddings). Argmax over the
128,256-token vocabulary needs every logit, so the full 657 MB bf16 table is read **every
token**.

Sanity check: 1.076 GB x 9.479 tok/s = 10.20 GB/s; the repo reports 10.183 GB/s useful
weight throughput. The entire model is streamed per token.

Implication: quantizing the LM head to int8 cuts total traffic ~30%, int4 ~46%. Bigger than
any other lever visible. Blocked on the fact that verification here is bit-exact token
matching, which any lossy change breaks.

Ternary weights are already packed optimally (`radix3_decode.sv`, base-3, 5 trits per byte
via a 243-entry ROM). Nothing to gain there.

### The port trap

`bitnet_control` exposes four AXI masters (`m_axi`, `mvm_axi`, `vec_axi`, `attn_axi`), each
128 bits, each mapped to a PS HP port on the Kria. 4 x 16 B x 245 MHz = **15.7 GB/s**, which
is right at the KV260's DDR limit and explains the repo's 14.25 GB/s goal.

U55C HBM is 460 GB/s but it is **32 pseudo-channels of ~14 GB/s each**, 512 MB per channel,
each a separate AXI slave. Porting four 128-bit ports unchanged yields ~15.7 GB/s out of 460.
The real work is going to ~32 wider ports with weights laid out per channel, plus prefetch
that stays ahead of compute.

Memory ceiling at 1.076 GB/token: ~13 tok/s on KV260, ~427 tok/s on U55C.

## RTL map (67 files in `rtl/`)

- **Orchestration** (state machines, no math): `generation_controller`, `decoder_controller`,
  `decoder_engine`, `layer_controller`, `embedding_controller`,
  `multihead_attention_controller`, `kv_cache_controller`
- **Memory movement (my lane)**: `axi_read_stream`, `axi_write_stream`, `matvec_dma`,
  `matvec_parallel_dma`, `matvec_partition_controller`, `vector_dma`, `attention_dma`,
  `attention_group_dma`, `lm_head_dma`, `lm_head_parallel_dma`,
  `lm_head_partition_controller`, `axi_bandwidth_monitor`
- **Ternary math**: `radix3_decode`, `radix3_matvec`, `ternary_dot`, `ternary_matvec`
- **Float math**: all `bf16_*`, `fp32_*`
- **Attention / LM head**: `attention_*`, `rope_*`, `softmax_row_engine`, `lm_head_*`
- **Top / packages**: `bitnet_control.sv` (75 KB), `bitnet_control_wrapper.v` (the Vitis
  kernel boundary on U55C), `*_pkg.sv`

### What survives the port

Keeps working: everything in `rtl/`, boundary at `bitnet_control_wrapper.v`.
Gets deleted: the block design (Zynq PS, 4 SmartConnects, clk_wiz, proc_sys_reset,
xlconcat), `boards/kv260/*`, `bitnet_board_pkg.sv`, the UIO transport in `ps/`.
Gets written: Vitis kernel packaging (`kernel.xml`, `package_xo`), HBM connectivity config
(`--connectivity.sp kernel_1.m_axi_gmemN:HBM[n]`), XRT host code.

## Tools I added

`scripts/probe_part.tcl` (committed on `u55c-port`) — out-of-context synthesis of one module
against any part. Prints LUT/FF/BRAM/DSP and setup slack. Creates no project, touches no
build directory the board flow uses.

```
vivado -mode batch -source scripts/probe_part.tcl -tclargs <part> <top> <src.sv> [more.sv...]
```

Or from an open Vivado Tcl console:

```tcl
cd C:/fpga/fpga_transformer
set argv [list xcu55c-fsvh2892-2L-e radix3_decode radix3_decode.sv]
set argc 3
source scripts/probe_part.tcl
```

Env overrides: `PROBE_PERIOD_NS` (default 4.082 = 245 MHz), `PROBE_CLK_PORT` (default `clk`),
`PROBE_THREADS` (default 4).

## Probe dependency lists

Full source lists for `probe_part.tcl`, so they don't need rederiving. Order matters for
packages (they must come before their importers).

- `ternary_matvec`: `ternary_matvec.sv ternary_dot.sv`
- `radix3_matvec`: `radix3_matvec.sv radix3_decode.sv ternary_dot.sv`
- `matvec_parallel_dma`: `bitnet_board_pkg.sv bitnet_model_pkg.sv bitnet_float_pkg.sv
  ternary_dot.sv ternary_matvec.sv radix3_decode.sv radix3_matvec.sv bf16_quant_params.sv
  bf16_quant_element.sv bf16_quantizer.sv quantized_activation_fanout.sv
  bf16_shared_quantizer.sv bf16_mul.sv bf16_projection_scale.sv axi_read_stream.sv
  axi_write_stream.sv matvec_dma.sv matvec_partition_controller.sv matvec_parallel_dma.sv
  quant_scale.mem quant_coeff.mem` (same set as `scripts/synth_matvec_parallel.tcl`)

**Port note:** `matvec_dma` and `matvec_partition_controller` (both under
`matvec_parallel_dma`) import `bitnet_board_pkg`, which is generated with KV260 constants:
`PL_CLOCK_HZ = 245000000`, `DDR_BASE`/`DDR_LIMIT`/`SCRATCH_BASE` in the Kria PS address map.
It synthesizes on the U55C, but these must be replaced (HBM address map, kernel clock) for
the port. They are not just informational: `matvec_dma.sv:384-392` and
`matvec_partition_controller.sv:68-74` reject any command whose activation/weight/result/
scale range falls outside `DDR_BASE..DDR_LIMIT` (a 2 GB window at `0x8_0000_0000`). With
the Kria constants, every U55C HBM address would come back as a range error.

Run probes one at a time with `PROBE_THREADS=2`. Two parallel Vivado runs exhausted memory
on this machine.

## Results so far

Out-of-context synthesis estimates only, not placed and routed. BRAM is in RAMB36-equivalent
tiles (Kria has 144, U55C has 2,016).

| module | part | LUT | FF | BRAM | DSP | WNS @245MHz |
|---|---|---|---|---|---|---|
| `radix3_decode` | `xcu55c-fsvh2892-2L-e` | 6 | 2 | 4 (8 x RAMB18) | 0 | +3.241 ns |
| `ternary_matvec` | `xck26-sfvc784-2LV-c` | 1,283 | 1,924 | 14.5 | 64 | +0.616 ns |
| `ternary_matvec` | `xcu55c-fsvh2892-2L-e` | 1,276 | 1,924 | 14.5 | 64 | +1.413 ns |
| `radix3_matvec` | `xck26-sfvc784-2LV-c` | 3,387 | 3,190 | 22 | 128 | +1.073 ns |
| `radix3_matvec` | `xcu55c-fsvh2892-2L-e` | 3,374 | 3,190 | 22 | 128 | +1.799 ns |
| `matvec_parallel_dma` ¹ | `xck26-sfvc784-2LV-c` | 25,817 (22%) | 21,149 | 100 (69%) | 525 (42%) | +0.205 ns |
| `matvec_parallel_dma` ¹ | `xcu55c-fsvh2892-2L-e` | 25,765 (2.0%) | 21,149 | 100 (5.0%) | 525 (5.8%) | +0.935 ns |

¹ Production config, `PROBE_GENERICS="RADIX3=1 PORTS=4 SHARED_QUANT=1"`, matching
`bitnet_control_wrapper.v` (`MVM_PORTS(4), SHARED_QUANT(1)`). The module defaults
(`PORTS=2, SHARED_QUANT=0`) are *not* what ships.

**`ternary_matvec`:** same structure on both parts. FF, BRAM and DSP counts are identical, and
LUTs differ by 7 (synthesis noise). The critical path is the same on both: activation BRAM
-> DSP adder in `ternary_dot`'s reduction tree, 5 DSP-internal levels. The U55C has *more*
slack, because the KV260's `-2LV` speed grade runs at low voltage (0.72 V) and the U55C is
`-2L`, so its DSP path is faster (2.69 vs 3.50 ns). Nothing device-specific shows up.

**`radix3_matvec`:** same structure on both parts. FF/BRAM/DSP are identical (18 RAMB36 +
8 RAMB18 from the decoder ROM banks, 128 DSPs for the 128-lane `ternary_dot`), and LUTs
differ by 13. The worst path is *different* on each part, but neither is device-specific:
- Kria: decoder ROM (`rom_bank[4]`, RAMB18) -> `errors_reg[3]`, 5 LUT levels, 2.94 ns
- U55C: `load_beats_reg` -> activation BRAM write enable, 2 CARRY8 + 4 LUT, 1.83 ns

Both paths exist on both parts. Which one is worst just depends on how each part's delay
model weights BRAM clock-to-out against LUT/carry delay. The U55C again has more slack
everywhere.

**`matvec_parallel_dma`:** same structure on both parts. Every submodule has identical
FF/BRAM/DSP counts, and each `matvec_dma` lane is ~13 LUTs smaller on the U55C. Both parts
have the same worst path: `lane[3].dma/state_reg` -> shared quantizer BRAM `REGCEB`, with
10 LUT levels and **76-80% of the delay in routing**. That is cross-lane control fanout
(lane handshakes gating the shared activation quantizer), not datapath. Warnings are
identical on both parts and benign: trimmed upper bits of 48-bit byte counters, and the
unused `rresp[0]`/`bresp[0]`.

Flags for the port, all from this module:
- **No device-specific logic found** in any of the three modules. Timing is better on the
  U55C every time, never worse.
- **The critical path is the one that scales badly.** It runs from the lanes to the
  shared quantizer, so it grows with `PORTS`. Going from 4 lanes toward ~32 HBM channels
  widens exactly this fanout. It is also mostly route delay, which OOC synthesis only
  estimates.
- **SLRs are invisible here.** The U55C has 3 SLRs and the KV260 is monolithic. A shared
  quantizer feeding lanes spread over several SLRs pays SLL crossings that this probe
  cannot see. That needs a placed run with pblocks.
- On the Kria, BRAM (69%) is the binding resource for this module alone. On the U55C,
  4 lanes use 5%, so lane count is not resource-limited there.
- The KV260 `+0.205 ns` is a synthesis estimate. The team's routed `main` is at -0.161 ns.

Probe-script bug fixed (see `probe_part.tcl` history): the old version counted netlist cells
and reported DSP=576 for this module. Each DSP48E2 expands to 9 sub-cells after synthesis,
and 64 x 9 = 576. Counts now come from `report_utilization`.

RTL synthesizes clean on the U55C with zero errors and zero warnings, so it is portable.
`radix3_decode` has ~1.2 GHz of headroom and costs 8 of the U55C's 4,032 BRAMs, so the
decoder is nowhere near a scaling limit.

## Phase 2 prep: `matvec_parallel_dma` port scaling on U55C

`RADIX3=1 SHARED_QUANT=1`, `xcu55c-fsvh2892-2L-e`, 245 MHz, OOC synthesis, `PROBE_THREADS=2`,
one run at a time. Percentages are of the **SLR0** user budget (386,880 LUT / 600 BRAM
tiles / 2,664 DSP). On the U55C all 32 HBM pseudo-channels attach to SLR0.

| PORTS | LUT | FF | BRAM tiles | DSP | WNS | fits SLR0? | worst path |
|---|---|---|---|---|---|---|---|
| 4 | 25,765 (6.7%) | 21,149 | 100 (16.7%) | 525 (19.7%) | +0.935 | yes | lane -> shared quantizer BRAM CE |
| 8 ² | 50,144 (13.0%) | 40,492 | 188 (31.3%) | 1,045 (39.2%) | +0.899 | yes | controller dispatch (`partition_rows` -> `child_rows`) |
| 16 ² | 99,124 (25.6%) | 79,189 | 364 (60.7%) | 2,085 (78.3%) | +0.891 | yes, DSP-tight | controller dispatch |
| 32 ² | 196,096 (50.7%) | 156,620 | **716 (119%)** | **4,195 (157%)** | +0.884 | **no**: +116 BRAM, +1,531 DSP | controller dispatch (now via a DSP multiply) |

² **Unsupported configuration.** `matvec_partition_controller.sv:63` does
`$fatal` unless `PORTS` is 1, 2 or 4 (`Synth 8-6058` at PORTS=8). These rows were produced
from an out-of-tree copy of that file with only the guard widened to {1,2,4,8,16,32}.
`rtl/` is unmodified. The rest of the partitioning is written generically (the PORTS!=2
branch is `((output_beats+PORTS-1)/PORTS)*lanes`), but **function at PORTS>4 is
unverified**. These are area and timing numbers only. To reproduce, copy the file, replace
line 63, and pass the copy's absolute path to `probe_part.tcl` in place of
`matvec_partition_controller.sv`.

**Scaling is linear.** The per-lane cost is 22 BRAM tiles, 130 DSP, ~6.1k LUT and ~4.9k FF.
The fixed part is ~12 BRAM and ~5 DSP (the shared quantizer and reader). So the module
alone hits SLR0's DSP limit at ~**20 lanes** ((2664-5)/130) and its BRAM limit at ~26 lanes.
That is before anything else in `bitnet_control` (LM head, attention, vector core) claims
SLR0 resources.

Both per-lane costs are design choices, not inherent:
- **BRAM:** every lane keeps a *private copy of the same activation vector*
  (`radix3_matvec.sv:27`, `logic [1279:0] activation_memory[0:86]`). The 1280-bit width
  costs 18 RAMB36s, and the depth is 87 of 512, so each is ~17% full. A single shared or
  broadcast activation buffer would remove most of the per-lane BRAM.
- **DSP:** `ternary_dot.sv:58-61` deliberately maps the x{-1,0,+1} product to a DSP
  "instead of a wide LUT negation/zero-selection network" (a KV260 LUT-pressure choice).
  On the U55C, SLR0 has LUT headroom (50% at 32 lanes) but not DSP headroom. A LUT
  variant of this path would trade the wall that binds for one that doesn't.

**Timing:** WNS falls only 51 ps from 4 to 32 lanes in synthesis. The worst path switches at
PORTS=8 from lane->quantizer fanout to the controller's DISPATCH arithmetic
(`i*partition_rows` compare/subtract chains, 8 CARRY8s deep, replicated per lane). At 8
lanes the two families are within 32 ps (controller 0.899, quantizer 0.931). At 16 and 32,
all 20 worst endpoints are in the controller. Treat this flatness with suspicion: OOC
synthesis doesn't model the physical spread of ~200k LUTs or SLR crossings. In a placed
32-lane design the shared quantizer and controller fan out over most of SLR0, and route
delay (already 57-80% of these paths) will grow. The controller path is easy to pipeline
because the DISPATCH state can be split. The quantizer fanout needs a broadcast tree.

### MVM_PORTS: independent AXI masters, not multiplexed lanes

`matvec_parallel_dma` exposes **PORTS independent AXI4 masters**, one per lane, declared as
unpacked arrays (`matvec_parallel_dma.sv:20-54`):

```systemverilog
output logic [39:0] m_axi_araddr [PORTS],
...
input logic [127:0] m_axi_rdata [PORTS],
...
output logic [127:0] m_axi_wdata [PORTS],
```

Lane `p` drives `m_axi_*[p]` directly (`matvec_parallel_dma.sv:140-180`). The only sharing
is that the shared quantizer's activation read borrows port 0 (`prep_owner && p==0`).

`bitnet_control` then maps those four masters onto its four top-level masters, and
**time-shares** them with the other engines (`bitnet_control.sv:236-389, 618-714`):

| mvm lane | top-level master | when |
|---|---|---|
| `mv_axi_*[0]` | `mvm_axi` | always, unless LM head (`hc_busy`) owns it |
| `mv_axi_*[1]` | `m_axi` | `mvm_busy` (otherwise DDR test / control) |
| `mv_axi_*[2]` | `vec_axi` | `wide_mvm = MVM_PORTS==4 && mvm_busy` |
| `mv_axi_*[3]` | `attn_axi` | `wide_mvm` |

So MVM_PORTS=4 means four physically separate AXI masters, each one also used by the LM
head, vector or attention engine when matvec is idle. The `mv_axi_*` arrays are
hard-sized `[4]`, so the top level caps it at 4 independently of the controller guard.
For HBM, the matvec engine already has the right shape: N lanes give N independent
masters. Two things need rewriting: the `[4]` top-level mux, and the controller guard.

## Next

Phase 1: run `probe_part.tcl` on every significant module against both parts and build the
resource/timing table. Done: `ternary_matvec`, `radix3_matvec`, `matvec_parallel_dma`.
Remaining: `bitnet_control` (slow; its source list is the full list in
`scripts/create_control_project.tcl` line 17, with production generics
`GROUP_HEADS=2 MVM_PORTS=4 SHARED_QUANT=1`).

Then Phase 2, the HBM port count and weight layout design.

## Conventions

- Do not modify files the board flow depends on without saying so. The team's `main` is a
  working, board-validated release and their process is to branch experiments from it.
- Never force-push `main`.
- Performance claims here require exact output plus board timing, per the team's
  `progress.md`. Do not report a speedup from synthesis numbers alone.
