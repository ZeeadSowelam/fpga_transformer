# RC4 physical acceptance checkpoint

200 MHz candidate, routed setup -0.208 ns / hold +0.010 ns. Accepted for
short board validation under the explicit setup-margin allowance; not timing-closed.

- Autonomous five-case test passed: exact token IDs and all three hidden-state
  captures, pause/resume, second prompt, clear, full model integrity before/after.
- Matched RC3 comparison passed for both eight-input-token repetitions.
  RC4: **6.460 tok/s**, **0.608 s TTFT**; RC3: 3.658 tok/s, 1.027 s TTFT.
  Decode improvement: **76.6%**. No long-context testing this round.
- INA260 VCC_SOM decode mean: about 5.07 W (PS/PL/DDR, not wall power).
- Matching Vivado source/artifact/package verification passed via
  `scripts/open_control_project.sh --verify-only`.

Raw results, comparison and firmware identity are adjacent. The development
model directory initially contained an obsolete ABI1 image; it was preserved
as `~/bitnet/build/model-abi1-before-rc4`. The test uses the verified ABI2 RC3
model image through `~/bitnet/build/model`. No model weights were changed.

Fresh offline RC4 installation and launcher acceptance are still pending.
