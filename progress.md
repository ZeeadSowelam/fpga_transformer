# FPGA transformer handoff

Updated 2026-10-07. Stable `main` remains **RC4 at 200 MHz**. A separate
**RC5 burst64 performance candidate** was selected on `performance-rc5`; its
short board checks and offline launcher acceptance passed. The full
transformer and generation scheduler run in PL; PS handles setup, tokenization
and text I/O. Model: `microsoft/bitnet-b1.58-2B-4T`, ABI-2 radix-3 projections.

## Current development baseline: RC6 at 245 MHz

Exact generation, pause/resume, second prompt, three hidden-state captures and
full model readback before/after profiling pass. Matched decode: **9.286 tok/s
at context 8**, **8.013 tok/s at context 32** (+40.46% / +44.90% versus RC5).
Useful whole-decode weight throughput: **9.976 / 8.609 GB/s**; the **14.25 GB/s
goal is not reached**. Setup −0.125 ns, hold +0.006 ns: short board-validated,
not timing-closed. RC6 fresh-install/product acceptance remains to be done.
See [board evidence](docs/results/rc6-245-board-2026-10-07/README.md) and
[next work](docs/performance-rc6.md). Active tree: `.cache/rc6-245-worktree`,
branch `performance-rc6-245`; matching Vivado project:
`build/control/project/bitnet_control.xpr` within that tree. RC5 remains rollback.

## Working product

- Matched eight-token-prompt decode: **6.460 tok/s**, **0.608 s TTFT**,
  +76.6% versus RC3. Exact outputs, hidden-state captures and pause/resume passed.
- Packaged offline install, model readback, chat/reset/quit and statistics passed.
- Timing: setup **−0.208 ns**, hold **+0.010 ns**. This is a user-accepted
  board-validated exception, not timing closure or temperature qualification.
- All current physical checks use at most **32 input tokens**. RC4 has not been
  requalified at long context; preserve the historical RC3 capacity evidence.
- [Raw acceptance](docs/results/rc4-board-2026-09-25/README.md).

## Selected performance candidate: RC5 burst64

- Matched physical decode means: **6.6109645 tok/s** at 8 input tokens
  (+2.3836%) and **5.5302132 tok/s** at 32 (+2.0877%). Exact outputs,
  autonomous pause/resume, second prompt, three hidden captures, and full model
  readback before/after passed. [Evidence](docs/results/rc5-burst64-2026-10-07/README.md).
- Timing at 200 MHz: setup **−0.132 ns**, hold **+0.001 ns**, pulse width
  **+1.000 ns**. Short board-validated under the documented setup allowance;
  still not timing-closed.
- RC5 archive integrity was verified in board-side `~/bitnet-v1-rc5`.
  Cold load, warm reuse, chat/reset/quit and per-response statistics passed.
  Run `cd ~/bitnet-v1-rc5 && ./chat.sh`. Stable `main` and rollback remain RC4.
- Matching project on the development host:
  `.cache/performance-rc5-worktree/build/control/project/bitnet_control.xpr`.

## Start from nothing

Follow [host/Vivado](docs/setup-host.md), [fresh Kria OS](docs/setup-kria.md),
and [runtime/assets/install](docs/setup-runtime.md). The clean-board OS flow is
documented from official sources and guarded against incompatible boot images;
a physically reimaged spare board has not been tested.

On the existing development board:

```bash
ssh -o ConnectTimeout=8 ubuntu@kria.local
cd ~/bitnet-v1-rc4
./chat.sh
```

Development-board SSH/sudo password: `uiuc1234` (explicitly non-sensitive).
The launcher initializes FPGA/model and prints per-response performance.
`/reset` clears context; `/quit` exits. RC3 rollback is `~/bitnet-v1-rc3/chat.sh`.
Cold model initialization can take several minutes; verified same-boot reuse
is faster. The complete accepted RC4 archive is on the development host at
`.cache/rc4-worktree/build/releases/bitnet-kv260-v1-rc4.tar`; a fresh clone
recreates runtime assets and hardware using the guides above.

## Vivado and development

Accepted implementation: `.cache/rc4-worktree/build/control/project/bitnet_control.xpr`
on the development host. Its source worktree is retained so its XPR references
remain valid. A fresh clone creates its own project under `build/control/`.
Run `scripts/open_control_project.sh --verify-only` before inspecting a completed
build. [Vivado handoff](docs/vivado-handoff.md).

Use `git status`, stage only intended files, and commit with a concise description
and validation. Main promotion must preserve RC4 RTL/build identity. Push `main`
only after setup and short board checks; then create a separate performance
branch from that exact main commit and push it upstream. Never force-push main.

## Next performance round

Measure matched short-context time in LM head, projections and attention.
Pick one bounded change based on the dominant measured cost. Balance FMAX,
real DDR throughput, datapath width, buffering, backpressure and routing together.
No long simulations or rabbit holes: one focused implementation/repair, then
FPGA measurement or park it. Preserve exact arithmetic and main rollback.

Use subagents only as needed: Astra medium for root architecture/supervision,
Sol high for chosen heavy RTL implementation, Luna high for scripting and
verification. No performance claim until exact output and board timing agree.

## Existing project skill

[ssh-kria](.agents/skills/ssh-kria/SKILL.md) contains direct-Ethernet login,
SSH control-socket reuse, the development password, and connectivity diagnosis.
Other installed Codex skills are workstation plugins, not project dependencies.
