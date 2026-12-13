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

Contents end at `x86_duplicate_branch_tails`, which removes them first. Late
combining (forwarding a spill store to its reload) and block merging (slots
that may stand for each other) are the last to read them, before layout: later
passes keep the order of memory accesses, and the addresses are numbers by
then. Two later decisions see them go, as both ask whether a block's values
stay inside it, and contents that another block reads no longer count:
`forwarding_blocks()` skips more blocks that hold only a jump when
`duplicate_branch_tails()` looks for predecessors, and
`duplicate_jump_targets()` copies more blocks. Contents are no reason against
either, as no code moves them along an edge. Kept, they cost time where a loop stores to many slots. Its header has an argument for the
contents of each, and once the header is copied, every slot has two
definitions that reach each join behind them, so that each join takes an
argument per slot, and so do the joins behind a copy of that one. An XNNPACK
kernel with 820 such arguments, whose loop is a chain of masked loads, got one
per slot in most of its blocks, a thousand times as many.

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

### Not done: store windows above escaping objects

A callee given the address of a local may store past the bytes it was asked
to. glibc's AVX-512 `memset` and `memcpy` write one masked 32-byte vector for
any size below 32, and store forwarding treats a masked store as covering all
32 bytes: a load from any of them, masked or not, that issues while the store
is in flight waits for it to retire. Measured on Skylake in a work report
(Folly `u64ToStringClib`, a pushed argument reloaded right after the `memset`
that clears a `std::string` buffer 24 bytes below it) and on Zen 5 with a
microbenchmark. Frame layout could keep
the slots it reloads out of the 32 bytes above every address into an
escaping object, up to the object's last byte plus 31. Five variants were
tried on branch `claude_3_ii3`:

- `99e0a61a`: no reloaded slot, pushed register, pushed store or frame
  record in any escaping object's window; escaping objects take no holes.
- `0b87d88f`: the same, for escaping objects below 32 bytes only, since
  from 32 bytes glibc stores unmasked vectors ending at the buffer's end.
  It misses the report's own case: the buffer inside a 32-byte
  `std::string` starts at +16, and a short store there reaches 16 bytes past
  the object.
- `4f1e1fd5`: only slots read within 16 instructions after a call in its
  block, before another call, stay out of the windows, and the pushes and
  frame record only where a return follows a call that soon; every other
  slot may fill a window.
- `b9efd872`: as `4f1e1fd5`, but an escaping object read after a call (an
  out-parameter) is not itself guarded. This was the best: it guards the
  hazard, including the `std::string` and `frexp(x, &e)` shapes, at a
  fraction of the first variant's cost.
- `aaf35403`: `b9efd872` with escaping objects at the far end of the frame
  from its address register. It moved hot, directly indexed arrays out of
  8-bit displacement range and cost the most executed bytes.

It is parked: our own frames never showed the hazard (in
`u64ToStringClib` only the pushed RBX, popped at return, lies in the
window), and every variant costs stack and turns 8-bit stack displacements
into 32-bit ones, which instruction counts do not see. `b9efd872` still
cost gobmk and sqlite3 many executed 32-bit RSP displacements, because
slots read right after a call moved above the windows of their escaping
arrays; `doc/benchmark_log.md` (2026-12-07) has the counts. To revive it, start from
`b9efd872` (on `claude_3_ii3`, with `X86Policy.call_store_window` and
`cg_test.py --call-store-window`), and place the guarded slots below the
escaping objects rather than above their windows.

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

For address-taken objects, `isel/alloca_lifetime.py` follows pointer casts,
byte offsets, selects and block arguments. It checks explicit accesses, calls
and pointer stores against whole-object lifetime markers. Escape through a
call or store does not extend the object's lifetime. LLVM prohibits stores
to a dead object and defines loads from a dead stack object to yield poison.
See [LLVM object lifetime](https://llvm.org/docs/LangRef.html#object-lifetime).
A capture promise still matters to consumers of `does_not_escape`. Both
call-site and declaration attributes count. An unordered pointer comparison
requires its whole block to be in scope for each tracked object it observes.
Other unmodeled pointer uses reject the proof.

The analysis follows dead and live states over generic MIR's state def-use
edges, independent of unscheduled operation order. It walks only the region
between an object's markers, forward from the starts and backward from the
events, since the object is dead everywhere else: a map initializer has a
temporary per inserted key, each alive for a few blocks of thousands. Every explicit access must
receive only live state, so a call or access before the first start prevents reuse. Each
start must receive dead state, each end must receive live state, and returning
paths must close the region. Successful objects carry `lifetime_scoped=true`
and remain opaque to contents reconstruction. Frame layout colors their final
regions separately from contents-SSA objects. Early LEAs do not access storage.
`lifetime_calls.ll` covers calls with and without capture promises, early
accesses, unmarked objects, derived and merged pointers, branch/loop regions,
address observations and overlaps. `lifetime_throw.ll` throws through shared
objects: cleanups that read their object and resume, nested invokes, a
rethrow, storage reused behind a handler, loops entered again from a handler,
and callees that leave the function while an escaped object is live. Its
cases fail when the conflict rule checks only one direction or forgets what
is live into a landing pad. `lifetime_region_fallback.mi` checks removed
boundaries and moved direct accesses after the proof was recorded.
`lifetime_scope_proof.mi` reverses the physical order of calls while
preserving their state dependencies. Runtime checks use both frame policies.

A second return of a returning-twice call reenters the frame on an abnormal
edge through the function's dispatch block (doc/returns_twice.md), which
the liveness of both colorings sees like any other edge: slots live into an
arrival stay apart from what overlaps them on either path, and others share.
`lifetime_nonlocal.ll` checks direct and indirect setjmp/longjmp and an invoke
whose normal edge alone ends a local's lifetime.

Unknown pointers, dynamic allocas and partial extents are ignored. Old MIR
captures with stateless markers also stay conservative.

### Reloads made redundant by late register rewrites

After SETCC repair, late combining removes a contents-SSA reload into its
original still-unchanged register. Its version must be defined by a matching
store in the same block, at the same address and width, within a bounded
window. Register-unit writes and clobbers prevent reuse. A dword reload is
kept when its upper-half clearing is still needed. The store remains because
other paths can still read that version; the removed read forwards its state
input. This consumes the existing allocation and contents proof without
changing preservation or location choices.
