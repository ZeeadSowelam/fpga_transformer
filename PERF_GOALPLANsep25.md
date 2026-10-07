# Fast FPGA chatbot performance plan

Updated 2026-10-07: promote the accepted RC4 product and fresh-install setup
to `main` first; then branch from that main commit for new performance trials.

**Goal:** a working chatbot with its transformer fully in FPGA hardware and the
highest practical tok/s. Balance **FMAX, real DDR bandwidth, width, buffering and
routing** together: hide latency and minimize backpressure.

## Architecture to try

- Share all four HP ports across active stages; tune bursts/outstanding reads.
- Size matvec, LM-head and attention lanes for sustainable DDR throughput.
- Prefetch, double-buffer and overlap work to prevent starvation.
- Improve attention/KV access; try tiled prefill to reduce TTFT.
- Trade higher clocks against wider datapaths, area and routing.
- Improve packing/layout when bandwidth savings outweigh decoding costs.

Prioritize measured bottlenecks and payoff; these are experiments, not requirements.

## Fast and lean

- Branch from the best verified state; preserve RC3 rollback.
- **Time crunch: no rabbit holes.** Time-box each idea: one attempt, one focused
  repair, then keep, park or reject. Try the next promising architecture promptly.
- Brief checks, then FPGA debugging; no long simulations.
- Compare matched-context tok/s, TTFT, bandwidth and stalls. Keep correct,
  gains; record timing, build identity and results. RC4 permits a small negative
  setup margin after exact board validation; never label that timing-closed.

## Subagents — use only as needed

- **Astra medium:** root architecture decisions, bottleneck analysis and long-running lean supervision.
- **Sol high:** heavy implementation only after architecture is chosen.
- **Luna high:** scripting and verification.

Keep assignments bounded; activate heavy workers only when needed.

## Finish

Verify correctness and recovery with **at most 32 input tokens**; no long-context
reruns this round. Deliver one Kria command
for FPGA initialization and chat with per-interaction statistics, matching Vivado
project and concise documentation; then pause.

Current results: [progress.md](progress.md).

## Current status — 2026-09-25

RC4 reaches 200 MHz with exact short board output and hidden-state checks.
Matched decode: **6.460 tok/s (+76.6%)**; TTFT **0.608 s**. Setup -0.208 ns,
hold +0.010 ns: board-validated under the explicit small-margin allowance.
Fresh offline installation, full model readback, chat/reset/quit and statistics
passed. RC4 delivery is complete; new trials belong on the next performance branch.
Future work only after resuming: measure attention/KV and DDR stalls, then
time-box width/clock/prefetch trials. Preserve RC3 rollback and RC4 evidence.
