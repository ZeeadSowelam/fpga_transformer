# running-sims (agent reference)

Same content as `docs/running-sims.md`, as paths and commands. All results are xsim simulation, never hardware. Do not derive tokens/s from simulated cycles.

## ENV

```
ROOT            repository root; run every command from here
PY_LINUX        .venv/bin/python
PY_WINDOWS      .\.venv\Scripts\python.exe
VIVADO_BIN      Linux default /tools/Xilinx/2025.2/Vivado/bin ; Windows default C:\AMDDesignTools\2025.2\Vivado\bin
PATH            Linux: must contain $VIVADO_BIN (some drivers call xvlog/xelab/xsim by bare name)
VIVADO          2025.2 (xvlog, xelab, xsim only)
PYTHON          >=3.11
DISK            ~7 GB (.cache/model 1.1, build/model 1.0, .venv 3.1)
RULE            one simulation at a time
RULE            run tools as modules: -m tools.<name>   (not python tools/<name>.py)
RULE            Windows: wrap every driver as  PY -I tools/win_sim.py tools.<driver> [args]
```

## SETUP

```
1  python3 -m venv .venv                         # Windows: python -m venv .venv
2  PY -m pip install -r requirements.txt         # numpy==2.4.3
3  PY -m pip install --index-url https://download.pytorch.org/whl/cpu -r requirements-reference.txt   # torch==2.8.0+cpu
```

## DATA (order matters)

| step | command | outputs | expect | time |
|---|---|---|---|---|
| D1 | `PY -m tools.fetch_model` | `.cache/model/model.safetensors` (1178623988 B), tokenizer, config | SHA-256 verified | network |
| D2 | `PY -m tools.pack_model` | `build/model/model.bin` (1076318208 B), `build/model/manifest.json`, `build/model/bitnet_model_pkg.sv`, `build/model/bitnet_layer_pkg.sv` | `Packed 542 tensors` | 14 s |
| D3 | `PY -m tools.verify_model` | `build/model/verification.json` | `"passed": true` | 16 s |
| D4 | `PY -m tools.fetch_reference` | `.cache/upstream/` | `PASS: pinned reference sources verified` | s |
| D5 | `PY -m tools.layer_reference --output build/reference/layer0_norm` | `build/reference/layer0_norm/results.json` | passed, quantization_mismatches 0 | 4 s |
| D6 | `PY -m tools.model_reference` | `build/reference/full_model/results.json`, `model_vectors.npz` | `"passed": true` | 21 s |

```
D5 requires D4   else: Missing/stale reference source .cache/upstream/bitnet.py
D5 --output is required: default is build/reference/layer0, sims read build/reference/layer0_norm
D6 is needed only by: tools.sim_lm_head_parallel_dma --reference-root .
build/model/*.sv == rtl/*.sv except line endings; sims compile rtl/
```

## DRIVER INVOCATION

```
Linux:    .venv/bin/python -m tools.<driver> [args]
Windows:  .\.venv\Scripts\python.exe -I tools/win_sim.py tools.<driver> [args]
success:  stdout line starting "PASS"; exit code 0
failure:  "Fatal:" line or Python exception; exit code != 0
win_sim env (optional): VIVADO_BIN, WINRUN_SUBST="tests/a.sv=path/b.sv", WINRUN_EXTRA="rtl/x.sv;rtl/y.sv", WINRUN_STUB="mod1,mod2"
```

## DRIVERS

Times in seconds (compile / elaborate / simulate / total). Host: Ryzen 7 9800X3D 8C/16T, 31.1 GB, Windows 11, Vivado 2025.2, Python 3.12.4, xelab 14 threads, xvlog and xsim single-threaded.

| id | args after `tools.` | testbench file | needs | expect | c | e | s | total |
|---|---|---|---|---|---|---|---|---|
| T1 | `sim_layer --control --mvm-ports 4 --shared-quant --group-heads 2` | `tests/layer_control_dma_tb.sv` | D1-D5 | `PASS: 20 layer commands`; `VERIFIED: 126 stages / 434560 BF16 intermediate elements` | 0.9 | 4.8 | 501.0 | 508.3 |
| T2 | `sim_layer --dma` | `tests/layer_dma_tb.sv` | D1-D5 | `PASS: 20 layer commands` | 0.8 | 3.9 | 515.2 | 522.4 |
| T3 | `sim_layer --bounded` | layer controller bounded TB | - | `PASS: 397` | 0.7 | 1.9 | 2.3 | 5.0 |
| T4 | `sim_decoder --bounded` | decoder controller TB | - | `PASS: 188` | 0.5 | 1.1 | 2.3 | 4.1 |
| T5 | `sim_decoder --engine --bounded` | decoder engine TB | - | `PASS: 140` | 0.6 | 2.1 | 3.3 | 6.0 |
| T6 | `sim_decoder --engine-layer --bounded` | decoder engine + layer TB | - | `PASS: 391` | 0.6 | 2.2 | 2.3 | 5.2 |
| T7 | `sim_generation --quick` | generation controller TB | - | `PASS: 23` | 0.5 | 1.2 | 2.3 | 4.0 |
| T8 | `sim_matvec_partition --ports 4` | `tests/matvec_partition_controller_tb.sv` | - | `PASS: 302` | 1.2 | 2.7 | 4.1 | 8.1 |
| T9 | `sim_radix3_matvec --quick --parallel-dma --shared-quant --ports 4` | `tests/matvec_parallel_dma_tb.sv` | - | `PASS: 58` | 0.7 | 4.0 | 6.0 | 11.5 |
| T10 | `sim_lm_head_partition` | `tests/lm_head_partition_controller_tb.sv` | - | `PASS: 96` | 0.7 | 1.4 | 2.3 | 4.4 |
| T11 | `sim_lm_head_partition_select` | `tests/lm_head_partition_multiport_tb.sv` (PORTS 2,3,4,8,16) | - | last line `PASS: PORTS=16 184` | 2.7 | 6.9 | 11.3 | 21.0 |
| T12 | `sim_lm_head_parallel_dma --reference-root .` | `tests/lm_head_parallel_dma_tb.sv` | D1-D2, D6 | `PASS: 58` (without flag: `PASS: 53`) | 0.7 | 2.8 | 5.7 | 11.7 |
| T13 | `run_head4_ownership` | `tests/head4_ownership_tb.sv` | - | `PASS: HP3 head/projection/attention ownership` | 0.9 | 18.1 | 2.3 | 21.4 |
| T14 | `run_bandwidth_mmio` | `tests/bitnet_bandwidth_mmio_tb.sv` | - | `PASS: bandwidth HP wiring/window/MMIO` | 0.9 | 18.1 | 2.3 | 21.4 |
| T15 | `sim_channels --channels 16` | `tests/bitnet_channels_tb.sv` | U55C branch only | `PASS: 16-channel bitnet_control ...` | 1.0 | 27.5 | 9.9 | 38.5 |
| T16 | `sim_embedding` | `tests/embedding_controller_tb.sv` | - | KNOWN FAIL `Embedding result mismatch token=0 e=1` (not investigated) | 0.5 | 0.8 | 2.3 | 3.7 |

```
T12 without D6: FileNotFoundError build/reference/full_model/results.json (before simulation)
T1 work dir: build/layer_control_dma_sim-group2-mvm4-shared
T1 config = shipped config of rtl/bitnet_control_wrapper.v (MVM_PORTS=4 SHARED_QUANT=1 GROUP_HEADS=2)
```

## COVERAGE

```
T1   bitnet_control via AXI-Lite; real layer-0 weights/scales from build/model; 5 full layers at positions 0-4 (18 stages each) + invalid/fault/clear = 20 commands; all intermediates vs PyTorch; KV cache; aliases; ownership; IRQs; AXI faults; memory tests/axi_multiport_test_memory.sv (deterministic stalls)
T2   same real-layer comparison; layer_controller + engines instantiated directly (no bitnet_control); default generics GROUP_HEADS=1
T3   layer controller: all stages/layers/positions, resident descriptors, ownership, errors, reset; mocked engines
T4-6 decoder controller / decoder engine / engine + layer controller sequencing
T7   generation: multi-turn, stalls, errors, 32-token context, reset
T8   matvec row partition: offsets, counters, rejected descriptors, faults; --ports in {1,2,4}
T9   matvec_parallel_dma: radix-3 lanes, shared quantizer, exact numpy reference, padding, canaries, faults, reset; --ports in {2,4}
T10  LM head partition controller, 2 ports
T11  LM head N-way argmax reduction, ties, gaps, faults, at 2/3/4/8/16 ports
T12  lm_head_parallel_dma, 2 real lanes, exact logits/argmax, bounds, faults; flag adds checkpoint rows
T13  HP3 ownership between head, projection, attention
T14  bandwidth monitor wiring, window, MMIO map
T15  per-channel port mapping at 16 channels (BITNET_CHANNEL_PORTS defined by the driver)
T16  embedding controller
```

## T1 PER-LAYER MEASUREMENT

```
total wall 508.3 s = xvlog 0.9 + xelab 4.8 + xsim 501.0 + python 1.6
simulated 31,823,600 ns = 3,182,360 cycles (TB clock always #5, 10 ns; cycles = dut.lc_cycles)
method: same snapshot run in 20 us steps with wall-clock stamps; resolution ~0.5 s
```

| command | position | cycles | wall s |
|---|---|---|---|
| 2 | 0 | 438667 | 69.6 |
| 3 | 1 | 449625 | 71.3 |
| 4 | 2 | 454051 | 67.3 |
| 5 | 3 | 456495 | 75.5 |
| 6 | 4 | 461056 | 72.6 |
| 17 | 0 | 438314 | 67.9 |

```
per layer: ~440k-460k cycles, ~71 s wall, ~157 us wall per simulated cycle
```

## FULL TOKEN (computed; no full-token testbench exists)

```
layers        30 x 451,979 (mean pos 0-4)                       = 13.56M cycles
lm head       128256 rows / 4 ports = 32064 rows per lane
              ideal 320 cycles/row                              = 10.26M cycles
              measured ~463 cycles/row (4-port head TB, stalling memory) = 14.85M cycles
embed + norm  not measured, small
token         ~24M-28M simulated cycles
wall layers   30 x ~71 s                                        = ~36 min
wall head     10.3M-14.9M x (26 us head-only TB .. 157 us full design) = 4.5-39 min
wall token    ~40-75 min
blocker       a full-token TB needs a memory model holding the whole 1.08 GB image; none exists
caveat        sim clock and memory stalls are not DDR/HBM or the board clock; no tokens/s from these numbers
```
