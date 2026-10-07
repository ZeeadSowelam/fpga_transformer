# RC6: memory-fed decode

Base: accepted RC5 `f22925a`; branch `performance-rc6`. Preserve RC5 and RC4
installations and bitstreams. Main stays stable.

## Goal and evidence

Reach **at least 75% of the user's 19 GB/s DDR reference: 14.25 GB/s**,
with a substantial measured tok/s gain and correct output. Report whole-decode
useful weight bytes/time, observed HP read/write traffic, and active-port
utilization separately. HP transfers are not physical DDR command counters;
extra/redundant traffic must not be used to inflate the useful-throughput result.

RC5: 6.611 / 5.530 tok/s at 8 / 32 input tokens. Each decode reads
1,074,216,960 useful weight bytes: about 7.10 GB/s at context 8, before KV
and auxiliary transfers. The 75% target is **not achieved**. Four 128-bit
ports at 200 MHz have only 12.8 GB/s raw capacity; higher interface throughput
is necessary even with perfect compute. At 250 MHz, their ceiling is 16 GB/s.

## Architecture sequence

- Give LM head all four HP ports while it owns memory; retain exact arithmetic.
  Add passive per-port traffic/backpressure counters over generation commands.
- Remove head row-finalization bubbles with overlapped accumulation/finalization
  if measured stalls justify it; buffer memory returns where this hides gaps.
- Localize high-fanout controls, pipeline critical paths, and raise frequency
  toward 250 MHz or higher as fit/timing allow. Evaluate width and FMAX together.
- Pipeline RMS cascade additions across its existing 32 independent lanes
  (currently serialized); preserve per-lane FP order and flush boundaries.
- Pipeline serialized attention work; preserve FP operation order. Use measured
  stage/port stalls to choose QK, softmax or weighted-V changes.
- Compare useful throughput and exact outputs against RC5 after each candidate.
  A faster intermediate candidate is progress, not completion of the 75% goal.

## Lean execution

Use bounded protocol/arithmetic checks, then FPGA debugging. **At most 32 input
tokens**, no long simulations or long-context tests. One focused repair per
losing experiment before changing approach; preserve receipts and failed trials.
Root owns architecture; Sol high handles chosen heavy RTL; Luna high handles
scripts, verification and bounded evidence audits. No speculative worker sprawl.

Keep the explicit setup allowance (0.25 ns at 200 MHz) and nonnegative
hold/pulse-width requirements. Reassess the bound before raising frequency;
never call a negative-setup build timing-closed. Board correctness is not
temperature qualification. Keep the working Vivado project and source hashes.

## Current work

Accepted board remains RC5. No RC6 board speed or DDR-utilization claim yet.

- Streaming four-port head + RMS (`performance-rc6-rms-pipeline`) was parked
  after its first complete routing iteration reported -1.516 ns setup slack,
  outside the allowed margin. This is an intermediate result; no acceptance.
  The known serial head-winner chain is fixed in the next candidate.
- Banked head passed full synthesis, reducing core DSP use by 256 to 964.
- Six-row QK preserves exact order and reduces matched 32-token engine cycles
  13,399 to 5,706. Combined core: 98,749 LUT, 89,186 FF, 136 BRAM, 964 DSP;
  full synthesis passed on `performance-rc6-qk-six`.
- **Next candidate: `performance-rc6-head-select`** combines those changes with
  registered pairwise winner selection. Exact 2/3/4-port tests pass; standalone
  estimated setup improves +0.090 to +1.505 ns, not routed proof. Full synthesis passed; implementation
  is running. The core-only `system_control_0` report records 98,781 LUT,
  89,284 FF, 136 BRAM, and 964 DSP; versus QK-six this is +32 LUT and +98 FF.
  Core fit is established by this report, while full-design synthesis remains
  in progress. No final routed timing or board result is claimed.

Keep running build inputs frozen. Route the combined corrected candidate after
full synthesis passes; implementation is already queued, with only one router at a time. Then exact board fixtures,
8/32-input-token profiles and HP telemetry; use measured remaining bottlenecks
to choose the next clock/compute change. Preserve RC5 rollback.

## Measurement commands

Use `tools.generation_profile --contexts 8 32 --decode-tokens 8 --repeats 2
--stage-sampling` on the board after exact fixture checks. Copy its JSON and run:

```bash
.venv/bin/python -m tools.generation_bandwidth_report build/board/rc6-profile.json \
  --output build/board/rc6-bandwidth.json
```

New firmware capability bit 15 exposes read-only HP telemetry: magic at 0x900,
window cycles at 0x904, overflow/protocol flags at 0x908; four port blocks at
0x920 + 0x20*p contain read beats, write beats, read backpressure, outstanding
read/no-data cycles and address stalls (32-bit fields, offsets 0/4/8/12/16).
Counters reset on accepted generation command, cover all busy cycles, saturate
and freeze when done. Old firmware is never probed at unsupported addresses.
The report rejects incomplete or inconsistent counters; `passed` means valid
measurement, **not achievement of the 75% goal**.
