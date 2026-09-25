# Rotating loop counter updates

`rotate_induction_updates()` (`isel/induction.py`) runs as part of
`isel_preparation()`, after GEPs are lowered and before selection. It
rewrites a loop counter whose exit test reads the value from before its
update, so that the loop carries the updated value instead. The module's
docstring has the interface; this document has the reasons and what is left.

## The problem

fib2 of the llvm-test-suite has this loop (LLVM IR as clang emits it):

```llvm
loop:
  %i      = phi i64 [ %n, %entry ], [ %i.next, %loop ]
  %arg    = add i64 %i, -2
  %r      = call i64 @fib(i64 %arg)
  %i.next = add i64 %i, -1
  %last   = icmp ult i64 %i, 3        ; the exit test reads the OLD counter
  br i1 %last, label %exit, label %loop
```

At the branch the old counter is still needed and the updated one already
exists, so the two are live at once. Either the update happens on the back
edge, or it happens before the branch into a second register and the back
edge copies it back. Both put something on the back edge, which critical edge
splitting gives a block of its own: the loop has two blocks, and after
rotation in block layout its entry needs a `jmp`. In fib2 that jump ran once
per recursive call, 267M times, and with the other extra jump of the leaf path
it made our `fib` take one more taken branch per call than llc's. fib2 is
limited by its front end, and taken branches cost fetch bubbles there, so this
alone was a 10–20% difference in cycles.

## The rewrite

Given a header phi `i` whose back edges all pass `i.next = add i, s` with a
constant `s`, and nothing else uses `i.next`:

```llvm
loop:
  %i    = phi i64 [ %n + 1, %entry ], [ %i', %loop ]   ; now carries i - s
  %i'   = add i64 %i, -1                                ; the old counter
  %arg  = add i64 %i', -2
  %r    = call i64 @fib(i64 %arg)
  %last = icmp ult i64 %i', 3
  br i1 %last, label %exit, label %loop
```

The phi carries `i - s`; `i'` recomputes the old counter from it at the top
of the header and replaces every use; the back edge passes `i'` itself. The
update now comes before everything, the phi's value dies at it, and nothing
is left for the back edge: the loop is one block and the preheader falls into
it. In assembly:

```asm
	incq	%rdi            # entry: n + 1
	movq	%rdi, %r15
.L:	decq	%r15            # i', in place
	leaq	-2(%r15), %rdi
	callq	fib
	addq	%rax, %r14
	cmpq	$3, %r15
	jae	.L
```

This is the shape llc produces. LLVM gets it from loop strength reduction:
`OptimizeLoopTermCond()` makes the exit test a user of the incremented
counter, and the solver picks a counter biased by the step, `{n+1,+,-1}`, so
the compare keeps its constant. Here the bias is the whole transformation.

Wrapping arithmetic makes it exact for all values: `(i0 - s) + s` is `i0`
modulo the width, whatever `i0` is. It needs no `nsw`/`nuw`, which selection
drops anyway. A constant start value folds (`n = -2147483648` with step 1
starts at `2147483647`); any other gets an `add` in front of the entering
block's terminator.

## When it applies

- `i` is an integer phi in a loop header, at least two bits wide.
- All back edges pass the same `add`/`sub` of `i` and a constant, and that
  update has no other users. The common `icmp %i.next, %n` already tests the
  updated value, and then there is nothing to gain.
- The old value is wanted when the loop decides to exit: an `icmp` of it is
  the condition of a branch leaving the loop, or code after the loop reads
  it. Otherwise the scheduler already orders the reads of `i` before the
  update (`doc/scheduling.md`), and the two never overlap.
- No entering block's terminator produces the start value, which would leave
  no place for the start `add`.

The rewrite leaves `i'` with users besides the phi, so it does not match
again: the pass is idempotent.

## Register allocation

Rotated, the header argument dies at its first instruction while the updated
value lives across the loop, here across a call. The allocator used to pick
a header argument's register from the allocated predecessors, which at a loop
header means the entry edge only, and from the argument's own lookahead. It
chose the entry value's register, which the call clobbers, and the back edge
needed a copy. `_carried_preferences()` in `regalloc/regalloc.py` now lets
the value a not yet allocated back edge will carry lend its clobbers and
hints to the argument (`doc/regalloc.md`), so both share one callee-saved
register.

## Results

On the 14 llvm-test-suite benchmarks of `opt_report.md` it rewrites loops in
fib2, fibo, recursive (its `fib`) and nsieve-bits; the outputs stay llc's. Static counts: 1278 instructions to 1275, 50 `jmp` to 46. In fib2 the
taken branches drop from 2.98G to 2.70G, the loop-entry jumps of every
non-leaf call, and the executed instructions rise from 11.6G to 12.4G: the
`incq` in the preheader, and the padding of the now aligned loop, which the
preheader falls into (llc aligns and pads its loop the same way).

These benchmarks move by up to 25% with the position of their code
(`doc/block_layout.md`), so a single run says little. Averaged over eight
offsets of unexecuted padding in front of the code, cycles on a performance
core:

| | before | after | llc |
|---|---|---|---|
| fib2 | 5.04G | 4.80G | 4.04G |
| recursive | 1.64G | 1.53G | 1.80G |

At the offset the unpadded build happens to have, fib2 measured 4.36G before
and 4.55G after.

## What is left

- **Other exit tests.** Only an `icmp` feeding a `br` counts as reading the
  counter at the exit; a `select`, a `switch` or a compare combined with `and`
  do not yet.
- **Loop strength reduction proper.** Pointer counters instead of scaled
  indexes, as in queens' `(%rax,%r9,4)`, and counting down to zero so that the
  `dec` sets the flags the branch reads, need target knowledge about
  addressing modes and flag reuse. They would come in as a policy hook of the
  preparation, as `CSEPolicy` is for placement.
- **Edge blocks holding a move.** The leaf path of fib2 still jumps: its
  return value `1` sits in the split edge to the return block. That needs the
  post-allocation hoisting of edge moves (`TODO.md`).
