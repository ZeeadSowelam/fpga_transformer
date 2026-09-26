# RC4 offline release

RC4 is accepted at **200 MHz** under the user's small setup-margin allowance:
setup **-0.208 ns**, hold **+0.010 ns**. It is board-validated, not timing-closed.
Exact autonomous tokens/hidden states, matched profiles, fresh offline install,
FPGA initialization, full model readback and chat/reset/quit all passed.
Matched decode is **6.460 tok/s (+76.6%)**, TTFT **0.608 s**.
[Acceptance and raw evidence](results/rc4-board-2026-09-25/README.md).

On Kria:

```bash
cd ~/bitnet-v1-rc4
./chat.sh
```

The launcher initializes FPGA/model and prints per-response statistics.
Use `/reset`, `/quit`, or `./chat.sh --max-new-tokens 8 --prompt 'Hello!'`.
First launch installs bundled dependencies and verifies the full model; the
measured cold model initialization took 216.9 s. Later launches reuse verified
resident weights when boot/file identity matches. `--full-validation` forces
reload/readback. RC3 rollback: `cd ~/bitnet-v1-rc3 && ./chat.sh`.

Archive: `build/releases/bitnet-kv260-v1-rc4.tar`, source `ef6128b`. SHA256:
`2b5614178cbc96007ccf6dff63cc7b5c782687699fbaefdccd78d2d50a061cd0`.
All 1,468 members verified on Kria before extraction; all 15 packages installed
offline. Final acceptance is separate from the archive's packaging checkpoint
and supplied as `RELEASE_ACCEPTANCE.md` beside the installed launcher.

To reproduce, use `python -m tools.release_bundle build --output <new-path.tar>`
from a clean RC4 checkout with the verified firmware/model/tokenizer/wheels.
The builder refuses overwrites and verifies source/artifact/asset hashes.
The matching Vivado project remains in the host RC4 worktree; see
[Vivado handoff](vivado-handoff.md). Prompts in this round are capped at 32
input tokens; RC4 has not been requalified at long context or across temperatures.

The following RC3 release notes are preserved for rollback history.

## RC3 offline release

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
