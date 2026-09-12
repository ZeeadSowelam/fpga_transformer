# BF16 LM-head arithmetic audit

The LM head is a dense BF16 projection using the resident embedding table:
128,256 vocabulary rows by 2,560 hidden elements. It cannot use the ternary
projection path. The FPGA implementation and token selection remain unfinished.

`python -m tools.lm_head_audit` compares mathematical exact product accumulation
and sequential FP32 accumulation against the pinned full-model CPU logits.
It samples each prefix's top 32 logits, 32 nearest zero and regularly spaced
vocabulary rows. Integer rounding checks include ties, carry, signed results
and subnormal boundaries. The entire resident embedding tensor is scanned for
finite BF16 significand exponents.

Across 1,603 sampled row/prefix pairs, exact accumulation differs from the CPU
at 30 BF16 outputs and sequential FP32 accumulation differs at 22. The sampled
exact winners equal the reference winners for all five prefixes. This does not
prove full-vocabulary argmax agreement or universal numerical equivalence.
[Evidence](results/lm-head-audit-2026-09-12.json).

The model weight significand exponents range from -37 to -4. The five observed
final-normalized hidden vectors need conservative signed fixed-accumulator
widths of 74–78 bits if products are accumulated exactly. Those bounds apply
only to these observed vectors, not arbitrary BF16 activations. A hardware
choice must handle or explicitly reject values outside its numerical contract.

Neither tested accumulation order is an accepted replacement contract yet.
Before implementing the dense head, verify the chosen reduction and rounding
across full vocabulary traces, quantify any differences and validate generated
token IDs over multiple decode steps. Preserve the CPU logits as the independent
target; do not rewrite them to hide hardware differences.

## Full-vocabulary exact accumulation

`.venv/bin/python -m tools.lm_head_full_audit` now checks all 128,256 vocabulary
rows for each of the five recorded prefixes: 641,280 BF16 logits. It reconstructs
exact integer sums using two bounded limbs and crosschecks 2,505 rows against
the independent scalar arbitrary-integer implementation. Limb-capacity checks
reject unsafe exponent spreads instead of overflowing silently. Unit tests
cover signed sums, cancellation, zero and rejected ranges.

Exact accumulation differs from pinned CPU logits at 106 elements, but selects
the same winning token at all five prefixes. This closes the full-vocabulary
coverage gap for these traces; it does not establish multi-step autoregressive
agreement or accept an alternative arithmetic contract. The next LM-head gate
is to validate generated sequences and resolve the numerical contract before
choosing hardware arithmetic.
[Full-vocabulary evidence](results/lm-head-full-audit-2026-09-12.json).
