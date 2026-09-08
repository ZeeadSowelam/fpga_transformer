# Development status

## 2026-09-08: model and arithmetic checkpoint

The full GOAL.md objective remains active. This is an initial implementation
milestone, not an inference accelerator or a completed deployment.

Verified:

- Downloaded the pinned 1178623988-byte Microsoft checkpoint and verified its
  SHA-256 against the upstream LFS object ID.
- Validated every checkpoint tensor's shape, dtype, payload size, and offset.
- Packed all 542 tensors into a relocatable image. Independent full verification
  proves each BF16 tensor and every ternary row/column agrees with the checkpoint.
- Four model-contract tests pass; four existing wrapper-generator tests pass.
- XSim passes 67 arithmetic packets / 9425 beats, including 28 real checkpoint
  rows, all scalar ternary codes, signed extremes, 6912-term accumulation,
  backpressure, invalid-code propagation, and reset of partial/pending results.
- Vivado 2025.2 synthesized and routed the 16-lane primitive for
  `xck26-sfvc784-2LV-c`: 323 LUTs, 83 FFs, zero DSP/BRAM. Target 200 MHz; routed
  WNS +0.558 ns, WHS +0.025 ns, TNS/THS zero. The timing fixture adds 199 boundary
  FFs, for 282 FFs total. All DUT paths, including reset and ready, are timed
  between real registers. Only the fixture's external ports are false-pathed;
  there are zero unconstrained internal endpoints. The assumed OOC clock source
  is BUFGCE_X0Y0. This is a primitive feasibility result, not integrated system
  timing signoff. Reports: `build/synth_dot/`. The timing fixture is not a
  functional stream adapter and must not be used for deployment.
- SSH and sudo access verified; live board/software/DDR inventory collected.

Current implementation boundaries:

- `rtl/ternary_dot.sv` performs integer dot products only. Activation scaling,
  BF16 behavior, and complete layer numerical comparison remain unimplemented.
- The model packer emits metadata for a future loader/controller; those consumers
  are not implemented. The layout's scratch area is reserved but not subdivided.
- Legacy Vivado sources and WIP transformer are prototypes, not a working
  implementation of the pinned model. The new RTL has not been connected to PS.
- No custom PL bitstream has been activated. No accelerator memory is reserved.

## Next milestones and completion gates

1. Automate a fresh Tcl build and `xmutil` package for PS/PL register, interrupt,
   and DDR validation. Reserve upper DDR at boot and verify exclusion from Linux.
2. Measure AXI read/write bandwidth, outstanding bursts, and backpressure on the
   actual KV260. Choose parallel-stream layout and datapath width from evidence.
3. Establish the numerical reference with actual checkpoint vectors. Implement
   activation quantization/scaling, RMSNorm, BF16 conversions, RoPE, attention,
   softmax, residuals, and the exact FFN. Verify a full layer's intermediates.
4. Implement model loading, shared embedding/LM head, GQA KV addressing, full
   layer sequencing, prefill, decode, argmax, and context lifecycle. Track append,
   processing, prompt boundary, output consumption, and KV validity separately.
5. Integrate PS tokenization/chat template, MMIO/interrupt driver, output tokens,
   chatbot, and benchmark mode. Verify inference numerics on physical hardware.
6. Close full-design timing, report resources and measured DDR/compute stalls,
   prefill/decode rates, TTFT, context scaling, and power where practical.
7. Audit every GOAL.md deliverable from a fresh checkout, including build,
   deployment, model reconstruction, numerical verification, demo, and benchmark.

The old initial worktree changes were `GOAL.txt` deleted, `GOAL.md` untracked, and
the local SSH skill untracked. The implementation does not rewrite the user's
goal text or the nested WIP repository.
