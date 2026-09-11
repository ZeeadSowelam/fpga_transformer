# FPGA Transformer Handoff

**Updated:** 2026-09-10
**Repo:** `/home/kyle/fpga_transformer` · **Branch:** `main`
**Goal:** [`GOAL.md`](GOAL.md) — BitNet 2B-4T chatbot on KV260
**Status log:** [`docs/status.md`](docs/status.md)

## One-sentence status

Board control, reserved DDR, resident model load, and BF16 ternary projections are verified on the KV260. A BF16 vector/RMSNorm datapath is integrated in RTL but **not yet in a bitstream**. Attention, FFN sequencing, KV cache, logits, tokenizer, and the chatbot loop are still missing.

## Definition of done

Done means: a prompt on the PS is tokenized, prefills and decodes in PL with the resident BitNet checkpoint and KV cache in reserved DDR, returns token IDs that match the CPU reference for fixed prompts, detokenizes to text in a usable chatbot, and reports measured prefill/decode tokens/s. Reproducible build/deploy from a clean checkout is required.

## What works on hardware today

| Capability | Evidence |
| --- | --- |
| PS/PL MMIO, IRQ, 100 MHz fabric | Control smoke + interrupt tests |
| Reserved no-map DDR `[0x800000000, 0x880000000)` | Boot reservation + DDR bench |
| Full model image in DDR (1.18 GiB, 542 tensors) | `load-model` / `verify-model` |
| BF16→quantize→ternary matvec→BF16 scale in PL | 112 resident fixtures, 364,544 outputs |
| HP bandwidth | ~1.51 GB/s read, ~1.35 GB/s write |

Pinned checkpoint SHA256: `8143ae115ed6babe5e5ada8fb8c5b769d8f417802b2db042ad98b4f7ed73975b`
Packed image SHA256: `3fd994987d8f655792a2092b3dcddd760e6050b075690ec20c74bbb422bb1a67`
Geometry: 30 layers, hidden 2560, FFN 6912, 20Q/5KV heads, head 128, vocab 128256, context 4096, ε=`1e-5`, RoPE θ=`500000`.

Last closed bitstream (pre-vector): WNS +0.794 ns, 11,520 LUTs, 34 BRAM, 2 DSP. Capabilities were `0x7f`. Vector DMA raises the intended capability mask to `0xff` once rebuilt.

## What is in tree but not on the board yet

Committed earlier: `bf16_vector_core`, FP32 divide/sqrt packages, host sims for RMSNorm/elementwise ops.

In this handoff commit, also present:

- `rtl/vector_dma.sv` + control/wrapper register map (`0x300` block) + third HP port (HP2)
- PS `vector_bench`, `tools/board_vector.py`, fixtures/sim/tests
- Vivado project split: `create_control_project.tcl` (project only), `build_control.tcl` (runs), `open_control_project.sh` (GUI), `probe_control.sh` (OOC synth ~65 s)

Out-of-context probe of `bitnet_control` with vector: ~17.4k LUTs, 37 BRAM, 8 DSP; WNS about −0.24 ns at 10 ns (implementation may still close). **Full bitstream + `board_vector` on KV260 have not been run.**

## Path to a working chatbot

Execute in order. Do not skip board verification between major blocks.

### 0. Land the vector engine (immediate)

1. Build bitstream outside any Cursor sandbox: `scripts/open_control_project.sh` or batch `build_control.tcl`.
2. Close timing at 100 MHz; keep the RAM-inference gate in the build script.
3. Package, deploy, reload model, run vector board tests (copy/add/mul/relu²/RMSNorm vs reference).
4. Record results under `docs/results/` and update `docs/status.md`.

**Sandbox note:** never run Vivado from a sandboxed agent shell. `synth_design` waits on a child via shared memory; if the child cannot start, Vivado hangs after `Finished Part Resource Summary` with near-zero CPU and no error. Same probe finishes in ~65 s outside the sandbox.

### 1. Wire RMSNorm into the layer datapath

- Drive vector DMA from resident activations and norm weights for all four sites (attn_norm, attn_sub_norm, ffn_norm, ffn_sub_norm).
- Match `build/reference/layer0_norm` and [`docs/numerical-contract.md`](docs/numerical-contract.md).
- Feed normalized BF16 vectors into existing resident Q/K/V/O and FFN projections.

### 2. Attention block

- Half-split RoPE (θ 500000).
- Grouped-query causal attention: scores, BF16 scale, softmax, weighted V.
- Residual add after attention output projection.
- Prefill vs decode scheduling hooks (even if KV write is stubbed first).

### 3. FFN block

- Gate and up projections → squared ReLU → `ffn_sub_norm` → down → residual.
- Keep arithmetic bit-exact to the layer oracle.

### 4. KV cache in reserved DDR

- Layout already sized: 314,572,800 bytes, `[30,2,5,4096,128]` BF16 at generated offsets.
- Validity/position state, sequence limits, prefill fill + decode append.
- No host fixtures for weights once resident path is used end-to-end.

### 5. Final norm, logits, sample

- Final RMSNorm, tied BF16 embedding / LM-head, vocabulary logits, deterministic argmax (greedy first).
- Token IDs are uint32 with 17 significant bits on the wire.

### 6. PS chatbot surface

- Tokenizer + chat template from pinned `.cache/model`.
- Commands: tokenize → run inference → detokenize; plus a simple REPL chatbot.
- Document reboot: reserved DDR is volatile — redeploy bitstream and `load-model` after every reboot.

### 7. End-to-end proof and polish

- Fixed prompts: hardware token stream == CPU reference.
- Measure TTFT, prefill tok/s, decode tok/s; tune HP parallelism / overlap if needed.
- Clean-checkout audit against every `GOAL.md` requirement.

## Repository map

| Path | Role |
| --- | --- |
| `rtl/` | Synthesizable accelerator (only RTL tree; legacy `.xpr` removed) |
| `ps/` | Linux UIO programs (`control_smoke`, `ddr_bench`, `matvec_bench`, `model_load`, `vector_bench`) |
| `tools/` | Pack/verify/sim/deploy/orchestration |
| `scripts/` | Vivado Tcl, GUI opener, OOC probe, SV wrapper |
| `boards/kv260/` | Board + memory reservation specs |
| `model/` | Pinned provenance + generated layout |
| `docs/` | Contracts, bring-up notes, result JSON |
| `tests/` | Host unit tests + SV testbenches |
| `build/`, `.cache/` | Generated / downloaded (gitignored) |

Vivado project for the live design: `build/control/project/bitnet_control.xpr` (regenerate with `scripts/create_control_project.tcl` or `open_control_project.sh --recreate`). Top is `system_wrapper`; PL logic is `bitnet_control` under the block design.

## Host and board quickstart

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
```

Vivado: `/tools/Xilinx/2025.2/Vivado/bin`. Board: `ubuntu@kria.local` over direct Ethernet (`10.42.0.1/24`). SSH details and the authorized development password are in [`.agents/skills/ssh-kria/SKILL.md`](.agents/skills/ssh-kria/SKILL.md).

```bash
python3 -m tools.gen_model_spec --check
python3 -m tools.gen_board_spec --check
make -C ps
# After a successful bitstream:
python3 -m tools.package_control
python3 -m tools.kria_control push
python3 -m tools.kria_control deploy
python3 -m tools.kria_control test
python3 -m tools.kria_control ddr-test
python3 -m tools.kria_control push-model
python3 -m tools.kria_control load-model
python3 -m tools.kria_control resident-test
python3 -m tools.kria_control verify-model
```

OOC RTL check (no BD): `scripts/probe_control.sh 4`
GUI synth: `scripts/open_control_project.sh`
Full batch bitstream: Vivado batch on `scripts/build_control.tcl`

## Contracts worth remembering

- Projection: absmax quantize → BF16 dequant → ternary matvec → BF16 weight scale. Late int8 shortcuts are wrong.
- HPM0 128-bit → 32-bit regs; HP0 DDR test; HP1 matvec; HP2 vector (new).
- Matrix regs `0x200`…; vector regs `0x300`…; IRQ bit for vector done when enabled.
- Model header `<8sIIQQQ>` magic `BITNET1\0`, ABI 1; page-aligned tensor offsets in reserved DDR.

## Handoff checklist

- [ ] `git status` understood; no surprise leftovers from the deleted prototype project
- [ ] Vivado + venv paths work on this host
- [ ] `kria.local` reachable before changing boot/reservation
- [ ] Next concrete task is **§0 bitstream + board_vector**, not more probe R&D
- [ ] After each milestone: host tests → control → DDR → matvec/vector → resident → model verify; update `docs/status.md` + result JSON
- [ ] Do not claim done until prompt→text runs on hardware against the reference
