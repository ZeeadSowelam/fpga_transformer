# RC6 banked LM-head accumulation prototype

Each eight-lane product is split into at most two adjacent 32-bit columns.
The columns have opposite parity, so each lane updates one indexed even bank
and one indexed odd bank per beat. The existing signed 42-bit columns, pair
tree, fold, and BF16 round order remain exact. A 17-bit row tag on each bank
entry makes untouched columns zero for the current row while the prior row is
being snapshotted. The engine limits a command to at most 128,256 rows, within
the tag range.

Vivado Simulator 2025.2 checks passed on 2026-10-07:

| Check | Result |
| --- | --- |
| `tools.sim_lm_head_engine` | 20 exact engine commands, including random BF16 rows, marker/model-range faults, reset, output stalls, argmax ties, repeated same-bin updates, opposite-sign cancellation, zero rows after nonzero rows, a shift at the bin 4/5 boundary, and maximum finite hidden plus maximum legal weight exponents (bins 8/9). No command exceeded 16 rows. |
| `tools.sim_lm_head_dma` | 37 exact DMA commands with capture, in-place output, AXI faults, canaries, and reset; at most 19 rows per command. |
| `tools.sim_lm_head_stream` | Three continuous rows accepted one beat per cycle through both boundaries, with a zero middle row and bounded backpressure at the last beat when output slots fill. |

SHA-256 of tested sources and generated exact fixtures:

| File | SHA-256 |
| --- | --- |
| `rtl/lm_head_stream_dot.sv` | `d7d8a5dd24706b201f1b5def41bcd7992719ba3e1f36b040d55f9b09f981003c` |
| `rtl/lm_head_engine.sv` | `b7df406311431eab09b3c4515615b95b4d56f04d58d7053da3c391bddb4698b0` |
| `rtl/lm_head_round.sv` | `a9019b6cd3a4d73dc44cd423a3082442b4f29d6ec27db348b2feaa9b1884f6c6` |
| `tests/lm_head_stream_engine_tb.sv` | `2aa36c1efbe36b16cd2de94b4e1a8709189e025ff0f446205558c851a0163c61` |
| `tests/lm_head_engine_tb.sv` | `55d8beea7aeb19634535de83120918fd31bec9daa0de2c3c3fbe9106fe3fc09d` |
| `tests/lm_head_dma_tb.sv` | `5fb1ed920127fc7fc09161040177569cff9ada2bbee7e50c94c7810662accbd5` |
| `tools/sim_lm_head_engine.py` | `82594d614561009f409cf04c017a8138b7e918652da4a5d1036e112393f279c6` |
| `tools/sim_lm_head_dma.py` | `3da98817d289a3bb8ffdaf39cad344780009a7a357fc9064c3056b2602e63572` |
| `tools/sim_lm_head_stream.py` | `4cc207dfc640569272df2980b76fb3b944523145feaa3eb1eea52f5aa5388450` |
| Generated engine `vectors.txt` | `76e80d790daa5aa840fc3b44b58f723dfb72c58827bc1dfd8147b31b933113f5` |
| Generated DMA `vectors.txt` | `3129e6da915d25e4eae031d5bfe7b3a8dd36c657fef7f69b30731df2e73499ab` |

The old accumulator has 80 column updates per head; the two-bank source has
16 indexed updates per head. An ideal mapping would save 64 DSPs per head,
or 256 across four heads. Synthesis may choose a different mapping. Dynamic
bank selection and row-tag muxes can increase LUT use or hurt 200 MHz timing.
No synthesis, route, board, or full-vocabulary run was performed.
