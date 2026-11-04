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
integer additions and subtractions, and multiplications and shifts by
constants, within a work budget. Every other value stays an opaque term,
compared by identity. Narrow pointer-index arithmetic, where the index is
narrower than the pointer, is not opened. Separate references to one
global share a base.

`address_difference()` gives the distance of two addresses that agree in
base, width, address space and terms. `pointer_difference()` adds one case:
two block arguments of one block whose distance stays fixed. Every incoming
edge must either prove the same concrete distance, or pass the pair on with
equal affine steps. At least one concrete seed is required, since a cycle
alone proves nothing. This lets two row pointers of an unrolled recurrence
denote the same stored byte without a function-wide alias analysis.

## The alias query

`accesses_disjoint(first, first_size, second, second_size, layout)` is the
one question every client asks: can accesses of these sizes at these two
pointers share a byte? It tries two proofs, cheapest first.

- **Same base.** A known distance that keeps the two ranges apart, with
  modular wraparound accounted for (`disjoint_ranges()`).
- **Different objects.** `underlying_object()` names the object an address
  base points into, where LLVM's BasicAA calls it identified:
  - an alloca;
  - a global or thread-local variable, but not an alias, which may name
    another global;
  - the result of a call whose return value is `noalias`, a fresh
    allocation;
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

Unknown always answers "may alias". There are no object sizes, no
"based on" walk through selects and block arguments, and no metadata yet
(see the plan below).

## Policy

A `DisambiguationPolicy` says which proofs the queries may use and how far
their searches go:
- **Proofs:** `same_base` and `distinct_objects`.
- **Work limits:**
  - values one address may open;
  - state references one walk may visit;
  - incoming edges compared for two block-argument pointers;
  - values each dependency walk of a load's move may visit.

Every query and `sink_load_state()` take it as an argument, with no
default, so a caller has to say which one applies. A target chooses it
per function: x86 keeps it in `X86Policy.disambiguation`.
- `lower_x86_mir()` hands it to `rewrite_generic_mir()`, whose context
  passes it to `R_STORED_LOAD` and `R_LOAD_WINDOW`.
- Instruction selection reads it from its policy for the two folds.

Turning a proof off makes the queries answer "may alias" where only that
proof would separate two accesses. A search that runs out of work answers
the same. `cg_test.py --disambiguation` selects a named set
(`DISAMBIGUATION_CHOICES`):
- `all`, the default;
- `same-base`, which is what main had before distinct objects;
- `objects`;
- `none`, where only a load's own input state is "unchanged".

This lets each proof be measured on its own. Later proofs, such as
calls, TBAA and scopes, become further fields and choices.

## Unchanged contents along the state graph

`load_unchanged_at(load, state, layout)` proves that an ordinary load would
read the same bytes at a later `state`. It walks the state graph backwards
from `state`:
- through join inputs and ordinary reads;
- across ordinary stores that the alias query shows disjoint from the load.

Every required path must reach the load's own input state. Calls,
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

`sink_load_state(load, target, layout, selected)` in `isel/mir_state.py`
makes an ordinary load read at a later state of its block. It needs four
things:
- **Same bytes:** `load_unchanged_at()` shows the bytes are the same at
  `target`.
- **Order kept:** every effect ordered after the load comes before
  `target`, so the load stays after them all.
- **No cycle:** `target` does not depend on the load's value.
- **Rewirable:** nothing that would need rewiring is selected already. A
  selected store that the alias query keeps off the load's bytes may keep
  its state, since it needs no order with the read.

The effects that used the load's output state take its input state, so
they no longer wait for the read. The effects that used `target` take it
joined with the load's output, so a later write of the loaded bytes still
waits for the read. Loads reading at `target` stay parallel to it.

A move only reorders reads that see the same bytes either way, so it is
correct even when the fold that asked for it does not happen afterwards.

## Clients

- `R_STORED_LOAD` (`isel/generic_rewrite.py`) forwards stored values to
  loads ([isel.md](isel.md), "Forwarding values through explicit memory
  states").
- `R_LOAD_WINDOW` (`isel/load_window.py`) rereads a vector window from a
  scalar's address when the scalar is unchanged ([isel.md](isel.md),
  "Consecutive windows from loaded lanes").
- **x86 read-modify-write** (`_match_read_modify_write()`): a load that is
  not the store's previous effect moves to the store's input first, so
  `load p; op; store q; store p` becomes `store q; op mem`
  ([x86_isel.md](x86_isel.md)).
- **x86 memory operands** (`_match_load_address_operand()`): where effects
  lie between a load and its consumer, the load moves after the consumer's
  previous effect.

## Plan

These steps are ordered so that each is useful and measurable on its own.

1. **Calls in the walk.**
   - **LLVM's annotations.** The function attribute `memory(...)` gives a
     mod/ref kind per location: `argmem`, `inaccessiblemem`, `errnomem`,
     `target_mem0`/`target_mem1` and `other`. The older `readnone`,
     `readonly`, `argmemonly` and `inaccessiblememonly` map onto it.
     Pointer parameters refine `argmem` with `readonly`, `writeonly`,
     `readnone`, `captures(...)`, `noalias`, `dereferenceable` and
     `initializes`.
   - **Effective effects.** A call's effects are the intersection of its
     call-site attributes and its callee's. Unknown operand bundles widen
     them.
   - **What MIR has.** Generic MIR calls carry the raw attributes in
     `CallProperties`. The per-location model exists only in the
     intrinsic table generator, `x86/llvmtables/make_intrinsic_defs.py`.
   - **What to add.** A `MemoryEffects` value parsed from the attributes,
     and `call_may_modify(call, access)`. It answers no when the call:
     - writes nothing, or only `inaccessiblemem`/`target_mem*`;
     - writes `argmem` only through arguments into other objects;
     - writes `errnomem` while the access is to an alloca or an ordinary
       global;
     - writes `other` while the access is to an alloca whose address never
       escapes.
   - The walk can then cross such calls, and so can every client.
2. **LLVM's alias metadata.**
   - **TBAA.** `!tbaa` is a struct-path access tag: base type, access type
     and offset in a type DAG. Clang emits it everywhere. Two tags are
     disjoint when neither tag's access type is reachable from the other
     tag's base type at its offset (TypeBasedAAResult).
   - **Scopes.** `!alias.scope` and `!noalias` are sets of scopes in
     domains. Accesses A and B are disjoint when, in some domain, every
     scope of A's `!alias.scope` there is in B's `!noalias`
     (ScopedNoAliasAA).
   - **Restrict.** Clang emits nothing for a `restrict` local variable or
     struct member, only the `noalias` attribute on a parameter. The object
     rule above uses it. Inlining turns each `noalias` parameter into a
     scope, with an `llvm.experimental.noalias.scope.decl` call where it
     begins. Duplicating passes such as unrolling use the decl to rename a
     copy's scopes, so that two iterations are not claimed disjoint.
   - **Representation.** Typed fields on the generic memory access
     properties, not LLVM payloads (mir_self_contained.md):
     - a TBAA tag referring to a type table of the module;
     - interned scope sets with their domains.

     `llvm2mir` fills them from the attachments, and the MIR text prints and
     parses them.
   - **Merging.** Every place that merges accesses (store merging, byte
     combining, load windows, memcmp) or splits them (wide integers, vector
     legalization, odd-width integers) applies LLVM's combineMetadata rules:
     - the most generic common TBAA tag, or none;
     - the union of the `!alias.scope` sets;
     - the intersection of the `!noalias` sets.

     A piece keeps its scopes, and keeps TBAA only where it is the whole
     scalar access. Dropping is always correct. The expansion of a memcpy
     takes the call's scopes for both its loads and its stores.
   - **The decl intrinsic stays dropped.** The queries stay within one
     block, never compare two iterations of a loop, and no pass before
     selection copies code into a block twice. A pass that does, or a
     query across a back edge, must rename the copy's scopes first.
   - **Selection consumes the facts.** They are not carried into x86
     instruction properties; state edges keep what scheduling needs
     afterwards.
3. **Moving other folds.** The stateful folds of calls and divisions
   could move their loads the same way.
4. **Disjoint stores in parallel.** Following state_dag.md's later
   extension and libfirm's `parallelize_mem`:
   - Stores, and loads after stores, that the query separates go on
     parallel state branches. They join before the next effect they may
     alias, a call or the terminator, and the block interface keeps one
     state.
   - This would give scheduling freedom and let CSE share loads across
     unrelated stores.
   - It changes what "adjacent" means for every fold. So it waits for
     measurements of the steps above and starts behind an option.
