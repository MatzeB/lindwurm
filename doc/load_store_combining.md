# Combining loads and stores

Narrow accesses to adjacent bytes that one wide access can replace: what
the backend combines, what LLVM combines, which variants occur in practice
and in what order they are worth doing, and how the combination of halves
computed apart works. The measurements behind the ranking are in
doc/benchmark_log.md, "load and store combining survey".

## What exists

Except where a bullet says otherwise, these run on generic MIR within
`rewrite_generic_mir`, after GEP expansion and before scalar legalization,
using widths supplied by the target.

- **Byte compositions** (`isel/byte_combine.py`, doc/isel.md "Combining
  byte accesses"): an OR/ADD tree of zero-extended loads, shifted by multiples
  of eight, that tiles 2, 4 or 8 bytes becomes one load, with a byte swap
  for the reversed order. Every leaf must tile a distinct complete byte
  field; this also proves that additions cannot carry into another field.
  Overlaps, holes, volatile accesses and unsupported access widths are rejected.
  `hash_byte_composition.mi` protects the original unaligned hash-style
  reconstruction and its additive spelling without benchmark-source inputs.
  Stores of the byte slices of one integer become
  one store. A complete vector built from the slices of one integer is a
  bitcast.
- **Constant stores** (`isel/store_merging.py`, doc/isel.md "Store
  merging", and "Runs of constant stores" below): the stores of constants
  in a block's run of stores, sorted by address, become stores of 2, 4 or
  8 bytes, or of a vector with zero or repeated bytes, across stores
  that the alias query separates.
- **Vector windows** (`isel/load_window.py`): a lane-zero scalar inserted
  into a shifted vector load rereads the window from the scalar's address.
- **Halves computed apart** (`isel/combined_halves.py`, below): the two
  halves of a word, each loaded and run through the same bitwise
  operations, become the operations on words; also zero tests of the
  halves' join, and small vectors loaded only for their integer bits.
- **In x86 selection and combining**, where loads read bits: the zero test
  of two halves one of which is frozen becomes one `cmp` of the word
  (x86/isel/__init__.py, `_isel_halves_test()`), and a small vector copied
  and also moved to a general register is copied through that register
  (x86/combine.py, `_combine_xmm_copy()`).
- **Field copies** (`isel/store_merging.py`, `merge_field_copies()`): two
  adjacent fields of one type, each loaded and stored on its own, become a
  copy of one vector of both.
- **Memory queries** (`isel/memory_disambiguate.py`,
  doc/memory_disambiguation.md): the one alias query and the proof that a
  load's bytes are unchanged at a later state, which the combines across
  intervening stores use.
- **Wide vector memory** (doc/x86_vectors.md, "Wide vectors") splits wide
  vector accesses into pieces the registers hold. It goes the other way and
  never merges.

## What LLVM does

The middle end has already combined what it could when the backend sees
the IR: AggressiveInstCombine's `foldConsecutiveLoads` turns OR trees of
zero-extended adjacent loads into one load, and MergeICmps turns chains of
equality comparisons of adjacent fields into `memcmp`, which the backend
expands into wide compares. What reaches the backend is what those passes
could not prove or did not recognize.

SelectionDAG then combines:

- `MatchLoadCombine` (DAGCombiner's `visitOR`): OR trees of zero-extended,
  shifted loads into one load, with BSWAP for the reversed order, the
  counterpart of our byte compositions.
- `mergeTruncStores`: stores of truncations of one value into one store,
  with BSWAP or a rotate for swapped orders. Our store side takes byte
  slices only.
- `MergeConsecutiveStores`: runs of stores off one base, sorted by offset
  within the block's chain and across loads that alias analysis separates.
  Stores of constants become one integer store, or a vector store for
  16 bytes and more (a zeroed XMM register). Stores of values loaded from
  consecutive addresses become one wide load and store, and stores of
  extracted vector lanes become a vector store.
- Hoisting a logic operation through the hands of its operands
  (`hoistLogicOpWithSameOpcodeHands`, the extension and shift folds of
  `visitZERO_EXTEND`/`visitSHL`): `~lo` and `~hi` move out of the join of
  two halves, and the join of two loads that remains is a load combine.
  That is why llc loads a complemented two-field struct as one word. Two
  halves that each AND two loads keep their four loads: LLVM has no rule
  that pairs the operands of the halves.

combinespec inventories InstCombine and InstructionSimplify, and has
since captured the generic rules here as backend families of their own
(`combine.load.halves`, `combine.load.half-test`,
`combine.load.vector-as-integer`); see "Open questions" for the rest.

## Finding the variants

Each candidate pattern was counted in the IR of a complete llvm-test-suite
round (the shared `-O3` IR of every workload), and each function carrying
one was weighted by the instructions it executed under both compilers. The
round's assemblies were also scanned for executed pairs of adjacent
same-size accesses. That scan cannot attribute differences by itself: most
of the pairs it finds in one compiler and not the other come from a
different schedule or a different base register, not from a merge. So every
family was checked by reading the matching assembly of both compilers.

## Ranked variants

In order of executed instructions to gain in that round, most first.

1. **Halves joined from the same bitwise tree** over adjacent loads, as
   SROA leaves a struct of two words that is returned in one register.
   Rare statically, but one such accessor was among the hottest functions
   of its program. Implemented, `R_COMBINE_HALVES`. Where each half combines
   two loads, the result beats llc, which keeps both halves.
2. **A small vector loaded for its integer bits** and stored as it was, a
   struct copy returning the copied value: it went to an XMM register and
   was moved out. Implemented in x86 combining, since generic MIR may not
   store the integer in place of the vector ("Vectors loaded for their
   bits"); `R_LOAD_VECTOR_AS_INTEGER` takes the form without stores.
3. **The halves' zero test** `lo != 0 || hi != 0`. The plain join
   `(lo | hi) != 0` and its relatives are implemented, `R_COMBINE_HALF_TEST`.
   They are the form that recurs across programs: tests of two adjacent
   flag bytes or two counter words, each worth little alone.
   The select form, which `combine.icmp.merge-bit-tests` turns into
   `(lo | freeze hi) != 0`, cannot become a word load in generic MIR: a
   load of the word is poison when either half is, while the frozen form
   is defined whenever `lo` is nonzero, and freezing the word does not keep
   that answer. Implemented in x86 selection, where loads produce bits
   ("Half tests in selection").
4. **Constant stores in offset order.** LLVM sorts a block's stores by
   offset and merges across stores to other offsets: two null pointers 8
   bytes apart become one 16-byte store of a zeroed XMM register, and two
   byte constants an `i16` store, even with a store between them in program
   order. Measured over the whole round, our constant stores were about at
   par with llc's, so this is a minor, scattered gain (object
   initialization in lua and sqlite). Implemented ("Runs of constant
   stores").
5. **Copies of adjacent fields**, load and store interleaved. They are
   frequent statically, but llc leaves the sampled ones apart as well:
   merging them moves a load above a store, which needs the store proved
   disjoint. Implemented as vector copies ("Copies of adjacent fields").
6. **Wider slices of one value stored** (`i16` halves of an `i32`, `i32`
   halves of an `i64`): `mergeTruncStores` takes them, our store side only
   bytes. Rare, and in cold code.
7. **Swapped or separated halves** (`hi` at the lower address, a gap
   between the fields) are not adjacent words in the layout's order. llc
   leaves them too; a swapped pair would need a rotate.

## Halves computed apart

`combine_halves()` (`R_COMBINE_HALVES`, on OR and ADD) matches the join
`zext lo | zext hi << w` of two `w`-bit halves of a `2w`-bit word, `w` being
8, 16 or 32 bits. ADD is the same join, because the halves are disjoint.
`lo` and `hi` are then matched as a pair:

- two constants: the constant word;
- `trunc x` and `trunc (x >> w)` of one word `x`: `x`;
- two loads: the word's load (below);
- the same AND, OR or XOR of two pairs, the high half's operands taken in
  either order: that operation on the two words.

The match collects a plan and changes nothing; only a complete plan with
at least one pair of loads is built. Without a load there is no access to
combine, and the arithmetic is left to the rules for it. Every node of
either half has no user outside its half, and the match stops after a
fixed number of nodes. A half that is also used on its own stays apart:
combining it would keep the narrow computation and add the wide one.

`combine_half_test()` (`R_COMBINE_HALF_TEST`, on ICmp) matches `j == 0` and
`j != 0` for `j = a | b`, and `j == -1` and `j != -1` for `j = a & b`. Each
holds for the word made of `a` and `b`, in either role, as it does for the
pair, so the comparison tests the word.

### The word's load

The two loads are neither volatile nor atomic, lie in the join's block, and
read the low and the high half: the high half's address is `w/8` bytes
above the low half's in a little-endian layout, below it in a big-endian
one. The address comparison is `address_difference()` of the memory
queries. The word's load reads the lower address, with that load's
alignment. It is unaligned where the fields are, which the target's
`combine_access_bytes` allows.

Two loads of one state read the word at that state, and both state
outputs become the word load's. Loads of different states need two proofs.
The earlier load's bytes must be unchanged at the later load's state
(`load_unchanged_at()`, which crosses reads and disjoint stores). And the
earlier load's state output must lead there alone, each state on the way
read by one operation. The word is then read at the later state; the later
load's output becomes the word load's, and the earlier load's output is
bypassed. The second proof is what makes the bypass sound: a write ordered
after the earlier load on another path would otherwise lose its order
against the word's load, which reads the bytes later than the earlier load
did.

The word load's address may not depend on the loads it replaces, as it
could through a load of the later state, whose output the word's load
takes over. The state it reads is the later load's input, which the old
loads only read. The new operations copy no attributes from the join:
`disjoint` on the word's OR would make it an ADD.

### Vectors loaded for their bits

`load_vector_as_integer()` (`R_LOAD_VECTOR_AS_INTEGER`, on BitCast) loads a
vector of 2, 4 or 8 bytes as the integer of its size, where every user of
the vector load is a bitcast to that integer. The bitcasts become the
integer, and the load keeps its address, alignment and state. The rule is
a target's choice, which x86 lists, because it prefers integer registers
for the bits; combinespec's `combine.load.operation-type` is its
single-user form.

A store of the vector keeps the vector load. LLVM gives each lane of a
loaded vector the value of its bytes, so a vector loaded from memory that
holds `<1, poison>` (a field written, its neighbour not) stores the 1 back.
The integer of those bytes is poison as a whole, and storing it makes both
bytes poison. combinespec's Alive2 run of the rule found exactly that: the
store is right only for a loaded value known to be neither undef nor
poison (`!noundef`), which generic MIR does not record for loads.

Machine registers hold bits, so x86 does the copy after selection
instead: `_combine_xmm_copy()` (x86/combine.py) turns an XMM load of 8 or
4 bytes (`movsd`, `movss`) whose only users are stores of the register
and moves to a general register into a general-register load, whose value
the stores store and the moves become. A copy without such a move stays
in XMM, where it costs the same.

## Half tests in selection

`_isel_halves_test()` (x86/isel/__init__.py, from `_select_icmp_flags()`)
selects `(a | b) == 0`, `(a | b) != 0`, `(a & b) == -1` and
`(a & b) != -1`, `a` and `b` the two halves of a word in memory, each a
load or a freeze of one, as `cmp $0` or `cmp $-1` of the word. Which half
lies lower does not matter, as the test asks the same of both. The loads
are ordinary, read one state and fold into the `cmp` as each would alone,
across the same effects; the OR or AND and any freeze have no other user.

The condition that makes it sound is where it happens. A machine read of
memory gives bits, never poison, and for each half they are one of the
values its load or its freeze may give. If `a` is defined, the word test
answers as the original: true where `a` is nonzero, else whatever the
bits of `b` say, one value `freeze b` may take. If `a` is poison, so is the
original comparison, and any answer is right. The same reasoning fails in
generic MIR, which keeps LLVM's values: there a word load would be poison
when `b` alone is, and so poison where the frozen form says true
(`select (a != 0), true, (b != 0)` is defined when `a` is nonzero). That
is why combinespec leaves the short-circuit forms out of its families, and
why the rule is not a generic one.

## Runs of constant stores

`merge_constant_stores()` (isel/store_merging.py) runs once after the
generic rewrites. It takes each block's runs of stores: stores whose state
output only the next store of the block reads, so that no load or other
effect sees a state between them; a volatile or atomic store ends a run. A
run is looked at in windows of 64 stores, which bounds the pairs checked.

The stores of constants in the window are grouped by object, by
`address_difference()` of their addresses, and sorted by offset; a group
with overlapping stores is left alone, since the later store's bytes win
there. Constants are integers, floating-point values (their encoding),
null pointers and zero vectors, of a type that fills its store size, so
not `i1` or `x86_fp80`. From the lowest address, the widest store whose
bytes adjacent stores tile exactly is taken: 16 bytes if all of them are
zero and the target supports that zero vector size, else 8, 4 or 2 up
to the target's limit. Mixed widths can form a tile.

A target can also opt in to a wider vector for repeated nonzero tiles.
The addresses must differ by fixed offsets, and there must be at least
two adjacent tiles of identical bytes, each combining several scalar
stores. Each new tile wholly contains the scalar stores it replaces.
Any load previously covered by one of those stores remains covered by
one store.

The merged store takes the place of the last of its stores in the run.
Each of the others moves down to it, past the stores between, and each
store it passes must be disjoint from it by `accesses_disjoint()`, with
the stores' alias metadata; a store that may share a byte keeps the group
from merging at that width. Planning all merges of a window against the
original order is sound: two stores change their order only if one moves
past the other, and that pair was checked. The merged store has the
lowest store's address and alignment and no alias metadata, since it
would hold for one part only.

A target whose wide constants cost more than narrow ones passes
`constant_cost`, the instructions a constant of a size takes to build.
With it, a scalar merge is taken only where the merged constant costs no
more than what it replaces. That is the parts' own constants, each value
once, if only these stores read them. If anything else reads one, such
as other stores of a repeated value, it stays built, and the merged
constant may take one instruction at most. Two words, which a target
with store pairs pairs anyway, save no store by merging. Unless zero,
their merged constant has to be cheaper than their own, counting shared
ones as free, unless the merged store gets an 8-byte neighbour to pair
with: an 8-byte merge just before it or the next 8 bytes of the group,
the pair's first store aligned to 8 or at a multiple of 8 from a base
other than a block argument. A loop's pointer moves by its stride once
post-increments fold, so a displacement from it is not known yet. Nor
does a merge take a part that has a store of another value and its size
right beside it, which it would pair with.

## Copies of adjacent fields

`merge_field_copies()` (isel/store_merging.py) runs after the constant
stores. Two stores of one block, each storing the value of an ordinary
load that nothing else reads, become one load and one store of a vector of
the two values, if both are 4 or 8 bytes of one integer, floating-point or
pointer type, the loads read adjacent fields, the stores write adjacent
fields, and the lower source field goes to the lower target field. The
target bounds the vector (x86: 16 bytes, a `movsd` or `movups` copy).

The copy is a vector and not an integer for the same reason as above: a
lane of a loaded vector is poison only where its own bytes are, so each
field arrives as the two copies left it, where an integer of both fields
would be poison as a whole. Mixed types stay apart, since a pointer copied
in an integer lane would lose what LLVM tracks of it.

The state between the operations must be one of three shapes, each state
read by the next operation alone:

- both loads at one state, joined, then the two stores;
- the loads chained, then the two stores;
- load, store, load, store: the second load then moves above the first
  store, which must be disjoint from the second source field by
  `accesses_disjoint()`.

The vector load reads at the earliest load's input state and the vector
store follows it, in place of the second store. Where both loads come
first, the source and the target may overlap: the copy reads both fields
before it writes, as before.

A vector copy of fields just written by two narrower stores cannot forward
from them and waits for both to reach the cache, which an instruction
count does not show; the measurements count instructions only.

## Floating-point bits

Floating-point values that are only stored, or selected between constants
for a store, are bits on their way, and x86 moves such bits more cheaply in
general registers and immediates than through the constant pool and XMM
registers (isel/float_bits.py):

- `R_STORE_FLOAT_CONSTANT_BITS`: a store of a float or double constant
  whose bits fit a signed 32-bit immediate stores that integer: `movl
  $imm` for every float, `movq $0` for 0.0 (LLVM's DAGCombiner does the
  same, `replaceStoreOfFPConstant`). A double such as 1.0 needs a register
  for its bits either way; `movabsq` takes a general register in place of
  an XMM one and is no shorter, and in code short of general registers
  that showed as reloads and copies (CrystalMk, PENNANT), so it stays a
  pool load. Volatile and atomic stores keep their type.
- `R_STORE_VALUE_TYPE`: `store (bitcast V)` stores `V`, for unordered
  stores of scalars (combinespec `combine.store.value-type`).
- `R_SELECT_FLOAT_CONSTANT_BITS`: `select c, FC1, FC2` of two constants on
  a condition that is not an FCmp, read by stores alone, becomes an
  integer select of their bits and a bitcast, which the stores then store
  as an integer. x86 selects the floating-point select as an integer CMOV
  anyway; this way its arms are immediates and its result needs no XMM
  register. A select that arithmetic reads stays floating-point: its
  value goes to XMM again, and as an integer select of two constants
  `R_FOLD_CONSTANT_SELECT` would make it arithmetic on the condition that
  cmov conversion cannot turn into a branch (PENNANT's `calcCharLen`). A
  select with a computed arm may become a branch that computes the arm on
  its path alone, and stays too.
- Where a floating-point select stays and becomes an integer CMOV, x86
  selection gives its constant arms, pool loads by then, as immediates
  (doc/x86_isel.md).

The rules run in `rewrite_generic_mir`, before scalar legalization moves
nonzero constants to the pool, so they see `g.fconst`. They came from
miniFE: `_combine_xmm_copy()` had turned the pool load of 1.0 that a CMOV
select moved to a general register into a general-register load from the
pool, and the allocator's spills and copies around the loop changed for
the worse. As an immediate the constant is rematerialized, and the store of
the select needs no XMM register. A hoisted immediate still holds a
general register across a loop where a pool load was read in place, which
can cost a spill (fourinarow's `value`); the allocator does not yet
rematerialize it in place of spilling another value. And where cmov
conversion makes such a select a branch, edge-move hoisting can move one
side's immediate in front of it, which a pool load did not do: a triangle
in place of a diamond, of equal length on average, but longer on the
side taken where the input favours the other one (PENNANT's
`calcCharLen`).

## Open questions

- combinespec has families for the generic rules, backend and target
  dependent: `combine.load.halves`, `combine.load.half-test` and
  `combine.load.vector-as-integer` (integer users, or a store user of a
  value noundef as a whole). The half test in x86 selection, the copy
  through a general register, the store runs and the field copies have
  none; the first two are target MIR, outside its scope.
- Halves wider than 32 bits (two `i64` into an `i128`) would need the
  wide-integer legalization to see the result; nothing in the round asked
  for it.
- 32 zero bytes as one YMM store with AVX, as LLVM does, which needs
  `vzeroupper` accounting.
