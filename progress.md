# FPGA Transformer Handoff Progress

**Last updated:** 2026-09-10
**Repository:** `/home/kyle/fpga_transformer`
**Branch:** `main`

## Read this first

The project now has a working, timing-closed KV260 control, DDR, quantization, matrix-vector, model-image, and resident-weight path. The complete Microsoft BitNet 2B-4T transformer is **not complete**: RMSNorm, attention, FFN sequencing, KV-cache scheduling, logits, tokenization, and prompt-to-text chatbot behavior remain.

The latest milestone loads the complete packed model image into reserved DDR and reads weights and scales from that resident image. Reserved DDR is volatile across reboot, so redeploy and reload the model after every board reboot. [`GOAL.md`](GOAL.md) remains the requirements source; [`docs/status.md`](docs/status.md) has the shorter project status.

## Definition of done

The goal is complete only when the pinned Microsoft BitNet 2B-4T checkpoint runs in PL on the KV260, with model and KV cache resident in DDR, exact BF16/quantized arithmetic validated against the CPU reference, and a usable tokenizer/chat-template/chatbot path producing tokens and text. The final handoff also needs reproducible build/deploy instructions and measured physical prefill/decode performance.

## Verified state

### Source and model

- Latest commits: `e4e82eb model: load and verify complete resident image on KV260`, `1d8edd8 reference: capture normalization and activation inputs for layer RTL`, and `1cc70f3 quant: verify complete BF16 input projections on KV260`.
- Pinned checkpoint SHA256: `8143ae115ed6babe5e5ada8fb8c5b769d8f417802b2db042ad98b4f7ed73975b`.
- Packed image: 1,179,783,168 bytes, 542 tensors, SHA256 `3fd994987d8f655792a2092b3dcddd760e6050b075690ec20c74bbb422bb1a67`.
- Dimensions: 30 layers, hidden 2560, FFN 6912, 20 query heads, 5 KV heads, head size 128, vocabulary 128256, context 4096.
- RMS epsilon `1e-5`; RoPE theta `500000` with half split; squared ReLU gate*up; tied BF16 embedding/LM head.

### KV260 board

- Target: `ubuntu@kria.local`, hostname `kria`, Ubuntu 22.04.4, kernel `5.15.0-1027-xilinx-zynqmp`.
- Last observed board address: `10.42.0.67`; laptop direct Ethernet `10.42.0.1/24` on `enx00e04cb33560`.
- FPGA was `operating`; control UIO was `/dev/uio4` at `0xa4000000`, size 64 KiB.
- Reserved no-map DDR is `[0x800000000, 0x880000000)` (2 GiB), generated from `boards/kv260/memory.json`.
- Scratch physical base `0x859121000`, 16 MiB.
- KV cache: 314,572,800 bytes, shape `[30,2,5,4096,128]`, BF16.
- Last observed boot ID: `6057d6d1-14cb-4ff3-b298-d23a2d2c5c5a`.

### PL and physical evidence

- Vivado 2025.2, part `xck26-sfvc784-2LV-c`, 100 MHz target.
- Timing: WNS `+0.794 ns`, WHS `+0.011 ns`, TNS/THS zero, zero unconstrained internal endpoints.
- Resources: 11,520 LUTs, 7,766 FFs, 34 BRAM tiles, 2 DSPs.
- Capabilities register `0x0000007f` (IRQ, dot, DDR, matrix, int16, BF16 output, BF16 input); register ABI 1.
- [`docs/results/activation-quantization-2026-09-10.json`](docs/results/activation-quantization-2026-09-10.json): 128 scratch fixtures, 364,616 outputs, 113,920 native BF16 outputs, all 24 DDR commands, 67 dot packets/9,425 beats, and zero compute stalls passing.
- [`docs/results/resident-model-2026-09-10.json`](docs/results/resident-model-2026-09-10.json): 112 resident projections, 364,544 outputs, 113,920 native BF16 outputs, and all control/DDR/scratch regressions passing.
- DDR baseline at 100 MHz: 1.50584 GB/s read and 1.34734 GB/s write.
- Full model load took about 75.3 s to write and 64.3 s to read; read-only verification took about 34.0 s.

## Repository map

`rtl/` contains synthesizable control, AXI/DDR streams, dot/matvec, BF16 quantizer, and shared-scale RTL. `ps/` contains Linux C programs and board helpers. `tools/` contains packing, numerical reference, fixtures, simulation, packaging, deployment, and Kria orchestration. `scripts/` contains Vivado Tcl, wrapper generation, and board probing. `model/` and `boards/kv260/` contain generated model/board specifications. `docs/` contains contracts, bring-up notes, status, and tracked result records. `tests/` contains host tests. `build/` and `.cache/` are generated/downloaded artifacts and are ignored.

## Host setup

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
```

If `ensurepip` is unavailable:

```bash
python3 -m venv --without-pip .venv
curl --fail --location https://bootstrap.pypa.io/pip/pip.pyz --output .cache/pip.pyz
.venv/bin/python .cache/pip.pyz install -r requirements.txt
```

Verified packages are NumPy 2.4.3, Torch 2.8.0+cpu, and PyYAML 6.0.3. Vivado is `/tools/Xilinx/2025.2/Vivado/bin`.

## Logging into Kria

The project-specific instructions are [`ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md). Use the direct Ethernet NetworkManager profile `Kria direct Ethernet`; it should provide `10.42.0.1/24`. The working option is `ConnectTimeout=8`; `ConnectionTimeout` is invalid.

The user explicitly authorized this low-security development credential in this handoff and the SSH skill:

```text
username: ubuntu
password: uiuc1234
```

Enter it interactively. Do not put it in a command line, shell history, script argument, or production system.

For repeated commands, open a multiplexed master:

```bash
mkdir -p .cache
ssh -M -S "$PWD/.cache/kria-ssh.sock" \
  -o ControlPersist=3600 -o ConnectTimeout=8 \
  -o NumberOfPasswordPrompts=1 ubuntu@kria.local hostname
ssh -S "$PWD/.cache/kria-ssh.sock" -O check ubuntu@kria.local
ssh -tt -S "$PWD/.cache/kria-ssh.sock" ubuntu@kria.local sudo <command>
scp -o ControlPath="$PWD/.cache/kria-ssh.sock" <local-file> ubuntu@kria.local:/home/ubuntu/
```

Troubleshoot in this order: check the cable and `ip -br addr show enx00e04cb33560`; check `getent hosts kria.local` and `ping -c 1 kria.local`; try `ssh -o ConnectTimeout=8 ubuntu@kria.local`; if mDNS is stale, use the current address from `ip neigh` or the board console; on the board use `sudo scripts/board_probe.sh` for read-only inventory. Do not kill another engineer's SSH sessions.

## Build, deploy, and regression workflow

```bash
python3 -m tools.gen_model_spec --check
python3 -m tools.gen_board_spec --check
make -C ps
python3 -m tools.package_control
python3 -m tools.kria_control push
python3 -m tools.kria_control deploy
python3 -m tools.kria_control test
python3 -m tools.kria_control ddr-test
python3 -m tools.kria_control push-model
python3 -m tools.kria_control load-model
python3 -m tools.kria_control push-matvec
python3 -m tools.kria_control resident-test
python3 -m tools.kria_control verify-model
```

`push` transfers firmware, PS programs, generated configuration, scripts, and dot vectors. `push-model` validates/transfers the image and manifest. `deploy` uses `xmutil` and requires a PTY/sudo. `load-model` publishes the model header only after a complete copy and readback. `resident-test` exercises projections from resident memory; `verify-model` performs a read-only full-image comparison. Repeat deployment and loading after reboot. `tools.kria_control` accepts `--host` and `--socket`.

## Script and command catalog

### Model and reference

- `python3 -m tools.fetch_model`: download the pinned checkpoint to `.cache/model`.
- `python3 -m tools.fetch_reference --check`: verify/fetch pinned upstream sources in `.cache/upstream`.
- `python3 -m tools.gen_model_spec [--check]` and `python3 -m tools.gen_board_spec [--check]`: generate or validate generated model/board constants.
- `python3 -m tools.pack_model [--source ...] [--output ...]`: create `build/model/model.bin`, manifest, and SV package.
- `python3 -m tools.verify_model [--source ...] [--output ...]`: verify tensor hashes and image invariants.
- `python3 -m tools.gen_quant_tables [--check]`: generate/check 385 scale words and 16,512 coefficient words.
- `python3 -m tools.layer_reference`: generate layer traces; supports `--checkpoint`, `--output`, `--tokens`, `--layer`, and `--compiled`. Default tokens are `128000,9906,11,1917,0`.
- `python3 -m tools.matvec_fixtures`: generate the 128-fixture ABI-3 corpus; supports `--checkpoint`, `--image`, `--manifest`, `--output`, and `--reference`.
- `python3 -m tools.matvec_vectors` and `python3 -m tools.quant_vectors`: lower-level vector-generation helpers used by fixture and quantizer flows.
- `python3 -m tools.dot_vectors [--output ...] [--checkpoint ...]`: generate dot/control vectors.
- `python3 -m tools.board_model check|load|verify build/model [--results <path>]`: validate, load, or verify the board image.
- `python3 -m tools.package_control [--vivado-bin PATH]`: package the timing-checked bitstream, boot image, device tree overlay, shell metadata, and manifest.
- `tools.numerical` and `tools.reference_oracle` define the exact BF16/quantization contract; see [`docs/numerical-contract.md`](docs/numerical-contract.md).

Projection arithmetic is:

```text
m=max(abs(FP32(x)),1e-5)
s=FP32(FP32(1/m)*127)
q=clip(round_nearest_even(FP32(x)*s),-128,127)
a=BF16(FP32(q/s))
linear=BF16(ternary_weights @ a)
output=BF16(linear*BF16(weight_scale))
```

Dequantizing to BF16 before the ternary dot is required; a late-scaled int8 shortcut mismatched 35,869 of 113,920 outputs.

### Simulation and Vivado

- `python3 -m tools.sim_axi [--burst-beats N] [--outstanding N] [--vivado-bin PATH]`: AXI stream simulation.
- `python3 -m tools.sim_dot [--checkpoint ...] [--control] [--vivado-bin ...]`: dot/control simulation.
- `python3 -m tools.sim_matvec [--checkpoint ...] [--dma] [--vivado-bin ...]`: matvec core/DMA simulation.
- `python3 -m tools.sim_quant [--params] [--vector] [--reference] [--vivado-bin ...]`: quantizer simulation.
- `python3 -m tools.sim_scale [--multiply] [--reference] [--checkpoint ...] [--vivado-bin ...]`: BF16 scaling simulation.
- `python3 -m tools.sim_shared [--vivado-bin ...]`: BF16-to-shared simulation.
- `scripts/build_control.tcl`: fresh Vivado PS/PL build, quant-table audit, RAM inference check, timing, and bitstream.
- `scripts/synth_dot.tcl` and `scripts/synth_shared.tcl`: standalone timing builds.
- `scripts/sv_wrapper.py --no-project rtl/bitnet_control.sv`: regenerate simulator wrapper; never hand-edit generated output. See [`scripts/README.md`](scripts/README.md).

Run the full Vivado build with:

```bash
/tools/Xilinx/2025.2/Vivado/bin/vivado -mode batch -source scripts/build_control.tcl \
  -log build/control-build.log -journal build/control-build.jou
```

### Board and PS

- `python3 -m tools.kria_control push|push-matvec|push-model|deploy|test|ddr-test|matvec-test|load-model|verify-model|resident-test|verify-memory`: orchestrate board operations and fetch JSON results into `build/board/`.
- `python3 -m tools.board_matvec <fixtures> <results> [--benchmark PATH] [--resident PATH]`: run the board matvec benchmark directly, optionally resolving weights/scales from a verified resident image.
- `python3 tools/board_deploy.py <package>`: direct board deployment helper; normally use `kria_control deploy`.
- `python3 -m tools.board_memory build|install|verify|rollback [--board ...] [--fit ...] [--boot ...] [--output ...]`: manage boot reservation artifacts; installation changes board boot configuration.
- `make -C ps`: build `control_smoke`, `ddr_bench`, `matvec_bench`, and `model_load` with `-O2 -std=c11 -Wall -Wextra -Werror`.

## Tests and evidence

```bash
python3 -m unittest discover -s tests -v
cc -O2 -std=c11 -Wall -Wextra -Werror -Ips/include \
  tests/model_memory_test.c ps/src/model_memory.c -o build/model_memory_test
build/model_memory_test build/model/model.bin
python3 -m tools.verify_model
python3 -m tools.board_model check build/model
```

The host suite has 11 passing tests. The C memory test covers deferred header publication, final-word corruption, 64 KiB boundaries, valid headers, and invalid headers. The normalization trace in `build/reference/layer0_norm` preserves all 199 prior arrays and adds captured inputs for each hooked normalization/activation module. The RMS experiment matched all 72,960 normalization outputs with the torch mean/rsqrt path plus BF16 output conversion.

## Hardware contracts

- Model header is `<8sIIQQQ>`: magic `BITNET1\0`, ABI 1, tensor count 542, model bytes, KV offset, and KV bytes; the rest of page zero.
- Tensor offsets are page-aligned and relative to the model image; model and KV reside in reserved DDR.
- Four adjacent row-major input columns are packed per weight byte; codes 0/1/2 are -1/0/+1 and code 3 is invalid.
- HPM0 is 128-bit AXI-Lite through SmartConnect to a 32-bit register bank. HP0 is the DDR diagnostic path; HP1 is the matrix path.
- Matrix registers: command `0x200`, status `0x204`, activation `0x208/0x20c`, weight `0x210/0x214`, result `0x218/0x21c`, dimensions `0x220`, counters `0x224`–`0x234`, ACK `0x238`, format `0x23c`, scaling `0x240`.
- Status bit 0 is busy, bit 1 done, bits 10:2 errors. Format bit 0 selects int16 input, bit 1 BF16 output, bit 2 BF16 input and overrides bit 0. Scaling has signed shift bits 8:0 and BF16 weight scale bits 31:16; shift is ignored for BF16 input.
- Nonfinite activation input poisons a command and sanitizes output to zero. Quant tables use BF16 floor threshold `0x3728` and floor shift `-31`.

## Planned work to completion

1. Implement RTL/PS RMSNorm from the captured layer-0 inputs/outputs: FP32 cast, square, mean, `rsqrt(mean+eps)`, norm-weight multiply, and BF16 conversion; resolve exact reduction and rounding.
2. Build/validate BF16 accumulation, square, reciprocal/rsqrt, and scaling primitives against every array in `build/reference/layer0_norm`.
3. Connect normalized vectors to resident BF16 Q/K/V/O and FFN gate/up/down projections; preserve four normalization sites and squared ReLU.
4. Implement half-split RoPE (theta 500000), grouped-query causal attention, BF16 score scaling, softmax, weighted V, attention sub-normalization, and residuals.
5. Implement FFN sequencing: gate/up projections, squared ReLU, `ffn_sub_norm`, down projection, and residual.
6. Operate the KV cache at generated DDR offsets with validity/position state, prefill/decode scheduling, sequence limits, and context handling.
7. Implement final RMSNorm, tied BF16 embedding/LM-head lookup, vocabulary logits, and deterministic argmax.
8. Add PS tokenizer, chat template, detokenization, chatbot, and benchmark commands. The pinned tokenizer is in `.cache/model`; token transport uses uint32 values with 17 significant bits.
9. Integrate controller/model initialization so inference uses resident tensors without host fixtures; document reboot/reload behavior.
10. Add prompt → prefill → decode → token IDs → text tests against the CPU reference for deterministic prompts.
11. Measure/optimize HP stream parallelism, DDR/compute overlap, prefill and decode tokens/s, time to first token, timing/resources, and power.
12. Audit a clean checkout against every `GOAL.md` requirement, including reproducible build/deploy, model reconstruction, numerical checks, physical chatbot demo, and benchmark results.

## Git workflow

Inspect first:

```bash
git status --short
git log --oneline -n 15
git diff --check
git diff
```

After focused changes and relevant checks, review and commit only intentional source, test, or documentation files:

```bash
git diff --check
git diff
git add <intentional-files>
git commit -m "scope: concise change description"
git show --stat --oneline HEAD
```

Do not add `.cache/`, `build/`, checkpoints, generated binaries, or logs. Keep commits small enough to bisect. Push only when a remote is configured and the team requests it.

## Existing skills

- [`ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md): project-specific direct-Ethernet SSH access, board inventory, and connection diagnosis. It is the relevant skill for this project and contains the authorized development credential.
- `imagegen` (`/home/kyle/.codex/skills/.system/imagegen/SKILL.md`): generate/edit raster images when bitmap assets are needed.
- `openai-docs` (`/home/kyle/.codex/skills/.system/openai-docs/SKILL.md`): OpenAI/Codex products, APIs, settings, and tooling.
- `plugin-creator` (`/home/kyle/.codex/skills/.system/plugin-creator/SKILL.md`): scaffold/update Codex plugins and marketplace metadata.
- `skill-creator` (`/home/kyle/.codex/skills/.system/skill-creator/SKILL.md`): create/update Codex skills and supporting resources.
- `skill-installer` (`/home/kyle/.codex/skills/.system/skill-installer/SKILL.md`): install curated or repository-hosted Codex skills.
- `deep-research-work:deep-research` (`/home/kyle/.codex/plugins/cache/openai-curated-remote/deep-research-work/0.1.15/skills/deep-research/SKILL.md`): comprehensive cited artifacts when deep research is explicitly requested.
- `plugin-management:plugin-management` (`/home/kyle/.codex/plugins/cache/openai-curated-remote/plugin-management/0.1.0/skills/plugin-management/SKILL.md`): discover, inspect, connect, or remove plugins/connectors.

For ordinary RTL, C, Python, Vivado, and board work, use the repository docs and `ssh-kria`; the other entries are general Codex capabilities.

## Handoff checklist

- Confirm `git status --short` and understand every local change.
- Confirm the virtual environment and Vivado path.
- Check `kria.local` before changing board boot configuration.
- Regenerate specs after JSON spec changes; rebuild/package/deploy after RTL or PS changes.
- Run host tests, then control, DDR, matvec, resident, and model verification regressions in that order.
- Preserve tracked result JSONs and update the relevant `docs/*.md` note for each milestone.
- Treat model/KV DDR contents as volatile until persistence is intentionally implemented.
- Begin with RMSNorm and the captured layer-0 normalization trace; do not claim completion until prompt-to-text inference runs on hardware.
