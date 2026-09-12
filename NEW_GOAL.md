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

A working chatbot is deployed on physical KV260 with capabilities `0x3fff`.
All transformer arithmetic and prefill/decode/token scheduling run in PL. PS
performs pinned tokenization, chat formatting, text I/O and control transport.
The autonomous firmware passes 100 MHz timing: WNS +0.218 ns, WHS +0.010 ns,
using 63,572 LUTs, 40,324 registers, 49 BRAM tiles and 48 DSPs.

The autonomous suite passes 23 output-ID comparisons and 7680 exact final hidden
values across uninterrupted generation, pause/resume and a second prompt. Full
model readbacks pass before/after, including after the chat demonstrations.
The earlier standalone decoder/head tests retain full intermediate/logit evidence.

Real text examples pass, including `Hello!` and a two-turn conversation that
retains the user's name. All 31 physical chat output IDs now match independent
CPU/exact-head choices, including retained history and EOS. The measured four-token continuation is 3.442 seconds, about
1.162 tokens/s at short context. Performance is not yet characterized broadly.
[Current deployment and evidence](docs/autonomous-deployment.md).

## Next milestone — validate and harden the working chatbot

1. Expand the [passing CPU chat audit](docs/chat-reference-audit.md) beyond the
   current 31 outputs and capture additional physical intermediates where useful.
   Preserve independent CPU/exact-head outputs and stop at the first divergence.
2. Expand physical prompt/context coverage, EOS and capacity behavior, output
   queue backpressure, restart/reset and fault recovery. Exercise more than the
   short fixed traces already verified. Resolve the long-context arithmetic
   discrepancy below or validate the accepted contract against complete traces.
3. Make the chat dependency/model setup and launch repeatable from a clean
   checkout. Check all commands, assets, source hashes and build/deploy steps;
   keep documentation aligned with the deployed product. An exported checkout
   passes all 37 Python tests in a fresh venv and reproduces the exact packed
   image/manifest; the full build/deploy/demo gate remains open. The working generation
   branch is merged into main; a routed parallel-head build is active in `.cache/parallel-head-worktree`
   (`build/parallel-control-build.log`). No physical test is active.

## Performance and completion

1. Measure prefill tokens/s, time to first token and decode tokens/s versus
   context, plus DDR traffic/stalls, compute utilization, resources and power
   where practical. Separate startup/verification overhead from active inference.
2. Optimize measured bottlenecks while retaining correctness. The dense BF16 head
   delivers 1.455 GB/s, 90.9% of its current interface ceiling; its same-interface
   speedup is bounded near 1.10×. A physical HP0/HP1 concurrent benchmark now
   sustains 3.009 GB/s with exact fixture results and unchanged model data.
   The `parallel-lm-head` branch (`d2572bf`) now includes public control integration
   and passes dual-port ownership/IRQ/fault tests plus 434,560 exact BF16 public
   layer comparisons. Component evidence includes 94 controller and 58 actual
   dual-DMA commands. Routing is complete; final reports/bitstream are being generated. Fresh single-head baselines pass
   (451.465 ms/head and 1.162 tokens/s continuation), and the board verifier now
   checks capability-dependent traffic. Next pass timing and physical
   full-vocabulary/chat regressions, then measure speedup; no dual-head speedup is established yet. [Port evidence](docs/port-bandwidth.md). [Measured baseline](docs/performance-baseline.md).
   Long-context attention also needs attention: the existing
   4096-token attention-head benchmark is 19.13 ms, whose serial repetition over
   600 heads would be about 11.48 seconds per token (an extrapolation, not a
   measured full-model rate).
3. Complete a requirement-by-requirement clean-checkout build/deploy/demo and
   benchmark audit against GOAL.md. A working short chat does not establish all
   correctness, performance or reproducibility requirements.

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
