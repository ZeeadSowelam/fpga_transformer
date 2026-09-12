# SLEEF exponential integrated in RTL

The branch now implements the full pinned SLEEF FP32/FMA exponential sequence
in `rtl/fp32_exp_negative.sv`, using the independently tested fused operator.
The QK pair-order and reciprocal normalization corrections are also present.
The superseded Q48 package and generator have been removed, and project and
simulation source lists include the new FMA dependency.

## Acceptance before the full build

All results below bind the current source hashes and are archived under
[`results/sleef-rtl-2026-09-12`](results/sleef-rtl-2026-09-12/):

- 77,859 exponential RTL comparisons against pinned native SLEEF outputs and
  error cases; 169,359 broader exponential cases also pass. Reset is exercised
  throughout the entire fused-operation sequence, including the nested engine.
- 140 directed softmax rows / 11,740 probabilities, including all five remaining
  CPU failures; 222 broad rows / 107,241 probabilities.
- 18 combined QK/softmax commands / 8397 probabilities.
- 373 complete attention heads / 21,106 probabilities / 47,744 outputs,
  including 100 additional heads from the remaining CPU failures.
- 405 attention DMA commands with exact DDR output, canaries, faults, aliases
  and reset.
- 20 public-control layer commands with real weights/scales, complete intermediate
  comparisons, cache/alias semantics, AXI-Lite ownership/IRQs and AXI faults.
- All 4020 host attention-trace comparisons pass with the default current-RTL
  model: zero differing logits, probabilities or attention outputs. This is a
  host trace audit, not a physical full-model result.
- All 50 host tests pass.

The enlarged attention fixture set required more testbench vector storage and
a watchdog proportional to fixture volume. Numerical comparisons were retained.

Standalone softmax synthesis estimates 5381 LUTs, 1262 registers, six BRAM tiles
and four DSPs, with +0.389 ns setup slack at 100 MHz. Compared with the reciprocal
normalization checkpoint, this adds 1345 LUTs and removes 19 DSPs. It retains
BRAM inference. The sequence has a different latency from the Q48 approximation;
measure full inference again after deployment before making performance claims.
Standalone timing does not establish full-design routed timing.

## Build and physical acceptance

The completed `c07146e` package remains a preserved checkpoint; it predates this
exponential and QK correction. The currently installed board firmware predates
all three attention corrections except weighted-V. No new physical result is
claimed here.

The expanded DMA regression passes. The full build is now active from frozen
commit `01b8d88` in `.cache/sleef-worktree`, execution session 65087 / observed
Vivado PID 951281. Log: `.cache/sleef-worktree/build-control.log`; project:
`.cache/sleef-worktree/build/control/project/bitnet_control.xpr`.
Project/block-design generation has started successfully. Preserve the frozen
inputs and poll this existing run; do not restart it on an observation timeout.
Require passing routed 100 MHz setup/hold, source/artifact verification and
packaging. Preserve the existing completed worktrees and rollback packages.

Kria remains unreachable. After access is restored, follow
[board recovery](board-recovery.md): restore the safe diagnostic source, activate
verified firmware, reload the volatile model and verify all DDR data. Repeat
physical attention, isolated layers, autonomous/FIFO tests, context profiling
and independent CPU comparisons through and beyond position 133. The remaining
performance, capacity/fault and reproducibility gates remain in
[NEW_GOAL.md](../NEW_GOAL.md).

Reproduction commands and current algorithm details are in [softmax.md](softmax.md).

[Prepared physical validation bundle and runbook](sleef-physical-validation.md).
