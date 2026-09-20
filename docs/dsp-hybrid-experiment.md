# DSP products with LUT upper reduction

The all-DSP-products projection saves 8,199 LUTs versus selective adders but
its 784 DSPs predict excessive full-chip use. This variant preserves every
elastic stage and exact arithmetic, while requesting DSPs for products and
first-level additions only. Smaller upper levels request LUT implementation.
Actual synthesis must establish the LUT/DSP tradeoff; no fit is assumed.

All 190 four-port shared-quantizer DMA commands pass, with independent sums,
padding, canaries, bounds, errors and reset. Sources were verified before
archiving the receipt. Isolated synthesis is running. Full-layer validation,
physical timing, full-chip fit, and board performance remain pending.
