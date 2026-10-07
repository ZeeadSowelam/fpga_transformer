# Exact BF16 partial-product specialization

Base commit `20a7eab`. The new `bf16_mul_partial(a,b)` returns the same
`fp32_partial_t` as `fp32_mul_partial({a,16'd0},{b,16'd0})`, including sign,
effective exponents, subnormals, signed zeros, infinities, and canonical NaN.
Its 8×8 significand product is shifted left by 32 bits within the original
52-bit field. The helper replaces only weighted-V products, QK dot products,
and vector RMS squares. QK scaling by an FP32 constant, vector mixed-FP32
operations, RoPE, and the standalone attention-score engine are unchanged.
No pipeline latency or rounding order changed.

| Bounded verification | Result |
| --- | --- |
| Direct packed-partial equivalence | 85,792 comparisons: all 65,536 normal/subnormal significand pairs, 256 special/boundary pairs, and 20,000 random full-BF16 pairs; pass |
| Weighted-V captured CPU repro | 20 commands × 16 tokens, 2,560 exact outputs, stalls/reset; pass |
| QK engine | 26 commands, 206 scores, max 32 tokens, invalid descriptors, stalls/reset; pass |
| Grouped QK | 38 two-head and 28 four-head commands, max 32 tokens; pass |
| Vector core existing `--quick --no-reference` | 33 commands, 7,248 result beats, includes 2,560/6,912-element rows; pass |

Receipts with source and fixture hashes: [weighted-V](weighted-v-results.json),
[QK](qk-results.json), [grouped 2](grouped-qk-2-results.json),
[grouped 4](grouped-qk-4-results.json), [vector](vector-results.json).
The direct-equivalence test is reproducible with
`python -m tools.sim_bf16_mul_partial`.

Standalone weighted-V synthesis used [this Tcl](probe.tcl), Vivado 2025.2,
two threads, the same xck26-sfvc784-2LV-c part, and a 4 ns clock. Baseline
sources came from `20a7eab`; candidate sources came from this branch.

| Weighted-V OOC, per instance | Baseline | Candidate | Change |
| --- | ---: | ---: | ---: |
| CLB LUT | 4,343 | 3,978 | −365 |
| FF | 3,374 | 3,243 | −131 |
| DSP48E2 | 8 | 0 | −8 |
| RAMB18 | 8 | 8 | 0 |
| Worst unplaced setup slack at 4 ns | −0.377 ns | +0.108 ns | +0.485 ns |

The original two-DSP product cascade is absent in the candidate mapping;
Vivado implemented the small 8×8 products in LUTs, which also reduced total
LUT use here. The worst OOC path in both versions is weighted-V sum-round
logic, not its multiplier. The OOC result is **synthesized and unplaced**,
so its slack is only a comparison, not evidence of 250 MHz routed closure.
[Baseline](baseline/paths.rpt) and [candidate](candidate/paths.rpt) path,
utilization, and timing reports are archived in their respective folders.

The triggering full-design report is a **fully placed** checkpoint at 4 ns,
not a final route: [worst-path excerpt](placed-critical-excerpt.rpt) records
−1.230 ns from weighted-V `word_reg[12]` to `product_round_reg`, with 5.156 ns
data delay, 11 logic levels, and the two-DSP cascade. The
[source-family list](placed-source-families.tsv) also shows reset, counters,
control, RMS alignment, and other arithmetic paths; fixing this product
alone does not establish whole-design timing. Parent-reported merged-head
placement was 100,681 LUT, 81,747 FF, 136 BRAM, 646 DSP, with post-physopt
WNS −1.169 ns and initial-route WNS −1.142 ns. No candidate full synthesis,
placement, route, bitstream, or board run was made.

Candidate RTL SHA-256: package `574ac55a27edd4f2bf46977da85203b7989ef94ba73a13eb246e358a81dabb90`,
QK `c84c715ac760f6c5f5e839d3288ac220b83c11630a75eed3abd2b4abdbae5430`,
weighted-V `3d45108feb44f37ee95eddc4d7413b3c546019df91a33a725be7fe74c034def9`,
vector `aeb331c627e172276aea2fbb751c7cbc5baf41a788f595131cf1dd219172ab36`.
