# FPGA Transformer Handoff

**Updated:** 2026-09-12

[Requirement-by-requirement completion audit](docs/goal-completion-audit.md).
**Repo:** `/home/kyle/fpga_transformer` · **Branch:** `weighted-v-four-lanes`
**Goal:** [`GOAL.md`](GOAL.md) — BitNet 2B-4T chatbot on KV260
**Status log:** [`docs/status.md`](docs/status.md)

## Product end state

The target is a fully working chatbot on the physical KV260. The complete
transformer inference path must run in FPGA programmable logic; the PS provides
tokenization, chat I/O, token transport, and detokenization only. The PS must
not execute the transformer or substitute for missing FPGA functionality.

## Current handoff — runnable v1, development paused

**Vivado:** `scripts/open_control_project.sh` opens the verified completed project
matching the active board package. [Exact project and full handoff](docs/vivado-handoff.md).
User requested pausing after this verification; do not resume R&D automatically.

On Kria, run `cd ~/bitnet-v1-rc1 && ./chat.sh` (sudo password `uiuc1234`).
This freshly extracted release passed offline environment installation, FPGA
initialization, control smoke, full model load/readback, and text generation
with statistics. Allow several minutes for cold initialization. `/reset` starts
a new conversation; `/quit` exits. The demo answered “Hello! How can I assist
you today?” at 1.597 decode tokens/s, with 3.318 s first-token latency.

Combined interleaved-QK/four-lane firmware from `bcc052a` passes 100 MHz timing,
374 attention fixtures, 14 rejected descriptors, all 30 layers × 134 positions,
autonomous generation and FIFO backpressure. Independent CPU audits now pass
8/32/128/512/1024-token histories; measured decode rates are
1.599/1.506/1.221/0.694/0.441 tokens/s. The 1024-token test is one physical run,
with nine audited choices through position 1031 and full model readback.
All 63 Python tests pass. The host audit and board launcher jobs have exited
successfully; no further optimization work is being started for this handoff.

The installed archive pins runtime source `501651b`; subsequent repository
commits preserve final evidence/documentation. Keep the tested archive intact.
See [release instructions and checksums](docs/release.md) and
[remaining requirements](NEW_GOAL.md). Full 4096-token inference, broader recovery,
generation-wide instrumentation and near-theoretical DDR throughput are not
claimed complete. Commit on `weighted-v-four-lanes`; no remote push was made.

## Historical checkpoints (superseded by the handoff above)

**Board recovered and SLEEF firmware deployed:** the user rebooted Kria;
SSH works on boot `060ac51f-b4a9-4268-afc5-7ca966ff99e8`. The safe diagnostic
source is restored and rebuilt. The new package is active as `/dev/uio4` with
matching manifest and passing control smoke. Model reload and independent full
readback pass (1,179,783,168 bytes, 542 tensors). All 367 physical attention
fixtures pass, including three expected-error fixtures; 14 rejected descriptors
also pass. All 30 layers match all 134 CPU-trace positions: 10,291,200 BF16
outputs with zero differences. All five autonomous-generation scenarios pass
(23 output IDs, 7680 exact hidden values), with full model readback before and
afterward. The FIFO test also passes: holding all 16 slots for two seconds
preserves the same 32 output tokens as immediate streaming.
Fresh 8/32/128-token profiles repeat exactly at approximately 1.551/1.397/0.999
decode tokens/s. All 27 choices pass the independent CPU/exact-head audit,
including positions 133–135. The first 512-token history also passes all nine CPU/exact-head choices through
position 519; both physical repeats match, and final full model readback passes. Full model readback also passes after all layer tests. [Deployment evidence](docs/results/sleef-physical-2026-09-12/board.json).

The weighted-V fix from frozen commit `732eb31` has built and deployed from
`.cache/weighted-v-worktree`. Execution session 72537 completed. Full routed
100 MHz timing passes (+0.010 ns setup, +0.011 ns hold); package verification
and physical control smoke pass. All 227 physical attention fixtures and 144
isolated layer commands / 368,640 BF16 outputs now match, including the former
layer-7 failure. The fresh context profile still emits 720 at position 133 on
the prior failing prefix (CPU 578), so full-model correctness remains open.
The fresh independent audit and physical probes have completed. The next
differences are isolated to [softmax normalization](docs/softmax-normalization.md)
at layer 28/position 29 and layer 3/position 133. Reciprocal-then-multiply RTL
passes directed and broad attention/layer simulations. A dedicated synchronous
memory boundary restores all six BRAM tiles; standalone synthesis passes
+0.745 ns setup at 100 MHz. Final integration checks pass. The full routed build
from `c07146e` has completed in `.cache/softmax-worktree`: 100 MHz setup/hold
+0.051/+0.010 ns, with source/artifact verification and packaging passing.
That intermediate package was not deployed; the installed SLEEF package supersedes it. A broader host audit of all 30 layers
and 134 positions initially found 27 failing attention cases. QK pair ordering
and the SLEEF exponential are now corrected in RTL. All 4020 host trace
comparisons pass, as do native exponential, directed/broad softmax, 373-head
attention and public-layer regressions. Standalone softmax synthesis passes
+0.389 ns at 100 MHz with six BRAM tiles, 5381 LUTs and four DSPs. All 405 expanded DMA
commands pass. The full Vivado build from `01b8d88` completed in
`.cache/sleef-worktree`: 100 MHz setup/hold +0.014/+0.009 ns, 85,310 LUTs,
52,682 registers, 51.5 BRAM tiles and 31 DSPs. Source/artifact verification and
packaging pass; session 65087 has exited. The package is ready under that
checkout's `build/firmware/bitnet-control`. See the current physical results above.
[Current integration and next steps](docs/sleef-integration.md).
The [physical validation bundle and runbook](docs/sleef-physical-validation.md)
are ready on the host. Isolated-layer comparison now exits nonzero on mismatch.
[Full trace evidence and next steps](docs/attention-trace-audit.md).
[Build and validation status](docs/weighted-v-reduction-fix.md).

[Physical output FIFO backpressure](docs/generation-backpressure.md) now passes
on both deployed revisions: the full 16-token queue holds stable for two seconds,
then drains to exactly the same 32 tokens as immediate streaming. Model readback
passes afterward. The diagnostic has exited.

**Historical failure resolved on the fresh audited history:** the [independent context audit](docs/context-reference-audit.md)
finds a divergence at position 133: CPU selects 578, PL selects 720. The prior
24 audited choices match. Physical final hidden differs in 2487/2560 BF16
values; an independent exact head on that hidden agrees with PL. Further
diagnosis isolates a [weighted-V rounding failure](docs/weighted-v-divergence.md) at layer 7,
position 15, head 10, element 84. A directed RTL test now reproduces it;
the `weighted-v-reduction-fix` branch now passes the directed and broad RTL/CPU
checks. Physically validate the deployed implementation before further
performance optimization. [Fix status](docs/weighted-v-reduction-fix.md).

The [context/power benchmark](docs/context-performance.md) now runs from the
chat deployment. At 8/32/128 prompt tokens it measures 1.562/1.413/1.024
continuation tokens/s and 3.364/13.854/71.945 s to first token. All six runs
repeat exactly; model readback passes before/after. SOM power averages
3.65–3.82 W during decode versus 3.34 W in the sampled idle baseline.
Fix the observed decoder divergence before extending stage/stall profiling;
repeated output IDs alone do not establish CPU equivalence.

The previous validated autonomous FPGA chatbot baseline uses `0x7fff`. PL owns all
transformer operations and token scheduling; PS owns tokenizer/chat I/O and
transport. Parallel vocabulary partitions halve head latency to 225.735 ms and
raise measured short-context continuation to 1.575 tokens/s (35.6% faster).
Routed timing passes at 100 MHz: WNS +0.061 ns, WHS +0.011 ns; 83,418 LUTs,
52,472 registers, 51 BRAM tiles and 48 DSPs.

Physical head tests match 1,667,328 captured BF16 logits. Autonomous tests pass
23 output IDs and 7680 exact hidden values. The two-turn name-retention chat
matches all 21 previously CPU-audited IDs and context counters. Full model
readbacks pass before/after regressions and again after chat. `/quit` clears
context. [Current deployment and evidence](docs/parallel-lm-head.md).

`parallel-lm-head` is merged into main. Main's current build/package artifacts
verify against main and preserve the previous firmware for rollback. Main's generated GUI
project has been refreshed from current source; it is unsynthesized. The actual
completed implementation remains in `.cache/parallel-head-worktree/build/control/project`,
with build log `.cache/parallel-head-worktree/build/parallel-control-build.log`.
The single-head rollback package and receipt are preserved in
`build/single-head-0x3fff-package`; earlier packages remain in
`build/lm-head-package` and `build/decoder-cascade-package`.
See the current build state above; the old parallel-head build has completed.

On Kria, launch with `sudo .chat-venv/bin/python tools/chat.py` from
`/home/ubuntu/bitnet`. Use `/reset` and `/quit`. Dependencies and assets are
installed; [chat setup/howtos](docs/chat.md) describe reproduction. The autonomous
suite is `tools.kria_control autonomous-test`; [board verification](docs/generation-board.md)
describes fixtures, recorded counters and captures.

All 31 formatted-chat output IDs match independent CPU/exact-head choices;
[audit evidence](docs/chat-reference-audit.md) covers retained history and EOS.
Next expand
prompt/context/fault coverage, profile/optimize measured performance, and complete
a clean-checkout requirements audit. Follow [NEW_GOAL.md](NEW_GOAL.md).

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
| HP bandwidth | ~1.51 GB/s single-port read, ~1.35 GB/s write; [3.009 GB/s concurrent HP0/HP1 reads](docs/port-bandwidth.md) |

Pinned checkpoint SHA256: `8143ae115ed6babe5e5ada8fb8c5b769d8f417802b2db042ad98b4f7ed73975b`
Packed image SHA256: `3fd994987d8f655792a2092b3dcddd760e6050b075690ec20c74bbb422bb1a67`
Geometry: 30 layers, hidden 2560, FFN 6912, 20Q/5KV heads, head 128, vocab 128256, context 4096, ε=`1e-5`, RoPE θ=`500000`.

Historical layer-only design: WNS +0.175 ns, WHS +0.011 ns at 100 MHz;
41,608 LUTs, 26,063 registers, 45 BRAM tiles and 48 DSPs. Packaging validates the
completed build's source and artifact hashes. See [build/deployment notes](docs/layer-deployment.md).

## Vector integration

`rtl/vector_dma.sv` connects the BF16 vector core and RoPE engine to HP2 and the control registers at `0x300`. The PS benchmark verifies checkpoint arithmetic, in-place writes, canaries, counters, interrupts, and non-finite arithmetic flags. All 82 scratch fixtures and 18 rejected descriptors pass on Kria. All 20 resident norm-weight fixtures also pass with full model comparison. Matvec regressions also pass.

## Next action

Broaden CPU/context and physical queue/fault verification, profile decoder and
attention versus context, then optimize measured bottlenecks and complete the
requirements audit. The parallel-head implementation, full routed build and
physical head/autonomous/chat regressions are complete and merged. Do not repeat
that build solely because an old progress note mentions a running session.

Fresh-checkout preparation also advanced: an exported commit passes all 37 Python
tests in a new venv and regenerates the exact packed model/manifest, with all 542
tensors independently checked. README now includes the required upstream source
fetch. The final build/deploy/demo acceptance audit remains open.
See [NEW_GOAL.md](NEW_GOAL.md) and [parallel-head details](docs/parallel-lm-head.md).

The layer ABI is `0x500`, IRQ bit 6, with exclusive DMA ownership and persistent
fault recovery through context clear. Supporting contracts:
[layer controller](docs/layer-controller.md), [public ABI](docs/layer-control.md),
[cache](docs/kv-cache.md), [multi-head attention](docs/multihead-attention.md),
and [resident scales](docs/resident-scale.md).

The current board boot ID is `fbe16a3c-05d1-484e-bddb-3183a73c37be`.
The historical layer-only resumed build log is `build/layer-vivado-resume.log`.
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

Completed deployed Vivado project: `.cache/weighted-v-four-worktree/build/control/project/bitnet_control.xpr` (default `scripts/open_control_project.sh`). The separate development project is `build/control/project/bitnet_control.xpr`; regenerate it with `open_control_project.sh --recreate`. Top is `system_wrapper`; PL logic is `bitnet_control` under the block design.

## Host and board quickstart

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt -r requirements-chat.txt
.venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
python3 -m tools.fetch_reference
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

Latest host reproducibility check: a fresh source export of `d0dfb78` passes
all 54 tests with no skips using the existing pinned virtualenv and documented
reference/tokenizer prerequisites. See the [receipt](docs/results/source-export-2026-09-12/results.json).
A fresh dependency installation and final physical acceptance remain open.
