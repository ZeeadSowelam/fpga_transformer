# Fast FPGA chatbot performance plan

Current round: [RC7 exact softmax and bandwidth](docs/performance-rc7.md), targeting
**75% or higher of the 19 GB/s DDR reference** with exact short board output.
RC6 at 245 MHz is the verified development baseline; RC5 is the product rollback.

Updated 2026-10-07: promote the accepted RC4 product and fresh-install setup
to `main` first; then branch from that main commit for new performance trials.

**Goal:** a working chatbot with its transformer fully in FPGA hardware,
targeting **200 MHz or higher** and the highest measured tok/s. Accept a tiny
negative setup slack at the reported worst-case temperature/voltage corner
within the allowance below, provided exact FPGA output and repeatable operation
pass. Keep worst-case analysis enabled; do not spend extra development cycles
chasing zero setup slack once these acceptance checks pass.
Balance **FMAX, real DDR bandwidth, width, buffering and routing** to hide
latency and minimize backpressure.

## Architecture to try

- Share all four HP ports across active stages; tune bursts/outstanding reads.
- Size matvec, LM-head and attention lanes for sustainable DDR throughput.
- Prefetch, double-buffer and overlap work to prevent starvation.
- Improve attention/KV access; try tiled prefill to reduce TTFT.
- Target **200 MHz or higher**; trade clocks against width, area and routing
  to maximize measured tok/s, not frequency alone.
- Improve packing/layout when bandwidth savings outweigh decoding costs.

Prioritize measured bottlenecks and payoff; these are experiments, not requirements.

## Fast and lean

- Branch from the best verified state; preserve RC3 rollback.
- **Time crunch: no rabbit holes.** Time-box each idea: one attempt, one focused
  repair, then keep, park or reject. Try the next promising architecture promptly.
- Brief checks, then FPGA debugging; no long simulations.
- Compare matched-context tok/s, TTFT, bandwidth and stalls. Keep repeatable
  gains with correct output; record timing, build identity and results.
- A small negative setup margin is acceptable after exact board validation:
  cap the miss at **5% of the clock period: 0.25 ns at 200 MHz or 0.20 ns at
  250 MHz**; hold/pulse-width slack must remain nonnegative. Keep worst-case
  timing analysis enabled and record its temperature/voltage corner alongside
  board test conditions. Accept only correct, repeatable FPGA results; label
  exceptions **board-validated, not timing-closed**. Cooler operation alone
  does not establish correctness.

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
