# Combined RoPE rounding and generation append candidate

RTL `18f17e3`, branch `performance-rc6-round-append`, based on `20b7f11`.
Only hardware changes from the preceding candidate: exact RoPE classification
registers and a registered external token append write to generation RAM.

Combined-tree checks passed with source hashes verified:
- Vector quick: 33 commands, 57,984 elements, full vector widths retained.
- Generation quick: 23 commands with a 32-token context, including pending-write
  reset cancellation, consecutive appends, immediate start and generated pushes.

Independent component evidence is retained in the RoPE and generation append
receipts. No new full implementation or board test has run. The previous
weight-buffer full build remains frozen and is completing final optimization.
These checks do not establish timing closure or DDR throughput.
