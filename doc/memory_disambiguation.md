# Memory disambiguation

Generic MIR orders memory effects through explicit state values
([state_dag.md](state_dag.md)). Ordinary loads read in parallel from one
state and are joined before the next ordered effect, and every store, call
and synchronizing access is ordered. A rewrite that wants to move a load
past a store, fold it into a later instruction, or take a stored value
instead of reading memory first has to show that nothing in between writes
the load's bytes. `isel/memory_disambiguate.py` answers those questions.
Its docstrings state the interface; this document holds the reasoning and
the plan.

## Addresses

`memory_address()` describes a pointer as one base, a modular byte
displacement and same-width affine integer terms. It opens `PtrAdd` chains,
scalar GEPs with pointer-width variable indices, integer additions and
subtractions, and multiplications and shifts by
constants, within a work budget. Every other value stays an opaque term,
compared by identity. Narrow pointer-index arithmetic, where the index is
narrower than the pointer, is not opened. Separate references to one
global share a base.

GEP queries use the same layout/stride decomposition as GEP lowering,
without changing MIR. This lets clients before vector legalization compare
the addresses of scalar and vector loads, even before ordinary GEPs have
become `PtrAdd`. A narrower variable index leaves its GEP opaque, and a
layout with narrower pointer-index arithmetic keeps the whole address
opaque. Constant GEP indices still contribute their layout-derived offset.

`address_difference()` gives the distance of two addresses that agree in
base, width, address space and terms. `pointer_difference()` adds one case:
two block arguments of one block whose distance stays fixed. Every incoming
edge must either prove the same concrete distance, or pass the pair on with
equal affine steps. At least one concrete seed is required, since a cycle
alone proves nothing. This lets two row pointers of an unrolled recurrence
denote the same stored byte without a function-wide alias analysis.

## The alias query

`accesses_disjoint(first, first_size, second, second_size, layout, policy,
first_access, second_access)` is the one question every client asks: can
accesses of these sizes at these two pointers share a byte? It tries three
proofs, cheapest first, as far as the policy allows.

- **Same base.** A known distance that keeps the two ranges apart, with
  modular wraparound accounted for (`disjoint_ranges()`).
- **Alias metadata.** The two accesses' TBAA tags or scope lists, where
  the caller passes their properties (below).
- **Distance from the object start.** A target can collect
  `min_object_offset` on ordinary loads and stores before GEP lowering
  or directly before transfer. For an inbounds GEP every intermediate
  pointer stays within its object or one past it. A variable index
  resets the lower bound to zero. A following field offset still counts.
  Thus the fact survives a change of addressing mode, including strength
  reduction to a pointer recurrence. A split access adds the part offset
  to a known bound. New or combined accesses default to zero.
  An access at least K bytes into its object cannot overlap bytes
  [0, K) of an alloca or global variable. This requires a known access
  size and offset there, independent of the object's full size or
  linkage. A global alias or a noalias pointer can point into the
  middle of an allocation and cannot establish its start.
- **Different objects.** `underlying_object()` names the object an address
  base points into, where LLVM's BasicAA calls it identified:
  - an alloca;
  - a global or thread-local variable, but not an alias, which may name
    another global;
  - the result of a call or invoke whose return value is `noalias`, a
    fresh allocation (`isNoAliasCall()`; an `operator new[]` is invoked
    where cleanups follow);
  - a `noalias` or `byval` argument of the function.

  Two different identified objects never share a byte. A plain argument
  may point anywhere the caller can reach: into a global, or the same place
  as another argument. It cannot point into an object the function itself
  creates, or into one a `noalias` argument keeps to itself. So a plain
  argument is disjoint from those local objects and may alias everything
  else.

Escape and capture facts are not needed for these rules. A local object
whose address was passed to a call is still never reached through an
argument, because the arguments were fixed before the function ran. The
rule for arguments reads the LLVM argument's attributes through the
function's declaration, so it needs the entry block's arguments to stand
for the LLVM arguments one to one. When they do not, any argument is an
unknown pointer.

### Objects through block arguments and selects

A block argument or a select names an object when every input, followed
through byte offsets (constant or not), selects and further block
arguments, reaches that same object or comes back to an argument already
visited, and at least one input reaches it (`_joined_object()`). That is
LLVM's "based on" through phis: a pointer stepping through an array in a
loop is an argument fed by the array and by itself plus a stride. A
loaded pointer, an integer turned into a pointer or two different objects
among the inputs name none. The walk visits at most `_OBJECT_WORK` values.

- **One identity, many addresses.** An allocation inside a loop is one
  object for every round. An argument may hold an earlier round's block
  while the call has already returned another, or after a free the same
  address again. So the identity only ever proves two pointers disjoint
  when it differs. Two pointers with the same identity are not assumed
  to have the same base: a distance is only known from the same value.
- **Based on `noalias`.** A pointer based on a `noalias` argument through
  arguments names that argument and is not disjoint from it. Mixed with
  a plain argument it names nothing.
- **Allocas in loops** with lifetime markers stay distinct objects, as
  for LLVM: an access outside an object's lifetime is undefined.
- **Landing pads.** What the edges into a landing pad pass for its
  arguments is never transferred, so a landing pad's argument names no
  object. LLVM's phis do not live there: each invoke has a pad of its
  own that receives only the unwinder's values, and the phi becomes an
  argument of the ordinary join after the pads. Stop at abnormal entries
  too, where an incoming operand cannot identify the value supplied on
  a second return.
- **Escapes.** The rule that a call cannot reach a local object whose
  address never escapes looks at the object's own value. An argument
  that carries the object shows none of its other uses, so it does not
  qualify.

Unknown always answers "may alias". There are no object sizes and no
metadata yet (see the plan below).

### Allocation attributes

LLVM describes allocators with function attributes: `allocsize(N[, M])`
(the block has argument N, times argument M, bytes), `allockind(...)`
(alloc, realloc or free; uninitialized, zeroed or aligned),
`"alloc-family"` (whose free releases it), and the parameter attributes
`allocalign` and `allocptr`. Clang writes them on the C library's and the
C++ runtime's allocators by name, and `allocsize` for C's `alloc_size`.
They are read and printed back, the policy accepts them on a definition
as facts (`llvm_ir/fact_attributes.py`), and nothing here uses them,
for these reasons:

- **Aliasing comes from `noalias`.** A fresh block is an object of its own
  only when the return is `noalias`, the rule above. `allocsize` without it
  promises nothing of the kind: `realloc` may return its argument, and
  clang leaves `noalias` off `operator new` unless it may assume a sane
  one. The test `obj_sized_argument` keeps such a result a pointer from
  anywhere.
- **Sizes have no client.** Of the queries above none bounds an access by
  the size of its object, not even for allocas and globals, whose sizes
  are known; an allocator's size would only join those if that proof is
  added, and it needs constant arguments. Expanded `memcpy`, `memset` and
  `memcmp` take their length from the call, not from the object.
- **The optimizer has used them already.** Our input is optimized IR:
  `llvm.objectsize` is folded before code generation
  (LowerConstantIntrinsics), and loads from a fresh or zeroed block, or
  pairs of allocation and free, are gone where LLVM could see them.
- **No speculation.** `allocsize` says nothing of whether the result is
  null, so it allows no load to be executed earlier.

## Policy

A `DisambiguationPolicy` says which proofs the queries may use and how far
their searches go:
- **Proofs:** `same_base`, `distinct_objects`, `calls`, `tbaa` and
  `scopes`, with the size of the C `int` for errno.
- **Work limits:**
  - values one address may open;
  - state references one walk may visit;
  - incoming edges compared for two block-argument pointers;
  - values or uses each dependency/frontier walk of a load's move may visit.

Every query and `sink_load_state()` take it as an argument, with no
default, so a caller has to say which one applies. A target chooses it
per function: x86 keeps it in `X86Policy.disambiguation`.
- `lower_x86_mir()` hands it to `rewrite_generic_mir()`, whose context
  passes it to `R_STORED_LOAD` and `R_LOAD_WINDOW`.
- Instruction selection reads it from its policy for the two folds.
- `sink_guarded_loads()` uses the same read-preservation query at a guard's
  outgoing state, before moving a read into its unique-entry successor.
  Dominance, execution count and destination state wiring are separate
  obligations of that pass ([placement.md](placement.md#guarded-reads)).

Turning a proof off makes the queries answer "may alias" where only that
proof would separate two accesses. A search that runs out of work answers
the same. `cg_test.py --disambiguation` selects a named set
(`DISAMBIGUATION_CHOICES`):
- `all`, the default;
- `no-calls`, everything but calls;
- `no-metadata`, everything but TBAA and scopes;
- `metadata`, TBAA and scopes only;
- `same-base`, which is what main had before distinct objects;
- `objects`;
- `none`, where only a load's own input state is "unchanged".

This lets each proof be measured on its own.

## LLVM's alias metadata

`llvm2mir` turns three attachments of loads and stores into fields of
`MemoryAccessProperties` (`llvm_ir/alias_metadata.py`):

- **`!tbaa`.** A struct-path tag: base type, access type and offset, in a
  DAG of type nodes under one root. A scalar type names its parent, and a
  struct type names its fields by offset. Clang emits it for every access
  under strict aliasing. The field holds a `TBAATag`, which has what LLVM's
  `TypeBasedAAResult` looks at:
  - the types from the base at the offset down to the root, with the
    offset into each;
  - the access type;
  - the access type's ancestors.

  Type nodes are named by their `!N`. Two tags are disjoint unless one
  access may be part of the other's object (`matchAccessTags()`):
  - two fields of one struct are disjoint;
  - a field and a plain access of its type may alias;
  - `char` is every type's ancestor, so it may alias anything;
  - tags under different roots tell nothing.

  An access of a whole struct is no fact: LLVM's rules would set it apart
  from an access of one of its fields through a pointer to that field's
  type.
- **`!alias.scope` and `!noalias`.** Lists of scopes, each in a domain,
  kept as (scope, domain) pairs by `!N`. A and B are disjoint when, in
  some domain of B's `!noalias`, A has scopes and all of them are listed
  there, or the other way round (`ScopedNoAliasAAResult`).
- **Restrict.** Clang emits nothing for a `restrict` local variable or
  struct member, only the `noalias` attribute on a parameter, which the
  object rules use. Inlining turns each `noalias` parameter into a scope,
  with an `llvm.experimental.noalias.scope.decl` call where it begins.
  Duplicating passes such as unrolling use the decl to rename a copy's
  scopes, so that two iterations are not claimed disjoint. The decl stays
  dropped here: the queries stay within one block, never compare two
  iterations of a loop, and no pass before selection copies code into a
  block twice. A pass that does, or a query across a back edge, must
  rename the copy's scopes first.

Memory properties reference immutable facts interned within the MIR module.
The transfer decodes each attached metadata node once and shares equal
facts. MIR prints the facts inline and interns them as it reads them back
(mir_syntax.md). The facts describe the bytes of their
own access. A copy of the properties through `generic_properties()`
therefore leaves them out unless the caller passes them: a merged access
may not keep one part's facts, while a piece of one access could keep all
of them. `merged_alias_facts()` gives what a merged access may keep, by
LLVM's `combineMetadata()`, and interns the result in the caller's pool:
- a TBAA tag all parts share;
- the scopes of the domains every part has scopes in;
- the `!noalias` scopes every part lists.

Selection consumes the facts; they are not carried into x86 instructions.
`DisambiguationPolicy.tbaa` and `scopes` switch the two proofs.
`--disambiguation no-metadata` and `metadata` compare them.

## Calls

A call is a barrier to the walk unless its memory attributes keep it off
the load's bytes (`call_may_modify()`).

- **LLVM's annotations.** The function attribute `memory(...)` gives a
  mod/ref kind per location:
  - `argmem`: memory reached through pointer arguments;
  - `inaccessiblemem`: memory no pointer of the program reaches;
  - `errnomem`: errno;
  - `target_mem0` and `target_mem1`: target-defined;
  - `other`: everything else.

  The older `readnone`, `readonly`, `writeonly`, `argmemonly`,
  `inaccessiblememonly` and `inaccessiblemem_or_argmemonly` mean the same
  restrictions. A pointer parameter's `readnone`, `readonly` and
  `writeonly` restrict what the callee does through that argument.
  `llvm_ir/memory_effects.py` reads all of these.
- **Effective effects.** A call's effects are those of its call-site
  attributes intersected with its callee's: the declaration for a direct
  call, LLVM's table for an intrinsic. Generic MIR keeps a call's
  attributes in `CallProperties`. Operand bundles may add effects, so a
  call with any is unknown.
- **The rules,** following LLVM's `AAResults::getModRefInfo()` for a call
  and a location. A write to:
  - `inaccessiblemem` or a target location touches nothing the program
    names;
  - `argmem` reaches the bytes only through a pointer argument the callee
    may write through. That argument must point into another object by
    the object rules above; the callee's extent is unknown, so the same
    base at another offset does not count.
  - `errnomem` touches only what may be errno, and errno is an `int`.
    So an access wider than an `int` is not errno, and neither is an
    object the function owns (BasicAA's `aliasErrno()`).
    `DisambiguationPolicy.errno_bytes` gives the size of `int`.
  - `other` reaches anything except a local object whose address never
    escapes: one used only as the address of loads and stores, directly
    or through pointer arithmetic. That is a cheap form of BasicAA's
    capture check. A `noalias` argument counts as local, since what it
    points to is reached only through it.

  Reads never matter, since the walk asks only about writes.
- **What it gives.** Forwarding stored values, rereading windows and the
  x86 folds all cross such calls:
  - a read-modify-write over `memcpy` into another object;
  - a math function that may set errno, around a 64-bit counter;
  - an unknown call, around a local whose address is never taken.

  `DisambiguationPolicy.calls` switches this proof, and `--disambiguation
  no-calls` keeps everything else.

## Unchanged contents along the state graph

`load_unchanged_at(load, state, layout, policy)` proves that an ordinary
load would read the same bytes at a later `state`. It walks the state graph
backwards from `state`:
- through join inputs and ordinary reads;
- across ordinary stores that the alias query shows disjoint from the load;
- across calls that `call_may_modify()` keeps off its bytes.

A returns-twice call needs no rule of its own. Its second return lands in
an arrival block whose state joins those of every call that may jump back
(doc/returns_twice.md), so the walk from a read there passes those calls
and the writes before them like any other join. `llvm.stackrestore` is a
barrier: restoring the stack can end an allocation's lifetime without an
ordinary write of its bytes.

Every required path must reach the load's own input state. Other calls,
volatile and atomic accesses, unknown writes, other blocks and the work
budget stop the walk. The budget counts every state reference, duplicate
join edges included, and an oversized join is rejected before the walk
expands it. The walk follows state edges, not the operation list.

The same walk finds the first possible clobber on each path.
`stored_load_value()` uses that to forward a stored value: every path must
reach a store of the same type, address and SSA value.

A contents proof does not authorize rewiring state. A client that
contracts or moves effects must keep every original observer of a state
and check that no data/state cycle forms. The contraction and cycle checks
of load folding are in `isel/mir_state.py`.

## Moving a load later

`sink_load_state(load, target, layout, policy, selected)` in
`isel/mir_state.py` makes an ordinary load read at a later state of its
block. It needs four things:
- **Same bytes:** `load_unchanged_at()` shows the bytes are the same at
  `target`.
- **Order kept:** every effect ordered after the load comes before
  `target`, so the load stays after them all.
- **No cycle:** `target` does not depend on the load's value.
- **Rewirable:** nothing that would need rewiring is selected already:
  - **After `target`:** a selected store that the alias query keeps off
    the load's bytes may keep its state, since it needs no order with the
    read.
  - **Before `target`:** no effect between the load and `target` may be
    selected. Its instruction already waits on the old state. A folded
    load also carries data inputs the generic graph does not show.

  Selection runs from the uses back, so a store of a call's result
  selects the call before an earlier store's read-modify-write asks to
  move its load past that call (`rmw_call_selected` in
  `test/x86/memory/disjoint_folds.ll`).

The effects that used the load's output state take its input state, so
they no longer wait for the read. The effects that used `target` take it
joined with the load's output, so a later write of the loaded bytes still
waits for the read. Loads reading at `target` stay parallel to it.

A move only reorders reads that see the same bytes either way, so it is
correct even when the fold that asked for it does not happen afterwards.

## Raising loads

`raise_load_states()` (`isel/raise_load_states.py`) runs once on legalized
generic MIR on AArch64, before selection, and moves loads the other way: an ordinary
load reads at an earlier state of its block, past stores that
`accesses_disjoint()` keeps off its bytes. It only removes order. The
scheduler still decides where the load goes, under its own pressure rules.

- **Pairing loads:** a load can move to the state of a
  load of the same size at the next or previous address of the same base
  and index terms, so the two read at one state and may become one access
  (a load pair on AArch64). Each load joins one neighbour. Raising every
  load as far as it goes lets loads gather before their readers wherever
  the scheduler does not weigh pressure: a block of loads each followed by
  its store spilled half its values.
- **Pairing stores:** without a load partner, an ordinary load directly
  between two neighbouring ordinary stores can read at the first store's
  input state if their byte ranges are disjoint. The load can feed the
  second store. It cannot feed the first, which already precedes it on
  the state chain. Require the same base and index terms and a signed
  seven-bit scaled displacement for a pair of four- or eight-byte stores.
  Joining the two output states keeps both effects before the second store.
- **What it crosses:** state joins, other ordinary loads, and ordinary
  stores proven disjoint. Calls stop the walk. A load moved above a call
  that may exit, unwind or loop forever can fault where the program would
  never have reached it. Above `free` or an unlock it is wrong outright.
  Fences, atomic and volatile accesses, lifetime markers, inline assembly
  and every other effect stop it too.
- **Where it lands:** the target is a state that every path from the old
  input meets. The walk visits states latest first, ordered by their rank
  in the block's state graph, and stops where one state is left. What
  read the load's output state reads that output joined with the old
  input, so every effect that waited for the load still waits for what it
  waited for before.
- **AArch64 only:** x86 has no load pairs to form; on its corpus the
  freed order only moved loads away from their readers, with more moves.
- **Bounded:** the walk stays within its block and visits at most
  `RAISE_WORK` states per load, so a block of thousands of loads and
  stores stays linear.

## Clients

- `R_STORED_LOAD` (`isel/generic_rewrite.py`) forwards stored values to
  loads ([isel.md](isel.md), "Forwarding values through explicit memory
  states").
- `R_LOAD_WINDOW` (`isel/load_window.py`) rereads a vector window from a
  scalar's address when the scalar is unchanged ([isel.md](isel.md),
  "Consecutive windows from loaded lanes").
- `R_COMBINE_HALVES` and `R_COMBINE_HALF_TEST` (`isel/combined_halves.py`)
  load a word at the later of two half loads' states when the earlier
  half is unchanged there ([load_store_combining.md](load_store_combining.md)).
- **Store merging** (`isel/store_merging.py`): a constant store moves down
  to the last store of its merge past stores `accesses_disjoint()`
  separates from it, and the second load of an interleaved field copy moves
  above the first store when they are disjoint
  ([load_store_combining.md](load_store_combining.md)).
- **x86 read-modify-write** (`_match_read_modify_write()`): a load that is
  not the store's previous effect moves to the store's input first, so
  `load p; op; store q; store p` becomes `store q; op mem`
  ([x86_isel.md](x86_isel.md)).
- **x86 memory operands** (`_match_load_address_operand()`): where effects
  lie between a load and its consumer, the load moves after the consumer's
  previous effect.
- **Raising loads** (`isel/raise_load_states.py`): a load reads at the state
  of a neighbouring load or before the first of two stores (above).

## Plan

These steps are ordered so that each is useful and measurable on its own.

1. **Alias facts on pieces and merged accesses.** A copy drops the facts
   for now. These sites could keep or combine them:
   - the pieces of a split access (wide integers, vector legalization,
     odd-width integers): a piece keeps every fact of its access;
   - the merged accesses (store merging, byte combining): they take
     `merged_alias_facts()`;
   - the loads and stores of an expanded memcpy: they take the call's
     scopes.
2. **Moving other folds.** The stateful folds of calls and divisions
   could move their loads the same way.
3. **Disjoint stores in parallel.** Following state_dag.md's later
   extension and libfirm's `parallelize_mem`:
   - Stores, and loads after stores, that the query separates go on
     parallel state branches. They join before the next effect they may
     alias, a call or the terminator, and the block interface keeps one
     state.
   - This would give scheduling freedom and let CSE share loads across
     unrelated stores.
   - It changes what "adjacent" means for every fold. So it waits for
     measurements of the steps above and starts behind an option.
