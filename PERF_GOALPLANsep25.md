# Fast FPGA chatbot performance plan

**Goal:** a reliable chatbot with its transformer entirely in FPGA hardware,
maximizing measured end-to-end tok/s. Balance **FMAX, real DDR bandwidth, compute
width and area**; size buffers and pipelines to hide latency and minimize
backpressure and starvation.

## Architecture to try

- Use all four HP ports for the active stage; tune bursts and outstanding reads.
- Size matvec, LM-head and attention lanes to sustain measured DDR bandwidth.
- Prefetch, double-buffer and overlap independent work; eliminate idle cycles.
- Accelerate attention/KV bottlenecks; try tiled prefill if TTFT dominates.
- Trade clock speed against width and routing cost; judge by board tok/s.
- Improve packing/layout where reduced traffic outweighs decoding costs.

Prioritize measured bottlenecks; these are options, not mandatory tasks.

## Work fast and lean

- Continue from the best verified candidate; preserve RC2 rollback.
- **Time crunch: no rabbit holes.** One implementation attempt and one focused
  repair per idea, then keep, park or reject. Move on when payoff is poor.
- Use brief targeted checks, then build and debug on FPGA. Avoid long simulations.
- Compare matched contexts: tok/s, TTFT, bandwidth and stalls. Record build
  identity and decisions; keep only timing-clean, correct board gains.
- Use subagents only as needed:
  - **Astra medium:** root architecture decisions, bottleneck analysis and lean supervision.
  - **Sol high:** heavy implementation only after architecture is chosen.
  - **Luna high:** scripting and verification.
  Keep assignments bounded and heavy workers limited.

## Finish

Verify winner correctness, recovery and 4096-context behavior. Package one-command
FPGA initialization and chat with per-interaction statistics, matching Vivado
project, concise documentation and future plans; then pause.

See [progress](progress.md) for current candidates and results.

## Current status — 2026-09-25

Selected candidate: repaired three-head RC3, with routed 100 MHz timing and
matched RC2 token IDs at contexts 8, 128 and 512. QK2 (`aea1a94`) and head4
(`cf20af1`) are parked; no more architecture trials are planned for this
release. The 4096-context boundary/reset acceptance is still running. The validation archive passed fresh offline
extraction/install; product-launcher acceptance and the final archive remain pending.
Planned archive: `build/releases/bitnet-kv260-v1-rc3.tar`; planned
board installation: `~/bitnet-v1-rc3`. Do not call the release complete until
those physical and package gates pass.
