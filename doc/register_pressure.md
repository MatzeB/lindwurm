# Register pressure

`analysis/register_pressure.py` measures scheduled SSA MIR before allocation.
The target supplies the banks. Both schedulers use pressure information,
but only x86 runs the pressure search. See [the pipeline](scheduling.md)
for where each target uses the counts.

## x86 diagnostic

To inspect the x86 GPR, XMM and MASK banks from `x86/register_pressure.py`, run

```sh
uv run python cg_test.py --register-pressure test/inputs/euclid.ll
```

The after-scheduling hook runs before stop requests, including
`--stop-after=x86.passes.x86_schedule` and a stop before allocation. Assembly
or MIR stays on stdout; the pressure report goes to stderr, followed per
function by a line on what the pressure scheduler did: blocks searched
(those with a single legal order are not),
reordered and too large, searches that ran into a dead end or out of budget,
retries, and candidate evaluations (`PressureScheduleStatistics`). The allocator also measures loop blocks independently of this report. `CGContext.register_pressures`
optionally collects numeric `RegisterPressure` snapshots by function name.
Each snapshot contains per-bank function maxima and per-block `PressurePeak`
records, including a zero-based operation index and operation reference. Counts
and indices are snapshots; the referenced MIR can subsequently change.

## Counting model

Pressure is register demand, including instruction-local occupancy, rather than
just the number of SSA values live at instruction boundaries. Counts can exceed
physical capacity. Function maxima are componentwise maxima of block maxima,
not sums; the peaks of the banks need not occur together. All stored blocks count,
including unreachable blocks and closed loops. A caller can name the blocks
it reads (`only`); the register allocator, whose loop budgets
(doc/regalloc.md) read only the blocks of loops, measures those, and a
function without loops not at all.

The analysis reuses the allocator's CFG liveness. Outgoing edge operands are
uses after the terminator's definitions. Block arguments are definitions at
entry; values from other blocks can be live through a block without local uses.
An edge into a phi does not make its source and destination simultaneously
live. Actual edge copy/swap sequences are allocation's responsibility.

The reverse walk starts with each bank's live-out values. Removing results
leaves the crossing set. Its size gives the count and membership tells
whether a read crosses. Adding the operands prepares the next step, even
for an unscheduled operation that contributes no peak. Equal peaks keep the
earliest scheduled instruction. After invariant carrying, recount blocks
with local edits or different live-out membership. Changes to the order
of live values alone cannot affect the counts.

For each instruction and bank:

1. Count values live through the instruction, excluding its results.
2. Collect register reads, merging repeated reads of one value when their
   constraints admit a shared location. Different fixed-register uses of the
   same value require distinct copies.
3. Count all register outputs, even dead outputs, and the explicit clobber mask.
   Aliases identify a single whole-register location. A fixed output inside the
   clobber mask counts once, as with a call's return register.
4. Reuse a dying read's location for a write only when their allowed-register
   domains overlap. Maximum bipartite matching counts possible reuse, avoiding
   a greedy choice that prevents a later constrained reuse. Tied operands
   reserve their particular output first.
5. A live-through operand needs an additional transient copy when its read is
   tied to an output or confined to locations destroyed by the instruction.

Clobbers reserve locations even without explicit SSA results. A full-bank
clobber plus one crossing value exceeds capacity by one. Flexible outputs can
occupy clobbered locations; clobbers constrain crossing values, not the outputs
of the clobbering instruction.

Matching counts local reuse possibilities, not a globally consistent register
assignment. In particular, separately matched flexible outputs/clobbers and
reads/writes are a relaxation when several restricted domains interact. The
result is a bank-pressure metric, not an allocation-feasibility proof or an
exact spill count. Subclass bottlenecks, conflicting fixed assignments across
instructions, edge permutations, rematerialization, and the allocator's choices
can cause spills/copies even below the reported capacity. Early-clobber outputs
are not modeled by the current MIR and would require extending this analysis.

Non-register values and `ARBITRARY` do not consume registers. Unscheduled
bookkeeping has no instruction-local footprint. Ordinary unused definitions do
have a footprint. The earliest instruction attaining a block's maximum is kept;
a peak found only at the exit boundary has no instruction location.

## x86 banks

GPR contains the allocator's 15 ordinary integer registers: RSP, RIP and APX
R16--R31 are excluded. Reserving a frame pointer also excludes RBP and reduces
capacity to 14. XMM contains XMM0--15. With AVX-512 there is a
third bank, MASK, of K1--K7, the mask registers that can guard an instruction.
Without it a compare into a mask register looks like one that frees a vector
register at no cost, and the pressure search puts all of a block's compares in
front, more than there are mask registers. Flags are a separate unspillable
resource and are not included in any bank. Callee-save entry values count like other
SSA values until they die or allocation spills them.

Membership comes from register units, not class names. x.gr8/x.gr32/x.gr64 constraints
all contribute to GPR; scalar floating-point and SSE vector constraints all
contribute to XMM. EAX/RAX aliases occupy one GPR. Partial-register packing is
not attempted, matching this backend's allocation model.

Examples with no unrelated live-through values:

| Instruction requirements | GPR pressure |
| --- | ---: |
| Dying EAX input, RAX output | 1 |
| Dying EAX input, EDX output | 2 |
| CDQ, including its modeled EAX and EDX results | 2 |
| RAX input, RDX output, RCX clobber | 3 |
| RAX input/result with RAX and RDX clobbered | 2 |
| Same clobbering instruction with its input also live afterwards | 3 |

For context, LLVM's pressure tracker separately handles dead definitions and
live-through pressure too; this analysis adds the bank-level instruction
footprint needed for this compiler's fixed-register and clobber model.
[LLVM RegisterPressure](https://llvm.org/docs/doxygen/classllvm_1_1RegPressureTracker.html)

## AArch64 banks

`aarch64_pressure_banks()` in `aarch64/regalloc.py` counts one GPR slot
per W/X register number. Functions using the floating-point bank also
get one FPR slot per register number shared by S, D and Q. A D value
and a Q value occupying the same number overlap. The number of slots
alone cannot tell whether a value survives a call. For example, a normal
call preserves D8 while clobbering the upper half of Q8.

The normal scheduler uses these banks to budget neighbouring loads and
readers of loop-carried intermediates. It counts X16 as available unless
already reserved by policy. Allocation can reserve it for frame accesses
once the dynamic stack and scratch requirements are known.
