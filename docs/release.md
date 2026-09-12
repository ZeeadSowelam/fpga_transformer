# Offline release package

The release bundles committed source, verified 100 MHz firmware, the packed
model, pinned tokenizer assets, ARM64 Python wheels and a per-file checksum
manifest. It targets the configured KV260 Ubuntu 22.04 / Python 3.10 image.
Vivado and host reference dependencies are needed only to rebuild or audit;
the board runs the supplied firmware and model. The fresh extraction, offline installation and physical launcher demo passed.
Broader GOAL.md qualification remains open; see [the current plan](../NEW_GOAL.md).

From a clean committed checkout with the documented model and board-wheel assets:

```bash
.venv/bin/python -m tools.release_bundle build \
  --firmware-build .cache/weighted-v-four-worktree \
  --output build/releases/bitnet-kv260-v1-rc1.tar
.venv/bin/python -m tools.release_bundle verify \
  --output build/releases/bitnet-kv260-v1-rc1.tar
```

The builder checks hardware source equality with the completed build, firmware
checksums, model contents and pinned tokenizer/wheel hashes. It refuses to
replace an existing archive and verifies every archived file after writing.
Keep the printed archive SHA256 with the release. Checksums detect corruption;
they are not a publisher signature. Large release outputs remain outside Git;
source, locks and packaging instructions remain tracked.

On the already configured board, extract into a new directory and run from it.
The accelerator's reserved DDR and UIO configuration must match
[the board setup](model-and-memory.md). Do not run concurrent accelerator clients.

The verified installation is `/home/ubuntu/bitnet-v1-rc1`. Run on Kria:

```bash
cd ~/bitnet-v1-rc1
./chat.sh
```

It requests sudo if needed, checks reserved memory, activates the verified FPGA
package, loads and fully verifies the model, then starts the chatbot. On first
launch it creates the board Python environment from the bundled offline wheels.
Initialization is separate from response statistics. Each interaction reports
output-token count, first-token latency, decode tokens/s, total generation time,
and occupied context. Decode throughput excludes the first token and its prefill;
a one-token response reports no decode rate. Re-running the launcher starts a
fresh FPGA/model/chat session. It rejects concurrent launcher sessions.

```bash
./chat.sh --max-new-tokens 64
./chat.sh --prompt 'Hello!' --max-new-tokens 16 --results build/demo.json
```

Use `/reset` to clear conversation state and `/quit` to exit. A one-prompt demo
can save its generated IDs and timings for an independent host audit:

```bash
sudo .chat-venv/bin/python -m tools.chat --prompt 'Hello!' \
  --max-new-tokens 16 --results build/demo.json
sudo .chat-venv/bin/python -m tools.generation_profile --contexts 8 32 128 \
  --decode-tokens 8 --repeats 2 --results build/context-profile.json
```

Do not label the release final until the clean extraction/install/demo flow,
remaining numerical/context checks and documented requirement audit pass.
The current performance evidence is in [the optimized attention report](weighted-v-four-lanes.md).

## Verified handoff (2026-09-12)

The archive contains source `501651b62fad437dd33cbf9c7d433f266a7687de`; its
SHA256 is `bde6dd771345d56404f3914496328bbe276b3e368a400bc72a22807c7334e0a7`.
It is available at `build/releases/bitnet-kv260-v1-rc1.tar` on the host and
`~/bitnet-kv260-v1-rc1.tar` on Kria. Later commits add acceptance evidence and
handoff documentation; the tested runtime archive is unchanged.

All 939 archived files verified on Kria. A fresh offline environment installed
all 15 pinned wheels, the launcher activated the FPGA and passed control smoke,
and model loading/readback verified all 542 tensors. The demo returned
“Hello! How can I assist you today?”: 10 output tokens including EOS, 3.318 s
to first token, 1.597 decode tokens/s, 8.953 s generation. Allow several minutes
for cold initialization before `Ready.`. All 63 host Python tests passed.
[Launcher acceptance and raw results](results/release-candidate-2026-09-12/launcher-acceptance.json).

SSH and sudo password: `uiuc1234` (development board). Connect using
`ssh -o ConnectTimeout=8 ubuntu@kria.local`.

Fresh host reproduction also passes: a new Python environment and committed
source export run all 63 tests without skips and independently reproduce the
deployed model image, manifest and generated RTL packages.
[Receipt and resolved dependencies](results/fresh-host-release-2026-09-12/results.json).
This check does not repeat Vivado or deployment.
