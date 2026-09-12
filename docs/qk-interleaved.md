# Interleaved QK throughput experiment

The `qk-interleaved` branch alternates two independent cached-key dot products
through one pipelined FP32 multiplier and accumulator datapath. Each row keeps
its own sum, the reversed adjacent-pair element order, rounded FP32 products
and additions, BF16 dot boundary, and FP32 scaling followed by BF16 score.
There is no reassociation or fused multiply-add substitution.

Two registered key buffers retain the streamed rows. A single odd tail runs a
dummy second dot and emits only the real score. Output order, causal masking,
last-marker validation and sticky non-finite errors remain unchanged. The
standalone `bf16_attention_score` primitive remains available for its public
single-dot diagnostic; this experiment changes the multi-row QK engine only.

The selected register buffers avoid the initial array implementation's costly
LUTRAM inference. Final-source out-of-context synthesis estimates 5233 LUTs,
6517 registers, zero BRAM and four DSPs, with +1.969 ns setup slack at 100 MHz.
This is not full routed timing or fit proof.

## Verification and observed simulation improvement

The final register-buffer source passes 25 QK commands / 9949 scores and the
same 9949 QK/softmax probabilities. Added fixtures cover paired rows, odd tails
and 511/512/513-token boundaries. The direct QK test also resets the paired
pipeline at each delay from 0 through 279 cycles and stalls both result lanes.
All 373 complete heads pass: 21,106 probabilities and 47,744 output elements,
with descriptor, stream-error, backpressure and reset checks retained.
All 405 final-source DMA commands pass, including exact DDR outputs, canaries,
faults, aliases and reset. All 20 public-layer commands pass with real engines, intermediate comparisons,
ownership, IRQ and fault/reset checks.
[Source-bound evidence](results/qk-interleaved-2026-09-12/).

The 4096-token, final-causal-position head takes 1,530,239 simulated active-window
cycles versus 2,060,719 in the archived baseline: 25.7% fewer cycles, or 1.347x
throughput for this fixture. QK busy cycles drop from 1,161,630 to 631,570.
The one-token case remains at 1194 cycles. These measurements include randomized
stream stalls and are not physical chatbot throughput.

## Remaining gates

The pre-build checks and source-bound receipts are complete. A full build is
running from frozen commit `8fb2d3b` in `.cache/qk-interleaved-worktree`
(session 32091, log `build-control.log` under that checkout). Its 62 source
hashes match the recorded build inputs. No completed build/package is claimed. Preserve
the deployed SLEEF firmware and its passing 512-token CPU audit as rollback.
Require full setup/hold closure and package verification before deployment.
Repeat physical attention/layer tests, autonomous/FIFO checks, context profiles,
independent CPU choices and model readbacks on the new package. Compare physical
latencies only on matching workloads; retain the longer-context, utilization,
capacity/fault and reproducibility requirements in `GOAL.md`.
