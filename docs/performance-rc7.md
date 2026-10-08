# RC7: reduce the measured decode bottlenecks

Goal: **14.25 GB/s useful whole-decode weight throughput**, at least
**13.265 tok/s** for this model. Component traffic is not goal completion.
Base: board-verified RC6 `52e7748`, 245 MHz, 64-beat bursts; RC5 product rollback.
RC6 delivers 9.286 / 8.013 tok/s at contexts 8 / 32.

## Active trial: four exact softmax exponentials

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
- The full build started after the burst repair terminated and remains live:
  `build/rc7-exp4-full-console.log`, project `build/control/project/bitnet_control.xpr`.
  Final timing and board results are pending. Do not restart a live run.

## Next checks and decision

Accept setup no worse than −0.20 ns at 245 MHz, nonnegative hold/pulse and
zero unconstrained endpoints; require valid routing and bitstream DRC.
Then exact short autonomous tokens/hidden state, model integrity, matched
8/32-input profiles and the three one-token head-bandwidth samples.

The [RC6 head baseline](results/rc6-head-sample-2026-10-07/README.md) measures
12.96–13.26 GB/s accepted interior HP reads, with no observed read backpressure
or AR stalls. These generation-only counters cannot measure a standalone
head command; interior sampling is approximate and omits stage edges.

Burst256 is parked on its separate branch: original setup −0.319 ns exceeded
the allowance; its one incremental repair reached acceptable reported timing
but bitgen rejected four partially routed nets. No burst256 image was deployed.

After measuring exp4, assess a faster weight-streaming clock domain if needed.
The current four 128-bit ports at 245 MHz cap raw delivery at 15.68 GB/s,
leaving only 6.875 ms/output for nonweight work even with ideal weight delivery.
Do not widen head arithmetic without evidence of consumer stalls.
One attempt and one focused repair per idea; no long tests or timing rabbit holes.
