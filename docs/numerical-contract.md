# BF16 numerical contract and layer reference

The checkpoint's offline `AutoBitLinear` rounds dequantized activations to BF16
**before** the ternary dot product. Moving the activation scale after an int8 dot
changes results. The checkpoint `weight_scale` then multiplies the BF16 linear
output, with another BF16 rounding boundary. These operations come from the
[pinned quantization source](https://github.com/huggingface/transformers/blob/096f25ae1f501a084d8ff2dcaf25fbc2bd60eba4/src/transformers/integrations/bitnet.py).

For each token vector `x`, the CPU reference evaluates:

```text
m = max(abs(FP32(x)), 1e-5)
s = FP32(FP32(1 / m) * 127)
q = clamp(round_nearest_even(FP32(x) * s), -128, 127)
a = BF16(FP32(q / s))
linear = BF16(ternary_matrix @ a)
output = BF16(linear * BF16(weight_scale))
```

The reciprocal followed by multiplication reproduces eager PyTorch's scalar
division dispatch; replacing it with one FP32 division can change scale bits.
The compiled quantization path also passes the recorded layer vectors. BF16
casts use round to nearest, ties to even. `tools/numerical.py` makes these
boundaries explicit and provides the candidate integer projection calculation.

## Exact representation of the dequantized vector

For finite normal nonzero `a`, the quantization levels span at most a factor of
128. Their BF16 exponents differ by at most seven. Let `E` be the largest biased
BF16 exponent in the vector, and let each element have biased exponent `e`,
seven fraction bits `f`, and sign `sign`. Then:

```text
c = sign * (128 + f) * 2**(e - E + 7)
a = c * 2**(E - 141)
```

The signed coefficient `c` fits int16 (magnitude at most 32640). All coefficients
share the same power of two. Signed zeros map to integer zero; an all-zero
vector uses shift zero. At the maximum 6912 input columns, the worst sum
magnitude is 225607680, safely within int32. The candidate projection computes
the exact int32 ternary sum, converts it to FP32, applies the shared power of
two, rounds to BF16, multiplies by the checkpoint scale and rounds to BF16 again.

This representation preserves each accepted activation exactly. It does not
prove identical accumulation to every floating-point backend: FP32 reduction
order and intermediate rounding can differ from an exact integer sum. The
recorded bitwise matches cover the specified CPU reference and vectors.
[PyTorch documents backend and reduction-order differences](https://docs.pytorch.org/docs/main/notes/numerical_accuracy.html).
Subnormal nonzero BF16 values, nonfinite values, and exponent windows wider than
seven are rejected by the converter. Broader exceptional-value handling remains
part of the future quantizer integration.

## Reference execution and captured intermediates

`tools/fetch_reference.py` verifies five upstream files against immutable paths,
sizes and hashes in `model/source.lock.json`. `tools/reference_oracle.py` extracts
selected original definitions with Python AST. It preserves their numerical
bodies, adapts import/decorator plumbing, replaces the training checkpointing
base with `nn.Module`, and supplies default RoPE and squared ReLU dispatch.
The default removes compilation decorators; `--compiled` retains the original
`torch.compile` decorators. This is an inference-only CPU oracle with eager
attention, not a replacement for the full Transformers package.

`tools/layer_reference.py` verifies the checkpoint hash, loads actual BF16
embeddings/norms/scales and ternary weights, and executes the original decoder
layer. It records normalization and projection inputs/outputs, squared ReLU,
RoPE sine/cosine, attention probabilities, and final layer output as BF16 bits
in `layer_vectors.npz`. Each projection also records int8 quantization levels,
FP32 scale, int16 coefficients, shared shift, and int32 row sums. Original
`AutoBitLinear` outputs are compared with the separate integer calculation.

The oracle uses PyTorch `2.8.0+cpu`, one CPU thread, and disables denormal flushing.
Default tokens are `[128000, 9906, 11, 1917, 0]` with a causal attention mask.
`--layer N` selects an isolated layer fed directly from embeddings; it does not
execute preceding layers or test cached autoregressive decoding.

```bash
.venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
.venv/bin/python -m tools.fetch_reference
.venv/bin/python -m unittest discover -s tests -v
.venv/bin/python -m tools.layer_reference
.venv/bin/python -m tools.layer_reference --tokens 128000 --output build/reference/layer0_single
.venv/bin/python -m tools.layer_reference --compiled --output build/reference/layer0_compiled
```

The optional compiled run needs a C++ compiler and matching Python development
headers. On the development host, the Ubuntu Python 3.12 development package was
extracted under `.cache/python-dev` without installing it into the host system.
That run used:

```bash
CPLUS_INCLUDE_PATH="$PWD/.cache/python-dev/usr/include/python3.12:$PWD/.cache/python-dev/usr/include" \
TORCHINDUCTOR_CACHE_DIR="$PWD/.cache/torchinductor" \
.venv/bin/python -m tools.layer_reference --compiled --output build/reference/layer0_compiled
```

## Verification on 2026-09-09

| Layer-0 input / quantization execution | Projection outputs | Shared-coefficient mismatches | Int8 dot with later scaling mismatches |
| --- | ---: | ---: | ---: |
| Five tokens / eager | 113920 | 0 | 35869 |
| Five tokens / compiled | 113920 | 0 | 35869 |
| One token / eager | 22784 | 0 | 7541 |

All runs also have zero activation-quantization mismatches. The nine Python
tests pass, including BF16 rounding boundaries and exact reconstruction of
4,751,358 finite quantized/dequantized values across BF16 scales. These results
validate the representation and projection calculation; they are not a hardware
layer comparison or an end-to-end model accuracy result.

`rtl/bf16_to_shared.sv` implements one elastic conversion stage. It accepts an
element and its vector's maximum exponent, and returns an int16 coefficient
with an error flag. Invalid inputs return zero plus error. Simulation checks
655360 cases covering every BF16 encoding across ten exponent-window choices,
input/output stalls, held output stability, and reset recovery.

```bash
.venv/bin/python -m tools.sim_shared
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -source scripts/synth_shared.tcl -log build/synth_shared.log -journal build/synth_shared.jou
```

The registered timing fixture routes on K26 at 200 MHz with WNS +2.654 ns,
WHS +0.046 ns and zero unconstrained internal endpoints. It uses 42 LUTs and
64 FFs total, including 46 boundary fixture FFs; no DSP or RAM. Only the fixture's
external ports are false-pathed. The fixture is not a functional stream adapter.
See the [result and provenance record](results/numerical-2026-09-09.json).

The deployed DDR matrix engine accepts original BF16 activations as well as int8
or int16 coefficients. Its [activation quantizer](activation-quantizer.md) computes
absmax, the FP32 scale, quantized levels and shared coefficients in PL. It uses
coefficient ROMs directly; the standalone BF16-to-coefficient converter above is
retained as a verified arithmetic primitive. All 113,920 five-token reference
projection outputs match bitwise on hardware with original BF16 inputs; see
[matrix bring-up](matvec-bringup.md). Next steps are normalization and the rest
of the layer. A complete PL layer and full-model inference remain unimplemented.

## Projection output scaling RTL

`bf16_projection_scale.sv` implements four elastic stages: int32-to-FP32,
power-of-two scaling followed by BF16 rounding, an exact BF16 significand
product, and BF16 product rounding. Every stage preserves the row's last/error
tags under backpressure. The incoming error or a nonfinite operand/result marks
the output erroneous; the arithmetic still emits its IEEE value, with NaNs
canonicalized to `0x7fc0`. Signed zero and gradual underflow are preserved.

The initial FP32 cast must precede the BF16 cast. For example, integer 16842753
rounds to FP32 16842752, then to BF16 `0x4b80`; direct integer-to-BF16 rounding
would produce `0x4b81`. A dedicated hardware fixture targets this distinction.
`bitnet_float_pkg.sv` provides bounded significand rounding and conversion
functions; `scale_integer_fp32` accepts only the normal-or-zero output of the
integer conversion, not arbitrary FP32 subnormal inputs.

`bf16_mul.sv` also operates independently as a two-stage stream. Its exact
product has at most sixteen significant bits. At BF16 rounding thresholds,
including the smallest subnormal half-step, those bits remain representable in
FP32. Thus its direct BF16 product rounding preserves the result of multiplying
BF16 operands in FP32 and then rounding to BF16. Simulation compares against
NumPy FP32 arithmetic over 1,707,328 pairs: every BF16 encoding against 23
boundary/special/sign patterns plus 200,000 random pairs.

The combined output stage passes 502,269 cases, including all 113,920 captured
BF16 layer projection outputs, integer conversion ties, the full signed 9-bit
shift range, overflow, subnormals, signed zero, special values, backpressure,
sideband errors, and reset recovery.

```bash
.venv/bin/python -m tools.sim_scale --multiply
.venv/bin/python -m tools.sim_scale --reference build/reference/layer0
```

Matrix format bit 1 selects this stage and BF16 result packing. Quantization,
coefficient generation and the shared exponent still come from the host. This
does not implement the BF16 activation-input half of an `AutoBitLinear` layer.
