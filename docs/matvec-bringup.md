# DDR matrix-vector computation

Physical KV260 verification passes all 47 fixtures and 136,719 output rows,
including 113,920 int16-coefficient sums from the five-token BF16 layer reference.
Those complete layer-0 projections sustain 5.926–6.015 billion terms/s at 100 MHz,
with zero measured compute backpressure. The design closes timing with WNS
+2.109 ns and WHS +0.011 ns, using 8466 LUTs, 7150 FFs, 14.5 BRAM tiles and one
DSP for dimension sizing. Measurements, fixtures and artifact/source hashes are
tracked in [the int16 result record](results/matvec-int16-2026-09-09.json).
The [initial int8 results](results/matvec-2026-09-08.json) remain available.

`ternary_matvec.sv` caches a signed int8 or int16 activation vector in block RAM and consumes
row-major ternary weights at 64 terms per clock. Each 128-bit weight beat holds
64 two-bit codes. Code 0/1/2 means -1/0/+1; code 3 contributes zero and marks
the operation erroneous. The core emits signed int32 sums, one per output row.
The input vector is loaded once and reused for every row.
Int8 input beats are sign-extended during loading. Both formats share the same
1024-bit cache words (64 int16 coefficients) and arithmetic core; there is no
second matrix engine. Int16 inputs use little-endian two's-complement storage.

The synchronous cache read and its weight beat share an elastic pipeline stage.
This preserves operand pairing under backpressure and lets the arithmetic tree
consume one beat per cycle. Columns must be a nonzero multiple of 64; rows may
be any nonzero count through the model's FFN dimension. All seven target-model
ternary projection shapes fit these bounds.

`matvec_dma.sv` reads the activation vector and matrix through an ordered AXI
reader, feeds the core, packs four row results into each 128-bit output beat,
and writes them through an independent AXI writer. Unused words in the final
output beat are zero. Completion waits for the core and every write response.
Errors are sticky for the command; known traffic drains after a reported error.
An absent response requires resetting the accelerator and fabric together.

All three buffers must be aligned to 16 bytes and contained in the reserved DDR
region. The output buffer, including padding, must not overlap either input.
Bounds are checked before any AXI traffic. Arguments latch at command acceptance.
The activation span is `columns` bytes in int8 mode or `2*columns` in int16 mode;
this span is used for both address validation and read length.
The deployed interface uses HP1; the independent DDR diagnostic uses HP0.

## Verification and deployment

Install the optional [CPU reference dependencies](numerical-contract.md) before
generating the BF16 trace and shared-coefficient fixtures below.

```bash
.venv/bin/python -m tools.sim_matvec --checkpoint .cache/model/model.safetensors
.venv/bin/python -m tools.sim_matvec --dma --checkpoint .cache/model/model.safetensors
.venv/bin/python -m tools.sim_dot --control --checkpoint .cache/model/model.safetensors
.venv/bin/python -m tools.layer_reference
.venv/bin/python -m tools.matvec_fixtures --reference build/reference/layer0
python3 scripts/sv_wrapper.py --no-project rtl/bitnet_control.sv
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -source scripts/build_control.tcl -log build/control-build.log -journal build/control-build.jou
python3 -m tools.package_control
python3 -m tools.kria_control push
python3 -m tools.kria_control push-matvec
python3 -m tools.kria_control deploy
python3 -m tools.kria_control matvec-test
```

The core simulation checks 34 matrices, selected rows spanning all four source
packing planes for each layer-0 projection, int8/int16 extremes, invalid codes,
activation/weight last flags, backpressure, and reset recovery. The DMA simulation
checks 47 commands, including output padding/canaries, overlapping/out-of-range
buffers, response errors, and reset while AXI requests are outstanding. The
AXI-Lite integration test exercises a 5x2560 matrix in both formats and its
IRQ/counter interface. It checks byte strobes on the format register and changes
the format after submission to verify that active commands retain their mode.

Hardware fixtures use all rows of all seven layer-0 matrices. The matrices sent
to PL are extracted from the packed model image, with each tensor hash verified.
Expected results come independently from the pinned original checkpoint's four
output-row planes and int32 arithmetic. With `--reference`, the generator verifies
the reference trace's checksum/provenance, reconstructs each projection from its
captured BF16 input and original checkpoint weights, and checks both int32 sums
and BF16 outputs before emitting int16 coefficient fixtures. All seven projections
for all five tokens are included. Five additional fixtures cover partial output
beats, -128/-32768 negation, the 6912-column accumulation bound, and invalid trits.
Together they check 136,719 rows. Without `--reference`, twelve integer fixtures
are produced, covering 22,799 rows.

Fixture ABI 2 uses the eight-byte magic `BNTMVM2` followed by NUL, then six
little-endian uint32 fields: columns, rows, activation bytes, weight bytes,
expected errors, and format (0=int8, 1=int16). Activation bytes, packed weights,
and one int32 expected result per row follow the 32-byte header. Fixture ABI is
separate from the unchanged register ABI and model-image ABI.

`board_matvec.py` verifies transferred fixture hashes before running the C
application. `matvec_bench` checks the live no-map reservation and System RAM
exclusion, takes the shared exclusive UIO lock, and places all test buffers in
scratch. It checks every row against its reference, padding, canaries, errors,
beat counts and interrupts. The host copies results to
`build/board/matvec-results.json`. Each record includes full-operation cycles,
read/write beats, memory wait, compute backpressure and host elapsed time.
`Gterms_s` is the number of integer dot-product terms divided by PL elapsed time;
it excludes loading fixture data from the host into scratch.

These outputs are integer accumulators. Quantization and shared-coefficient
construction for these fixtures happen on the host; BF16 output scaling is not
performed by this firmware. The full model still requires activation
quantization, BF16 scale application, normalization, attention, residual/FFN
operations, layer sequencing, KV/context handling and the PS chatbot.

## Matrix registers

Offsets are relative to the existing 64 KiB AXI-Lite aperture. Capability bit 3
advertises matrix DMA; capability bit 4 advertises int16 coefficients. Register
ABI remains 1, with reset selecting the original int8 mode.
IRQ-enable/status bit 3 is its sticky completion source.

| Offset | Meaning |
| --- | --- |
| `0x200` | Write bit 0 to submit; busy submission returns SLVERR |
| `0x204` | Bit 0 busy, bit 1 done, bits 8:2 error field |
| `0x208`, `0x20c` | Activation address, low 32 and high 8 bits |
| `0x210`, `0x214` | Weight address, low 32 and high 8 bits |
| `0x218`, `0x21c` | Result address, low 32 and high 8 bits |
| `0x220` | Rows in bits 31:16, columns in bits 15:0 |
| `0x224` | Full operation cycles |
| `0x228`, `0x22c` | Read and write 128-bit beats |
| `0x230` | Read cycles with outstanding requests and no valid data |
| `0x234` | Weight-valid cycles blocked by the compute core |
| `0x238` | Write bit 0 to acknowledge completion |
| `0x23c` | Read/write bit 0: 0=int8, 1=int16; other bits read zero and are ignored |

The error field's bits are: 0 invalid command/buffer overlap, 1 AXI read,
2 AXI write, 3 core dimensions, 4 activation length marker, 5 weight length
marker, 6 invalid trit. Discard results when any error is set. Acknowledgement
clears done; the next command clears errors and counters.
