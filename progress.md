# FPGA Transformer Handoff

**Updated:** 2026-09-25 · **Released product:** RC4 at 200 MHz

RC4 is complete on branch `rc4`, starting from RC3 `e879c4d`, and meets
the revised target of at least 200 MHz. See [RC4 progress](docs/rc4-timing.md) and
[the current goal](RC4_GOAL.md). RC4 is deployed for validation at 200 MHz: exact short output and hidden-state checks pass, with 6.460 tok/s (+76.6%) and 0.608 s TTFT. Setup is -0.208 ns, hold +0.010 ns; this is board-validated, not timing-closed. Fresh offline installation, full model readback, chat/reset/quit and statistics passed. See [RC4 board evidence](docs/results/rc4-board-2026-09-25/README.md).
Validation this round is capped at 32 input tokens; no long-context reruns.

## Current RC4 handoff

On Kria: `cd ~/bitnet-v1-rc4 && ./chat.sh`. Connect with
`ssh -o ConnectTimeout=8 ubuntu@kria.local`; SSH/sudo password `uiuc1234`.
Host branch/worktree: `rc4`, `~/fpga_transformer/.cache/rc4-worktree`.
Open the matching project there with `scripts/open_control_project.sh`.
Archive: `build/releases/bitnet-kv260-v1-rc4.tar`, source `ef6128b`.
[Release instructions](docs/release.md), [acceptance](docs/results/rc4-board-2026-09-25/README.md).
RC3 is preserved at `~/bitnet-v1-rc3`; use its launcher to roll back.
No more R&D this round. Future trials stay bounded and require a new request.

## Historical RC3 status

RC3 runs `microsoft/bitnet-b1.58-2B-4T` on the KV260, with transformer
inference and token scheduling in PL. Routed timing passes at 100 MHz (+0.268 ns
setup, +0.012 ns hold). Matched profiles preserve RC2 token IDs at contexts
8/128/512 and measure 3.658/2.398/1.143 decode tok/s; short Hello measured
3.682 tok/s. See the [RC3 evidence and history](docs/performance-rc3.md).

Host release checks passed: 94 tests, zero skips, plus firmware/build provenance
([receipt](docs/results/rc3-release-2026-09-25/host-tests.json),
[log](docs/results/rc3-release-2026-09-25/host-tests.log)). Physical attention,
autonomous pause/resume, second-prompt, clear-between-scenarios and ordinary
short-profile checks have passed. The full-context 4096 boundary/reset run passed;
[receipt](docs/results/rc3-release-2026-09-25/full-context-acceptance.json). Fresh offline validation-package extraction/install passed, including all
15 pinned packages and tokenizer checks. The offline product launcher passed full model readback and exact eight-token
chat at 3.666 decode tok/s; [chat receipt](docs/results/rc3-release-2026-09-25/launcher-chat.json),
[model readback](docs/results/rc3-release-2026-09-25/launcher-model-load.json); [installation receipt](docs/results/rc3-release-2026-09-25/offline-install.json).

## Board and release handoff

The final board installation is `~/bitnet-v1-rc3`; RC2 remains the
rollback. Connect with `ssh -o ConnectTimeout=8 ubuntu@kria.local`; the local
`ssh-kria` skill covers connection troubleshooting. SSH/sudo password: `uiuc1234` (development board). The full-context acceptance process exited successfully.

Run `cd ~/bitnet-v1-rc3 && ./chat.sh`. The final archive is
`build/releases/bitnet-kv260-v1-rc3.tar`, source `1cf48d7`.
Final installation passed offline dependencies, FPGA initialization, full model
readback, two identical chat replies across `/reset`, and clean `/quit`.
[Final acceptance](docs/results/rc3-release-2026-09-25/README.md) records the
archive identity and evidence. [Release instructions](docs/release.md) and
[Vivado handoff](docs/vivado-handoff.md) cover installation and the matching XPR.
R&D is finished for this release; preserve this source/build worktree.

QK2 `aea1a94` and head4 `cf20af1` are parked; no further architecture trials
are planned for this release. Keep the RC3 raw results in `docs/results/`
unchanged.

## Source and everyday commands

Selected source branch: `performance-rc3-timing`, host worktree
`~/fpga_transformer/.cache/performance-rc3-timing-worktree`. The root
`performance-rc2` checkout holds the experiment index; `release-rc2` preserves
the rollback product. Do not edit RTL in the accepted build worktree; create
a new branch/worktree for later experiments. Commit reviewed changes with:

```bash
cd ~/fpga_transformer/.cache/performance-rc3-timing-worktree
git status --short
git diff
git add <reviewed-files>
git commit -m 'Describe the change'
```

- `./chat.sh`: initialize FPGA/model and chat; `--prompt TEXT --results PATH`
  saves a single interaction. `/reset` clears context; `/quit` exits.
- `scripts/open_control_project.sh --verify-only`: check source/build/package
  identity; omit the flag to open Vivado.
- `.venv/bin/python -m tools.release_bundle`: build/verify offline archives;
  exact arguments are in [release instructions](docs/release.md).
- `tools.generation_profile`: board timing profiles; use matched contexts,
  `--decode-tokens N --repeats N --results PATH`.
- `tools.full_context_acceptance --results PATH`: long physical capacity/reset
  check, invoked with the board Python environment and sudo.
- `tools.control_build verify` and `tools.package_control`: validate the
  accepted build and package its firmware. Never bypass the timing gate.

## Skills

[ssh-kria](.agents/skills/ssh-kria/SKILL.md) is the project-local skill for
Ethernet, SSH, sudo and connection recovery. Host-provided skills are
`imagegen` (images), `openai-docs` (OpenAI tooling), `plugin-creator` and
`plugin-management` (plugins), `skill-creator` and `skill-installer` (skills).
Their locations are in the session skill catalog; they are not chatbot runtime
dependencies.
