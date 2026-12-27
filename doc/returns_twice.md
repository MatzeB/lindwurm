# Returning twice: setjmp, vfork and abnormal edges

A call marked `returns_twice` (`setjmp`, `_setjmp`, `sigsetjmp`,
`__sigsetjmp`, `vfork`, `getcontext`, or any call site or callee with the
attribute) can return a second time, after control has left it: `longjmp`
from a callee, a `vfork` child's `_exit`, `setcontext`. The second return
arrives at the same address as the first, with the stack pointer and the
callee-saved registers the jump buffer saved, the result register set by
the jump, and the other registers undefined. `__builtin_setjmp` is the same
without a library: `llvm.eh.sjlj.setjmp` stores the address where a
`llvm.eh.sjlj.longjmp` resumes into the buffer the front end has filled
with the frame address and the stack pointer.

Neither control transfer is an edge of the LLVM CFG. Everything that relies
on the CFG to tell what is live, what memory holds and which code runs
before what is then wrong across it: a value kept in a register, a load
forwarded from a store that the jump bypasses, a stack slot shared with
another one whose lifetime the second return reopens. This document
describes the model that makes those edges explicit in MIR, so that
liveness, state and slot lifetimes come out right without special rules.

## What GCC and LLVM do

GCC gives the jumps CFG edges. A call that can make an abnormal goto, one
not `leaf`, ends its block and gets an abnormal edge to a single
`ABNORMAL_DISPATCHER` block per function, which has an abnormal edge to
each returns-twice call. SSA values flowing over abnormal edges are marked
`SSA_NAME_OCCURS_IN_ABNORMAL_PHI` and keep one location; the register
allocator keeps pseudos that live across a setjmp out of hard registers
(`-Wclobbered` warns about the ones the C rule leaves undefined).
Returns-twice calls are never duplicated or merged.

LLVM has no such edges. The `returns_twice` attribute makes the function
`exposesReturnsTwice()`, which disables tail calls and a few machine
passes, and relies on the C rule that a non-volatile local modified
between `setjmp` and `longjmp` is indeterminate: values that were in
callee-saved registers come back as they were at the setjmp, the rest are
reloaded from the stack. `llvm.eh.sjlj.setjmp` is a pseudo that clobbers
every register and whose resume block, like a landing pad, starts with
nothing in registers; its address goes into the buffer.

## The model

One function at a time, at the end of the transfer (`llvm2mir()`), where
a returns-twice call or `llvm.eh.sjlj.setjmp` occurs:
`lower_builtin_sjlj()` (llvm_transform/returns_twice.py) lowers the
`__builtin_setjmp` and `__builtin_longjmp` intrinsics on LLVM IR before
the transfer, and `add_abnormal_edges()` (isel/returns_twice.py) splits
blocks, adds the edges and repairs SSA on the transferred, unscheduled
generic MIR. The MIR side is mir/returns_twice.py.

- **Returns-twice calls end their block.** What depends on the call, on
  its results or on the state behind it, moves into a new block behind it
  (`split_after()` of isel/split_block.py), the call's *arrival* block,
  its only normal successor; what does not, pure operations the call does
  not read among them, stays in front of it. In MIR the call is
  an `I_Invoke`, the terminator of its block, with the arrival as `outs[0]`.
  An `invoke` that returns twice gets its arrival on its normal edge.
- **The arrival is landing-pad-like.** It is entered by the first return
  along the normal edge and by every later one through the dispatch block.
  Its block arguments are the state and the call's result, which the
  dispatch edge feeds an ARBITRARY value: the jump sets the result
  registers, as the unwinder sets a landing pad's. Selection gives the
  arrival one argument for each register the call returns in, fixed to
  it (RAX; RAX and RDX for an `i128` or a pair; XMM0 for a `double`); the
  call passes its results there as they are, and the dispatch edge one
  ARBITRARY for each. On entry every register
  is clobbered (`MIBlockProperties.abnormal_entry`): what lives into the
  arrival, other than its arguments, lives in memory or is
  rematerializable.
- **Calls that may jump back get an abnormal edge.** Every call that can
  reach `longjmp` and is reachable from an arrival: not an intrinsic
  (except `llvm.eh.sjlj.longjmp`), not `nocallback` at the call site or on
  the callee, `noreturn` ones included (a `vfork` child's `_exit`).
  `nocallback` counts only for a callee declared here and defined in
  another module: LLVM gives it no meaning for a function the module
  defines, nor for an indirect call, which may reach one. A definition
  whose body was dropped after its transfer is still one
  (`Function.definition_stripped`). It ends
  its block too, as an `I_Invoke` whose `outs[1]` leads to the dispatch
  block, and the returns-twice calls themselves get the same edge, so that
  what lives into their arrival is in memory when they first return. An
  `invoke` keeps its landing pad as `outs[1]` and takes the abnormal edge
  as a third, `outs[2]`. A call not reachable from any arrival cannot
  jump to one: the buffer is set only when the setjmp has returned once in
  this activation. Calls without effects, which have no state, do not
  jump either.
- **One dispatch block per function** (`ABNORMAL_DISPATCH`, shape
  `DISPATCH`) takes the state of every abnormal edge and has an edge to
  each arrival. No instruction jumps to it or out of it: emission leaves
  it out, as it leaves out the never-taken trap of an infinite loop. It is
  `abnormal_entry` as well.
- **`__builtin_setjmp`** is lowered on LLVM IR, as its second return is
  not a return, and as the receiver it needs is a block a `blockaddress`
  names, which only LLVM IR can make: `llvm.eh.sjlj.longjmp` restores the frame and stack
  pointers from the buffer and jumps to the address in its second word.
  The block after the setjmp becomes a join of the setjmp block, which
  stores a `blockaddress` of a new *receiver* block into that word and
  passes 0, and the receiver, which passes 1. The receiver is the
  dispatch block's successor, `abnormal_entry` and address-taken
  (mir/block_address.py); a call that may jump back has its abnormal edge
  as for a library setjmp. Where no call after it may jump back, no
  receiver is ever entered: there is no dispatch block, the receiver goes,
  and its address label moves to the block it led to, the setjmp's
  continuation, so that the stored `blockaddress` still names a block.
  Clang has stored `llvm.frameaddress(0)` and
  `llvm.stacksave()` into the first and third words, and the former keeps
  the frame pointer.
- **`__builtin_longjmp`** becomes inline assembly that loads the three
  words and jumps, as LLVM's x86 backend expands it; it is `noreturn`. In
  a function with returns-twice calls it would need an abnormal edge as
  well, which inline assembly does not take, and it is refused there:
  `may_jump_back()` knows the jump by its assembly text.

### SSA across the new edges

The arrival is no longer dominated by its setjmp block, and the blocks the
dispatch block reaches are no longer dominated by what defined their
values before. With the edges in place, every value used where its
definition no longer dominates is repaired (`_Repair`):

- It is stored into an entry-block alloca of its own at the end of the
  block that defines it, in front of the call that may jump back if one
  ends the block, and loaded at the start of each arrival it is live into
  that its definition does not dominate.
- Block arguments at the iterated dominance frontier of the definition
  and the loads, where it is live, join them, and each use reads the
  value that reaches it.
- An invoke's result counts as defined at the start of its normal
  destination, which the edges' construction gives a block of its own
  where it has other predecessors; an arrival's result argument at the
  start of the arrival. A state needs no memory: an arrival's own state
  argument follows it.

No block entered abnormally takes such an argument, the dispatch block
included: no code can stand on the dispatch block's edges, so no value
but an ARBITRARY can pass along them. That is why the memory is needed. A
second return arrives from any of the calls that may jump back, through
the one dispatch block, and a value defined on the way to some of them
and not to others has to come from one place for all of them, which
GCC's register allocator makes of such a web of abnormal phis, but ours
does not. Feeding the arrival an ARBITRARY instead would be wrong for a
value computed between two setjmps and read behind the second: nothing
modifies it between that setjmp and the jump, so C keeps it. The memory
gives the C semantics for variables modified between the setjmp and the
jump as well: the last store wins.

Compared with demoting each such value at every use, as LLVM's SjLj EH
preparation does and this preparation did on LLVM IR, it loads once per
arrival, and the value is a register again from there on. What later MIR
passes make live into an arrival dominates it, by SSA, and the register
allocator stores it there.

## How passes see the edges

- **State.** The dispatch block's state argument joins the states after
  the jumping calls; the arrival's state joins the setjmp's and the
  dispatch block's. Memory disambiguation therefore finds every store
  between the setjmp and the jump on some path to a read behind the
  arrival, and needs no barrier for returns-twice calls.
- **Liveness and stack slots.** A value or stack object used behind an
  arrival is live at every call with an abnormal edge. Stack coloring and
  spill-slot sharing see the reopened lifetime through the dispatch edges,
  so the guard that turns slot sharing off in such functions is no longer
  needed.
- **Register allocation.** An `abnormal_entry` block starts with its
  fixed arguments in their registers and everything else that lives in
  in memory, displaced as a boundary displaces a value: its slot is filled
  from the definition, which dominates the block, or at the edges deferred
  placement moves the store to, all of which run before the calls with
  abnormal edges. No abnormal edge needs a move, so the allocator never
  splits one for its moves. A function with a dispatch block carries no
  loop invariants in header arguments: a stand-in could flow into an
  arrival along an abnormal edge.
- **Arguments stay.** Neither generic simplification, nor placement's
  merging of equal arguments, nor what legalization knows of an
  argument's extension replaces an arrival's argument by what its edges
  pass, as for a landing pad.
- **Edges that must stay.** Critical edge splitting does not split an
  edge into the dispatch block or out of it. Tail duplication, block
  merging and the jump forwarding of block layout leave `abnormal_entry`
  blocks alone. A call with an abnormal edge is an invoke, which is never
  copied, merged or made a tail call.
- **No code in the dispatch block.** It dominates a receiver, and its
  frequency is the lowest there is, so placement takes its frequency to
  be infinite. The verifier rejects any code in it. In a function with a
  dynamic stack, the `llvm.stackrestore` that releases the argument area
  of an invoke with stack arguments goes on its normal edge and into its
  landing pad, not on its abnormal edge: the `longjmp` taking that edge
  sets the stack pointer itself.
- **Results in memory.** A call with an abnormal edge is an invoke, whose
  register results exist on its normal edge only. One whose result is too
  large for the registers loads it from its frame slot at the start of its
  normal destination, the block behind it, whose state then starts behind
  the loads; that serves any invoke whose normal destination has no other
  predecessor.
- **Emission.** The dispatch block has no code and no label. A call with
  an abnormal edge is emitted as a plain call; in the LSDA its call site
  has no landing pad, or that of its landing pad if it is an `invoke`.

## Limits

Further changes are out of scope, including coalescing the web of values
through the dispatch into a shared stack slot in place of SSA repair
stores and preserving values in restored registers.

- A returns-twice call with stack arguments in a function with a dynamic
  stack is refused: its stack restore would have to come between it and
  its arrival, which both of its edges enter.
- A returns-twice call whose result comes back in memory or in x87
  registers is refused: the jump would have to fill the slot or the x87
  stack, which no known function does.
- Inline assembly is assumed not to `longjmp`, and `__builtin_longjmp`
  in a function with returns-twice calls is refused.
- Every register being clobbered on entry is more than the jump does: it
  restores the callee-saved registers as they were at the setjmp. So the
  function saves all of them in its prologue, and a value that lives
  across the setjmp is reloaded behind it, where LLVM and GCC may keep it
  in a callee-saved register. Functions with returns-twice calls are rare
  enough that this is left as it is.
- Values modified between `setjmp` and `longjmp` read back the last
  value stored; C leaves non-volatile ones indeterminate, so no program
  can tell the difference.
