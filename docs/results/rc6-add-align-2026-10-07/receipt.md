# RC6 FP32 add order/align pipeline split

Base: `3718a71`. This change registers `fp32_order_add` before `fp32_align_add` in the RMS reducer and RoPE pair. These two package functions compose the former `fp32_prepare_add` exactly. The RMS body carries its valid/destination tag through one additional stage; serial additions use one new `ALIGN` state. RoPE carries valid/last through one additional globally stalled stage. No arithmetic order, round function, or input initiation interval changed.

Motivation: the prior placed source-family report at `docs/results/rc6-issue-round-2026-10-07/postphys-probe/source-families.tsv` identified RoPE `rounded_reg` to `sum_aligned_reg` at −0.829 ns and reducer `operand_a_reg` to `aligned_reg` at −0.803 ns (4 ns target). These are *prior* placement paths; this branch has no synthesis or timing result.

| Bounded validation | Result |
| --- | --- |
| `tools/sim_cascade_sum.py --quick` | PASS, 14 bit-exact pinned Torch reductions, including 2560/6912 elements, tails, zero and constant vectors, stalls and reset |
| `tools/sim_cascade_body_ii.py` | PASS, two 512-beat BODY chunks, II=1; candidate 1932 busy cycles, flush gap 230 cycles |
| `tools/sim_vector.py --quick --no-reference` | PASS, 33 commands, 7248 result beats, full 2560/6912 element widths |
| `tools/sim_rope.py --quick` | PASS, 512 independently calculated BF16 pairs, random source/output stalls, last markers and reset |

Measured reducer command cycles using the same 14-case vector file and existing testbench, with baseline RTL obtained read-only via `git show 3718a71:rtl/fp32_cascade_sum.sv` in a temporary simulation directory:

| Elements | Baseline | Candidate | Extra |
| ---: | ---: | ---: | ---: |
| 8 | 432 | 504 | 72 |
| 512 | 1903 | 2000 | 97 |
| 2560 | 7652 | 7881 | 229 |
| 6912 random | 20379 | 20873 | 494 |

The new serial `ALIGN` state costs one cycle for each serial addition, including flush/merge/combine/final sum and the short tail. The body still accepts one beat per cycle between 512-element flushes; its drain adds one cycle per chunk. A single-beat, always-ready RoPE simulation with the same temporary testbench measured input handshake to output handshake at 13 baseline cycles versus 14 candidate cycles. The 512-pair test confirms backpressure retains exact results and markers.

SHA-256 of base RTL: `fp32_cascade_sum.sv` `87049af853cf15a75af8447b268835c76d9b69aa8ac87874cf8f236af6bf23e3`; `bf16_rope_pair.sv` `c5f2d2626f70794c8204cabd3c2d0070be083c36d2c300b35fec362f17b52cf5`.

SHA-256 of tested candidate sources: `fp32_cascade_sum.sv` `4f2136f36d96776f55519fe7320499a2b5238aec7c23377809ea2b5e63919e45`; `bf16_rope_pair.sv` `b6c646636c0587e55ab9979a6bc0b3647d6d6329852324a4cf77a5ddfffcf365`; `sim_rope.py` `621f2aa84271c577bcb3f7a59b75642a42a89a216e5f657d3174b5d12216c378`; shared FP32 package `574ac55a27edd4f2bf46977da85203b7989ef94ba73a13eb246e358a81dabb90`.
