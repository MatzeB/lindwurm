# False dependencies on partly written registers

`scheduler/false_dependencies.py`, after LLVM's `BreakFalseDeps`
(`llvm/lib/CodeGen/BreakFalseDeps.cpp`) and the reaching-definition
analysis it uses. It runs last before emission.

## The problem

Some instructions write only part of their destination register and keep
the rest. The processor has to merge the two, so the instruction waits for
the register's previous value even though the program never reads it: a
dependency that exists only in the hardware. When that previous value is the
end of a long computation, the instruction waits for all of it. Two loop
iterations that are independent in the program then run one after the
other, because the register allocator happened to reuse the register of one
iteration's last result for the next iteration's first instruction.

The way out is to write the whole register first with an instruction the
processor knows to depend on nothing, a zeroing idiom. Register renaming
handles it without an execution unit, and the partial write that follows
depends only on it.

## When to break

A break costs an instruction, so it goes only where the dependency can
hurt: where the register was written recently. The target names the
instructions and a preferred *clearance*, the number of instructions that
should lie between the last write of the register and the instruction; a
write further back has most likely completed by then. The pass measures
the actual distance and breaks where it is smaller.

The distance is the smallest over all paths into the instruction, counted
in instructions of the final block order: back through its block, then
through each predecessor, around loops too, where the last write is often
the same instruction in the previous iteration. At the start of the
function, a register an argument arrives in counts as written just before
the first instruction; the others as written long ago. This follows LLVM's
`ReachingDefAnalysis`, which numbers instructions per block and carries the
last write of each register unit across blocks, visiting loops twice
(`LoopTraversal`). Here the distance is found by walking back from each
instruction instead, with the clearance as the bound on the walk, which
keeps it cheap without the analysis.

A call counts as a write of its results only, not of the other registers
it clobbers. LLVM's definitions are register operands, and the register
mask of a call is none of them. A callee's last write of a register lies
at least its return before the instruction; counting every clobbered
register as written at the call instead put a zero in front of each
conversion of a loop that follows a call, since no register reached the
clearance of 128 there, although the loop never touched `%xmm15`. Taking
the highest cold register as an undefined source (below) keeps this safe
across calls in practice. Counting clobbers again on top of that was tried
once more: it put a zero after every call within reach of a conversion and
made nothing faster, since the source a callee leaves alone needs none.

`UNSCHEDULED` operations and dependency-only `NO_CODE` operations such as
`StateJoin` do not count toward instruction distance. A join still has an
ordered position in MIR; it simply emits no instruction to separate writes.

An instruction that reads its destination register anyway, a square root of
its own register, depends on it for real and is left alone.

Breaks go in block order, as in LLVM, and count as writes for the
instructions after them.

## Undefined VEX source lanes

Scalar integer conversions, including their folded memory forms, represent
their unused VEX upper-lane source with an ARBITRARY XMM value instead of a zero definition. After allocation and
layout, `x86/false_dependencies.py` fixes each such operand to a physical
register, following LLVM's
[pickBestRegisterForUndef](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/BreakFalseDeps.cpp).
It first reuses a defined floating input of the same class, when present:
waiting for that register is already a true dependency. Otherwise it searches
the class from its highest register down for the greatest clearance, stopping
at the first that reaches 128 instructions; if none does, the destination
takes the zero among equally recent ones, since it is dead in front of the
conversion. Starting from the top is what llc's choice amounts to: it picks
`%xmm15` wherever it can. It matters across calls, which count as writes of
their results only (above): a callee writes its own registers from the bottom
of the class, so a low register the caller never writes may well have been
written just before the return. Misc/mandel converts a column right after the
`hypot` of the previous point and took `%xmm4` as the cold source, which
`hypot` writes: every point waited for the previous one. On AVX-512 the
class includes xmm16 to xmm31 (`x86/evex.py`, doc/x86_vectors.md); the
search stays below them while the destination does, since a source there
would need the longer EVEX encoding, and `x86_use_evex_forms()` gives the
EVEX opcode to a conversion whose fixed source is up there. A conversion into the low half
of a YMM value writes the XMM register inside the YMM one it is assigned
(`x.vr256<sub_xmm>`), and that XMM register is its destination here. A register untouched in the loop
can supply all its conversions without a zero in each iteration. The distance
accounts for predecessors, backedges and entry definitions as above.

A source with less clearance gets a zero only when its register is dead
before the conversion. Sparse SSA liveness, walked backwards within the
block, supplies that check; ARBITRARY operands themselves are never live.
A live invariant can therefore supply the unused lanes without destroying
its value. Defined passthrough operands are never renamed. This applies only
to scalar conversions and unary operations whose upper lanes are unobserved;
vector lane semantics are unchanged.

## Whole writes with a false dependency

Some processors execute `popcnt`, or `lzcnt` and `tzcnt`, with a dependency
on the previous value of their destination although they write all of it
(Intel cores before Cannon Lake and Ice Lake; LLVM's TuningPOPCNTFalseDeps
and TuningLZCNTFalseDeps). LLVM's `hasPartialRegUpdate()` lists their 32-
and 64-bit forms for those tunings, from registers and from memory, and
`x86/false_dependencies.py` does the same with the function's policy. They
take the same clearance as the conversions, and their break is
`xorl %e, %e` (`MOV32r0`), which writes the whole 64-bit register. It
writes EFLAGS too, which are dead in front of these instructions since they
write them. A count of a loop's loads thus starts each iteration with its
own zero, as in LLVM's output.
