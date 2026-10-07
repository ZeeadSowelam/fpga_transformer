# Registered LM-head winner selection

The controller now captures winners for heads 0/1 and 2/3 in parallel after
all launched children finish. On the next clock it compares those registered
pair winners and writes the selected token/logit. Each comparison prefers the
earlier partition on equal numeric BF16 values; the existing `greater`
function treats positive and negative zero as equal. Disabled heads and the
padding for PORTS=2/3 cannot win. The extra finish phase adds one busy cycle;
the child launch, counters, errors, acknowledgements, and reset behavior stay
on their existing paths.

`python -m tools.sim_lm_head_partition_select` passed 96 two-port, 50
three-port, and 51 four-port mocked-child controller commands. The bounded
tests cover tiny and uneven partitions, tie and signed-zero selection across
both comparison levels, staggered child completions, per-child and combined
errors, completed rows and beat counters, invalid descriptors, ack, and reset.
The 128,256-row descriptor case uses mocked children and does not simulate
128,256 row calculations. The [machine receipt](results.json) records source
and simulation-log hashes.

Base commit: `d949ac7`. Baseline controller SHA-256:
`6c561763ff406ab041788416a28f79d4d288ee4a9a663e4409a284ad8facf8b9`.
Candidate controller SHA-256:
`8f772b924c0bebace8940ba20ac4d37de170d83a6a36778fb06b1eeb3c1b5edb`.

The longest serial winner loop is removed from the selected-token path by the
pair registers. This is a structural timing repair; routed timing and area
have not been measured. No synthesis, board run, or long arithmetic simulation
was performed in this worktree.
