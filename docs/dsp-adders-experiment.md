# DSP adders with LUT sign selection

This variant starts from the registered binary reduction in performance-dsp-pipeline.
That design passes dot and four-port DMA correctness but uses 800 projection
DSPs, too many when combined with the rest of the accelerator.

Only reduction levels above the signed-term input stage force DSP use here.
The input stage explicitly requests LUT implementation. Arithmetic, register
boundaries, valid/ready flow and reset behavior are unchanged. Synthesis must
establish the resource savings; neither fit nor timing is assumed.

Four-port DMA validation and isolated synthesis are running. Full-layer tests,
physical timing, full-chip integration and board performance remain pending.

The four-port shared-quantizer DMA test passes all 190 commands, including
CPU-reference sums, padding, canaries, bounds, faults and reset. All receipt
source hashes verified. Synthesis resources and timing remain pending.

Source-verified synthesis completes: 30,935 LUTs, 19,068 fabric registers,
100 BRAM tiles, 248 DSPs. Compared with forcing DSPs at every stage, this
saves 552 DSPs at a cost of 2,236 LUTs. Full-chip LUT fit remains tight and
unproven; isolated routing and a fresh full-layer check are next.
