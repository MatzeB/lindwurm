# SSA construction

`ir/ssa_construction.py` constructs SSA lazily for logical variables identified
by nonnegative integer indices, with block arguments and explicit block edges.
Experimental [demand placement](placement.md) uses this utility to merge
definitions copied onto alternative CFG paths. The
[assembly importer](../asm2mir/README.md) also uses it for register SSA, while
keeping its prescribed state and ABI arguments outside simplification.

The interface keeps the original builder operations:

| Operation | Meaning |
|---|---|
| `SSAConstruct()` | Create state for one region's construction |
| `ssa_values(construct, block)` | Obtain a block's variable map |
| `ssa_write(values, index, value)` | Set the current local definition |
| `ssa_read(values, index, type)` | Read it, creating an incoming argument if needed |
| `ssa_seal_predecessors(values)` | Declare incoming edges and source definitions final |

Use consistent types for each variable. Each block's map holds only the
indices read or written there, so a function-wide index can be sparse
within an individual block. Existing block arguments have no variable
index until registered with `ssa_write` as initial definitions.

## Building and sealing

Process reads and writes within a block in instruction order. A write changes
future reads; it does not replace IR uses created by earlier reads. Each block's
map eventually describes the values leaving it.

A read with no local definition creates a block argument. If the block is
unsealed, the helper records an incomplete argument. Callers may still add
incoming edges, for example a loop backedge discovered later. Seal the block
once its incoming edge set and the final writes in every predecessor are known.
The predecessors need not be sealed themselves: their incoming values can still
be represented by incomplete arguments.

One convenient mode is to build all blocks and their local maps, then seal all
blocks in any order. Another is to seal blocks incrementally as their incoming
definitions become final. An empty pending list does not make sealing a no-op:
the sealed flag ensures that a later read resolves its inputs immediately.
Sealing twice is harmless.

Where all edges and all writes are there before the first read, as when a
value that exists gets further definitions, `SSAConstruct(sealed=True)` takes
every block as sealed when it first sees it. Reads then visit only the blocks
between them and the definitions, and the cost of a value does not depend on
the size of the function. `ssa_arguments()` lists the arguments made. Where
some reads must come before the writes, as those of a loop's entry versions in
tail duplication, `ssa_seal_all()` switches to that mode after the last write.

For a merge of two locally defined values:

```python
construct = SSAConstruct()
ssa_write(ssa_values(construct, left), index, left_value)
ssa_write(ssa_values(construct, right), index, right_value)

incoming = ssa_read(ssa_values(construct, join), index, value_type)
use.add_operand(incoming)

# Once the CFG and all predecessor writes are final:
for block in region.blocks:
    ssa_seal_predecessors(ssa_values(construct, block))
```

Sealing resolves each incoming edge separately, including parallel edges from
the same source block. A logical variable has one outgoing definition per
source block, so its inputs on those parallel edges agree. Existing edge
operands for other arguments can still differ. If a client needs distinct
definitions of this variable on two edges from the same block, it must expose
them through separate edge blocks or another representation before using this
interface.

No incoming edges may be added or removed after sealing, and a predecessor's
outgoing definition must not change after a successor has consumed it. Sealing
concerns the incoming boundary: local reads and writes in the sealed block can
continue until its own successors consume its final map.

### Variables with the same definitions

A read walks back through every block up to the definitions, and makes an
argument in each that simplification mostly removes again. Copying a block
gives each of its values a definition in the same few blocks, and repairing
them one by one walks the same region once per value. A chain of conditional
loads in a loop, as a scalarized masked gather makes, is the bad case: each
copied tail hands on all the pointers loaded before it.

`ssa_share_definitions(construct, definitions, readers)` walks that region
once. In an order that visits predecessors first, each block takes the source
its predecessors agree on, a defining block or a block where two of them meet,
and becomes such a meeting point itself where they do not agree; rounds over
the region settle the loops. Reads then go to the source directly, and only
meeting points get arguments. A block that becomes a meeting point before its
predecessors have settled gets an argument too many, which simplification
removes as before. The first value that a block starts with is not what a
defining block leaves behind, so reads in front of a definition come before
the writes, while the construction is unsealed. When no copy reads before
its new definitions, the tail duplicator starts the backward walk only
at the readers beyond the definitions. Their predecessors already
describe the entire region that needs repair. Starting from the copies
would also walk the region before them. If a copy has incomplete reads
at entry, the pass keeps the full traversal and its order.

## Explicit edge operands

New arguments reserve trailing operand positions on incoming `BlockEdge`s.
Those positions may temporarily hold no value. Sealing also reserves positions
on edges added since the incomplete read, then fills the operands for each
argument. Clients remain responsible for inputs of arguments they created
themselves. Run the verifier after construction is complete, when all blocks
have been sealed and client-owned operands are filled.

The helper never adds or removes instruction operands. In particular it does
not rewrite terminator operand indices, which the old `BlockOperand` model
required. MIR constraints on edge operands come from their destination
arguments, so no instruction-operand remapping hook is needed here. MIR clients
still choose suitable argument types and satisfy any additional machine-level
constraints; the generic helper does not allocate registers or schedule code.

## Cycles and trivial arguments

Publish a new argument in the block's variable map before discovering its
predecessor values. A backedge can then read that argument, ending the search
instead of recursively revisiting the same unknown definition.

Predecessor discovery uses an explicit work queue. Once queued inputs have been
filled, a second queue removes trivial arguments. An argument is trivial when
all its non-self inputs are the same value. Thus a loop argument fed by an
entry value and itself can be replaced by the entry value, while an argument
fed by an entry value and an updated loop value remains.

Removal redirects both instruction and edge uses through `replace_uses_with`
and calls `remove_block_argument`. The latter removes the matching operand
from every incoming edge and renumbers surviving arguments and operands.
Only arguments created by this construction are candidates for removal;
pre-existing arguments are preserved.

An argument using a removed argument may become trivial too. Record those
users before renumbering and reconsider them through the simplification queue.
This also handles uses resolved before their predecessor blocks were sealed.
Both graph discovery and simplification are iterative, so long CFG chains do
not consume Python call-stack depth.

Neither decision reads edges or use lists. Filling an argument counts its
incoming values other than itself, and records, per incoming value, the
arguments its edge uses feed, in the order of the first such use. An
argument is trivial when its counts hold one value. Its replacement moves
its counts in each argument it feeds over to the replacement value, and
appends what it feeds behind what the replacement feeds, as
`replace_uses_with` appends the use lists; the users queued are the
arguments still complete in that record, in the order a scan of the use list
would find them. Without this, a chain of arguments that become trivial from
its end, such as the stack contents along a chain of invokes that all unwind
to one cleanup block, scanned the uses gathered so far and the cleanup
block's edges at each step: quadratic in the chain's length.

## Cached and externally retained values

Variable maps are not IR uses. Replacing an argument's IR uses alone would leave
maps pointing at a detached definition. The construction records replacement
links and follows them, with path compression, on reads and writes. This also
handles an argument written into another block's variable map before sealing
eventually removes it. A later local write is preserved rather than overwritten
when an earlier incoming argument disappears.

A Python reference returned before sealing is likewise not an IR use. Attach
it to its uses while building the block, so normal use replacement updates
them, or read the variable again after sealing. Do not build new operands from
a saved raw reference after that argument has been removed. Passing such a
reference through `ssa_write` canonicalizes it within the same construction.

## Undefined inputs and limits

As in the source helper, a read without a definition in a block with no
predecessors retains a block argument. It represents an input whose meaning
the client must supply; the helper does not synthesize an undefined value or
reject an uninitialized source-language variable. Clients with fixed function
signatures should explicitly seed all legal live-ins and diagnose missing ones.

An argument with only self inputs is retained. More complex mutually recursive
argument sets can also remain redundant even though no individual argument is
trivial. This helper does not promise minimal SSA for irreducible control flow
or implement SCC-wide redundant-argument elimination.

External CFG rewrites or argument removal during construction invalidate its
bookkeeping. Finish construction before such transforms, or create fresh
construction state. This utility constructs the dataflow selected by a client;
it does not choose placements or infer reaching definitions from arbitrary
existing instructions. See [demand-driven placement](demand_placement.md) for
that separate analysis problem.

## Tests

`ir/tests/test_ssa_construction.py` checks read/write ordering, reads after
sealing, distinct and identical incoming values, parallel edges, existing
arguments and operand numbering, loop updates and invariants, late sealing and
cached replacements, undefined inputs, irreducible loops, long chains, and
bounded representations. Completed examples pass the generic IR verifier.
