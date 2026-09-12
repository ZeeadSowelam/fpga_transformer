# Weighted-V reduction fix

Branch `weighted-v-reduction-fix` replaces serial weighted-V accumulation with
reversed adjacent pairs inside 512-token FP32 blocks, then adds block totals.
This fixes the captured layer-7/position-15 rounding mismatch in RTL simulation
and the previous synthetic context-4096 CPU differences. The complete arithmetic
and stream contract is in [weighted V](weighted-v.md).

The deployed `0x7fff` firmware is still the earlier serial implementation.
Full routed timing and physical layer/chat revalidation are required before
claiming the chatbot correctness issue fixed.

## Validation

- Directed CPU regression: all 20 captured heads pass; expectations are unchanged.
- Weighted-V: 200 commands, 104422 tokens, 25600 outputs; captured checkpoint,
  block boundaries, malformed markers, non-finite cases, stalls and resets pass.
- Complete attention: 233 cases; attention DMA: 265 commands including faults,
  aliases and canaries.
- Public layer: 20 commands, 126 stages, 434560 exact BF16 intermediates.
- Independent CPU tests: three test methods pass, including the captured failure
  and randomized pair/block boundaries through context 4096. The original
  cached-attention audit now passes at 128, 512 and 4096.
- Standalone synthesis: 2143 LUTs, 501 registers, two RAMB18s, two DSPs;
  +0.929 ns setup slack at 100 MHz. Full routed timing remains unproven.

The contract was checked against the pinned PyTorch 2.8.0 CPU/oneDNN 3.7.1
behavior. The observed kernel is `brg_matmul:avx512_core_bf16`.
The pinned [oneDNN kernel](https://github.com/oneapi-src/oneDNN/blob/8d263e693366ef8db40acc569cc7d8edf644556d/src/cpu/x64/brgemm/jit_brgemm_kernel.cpp)
uses BF16 dot-product instructions, while its
[blocking code](https://github.com/oneapi-src/oneDNN/blob/8d263e693366ef8db40acc569cc7d8edf644556d/src/cpu/x64/matmul/brgemm_matmul_utils.cpp)
selects reduction blocks. Pair reversal alone left four old context-4096
mismatches; accumulating separate 512-term blocks removes them in the tested
geometry. The CPU oracle has not been changed or replaced by this model.

[Directed regression](results/weighted-v-fix-2026-09-12/directed.json),
[weighted-V](results/weighted-v-fix-2026-09-12/weighted.json),
[attention head](results/weighted-v-fix-2026-09-12/attention-head.json),
[attention DMA](results/weighted-v-fix-2026-09-12/attention-dma.json),
[public layer](results/weighted-v-fix-2026-09-12/public-layer.json),
[cached CPU attention](results/weighted-v-fix-2026-09-12/cached-attention.json),
[host tests](results/weighted-v-fix-2026-09-12/contract-tests.log), and
[synthesis timing](results/weighted-v-fix-2026-09-12/synthesis-timing.rpt)
are archived with the source hashes recorded by the verifiers.

## Routed build in progress

A full build was launched from frozen commit `732eb31` in detached worktree
`.cache/weighted-v-worktree`. Log: `.cache/weighted-v-worktree/build-control.log`;
project: `.cache/weighted-v-worktree/build/control/project/bitnet_control.xpr`.
The build process was verified live (Vivado PID 699326, execution session 72537).
Poll that execution or inspect the process/run state; do not restart on an
observation timeout. A complete source-bound receipt and passing setup/hold
timing are still required. Root checkout is on `weighted-v-reduction-fix`.

## Remaining deployment gate

Build in an isolated checkout so the verified parallel-head deployment artifacts
remain available. Require a completed source-bound receipt and passing setup/hold
at 100 MHz before packaging. Then deploy, verify the resident model, rerun the
isolated layer-7 case and normal autonomous tests, and record a fresh context
profile/chat history. Independently audit that new physical history through and
beyond the original position-133 divergence. Keep old failing records unchanged;
they are regression evidence, not the new expected output stream.
