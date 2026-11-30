# x86 stack contents and frame coloring

`x86_reconstruct_stack_contents` runs immediately after allocation, before
edge-move hoisting, late combining, and frame layout. `x86/stack_ssa.py` collects all
symbolic references to marked objects, including folded reloads and allocator
edge transfers. It requires a single memory address of known width, constant
in-bounds offset, and no variable base/index. Address materialization and
unsupported access shapes reject an existing completeness promise rather than
silently omitting an access. Only recognized unconditional full-width stores
kill the old contents; other writes conservatively consume it.

Objects without an existing promise can gain one after scanning **all** their
symbolic references. A whitelist of ordinary moves and bounded integer ALU
memory operations, with the same constant in-bounds address checks, proves
that there is no materialized pointer or unmodeled indirect access. This covers
directly accessed allocas and allows their bytes to share with spill slots.
One unsupported reference rejects the entire candidate without changing it.
A `does_not_escape` flag alone is insufficient. ABI areas and pushed storage
are never promoted. Merely having a memory operand of known width is also
insufficient: a register-indexed `BT` can access bytes beyond that width.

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

## Frame layout

`x86_layout_frame` decides callee-save pushes before asking
`regalloc.stack_coloring.color_stack_objects` to group its ordinary objects.
Pushed slots are explicitly excluded; a callee-save spill that remains an
ordinary memory slot is still eligible if its contents do not interfere.
A slot whose store the frame setup pushes (doc/x86_isel.md, "Pushing
stores at the frame setup") keeps its color only where the push can be the
slot of all its members; otherwise it leaves coloring, or with
`--compact-frame` stays a store.
Incoming/outgoing ABI storage and objects still opaque after access analysis
keep their existing treatment. Private objects carrying contents SSA are
eligible; callers using allocation and layout directly without reconstruction
simply retain separate offsets.

The outgoing argument area remains reserved at the bottom. Layout allocates
each color once with its maximum size and alignment, then gives every member
that offset. Uncolored locals retain independent storage. Pushed registers
and any frame-pointer record remain at the top; final call alignment and
displacement checks are unchanged. All accesses keep their original
`StackObject`, including subobject offsets and contents types.

Colors and uncolored objects are allocated by density, densest first: the
accesses of each, weighted by the frequency of their blocks, divided by its
size. An x86 memory operand encodes a displacement from -128 to 127 in one
byte and anything else in four, so the slots a hot loop touches should sit
within 127 bytes of the register that addresses them. Allocation starts
above the outgoing argument area, next to RSP. In a function with a frame
pointer, whose locals are addressed from RBP at the top, the order is
reversed, so the densest come last, just below the pushed registers. Ties
keep the order of first reference, which is also the old order. Sorting by
density can leave alignment padding, such as an 8-byte slot followed by a
16-byte aligned object; a later object that fits takes such a hole, first
fit, before the frame grows, as a narrow value's 4-byte spill slot
(doc/x86_isel.md) does after another one. This follows LLVM's
`X86FrameLowering::orderFrameObjects`, which sorts by uses per byte without
weighting them by frequency, and places the densest objects where the
displacements are smallest. Only offsets change: no
allocation decision and no instruction does.

Coloring is enabled by default. Both `cg_test.py` and `llpc` accept
`--stack-coloring` and `--no-stack-coloring`. The latter disables offset sharing
without removing contents SSA or changing push selection. Programmatic callers
can set `CGContext.stack_coloring` or pass `stack_coloring=False` to
`x86_layout_frame`. The generic algorithm is described in
[stack_coloring.md](stack_coloring.md).

## Lifetime boundaries and remaining alloca work

Fixed allocas start opaque; only those with proven direct access coverage are
promoted to contents SSA. LLVM transfer orders `llvm.lifetime.start/end` with
memory effects. Selection retains whole-object fixed-alloca boundaries as
`x.LIFETIME_START` and `x.LIFETIME_END`, scheduled `NO_CODE` pseudos with state
inputs/results and symbolic frame addresses. They do not create LEAs and emit
no instructions. Both the pointer-only form and the older byte-count form
are supported; an old size must equal the allocation size or be `-1`.

For an object with complete direct access coverage, either boundary defines
fresh undefined contents. Partial stores after a start therefore do not keep
incoming bytes alive before the start. The existing contents SSA handles
repeated regions and CFG joins, including loop backedges. Actual reads and
writes still determine interference; missing markers leave those ordinary
dependencies intact. Marker-only objects are discarded before layout. After layout has consumed
the remaining boundaries, prologue lowering removes them and forwards their
states before choosing a save point. A boundary that defines contents SSA
retains that fresh version as an address-free `LIFETIME_CONTENTS` pseudo;
its readers and joins still distinguish undefined contents across regions.
Their symbolic addresses and readiness
operands must not force a physical frame into an entry or common-exit block.
`lifetime_coloring.ll` and its MIR captures cover disjoint and overlapping
contents, partial extents, unused allocations and branch/loop regions; the
LLVM runtime checker runs with coloring enabled and disabled.

For address-taken objects, `isel/alloca_lifetime.py` follows pointer casts and
byte offsets. Loads/stores through the pointer and call arguments explicitly
marked `nocapture` or `captures(none)` are accepted. Pointer comparisons,
integer conversions, stored/returned pointers, phi propagation, invokes and
other unsupported uses reject the proof. Call-site and declaration attributes
both count; absence of a capture promise stays conservative. These attributes
exclude both address and provenance capture, as specified by
[LLVM's pointer capture rules](https://llvm.org/docs/LangRef.html#pointer-capture).

The analysis solves dead/live states over generic MIR's state SSA, independent
of unscheduled operation order. Every memory use must receive only live state,
each start only dead state, each end only live state, and returning paths must
close the region. Successful objects carry `does_not_escape=true` and
`lifetime_scoped=true`, while remaining opaque to contents reconstruction.
Frame layout colors their final regions separately from contents-SSA objects.
Early LEAs are safe under this proof because none of their uses can observe
the address outside the region; actual memory operations stay state ordered.
`lifetime_calls.ll` covers helper calls, derived pointers, branch/loop regions,
captures, address observations, overlapping regions and incomplete paths.
`lifetime_region_fallback.mi` checks removed boundaries and moved direct
accesses after the proof was recorded. `lifetime_scope_proof.mi` deliberately
reverses the physical order of calls while preserving their state dependencies.
Runtime checks use both frame policies.

Unknown pointers, dynamic allocas and partial extents are ignored. Old MIR
captures with stateless markers also stay conservative. Extending reuse beyond
the recognized pointer uses requires another complete access/escape proof;
`does_not_escape` alone never authorizes region sharing.

### Reloads made redundant by late register rewrites

After SETCC repair, late combining removes a contents-SSA reload into its
original still-unchanged register. Its version must be defined by a matching
store in the same block, at the same address and width, within a bounded
window. Register-unit writes and clobbers prevent reuse. A dword reload is
kept when its upper-half clearing is still needed. The store remains because
other paths can still read that version; the removed read forwards its state
input. This consumes the existing allocation and contents proof without
changing preservation or location choices.
