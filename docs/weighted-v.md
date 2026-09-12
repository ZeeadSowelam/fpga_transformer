# Weighted V

**Known correctness failure:** the [context-128 diagnosis](weighted-v-divergence.md)
now reproduces a CPU/RTL weighted-V mismatch at layer 7, position 15, head 10,
element 84. The serial contract below is the currently deployed behavior,
not a claim of complete CPU agreement. Its replacement remains to be validated.

`rtl/attention_weighted_v.sv` computes one 128-element output head from 1–4096
cached V heads and BF16 attention probabilities. For each output dimension it
starts with positive FP32 zero, multiplies each BF16 probability/value pair in
FP32, accumulates in token order with FP32 rounding after every addition, then
rounds the completed sum to BF16. Multiplication and addition are separate;
there is no fused operation or reassociation.

A command supplies `cmd_tokens`. The probability stream carries one BF16 scalar
per token. The V stream carries sixteen 128-bit beats per token. Each probability
is latched before accepting the corresponding V head. Both `last` markers refer
to their entire command streams. The output is sixteen 128-bit BF16 beats, with
`out_last` on the final beat. Done waits for that beat to be accepted.

Product and sum pipelines accept one dimension per cycle while unpacking a
buffered V beat. There are load cycles between beats and pipeline-drain cycles
between tokens. A synchronous BRAM holds the 128 FP32 accumulators. The first
token uses zero instead of stale memory, so no reset-time memory sweep is needed.

Error bits match the other attention streams: bit 0 is an invalid descriptor,
bit 1 is a last-marker error, and bit 2 is non-finite arithmetic or output.
Marker errors do not change the transfer counts. Non-finite arithmetic retains
the FP32 operation's result and canonicalizes NaNs at BF16 output; it does not
silently omit a zero-probability times non-finite value. Reset discards partial
pipeline work and blocked output. A new command loads all probabilities/V data.

```bash
.venv/bin/python -m tools.sim_weighted_v
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -nojournal -nolog \
  -source scripts/probe_synth.tcl -tclargs attention_weighted_v \
  bitnet_float_pkg.sv bitnet_fp32_pkg.sv attention_weighted_v.sv
```

XSim passes 174 commands / 99,494 tokens / 22,272 output elements, including
stream-marker errors, invalid lengths, backpressure, reset recovery, non-finite
values, zero-times-infinity, signed zeros and BF16 output overflow. The numerical
contract matches all 100 captured heads / 12,800 output elements.
The synthetic CPU comparisons also match at contexts 128 and 512. At context
4096, five outputs still differ from the CPU backend, as in the earlier audit.
The test record separates RTL/model correctness from CPU decode equivalence;
it must not be read as universal CPU equivalence or full-model inference proof.
Evidence: [weighted-V results](results/weighted-v-2026-09-11.json).

Standalone synthesis estimates WNS +2.899 ns at 100 MHz, using 1,533 LUTs,
512 FFs, half a BRAM tile, and two DSPs. This is not routed full-design timing
or physical board evidence. These are historical standalone results; the module
is now deployed inside the complete transformer (see
[the current implementation](parallel-lm-head.md)).

The [complete attention-head stream](attention-head.md) now connects this module
to QK/softmax and passes checkpoint intermediate/final comparisons. DDR
addressing, physical validation and multi-head sequencing have since been
integrated. The long-context numerical difference remains open while validating
the required full inference traces.
