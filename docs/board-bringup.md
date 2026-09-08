# KV260 bring-up

Observed on the physical board, 2026-09-08:

| Property | Observation |
| --- | --- |
| SSH | `ubuntu@kria.local`, password authentication via PTY works |
| Board DT model | ZynqMP KV260 revB |
| OS | Ubuntu 22.04.4 LTS |
| Kernel | 5.15.0-1027-xilinx-zynqmp |
| DFX manager package | 2023.1+5918fb3-0ubuntu0xlnx2 |
| FPGA manager | `fpga0`, state `operating` |
| Active firmware | `k26-starter-kits`, XRT_FLAT, slot 0 |
| Boot artifacts | `/boot/firmware/boot.scr.uimg`, `image.fit` |
| DDR DT ranges | `[0, 0x80000000)`, `[0x800000000, 0x880000000)` |
| Current reservation | PMU at `0x7ff00000`, 1 MiB; no accelerator reservation |
| Current kernel CMA request | `cma=1000M` |

Use the repository's ssh-kria skill for the authenticated SSH control socket.
`scripts/board_probe.sh` collects a privileged read-only inventory, including the
live device tree. The 2026-09-08 raw output is at ignored
`build/board/inventory.txt`. Non-root `/proc/iomem` masks physical addresses, and
non-root `xmutil listapps` cannot access the DFX socket; use `sudo` for these probes.

AMD's [UG1630 DFX manager guide](https://docs.amd.com/r/en-US/ug1630-kria-som-apps-developer-ubuntu/dfx-mgrd)
and [Ubuntu KV260 deployment example](https://xilinx.github.io/kria-apps-docs/kv260/2022.1/build/html/docs/aibox-reid/docs/app_deployment_aib.html)
describe firmware packages under `/lib/firmware/xilinx/<app_name>` and activation
through `sudo xmutil unloadapp` / `sudo xmutil loadapp <app_name>`.
The installed starter package contains a `.bit.bin`, `.dtbo`, and `shell.json`
with `shell_type: XRT_FLAT` and `num_slots: "1"`.

The next deployment milestone should build a fresh PS/PL control and DDR test
design with repository-owned Tcl and package it for this installed mechanism.
The observed package is evidence for selecting the mechanism, not proof that a
custom accelerator package has been deployed successfully.

The upper 2 GiB are currently Linux System RAM. Do not write model data there yet.
Reservation must take effect during boot before normal allocation; loading a
runtime overlay declaring reserved memory does not remove already allocated RAM.
Inspect and back up the FIT/boot-script flow, add an appropriate boot-time
reservation, reboot, then confirm the live DT and privileged `/proc/iomem` before
any MMIO loader accepts that region. Deployment automation, boot reservation, and
rollback are still pending. No boot or FPGA configuration has been changed yet.

The inspected boot script explicitly supports `/boot/firmware/user-override.dtb`.
This provides a reservation path without rebuilding the kernel FIT: extract the
matching base DTB (`fdt-smk-k26-revA-sck-kv-g-revB.dtb`, image index 6 in the observed
FIT), add the reservation in a repository-owned transformation, and install the
override after validating it. Preserve the FIT and boot script, and back up any
pre-existing override. Removing the override restores the original DT selection.
Use the FIT's base DTB, not a dump of the live tree with active FPGA overlays.
`build/board/fit-info.txt` and `boot-script.txt` record the inspected artifacts.
The systemd unit is `dfx-mgr.service` (the executable/socket name uses `dfx-mgrd`).
