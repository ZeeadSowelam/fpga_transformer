# Registered matvec descriptor predicates

Base: `0386374a6f6649883d88c5350f175c0e6e268c0f`. The selected routed predecessor path was `matvec_dma.result_addr_reg[0]` to `errors_reg[5]/CE`, −0.744 ns at 4 ns (4.376 ns data, ten levels, 70.5% routing), through combinational descriptor validation. This isolated candidate has not been synthesized or routed.

The existing PREPARE, SPANS, and ENDS calculations are unchanged. VALIDATE now registers 14 separate predicates for dimensions, 16-byte alignment, full 41-bit address ranges, result overlap with activations/weights, and optional DDR scale mode/alignment/range/overlap. New CHECK admits or rejects using only those registered bits. No child or AXI command is issued for an invalid descriptor. Valid commands gain one startup cycle; standalone invalid descriptors report `done/error` after five counted cycles instead of four. Core, quantizer, and writer completion sampling is gated to launched phases so stale status cannot affect the added prelaunch cycle. The streaming datapath and buffers are unchanged.

| Bounded xsim command | Result |
| --- | --- |
| `python -m tools.sim_matvec --dma --quick` | PASS, 46 ternary DMA commands, exact CPU-reference sums, faults, bounds, canaries, reset/reuse. |
| `python -m tools.sim_radix3_matvec --quick --dma` | PASS, 46 radix-3 DMA commands with the same checks. |
| `python -m tools.sim_radix3_matvec --quick --parallel-dma --ports 4 --shared-quant` | PASS, 58 four-port shared-quantization projection commands, exact sums and independent AXI checks. |

Standalone tests change command pins immediately after invalid acceptance, assert exactly five validation cycles and no AXI traffic, then recover; a reset while CHECK holds predicates also recovers. The quick fixtures include full 2560-element projection widths and at most 64 output rows per command; they contain no long input context. Archived logs show PASS and command cycles. The radix-3 and shared-four-port JSON files contain source/vector SHA-256 values. Changed source SHA-256: `rtl/matvec_dma.sv` `1b6872b59041ed9d1a60dccf23a49628cf6331828919c70e94916468d6399828`; `tests/matvec_dma_tb.sv` `74f9aa0bca898ca926fe4f5f7debc019663394ca7b7dfb9a7403f7454dc7df7b9a`; OOC script `tools/probe_matvec_check.tcl` `6c506b18188c7d2ff69fcf92d04ea51db994331fa866b3d1917cda73e7ec7a8a`. The candidate-only two-thread, 4 ns OOC script was prepared but not run; physical timing and resources remain unmeasured.
