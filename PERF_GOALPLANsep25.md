# Fast FPGA chatbot performance plan

Deliver a reliable chatbot with the transformer running entirely in FPGA
hardware and the highest practical end-to-end tok/s. Optimize **FMAX, measured
DDR bandwidth, compute width, buffering and area together** to hide latency and
minimize starvation and backpressure.

## Architecture experiments

- **Use all four HP ports** for the active stage; tune bursts and outstanding reads.
- **Match compute to bandwidth:** size matvec, attention and LM-head lanes,
  unpacking, activation banks and buffers to sustain the real feed rate.
- **Hide latency:** prefetch, double-buffer, pipeline and overlap independent work;
  remove unnecessary transfers and idle cycles.
- **Accelerate attention/KV:** widen or overlap the measured long-context bottleneck;
  try tiled prefill if TTFT dominates.
- **Balance FMAX against width:** keep clock or lane changes only when board tok/s improves.
- **Improve packing/layout** when saved DDR traffic outweighs decode and routing costs.

These are options, not a checklist: prioritize measured bottlenecks and reject
changes with poor payoff.

## Fast, lean execution

- Reuse the existing `performance-rc3` branch/worktree, based on
  `performance-head-signed-columns` (`617bb25`); preserve `release-rc2` (`2079716`).
- **Time crunch: short experiments, no rabbit holes.** Allow one implementation
  attempt and one focused repair per idea; then keep, park or reject it.
- Build, check timing, run on FPGA, measure, decide. Avoid long simulations;
  use brief targeted checks when needed. Commit useful milestones.
- Compare matched prompts/contexts: tok/s, TTFT, useful DDR bandwidth and stalls.
  Record source/build identity, result and next decision. Probe rates alone are not wins.
- Use subagents sparingly: **Astra medium** root for architecture, bottleneck
  analysis and long-running lean supervision; **Sol high** only for heavy
  implementation after architecture is chosen; **Luna high** for scripting and
  verification. Keep assignments bounded; use heavy workers only when needed.

## Finish

Keep only timing-clean, correct board gains. Run broader correctness, recovery
and 4096-context checks on the winner. Package one-command FPGA initialization
and chat with per-interaction statistics; update the matching Vivado project,
documentation and future-work notes, then pause.

See [progress](progress.md), [RC2 baseline](docs/rc2-pause.md) and
[experiment history](docs/performance-rc2.md).
