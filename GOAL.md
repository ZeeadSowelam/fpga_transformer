# Goal

Build a complete, clean, high-performance hardware implementation of:

`microsoft/bitnet-b1.58-2B-4T`

The end product is a **fully working chatbot running on the physical KV260**.
The complete transformer inference engine must run in FPGA programmable logic:
embeddings, all 30 transformer layers, attention, FFN, RMSNorm, RoPE, softmax,
KV-cache management, the LM head, and token selection. The PS may provide the
tokenizer, chat interface, text transport, and detokenization, but it must not
perform transformer inference or act as a substitute accelerator.

on the **AMD Kria KV260**, including the PL transformer accelerator, DDR model/KV-cache layout, PS software, deployment flow, and benchmarking.

The final system should operate end-to-end:

```text
prompt
  ↓
PS tokenization
  ↓
tokens sent to PL
  ↓
prefill
  ↓
KV cache
  ↓
autoregressive decode
  ↓
generated token IDs returned to PS
  ↓
detokenization / chatbot output
```

The finished project should run on the physical KV260 and provide measurable prefill and decode performance.

---

# Engineering Freedom

Earlier prototype trees (`fpga_transformer.xpr` / `.srcs`, `transformer_decode_WIP`) were removed. The live design lives under `rtl/`, `ps/`, `tools/`, and `scripts/build_control.tcl`.

Do not preserve code merely because it exists.

You may:

* refactor it
* replace modules
* redesign interfaces
* change the DDR layout
* change the block design
* discard poor prototypes
* create a cleaner architecture from scratch where appropriate

Take the architecture described in this document as guidance, not an immutable specification.

The priorities are:

1. Correctness
2. Clean architecture
3. Hardware-conscious RTL
4. Verifiability
5. Fit/timing feasibility on KV260
6. Performance
7. Reuse of existing code

The goal is a clean FPGA implementation that actually works, not maximum compatibility with early experiments.

---

# Target Platform

Target:

* AMD Kria KV260 / K26 SOM
* Vivado
* 4 GB shared DDR
* Linux running on the PS
* FPGA transformer running in PL

Approximately the upper 2 GB of DDR may be reserved exclusively for the accelerator.

That region may contain:

* model tensors
* tensor scales/metadata
* embedding / LM-head data
* KV cache
* scratch buffers
* accelerator state

Configure Linux so accelerator-owned physical memory is excluded from normal OS allocation.

PL may then access known physical addresses without virtual-memory or page-table handling.

---

# Physical Board Access

The KV260 is connected to the development machine and is available over SSH at:

`ubuntu@kria.local`

A local SSH-related skill/tooling exists in the repository environment under `~/fpga_transformer`. Inspect and use it where helpful.

The board is a development target and may be modified as necessary.

You are allowed to:

* SSH into the board
* copy files to/from it
* install or configure required software
* edit system configuration
* edit device-tree / reserved-memory configuration
* configure boot-time behavior
* load/reload FPGA hardware
* restart services
* reboot the board
* inspect kernel logs and hardware state
* run PS software
* run benchmarks
* iteratively diagnose hardware/software integration

Do not store passwords or other credentials in Git.

---

# Hardware-in-the-Loop Development

Do not treat hardware deployment as a final step.

Use the physical KV260 throughout development.

A normal iteration may be:

```text
modify RTL/software
      ↓
run focused simulation
      ↓
build Vivado design
      ↓
generate FPGA deployment artifacts
      ↓
transfer to KV260
      ↓
program/reconfigure PL
      ↓
run PS software
      ↓
inspect hardware behavior
      ↓
measure / debug
      ↓
repeat
```

Once a component is mature enough for hardware testing, prefer fast hardware/software iteration over unnecessarily long system-level simulation.

Simulation is still important for:

* arithmetic primitives
* control logic
* protocol correctness
* corner cases
* deterministic numerical comparison
* bugs that are difficult to observe in hardware

Use the fastest validation method appropriate to the problem.

---

# FPGA Deployment

Research the correct supported FPGA-programming flow for the KV260 and the Linux image currently running on the board.

Determine the best mechanism for this project, which may involve artifacts such as:

* `.bit`
* `.bin`
* device-tree overlays
* FPGA Manager
* Kria/Xilinx management utilities
* other Vivado-generated deployment files

Do not assume the current flow.

Inspect the actual board/software environment and AMD documentation, then establish a reliable deployment procedure.

Automate it.

The repository should eventually provide a simple repeatable path such as:

```text
build FPGA
deploy FPGA
activate FPGA
run software
run benchmark
```

---

# Automation

Create repository-local scripts or skills for repetitive operations.

Useful automation includes:

* Vivado batch builds
* simulation
* synthesis/implementation reports
* bitstream/deployment-artifact generation
* SystemVerilog-to-Verilog wrapper generation for Block Design integration
* copying artifacts to the KV260
* programming/reconfiguring PL
* restarting accelerator software
* rebooting/waiting for the board
* collecting logs
* loading model data into reserved DDR
* running correctness tests
* running benchmarks
* collecting timing/resource/performance results

Prefer a reproducible command-line workflow over repeated manual GUI operations.

---

# Repository Discipline

All project source and reproducible project assets should live in this Git repository.

This includes, as appropriate:

* RTL
* XDC
* Tcl
* Vivado block-design source
* simulation code
* PS software
* model conversion/packing software
* deployment scripts
* board-management scripts
* device-tree/reserved-memory configuration
* benchmark tools
* documentation
* generated model binaries required by the deployed system

Use Git LFS or another repository-appropriate tracked mechanism for very large binary artifacts if necessary.

The repository should remain sufficient to reproduce the deployed system.

Do not modify unrelated files outside the project unless required to configure the KV260 itself.

---

# Vivado Hygiene

Do not manually edit Vivado-generated infrastructure files that Vivado owns and regenerates.

Prefer modifying:

* RTL source
* constraints
* repository-owned Tcl
* block-design configuration
* simulation source
* scripts

Using Vivado from the command line is encouraged.

It is acceptable to generate, inspect, copy, or automate Vivado outputs.

Do not patch generated netlists or transient build files as though they were source.

The design should be reproducible from repository-owned inputs.

## SystemVerilog Block Design Wrappers

The repository contains an existing script that creates `.v` wrapper modules around `.sv` RTL modules so they can be integrated cleanly into the current Vivado Block Design flow.

Inspect this script and use it where appropriate.

The intended workflow is:

```text
SystemVerilog implementation (.sv)
        ↓
existing wrapper-generation script
        ↓
thin Verilog wrapper (.v)
        ↓
Vivado Block Design
```

Prefer keeping the real implementation in clean SystemVerilog and generating or maintaining only the minimum Verilog wrapper necessary for Block Design integration.

Do not duplicate substantial RTL logic between `.sv` and `.v` files.

Do not manually rewrite a SystemVerilog module in Verilog merely to add it to the Block Design if the existing wrapper mechanism can handle it.

If the current wrapper script is insufficient, improve or generalize the script rather than creating fragile one-off wrappers throughout the repository.

Generated wrappers should remain deterministic and reproducible from their SystemVerilog source.

---

# Git Workflow

Treat this as a real development repository. Also keep technical documentations of changes and design.

Before modifying work:

* inspect `git status`
* inspect the current branch
* understand existing uncommitted changes
* do not overwrite unrelated work

Commit at meaningful working milestones.

Examples:

```text
model: update architecture for BitNet 2B-4T
axi: validate high-bandwidth DDR read path
token: add verified context manager
attn: implement and test RoPE
kv: add cache addressing and storage
verify: match one transformer layer to reference
deploy: automate KV260 PL programming
sw: add PS accelerator driver
perf: add decode benchmark
```

Create branches for substantial or risky experiments when useful.

Before committing:

* run relevant tests
* inspect the diff
* avoid committing temporary Vivado build products/logs
* avoid unrelated changes

Maintain known-good checkpoints.

---

# Target Model

The target model is:

`microsoft/bitnet-b1.58-2B-4T`

Do not assume dimensions or behavior from the old:

`1bitLLM/bitnet_b1_58-large`

Inspect the actual:

* model configuration
* checkpoint tensors
* tensor shapes
* reference implementation
* quantization/scaling behavior

and derive the hardware implementation from those sources.

`types_pkg.sv` currently contains constants from earlier work and must be audited and redesigned for the new model.

The actual Microsoft model is the source of truth.

---

# Transformer Functionality

Implement everything required for real inference, including as applicable:

* embedding lookup
* RMSNorm
* Q/K/V projections
* RoPE
* KV-cache storage
* attention score computation
* causal attention
* scaling
* softmax
* weighted V accumulation
* output projection
* residual paths
* FFN gate/up/down projections
* activation/gating
* final normalization
* LM head
* token selection
* prefill scheduling
* decode scheduling

Verify the exact target-model operations rather than relying solely on this list.

---

# BitNet Datapath

Exploit BitNet's low-bit arithmetic.

Determine the actual target model's:

* weight representation
* activation representation
* scale format/granularity
* accumulation requirements
* embedding format
* LM-head format
* KV-cache precision

Optimize representations for FPGA execution while preserving numerical correctness.

Existing ternary packing logic may be reused only if it remains appropriate.

Avoid unnecessary dequantization and unnecessary DDR traffic.

---

# DDR and AXI

All large model/KV accesses occur through the PS DDR interfaces available to PL.

Available paths include:

* 4 AXI HP ports
* 2 AXI HPC ports

Coherency is not required for accelerator-owned model/KV memory.

Use the available memory interfaces intelligently.

Optimize for actual sustained throughput through techniques such as:

* efficient AXI bursts
* multiple outstanding transactions
* parallel memory streams
* suitable tensor layout
* bank-level parallelism
* prefetching
* double buffering
* overlapping computation and memory
* avoiding unnecessary copies

Do not preserve the existing memory-fetch architecture if a cleaner/faster design is possible.

Measure real DDR throughput on hardware.

---

# Token / Context Handling

The PS supplies input token IDs to PL.

PL must maintain the sequence containing both input and generated tokens:

```text
[prompt][response][prompt][response]...
```

Track clean semantic state for:

* token append position
* transformer processing position
* current prompt boundary
* generated tokens awaiting PS consumption
* valid KV-cache length

For the first implementation, stop cleanly at maximum context.

A circular/sliding context is a stretch goal and requires corresponding KV-cache eviction/indexing semantics. Do not merely overwrite token BRAM while continuing to use stale KV entries.

---

# Prefill and Decode

Prefill and decode should reuse expensive datapath hardware where that is the best resource/performance tradeoff.

Prefill:

1. accept new input tokens
2. obtain embeddings
3. run transformer computation
4. populate KV cache
5. continue until the newly supplied prompt is represented in KV

Decode:

1. process the current token
2. append new K/V
3. attend over existing context
4. run remaining transformer operations
5. compute vocabulary logits
6. select next token
7. append it to context
8. return it to the PS
9. repeat

A deterministic argmax implementation is acceptable initially.

---

# PS Software

Develop the software required to operate the accelerator on the KV260.

This may include:

* accelerator initialization
* physical/MMIO mapping
* model loading
* prompt submission
* status polling
* interrupt handling
* output-token retrieval
* tokenization/detokenization
* command-line chatbot interface
* benchmark mode
* debug utilities

Prefer interrupts for normal completion/output notification once stable, while polling may be useful during early bring-up.

Keep the PS software in this repository.

---

# Model Packing

Create a host-side model preparation tool.

It should:

1. load the Microsoft checkpoint
2. extract required tensors
3. transform tensors into hardware layout
4. pack/quantize them as required
5. include scales and metadata
6. produce an accelerator DDR image
7. emit a manifest describing addresses, dimensions, formats, sizes, and optionally checksums

The model packer and RTL memory map must agree automatically or be validated against a common source of truth.

Avoid independently maintained magic addresses.

---

# Iterative Verification

Development must be iterative.

Do not build large amounts of untested RTL.

For each meaningful component:

```text
implement
  ↓
test
  ↓
fix
  ↓
retest
  ↓
integrate
  ↓
test again
```

Actually run simulations and hardware tests.

Use:

* SystemVerilog unit tests
* assertions
* behavioral DDR models
* AXI VIP where useful
* Python/reference-model vectors
* hardware debug
* hardware/software integration tests

Compare transformer intermediates to a software reference where possible:

* embedding
* normalization
* Q/K/V
* RoPE
* attention scores
* softmax
* attention result
* FFN intermediates
* layer output
* logits

Do not judge correctness solely from whether generated text looks reasonable.

---

# Synthesis and Implementation

Periodically run synthesis and implementation.

Track:

* LUTs
* FFs
* BRAM
* URAM
* DSPs
* clock frequency
* WNS/TNS
* routing congestion
* memory-interface timing

Use these results as architectural feedback.

A design that passes behavioral simulation but cannot fit or close timing on KV260 is not complete.

---

# Performance

Optimize for the highest correct practical performance on KV260.

Measure separately:

* prefill tokens/s
* decode tokens/s
* time to first token
* decode tok/s versus context length
* DDR read/write bandwidth
* AXI utilization
* compute utilization
* memory stalls
* compute stalls
* power where practical

Optimize based on measured bottlenecks.

Do not assume the transformer is compute-bound or memory-bound without measurement.

---

# Development Strategy

A reasonable sequence is:

1. Inspect repository/Git state.
2. Inspect current Vivado project and block design.
3. Inspect existing RTL under `rtl/` and the handoff in `progress.md`.
4. Inspect the target Microsoft model and reference software.
5. Decide what existing architecture should survive.
6. Establish clean model constants and memory layout.
7. Establish reliable KV260 FPGA deployment automation.
8. Verify PS↔PL control.
9. Measure/verify DDR access.
10. Implement and verify transformer primitives.
11. Validate one complete layer.
12. Integrate full model sequencing.
13. Implement prefill.
14. Implement decode.
15. Implement LM head/token selection.
16. Build model packer.
17. Build PS software.
18. Run end-to-end hardware inference.
19. Compare against reference inference.
20. Optimize based on hardware measurements.
21. Produce chatbot and benchmark applications.

Change this order whenever another path is more efficient.

---

# Definition of Done

The project is complete when a fresh repository checkout can reproducibly build and deploy a working system where:

```text
host/Vivado
    ↓
build FPGA artifacts
    ↓
deploy to KV260
    ↓
activate programmable logic
    ↓
load model
    ↓
run PS application
    ↓
submit text prompt
    ↓
PL performs BitNet inference
    ↓
generated tokens returned to PS
    ↓
text response displayed
```

The final solution must:

* run the target Microsoft BitNet model
* perform actual transformer inference in PL
* support prefill
* support autoregressive decode
* maintain a correct KV cache
* load model state from reserved DDR
* communicate with PS software
* return generated tokens
* provide status/interrupt signaling
* pass meaningful numerical verification
* synthesize
* fit on KV260
* close timing at an explicitly documented clock
* run on the physical KV260
* provide a usable chatbot/demo
* provide reproducible performance benchmarks
* automate build/deployment as much as practical
* keep all project source and required reproducible assets in Git
* leave the repository clean, understandable, and maintainable

The ultimate objective is **a correct, clean, reproducible, high-performance end-to-end BitNet transformer implementation running on the actual KV260**, not preservation of the current prototype architecture.
