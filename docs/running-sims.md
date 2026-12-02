# Running the simulations

How to fetch the model, build the reference data, and run the xsim testbenches
from a clean checkout, up to a real decoder layer at the shipped configuration.
Every number on this page is a **simulation** result or a wall-clock time on
one workstation. None of it is a hardware measurement, and simulated cycles
can't be turned into tokens per second on the board (see the end of this page).

An LLM-oriented version of this page, with the same content as paths and
commands only, is [running-sims-agent.md](running-sims-agent.md).

## Prerequisites

- **Vivado 2025.2** (only the simulator is used: `xvlog`, `xelab`, `xsim`).
  Simulation is behavioural and doesn't depend on the target part, so the same
  runs cover the KV260 (`xck26-sfvc784-2LV-c`) and the U55C
  (`xcu55c-fsvh2892-2L-e`).
- **Python 3.11 or newer** (these runs used 3.12.4).
- **About 7 GB of free disk:** checkpoint 1.1 GB (`.cache/model`), packed image
  1.0 GB (`build/model`), virtual environment with CPU PyTorch 3.1 GB (`.venv`),
  and simulator work directories.
- **Network access** once, for the checkpoint and the pinned upstream reference
  sources. Both are verified by SHA-256.
- Linux is the team's default host. Windows works through `tools/win_sim.py`
  (below).

## One-time setup

Run everything from the repository root. The tools import each other as
`tools.*`, so run them as modules (`python -m tools.<name>`), not as scripts.

Linux:

```bash
export VIVADO_BIN=/tools/Xilinx/2025.2/Vivado/bin
export PATH="$VIVADO_BIN:$PATH"          # some drivers call xvlog/xelab/xsim by name
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
```

Windows (PowerShell):

```powershell
$env:VIVADO_BIN = 'C:\AMDDesignTools\2025.2\Vivado\bin'   # this is also the default
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt
```

`requirements.txt` pins `numpy==2.4.3`; `requirements-reference.txt` pins
`torch==2.8.0+cpu`. The CPU build is enough; no GPU is used.

## Model and reference data

The commands are the same on both hosts. Replace `.venv/bin/python` with
`.\.venv\Scripts\python.exe` on Windows. Times are from the machine described
under "Measured runtimes".

| step | command | what it does | time |
|---|---|---|---|
| 1 | `.venv/bin/python -m tools.fetch_model` | downloads the pinned checkpoint to `.cache/model` (`model.safetensors` 1,178,623,988 bytes, plus tokenizer and config) and checks SHA-256 | download-bound |
| 2 | `.venv/bin/python -m tools.pack_model` | writes `build/model/model.bin` (1,076,318,208 bytes, 542 tensors), `manifest.json`, `bitnet_model_pkg.sv`, `bitnet_layer_pkg.sv` | 14 s |
| 3 | `.venv/bin/python -m tools.verify_model` | re-reads the image and checks it against the manifest (`"passed": true`, 542 tensors) | 16 s |
| 4 | `.venv/bin/python -m tools.fetch_reference` | fetches the pinned upstream model sources to `.cache/upstream` (prints `PASS: pinned reference sources verified`) | seconds |
| 5 | `.venv/bin/python -m tools.layer_reference --output build/reference/layer0_norm` | PyTorch reference for layer 0 over tokens `[128000, 9906, 11, 1917, 0]`. The layer sims read it | 4 s |
| 6 | `.venv/bin/python -m tools.model_reference` | full 30-layer + LM head reference in `build/reference/full_model`. Only the checkpoint LM head sim needs it | 21 s |

Notes:
- Step 5 needs step 4 first, or it stops with "Missing/stale reference source
  `.cache/upstream/bitnet.py`".
- Step 5's default output directory is `build/reference/layer0`, but the layer
  simulations read `build/reference/layer0_norm`, so pass `--output` as shown.
- The `.sv` packages written in step 2 are identical to the ones in `rtl/`
  (they differ only in line endings on Windows). The simulations use `rtl/`.

## Running a testbench

Linux: run the driver directly.

```bash
.venv/bin/python -m tools.sim_layer --control --mvm-ports 4 --shared-quant --group-heads 2
```

Windows: the drivers call the simulator as Linux executables. On Windows those
are `.bat` files, and `cmd` splits arguments at `=`. `tools/win_sim.py` runs any
driver unchanged and rewrites only those simulator calls:

```powershell
.\.venv\Scripts\python.exe -I tools/win_sim.py tools.sim_layer --control --mvm-ports 4 --shared-quant --group-heads 2
```

Each driver compiles into its own directory under `build/`, prints a `PASS:`
line on success, and exits non-zero on failure. Run **one simulation at a time**:
they are single-threaded but memory-hungry, and parallel runs make the times
below meaningless.

## The real-layer test at the shipped configuration

`tests/layer_control_dma_tb.sv`, via
`tools.sim_layer --control --mvm-ports 4 --shared-quant --group-heads 2`. This is
the configuration `bitnet_control_wrapper.v` ships: 4 matvec ports, shared
quantizer, 2 heads per attention group.

What it covers: the full `bitnet_control` design driven over AXI-Lite with
layer 0's real resident weights and scales from `build/model`. It runs five
full-layer commands at positions 0-4 (18 stages each), then invalid, fault and
clear commands, 20 in total. Every intermediate is compared with the PyTorch
reference, and it also checks the KV cache, aliases, port ownership, IRQs and
AXI faults. Memory is `tests/axi_multiport_test_memory.sv`, which adds
deterministic stalls.

Result on this machine:

```
VERIFIED: 126 stages / 434560 BF16 intermediate elements
PASS: 20 layer commands, real resident weights/scales, full intermediate comparisons, cache, aliases, AXI-Lite ownership/IRQs and AXI faults
```

- **Wall-clock:** 508 s total = compile 0.9 + elaborate 4.8 + simulate 501.0 +
  Python 1.6. The run simulates 31.82 ms, or 3,182,360 cycles of the testbench's
  10 ns clock.
- **One decoder layer:**

  | command | KV position | simulated cycles | wall-clock |
  |---|---|---|---|
  | 2 | 0 | 438,667 | 69.6 s |
  | 3 | 1 | 449,625 | 71.3 s |
  | 4 | 2 | 454,051 | 67.3 s |
  | 5 | 3 | 456,495 | 75.5 s |
  | 6 | 4 | 461,056 | 72.6 s |
  | 17 | 0 (repeat) | 438,314 | 67.9 s |

  So a layer is **~440k-460k simulated cycles and ~70 s of wall-clock**. Cycles
  grow with position because attention reads a longer KV cache. The wall-clock
  per command was measured by running the same snapshot in 20 µs steps and
  stamping the time, so each figure is good to about ±0.5 s. That works out to
  ~157 µs of wall time per simulated cycle for the whole design.
- The cycle counts come from the controller's own counter (`dut.lc_cycles`) and
  depend on the memory model's stall pattern. They are not DDR or HBM timings.

## Cost of a full token, in simulation (computed, not run)

No testbench simulates a whole token. It would need a memory model that holds
the entire 1.08 GB image, and none exists. These figures are derived from the
measurements above, at KV positions 0-4:

| part | simulated cycles | basis |
|---|---|---|
| 30 decoder layers | ~13.6M | 30 × 451,979 (mean of positions 0-4). Layers 1-29 have the same shapes as layer 0; only the weights differ |
| LM head, 4 ports | 10.3M-14.9M | 128,256 rows / 4 ports = 32,064 rows per lane. At the ideal 320 cycles per row that is 10.26M; at the ~463 cycles per row measured in the 4-port head testbench with its stalling memory, 14.85M |
| embedding lookup and final norm | small (not measured) | one 5,120 B row copy and one 2,560-element norm |
| **one token** | **~24M-28M** | |

Wall-clock for a full-token simulation, if one were built:
- **Layers:** 30 × ~71 s ≈ **36 min**.
- **LM head:** 10.3M-14.9M cycles at between 26 µs per cycle (measured, head-only
  testbench) and 157 µs per cycle (measured, whole design during a layer) is
  **4.5-39 min**.
- **Total: roughly 40-75 min per token.**

**These are simulation costs, not board throughput.** The testbench clock is a
simulation convenience, the memory model's stalls are not DDR or HBM behaviour,
and nothing here runs at the real clock. Don't derive tokens per second from
these cycle counts.

## Measured runtimes of the stock drivers

Machine: AMD Ryzen 7 9800X3D (8 cores / 16 threads, up to 4.7 GHz), 31.1 GB
RAM, Windows 11 Pro, Vivado 2025.2, Python 3.12.4. `xelab` uses 14 threads; `xvlog` and
`xsim` are single-threaded. Runs were one at a time, Windows through
`tools/win_sim.py`. Columns are seconds: compile (`xvlog`), elaborate (`xelab`),
simulate (`xsim`), and total including Python fixture generation.

| driver command (`python -m ...`) | testbench | result | compile | elab | sim | total |
|---|---|---|---|---|---|---|
| `tools.sim_layer --control --mvm-ports 4 --shared-quant --group-heads 2` | `layer_control_dma_tb` | PASS 20 | 0.9 | 4.8 | 501.0 | 508.3 |
| `tools.sim_layer --dma` | `layer_dma_tb` | PASS 20 | 0.8 | 3.9 | 515.2 | 522.4 |
| `tools.sim_layer --bounded` | layer controller, bounded | PASS 397 | 0.7 | 1.9 | 2.3 | 5.0 |
| `tools.sim_decoder --bounded` | decoder controller | PASS 188 | 0.5 | 1.1 | 2.3 | 4.1 |
| `tools.sim_decoder --engine --bounded` | decoder engine | PASS 140 | 0.6 | 2.1 | 3.3 | 6.0 |
| `tools.sim_decoder --engine-layer --bounded` | decoder engine + layer | PASS 391 | 0.6 | 2.2 | 2.3 | 5.2 |
| `tools.sim_generation --quick` | generation controller | PASS 23 | 0.5 | 1.2 | 2.3 | 4.0 |
| `tools.sim_matvec_partition --ports 4` | `matvec_partition_controller_tb` | PASS 302 | 1.2 | 2.7 | 4.1 | 8.1 |
| `tools.sim_radix3_matvec --quick --parallel-dma --shared-quant --ports 4` | `matvec_parallel_dma_tb` | PASS 58 | 0.7 | 4.0 | 6.0 | 11.5 |
| `tools.sim_lm_head_partition` | `lm_head_partition_controller_tb` (2 ports) | PASS 96 | 0.7 | 1.4 | 2.3 | 4.4 |
| `tools.sim_lm_head_partition_select` | `lm_head_partition_multiport_tb` at 2/3/4/8/16 | PASS (184 at 16) | 2.7 | 6.9 | 11.3 | 21.0 |
| `tools.sim_lm_head_parallel_dma --reference-root .` | `lm_head_parallel_dma_tb`, with checkpoint cases | PASS 58 | 0.7 | 2.8 | 5.7 | 11.7 |
| `tools.run_head4_ownership` | `head4_ownership_tb` | PASS | 0.9 | 18.1 | 2.3 | 21.4 |
| `tools.run_bandwidth_mmio` | `bitnet_bandwidth_mmio_tb` | PASS | 0.9 | 18.1 | 2.3 | 21.4 |
| `tools.sim_channels --channels 16` | `bitnet_channels_tb` (16-channel mapping) | PASS 16 | 1.0 | 27.5 | 9.9 | 38.5 |
| `tools.sim_embedding` | `embedding_controller_tb` | **FAIL** | 0.5 | 0.8 | 2.3 | 3.7 |

- **`sim_embedding` fails** with `Embedding result mismatch token=0 e=1`. It also
  failed in earlier runs on this machine and has not been investigated.
- **`--reference-root .` needs step 6.** Without `build/reference/full_model` it
  stops with `FileNotFoundError` before simulating. Without the flag it runs
  only the synthetic cases (PASS 53).
- `head4_ownership` and `bandwidth_mmio` elaborate the full `bitnet_control`,
  which is why their elaboration step dominates.
- `sim_channels` only exists on the U55C branches. It defines
  `BITNET_CHANNEL_PORTS` itself.

## What each testbench covers

| testbench | driver | covers |
|---|---|---|
| `layer_control_dma_tb` | `sim_layer --control ...` | full `bitnet_control` over AXI-Lite, real layer-0 weights, 5 full layers at positions 0-4, every intermediate against PyTorch, KV cache, ownership, IRQs, AXI faults. Needs steps 1-5 |
| `layer_dma_tb` | `sim_layer --dma` | the same real-layer comparison, with `layer_controller` and its engines driven directly rather than through `bitnet_control`, at default generics (one head per group). Needs steps 1-5 |
| layer controller, bounded | `sim_layer --bounded` | every stage, layer and position, resident descriptors, ownership, errors, reset. Mocked engines, no model |
| decoder | `sim_decoder --bounded`, `--engine`, `--engine-layer` | decoder controller and decoder engine sequencing, alone and with the layer controller. No model |
| generation | `sim_generation --quick` | multi-turn generation, stalls, errors, the full 32-token context, reset. No model |
| matvec partition | `sim_matvec_partition --ports N` | row split across lanes, offsets, counters, rejected descriptors, faults (N in 1, 2, 4) |
| matvec DMA | `sim_radix3_matvec --quick --parallel-dma --shared-quant --ports N` | real `matvec_dma` lanes with the radix-3 core and shared quantizer, exact results against numpy, padding, canaries, faults, reset (N in 2, 4) |
| LM head partition | `sim_lm_head_partition`, `sim_lm_head_partition_select` | head row split and N-way argmax reduction, ties, gaps, faults, at 2/3/4/8/16 ports |
| LM head DMA | `sim_lm_head_parallel_dma [--reference-root .]` | two real `lm_head_dma` lanes, exact logits and argmax, bounds, faults. With the flag, adds rows from the real checkpoint |
| head ownership | `run_head4_ownership` | which engine owns the shared HP3 port: head, projection, attention |
| bandwidth MMIO | `run_bandwidth_mmio` | bandwidth monitor wiring, window and register map |
| 16 channels | `sim_channels --channels 16` | per-channel mapping (U55C branches): matvec, head, vector, attention, DDR test and MMIO through AXI-Lite on 16 channel memories |
| embedding | `sim_embedding` | embedding controller (currently failing, see above) |

The port-count sweeps beyond what the stock drivers allow (matvec at 8 to 32
lanes, LM head DMA above 2 ports) use generated testbenches outside the
repository and are not covered here.
