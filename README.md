# BitNet on Kria KV260

This repository is implementing `microsoft/bitnet-b1.58-2B-4T` in programmable
logic. The full objective is [GOAL.md](GOAL.md). A working chatbot now runs on
physical KV260: PL owns embeddings, all thirty layers, final norm, the BF16 LM
head, greedy selection and autonomous token scheduling. PS handles tokenization,
text I/O and control transport. Fixed-token autonomous tests and an actual
multi-turn chat pass. The deployed parallel LM head is 2× faster, lifting measured
short-context continuation to 1.575 tokens/s. Broader CPU/prompt/context validation, optimization and a
clean-checkout audit remain before the full project is complete. A longer-context
[audit](docs/context-reference-audit.md) now identifies a decoder-side token
divergence at position 133; fixing it is the current priority.

The product target is a usable chatbot on the physical KV260. The entire
transformer forward pass must execute in FPGA programmable logic; the PS is only
the host-facing layer for tokenization, chat I/O, token transport, and
detokenization, and cannot perform the transformer computation in software.

Next validate broader chat/context traces and optimize measured performance. Use
[`NEW_GOAL.md`](NEW_GOAL.md) for the
development plan, [`progress.md`](progress.md) for handoff details, and the
[current parallel-head chatbot deployment](docs/parallel-lm-head.md) for hardware evidence and limitations.
The [context and SOM power benchmark](docs/context-performance.md) measures
prefill, first-token latency and continuation throughput on the board.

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
