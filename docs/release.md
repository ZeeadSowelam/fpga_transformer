# RC3 offline release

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
chat at 3.666 decode tok/s. Final archive installation and interactive reset/quit checks passed.

The validation archive (source `003f46d`) contains 1,392 verified files. Kria
verified the archive, extracted it into `~/bitnet-rc3-validation`, installed all
15 pinned packages without network access, and passed tokenizer checks.
[Archive receipt](results/rc3-release-2026-09-25/validation-archive.json),
[offline installation receipt](results/rc3-release-2026-09-25/offline-install.json).

The final archive is `build/releases/bitnet-kv260-v1-rc3.tar`, source
`1cf48d75915de033afa8562a1b60b7181bfd0a91`, installed at `~/bitnet-v1-rc3`.
SHA256: `6a8580179f141b99a45f6c75f61eaf629abdd575acdefcf843f96cbb123ad4a6`.
It includes source, firmware, model, tokenizer and offline ARM64 dependencies
for the configured KV260 Ubuntu 22.04 / Python 3.10 image. Final acceptance is
recorded [separately](results/rc3-release-2026-09-25/README.md); bundled status
pages reflect the archive's earlier packaging checkpoint.

To reproduce an archive, choose a new output filename (the builder refuses
to overwrite the accepted archive):

```bash
.venv/bin/python -m tools.release_bundle build \
  --firmware-build . \
  --output build/releases/bitnet-kv260-rc3-rebuild.tar
.venv/bin/python -m tools.release_bundle verify \
  --output build/releases/bitnet-kv260-rc3-rebuild.tar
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

To install on another equivalently configured Kria, transfer the archive, verify
it with `python3 -m tools.release_bundle verify --output /path/to/archive.tar`
from an existing project checkout, then extract into a new empty directory.
Run `./chat.sh` there; its first launch installs the bundled dependencies offline.
The configured reserved-memory/device-tree setup is required; this archive is
not an SD-card operating-system image. On the delivered board:

```bash
cd ~/bitnet-v1-rc3
./chat.sh
```

Use `/reset` and `/quit`; `./chat.sh --full-validation` forces full model readback.
Final acceptance is also supplied as `RELEASE_ACCEPTANCE.md` beside `chat.sh`.
