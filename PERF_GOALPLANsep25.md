# Fast FPGA chatbot performance plan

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

- Branch from the best verified state; preserve RC2 rollback.
- **Time crunch: no rabbit holes.** Time-box each idea: one attempt, one focused
  repair, then keep, park or reject. Try the next promising architecture promptly.
- Brief checks, then FPGA debugging; no long simulations.
- Compare matched-context tok/s, TTFT, bandwidth and stalls. Keep correct,
  timing-clean gains; record build identity/results.

## Subagents — use only as needed

- **Astra medium:** root architecture decisions, bottleneck analysis and long-running lean supervision.
- **Sol high:** heavy implementation only after architecture is chosen.
- **Luna high:** scripting and verification.

Keep assignments bounded; activate heavy workers only when needed.

## Finish

Verify correctness, recovery and 4096-context behavior. Deliver one Kria command
for FPGA initialization and chat with per-interaction statistics, matching Vivado
project and concise documentation; then pause.

Current results: [progress.md](progress.md).

## Current status — 2026-09-25

Selected: repaired three-head RC3, 100 MHz; matched tokens at contexts 8/128/512.
QK2 and head4 are parked; no further architecture trials this release.
Full-context capacity/reset, fresh offline installation and launcher chat passed.
Final archive and installed interactive chatbot passed; this R&D round is finished.
Future work, only when resumed: attention/KV latency first, then revisit width
and clock tradeoffs within the same bounded experiment rules.
