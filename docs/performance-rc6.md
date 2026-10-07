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

Accepted board remains RC5. No RC6 board-throughput claim yet.

**Selected next build: `performance-rc6-head-merged` at 250 MHz.** Exact short
head engine/DMA/continuous-stream tests pass. Merged ping-pong LUTRAM stores
two rows while seven shared tree adders finalize columns; input remains II=1.
Standalone per-head synthesis uses 6,636 LUT, 3,051 FF and 15 DSP (versus
6,401/5,845/94 for bank-valid). The four-head estimate trades +940 LUT for
11,176 fewer FF and 316 fewer DSP to reduce routing pressure. Full synthesis
must establish integrated fit; implementation and board gain remain unverified.
The separate-bank prototype `6275992` is parked for excessive LUT cost.
The bank-valid 200 MHz route is still running after congestion-driven setup
misses; preserve its final evidence. The earlier 250 MHz scale-only candidate
passed synthesis but has not started implementation.

**Next clock trial: `performance-rc6-250`**, based on the bank-valid candidate
plus exact single-DSP QK scaling (`dc98f86`). PL and all four HP interfaces target
250 MHz (16 GB/s aggregate raw interface capacity). One synthesis worker may
run alongside the 200 MHz candidate's routing; implementation follows its board
evaluation. Generated PL/PS clock constants agree. No routed timing or board
acceptance is claimed. At 250 MHz, the existing 5%-period setup allowance is
**0.20 ns maximum**, with nonnegative hold/pulse slack and exact board validation.

**Active build: `performance-rc6-bank-valid`**, full synthesis and implementation
in one run. It combines four-port streaming head, pipelined RMS, banked integer
accumulation, six-row QK, registered winner selection, compact per-bin valid
bits, and registered passive HP telemetry with an 8-bit burst tracker.

Exact bounded tests pass. The valid-bit dot probe saves 577 LUTs and 1,290 FFs
per head versus epoch tags, retaining 94 DSPs; standalone timing is only an
estimate. Monitor/MMIO tests confirm the delayed samples preserve window counts;
final counts and drain flags settle within two clocks after activity ends.

Older RMS and head-select routing trials were deliberately stopped after
critical-path evidence identified changes now included here. Their intermediate
reports are retained; neither trial was deployed. Keep current build inputs
frozen. After acceptable final timing: exact board fixtures, 8/32-input-token
profiles and HP telemetry. Choose further clock/compute changes from measured
bottlenecks; preserve RC5 rollback and the unchanged 75% goal.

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
