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
All functions use this shortcut: the result is what the lazy SSA
constructor finds, which the other slots go through. In large
exception-handling graphs the number of those slots times the total
blocks and incoming edges can exceed a budget. Then they keep their
direct-access model and receive separate storage from other contents
slots.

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
order breaking ties, and each takes the first color it fits. A candidate must
not interfere with any contents version of any member of the proposed color.
Checking just its representative would be wrong: A can be compatible with B
and C while B conflicts with C.

Of two versions live at once, SSA has one defined while the other is live. One
backward scan of each block, from the versions its successors need, therefore
finds all conflicts at the definitions. They are kept per object as bits, as
are the members of a color, so that a candidate is tested against a color, not
against its members. A definition notes its conflicts on one side only, so the
other side is read from the transposed bits. Two versions defined at one point
conflict, unused ones included.

Many spill slots live at once need a color each, and testing every candidate
against all of them would be quadratic. A color whose first member conflicts
with the candidate does not fit, and the first members are kept as bits too:
only the colors left by these are tested, in the order they were made in.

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
of opaque objects. The target has checked explicit pointer uses against
complete whole-object boundaries. Escape neither invalidates those boundaries
nor supplies the separate `does_not_escape` guarantee. Address calculations
can occur before the start because computing a pointer does not access the
object. The guarantee gives indirect accesses no contents-SSA model.

`regalloc/stack_lifetimes.py` works on the final CFG in schedule order. It
computes which objects may be dead and which may be live at each point, for
all objects at once as bit sets, to a fixed point over loop backedges. Actual
direct memory references extend a region if moved outside its markers.

**The conflict rule.** Two objects conflict when one of them starts at a
point where the other may be live. An object starts at an operation that
makes it live where it may have been dead: its START, or a direct access
outside its region. A slot joins a color only if it conflicts with none of
the members, in either direction. This is the rule of LLVM's StackColoring.

Being live at a common point is not a conflict. C++ cleanups make such
points everywhere: the unwind paths of several temporaries meet in the block
that resumes unwinding, where any of them may be live, but on each path only
one. A rule that keeps apart what may be live at one point gives every
temporary of a large static initializer its own storage.

An object whose markers contradict each other shares nothing: one with a
START where it may be live, an END where it may be dead, or no START at all.
These colors stay separate from contents-SSA colors.

### Why the conflict rule is sound

A mistake here is a miscompile, so this is the whole argument.

**At most one member of a color is live at any time.** Take one execution:
a path through the final CFG, on which each object is dead or live at each
point according to the events passed so far. All are dead at the entry.
Suppose objects A and B of one color are both live at some time, and let A be
the one that became live last. At that operation A went from dead to live, so
it is a start of A, and B was live there. The analysis covers all paths, so B
may be live at this start, and A and B conflict. That contradicts their
sharing a color. Nothing in this depends on how or whether a path ends.

**So a live object keeps its bytes.** They change only through accesses to
the object itself or to another member, and the other members are dead:

- Explicit accesses, and calls given the address, were checked before
  selection to happen only where the object is live on every path. Where the
  paths of A and B have met, neither may be accessed by name.
- Direct accesses in the final code count as events, so one that moved out
  of its region makes its object live there.
- An access through an escaped address obeys the object's lifetime by LLVM's
  rules: a store to a dead object is undefined, and a load gives poison.
- Nothing moves an access across its own object's markers. They are ordered
  effects that may modify the object, so memory disambiguation stops at them.
  An access may move past the START of another object, but then its own object
  is live at that START, and the two conflict.

The cases that look dangerous:

- **Calls that throw out of the function, `_Unwind_Resume`, `unreachable`.**
  Their blocks have no successors, and an object may still be live at the
  end. It owns its storage while the callee runs: nothing starts after it on
  this path. The callee, an `atexit` handler behind `exit()` or another
  thread can read it through an escaped address. Once the unwinder enters a
  caller, the whole frame is gone. No END is needed, so a path may leave the
  function with an object live.
- **Landing pads.** The unwind edge of an invoke is an edge of the CFG, and
  carries what was live at the call into the pad. An object that starts in a
  handler while the cleanup still needs an older one conflicts with it.
- **Addresses that escape.** Escape does not extend a lifetime. It matters
  for address comparisons: two objects live together must have different
  addresses, and they do, since such objects conflict. A comparison is
  accepted only where the object is live throughout the block.
- **Paths without markers.** An object used on some path before its START,
  or with no markers, fails the proof before selection and keeps its own
  storage.
- **Functions that return twice.** A call that may jump back has an edge to
  the dispatch block, `noreturn` ones included, and from there to the arrivals
  (doc/returns_twice.md). The second return is a path of the CFG like any
  other, and what was live at the jump is live into the arrival.
- **Loops.** The argument is about executions, so it covers any number of
  iterations. A region still open when its START comes round again is
  rejected as contradictory.

**What later passes must keep.** Layout gives the members one offset, so two
objects no longer mean disjoint storage, as with every color (see "Coloring").
Block merging profits: cleanups of different objects at one offset are the
same code.

## Next steps

Indirect alloca access coverage and escape analysis remain follow-ups. For
potentially escaped addresses, begin the conservative lifetime at the first
access or address materialization and retain it along reachable paths through
function end. Proving that an address does not escape is insufficient if
accesses through copies of that address are missing from the model. Broader
pointer propagation, less restrictive capture analysis and byte-range modeling
remain follow-ups.
