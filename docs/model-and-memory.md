# Model contract and DDR ABI v1

The authoritative model is pinned to revision
`04c3b9ad9361b824064a1f25ea60a8be9599b127`. The checkpoint recommends Transformers
revision `096f25ae1f501a084d8ff2dcaf25fbc2bd60eba4`; inspect that implementation
when resolving numerical questions, especially `AutoBitLinear` versus `BitLinear`.

## Audited architecture

| Property | Target |
| --- | --- |
| Layers / hidden / FFN | 30 / 2560 / 6912 |
| Query heads / KV heads / head width | 20 / 5 / 128 |
| Vocabulary / context | 128256 / 4096 |
| Token transport | uint32; 17 significant bits required |
| FFN activation | squared ReLU |
| Normalization epsilon / RoPE theta | 1e-5 / 500000 |
| Embedding and LM head | Tied, BF16, `[128256, 2560]` |
| Projection weights | Exact ternary values and one BF16 scale per matrix |

The layer computes input RMSNorm, Q/K/V projections, half-split RoPE, grouped
causal attention, attention sub-normalization, O projection, residual addition,
post-attention RMSNorm, gated squared-ReLU FFN, FFN sub-normalization, down
projection, and residual addition. Final RMSNorm precedes the shared LM head.
The source uses floating-point softmax; an FPGA approximation must be validated.

For the configured **offline AutoBitLinear** path, activation quantization uses
per-token absmax, a 1e-5 floor, nearest-even rounding, and signed int8 clipping.
Dequantization rounds each activation to BF16 **before** the dot product; an
int8 dot followed by scaling does not preserve that rounding. A shared-exponent
int16 representation preserves the dequantized BF16 values and matches the
tested CPU projection outputs. See the [numerical contract](numerical-contract.md)
for exact operation order, reference vectors, and current hardware boundaries.
The checkpoint `weight_scale` **multiplies** the BF16 linear output. The alternative
`BitLinear` class divides by a scale and must not be substituted without deriving
the conversion. BF16 rounding boundaries also require explicit reference tests;
an integer dot match alone does not establish full projection equivalence.

Primary sources: [pinned model config](https://huggingface.co/microsoft/bitnet-b1.58-2B-4T/blob/04c3b9ad9361b824064a1f25ea60a8be9599b127/config.json),
[reference model](https://github.com/huggingface/transformers/blob/096f25ae1f501a084d8ff2dcaf25fbc2bd60eba4/src/transformers/models/bitnet/modeling_bitnet.py),
[reference quantization](https://github.com/huggingface/transformers/blob/096f25ae1f501a084d8ff2dcaf25fbc2bd60eba4/src/transformers/integrations/bitnet.py).

## Storage contract

`tools/model_spec.py` validates all 542 checkpoint tensors and generates both
`model/layout.json` and `rtl/bitnet_model_pkg.sv`. Run
`python3 -m tools.gen_model_spec` after intentional contract changes, and use
`--check` to reject stale generated files. `tools.pack_model` uses that same
contract and emits `model.bin`, `manifest.json`, and the identical SV package.

All offsets are byte offsets relative to a runtime accelerator DDR base. No
physical address is safe to use until the reservation is verified on the board.
Every tensor starts on a 4 KiB boundary. BF16 is little-endian and copied exactly.
The LM head aliases the embedding tensor, consuming no additional DDR storage.

Checkpoint U8 matrices pack four *output-row planes* into each byte. The hardware
format rearranges them to output-row-major bytes, with four *adjacent input
columns* per byte. In either format -1/0/+1 map to 0/1/2. The first element occupies
bits 1:0; code 3 is invalid. No re-quantization occurs. Two-bit packing is the
initial hardware tradeoff: simple parallel extraction at the cost of 25% more
weight traffic than five-trits-per-byte storage. Actual bandwidth will determine
whether base-3 packing is worthwhile.

The first image page starts with little-endian `<8sIIQQQ>`:

| Offset | Field |
| --- | --- |
| 0 | Eight bytes `BITNET1` followed by NUL |
| 8 | uint32 ABI version (1) |
| 12 | uint32 tensor count (542) |
| 16 | uint64 model image bytes |
| 24 | uint64 KV offset |
| 32 | uint64 KV bytes |
| 40–4095 | Zero padding |

The manifest contains each tensor's name, dimensions, format, offset, byte size,
and checksum, plus source provenance and the complete image checksum. It is
required alongside the image; the header does not embed tensor descriptors.
The [resident model loader](resident-model.md) now loads and verifies this entire
image on the physical KV260. Matrix tests resolve weight and scale addresses from
the same manifest; full-model runtime sequencing is still pending.

The BF16 KV layout is `[layer][K_or_V][kv_head][position][head_element]`.
Its 314572800 bytes cover all 30 layers and 4096 positions without duplicating
KV heads for GQA. KV values are not in `model.bin`: software and the future
controller must initialize validity and populate the cache during inference.
Model storage occupies 1179783168 bytes; a 16 MiB scratch reservation brings total
usage to 1511133184 bytes, leaving 636350464 bytes of a 2 GiB region. Scratch
suballocation and runtime control descriptors remain to be implemented.

The legacy `types_pkg.sv` was audited: its dimensions, token width, identical Q/K/V
sizes, and fixed per-port slots are unsuitable. It remains attached only to the
old prototype project; the new design uses `bitnet_model_pkg` and relative tensor
descriptors. Earlier fixed Q16.16, INT8 KV, approximate softmax, SiLU, and INT8
LM-head experiments are not accepted as a numerical implementation of this model.
