# Parallel LM-head implementation

The isolated `parallel-lm-head` branch implements two complete `lm_head_dma`
instances behind `lm_head_partition_controller`. This follows the physical
[3.009 GB/s HP0/HP1 bandwidth measurement](port-bandwidth.md). It is now connected to `bitnet_control` with capability `0x7fff`; public
AXI-Lite/IRQ/ownership tests pass, including both ports, exact captured logits,
right-partition winners, cross-partition ties and per-port read/write faults.
It is routed and deployed on physical Kria as `0x7fff`. The full-vocabulary
head regression passes; autonomous/chat regression is in progress.

## Contract

The controller validates the complete descriptor before either child starts.
It splits a contiguous vocabulary range into two contiguous partitions, with
the left row count rounded up from half the request to a multiple of eight.
Eight BF16 logits fit in one 128-bit write beat, so only the final partition
needs padding. Each child independently caches the same 2560-element hidden
vector, reads its vocabulary rows, computes exact BF16 logits and optionally
writes its portion of the capture buffer.

For the full 128256-row vocabulary, each child handles 64128 rows. Total reads
are 41,042,560 beats, or 656,680,960 bytes: the second hidden copy adds 5120 bytes
relative to the current single-head implementation. Total captured-logit writes
remain 16,032 beats. Requests of eight rows or fewer use one child. Capture
overlapping the hidden input also uses one child, preserving the existing
in-place contract without a cross-port hidden-load race. Generation disables
capture and therefore uses both children for the full vocabulary.

Independent ready handshakes may accept the children on different cycles. The
parent ignores stale child completion until that child has accepted this command.
It remains busy until every enabled child has completed and drained its own AXI
transactions. Faults from both children are ORed, including detailed arithmetic
errors. Any fault suppresses token selection (`0xffffffff`, logit zero); the
other child still drains. Healthy results select the numerically larger BF16
logit. Equal values, including opposite signed zeros, select the left partition,
which contains the lower token indices. Each child already selects its own
lowest-index maximum.

Counters aggregate both children's accepted read/write beats and completed rows;
the cycle counter measures parent wall-clock cycles, not the sum of child times.
Busy commands and ACKs are ignored. Done remains asserted until idle ACK or a
new command. Reset must reset the parent, both children and their AXI peers
together; there is no independent abort of outstanding traffic.

## Verification

The controller suite passes 94 commands with mocked children: lengths 1–33,
vocabulary-boundary admission, delayed independent ready, both completion
orders, inactive child with stale done, in-place capture, signed-zero and
negative comparisons, infinity ties, individual and combined faults/details,
whole-descriptor rejection, hostile busy writes, joint reset and reuse.

The real dual-DMA suite passes 58 commands, including five groups of 17
checkpoint-derived rows. It uses both actual arithmetic engines and independent
queued AXI memory replicas. It compares every captured logit and selected token
against the independent exact arithmetic reference, checks both ports' write
partition boundaries and input/weight preservation, and injects read, write,
burst-marker and arithmetic faults into either partition. It also exercises
partial final beats, in-place fallback, invalid descriptors and joint reset.
This is sampled numerical evidence, not full-vocabulary physical verification.

From the isolated worktree:

```bash
python3 -m tools.sim_lm_head_partition
/home/kyle/fpga_transformer/.venv/bin/python -m tools.sim_lm_head_parallel_dma \
  --reference-root /home/kyle/fpga_transformer
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -source scripts/synth_parallel_head.tcl
```

The runners record source hashes and reject source changes during simulation.
Results are under `build/lm_head_partition_sim` and
`build/lm_head_parallel_dma_sim`. Out-of-context synthesis completes with 38,473 LUTs, 23,720 registers, four
BRAM tiles and zero DSPs. Estimated internal WNS is +4.201 ns and WHS +0.021 ns
at 100 MHz. External IO delays and placed clock skew are not modeled; these
figures do not prove integrated fit or routed timing. The two unused AXI response
low-bit warnings come from the existing DMA response checks.

Archived evidence: [controller](results/parallel-head-2026-09-12/controller.json),
[actual dual DMA](results/parallel-head-2026-09-12/dma.json), and
[synthesis](results/parallel-head-2026-09-12/synthesis.json), including report hashes.

## Integration still required

1. Completed: both AXI ports connect to HP0/HP1, with HP1 sharing the matrix
   interface and both muxes held until parent completion. Competing diagnostics
   cannot start or release ownership while a head is active.
2. Completed: capability bit 14, aggregate beat expectations in the PS head
   benchmark, build/public simulation source lists and public dual-port tests.
   Generation retains its private descriptor/selection interface.
3. Public-control/generation regressions pass. The full public layer regression
   also passes 20 commands, 126 stages and 434,560 exact BF16 intermediates,
   including ownership and fault recovery. Full Vivado implementation is the
   next gate; require source-bound receipts and passing setup/hold timing.
4. Deploy, compare complete captured vocabulary logits/selected IDs and hidden
   results against the existing independent references, and verify model
   integrity. Re-run autonomous and multi-turn chat tests.
5. Measure head latency and actual prefill/decode performance. No parallel-head
   speedup is established by the component simulations or port benchmark alone.

Public integration receipts: [control/generation](results/parallel-head-2026-09-12/public-control.json)
and [full layer](results/parallel-head-2026-09-12/public-layer.json).

## Physical comparison preparation

The currently deployed single-head `0x3fff` firmware was remeasured after updating
both the PS benchmark and board verifier to understand capability bit 14. All
13 full-vocabulary captures and 26 capture/no-capture commands pass, with the
complete resident model unchanged before/after. Mean no-capture head time is
451.465173 ms, effectively identical to the earlier single-head measurement.
All downloaded captures match both the pinned fixtures and the already archived
single-head captures byte for byte. Their existing blobs remain in
`docs/results/lm-head-2026-09-12/`; no duplicate capture blobs are archived here.
[Fresh baseline record](results/parallel-head-2026-09-12/baseline-head.json) and
[comparison](results/parallel-head-2026-09-12/baseline-head-comparison.json).

After downloading each result JSON and its adjacent capture files, run:

```bash
python3 -m tools.head_performance_compare BEFORE.json AFTER.json --fixtures build/head_fixtures
```

The comparison tool checks the actual captured data. It validates advertised traffic, model/fixture identity and every actual
capture against the reference before calculating latency or speedup. It rejects
corrupted captures even if their declared hash is changed to match the corruption.
The four board-verifier unit tests also cover capability/traffic disagreement,
missing capability, bad selection/faults and decoder-prefix validation.

A fresh autonomous baseline also passes all five generation commands and 23
output-ID comparisons, with all three 5120-byte final hidden captures matching
the independent fixture. The complete model remains unchanged before/after.
The four-token continuation takes 3.442170623 seconds, or 1.162057445 tokens/s.
[Raw autonomous baseline](results/parallel-head-2026-09-12/baseline-autonomous.json).
The captured hidden bytes are identical to the existing autonomous deployment
archive; duplicate blobs are not added. Baseline collection is complete and no
physical benchmark remains running. The routed build is still active in tool
session `12529`, with log `build/parallel-control-build.log`; it has reached
placement. The integrated control-block synthesis estimate is 77,724 LUTs,
46,080 registers, 51 BRAM tiles and 48 DSPs, before final routed optimization.

## Source-checkout test gate

A Git export of `58a056d` was verified byte for byte against all 456 tracked
files and passed all 37 Python tests without skips. The first run exposed a
missing README prerequisite: the four PyTorch numerical tests need the five
hash-pinned upstream source files. Running `tools.fetch_reference` fixed the
missing inputs; README and the host quickstart now include this step and the
reference/chat dependencies. The download used the existing read-only,
hash-checked source downloader.

This check reused the host Python environment and pinned tokenizer assets.
It does not establish fresh dependency installation, full model preparation or
the complete clean-checkout build/deploy/chat gate. [Receipt and environment](results/parallel-head-2026-09-12/source-checkout-tests.json)
and [test output](results/parallel-head-2026-09-12/source-checkout-tests.log).

The same exported checkout subsequently passed all 37 tests in a **new venv**
with freshly installed NumPy, CPU PyTorch, tokenizer and Jinja dependencies.
The pinned tokenizer assets were copied into that checkout after hash checks;
there was no dependency on the development venv during this run.
[Fresh-environment receipt](results/parallel-head-2026-09-12/fresh-environment-tests.json),
[test log](results/parallel-head-2026-09-12/fresh-environment-tests.log), and
[resolved host packages](results/parallel-head-2026-09-12/host-environment.txt).

Fresh model packing in that environment reproduced the 1,179,783,168-byte image
and manifest byte for byte. Independent verification compared all 542 tensors
to the pinned checkpoint. Both generated model/layer packages match the existing
model package or committed RTL, respectively. This reused only the hash-verified
checkpoint input, not the packed output. [Reproduction receipt](results/parallel-head-2026-09-12/fresh-model-reproduction.json)
and [independent verification](results/parallel-head-2026-09-12/fresh-model-reproduction.log).
Full routed build, deployment and demo acceptance remain separate gates.

## Routed deployment and physical head result

The completed source/artifact receipt verifies. At 100 MHz, routed WNS is
+0.061 ns and WHS +0.011 ns, with 83,418 LUTs, 52,472 registers, 51 BRAM tiles
and 48 DSPs. The package is active on Kria as capability `0x7fff`; the installed
manifest hash matches the local package. MMIO, measured clock (100.004 MHz),
interrupts and 39 scalar-reference packets / 3857 beats pass.

All 13 full-vocabulary captures (1,667,328 BF16 logits), selected tokens, beat
counts, hidden input checks and canaries pass. Full resident model readbacks
pass before/after. Downloaded logits also match the independent fixture bytes
on the host. Mean no-capture head time is **225.734705 ms**, compared with the
fresh single-head baseline of 451.465173 ms: **1.999981× speedup** and 2.909 GB/s
accepted read throughput. This is measured physical head performance, not yet
an autonomous-generation speedup claim. Captures are byte-identical to the
existing single-head archive; duplicate blobs are not committed.

[Build receipt](results/parallel-head-2026-09-12/build-receipt.json),
[deployed manifest](results/parallel-head-2026-09-12/deployed-manifest.json),
[activation/smoke](results/parallel-head-2026-09-12/deployment.json),
[head measurements](results/parallel-head-2026-09-12/head-results.json), and
[independently checked comparison](results/parallel-head-2026-09-12/head-comparison.json).
