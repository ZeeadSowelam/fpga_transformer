# FPGA transformer handoff

Updated 2026-10-07. The selected product is **RC4, 200 MHz**. The full
transformer and generation scheduler run in PL; PS handles setup, tokenization
and text I/O. Model: `microsoft/bitnet-b1.58-2B-4T`, ABI-2 radix-3 projections.

## Working product

- Matched eight-token-prompt decode: **6.460 tok/s**, **0.608 s TTFT**,
  +76.6% versus RC3. Exact outputs, hidden-state captures and pause/resume passed.
- Packaged offline install, model readback, chat/reset/quit and statistics passed.
- Timing: setup **−0.208 ns**, hold **+0.010 ns**. This is a user-accepted
  board-validated exception, not timing closure or temperature qualification.
- All current physical checks use at most **32 input tokens**. RC4 has not been
  requalified at long context; preserve the historical RC3 capacity evidence.
- [Raw acceptance](docs/results/rc4-board-2026-09-25/README.md).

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
