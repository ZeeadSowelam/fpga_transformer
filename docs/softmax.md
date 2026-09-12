# Softmax implementation

The exponential primitive is implemented and independently tested. The complete
softmax row engine is not yet implemented or deployed.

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
512 (10,240), and 4096 (81,920). These normalization checks execute on the host;
they do not establish that a hardware softmax engine exists. The separate
long-context weighted-V mismatch remains unresolved.

Standalone synthesis estimates WNS +5.251 ns at 100 MHz, using 1,125 LUTs,
204 FFs, and 21 DSPs. Full-design routed timing and physical exponential tests
remain pending. Evidence: [exponential results](results/exp-negative-2026-09-11.json).

## Next implementation

Add a 1–4096-element score-row buffer and FP32 maximum tracking. Replay scores
through FP32 subtraction and the exponential primitive, store FP32
exponentials, and accumulate the denominator into 16 interleaved FP32 lanes.
Reduce lanes with the explicit half-to-half tree, divide each stored
exponential by the total, and round each probability to BF16. Verify partial
rows, zero/equal scores, extreme gaps, error propagation, backpressure, and
reset before connecting it to the QK stream engine. Weighted V and DDR/cache
sequencing follow that integration.
