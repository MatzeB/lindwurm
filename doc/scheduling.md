# Instruction scheduling

`schedule_function()` (`scheduler/schedule.py`) orders the operations within
each block. It runs after code placement has decided the blocks and before
register allocation, which takes the order as given. Two things happen per
block: an order that keeps register pressure low, then the repair of flag
lifetimes. The repair is in `scheduler/flag_repair_design.md`; this document
covers the order.

The scheduler aims at register pressure only. There is no latency or
throughput model: out-of-order cores hide most of that, while every register
the order costs can mean a copy or a spill.

## The algorithm

This is libfirm's "normal" scheduler (`ir/be/beschednormal.c`), named after
the strong normal form theorem it borrows from. Evaluate an expression tree
by computing the operand that needs the most registers first, then the rest
in descending order, and it needs as few registers as possible
(Sethi-Ullman).

1. **Dependencies** (`_local_definitions()`). An operation depends on the
   operations of its block whose results it reads. The terminator also
   depends on the definitions of what the block passes along its edges, since
   those values have to exist when it branches. The state chain is made of
   ordinary operands, so it orders loads, stores and calls with no extra
   edges.

2. **Register need** (`_register_need()`). Sort an operation's register
   operands by their own need, descending; the i-th is computed while i
   results of earlier ones wait, so the operation needs the maximum of
   `need_i + i`, and at least one register if it has a register result.
   Operands from other blocks are there already and count one. State values
   and unspillable registers such as EFLAGS take no allocatable register and
   count nothing. Operations share operands, so on a DAG this is an estimate.

3. **Operand order.** Each operation lists what it depends on in the order to
   compute it: descending need, then the order placement left. A definition
   of an unspillable register the operation reads goes last, directly in
   front of it. Nothing can clobber the flags in between, and the flag repair
   rarely has anything to do.

4. **Loop-carried values** (`_add_loop_carried_order()`), described below.

5. **Schedule.** A depth-first walk from the roots, the operations that
   nothing in the block depends on, emits each operation after its
   dependencies (postorder). Roots come in libfirm's order: the terminator
   last, and operations whose results leave the block after those without
   any. In our IR the terminator reads the edge values, so nearly everything
   is reached from it and the walk is mostly the terminator's operand order,
   applied recursively.

libfirm sorts the roots by height first. Its heights count the distance to a
user in the block, so a root, which has none, always has height 0, and the
comparison never decides anything; we leave it out. libfirm also feeds the
result into its list scheduler as a preference. We already have a valid
topological order and use it directly.

## Loop-carried values

A block passing the next value of argument `a` along an edge (the next value
of a loop counter, say) has to hold both values at once if it computes the
next one while its operations still read the old one. They need two
registers, and the edge a copy from one to the other. Sethi-Ullman does not
see this: it knows nothing of the block argument the edge feeds.

So for each such edge value, the readers of `a` in the block go before its
definition, unless a reader depends on the new value itself. Readers are
added as extra dependencies of the definition, and the check runs against
what was added already, so two values swapping places cannot form a cycle.
Critical edge splitting moves the operands of a split edge onto the edge out
of the new block, so the rule also looks at the edges of a successor that
only this block reaches.
LLVM's machine scheduler adds the same ordering through its CopyConstrain
mutation.

Code placement handles the easy case first: a next value that only the back
edge reads sinks into that edge's block after critical edge splitting, below
every use in the latch (`doc/placement.md`). The rule here covers a next
value the latch reads itself, for example in the exit test, or a latch whose
back edge is not critical.

## Results

`test/queens.ll`, 13 queens, compared with llc:

| | instructions in the innermost loop | loads | efficiency core | performance core |
|---|---|---|---|---|
| before | 16 | 3 | 893 ms | 552 ms |
| with edge splitting before placement | 14 | 2 | 870 ms | 503 ms |
| with this scheduler | 12 | 1 | 849 ms | 491 ms |
| llc -O2 | 12 | 1 | 795 ms | 542 ms |

A prototype of this scheduler without the earlier edge splitting ran in
811 ms on the efficiency core. It had the same code except for an `lea` in
front of the loop's exit branch where this has an `inc` behind it, and
executed more instructions; the difference is in branch misses and cycles,
so layout or alignment rather than the code.

In the innermost loop the last saved-register reload is gone as well: the
`sub` that feeds the compare now comes after the `cmov` and reuses its
temporary register, so the loop needs no callee-saved register. The
`_zext_loop` test in `test/cg.isel_narrow_ops.t` shows the loop-carried rule:
the exit test reads the next counter, so it cannot sink into the back edge,
but it now increments in place after the last read of the old one, and the
back edge loses its copy and the jump into the loop.

## What is left

- **Shared operands.** Sethi-Ullman counts a value read by two operations
  twice, and a value from another block as one register although it is live
  either way. A pressure-tracking list scheduler would be exact, at a price.
- **Values used in other blocks.** Roots with results go late, but an
  operation reached from the terminator can still compute a live-out value
  early. Last uses and first definitions could be paired more directly.
- **Latency.** Nothing separates a load from its first use.
- **Flag producers and `lea`.** A value that leaves only on an edge can end
  up between a `cmp` and its branch. Late combine then cannot turn an
  `lea` into `inc`, because EFLAGS is live.
