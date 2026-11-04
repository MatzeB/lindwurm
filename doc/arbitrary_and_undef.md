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
one to the other. x86 is the target today, and its selection the example.
It also lists what the implementation does not yet do: sections 3 and 4
describe the model, and section 6 how far the code is from it.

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
(`mir/arbitrary.py`) is a definition with no instruction. Its bits are
whatever its register happens to hold, and all its users see the same
bits. Each `ARBITRARY` is an instance: one `freeze(undef)`.

- **Many instances.** Reads that need not see the same bits get separate
  instances, any number per register class, and creating them is
  encouraged. An instance is cheap only while it has one reader.
- **Uncommitted instance:** one read, defined right at that read and
  without a position of its own. It is never live, and has no register.
  Its reader takes any bits: emission names whatever register the operand
  allows (`_arbitrary_register()` in x86/emit.py). After allocation, the
  register can be chosen for the pipeline, as
  `x86/false_dependencies.py:_pick_undef_source()` does for VEX upper lanes.
  An edge operand is such a read: the block argument takes whatever its
  register holds. That includes the fixed-register arguments of a landing
  pad, which the unwinder sets.
- **Committed instance:** an instance whose bits must be the same at more
  than one read. That is several reads, or one read that may run more often
  than the definition, as a read in a loop of an instance defined before
  it. A committed instance has a position in the schedule. It is an
  ordinary definition from there to its last use, with a register the
  allocator picks, but no instruction. It cannot be rematerialized, since a
  second definition might see other bits, so spilling stores it.
  Committedness follows from the instance's position and its uses. There is
  one opcode.
- **Copying a reader.** A pass that copies an operation reading an
  uncommitted instance decides by what the copies are for:
  - **Copies on disjoint paths**, as tail duplication makes, run at most one
    per execution, so each copy takes a fresh instance.
  - **Copies that recompute one value for several consumers**, as flag
    rematerialization and demand placement make, must read the same bits.
    The instance is committed before the original reader, which dominates
    the copies.
- **CSE never merges instances.** A merge would turn two free reads into
  one committed register. `ARBITRARY` is KEEP, which function-wide CSE
  already leaves alone (`ir_transform/cse.py`).
- **The ARBITRARY state is something else.** The `ARBITRARY` of the state
  type orders nothing: an operation taking it as its state operand comes
  after nothing. It has no bits, and none of the above applies to it.

## 4. Selection: from generic MIR to target MIR

Scalar legalization turns undef and poison into a generic `ARBITRARY` once
their type is legal; until selection it still means LLVM's undef. A
target's selection then translates each read, as x86's does or will
(section 6):

- **Undef or poison read once:** an immediate where the instruction takes
  one (0, or whatever value suits the instruction best), otherwise a fresh
  uncommitted instance.
- **`freeze` of undef or poison:** its users must agree, so they decide
  together.
  - If every user takes an immediate, all of them use 0.
  - Otherwise all users read one shared, committed instance. None takes an
    immediate, and nothing zeroes a register: an uninitialized register
    costs less than a zeroed one.
- **Any other `freeze`** is forwarded to its operand. A machine register
  holds concrete bits, and x86 folds a load through a freeze into a memory
  operand, whose bits are fixed as well (doc/x86_isel.md).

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

## 6. Current implementation and what is left

What the code does today, and where it differs from sections 3 and 4:

- **One shared instance.** Selection makes one `ARBITRARY` per register
  class in the start block (`isel_undef_value()` in x86/isel/__init__.py)
  and gives it to every read. Liveness, next-use, transfers and the value
  checker treat all its reads as never live, as if each read had its own
  uncommitted instance. A read in a loop is fine for the same reason.
- **Freeze of undef becomes 0.** Selection makes `freeze` of undef, poison
  or `ARBITRARY` the constant 0 (`_value_freeze()`), and any one-time read
  of undef in an immediate position 0 (`_match_immediate_simple()`). A
  committed instance does not exist yet.
- **A latent disagreement.** Flag rematerialization
  (`scheduler/schedule.py:_clone_before()`) copies a comparison whose input
  is the shared `ARBITRARY`. The copies may then read different bits where
  the consumers of one generic comparison must agree. Committing the
  instance before the original comparison is the fix.

What is left, in order:

1. Committed instances in placement, scheduling, liveness, allocation,
   spilling (no rematerialization), check_regalloc, emission and the
   verifier: an `ARBITRARY` with a position is an ordinary definition.
2. Selection: a fresh instance per read instead of the shared one; the joint
   decision for a freeze's users.
3. The copying passes: fresh instances in tail duplication, committed ones
   in flag rematerialization and demand placement.
4. The `mir/arbitrary.py` docstring and the descriptions of never-live
   values in the allocator's documents.
