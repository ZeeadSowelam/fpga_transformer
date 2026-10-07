# Matvec result FIFO timing isolation

Base: `77f3145254badcb58fb97872443e5a7eec1a3730`.

`matvec_dma` now buffers `{last, signed 32-bit sum}` in a two-entry FIFO before the BF16 scaler or raw result packer. The core's `result_ready` depends only on registered FIFO occupancy. Occupancy one permits a push and pop on the same cycle; a full FIFO waits one cycle after a pop before accepting another result. The packed-result FIFO downstream is unchanged. The FIFO resets its valid state and is empty when a command finishes.

Bounded simulation passed:

| Test | Result |
| --- | --- |
| `python -m tools.sim_matvec --dma --quick` | 43 ternary DMA commands passed |
| `python -m tools.sim_radix3_matvec --dma --quick` | 43 radix-3 DMA commands passed |
| `python -m tools.sim_radix3_matvec --external-quant --quick` | 43 external-quant DMA commands passed |
| `python -m tools.sim_radix3_matvec --parallel-dma --shared-quant --ports 4 --quick` | 58 four-port projection commands passed |

The single-DMA tests add back-to-back raw and BF16 64-row commands with a held-off AXI writer. They assert occupancy two and producer stall, stable buffered payload for ten stalled cycles, a simultaneous push/pop at occupancy one, and an empty FIFO at `done`. Row results are distinct 0–63 and checked in order through the existing output-memory oracle. Existing commands also cover random results, faults, canaries, and reset.

Vivado 2025.2 standalone OOC synthesis, radix-3 lane with external quantizer, K26 `-2LV`, 4.000 ns clock, two threads, identical sources except `matvec_dma.sv`:

| Metric | Baseline | Candidate |
| --- | ---: | ---: |
| Worst internal setup slack | +0.146 ns | +0.375 ns |
| Constrained `m_axi_rready` output slack | +1.031 ns | +1.637 ns |
| `m_axi_rready` path delay | 2.893 ns / 9 LUT levels | 2.287 ns / 7 LUT levels |
| CLB LUTs | 5,682 | 5,707 |
| CLB registers | 4,740 | 4,744 |
| CARRY8 / DSP / RAMB36 / RAMB18 | 333 / 130 / 18 / 8 | 333 / 130 / 18 / 8 |

The output comparison uses a zero-nanosecond output-delay constraint to make `m_axi_rready` visible to STA; it is not a board timing claim. The original worst internal path began at `bf16_output` and reached the core activation RAM enable through the ready chain. The candidate worst internal path is inside the scaler's rounding datapath. These are synthesized, unplaced estimates; the full routed control design must establish the actual 250 MHz result.

Reproduction: `tools/probe_matvec_result.tcl`, using the baseline source from `git show 77f3145:rtl/matvec_dma.sv` and the candidate source from this branch. Baseline source SHA-256: `819dc59f21d8f8280bd6d67a1d7cb709db3f2a8a945cb988160f81367755e25d`; candidate source SHA-256: `e870d599ca769bb00fbb85a8a88f51fcb74ec30e3e21527b9ef89c34e7d02ed8`.
