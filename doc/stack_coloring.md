# Stack contents and frame coloring

A `StackObject` identifies storage. SSA values of `StackContentsType(object)`
identify successive contents of that storage. Contents are separate from
frame readiness and side-effect ordering: a store's ordinary state edges keep
ordering intact, while its contents result describes the bytes it wrote.
Objects with noninterfering contents can share frame offsets.

## Coverage guarantees

`StackObject.model` records what the compiler has modeled:

| Model | Guarantee |
|---|---|
| `OPAQUE` | Accesses may exist outside the explicit object model. This is the default. |
| `DIRECT_ACCESSES` | Every access to the object is represented by a direct symbolic reference. Contents have not been put into SSA. |
| `CONTENTS_SSA` | Every modeled read uses the reaching contents version; every write defines one. Control-flow merges use block arguments. |

These are contracts for transformations, not optimization preferences.
`does_not_escape` remains independent: it proves a property of the address,
not that every indirect access has been described. Contents reconstruction
accepts only nonescaping ordinary objects with complete direct accesses.
Targets establish these guarantees for ordinary spill slots. x86 also proves
coverage for locals used exclusively by supported direct memory instructions;
address-taken allocas and unsupported scratch accesses remain opaque.
Fixed ABI areas and pushed objects are not reconstruction candidates.

MIR frame declarations print nondefault guarantees as `model=direct` or
`model=ssa`. Values and operands print `contents(slot-name)`. These types have
no register assignment or runtime representation. MIR verification checks
that contents values belong to an SSA-modeled object and that operands and
incoming block edges use the same object as their constraints. The target's
access description is responsible for completeness; the generic verifier does
not infer memory effects from machine opcode names.

## Reconstruction

A slot with one full store and only reads dominated by that store can
attach the reads directly to its contents result. This avoids discovering
and then removing a chain of identical block arguments, for example when
a spill precedes a chain of invokes and its reload follows the chain.
Large exception-handling graphs use this shortcut when the number of
slots times the total blocks and incoming edges exceeds the budget.
If the remaining slots still exceed the budget, they keep their
direct-access model and receive separate storage from other contents
slots. The ordinary path uses the lazy SSA constructor directly.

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

## Coloring

`regalloc/stack_coloring.py` groups every contents definition and block argument
by its `StackObject`. Only nonescaping `CONTENTS_SSA` objects with ordinary
storage participate; fixed ABI objects, pushed slots, and explicit target
exclusions do not. An object without any contents definitions is left separate.

Objects are visited by descending size, then alignment, with original layout
order breaking ties. Greedy first-fit coloring uses one `SSALivenessQuery` for
the function. A candidate must not interfere with any contents version of any
member of the proposed color. Checking just its representative would be wrong:
A can be compatible with B and C while B conflicts with C. Queries stop on the
first conflict and reuse the query's CFG analysis; no complete interference
graph or function-wide live sets are built. The worst case requires
quadratically many version-pair queries.

Dead stores are included because their writes can destroy another object's
live bytes. Partial writes and folded loads already have their required
contents uses, and edge operands extend lifetimes to predecessor exits.
Incoming contents arguments remain live through their reads even without a
supplying store. Phi operands are ordinary uses: this may conservatively retain
interference around merges whose contents are never read.

A color reserves the maximum size and alignment of its members; differently
sized objects can share its starting offset. The target lays these colors out
alongside uncolored objects. Object identities, sizes, addresses, and contents
SSA are preserved; only their assigned frame offsets may coincide. We do not
pack simultaneously live smaller objects into different subranges of a color.

After coloring, transformations must preserve the memory-access schedule or
account for physical overlap between objects sharing offsets. Distinct logical
object identities no longer imply disjoint storage. The current pipeline only
lowers frame accesses and preserves memory order thereafter. See
[x86_stack_coloring.md](x86_stack_coloring.md) for target integration and switches.

## Lifetime boundaries

Whole-object lifetime boundaries can enter contents reconstruction as full
writes of undefined contents. This disconnects a new lifetime's partial stores
from the previous lifetime's bytes, so directly accessed arrays can share
storage even when no individual store initializes the entire object. The
existing SSA construction handles joins, loops and repeated regions; it does
not need a separate interval-coloring algorithm. Missing boundaries retain
ordinary contents dependencies. The target must preserve boundary ordering
against memory accesses until coloring, and must not interpret a partial
extent as a whole-object kill.

An independent `lifetime_scoped=true` frame guarantee permits region coloring
of opaque objects. Together with `does_not_escape=true`, it promises that all
derived pointer uses were checked, that the address cannot be observed or
captured, and that every memory access is ordered inside a complete
whole-object lifetime region. It does not claim direct-access coverage and
does not add contents SSA to indirect accesses.

`regalloc/stack_lifetimes.py` rechecks balanced boundaries over the final CFG,
then computes may-live regions to a fixed point, including loop backedges.
Actual direct memory references extend the region if moved outside a marker.
Colors must be disjoint at every scheduled operation, against every member
already in the color. These colors stay separate from contents-SSA colors.
Missing, inconsistent or unclosed final boundaries disable region sharing.

An early or rematerialized address calculation does not access the bytes.
Ignoring it is safe only under the complete scoped-use proof: all its indirect
memory users remain ordered inside the region, and other address observations
are forbidden. Without that proof, materialized addresses remain conservative.

## Next steps

Indirect alloca access coverage and escape analysis remain follow-ups. For
potentially escaped addresses, begin the conservative lifetime at the first
access or address materialization and retain it along reachable paths through
function end. Proving that an address does not escape is insufficient if
accesses through copies of that address are missing from the model. Broader
pointer propagation, less restrictive capture analysis and byte-range modeling
remain follow-ups.
