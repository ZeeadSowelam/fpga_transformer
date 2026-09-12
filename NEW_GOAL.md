# Goal: a working FPGA transformer chatbot

**Updated:** 2026-09-12

**Paused by user:** the working release and matching completed Vivado project are
verified and documented in [the Vivado handoff](docs/vivado-handoff.md). Resume
further R&D only when the user explicitly requests it. Full goal remains incomplete.

[Requirement-by-requirement completion audit](docs/goal-completion-audit.md).

**Requirements:** [GOAL.md](GOAL.md)

**Handoff and access:** [progress.md](progress.md)

## Product end state

A user enters text on the physical KV260 and receives generated text from the
pinned Microsoft BitNet b1.58-2B-4T model. PL executes embeddings, all 30 layers,
normalization, projections, RoPE, attention/softmax, FFN, KV-cache management,
final norm, LM head, token selection and prefill/decode scheduling. PS provides
tokenization, detokenization, chat I/O, loading and control/transport only.

Prioritize the correct end-to-end product, then the highest practical measured
performance. A working short chat does not prove long-context correctness or
performance close to the DDR limit. Preserve every requirement in GOAL.md.

## Handoff completed for this development round

The runnable v1 is installed at `/home/ubuntu/bitnet-v1-rc1`: invoke `./chat.sh`
to initialize FPGA/model state and start chat with per-interaction statistics.
Fresh offline installation and physical text generation passed, as did all 63
host tests and the optimized firmware's 1024-token CPU audit (nine choices).
Runtime source is pinned to `501651b`; final evidence is in later commits.
[Exact commands, release provenance and measured demo](docs/release.md).

The optimized firmware from `bcc052a` is active. The SLEEF firmware described
below is historical rollback evidence. The optimization and profile steps below
are completed through 1024 tokens; no live build or audit remains. Stop R&D for
this handoff as requested. Future work, when authorized, should address the
remaining product gates below; do not claim full GOAL.md completion or DDR
saturation. Keep the current branch as the delivered source checkpoint.

## Verified product baseline

The historical rollback baseline is the SLEEF package built from `01b8d88`, with capabilities
`0x7fff`. Its frozen build in `.cache/sleef-worktree` passes routed 100 MHz timing:
WNS +0.014 ns, WHS +0.009 ns. The package is the rollback checkpoint.
Model reload and independent readback verify all 1,179,783,168 bytes / 542 tensors.

Physical acceptance includes 367 attention fixtures plus 14 rejected descriptors,
all 30 isolated layers across 134 positions (10,291,200 exact BF16 outputs),
autonomous generation (23 IDs and 7680 exact hidden values), and a two-second
full-FIFO hold preserving all 32 output tokens. Fresh 8/32/128-token histories
pass 27 independent CPU/exact-head choices through position 135. Two 512-token
physical repeats agree; all nine distinct choices pass through position 519,
and subsequent full model readback passes.
[Integration evidence](docs/sleef-integration.md),
[512-token acceptance](docs/results/sleef-physical-2026-09-12/context-512-acceptance.json).

Measured continuation rates are approximately 1.551/1.397/0.999 tokens/s at
8/32/128 tokens and 0.46647 at 512. The 512-token first-token latency is 585.62 s.
The dual-port LM head takes 225.735 ms at 2.909 GB/s. These are measured workloads;
they do not establish theoretical DDR saturation for the full transformer.
[Measurement definitions and evidence](docs/performance-measurements.md).

## Release focus

The finished user entry point is `./chat.sh` invoked on Kria: initialize the
FPGA, load/verify model state, open the chatbot, and show performance statistics
after every interaction. Verify this complete path on the physical board from
the extracted release bundle.

The user requested finishing the current optimizations and packaging the product.
Freeze the accepted attention implementation after its 1024-token audit. Prioritize
release blockers, reproducible artifacts, a fresh text-chat demo, measured benchmark
results and a clean handoff. Do not start another open-ended throughput redesign.
The remaining GOAL.md gates below stay explicit; do not label them complete without
evidence or claim performance near the DDR limit from the attention speedup.

## Immediate development sequence

1. **1024-token baseline accepted.** The single physical run completed with
   TTFT 1950.695 s and continuation 0.272716 tokens/s. All nine choices match the
   independent CPU/exact-head audit through position 1031, and full model readback
   passes. Session 91228 exited successfully. One run does not prove repeat
   consistency. Preserve this history for the candidate comparison.
   [Acceptance evidence](docs/results/sleef-physical-2026-09-12/context-1024-acceptance.json).
2. **Combined attention build and deployment accepted.** Frozen `bcc052a`
   passes full routed 100 MHz timing (+0.001 ns setup, +0.007 ns hold) and
   source/artifact/package verification. The package is installed; control smoke
   and full model readbacks pass. Preserve the older SLEEF package as rollback.
   All 374 physical attention fixtures and 14 rejected descriptors pass; the
   matched 4096-token head takes 45.45% less time. All 30 layers match all 134
   CPU-trace positions each (10,291,200 exact BF16 outputs). Autonomous generation
   passes 23 IDs / 7680 hidden values, and a two-second full-FIFO hold preserves
   the same 32 output tokens. This does not yet establish full-model context
   equivalence or final chatbot performance.
   [Candidate and physical evidence](docs/weighted-v-four-lanes.md).
3. **Finish candidate context acceptance.** Session 70315 is running fresh
   8/32/128-token profiles with two repeats, then model readback. Audit the
   completed histories using `tools.context_reference_audit`. Then run 512 and
   1024-token profiles with independent audits and final model verification.
   Preserve the `baseline-*` receipts in `build/qk_validation`; compare matching
   prompts, continuation lengths and firmware identities. Stop at divergence.
4. **Measure the actual chatbot improvement.** Report prefill, TTFT and decode
   versus context from accepted histories, with workload/firmware/model/clock
   provenance. Keep loading and readback outside inference timing. Compare
   matching workloads; do not extrapolate full-model tok/s from a single head.
   Use measured remaining costs to choose the next performance change.

## Remaining product gates

- **Context and recovery:** extend audited context and continuation coverage
  toward the supported 4096-token capacity, including EOS, capacity stop,
  clear/restart, reset and fault recovery. Preserve append/processing/prompt/KV
  semantics and the final unprocessed token. Existing C transport capacity tests
  use mock UIO; they do not prove physical full-capacity inference. A 4096-token
  isolated head fixture is also insufficient.
- **Performance visibility:** add generation-scoped 64-bit stage, engine, traffic
  and stall totals. Existing command counters retain only the latest invocation;
  the generator's 32-bit cycle counter wraps at 42.95 s. Define accepted AXI beats,
  address/data backpressure, outstanding-without-data and compute-active/starved
  cycles precisely. Verify snapshots, resets, faults and overflow semantics,
  then require a routed build and unchanged physical numerical results. Preserve
  power sampling and distinguish measured DDR bandwidth from theoretical limits.
  [Instrumentation plan](docs/performance-measurements.md).
- **Fresh reproduction and usable demo:** complete a clean dependency/source
  build, verified package, deployment, model preparation/loading, text chat and
  benchmark audit against every requirement in GOAL.md. A prior tracked-source
  export passed 54 Python tests using existing dependencies and supplied assets;
  that is not a fresh dependency installation or final build/deploy proof.
  Earlier fresh packing reproduced the image, manifest and all 542 tensors.
- **Final repository state:** merge the accepted implementation into the product
  branch, verify source/artifact agreement, and leave documented commands,
  reproducible asset provenance and a clean handoff. Keep historical failures
  explicitly historical; retain evidence without duplicating obsolete plans.

## Operating rules

- `scripts/create_control_project.tcl` owns the block design: HPM0 control,
  HP0 diagnostic/head-left, HP1 matvec/head-right, HP2 vector/RoPE, HP3 attention.
  Generated Vivado project files are disposable outputs, not editable sources.
- A build must produce its own matching completed receipt and pass 100 MHz
  setup/hold before packaging. Never manufacture receipts or restart a verified
  live job after an observation timeout. Poll the same process/handle.
- Preserve tracked acceptance evidence in `docs/results/`; keep generated build
  products and downloaded model assets out of ordinary Git tracking and retain
  their reproducible provenance. Commit meaningful validated milestones.
- Serialize physical clients through the UIO lock. DDR model residency is lost
  on reboot. Use the [SSH skill](.agents/skills/ssh-kria/SKILL.md) and handoff for
  access/deployment commands; the user authorized local and board development.
- Keep all web interaction read-only. Do not weaken the independent CPU oracle
  to make an optimization pass. Passing selected traces does not prove universal
  CPU equivalence; state the tested scope.
