# RoPE integration

Operation 5 on the vector DMA path rotates contiguous BF16 Q/K heads in PL.
The input length must be a multiple of 128, from 128 through 3200 elements
(1–25 heads). Position must be 0–4095. Both halves of each head remain in the
normal contiguous layout; the engine pairs elements internally.

Use the vector registers at `0x300`: A is the input address, Y is the output
address, and length counts BF16 elements. B and epsilon are unused by RoPE.
The new position register at `0x340` stores the low 16 bits with normal byte
strobes. All descriptors, including position, are latched on command acceptance.
Write `11` to `0x300` to start operation 5. Capability bit 8 advertises this
operation (the integrated design's mask is `0x1ff`).

A/Y must be 16-byte aligned and fully within reserved DDR. Exact in-place
rotation is supported. Partially overlapping input and output are rejected
because the core buffers one head at a time. Coefficients are computed in PL
and cached for the last position across commands; reset invalidates that cache.

Completion uses the existing vector IRQ bit 4, status at `0x304`, and
acknowledgement at `0x338`. Status contains busy/done in bits 0/1 and DMA errors
above them: descriptor at bit 2, core descriptor at bit 3, input last-marker
at bit 4, non-finite arithmetic at bit 6, AXI read/write at bits 7/8. Results
canonicalize NaNs to `0x7fc0`. Done waits for all read/write responses to drain.
Read and write counters both equal length/8 for successful RoPE commands.
The inverse register returns zero for RoPE.

Validation commands:

```bash
.venv/bin/python -m tools.rope_constants --check
.venv/bin/python -m tools.sim_rope_coefficients
.venv/bin/python -m tools.sim_rope_head
.venv/bin/python -m tools.sim_vector_dma
.venv/bin/python -m tools.sim_dot --control --checkpoint .cache/model/model.safetensors
```

The coefficient, head, DMA, and control simulations pass. Full routed timing
and physical RoPE results are not established yet; the deployed firmware is
still the verified vector-only baseline with capabilities `0xff`.

After a timing-passing build, package, push and deploy using the existing Kria
flow. Run `tools.vector_fixtures` to generate 82 fixture files, then
`tools.kria_control push-vector` and `tools.kria_control vector-test` to compare
DDR results on the board. The fixture header's final 32-bit word now carries
position for operation 5; it remains zero for the existing vector operations.
The PS benchmark rejects RoPE fixtures if capability bit 8 is absent. Resident
normalization tests continue to select only model-weight fixtures.
