# Loop counters before selection

x86 now runs loop strength reduction instead (`doc/strength_reduction.md`),
which makes both decisions described here as consequences of its cost model:
the rotation is its post-increment exit test, counting down one of its
ICmpZero formulas. The two rewrites remain for preparation without a target
policy, and this document for the reasoning behind them.

`rotate_induction_updates()` (`llvm_transform/induction.py`) runs as part
of `isel_preparation()`, after GEPs are lowered and before selection. It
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
rotation in block layout its entry needs a `jmp`. In fib2 that jump runs on
every recursive call. fib2 is limited by its front end, where each taken
branch costs a fetch bubble, so one extra taken branch per call shows.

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

- `i` is an integer phi in the header of a natural loop, one its header
  dominates (`llvm_analysis/loops.py`), at least two bits wide.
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

## Effect

The loop becomes one block and its entry falls through, at the price of one
instruction in front of the loop. Measurements are in
`doc/benchmark_log.md`; timing it needs care, because such loops move with
the position of their code more than the change itself moves them.

## Counting down to the exit

`count_down_to_exits()` runs first and handles a different shape: a loop that
exits at `X == n` (or leaves while `X != n`), with `n` loop-invariant and
`X = i + k` for a counter `i`, and that also computes `n - Y` for some
`Y = i + k'`, possibly at a narrower width from the value `n` extends. queens'
inner loop does both:

```llvm
  %i    = phi i64 [ 0, %pre ], [ %i.next, %latch ]
  %done = icmp eq i64 %i, %n              ; n = zext i32 %row
  ...
  %left = sub nsw i32 %row, (trunc %i)    ; row - i
```

A second counter `c` then runs down: a phi carries `n - X + s`, and
`d = c - s`, computed at the top of the header, is `n - X`. The exit test
becomes `d == 0`, and `n - Y` becomes `d + (k - k')`, truncated where it was
narrower. The subtraction and the comparison with `n` go; on x86 the
decrement sets the flags the branch reads, as long as nothing in between
overwrites them, and `n - i` is at most one `lea`. This is one of the
formulas LLVM's loop strength reduction arrives at (llc's `subq $1, %rsi; jb`
and `leal 1(%rsi)` in queens).

It applies only where a difference `n - Y` exists to replace: otherwise the
second counter would cost an instruction per iteration and save the compare
only. Constants fold into the start value as in the rotation. After it, the
exit test compares with zero, which it leaves alone, and the old counter's
exit test is gone, so the rotation no longer applies to that loop either.

The old counter stays for its other uses, in queens the array index. Replacing
it by a pointer that advances with the loop would remove it entirely, as llc
does; that is the next step (below). Meanwhile the loop carries one more
register, which in queens makes the allocator borrow a callee-saved register
and restore it at the back edge (`TODO.md`, register allocation).

## What is left

- **Other exit tests.** Only an `icmp` feeding a `br` counts as reading the
  counter at the exit; a `select`, a `switch` or a compare combined with `and`
  do not yet.
- **Pointer counters.** A pointer that advances with the loop instead of a
  scaled index, as in queens' `(%rax,%r9,4)`: worth it only where the index
  counter then disappears, since x86 scales an index for free. That needs
  target knowledge about address forms, as a policy hook of the preparation,
  like `CSEPolicy` for placement.
- **Other exit tests for counting down.** Only `eq`/`ne` compares; an `ult`
  test against an invariant bound could count down as well where the counter
  cannot wrap.
- **Edge blocks holding a move.** The leaf path of fib2 still jumps: its
  return value `1` sits in the split edge to the return block. That needs the
  post-allocation hoisting of edge moves (`TODO.md`).
