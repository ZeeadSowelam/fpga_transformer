# Vivado project and running-model handoff

**Verified 2026-09-12; development paused at the user's request.**
The completed project below represents the combined interleaved-QK/four-lane
weighted-V hardware in the active `bitnet-control` application on Kria.

## Open the correct project

From `/home/kyle/fpga_transformer`:

```bash
scripts/open_control_project.sh
```

The default is `--deployed`. It verifies completed build hashes and equality
with current hardware sources before opening this exact project in Vivado:

```text
/home/kyle/fpga_transformer/.cache/weighted-v-four-worktree/build/control/project/bitnet_control.xpr
```

Vivado 2025.2 opened this project read-only for inspection: `synth_1` and
`impl_1` are 100% complete, neither needs refresh, and implementation status is
`write_bitstream Complete!`. Post-route physical optimization is enabled with
`AggressiveExplore`. No new build was launched. The GUI opener itself was
checked with a substitute executable to verify its selected path without
leaving an unattended GUI process.

The older `build/control/project/bitnet_control.xpr` is a separate development
project, not the completed deployed implementation. `--working` opens it;
`--recreate` regenerates it from the current Tcl without launching synthesis.
Do not use an old project's reports as deployed timing evidence. Do not delete
the frozen worktree while using this completed project: its RTL references
point into that worktree. For future edits, use repository-owned source and
regenerate the separate development project. Never patch generated netlists.

## Hardware represented by the project

- Target: K26 `xck26-sfvc784-2LV-c`; top `system_wrapper`, block design `system`,
  accelerator module `bitnet_control` through its thin Verilog wrapper.
- Clock: 100 MHz, 10 ns constraint. Routed WNS +0.001 ns, WHS +0.007 ns;
  TNS and THS zero. Resources: 91,665 LUTs, 55,117 registers, 54.5 BRAM tiles,
  37 DSPs.
- Control: PS HPM0 to AXI-Lite at `0xa4000000`, 64 KiB; interrupts return to PS.
  HP0 serves diagnostic/head-left traffic, HP1 matvec/head-right, HP2 vector/RoPE,
  HP3 attention. The block-design Tcl owns the interconnect and address mapping.
- Model/KV/scratch reside in reserved high DDR starting at `0x800000000`, with
  2 GiB excluded from Linux allocation. Packed model size: 1,179,783,168 bytes,
  542 tensors. Layout and generated model packages agree with the verified image.
- PL executes embeddings, all 30 transformer layers, attention/softmax, FFN,
  normalization, RoPE, KV management, LM head, argmax and token scheduling.
  PS handles initialization/loading, tokenizer, chat, transport and detokenization.
  Weights are loaded into DDR by the launcher; they are not embedded in the XPR.

## Provenance and live-board agreement

Hardware source: `bcc052a`; tested runtime archive source: `501651b`.
Later commits add documentation, evidence and the host GUI opener.
All 62 hardware input hashes agree across the current checkout, frozen build
and fresh-source export. The four completed build artifacts verify. Fresh model
packing reproduces the archive image/manifest and both synthesized model packages.
[Source-to-board chain](results/release-candidate-2026-09-12/provenance-chain.json).

Read-only SSH checks confirm FPGA state `operating`; `sudo xmutil listapps`
reports `bitnet-control` active in slot 0. Installed hashes match the package:

- Firmware manifest: `ac64c2b39897231ef876f29f8064b7491f8a026736096d65855f04c55fde7cbc`.
- Programmed package payload: `93df70c1f5598d85882ff1e93d686c148c7b63e354c12c848b0f15e7f1fdfccb`.

These checks establish package identity and active application, alongside the
previous physical launcher test; they are not FPGA configuration readback.
[Vivado inspection receipt and logs](results/vivado-handoff-2026-09-12/results.json).

## Run, reproduce and resume

On Kria: `cd ~/bitnet-v1-rc1 && ./chat.sh`. SSH:
`ssh -o ConnectTimeout=8 ubuntu@kria.local`; SSH/sudo password `uiuc1234`.
The launcher initializes FPGA/model state, verifies all tensors and starts chat
with per-interaction performance statistics. Allow several minutes to initialize.
Use `/reset` and `/quit`. The fresh demo measured 1.597 decode tokens/s and
3.318 s first-token latency; longer contexts are slower.

The XPR/build outputs are local generated artifacts. Reproduction uses tracked
`rtl/`, `boards/kv260/`, `scripts/create_control_project.tcl` and
`scripts/build_control.tcl`, with the pinned model and dependency sources.
A fresh checkout must prepare `.venv` and assets as in README before building:

```bash
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch \
  -source scripts/build_control.tcl -log build-control.log -journal build-control.jou
```

This creates a new development project and runs synthesis, routing, timing gates
and artifact hashing. Do not run it merely to inspect the completed project.
[Release packaging/deployment and archive checksums](release.md),
[model/reserved-memory setup](model-and-memory.md),
[control interface](control-bringup.md),
[optimized implementation and numerical evidence](weighted-v-four-lanes.md),
[benchmark definitions](performance-measurements.md),
[full handoff and skills](../progress.md), and
[remaining requirement audit](goal-completion-audit.md) provide the detailed runbooks.

Full-context physical acceptance and generation-wide performance instrumentation
remain open. The user requested pausing after this stable, documented checkpoint;
do not begin additional R&D until they explicitly resume it. This pause does not
mean every requirement in GOAL.md has been completed.
