# Fast performance plan

## Goal

Get the highest reliable end-to-end chatbot tok/s possible on Kria. Tune FMAX,
measured DDR bandwidth, traffic, compute width, area and timing together. The
design should hide memory and pipeline latency, feed its compute engines, and
avoid backpressure. RC2 stays the working rollback until a faster build passes
on-board chat.

## Try these architecture changes - up to implimenter to accept or reject or do something different than changes suggested below. 

- **Widen the active memory path:** use all 4 available HP ports for the stage running;
  improve burst length and outstanding reads; measure useful DDR bandwidth on
  the chatbot, not only in probes.
- **Size compute to the feed rate:** balance AXI, radix-3 decode, buffering,
  activation banking, matvec/attention/LM-head lanes and writes. Remove the
  bottleneck that causes starvation or backpressure.
- **Hide latency:** pipeline stages, prefetch and double-buffer tiles; overlap
  independent work; simplify redundant handshakes, copies and idle cycles.
- **Tune long-context work:** measure attention/KV stage time, then overlap or
  widen the measured bottleneck. Try tiled multi-token prefill when TTFT is the
  limiter.
- **Tune FMAX with width:** test a higher clock only with matching timing and
  board DDR measurements. Keep it only when end-to-end tok/s improves.
- **Change packing or memory layout only with evidence:** calculate bytes/token
  and include decode, placement and routing costs; preserve output correctness.

## Fast, lean development rules

- Start from `performance-head-signed-columns` (`617bb25`) on a new
  `performance-rc3` branch/worktree. Its combined-width candidate is the best
  next experiment, but placement, routed timing and Kria speed still need proof.
  Create it with:

  ```sh
  git worktree add .cache/performance-rc3-worktree -b performance-rc3 performance-head-signed-columns
  ```

  Preserve `release-rc2` (`2079716`) as rollback.
- Work in short loops: build the chosen change, deploy to Kria, measure stage
  stalls/bandwidth and chat tok/s, then decide. Skip long simulations; use a
  brief targeted simulation only when hardware cannot isolate a specific bug. Feel free to commit when milestones are reached. 
- Time-box each idea to one implementation pass and one focused repair. If it
  does not fit, close timing or show a real board gain, record the result and
  move on. No rabbit holes or endless polishing of probes.
- Keep a short log of the change, source/build identity, board result and next
  decision. Compare against RC2 with matched prompts and contexts.
- Use subagents selectively: **Astra medium** is the root agent for architecture
  decisions, bottleneck analysis and lean supervision. After architecture is
  chosen, use **Sol high** for substantial implementation only. Use **Luna high**
  for scripting or verification. Delegate independent, bounded tasks; avoid
  heavy workers unless their work is needed.

## Starting point and release check

The selected candidate combines four projection ports, long bursts, grouped
attention and a compact three-port vocabulary head. Its 99,133-LUT synthesis
result is promising; full placement, timing and board speed remain unproven.
Measure real chatbot DDR bandwidth, tok/s and stalls; theoretical or probe rates
are not wins by themselves.

Release only after timing closes and Kria chat works. Compare tok/s, TTFT,
bandwidth and stalls at matched contexts. Track interface and practical DDR-only
ceilings separately, recalculate bytes/token when traffic changes, and explain
the gap. Run broad correctness, recovery and 4096-context checks only for a
strong candidate.

## References

- [RC2 and candidate evidence](docs/rc2-pause.md)
- [Performance experiment journal](docs/performance-rc2.md) for branch details
- [Product commands and status](progress.md)
