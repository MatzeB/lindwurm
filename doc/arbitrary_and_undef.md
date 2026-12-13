# Undef, poison, freeze and ARBITRARY

Generic MIR keeps LLVM IR's undef, poison and `freeze` with LLVM's rules.
Target-specific MIR after instruction selection should avoid undef and
poison and use `ARBITRARY` instead, which is `freeze(undef)`: a value
whose bits nobody chose, but whose users all see the same bits. How many
instances there are is a choice made when they are created: selection, and
any pass that adds a reader, should create a separate `ARBITRARY` for each
user that need not see the same bits as the others. That is always
allowed, and it gives better code where possible: an instance with a single
reader needs neither a register nor an instruction, while one shared by
several readers must hold its bits in a register.

This document states the rules of both levels and how selection gets from
one to the other. x86 is the target today, and its selection the example;
TODO.md lists what is left.

## 1. Generic MIR: LLVM's rules

Transfer from LLVM IR keeps LLVM's meaning:

- **undef** stands for any value of its type, and every read of it may see
  a different one: `xor undef, undef` need not be zero.
- **poison** is a value that went wrong: an `add nsw` that overflows, a
  shift by the width or more, a `gep inbounds` out of its object. It passes
  through arithmetic, comparisons and bitwise logic. A `select` passes it on
  only from its condition and from the arm it chooses.
- **A conditional branch or a switch on undef or poison is undefined
  behavior**, and so is everything else LLVM makes undefined for them.
- **`freeze`** turns undef and poison into one fixed, arbitrary value, the
  same for all its users, and leaves any other value as it is.

A rewrite must not make the program less defined. Dropping a flag is
always allowed: the result is then defined in more cases, a refinement. A
rewrite that reads a value the source read only on some paths, or that
branches on what the source only combined, must freeze that value. It may
leave the freeze out when it knows the value is defined, as the branch
split asks `g.known_defined()`:

- **Branch split:** a branch on an and/or split into one branch per part
  freezes each part (doc/isel.md, "Branches and selects on an and/or").
  `and undef, false` is false, but a branch on its undef part alone is
  undefined. combinespec's `combine.branch.split-logical-condition` requires
  the same freezes.
- **Merged comparisons:** two comparisons merged into one turn
  `select a, true, b` into an `or` that always reads `b`, so `b` is frozen.
- **Select diamonds:** a select that becomes a diamond freezes its
  condition. A poison select result may go unused, but a branch on poison
  is undefined.
- **Expansions that read an operand twice**, as `llvm.abs` does, freeze it
  so that both reads see the same value.

The select chain (`R_SELECT_CONDITION_CHAIN`) needs no freeze. With an
undef or poison part it chooses between arms the combined condition could
choose as well, or is poison where the source select was too.

## 2. Why generic MIR keeps LLVM's rule

Generic MIR is meant to stay very close to LLVM IR. LLVM's rules for undef
and poison carry over unchanged, so rules ported from LLVM and combinespec,
such as the branch split's freezes, apply as written. LLVM makes a branch on
poison undefined so that a value deciding a branch is known not to be
poison, which ScalarEvolution's `nsw` reasoning relies on ("Taming Undefined
Behavior in LLVM", PLDI 2017). The freezes this requires cost nothing in
machine code (section 4), and the guarantee that a branch takes one of its
successors belongs to target MIR, where every value has concrete bits.

## 3. Target MIR: ARBITRARY is freeze(undef)

Target-specific MIR after instruction selection should have no undef and
no poison: a register holds bits. A target's selection translates them as
section 4 describes, and its later passes keep to these rules. `ARBITRARY`
(`mir/arbitrary.py`) is a definition with no instruction (NO_CODE), in the
schedule like any other operation. Its bits are whatever its register
happens to hold, and all its users see the same bits. Each `ARBITRARY` is
an instance: one `freeze(undef)`.

- **Many instances.** Reads that need not see the same bits get separate
  instances, any number per register class, and creating them is
  encouraged. An instance is cheap only while it has one reader, so it is
  created in its reader's block.
- **Uncommitted instance:** one read, in the instance's own block
  (`is_arbitrary()`). It is never live, and has no register: liveness and
  the allocator skip the read. Its reader takes any bits: emission names
  whatever register the operand allows (`_arbitrary_register()` in
  x86/emit.py). After allocation, the register can be chosen for the
  pipeline, as `x86/false_dependencies.py:_pick_undef_source()` does for
  VEX upper lanes. An edge operand out of the instance's block is such a
  read: the block argument takes whatever its register holds. That
  includes the fixed-register arguments of a landing pad, which the
  unwinder sets, and before selection the pad's exception value, whose
  ARBITRARY need not stand in the invoke's block.
- **Committed instance:** any other, whose bits must be the same at more
  than one read, or at one read in another block, which may run more often
  than the definition, as a read in a loop of an instance defined before
  it. It is an ordinary definition from its position to its last use, with
  a register the allocator picks, but no instruction. Committedness follows
  from the instance's uses until it has a register, and then from that:
  where the allocator stores a committed instance, it replaces the readers
  one at a time by reloads, and the last one left must not turn into a read
  of any bits. There is one opcode.
- **DISTINCT.** Two instances are never merged, and none is copied or
  rematerialized: another definition might see other bits. CSE leaves
  them apart (a merge would turn two free reads into one committed
  register), allocation spills a committed instance by storing it, and the
  value checker does not take one for another (`regalloc/check.py`).
- **Moving a reader.** A pass that moves the reader of an uncommitted
  instance to another block moves the instance with it, so that it stays
  uncommitted:
  - placement parks the uncommitted instances in the start block while it
    moves their readers, then puts each into its reader's final block. A
    committed instance takes part in placement like any other operation and
    sinks to the block above all its uses;
  - splitting an edge moves an instance that only the edge reads into the
    new block (`carry_edge_arbitrary()`);
  - after allocation, an instance without a register was uncommitted when
    the allocator ran. Edge-move hoisting, block layout's forwarding of
    jump-only blocks, the late tail duplications and the tails block merging
    shares may move or copy such a read elsewhere;
    `localize_unallocated_arbitrary()` then gives each read an instance of
    its own in front of it. Block merging pairs two such reads in blocks it
    makes one without an argument for them: each takes any bits.

  Before allocation, an instance left behind by a pass that does not move
  it is committed, which is correct and costs a register.
- **Copying a reader.** A pass that copies an operation reading an
  uncommitted instance gets what the copies are for:
  - **Copies on disjoint paths**, as tail duplication makes, run at most one
    per execution. Duplicating a block copies the instance in it along with
    its reader, so each copy reads a fresh one.
  - **Copies that recompute one value for several consumers**, as flag
    rematerialization makes, must read the same bits. They read the same
    instance as the original, which dominates them, and it is committed.
  - **Rematerialization during or after allocation** would make the
    copies read bits that the allocator gave nobody, so it is allowed only
    where the result does not depend on them: where every use of the
    instance is in the operation itself, as in `xor %u, %u`.
- **ARBITRARY_STATE is something else.** The function's state value that
  orders nothing: an operation taking it as its state operand comes after
  nothing. It has no bits, is shared, and stays unscheduled at the start of
  its block; none of the above applies to it.

## 4. Selection: from generic MIR to target MIR

Scalar legalization turns undef and poison into a generic `ARBITRARY` once
their type is legal; until selection it still means LLVM's undef. x86
selection first gives each read of an undef or poison a definition of its
own in the reader's block, which generic undef allows
(`_split_undefined_reads()`), and then translates each read:

- **Undef or poison read once:** an immediate where the instruction takes
  one (0, or whatever value suits the instruction best), otherwise a fresh
  uncommitted instance in the reader's block. Vectors and `x86_fp80` take
  stable zero bits.
- **`freeze` of undef or poison:** its users must agree. All of them read
  the one instance made for the undef, in the freeze's block: it is
  uncommitted where they are one read in that block, which may then also
  be an immediate 0, and committed otherwise. Nothing zeroes a register: an
  uninitialized register costs less than a zeroed one.
- **Any other `freeze`** is forwarded to its operand. A machine register
  holds concrete bits, and x86 folds a load through a freeze into a memory
  operand, whose bits are fixed as well (doc/x86_isel.md). Aggregate
  freezes forward and cache the selected members together, so separate
  extracts share the same member values.

That is why the freezes of section 1 cost nothing: selection drops them,
and x86 branches on a comparison's flags through a single-use freeze. A
branch in target MIR reads concrete bits and so takes one of its
successors.

## 5. Comparison

These are recalled, not checked against the sources:

- LLVM's machine IR has the per-read model: `IMPLICIT_DEF` defines a
  register, and reads that need no particular bits carry the `undef` flag.
  The allocator owes them no consistency. That is our uncommitted instance.
- SelectionDAG has a `FREEZE` node, which instruction selection turns into
  a copy of its operand.
- Cranelift's IR has no undef: every value is concrete.
