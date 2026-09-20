# DSP mapping for four-port projections

The shared four-port control core exceeds the LUT capacity despite fitting
BRAM. This candidate requests `use_dsp="yes"` on the ternary dot-product's
reduction trees, including the upper reduction. Arithmetic, elastic pipeline
stages and packet/error behavior are unchanged. The request is a synthesis
hint: resource reports must establish whether it actually saves LUTs and
whether the DSP increase remains within the full accelerator budget.

The shared four-port DMA suite passes all 190 commands against independent
checkpoint-derived results, including response faults, drain and reset.
The source-bound receipt is `results/projection-dsp-2026-09-20/dma-results.json`.
Standalone synthesis is starting; timing and full-accelerator fit remain
unverified. No board deployment or chatbot speedup is claimed.
