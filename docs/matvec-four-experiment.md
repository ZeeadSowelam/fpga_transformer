# Four-port projection experiment

Branch `performance-matvec-four` starts from `b4db01f` (the combined 125 MHz
experiment). It is separate from the active synthesis and board candidates.

`matvec_partition_controller` and `matvec_parallel_dma` now accept
`PORTS=1|2|4`, defaulting to two. Each active child receives contiguous output
rows; every partition boundary is on a complete 128-bit output beat. The
existing two-port split is preserved, including its uneven final partition.
Four-port splits distribute whole output beats; empty partitions never launch.
Global range/overlap checks precede child admission, and ownership lasts until
all enabled children have completed. Counters and errors combine launched
children only.

Controller simulation passes 302 cases at each width (906 total): every
admitted column width through 6912, small/tail rows and model dimensions,
integer/BF16 outputs, delayed child readiness, stale completion flags, child
errors, 13 malformed descriptors, pending-command reset and recovery, ACK,
and exactly-once row coverage. Receipts in `results/matvec-four-2026-09-20/`
bind each run to its source hashes. Reproduce with:

```bash
.venv/bin/python -m tools.sim_matvec_partition --ports 1
.venv/bin/python -m tools.sim_matvec_partition --ports 2
.venv/bin/python -m tools.sim_matvec_partition --ports 4
```

These tests use behavioral child engines. Real four-port DMA arithmetic,
output canaries, AXI fault/drain handling, public-control ownership, full-layer
integration, physical fit/timing and board performance remain unverified.
The accelerator still instantiates the default two-port projection. Next,
parameterize its existing real-DMA numerical testbench, then connect HP2/HP3
under exclusive projection ownership and run the public layer regression.
Do not claim a four-port projection speedup until complete physical workloads
pass. Replicating activation preparation may limit gains; assess those cycles
and resource pressure before choosing replication over shared preparation.
