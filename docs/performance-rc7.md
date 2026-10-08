# RC7: reduce the measured decode bottlenecks

Goal: **14.25 GB/s useful whole-decode weight throughput**, at least
**13.265 tok/s** for this model. Component traffic is not goal completion.
Base: board-verified RC6 `52e7748`, 245 MHz, 64-beat bursts; RC5 product rollback.
RC6 delivers 9.286 / 8.013 tok/s at contexts 8 / 32.

## Active repair: two exact softmax exponentials

RTL `b0d5bb4` reduces only the batch/engine count; arithmetic, retirement
order, memories, 64-beat bursts and 245 MHz clock stay the same.
[Short checks](results/rc7-exp2-checks-2026-10-07/README.md) pass: 27 rows,
317 exact probabilities and 15 quick commands each at two/four attention heads.
Production two-head dense32 takes 15,586 cycles versus RC6's 20,557 (24.2%
less), trading some exp4 speed for lower resource and routing demand.
- Core synthesis completed 2026-10-07 at 23:13:32 PDT: 94,883 LUT, 76,418 FF,
  136 BRAM tiles, 614 DSP. This is +1,805 / +1,487 / 0 / +2 versus RC6 core
  synthesis, and saves 3,530 LUT / 2,882 FF / 0 BRAM / 4 DSP versus exp4.
  This does not establish routed timing. See the [exp2 core synthesis
  receipt](results/rc7-exp2-full-synthesis-2026-10-07/README.md), including
  the matching 76-input manifest and source hash.
The full build completed route and bit generation on 2026-10-07. WNS is
−0.161 ns (1,059 endpoints fail strict zero-slack setup), within the −0.20 ns
allowance; hold is +0.001 ns, pulse slack +0.541 ns, and unconstrained
endpoints are zero. Routing and bitgen passed, so exp2 is eligible for board
testing within the allowance. Export, package, deployment, and smoke passed.
Board correctness passed all five exact token segments and three exact hidden
captures; full model verification passed before and after. The design is not
timing-closed, and its first performance profile was contaminated by active OS
upgrades. See the [full-route receipt](results/rc7-exp2-route-2026-10-07/README.md)
and [board receipt](results/rc7-exp2-board-2026-10-08/README.md).

## Completed trial: four exact softmax exponentials

- RTL `51ede08`: dispatch batches of four scores; retire in original order.
  Keep every arithmetic operation, rounding boundary and existing memory.
- [Short checks](results/rc7-exp4-checks-2026-10-07/README.md) pass:
  27 rows, at most 32 scores; exact two/four-head attention integration.
  Production two-head dense32 attention falls 20,557 → 12,934 cycles.
- [Standalone synthesis](results/rc7-exp4-synthesis-2026-10-07/README.md):
  +5,357 LUTs, +4,367 registers, +6 DSPs, no extra BRAM.
  This is not full-design timing or a measured chatbot speedup.
- Full `system_control_0` synthesis completed 2026-10-07 at 22:20:29 PDT:
  98,413 LUT, 79,300 FF, 136 BRAM tiles, 618 DSP (+5,335 / +4,369 / 0 / +6
  versus RC6 245 MHz). The core synthesis receipt includes the 76 frozen
  inputs: [exp4 core synthesis](results/rc7-exp4-full-synthesis-2026-10-07/README.md).
- Full routed implementation and bit generation completed on 2026-10-07.
  Bitgen passed, but the final setup gate failed: WNS −0.370 ns against the
  −0.20 ns allowance, with 4,534 failing setup endpoints. Hold was +0.010 ns,
  pulse width +0.541 ns, and there were no unconstrained internal endpoints.
  Routing completed with zero unrouted nets; DRC found warnings only. The
  candidate was not exported or deployed. See the [full-route receipt](results/rc7-exp4-route-2026-10-07/README.md).

The two leading post-route paths were from head `accepted_rows` to the vector
slice payload clock-enable, and from the attention scores BRAM output to the
softmax maximum register. Existing broad datapaths remain, so this does not
isolate a single whole-design cause. One focused follow-up is selected: reduce
the exact softmax exponential engine count from four to two, preserving the
ordered arithmetic and all other datapaths, as tracked above.

## Next checks and decision

After unattended OS upgrades have cleared, collect a clean matched RC6/exp2
profile at contexts 8 and 32, decode 8, repeats 2. The first exp2 profile and
bandwidth report are retained as raw evidence but are contaminated and cannot
support a performance comparison. Make no speedup or promotion claim until a
clean profile is available.

The [RC6 head baseline](results/rc6-head-sample-2026-10-07/README.md) measures
12.96–13.26 GB/s accepted interior HP reads, with no observed read backpressure
or AR stalls. These generation-only counters cannot measure a standalone
head command; interior sampling is approximate and omits stage edges.

Burst256 is parked on its separate branch: original setup −0.319 ns exceeded
the allowance; its one incremental repair reached acceptable reported timing
but bitgen rejected four partially routed nets. No burst256 image was deployed.

After evaluating exp2, assess a faster weight-streaming clock domain if needed.
The unrun `scripts/probe_head_300.tcl` is a bounded four-port head timing gate,
including accumulator RAM-write paths; run it only after the full build ends.
Probe matvec only if head passes, before investing in clock-crossing integration.
The bounded integration review selects complete head/matvec engines, the small
diagnostic DDR engine, physical-port ownership muxes and monitors as the fast
domain (`rtl/bitnet_control.sv`); vector and attention need full AXI crossings.
Keep MMIO/controllers slow. Reserve ownership when a command is accepted,
transfer descriptors/results atomically, and release ownership only after AXI
responses/converter queues drain. Use synchronized resets and coherent counter
snapshots with explicit clock units. Engine-only clock changes are insufficient:
raw asynchronous `busy` must never select an AXI owner. Do not implement this
split before the head and matvec timing gates pass.
The current four 128-bit ports at 245 MHz cap raw delivery at 15.68 GB/s,
leaving only 6.875 ms/output for nonweight work even with ideal weight delivery.
Do not widen head arithmetic without evidence of consumer stalls.
An optimistic budget scales all RC6 weight-stage time by 245/300 and applies
exp2's dense32 attention reduction to the entire attention category, retaining
measured residual time. It yields only about **11.24 / 9.82 tok/s** at contexts
8 / 32, still needing **13.6 / 26.5 ms** saved per output. These are sensitivity
estimates, not predictions or board results; context8 attention scaling is
especially unproven. DDR efficiency and clock-crossing overhead may worsen them.
After the clock gate and fresh profiling, separate attention's QK, softmax and
weighted-V costs before selecting its next change. Existing MMIO cannot expose
that breakdown: sampled layer stage 6 includes KV management, and grouped-DMA
totals at 0x430–0x43c retain only the last child command. Substage measurement
requires instrumentation in a future planned build; do not infer it from those
totals or stale software descriptors. Generic overlap cannot hide
dependencies between layers or between LM-head selection and the next token;
Q/K/V and gate/up concurrency also competes for the same four weight ports.
One attempt and one focused repair per idea; no long tests or timing rabbit holes.
