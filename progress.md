# FPGA Transformer Handoff

**Updated:** 2026-09-12
**Repo:** `/home/kyle/fpga_transformer` · **Branch:** `main`
**Goal:** [`GOAL.md`](GOAL.md) — BitNet 2B-4T chatbot on KV260
**Status log:** [`docs/status.md`](docs/status.md)

## Product end state

The target is a fully working chatbot on the physical KV260. The complete
transformer inference path must run in FPGA programmable logic; the PS provides
tokenization, chat I/O, token transport, and detokenization only. The PS must
not execute the transformer or substitute for missing FPGA functionality.

## Current status

The last verified attention deployment has capability mask `0x3ff`. After the
latest board reboot, only the four stock `axi-pmon` UIO devices are active;
activate firmware and reload the resident model before testing. That verified
attention design passes
100 MHz routed timing (+0.308 ns setup, +0.011 ns hold), 207 attention fixtures
(including 100 full-row and 100 prefix checkpoint heads), 14 rejected attention
descriptors, control/IRQ/67 dot packets, and all 24 DDR tests. The same deployment
passes 82 scratch vector/RoPE, 20 resident normalization, 128 scratch matvec and
112 resident matvec fixtures, plus full model verification and a final readback
after the expanded prefix suite. A complete PL layer now matches the five-token
trace in simulation, but is not deployed. Full-model inference, logits,
tokenizer and chatbot integration remain unfinished.
Follow [`NEW_GOAL.md`](NEW_GOAL.md). Current physical evidence:
[attention deployment](docs/results/attention-deployment-2026-09-11.json).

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

Current deployed attention design: WNS +0.308 ns, WHS +0.011 ns at 100 MHz;
39,168 LUTs, 24,275 FFs, 45 BRAM tiles and 45 DSPs. Packaging validates the
completed build's source and artifact hashes. See [build notes](docs/attention-build.md).

## Vector integration

`rtl/vector_dma.sv` connects the BF16 vector core and RoPE engine to HP2 and the control registers at `0x300`. The PS benchmark verifies checkpoint arithmetic, in-place writes, canaries, counters, interrupts, and non-finite arithmetic flags. All 82 scratch fixtures and 18 rejected descriptors pass on Kria. All 20 resident norm-weight fixtures also pass with full model comparison. Matvec regressions also pass.

## Next action

The complete layer controller now sequences all 18 stages using resident
weights/scales and the real vector, matvec and attention engines. Control
simulation passes 4,621 commands. Real-DMA simulation passes 20 commands and
126 intermediate comparisons / 434,560 exact BF16 elements, including the
five-token layer-0 trace and failure recovery. Standalone controller synthesis
estimates +6.178 ns at 100 MHz, 1,611 LUTs, 1,590 registers and three DSPs.
This includes cache/multi-head control, but excludes the arithmetic engines.
All 26 host tests pass. [Layer contract](docs/layer-controller.md).

The public layer ABI is now integrated at `0x500` with exclusive engine
ownership, protected ACKs and IRQ bit 6. Its real-DMA simulation passes the
complete 20-command numerical/fault suite plus AXI-Lite arbitration checks.
The PS layer benchmark and five fixtures are prepared, transferred to Kria,
and compiled on host and board. [Public layer ABI](docs/layer-control.md).

Next finish the resumed routed build (`build/layer-vivado-resume.log`), then package,
deploy and run physical layer/component/model checks. Standalone integrated
synthesis estimates WNS -0.337 ns in the vector core; routed timing is still
unknown. Preserve the live build and inspect its process before any restart.
The laptop rebooted during placement. `scripts/resume_control.tcl` verified
the saved inputs and reopened the optimized checkpoint, preserving completed
synthesis. The original interrupted log is `build/layer-vivado-build.log`.
Kria also rebooted (boot ID `fbe16a3c-05d1-484e-bddb-3183a73c37be`), so reload
and verify the resident model before running the prepared layer fixtures.
The complete layer is not deployed; the attention bitstream remains the
physical baseline. Supporting contracts:
[cache](docs/kv-cache.md), [multi-head attention](docs/multihead-attention.md),
and [resident scales](docs/resident-scale.md).
The complete attention-head stream passes
213 commands / 9,046 probabilities; DMA passes 245 commands. All 100 prefix
cases also pass on Kria, so a cache containing only processed tokens reproduces
the required short trace. The ABI and test commands are in
[attention DMA](docs/attention-dma.md).

The full-context head takes 19.13 ms. Long-context performance needs more
parallel arithmetic and grouped-query reuse after the first complete layer.
Five separate long-context CPU differences remain documented in
[weighted V](docs/weighted-v.md); do not treat the short-trace pass as universal
CPU equivalence. Follow [NEW_GOAL.md](NEW_GOAL.md) through a complete layer,
full-model inference, tokenizer/chat UI and measured optimization.

## Repository map

| Path | Role |
| --- | --- |
| `rtl/` | Synthesizable accelerator (only RTL tree; legacy `.xpr` removed) |
| `ps/` | Linux UIO programs (`control_smoke`, `ddr_bench`, `matvec_bench`, `model_load`, `vector_bench`, `attention_bench`) |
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
# Complete-layer checks (DMA needs the packed image and captured layer-0 trace):
.venv/bin/python -m tools.sim_layer
.venv/bin/python -m tools.sim_layer --dma
.venv/bin/python -m tools.sim_layer --control
.venv/bin/python -m tools.layer_board_fixtures
# After a successful bitstream:
python3 -m tools.package_control
python3 -m tools.kria_control push
python3 -m tools.kria_control deploy
python3 -m tools.kria_control test
python3 -m tools.kria_control ddr-test
python3 -m tools.kria_control push-model
python3 -m tools.kria_control load-model
python3 -m tools.kria_control push-layer
python3 -m tools.kria_control layer-test
python3 -m tools.kria_control resident-test
python3 -m tools.kria_control verify-model
```

OOC RTL check (no BD): `scripts/probe_control.sh 4`
GUI synth: `scripts/open_control_project.sh`
Full batch bitstream: Vivado batch on `scripts/build_control.tcl`

After a confirmed stopped implementation with an intact optimized checkpoint,
use Vivado batch on `scripts/resume_control.tcl`. It refuses a still-existing
recorded worker PID or changed source inputs, resumes at placement, and applies
the normal 100 MHz timing and build-receipt gates. It is not a timeout retry.

For direct Ethernet SSH, use `ssh -o ConnectTimeout=8 ubuntu@kria.local` and enter the authorized development password `uiuc1234` interactively. `ConnectionTimeout` is not a valid SSH option. For repeated commands, open a master with `ssh -M -S "$PWD/.cache/kria-ssh.sock" -o ControlPersist=3600 -o ConnectTimeout=8 ubuntu@kria.local hostname`, then use `ssh -S "$PWD/.cache/kria-ssh.sock" ...`; use `ssh -tt` for sudo. Full troubleshooting is in [`.agents/skills/ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md).

## Contracts worth remembering

- Projection: absmax quantize → BF16 dequant → ternary matvec → BF16 weight scale. Late int8 shortcuts are wrong.
- HPM0 128-bit → 32-bit regs; HP0 DDR test; HP1 matvec; HP2 vector; HP3 attention.
- Matrix regs `0x200`…; vector regs `0x300`…; attention regs `0x400`… (IRQ bit 5).
- Model header `<8sIIQQQ>` magic `BITNET1\0`, ABI 1; page-aligned tensor offsets in reserved DDR.

## Handoff checklist

- [ ] `git status` understood; no surprise leftovers from the deleted prototype project
- [ ] Vivado + venv paths work on this host
- [ ] `kria.local` reachable before changing boot/reservation
- [x] Implement and simulate PL cache management and complete-layer sequencing
- [x] Integrate public layer control/engine arbitration and verify in simulation
- [ ] Finish routed timing and verify the complete layer on Kria
- [ ] After each milestone: host tests → control → DDR → matvec/vector → resident → model verify; update `docs/status.md` + result JSON
- [ ] Do not claim done until prompt→text runs on hardware against the reference

## Commit and handoff

Work is on `main`. Review `git status --short` and `git diff --check`, run the
checks for the changed component, then commit explicit source/test/doc/result
paths with `git add ...` and `git commit -m 'Describe the verified milestone'`.
Do not add `build/` or `.cache/`. A new thread can continue from this handoff and
NEW_GOAL.md after inspecting the live Git, build and board state.

The repository skill is `ssh-kria`, linked above; it owns connection and
troubleshooting instructions. Global Codex skills are environment-provided and
are not required to build this project.
