# Running bitnet on the Alveo U55C

Ordered steps from a clean clone to generated tokens on the U55C, for the
professor's machine reached over SSH from EWS.

## What has and has not been run

| step | status |
|---|---|
| 1. `platforminfo` / `xbutil examine` | **never run by us** (needs the card host) |
| 2. fetch, pack, verify the model | run on Windows (2026-12-02); same commands on Linux |
| 3. package the kernel (`package_kernel.tcl`) | run on Windows with Vivado 2025.2: produced a 193 KB `.xo`, all 18 `m_axi` and `s_axi_control` inferred. **Not run on Linux** |
| 4. `v++ --link` | **never run** |
| 5. host `probe` | **never run on a card.** Only `--dry-run` has run |
| 6. host `single` | **never run on a card** |
| 7. host `generate` | **never run on a card** |

What *has* run is simulation: `tests/full_token_tb.sv` at 16 channels (the same
`bitnet_control` configuration this kernel wraps) generated 11 then 358 from the full
model, matching the CPU reference. That is xsim against a test memory model, not HBM
and not this xclbin. **Everything from step 4 on is untested by us.**

## 1. Confirm the card and platform (seconds) - never run

```bash
source /opt/xilinx/xrt/setup.sh
source /tools/Xilinx/Vitis/2025.2/settings64.sh   # adjust to the install path
platforminfo -l                 # exact platform name, e.g. xilinx_u55c_gen3x16_xdma_3_202210_1
xbutil examine                  # the card's BDF and installed shell
xbutil examine -d <BDF>         # shell name/version must match the platform above
```

Write down the platform name `platforminfo -l` prints; step 4 needs it. If the
installed shell on the card doesn't match the platform, stop: the xclbin won't load.
While here, note the HBM entries in `platforminfo -p <platform>` (memory section). We
assume HBM[0] starts at address 0 (unknown 2 below).

## 2. Model image (minutes, ~1.2 GB download + 1.1 GB output) - run on Windows

```bash
git clone <repo> && cd fpga_transformer && git checkout u55c-port-control
python3 -m venv .venv && . .venv/bin/activate && pip install -r requirements.txt   # numpy only
python -m tools.fetch_model     # .cache/model, SHA-256 checked against model/source.lock.json
python -m tools.pack_model      # build/model/model.bin, 1,076,318,208 bytes
python -m tools.verify_model    # re-checks every tensor against the checkpoint
```

No `torch` is needed for these. If the machine has no internet, copy `build/model/`
from another machine (check `sha256sum build/model/model.bin` against
`image_sha256` in `build/model/manifest.json`). Do **not** use `--channels`: this build
reads the one contiguous `model.bin`; the per-channel images aren't read by the RTL yet.

## 3. Package the kernel (~1 minute) - run on Windows only

```bash
vivado -mode batch -source boards/u55c/vitis/package_kernel.tcl
# -> build/u55c_kernel/bitnet_u55c.xo
```

Run from the repository root. Expect this warning (unknown 1 below):
`[IP_Flow 19-5101] Packaging a component with a SystemVerilog top file is not fully supported`.

## 4. Link (hours) - never run

```bash
mkdir -p build/u55c_link
v++ --link -t hw \
    --platform <platform name from step 1> \
    --kernel_frequency 245 \
    --config boards/u55c/vitis/connectivity_global.cfg \
    --save-temps --temp_dir build/u55c_link/tmp --log_dir build/u55c_link/logs \
    -o build/u55c_link/bitnet_u55c.xclbin \
    build/u55c_kernel/bitnet_u55c.xo
```

- **This takes hours** (synthesis + place + route of a ~270k-LUT kernel plus the shell;
  budget 3-6 h, more if routing struggles). Run it under `nohup` or `tmux` so an SSH
  drop doesn't kill it: `tmux new -s link`, run, `Ctrl-b d`, later `tmux attach -t link`.
- Use `connectivity_global.cfg`, **not** `connectivity.cfg`. The global map lets every
  master reach all 32 pseudo-channels. The per-lane map (lane *i* -> HBM[*i*]) would leave
  lanes 3-15 unable to reach their weights, because the image is contiguous.
- Timing: the kernel was only ever timed out of context at module level. If the link
  reports a timing failure at 245 MHz, retry with `--kernel_frequency 220` before
  anything else.
- Keep `build/u55c_link/logs` and the `*.rpt` under `tmp` if it fails; they're the
  first thing to send back.

## 5-7. Host, in order: probe, single, generate - never run on a card

The host is `tools/u55c_host.py` (Python + pyxrt, standard library only). pyxrt
ships with XRT; `source /opt/xilinx/xrt/setup.sh` puts it on `PYTHONPATH`. Use
the system `python3` that matches XRT's pyxrt build (not the numpy venv, unless it can
import `pyxrt`). Check with `python3 -c "import pyxrt"`.

Any mode can be rehearsed with no card: add `--dry-run` and it prints every register
access and buffer step it would make.

### 5. probe (seconds)

```bash
python3 tools/u55c_host.py probe --xclbin build/u55c_link/bitnet_u55c.xclbin
```

Loads the xclbin, opens the kernel as `xrt::ip` (user-managed), and reads the identity
registers. Expect `PROBE PASS` with `identity 0x424e5431`, `clock 245000000`,
`model ABI 2`, `ports 18`, and the tick counter advancing. It also lists the xclbin's
memory banks: send that list back, since step 6 picks a bank from it. If probe fails
with the wrong ID or a stopped tick counter, the kernel isn't responding (clock,
reset or the IP name); nothing later will work.

### 6. single token (about a minute, mostly the 1.4 GB copy)

```bash
python3 tools/u55c_host.py single --xclbin build/u55c_link/bitnet_u55c.xclbin --verify
```

Allocates one HBM buffer of 1,407,668,224 bytes (model + KV cache + scratch; size from
`boards/u55c/bitnet_board_pkg.sv`, not from `model.bin`), checks it landed at device
address 0, copies `model.bin` in unmodified, zeros the rest, reads the model back
(`--verify`), then clears the context, appends prompt [128000, 9906], sets limit 1 and
starts. Expect `TOKEN 11` and `MATCH`.

Failure modes it reports:
- `Buffer landed at device address 0x...`: unknown 2. The RTL addresses HBM absolutely
  from `DDR_BASE=0`; stop and send the address and the probe's memory listing.
- buffer allocation fails: a 1.4 GB buffer spans three 512 MB pseudo-channels. If XRT
  won't allocate it in the chosen bank, rerun with `--mem-index N` for a grouped
  `HBM[0:31]` entry from the probe listing.
- `Context clear failed`: rerun after reloading the xclbin (`xbutil reset -d <BDF>`, or
  reload) with `--skip-clear`, which issues exactly the simulated sequence (no clear,
  valid only on a fresh load). The clear (`0x800 = 3`) is what the KV260 host does on
  every run but it hasn't been simulated in the 16-channel mapping.
- `Generation fault` or a wrong token: send the full output; status and stop reason
  are in it.

### 7. full generation

```bash
python3 tools/u55c_host.py generate --xclbin build/u55c_link/bitnet_u55c.xclbin --max-tokens 2
python3 tools/u55c_host.py generate --xclbin ... --prompt 128000 9906 --max-tokens 32 --results build/u55c_run.json
```

With the default prompt and 2 tokens the expected output is 11 then 358 (`MATCH`).
Longer runs print tokens as they arrive; there's no reference beyond token 2 unless
`build/reference/full_model/results.json` covers the prompt. Decoding to text happens
only if the `tokenizers` package and `.cache/model/tokenizer.json` are present; it's
optional.

The JSON record includes wall-clock seconds and the kernel's cycle counter (mod 2^32).
Per the team's rules, speed is only claimed with exact output plus board timing; see
unknown 3 before reading anything into the number.

## Known unknowns

1. **SystemVerilog top packaging.** `package_kernel.tcl` warns that an SV top is "not
   fully supported". It packaged cleanly on Windows, but if `v++ --link` objects to the
   `.xo`, the top (`boards/u55c/vitis/bitnet_u55c.sv`) needs converting to a Verilog
   wrapper. That's a small regeneration in `tools/gen_u55c_kernel.py`, but it costs a
   link attempt.
2. **HBM channel 0 at kernel address 0.** `boards/u55c/bitnet_board_pkg.sv` puts
   `DDR_BASE` at 0, compiled into the RTL, and every engine adds absolute offsets to it.
   That's correct only if HBM[0] starts at address 0 in the kernel's view and XRT places
   the buffer at the start of the bank. The host checks `bo.address() == 0` and stops
   if not. If it isn't 0, the fix is regenerating the board package with the real base
   and relinking.
3. **Bandwidth will be far below the card's peak.** With `connectivity_global.cfg` the
   contiguous 1.4 GB image sits in about three pseudo-channels (HBM[0..2]), and all 16
   lanes read from those three through the HBM switch. Each pseudo-channel gives
   ~14 GB/s, so expect at most ~40 GB/s, minus switch contention, not the 460 GB/s
   peak and not what 16 local channels would give. The per-channel layout
   (lane *i* reads PC *i*) needs the partition-controller address change that isn't
   done. A slow first run is expected and not a failure.

Smaller unknowns, for the record:
- pyxrt API names (`pyxrt.ip`, `bo.address()`, `xclbin.get_mems()`) are from the XRT
  documentation and not run here. If a call is missing in the installed XRT version,
  the error names it; the C++ `xrt::ip` API has the same calls.
- The `0xf000+8i` pointer arguments in `kernel.xml` only exist to bind each `m_axi` to
  memory. The host never writes them (the RTL returns an error for those addresses).
- There's no DDR test engine on this build (`m_axi` isn't exported). Don't try the KV260
  `ddr_bench`.
