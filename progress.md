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

The full-token decoder is deployed on Kria with capabilities `0xfff` and passing
100 MHz routed timing (WNS +0.320 ns, WHS +0.012 ns). All five reference tokens
pass embedding, all thirty layers, final norm and KV verification: 985,600 exact
BF16 comparisons. There are no errors or missed captures, and full model
readbacks pass before and after. Execution is 382.393–393.622 ms per token at
contexts 1–5, excluding the LM head. The layer-17 numerical defect is fixed.
[Current deployment](docs/decoder-cascade-deployment.md).

The earlier complete resident-layer deployment was independently verified:
All five sequential layer-0 reference tokens pass, with 294,400 exact BF16
intermediate comparisons, cache prefixes, in-place output, canaries and twelve
rejected descriptors. Layer latency is 12.722–13.128 ms per token at context
lengths 1–5. This is not full-model or chatbot throughput.

Routed timing passes at 100 MHz (+0.175 ns setup, +0.011 ns hold). The installed
firmware matches its build receipt. The model was reloaded after the board
reboot and fully read back; full model comparisons also pass before/after the
layer suite. Component regressions and the final post-regression readback pass.
[Deployment details and archived evidence](docs/layer-deployment.md).

Broader prompt/context verification, LM head/selection, prefill/decode and the
tokenizer/chat loop remain unfinished. Follow [NEW_GOAL.md](NEW_GOAL.md).

## Definition of done

Done means: a prompt on the PS is tokenized, prefills and decodes in PL with the resident BitNet checkpoint and KV cache in reserved DDR, returns token IDs that match the CPU reference for fixed prompts, detokenizes to text in a usable chatbot, and reports measured prefill/decode tokens/s. Reproducible build/deploy from a clean checkout is required.

## What works on hardware today

| Capability | Evidence |
| --- | --- |
| PS/PL MMIO, IRQ, 100 MHz fabric | Control smoke + interrupt tests |
| Reserved no-map DDR `[0x800000000, 0x880000000)` | Boot reservation + DDR bench |
| Full model image in DDR (1,179,783,168 bytes, 542 tensors) | `load-model` / `verify-model` |
| BF16→quantize→ternary matvec→BF16 scale in PL | 112 resident fixtures, 364,544 outputs |
| Complete resident layer 0 | Five sequential tokens / 294,400 exact BF16 intermediates |
| Token-ID embedding, all 30 layers, final norm and KV | Five tokens / 985,600 exact BF16 comparisons |
| HP bandwidth | ~1.51 GB/s read, ~1.35 GB/s write |

Pinned checkpoint SHA256: `8143ae115ed6babe5e5ada8fb8c5b769d8f417802b2db042ad98b4f7ed73975b`
Packed image SHA256: `3fd994987d8f655792a2092b3dcddd760e6050b075690ec20c74bbb422bb1a67`
Geometry: 30 layers, hidden 2560, FFN 6912, 20Q/5KV heads, head 128, vocab 128256, context 4096, ε=`1e-5`, RoPE θ=`500000`.

Current deployed layer design: WNS +0.175 ns, WHS +0.011 ns at 100 MHz;
41,608 LUTs, 26,063 registers, 45 BRAM tiles and 48 DSPs. Packaging validates the
completed build's source and artifact hashes. See [build/deployment notes](docs/layer-deployment.md).

## Vector integration

`rtl/vector_dma.sv` connects the BF16 vector core and RoPE engine to HP2 and the control registers at `0x300`. The PS benchmark verifies checkpoint arithmetic, in-place writes, canaries, counters, interrupts, and non-finite arithmetic flags. All 82 scratch fixtures and 18 rejected descriptors pass on Kria. All 20 resident norm-weight fixtures also pass with full model comparison. Matvec regressions also pass.

## Next action

Implement BF16 LM head/selection, generated-token control and the PS chatbot.
The RMSNorm build and physical decoder verification are complete. Keep the
full-model readback and capture-window checks as regressions.
The exact [LM-head contract](docs/lm-head.md) has full-vocabulary and eight-step
autoregressive host evidence. Its rounding RTL passes 14,407 standalone cases
on branch `lm-head-arithmetic`, in `.cache/lm-head-worktree`; commits `7b0bec3`
and `e86d870` are intentionally isolated from the verified deployment inputs.
The dot-product core is now committed there as `50dcfb0`: 564 commands pass,
including 414 sampled model rows. It consumes eight products per beat and takes
331 simulation cycles for a full row without input stalls. Synthesis estimates
17,917 LUTs, 10,454 registers and +4.201 ns internal slack at 100 MHz; routed
timing is unproven. Commit `dd415c2` adds hidden-row caching, vocabulary
sequencing, a backpressured logit stream and lowest-index argmax. Its 23-command
suite passes 73 logits; synthesis infers two BRAM tiles, 18,052 LUTs and 10,680
registers for the complete engine. Commit `47c8d4f` adds resident AXI reading,
optional packed-logit capture and error draining; all 42 DMA commands pass.
The DMA synthesis estimate is 19,008 LUTs, 11,590 registers, two BRAM tiles and
+4.201 ns internal slack at 100 MHz, without routed/integrated timing proof.
Next expose public control with exclusive AXI ownership, run integrated tests,
then build/deploy for full-vocabulary comparisons and decoder chaining.
No Vivado or physical benchmark remains running.

The layer ABI is `0x500`, IRQ bit 6, with exclusive DMA ownership and persistent
fault recovery through context clear. Supporting contracts:
[layer controller](docs/layer-controller.md), [public ABI](docs/layer-control.md),
[cache](docs/kv-cache.md), [multi-head attention](docs/multihead-attention.md),
and [resident scales](docs/resident-scale.md).

The current board boot ID is `fbe16a3c-05d1-484e-bddb-3183a73c37be`.
The completed resumed build log is `build/layer-vivado-resume.log`.
Five long-context weighted-V CPU differences remain documented in
[weighted V](docs/weighted-v.md); the short-trace pass does not prove universal
CPU equivalence.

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
- [x] Finish routed timing and verify the complete layer on Kria
- [ ] Implement full-model inference and token generation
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
