# Attention DMA

`rtl/attention_dma.sv` transfers one query head and contiguous cached K/V heads
from reserved DDR through the complete attention engine, then writes one BF16
output head. MMIO/IRQ and Vivado integration remain pending; it is not deployed.

A command latches four 40-bit addresses (Q/K/V/Y), 1–4096 tokens and a position
below that count. Q/Y span 256 bytes; K/V each span `tokens * 256` bytes. All
addresses must be 16-byte aligned and all spans must fit reserved DDR. End
calculations use 41 bits to detect overflow. Exact reservation-limit endings
are valid. Y must be disjoint from K/V to preserve the cache. It may equal Q
exactly or be disjoint from it; partial Q overlap is rejected. Read-only input
spans may overlap. Invalid commands issue no AXI transactions.

The single reader transfers Q, then K, then V. V waits for its first probability
so blocked V responses cannot prevent required K reads. The writer may queue
its address early; data appears only after all inputs have been consumed.
Completion waits for the core, input transfers and final write response.

Error bits: descriptor at 0, core errors at 1–3, AXI read at 4, AXI write at 5.
Faulted reads are recorded while declared traffic and arithmetic drain; flagged
results are not valid inference. Read beats equal `16 + 32*tokens`; write beats
equal 16. Cycle and accumulated read-wait counters reset per command. Done stays
set until ACK or another command. A preparation state clears prior core status,
so commands can run safely without an intervening ACK.

```bash
.venv/bin/python -m tools.sim_attention_dma
```

XSim passes 145 completed commands: 113 attention payloads, three response/RLAST
fault tests, recovery without ACK, 22 invalid descriptors, four exact-upper-bound
transfers and two reset-recovery commands. Checks include every DDR output beat,
canaries, exact transfer counts, drained AXI queues, descriptor latching,
in-place Q, full 4096-token rows and 4-KiB burst boundaries. Reset tests reset
both master and AXI peer; master-only reset with outstanding live transactions
is not verified.

The queued memory model now supports a configurable storage window and RLAST
fault injection. Its default still passes the 67-command vector/RoPE DMA
regression. Attention uses an 8-MiB window to avoid accidental fixture aliasing.

Standalone synthesis estimates WNS +1.137 ns at 100 MHz, using 10,333 LUTs,
6,661 FFs, 6.5 BRAM tiles and 27 DSPs. Full-design routed timing and physical
evidence remain pending. Results: [attention DMA](results/attention-dma-2026-09-11.json).

Next add registers/IRQ in `bitnet_control`, wire the AXI master in the Vivado
project, and add the PS fixture runner. Require integrated simulation, routed
timing, package verification and board tests before claiming physical attention
support. KV-cache management and multi-head/layer sequencing follow.
