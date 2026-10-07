# RC5 burst64 board validation — 2026-10-07

The 64-beat LM-head candidate passed short physical checks on the Kria at
200 MHz. This validates the tested board workload while the routed design
remains **not timing-closed**: setup slack is −0.132 ns, hold slack +0.001 ns,
and pulse-width slack +1.000 ns. The setup result is within the documented
0.25 ns allowance for board validation.

## Matched decode measurements

Two repeats per context gave these mean decode rates against the main baseline:

| Input context | Baseline | RC5 burst64 | Change |
| --- | ---: | ---: | ---: |
| 8 tokens | 6.4570527 tok/s | 6.6109645 tok/s | +2.3836% |
| 32 tokens | 5.4171200 tok/s | 5.5302132 tok/s | +2.0877% |

Both repeats at each context produced the same exact decode IDs:
`[0, 2650, 649, 358, 7945, 499, 3432, 30]`. The workload uses fixed synthetic
token prompts and host command wall time; it does not test tokenizer or chat
behavior. The comparison records its energy sampling limitations and full
per-repeat ranges.

## Autonomous board checks

The autonomous PL run passed all five command segments, including pause/resume
and a second prompt. Its complete eight-token output was exactly
`[1115, 374, 264, 4382, 3187, 315, 264, 13325]`; the split pause/resume and
second-prompt segments matched the same fixture IDs. All three 5,120-byte hidden
captures matched exactly and have SHA-256
`f619b8f6ed8b17983c7fd6a858a61ccafc4e6db085a14f3d6b640d543bd289c8`.
The full model readback passed both before and after testing for
1,076,318,208 bytes.

## Build provenance and limits

The firmware manifest records a 200 MHz KV260 build, bitstream SHA-256
`bc4ae255fe082e0e8b42ef9fa0f3ee8096a5c318f848aa6a0643eb4f94ca3dae`, and
SHA-256 identities for its source files and build artifacts. It does not record
a VCS commit. The packaged release archive was built from source commit
`2717ff7` and has SHA-256
`1172cf1b82bdb3e980ba96c06fbd4a241d91d4cdccf26b78946eaf5bb41140aa` at
`build/releases/bitnet-kv260-rc5-2026-10-07.tar`.

This is short board validation, not timing closure or CPU numerical equivalence.
Offline candidate installation and launcher acceptance have not been tested.

Archived evidence in this directory:

- `timing.rpt`, `utilization.rpt`, and `firmware-manifest.json`
- `board-comparison.json`, `board-profile.json`, and
  `board-autonomous-results.json`
- `board-autonomous-results.scenario0.bin` through
  `board-autonomous-results.scenario2.bin`
