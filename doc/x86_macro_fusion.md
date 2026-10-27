# x86 macro-fusion scheduling

`X86MacroFusion.should_schedule_adjacent()` in `x86/macro_fusion.py` describes
profitable flag-producer/Jcc pairs. `x86_schedule` supplies this policy to both
schedulers, with the target's GPR/XMM pressure banks and reserved registers.
The code-generation driver supplies it to edge-move hoisting too. The generic
scheduler owns legality and pressure; the policy only classifies instructions.
A pair stays apart where joining it would cost a copy on a loop's back edge
(doc/scheduling.md, "The pressure scheduler").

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
