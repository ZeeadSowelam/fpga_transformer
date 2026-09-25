# RC3 performance session — 2026-09-25

## Current experiment

Branch `performance-rc3` starts at `617bb25` (compact signed-column head,
four projection ports). All 74 recorded build inputs match the preserved
candidate synthesis receipt. `release-rc2` at `2079716` remains rollback.

A fresh full Vivado build is running in this worktree, preserving the original
stopped project and avoiding relocated project paths. Command:

```sh
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch \
  -source scripts/build_control.tcl \
  -log build/rc3-initial.log -journal build/rc3-initial.jou \
  > build/rc3-initial-console.log 2>&1
```

The first gate is full-chip fit and routed setup/hold closure at 100 MHz.
There is no accepted RC3 bitstream or measured speedup yet. Inspect the live
process and log before restarting anything. Initial tool session: `92526`.

## Board baseline

SSH works; the board rebooted before this session. RC2 loaded successfully and
its control smoke check measured 99.996 MHz. A cold model validation and short
chat are running in SSH session `28002`:

```sh
cd ~/bitnet-v1-rc2
./chat.sh --prompt Hello --max-new-tokens 8 --results build/rc3-baseline-chat.json
```

Wait for full model readback and chat completion before profiling or deploying.
Preserve the output token IDs for a matched candidate comparison.

## Decisions for the next measurement

- Current projection readers use 64-beat bursts; the LM-head DMA still uses
  the default 16. Existing contiguous-head probes justify trying 64 after the
  combined candidate establishes a physical baseline.
- The prior combined 125 MHz experiment failed setup at -1.352 ns. Choose
  pipeline repairs from actual new routed paths before another clock trial.
- RC2's measured context-8 head takes about 0.155 s of 0.345 s/token;
  at context 1024 the head is only about 10.5% of decode time. Improving the
  head alone cannot solve long-context performance. Use matched board stage
  measurements to select the next attention/KV change.

Follow [the active plan](../PERF_GOALPLANsep25.md): one implementation attempt
and one focused repair per idea, then keep or park it based on physical results.
