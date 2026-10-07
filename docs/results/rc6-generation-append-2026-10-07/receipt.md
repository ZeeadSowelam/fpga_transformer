# Registered generation append write candidate

Base `20b7f11dc679d74bb4146cfcd14482da36eb2f05`. The controller now captures an accepted external append's 13-bit address, 17-bit token and valid bit, then writes token BRAM on the following clock. Append acceptance and `append_position` still advance on the original edge. A clear/reset cancels pending validity; address and data registers do not need reset. Generated-token pushes retain the existing BRAM write path.

The pending append commits on the edge that can accept a subsequent start command. `READ_TOKEN` is entered on that edge and performs its synchronous RAM read on the next edge, so the final prompt token is available. The testbench asserts that a pending external write and generated push never overlap in reachable operation. `append_ready` retains its live busy/fault/output exclusion checks; no availability state was captured.

## Bounded verification

`/home/kyle/fpga_transformer/.venv/bin/python -m tools.sim_generation --quick` **PASS**: 23 commands with `CONTEXT=32`, mocked decoder/head children, 8 consecutive one-per-clock appends followed by an immediate start, pending-write reset cancellation (sentinel RAM check), generated-token push, clear/fault/reuse, output stalls, and full 32-token capacity. `build/generation_sim_quick/results.json` records the source hashes and scope. This is scheduling and token-order validation, not model arithmetic or DMA verification.

The unchanged base RTL was also elaborated with the same updated 32-token testbench (`PIPELINED_APPEND=0`, because the base lacks the new internal append-valid register; no candidate-only sentinel plusarg). Baseline and candidate both **PASS 23 commands and finish at 11730 ns**. The candidate enabled the pending-write sentinel and no-overlap assertions. The matching total deterministic test duration supports unchanged external scheduler cadence; no per-command physical latency measurement was made.

## Timing scope and source hashes

The motivating full-system routed path was layer sequence state through matvec busy and generation append availability to token BRAM enable, −0.654 ns. This candidate removes live append acceptance from the BRAM write enable. **No OOC synthesis, full build, route, or board test was run**; area and full-system timing remain unmeasured. The new event adds one internal RAM-write cycle and nominally 31 event flops before synthesis optimization.

| Source | SHA-256 |
|---|---|
| Base `rtl/generation_controller.sv` | `ea4b2c659eb1fd1891faa95d326a6f04c000ad0c132ab61fa881d244e6c74d27` |
| Candidate `rtl/generation_controller.sv` | `15938cdc25396160d14bc1fc511d12c052393586bb3523ab9170acd22f2b9e69` |
| `tests/generation_controller_tb.sv` | `b44d802f0dfddf33783dea2e3d9b2fbdd0995f6fb89f660797639582efc9c78c` |
| `tools/sim_generation.py` | `1991a62e3d88efae7b414ae257451b7084a145f441fff5229232db51b0ed4f7a` |
