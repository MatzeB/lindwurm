# Combining loads and stores

Narrow accesses to adjacent bytes that one wide access can replace: what
the backend combines, what LLVM combines, which variants occur in practice
and in what order they are worth doing, and how the combination of halves
computed apart works. The measurements behind the ranking are in
doc/benchmark_log.md, "load and store combining survey".

## What exists

All of these run on generic MIR within `rewrite_generic_mir`, after GEP
expansion and before scalar legalization, with x86's limits (8 bytes).

- **Byte compositions** (`isel/byte_combine.py`, doc/isel.md "Combining
  byte accesses"): an OR tree of zero-extended loads, shifted by multiples
  of eight, that tiles 2, 4 or 8 bytes becomes one load, with a byte swap
  for the reversed order. Stores of the byte slices of one integer become
  one store. A complete vector built from the slices of one integer is a
  bitcast.
- **Constant stores** (`isel/store_merging.py`, doc/isel.md "Store
  merging"): two stores of integer constants of equal width, adjacent in
  address order and linked by an exclusive state edge, become one.
- **Vector windows** (`isel/load_window.py`): a lane-zero scalar inserted
  into a shifted vector load rereads the window from the scalar's address.
- **Halves computed apart** (`isel/combined_halves.py`, below): the two
  halves of a word, each loaded and run through the same bitwise
  operations, become the operations on words; also zero tests of the
  halves' join, and small vectors loaded only for their integer bits.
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

combinespec inventories InstCombine and InstructionSimplify. It lists
"Combining narrow memory accesses" among the candidate target policies of
target_preferred.md, without a family. The rules here need families of
their own; see "Open questions".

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
   was moved out. Implemented, `R_LOAD_VECTOR_AS_INTEGER`.
3. **The halves' zero test** `lo != 0 || hi != 0`. The plain join
   `(lo | hi) != 0` and its relatives are implemented, `R_COMBINE_HALF_TEST`.
   They are the form that recurs across programs: tests of two adjacent
   flag bytes or two counter words, each worth little alone.
   The select form, which `combine.icmp.merge-bit-tests` turns into
   `(lo | freeze hi) != 0`, stays apart: a load of the word is poison when
   either half is, while the frozen form is defined whenever `lo` is
   nonzero, and freezing the word does not keep that answer. Generic MIR
   keeps LLVM's semantics, so the combination belongs in x86 selection,
   where loads produce bits: `cmp $0, qword` for the OR of a load and a
   frozen adjacent load. Not implemented.
4. **Constant stores in offset order.** LLVM sorts a block's stores by
   offset and merges across stores to other offsets: two null pointers 8
   bytes apart become one 16-byte store of a zeroed XMM register, and two
   byte constants an `i16` store, even with a store between them in program
   order. Ours merges only directly chained stores of equal integer widths,
   and treats neither null pointers nor floating-point constants as
   constants. Measured over the whole round, our constant stores are about
   at par with llc's, so this is a minor, scattered gain (object
   initialization in lua and sqlite).
5. **Copies of adjacent fields**, load and store interleaved. They are
   frequent statically, but llc leaves the sampled ones apart as well:
   merging them moves a load above a store, which needs the store proved
   disjoint (`load_unchanged_at` can). No measured gain.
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
vector of 2, 4 or 8 bytes as the integer of its size. Every user of the
vector load must be a bitcast to that integer or a store of the vector,
neither volatile nor atomic. The stores then store the integer, the
bitcasts are its value, and the load keeps its address, alignment and state.
A lane operation among the users keeps the vector. The rule is a target's
choice, which x86 lists, because it prefers integer registers for the bits;
combinespec's `combine.load.operation-type` and `combine.store.value-type`
are the single-user forms of it.

## Store combining: recommendation

The round shows no store family where llc gains much over us. Constant
stores are at par in total; the residue is constant stores in offset order,
variant 4. If it is done, the natural shape is an extension of
`isel/store_merging.py` rather than R_ rules on single stores:

- collect a block's run of stores along its exclusive state chain, as
  `combine_byte_accesses` does, but across stores that the alias query
  separates;
- sort them by offset and merge equal-width runs of constants, null
  pointers and floating-point zero included;
- use the target's vector store for 16 zero bytes;
- check that the merged store keeps the order against every store it
  passes.

Copies of loaded values (variant 5) would reuse the same collection with
`load_unchanged_at` for the loads. Both need a ledger of their own before
they are worth a series.

## Open questions

- combinespec families for the rules here, all backend and target
  dependent: the join of halves over paired leaves, the zero and all-ones
  tests of the join, and the multi-user vector load as integer.
- The frozen zero test (variant 3) in x86 selection.
- Halves wider than 32 bits (two `i64` into an `i128`) would need the
  wide-integer legalization to see the result; nothing in the round asked
  for it.
