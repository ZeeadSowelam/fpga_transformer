# ABI-2 integration status

The production packer can now build the five-trit image:

```bash
.venv/bin/python -m tools.pack_model --abi-version 2 --output build/model-radix3-production
.venv/bin/python -m tools.verify_model --abi-version 2 --output build/model-radix3-production
```

The result is byte-for-byte identical to the independently verified candidate:
1,076,318,208 image bytes, SHA-256
`757310a0169c55a4c42ab3ba96cb7a098cb6be8e4afc6df25d92c39057a6008e`.
All 542 tensors and 2,084,044,800 projection weights match the pinned checkpoint.
The production and candidate manifests also match. Generated layer/model RTL
packages match the shared ABI-2 layout.

`model_spec.layout(abi_version=2)` is now the common layout implementation.
`layer_constants` validates all 30 layers, including padded row strides.
The image-header validator supports separate ABI-1 and ABI-2 magic values.
The C loader's expected magic is generated together with its model ABI and size.
The packer and candidate builder share encoding, while verification still
derives each source column independently of that encoder.

The complete host suite passes 77 tests, including source-plane row ordering,
both header versions, cross-version rejection, layout mutation rejection and
all radix-3 byte encodings. The C model loader passes strict host syntax checks.

The control RTL now uses `matvec_parallel_dma`, selecting radix-3 when the
generated `MODEL_ABI` is 2. Child 0 uses HP1, child 1 uses HP0. It rejects
diagnostic commands while matvec owns these ports and rejects matvec commands
while diagnostics are active. The public AXI-Lite regression passes using the
currently configured ABI 1, including exact int32/BF16 results, counters,
output partition boundaries and LM-head/generation ownership.

## Remaining before a board candidate

The default `MODEL_ABI` in `tools/model_spec.py` is deliberately still 1. The
running board remains RC1. Complete these connected changes next:

1. Update projection board fixture geometry, payload magic/ABI checks and
   expected read counts for row padding and duplicated activation/scale reads.
   Relevant consumers include `tools/matvec_fixtures.py`,
   `tools/board_matvec.py` and the native matvec benchmark.
2. Migrate full-layer fixture regions and reference tests that embed old model,
   KV or scratch addresses. Keep their independent numerical references intact;
   do not merely change expected outputs to match RTL.
3. Select model ABI 2, regenerate model/board/layer constants, and rerun public
   control, actual projection and full-layer numerical simulations with the
   new packing. Update the remaining simulation source lists for the dual engine.
4. Freeze a complete candidate checkout and build the full Vivado design.
   Standalone dual-DMA timing passes at 100 MHz, but full-design fit/timing is
   still unproven.
5. Deploy independent candidate model/firmware assets on Kria. The existing
   performance directory has symlinks into RC1 assets: replace those links
   before installing new images, rather than overwriting their targets.
6. Force full model validation, compare projections/layers/generated tokens
   with the pinned reference and RC1, then measure TTFT/decode on matched
   contexts 8/32/128/512/1024. Continue the remaining performance experiments.

These are integration gates, not completion of PERFORMANCE_GOAL.md. No new
physical inference throughput is claimed yet.
