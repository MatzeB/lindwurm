# Stack contents and future frame coloring

A `StackObject` identifies storage. SSA values of `StackContentsType(object)`
identify successive contents of that storage. Contents are separate from
frame readiness and side-effect ordering: a store's ordinary state edges keep
ordering intact, while its contents result describes the bytes it wrote.
No stack offsets are shared yet.

## Coverage guarantees

`StackObject.model` records what the compiler has modeled:

| Model | Guarantee |
|---|---|
| `OPAQUE` | Accesses may exist outside the explicit object model. This is the default. |
| `DIRECT_ACCESSES` | Every access to the object is represented by a direct symbolic reference. Contents have not been put into SSA. |
| `CONTENTS_SSA` | Every modeled read uses the reaching contents version; every write defines one. Control-flow merges use block arguments. |

These are contracts for transformations, not optimization preferences.
`does_not_escape` remains independent: it proves a property of the address,
not that every indirect access has been described. The first implementation
accepts only nonescaping ordinary objects with complete direct accesses.
Spill-slot creation establishes both guarantees; allocas and special fp80
scratch objects retain `OPAQUE`, even when the latter's address cannot escape.
Fixed ABI areas and pushed objects are not reconstruction candidates.

MIR frame declarations print nondefault guarantees as `model=direct` or
`model=ssa`. Values and operands print `contents(slot-name)`. These types have
no register assignment or runtime representation. MIR verification checks
that contents values belong to an SSA-modeled object and that operands and
incoming block edges use the same object as their constraints. The target's
access description is responsible for completeness; the generic verifier does
not infer memory effects from machine opcode names.

## Reconstruction

`regalloc/stack_ssa.py` accepts the target's complete access sequence in schedule
order. It uses the existing lazy SSA constructor with one logical variable per
object. Reads request that variable; stores update it; sealing predecessors
fills incoming edge operands and removes trivial arguments. The original
machine operand/result indices are preserved by appending contents operands
and results. Contents block arguments need no copies: every incoming version
already describes the same physical object.

- A load consumes the reaching contents and does not define new contents.
  Several loads can therefore use the same version independently.
- A full-object overwrite defines fresh contents without consuming the previous
  version. Ordering still comes from the existing memory state and schedule.
- A partial or conditional write conservatively consumes old contents before
  defining new contents. Read-modify-write instructions also consume the old
  version, even when their destination covers the whole object.
- Unused stores retain their contents definitions. Their writes matter for
  interference, even if no reload uses the resulting contents.
- Reads before any supplying store retain a contents argument in the entry
  (or other predecessorless block), representing the initial bytes. This can
  occur for spilled loop values initialized with `undef`. These arguments
  participate in ordinary liveness, conservatively extending interference;
  they are not `ARBITRARY` values whose uses liveness ignores. Reconstruction
  describes memory flow and does not prove initialization. This first version
  does not model partially initialized allocas as independent byte ranges.

SSA construction does not make memory freely reschedulable. Contents edges
alone omit write-after-read dependencies and some dead-write ordering. The
existing ordering state remains authoritative, and reconstruction runs after
scheduling and allocation.

## x86 integration

`x86_reconstruct_stack_contents` runs immediately after allocation, before
edge-move hoisting, late combining, and frame layout. `x86/stack_ssa.py` collects all
symbolic references to marked objects, including folded reloads and allocator
edge transfers. It requires a single memory address of known width, constant
in-bounds offset, and no variable base/index. Address materialization and
unsupported access shapes reject the completeness promise rather than silently
omitting an access. Only recognized unconditional full-width stores kill the
old contents; other writes conservatively consume it.

Calling reconstruction again on symbolic MIR first removes old contents
annotations and reconstructs from the current accesses. `remove_stack_contents`
removes appended operands/results and synthetic block arguments, restoring the
`DIRECT_ACCESSES` model. This is an explicit invalidation operation for passes
that cannot preserve contents SSA; it leaves ordinary ordering state alone.

Frame lowering normally preserves contents edges: replacing a symbolic address
with an RSP/RBP displacement changes neither its storage nor its reaching
contents. When callee-save stores become a push, the push defines their contents
and replaces their definitions and redundant contents arguments. Pops consume
that pushed contents value. RSP dependencies and the existing ordering-state
edges still sequence pushes and pops. Ordinary contents SSA survives lowering
and MIR serialization; reconstruction from numeric addresses is unsupported.

## Next steps

Coloring will compare contents definitions with sparse SSA liveness, grouping
all versions belonging to each storage object. Account for dead writes as well
as live reads, and retain address-lifetime restrictions separately. Decide
callee-save pushes before coloring, exclude ABI/special storage, preserve object
identity, and assign the same aligned offset to compatible objects.

Alloca coverage and escape analysis remain separate follow-ups. For potentially
escaped addresses, begin the conservative lifetime at the first access or
address materialization and retain it along reachable paths through function
end. Proving that an address does not escape is insufficient if accesses through
copies of that address are missing from the model. Lifetime intrinsics and
byte-range modeling are deferred.
