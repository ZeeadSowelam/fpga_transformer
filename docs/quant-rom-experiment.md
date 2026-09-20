# Quantization ROM storage experiment

The coefficient ROM has 16,512 entries: 128 ordinary banks of 128 entries,
plus one 128-entry floor-regime bank. The replicated projection synthesis
maps each original ROM to 15 RAMB36 blocks. This experiment separates the
ordinary 16K entries into block ROM and the final bank into distributed ROM.
Both initialize from the unchanged `quant_coeff.mem`; no numerical table,
scale, address validation or pipeline stage is changed.

Element simulation passes 2,319,576 independent cases, including 111,360
checkpoint-reference elements, with backpressure, tags and reset. Vector
simulation passes 54 cases containing 153,664 elements (35 reference vectors),
including invalid dimensions and reset during load/output. Source-bound
receipts are in `results/quant-rom-2026-09-20/`.

```bash
.venv/bin/python -m tools.sim_quant --reference build/reference/layer0
.venv/bin/python -m tools.sim_quant --vector --reference build/reference/layer0
```

A four-port projection synthesis is running to measure actual BRAM/LUT cost.
The expected reduction is not yet established by a completed report. Full
DMA/layer validation and physical timing are still required before adopting
the split ROM in a hardware candidate. This alone may not make the complete
four-port accelerator fit; shared activation preparation/storage remains a
separate opportunity.
