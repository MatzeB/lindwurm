# Infinite loops

A loop without an exit, such as `for (;;)` or Rust's `loop {}`, has no path to
the function's exit. Several things then break or need special cases:

- post-dominance, and control dependence derived from it;
- backward data flow that starts from the exits;
- values that should stay live to the return, such as callee-saved registers
  and the stack pointer;
- the assumption that the CFG reaches the exit from every block.

Our solution is a pseudo-branch that looks like a conditional jump but always
takes its loop edge. Its other edge leads towards the exit, so values can be
kept alive along it, and the CFG and post-dominance always have a way to the
exit. This note collects how other compilers handle the problem and the
pitfalls they found with this design, and says how ours meets them ("In this
backend" at the end). Its first user is unwind information
(doc/x86_unwind.md), whose callee-saved values must stay alive in loops that
never end.

## Prior art

### Materialized never-taken branches (our approach)

- **HotSpot C2, `NeverBranch`.** C2 inserts a bogus exit into infinite loops,
  so that they are treated as loops with an exit leading to Root. Just before
  code emission, `PhaseCFG::convert_NeverBranch_to_Goto()` turns it back into
  an unconditional jump. That conversion leaves blocks unreachable, which a
  later fix removes transitively
  ([jdk17u backport](https://git.openjdk.org/jdk17u-dev/pull/979.diff)).
- **V8 TurboFan, `Branch(Always)` (2015).** V8 replaced its special `Terminate`
  node with an ordinary `Branch` whose condition is `Always`: it evaluates
  like `true` but can never be folded. The commit says `Terminate` "was kind
  of adhoc and didn't work for the CFG": keeping the end block connected took
  "all kinds of weird hacks", and post-dominance and control dependence could
  not be computed ([875263004](https://codereview.chromium.org/875263004)).
  A few months later V8 revived `Terminate` and removed "the weird Always
  operator", without a stated reason
  ([1123213002](https://codereview.chromium.org/1123213002)). Later it
  connected loops while building the graph instead of during control
  reduction ([1155683004](https://codereview.chromium.org/1155683004)).
- **LLVM AMDGPU.** `AMDGPUUnifyDivergentExitNodes` rewrites every infinite loop
  to `br i1 true, label %loop, label %DummyReturnBlock`, because the
  structurizer requires a single exit
  ([D46340](https://reviews.llvm.org/D46340),
  [infinite-loop.ll](https://llvm.googlesource.com/llvm/+/master/test/CodeGen/AMDGPU/infinite-loop.ll)).

### Fake edges for analyses only

- **GCC.** `connect_infinite_loops_to_exit()` adds `EDGE_FAKE` edges to the exit
  block, and `remove_fake_exit_edges()` removes them after the pass that
  needed them ([cfganal.h](https://gcc.opensuse.org/gcc-doxygen/cfganal_8h.html)).
  Passes that forgot to add them miscompiled or hung:
  - PRE treated a block in an infinite loop as having only itself as
    successor ([2004 patch](https://gcc.gnu.org/legacy-ml/gcc-patches/2004-07/msg01580.html)).
  - If-conversion saw an arbitrarily chosen post-dominator as a join block
    ([PR70916](https://gcc.gnu.org/ml/gcc-patches/2016-05/msg00242.html)).
- **LLVM `PostDominatorTree`.** The tree used to strip infinite loops ahead of
  time, which only caught self-loops; other infinite loops were ignored and
  could leave an empty tree (PR 24415). Daniel Berlin's D29705 instead connects
  a back edge of each infinite loop to the exit, as GCC and the textbooks do.
  Jakub Kuderski's D35851 completed this with virtual roots during
  construction, without changing the IR, and taught the incremental updater
  about reverse-unreachable regions
  ([D35851](https://reviews.llvm.org/D35851),
  [D30890](https://reviews.llvm.org/D30890)). The review notes that there are
  many correct ways to choose the roots, so the result is somewhat arbitrary.

### Frequencies of loops without exits

- **LLVM `BlockFrequencyInfo`.** A loop without exits has no exit mass to
  derive its scale from. `BlockFrequencyInfoImpl` gives it the fixed scale
  `InfiniteLoopScale`, 4096 iterations per entry, rather than an infinite
  one, so its body ranks hot without dwarfing everything else.

### Keep-alive edges (libFirm)

libFirm's End node takes keep-alive inputs: a block of every potentially
endless loop and the loop's memory Phi. These inputs are exempt from SSA
dominance. They keep the loop connected to the graph, and the memory Phi keeps
the loop observable, so that memory operations are not moved across it.

This puts duties on two sides:

- Frontends must call `keep_alive()` on a block of each loop that may not
  terminate, and `get_store()` so that a memory Phi exists.
- Optimizations must not remove a memory Phi that refers to itself.

As a side effect, Phi and Block nodes can have the End node among their users,
and the out-edges keep dead but reachable code alive
([Endless Loops](https://pp.ipd.kit.edu/firm/Endless_Loops.html),
[Edge Types](https://pp.ipd.kit.edu/firm/Edge_Types.html)). This serves the
same purpose as our pseudo-branch, without an edge that CFG passes see.

### Semantics: forward progress in LLVM IR

A separate but related problem: LLVM used to assume that every loop
terminates and deleted side-effect-free infinite loops. Rust's `loop {}`
(rust#28728) and C's `while (1);` are defined to loop forever.

- Rust first inserted `llvm.sideeffect` at back edges
  ([D38336](https://reviews.llvm.org/D38336?id=116888),
  [rust#59546](https://github.com/rust-lang/rust/pull/59546)).
- LLVM then made forward progress opt-in through the `mustprogress` attribute
  ([D85393](https://reviews.llvm.org/D85393),
  [discussion](https://internals.rust-lang.org/t/resolving-rusts-forward-progress-guarantees/12003)).

The lesson for a fake exit is that it must never let a pass conclude that the
loop terminates.

## Pitfalls of a never-taken branch

1. **Every pass that inspects loop exits must recognize it.** C2's bug history
   shows how far this reaches:
   - `only_has_infinite_loops` had to be rewritten to skip `NeverBranch`
     exits
     ([JDK-8297642](https://gitea.hb.dhbw-stuttgart.de/stan/jdk-24/commit/d562d3fcbe22a0443037c5b447e1a41401275814)).
   - Shenandoah's barrier expansion asserted "unexpected infinite loop graph
     shape"
     ([JDK-8244721](https://gitea.hb.dhbw-stuttgart.de/stan/jdk-24/commit/35a7eff951e2f5cd2e9da0239412c6210d8b52ad.patch)).
   - The loop membership of the branch and its projection had to be fixed
     ([JDK-8338100](https://gitea.hb.dhbw-stuttgart.de/stan/jdk-24/commit/0ddf54e222104469669f611804ae55e2685f54fb.diff)).
2. **Side effects must not move to the exit.** A store that is sunk or promoted
   out of the loop onto the fake exit never executes, although it executed
   inside the loop. C2 has an assertion in this place,
   `try_move_store_after_loop`
   ([JDK-8336830](https://git.openjdk.org/mobile/commit/0c14579fef902f0501d0510bdc32e8cece34834a)).
3. **The fake path must not do anything that matters.** AMDGPU's dummy return
   skipped the exports a fragment shader must make at its end, and this hung
   the GPU when all threads were killed
   ([fix](https://code.ornl.gov/llvm-doe/llvm-project/-/commit/0994c485e61322a04e580d83617eab547292aba2)).
4. **The branch must not be foldable or invertible.** This is why V8 needed
   `Always` rather than the constant `true`. In our backend that covers branch
   folding, cmov conversion, tail duplication, branch inversion in block
   layout, and the CSE and rematerialization of flags. A dedicated opcode
   without a condition operand avoids the question.
5. **Dead-code elimination may delete the loop.** *(Our inference; the sources
   above do not state it.)* With a fake exit, a DCE based on post-dominance
   or control dependence finds the loop body control dependent on a branch
   whose condition is dead, and may remove the loop entirely. The
   pseudo-branch has to count as live.
6. **Probabilities and frequencies.** The fake edge needs probability 0, or a
   "never" marker. Otherwise frequency estimates treat the loop as finite and
   colder than it is, which skews spill placement and block layout. The exit
   block should be laid out cold, or dropped at emission as C2 does.
7. **Keeping values alive costs registers.** Whatever flows along the fake edge
   stays live through the whole loop. That includes callee-saved values and
   the stack pointer bound for the return, which may force saves or spills
   that the loop never needed. This is harmless but not free, so the edge
   should carry only what must stay live.

## Summary of the prior art for our design

The approach is sound and has the strongest precedent of the alternatives
(C2, briefly V8, AMDGPU). Compared with fake edges that exist only during
analyses (GCC, LLVM's post-dominator tree), it cannot be forgotten: GCC's bugs
came from passes that never added the edges. The price is the reverse: every
transformation sees the edge and must treat it as never taken. In practice
that means:

- a dedicated opcode with no condition operand, rather than a conditional
  jump on a constant;
- probability 0 on the fake edge;
- no sinking or moving of side effects into its target;
- turning it into a plain jump right before emission, then removing the blocks
  that become unreachable.

## In this backend

`llvm2mir()` calls `end_infinite_loops()` (isel/infinite_loops.py) at the
end of transfer, giving each infinite loop its way out before returning: the loops are the
parts of the CFG from which no return or trap is reachable and which cannot
be left, and one jump in each becomes the generic `LOOP_INFINITE`
(mir/infinite_loops.py), `g.loop_infinite` in MIR, which instruction
selection keeps as it is. Its control flow shape is `ALWAYS`
(mir/mioperation.py): two edges, control always continues on the first, the
second is never taken. The second leads to a block of its own holding
nothing but an `unreachable`; a loop whose blocks all end in conditional
branches gets a block of its own on one of its edges for the
pseudo-branch. In a function with unwind tables, selection makes that
`unreachable` an `UNREACHABLE_KEEP`, which reads the caller's values of the
callee-saved registers (doc/x86_unwind.md), the one thing so far that has
to stay alive through an endless loop; elsewhere a plain `UNREACHABLE`.

A later pass can make a loop endless as well: switch lowering turns a switch
on a constant into a jump, which can take a loop's only way out away. It
calls `end_infinite_loops()` after removing the blocks nothing reaches any
more, as the transfer does. Without that, the caller's values of the
callee-saved registers are not alive in the loop, its blocks may take those
registers without saving them, and the unwind rows cannot name the caller's
values at the loop's calls. The MIR verifier does not check that every block
reaches an end, since standalone MIR, as analysis tests and asm2mir write
it, may keep its loops closed.

How the pitfalls above are met:

1. **Passes that inspect exits.** `ALWAYS` is a shape of its own, not a
   conditional branch, so the passes that switch on shapes have to say what
   they do with it: verification, block layout, the cost model and emission
   treat its first edge like a jump and never its second, as they do the
   landing pad edge of an invoke. Edge-move hoisting, cmov conversion and
   tail duplication handle conditional branches only and leave it alone,
   as the generic passes before selection, which rewrite `g.br` and
   `g.switch`, do.
2. **Side effects moving to the exit.** The verifier (`mir/verify.py`)
   requires the block behind the second edge to have that edge as its only
   predecessor and to hold nothing but one terminator without edges, the
   `unreachable` or the trap selected for it, in every MIR from the first
   on. Placement
   has nothing to sink there, as the trap reads entry arguments only, and
   edge code goes in front of the source's terminator, never into the
   successor; the rule makes sure it stays that way.
3. **The fake path doing something.** It holds nothing but the end of a
   block that nothing leaves, and is not emitted.
4. **Folding and inverting.** `LOOP_INFINITE` has no condition operand and
   no flags, so nothing folds, inverts or rematerializes a condition.
5. **Dead-code elimination.** The pseudo-branch is a terminator, which no
   pass removes; the trap is a `NORETURN` terminator with side effects.
6. **Probabilities.** The second edge gets 1 in 4096, not the least
   probability there is. Block frequencies then give the loop 4096
   iterations per entry, the scale LLVM's block frequencies give a loop
   without exits (`InfiniteLoopScale` in BlockFrequencyInfoImpl). A
   probability near 0 would make the loop's body look as hot as nothing
   else in the program, which skews spill placement, hoisting and layout
   towards a loop that has no claim to that; before the pseudo-branch, our
   frequencies made such loops infinite and only `bounded_weight()`'s cap
   kept that finite. The trap's block is as cold as a block after a loop
   that runs 4096 times. Emission leaves out the blocks only a never-taken
   edge reaches (`emitted_blocks()` in mir/emitted_blocks.py), and so do
   the unwind rows, which follow the emitted addresses.
7. **Registers kept alive.** The trap carries only the caller's values of
   the callee-saved registers, which the function's unwind information has
   to describe anyway, and they cost nothing where they stay in their
   registers. RSP is not among them: frame lowering does not need it there.
