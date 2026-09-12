# FPGA Transformer Handoff

**Updated:** 2026-09-11
**Repo:** `/home/kyle/fpga_transformer` · **Branch:** `main`
**Goal:** [`GOAL.md`](GOAL.md) — BitNet 2B-4T chatbot on KV260
**Status log:** [`docs/status.md`](docs/status.md)

## Product end state

The target is a fully working chatbot on the physical KV260. The complete
transformer inference path must run in FPGA programmable logic; the PS provides
tokenization, chat I/O, token transport, and detokenization only. The PS must
not execute the transformer or substitute for missing FPGA functionality.

## One-sentence status

Board control, reserved DDR, resident model load, and BF16 ternary projections have physical evidence. The new vector/RMSNorm design closes timing at 100 MHz, is deployed with capabilities `0xff`, and passes all 70 scratch vector fixtures. Twelve malformed vector descriptors, all 24 DDR checks, and a fresh model load/readback also pass. All 20 resident normalization fixtures also pass. All 128 scratch and 112 resident matvec regressions also pass. Final model integrity verification also passes. Proceed with RoPE/attention and one-layer integration. Attention, FFN sequencing, KV cache, logits, tokenizer, and the chatbot loop remain missing. Follow [`NEW_GOAL.md`](NEW_GOAL.md).

## Definition of done

Done means: a prompt on the PS is tokenized, prefills and decodes in PL with the resident BitNet checkpoint and KV cache in reserved DDR, returns token IDs that match the CPU reference for fixed prompts, detokenizes to text in a usable chatbot, and reports measured prefill/decode tokens/s. Reproducible build/deploy from a clean checkout is required.

## What works on hardware today

| Capability | Evidence |
| --- | --- |
| PS/PL MMIO, IRQ, 100 MHz fabric | Control smoke + interrupt tests |
| Reserved no-map DDR `[0x800000000, 0x880000000)` | Boot reservation + DDR bench |
| Full model image in DDR (1.18 GiB, 542 tensors) | `load-model` / `verify-model` |
| BF16→quantize→ternary matvec→BF16 scale in PL | 112 resident fixtures, 364,544 outputs |
| HP bandwidth | ~1.51 GB/s read, ~1.35 GB/s write |

Pinned checkpoint SHA256: `8143ae115ed6babe5e5ada8fb8c5b769d8f417802b2db042ad98b4f7ed73975b`
Packed image SHA256: `3fd994987d8f655792a2092b3dcddd760e6050b075690ec20c74bbb422bb1a67`
Geometry: 30 layers, hidden 2560, FFN 6912, 20Q/5KV heads, head 128, vocab 128256, context 4096, ε=`1e-5`, RoPE θ=`500000`.

Current deployed vector design: WNS +0.137 ns, WHS +0.010 ns at 100 MHz; 19,595 LUTs, 11,279 FFs, 38 BRAM tiles, 8 DSPs. Packaging validates the completed build's source and artifact hashes. The former −2.717 ns timing failure is resolved.

## Vector integration

`rtl/vector_dma.sv` connects the BF16 vector core to HP2 and the control registers at `0x300`. The PS benchmark verifies checkpoint arithmetic, in-place writes, canaries, counters, interrupts, and non-finite arithmetic flags. All 70 scratch fixtures pass on Kria. All 20 resident norm-weight fixtures also pass with full model comparison. Matvec regressions also pass; final model-integrity verification also passes.

## Next action

Both RoPE building blocks now pass standalone simulation and synthesis:
`bf16_rope_pair` (28,000 pairs) and `rope_coefficients` (all 4,096 positions ×
64 dimensions, 524,288 BF16 coefficient values). Their combined `rope_head_engine`
also passes 21 stream commands and reset/cache tests, with positive standalone
synthesis slack. DMA/control integration now passes simulation, and the full
RoPE-enabled Vivado build is running (`build/rope-control-build.console.log`).
Require routed timing before packaging/deployment, then run the 82 generated
vector fixtures, including RoPE. Causal attention and softmax remain next.
RoPE is not in the deployed vector firmware.

The vector deployment regressions and final model-integrity check pass, with
physical receipts under `docs/results`. Continue toward one complete transformer
layer in PL using [`NEW_GOAL.md`](NEW_GOAL.md). A new package will require a fresh
full build after RoPE integration; the current deployed firmware remains the
verified vector baseline.

## Repository map

| Path | Role |
| --- | --- |
| `rtl/` | Synthesizable accelerator (only RTL tree; legacy `.xpr` removed) |
| `ps/` | Linux UIO programs (`control_smoke`, `ddr_bench`, `matvec_bench`, `model_load`, `vector_bench`) |
| `tools/` | Pack/verify/sim/deploy/orchestration |
| `scripts/` | Vivado Tcl, GUI opener, OOC probe, SV wrapper |
| `boards/kv260/` | Board + memory reservation specs |
| `model/` | Pinned provenance + generated layout |
| `docs/` | Contracts, bring-up notes, result JSON |
| `tests/` | Host unit tests + SV testbenches |
| `build/`, `.cache/` | Generated / downloaded (gitignored) |

Vivado project for the live design: `build/control/project/bitnet_control.xpr` (regenerate with `scripts/create_control_project.tcl` or `open_control_project.sh --recreate`). Top is `system_wrapper`; PL logic is `bitnet_control` under the block design.

## Host and board quickstart

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
```

Vivado: `/tools/Xilinx/2025.2/Vivado/bin`. Board: `ubuntu@kria.local` over direct Ethernet (`10.42.0.1/24`). SSH details and the authorized development password are in [`.agents/skills/ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md).

```bash
python3 -m tools.gen_model_spec --check
python3 -m tools.gen_board_spec --check
make -C ps
# After a successful bitstream:
python3 -m tools.package_control
python3 -m tools.kria_control push
python3 -m tools.kria_control deploy
python3 -m tools.kria_control test
python3 -m tools.kria_control ddr-test
python3 -m tools.kria_control push-model
python3 -m tools.kria_control load-model
python3 -m tools.kria_control resident-test
python3 -m tools.kria_control verify-model
```

OOC RTL check (no BD): `scripts/probe_control.sh 4`
GUI synth: `scripts/open_control_project.sh`
Full batch bitstream: Vivado batch on `scripts/build_control.tcl`

For direct Ethernet SSH, use `ssh -o ConnectTimeout=8 ubuntu@kria.local` and enter the authorized development password `uiuc1234` interactively. `ConnectionTimeout` is not a valid SSH option. For repeated commands, open a master with `ssh -M -S "$PWD/.cache/kria-ssh.sock" -o ControlPersist=3600 -o ConnectTimeout=8 ubuntu@kria.local hostname`, then use `ssh -S "$PWD/.cache/kria-ssh.sock" ...`; use `ssh -tt` for sudo. Full troubleshooting is in [`.agents/skills/ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md).

## Contracts worth remembering

- Projection: absmax quantize → BF16 dequant → ternary matvec → BF16 weight scale. Late int8 shortcuts are wrong.
- HPM0 128-bit → 32-bit regs; HP0 DDR test; HP1 matvec; HP2 vector (new).
- Matrix regs `0x200`…; vector regs `0x300`…; IRQ bit for vector done when enabled.
- Model header `<8sIIQQQ>` magic `BITNET1\0`, ABI 1; page-aligned tensor offsets in reserved DDR.

## Handoff checklist

- [ ] `git status` understood; no surprise leftovers from the deleted prototype project
- [ ] Vivado + venv paths work on this host
- [ ] `kria.local` reachable before changing boot/reservation
- [ ] Next concrete task is **§0 bitstream + board_vector**, not more probe R&D
- [ ] After each milestone: host tests → control → DDR → matvec/vector → resident → model verify; update `docs/status.md` + result JSON
- [ ] Do not claim done until prompt→text runs on hardware against the reference

Physical scratch vector evidence: [`vector-scratch-2026-09-11.json`](docs/results/vector-scratch-2026-09-11.json), including build hashes, timing, and all 70 fixture measurements.
