# RC5: bounded performance work from stable main

Base: `main` **b1c8e69**, pushed 2026-10-07. Branch: `performance-rc5`.
**Goal: 200 MHz or higher and the highest correct, repeatable tok/s.**
Balance FMAX, sustainable DDR bandwidth, width and latency together.
Preserve the accepted 200 MHz RC4 bitstream and `~/bitnet-v1-rc4` rollback.

## Measured bottleneck

Two matched physical repetitions at 8/32 input tokens measure approximately
**6.457 / 5.417 decode tok/s**. Read-only stage sampling puts LM head at
**51% / 43%** of decode, projections at **24% / 22%**, attention at **11% / 24%**.
Head hardware time is about **78.8 ms**; useful weights imply 8.33 GB/s from
three 128-bit ports whose raw ceiling at 200 MHz is 9.6 GB/s. These are useful
traffic and sampled occupancy estimates, not direct DDR stall counters.
[Raw baseline](results/main-promotion-2026-10-07/profile.json).

Small negative setup slack is allowed with exact short board validation:
**up to 0.25 ns at 200 MHz**, nonnegative hold/pulse-width slack, and recorded
timing corner/test conditions. This is **board-validated, not timing-closed**;
cooler operation alone is not proof. Reassess the margin for any higher clock.

## First trial

- Change only LM-head read bursts from 16 to 64 beats; retain three ports,
  exact arithmetic and 200 MHz. This reduces address/transaction overhead
  without another head lane's DSP/BRAM/routing cost.
- Run the bounded DMA test, synthesize/route once, inspect exact timing and
  resource use, then compare identical board prompts and token IDs.
- Keep only a repeatable tok/s gain with correct output. If timing misses the
  existing small setup allowance or the speed gain is noise, one focused repair
  or park it. Do not spend a session polishing a losing trial.

## Subsequent choices, only after measurement

- Fourth head port if bandwidth headroom justifies routing risk. The older
  combined head4/burst64 trial fit resources but never completed routing.
- Reduce attention dependencies and cache/read stalls within the 32-input cap.
- Higher clock only with measured critical-path repairs and real DDR payoff;
  compare frequency, area, width and latency together.

No long simulations or long-context runs. Use short FPGA checks with **at most
32 input tokens**, preserve baseline/current build identities, and report failed
experiments honestly. Root Astra medium owns architecture; Luna high handles
bounded scripting/verification, Sol high only chosen heavy RTL implementation.
Main stays stable; push this branch and its progress to GitHub.

## Current checkpoint

The 64-beat candidate (`e4bb459`) passed 37 bounded LM-head DMA commands,
including exact logits/argmax, 4 KiB boundary splitting, stalls, faults and reset.
A canonical full Vivado build is running from this worktree:
`build/rc5-burst64-console.log`; generated project under `build/control/project/`.
Main's documentation-only follow-up `957850d` is merged. No new FPGA deployment
or speedup is claimed until routed timing and matched board output pass.

Core synthesis passed: **83,894 LUTs, 69,739 registers, 134 BRAM tiles,
1,194 DSPs**—only two LUTs more than RC4, with no added DSP/BRAM use.
This is an OOC resource result, not routed timing or measured speedup.
