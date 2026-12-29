# Cold code

With a profile, llpc compiles code that training ran hardly ever or never
for size: padding and fast forms that only pay where code runs often cost
bytes in the binary, in the instruction cache lines next to warm code and
in page reads, and win nothing there. Code without a profile is
compiled as before, whatever the static estimates say about it, and so are
the warm blocks of a profiled function.

## What is cold

LLVM's rule (`shouldOptimizeForSize()`, llvm/Transforms/Utils/SizeOpts.h) for
programs with a small working set:

- A count is cold if it is at most the module's cold count, the smallest
  count among those that make up 99.9999% of all executions, read from the
  detailed summary of the `ProfileSummary` module flag
  (llvm_analysis/profile_summary.py). Where this is also the hot count, one
  less is.
- The cold count is at most a millionth of all executions, the summary's
  `TotalCount`. See below.
- A block's count is the function's `function_entry_count` times the
  block's visits per call (analysis/block_frequency.py), rounded.
- A function is cold if all its blocks are.

`llvm2mir` records the two counts in the function header, `profile entry=100
cold=1`, and marks a function that is cold as a whole `cold`, after which
its blocks need no frequencies. Passes ask mir/cold_blocks.py, which
computes the blocks' counts from the CFG and the edge probabilities of the
moment: a count per block would have to follow every split and merge.

The limit of a millionth is ours. In a program with few different counts the
smallest count that makes up the 99.9999% can be that of a hot loop:
Shootout-C++/methcall has loops of 1,000,000,000 rounds and one block that
runs in every third of them, its 333,333,333 is the hot and the cold count,
and 333,333,332 would be cold. The block's own count, estimated from branch
probabilities of limited precision, comes out lower than that, so it would
lose its alignment. What is not among the 99.9999% has run at most a
millionth of all executions, so the limit takes away only such mistakes. A
larger program has a cold count far below it. The section prefixes
(asm_emit/elf_sections.py) keep LLVM's count, to put a function where llc does.

A sampled profile can undercount a function's entries. Where the calls a
sampled function makes were seen more often than cold code runs, the
function gets no counts, and none of its blocks is cold.

LLVM goes further in a program with a large working set, one whose hot code
(99% of executions) takes more than 12500 counters: there it optimizes
everything for size that is not among the 95% most executed, which includes
code that runs often. llpc does not: what it does for size is cheap only
where the code does not run.

A profile knows only what its training ran. Code that the training left out
is cold by this rule however often the program runs it later, and pays for
the bytes saved with a jump here and there. Counts after inlining can also
be too low: LLVM takes the calls it inlined off the callee's entry count,
which then may reach zero while other callers remain. llc relies on the same
counts, for its sections too.

## Who asks

A mechanism for a whole cold function goes through `cold_policy()`
(x86/policy.py), which changes the function's `X86Policy`; one for cold
blocks of a function that also has warm ones asks in the pass.

**Padding.** A cold function is not aligned beyond its declared `align`, and
block layout neither aligns cold loops nor keeps them within fetch lines
(doc/block_layout.md). LLVM drops loop alignment the same way but aligns
cold functions, which only `optsize` stops.

**Jump tables** (doc/switch_lowering.md). In a cold function a table needs
cases for 40% of its range instead of 10%, as with `optsize`. A sparser
switch becomes compares: somewhat more code, and much less read-only data,
four bytes for each value of the range.

**Instruction forms.** In a cold function selection takes these choices of
`optsize`: memory intrinsics are expanded to half as many stores before a
call is shorter, a wide division is not guarded by a test for narrow
operands, a select of expensive arms does not become a branch, and an
indirect call reads its target from memory where the CPU would rather have
it in a register.

**Callee-saved registers.** Frame layout pushes a callee-saved register
that the allocator saves on some paths where at most half of the frame
setup block's weight returns without the save and without running a loop
first, rather than only where the saves run as often as that block
(doc/x86_isel.md, "Pushing callee-saved registers"). Pushes and pops are
shorter than the stores and reloads they replace, and run on the paths
without a save too.

**Return copies.** A cold function, like an `optsize` one, copies none of
its returns, before or after allocation, nor jump targets after layout
(doc/tail_duplication.md, "Limits"). Its paths share one epilogue and its
unwind rows, and with them fewer returns come around the saves above. Only
a lone `ret`, shorter than the jump to it, is copied after layout.

## What was left out

Two further savings are LLVM's as well and gave about as much text again as
all of the above: no tail copies into cold blocks except of a lone
terminator, and tails of two instructions shared among cold blocks, in
loops too. Nearly all of the unwind table rows saved came with them, as a
copied return repeats the rows around its epilogue. They were left out
because programs became slower that execute the same or hardly more
instructions, some of them by a lot, at every code position
(doc/benchmark_log.md, 2026-12-13). Of the first, the return copies of
whole cold functions are out now, together with the pushes above, which
save more with one return; the copies into cold blocks of warm functions
and the shared tails stay as they were.

Most of it is code the training did not reach but the timed input runs: a
function that training never entered looks exactly like one that never runs.
A count of 0, or a function that is cold as a whole, is therefore no safer
condition; those are the cases that lost. A return that the paths of such a
function share costs each call a jump, and where the function is hot its
callers pay it millions of times. Without return copies before allocation,
its registers are assigned differently as well.

What a profile can vouch for is a cold block of a function that training did
enter. That condition removes the jumps in never trained functions and keeps
much of the text, but little of the unwind tables, whose rows are mostly in
those functions. It does not help interpreters: in the evaluation loop and
the regex matcher of CPython, training ran the function but not every opcode.
Leaving out functions with a computed goto as well would fit the rule to
those programs, for little text.

A change in cold code also moves the hot code of the same function. A loop
that executes the same instructions can then run slower, so such a change
needs its cycles measured, not only its executed instructions.

## What is left

- The instruction forms in cold blocks of warm functions. LLVM decides these
  by block too. The whole functions gained little, so this does not justify
  another frequency computation before selection yet.
- The other choices of `optsize` changed nothing or added bytes in cold
  functions: INC and DEC (the same form on most CPUs already), folds of
  shared address sums, high-half division.
- Spilling around calls: the allocator weighs executed instructions, not
  bytes, so a cold block reloads where a callee-saved register would be
  shorter.
