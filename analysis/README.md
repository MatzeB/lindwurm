# Block frequencies

## Branch probabilities

`compute_branch_probabilities(loop_info, successors)` takes the existing loop
tree from its caller and snapshots the reachable graph. Each ordinary edge
gets weight 1; an edge leaving the source's innermost loop gets weight 0.1.
Weights are normalized separately at each source. A continuation/exit pair
therefore gets probabilities 10/11 and 1/11. A single successor has probability
1, terminals have no distribution, and ordinary branches split equally.

The exit test considers loop ancestry, including entry into nested loops and
edges between sibling loops. Leaving several loops incurs the penalty once.
If every edge exits the source loop, their probabilities are equal. Distinct
successor slots are preserved, including parallel edges to the same node.
The exit weight is configurable and must remain positive, so the probability
graph has the same reachability and SCCs as the supplied loop tree.

## Frequency calculation

`compute_block_frequencies(loop_info, probabilities)` calculates expected block
visits per function entry. Entry frequency is 1, while a loop header can have a
frequency much greater than 1. For a finite result, each block satisfies:

```text
frequency[v] = (1 if v is entry else 0)
             + sum(frequency[u] * probability[u -> v])
```

An edge's frequency is its source frequency times its probability. Summing
edge frequencies accounts for parallel successor slots individually.

For single-entry loops, the analysis works through the loop tree inside out:

1. Replace child loops with summaries. A summary records local execution counts
   and eventual exit probabilities, which are different quantities.
2. Inject mass 1 at the header. Suppress edges returning to that header and
   propagate mass through the remaining acyclic layer.
3. Sum the mass reaching exits. The expected number of header visits is the
   reciprocal of that sum, equivalently `1 / (1 - backedge_mass)`. Summing exits
   directly avoids cancellation when almost all mass returns to the header.
4. Scale local visits and exit masses. An inner loop may execute many times
   but still transfer control through an exit only once per entry.

The root's collapsed graph is acyclic. Propagate entry flow through it, then
expand each loop summary outside in. A child's local counts are multiplied by
the number of entries into that child, so nested loops naturally multiply
frequencies. A Euclid-shaped loop has estimated condition frequency 11, body
frequency 10, and return frequency 1.

The existing loop tree represents cyclic SCCs, including irreducible regions.
Its selected header need not dominate its members. The analysis checks actual
entry edges; when a top-level SCC or one of its descendants has non-header
entries, that entire top-level SCC uses a local solve of `(I - P.T) f = input`.
Dense Gaussian elimination with partial pivoting preserves the actual incoming
distribution among entry nodes. It is restricted to these irreducible regions;
the ordinary path uses DAG propagation. Loop-scope construction/inspection costs
up to `O(depth * (V + E))`; a fallback on `n` nodes uses `O(n^3)` time and `O(n^2)`
space. Very large irreducible regions may warrant a sparse solver later.

Closed reachable SCCs have infinite expected visits under the branch model.
They send no flow onward and do not invent an exit. Frequency queries retain
infinity, while `bounded_weight()` gives heuristic consumers finite weights.
The default bound is 1,000,000, and callers can supply another finite positive
maximum. Large finite frequencies are capped as well. Bounded weights permit
finite heuristic scores for nonterminating functions, at the expense of exact
frequency ratios after saturation. Uncapped frequency results continue to
represent the original model.

Floating-point rounding is expected; tests check conservation with tolerance.
Extremely small probabilities can underflow and ill-conditioned irreducible
systems can lose precision. The implementation raises on a numerically vanished
escape probability or a singular transient system rather than assuming an exit.
