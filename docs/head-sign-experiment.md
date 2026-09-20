# Narrow LM-head sign application

The four-port hybrid accelerator failed detailed placement. Its optimized
hierarchy attributes 33,915 LUTs to the three-port LM head, including about
9,681 LUTs per exact dot engine. This experiment applies the product sign at
17 bits before sign extension and the exponent shift, replacing the wide
315-bit negation. Modulo 2**315 arithmetic is unchanged; all accepted finite
operands fit the signed narrow product. Invalid operands still produce the
existing errors. The three-stage valid pipeline and command cycles are preserved.

All 150 synthetic exact-dot cases pass, including exponent extremes,
subnormals, cancellation, zero, invalid operands and stream/reset checks.
A no-stall 2560-element dot still takes 341 cycles. Isolated synthesis is
running. Resource savings, physical timing, model fixtures, DMA integration
and board acceptance remain unproven. No firmware has been deployed.

Isolated synthesis completes: 8,825 LUTs, 1,104 fabric registers and
158 DSPs. Parallel-head DMA simulation passes; its source-verified receipt
is archived. The earlier 9,681 LUT figure is from integrated optimization,
so a matched isolated baseline is needed for a precise savings claim.
Physical timing and combined fit remain pending.
