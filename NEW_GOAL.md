# Goal: a working FPGA transformer chatbot

**Updated:** 2026-09-12

**Requirements:** [GOAL.md](GOAL.md)

**Handoff and access:** [progress.md](progress.md)

## Product end state

A user enters text on the physical KV260 and receives generated text. The
complete pinned Microsoft BitNet transformer runs in PL: embeddings, all
30 layers, normalization, projections, RoPE, attention/softmax, FFN, KV cache,
final norm, LM head and token selection. PS provides tokenization,
detokenization, chat I/O, model loading and control/transport. It must not
compute missing transformer operations or emulate inference.

Prioritize one correct end-to-end inference path, then measured performance.
A collection of accelerator fixtures is not a finished transformer.

## Verified baseline

The previous validated chatbot baseline uses capabilities `0x7fff`.
All transformer arithmetic and prefill/decode/token scheduling run in PL. PS
provides pinned tokenization, chat formatting, text I/O and control transport.
The dual-head firmware passes 100 MHz routed timing: WNS +0.061 ns, WHS +0.011 ns,
using 83,418 LUTs, 52,472 registers, 51 BRAM tiles and 48 DSPs.

Parallel vocabulary partitions halve full-head latency from 451.465 ms to
225.735 ms. Measured short-context continuation improves from 1.162 to
**1.575 tokens/s** (35.6%); first-token latency for the five-token fixture falls
from 2.392 to 2.166 seconds. Full captured vocabulary logits match across all
13 fixtures (1,667,328 BF16 values), with unchanged model data.

Autonomous tests pass 23 output-ID comparisons and 7680 exact final hidden
values across uninterrupted generation, pause/resume and a second prompt.
A two-turn text chat retains the user's name; all 21 output IDs match the prior
independent CPU/exact-head audit. Full model readback passes again after chat.
[Current deployment, contracts and evidence](docs/parallel-lm-head.md).

The implementation is merged into main. Main's packaged artifacts verify against
main sources, and its generated GUI project has been refreshed. The completed
implementation project remains in `.cache/parallel-head-worktree`. The weighted-V fix from commit `732eb31` has now built, packaged and deployed
from `.cache/weighted-v-worktree`. It passes 100 MHz setup/hold (+0.010/+0.011 ns)
and control smoke; 227 physical attention fixtures and 144 isolated layer commands pass. See the
[build status](docs/weighted-v-reduction-fix.md).

## Next milestone — broader correctness and measured performance

The QK-only optimization passed numerical checks but failed full routed
100 MHz setup timing (-0.162 ns); do not deploy it. The combined interleaved
QK/four-lane weighted-V candidate passes 204 weighted-V, 380 complete-head,
412 DMA and 20 public-layer commands. Its 4096-token head simulation uses
44.8% fewer cycles than SLEEF; physical chatbot speedup remains unmeasured.
Build this frozen candidate with explicit post-route physical optimization,
require passing setup/hold and package verification, then repeat physical
correctness and matching-workload performance tests. Preserve the installed
SLEEF package as rollback. The 512-token history audit passed; complete the
active 1024-token baseline and independent CPU audit before board reprogramming.
[Candidate and evidence](docs/weighted-v-four-lanes.md).

1. Complete the remaining attention arithmetic corrections, then deploy.
   The [softmax normalization fix](docs/softmax-normalization.md) from `c07146e`
   has built and packaged with passing 100 MHz routed timing (+0.051/+0.010 ns).
   It is not deployed. A [full CPU attention trace audit](docs/attention-trace-audit.md)
   initially found 27 failing cases across 4020 layer/position combinations.
   QK ordering and the SLEEF exponential are now corrected in RTL. Native
   exponential, directed/broad softmax, expanded attention and public-layer
   regressions pass; all 4020 host trace comparisons match. Standalone softmax
   synthesis passes at 100 MHz with six BRAM tiles. All 405 expanded DMA
   commands pass. The frozen full build from `01b8d88` completed in
   `.cache/sleef-worktree` with passing 100 MHz setup/hold (+0.014/+0.009 ns),
   source/artifact verification and packaging. Session 65087 has exited.
   The package is deployed; control smoke, model reload and full readback pass.
   All 367 attention fixtures and 14 rejected descriptors pass on the board.
   All 30 isolated layers now match all 134 positions each
   (10,291,200 exact BF16 outputs), including the formerly failing layers.
   All 27 choices from fresh 8/32/128-token histories pass the independent CPU
   audit through position 135. Extend full-model context coverage next; two
   512-token repeats were started. The first history passes all nine CPU/exact-head
   choices through position 519, and both physical repeats match. Final full model
   readback passes. Begin the measured QK optimization below. Autonomous generation passes all five scenarios
   (23 IDs and 7680 exact hidden values), and the two-second FIFO hold preserves
   all 32 output tokens. Preserve the CPU oracle.
   [Current integration evidence](docs/sleef-integration.md).
   [Board access is restored](docs/board-recovery.md) after the user rebooted Kria.
   The safe diagnostic source is restored and model residency is verified.
   Require routed timing, physical attention and isolated-layer checks,
   autonomous/FIFO tests, context profiling and an independent CPU audit through
   and beyond position 133 before calling the numerical issue resolved.
2. Extend the [physical FIFO backpressure test](docs/generation-backpressure.md).
   It passes on both the previous and new firmware: a full 16-token
   FIFO holds stable for two seconds and drains to the same 32 outputs as normal
   streaming. Extend EOS/capacity boundaries, restart, reset and fault recovery
   beyond the existing short cases. Host tests of the actual C transport now
   cover full-context rejection, capacity stop and clear/restart with mock UIO;
   physical full-capacity inference remains open. Verify context and KV semantics through every
   transition, including the final unprocessed token.
3. Extend the [context/power benchmark](docs/context-performance.md) beyond
   8/32/128 prompt tokens. Those runs now measure 2.549/2.348/1.785 prefill
   tokens/s including overhead and 1.562/1.413/1.024 continuation tokens/s,
   with SOM power sampling. Collect stage traffic, AXI/compute utilization and
   memory/compute stalls. Keep loading and verification outside inference timing.
   Existing engine counters retain only the latest command. Add generation-scoped
   64-bit totals for engine cycles, traffic and stalls before assigning bottlenecks
   across all 30 layers; distinguish reader wait from downstream backpressure.
4. Use the passing 512-token history and measured attention phase costs to
   optimize QK throughput while preserving the passing product. The full head
   simulation spends 56.4% of its 4096-token active window reaching the final
   QK score. Investigate interleaved independent dot products, preserving each
   dot’s exact accumulation order; validate fit, timing and physical speedup. The head now sustains 2.909 GB/s; decoder and attention need
   separate profiling. The existing 4096-token attention-head test is 19.13 ms,
   whose serial repetition over 600 heads would be about 11.48 seconds per token
   (an extrapolation, not measured full-model throughput).

See the [measurement inventory and instrumentation plan](docs/performance-measurements.md)
for existing counter semantics and the remaining utilization/stall requirements.

## Reproducibility and completion

A fresh tracked-source export of `d0dfb78` passes all 54 Python tests with no
skips, using the existing pinned virtualenv plus explicitly supplied tokenizer
assets and hash-verified upstream reference files. The first run omitted those
reference files and failed four tests; supplying the documented prerequisite
resolved all four. [Receipts and logs](docs/results/source-export-2026-09-12/results.json).
This verifies source-export independence, not a fresh dependency installation.
Earlier fresh packing reproduced the exact image/manifest and all 542 tensors.
The final clean environment, full build/deploy/demo audit remains open.

Complete that audit against every requirement in GOAL.md: verify the documented
commands, assets, source/artifact hashes, deployment, usable chat and benchmark
outputs from the checked-out source. Keep the handoff and current-state docs
aligned with the verified product. A working short chat and one speedup do not
establish all context, performance or reproducibility requirements.

## Numerical constraint still open

The previous long-context audit found five weighted-V BF16 differences at
context 4096. The new branch contract now passes that CPU audit and weighted-V
RTL regression; the deployed SLEEF package passes the prepared attention fixtures and all 30
isolated layers across 134 positions; full-model physical acceptance remains pending. The fixed trace matches, including its shortened prefixes.
Passing those cases does not establish universal CPU equivalence. Resolve
the reduction differences or validate the chosen arithmetic against the
required full-inference traces before making a broader correctness claim.
See [numerical contract](docs/numerical-contract.md),
[weighted V](docs/weighted-v.md), and [attention DMA](docs/attention-dma.md).

## Build and operating rules

- The source of truth is `scripts/create_control_project.tcl`: HPM0 control,
  HP0 DDR diagnostic/head-left, HP1 matvec/head-right, HP2 vector/RoPE and
  HP3 attention. Both head ports remain owned until all responses drain.
  The generated `build/control/project/bitnet_control.xpr` is disposable.
- `scripts/build_control.tcl` must produce a matching completed receipt and
  passing 100 MHz setup/hold timing before packaging. Never manufacture a
  receipt for old artifacts or restart a verified live build after a timeout.
- Preserve tracked results in `docs/results/`; keep build outputs and downloaded
  model assets out of Git. Commit source, tests, contracts and measured evidence.
- Serialize physical clients through the shared UIO lock. Verify the model
  after deployment/regressions. DDR is volatile across board reboot.
- Keep all web interaction read-only, as requested by the user. This does not
  change authorized local development or SSH work on the Kria.
- The obsolete tracked Vivado/WIP trees have been removed. Remaining intentional
  generation warnings are explained in the attention build notes.
- Keep this plan focused on unfinished gates. Detailed history belongs in
  [docs/status.md](docs/status.md).
