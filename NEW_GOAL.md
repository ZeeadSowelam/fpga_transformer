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

The token-ID decoder is deployed with capabilities `0xfff`, passing 100 MHz
routed timing: WNS +0.320 ns, WHS +0.012 ns. It uses 43,391 LUTs, 28,399
registers, 45 BRAM tiles and 48 DSPs. The installed manifest matches the receipt;
physical MMIO/IRQ/clock and dot-product smoke tests pass.

All five reference tokens pass embedding, all thirty layers, final norm and
KV-prefix verification: 985,600 exact BF16 comparisons, no errors or missed
capture windows, and full model readbacks before and after. Execution takes
382.393–393.622 ms per token at context lengths 1–5, excluding the LM head.
The RMSNorm reduction defect is corrected and context is cleared after testing.
[Current deployment and evidence](docs/decoder-cascade-deployment.md).

The earlier five-token layer-0 deployment remains the independently verified
component baseline, with 294,400 exact intermediate comparisons and complete
component regressions. [Historical layer evidence](docs/layer-deployment.md).
LM head, token selection, autoregressive control and chatbot integration remain
unfinished. The fixed-token pass is not a complete-model performance result.

## Next milestone — full model and generated tokens

1. Add BF16 LM-head computation and deterministic greedy argmax.
   The isolated `lm-head-arithmetic` branch has a verified eight-lane exact dot
   core (564 tests, including 414 model rows) plus a cached vocabulary engine
   and argmax (23 commands / 73 logits). Resident AXI reading, optional logit
   writing and fault draining now pass 42 DMA tests. Public control with exclusive
   AXI ownership passes its control regression and 434,560 exact layer intermediate
   comparisons. The integrated Vivado build is running. A standalone board test
   and thirteen audited full-vocabulary fixtures are prepared; next deploy and
   compare logits and selections before chaining the head to the decoder.
   Exact LM-head accumulation matches all five full-vocabulary winners, with
   106 / 641,280 differing logits. Eight autoregressive choices also match.
   Implement the initial exact-accumulation/BF16-rounding contract, preserving
   CPU comparisons and expanding prompt/context coverage during integration.
   Use the proven full finite-input accumulator bound rather than sample widths.
   The LM head aliases the embedding table; it is not a ternary projection.
   [Contract and validation](docs/lm-head.md).
2. Preserve separate token append, processing, prompt-boundary, output-consumption
   and committed KV positions. Reject context overflow cleanly at 4096 positions
   and invalidate all state on context reset. Reuse the verified public decoder
   and preserve shared-engine ownership.
3. Implement prefill and autoregressive decode in PL, returning generated IDs
   through command/status/IRQ control. Validate token IDs across several
   decode steps against the CPU reference on physical hardware.

Acceptance: real prompts prefill and decode entirely in PL, including
embedding lookup, all 30 layers and selection, with a correct persistent
KV cache and matching deterministic token IDs.

## Then — usable chatbot and performance

1. Implement the pinned tokenizer/chat template and a PS REPL that transports
   IDs, displays generated text and handles reset/context limits.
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
