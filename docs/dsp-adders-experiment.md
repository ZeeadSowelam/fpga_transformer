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
