# RC3 offline release status

The selected release candidate is repaired three-head RC3. Routed timing passes
at 100 MHz (+0.268 ns setup, +0.012 ns hold). Matched physical profiles preserve
RC2 tokens at contexts 8/128/512 and measure 3.658/2.398/1.143 decode tok/s; a
short Hello check measured 3.682 tok/s. The full-context 4096 boundary/reset
acceptance passed. Short-profile, attention, and autonomous
pause/resume/second-prompt/clear checks have passed.

Host release prerequisites and provenance checks passed: 94 tests, zero skips,
plus firmware/build-source validation ([receipt](results/rc3-release-2026-09-25/host-tests.json),
[log](results/rc3-release-2026-09-25/host-tests.log)). Fresh offline validation-package
extraction/install passed. The packaged launcher passed full model reload/readback and exact eight-token
chat at 3.666 decode tok/s. Final archive installation remains pending.

The validation archive (source `003f46d`) contains 1,392 verified files. Kria
verified the archive, extracted it into `~/bitnet-rc3-validation`, installed all
15 pinned packages without network access, and passed tokenizer checks.
[Archive receipt](results/rc3-release-2026-09-25/validation-archive.json),
[offline installation receipt](results/rc3-release-2026-09-25/offline-install.json).

The planned archive is `build/releases/bitnet-kv260-v1-rc3.tar`. It will bundle
committed source, source-matched firmware, the packed model, pinned tokenizer
assets, ARM64 Python wheels and a per-file checksum manifest for the configured
KV260 Ubuntu 22.04 / Python 3.10 image. The planned installation is
`~/bitnet-v1-rc3`. Build and verify the archive from a clean committed checkout:

```bash
.venv/bin/python -m tools.release_bundle build \
  --firmware-build . \
  --output build/releases/bitnet-kv260-v1-rc3.tar
.venv/bin/python -m tools.release_bundle verify \
  --output build/releases/bitnet-kv260-v1-rc3.tar
```

The builder verifies firmware source/artifact receipts, model contents and
pinned tokenizer/wheel hashes. It refuses to overwrite an existing archive and
checks every archived file. Retain its printed SHA256 with the release; checksums
detect corruption but are not a publisher signature. On Kria, the installed
bundle starts with `./chat.sh`; it checks reserved memory, activates firmware,
loads and verifies the model, then opens chat. Each response reports first-token
latency, decode rate, generation time, token count and context. Cold
initialization is separate from those timings.

The earlier RC1 physical offline-launcher acceptance is retained as historical
evidence in [its original receipt](results/release-candidate-2026-09-12/launcher-acceptance.json);
it does not qualify the RC3 package.

RC3 physical acceptance: [full context/recovery](results/rc3-release-2026-09-25/full-context-acceptance.json),
[launcher chat](results/rc3-release-2026-09-25/launcher-chat.json),
[full model readback](results/rc3-release-2026-09-25/launcher-model-load.json).
The 4,094-token synthetic prefill took 10,462 seconds; continuation stopped at
capacity 4,096 and clear restored the short control output. This is a physical
capacity/recovery test, not a full-context CPU-equivalence claim.
