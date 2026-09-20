# Goal: Maximum-Throughput BitNet on KV260

Maximize end-to-end decode throughput and minimize time to first token (TTFT) for the working `microsoft/bitnet-b1.58-2B-4T` chatbot on the Kria KV260. Treat tok/s and TTFT as co-equal performance metrics.

Completion means measured tok/s is as close as practical to the board's DDR-only maximum and TTFT is as close as practical to its DDR-only minimum, assuming zero compute overhead:

```text
DDR-only max tok/s = sustainable aggregate DDR bandwidth
                     -----------------------------------
                     minimum required DDR bytes/token
```

Calculate both the interface ceiling and the practical ceiling measured with the intended access pattern. Explain the remaining gap using measured compute time, dependencies, stalls, or resource limits.

## First task: shorten the board test loop

Make `chat.sh` fast for repeated RTL experiments. Make expensive model/DDR checks optional and preserve an explicit full-validation mode.

Explore reusing the model already in DDR while the board and DDR remain alive. A small header should identify the model, packing/layout version, size, and checksum. Skip reloads and full scans for RTL-only iterations when it matches. Force reload and validation after reboot, corruption, model/layout changes, or conversions such as five-trits-per-byte.

## Architectural freedom

The engineer may change as much of the FPGA design and KV260 firmware/software stack as useful for performance. Existing module boundaries, state machines, port assignments, memory maps, protocols, clocks, buffering, controllers, scripts, drivers, and PS/PL responsibilities are not constraints.

Preserve the current working branch as the correctness/performance baseline. Use branches or worktrees for competing experiments, then integrate the best compatible combination into one final branch. Favor measurements and engineering judgment.

## Main direction: widen memory and compute together

The current controller serializes most stages:

- HP1: ternary weights;
- HP2: embeddings, norms, RoPE, residuals, elementwise work, and KV copies;
- HP3: attention;
- HP0: mostly idle during decoder layers;
- HP0+HP1: parallel only in the LM head.

Treat all useful HP/HPC ports as an aggregate resource, not permanent engine assignments. Give the active bottleneck as many ports as it can consume. Widen the complete path proportionally:

```text
AXI readers -> decode -> FIFO/tile -> activation/cache reads
            -> parallel compute -> accumulation -> buffered writes
```

The narrowest stage sets throughput. Match AXI, unpacking, FIFOs, BRAM banking, arithmetic lanes, reductions, packing, and writes. Use long bursts, multiple outstanding requests, elastic FIFOs, and ping-pong buffers to hide DDR latency and jitter.

Explore both independent row-partitioned engines and one striped multiport engine. Dynamic port ownership is encouraged: if embeddings, weights, KV cache, or LM head operate at different times, let each temporarily use most or all available bandwidth.

Approximate baseline resources:

| Resource | Used | K26 |
| --- | ---: | ---: |
| LUTs | 91,665 | 117,120 |
| Registers | 55,117 | 234,240 |
| BRAM | 54.5 | 144 |
| DSPs | 37 | 1,248 |

LUTs/routing are tight; BRAM, registers, and DSPs have headroom. Trade those resources for LUT savings, bandwidth, pipelines, and timing where useful.

## Five trits per byte

Store ternary projection weights as five radix-3 trits per byte:

```text
-1 -> 0, 0 -> 1, +1 -> 2
byte = d0 + 3*d1 + 9*d2 + 27*d3 + 81*d4
```

Values 0–242 are valid. One 128-bit beat carries 80 weights instead of 64: 80/160/320 weights per cycle from 1/2/4 ports at 100 MHz.

Build enough parallel decode throughput to sustain every active port. Try replicated lookup tables, pipelined arithmetic decode, or decode into wide FIFOs/BRAM tiles. Align and pad partitions for efficient independent bursts. Verify decoded weights against the source checkpoint. Keep the old packing only as the protected baseline.

BF16 embeddings, LM-head weights, and KV data remain separate bandwidth problems.

## Parallel and pipelined compute

Make weight streaming effectively non-blocking: decouple activation preparation, DDR reads, decoding, compute, scaling, and writes. Prefetch the next tile while computing the current tile.

Try aggressive parallelism across:

- projection output rows;
- Q, K, and V;
- gate and up;
- query heads and KV groups;
- QK rows and weighted-V dimensions;
- vocabulary partitions;
- multiple prompt tokens during prefill.

Broadcast resident activations to multiple weight lanes. Reuse normalized activations across Q/K/V. Use DSPs where they improve fit or timing. Pipeline long paths deeply enough to sustain the memory issue rate. Parameterize lane counts so synthesis can search the best balance.

## Stage-specific opportunities

### Projections

Start with two-port row-partitioned matvec, then go wider if it fits. At 100 MHz with five-trit packing, roughly 80 compute terms/cycle are needed per saturated port. Test faster memory clocks feeding asynchronous FIFOs.

### Attention

Long-context attention is compute-bound. The model has four Q heads per KV head: read K/V once and process two or four Q heads together. Widen QK and weighted-V together, increase weighted-V beyond four dimensions/cycle, and overlap independent heads or groups.

### LM head

Try three- or four-way vocabulary partitioning with enough BF16 dot-product throughput to consume all streams. Explore smaller exact BF16 datapaths, deeper pipelines, shared finish logic, and DSP implementations.

### Prefill

Replace token-major weight rereads with layer-major or tiled prefill. Reuse each weight stream across two or four parallel token lanes. Optimize TTFT separately from decode.

## Additional experiments

- faster AXI domains and clean CDC;
- DDR-controller timing, refresh, arbitration, and QoS tuning where the platform permits - can be modified through the ultrascale mpsoc IP in vivado;
- spatially arranging model tensors across DDR addresses, rows, and banks to improve row-buffer locality, reduce conflicts, and expose parallel bandwidth;
- port-aware tensor placement and interleaving;
- fewer small KV-copy commands;
- caching repeated scales, activations, Q vectors, or KV tiles;
- overlapping independent stages and next-stage prefetch;
- removing command, row, and controller bubbles;
- reducing unnecessary DDR traffic;
- alternative LM-head representation only as a separately validated model experiment.

Try combinations, not only isolated changes. A microbenchmark win matters only if it improves the complete chatbot.

## Measurement

Measure cycles per stage, compute-active/starved/blocked time, AXI beats and stalls per port, FIFO occupancy, useful bytes and weights/cycle, and aggregate DDR bandwidth.

Benchmark identical workloads at contexts 8, 32, 128, 512, and 1024. Track decode tok/s, TTFT, prefill tok/s, energy/token, timing, and resources. Recalculate the DDR-only limit whenever packing, traffic, batching, or reuse changes.

## Larger FPGA

Record promising designs that exceed KV260 limits: four or more matvec lanes, wider LM head, four-head grouped attention, concurrent KV groups, wider weighted-V, larger BRAM/URAM tiles, multi-token prefill, HBM, and multiple decode sequences.

## Done when

- the baseline remains intact and the best combination is on one final branch;
- five-trit packing is verified;
- the KV260 design fits, closes timing, and passes end-to-end board validation;
- measured tok/s is pushed as close as practical to the recalculated DDR-only maximum;
- TTFT is pushed as close as practical to the corresponding DDR-only minimum;
- the remaining gap is measured and explained;
- no further worthwhile KV260 experiment is evident;
- larger-device opportunities are recorded.

The desired result is a balanced accelerator: maximum useful DDR width, proportional compute width, and enough parallelism and pipelining that neither memory nor calculation unnecessarily waits on the other.
