# Eviction and recreation costs

When several registers are legal, which occupant should give way?
`regalloc/costs.py` prices the store once and discounts the cost of
getting the value back by the distance to its next use. See
[loop entry](regalloc_entries.md#choosing-loop-entry-values) for the
separate decision of what to carry into a loop.

[Allocation overview](regalloc.md) · [Debugging a decision](regalloc.md#debugging-a-decision)

## Ranking victims

The lookahead weighs a value's next use by the hottest of the first uses on
the paths ahead, not by the nearest: losing the register costs a restore
before each of them. A loop invariant read right away by a rare case and on
every round by the loop's header is hot; weighed by the nearest use,
SQLite's interpreter gave up `db`'s callee-saved register to a value the
dispatch needs for one call and reloaded `db` on every back edge.

Victims that face an inevitable clobber are preferred. Within a loop, values
defined outside it and never read in it yield before values the loop uses.
Other choices are ranked by a cost in two parts: the store in full, since it
is paid once whatever comes next, and the restores divided by the number of
instructions to the next use, as LLVM divides a live range's spill weight by
its size. A nearer use wants the register back sooner and makes another
eviction follow; a store, by contrast, is paid at the eviction, on every
round when that is in a loop, however far off the next use is. An existing
valid stack copy removes the store cost. The distance counts instructions
only, not the penalty the lookahead adds for each loop exit on the way:
divided by that, every value read next in a hot loop behind an exit looks
free to restore, and the choice among them in a cold block in front of the
loop becomes arbitrary.

Ranking by the whole cost, with the distance only breaking ties, is what the
allocator did before. It makes a value that
has been reloaded once, and so has a stack copy, the cheapest victim of
every later eviction, however soon it is needed: it is turned out, reloaded
at its next read and turned out again. Dividing all of the cost by the
distance instead spreads the store thin and turns out values whose store
runs every round. doc/regalloc_ideas.md has the evidence and the variants
that were measured.

A value that only waits for the return, the caller's value in a
callee-saved register, pays its store at the entry's frequency even where
the evicting block is colder: every path to a return needs its slot, so the
save lands on the hot paths into the function. Its restores are spread like
any other value's; counted in full they would put it on another scale than
the values it competes with.

## Rebuilding a value

Rematerializable constants need only recreation, and their recreation is
divided by the distance like a restore, its loop weight included.
They are instructions with one register result and no operand but the
ARBITRARY state, whose other results are states nobody reads: immediates,
constant addresses, and loads from the constant pool.
With `keep_long_recreations`, charge two units at the block weight
in addition to that distance term for a long recipe defined here and
read again before the block ends. Eviction commits to that recreation
even if the read is far away. Otherwise a sequence of widely spaced
reads can rebuild the same address every time rather than save one
preserved register. The price is finite and the recipe can still lose
its register. An intervening clobber still makes eviction free in
`_evict_register`, before this cost is considered.

The initial target-neutral weights are one for rematerialization and two each
for a store and reload, multiplied by block-frequency estimates. Callee-save
entry values participate as ordinary live values, so preserving a new physical
register is not implicitly free. Copy savings enter through register votes;
this is not a complete instruction-cost optimizer.

## The cost of keeping a loop invariant

Rematerializable invariants also have a register obligation at loop headers:
losing their original register can require recreation on each backedge even
when the next instruction use is conditional. Only a loop that reads the
constant where it can save the recreation creates that obligation.
By default any ordinary read counts. With `release_sparse_recipes`,
when peak demand exceeds the bank's capacity, a recipe with eligible
reads on average fewer than once every four rounds gives up that
obligation. Summing read weights lets several rare switch arms
together justify a register. When the bank has room, keep even a
sparsely read ordinary operand. Carried block arguments have no recipe
and still count any ordinary read. Fixed and tied reads alone of long
recipes must meet the frequency threshold even when there is room.
For long recipes even a copy can save instructions (see [Keeping
expensive recipes across calls](#keeping-expensive-recipes-across-calls)).
For single-instruction recipes the following rule applies.
A read in a fixed register, a tied read the instruction overwrites, and an
edge operand feeding a block argument need a copy anyway. Recreating the
constant there costs no more instructions. In bytes it can: x86's 64-bit
immediates take a ten-byte `movabs` where a copy takes three, so a tied
read of one counts as a read in place (the target's `copy_cheaper`) where
the loop has a register for it: where its peak demand, less the values
that live through the outermost loop around it unread, fits the bank
(`_has_room()`). Those give up their registers for a store before that loop
and a reload after, at most: the callee-saved registers, pushed and popped
once per call, and constants of later code, such as the primes XXH64 uses
only for its last bytes. A value an outer loop reads does not count as
passing, since spilling it costs a reload per outer iteration. A byte
saving is not worth a spill: it trades no instruction for an instruction,
often in an outer loop, as in SIBsim4's `link_msps`. XXH64's loop multiplies four words by PRIME64_2, each
`imul` overwriting it; the loop copies it from a register four times a round
instead of rebuilding it, while `best_row`'s inner loop, which needs every
register, rebuilds it (test/x86/regalloc/xxh64_rounds_asm.mi). Loop-entry
pressure budgets limit how many constants can remain in registers alongside
the other live-through values. The loop tree's block intervals
test whether a definition or read is inside a loop. Each loop combines its
direct blocks and children's clobber and pressure summaries, and checks the
header's incoming edges once the non-header entry test passes.
Their estimated recreation cost
includes the header frequency. When it exceeds four times their definition
frequency (the initial store/reload cost scale), they prefer registers that
survive clobbers. At their definition, victim selection considers the loop
they will enter, so successive constants do not evict each other while other
registers hold values the loop never reads. This is a heuristic; preserving
constants can add saves and restores outside the loop, and pressure can still
force recreation.

## Keeping expensive recipes across calls

A target can opt in with `keep_long_recreations` and identify values
with `long_recreation`. For a value with at least three uses,
`_prepare_address_recreations()` walks forward and counts the reads
separated by calls, weighted by block frequency. Several reads between
calls share one recreation. A surviving register is worth asking for
once the saved recreations weigh at least twice the entry frequency,
enough to cover saving and restoring the register. A long recipe counts
as one saving because copying the value into an argument register still
costs a move. Pricing each instruction beyond that copy separately gave
the same decisions at calls.

`_keeps_address()` asks for a surviving register only if one is free or
still holds the untouched value of the caller. This is a preference at
the definition. Later users can still evict the value.

With `release_sparse_recipes`, a fixed argument read in a loop can
also save instructions by copying
a long recipe from a register. Include it in the combined read weight
in `_reads_in_place()` with the same threshold. Otherwise
every cold arm of a switch could claim a register for the entire loop.

## Cost of the analysis

Slot sharing accounts for much of the saving in high-pressure code.
Lookahead caches events and slot-interference sets, so profile memory
use on large functions and allocation time on small inputs. See the
[benchmark log](benchmark_log.md) for measurements.

## Experiment switches

`call-exchange` prices the exchange of a caller's
value at a call by every later call reachable from it ([call exchange](regalloc_operations.md#exchanging-a-callers-value-at-a-call)); `join-drops-slot` leaves out the stack copy a
join keeps to save the stores of a loop's back edges, and
`join-slot-whole-chain` prices every join the argument feeds rather than
only those whose value reaches the back edge that the copy serves (both
[shared phi spill slots](regalloc_spills.md#shared-phi-spill-slots)). `dispatch-keeps-rare-reads` also fills the
registers of a dispatch with values few of its successors read;
`dispatch-counts-any-read` counts a successor whole for a read on any of its
paths, `dispatch-keeps-recipes` lets values with a recipe compete for a
dispatch's registers, and `dispatch-nearest-reader` judges an argument of a
dispatch by its nearest reader ("Choosing locations").
`defer-guarded-recipes` leaves a rematerializable value out of a loop header
where a rare successor dominates its reads (doc/regalloc_ideas.md, "Guarded
rematerialization at loop headers"). `join-hint-any-edge` withholds a loop
header's register from the join in front of it wherever another argument
arrives in it on any edge ("Choosing locations"). `entry-admits-unread`
gives an argument a loop header does not read a register while one is free,
also where the header block needs them all itself; `entry-unread-to-memory`
is a proposal that sends such an argument to memory without trying a dormant
resident's register first (both [loop entry](regalloc_entries.md#choosing-loop-entry-values)).
`entry-takes-clobbered` lets a value living through a loop take a free
register the loop clobbers before its next read, as before, also where its
slot is filled or it is a recipe arriving elsewhere (same section).
`unread-out-first` turns out, at the top of a block outside loops whose own
demand leaves no room for the values living through it unread, enough of
those values (with a recipe or a stack copy first, then those needed latest)
before its instructions evict values they read (`_turn_out_unread()`). It
answers OpenSSL's ECDH under PGO, whose inlined field squaring reloaded its
two limb pointers five times each while values it never reads kept their
registers, but it moves zstd's and zlib's decoders the other way; ranking
those values first at each eviction instead of turning them out kept less of
the gain and lost elsewhere (doc/benchmark_log.md, 2026-11-18).

`keep-addresses` tries to keep a symbol address across calls even when
that displaces a live value. In a large function the spill can cost more
than the recreations saved (doc/benchmark_log.md, 2026-11-29). The
experiment remains available with its original eviction policy.
