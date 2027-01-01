# AArch64 load and store pairs

`aarch64/pairs.py` joins two LDR or two STR into one LDP or STP. It runs
after frame lowering and before block merging, like llc's load and store
optimizer, which also runs after allocation; llc's scheduler only brings
candidates together.

## Why after frame lowering

Every offset is final there: spill slots, locals, outgoing arguments and
memory reached through a pointer go through the same code. The state
operands are still in the MIR, so whether an access between the two may
alias is as easy to ask as before allocation, and allocation has already
decided the registers, so a pair never constrains it. What the pass cannot
reach is two candidates the scheduler placed too far apart or across an
access that may alias; bringing those together would be a scheduler hook,
shared code and a separate decision.

## Candidates

Two loads or two stores of four, eight or sixteen bytes (LDR, LDUR, STR,
STUR of W, X or Q), off the same base value, at adjacent offsets whose lower one the
pair reaches: a signed seven-bit multiple of the width, -512 to 504 bytes
for X, -256 to 252 for W and -1024 to 1008 for Q. Two sign-extending word loads (LDRSW or
LDURSW) take LDPSW with X results and the W displacement range, also
with writeback. Never pair one with a zero-extending load.
The same base value means the base register is
not written between them. Neither may be volatile. Acquire and
release operations have their own opcodes and never pair. A pair of
loads needs two different registers. The search from each access looks
at most 20 instructions ahead, llc's default.

Unordered and monotonic loads and stores use ordinary LDR and STR. Each
naturally aligned word of an LDP or STP is a separate single-copy atomic
access. Monotonic ordering does not require an order across different
locations. The state chain keeps operations on overlapping locations
ordered. LLVM's load/store optimizer excludes monotonic accesses with
`hasOrderedMemoryRef`. Here they may also take writeback, which leaves
the transfer in place at the same address and width.

Saves and restores of frame lowering are left alone: they touch the save
area, which nothing else accesses, so an access overlapping a slot of the
save area off SP is no candidate. Their pairs and write-back forms are
already what llc writes, and the unwind rows describe them.

## Which partner

An access may have a neighbour on either side. Taking the first one met
in instruction order can split a run: four reloads of neighbouring slots
at 8, 16, 0 and 24 pair the middle two and leave 0 and 24 single.
`_run_partner()` collects the unpaired accesses of the same kind and
base within the search distance, finds the start of the run the access
stands in and prefers the partner that keeps pairs aligned to that
start, (0, 8) and (16, 24) here; where that partner fails a check below,
the others follow in instruction order. A run of odd length leaves its
last access single. For stores the preferred partner may come later,
so the pair waits for its data; keeping the earlier partner wherever
that happens, or only where the data is computed between, gave up most
of what runs of stores gain, and the rare cost seen was a pair shape
that differs between two blocks whose tails were merged otherwise.

## Between the two

The pair takes the place of the first access, with the second moved up,
or of the second, with the first moved down.

- Memory: every access between must stay apart from both. A load of any
  addressing form never conflicts with two loads, unless it is volatile
  or chained in state to them: relaxed atomic loads are plain LDR, and
  only their state chain orders them, so a load whose state follows the
  first, or that the second's state follows, stays where it is. Acquiring
  loads are other instructions and conflict. An access off the same base
  at other bytes never conflicts, and neither does a non-volatile load
  from the function's private constant pool between two stores: no
  store writes it and its state is arbitrary. A plain load or store
  through another pointer that no state orders against the two, neither
  following the first's state nor followed by the second's, stays
  between as well: memory disambiguation before selection left their
  states apart because the accesses are disjoint, and that holds after
  selection, where addresses and alias metadata are gone. It must not be
  volatile, and not both it and the pair off SP or X29: spill stores and
  reloads all follow the frame setup rather than each other, so state
  says nothing between two frame accesses. This test is enough because
  spill slots are colored only among themselves, never into the space of
  a local that is read through a register, and two locals sharing a place
  are kept in order by their lifetime markers, which are barriers to
  every chain: whoever lets spills and locals share storage has to extend
  the test to every access of such a local. Anything else with a state
  operand or result (a call, a barrier, an atomic, an access through
  another pointer ordered against the two) ends the search for that
  pair.
- Registers: a load moved up must find its result register neither read
  nor written between, and a load moved down must have no reader between
  and its register untouched as well. A store moved up needs its data
  defined before the first; a store moved down needs its data register
  not written between.
- State: moved up, the pair takes the first's state; what read the
  first's state follows the pair, and the second's readers follow the
  pair joined with the second's own state, which keeps whatever lay
  between ordered before them; if the second followed a state from before
  the first on another chain, the pair follows that state too. Moved down,
  readers of the first's state up to the second take the first's input instead, and the pair takes the
  join of both inputs.

## Neighbours before allocation

The scheduler puts each load next to its reader, and the allocator may
then give the next load the register just read, so two loads at adjacent
offsets end up with a reader of the first between them and a register
in the way. Stores meet the mirror image: each computed value is stored
right after its definition, the allocator gives the next value the
register the store just read, and the two stores have that definition
between them, as in an unrolled loop that stores a quotient per
iteration. `neighbour_key()` names loads and stores that would pair, by
base value, pair opcode and, for loads, state, with offset and width, and
the scheduler brings them together where the pressure estimate allows:
for stores, the first moves down to the second past what computes the
second's data, which then holds a register of its own. Stores follow
each other in state, so a store's group leaves the state out (doc/scheduling.md, "Neighbours without
an edge"). The GPR bank it passes for this budget is not used by the walk
itself. Passing it to the whole scheduling as well, as x86 does (the
loop-carried reader rule and the pressure scheduler), was measured on the
corpus in executed instructions and lost in all (+0.12%): loops such as a
matrix multiply then load everything before the multiplies. AArch64 does
without it until the scheduler's front-loading in such loops is cured.

## Constants for store pairs

Neighbouring Q stores of pool constants, each loaded right before its
store, all get the same register from the allocator: each value lives
from its load to its store only. The second load then writes the
register between the two stores and they cannot pair. Before pairing,
`_spread_constant_stores()` gives the second of two such constants a
caller-saved Q register that nothing reads or writes between its load
and its store (a call clobbers it) and that is dead after the store
(post-allocation liveness), so the pair forms as llc's: two loads, then
STP Q. The same holds for an integer constant of one instruction (MOVZ,
MOVN, ORR of the zero register) stored next to another value: the
allocator builds it in the register the first store just read, and it
gets one of X9 to X15 instead. This is done after allocation rather than
as an order before it, because only then is it known which register is
free, and it changes nothing else. When the scheduler has placed many
constant loads far ahead of their stores, every Q register is busy and
no pair forms; that needs the loads placed next to their stores.

## Far neighbours

A pair reaches 64 registers either way of its base, 256 bytes for W,
and the single accesses reach much further: the fields of a large
structure stay single there. After pairing, `_rebase_far_pairs()` finds
the neighbours that every check of the pass but the range lets pair,
with the same dry run, and gives those of one base whose low offsets lie
within one pair's reach an ADD of a free caller-saved register (X9 to
X15, free from the ADD to the last access and dead after it, as for the
constants above) to the old base, at a multiple of sixteen that one
immediate encodes; then the block pairs again. It takes at least two
pairs: each saves an instruction and the ADD costs one. An access off
the new base and one off the old stay comparable: both bases are traced
through ADD immediates to one root (`_rooted()`), for the overlap test
and for the rule that two frame accesses are checked.

Before any ADD, far neighbours off SP that a pair off the frame pointer
reaches move onto it (`_rebase_to_fp()`), as llc addresses the top of a
frame: the frame record lies above the locals, so X29 reaches the upper
512 bytes of them with a pair and costs no instruction. It needs a frame
record set up in the entry block and a constant distance from SP: no
dynamic allocation, which addresses the fixed frame off X29 already, and
no object aligned over 16. An access moved but left unpaired goes back
onto SP, whose unsigned form reaches it. FP is traced through its ADD to
SP (`_rooted()`), so accesses off either base stay comparable.

## Left out

Pairs of 16-byte vector registers and struct copies wait for vector
registers. LDPSW, sign-extending pairs, and pairs whose candidates lie
beyond the search distance or across an access ordered against them
are not formed; a single far pair keeps its two accesses.

Alias facts carried past selection would let about 140 more pairs form
over the corpus (most blocked pairs may really alias), too few to count
again.

Zeroing used call registers (`zero-call-used-regs`) is refused on
AArch64. Whoever adds it has to lower it after pairing: the constants
for store pairs may take X9 to X15 or a Q register anew there.

## Updating the base register

After placement and before scheduling, bring an imm9 pointer update back
from the loop latch to a dominating block in the same innermost loop.
The old pointer must feed only that update and a nonvolatile transfer
at offset zero in the dominating block. The new pointer must feed only
the back edge for the same argument. This trades the live range of the
old pointer for that of the new one. Scheduling and allocation still
decide whether the late pass can fold the update.

After pairing, fold an in-place 64-bit ADD or SUB immediate into a
single transfer or pair. With an update after it, offset zero means
post-indexing and an offset equal to the update means pre-indexing.
An earlier update whose result feeds the transfer at offset zero gives
pre-indexing too. Use the instruction's own displacement check. Singles
take signed nine-bit byte offsets. Pairs take a signed seven-bit offset
in units of one register, four or eight bytes.
Leave symbols, volatile transfers and flag-setting arithmetic alone.

Search up to 20 instructions either way in the block. The first read,
definition or clobber of the base in each direction ends the search.
Only an update of that exact SSA value in the same register qualifies.
Each data register must be disjoint from the base even when encoded as W,
since overlap with writeback is unpredictable. Exclude SP, FP and LR
to keep the frame and return address rules unchanged.

Only the base update moves. The access keeps its operands for data and
state and its original results. The update's result becomes its first
result, tied to the base and early-clobber. Detach updates during the
bounded walk and compact the operation list once per changed block.
