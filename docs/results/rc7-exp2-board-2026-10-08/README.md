# RC7 exp2 board correctness and contaminated profile

The exp2 firmware was exported, packaged, pushed, deployed, and passed its smoke check. The autonomous board check passed all five token segments with zero errors. All three hidden-state captures matched exactly at 5,120 bytes each; the shared capture SHA256 is `f619b8f6ed8b17983c7fd6a858a61ccafc4e6db085a14f3d6b640d543bd289c8`. Full model integrity verification passed before and after the autonomous check, covering 1,076,318,208 bytes. The board result, all three captures, deployed firmware manifest, and build receipt are preserved here.

The first exp2 profile and bandwidth report are preserved under their original contended filenames. They contain contexts 8 and 32, two repeats, and eight decode tokens per case, but unattended OS upgrades were active during collection (PIDs 74136 and 85207; see `rc7-exp2-contention.txt`). These performance measurements are contaminated and are not a valid RC6 comparison. Do not use their token rates or bandwidth values to claim a speedup or promote exp2. A clean matched profile is pending after host contention clears.

The profile JSON reports `passed: true` for its own command and telemetry checks; that does not make the workload timing uncontended. `evidence-summary.json` records the validity distinction and source hashes. `SHA256SUMS` covers every archived file.
