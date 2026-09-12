# Goal: a working FPGA transformer chatbot

**Updated:** 2026-09-12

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

## Verified product baseline

The physical board runs the SLEEF package built from `01b8d88`, with capabilities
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

## Immediate development sequence

1. **Finish the independent 1024-token audit.** The physical single-repeat run
   completed with nine output tokens: TTFT 1950.695 s and continuation 0.272716
   tokens/s. Full 1,179,783,168-byte model readback passes afterward. The CPU audit
   is running as session 91228 in `build/qk_validation/baseline-context-1024-reference`;
   compare all nine choices and stop at the first divergence. One physical run
   cannot establish repeat consistency. Preserve the profile and package identity.
   [Profile](docs/results/sleef-physical-2026-09-12/context-1024-profile.json).
2. **Finish the combined attention build.** Interleaved QK preserves each dot's
   accumulation order; four-lane weighted-V computes independent dimensions in
   parallel. All 204 weighted-V, 380 complete-head, 412 DMA and 20 public-layer
   commands pass. The 4096-token head simulation uses 44.8% fewer cycles than
   SLEEF, without establishing a physical chatbot speedup. Frozen `bcc052a` is
   building in `.cache/weighted-v-four-worktree`, session 84033, with explicit
   post-route `AggressiveExplore`. Require passing 100 MHz setup and hold,
   resource fit, source/artifact verification and verified packaging. The earlier
   QK-only `8fb2d3b` build failed setup at -0.162 ns and is not deployable; its
   source-bound failure evidence is preserved.
   [Candidate, tests and launch receipt](docs/weighted-v-four-lanes.md).
3. **Deploy and validate the passing candidate.** Finish step 1 first. Verify
   boot and firmware identity, control smoke and model residency. Repeat the
   matched physical attention fixtures, all-layer comparisons, autonomous and
   FIFO tests. The transferred `build/qk_validation` fixtures have a passing
   374-fixture SLEEF baseline; preserve those results. Use
   `tools.attention_profile --baseline` for matched comparisons. Repeat context
   profiles and independent CPU/exact-head audits at 8/32/128/512 and 1024 tokens,
   with full model verification afterward. A timing pass alone is insufficient.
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
