# Signed-column exact LM-head accumulation

The narrow-sign variant saves only 472 LUTs per dot. This alternative keeps
shifted magnitudes unsigned and adds or subtracts each 32-bit column directly
into signed DSP accumulators. It eliminates the 315-bit product negation and
sign-expanded shift. Signed carry/borrow propagation during folding preserves
the exact 315-bit result. Accumulators grow from 42 bits per lane to 45 bits
for eight lanes, sufficient for 320 beats of 32-bit unsigned magnitudes per
lane. The final signed carry is 13 bits. No precision or operand-range change.

All 564 exact-dot cases pass, including 414 checkpoint-derived cases,
subnormals, extremes, cancellation, faults and stalls. Full-length latency
remains 341 cycles. Synthesis, DMA validation and routing remain pending;
no resource savings or board speedup is claimed yet.

All 58 parallel-head DMA commands pass, including five checkpoint-backed
commands, packed logits, argmax, stalls, fault draining and descriptor
boundaries. Source hashes match; synthesis is still running.
