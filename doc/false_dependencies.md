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
the same instruction in the previous iteration. A call counts as a write of
every register it clobbers. At the start of the function, a register an
argument arrives in counts as written just before the first instruction;
the others as written long ago. This follows LLVM's `ReachingDefAnalysis`,
which numbers instructions per block and carries the last write of each
register unit across blocks, visiting loops twice (`LoopTraversal`). Here
the distance is found by walking back from each instruction instead, with
the clearance as the bound on the walk, which keeps it cheap without the
analysis.

`UNSCHEDULED` operations and dependency-only `NO_CODE` operations such as
`StateJoin` do not count toward instruction distance. A join still has an
ordered position in MIR; it simply emits no instruction to separate writes.

An instruction that reads its destination register anyway, a square root of
its own register, depends on it for real and is left alone.

Breaks go in block order, as in LLVM, and count as writes for the
instructions after them.

## What LLVM does beyond this

- **Undefined reads.** Instructions with an explicit source whose value
  does not matter, the VEX forms of the same conversions
  (`vcvtsi2sd %rax, %xmm15, %xmm1`), take any register there. LLVM first
  looks for a register not written recently (`pickBestRegisterForUndef()`)
  and breaks only if there is none; its clearance for them is 128. Selecting
  VEX forms will need this.
- **Integer instructions** that some processors execute with a false
  dependency on their destination (`popcnt`, `lzcnt`, `tzcnt` on older Intel
  cores) break the same way with `xor` of the register; a target hook can
  name them once they are selected.
