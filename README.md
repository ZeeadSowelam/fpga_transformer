# BitNet on Kria KV260

**RC4 runs at 200 MHz:** exact short board checks pass; matched decode is
**6.460 tok/s**, up **76.6%** over RC3, with **0.608 s** first-token latency.
Routed setup is -0.208 ns (hold +0.010 ns): accepted under
the user's small-margin allowance, not timing-closed. Fresh offline installation,
FPGA initialization, full model readback and interactive chat/reset/quit passed;
RC3 remains the rollback. See the
[RC4 goal](RC4_GOAL.md), [timing history](docs/rc4-timing.md), and
[board evidence](docs/results/rc4-board-2026-09-25/README.md).
Tests this round use at most 32 input tokens.

The product runs `microsoft/bitnet-b1.58-2B-4T` with the
transformer and token scheduling in FPGA programmable logic. RC3 is the
repaired three-head design; it closes routed 100 MHz timing and preserves the
RC2 token IDs in matched physical profiles. Physical full-context capacity and
recovery acceptance and the fresh offline package launcher have passed.

Historical RC3 measured decode rates are 3.658, 2.398, and 1.143 tokens/s at contexts
8, 128, and 512. The short Hello response measured 3.682 tokens/s. These
workloads and source/build receipts are recorded in
[the RC3 results](docs/performance-rc3.md) and
[the timing-repair report](docs/rc3-timing-repair.md). Physical full-context
boundary/reset acceptance passed, as did pause/resume, second-prompt and clear
checks. The offline launcher passed full model readback and an eight-token
chat at 3.666 decode tokens/s. Full-context synthetic prefill took 2 h 54 min;
capacity acceptance does not claim CPU numerical equivalence at full context.
See [the release status](docs/release.md),
[the handoff](progress.md), and [the current finish plan](PERF_GOALPLANsep25.md).

## Run RC4 on Kria

The accepted offline bundle is installed in `~/bitnet-v1-rc4`:

```bash
cd ~/bitnet-v1-rc4
./chat.sh
```

The launcher initializes the FPGA, loads and verifies the model, and opens
chat. Each response reports first-token latency, decode tokens/s, generation
time, token count, and context use. Use `/reset` for a new conversation and
`/quit` to exit. The 4,096-token capacity includes the conversation and output.

## Open the deployed Vivado project

Run `scripts/open_control_project.sh` on the host. It opens the verified,
completed project matching the board firmware. See [Vivado handoff](docs/vivado-handoff.md)
for the exact XPR, architecture, timing, provenance and rebuild instructions.

## Reproduce the current checkpoint

Use Python 3.12 with `venv` support and Vivado 2025.2 for RTL checks:

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt -r requirements-chat.txt
.venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
python3 -m tools.fetch_model
python3 -m tools.fetch_reference
python3 -m tools.gen_model_spec --check
.venv/bin/python -m unittest discover -s tests -v
.venv/bin/python -m tools.pack_model
.venv/bin/python -m tools.verify_model
.venv/bin/python -m tools.sim_dot --checkpoint .cache/model/model.safetensors
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -source scripts/synth_dot.tcl -log build/synth_dot.log -journal build/synth_dot.jou
```

The full Python suite needs the pinned reference sources as well as PyTorch.
`fetch_reference` downloads and verifies the five files listed in the source
lock; installing PyTorch alone leaves four numerical tests unable to run.
Chat tests also need the tokenizer/Jinja dependencies and pinned tokenizer
assets downloaded by `fetch_model`. Do not count skipped optional tests as a
complete numerical/chat validation.

`VIVADO_BIN` or `tools.sim_dot --vivado-bin` overrides the simulator location.
The download needs about 1.2 GB, the generated image another 1.2 GB. The tracked
[source lock](model/source.lock.json) pins immutable revisions, sizes, and SHA-256
hashes for weights, tokenizer, configuration, and license. It is the repository's
reproducible large-artifact mechanism; binary downloads and generated build
outputs stay in ignored `.cache/` and `build/` directories.

If the host lacks `ensurepip`/`python3-venv`, the project can bootstrap pip locally
without changing the system Python (this was used on the development host):

```bash
python3 -m venv --without-pip .venv
mkdir -p .cache
curl --fail --location https://bootstrap.pypa.io/pip/pip.pyz --output .cache/pip.pyz
.venv/bin/python .cache/pip.pyz install -r requirements.txt -r requirements-chat.txt
.venv/bin/python .cache/pip.pyz install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
```

The source checkpoint is never executed. Its safetensors inventory is validated
against the model contract. Packing preserves all BF16 bits and ternary values.
The verifier compares every packed weight against the original row/column
position independently of the packer's conversion routine.

## Source organization

| Path | Purpose |
| --- | --- |
| `model/` | Pinned model provenance, checkpoint inventory, generated DDR layout |
| `tools/` | Download, pack, verify, generate constants, simulate |
| `rtl/` | New accelerator RTL and generated model constants |
| `tests/` | Model contract tests and numerical/protocol simulation |
| `scripts/synth_dot.tcl` | K26 primitive synthesis, placement, routing, timing |
| `scripts/board_probe.sh` | Read-only board inventory, run as root on the KV260 |
| `scripts/build_control.tcl` | Fresh PS/PL design and timing-checked bitstream |
| `scripts/create_control_project.tcl` | Project/block-design only (no runs); GUI and batch share this |
| `scripts/open_control_project.sh` | Open or recreate the control project in the Vivado GUI |
| `scripts/probe_control.sh` | Fast out-of-context synth of `bitnet_control` |
| `boards/kv260/`, `tools/board_memory.py` | Boot reservation configuration and verification |
| `ps/`, `tools/kria_control.py` | C UIO test application and hardware iteration commands |
| `scripts/sv_wrapper.py` | SystemVerilog-to-Verilog BD adapter generator (`--no-project`) |
| `progress.md` | Engineering handoff and path to a working chatbot |

See [model and memory design](docs/model-and-memory.md),
[board bring-up](docs/board-bringup.md), and [development status](docs/status.md).
The [control bring-up guide](docs/control-bringup.md) gives build, deployment,
interrupt, and physical arithmetic verification commands.
The [DDR guide](docs/ddr-bringup.md) documents memory tests and bandwidth counters.
The [matrix guide](docs/matvec-bringup.md) covers checkpoint projections and their
physical verification.
The [numerical contract](docs/numerical-contract.md) documents BF16 rounding,
the pinned CPU layer oracle, and the verified shared-exponent coefficient converter.

The [activation quantizer](docs/activation-quantizer.md) explains the exact FP32
operation boundaries, compact ROM construction and physical verification.

The [resident model guide](docs/resident-model.md) covers full-image loading,
readback and projections using resident weight/scale addresses. All 112 resident
fixtures pass, verifying 364,544 outputs, including 113,920 complete BF16 outputs.
