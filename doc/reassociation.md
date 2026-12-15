# Reassociation for the critical path

`ir_transform/reassociate.py` rewrites `t = a op b; s = t op c` into
`t = a op c; s = t op b` where `b` is ready later than `a` and `c`, as LLVM's
MachineCombiner does with `TargetInstrInfo::getReassociationPatterns()`. The
late operand then waits for one operation instead of two, and the inner one
runs while `b` is still being computed. `x86/reassociation.py` says what it
needs of x86.

## The case

BLAKE2b's mixing function updates `a = a + b + m` twice per step, with `b`
the result of the previous rotation and `a` and the message word `m` long
ready. With `(a + b) + m` the step's recurrence runs through both additions;
llc emits `addq m(%rsp), %rax; addq %r13, %rax`, the message word first.
clang's IR has both orders; which one a sum gets depends on its reassociation
pass and on the round. `blake2b_compress`'s 12 unrolled rounds are one block,
so every sum's depth is known inside it.

## Loop-carried sums

The ordinary depth model sees a loop argument as ready at the start of
its block. For an accumulator, the backedge instead waits for its update.
A chain such as `(carry + divisor) + dividend` repeats both additions on
that dependency. Reassociating to `carry + (divisor + dividend)` leaves one
addition on the recurrence. The divisor can come from inline assembly and
the dividend from a load. Neither producer moves.

The pass follows a backedge directly to its loop header or through a
single-entry latch. It traces a chain of one associative operation family
from the updated block argument back to its input. Local data dependencies
must identify exactly one carried operand at each step. An operand that
also depends on the accumulator, even through an address or a different
operation, stops this special case. The pass prefers the carried input
in the outer operation and puts it first when both slots are interchangeable,
so it can remain in its register. The middle sum must have one reader,
and the pair must span the complete update between two observations
of the accumulator (including its header argument or backedge update).
The pass leaves longer unobserved sums in their established register,
where forming a separate partial sum can add a move or another add; the
swaps that keep a register busy longer (below) still form one where the
block's pressure fits and no instruction is added.

## Where it runs

The pass runs on scheduled machine MIR between scheduling and register
allocation. The ordinary transform swaps two operands. When the new
inner input is scheduled later, a pure inner operation can move down
next to its reader. The selected instructions stay the same.

Only blocks of loops take part, where a cycle saved on a chain is saved again
in every iteration, as cmov conversion considers innermost loops only. In
straight-line code the gain is a cycle once, and the operands that trade
places can cost an instruction after allocation: `(x + s1) + s2` with `x` a
call's late result and `s1`, `s2` values allocation keeps in stack slots
reads both slots in additions to `x`'s register, `(s1 + s2) + x` needs one
of them loaded into a register first.

The first version reassociated generic MIR in front of instruction selection,
target-neutral and where selection would form LEAs and fold loads on the new
shape. It found the same sums, but the scheduler then saw other trees: its
Sethi-Ullman order computes an operand's whole subtree first and takes the
one with the larger register need, and on `blake2b_compress` that gave
another schedule with more values in stack slots, which cost more than the
shorter chains save. Swapping after scheduling is what the hand edit that
found the case did to the assembly. LLVM's MachineCombiner runs before its
machine scheduler, whose bottom-up list scheduling follows latencies itself.

## Depth

The depth of a value is the longest path to it from the block's inputs, block
arguments and values of other blocks at depth 0, through register operands,
each operation adding its latency (`target.latency`, for x86
`instruction_latency()` of `x86/latency.py`). State operands order memory
and add nothing. Operations are visited in schedule order with their depths
updated as they change, so along a chain of sums the late value moves outwards
one step per operation. A swap must shorten the outer result's depth:

    before = max(max(da, db) + L, dc) + L
    after  = max(max(da, dc) + L, db) + L      (b the later of a and b)

## Conditions

- The target names a family per operation (`target.family`): kind and the
  indices of its two operands. Operations of a family compute the same
  associative and commutative function of their pair, as `LEA64r` of base
  plus index and `ADD64rr` do, by width. x86 has additions (LEA and ADD),
  AND, OR, XOR and IMUL in their register forms.
- The inner operation is in the outer one's block, of the same family, and
  only the outer operation reads it. Neither operation's other results are
  read: the flags of an x86 ADD or XOR depend on how the sum was formed.
- The two operands that trade places are not tied, so allocation never needs
  a copy for a value that lives on, and take the same register class.
- The two operations read as many loads from memory as before. A load that
  selection left to allocation to fold (`target.folded_load`, for x86 a plain
  `MOV64rm` or `MOV32rm` with one reader) can be read by an x86 operation
  from memory, but one operation reads only one of its pair so: two such
  loads must not meet in the inner operation.
- No register stays busy longer. `b` is read at the outer operation instead
  of the inner one; if it dies there and the schedule has put other work
  between the two, it lives across that work. That is allowed only where `c`,
  now read at the inner operation, stops living there in exchange. A value
  of another block counts as living on, through the whole loop. In SHA-256's
  rounds the sums of `h + Σ1(e) + Ch(e, f, g) + K[i] + W[i]` are such cases,
  and swapping them spilled more.
  Since such swaps also shorten chains that matter, a block outside an
  explicit recurrence first takes them too (`--reassociate-lengthen`, on by
  default) and keeps them only where its peak pressure afterwards stays
  within each register bank, or does not rise in a bank it exceeded
  already; otherwise it is redone without them. CPython's `k_mul` is the
  case: in `carry = (carry + z[i]) + a[i] * f` the product is scheduled
  between the two sums, and adding the carry last keeps `z[i]` and the
  carry live across the multiply but takes one sum per digit off the
  carry's chain, as MachineCombiner does.
- Where the schedule computes `c` between the inner and the outer operation
  (a load right in front of its reader), the inner operation moves down to
  the outer one if it writes nothing but its result. A flags write could land
  inside another flags value's lifetime, which x86 cannot spill.
- A swap that shortens an explicit recurrence can move a pure inner
  operation to a later input even when it lengthens a live range. A
  clobber between the sums rules it out. Trial schedules must fit the
  target register banks or raise an over-capacity peak by at most one
  register. This allows the previous accumulator and the independent
  input to stay live in place of their former sum. If the block exceeds
  that allowance, use the ordinary reassociation path.

## Left out

- Displacements and scaled indices: a LEA with either is no plain sum.
- Commuting a tied operation (`XOR64rr` with the late value in its tied
  operand) to free the late operand, and moving flag-writing inner operations
  across stretches without live flags.
- Vector integer operations and floating-point arithmetic with reassociation
  flags, both of which MachineCombiner also covers.
- Trees of more than two operations rebalanced at once: chains move one step
  per operation.
