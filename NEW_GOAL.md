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

The deployed firmware (`0x1fff`) includes the decoder and full BF16 LM head.
It passes 100 MHz routed timing: WNS +0.249 ns, WHS +0.010 ns, using 63,178 LUTs,
40,290 registers, 47 BRAM tiles and 48 DSPs. Its receipt and installed manifest
match; physical MMIO, clock, IRQ and arithmetic smoke tests pass.

Standalone head tests pass 1,667,328 exact logits across thirteen fixtures. The
physical decoder-to-head diagnostic passes eight generated tokens, 1,026,048
exact logits and 20,480 final hidden elements. Full model readbacks pass before
and after both tests. All transformer arithmetic runs in PL; PS still schedules
the diagnostic's decoder/head commands. Context is cleared after testing.
[Current deployment and evidence](docs/lm-head-deployment.md).

The earlier five-token decoder regression retains 985,600 exact intermediate/KV
comparisons. The RMSNorm reduction defect is corrected. The exact LM-head contract
preserves documented small CPU-logit differences, with matching audited greedy
choices. Broader prompt/context correctness remains to be established.

## Next milestone — autonomous PL generation

1. Implement the [generation controller](docs/generation-controller-plan.md)
   around the verified decoder and head. Read decoder final-normalization output
   directly, run the full vocabulary head, and feed selected tokens back in PL.
   Preserve exclusive engine ownership across child commands and output stalls.
   The isolated `pl-generation` branch in `.cache/generation-worktree` now has
   the standalone scheduler: 21 command tests pass, including multiple turns,
   FIFO stalls, faults, reset and the exact context boundary. Synthesis infers
   two BRAM tiles, 257 LUTs and 141 registers. Child interfaces and public MMIO
   are now connected; public tests cover token queues, multi-turn descriptors,
   retained ownership, delayed output reads and real decoder faults. The full
   layer regression passes 434,560 exact BF16 comparisons. The autonomous board
   test is prepared and compiles on Kria, covering uninterrupted generation,
   pause/resume and a second prompt. The integrated Vivado build is running;
   execute the board test after timing/deployment gates. Deployed firmware is
   still the verified arithmetic design.
2. Maintain separate token append, processing, prompt-boundary, output-consumption
   and committed KV positions. Retain the last generated but unprocessed token
   across turns. Implement output queues, EOS/limit stopping, clean context reset,
   and rejection at the 4096-token capacity without stale KV reuse.
3. Integrate public command/status/IRQ control and verify prefill, autonomous
   decode, multiple turns, backpressure and faults in simulation and on Kria.
   Reuse the eight-step arithmetic trace, then expand fixed prompt coverage.

Acceptance: real prompts prefill and decode entirely in PL, including
embedding lookup, all 30 layers and selection, with a correct persistent
KV cache and matching deterministic token IDs.

## Then — usable chatbot and performance

1. Implement the pinned tokenizer/chat template and a PS REPL that transports
   IDs, displays generated text and handles reset/context limits.
   The isolated `pl-generation` branch now includes this frontend and C token
   transport. Host protocol/tokenizer tests pass, ARM64 dependencies are installed,
   and pinned token IDs match on Kria. Physical chat awaits autonomous firmware
   deployment and validation; no software inference path is used.
2. Measure time to first token, prefill tokens/s, decode tokens/s versus
   context, DDR traffic/stalls, compute utilization, resources and power where
   practical. Report actual complete-model results.
3. Optimize the measured bottlenecks while preserving the numerical contract.
   The current full 4096-token head takes 19.13 ms. Serial execution of 600
   such heads would alone take about 11.48 seconds per token; this is an
   extrapolation, not a measured decoder rate. Long-context attention therefore
   needs more parallel arithmetic and/or reuse across grouped-query heads.
   Keep the first complete short-context inference path moving while addressing
   this measured component bottleneck.
4. Run a clean-checkout build/deploy/demo/benchmark audit against every
   requirement in GOAL.md.

Acceptance: a reproducible chatbot runs on KV260 and publishes measured,
correct end-to-end performance.

## Numerical constraint still open

A separate long-context audit finds five weighted-V BF16 differences at
context 4096. The fixed trace matches, including its shortened prefixes.
Passing those cases does not establish universal CPU equivalence. Resolve
the reduction differences or validate the chosen arithmetic against the
required full-inference traces before making a broader correctness claim.
See [numerical contract](docs/numerical-contract.md),
[weighted V](docs/weighted-v.md), and [attention DMA](docs/attention-dma.md).

## Build and operating rules

- The source of truth is `scripts/create_control_project.tcl`: HPM0 control,
  HP0 DDR diagnostic, HP1 matvec, HP2 vector/RoPE, HP3 attention.
  The generated `build/control/project/bitnet_control.xpr` is disposable.
- `scripts/build_control.tcl` must produce a matching completed receipt and
  passing 100 MHz setup/hold timing before packaging. Never manufacture a
  receipt for old artifacts or restart a verified live build after a timeout.
- Preserve tracked results in `docs/results/`; keep build outputs and downloaded
  model assets out of Git. Commit source, tests, contracts and measured evidence.
- Serialize physical clients through the shared UIO lock. Verify the model
  after deployment/regressions. DDR is volatile across board reboot.
- The obsolete tracked Vivado/WIP trees have been removed. Remaining intentional
  generation warnings are explained in the attention build notes.
- Keep this plan focused on unfinished gates. Detailed history belongs in
  [docs/status.md](docs/status.md).
