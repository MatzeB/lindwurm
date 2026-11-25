# x86 macro-fusion scheduling

`X86MacroFusion.should_schedule_adjacent()` in `x86/macro_fusion.py` describes
profitable flag-producer/Jcc pairs. `x86_schedule` supplies this policy to both
schedulers, with the target's GPR/XMM pressure banks and reserved registers.
The code-generation driver supplies it to edge-move hoisting too. The generic
scheduler owns legality and pressure; the policy only classifies instructions.
A pair stays apart where joining it would cost a copy on a loop's back edge
(doc/scheduling.md, "The pressure scheduler"), unless the compare can read
the next value instead ("Rebasing a compare past an increment" below).

## CPU and encoding policy

Our generated LLVM 23 tables expose `TuningMacroFusion` and
`TuningBranchFusion`, including their per-CPU tuning sets. `X86Policy.features`
already incorporates target CPU, tune CPU and feature overrides. There are no
`TuningFuseCMPJCC`-style per-opcode flags in this pinned data. The LLVM sources
reviewed here use a target predicate in `X86MacroFusion.cpp`, rather than a
`TargetInstrInfo::shouldScheduleAdjacent` virtual method.

The classification follows the pinned LLVM
[X86BaseInfo.h](https://github.com/llvm/llvm-project/blob/f7e8e3d0bf7c9f5bfc8e7693ecad67cceda074ae/llvm/lib/Target/X86/MCTargetDesc/X86BaseInfo.h)
and [X86MacroFusion.cpp](https://github.com/llvm/llvm-project/blob/f7e8e3d0bf7c9f5bfc8e7693ecad67cceda074ae/llvm/lib/Target/X86/X86MacroFusion.cpp):

| Tuning | Producer | Branch conditions |
|---|---|---|
| Branch fusion | CMP, TEST | Any ordinary Jcc |
| Macro fusion | TEST, AND | Any ordinary Jcc |
| Macro fusion | CMP, ADD, SUB | Equality, signed and unsigned comparisons |
| Macro fusion | INC, DEC | Equality and signed comparisons |

The generator expands the encoding rules in
`x86/llvmtables/instruction_groups.py` into `MACRO_FUSION_KINDS`, keyed by
opcode objects. The scheduling policy uses those objects directly, including
its JCC and LEA checks, without matching instruction-name strings.

Only the documented register/immediate and register/memory forms participate.
Memory-immediate forms, memory-writing arithmetic, RIP-relative accesses, and
unclassified opcodes are conservatively excluded. The Jcc must consume this
producer's EFLAGS value. Adjacent instructions are an opportunity, not a promise
that an assembler's final byte placement permits hardware fusion.

Fine per-CPU differences beyond these broad LLVM tuning flags remain unmodeled,
as does OR/XOR fusion on newer AMD cores. Unknown forms do not acquire a fusion
preference by merely sharing an opcode prefix.
Fusion is not a general latency or loop-layout model. Taken-branch structure
and code placement can outweigh a reduction in retired slots; measurements
and the pre-rotation list-loop regression are in `doc/benchmark_log.md`.

## Places that can break a pair

An independent next-pointer load originally following a select belongs on both
paths after the diamond. `isel/lower_selects.py` moves such unconditional suffix
effects and their users into the merge, while protecting the select's inputs
including forward references. The memory operation then consumes the merge's
state. This avoids keeping its result live across the comparison and allows
in-place pointer advancement. Independent loads already before the select are
handled by the scheduler's legal adjacency/pressure decision.

Flag repair may unfold a memory comparison or rematerialize its flags. The
adjacency policy runs after that repair, so it sees the actual new producer.
It does not duplicate a load or relax memory order to obtain fusion. CMP/TEST
selection and subtraction-flag reuse still use their existing semantics;
unfusible conditions, such as parity after CMP, receive no preference.

Edge moves go before a flags producer when register dependencies allow that.
State-only joins between producer and branch emit nothing and do not split a
pair. A move needing the producer's result, or overwriting one of its inputs,
stays on the edge when hoisting would split a requested pair. No allocated
load is moved across a comparison using its old destination register.
Retaining a conflicting copy can retain an edge jump too. The current policy
prefers fusion without costing that post-allocation tradeoff; deciding when
removing the jump is worth more remains profitability work.

Late combine respects EFLAGS liveness. Its INC/DEC rewrites cannot replace
carry-dependent arithmetic, and its replacements emit in the original position.
Block layout may negate Jcc conditions, which preserves the policy's condition
families. Alignment is between blocks; these pairs are local to one block.
Register allocation may still insert transfers or change a folded-memory form;
there is no final general post-allocation clustering pass. Assembly regressions
cover the list and byte-load examples through all these stages.

## Rebasing a compare past an increment

A scan loop compares a table entry and advances its index:

```text
before                             after
loop:                              loop:
  cmp code, [table + 8 * i + 8]      i = lea [i + 1]
  i = lea [i + 1]                    cmp code, [table + 8 * i]
  jb loop                            jb loop
```

The scheduler reads the old index before it computes the next one, so that
the two share a register and the back edge needs no copy (doc/scheduling.md,
"Loop-carried values"). That puts the `lea` between the compare and its
branch, and the pair does not fuse. Moving the compare down past the `lea`,
as the clustering does for other instructions in between, would keep the
old index live next to the new one and cost a copy, so the pressure check
refuses it. The separated pair costs micro-operations: the whole huffbench
program issued about a fifth more of them than with its decoder's pair
fused.

`X86MacroFusion.rebase_read()` removes the obstacle. When a requested pair
cannot cluster, `schedule_adjacent()` in `scheduler/pressure.py` offers the
policy each instruction between them. If it is a 64-bit `lea` that adds a
constant to one register, and the compare reads that register only as the
base or index of its address, the compare reads the `lea`'s result instead
and its displacement drops by the constant, times the scale for an index.
Then the clustered order passes the same pressure and copy checks as any
other, or the rewrite is undone. The address must have no segment, be
absolute without a symbol or relative to a stack object (an indexed access
is never a modeled constant-offset one, so its offset may go below the
object), and its displacement must stay within 32 bits. A compare that reads
the register as a value too, or a `lea` with a second register, stays as it
is. After the rewrite the `lea` precedes the compare, and late combining may
turn it into an `inc`, whose flags the compare then overwrites.

The rewrite only happens for a pair the policy requests, so the CPU tuning
gate above applies. The address waits one more instruction for its index;
in a scan whose loop-carried chain is the index update itself that costs
nothing. `test/x86/schedule/fused_scan.mi` covers the rewrite and the cases
without it, `fused_scan_asm.mi` the assembly, and `cg.fused_scan.t` runs it,
from a stack table too. LLVM fuses this loop by unfolding the load instead,
one instruction more: a load, an increment, a register compare and the
branch. Measurements are in `doc/benchmark_log.md`, 2026-11-06.
