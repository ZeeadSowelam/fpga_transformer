# RC4 Vivado handoff

The current `rc4` worktree contains the physically tested 200 MHz design:
`/home/kyle/fpga_transformer/.cache/rc4-worktree/build/control/project/bitnet_control.xpr`.
Run `scripts/open_control_project.sh` from that worktree; `--verify-only`
passed source, completed artifact and firmware identity checks.

Final routed utilization: **89,946 LUTs, 78,779 registers, 134 BRAM tiles,
1,194 DSPs**. Setup **-0.208 ns**, hold **+0.010 ns**, pulse width **+1.000 ns**.
This is a board-validated setup exception, not timing closure. The normal build
gate rejected it; the explicit bounded export preserved the original report.
See [export instructions](rc4-timing.md#explicit-setup-margin-candidate-export)
and [physical evidence](results/rc4-board-2026-09-25/README.md).

RC4 retains the RC3 architecture below, with exact arithmetic pipelining,
four DDR AXI register slices and a two-entry matvec output FIFO. PS still
handles tokenization, initialization and text I/O; PL runs the transformer
and generation scheduling. Keep this host worktree for the matching project.

The following RC3 handoff is historical rollback information.

## RC3 rollback handoff

This checkout contains the working three-head RC3 candidate, hardware source
`6ded974`. It is deployed in `~/bitnet-v1-rc3` on Kria. The separate
QK2 and head4 experiments are parked after their bounded routing attempts.
Full-context acceptance, final offline installation and interactive launcher
checks passed. See [final acceptance](results/rc3-release-2026-09-25/README.md).

## Inspect the matching project

From this checkout:

```bash
scripts/open_control_project.sh --verify-only
scripts/open_control_project.sh
```

The default verifies hardware source hashes, completed build artifacts and
firmware package hashes, then opens `build/control/project/bitnet_control.xpr`.
The current absolute path is:

```text
/home/kyle/fpga_transformer/.cache/performance-rc3-timing-worktree/build/control/project/bitnet_control.xpr
```

`BITNET_DEPLOYED_BUILD` can select another completed checkout. `--working`
opens the local development project; `--recreate` regenerates it. Do not use
`--recreate` to inspect this accepted implementation. Keep this worktree:
the XPR references its source files. The opener verifies package provenance,
not live FPGA configuration readback.

## Verified implementation

- K26 `xck26-sfvc784-2LV-c`, top `system_wrapper`, Vivado 2025.2.
- 100 MHz: final setup slack +0.268 ns, hold +0.012 ns; no failing endpoints.
- 100,110 LUTs, 60,913 registers, 134 BRAM tiles and 1,197 DSPs.
- Four-port projection weight reads, shared activation quantization,
  three-port signed-column LM head and grouped two-query attention.
- PS control at `0xa4000000`; model/KV/scratch in 2 GiB reserved high DDR
  starting at `0x800000000`. Packed model: 1,076,318,208 bytes, 542 tensors.
- PL runs embeddings, all transformer layers, attention, normalization, RoPE,
  KV handling, LM head, argmax and generation scheduling. PS initializes the
  system and handles tokenization, transport and text I/O.

The completed build is bound by `build/control/build-receipt.json`; the packaged
firmware manifest SHA256 is
`2bff05d4363ffbd68be24e58e2b4bbb16dd109d1c1487dcbe3ae532854cda5c2`.
[Board results and timing repair](rc3-timing-repair.md) and
[performance measurements](performance-rc3.md) distinguish passed checks from
remaining release work.

## Run or rebuild

On Kria: `cd ~/bitnet-v1-rc3 && ./chat.sh`.
Connect with `ssh -o ConnectTimeout=8 ubuntu@kria.local`;
SSH/sudo password: `uiuc1234`. RC2 remains in `~/bitnet-v1-rc2` for rollback.

To reproduce in a separate prepared checkout:

```bash
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch \
  -source scripts/build_control.tcl -log build-control.log -journal build-control.jou
.venv/bin/python -m tools.control_build verify
.venv/bin/python -m tools.package_control
```

Inspecting the accepted project does not require another build. Model weights
are loaded into DDR by the launcher and are not stored inside the XPR.
