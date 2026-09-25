# RC3 focused timing repair

The initial combined-width build failed its final acceptance gate: setup
WNS -0.067 ns, hold +0.010 ns. It must not be deployed.

Two failing setup endpoints motivate this single focused repair:
- Head partition setup (-0.067 ns): validate the full descriptor, then register
  bounded row arithmetic across two setup cycles before launching children.
- Weighted-V merge (-0.013 ns): reuse the drained normal pipeline's operand
  registers and FP32 adder for block merging, preserving arithmetic order.

Source-bound quick checks in `results/timing-repair-2026-09-25/` passed 186
partition commands across 2/3/4 ports and nine weighted-V commands (1,560 tokens,
1,152 outputs). Coverage includes descriptor bounds, overlap, setup resets,
511/512/513-token block boundaries, stalls and error handling.

Core synthesis completed at 95,167 LUTs, 54,651 registers, 134 BRAM tiles
and 1,197 DSPs: 3,966 fewer LUTs than the initial candidate. Full-chip
placement, routing and board performance remain unverified. Build with
`vivado -mode batch -source scripts/build_control.tcl`; deploy only after its
setup/hold acceptance gate passes. Compare matched RC2 chat outputs and speed.
If this repair fails, park the candidate instead of extending the repair loop.

Placement passed at 100,110 LUTs (85.48%), 134 BRAM tiles and 1,197 DSPs.
This leaves 17,010 LUTs; the isolated two-engine QK estimate adds 9,736,
so QK widening is plausible as a separate trial, not a proven fit. Routing
and setup/hold acceptance remain pending. Placed utilization is archived
beside the synthesis evidence.
