# Cached vocabulary stream and argmax

`lm_head_engine` loads one 2,560-element BF16 hidden vector, then replays it
from a 320-by-128-bit synchronous cache for contiguous vocabulary rows. It
uses the actual `lm_head_dot` arithmetic core. The hidden vector is fetched
once per command; later weight beats cannot overwrite the cache.

Commands specify a first vocabulary row and a nonzero count whose 33-bit end
must be at most 128,256. Full inference uses first row zero and count 128,256;
subranges support bounded numerical diagnostics. Invalid ranges complete with
descriptor error before accepting either input stream. Hidden and weight
streams have separate valid/ready handshakes. Each last marker denotes the end
of its entire command stream, not individual weight rows.

Every row emits a BF16 logit, absolute vocabulary index and final-row flag.
These remain stable until the receiver accepts them. The engine then starts
the next row. This backpressure lets a DMA wrapper capture diagnostic logits
without dropping values. Done is reported only after the final logit is consumed.
`completed_rows` counts consumed logits, not merely finished dot products.

Argmax compares BF16 values numerically, including infinities and signed zeros.
Only a strictly greater result replaces the current best, so equal maxima
select the lowest vocabulary index. Any marker or arithmetic error suppresses
selection: token becomes `0xffffffff`, selected logit remains zero, and the
error bits explain failure. The engine still consumes the accepted stream and
emits all logits so an enclosing DMA can finish draining. Invalid arithmetic
produces a diagnostic NaN for that row. Busy commands/ACKs are ignored; idle ACK
clears done. Reset cancels the engine and dot pipeline.

Error bits are descriptor (0), input stream markers (1) and arithmetic (2).
The selected token/logit and error status remain stable until the next command.

Reproduce from the isolated worktree:

```bash
/home/kyle/fpga_transformer/.venv/bin/python -m tools.sim_lm_head_engine \
  --reference-root /home/kyle/fpga_transformer
```

The suite passes 23 commands / 73 logits, including five checkpoint-backed
ranges, the last vocabulary row, signed-zero and repeated-max ties, all-negative
rows, overflow, input stalls, stalled logit consumers, marker/range failures,
arithmetic faults, busy command/ACK isolation and reset during loading/execution.
This does not execute all 128,256 rows or AXI traffic.

Out-of-context synthesis infers two RAMB36 tiles for the hidden cache and
reports 18,052 LUTs, 10,680 registers and no DSPs for the complete engine.
Estimated internal setup slack is +4.201 ns at 100 MHz. External I/O timing,
routed timing and integration into the deployed control design remain unproven.

Next wrap the engine with the existing ordered AXI reader and writer. Read the
hidden row first, then stream the contiguous resident embedding table. Optional
logit capture must pack eight BF16 results per 128-bit beat, zero-pad a final
partial beat for diagnostic subranges, and remain inside reserved scratch DDR.
Complete only after reader, engine and optional writer finish, retaining any
error across phases. Preserve draining on AXI response errors. The default
generation path consumes logits locally and returns argmax; full-vocabulary
capture supports physical numerical comparison before decoder integration.
