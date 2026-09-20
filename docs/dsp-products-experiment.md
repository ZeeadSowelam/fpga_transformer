# DSP ternary products

The preceding four-port selective-adder candidate closes isolated timing but
fails full-chip placement at 119,824 logic LUTs, 2,704 over the device limit.
This variant keeps every elastic binary reduction stage and expresses ternary
sign/zero selection as an exact signed activation times a two-bit -1/0/+1
factor. The product register requests DSP mapping. Invalid codes still produce
zero and poison the packet; product width retains the negated minimum integer.
The aim is to trade spare DSP multipliers for LUT negation/multiplexing logic.

Dot tests pass 39 packets / 3,857 beats and 16 reset ages. Four-port shared
quantizer DMA passes 190 commands with independent reference sums, bounds,
padding, canaries, faults and reset. Source-bound receipts are archived.

Isolated synthesis is running to establish the actual mapping/resources.
Full-layer validation, isolated routing, full-chip fit/timing and board speed
remain unproven. No board firmware changed.
