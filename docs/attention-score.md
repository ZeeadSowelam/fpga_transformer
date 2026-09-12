# Attention score primitive

`rtl/bf16_attention_score.sv` consumes 128 BF16 Q/K element pairs per head.
It computes FP32 products and a serial FP32 sum starting at positive zero,
rounds the dot to BF16, multiplies by FP32 `1/sqrt(128)` (`0x3db504f3`), and
rounds the score to BF16. Multiplication and addition are separate operations;
there is no fused multiply-add or reassociated reduction.

The ready/valid input accepts one pair every two cycles when continuously fed.
Product and accumulation pipelines overlap, with two stages each. The output
exposes both the BF16 dot and scaled score and remains stable under backpressure.
The next head starts after the previous output is accepted.

Head framing follows the count of accepted elements. `in_last` must be asserted
only on element 127. An early or missing marker sets `out_errors[0]` but does not
change the 128-element boundary. `out_errors[1]` reports non-finite operands or
arithmetic results. Reset discards partial heads and blocked outputs, clears
errors and accumulation, and suppresses input/output handshakes while asserted.

Validation:

```bash
.venv/bin/python -m tools.sim_attention_score
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -nojournal -nolog \
  -source scripts/probe_synth.tcl -tclargs bf16_attention_score \
  bitnet_float_pkg.sv bitnet_fp32_pkg.sv bf16_attention_score.sv
```

XSim passes 1,540 heads / 197,120 pairs, including 500 checkpoint QK combinations
whose dot and scaled results also match the pinned PyTorch BF16 matmul. Tests
include finite random inputs, arbitrary BF16 encodings, subnormals, overflow,
NaNs, signed zeros, separate early/missing markers, input/output stalls,
sustained pair throughput, and reset during a partial head and blocked output.
There are 1,022 finite-result heads. Standalone synthesis uses 2,052 LUTs,
249 FFs and four DSPs, with estimated WNS +1.872 ns at 100 MHz.

This is a standalone arithmetic block. It is not connected to DDR/control or
deployed on Kria; the deployed firmware remains the verified RoPE build.
The synthesis estimate does not prove routed full-design timing. Next comes
Q reuse and K-cache streaming, then causal bounds, softmax, weighted V, and
complete layer sequencing. The long-context weighted-V audit limitation remains
separate from this QK result.
