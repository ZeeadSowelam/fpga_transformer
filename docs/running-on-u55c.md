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
model, matching the CPU reference. That run read one contiguous image. It was first run
with the KV260 board package. On 2026-12-15 it was rerun with this kernel's U55C package
(`DDR_BASE=0`) and passed again, with the same tokens and the same cycle count
(25,988,039). So the U55C address map is not what breaks the per-channel run below, and the
contiguous layout is still the one to build first (with `connectivity_global.cfg`). With the
per-channel images (each lane reads only its own `channelNN.bin`; the contiguous
projection weights are overwritten with 0xFF so a stray read would fail), the real-layer
test passes with cycles identical to the contiguous run. The full-token run in this layout
**fails** (2026-12-15): the first 30 layers match the contiguous run, then the decoder
faults before the first token. That fault turned out to be the simulator's test memory, not
the design. xsim's memory wraps at 2 GB, so channel images 8-15 (placed above 2 GB in the
testbench) overwrote part of the embedding table, and position 1's token read weight bytes
instead of its embedding. The per-channel layout is therefore **unproven** rather than
failing; it still needs a clean full-token run. **Don't build hardware from the per-channel layout until
that is fixed.** All of this is xsim against a test memory model, not HBM
and not this xclbin. **Everything from step 4 on is untested by us.**

## Memory map (per-channel build)

| region | HBM address | pseudo-channels | written by the host from |
|---|---|---|---|
| contiguous model (norms, input embeddings, scales) | 0 .. 1,076,318,208 | HBM[0..2] | `build/model/model.bin` |
| KV cache, scratch | up to 1,407,668,224 | HBM[2] | zeroed |
| channel image *i* (*i* = 0..15) | 8 GiB + *i* x 512 MiB, 68,079,616 B each | HBM[16+*i*] | `build/model/channelNN.bin` |

Lane *i* (`m_axi_chNN`) streams its matvec and LM-head weights from HBM[16+*i*]. It also
reads activations and writes results in scratch (HBM[2]), so every lane still needs the
full HBM range. `CHANNEL_BASE` (`40'h200000000`) and `CHANNEL_STRIDE` (`40'h20000000`)
are compiled into `boards/u55c/vitis/bitnet_u55c.sv` by `tools/gen_u55c_kernel.py`. The
host reads them back from that file, so the two can't drift apart.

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
python -m tools.pack_model --split-only --channels 16
                                # build/model/channel00..15.bin (68,079,616 B each) + channels.json, ~3 s
```

No `torch` is needed for these. If the machine has no internet, copy `build/model/`
from another machine (check `sha256sum build/model/model.bin` against
`image_sha256` in `build/model/manifest.json`, and each `channelNN.bin` against
`channel_sha256` in `channels.json`). Both are needed: the kernel reads norms, input
embeddings and scales from `model.bin`, and every projection and LM-head weight from the
channel images. The split must be 16 channels. The host refuses any other split, because
`rtl/bitnet_channel_pkg.sv` (offsets inside each image) is compiled into the kernel.

## 3. Package the kernel (~1 minute) - run on Windows only

```bash
vivado -mode batch -source boards/u55c/vitis/package_kernel.tcl
# -> build/u55c_kernel/bitnet_u55c.xo
```

Run from the repository root. Expect this warning (unknown 1 below):
`[IP_Flow 19-5101] Packaging a component with a SystemVerilog top file is not fully supported`.

The script now also adds `rtl/bitnet_channel_pkg.sv` and defines both
`BITNET_CHANNEL_PORTS` and `BITNET_CHANNEL_IMAGES`. The `.xo` that was packaged on Windows
(2026-12-02) predates the per-channel build. Regenerate with
`python -m tools.gen_u55c_kernel` and repackage. The new script has **not** been run.

## 4. Link (hours) - never run

```bash
mkdir -p build/u55c_link
v++ --link -t hw \
    --platform <platform name from step 1> \
    --kernel_frequency 245 \
    --config boards/u55c/vitis/connectivity.cfg \
    --save-temps --temp_dir build/u55c_link/tmp --log_dir build/u55c_link/logs \
    -o build/u55c_link/bitnet_u55c.xclbin \
    build/u55c_kernel/bitnet_u55c.xo
```

- **This takes hours** (synthesis + place + route of a ~270k-LUT kernel plus the shell;
  budget 3-6 h, more if routing struggles). Run it under `nohup` or `tmux` so an SSH
  drop doesn't kill it: `tmux new -s link`, run, `Ctrl-b d`, later `tmux attach -t link`.
- Use **`connectivity.cfg`**. Each master can reach all 32 pseudo-channels, and the `.N`
  suffix picks which HBM switch port it enters at:

  ```
  sp=bitnet_u55c_1.ch00:HBM[0:31].16   ... sp=bitnet_u55c_1.ch15:HBM[0:31].31
  sp=bitnet_u55c_1.vec:HBM[0:31].0
  sp=bitnet_u55c_1.attn:HBM[0:31].1
  ```

  Lane *i* enters next to its image in HBM[16+*i*]. Vector and attention enter next to
  scratch and the KV cache. The range has to stay `0:31`, not a single PC. Every lane
  also reads activations from scratch and writes its results there (HBM[2]), and a lane
  restricted to `HBM[16+i]` alone could not reach them.
- **Fallback:** if `v++` rejects the `.N` switch-port syntax (never tried, unknown 4), link
  with `connectivity_global.cfg` instead. It is the same map without the port index, so
  `v++` chooses the ports. The data layout is unchanged and the host needs no change.
  Lanes may then cross the switch to reach their image, which costs bandwidth but not
  correctness.
- The old strict map (lane *i* -> `HBM[i]`) is gone. It would have cut every lane off from
  scratch.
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

### 6. single token (a few minutes, mostly copying ~2.2 GB)

```bash
python3 tools/u55c_host.py single --xclbin build/u55c_link/bitnet_u55c.xclbin --verify
# channel images elsewhere: add --channel-dir <folder with channels.json and channelNN.bin>
```

Before touching the card, the host checks `model.bin` and the channel images. The split
must be 16 channels of `CHANNEL_IMAGE_BYTES` (from `rtl/bitnet_channel_pkg.sv`), and every
`channelNN.bin` must exist at that size.

It then allocates **one device-only buffer from address 0 to the end of channel 15's
image**: 8 GiB + 15 x 512 MiB + 68,079,616 = 16,711,077,888 bytes, across all 32
pseudo-channels. That one buffer fixes every address the RTL uses. Being device-only, it
has no 15.6 GB host shadow. The host checks the buffer landed at device address 0, then
writes through a 64 MB staging buffer (`bo.copy`): `model.bin` at 0, `channelNN.bin` at
8 GiB + NN x 512 MiB, and zeros over the KV cache and scratch. The gaps between images are
left as they are, since nothing reads them. With `--verify` it reads back every copied
byte of the model and of every image. Then it clears the context, appends prompt
[128000, 9906], sets limit 1 and starts. Expect `TOKEN 11` and `MATCH`. `--dry-run` prints
every copy with its device address.

Failure modes it reports:
- `Buffer landed at 0x...`: unknown 2. The RTL addresses HBM absolutely from
  `DDR_BASE=0`, and the channel images at `CHANNEL_BASE` + *i* x `CHANNEL_STRIDE`. Stop and
  send the address and the probe's memory listing.
- buffer allocation fails: the buffer spans all of HBM except the last ~450 MB, so it
  needs a grouped `HBM[0:31]` bank. If the default pick fails, rerun with `--mem-index N`
  for that entry in the probe listing. If XRT refuses that too, nothing else can be using
  HBM. Send the error and the listing.
- `channels.json is a N-channel split`: rerun `python -m tools.pack_model --split-only
  --channels 16`.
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
2. **HBM channel 0 at kernel address 0, and PC *n* at *n* x 512 MiB.**
   `boards/u55c/bitnet_board_pkg.sv` puts `DDR_BASE` at 0, compiled into the RTL, and
   every engine adds absolute offsets to it. The channel images assume HBM[16+*i*] starts
   at 8 GiB + *i* x 512 MiB. Both hold only if the kernel sees HBM as one flat 16 GiB range
   from 0 and XRT places the buffer at its start. The host checks `bo.address() == 0` and
   stops if not. If the real layout differs, regenerate the board package
   (`DDR_BASE`) and the kernel top (`CHANNEL_BASE`/`CHANNEL_STRIDE` in
   `tools/gen_u55c_kernel.py`), then relink.
3. **Bandwidth is not measured.** Weight streaming is now spread across 16
   pseudo-channels (HBM[16..31], one per lane, ~14 GB/s each). That is most of the
   traffic, but the vector engine, attention, KV cache, scratch and the contiguous model
   still share HBM[0..2]. Simulation says nothing about HBM: its memory model is not HBM
   and has no switch. Do not read a token rate into the first run.
4. **The `.N` switch-port suffix in `connectivity.cfg`** (`HBM[0:31].16`) has never been
   through `v++`. If the link rejects it, use `connectivity_global.cfg` (step 4).

Smaller unknowns, for the record:
- pyxrt API names (`pyxrt.ip`, `bo.address()`, `xclbin.get_mems()`) are from the XRT
  documentation and not run here. If a call is missing in the installed XRT version,
  the error names it; the C++ `xrt::ip` API has the same calls.
- The `0xf000+8i` pointer arguments in `kernel.xml` only exist to bind each `m_axi` to
  memory. The host never writes them (the RTL returns an error for those addresses).
- There's no DDR test engine on this build (`m_axi` isn't exported). Don't try the KV260
  `ddr_bench`.
