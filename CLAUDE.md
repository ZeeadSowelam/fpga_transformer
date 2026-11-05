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

## RTL map (66 files in `rtl/`)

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
`PROBE_THREADS` (default 4), `PROBE_GENERICS` (top-level parameter overrides; quote strings,
e.g. `'MUL_STYLE="lut"'`), `PROBE_TAG` (report-name suffix).

**Placed-and-routed mode (opt-in, session 4):** set `PROBE_IMPL=1` and, after the usual synth
report, the script runs `opt_design`, `place_design`, `phys_opt_design` and `route_design`. All
cells go in a pblock (`PROBE_PBLOCK`, default `SLR0`), and the OOC clock is driven from a
BUFGCE site in that SLR (`HD.CLK_SRC`), so the clock tree is routed. It writes
`impl-<tag>.dcp` plus `impl-{util,util-pblock,timing,paths,route}-<tag>.rpt` and prints a
`PROBE IMPL RESULT` block: WNS, TNS, failing endpoints, and the worst path with its
logic/route split. `PROBE_WATCH="<cell pattern> ..."` also reports the worst path through
each matching set of cells. Without `PROBE_IMPL` the script behaves exactly as before.
A 16-lane matvec takes ~30 min (place 18, route 10).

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

- `lm_head_parallel_dma` (`PORTS=4`): `bitnet_board_pkg.sv bitnet_model_pkg.sv
  bitnet_layer_pkg.sv axi_read_stream.sv axi_write_stream.sv lm_head_round.sv
  lm_head_stream_dot.sv lm_head_engine.sv lm_head_dma.sv lm_head_partition_controller.sv
  lm_head_parallel_dma.sv` (`lm_head_dot.sv` is not instantiated on this path)
- `attention_group_dma` (`HEADS=2`): `bitnet_board_pkg.sv bitnet_model_pkg.sv
  bitnet_float_pkg.sv bitnet_fp32_pkg.sv fp32_divide.sv fp32_fma.sv fp32_exp_negative.sv
  bf16_attention_score.sv attention_qk_engine.sv softmax_row_engine.sv attention_weighted_v.sv
  attention_group_qk.sv attention_group_v.sv attention_group_head.sv axi_read_stream.sv
  axi_write_stream.sv attention_group_dma.sv`
- `bf16_vector_core`: `bitnet_float_pkg.sv bitnet_fp32_pkg.sv fp32_divide.sv fp32_sqrt.sv
  fp32_cascade_sum.sv bf16_vector_core.sv`
- `softmax_row_engine`: `bitnet_float_pkg.sv bitnet_fp32_pkg.sv fp32_divide.sv fp32_fma.sv
  fp32_exp_negative.sv softmax_row_engine.sv`

All four synthesized on the first try with these lists, with no missing modules. The order
follows `create_control_project.tcl` line 17.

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
| `lm_head_parallel_dma` ³ | `xck26-sfvc784-2LV-c` | 26,702 | 17,984 | 8 | 60 | +0.448 ns |
| `lm_head_parallel_dma` ³ | `xcu55c-fsvh2892-2L-e` | 26,702 | 17,984 | 8 | 60 | +1.182 ns |
| `attention_group_dma` ³ | `xck26-sfvc784-2LV-c` | 21,838 | 18,827 | 22 | 8 | +0.426 ns |
| `attention_group_dma` ³ | `xcu55c-fsvh2892-2L-e` | 21,838 | 18,827 | 22 | 8 | +1.198 ns |
| `bf16_vector_core` ³ | `xck26-sfvc784-2LV-c` | 6,015 | 5,296 | 4 | 2 | +0.234 ns |
| `bf16_vector_core` ³ | `xcu55c-fsvh2892-2L-e` | 6,015 | 5,296 | 4 | 2 | +0.916 ns |
| `softmax_row_engine` ³ | `xck26-sfvc784-2LV-c` | 5,597 | 4,534 | 6 | 6 | +0.409 ns |
| `softmax_row_engine` ³ | `xcu55c-fsvh2892-2L-e` | 5,597 | 4,534 | 6 | 6 | +1.198 ns |
| **`bitnet_control`** ⁴ | `xck26-sfvc784-2LV-c` | 94,903 (81%) | 76,429 (33%) | 136 (94%) | 614 (49%) | +0.205 ns |
| **`bitnet_control`** ⁴ | `xcu55c-fsvh2892-2L-e` | 94,822 (7.3%) | 76,389 (2.9%) | 136.5 (6.8%) | 614 (6.8%) | +0.935 ns |

¹ Production config, `PROBE_GENERICS="RADIX3=1 PORTS=4 SHARED_QUANT=1"`, matching
`bitnet_control_wrapper.v` (`MVM_PORTS(4), SHARED_QUANT(1)`). The module defaults
(`PORTS=2, SHARED_QUANT=0`) are *not* what ships.

³ Item 3 (2026-11-04), OOC synthesis, production generics: `lm_head_parallel_dma PORTS=4`
(`bitnet_control.sv:405`), `attention_group_dma HEADS=2` (`GROUP_HEADS=2` via the wrapper),
`bf16_vector_core` and `softmax_row_engine` at their defaults (`vector_dma` instantiates
the core with its default `MAX_LEN=6912`).

⁴ Item 7 (2026-11-04), full design, OOC synthesis only. The exact 65-file list from
`scripts/create_control_project.tcl` line 17 (including `bitnet_control_wrapper.v` and the 4
`.mem` files), generics `GROUP_HEADS=2 MVM_PORTS=4 SHARED_QUANT=1`, `PROBE_THREADS=2`.
Percentages are of the whole device (KV260: 117,120 LUT / 144 BRAM / 1,248 DSP; U55C:
1,303,680 LUT / 2,016 BRAM / 9,024 DSP). It didn't run out of memory: peak was 6.4 GB (Kria)
and 6.9 GB (U55C), with ~3.2 min of synthesis each.

**Item 7 findings (full design):**
- **The full design synthesizes cleanly on the U55C with zero errors**, and comes out the
  same as on the Kria. Per-engine LUT/FF/BRAM/DSP match within 0.1%. Full-design slack is
  +0.935 vs +0.205 ns. The worst path is the same on both parts, and the same one the
  standalone `matvec_parallel_dma` showed: `mvm/lane[1].dma/state_reg` -> shared quantizer
  BRAM `REGCEB` (10 LUT levels).
- Next-worst families: on the Kria, `vec/core` multiply operand registers (+0.303). On the
  U55C, AXI-Lite `awaddr_reg` -> `generation` controller clock enables (+1.058).
- Per-engine split of the full design (U55C, LUT/BRAM/DSP): matvec 25.9k/92.5/525, LM head
  27.8k/8/60, grouped attention 21.9k/22/8, vector DMA 13.7k/4.5/4, decoder engine 2.4k,
  DDR test 1.4k, bandwidth monitor 0.6k, generation 0.5k, top-level glue 0.2k/7.5. **The
  controllers are small.** The SLR1/2 contents in Item 6 come to ~45k LUT of engines plus
  ~5k of control, before the 32-lane head.
- On the Kria, synthesis warned `Synth 8-5835 Resources of type BRAM have been
  overutilized. Used = 305, Available = 288 [RAMB18]. Will try to implement using LUT-RAM`.
  The final count is 136 tiles (94%), only one RAMB18 less than the U55C's 136.5 (in
  `vector_dma`), so the spill was minimal. It does confirm the KV260 is BRAM-bound at this
  design size. The U55C shows no such warning.
- The matvec inside the full design uses 92.5 BRAM tiles vs 100 standalone on *both* parts.
  So that's cross-boundary optimization in the flattened design, not a spill.

**Item 3 findings:**
- **All four are identical on both parts**, with *exactly* equal LUT/FF/BRAM/DSP counts. The
  U55C has more slack each time (+0.7 to +0.8 ns). Nothing device-specific shows up.
- `lm_head_parallel_dma`: worst path on both parts is the controller's
  `split_quotient` -> `pending[3]` (13 levels, divide-derived partition math), the same
  pattern as the matvec controller. On the Kria `softmax_row_engine` is DSP-bound
  (reciprocal -> multiply). On the U55C its worst path flips to the exp unit's CARRY chain,
  which is also the worst path inside `attention_group_dma` on both parts.
- **LM head port count:** `PORTS=4` per production. Each port is one independent
  **128-bit** AXI master (`lm_head_dma.sv:17-51`), read with 1 KiB bursts. It's sweepable
  only over **2..4**: `lm_head_partition_controller.sv:60`
  `$fatal(1,"LM head needs two to four ports")`, and the FINISH_PAIR winner tree is
  hard-wired for 4. Swept PORTS=2 on the U55C: 13,394 LUT / 9,260 FF / 4 BRAM / 30 DSP,
  +1.552 ns. **Exactly linear: ~6.65k LUT, ~4.4k FF, 2 BRAM, 15 DSP per head port**,
  essentially no fixed cost. Thirty-two head ports would be ~213k LUT and 480 DSP, which
  only fits SLR0 *with* the matvec lanes if the matvec uses the LUT dot (see Item 6).
- Warnings: only the benign trims seen before, plus one in `softmax_row_engine` /
  `attention_group_dma`: `Synth 8-11495 assignment pattern cannot be used in static casting`
  at `fp32_fma.sv:202` (`fp32_partial_t'('{...})`). It's the same on both parts. The team's
  board results are bit-exact, so it's most likely benign, but it's worth one xsim
  regression of `fp32_fma` under Vivado 2025.2 to confirm.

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
branch is `((output_beats+PORTS-1)/PORTS)*lanes`). *Update (session 2):* function at
PORTS=8/16/32 was verified in xsim with this same copy. See "Does matvec partitioning
work above 4 lanes?" below. To reproduce, copy the file, replace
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

## Does matvec partitioning work above 4 lanes? (session 2, Item 1, 2026-11-04)

**Yes, in simulation: PORTS=8, 16 and 32 pass the team's own testbenches unmodified in
what they check.** These are xsim results (Vivado 2025.2 xsim, behavioural RTL), not
synthesis and not hardware.

### Existing coverage

| harness | DUT | what it checks | PORTS |
|---|---|---|---|
| `tools/sim_matvec_partition.py` + `tests/matvec_partition_controller_tb.sv` | `matvec_partition_controller` alone, synthetic children (staggered `done`, per-lane counters/errors) | every row covered **exactly once**, per-lane `child_rows`, weight offset `i*left*((cols+79)/80)*16`, result offset, descriptor fan-out, counter sums, error union, no early completion with an unlaunched peer, 13 rejected descriptors, reset with pending ownership. Rows 1-33, 640, 2560, 6912 in int32 and bf16 output, plus every column width 64..6912 | **already parameterized**. The driver's argparse limits it to `choices=(1,2,4)`; the TB itself has no 4-port assumption. Its expected split is computed independently (a `while` loop, not the RTL formula) |
| `tools/sim_radix3_matvec.py --parallel-dma [--shared-quant] --ports N` + `tests/matvec_parallel_dma_tb.sv` | full `matvec_parallel_dma`: real `matvec_dma` lanes, `radix3_matvec`, shared quantizer + fanout, one `axi_test_memory` per lane with random stalls | exact results against a numpy reference per row, owner-only writes ("Child crossed partition"), zero padding, canaries, beat counters, per-lane scale/AXI-read/AXI-write faults with healthy peers draining, invalid descriptors issue no AXI, reset mid-load and mid-quantize | **hard-wired to 4 memories** (`[4]` arrays, `mem0..mem3`, 4-way `peer_beat` case). Driver allows `(2,4)` |

There's no checkpoint here (`.cache/model` is absent), so all DMA runs use the driver's
`--quick` synthetic fixtures. That's the same as the team's bounded four-port runs
(commit f86c926). The full-checkpoint fixture set wasn't run at any PORTS, including 4.

### Out-of-tree harness (`build/experiments/sim_nports/`, gitignored)

- `run_partition.py <N> [controller.sv]`: the controller TB with any PORTS. Windows
  `.bat` invocation, generics quoted for cmd.
- `gen_tb.py <stock_tb> <N> <out>`: mechanically expands the stock DMA TB to N memories:
  `[4]` arrays become `[N]`, and `fault*`/`mem*` instances, `peer_beat` and every repeated
  `mem0..mem3` expression become `0..N-1`. At N=4 the output is semantically identical
  to stock (two diffs: a joined line, and the sentinel below). One real 4-port
  assumption had to be fixed: **`fault_target==4` is the stock "all lanes fault" sentinel,
  and it collides with lane 4 at PORTS>4**, so it becomes `1000`. For N>16 the
  `expected[0:127]` buffer is widened to 512.
- `matvec_vectors_n.py`: copy of `tools/matvec_vectors.py` with one change: the last quick
  case (`bf16_input_final`, 25x2560) takes its row count from `FINAL_ROWS`. The
  per-lane fault loops `$fatal` unless that last case spans **every** partition, so it
  needs `rows > 8*(N-1)`: 25 (N=4, stock), 61 (8), 125 (16), 253 (32).
- `run_dma.py <N> <tb.sv> [controller.sv]`: imports `tools.sim_radix3_matvec.vectors`
  and runs xvlog/xelab/xsim with `RADIX3=1 SHARED_QUANT=1 PORTS=N` (production config).

To reproduce: `python -I build/experiments/sim_nports/run_dma.py 4 tests/matvec_parallel_dma_tb.sv`,
and `FINAL_ROWS=125 python -I .../run_dma.py 16 .../tb16.sv build/experiments/ports_guard/matvec_partition_controller.sv`.

### Results (xsim)

| run | controller | controller TB | full DMA TB |
|---|---|---|---|
| a) PORTS=4, control | stock `rtl/` | PASS, 302 cases | PASS, 58 commands (stock TB); generated N=4 TB also PASS, 58 |
| b) PORTS=8 | widened-guard copy | PASS, 302 | PASS, 74 commands, 61-row final case |
| c) PORTS=16 | widened-guard copy | PASS, 302 | PASS, 106 commands, 125-row final case |
| extra: PORTS=32 | widened-guard copy | PASS, 302 | PASS, 170 commands, 253-row final case (2 min) |
| negative control, PORTS=16 | guard copy + mutant: lanes >=4 get `weight_addr+16` | **FAIL** at 4.7 µs, "Wrong weight offset" | **FAIL** on the first 125-row command (`errors=040`, core error from misaligned trits) |

The control passed, so the harness is sound. The mutant shows that both TBs really do
check lanes 4 and up, so the PASSes aren't vacuous. **No divergence at any PORTS.**

### Why it works: the RTL has no 4-specific logic beyond the guard

The partition math is `matvec_partition_controller.sv:46-50` (`partition_rows_next`) and
the DISPATCH loop at 121-133. (Lines 66-75, which the request named, are the descriptor
*validity* check, `valid_command`. It doesn't depend on PORTS.)
- `PORTS==2` is a special case: half the rows, rounded up to whole output beats. Every other
  PORTS uses `((output_beats+PORTS-1)/PORTS)*lanes`, i.e. ceil(beats/PORTS) beats per lane.
  So PORTS=4 already runs the generic branch, and 8/16/32 run the same code. The 2-port
  branch is the only special case, and it isn't on the scaling path.
- DISPATCH: `enabled[i]=i*partition_rows<rows`, `child_rows[i]` = the remainder for the
  last active lane, and offsets `i*partition_weight_bytes` and `i*partition_rows*(2|4)`.
  All are generic in `i`, with 32-bit products, which max out at 31 x 6912 x 1392 B ≈ 298 MB for 32 lanes.
- `matvec_parallel_dma.sv` is a `for genvar` over PORTS. The prep reader borrows port 0
  at any N. `bf16_shared_quantizer`/`quantized_activation_fanout` are `[PORTS-1:0]`
  vectors with no `$fatal`.
- Lanes beyond the last partition (e.g. 15 of 16 lanes idle on a 1-row command) get
  `child_rows=0` and are never launched. That's exercised: the 1- and 9-row quick cases
  run at every N.

### What this doesn't cover

- `bitnet_control.sv`'s `mv_axi_*[4]` mux (it caps the integrated design at 4, separately
  from the controller guard). That's an RTL change, not a bug.
- The checkpoint fixtures, and DMA-level row counts above 253. Large row counts (640, 2560,
  6912) are covered by the controller TB's split/offset checks, not end to end.
- Timing, placement, and the cost of the all-lanes `out_ready` AND at 16 lanes. That's a
  placed-run question.

**Verdict: 16-lane matvec is a real option.** It isn't a fixable bug or a redesign. The only
change `matvec_parallel_dma` needs is the `$fatal` guard at
`matvec_partition_controller.sv:63`, so the area/timing numbers from the overnight
sweep describe a design that works in simulation.

## Trading DSPs for LUTs in `ternary_dot` (Item 1, 2026-11-04)

**Session 3: now a real parameter in `rtl/`** (commit b07909e). `ternary_dot` has
`parameter string MUL_STYLE = "dsp"`, threaded through `radix3_matvec`, `ternary_matvec`,
`matvec_dma`, `matvec_parallel_dma` and `bitnet_control` (all default `"dsp"`; the wrapper
doesn't set it). `"dsp"` is `main`'s mapping. `"lut"` is the experiment below. Any other
value `$fatal`s. Re-measured, OOC synth, `radix3_matvec`:

| part | MUL_STYLE | LUT | FF | BRAM | DSP | WNS |
|---|---|---|---|---|---|---|
| `xck26-sfvc784-2LV-c` | default | 3,387 | 3,190 | 22 | 128 | +1.073 (identical to pre-branch) |
| `xcu55c-fsvh2892-2L-e` | default | 3,374 | 3,190 | 22 | 128 | +1.799 (identical to pre-branch) |
| `xcu55c-fsvh2892-2L-e` | `"lut"` | 4,785 | 4,862 | 22 | 0 | +1.776 (identical to the `lutdot_attr` copy) |

xsim, `matvec_parallel_dma_tb` (new `LUT_MUL` 0/1 generic) at PORTS=4 and 16 under both
settings: PASS 58 / 106. The `xelab` log confirms the override reaches `ternary_dot`. To pass
the string to `probe_part.tcl`, use `PROBE_GENERICS='MUL_STYLE="lut"'`; the script now strips
quotes from the report filename.

**All numbers here are OOC synthesis estimates** (`xcu55c-fsvh2892-2L-e`, 245 MHz,
`PROBE_THREADS=2`, one run at a time). None are placed or routed.

**Variant.** `build/experiments/lutdot_attr/ternary_dot.sv` is an out-of-tree copy (build/
is gitignored, so here is the full diff against `rtl/ternary_dot.sv`, which is unmodified):

```diff
-        (* use_dsp="yes" *) wire signed [ACT_W+1:0] product = activation * factor;
+        (* use_dsp="no" *) wire signed [ACT_W+1:0] product = activation * factor;
-        localparam DSP_STYLE = level<2 ? "yes" : "no";
+        localparam DSP_STYLE = "no"; // EXPERIMENT lutdot_attr: all LUT
```

Both lines matter. The stock DSPs come from the product (line 61) *and* from reduction
levels 0-1 (line 70). **The cheap attribute version is enough: synthesis infers zero DSPs
in the dot.** I also built the explicit negate/zero-select version
(`build/experiments/lutdot_explicit/`: sign-extend, then `+a / -a / 0` mux, no `*`). On
radix3_matvec it came out *worse* (4,965 LUT vs 4,785) with identical timing, so the
attribute version is the one carried forward. Run with `PROBE_TAG=lutattr`, passing the
copy by absolute path.

| config (U55C, OOC synth) | LUT | FF | BRAM | DSP | WNS | fits SLR0? |
|---|---|---|---|---|---|---|
| `radix3_matvec` stock | 3,374 | 3,190 | 22 | 128 | +1.799 | yes |
| `radix3_matvec` LUT dot | 4,785 | 4,862 | 22 | **0** | +1.776 | yes |
| `matvec_parallel_dma` P=16 stock ² | 99,124 (25.6%) | 79,189 | 364 (60.7%) | 2,085 (78.3%) | +0.891 | yes, DSP-tight |
| `matvec_parallel_dma` P=12 LUT dot ⁵ | 89,951 (23.3%) | 79,962 | 276 (46.0%) | **29 (1.1%)** | +0.900 | yes |
| `matvec_parallel_dma` P=16 LUT dot ² | 119,645 (30.9%) | 106,002 | 364 (60.7%) | **37 (1.4%)** | +0.891 | yes |
| `matvec_parallel_dma` P=32 LUT dot ² | 261,602 (67.6%) | 256,733 | **716 (119%)** | **99 (3.7%)** | +0.875 | **no: BRAM +116** |

² Uses the widened PORTS guard copy (`build/experiments/ports_guard/`), as before.
⁵ Session 2: uses `build/experiments/ports_guard_any/` (guard `1..32`), since 12 isn't in
the power-of-2 copy's set. xsim-verified at PORTS=12.
Function at PORTS>4 was later verified in xsim (session 2, Item 1).

The stock radix3_matvec rerun matched the earlier number exactly (+1.799). That also
confirms the `set_false_path` rewrite in `probe_part.tcl` didn't change timing.

**Cost per lane:** the LUT dot adds ~1,400 LUT and ~1,700 FF per lane and removes 128 DSPs
(a lane goes from 130 DSP to 2). At P=16 a `matvec_dma` lane is 6,866 LUT (stock 5,522).
At P=32 the average lane is 7,625 LUT: synthesis replicates more fanout logic as the
design grows. The controller (10.1k LUT at P=32) and shared quantizer (7.2k) also grow
with lane count.

**Timing:** unchanged. The dot's LUT adder paths are not in the top 20 of radix3_matvec
(all top-20 endpoints are the activation-load write path at +1.776). In
matvec_parallel_dma, all top-20 endpoints at P=16 and P=32 are still the controller's
dispatch arithmetic. In synthesis, WNS at P=32 is +0.875 vs +0.884 stock.

**Answer: how many lanes fit in SLR0 with the LUT multiply?** (module alone, OOC synth)

| limit | stock dot | LUT dot | LUT dot + URAM activations (Item 2) |
|---|---|---|---|
| DSP (2,664) | ~20 lanes (130/lane) | not binding (~2-3/lane) | not binding |
| BRAM (600) | ~26 lanes (22/lane) | **~26 lanes (22/lane)** | ~147 (4/lane) |
| LUT (386,880) | ~60 | ~48 (~7.6k/lane at scale) | ~48 |
| URAM (320) | — | — | ~35 (9/lane, 18 per pair) |
| **binding** | **DSP, ~20** | **BRAM, ~26** | **URAM, ~34 (17 pairs); 32 fits at ~68% LUT** |

So the LUT multiply alone buys ~20 -> ~26 lanes, and the next wall is the per-lane
activation BRAM. **32 lanes needs both the LUT dot and URAM activation sharing.** The cost
of the LUT dot at 32 lanes is +65k LUT (+17% of SLR0) and +100k FF, for no timing loss in
synthesis. These are module-alone numbers. The rest of `bitnet_control` either competes
for SLR0 or has to sit in SLR1/2 (see Item 6).

## Can the activation buffer be shared? (Item 2, analysis only, 2026-11-04)

Production path: RADIX3=1, so each lane's core is `radix3_matvec`. `layer_controller.sv:119`
issues `mv_bf16_input=1`, so `matvec_dma.sv:245` runs the core with `cmd_int16=1`.

**1. Do all lanes see the same data? Yes, all of it.** `matvec_partition_controller.sv`
splits a matvec by *rows only*. In DISPATCH, each lane gets its own `child_weight_addr[i]`,
`child_result_addr[i]` and `child_rows[i]`, but a single shared `child_activation_addr` and
`child_cols`. Every lane caches the *entire* activation vector (up to 6912 columns). With
SHARED_QUANT=1 the vector is quantized once, and `quantized_activation_fanout.sv` broadcasts
each 128-bit beat to all lanes. A beat retires only when every enabled lane has taken it
(`retired`/`retire_beat`/`in_ready`, lines 22-27). So **the load phase is already
lockstep**, and it's the AND across all lanes' `out_ready` that formed the PORTS=4 critical
path.

**2. Read pattern per lane, compute phase** (`radix3_matvec.sv`):
- Storage: `logic [1279:0] activation_memory[0:CACHE_WORDS-1]` with `CACHE_WORDS =
  (6912+79)/80 = 87` (lines 25-27). One word holds 80 int16 activations. They're assembled
  from ten 128-bit beats (int16) or five (int8, sign-extended to 16 bits at lines 55-57)
  and written once per word (line 69).
- Read: `if(weight_fire) cached_activations<=activation_memory[column_chunk]` (line 70).
  That's **one full 1280-bit word per accepted weight beat**, which is every cycle at full
  rate. Each 16-byte radix3 weight beat carries 80 trits and needs 80 activations
  (lines 94-96).
- Address: `column_chunk` steps 0..`chunks-1` within a row and wraps for the next row
  (lines 132-135). So every lane walks the *same address sequence* (0,1,..,86,0,1,..), once
  per row.
- Simultaneity: **lanes are not synchronized during compute.** `weight_fire` depends on
  each lane's own weight stream (`weight_valid && decoder_ready`, line 53), which comes from
  that lane's own AXI master. At a given cycle, lanes sit at different `column_chunk` values.
- Writes and reads never overlap. The partition controller only completes when all lanes
  finish (`(finished & enabled)==enabled`), so the next load can't start under another
  lane's compute.

**3. Could one buffer serve N lanes?**

| option | how | BRAM per lane | catch |
|---|---|---|---|
| (a) BRAM shared by 2 lanes (two read ports) | each lane uses one port of a true-dual-port BRAM | **18 (no saving)** | A RAMB36 port is at most 72 bits wide in simple dual-port mode but **36 bits per port in true dual-port**. 1280 bits on each of two ports needs 1280/36 = 36 RAMB36 for 2 lanes. Width-bound, so the depth doesn't help |
| (b) **URAM shared by 2 lanes** | URAM288 has two ports and each stays **72 bits wide**. 18 URAM give 2 x 1280 bits/cycle | **0** (18 URAM per pair) | 87 of 4096 deep (2% fill), but URAM is otherwise unused. Read latency 1-2 cycles plus output regs. Both lanes of a pair load in lockstep through the fanout, so one port writes during load |
| (c) one buffer, lockstep broadcast | all lanes advance `column_chunk` together. One read per cycle fans out through a pipelined register tree | ~2 (a per-lane weight FIFO absorbs channel jitter) + one shared 18 | Throughput becomes the *slowest* HBM channel each cycle. A 1280-bit x 32-way broadcast is ~10-15k FFs and heavy routing across SLR0. It changes lane independence, so it's a real RTL change |
| (d) narrower storage | store int8 levels and expand on read | — | Doesn't work: production values are exact 15-bit-magnitude coefficients from `bf16_quant_element`'s bank ROM, not int8. Expanding would need 80 ROM lookups per lane per cycle |

**4. URAM fit: yes, for (b).** The constraint is *width x lanes*, not capacity. Each
1280-bit read port needs 1280/72 = 18 URAMs, and each URAM has 2 full-width ports, so
**18 URAM per 2 lanes**:

| lanes | URAM (of 320 in SLR0) | RAMB36 freed |
|---|---|---|
| 16 | 144 (45%) | 288 |
| 32 | 288 (90%) | 576 |

At 32 lanes that brings the matvec BRAM from 716 down to ~140 tiles. That's the 4 decoder
ROM tiles per lane (already dual-read, `radix3_decode.sv:34-35`, so not shareable) plus
~12 fixed. It moves the module from 119% of SLR0 BRAM to ~23%.
**Feasible. Not implemented, per the instruction.** Sketch:
`(* ram_style="ultra" *)` on a pair-shared `activation_memory` in a new two-lane wrapper.
Port A takes writes from the (lockstep) load plus lane 0's reads, and port B takes lane 1's
reads. Add a pipeline register on the read for URAM latency, plus the matching
`stage_valid` delay. Things that need a placed run: URAMs sit in a few dedicated columns,
so 16 pairs x 18 URAM pull lanes toward those columns, and URAM cascade/latency could
shift the critical path.

## LM head memory path (Item 5, analysis only, 2026-11-04)

**Per-token stream.** During generation, `bitnet_control.sv:406-409` issues the head with
`cmd_first_row=0`, `cmd_rows=128256` and `cmd_capture=0` (logits are not written out; only
the argmax token comes back). `lm_head_parallel_dma #(.PORTS(4))` (`bitnet_control.sv:405`)
hands the command to `lm_head_partition_controller`:
- **Split:** with `rows>8` and no overlap, `saved_split=1` (`lm_head_partition_controller.sv:143`).
  `split_quotient=(rows>>3)/PORTS` and `split_remainder` give each port a *contiguous* row
  range in multiples of 8 (lines 150-151, partition math at 72-76). For 128,256 rows that's
  16,032 groups of 8 / 4 = **32,064 rows per port, 164.2 MB each**.
- **Per port** (`lm_head_dma.sv`): first read the 5,120 B hidden vector from scratch
  (`HIDDEN_START`, line 100: `cmd_bytes = 5120`). Then **one contiguous read** of
  `rows*5120` bytes starting at `DDR_BASE + EMBEDDING_OFFSET + first_row*5120` (lines
  184-185). It's fully sequential: row r+1 directly follows row r, with no stride.
- **AXI shape:** `axi_read_stream #(.BURST_BEATS(64))` (`lm_head_dma.sv:97`), so INCR bursts
  of 64 x 16 B = **1 KiB**, `OUTSTANDING=8` (default), ID 0. Bursts are cut at 4 KiB
  boundaries (`axi_read_stream.sv:48-50`). Data is 128-bit.
- **Ports:** head lane 0..3 maps to `m_axi`, `mvm_axi`, `vec_axi`, `attn_axi` while
  `hc_busy` (`bitnet_control.sv:237-238, 618, 856`). The head takes **all four** masters,
  so nothing else overlaps it.
- **Rate:** each lane's `lm_head_stream_dot` takes one 128-bit beat per cycle (8 bf16
  weights x 8 bf16 hidden values), 320 beats per row (`lm_head_stream_dot.sv:2`,
  `lm_head_engine.sv:33` caches the hidden vector as `[127:0] cache[0:319]`). At 4 x 16 B x
  245 MHz = 15.68 GB/s, 656.7 MB takes **41.9 ms/token, ~40% of the 105.5 ms token at 9.479
  tok/s**. This is arithmetic, not a measurement.

**Where bf16 is baked in** (what changes for int8/int4 storage):

| place | assumption |
|---|---|
| `lm_head_dma.sv:184-185` | row stride `first_row*5120` and `rows*5120` bytes (2560 x 2 B) |
| `lm_head_partition_controller.sv:135` | hidden length `41'd5120` (DESC_PREP) |
| `lm_head_stream_dot.sv:2, 76-82` | 8 lanes per 128-bit beat and 320 beats per row. `bad_code` checks the bf16 exponent `b[14:7]` against 97..130 (a model-range assertion) |
| `lm_head_stream_dot.sv:172-180` | splits a/b into bf16 sign, exponent `[14:7]` and mantissa `{e!=0,[6:0]}`, then takes an exact 8x8 mantissa product and an exponent-derived shift |
| `lm_head_round.sv` | exact 315-bit accumulator x 2^-170 rounded to **bf16** (the logit format the argmax compares) |
| `lm_head_engine.sv:52-55`, `lm_head_partition_controller.sv` `greater()` | argmax compares bf16 sign-magnitude logits, earliest index wins ties |
| `embedding_controller.sv:52` | the *input* embedding lookup reads the **same table** (`DDR_BASE+EMBEDDING_OFFSET+token*ROW_BYTES`), because embeddings are tied |

For int8/int4 the stride and beat count change (2560 B or 1280 B per row; 160 or 80
beats). The dot core becomes an integer MAC: int8 x bf16 hidden needs a per-row (or
per-group) scale applied after the integer sum, which is simpler hardware than the current
exact-float path. Each 128-bit beat would carry 16 or 32 weights, so for the same bytes/s
the dot needs 2-4x the lanes. The input embedding lookup either keeps a bf16 copy (an extra
657 MB, trivial in 16 GB of HBM, and read only 5 KB/token) or dequantizes.

**Does argmax need all 128,256 logits?** As written, yes. Each lane computes every row's
exact logit and keeps a running best (`lm_head_engine.sv:104-105`), and the 4 lane winners
go through a fixed 4->2->1 pair tree (`lm_head_partition_controller.sv` FINISH_PAIR). There's
no early exit: a later row can always win. **But the structure allows an *exact* two-pass
scheme**, which matters because the verification here is bit-exact token matching:
1. Pass 1 streams a **quantized** copy (int8: 328 MB, int4: 164 MB) and computes approximate
   logits plus a *rigorous* error bound per row (from the per-row scale and ||h||_1, which
   is cheap and exact).
2. Keep every row whose upper bound >= the best row's lower bound. That candidate set is
   provably a superset of the true argmax, after allowing for bf16 rounding of the final
   logit.
3. Pass 2 recomputes only the candidates **exactly from the bf16 table**, using the existing
   `lm_head_stream_dot`, at 5 KB per candidate.

The result is identical to the full bf16 argmax, so it doesn't break bit-exact verification.
LM-head traffic falls from 657 MB to ~328 MB (int8) or ~164 MB (int4), plus 5 KB per
candidate. That's **-30% or -46% of total per-token traffic** (the levers named in "Key
facts"), *without* the lossy-model problem. Unknown: how many candidates survive, which
depends on the logit margin distribution. If the top-2 margin is usually wider than the int8
error bound, it's a handful. The way to find out is an offline Python study with
`tools/lm_head_full_audit.py`-style references on real hidden states, before any RTL.

## LM head port scaling (scoped in session 2 Item 2; implemented and measured in session 3)

### Status (session 3, 2026-11-04): works in xsim to 16 ports; meets 245 MHz in synth at 16

**Done, in `rtl/` on `u55c-port`** (commit 29ff823, controller rewrite by Zeead):
- The fixed 4->2->1 winner tree (FINISH_PAIR + FINISH compare) is replaced by a **REDUCE**
  state. It scans lanes 0..PORTS-1, one per cycle, and keeps a running best. A lane replaces
  the best only on a strictly greater logit, and disabled lanes are skipped. That is option A
  below. The enum still fits 3 bits because REDUCE takes FINISH_PAIR's encoding.
- `split_remainder` is now `$clog2(PORTS)` bits.
- The guard allows 2..32.
- REDUCE takes PORTS cycles where FINISH_PAIR took 1, so `cycles` grows by PORTS-1 per
  command. No testbench asserts an exact count on a command that reaches REDUCE. The only
  exact check is `cycles==2` on rejected descriptors.

**Closed-form offsets: done** (commit 12c0c01, fix 2 below). `partition_cursor` is gone. In
the split path, each lane computes `offset[i] = 8*(i*split_quotient + min(i,split_remainder))`
on its own (`i` is a constant per unrolled lane, so it's a constant multiply). The last
lane still takes `saved_rows - offset[PORTS-1]`.
- **Algebra:** lane j<PORTS-1 gets `8*(q+[j<r])`, so the sum over j<i is
  `8*(i*q + min(i,r))`. **No underflow:** with g=rows>>3=P*q+r and r<=P-1, the last offset
  is `8*(g-q) <= rows`, and the last lane gets `8q + rows%8`. The largest offset fits in
  ROW_W=17 bits.
- **Kept exactly:** the PORTS==2 branch is untouched. In the non-split case, lane 0 gets
  offset 0 and all rows, and lanes >=1 get 0 rows at offset `saved_rows`, which is what the
  running sum gave them. Those lanes are disabled, but their `child_first_row`/
  `child_logits_addr` are still registered onto the ports, so the value is preserved
  rather than zeroed.
- **Equivalence check:** a Python model of old vs new (17-bit arithmetic) over every
  rows 1..128,256 and PORTS 3..32 found 0 mismatches in 67.3M lane (offset, rows) pairs.
- **xsim against `rtl/`:** extended multiport TB at 2/3/4/8/16 PASS 58/67/76/112/184,
  two-port TB PASS 96, and `lm_head_parallel_dma_tb` P=2 PASS 53. The counts are unchanged.

**Verification (xsim, Vivado 2025.2, all against `rtl/`):** see "LM head simulation status"
below. Every port count passes, including the extended multiport TB at 2/3/4/8/16.

**Measured: OOC synthesis, `xcu55c-fsvh2892-2L-e`, 245 MHz, `PROBE_THREADS=2`**
(source list as in "Probe dependency lists"):

| PORTS | LUT | FF | BRAM | DSP | WNS | failing endpoints | worst path |
|---|---|---|---|---|---|---|---|
| 4 (pre-rewrite, Item 3) | 26,702 | 17,984 | 8 | 60 | +1.182 | 0 | `split_quotient -> pending[3]`, 13 levels |
| 4 | 26,589 | 17,965 | 8 | 60 | +1.189 | 0 | `split_quotient -> pending[3]`, 13 levels (4 CARRY8) |
| 8 | 52,840 | 35,292 | 16 | 120 | **-0.199** | 1 | `split_quotient -> pending[7]`, 22 levels (8 CARRY8) |
| 16 | 105,169 | 69,830 | 32 | 240 | **-2.851** | 340 (TNS -374.8) | `split_quotient -> pending[15]`, 38 levels (16 CARRY8), 6.9 ns, 67% route |
| **closed-form offsets (12c0c01):** | | | | | | | |
| 4 | 26,598 | 17,967 | 8 | 60 | +1.297 | 0 | datapath: `lane[1].dma/writer/busy -> reader/outstanding` CE, 10 levels, 81% route |
| 8 | 52,835 | 35,295 | 16 | 120 | +1.534 | 0 | `split_quotient -> pending[7]`, 11 levels (4 CARRY8) |
| 16 | **105,349** | 69,854 | 32 | 240 | **+1.424** | 0 | `launched[14] -> read_beats[31]`, 13 levels (6 CARRY8) |

**With closed-form offsets the head meets 245 MHz in synthesis at 16 ports** (+1.424 ns,
from -2.851). It costs +180 LUT at 16 ports, which is noise. At 8 ports the offset path is
still the worst one, but it's 11 levels instead of 22.

**A second chain was behind the first, as suspected.** At P=16, all 20 top paths are
`launched[i] -> read_beats`/`write_beats` (10 each): the RUN-state `sum_reads`/`sum_writes`
loops (`lm_head_partition_controller.sv:105`), which add PORTS 32-bit child beat counters.
At +1.42 ns it's fine for 16 ports, but it grows with PORTS. At 32 ports, or once placement
adds route delay, it's the next thing to register: sum the counters only once at
completion, or keep a per-lane registered partial sum. Not touched here.

**Area scales linearly, slightly better than extrapolated.** Before the offset fix, it
worked out to 6,548 LUT, 4,322 FF, 2 BRAM and 15 DSP per port, with a ~400 LUT fixed part;
after it, 6,563 LUT and 4,324 FF per port. 16 ports measured 105,169 (then 105,349) LUT
against the 106,464 extrapolation (-1.2%). BRAM and DSP match it exactly. The REDUCE
rewrite is 113 LUT smaller than the pair tree at 4 ports.

**Before the offset fix, timing scaled worse than linear** (kept for the record). Logic depth on the worst path went
13 -> 22 -> 38 levels: one CARRY8 add per port, plus compare logic. WNS falls from +1.19
to -0.20 to -2.85 ns. At 16 ports the head would run at ~145 MHz in synthesis alone, before
any placement. Every top-20 endpoint at P=8 and P=16 is in the controller, sourced from
`split_quotient` and ending at the last lane's `pending`/`enabled`/`child_rows`/
`child_logits_addr`. That is the PARTITION offset chain, not REDUCE, and not the datapath.
REDUCE doesn't show up in any top-20 list. The fix is the one already scoped: closed-form
`offset[i] = 8*(i*quotient + min(i,remainder))` (constant multiplies, no chain), or a
registered or multi-cycle PARTITION. Either one cuts the path to O(1) in PORTS. This is
**required before any placed 16-port run**, and the area figures above may move slightly
once it's in.

### Original analysis (session 2, before the rewrite)

Line numbers below refer to the pre-rewrite file.

Read: `lm_head_partition_controller.sv` (202 lines), `lm_head_parallel_dma.sv` (158),
`lm_head_engine.sv` (123), plus `lm_head_dma.sv` and the `bitnet_control.sv` head mux.
Nothing was implemented at that point. The guard-only experiment below is a diagnostic.

### Exactly what assumed <=4 ports

| where | what | effect at PORTS>4 |
|---|---|---|
| `lm_head_partition_controller.sv:60` | `$fatal` unless 2..4 | elaboration stops |
| `:54-57` | `winner_enabled[3:0]`, `winner_tokens/winner_logits[0:3]`, `pair_token/pair_logit[0:1]`, `pair_valid[1:0]` | the reduction only has 4 inputs |
| `:81-83` | `for(i=0;i<4;i++)` clears the winner inputs | fixed 4 |
| `:92` | `winner_*[i]=...` inside `for(i<PORTS)` | for i>=4 the writes are out of range and **silently dropped** (no sim error) |
| `:109` | pair reset loop `i<2` | fixed |
| `:172-187` FINISH_PAIR | two fixed comparisons, (0,1) and (2,3) | lanes >=4 never compared |
| `:188-197` FINISH | final (pair0, pair1) compare | fixed 2->1 |
| `:37`, `:151` | `split_remainder` is `logic [2:0]`, assigned `3'((rows>>3)%PORTS)` | correct up to PORTS=8. At 16/32 the remainder is truncated mod 8. **Not a wrong answer**, because the last lane takes `saved_rows-partition_cursor` (`:75`), so every row is still covered once, in order. But up to 7x8 rows pile onto the last lane (load imbalance). Production `rows=128256` gives 16032 groups of 8, and 16032 % {8,16,32} = 0, so the decode command is unaffected |
| `:29` | state enum is `logic [2:0]` with all 8 encodings used | a new REDUCE state needs 4 bits (trivial) |
| `:2` | comment "two to four" | — |
| `bitnet_control.sv:405` | `lm_head_parallel_dma #(.PORTS(4))` | instantiation |
| `bitnet_control.sv:235-939` (`hc_axi_*[4]`) | head lanes 0..3 hard-mapped to `m_axi`, `mvm_axi`, `vec_axi`, `attn_axi` (e.g. `:618`, `:856`) | the same `[4]` top-level mux the matvec has. Rewrite both together |

**Generic as written, no change needed:**
- `lm_head_parallel_dma.sv`: all ports are `[PORTS]`, and the lanes are a `for genvar`
  (`:97`).
- `lm_head_engine.sv` and `lm_head_dma.sv`: no notion of port count.
- In the controller: the partition loop (`:61-79`), the counter/error sums (`:84-91`),
  PARTITION (`:153-160`) and RUN (`:161-171`).

**Diagnostic (xsim, guard-only copy at `build/experiments/head_guard/`):** with only `:60`
widened, the parameterized multiport TB **fails at PORTS=8 and 16**, on the case where
the last partition holds the winner (33 rows, `right_wins=1`): `selected_token` 100
(lane 0) instead of 132 (lane PORTS-1, logit 0x4000), with `errors=0`. That's a silent
wrong argmax, exactly the `:92` truncation. PORTS=4 passes with the same copy.

### Does the row split generalize? Yes, except one register width

The `PORTS!=2` path (`:71-76`) is generic. `split_quotient=(rows>>3)/PORTS`. Lane `i`
gets `(quotient + (i<remainder))*8` rows at a running offset, and the last lane gets
whatever is left, including the `rows%8` tail. Partitions are contiguous and ascending
in lane index, so **lane order is row order**. The argmax tie rule depends on that.
Enabled lanes aren't always a prefix: at 4 ports, 20 rows gives lanes {0,1,3}, because lane 3
takes the tail. The reduction therefore has to carry per-input valid bits, as the
current pair tree already does. The `PORTS==2` branch (`:64-70`) keeps the accepted
two-port split, and nothing on the scaling path uses it.

Fixes:
1. `split_remainder` becomes `$clog2(PORTS)` bits.
2. `partition_cursor` (`:72,76`) is a combinational chain of PORTS 17-bit adds feeding
   PARTITION. The already-worst LM head OOC path (`split_quotient -> pending[3]`, 13
   levels, Item 3) would get ~4-8x deeper at 16-32 ports. Use the closed form
   `offset[i] = 8*(i*quotient + min(i,remainder))` (constant multiplies), or spread
   PARTITION over a few cycles. The divide by a power-of-2 PORTS is a shift. Non-power-of-2
   PORTS (e.g. 12) gives a constant divide in PREPARE, which is registered.

### An N-way argmax that preserves the tie rule exactly

The current rule (`:173-185`), with left = the lower lane index:
`take L if L.valid && (!R.valid || !greater(R.logit, L.logit)), else R`. `valid = L.valid || R.valid`.
`greater()` (`:95-99`) is strict and treats +0/-0 as equal, so on a tie the left value *and its bit
pattern* win. Within a lane, `lm_head_engine.sv:104` only replaces on strictly greater,
so the earliest row wins inside a lane too. Lanes are in ascending row order, and the result
is the **earliest global index among the maxima**. That operator is associative over *adjacent*
segments, so any reduction that only ever combines a left neighbour with its right neighbour
preserves the result bit for bit. Two ways to build it:

| option | structure | latency | cost | timing |
|---|---|---|---|---|
| **A. sequential scan (recommended)** | REDUCE state, i=0..N-1: `best <= take(best, lane[i])`, with `best` starting invalid. Or shift the existing `tokens[]/logits[]/enabled` registers down one per cycle and compare against the head, which avoids an N:1 mux | N cycles (32 cycles = 131 ns at 245 MHz, against a ~28-50 ms token) | 1 comparator, 1x49-bit best register, reuses the existing per-lane regs. ~100-200 LUT | one 16-bit compare + mux per cycle, independent of N |
| B. registered binary tree | `$clog2(N)` levels, one register stage per level. Pair (2k,2k+1) at every level. Pad to a power of 2 with `valid=0` leaves | 4 levels at 16, 5 at 32 | N-1 comparators + 49-bit regs per node, ~2-3k LUT / ~1.5k FF at 32 | one compare per stage |

Both preserve the tie rule, as long as the pairing stays in index order and padding uses
`valid=0` (never logit 0). Option A is smaller and easier to verify, and its N-cycle
latency is irrelevant at token scale, so it's what I'd build. `errors!=0` must still
suppress the selection (`:190`), as now.

### RTL work estimate (honest)

| piece | hours |
|---|---|
| Controller: guard, remainder width, closed-form offsets, REDUCE scan replacing FINISH_PAIR/FINISH | 4-6 |
| Extend `lm_head_partition_multiport_tb.sv` (out-of-tree first): winner in every lane position, ties across every lane boundary, a gap lane, error injection for lanes >=4 (it uses `4'(1<<i)`, which is 0 for i>=4), rows 64..127 for remainder balance | 3-4 |
| N-port copy of `lm_head_parallel_dma_tb.sv` (hard-wired to 2 memories). Same mechanical expansion as the matvec `gen_tb.py` | 1-2 |
| OOC synth at 16, then fix whatever the partition/reduction timing turns out to be | 2-4 |
| **LM head alone** | **~10-16** |
| Its share of the `bitnet_control` `[4]` -> per-channel ownership mux rewrite (shared with matvec, vec, attn), plus a control-level integration sim | +10-15 |

The integration figure is the soft one. I haven't run the control-level sims
(`tools/sim_layer --control ...`) on this machine, and they may have the same Linux-path and
`torch` dependencies as the LM head driver did.

## LM head simulation status (session 2 Item 3, updated session 3)

### Session 3: real `rtl/` controller, extended multiport TB

All xsim, Vivado 2025.2, runner `build/experiments/sim_head/run_head.py`, against
`rtl/lm_head_partition_controller.sv` (no copies).

| harness | PORTS | result |
|---|---|---|
| `tests/lm_head_partition_controller_tb.sv` (two-port, unchanged) | 2 | PASS, 96 |
| `tests/lm_head_partition_multiport_tb.sv`, before extension | 3 / 4 / 8 / 16 | PASS, 50 / 51 / 55 / 63 (8 and 16 failed with the guard-only copy) |
| `tests/lm_head_partition_multiport_tb.sv`, **extended** (commit 49fa28c) | 2 / 3 / 4 / 8 / 16 | **PASS, 58 / 67 / 76 / 112 / 184** |
| `tests/lm_head_parallel_dma_tb.sv` (real `lm_head_dma` lanes, synthetic cases) | 2 | PASS, 53 |

What the extension added to `tests/lm_head_partition_multiport_tb.sv`:
- The expected argmax now comes from an independent reference scan (signed-integer key,
  +0 == -0, strict greater, ascending lane order), not special-cased per mode. The
  expected split also models the PORTS=2 path, so the multiport TB runs at 2 as well.
- Fault injection uses `4'(1<<(i%4))`, which is nonzero for every lane. A second fault
  loop runs with every lane active (`16*PORTS+3` rows).
- The winner in every lane position, with losers that rise with lane index.
- Exact ties across every adjacent boundary, three ways: equal positive values; -0 then +0;
  and +0 then -0 (the left lane's bit pattern must survive).
- Every split remainder 0..PORTS-1 (`8*(PORTS+r)+5` rows). At PORTS=16 that covers
  remainders 8..15, the only cases that exercise the `split_remainder` width. At PORTS<=8,
  a remainder >=8 can't happen.
- Enabled-set gaps for every k in 1..PORTS-2 (`8*k+3` rows: lanes 0..k-1 plus the last
  lane). All active logits are negative, so a disabled lane's cleared +0 would win if the
  reduction didn't skip it. A tie across the gap is also included.
- `tools/sim_lm_head_partition_select.py` now runs 2/3/4/8/16 and expects
  96/67/76/112/184. It's still the Linux driver and wasn't run here.

**Mutation check** (P=16, out-of-tree copies in `build/experiments/head_mutants/`):

| mutant | extended TB | pre-extension TB |
|---|---|---|
| `split_remainder` back to 3 bits (faithful to the old code) | **FAIL** (partition mismatch) | pass |
| REDUCE ignores `enabled` | **FAIL** (gap case, `rows=11`) | pass |
| faults from lanes >=4 dropped (only the error OR) | **FAIL** | pass |
| lanes 4..14 take ties to the later lane | **FAIL** | FAIL (only via the 128,256-row case) |

Each bug the extension targets is now caught, and three of the four got past the old TB.
The first remainder mutant also truncated `i` in the compare, which the old code never did,
so the old TB caught it for the wrong reason. The faithful version above fixes that.

Still not covered: the datapath TB (`lm_head_parallel_dma_tb.sv`) is hard-wired to 2
memories, so no end-to-end LM head sim runs above 2 ports yet.

### Session 2 (pre-rewrite)

All xsim, Vivado 2025.2, out-of-tree Windows runners in `build/experiments/sim_head/`. No
`tests/` file was edited.

| harness | DUT | PORTS | result |
|---|---|---|---|
| `tests/lm_head_partition_controller_tb.sv` (`tools/sim_lm_head_partition.py`) | controller, mocked children | 2 (not parameterized) | PASS, 96 commands |
| `tests/lm_head_partition_multiport_tb.sv` (`tools/sim_lm_head_partition_select.py`) | controller, mocked children | 3 | PASS, 50 |
| same | same | **4, control, and the highest the RTL allows** | **PASS, 51** (the counts match the driver's expected 96/50/51) |
| `tests/lm_head_parallel_dma_tb.sv` (`tools/sim_lm_head_parallel_dma.py`) | full datapath: 2 real `lm_head_dma` lanes, exact dot, AXI models | 2 (hard-wired) | PASS, 53 commands (exact logits and argmax, faults, reset). Synthetic cases only; the `--reference-root` checkpoint cases need `torch` and the model, which aren't here |
| multiport TB + guard-only controller copy | diagnostic | 8, 16 | FAIL as predicted (wrong winner, see Item 2) |

The Windows copy of the DMA driver (`sim_lm_head_parallel_dma_win.py`, generated by
`make_win_driver.py`) changes only the xsim invocation, and stubs `tools.layer_reference`
because it imports torch. The test logic is the same.

**Could the harness test a larger N once the controller is parameterized?**
- **Controller level: yes, today.** `lm_head_partition_multiport_tb.sv` is already
  `#(parameter PORTS)`, computes its expected split independently, and already catches the
  winner-tree bug at 8/16. Before trusting it at N>4, it needs: error injection for lanes
  >=4 (`inject_errors[i]=4'(1<<i)` is 0 there, so lanes 4+ never get a fault); winner and
  tie cases at every lane position, not just "last lane wins" and lane-0 ties; and row counts
  where `(rows>>3)%PORTS >= 8`, or the remainder-width bug stays invisible. That's about 3-4 h,
  counted in Item 2.
- **Datapath level: not as written.** The DMA TB is hard-wired to 2 memories, the same way
  the matvec TB was hard-wired to 4. The `gen_tb.py` approach from session 2 Item 1 (expand
  arrays, instances and repeated per-memory expressions, then check that the N=original
  output is unchanged) carries over directly.

## First placed-and-routed runs: 16 lanes in SLR0 (session 4, 2026-11-04)

Module-level OOC implementation, not the integrated kernel and not hardware.
`xcu55c-fsvh2892-2L-e`, 245 MHz (4.082 ns), every cell pblocked to SLR0, clock from
`BUFGCE_X0Y24`, default directives, `PROBE_THREADS=2`. The I/O ports are false-pathed (OOC),
so paths to and from the AXI pins aren't timed, and the HBM interconnect isn't present.

### `matvec_parallel_dma` P=16, `MUL_STYLE="lut"`: closes, with no margin

`rtl/` as-is, `PROBE_GENERICS='RADIX3=1 PORTS=16 SHARED_QUANT=1 MUL_STYLE="lut"'`. Synth
2.4 min, then opt 1, place 18, phys_opt 1 and route 10 min. Route: 0 errors.

| | synthesis estimate | post-route | % of SLR0 user budget (386,880 / 600 / 2,664) | % of physical SLR0 in OOC (439,680 / 672 / 2,880) |
|---|---|---|---|---|
| LUT | 119,645 | 118,923 | 30.7% | 27.0% |
| FF | 106,002 | 105,994 | — | 12.1% |
| BRAM tiles | 364 | 364 | 60.7% | 54.2% |
| DSP | 37 | 37 | 1.4% | 1.3% |
| WNS | +0.891 | **+0.015** | | |
| TNS / failing endpoints | 0 / 0 | **0 / 0** | | |
| worst path | controller DISPATCH `partition_rows -> child_rows` | **`lane[12].dma/write_beats[4] -> controller/write_beats[31]`**, 13 levels, 3.806 ns = 1.306 logic + 2.500 route (**66% route**) | | |

**Where the synthesis estimate was optimistic:**
- **Timing, by 0.88 ns.** Synthesis said +0.891 ns; post-route gives +0.015. Every
  family lost 0.7-0.9 ns to placement and routing, which is consistent with the 57-80%
  route share the OOC reports already showed. On a full kernel with the HBM interconnect,
  pblocks shared with the head, and the shell, +0.015 doesn't survive. Treat the 16-lane
  matvec as **at the edge of 245 MHz**, not comfortably inside it.
- **The worst path changed family.** Synthesis ranked the controller's DISPATCH arithmetic
  worst. Post-route it's the **beat-counter sums**: the controller adds 16 lanes' 32-bit
  counters combinationally. Families in the top 100 post-route:

  | family | paths | worst slack |
  |---|---|---|
  | `lane.dma/write_beats -> controller/write_beats` | 20 | +0.015 |
  | `lane.dma/compute_stalls -> controller/compute_stalls` | 16 | +0.033 |
  | `controller/launched -> controller/read_beats` | 7 | +0.117 |
  | `controller/command -> controller/child_weight_addr` | 7 | +0.122 |
  | `controller/partition_rows -> controller/child_rows` (DISPATCH; synth's worst) | 27 | +0.131 |
  | `quantizer/fanout/canceled -> lane.dma/.../activation_memory` (WE) | 1 | +0.162 |
  | `controller/launched -> controller/read_wait` | 9 | +0.172 |

  It's the same family the LM head synthesis flagged (`launched -> read_beats`). These
  counters are statistics only: nothing in the datapath waits on them. That makes them the
  cheapest fix available: register each lane's counter into a per-lane stage and sum over
  2 cycles, or sum once at completion. Doing that, plus pipelining DISPATCH, should buy back
  several hundred ps.
- **Area was accurate:** LUT -0.6%, FF/BRAM/DSP identical.

**The shared quantizer fanout is not a failing path**, which settles the suspicion from the
first sweep. On the routed checkpoint (`build/probe/fanout_and.tcl`):
- the all-lanes `out_ready` AND paths, lane `state` -> `fanout/delivered`, `fanout/holding`
  and `quantizer/state` (9 levels), have **+0.723 / +1.107 / +0.956 ns** of slack;
- the tightest path through the fanout at all is `fanout/canceled[6] ->
  lane[6]...activation_memory` WE at +0.162 ns: only 4 logic levels, but **88% route**, since
  it fans one control bit out to 16 lanes' BRAMs across SLR0;
- Vivado replicated the broadcast logic on its own (6,265 cells match `*fanout*`).

### `lm_head_parallel_dma` P=16: closes, with a little more margin

`rtl/` as-is (REDUCE + closed-form offsets), `PROBE_GENERICS="PORTS=16"`. Synth 1.8 min,
then opt 1, place 14, phys_opt 1 and route 7 min. Route: 0 errors.

| | synthesis estimate | post-route | % of SLR0 user budget | % of physical SLR0 (OOC) |
|---|---|---|---|---|
| LUT | 105,349 | **92,159** | 23.8% | 21.0% |
| FF | 69,854 | 69,852 | — | 7.9% |
| BRAM tiles | 32 | 32 | 5.3% | 4.8% |
| DSP | 240 | 240 | 9.0% | 8.3% |
| WNS | +1.424 | **+0.118** | | |
| TNS / failing endpoints | 0 / 0 | **0 / 0** | | |
| worst path | `launched[14] -> read_beats[31]`, 13 levels | **`lane[11].dma/read_beats[3] -> controller/read_beats[31]`**, 13 levels, 3.629 ns = 1.517 logic + 2.112 route (58% route) | | |

**Where the synthesis estimate was optimistic:**
- **Timing, by 1.31 ns**, more than the matvec's 0.88. The placer's own estimate was
  already down to +0.103 before routing.
- **The beat-counter sum survived routing and is now the worst path**, the family synthesis
  flagged at +1.42. Post-route top-100 families:

  | family | paths | worst slack |
  |---|---|---|
  | `lane.dma/read_beats -> controller/read_beats` (beat-counter sum) | 19 | +0.118 |
  | `controller/saved_rows -> controller/child_first_row` (PARTITION) | 14 | +0.245 |
  | `controller/launched -> controller/write_beats` (beat-counter sum) | 8 | +0.284 |
  | `controller/saved_rows -> controller/child_logits_addr` (PARTITION) | 24 | +0.290 |
  | `controller/saved_logits_addr -> controller/child_logits_addr` (PARTITION) | 27 | +0.305 |
  | `lane.dma/head/dot/busy -> .../shifted_bin` (datapath, first appearance) | 1 | +0.378 |

  The closed-form PARTITION paths are now second, at +0.25-0.31 ns. They are no longer a
  chain, but they're still 16-way-wide compares and adds that fan out across SLR0.
- **LUT was *pessimistic*, by 12.5%** (105,349 -> 92,159). Nothing was removed (`opt_design`
  deleted 54 cells). The post-route number counts LUT *sites*, after the placer and
  phys_opt packed pairs of small LUTs into LUT6_2 (phys_opt alone combined 2,535). The
  head's narrow mantissa/exponent logic packs well, and the matvec's wide adder trees don't
  (-0.6%). Post-route is the real site usage.

**Both modules end on the same family: the beat-counter sums.** In both controllers the
read/write/stall counters of PORTS lanes are added in one combinational cycle. They're
statistics only, so registering them (a per-lane stage, then a 2-cycle sum, or a sum only
at completion) costs nothing functionally and is the first fix to make before the joint
placed run. PARTITION/DISPATCH pipelining comes next.

### What the two placed runs say about SLR0 together

They were placed and routed **separately**. Summing them is an area check, not a timing one:

| block | source | LUT | BRAM | DSP |
|---|---|---|---|---|
| `matvec_parallel_dma` P=16, LUT dot | **post-route** | 118,923 | 364 | 37 |
| `lm_head_parallel_dma` P=16 | **post-route** | 92,159 | 32 | 240 |
| attention + vector + controllers + glue | synthesis (Items 3, 7) | 40,638 | 34 | 29 |
| **total** | | **~251,720 (65.1% of 386,880)** | **~430 (71.7%)** | **~306 (11.5%)** |

This is 3.6 points of LUT below the synthesis-based 68.7%. BRAM doesn't move. The HBM
interconnect (~16-32k LUT, estimated) is still missing. The two engines alone each close
with only 15-118 ps of margin. Put into one SLR0 together, they compete for the same
routing around the HBM edge, so **expect the joint run to fail timing until the counter
sums are registered.**

The fanout is the most route-dominated path in the design, so it's the one to watch once
the matvec shares SLR0 with the head, but it isn't the limiter.

## `bitnet_control.sv` port ownership: what changes at 16 channels (session 4, analysis only)

I read all 1,418 lines of `bitnet_control.sv`, plus the AXI-facing parts of
`matvec_parallel_dma`, `matvec_partition_controller`, `matvec_dma`, `lm_head_dma`,
`embedding_controller`, `layer_controller` and `decoder_engine`. Nothing was changed. Line
numbers are for `u55c-port` (one line later than `main` from line 5 on, because of the
`MUL_STYLE` parameter).

### Who owns which port today

There are four physical masters. Each one is a priority mux, written out by hand for every
AXI field:

| top-level master | priority order (first true wins) | lines |
|---|---|---|
| `m_axi` (HP0) | head lane 0 if `hc_busy`, else matvec lane 1 if `mvm_busy`, else DDR test | 236-343 (`m_axi_*`), 519-544 (DDR test readies) |
| `mvm_axi` (HP1) | head lane 1 if `hc_busy`, else matvec lane 0 | 236-343 |
| `vec_axi` (HP2) | head lane 2 if `hc_busy`, else matvec lane 2 if `wide_mvm`, else `vector_dma` | 857-940 |
| `attn_axi` (HP3) | head lane 3 if `hc_busy`, else matvec lane 3 if `wide_mvm`, else attention | 617-724 |

`wide_mvm = MVM_PORTS==4 && mvm_busy` (line 196). Engines that make no AXI accesses:
- **Embedding:** `embedding_controller` asks `vector_dma` for a copy (`decoder_engine.sv:260-274`).
- **KV cache and multihead copies:** go through `vector_dma` as well (`layer_controller.sv:146`).
- **Activation reads:** the matvec's shared quantizer borrows matvec port 0
  (`matvec_parallel_dma.sv:144-170`, `prep_owner && p==0`).

Command and ack gating, which decide who may start:

| rule | where | what it protects against |
|---|---|---|
| response gating: every `*ready`/`rvalid`/`bvalid` going back into an engine is ANDed with that engine's ownership term (e.g. `hc_axi_rvalid[0]=m_axi_rvalid && hc_busy`, `mv_axi_rvalid[1]=... && mvm_busy && !hc_busy`, DDR test `&& !hc_busy && !mvm_busy`) | 273-371, 519-544, 671-724, 877-938 | **A response is delivered only to the current owner.** All engines use ID 0, so without this an idle engine would see another engine's R/B beats. It relies on each engine draining all outstanding transactions before `busy` drops, because the mux switches on `busy`, not per transaction |
| direct matvec start needs `!hc_busy && !gc_owned && !ddr_busy`, and at 4 ports `!vec_busy && !attn_busy` | 561 | in 4-port mode the matvec takes HP2/HP3 from vector and attention. Starting while either is mid-transfer would cut that transfer off its port |
| direct vector/attention start needs `!wide_mvm && !hc_busy && !gc_owned` | 942, 755, 801 | the reverse: don't start on a port that's lent to the matvec or head |
| DDR test start needs `!parent_busy && !mvm_busy` | 504 | HP0 is lent to the matvec and the head |
| `head_available` needs every engine idle; `layer_available` and `gc_available` the same (with `gc_append`, `gc_pop_pending` and an in-flight token read for generation) | 989-1005 | the head takes **all four** ports, so nothing else may be in flight. The layer and generation controllers own every engine for their whole command |
| the parent `ack` terms OR in `layer_accept || decoder_accept || head_accept || gc_accept` | 506, 568, 758/804, 946, 1010, 1024, 1039 | accepting a parent command clears the children's stale `done`, so a new owner doesn't inherit an old completion |
| IRQ sources are masked by `!parent_busy` etc. | 850-852 | child completions inside a parent command don't raise host IRQs |
| `decoder_engine.engines_idle` | 1022 | the decoder waits for all engines before it starts |

Inside a layer, `layer_controller` issues **one engine at a time** (ISSUE state:
`vec_cmd_valid` or `mv_cmd_valid`, never both, `layer_controller.sv:141-148`), and generation
runs decoder then head in sequence. So the **matvec and the head never overlap**, and neither
do the matvec and vector/attention. The time-sharing is safe by protocol; the mux priority is
only a backstop.

### What line 197's `$fatal` guards: load-bearing, not a style guard

`initial if(MVM_PORTS!=2 && MVM_PORTS!=4) $fatal`. The muxes above wire matvec lanes 0/1 to
HP1/HP0 always, and lanes 2/3 to HP2/HP3 only when `MVM_PORTS==4`. So:
- `MVM_PORTS=3`: lane 2's requests would go out on no port (`wide_mvm` is false), so the
  first matvec command would **hang**;
- `MVM_PORTS>4`: `mv_axi_*[0:MVM_PORTS-1]` slices off the end of the `[4]` arrays, so it
  fails to elaborate;
- `MVM_PORTS=1`: probably works, but nobody tested it.

The guard lists exactly the configurations the hand-written mux supports. Don't widen it
without the mux rewrite. The rewrite replaces it with a check against the channel count.
Other places hard-wired to 4:
- `lm_head_parallel_dma #(.PORTS(4))` at line 372;
- the bandwidth monitor's port vectors (222-228) and its MMIO map (`0x0920`..`0x098c`,
  lines 1393+). `axi_bandwidth_monitor` itself is already `#(PORTS)`.

### What "16 per-channel masters" should mean

**Keep the time-sharing between matvec and head, and give vector and attention their own
masters.** Per channel *i* in 0..N-1, one 2:1 mux: head lane *i* if `hc_busy`, else matvec
lane *i*. It's the same priority and response-gating rule as today, written once in a
`for genvar`. On the KV260, vector and attention had to lend their HP ports because only
four existed. At 16 that reason is gone: they move 5-14 KB per command, so a dedicated
master each costs nothing in bandwidth. That removes `wide_mvm`, its start interlocks (561,
755, 801, 942) and the 3:1 muxes.

| option | masters | HBM ports used | cost |
|---|---|---|---|
| **A. shared matvec/head per channel + dedicated vec + attn (recommended)** | 16 + 2 | 18 of 32, no sharing at the HBM | one generic 2:1 mux per channel. The protocol already guarantees exclusion |
| B. fixed owner per engine lane | 16 + 16 + 2 | 34 > 32 HBM ports, so v++ inserts SmartConnects to share ports | fabric interconnect per shared port, in the SLR0 we're already filling, for traffic that never overlaps |
| C. keep today's lending (vec/attn lend to wide matvec) | 16 | 16 | keeps the most complex logic for no gain |

The DDR test engine has no role in an XRT kernel. Drop it (Item 4 already marked it a
candidate for DELETE) or put it on a 19th master for HBM bring-up. Keep the KV260 build by
gating the old 4-port mapping on a parameter. Two top-level mux generators in one file is
the main source of risk in this rewrite.

### Bigger than the mux: weights need a per-channel layout

This isn't in any earlier estimate. Today `matvec_partition_controller.sv:127` and the head's
`lm_head_dma.sv:184-185` give lane *i* a **contiguous slice of one big matrix**
(`weight_addr + i*partition_weight_bytes`). On HBM, consecutive slices land in the same one
or two 512 MB pseudo-channels, so all 16 lanes would stream from one PC (~14 GB/s), not 16.
The point of 16 channels is that lane *i* reads PC *i*. That means:
- `tools/pack_model.py` emits **per-channel images**: channel *i* holds lane *i*'s rows of
  every matrix (and its 8,016 embedding rows), at the **same offset in every channel**;
- both partition controllers compute `child_weight_addr[i] = channel_base(i) + matrix_offset`
  (a constant stride of 512 MB, i.e. `i<<29`), in place of `weight_addr + i*slice_bytes`;
- `layer_controller`/`bitnet_layer_pkg` emit per-channel matrix offsets (a new generated
  table), not the contiguous-image ones;
- **the input embedding lookup** (`embedding_controller.sv:52`, `token*5120` into the same
  table) can't use the split head table without a token-to-channel divide. Keep a second,
  contiguous bf16 copy for it (657 MB across two PCs, read 5 KB per token), with its own
  offset constant. Today the two are tied (`EMBEDDING_OFFSET`).

The partition math (which rows each lane gets) doesn't change, so the xsim results hold.
Only the address formula and the image layout change.

### The scratch problem

Per token, these touch scratch (the 16 MB window at `SCRATCH_BASE`) from more than one lane:

| traffic | who | size |
|---|---|---|
| LM head hidden vector | **every** head lane reads it (`lm_head_dma` HIDDEN_START) | 5,120 B x 16 |
| matvec results | **every** matvec lane writes its row slice (`child_result_addr[i]`, `matvec_partition_controller.sv:127`) | 2-4 B x rows, split across lanes |
| matvec scale | every lane reads 16 B when `scale_from_ddr` | 16 B x 16 |
| matvec activations | only port 0 (shared quantizer), then broadcast on chip | 5-14 KB |
| KV cache, vector, attention | their own masters | small |

So it's both the head's hidden read and the matvec's scattered result writes, and the
consumer (`vector_dma`) then reads the whole result vector.

| option | how | cost | verdict |
|---|---|---|---|
| **A. global addressing through the HBM switch** | `--connectivity.sp kernel.m_axi_chN:HBM[0:31]` on every port. The U55C HBM's hardened switch lets any port reach any PC. Heavy weight streams stay local (lane *i* -> PC *i*), and only scratch/KV crosses the switch | **No RTL change** for scratch. Lateral switch bandwidth is limited, but the crossing traffic is a few hundred KB per token against 1 GB of local streaming. Needs measuring: does enabling the full range slow the local streams? Also needs a deterministic base address (see below) | **Recommended for the first build** |
| B. replicate scratch per channel | each lane reads and writes its own PC's copy | the hidden vector needs a 16-way replicate write after every producer. Matvec results land in 16 PCs and the consumer must **gather** them, which needs global access anyway. New replicate/gather stages in `layer_controller`. Large RTL change | doesn't remove the need for A |
| C. funnel scratch through one port | the head reads the hidden once and broadcasts it on chip, as the matvec's shared quantizer already does. Matvec lanes send result slices to one gathering writer. Scale is read once | ~200-300 LUT broadcast in `lm_head_parallel_dma` (the quantizer fanout pattern), a 16:1 result-write arbiter in `matvec_parallel_dma`, and test updates. Every lane port then needs exactly one PC, so there's no switch dependency | **Fallback**, if A's measured local bandwidth suffers |

**Base addresses:** the RTL range-checks and offsets come from compile-time `DDR_BASE`/
`SCRATCH_BASE`/`KV_OFFSET` (15 CONSTANTS files). XRT hands out buffer addresses at run
time, but a buffer the size of a whole PC (512 MB) bound to that PC has to start at the
PC's base. So allocating whole-PC buffers keeps the addresses deterministic, and the
constants stay constants. **Verify this on the Vitis machine first.** If it doesn't hold,
`DDR_BASE` becomes a register loaded through `s_axi_control`, which touches all 15 files.

### Revised hour estimate (replaces the "+10-15" integration line)

| piece | hours |
|---|---|
| `bitnet_control.sv`: generic per-channel 2:1 mux (`for genvar`), dedicated vec/attn masters, head `PORTS=N`, bandwidth monitor N + MMIO, guard at 197, plus a parameter keeping the KV260 4-port mapping | 12-16 |
| Per-channel weight addressing in both partition controllers (channel stride) + TB updates (the TBs already check every offset; their expected formula changes) | 6-10 |
| Layer-pkg per-channel offset table + separate input-embedding table (`embedding_controller`, layer pkg) | 3-5 |
| `tools/pack_model.py` per-channel images + a matching reference in the sims | 4-6 |
| `bitnet_board_pkg` for HBM (whole-PC windows, scratch in one PC) | 2-3 |
| Control-level xsim at N=16. `bitnet_control_tb`, `layer_control_dma_tb`, `bitnet_bandwidth_mmio_tb` and `head4_ownership_tb` are 4-port; expand like `gen_tb.py` | 8-12 |
| Vitis wrapper (18 `m_axi`, `ap_clk`, `s_axi_control`), `kernel.xml`, `package_xo`, connectivity (Linux) | 8-12 |
| Scratch option A: no RTL. Measuring it (local-stream bandwidth with the switch enabled) | in the board bring-up |
| **total to a linkable 16-channel kernel** | **~43-64** |
| if A fails and C is needed | +8-12 |

That's about 3-4x the earlier "+10-15 h" integration line. The difference is the per-channel
weight layout, which the earlier plan didn't account for, and keeping the KV260 build alive
in the same file.

## Phase 2 recommendation (Item 6, revised in session 2, 2026-11-04)

**Status: a plan built from OOC synthesis numbers, xsim results and the KV260 board
profile. Nothing here is placed, routed or measured on a U55C.** Per the team's rules,
none of the tok/s figures below count as performance claims. They size the work.

**Revision:** the recommendation is now **16 lanes, everything in SLR0**. The original
32-lane / two-SLR plan is kept below as the stretch goal for after a routed baseline exists.

### Recommended target: 16 matvec lanes + 16 LM head ports, all in SLR0

| decision | recommendation |
|---|---|
| matvec lanes | **16**, one per HBM pseudo-channel (HBM[0..15]). Verified in xsim at PORTS=16 (session 2 Item 1) |
| ternary multiply | **LUT**: `MUL_STYLE="lut"` (now a real parameter, default `"dsp"` for the KV260). 2,085 -> 37 DSP at 16 lanes |
| activation buffers | **unchanged**: private BRAM per lane. URAM pairing (Item 2) isn't needed |
| LM head ports | **16**, sharing each channel's AXI master with its matvec lane, time-multiplexed as `bitnet_control` does today |
| LM head format | bf16 table (exact). The exact two-pass argmax stays Phase 3 |
| clock | 245 MHz until a routed baseline exists |
| placement | **everything in SLR0**, next to the HBM. No SLR crossings on any datapath |

**SLR0 budget check** (all OOC synthesis, U55C, module sums; budget 386,880 LUT / 600 BRAM /
2,664 DSP):

| block | source | LUT | BRAM | DSP |
|---|---|---|---|---|
| `matvec_parallel_dma` P=16, LUT dot | measured, Item 1 | 119,645 | 364 | 37 |
| `lm_head_parallel_dma` P=16 | **measured**, session 3 (OOC synth, REDUCE + closed-form offsets in `rtl/`; was 106,464 extrapolated). WNS +1.424 ns | 105,349 | 32 | 240 |
| `attention_group_dma` | measured, Item 3 | 21,838 | 22 | 8 |
| vector DMA + core | Item 7 full-design split | 13,700 | 4.5 | 4 |
| controllers + glue | Item 7 (decoder 2.4k, DDR test 1.4k, BW mon 0.6k, generation 0.5k, glue 0.2k/7.5) | ~5,100 | ~7.5 | ~17 |
| **total** | | **~265,630 (68.7%)** | **~430 (71.7%)** | **~306 (11.5%)** |

**Session 3 update:** with the LM head measured at 16 ports, **the ~69% LUT / ~72% BRAM
estimate holds** (68.7% / 71.7%). The head came in ~1,100 LUT under the linear
extrapolation, and BRAM and DSP matched exactly. Its timing problem (the PARTITION offset
chain, -2.85 ns) is fixed by the closed-form offsets. The 16-port head now has +1.42 ns
of synthesis slack, so the head is no longer what blocks a placed run.

**Session 4 update (post-route):** both engines were placed and routed alone in SLR0. With
their post-route LUT counts, the total is **~251,720 LUT (65.1%)**. BRAM stays at 71.7% and
DSP at 11.5%. See "First placed-and-routed runs".

**Checking the request's arithmetic (session 2):** confirmed. The request had LM head 16 ports at ~106,800 LUT.
The measured slope gives 106,464, so the total is ~266.7k rather than ~267k. 69% LUT and
72% BRAM both stand. Three corrections to the reasoning:
1. **"No 32-way broadcast tree" is true, but a 16-way one remains.** The shared quantizer
   still fans out to 16 lanes, and `quantized_activation_fanout.sv:22-27` still ANDs 16
   `out_ready`s. It's half the width, and all of it is in one SLR. It was the worst OOC path
   at 4 lanes, so it still needs watching in the placed run.
2. **"The only RTL change carried over from the sweep is `use_dsp="no"`" isn't quite
   right.** The sweep also relied on widening the matvec PORTS guard
   (`matvec_partition_controller.sv:63`). That's a one-line change, and xsim now covers it.
   Independent of the sweep, 16 ports still needs the LM head controller generalization
   (session 2 Item 2: the winner tree is wrong above 4 ports, ~10-16 h) and the
   `bitnet_control` `[4]` -> per-channel mux rewrite, plus the wrapper/package items below.
3. **The sum leaves out the HBM interconnect.** `v++` inserts per-port logic between each
   kernel `m_axi` and its HBM pseudo-channel: the HBM switch/RAMA path, plus a clock-domain
   crossing and a 128->256-bit width converter when the kernel isn't at the HBM AXI clock and
   width. It lands in SLR0 and isn't in any OOC number here. My estimate is **~1-2k LUT per
   port, ~16-32k for 16** (not measured). That puts LUT at ~73-77%. The platform's own
   SLR0 shell footprint should also be confirmed against `platforminfo` for
   `xilinx_u55c_gen3x16_xdma`, to check that 386,880 really is what's left.

**What 16-in-SLR0 avoids** relative to the 32-lane plan:
- no SLR0->SLR1 crossing for the head (~6.4k SLLs);
- no URAM activation rework (Item 2);
- half the fanout and controller dispatch width;
- roughly half the hardware: matvec + head go from ~475k LUT to ~226k.

**Risk, stated plainly:** ~69-77% LUT and ~72% BRAM in a *single* SLR is routing-tight,
especially with 16 HBM ports converging at the bottom edge and ~76-80% of the worst OOC
paths already being route delay. It may not close at 245 MHz without pblocks and pipelining
of the dispatch/fanout paths. There's no headroom left to grow attention or vector into.

### Fallback: 12 lanes

| block | source | LUT | BRAM | DSP |
|---|---|---|---|---|
| `matvec_parallel_dma` P=12, LUT dot | **measured** this session (OOC synth, U55C, `ports_guard_any` + `lutdot_attr`, FF 79,962, WNS +0.900 ns, worst path controller DISPATCH `partition_rows -> child_rows[3]`, 13 levels, same family as P=16/32) | 89,951 | 276 | 29 |
| `lm_head_parallel_dma` x12 | interpolated from measured P=4/P=16, closed-form offsets (session 3) | ~79,100 | 24 | 180 |
| attention + vector + controllers | as above | 40,638 | 34 | 29 |
| **total** | | **~209,690 (54.2%)** | **~334 (55.7%)** | **~238 (8.9%)** |

That's before the ~12-24k of HBM interconnect (-> ~57-60% LUT). That's about 15 points of LUT and BRAM headroom over 16 lanes, for ~4 tok/s less (below). 12 lanes use 12 of the 32 channels. The
non-power-of-2 split (a constant divide by 12) passed xsim at PORTS=12 (302 controller cases +
90 DMA commands, same harness as Item 1).

### Throughput at each option (same model as below)

| config | ctx 8 ms | ctx 8 tok/s | ctx 32 tok/s | SLR0 LUT / BRAM (OOC, excl. HBM interconnect) |
|---|---|---|---|---|
| 12 / 12 (fallback) | 46.7 | ~21 | ~17 | 54% / 56% |
| **16 / 16 (recommended)** | **39.4** | **~25** | **~19** | 69% / 72% |
| 16 / 16 + exact two-pass int8 head | 33.1 | ~30 | ~21 | + head screen table, small |
| 32 / 32 (stretch, two SLRs) | 28.4 | ~35 | ~24 | doesn't fit one SLR |

So 32 lanes buys ~25 -> ~35 tok/s at ctx 8 (~19 -> ~24 at ctx 32) for roughly twice the
matvec+head hardware, a second SLR and the URAM rework. That confirms the request's claim. The
model is `T = F + 88 ms x 4/N` (F = 17.4 ms at ctx 8, 30.8 ms at ctx 32), back-solved
from the table below. The fixed term F dominates sooner as N grows, which is why the curve
flattens.

### Stretch goal: 32 lanes across two SLRs (the original Item 6 analysis)

Keep this for after a routed 16-lane baseline exists. The analysis below is unchanged from
the overnight run.

#### 32-lane target

| decision | recommendation | why |
|---|---|---|
| matvec lanes | **32**, one per HBM pseudo-channel | 32 x 128-bit x 245 MHz = 125 GB/s of weight delivery, vs 15.7 today |
| ternary multiply | **LUT** (`use_dsp="no"`, Item 1) | Removes the DSP wall (2,085 -> 37 DSP at 16 lanes) for +1.4k LUT/lane and no synth timing loss |
| activation buffers | **private per *pair*, in URAM** (Item 2, option b) | Frees ~576 RAMB36 at 32 lanes for 288 of SLR0's 320 URAM. Keeps lanes independent, so no lockstep broadcast is needed. BRAM sharing doesn't work (TDP ports are 36 bits) |
| LM head ports | **32**, sharing each HBM channel's AXI master with the matvec lane (time-multiplexed, as `bitnet_control` already does with 4) | The head is 48% of today's token. Leaving it at 4 ports caps the whole design at ~13 tok/s |
| LM head format | keep the **bf16 table** for exactness. Phase 3: exact two-pass argmax (int8 screen + bf16 recompute of candidates, Item 5) | Halves LM-head bytes without breaking bit-exact verification |
| clock | stay at **245 MHz** first | U55C OOC slack is +0.88-1.2 ns everywhere (~300 MHz in synth), but routed 3-SLR designs lose a lot. Try a clock bump only after a routed baseline |

**Weight layout:** partition every matrix by **rows** across the 32 channels, the same way
`matvec_partition_controller` already splits rows across lanes. Lane *i* streams only from
channel *i*, sequentially, in 1 KiB bursts. That's 417.5 MB / 32 = **13.0 MB of ternary
weights per channel**. Partition the 128,256-row embedding table the same way: 4,008 rows
= **20.5 MB per channel**. That's ~34 MB used of 512 MB per channel, so the KV cache,
scratch and a second (e.g. int8) head table fit easily. `tools/pack_model.py` has to emit
per-channel images instead of one contiguous one.

#### 32-lane SLR floorplan (all 32 HBM channels attach at the bottom of SLR0)

| SLR | contents | est. resources (OOC synth, module sums) |
|---|---|---|
| **SLR0** | 32 matvec lanes (LUT dot, URAM pairs), shared quantizer + fanout, partition controller, 32 per-channel AXI masters + mux | ~262k LUT (68%), ~140 BRAM (23%), 288 URAM (90%), ~100 DSP (4%) |
| **SLR1** | 32 LM head lanes (~6.65k LUT, 2 BRAM, 15 DSP each), head controller + winner tree | ~213k LUT, ~64 BRAM, ~480 DSP |
| **SLR1/2** | `attention_group_dma` (21.8k LUT), `vector_dma`/`bf16_vector_core` (6k+), softmax, KV cache, layer/decoder/generation/embedding controllers, AXI-Lite control | ~40-60k LUT + controllers (Item 7 should size these) |

Why this split:
- **matvec + LM head do not fit SLR0 together.** That's ~475k LUT against 386,880. Of the
  two big streaming engines, the matvec goes in SLR0 because its lanes are BRAM/URAM-heavy,
  and URAM/BRAM columns sit next to the HBM.
- **The head lanes sit one SLR away.** Their 32 read channels cross SLR0->SLR1 at ~200
  wires each (128 data + AR/R control), **~6.4k SLLs**. *Confirm against the U55C's
  per-boundary SLL count and Vitis' auto-pipelining in a placed run.*
- The low-bandwidth engines (attention: KV reads, vector: 5-14 KB vectors) need only a few
  masters, so they can cross two SLRs cheaply.
- The **critical-path risks** for a placed run, all *needs placed run*:
  1. the matvec controller's per-lane dispatch arithmetic (already the worst OOC path at
     16-32 lanes; pipeline the DISPATCH state);
  2. the quantized-activation fanout's all-lanes `out_ready` AND
     (`quantized_activation_fanout.sv:22-27`), which needs a registered broadcast tree
     across SLR0;
  3. the LM head controller's `split_quotient -> pending` path.

### RTL changes needed (beyond the inventory's constants)

The 16-lane plan needs 1, 2, 3, 5 and 6 (at N=16). Only the 32-lane plan needs 4.

1. **Done, session 3:** `matvec_partition_controller.sv:63` guard widened to 1..32.
   `lm_head_partition_controller.sv` has the guard (2..32), remainder width and REDUCE
   scan and closed-form partition offsets (+1.42 ns synth slack at 16 ports).
2. `bitnet_control.sv`: replace the hard `[4]` `mv_axi_*`/`hc_axi_*` muxes with
   per-channel ownership muxes, N=32.
3. **Done, session 3:** `ternary_dot.sv` `parameter string MUL_STYLE="dsp"|"lut"`, threaded
   through `radix3_matvec`, `ternary_matvec`, `matvec_dma`, `matvec_parallel_dma` and
   `bitnet_control`. The default `"dsp"` reproduces `main`.
4. `radix3_matvec.sv`: pair-shared URAM activation memory with a 2-lane wrapper, and add
   read latency to the stage pipeline.
5. `bitnet_control_wrapper.v`: Vitis RTL-kernel ports (`ap_clk`, `ap_rst_n`,
   `s_axi_control`, 64-bit `m_axi_gmemN`) and `kernel.xml`.
6. Regenerate `bitnet_board_pkg` for HBM (`DDR_BASE/LIMIT` become an HBM window, scratch
   moves into one channel).

### Estimated throughput

Method: take the RC7 board profile at contexts 8 and 32
(`docs/results/rc7-exp2-board-2026-10-08/rc7-exp2-profile-clean.json`, approximate 1 ms
MMIO stage samples). Scale **projection** time by 4/N_matvec and **head** time by
4/N_head, assuming the same per-port efficiency (the board shows ~71% for projection and
~84% for the head). Hold **attention, "other" and unknown time fixed.** Those are
latency/compute-bound and get no help from more ports.

| config | ctx 8 ms/token | ctx 8 tok/s | ctx 32 tok/s |
|---|---|---|---|
| today (board, KV260) | 105.5 | 9.48 | 8.47 |
| RTL limits as-is: 26 matvec / 4 head | 73.6 | ~13.6 | ~11.5 |
| 12 matvec / 12 head (fallback) | 46.7 | ~21 | ~17 |
| **16 matvec / 16 head (recommended)** | **39.4** | **~25** | **~19** |
| 32 matvec / 32 head (stretch) | 28.4 | ~35 | ~24 |
| 32/32 + exact two-pass int8 head (Phase 3) | 25.3 | ~40 | ~26 |
| raw stream ceiling, 32 x 128 b x 245 MHz, zero non-weight time | 8.6 | ~116 | ~116 |

**Bandwidth reached** at 16/16: ~49 GB/s while streaming (1.076 GB in ~22 ms), raw
ceiling 16 x 3.92 = 62.7 GB/s. At the 32-lane point: weight streaming runs at ~98 GB/s while
active (1.076 GB in ~11 ms). Averaged over the whole token it's ~38 GB/s. The kernel's raw
ceiling of 125 GB/s is **~27% of the U55C's 460 GB/s HBM peak**, because each 128-bit lane
at 245 MHz (3.92 GB/s) uses ~27% of its 14.4 GB/s pseudo-channel. The HBM is not the limit.

**The real conclusion: after the port scaling, the token is ~60% attention + "other"
(~17 ms at ctx 8, ~31 ms at ctx 32), and those don't scale with ports.** Past ~35 tok/s,
the next levers aren't memory:
- faster or parallel attention, which grows with context (21 ms at ctx 32);
- the vector/norm/residual stages ("other", 7-9 ms);
- the clock;
- only then, wider (256-bit) lanes to use more of each pseudo-channel.

The ~17 ms fixed term is the least certain number here. It comes from KV260 MMIO occupancy
sampling at 1 ms granularity, and it includes stage edges and host-command overhead that a
U55C/XRT flow will change, in either direction.

Assumptions:
- per-port efficiency carries over from the KV260 DDR4 to HBM. HBM with long sequential
  per-channel streams is likely *better*, but it's unmeasured;
- no new stalls from 32-way fanout;
- the matvec per-command fixed overhead (activation broadcast of 320-864 beats, ~1.3-3.5
  µs) stays small next to the per-lane compute. It's ~20% for the small k/v projections at
  32 lanes, which is included only roughly;
- the SLR crossing adds latency, not throughput loss.

## Kria-specific inventory (Item 4, 2026-11-04)

The full per-file table (all 298 files in `rtl/ boards/ ps/ scripts/ tools/`) is
**`docs/u55c_port_inventory.md`**. The summary and every file that needs work are below.

*Assumption:* the request said "a table in CLAUDE.md". A 298-row table would add ~30 KB to
every session's context, so CLAUDE.md carries the summary and non-portable rows, and the
complete table lives in `docs/`. Nothing is omitted, just split.

| class | files | meaning |
|---|---|---|
| PORTABLE | 180 | works on the U55C unchanged |
| CONSTANTS | 63 | works, but holds KV260 values that need replacing |
| REWRITE | 51 | PS/board/Linux specific, must be replaced for Vitis/XRT |
| DELETE | 4 | no U55C equivalent |

What it adds up to:
- **RTL needs no rewrites below the wrapper.** `rtl/` has 66 files: 50 PORTABLE, 15 CONSTANTS,
  and 1 REWRITE (the wrapper). All 15 CONSTANTS files pull `DDR_*`/`SCRATCH_*`/`PL_CLOCK_HZ` from `bitnet_board_pkg`, so regenerating that one
  package (via `tools/gen_board_spec.py` with a U55C memory spec) fixes them all. The
  structural limits are separate: the matvec `[4]` mux in `bitnet_control.sv`, the PORTS
  guards at `matvec_partition_controller.sv:63` and `lm_head_partition_controller.sv:60`,
  and `bitnet_control_wrapper.v`'s non-Vitis port names.
- **All of `ps/` is REWRITE** (except `model_config.h`): UIO + reserved-memory `mmap`
  becomes XRT.
- **The build flow is REWRITE:** the `create_control_project.tcl` / `build_control.tcl`
  block design flow becomes `package_xo` + `v++ --link`. The 23 OOC probe/synth/route scripts
  only need the part string changed.
- **`tools/`**: the xsim sims and reference models carry over. The `board_*` / SSH / UIO
  runners need an XRT backend.

**`rtl/`**: 50 PORTABLE. Everything else:

| file | class | reason |
|---|---|---|
| `attention_dma.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 71,72,73,74. Wrong values reject every HBM address |
| `attention_group_dma.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 185,186,187,188. Wrong values reject every HBM address |
| `bitnet_board_pkg.sv` | CONSTANTS | Generated KV260 address map and 245 MHz clock, lines 3,4,5,6,7. Regenerate for the U55C via `tools/gen_board_spec.py` |
| `bitnet_control.sv` | CONSTANTS | Reads back `PL_CLOCK_HZ` at line 1262. The `mv_axi_*[4]` port mux (236-389, 618-714) caps matvec at 4 masters, so it needs rewriting for >4 HBM ports |
| `bitnet_control_wrapper.v` | REWRITE | The Vitis kernel boundary, but its ports are `clk`/`resetn`/`s_axi_*`/40-bit `m_axi_*`. XRT RTL kernels need `ap_clk`, `ap_rst_n`, `s_axi_control` and 64-bit `m_axi_<bundle>`, plus `kernel.xml`. It's a thin rename/pad layer |
| `ddr_test_engine.sv` | CONSTANTS | DDR self-test engine, range-checked against the KV260 window at lines 69,70. A candidate for DELETE in the kernel |
| `decoder_controller.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 51,52,53,81,88. Wrong values reject every HBM address |
| `embedding_controller.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 32,33,52. Wrong values reject every HBM address |
| `kv_cache_controller.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 38,58. Wrong values reject every HBM address |
| `layer_controller.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 79,80,81,183. Wrong values reject every HBM address |
| `lm_head_dma.sv` | CONSTANTS | Scratch window checks and `DDR_BASE+EMBEDDING_OFFSET` table address at lines 76,77,78,79,184. The 5120 B row stride is hard-coded bf16 (see Item 5) |
| `lm_head_partition_controller.sv` | CONSTANTS | KV260 scratch window checks (the `descriptor_ok` wire). Session 3: guard 2..32, a REDUCE scan in place of the 4-input winner tree, and closed-form partition offsets. Meets 245 MHz in OOC synth at 16 ports |
| `matvec_dma.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 384,385,386,391,392. Wrong values reject every HBM address |
| `matvec_partition_controller.sv` | CONSTANTS | KV260 DDR window checks at lines 68,69,70,74. Session 3: the line 63 guard now allows PORTS 1..32 |
| `multihead_attention_controller.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 40,63,65. Wrong values reject every HBM address |
| `vector_dma.sv` | CONSTANTS | Range-checks or derives addresses from the KV260 `DDR_*`/`SCRATCH_*` window, lines 85,86,202,203. Wrong values reject every HBM address |

**`boards/`**: 0 PORTABLE. Everything else:

| file | class | reason |
|---|---|---|
| `kv260/board_config.tcl` | DELETE | KV260 board/PS config (245 MHz, DDR base 0x8_0000_0000). The Vitis platform `xilinx_u55c_gen3x16_xdma` replaces it |
| `kv260/memory.json` | DELETE | KV260 reserved-DDR map that feeds `gen_board_spec.py`. A new `boards/u55c/memory.json` (HBM layout) replaces it |
| `kv260/pl_clock.xdc` | DELETE | PL clock constraint. Vitis sets the kernel clock via `v++ --kernel_frequency` |

**`ps/`**: 1 PORTABLE (`model_config.h`). Everything else:

| file | class | reason |
|---|---|---|
| `Makefile` | REWRITE | Builds the aarch64 UIO binaries. Replace with an XRT host build (x86, `-lxrt_coreutil`) |
| `attention_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `board_config.h` | REWRITE | KV260 scratch base/size and PL clock (lines 5,6,7,8,9). On U55C these come from XRT buffer objects |
| `control_smoke.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `ddr_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `decoder_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `generation_backpressure.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `generation_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `head_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `layer_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `layer_probe.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `layer_sequence_probe.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `matvec_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `model_load.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `model_memory.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `model_memory.h` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `port_bandwidth_bench.c` | REWRITE | HP0/HP1 per-port bandwidth bench, Zynq-specific. Rewrite as a per-HBM-channel bench |
| `reserved_memory.c` | REWRITE | `mmap` of the reserved DDR window at `DDR_BASE`. Replaced by `xrt::bo` HBM allocations |
| `reserved_memory.h` | REWRITE | Reserved-memory API header |
| `token_transport.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |
| `uio_control.c` | REWRITE | Opens `/sys/class/uio` and `mmap`s the AXI-Lite window. XRT `xrt::ip`/`xrt::kernel` replaces it |
| `uio_control.h` | REWRITE | UIO API header |
| `vector_bench.c` | REWRITE | PS-side C on Linux UIO + reserved-memory `mmap`. Becomes XRT host code (`xrt::kernel`, `xrt::bo`) |

**`scripts/`**: 7 PORTABLE (`README.md`, `probe_part.tcl`, `run_order_add_probe.sh`, `run_round_prepare_probe.sh`, `sv_wrapper.py`, `synth_limits.tcl`, `test_sv_wrapper.py`). Everything else:

| file | class | reason |
|---|---|---|
| `board_probe.sh` | DELETE | Runs on the Kria: `xmutil`, `/dev/`, `/sys/class`, device tree. `xbutil examine` replaces it |
| `build_control.tcl` | REWRITE | Runs the KV260 BD implementation flow and reads `board_config`. Replaced by `v++ -l` |
| `check_module_timing.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 13,19. Swap the part |
| `create_control_project.tcl` | REWRITE | Builds the Zynq block design (PS, SmartConnects, `S_AXI_HP*`, clk_wiz). Replaced by `package_xo` + `v++ --link` with HBM `--connectivity.sp`. Also Unix-only (`exec env -u`) |
| `export_control_candidate.tcl` | REWRITE | Exports a KV260 bitstream/firmware candidate. Becomes `.xclbin` packaging |
| `open_control_project.sh` | REWRITE | Opens the KV260 BD project |
| `order_add_probe.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 12,15. Swap the part |
| `probe_control.sh` | CONSTANTS | OOC synthesis of all of control. Includes `bitnet_board_pkg` (line 10), so it works once the pkg is regenerated |
| `probe_head_300.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 11,50,166. Swap the part (also reads `bitnet_board_pkg`) |
| `probe_softmax_exp4.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 15,36,91. Swap the part |
| `probe_synth.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 8. Swap the part |
| `report_head_300_checkpoint.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 125. Swap the part |
| `resume_control.tcl` | REWRITE | Resumes KV260 BD implementation runs |
| `round_prepare_probe.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 12,15. Swap the part |
| `route_fma_frequency.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 8,15. Swap the part |
| `route_head_sign.tcl` | CONSTANTS | Routes a saved KV260 checkpoint. The part is inherited from the `.dcp`, so it needs re-running from a U55C synth checkpoint |
| `route_head_signed_columns.tcl` | CONSTANTS | Routes a saved KV260 checkpoint. The part is inherited from the `.dcp`, so it needs re-running from a U55C synth checkpoint |
| `route_projection_checkpoint.tcl` | CONSTANTS | Routes a saved KV260 checkpoint. The part is inherited from the `.dcp`, so it needs re-running from a U55C synth checkpoint |
| `synth_dot.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 7,10. Swap the part |
| `synth_generation.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 5. Swap the part |
| `synth_grouped_attention.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 11. Swap the part |
| `synth_grouped_qk.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 11. Swap the part |
| `synth_grouped_v.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 11. Swap the part |
| `synth_head_signed_columns.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 6. Swap the part |
| `synth_matvec_parallel.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 14,22. Swap the part (also reads `bitnet_board_pkg`) |
| `synth_parallel_head.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 8. Swap the part (also reads `bitnet_board_pkg`) |
| `synth_radix3.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 7,10. Swap the part |
| `synth_radix3_matvec.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 6,10. Swap the part |
| `synth_shared.tcl` | CONSTANTS | OOC/route timing script with `xck26` hard-coded at line 7,10. Swap the part |

**`tools/`**: 122 PORTABLE (mostly `sim_*` xsim drivers, reference models, fixtures, audits). Non-portable, grouped:

| files | class | reason |
|---|---|---|
| `probe_add_align.tcl`, `probe_address_bf16.tcl`, `probe_ddr_pattern.tcl`, `probe_divide_stages.tcl`, `probe_fp32_fma_stage.tcl`, `probe_fp32_pack_round.tcl`, `probe_generation_append.tcl`, `probe_group_dma_check.tcl`, `probe_head_partition_validate.tcl`, `probe_layer_validate.tcl`, `probe_lm_head_final_read.tcl`, `probe_lm_head_validate.tcl`, `probe_matvec_check.tcl`, `probe_matvec_result.tcl`, `probe_qk_query.tcl`, `probe_quant_operand.tcl`, `probe_radix3_reset.tcl`, `probe_rope_round_stage.tcl`, `probe_round_groups.tcl`, `probe_softmax_stage.tcl` | CONSTANTS | Module timing probe with `xck26` hard-coded (lines in the full inventory). Swap the part |
| `sim_lm_head_dma.py`, `sim_lm_head_parallel_dma.py` | CONSTANTS | xsim testbench driver. Hard-codes the KV260 `0x800000000` base (lines in the full inventory) |
| `gen_board_spec.py` | CONSTANTS | Generates `bitnet_board_pkg.sv` from `boards/kv260/memory.json`. KV260 hard-coded at lines 14,15,19,25,30,31,36,37,41. Point it at a U55C spec |
| `port_bandwidth_report.py` | CONSTANTS | Analysis keyed to the HP0-HP3 port names  hp0(17)). Rename to HBM channels |
| `run_head4_ownership.py` | CONSTANTS | Analysis keyed to the HP0-HP3 port names ). Rename to HBM channels |
| `board_attention.py`, `board_decoder.py`, `board_head.py`, `board_layer.py`, `board_matvec.py`, `board_model.py`, `board_vector.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR . Port to XRT host calls |
| `control_build.py`, `prepare_release_assets.py`, `release_bundle.py` | REWRITE | KV260 release/bitstream bookkeeping ). Becomes `.xclbin`-based |
| `board_generation.py`, `full_context_acceptance.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR ). Port to XRT host calls |
| `board_deploy.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  xmutil(6) pl_clock_hz(2) /sys/class(2)). Port to XRT host calls |
| `board_memory.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  kv260(3) devicetree(1) device(1)). Port to XRT host calls |
| `board_model_cache.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  kria(1)). Port to XRT host calls |
| `context_hidden_capture.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  board_config(2) scratch_base(1) ddr_base(1)). Port to XRT host calls |
| `control_clock.py` | REWRITE | KV260 release/bitstream bookkeeping . Becomes `.xclbin`-based |
| `generation_profile.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  /sys/class(1)). Port to XRT host calls |
| `kria_control.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  kria(3) ssh(2) reserved_memory(2)). Port to XRT host calls |
| `package_control.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  uio(2) dtbo(2) xmutil(1)). Port to XRT host calls |
| `sim_decoder_bench.py` | REWRITE | Simulates the PS UIO bench flow |
| `stage_sampling.py` | REWRITE | Talks to the Kria over SSH/UIO/`mmap` or the reserved DDR  mmap(5) /sys/class(1)). Port to XRT host calls |


## Next

Phase 1: run `probe_part.tcl` on every significant module against both parts and build the
resource/timing table. Done: `ternary_matvec`, `radix3_matvec`, `matvec_parallel_dma`.
Phase 1 is **complete**, including `bitnet_control` (Item 7). The overnight run of
2026-11-04 (Items 1-7) is recorded in the sections above.

Session 2 (2026-11-04) settled the matvec question: 16 lanes work in xsim. It also scoped
the LM head, and moved the target to 16 lanes in SLR0.

Session 3 (2026-11-04), all on `u55c-port`:
- the matvec PORTS guard (1..32) and `ternary_dot` `MUL_STYLE` are real RTL changes.
  `"dsp"` reproduces `main` exactly;
- the LM head controller has a REDUCE scan, a `$clog2(PORTS)` remainder and a 2..32
  guard;
- the extended multiport TB passes at 2/3/4/8/16, and mutants show it catches each
  targeted bug;
- the LM head was measured at 4/8/16 ports. Area is linear, and the SLR0 budget holds at
  68.7% LUT / 71.7% BRAM. The PARTITION offset chain (-2.85 ns at 16) is replaced by
  closed-form offsets, and **the 16-port head now meets 245 MHz in synthesis (+1.42 ns)**.
  The next chain in line is the beat-counter sum (`launched -> read_beats`), which is fine
  at 16.

Session 4 (2026-11-04):
- `probe_part.tcl` has an opt-in place-and-route mode (`PROBE_IMPL=1`);
- the matvec P=16 (`"lut"`) and the LM head P=16 each **close post-route in SLR0 at
  245 MHz, separately**: +0.015 and +0.118 ns, 0 failing endpoints. In both, the worst
  path is the beat-counter sum. The quantizer fanout isn't failing (+0.72 ns on the AND);
- `bitnet_control.sv` is scoped (section above): ~43-64 h to a linkable 16-channel kernel.
  The main new item is a per-channel weight layout.

The remaining work, ordered by what blocks what:

**Can start now, needs nothing else:**
1. **Register the beat-counter sums** in `matvec_partition_controller` and
   `lm_head_partition_controller` (`read_beats`/`write_beats`/`compute_stalls`/`read_wait`).
   They're statistics only, worst post-route in both engines. Re-run the TBs, then re-place
   both. Then pipeline DISPATCH (matvec) and PARTITION (head) if the margin is still under
   ~0.2 ns. ~3-5 h.
2. **Joint placed run: matvec P=16 + head P=16 in one SLR0 pblock.** That needs a thin
   OOC top that instantiates both, which is the closest module-level stand-in for the kernel.
   Do it after 1, because the separate runs leave 15-118 ps of margin.
3. An N-port copy of `lm_head_parallel_dma_tb.sv` (hard-wired to 2 memories), built the
   same way as the matvec `gen_tb.py`. Right now nothing tests the head end to end above
   2 ports. ~1-2 h.
4. The `bitnet_control.sv` rewrite and per-channel weight addressing (see the scoping
   section). ~43-64 h, and the long pole on the RTL side.

**Can run in parallel with 1-4 (independent of the RTL):**
- the exact two-pass argmax study (Item 5). It needs the checkpoint and `torch`, and this
  machine has neither;
- the `fp32_fma.sv:202` xsim check;
- the full-checkpoint matvec fixtures at PORTS=16 (they also need the checkpoint);
- confirm the SLR0 user budget against the U55C platform (`platforminfo` on
  `xilinx_u55c_gen3x16_xdma`), and measure the per-port HBM interconnect cost. That
  decides whether the 69% LUT estimate is really ~75%.

**Placed runs of the 16-port LM head and 16-lane matvec** (module level): done, session 4.

**Prerequisites for a placed run of the whole 16-lane kernel** (the real Phase 2
milestone), all of them:
- a. the LM head controller is done (REDUCE, remainder width, closed-form offsets);
- b. the `bitnet_control.sv` `[4]` mux -> 16 per-channel ownership muxes (matvec, head, vec,
  attn, DDR test). `MUL_STYLE` and the matvec guard are already in `rtl/` (session 3), and
  `bitnet_control` already exposes `MUL_STYLE`. `bitnet_control.sv:196` still `$fatal`s
  unless `MVM_PORTS` is 2 or 4;
- c. regenerate `bitnet_board_pkg` from a U55C/HBM `memory.json`. Otherwise every engine's
  range check rejects HBM addresses (inventory, Item 4);
- d. the Vitis RTL-kernel wrapper + `kernel.xml` + `package_xo`, and a
  `--connectivity.sp` mapping lane *i* -> `HBM[i]`;
- e. **a Linux machine with Vitis 2025.2 and the U55C platform installed.** As far as I
  know the Alveo `v++ --link` flow isn't supported on Windows (this repo's board flow is
  already Linux-only). This could be the long pole, so check it early.
- a, b and c can proceed in parallel. d depends on b's port list. e is independent.

**Not needed for a placed run, but needed before the board:**
- per-channel weight images from `tools/pack_model.py` (row-partitioned, ~26 MB of ternary
  plus ~41 MB of embedding per channel at 16 lanes);
- XRT host code replacing `ps/` (inventory: 22 REWRITE files);
- the board `tools/board_*` runners on XRT.

**Deferred until a routed 16-lane baseline exists:** the 32-lane stretch goal (URAM
activation pairs, the second SLR for the head, SLL budget), a clock increase, and the
Phase 3 two-pass head.

## Conventions

- Do not modify files the board flow depends on without saying so. The team's `main` is a
  working, board-validated release and their process is to branch experiments from it.
- Never force-push `main`.
- Performance claims here require exact output plus board timing, per the team's
  `progress.md`. Do not report a speedup from synthesis numbers alone.
