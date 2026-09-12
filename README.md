# BitNet on Kria KV260

A chatbot runs the pinned `microsoft/bitnet-b1.58-2B-4T` model on the physical
KV260. FPGA programmable logic performs the complete transformer and token
scheduling; PS handles tokenization, chat I/O, loading and transport.

The deployed interleaved-QK/four-lane attention firmware passes 100 MHz routed
timing and physical attention, all-layer, autonomous-generation and FIFO tests.
Independent CPU audits pass the measured 8/32/128/512/1024-token histories. Decode
rates are 1.599/1.506/1.221/0.694/0.441 tokens/s respectively; the 512-token improvement
is 48.8% over the previous SLEEF baseline. These are measured workloads, not a
claim of theoretical DDR saturation. The historical position-133 divergence
has been corrected and passes the current audits.

The fresh offline release launcher passed on Kria, including FPGA initialization,
full model readback and a text response with performance statistics. Broader
4096-token, recovery and performance-instrumentation requirements remain open.
See [current implementation and evidence](docs/weighted-v-four-lanes.md),
[release plan](NEW_GOAL.md), and [handoff/access instructions](progress.md).
The complete requirements remain in [GOAL.md](GOAL.md).

## Run the packaged chatbot on Kria

The verified release is installed on Kria:

```bash
cd ~/bitnet-v1-rc1
./chat.sh
```

The launcher initializes the FPGA, loads/verifies the model, and opens chat.
Every response shows first-token latency, decode tokens/s, generation time,
token count and context use. Use `/reset` for a new conversation and `/quit`
to exit. See [release setup and packaging](docs/release.md). The physical demo returned “Hello! How can I assist you today?” at 1.597
decode tokens/s with 3.318 s first-token latency. Cold initialization takes
several minutes and is excluded from these timings.

## Open the deployed Vivado project

Run `scripts/open_control_project.sh` on the host. It opens the verified,
completed project matching the board firmware. See [Vivado handoff](docs/vivado-handoff.md)
for the exact XPR, architecture, timing, provenance and rebuild instructions.
Development is paused at the user’s request; remaining goal gates stay documented.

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
