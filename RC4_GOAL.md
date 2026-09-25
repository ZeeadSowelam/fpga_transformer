# RC4: 250 MHz transformer

Branch `rc4` starts at verified RC3 `e879c4d`. Target: the complete transformer
RTL at 250 MHz (4 ns), with correct chatbot output and matching clock metadata.
RC3 remains the deployed rollback until RC4 passes routed setup/hold and board checks.

- Measure critical path families; simplify wide muxes, shifts and arithmetic.
- Pipeline long paths, preserve numerical order, and overlap independent work.
- Use bounded parallel implementation tasks; avoid resource-heavy width increases.
- Run short arithmetic checks, then route and debug on FPGA.
- **Board prompts: at most 32 input tokens. No long-context tests this round.**
- Compare matched short-context output tokens, tok/s and TTFT against RC3.
- Finish with matching Vivado project, launch script and evidence in documentation.

250 MHz in configuration is a target, not evidence of timing closure. Do not
weaken timing constraints or claim success from isolated module timing.
