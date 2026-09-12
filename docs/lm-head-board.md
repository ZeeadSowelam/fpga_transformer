# Physical LM-head verification

The standalone board test copies audited final-normalization outputs to scratch
and starts the PL head over all 128,256 resident embedding-table rows. PS performs
no head arithmetic. Decoder-to-head chaining is a separate, unfinished milestone.

Generate fixtures from the existing source-bound audits:

```bash
.venv/bin/python -m tools.head_board_fixtures
```

In the isolated worktree, add
`--reference-root /home/kyle/fpga_transformer` to reuse the main audit artifacts.
The generator checks audit source/vector hashes, shared reference/checkpoint
identity and model image hash. The thirteen fixtures contain five prompt hidden
vectors and eight autoregressive hidden vectors, exact BF16 logits and greedy
winners. The manifest preserves the differing CPU-logit counts.

After building, packaging and deploying the head-capable firmware (`0x1fff`):

```bash
.venv/bin/python -m tools.kria_control push
.venv/bin/python -m tools.kria_control push-head
.venv/bin/python -m tools.kria_control head-test
```

In the isolated worktree, append
`--socket /home/kyle/fpga_transformer/.cache/kria-ssh.sock` to each SSH command.
`push` transfers and compiles the PS clients; deployment remains the separate
`kria_control deploy` command. Do not run `head-test` on the old decoder firmware.

Each fixture runs with and without output capture. The test checks all captured
logits, token/logit selection, exact DMA beat counts, input preservation, adjacent
guards, no writes with capture disabled, status and IRQ source 256. An empty-row
descriptor must fail without DMA traffic. The entire 1,179,783,168-byte resident
model is compared with its validated file before and after the tests.

The board wrapper independently compares binary captures with fixture logits;
it checks record order/count, results, counters and selections and records binary
and verifier hashes plus the boot ID. Results and captures are retrieved under
`build/board/head-results.json*`, including on benchmark failure. A complete
thirteen-fixture run requires 26 commands and 1,667,328 captured exact logits.

Current evidence: fixture generation, host and Kria compilation and verifier
acceptance/wrong-token rejection pass. All thirteen fixtures are transferred to
the Kria. Physical execution awaits the integrated build and
deployment. The already deployed decoder is unchanged by preparing these files.
