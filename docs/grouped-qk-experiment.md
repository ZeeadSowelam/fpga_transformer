# Shared K-cache stream for grouped queries

`attention_group_qk` processes two or four Q heads against one K stream.
It instantiates the existing exact QK arithmetic once per query. Queries arrive
in head-major order; K beats broadcast atomically when every child is ready.
Scores emerge in token-major order with an explicit query-head tag and a
per-head last-token flag. This preserves the accepted FP32 operation order,
causal masking and BF16 rounding for every individual query.

Atomic broadcast prevents fast children from consuming a beat twice while
another child stalls. Round-robin score selection retains stable output under
backpressure. A single latched descriptor owns all children, error flags are
aggregated, and completion requires every child to drain. Query framing is
checked at the group boundary; each child receives its own 16-beat query frame.

RTL validation passes 36 commands with two queries and 26 with four queries.
Cases cover source checkpoint Q/K heads, 1..4096 tokens, odd tails, the
511/512/513 boundary, causal masking, malformed stream markers, nonfinite
queries/keys, invalid commands, reset, randomized input/output stalls, and
competing command/ACK attempts. Every emitted score is compared with the
independent accepted Python QK contract. The K transfer count is exactly
16*tokens for both widths, versus HEADS*16*tokens for sequential single-head
invocations. This is stream reuse evidence, not measured DDR traffic.

At 4096 tokens, the randomized simulations use about 638k cycles for 8192
scores at two queries and 648k cycles for 16384 scores at four queries. No
matched sequential speedup is claimed; the single-head score framing and
stall patterns differ. Receipts are in results/grouped-qk-2026-09-20/.

This is an isolated stage experiment, not integrated attention. Next measure
area/timing, provide score storage for each query, normalize softmax separately
per query, and process shared V data against the resulting probabilities.
Then connect grouped descriptors to layer/multihead control and validate whole
attention, layers, and physical chatbot performance. The grouped K-only stage
does not meet the full grouped attention goal by itself.
