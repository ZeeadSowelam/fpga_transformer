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

The complete layer design is active on Kria with capabilities `0x7ff`.
Final routed timing passes at 100 MHz: WNS +0.175 ns, WHS +0.011 ns, zero
failing setup/hold endpoints. It uses 41,608 LUTs, 26,063 registers, 45 BRAM
tiles and 48 DSPs. The installed firmware manifest matches the build receipt.

Layer 0 processes the five sequential reference tokens entirely in PL.
All 294,400 preserved BF16 intermediate elements match exactly, with cache
prefixes, in-place output, canaries and twelve rejected descriptors checked.
The raw pre-RoPE Q/K projections are also checked in simulation. Physical
layer latency is 12.722–13.128 ms per token for context lengths 1–5.

After the board reboot, the full model was reloaded and read back. Complete
model comparisons also pass before and after the layer suite. The existing
component regressions and final post-regression readback all pass; the
deployment evidence is archived in `docs/results/layer-deployment-2026-09-12.json`.
[Deployment details](docs/layer-deployment.md), [layer ABI](docs/layer-control.md).

This is a complete layer, not complete inference. The benchmark supplies
input embeddings; PL embedding lookup, all-layer sequencing, final norm,
LM head, token selection and chatbot integration remain unfinished.

## Next milestone — full model and generated tokens

1. Integrate the independently verified [PL embedding lookup](docs/embedding-controller.md)
   from the resident tied BF16 table. The [one-token sequencer](docs/decoder-controller.md)
   now passes control tests through all 30 layers and final norm. Actual child
   controllers and shared-engine arbitration are connected at
   [public control `0x600`](docs/decoder-control.md). The complete-layer numerical
   regression passes through this hierarchy. Build/deploy and run full-model comparisons.
   Keep the generated tensor addresses and resident scales as the source of
   truth; PS supplies token IDs and control, not intermediate arithmetic.
2. Compare each layer's output on hardware against the new
   [full-model CPU trace](docs/model-reference.md), which passes batch/stream
   comparisons through all 30 layers, final norm and BF16 logits.
   Preserve separate token append, processing,
   prompt-boundary and committed KV positions. Reject context overflow
   cleanly at 4096 positions and invalidate all state on context reset.
3. Add final RMSNorm, BF16 LM-head computation and deterministic greedy argmax.
   The LM head aliases the embedding table; it is not a ternary projection.
   The [sampled accumulation audit](docs/lm-head.md) found small BF16 differences
   for both exact-sum and sequential-FP32 alternatives. Validate the chosen
   reduction against full-vocabulary CPU traces before adopting its contract.
4. Implement prefill and autoregressive decode in PL, returning generated IDs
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
