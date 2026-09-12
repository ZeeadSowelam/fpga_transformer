# New Goal: reach a working KV260 transformer quickly

**Updated:** 2026-09-11
**Repository:** `/home/kyle/fpga_transformer`  
**Requirements source:** [`GOAL.md`](GOAL.md)

This document replaces the old open-ended handoff plan with a short execution plan based on a repository health check. It is intentionally implementation-focused. Do not start another architecture research branch until the gates below have been measured.

## Product end state

Deliver a fully working chatbot on the physical KV260. A user enters text and
receives generated text through the PS interface, while the complete pinned
BitNet transformer runs in FPGA programmable logic: embeddings, all 30 layers,
RMSNorm, projections, RoPE, attention, softmax, FFN, KV cache, final norm, LM
head, and token selection. PS software may tokenize prompts and detokenize
returned IDs, but software must not execute or emulate the transformer.

## Current verdict

Latest deployment: the RoPE-enabled design passes routed timing at 100 MHz
(WNS +0.128 ns, WHS +0.011 ns) and runs on Kria with capabilities `0x1ff`.
Control/IRQ, 67 dot packets, all 82 scratch vector fixtures (including 12 RoPE),
18 malformed vector descriptors, 24 DDR commands, and full model reload/readback
pass. This deployment also passes 20 resident normalization, 128 scratch matvec,
and 112 resident matvec fixtures. Final full model-integrity verification passes.
The repository has
verified accelerator components, but not complete transformer inference.

The earlier −2.717 ns vector timing failure was fixed by shortening FP32 rounding carry paths while preserving arithmetic results. Current build reports and bitstream hashes belong to the same completed build; the earlier pre-vector report is no longer the current timing evidence.

## Health-check evidence

| Area | Standing | Evidence |
| --- | --- | --- |
| Model provenance/packing | Verified | 542 tensors; pinned checkpoint and image hashes; host model tests |
| Host Python tests | Verified | `.venv/bin/python -m unittest discover -s tests -v`: 18 passed |
| PS build | Verified | `make -C ps clean all`; C11 `-Wall -Wextra -Werror` passes |
| Vector core simulation | Verified | `tools.sim_vector --no-reference`: 181 commands, 21,081 result beats |
| Vector/RoPE DMA simulation | Verified | `tools.sim_vector_dma`: 83 commands, faults/bounds/reset covered |
| New Vivado project generation | Verified with warnings | `build/control/project/bitnet_control.xpr` and `system.bd` regenerate from Tcl |
| RoPE full implementation timing | Passing | `build/control/timing.rpt`: WNS +0.128 ns, WHS +0.011 ns at 100 MHz |
| Pre-vector physical design | Verified | `docs/results/resident-model-2026-09-10.json`, WNS `+0.794 ns` bitstream |
| Current physical deployment | Scratch and resident tests pass | capability `0x1ff`; 82 scratch / 20 resident vector, 128 scratch / 112 resident matvec; `docs/results/rope-*.json` |
| End-to-end inference | Not implemented | attention, FFN sequencing, KV lifecycle, logits, tokenizer, chatbot absent |

The full routed report is under the ignored build tree at `build/control/project/bitnet_control.runs/impl_1/system_wrapper_timing_summary_routed.rpt`. The summary at `build/control/timing.rpt` and exported bitstream are bound by `build/control/build-receipt.json`.

## Vivado project assessment

The project is repository-owned and reproducible. `scripts/create_control_project.tcl` creates `build/control/project/bitnet_control.xpr`, the `system` block design, the `system_wrapper` top, and five SmartConnect paths: HPM0 control, HP0 DDR, HP1 matvec, HP2 vector, and HP3 attention. `scripts/build_control.tcl` sources the same project-construction script and adds synthesis, implementation, timing reports, and XSA output. `scripts/open_control_project.sh` opens or recreates the generated project; it is not a second source of truth.

The read-only AXI property assignments have been removed and the attention block design validates. Generation still reports PS/control auto-configuration warnings, HP `ARUSER/AWUSER` width mismatches, and the Vivado 2025.2 deprecation warning for `xlconcat`. These remaining warnings must be resolved or explicitly accepted in the completed build notes.

The vector RTL is integrated into `rtl/bitnet_control.sv` and the wrapper, with vector registers at `0x300` and a third HP port. The implementation is currently dominated by the BF16 vector core's FP32 square/reduction paths; the route log's worst paths are in `system_i/control/inst/u_core/vec/core`. Timing closure is now verified; finish physical validation next.

## Cleanup already completed

Commit `70765a7` removed the obsolete tracked `fpga_transformer.xpr`/`.srcs` project and `transformer_decode_WIP` tree. A scan of the current Git tree finds no tracked `.xpr`, `.srcs`, `.xci`, `.bd`, WIP, legacy, or prototype paths. The generated Vivado project and all build logs are ignored by `.gitignore`; retain them as local evidence until the timing discrepancy is resolved, then regenerate from a clean build.

## Immediate execution plan

### Gate 0 — establish a truthful baseline

1. Start from a clean working tree and use the project virtualenv:

   ```bash
   git status --short
   .venv/bin/python -m unittest discover -s tests -v
   make -C ps clean all
   .venv/bin/python -m tools.gen_model_spec --check
   .venv/bin/python -m tools.gen_board_spec --check
   ```

2. Preserve the current passing build and tracked `docs/results` evidence. Future builds invalidate the previous receipt automatically; do not manufacture receipts for stale outputs.
3. Run `scripts/build_control.tcl` from an unsandboxed host Vivado process. Require the generated `build/control/timing.rpt` to show the current source set, a 10 ns `clk_pl_0`, zero failing endpoints, and nonnegative setup/hold slack.
4. Packaging now requires a completed build receipt from `scripts/build_control.tcl`. It records all RTL/ROM/wrapper inputs, project Tcl, board configuration, and output hashes. Existing artifacts without a receipt require a fresh build; do not create a receipt retroactively for them. Tests cover interrupted rebuilds, source changes, replaced artifacts, and newly added RTL.
5. Done: removed the read-only AXI property assignments. Decide how to handle the HP user-width warnings and `xlconcat` replacement. Record any intentional remaining warning in the build notes.

### Gate 1 — make the vector/RMSNorm path deployable

1. Done: vector-enabled design closes at 100 MHz after bit-exact FP32 rounding optimization. Preserve this clock and arithmetic contract.
2. Rebuild, package, and verify that the firmware manifest hashes the current vector sources and timing report. Never deploy the pre-vector bitstream while testing vector software.
3. Run focused XSim again after timing changes, then use the Kria flow in this order: `push`, `deploy`, `test`, `ddr-test`, `push-model`, `load-model`, `push-vector`, `vector-test`, `vector-resident-test`, `verify-model`.
4. Save a tracked `docs/results/vector-*.json` receipt with source hashes, bitstream hash, timing, board boot ID, command counts, error counts, and measured throughput. Update [`docs/status.md`](docs/status.md).

Acceptance gate: vector copy/add/mul/ReLU²/RMSNorm, in-place residuals, resident norm weights, error handling, and reset all pass on physical hardware, with timing at or above 100 MHz.

### Gate 2 — complete one transformer layer

Implement and verify a single layer before attempting all 30 layers. Use the captured `build/reference/layer0_norm` trace and the exact contract in [`docs/numerical-contract.md`](docs/numerical-contract.md).

Started: the independent attention model matches the fixed trace, and the
half-split RoPE pair RTL passes 28,000 simulated pairs and standalone synthesis.
The PL coefficient generator also passes every sine/cosine value over all
4,096 positions and 64 frequencies, with positive standalone synthesis slack.
Both blocks are now connected in `rope_head_engine`, which passes 21 stream
commands (23,040 elements), coefficient cache checks, and three reset-recovery
cases. Standalone synthesis estimates +3.149 ns at 100 MHz. DMA/control integration
now passes 83 DMA commands and the integrated MMIO/IRQ test. Full routed timing,
package verification, deployment, and all 82 physical vector fixtures now pass.
The deployment regression is complete. Implement attention and softmax next.

1. Drive input RMSNorm from resident BF16 activations and resident norm weights.
2. Run resident Q/K/V projections, half-split RoPE (theta 500000), grouped-query causal attention, score scaling, softmax, weighted V, attention sub-normalization, O projection, and residual.
3. Run gate/up projections, squared ReLU, `ffn_sub_norm`, down projection, and residual.
4. Compare every intermediate and final layer output against the CPU oracle for fixed token traces. Keep a host-only reference test beside each new RTL block.

Before fixing the attention reduction architecture, run
`tools.audit_attention_decode`. The candidate matches the short trace. A 16-lane
softmax reduction resolves the audited probability mismatches, but five
weighted-V outputs still differ at context 4096. Resolve or explicitly
validate the chosen arithmetic against the required inference traces. Do not
infer full-context correctness from the five-token pass.

The standalone 128-element BF16 QK dot/score block now passes 1,540 simulated
heads, including 500 checkpoint combinations, and standalone synthesis at
100 MHz (estimated WNS +1.872 ns). See [attention score](docs/attention-score.md).
The Q-reuse/K-stream wrapper now passes 17 commands / 8,395 scores, including
full 4,096-token rows and causal masking, with standalone estimated WNS +2.068 ns
at 100 MHz. DDR addressing and multi-head sequencing remain unimplemented.
The negative FP32 exponential primitive now passes 169,359 simulated inputs
and standalone synthesis (+5.251 ns at 100 MHz). Host normalization using its
outputs preserves all checkpoint and audited long-context probabilities; see
[softmax implementation](docs/softmax.md). The complete softmax row engine now
passes 182 rows / 103,961 outputs, with standalone estimated WNS +1.263 ns.
The integrated QK-to-probability stream passes 18 commands / 8,397 probabilities.
Weighted V now implements the explicit per-dimension serial FP32 sum and matches
all 100 checkpoint heads / 12,800 outputs. Its standalone synthesis estimate is
+2.899 ns at 100 MHz. The complete attention-head stream now passes 113 commands,
including all 100 checkpoint heads, and standalone synthesis (+1.069 ns at
100 MHz). The DMA wrapper now passes 145 queued-AXI commands and standalone
synthesis (+1.137 ns at 100 MHz). MMIO/IRQ integration passes control XSim;
Vivado accepts the new HP3 path and full implementation is running. The PS
runner compiles; 107 fixtures and 14 invalid-descriptor cases await hardware.
Finish routed timing and physical validation, followed by DDR cache
management and multi-head/layer sequencing; keep the five
long-context weighted-V mismatches visible until the chosen reduction is validated.
See [weighted V](docs/weighted-v.md).
The current integration contract and next DMA requirements are in
[attention head](docs/attention-head.md).
The transfer and alias contract is in [attention DMA](docs/attention-dma.md).

Acceptance gate: one complete layer matches the CPU reference bit-for-bit for the fixed five-token trace, with no host-prepared coefficients or fixture-only weights.

### Gate 3 — sequence state and full model

1. Add the KV cache at the generated reserved-DDR offsets (`[30,2,5,4096,128]` BF16), validity bits, position tracking, prefill, decode append, causal bounds, and context-limit behavior.
2. Sequence the complete 30-layer model from resident tensors. Add final RMSNorm, tied BF16 embedding/LM-head lookup, vocabulary logits, and deterministic greedy argmax first.
3. Define a small command ABI for reset, load, prefill, decode, status, and token return. Keep register documentation next to the RTL and PS client.

Acceptance gate: deterministic hardware token IDs equal the CPU reference for short prompts through prefill and several decode steps.

### Gate 4 — usable PS surface and performance

1. Load the pinned tokenizer and chat template from `.cache/model`; implement tokenization, token transport, detokenization, and a minimal REPL/chatbot.
2. Measure time to first token, prefill tokens/s, decode tokens/s versus context, DDR traffic, compute stalls, timing/resource utilization, and power.
3. Optimize only after correctness: overlap HP streams and compute, then retime and rerun the complete regression suite.
4. Perform a clean-checkout audit against every requirement in `GOAL.md` and preserve the final physical result records.

## Operating rules for the next development round

- Treat a bitstream as valid only when its own timing report passes and its package manifest includes the current source hashes.
- Run host tests and focused XSim before Vivado; run control, DDR, matvec/vector, resident, and model verification after deployment.
- The board's reserved model/KV DDR is volatile across reboot; redeploy and reload after every reboot.
- Keep generated `build/` and `.cache/` artifacts out of Git. Commit source, tests, reproducible Tcl/configuration, documentation, and tracked result receipts only.
- Do not claim RMSNorm or transformer support from simulation alone; physical board evidence is required for each accelerator milestone.

## Useful entry points

- [`progress.md`](progress.md): concise current handoff and Kria access notes.
- [`docs/status.md`](docs/status.md): chronological verified milestones and this health audit.
- [`scripts/create_control_project.tcl`](scripts/create_control_project.tcl): project/block-design source.
- [`scripts/build_control.tcl`](scripts/build_control.tcl): batch implementation and timing gate.
- [`scripts/open_control_project.sh`](scripts/open_control_project.sh): GUI regeneration/open helper.
- [`scripts/probe_control.sh`](scripts/probe_control.sh): out-of-context elaboration/timing probe.
- [`.agents/skills/ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md): direct Ethernet SSH procedure and board troubleshooting.

Physical scratch vector evidence: [`vector-scratch-2026-09-11.json`](docs/results/vector-scratch-2026-09-11.json), including build hashes, timing, and all 70 fixture measurements.
