# GOAL.md completion audit — 2026-09-12

Audited handoff: `8da241f` on `weighted-v-four-lanes`. Runtime archive source:
`501651b`; hardware source: `bcc052a`. **The runnable chatbot is delivered;
the full goal remains incomplete.** This audit does not redefine the goal around
selected passing tests. The previous development turn made progress by recording
physical launcher and 1024-token numerical results and committing the handoff.

## Evidence and limits

| Requirement in GOAL.md | Inspected evidence | Assessment |
| --- | --- | --- |
| Target Microsoft model; PL transformer, prefill, autoregressive decode and token selection | Model load verifies 542 tensors; optimized all-layer comparison has zero differences; autonomous generation records tokens and hidden-state checks; independent context audits compare CPU/exact-head choices | Demonstrated on tested workloads. Not universal numerical equivalence. |
| PS tokenization, transport and text output without PS inference | `tools/chat.py` invokes tokenizer and C token transport; `chat.sh` initializes hardware/model before invoking chat; physical release demo returns text | Delivered and physically demonstrated. |
| Reserved DDR model and KV operation | Release model-load receipt verifies 1,179,783,168 bytes; launcher runs live reserved-memory verification; autonomous records preserve append/processing/KV cursors | Model loading and tested KV sequences pass. Full-capacity KV behavior remains unverified. |
| Prompt/response sequence, clean maximum-context stop | Autonomous split-generation scenarios pass; capacity receipt explicitly uses host mock UIO; independent candidate history reaches position 1031 | Partial. Mock transport and isolated 4096-token attention cannot prove physical full-model capacity stop. |
| PS status and interrupt signaling, returned tokens | Autonomous records report completion status, cursors, interrupts and zero errors; release text generation passes | Demonstrated for recorded scenarios. Broader reset/fault recovery remains a release-plan gate. |
| Meaningful numerical verification | All 30 layers × 134 positions, autonomous hidden checks, independent 8/32/128/512/1024-token audits | Passed within stated scopes. At 1024 there is one physical run and nine audited choices, not repeated or exhaustive validation. |
| Synthesis, KV260 fit and documented timing | Full timing/utilization and completed source-bound build receipt | Passed at 100 MHz: WNS +0.001 ns, WHS +0.007 ns, TNS/THS zero. All five hashes in the build-completed receipt rechecked. |
| Physical deployment and usable chatbot/demo | Fresh extracted archive, 939 verified files, offline dependency installation, launcher acceptance and raw response | Passed on configured Kria. Exact entry point: `cd ~/bitnet-v1-rc1 && ./chat.sh`. |
| Reproducible prefill, TTFT, decode versus context and practical power measurement | Context profiles and comparison receipts; profiler timing/power definitions | Implemented and measured on accepted histories. Initialization is excluded; prefill estimate retains command overhead. |
| DDR bandwidth, AXI utilization, compute utilization, memory and compute stalls | Performance report and RTL public counter declarations | Partial. Available command/transfer measurements do not supply complete generation-wide stage or compute/stall attribution. Generator cycles remain 32-bit. No DDR-saturation claim is supported. |
| Model packing, common layout, repository-owned RTL/Tcl/wrappers, build and deployment automation | Tracked tools/scripts, packed-model receipt, completed build and release manifest | Existing reproducible mechanisms and working build/deploy evidence. Fresh host dependency installation, 63 tests and independent model packing now pass; complete build/deploy reproduction remains open. |
| Fresh checkout can build and deploy the complete system | Fresh host environment now passes 63 tests and reproduces model image/packages; fresh board installation used bundled firmware/model | Partial. The host and board checks are separate evidence; a complete fresh-source Vivado build through deployment remains open. |
| Clean, understandable repository and reproducible assets | Clean handoff commit; pinned source/asset locks and verified archive; large generated outputs excluded from Git | Delivered checkpoint. Historical evidence is retained; broader reproducibility gate above remains open. |

Primary evidence: [launcher acceptance](results/release-candidate-2026-09-12/launcher-acceptance.json),
[raw demo](results/release-candidate-2026-09-12/release-demo.json),
[model load](results/release-candidate-2026-09-12/chat-model-load.json),
[optimized evidence directory](results/weighted-v-four-lanes-2026-09-12/),
[capacity test scope](results/token-capacity-2026-09-12/results.json),
[source-export scope](results/source-export-2026-09-12/results.json), and
[counter definitions and gaps](performance-measurements.md).

## Remaining completion work

1. Validate physical full-model context boundaries and capacity stop, then
   restart/reset/fault recovery, retaining numerical and model-integrity evidence.
2. Implement and validate generation-wide performance visibility: sufficiently
   wide counters, coherent snapshots and precise utilization/stall definitions.
   Any RTL change requires a matching routed build and physical numerical checks.
3. Exercise clean host dependencies/source/model preparation through build,
   package, board deployment and demo, with source and artifact provenance.
4. Reassess measured bottlenecks and practical performance against GOAL.md;
   close the requirement audit only when every outstanding gate has evidence.

The user's explicit permission to store the development-board password supersedes
GOAL.md's general credential-storage prohibition for that password. No other
credential-storage exception is inferred. Local commits are delivered; no remote
push or branch merge is needed to invoke the tested release.

## Fresh host follow-up

A new Python 3.12 environment and tracked-source export of `8d95f92` pass all
63 tests without skips. Dependencies were newly installed; cached downloads
were allowed. Supplied tokenizer/reference assets were checked against the lock.
Fresh packing from the hash-verified checkpoint reproduces the deployed model
image, manifest and both generated RTL packages byte-for-byte; independent
verification passes all 542 tensors. [Receipt and logs](results/fresh-host-release-2026-09-12/results.json).
No FPGA build or board state was changed during this check.

## Source-to-board provenance follow-up

All 62 hardware inputs match across the delivered checkout, fresh host export
and completed frozen Vivado build. The four build artifact hashes still verify;
the firmware manifest and payloads match the tested archive. Freshly packed
model files match that archive, and both generated RTL packages match the
synthesized inputs. Archive identity connects to board extraction and successful
physical launcher receipts. [Rechecked provenance chain](results/release-candidate-2026-09-12/provenance-chain.json).

This establishes agreement across the completed build, fresh host preparation
and fresh board installation. It is stronger than unrelated passing runs, but
does not claim a second independent Vivado rebuild or cross-build bitstream
determinism. Full-context and instrumentation requirements are still incomplete.
