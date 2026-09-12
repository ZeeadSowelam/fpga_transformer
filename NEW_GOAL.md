# Goal: a working FPGA transformer chatbot

**Updated:** 2026-09-11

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

The attention-enabled design is deployed with capabilities `0x3ff`.
Full routed timing passes at 100 MHz: WNS +0.308 ns, WHS +0.011 ns, zero
failing endpoints. It uses 39,168 LUTs, 24,275 FFs, 45 BRAM tiles and 45 DSPs.
Build and installed firmware manifests match. See [build notes](docs/attention-build.md).

| Area | Verified standing |
| --- | --- |
| Model | Pinned checkpoint; 542 tensors; packed image 1,179,783,168 bytes |
| Control and DDR | Physical IRQ/MMIO, 67 dot packets, 24 DDR tests |
| Matvec | 128 scratch and 112 resident fixtures on the attention bitstream |
| Vector/RMSNorm/RoPE | 82 scratch and 20 resident fixtures; 18 rejected descriptors |
| Attention | 207 physical fixtures, including 100 full-row and 100 prefix checkpoint heads, plus two 4096-token rows; 14 rejected descriptors |
| Prefix attention | 100 shortened-cache cases match the fixed trace in simulation and on Kria |
| Host/PS tools | 24 host tests; PS C11 build passes on host and Kria |
| Full inference | No complete layer, KV lifecycle, model sequencer, logits or chatbot yet |

Full model verification and the final 1,179,783,168-byte readback after the
expanded prefix suite pass. [Deployment evidence](docs/results/attention-deployment-2026-09-11.json)
binds every regression to the build and software hashes.

## Next milestone — one complete transformer layer

1. Preserve the completed component regression, prefix-attention evidence and
   final model readback as the baseline for the next hardware change.
2. Cache and multi-head controllers are implemented and simulated. Cache passes
   9,125 metadata / 1,219 real-vector-DMA commands; multi-head control passes
   4,295 commands and its real-DMA path passes 61 commands / 76,800 output
   elements. Integrate them into the layer sequencer with explicit engine
   ownership and MMIO arbitration. The generated cache layout is
   BF16 `[30,2,5,4096,128]`, head-major contiguous token rows. Track the valid
   prefix and reject invalid layer/head/position/counts before memory traffic.
   A reset invalidates cached state; stale DDR content must never become valid.
   See [cache controller](docs/kv-cache.md) and
   [multi-head attention](docs/multihead-attention.md); neither is deployed yet.
3. Resident scale fetching now passes 113 matvec DMA commands and standalone
   synthesis. The generated layer package covers all 540 decoder tensor
   addresses. Implement a PL layer sequencer using these addresses/scales and
   the verified engines. [Resident scale contract](docs/resident-scale.md).
   Start with one layer and one token, then
   all five tokens of the captured layer-0 trace. PS submits commands and
   inspects results; it does not execute intermediate arithmetic.
4. Sequence the exact model dataflow:
   input RMSNorm → Q/K/V projections → half-split RoPE → cache append →
   grouped-query causal attention (20 Q / 5 KV heads) → attention sub-norm →
   O projection → residual → post-attention RMSNorm → gate/up projections →
   squared ReLU and multiply → FFN sub-norm → down projection → residual.
5. Compare every intermediate and layer output bit-for-bit with the pinned
   five-token oracle. Check partial commands, errors, reset/recovery, in-place
   buffers and model/cache bounds. Run simulation before each hardware change,
   then routed timing and physical layer verification.

Acceptance: the complete layer runs from resident inputs/weights in PL and
matches the reference, without host-prepared arithmetic coefficients or
fixture-only weight substitutes.

## Then — full model and token generation

1. Add embedding lookup from the resident tied BF16 table and sequence all
   30 layers. Preserve separate token, processing, prompt-boundary and KV-valid
   positions. Define deterministic reset and context-full behavior.
2. Add final RMSNorm, BF16 LM-head computation and deterministic greedy argmax.
   The LM head aliases the embedding table; it is not a ternary projection.
3. Implement prefill and autoregressive decode, returning generated token IDs
   through a small command/status/IRQ ABI. Stop cleanly at 4096 positions.
4. Validate intermediate traces and generated token IDs against CPU reference
   prompts through several decode steps on physical hardware.

Acceptance: real prompts prefill and decode entirely in PL, with a correct
persistent KV cache and matching deterministic token IDs.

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
