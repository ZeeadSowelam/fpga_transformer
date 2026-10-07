# RC4 Vivado handoff

The preserved `rc4` worktree contains the physically tested 200 MHz design:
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

For a fresh checkout, follow [host build setup](setup-host.md); generated
projects and bitstreams are not stored in Git. Historical RC3 implementation
and rollback evidence is retained in [RC3 acceptance](results/rc3-release-2026-09-25/README.md).
