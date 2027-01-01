# Allocating an instruction

Start with the operands and their constraints in `regalloc/operation.py`.
A preference can save a copy. A fixed register, a tie or an early clobber
restricts which assignments are legal. When an assignment displaces a live
value, see [preservation](#preserving-a-displaced-value) and
[the cost of eviction](regalloc_costs.md).

[Allocation overview](regalloc.md) · [Debugging a decision](regalloc.md#debugging-a-decision)

## Choosing locations

A result takes its register from its own class. x86 therefore narrows a
result's class to the one all its operand uses accept before allocation,
where that lies within its own (`_narrow_to_use_classes()` in
x86/regalloc.py, after LLVM's constrainRegClass()): an EVEX-only instruction
such as `vpsravw` defines a value of `x.vr128x`, xmm0 to xmm31, which VEX
instructions read only from xmm0 to xmm15. A value that still arrives
outside an operand's class, restored into a fixed register for an earlier
instruction, is copied into the class in front of the instruction, for that
operand alone (`_copy_into_class()`). Where another operand of the
instruction reads the value in its own register, the value dies only once
every operand is in place, as for any last use.

## Propagating preferences through ties

Once a block's entry registers are known, a reverse walk propagates result
preferences through operands that die at a tied instruction. This updates
copy preferences with header assignments made after immutable lookahead was
built. The earlier definition can choose the header register before the tied
instruction would otherwise need a copy. A live operand does not propagate
the preference, since it and the result must coexist. Ordinary availability
and clobber checks still apply, as does the existing eviction policy.
Already allocated ranges retain their registers, so a back-edge permutation
can remain. Libfirm's `becopyheur4.c` copy optimization also groups values
connected by weighted copy preferences, checks interference before merging
groups, and recolors those groups. Such recoloring is outside this local
preference update.

The backwards propagation also reaches the dying operands a tied operand
commutes with (`_inherit_tied_preferences()`), because the tied operation is
commuted to overwrite whichever of them holds the wanted register. An FMA
tied to a loop-invariant factor then accumulates in the register of the
header argument it feeds (SciMark2's `SOR_execute`), and an `x ^= t` keeps
`x` in its header register rather than `t` (salsa20), where the back edge
used to copy. Every dying candidate gets the preference; one that finds the
register still occupied takes another, as a preference never displaces a
live value.

When a tied input has a later instruction reader inside the loop and
its result feeds the same header argument, their preferred register can
already be right. A read only on exit can wait for edge reconciliation
instead of taking a register each round. If no other
operand reads the input and a free register can preserve it, copy the
old value there for later readers. Pin the result in the original
register immediately. Operand resolution must leave that tie alone:
the instruction still reads the original register before writing it.
Keep the usual copy into a new result register when preservation fails,
or for instructions with clobber masks or fixed register inputs.

## Reusing a register before a back-edge store

A value whose only remaining job in the loop is to fill a slot is not live
in that sense (`_only_stored_ahead()`): no instruction of the loop reads it
any more, and the back edge, possibly through a jump-only split block,
passes it to a header argument demoted to memory, into the slot the two
share (`_coalesce_spill_slots()`). That store is due either way. At the
edge, the value held its register to the end of the round, and a later
result that wants the register as its header home took another and was
copied there on the back edge. A result claiming its home therefore spills
such an occupant where it stands, with the slot's store placed as any
deferred spill. Edges that leave the loop may still read the value; they
reload it, as rarely as they run. A value that no back edge stores, one
that only the exit reads, does not count: spilling it would add a store to
every round. n-body after ThinLTO computes new velocities, which live in
their slots across rounds, before the positions they move; the positions'
results took other registers while the velocities waited for the edge's
stores, and the back edge copied them into their homes on every round
(test/x86/regalloc_loops/carried_homes.mi, `@pull_bodies`).

## Clobbers across block arguments

Instruction results use the same cross-phi clobber preferences as block
arguments. A load feeding a phi whose later uses cross a call should start in
a surviving register, rather than follow the final call-argument register
hint and copy on the edge. `affinity_clobbers` follows these successor
lifetimes; `may_clobber` stops at a phi and still supplies actual preservation
checks for the current SSA value. The preference uses the existing bounded
eviction policy, so it can borrow an incoming callee-save register when that
value's next use is farther away. If no suitable victim exists it falls back
to an available register and the ordinary edge reconciliation. Cheap
rematerializable values retain their existing treatment. Extending the use
of a surviving register earlier can increase pressure on other values; this
is a coalescing preference, not a guarantee of fewer spills throughout the
function.

Inside a loop, cross-PHI clobbers do not justify evicting a resident value
when no surviving register is free and a free register is safe for the
result's own SSA lifetime (`_fallback_clobbers()`). Choosing a different
surviving register would still copy into the PHI's home. Actual clobbers of
the result still constrain the choice; definitions outside loops retain
their existing survival preference.

A clobber after the loop does not disqualify the preferred register of a
value defined inside it (`_loop_local_clobbers()`), neither for a result
nor for the operand a tied result takes over. The loop entry already
counts survival that way ([`_loop_entry_clobbers()`](regalloc_entries.md#choosing-loop-entry-values)), so the
argument may sit in a register a call after the loop clobbers; had its
definition refused that register, the two would have copied back and forth
on every iteration to save one preservation at the exit. Misc/pi counts
with `sbb` in a loop and hands the count to `printf` in RSI once
afterwards: the count stays in one register and is stored once before the
call.

The same holds for the register a dying header argument gives up, when
the result flows back into that argument through the loop's block
arguments (`_carried_back()`): the result is the argument's next round.
`patternCompare` advances its string pointer with an LEA; the pointer is
passed to a recursive call after the loop and read again after it, so the
LEA's result avoided the caller-saved register the argument held and the
back edge copied it on every round. Now the pointer stays in one register
and is copied into a callee-saved one before each call.
Where several dying operands give up their registers, that argument's
comes first: a sum adding a loaded word took the word's register, the
first operand's, and the back edge copied it on every round.

## Claiming a header register

The fallback register, when the preferred one is taken, is not another
argument's of the block the value feeds (`_free_beside_arguments()`). An
edge copies its arguments' registers in parallel, and a value defined in
one of them has to leave it before that argument is written; when that
argument's value is still live in the register this one wanted, the copies
form a cycle, and a swap of three moves replaces two. Shootout/lists walks
a list carrying the previous and the current node and loads the next node
where the previous one was. This is a preference among free registers; it
evicts nothing.

When a loop result wants an occupied header register, `_move_carried_value()`
checks whether the occupant flows into another argument on the same backedge.
If that other home is free, a preservation copy can move the old value there
before the result is defined. The result then takes its header home directly,
removing the later result copy. This handles a list's current-to-previous
rotation without requiring the new node to pass through a temporary register.
Only a backedge running at least half as often as the definition qualifies;
no occupied register is evicted, and an actual clobber of the old value's new
home rejects it. The preservation helper excludes every input and output
register of the current instruction, including inputs whose allocation state
has already been freed, so an early copy cannot destroy a dying operand.

After allocating a header's instructions, `_coalesce_header_registers()`
can place a header-local argument and its next-round definition in one spare
register. The argument must die before the new definition; both have only
untied local register reads, and the new definition must still be resident
without preservation copies or spills. All backedges must pass that same
definition, and together outweigh entries. The register is unused by every
other entry value and instruction in the header, including fixed operands
and clobbers. Existing assignments never move. Reconciliation adds a copy
on entry and removes the repeated backedge copy. Tied, fixed, overlapping,
spilled and externally used argument lifetimes retain their homes.

## Votes from back edges

A definition whose value leaves its block on a back edge towards a loop
header, directly or through a join in front of it, votes only by its uses in
its own block besides the header's register for it (`_desire()`), not by the
uses past the edge. The flow lookahead follows the value through the edge
into the header argument's uses, which the header weighed when it chose that
register; counted again, they outvote the header's register in a block that
runs a small share of the rounds. CPython's handler that sends into a
generator computed the new frame and the next instruction pointer into each
other's header registers that way, from the register hints of calls that
read the frame in other handlers, and exchanged them in front of the
dispatch on every round.

A definition that feeds a block argument keeps out of the registers of the
block's other arguments also where that block is a join in front of a loop
header, by the registers the header holds their values in
(`_argument_units()`, `_join_argument_units()`), and also when it would
reuse the register an operand of it just vacated. Without them a result
takes a dying operand's register first, and that register can be the home of
the value the same edge passes next to it, which is then defined elsewhere
and moved back. netbench-url's skip loop loads the skip distance into the
register where the position it read died, adds the start into it, since the
start stays live for the exit and keeps its own register, and so the next
position, the header's value of that register, went to a third register: two
moves on every round instead of one.

A loop join keeps a rematerializable value in the register the loop header
holds it in, as `_header_keeps()` does for a value that would be restored,
when nothing between the join and the back edges takes that register. The
join turns out a register whose next reads run rarely and which may be
clobbered before them; for a recipe that recreates it where it is read, but
where the header holds it, the back edge is such a place, and recreates it
on every round. Puzzle's `Trial` under PGO kept three symbol addresses for
its outer loop in the header of the inner loop, which never reads them, and
the inner loop's join turned them out for the outer loop's rare reads past a
call. A recipe is kept only where every edge into the join still brings it
in that register: where one has lost it, to a call in the loop, keeping it
would recreate it on that edge on every round instead of once where it is
read. sqlite3's `reparentChildPages` recreated a returned zero after each
call in its loop.

## Tied operands and commutation

A two-address instruction's result takes its tied operand's register. Where
that operand dies, the result simply overwrites it; otherwise the allocator
copies the operand to a fresh register first. Before copying, it asks the
target's `can_commute()` whether the tied operand can trade places with
another, and does so when the other one holds the register the result
wants, or when the other one dies here and its register would suit the
result as it is. The target may offer several such trades for one
operation; the allocator takes the first that helps, trying one that brings
in the wanted register before the others (`_commutations()`). So the live
coefficient of a Horner step stays where it is and the dying partial sum is
overwritten. A multiply-add whose second factor dies as well could overwrite
that without a copy, but the sum would leave the register the loop carries
it in and need a copy on the back edge
(test/x86/regalloc/fma_carried_sum_asm.mi). Two operands holding the same
value never trade places: nothing would change but the last-use bookkeeping.

A tied operand that lives on also trades places with a rematerializable
operand that holds no register at the operation: the constant is rebuilt in
the result's register, where it dies, and the other value is read where it
is. Without the trade the allocator copied the value to the result's
register and rebuilt the constant beside it, one instruction more: zstd's
doubleFast hashes multiply a position that lives on by a 64-bit prime the
loop has no register for, `mov %rcx,%rdx; movabs $K,%r9; imul %r9,%rdx`
where `movabs $K,%rdx; imul %rcx,%rdx` does
(test/x86/regalloc/commute_rematerialized.mi). Last uses mark operands, so
the constant's marker moves with it, and the value read in place is pinned
while the result's register is chosen.

The same trade serves an operand that dies here but is only in its stack
slot, when the tied operand lives on: the value has to be reloaded anyway,
and reloaded into the result's register, it needs no copy either. n-body's
step after ThinLTO moves each position by `p + v * dt`, with `dt` folded as
the memory operand of an FMA and the position spilled across the round:
the `132` form tied to the velocity, which the back edge still passes on,
copied it on every round, where the `231` form tied to the position's
reload does not (test/x86/regalloc_loops/carried_homes.mi, `@move_bodies`).

The register a tied result wants is claimed as an untied result's is
(`_claim_desired()`): an old carried value in it moves to its own header
register, and occupants with a valid slot, or that a clobber evicts before
their next use anyway, are displaced, before the operand is copied or
reloaded there. Before, only untied results claimed it, and a tied reload
took whatever register was free, to be copied into the header register on
the back edge.

A value whose last use in its block is a tied operand hands its register
on, and the result perhaps on again: the chain keeps one register only if
none of its values must leave it. A definition, and a tied result choosing
whether to copy, therefore also avoid what the results along that chain
avoid (`_tied_chain_avoid_units()`, up to four ties). bigfib's limb
quotient comes out of MULX, is shifted and has the next two digits added;
the last sum lives past the next MULX, which reads RDX. RDX, vacated by the
MULX's own factor, looked free to the quotient, the chain followed it there,
and the sum had to leave it again for the next MULX and come back: two
copies a limb where llc makes one. Folding the same avoid sets into the
value-flow summaries instead made their fixpoint slow beyond use (a
compile of FreeBench fourinarow went from 10 seconds to minutes), so the
chain is followed where a register is chosen.

### Commutation and repeated reads

x86 lists the legal trades in `x86/instruction_lists.py`: integer `add`,
`and`, `or`, `xor`, `test` and `imul` of every width, scalar `addss`/`sd`
and `mulss`/`sd` (whose upper lanes only scalar values use, so nothing reads
what the swap changes there), comparisons as long as every flags user has a
condition for swapped operands, conditional moves with their condition
negated, and fused multiply-adds. Those of the `213` form first offer to swap
their two multiplicands, which keeps the opcode, so the tie can go to a dying
partial sum while the other factor, the `x*x` of a Horner chain, lives on;
then, like the `231` form, to switch between `213` and `231`, which moves the
tie from a multiplicand to the addend.

A tied result takes its dying operand's register even where a later use
prefers another, unless that use runs at least as often as the operation:
the copy that lands the result there runs every time the operation does.
Misc/pi's loop counts with `sbb`, and `printf` reads the total once, in
RSI, after the loop; copying the count into RSI and back on every round
served that single read. The same holds for a clobber: the operand's
register is given up only for a clobber inside the loop being allocated
(`_loop_local_clobbers()`, above), not for the call after it. Nor is it
given up for a call that clobbers every register of the class, as a SysV
call does all XMM registers: the result is spilled whichever register it
takes, and the copy moved it from one clobbered register to another
(`_survivor_exists()`).

A value an operation reads through its tied operand and another one, the
multiplicand of `x * x + c` or both inputs of `paddd %xmm0, %xmm0`, dies at
the tied operand: of the operands reading a value for the last time,
`_compute_last_uses()` marks a tied one, not the rightmost, unless its
result is early clobber. The operation reads all its operands before it
writes, so the result overwrites the value in place, as LLVM's
two-address pass does when the tied operand is a kill. The other class
operands read the register the result has just taken over
(`_resolve_operands()`); a fixed operand does if that is its register, and
otherwise gets a copy in its own.
Before, they kept the value alive past the operation and the tied operand
took a copy: TSVC s232's recurrence `x = x * x + b[i]` copied twice per
element, into the result and back to the carried register
(test/x86/regalloc/tied_repeated_operand.mi).

### Last uses and early clobbers

The last-use walk also records each value's last instruction read in
the block, including values live out. Allocation retires that entry
before folding the instruction. A reload fold can then query later
reads in the scheduled suffix by the original value.

A fixed early-clobber result reserves its register before the allocator
places inputs. If the register already holds a value, the allocator moves
or spills it and resolves the inputs from their new locations. A class
early-clobber result instead takes its register after the inputs are placed,
while even dying inputs still occupy theirs, and not in a register a
fixed result or a clobber of the operation writes: inline assembly around
`cpuid` writes `={dx}` beside an `=&r`, which, placed in RDX first, was
moved out of it by a copy in front of the asm (test/x86/regalloc/
early_clobber.ll). The other results come after the fixed ones, which
they neither claim nor share a clobbered register with. The lookahead
(`regalloc/flow.py`) records a fixed early-clobber result as a clobber
before the operation's reads, as it does a fixed input, so a value the
operation reads is not placed in that register in the first place: a
guarded divide's divisor, loaded just before, avoids RDX instead of being
copied out of it.

### Operands and results of inline assembly

A call writes its clobbers after it has read its operands, and returns its
results in them. Inline assembly, the other operation with `MI_CLOBBERS`,
may write a clobbered register at any point of its text, so neither an
input nor a result may sit in one, as llc keeps them out: `asm("..." :
"+r"(x) :: "rax")` with x arriving in RAX overwrote x before the text read
it. Only an operand or result whose constraint fixes it to a clobbered
register stays there (`"{rax},~{rax}"`), as llc accepts, and a class operand
may share the register of a fixed result, which is written after the
operands are read. The clobbers are the explicit mask, not the fixed
results that `clobbered_register_units()` adds to it.

`_allocate_operation()` therefore holds the explicit clobbers, but for the
registers of fixed operands and results, for the whole operation
(`_hold()`): a free register in them counts as assigned, one an operand
gives up meanwhile stays so, and eviction and `_claim_desired()` pass over
the occupied ones. Nothing the operation places lands there, neither a
reload, a copy, a tie's register nor a result, and a memory operand's
address registers are reloads like any other. A class operand found in a
clobbered register is copied out of it, as one found in an early fixed
tie's register is; the value itself, if it lives on, is stored or preserved
around the operation like any value crossing a clobber. A tied operand also
avoids the registers of the operation's fixed results, which would displace
its result: `"=r,={ax},0"` with the input in RAX gave the tie RAX and then
moved it out for the fixed result. Early-clobber class results hold the
fixed results' registers and the clobbers whether or not they are free,
where they held only the free ones and could claim an occupied fixed
register that the fixed result then took back with a copy in front of the
asm. A fixed operand reading the value whose register a tie handed over
reads the result's register, which the operation writes after its reads.
Asm that clobbers almost every register can leave no register for its
class operands; the allocator then fails as llc does: `NoRegisterError`
names the operation, and for inline assembly the target reports it as
refused input, in llc's words ("inline assembly requires more registers
than available", `InlineAsmRegistersError` in x86/inline_asm.py), which the
driver and the external backend print as an error. For any other operation
it stays an internal error. Calls, and functions
without inline assembly, take none of these paths. The MIR verifier rejects
an operand or result in the explicit clobbers of a non-call
(doc/mir_verify.md), and so does `--check-regalloc`.

## Reading a spilled operand from its slot

On x86 an inline assembly input marked as accepting memory can use a
spill slot at its declared read width. It goes through the same fold as
a call with extra operands. The replacement keeps the opcode, the state
chain and every result. Frame readiness takes the input's old position
so that all ties, address registers and other operands keep their numbers.
The value checker maps that position to a read of the slot. Stack contents
SSA sees a read, even though the opaque assembly may have other effects.
An ordinary indirect address carries no such promise. See doc/x86_isel.md,
"Inline assembly", for the selection and stack restrictions.

Before an operation is allocated, an operand whose value is only in its stack
slot, and which nothing after it in the block reads, is read from the slot by
the operation itself where the target has a memory form for it
(`_fold_reload()`, the target's `fold_reload` hook). A reload would take a
register for this one read, and maybe turn another value out of it. libfirm
folds reloads the same way after spilling, when a reload has one user in its
block (`check_for_memory_operands()`); LLVM's inline spiller folds at the uses
it spills around.

Targets may commute an operation and adapt its users to expose a memory
operand; the returned index mapping still refers to the original operands.
Tied operands do not fold, since the result takes their register, nor do
rematerializable values, which the allocator rebuilds instead. A value read
again later in the block is reloaded as before, so that the reads share the
register; reads in later blocks are not looked at, which makes this a
heuristic. The replacement keeps the operation's results, the values the
allocator already tracks, and its last-use operands carry over. On x86,
`RELOAD_FOLDS` lists the memory forms: scalar and packed arithmetic, integer
arithmetic and comparisons, `cmp` and `test` against an immediate, which
carries over, and multiply-adds, which read the addend in the `213` or `231`
form and a multiplicand in the `132` form, and an ordinary call's target,
`call *slot`, where the policy folds call target loads (doc/x86_isel.md,
"Folding loads"); not a tail jump, which runs after the epilogue has freed
the slot, nor an invoke, a terminator. A call reading its target from the
slot keeps its own state operand and result, and its argument registers,
frame readiness and fixed results, which its opcode does not declare, move
over with their constraints; the call exchange's position for the call moves
to the replacement (`ctx.call_positions`). The fold asserts that it carries
over every operand but the folded one and every result. A memory form reading more bytes
than the slot holds, a 64-bit one from a narrow value's 4-byte slot, is
declined; the x86 slot of a value that such an instruction reads keeps 8
bytes instead. An operand that names the low
part of a wider value reads the start of its slot: `testb $1, 24(%rsp)`
tests bit 0 of a spilled 64-bit value that a `trunc` to i1 left as it was.
Repeated operands may fold together when the value dies at this operation
and the target consumes every occurrence in the replacement. The target declines folding
only one occurrence and still reloading the others.
For example, x86 can read a self-test's two identical inputs with one
memory comparison against zero. A value still live on an outgoing edge keeps
its reload: folding would merely move the reload into a successor and can
disturb residency and spill-slot sharing. This does not change boundary
residency or sink an already allocated reload to its later user. After
allocation and edge reconciliation, `_fold_allocated_reloads()` revisits
local restores whose registers really were evicted before the next read:
the restored SSA value has just one reader. An adjacent untied reader can
then use the existing memory-form hook. Restricting this to adjacent pairs,
after deferred stores are emitted, keeps shared-slot contents unchanged
between the load and the reader. Restores with multiple readers, an edge
use, a tied input, or an intervening instruction keep their registers.
No eviction-distance estimate or new register assignment is needed. Where
another input of the reader has the register of one of its results, that
input dies there: the hook hears so, with the registers live after the
reader from a walk back over the block that takes every register as live at
its end. A LEA adding the restore to such an input becomes an addition from
the slot into that register, `addq 64(%rsp), %rbx`, if no flags live on
past it (x86 `_fold_lea()`); BLAKE2b's message words are read so. Elsewhere
the hook receives no dying inputs and every assigned register counts as
living on, so it cannot turn a non-destructive operation into a destructive
one.

## Reading a constant from memory

A rematerializable value is recreated, never reloaded, so the fold above
does not apply to it: an evicted constant came back as its own load in
front of the reader, `movups .Lconst(%rip), %xmm0` and `paddd %xmm0,
%xmm1`, where the reader can read the constant pool itself. LLVM's spiller
tries that first (`InlineSpiller::reMaterializeFor()` folds the load it
would rematerialize). Two places do it here, both through the target's
`fold_constant` hook, which builds the memory form reading what the
definition reads; x86 accepts loads of a whole constant pool entry, and
memory forms that read exactly the entry's width.

- **After allocation** (`_fold_allocated_constants()`), once dead code is
  gone, a rematerializable value with one untied reader in its block becomes
  that reader's memory operand. Deciding this while allocating went wrong
  where a successor wanted the constant in a register: each arm before a
  join folded its read, and every edge into the join recreated the constant
  instead (almabench's `planetpv`). Afterwards a recreation that also feeds
  an edge or another read has more than one use and stays. The contents of
  the pool never change, so the reader need not follow the definition at
  once, unlike a stack restore. This covers the copies the allocator makes
  in loops with calls, which clobber every XMM register.
- **Before allocation**, `carry_loop_invariants()` fills a loop's room with
  the invariants it reads most. A rematerializable one left out was live
  through the loop anyway and recreated on its back edge in every round; its
  reads in the loop now take their memory forms instead, so it leaves the
  loop, as LLVM's MachineLICM leaves a folded constant in a loop whose
  pressure is too high to hoist it. With `--no-carry-loop-invariants` this
  does not happen either.

Reads the target cannot fold keep the constant, and where it stays in a
register for the loop nothing changes: hoisting still saves the read in
every round where there is room for it. `--check-regalloc` takes the pool
read for the constant through `ValueFlowHooks.constant_read`
(doc/regalloc_check.md).

**Arguments on the stack.** An argument that arrives in memory is in the
same position as a constant in the pool: its incoming slot holds it for as
long as the function runs, since nothing writes there (no tail call passes
stack arguments, and only a memory argument's block has its address
taken). x86 selection loads it in the entry in the order of its memory
state all the same, which makes it an ordinary value: evicted, it is stored
into a slot of the function's own and reloaded from that. With
`cg_test.py --x86-stack-argument-homes` (`X86Policy.stack_argument_homes`,
off for now) the load depends on the frame alone, as a reload does. The
value is then rematerializable: placement moves the load to where the
argument is needed, the allocator recreates it from the incoming slot and
stores it nowhere, and both folds above read it in place, x86's
`fold_constant` also with fewer bits than the load, which reads the low
part. A call through a stack argument follows the same policy as a call
through a spill slot. Where the target disables memory calls, the allocator
loads the pointer from the incoming slot into a register.
LLVM gets the same from loads of immutable fixed stack objects
(`test/x86/calls/stack_argument_homes_asm.mi`, `cg.stack_argument_homes.t`).

## Recomputing instead of copying

A rematerializable value is executed again rather than reloaded, and where
its definition is no dearer than a register move it is executed again
rather than copied, too: every copy the allocator makes, for a tied or
fixed operand, to preserve a displaced value, on an edge or in a parallel
move, goes through `duplicate_value()`. The opcode trait `AS_CHEAP_AS_MOVE`
says which definitions qualify; x86 takes it with `REMATERIALIZABLE` from
LLVM's `isAsCheapAsAMove` and `isReMaterializable` flags. A recomputation
reads no register, so the original need not stay in its register up to the
copy, and nothing ties the two registers together. LLVM's register
coalescer does the same in `reMaterializeTrivialDef()`, in place of joining
a copy of such a definition.

A definition is rematerializable with extra results only if nothing reads
them, and, unless they are states, only if it has the `REMATERIALIZABLE`
trait: the target's `rematerialize` hook must then leave them out, because
they can be live where the clone goes. x86 recreates the flag-clobbering
`xor` zeroing, `MOV32r0`, as `movl $0`, as LLVM's
`X86InstrInfo::reMaterialize()` does when EFLAGS is live there; late
combine makes it an `xor` again where the flags are dead.

## Preserving a displaced value

Before spilling for a fixed-register input, result, or call clobber, the
allocator tries copying the value into a free compatible register. This also
breaks cycles in fixed-input permutations. The target's `copy_register_class`
hook describes where a copy can live, including for fixed incoming arguments;
the default disables this optimization. x86 permits GPR and XMM copies.

With `order_call_inputs` (AArch64), calls and tail jumps visit a fixed
input after the argument already
occupying its destination. This copies a chain from its free end, before
putting a constant or a reload into a register whose contents are still
needed. Independent inputs keep their order. A cycle whose displaced value
dies at this instruction may use a free caller-saved register until the
read. It needs neither a register surviving the call nor an exchange. If
the value already has a valid slot, keep the reload instead.

A copy that must survive the instruction excludes reserved register units, the
instruction's clobbers and results, and all its input locations. Dead operands
and unused results still exclude registers, even if allocation has already
removed them from its live set. A live call argument therefore keeps its
argument register while a separate copy survives the call. Lookahead prefers
destinations that also avoid later clobbers.

A copy costs one block-frequency-weighted instruction and must be cheaper
than the estimated store and restore. This comparison includes the cost of an
imminent clobber, although eviction ranking discounts that same cost when
choosing which value to evict early. Rematerializable values keep their usual
fallback. Prefer a free surviving register. Preservation does not evict an
occupied register: otherwise it can exchange a spill/restore of the threatened
value for a spill/restore of the occupant and add copies into and out of the
borrowed register. A distant next use does not make that extra memory traffic
free. If no compatible register is free, spill the threatened value; ordinary
register allocation can still evict values when an instruction needs room.
The exchange of the next section is the exception at calls.

The first preservation point records both its position and the SSA definition
whose register held the value there. No slot or store is required yet. If
later pressure forces a spill, deferred placement can store that representative
before the copy. A value inherited from another block may already be a copy
or reload; the store must read that definition, not its original register.
Dead-code elimination removes unused preservation chains after stores are
placed. There is no recursive relocation search or cascading eviction.

## Exchanging a caller's value at a call

A value read after several calls, which arrives in a caller-saved register,
finds no free surviving register at the first call where the callee-saved
registers all still hold the caller's values. Those values only wait for the
return. The value is then stored before the first call and reloaded after
each, where llc saves a callee-saved register once and keeps the value
there. Preservation therefore turns out such an entry value
(`_waits_for_return()`) at a call where that pays:
`_exchange_entry_value()` spills the entry value and copies the threatened
value into its register.

**What the exchange is weighed against.** Spilling the value costs its store
and one reload after each call of this block, from this call on, that it is
read after before the next call comes, and only the reloads that the
register saves: a reload that folds into its reader is an operand either
way, and one into a fixed or tied operand or an edge's destination becomes
a copy from the callee-saved register. Each counted reload runs as often as
the first read on each path after the call that needs the value in a
register (target hook `folds_reload`), so a read on a path that seldom
follows the call counts little. Calls of later blocks do not count: not
every path through the call runs them. `_call_reloads()` finds those calls
and reads once per function with a backward pass over the reads before a
call, edge operands included, and records them by block and, within the
block, by value, from the last call to the first: a query reads the records
of one value in its own block, and none of the value's other calls, however
many there are. Every call has its position there (`ctx.call_positions`),
which the exchange asserts: an operation that replaces a call during the
walk, such as a call reading its target from a stack slot
(`_fold_operand_reload()`), takes over the call's position. It also records the dominator tree for the pricing, and the
blocks that a call follows, by one walk back from the blocks with calls, for
the [join rules](regalloc_entries.md#ordinary-joins). The experiment that counts later blocks' calls also gets, for
each block, the set of blocks reachable from it: quadratic in time and memory,
so only for it. The exchange costs the copy at this block's weight, and the
entry value's save and restore at the weight of the block the save lands in,
its store only if the value has no valid slot yet.
`_save_block()` takes that block as the nearest common dominator of this
block and the entry value's other spill points, and above the outermost loop
around it, since stores go above their points and shrink-wrapping keeps the
frame setup out of loops. That loop comes from a table over the loop tree
(`outermost_loops()`), filled from the root down once per function, as every
query would otherwise climb the whole nest. A tie goes to the exchange. Of the
registers that pay, the first in the class's order goes, the order in which
free registers are taken: on x86 that leaves RBP and R13, which need a
displacement byte as address bases, for last. The experiment `call-exchange`
counts the reloads after every later call reachable from this one, whatever
reads the value, as the first version of the exchange did.

**Joins.** After an exchange on one path, a join would otherwise restore the
entry value from whichever predecessor brings it in its register, and the
exchange would be undone before the calls after the join. `_entry_state()`
therefore takes an entry value in memory at a join outside
loops with a call in or after it, when the edges bringing it in memory are
at least as frequent as those bringing it in its register
(`_exchanged_on_entry()`). The other edges then store it. Without a later
call, restoring it on the edges that bring it in memory is cheaper and keeps
the save off the paths that have no call.

**What it trades.** An exchange replaces stack stores and reloads with a
copy, a push and a pop: fewer bytes, but more instructions wherever the
value's reloads would not have run as often as the function's frame setup.
The weights come from static branch probabilities, and the reload count
counts every reachable call once, not per path, so the benefit is an
overestimate where the calls lie on alternative paths. The exchange is also
decided at the call, greedily: the callee-saved register it hands out is no
longer free for a later, hotter value, which then spills instead. And a
different register changes encodings, an RBP or R13 base or a REX prefix.
The measurements, with the regression ledger, are in `doc/benchmark_log.md`;
the experiment stays off.
