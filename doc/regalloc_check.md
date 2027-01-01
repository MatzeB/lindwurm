# Checking register allocation's value flow

`regalloc/check.py` is a debugging aid: `cg_test.py --check-regalloc`
uses `observe_value_flow` to snapshot each function before allocation
and checks the result after it and again after `hoist_edge_moves`.
Each operand must still receive the same value through any copies,
swaps, spill slots, rematerializations and block arguments the allocator
added or removed.

The first check runs before any MIR reparse. When reparsing constructs
a different function object, the edge pass takes a fresh snapshot of
the allocated input. A standalone edge pass does the same. For the same
function object the original snapshot remains authoritative even when
individual operations, values or blocks have been replaced.

An allocated snapshot records the source of a plain register copy in
terms of its sole predecessor too, using the original incoming edge.
If the copy moves there, check that source and keep checking the result
as the same definition. One edge suffices because only a block ending
in a jump can give up a copy, and the receiving block ends in a
conditional or indirect branch.

## What the MIR verifier leaves open

The verifier (doc/mir_verify.md) checks the allocated function on its own:
register constraints, ties, and that no two live values overlap in a register.
Final MIR is still SSA, so a wrong value cannot come from a register that was
overwritten. It can come from the allocator's own bookkeeping:

- a reload from a slot that was never filled on some path, or that holds
  another value (a coalesced slot, or a slot filled on the wrong edge),
- a use rewritten to the wrong copy, reload or rematerialization, including
  one of the value's previous loop iteration,
- a block argument the allocator added being fed a different value on one
  edge,
- operands exchanged in an operation that does not commute.

All of these verify, because every value involved is correctly allocated. The
verifier does not look into stack slots, and it cannot know which value an
inserted reload or copy stands for.

## The check

The snapshot records, for each operation, the value behind each register
operand, and for each edge the value it feeds into each register argument of
its target. Allocation keeps the identity of operations, blocks and edges,
so the snapshot is enough; the function is not copied. Values are named in
the MIR printer's order at snapshot time, so messages use the names of a
printout made before allocation (`--stop-before=x86.regalloc.x86_allocate_registers`).

After allocation, a forward dataflow maps each location to the set of
original values it is known to hold. A location is an SSA value of the
allocated function or a spill slot.

- An original operation defines its results as themselves, an invariant
  one (see below) as the results of every original operation it could
  rematerialize: `hoist_edge_moves` merges equal constants of several edges
  into one of them, which then feeds the others' readers.
- A copy or swap passes on what its operands hold; a spill store passes a
  value's set into its slot, a reload out of it. A store of an immediate
  (`SlotConstant`) puts the results of the original operations there whose
  register holds that number (`ValueFlowHooks.register_constant`), as far
  as the store reaches. A transfer of only the low
  bits of a register (x86's `movl`, `xchgl` and 4-byte slots, AArch64's
  32-bit `mov` (`ORRWrs` from the zero register), the `bits` of
  `Move`, `SlotStore` and `SlotLoad`) passes on a value as it is where the
  value is that narrow (`ValueFlowHooks.value_bits`), and otherwise as
  truncated: only an operand reading no more bits
  (`ValueFlowHooks.operand_bits`) or an original argument of no more bits
  accepts that in place of the value. A narrow move of a wide value into
  anything that reads it whole is an error, which `movq` would not be.
  Where edges meet, a location holding a value on one edge and only its
  low bits on another holds the low bits: what holds a value holds its
  truncations too. An inserted narrow move also holds the results of the
  original moves of the same width and opcode from the same value, since
  it computes what they do: `hoist_edge_moves` drops a successor's
  original `movl` for an edge's equal copy hoisted in front of the branch
  (cjpeg's `GetCode` under `call-exchange`; on AArch64 two equal
  `mov w23, w25`, one of them original), and the readers of the
  original's whole register then read the copy.
- Anything else the allocator inserted is a rematerialization when an
  original operation with the same name and properties, no register operands
  and no ordering exists (its state operands are ARBITRARY); it holds those
  operations' results. `ValueFlowHooks.recreates` names further operations
  it may stand in for without their other results, as x86's `movl $0` does
  for the flag-clobbering `xor` zeroing. Otherwise it holds nothing known.
- An operation that replaced an original one, recognized by taking over its
  results, such as a memory form reading a folded reload, has its operands
  checked through `replacement_operands`, which says where it reads each of
  the original's operands. Several target-certified mappings can describe
  commutation before folding; the checker accepts whichever preserves the
  original values. The target owns the corresponding condition changes.
  The allocator commutes a naturally commutative operation to fold a reload
  of its tied operand, and x86 folds one operand of a LEA into an `add` from
  memory; both have their mappings. A memory form reading a constant in
  place of its register (doc/regalloc_operations.md, "Reading a constant from memory")
  maps the operand to a `ConstantRead`: it holds every original value that
  an invariant load of the same constant defined, as
  `ValueFlowHooks.constant_read` keys them (x86: pool symbol, offset and
  access width).

At a block entry, a location holds what every incoming edge agrees on. It
also holds an original argument of that block if every edge carries the
argument's incoming value, or leaves the argument undefined (an
uncommitted ARBITRARY incoming value, `freeze(undef)` read once:
doc/arbitrary_and_undef.md). This covers arguments the allocator demoted
to a slot, and
arguments it added: their contents come from the edge operands in the same
way.

### Stale instances

A value defined inside a loop is a new instance on each iteration. A copy made
before the redefinition still holds the old one, although it has the same
name. So the definition of an original value, and the entry into the block of
an original argument, removes that value from every location that held it.
Values of rematerializable operations are exempt: every instance is the same.

### ARBITRARY values

An ARBITRARY value with several readers is committed: an ordinary value, and
all its reads see the same bits (doc/arbitrary_and_undef.md). Whether it is
one follows from its uses, which allocation changes: reloads take the reads
over, and the only reader left is the store beside the definition. The check
therefore goes by the snapshot, not by the uses it finds.

### Equal block arguments

Two original values can be one: a block argument that every edge passes
the same value, and two arguments of one block that receive the same on
every edge, where "the same" counts arguments already found equal, so the
relation follows cycles of them. Two counters of a loop nest that start
alike and are passed on alike are the usual case. Placement replaces such
arguments by one value (doc/placement.md, "Equal block arguments"); what
it leaves, the arguments of the exit block and of landing pads and all of
them with `--no-merge-equal-arguments`, reaches the allocator as values
apart. The allocator keeps them in two homes and never reads one for the
other, but `remove_filled_stores()` numbers the allocated code, where they
come out equal, and removes a store of one into a slot holding the other
(doc/regalloc_spills.md, "Stores into a filled slot"). The readers of that slot
then find the other value, rightly.

The snapshot therefore records for each such argument a leader, the value
passed or the first of the equal arguments of its block
(`equal_arguments()` of mir/equal_arguments.py, an optimistic numbering
of the function before allocation, independent of the one in the pass),
and the check compares
leaders: a location holds the leader of what was put there, and a read
expects the leader of its value. The leader's definition dominates that of
every argument it stands for, and a use of such an argument cannot be
reached from a new instance of the leader without passing the argument's
block again; so wherever one of them is read, the leader's current
instance is the one the argument took, and removing the leader at its own
redefinition ("Stale instances") removes no more than is stale. An
argument some edge passes an ARBITRARY value has no leader but itself, and
neither has one of another register class or width than the value it
would equal. The report of a wrong register names the value the operation
read before allocation, with its leader.

### Equal operations on sibling edges

Placement may leave the same computation in several blocks entered from
one predecessor alone, the same one: `x - 1` in two edge blocks of a jump
table, each for its own join, two original values. `hoist_edge_moves`
then keeps one copy in front of the branch for all those edges
(scheduler/edge_moves.py), and the others' readers find its result. The
snapshot therefore groups the original operations without effect in such
sibling blocks that have the same name and properties and read the same
values, by leader (`_sibling_twins()`), and the result of each holds the
results of all. For a snapshot taken after allocation the destinations
must also agree. Each edge may copy one value to several registers, and
the copies need not come in the same order.

That is no claim about stale instances: a twin's result is read only
behind its own block, which runs straight after the shared predecessor,
and the values the twins read do not change in between. A new instance of
the twin, the next time its block runs, removes it as any redefinition
does. Invariant operations need no such grouping, as every instance of
them is the same, and an inserted narrow move counts as an original move
of the same source, width and opcode for the same reason.

### Optimism

Loops make the dataflow a fixpoint, computed from the optimistic side: an edge
whose source has not been processed yet does not constrain a join. That has to
hold for slots too. A block with original arguments therefore considers every
spill slot at its entry, not only the slots its processed predecessors have
filled: the header of a loop whose argument lives in a slot filled only on the
back edge would otherwise start out with nothing known and never recover, as
the joins inside the loop keep each other pessimistic.

### FMA reties followed by reload folding

The x86 replacement maps describe the original snapshot's operand order,
including a commutation before the reload fold. FMA encodings name their
arithmetic inputs with three digits: `132` multiplies src1 by src3 and adds
or subtracts src2; `213` multiplies src2 by src1 and adds/subtracts src3;
`231` multiplies src2 by src3 and adds/subtracts src1. Allocation may change
that encoding to reuse a dying input's register, then fold another input
from its spill slot. A same-opcode exchange of the multiplicands needs a
second mapping too.

The checker derives these mappings from the generated x86 instruction table,
independently of the smaller set of forms the selector currently emits.
Every register encoding can map to every supported memory encoding in the
same arithmetic family, element type and vector width. Both factor orders
are checked, but the addend/subtrahend keeps its role. This includes FMADD,
FMSUB, FNMADD, FNMSUB and the packed alternating add/sub families, SS/SD/PS/PD
and the available wider forms. Masked and broadcast variants do not enter
these unmasked mappings; scalar intrinsic variants remain distinct and may
not change the source of preserved upper lanes. Unsupported generated forms
are never invented. Implicit register inputs such as MXCSR map to the same
register in the replacement, separately from the arithmetic inputs.

These maps only teach the checker how an allocation can preserve values;
they do not enable new allocator transformations. The memory operand must
still address the exact allocator spill slot. A wrong factor, addend, or
slot value remains a value-flow error; an arithmetic-family or width change
remains an unknown replacement.

## Reports

Each wrong value is reported once, at its first read, with a count of the
other reads. The report traces back where the value was lost: through copies,
through the edges into an argument the allocator added, and for a reload, a
path from the definition of the expected value to the reload that stores
nothing into the slot. That path is usually the missing spill.

## Limits

- It checks value flow only. Register lifetimes and constraints are the
  verifier's, but for the one rule that the allocator long shared with the
  verifier unseen: no operand or result of inline assembly lies in its
  explicit clobbers unless fixed there (`clobber_overlaps()`), which both
  check; the semantics of rewritten instructions are not checked, so a
  commuted `cmov` or `cmp` passes whether or not its conditions were
  adjusted.
- Widths come from types: a narrow value counts as all of itself after a
  32-bit move, which clears the upper half. That something reads that half
  as zero only, which the target ensures (doc/x86_isel.md), is not checked.
  No target hook is needed to tell zero-extended 32-bit values from those
  with an undefined upper half (an incoming argument, a call result, an
  asm output): where the half is zero, the copy equals the value, and
  where it is undefined, no correct reader depends on it, so an inserted
  32-bit copy always stands for its value. The case that matters is the
  other direction, an original zero-extending copy read as its source,
  and the check keeps the two apart as different values; its unit tests
  reload an argument's slot where the copy is read. A hook built on the
  facts selection uses (`KnownExtensions`) only rejected such inserted
  copies read by narrow readers the check cannot see, such as an `i32`
  returned in a whole register.
  A whole register value that the target moves narrow because nothing reads
  more of it (x86's `narrow_reads()`) is truncated by those moves, and the
  check holds each of its readers to `operand_bits`, independently of the
  analysis that chose it; x86 counts the base and index of a 32-bit `lea`
  as 32 bits, which is all of them that reaches its result.
- Values are followed by identity, apart from equal block arguments and
  equal operations on sibling edges (above). Two other original operations
  that compute the same from the same, or arguments equal for a reason
  other than what their edges pass, stay two values: a location holding
  one read as the other is an error.
- Memory other than spill slots is not modeled. A target has to recognize
  the slots its spills and reloads address (`classify`).
- An original operation may disappear only if it reads no register and is
  not ordered by state; anything else counts as an error.
- The cost is a dataflow over all live values and slots, which is fine for a
  debugging option but not for the default pipeline.

`scripts/regalloc_fuzz.py` runs the check on random functions and also
compares what they compute with llc's code, which catches what the shared
model of an instruction hides from it (doc/regalloc_fuzz.md).

## Future work

The same snapshot would carry over to later passes that keep instruction
identity: late combine and frame lowering replace spills and reloads with
pushes and pops, which `classify` would have to learn.
