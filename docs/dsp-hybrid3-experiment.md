# DSP products and two reduction levels

This variant extends performance-dsp-hybrid by requesting DSP mapping for the
second reduction level as well as products and the first level. Register
boundaries, arithmetic and elastic handshakes are unchanged. It seeks more
LUT savings while keeping combined DSP demand within device capacity.

All 190 four-port shared-quantizer DMA commands pass. Source hashes verified
before archiving the receipt. Isolated synthesis is running; resource fit,
full-layer validation, timing and board performance remain unproven.
