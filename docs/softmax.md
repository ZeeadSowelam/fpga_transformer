# Softmax implementation

The exponential, softmax and QK-to-probability pipeline are deployed within the
chatbot. A [softmax normalization correction](softmax-normalization.md) is now
under test on the branch; the board still uses direct division per probability.

## Negative FP32 exponential

`rtl/fp32_exp_negative.sv` accepts FP32 `x <= 0`, the domain produced by softmax
max subtraction. It converts `abs(x)` to Q48, computes
`n = floor(abs(x) * log2(e))`, and evaluates `exp(-r)` for
`r = abs(x) - n*ln(2)` with a degree-14 polynomial and a reused integer
multiplier. The final Q48 value is scaled by `2**(-n)` and rounded to FP32 by
the existing rounding primitive. The polynomial is an approximation; sampled
matches do not establish correctly rounded results for every FP32 encoding.

The small constant package is generated with 90-digit Decimal arithmetic and
nearest-even Q48 rounding by `tools.exp_constants`. No host-generated per-row
tables or coefficients are needed. The implementation handles signed zero as
one, negative infinity as zero, and inputs at or below −104 as zero. Positive
nonzero inputs and NaNs produce canonical `0x7fc00000` with `out_error` set.

Input/output use ready/valid handshaking. A result stays stable until accepted.
Reset discards both active calculations and blocked results. There is one
calculation in flight; later softmax control must respect `in_ready`.

```bash
.venv/bin/python -m tools.exp_constants --check
.venv/bin/python -m tools.sim_exp_negative
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -nojournal -nolog \
  -source scripts/probe_synth.tcl -tclargs fp32_exp_negative \
  bitnet_fp32_pkg.sv bitnet_exp_pkg.sv fp32_exp_negative.sv
```

XSim passes 169,359 inputs, including all negative BF16 encodings, random FP32
inputs, neighborhoods of range-reduction boundaries, underflow, invalid inputs,
stalls, and reset. All 169,154 valid inputs match the FP64-exp-derived FP32
reference in this sample (maximum observed error zero ULP). The harness would
reject an observed error above one ULP.

Using these exponentials with the explicit 16-lane FP32 denominator reduction
and FP32 division preserves all 500 checkpoint BF16 probabilities. Synthetic
decode rows also match the pinned CPU probabilities at context 128 (2,560),
512 (10,240), and 4096 (81,920). Those initial normalization checks execute on
the host; full row-engine RTL coverage is described below. The separate
long-context weighted-V mismatch remains unresolved.

Standalone synthesis estimates WNS +5.251 ns at 100 MHz, using 1,125 LUTs,
204 FFs, and 21 DSPs. Full-design routed timing and physical exponential tests
remain pending. Evidence: [exponential results](results/exp-negative-2026-09-11.json).

## Complete row engine

`rtl/softmax_row_engine.sv` accepts a command length of 1–4096, then a scalar
BF16 score stream. Two synchronous block-RAM buffers store the BF16 scores and
FP32 exponentials. The maximum is tracked while loading. A second pass subtracts
the maximum in FP32, computes exponentials, and accumulates lane `index % 16`.
The lanes reduce in stages 8/4/2/1, each pairing the lower and upper halves.
Unused lanes start at zero, including for rows shorter than 16 or partial tails.
The branch computes one rounded FP32 reciprocal of the denominator, multiplies
each exponential by it with FP32 rounding, then rounds to BF16. The previous
direct division per probability differs from the pinned CPU near some BF16
rounding boundaries. The correction preserves six BRAM tiles in standalone
synthesis; routed/physical validation remains pending. See the linked record.

Descriptors and last-marker errors follow the QK engine's conventions. Input
scores must be finite; a non-finite input sets error bit 2 and emits canonical
BF16 NaNs for the entire row after consuming the declared input count. Use the
finite `0xff7f` causal mask. Early/missing last markers set error bit 1 without
changing the row length. Invalid lengths set bit 0 and complete without stream
traffic. Done waits for the final output handshake. Reset discards active or
blocked work; every new row overwrites its live memory range and clears all lanes.

```bash
.venv/bin/python -m tools.sim_softmax
```

XSim passes 182 rows / 103,961 outputs: 100 checkpoint rows (500 probabilities),
60 synthetic decode rows through context 4096, partial lane groups, equal rows,
extreme finite gaps, signed zeros, subnormals, marker errors and the documented
non-finite-input behavior. It also tests invalid lengths, descriptor latching,
backpressure, and reset during loading, exponentiation, division and blocked
output. Standalone synthesis estimates WNS +1.263 ns at 100 MHz, using 3,897
LUTs, 1,026 FFs, six BRAM tiles and 21 DSPs.
Evidence: [row-engine results](results/softmax-row-2026-09-11.json).

## QK-to-probability pipeline

`rtl/attention_probability_engine.sv` starts the QK and softmax engines with one
validated command and streams scores between them internally. The external
inputs remain one Q head and 1–4096 K heads; the output is a BF16 probability
per key. Invalid positions are rejected before either engine starts, so softmax
cannot wait forever on a rejected QK command. Errors are combined, and completion
belongs to the final probability handshake.

```bash
.venv/bin/python -m tools.sim_attention_qk --softmax
```

The combined pipeline passes 18 commands / 8,397 probabilities, including two
full-context rows, checkpoint Q/K inputs, causal masking, separate stream-marker
faults, masked non-finite keys, invalid descriptors, stalls and reset. The QK-only
regression also passes the expanded fixture set. Evidence:
[combined results](results/attention-probability-2026-09-11.json).

Combined standalone synthesis estimates WNS +1.004 ns at 100 MHz, using 8,324
LUTs, 5,513 FFs, six BRAM tiles and 25 DSPs. Full-design routed timing and
physical board validation remain pending.

Weighted V is now implemented separately with the defined FP32 accumulation and
BF16 output boundary; see [weighted V](weighted-v.md). It now consumes this
probability stream in the [attention-head engine](attention-head.md).
Add DDR/control and physical validation next, followed by multi-head sequencing
and the remainder of the layer. The five long-context weighted-V CPU mismatches
remain visible until the chosen arithmetic is validated against the required traces.
