# FPGA Transformer Handoff

**Updated:** 2026-09-25 · **Selected product:** repaired three-head RC3

## Current status

RC3 runs `microsoft/bitnet-b1.58-2B-4T` on the KV260, with transformer
inference and token scheduling in PL. Routed timing passes at 100 MHz (+0.268 ns
setup, +0.012 ns hold). Matched profiles preserve RC2 token IDs at contexts
8/128/512 and measure 3.658/2.398/1.143 decode tok/s; short Hello measured
3.682 tok/s. See the [RC3 evidence and history](docs/performance-rc3.md).

Host release checks passed: 94 tests, zero skips, plus firmware/build provenance
([receipt](docs/results/rc3-release-2026-09-25/host-tests.json),
[log](docs/results/rc3-release-2026-09-25/host-tests.log)). Physical attention,
autonomous pause/resume, second-prompt, clear-between-scenarios and ordinary
short-profile checks have passed. The full-context 4096 boundary/reset run is
still active and has not passed. Fresh offline RC3 extraction/install and the
product-launcher demo remain pending.

## Board and release handoff

The active board installation is `~/bitnet-performance-rc3`; RC2 remains the
rollback. Connect with `ssh -o ConnectTimeout=8 ubuntu@kria.local`; the local
`ssh-kria` skill covers connection troubleshooting. Do not interrupt the active
full-context acceptance.

The selected final installation path is planned as `~/bitnet-v1-rc3`. The
archive `build/releases/bitnet-kv260-v1-rc3.tar` is planned, not yet built or
accepted. After the pending physical checks, host-side release commands are in
[release instructions](docs/release.md). The matching XPR, build receipt and
rebuild procedure are in the [Vivado handoff](docs/vivado-handoff.md).

QK2 `aea1a94` and head4 `cf20af1` are parked; no further architecture trials
are planned for this release. Keep the RC3 raw results in `docs/results/`
unchanged.
