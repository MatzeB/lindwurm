# x86 cmov conversion

`x86/cmov_conversion.py` turns groups of CMOVs into branches where a branch
shortens the critical path of an innermost loop. It ports LLVM's
[`X86CmovConversion`](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Target/X86/X86CmovConversion.cpp)
to our SSA machine IR, with block arguments for phis and explicit state.

## Why branches

A CMOV waits for its condition and for both of its inputs. A predicted
branch waits for neither: the processor follows the predicted side and only
checks the condition when it is known. Where the condition comes at the end
of a long chain, typically a comparison of loaded values, and the selected
values are ready early, the branch lets the next iteration start before the
comparison completes. When the prediction is wrong, the misprediction
penalty (14 cycles on Skylake and Alder Lake P) is lost, so the gain has to
be large enough to pay for some mispredictions.

The heap sifts of Adobe-C++/functionobjects are the example: each step loads
two children, compares them and continues with the larger one's index.
`cmova` keeps the index waiting for both loads and the comparison; with a
branch, only the loads of the next level do.

## Where it runs

The pass works on selected x86 MIR after `x86_place_operations` and before
scheduling:

- **After selection**, not inside it. The decision compares the critical
  path of the whole loop with and without the branches, in the latencies of
  the instructions selection chose: a folded load, a LEA instead of a
  multiplication. Selection picks values one at a time on demand, so when it
  reaches a select the rest of the loop is not selected yet, and it does not
  create blocks. Selects that selection synthesizes itself (`smax`, `umin`,
  `abs`) become CMOVs too and are covered the same way. The generic-MIR
  select diamonds of `doc/x86_isel.md` remain a separate, earlier decision
  about moving expensive arms off the common path.
- **After placement**, because a group is the CMOVs that read one EFLAGS
  value. Selection computes a condition for each select that uses it, and
  only placement's CSE gives the CMOVs of one comparison the same flags.
  Placement has also split the critical edges; the pass keeps them split by
  putting an empty block on either side of its branch, which block layout
  later forwards.
- **Before scheduling**: a block's operations are still ordered by their
  operands alone, so the pass can split a block by dependence instead of
  position.

## Candidates

The pass considers the innermost loops of `graph/loops.py`. In each of their
blocks, a group is all CMOVs (`CMOV32rr`, `CMOV64rr`) reading one EFLAGS
value. A group qualifies when:

- every CMOV has the same condition or its negation, so one branch decides
  them all;
- nothing else reads those flags, which would otherwise have to live across
  the new branch (LLVM tracks such flags as live-ins instead);
- a CMOV input may be another member's result directly, but cannot depend
  on a member through an intervening operation outside the group. Such an
  operation moves behind the branch and needs the merged result; its value
  is therefore unavailable on the incoming edges of that same merge.
  Interleaved selects on different conditions can create this dependency.
  Those groups retain their CMOVs;
- no 32-bit CMOV is read as a 64-bit value unless both its inputs are 32-bit
  results: CMOV32rr zero-extends whichever value it picks, and a branch
  passes on the register as it is. LLVM refuses groups whose results feed a
  `SUBREG_TO_REG`. 16-bit CMOVs keep the upper bits of their tied input and
  stay.

## Profitability

The critical path estimate follows LLVM step by step. Each operation's depth
is its latency plus the deepest of its inputs; inputs from outside the loop
and state count zero, since memory order is not a latency, except where a
load reads what the previous iteration stored ("Carried through memory"). Depths are
computed twice: once as the code is, once with the candidate groups
converted, where a CMOV's input depth is `max(ceil((3t + f) / 4), ceil((3f +
t) / 4))` of its true and false input depths, one side predicted 75% of the
time. The flags no longer count.

The blocks of the loop are visited in an order where all edges inside the
loop go forward except those to the header (an irreducible loop is left
alone). The loop is evaluated over two iterations: in the second, the header
arguments arriving over a back edge take the first iteration's depths. LLVM
gets the same effect by keeping its map of last definitions between two
passes over the blocks.

With `D[i]` the loop depth and `O[i]` the optimized depth after iteration
`i`, and the gain `G[i] = D[i] - O[i]`, the loop is worth converting when
`G[1]` reaches 4 cycles, `G[1] > G[0]`, `2 (G[1] - G[0]) >= D[1] - D[0]`
and `8 G[1] >= D[1]`: the critical path carries over to the next
iteration, and the gain grows at least half as fast as the depth.

LLVM also converts where the gain stays the same, `G[1] == G[0]`, if
`8 G[0] >= D[0]`: the critical path does not carry over, and the first
iteration gains an eighth. We leave such loops alone. Their iterations do
not wait for each other, so the processor runs the next one while the
current one's comparison is pending, CMOV or not; a shorter path inside
one iteration shows up as a gain in the estimate but not in the run, while
each misprediction still costs its penalty. Where the critical path
carries, as a heap sift's index does from one level to the next, the
branch lets the next iteration start early, which is the gain the
conversion is for. The case that showed it is a loop of many paths whose
estimated gain lay on paths that rarely run, with its frequent groups
converting on gains of a few cycles (PAQ8's `ContextMap::mix1`; measured
in doc/benchmark_log.md). Spill code that the extra blocks cause was
measured there as well and cost nothing noticeable, so the model has no
term for register pressure.

A load whose address depends on a candidate CMOV of the loop, of this
iteration or through the loop's arguments of the one before, counts 9 cycles
more in the depth as it is: an L2 hit instead of an L1 one. The bisection of
a search does this, each probe loading from the bounds the last comparison
picked. With the CMOV, the next load cannot start before the previous load
and comparison are done, so every cache miss lies on the critical path one
after the other; with a branch, the processor issues the next probes on the
prediction and their misses overlap. The optimized depth keeps the L1
latency, and so does the test of each group against its mispredictions: the
chase says whether the loop's critical path carries the gain, not that a
comparison going either way at random should become a branch. LLVM converts
folly's gallop bisection on its estimate alone, since its CMOV and address
arithmetic latencies differ from ours by a cycle, and ours fell one cycle
short of the loop test. The term makes the decision rest on the chain itself
rather than on that cycle.

In a profitable loop, a group converts when each of its CMOVs gains at least
a quarter of a misprediction: the depth of its condition must exceed the
optimized depth of its inputs by `penalty / 4`.

With a profile, a group whose CMOVs carry their select's own weights (see
"The rewrite") replaces both guesses. The branch goes the likely way a
share `q` of the time, so a CMOV's optimized input depth is its sides'
depths weighed by `q` and `1 - q`, and the mispredictions the gain has to
pay for are `1 - q` of the penalty: what a predictor that only learned the
bias would miss. A 90/10 group needs a tenth of a penalty, a 50/50 one half
of it. Weights say how often a branch goes each way, not how predictable
its pattern is; a 50/50 branch that alternates is predicted well. The
bias bounds what a branch on random data costs, the case cmovs are for,
and the requirement errs towards keeping the CMOV. LLVM's pass uses no
probabilities; CodeGenPrepare's rule that a select above 99% becomes a
branch (doc/isel.md) runs earlier, before any of this. Like LLVM, a CMOV whose
result is only used as the address of a load keeps its group branchless: a
tree search's next node is what a branch mispredicts.

A CMOV made of an `!unpredictable` select (`__builtin_unpredictable` in C)
keeps its group branchless whatever the estimate says, as LLVM skips such
CMOVs: x86 selection copies the flag into the CMOV's select hints, printed
`unpredictable=true`. A branch-free binary search over random keys is what
it is written for; as a branch, it mispredicts every other probe.

Latencies come from `x86/latency.py`, a short table in the spirit of
LLVM's Skylake and Alder Lake P scheduling models: 5 cycles for a load, 3
for an integer multiplication, 4 for floating-point arithmetic, more for
division and square roots, 1 for the rest. The mnemonic-family rules are
expanded into opcode-keyed data by `x86/llvmtables/instruction_groups.py`;
runtime queries use opcode identity. The hand-defined guarded DIV pseudo
keeps the native DIV estimate.

### Carried through memory

A loop can carry its critical path through memory: a dynamic program
stores each cell of a row where the next iteration loads it as the cell
before, and the next cell waits for that load. State orders the store
before the load but adds no latency, so without more the estimate sees
iterations that do not wait for each other, and the loop test above
rejects it. `x86/cmov_memory_carry.py` finds such pairs, and the depths
treat them like a header argument: the load waits for the store of the
previous iteration as well as for its address, the store's depth standing
for the forwarded value.

A pair is recognized on the selected addresses alone, as an affine
equality one iteration apart. Both have the same base, index, scale and
symbol or stack object, and access the same number of bytes. Base and
index are each defined outside the loop or a 64-bit header argument that
every back edge steps by one constant, so the address moves by a constant
per iteration, and the store's offset is the load's plus that step. A step
of a 32-bit value, which may wrap before the address extends it, does not
count; neither does an address that does not move, which one iteration
writes and reads.

The rest of the loop must not get in between, as far as the addresses
show: the store runs on every iteration (its block is on every path from
the header to a latch), it is the last store to its bytes in its
iteration, ordered after the others by state, and no other store of the
same base and index overlaps the load's bytes. A call, inline assembly, an
atomic or a store without a plain address anywhere in the loop removes all
of its pairs. Stores through other bases are assumed to write elsewhere;
loads reading a store from two or more iterations back are not paired.
Either error only misleads the estimate, never the code.

The Viterbi rows of hmmer are the case: the clamp of each cell to minus
infinity waits for the cell before through memory, and as a branch it lets
the next cell start on the prediction. Without the pairs those clamps
stayed CMOVs once the flat-loop clause was gone.

## The rewrite

For a group in block `B` with condition `c`:

1. The operations of `B` that read a CMOV result, directly or not, move to a
   new block `B.cmov.end`, with `B`'s terminator, its outgoing edges and any
   jump table. Pure operations that only the moved part reads follow them,
   such as the comparison of the loop's exit branch, whose flags would
   otherwise overlap the new branch's.
2. State that crosses the split is joined in `B`, as for select diamonds
   (`isel/lower_selects.py`): effects left in `B` happen before the branch,
   and the moved ones continue from all of them. Reads of the arbitrary
   state stay such: they are ordered after nothing.
3. `B` ends in `JCC c` to an empty `B.cmov.true` and falls through to an
   empty `B.cmov.false`; both jump to `B.cmov.end`. Each CMOV result becomes
   an argument of `B.cmov.end`: the true side passes what a CMOV on `c`
   moves in, the false side what it keeps, swapped for a CMOV on the negated
   condition. A CMOV reading another one of its group takes that one's input
   on the same side, as LLVM's rewrite table does for phis.

4. Pure operations of `B` that only one side passes on move into that
   side's block, as LLVM's MachineSink moves them after the conversion: a
   binary search's next pointer and count (`lea 4(p,i,4)`, `not`, `add`),
   needed only when the probe is less, are computed behind the branch,
   and the probe path is `shr; cmp mem; jge` as in llc.

The branch takes its probabilities from the CMOVs: x86 selection copies a
select's probabilities, `profiled` mark and `unpredictable` flag onto its
CMOV as hints (the
probabilities of moving in the second source and of keeping the first;
`SelectHintProperties` in `x86/operands.py`), and the branch gets those of
the first member with the select's own weights, else of the first with an
estimate, reversed for a member on the negated condition. Commuting a CMOV
swaps them with its sources. So a branch made of a profiled select is
marked as one from LLVM's `!prof` would be, and block layout and the
frequencies after it treat it alike (doc/block_layout.md). LLVM's
X86CmovConversion adds its new edges without probabilities.

Block layout places one of the empty blocks as the fallthrough and forwards
the other, so a converted sift step is `ucomisd; ja` around one move.

Groups are decided per loop before any conversion, then converted in the
order of their operands within a block. A group whose CMOVs depend on an
earlier one, as the steps of an unrolled minimum search do, moves behind
that one's branch with its comparison, if only it read the flags, and
converts there in turn. In the other order the earlier group would stay in
the block already split. A group that stayed in a split block for another
reason does not convert, since its branch would have to come after the
first one with its flags live across it.

## Differences from LLVM

- **Loops that do not carry their critical path** keep their CMOVs (see
  "Profitability").
- **Values carried through memory** count as loop-carried (see "Carried
  through memory"); LLVM's model follows registers only.
- **Chased loads** count at L2 latency in the loop test (see
  "Profitability"); LLVM's model counts every load as an L1 hit.
- **Memory operands.** LLVM's `x86-cmov-converter-force-mem-operand`
  converts every CMOV with a folded load, anywhere, moving the load behind
  the branch. Our selection does not fold loads into CMOVs; the equivalent
  case, a select of a load used only there, becomes a branch with the load
  in its arm before selection, where the generic loads still say whether
  they are volatile (doc/isel.md, select diamonds).
- **Grouping** is by flags value after CSE, not by consecutive position.
- **Latencies** are the approximate table above, not the scheduling model of
  the target CPU. The tablegen dump that `make generated` reads has those
  models; generating per-CPU latencies from it would make this and later
  latency-driven decisions exact.

## Remaining work

- Generated latencies, see above.
- Selects of two constants, a larger part of the remaining cmov gap to llc
  than conversion, are arithmetic now (`isel/constant_selects.py`, see
  `doc/isel.md`). Most of sqlite3's gap is vectorized loops whose selects
  vector legalization scalarizes into one cmov per lane
  (`sqlite3HexToBlob`), see `doc/x86_vectors.md`.
