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
Incoming/outgoing ABI storage and objects still opaque after access analysis
keep their existing treatment. Private objects carrying contents SSA are
eligible; callers using allocation and layout directly without reconstruction
simply retain separate offsets.

The outgoing argument area remains reserved at the bottom. In first-reference
order, layout allocates each color once with its maximum size and alignment,
then gives every member that offset. Uncolored locals retain independent
storage. Pushed registers and any frame-pointer record remain at the top;
final call alignment and displacement checks are unchanged. All accesses keep
their original `StackObject`, including subobject offsets and contents types.

Coloring is enabled by default. Both `cg_test.py` and `llpc` accept
`--stack-coloring` and `--no-stack-coloring`. The latter disables offset sharing
without removing contents SSA or changing push selection. Programmatic callers
can set `CGContext.stack_coloring` or pass `stack_coloring=False` to
`x86_layout_frame`. The generic algorithm is described in
[stack_coloring.md](stack_coloring.md).

## Remaining alloca work

Fixed allocas start opaque; only those with proven direct access coverage are
promoted to contents SSA. Selection validates but discards
`llvm.lifetime.start` and `llvm.lifetime.end`; their presence does not currently
shorten a frame object's lifetime. Supporting address-taken alloca reuse needs
complete access/escape information and lifetime analysis that remains safe
when address materialization moves across markers. Spill contents SSA and
offset sharing already exist independently of that work.
