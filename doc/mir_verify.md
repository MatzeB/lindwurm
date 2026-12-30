# MIR verification

`check_function()` in `mir/verify.py` performs structural and constraint checks.
When `REGISTERS_ASSIGNED` is set, it also runs `check_register_lifetimes()` from
`mir/verify_registers.py`. The x86 allocator sets this property before returning;
the normal compilation pipeline verifies the function immediately afterwards.
MIR text preserves the property as `registers_assigned`, so a parsed allocation
gets the same checks.

`check_function` defaults to full verification. The driver can request
a light walk of blocks, terminators, successor probabilities, edge links
and arities without visiting every instruction. At a full point, once
structure is sound, it also audits all cached analyses against the IR
and uses the freshly built dominator tree for SSA. See
[analysis_manager.md](analysis_manager.md) for the checkpoints and
comparison rules. `--verify-each` makes every point full.

## Generic legalization

After structural and type checks succeed, a full check verifies every
guarantee through the function's known `GenericPhase`. See
[the pass contracts](passes.md#generic-mir-phases) for the exact scope.
The driver supplies the target's scalar and vector policies in
`MIVerifyContext`. Without a policy its target-specific check is omitted.
A violation names the block, operation or argument, current phase and
the stage responsible for it, as the function's pipeline names it. Light verification does no type walk.

The driver also calls `check_generic_phase` immediately before selection
if no full verification has just checked that IR. This one walk over
arguments, operations and results checks only the legalization guarantees.
It does not revisit dominance, state, constraints or cached analyses.
Selection still ends with full verification of the new function.

The phase lives on the function and is absent from MIR text.
`--reparse-after` carries it across the round trip. For `--start-before`
and `--start-after`, the last stage of the pipeline prefix that establishes
a phase (`Stage.phase`) determines the phase checked on input. Selection ends that history.
A standalone `--run-pass` or hand-built function with unknown history
keeps its ordinary checks without assuming that predecessors ran.

## Full checks by property

The checks follow the function's properties, so MIR read from text gets
the same ones as the pipeline's result at that point:

- Always: structure and SSA links, an operation listed once in its block,
  dominance, typed properties, the state an opcode declares, the types of
  generic operations, terminator shapes, block arguments and their edges,
  frames and jump tables as their properties say.
- Before `SCHEDULED`: no dependency cycle among operations (below).
- Before `REGISTERS_ASSIGNED`: a value fits its operand's register class,
  and an edge passes no value of another register bank.
- `SCHEDULED` without `REGISTERS_ASSIGNED`, where the caller names the
  unspillable registers (the driver does): their values do not overlap.
- With `REGISTERS_ASSIGNED`: assignments against constraints and ties, and
  the register lifetimes below.

None of them needs a path to the exit: liveness is solved from every
block, so the closed loops that standalone MIR and asm2mir inputs may keep
pass as they did. asm2mir builds allocated MIR, where only the structural
checks and those of the allocation apply; no check needs a flag to be
turned off for it.

Block names for diagnostics come from `VerifyContext.block_name`. The generic
IR verifier defaults to the block's position in its region, or `<detached>`;
MIR supplies `get_value_name()` to use the function's external naming registry.
Core IR objects keep short identity-based reprs and do not consult that registry.

The verifier reads only the current function's operations, operands, arguments,
register assignments, and clobber masks. It neither imports the allocator nor
uses its liveness, flow events, spill records, or original-value maps.

Property validation lives in `isel/generic_verify.py`, called from the MIR
walk before machine-constraint checks. It uses the shared `VerifyContext`,
checks each operation's declared property class and dispatches field checks
with `isinstance`. A schema mismatch stops checks that require that record
shape; other field errors are collected alongside machine diagnostics.

Generic comparisons require the existing LLVM `Predicate` enum and
check its family for `icmp` or `fcmp`, including the shared unsigned relations.
Their flag masks come from LLVM's allowed-flag table, and an explicit
computation width must be positive. Generic arithmetic, bitwise operations and
shifts additionally check
`BinOpProperties.flags` against the opcode's allowed mask from the LLVM parser's
flag table. An explicit `operation_bits` width must be a positive integer.
These checks run before register allocation too; the record shape is shared,
while the opcode decides which promises it may carry.

Load/store records additionally require integer nonnegative alignment, boolean
volatility, LLVM `AtomicOrdering` values for explicit ordering, byte-valued
synchronization scopes, and positive explicit memory widths. Target atomic
lowering retains its ordering-support diagnostics.

Alloca records require an LLVM allocated type, nonnegative integer alignment
and boolean allocation promises and lowering state. Parsing requires the
allocated type explicitly, and target lowering keeps its unsupported-promise
diagnostics.

GEP records require an LLVM source element type and boolean `inbounds`, `nusw`
and `nuw` promises. The pointer and index types remain ordinary SSA types;
parsing requires the source element type explicitly.

A block's properties must be `None` or an instance of `MIBlockProperties`
(including subclasses). That object owns alignment, landing-pad information
and successor probabilities. The verifier checks explicit probability tuples
against the outgoing edge count and their normalized sum; replacing a
terminator's operation properties does not replace the block's metadata.

Every operation owns its properties object: no two operations of a
function hold the same one, unless it is a frozen dataclass. Passes change
properties in place (a flag set, a function type rewritten, poison flags
dropped), and a shared object would carry such a change to an operation it
does not describe. A new operation takes a copy, `piece_properties()` or
`replace()`.

Each operand is checked once to be in its value's use list: the generic
`check_op_operand()` does it, and MIR's own operand check adds only the
register constraint and tie. Scanning a use list for every one of its n uses
takes O(n^2), so for the walk over the blocks `check_function()` sets
`VerifyContext.use_sets`, where a list longer than eight becomes a set the
first time it is asked about. Nothing changes the function during the walk,
and the index is dropped at its end; a context used without it scans.

## Asking first

Nearly everything the verifier sees is right, and it runs some thirty times
per function. Most of its time went into preparing messages nobody reads: a
context for every operation, operand and edge, names, the text of what an
opcode expects. So `mir/verify.py` first asks `mir/verify_quick.py` whether a
piece is certainly right, and runs the checks only where the answer is no:

| Question | asked for | stands for |
|---|---|---|
| `operation_holds()` | an operation | its links, properties, operands, results, constraints, ties, references and specs |
| `edges_hold()` | a block | its arguments, its edges and what they pass |
| `branch_holds()` | a terminator | an ordinary branch's edge count and destinations |
| `uses_hold()` | a block | dominance of everything read there |
| `lifetimes_hold()` | a block | no overlap or clobber of live registers |

Only the checks report, so messages and their order do not depend on the
questions. An answer of no costs a little time and nothing else: rare forms,
such as an early clobber or an invoke's results read in another block, are
simply left to the checks. An answer of yes must be right. Where the IR is
damaged so that a question raises an exception, the answer is no, and the
checks say what is wrong or raise it themselves. Where the checks would stop
with an exception at the first place that meets the damage, the questions may
get past that place, and the error is found at a later one.

What makes the questions cheap:

- What an opcode's specs ask is worked out once per opcode, what a property
  field's type can refer to once per type (`LookupTable`), whether a
  register can hold an operand of a class once per pair.
- `function_links()` walks the edges once and keeps those that are in the
  right list at both ends exactly once. The check looks for each edge in the
  lists of both ends, which takes n^2 steps for a switch with n edges.
- As long as no two live registers share a unit, the union of their units
  says whether another fits. The check compares a new one with all others
  and sorts the live values for the order of its messages.

A check added to the verifier needs its part in the question that stands for
it. `test/unit/test_verify_quick.py` damages MIR after every pass in eleven
ways and compares the errors with those of the checks alone. It finds a
missing part only if a kind of damage reaches the check, so a new check needs
its kind of damage there as well.

## Dependency cycles

Once scheduled, every operand of a block is defined before its reader, and
the dominance check says so. Before, the order of a block means nothing,
and an operation could read, through others, its own result: a data
operand, a state, a join of states, any mixture. Only the scheduler would
meet that, as a block it cannot order, far from the pass that made it
(folding the load of a division's dividend after selection did). So
`_check_cycles()` follows the operands of every operation to the operations
that define them, across blocks, with one walk over the function that
visits each operation once. Block arguments end the walk: what reaches one
comes over an edge, at most from the previous round of a loop, so back
edges and the values a loop carries are no cycles. A cycle is reported at
its first operation with every operation on it and the values they define,
`g.load (%b, %s2) reads g.store (%s3) reads ... reads g.load (%b, %s2)`.

It runs once the rest has found nothing, as it needs well-formed operands,
and has no question in `mir/verify_quick.py`: the walk is as cheap as asking
would be, and prepares a message only for a cycle. It runs at every full check of unscheduled
MIR, including the last boundary before scheduling.

## State

Every generic operation takes the state its opcode declares, and an opcode
that declares none is pure: the verifier rejects a state operand or result
on it. The rule comes from the declarations, so a new opcode is held to it
without a list to keep in step. There are three forms:

- Fixed slots, `ReadState` and `WriteState`: loads, stores, atomics,
  fences, gathers and `va_arg`, whose operand lists do not vary. The
  operand and result counts must match and each slot holds the only state
  of its list.
- A trailing state, `TrailingState`, for operand lists that vary: the
  state is the last operand and, for an opcode that writes one, the last
  result. Calls, inline assembly, invokes, call-branches and EH pads must
  have it, unless the opcode's `unordered` predicate says the operation has
  nothing to order: a call whose attributes and its callee's make it
  `speculatable`, `willreturn`, `nounwind` and `memory(none)`, or an
  intrinsic that makes no code (`llvm.assume`, `llvm.dbg.*`). A call a pass
  builds itself, of a target intrinsic it uses only where the function's
  features allow or of a runtime function standing for a pure operation,
  says so on its call site (`UNORDERED_ATTRIBUTES`). Only such a
  call may read the arbitrary state or have none. One rule decides it,
  `call_order()` of isel/call_state.py, which the transfer follows when it
  gives a call its state and the verifier asks through
  `generic_call_order()`, so the two cannot drift apart. Inline assembly is
  always ordered. An alloca may have no state: a fixed size in the entry
  block leaves it unordered.
  Division and remainder always read a state, since they may trap. One
  that reads the arbitrary state (mir/arbitrary.py) orders against nothing
  and need not write one, which is how a division that cannot trap is
  transferred. A terminator without edges (`unreachable`, `resume`) reads
  the state all earlier effects lead to and writes none. A state result
  without a state operand is an error.
- None: every other generic opcode.

Generic operands use semantic value types. Machine instructions instead
describe their state slots with operand constraints, as below, and a
machine instruction must have every state result its opcode describes,
since what follows is ordered by it. Register results may still be left
out. The generated x86 opcodes get their state from LLVM's `mayLoad`,
`mayStore` and `hasSideEffects`: a unit test
(`test/unit/test_instruction_effects.py`) checks that exactly those opcodes
read and write a state, except the `NO_STATE` list, so the per-instruction
check need not ask.

The verifier does not ask that a state result be read. An effect on a
stack slot only one operation uses, such as the slot vector legalization
puts a vector through to index it at a variable lane, has a chain of its
own that need not reach the block's end.

## Generic types

`isel/generic_type_verify.py` holds the generic operations without machine
specs to LLVM's typing rules for the instructions they stand for: one type
for the operands and result of a binary operation, `fneg`, `freeze` and
`bswap`; an `i1` condition, or one lane each, for `select`; an `i1` or an
`i1` vector as long as the operands for a comparison; a narrower or wider
result of as many lanes for `trunc`, `zext`, `sext`, `fptrunc` and `fpext`;
integer, floating-point and pointer kinds lane by lane for the other casts;
equal widths for `bitcast`; the lane for `extract_element` and
`insert_element`, the member the indices name for `extract_value` and
`insert_value`; two vectors and a mask as long as the result for a
shuffle; a pointer and an integer offset for `ptr_add`. A block argument
takes values of its logical type, and of its carrier once both have one.

Types are logical: `i32<i8>` counts as i8. Once scalar legalization has
given an integer operation carriers, the operands and the result share one
carrier, at least as wide as the operation computes (its `bits`, or the width
the printer implies when it leaves that out). Their source widths still have
to agree, shift amounts and the result of a comparison aside: simplification
reads values at their source width, where an `i32<i7>` constant of -64 is 64
beside an `i32`. Only the `and` whose result declares an extension may take
its mask at the carrier's width. The test is whether a value has a carrier, not whether `bits` is set,
because MIR read back from text has no width where it was the implied one.
A block argument in a fixed register is an ABI boundary, where a value may
come extended as the convention asks (a `zeroext i1` return passed as i8),
so it is not compared. Values without a generic type are not compared
either.

State operand constraints require state values, including on `StateJoin`.
A join must have at least one state input and exactly one state result;
singleton and duplicate inputs are valid, though the builder simplifies them.
Its dependencies obey ordinary SSA dominance and scheduled definition order.
Joins carry no registers and remain verifiable after allocation and frame
lowering. See [state_dag.md](state_dag.md).

The frame checks require at most one `FrameSetup`, with one state input and
one state result. A nonzero frame size requires setup until `FRAME_LOWERED`
is set, after which no `FrameSetup` may remain. Ordinary SSA checks
ensure its definition dominates its users and, once scheduled, precedes them
within a block; there is no special entry-position requirement.
After lowering, ordinary register checks cover the prologue and epilogues,
including their stack-pointer values and flags clobbers.

`FRAME_LAYOUTED` requires a nonnegative frame size and an assigned offset for
every referenced stack object. Local and outgoing slots must fit within the
frame; incoming argument slots may lie above it. Targets expose symbolic frame
references through the `ReferencesFrame` protocol on instruction properties,
so these checks do not depend on x86 encodings. `FRAME_LOWERED` requires
`SCHEDULED`, `REGISTERS_ASSIGNED`, and `FRAME_LAYOUTED`, and rejects any remaining
symbolic frame address. RSP-based addresses with numeric displacements are
ordinary register operands. `BLOCKS_LAYOUTED` records an emission order and
does not enable additional verifier checks.

## Extensions

A legalized integer carrier defines the low source bits of its value and
says nothing about the bits above, unless its type declares an extension
(`LegalizedScalarType.extension`, printed `[zeroext=32]`, `[signext=32]` or
`[bothext=32]`): up to that many bits the carrier holds the value zero- or
sign-extended, or both, which a nonnegative value is at once
(isel/extensions.py). `value_extension()` of isel/generic_ops.py is the
one question: the type's declaration, or for an `iconst` what its value
makes it, as selection materializes the signed value in the carrier
(SIGN, and BOTH where it is not negative). A constant does not repeat that
in its type: it could only say what its value says, and could then
disagree with it; MIR text stays as it was.

What declares one: ABI arguments and call results with `signext` or
`zeroext` (x86/isel/abi_phases.py), the masks that clear a carrier above
the source bits (`_masked_value()` in isel/legalize.py), constants, and
block arguments whose edges all pass values extended alike, which
`declare_argument_extensions()` solves before the operation rules run, from
the top so that loops may keep one. Everything else declares none: a
truncation, a comparison's result, arithmetic, a plain narrow load, as the
selected instruction may leave the carrier's upper bits as they were. `known_extended()` asks nothing but this,
so legalization extends what does not declare the extension it needs.

What reads the carrier above the source bits, which the verifier checks
(isel/generic_type_verify.py): a comparison wider than an operand's source
bits needs it extended, by sign for a signed predicate, and both narrow
operands extended alike otherwise, as either extension keeps equality and
unsigned order; a store wider than its value's source bits needs it
zero-extended, as LLVM stores it so; a block argument that declares an
extension needs it of every value its edges pass that is narrower than
the extension. A value whose source bits reach the width reads nothing
undefined and needs nothing.

## Control flow

A terminator's `ControlFlowShape` says how many edges it has and where they
may go, and `_check_control_flow()` holds every terminator with a shape to
it: generic MIR's too, whose fixed-shape terminators declare one (`return`
EXIT, `unreachable` and `resume` NORETURN, `jump_table` INDIRECT). An
`indirect_br` keeps NONE, as LLVM's `indirectbr` may name no destination,
and then reads a state as other edge-less terminators do. A generic
`invoke` keeps NONE too: with a funclet personality it
unwinds to a `catchswitch` or `cleanuppad` block, which is no landing pad
as INVOKE asks for; a landing pad has its own check. `br` and `switch` keep the
NONE shape, as their operands say how many edges they have: no condition
and one edge or an i1 condition and two, a selector and one case of its
type for each edge past the default. A call-branch keeps NONE too: as an
INDIRECT terminator it would count as a branch to a `blockaddress` label
(mir/block_address.py).

Jump tables belong to block properties and index their owner's outgoing edges.
The verifier requires a nonempty table, valid slots covering all successors,
and an `INDIRECT` terminator with at least one successor. Each table object has
one owner. Targets expose symbolic references through `ReferencesJumpTables`;
a reference to a table without an owner in the function is an error, including
one left behind after deleting its dispatch block. See
`doc/switch_lowering.md` for the CFG mutation contract.

Every block but the function's exit is reachable from the entry along its
outgoing edges, from the transfer on, which removes the blocks LLVM IR may
have that nothing reaches (`mir/unreachable.py`). The light walk checks it
after every pass, with one walk over the edges. The exit may be unreached,
behind infinite loops, and so may nothing else: a landing pad is reached by
its invoke's second edge, a setjmp receiver by its abnormal edges, the trap
behind an infinite loop's never-taken exit by that exit, and a block whose
address is taken by the `indirectbr` that jumps to it. A label whose block
is gone is defined at the end of the function by the emitter, as llc
does (mir/block_address.py). Allocation, selection and the CFG analyses
rely on it: a block nothing reaches has no branch probabilities and is
never allocated. A hand-written `.mi` input with such a block is rejected.

## Constraints and locations

- Every register result and block argument must have an assignment belonging
  to its declared register class, or its fixed-register assignment.
- Fixed operands, register-class operands, and tied operands/results must
  agree with the assignments. Subregister selectors must exist on the chosen
  register; ties compare the selected physical registers.
- No value may be in a register the function's target does not have
  (`MIVerifyContext.unavailable`, register units the caller takes from the
  target, for x86 `missing_register_units()`). Register classes come from
  the architecture's tables and list XMM16 or R16 whatever the features, and
  an assembler accepts them, so the program would stop with SIGILL. The
  check covers results, block arguments and fixed operands, also before
  allocation. Clobber masks are exempt: a call clobbers every register, and
  LLVM lets inline assembly name any in its clobber list. Callers that do
  not set the units skip the check.
- Each incoming edge operand must select the same register as its destination
  block argument. State arguments do not occupy registers.
- Invalid tie indices and clobber masks produce diagnostics, and structural
  or constraint errors prevent the lifetime scan from using malformed data.
- Before allocation too, the value a register operand reads must be able
  to get a register of the operand's class, as the check after allocation
  then asks: its class must have a register in common with the operand's,
  or its fixed register be a member. A flags value cannot feed a GR64
  operand, and a `vr256<sub_xmm>` value no `vr128` operand: their units
  overlap, but no register is in both, and no copy mends that (766e9055
  had CSE merge two such values). The subregister index of the operand
  then selects from the value's register.
- Before allocation an edge may pass a value in another register than its
  argument's, which the allocator copies, but only of the same bank: the
  value's class or register shares units with the argument's. Two fixed
  registers are always copied.
- Once scheduled and until allocation, a value of a register that can be
  neither copied nor spilled (`MIVerifyContext.unspillable`, x86's flags,
  as the scheduler is given them) lives from its definition to its last
  use with nothing writing that register in between: no other value of
  it, no clobber. Liveness is solved for those values alone, across
  blocks, as flags may cross an edge. After allocation the register
  lifetime checks cover this; before scheduling the order means nothing.
  Callers that do not set the registers, as unit tests, skip the check.
- Each operand an opcode describes (`ReadState`, `ReadRegister` in its
  `operands_results`) must have a constraint of that kind: a state, or
  registers sharing units with the described register or class. So must
  each result it describes (`WriteState`, `WriteRegister`), and the
  operation must have them all: without a written register the allocator
  would keep a value there across it (a division without its EFLAGS
  result), and a state orders what follows. Only a result the opcode marks
  `omissible` may be left out, where what it writes changes nothing the MIR
  describes; x86's generator takes those from `OMITTED_RESULTS` next to
  `NO_STATE` (x86/llvmtables/make_instruction_defs.py), so far the YMM
  results of `VZEROUPPER`, and fails on an entry naming a register its
  instruction does not define. The base and index
  of an address are operands its properties name (`ReferencesOperands`,
  whose `operand_classes()` gives their class). Any operand neither
  describes, such as a call argument, must be in a fixed register or be a
  state or stack contents. Passes build constraints from these specs
  anyway; MIR text spells them out on every use, and this keeps a typo
  there from giving an opcode operands or results it does not have
  (`test/unit/test_mir_verify.py`).

At the final encoding boundary, the verifier checks the assigned registers
against the opcode's classes, applying the subregister or enclosing-register
view named by the instruction. x86 enables the check at its existing
verification boundary after EVEX selection. The earlier checks allow the
wider allocation classes used before that selection. Properties with a
custom binding verifier, such as inline assembly, check their own bindings.

Before selection, generic MIR keeps semantic types deriving from
`RegisterValueType`. Their optional fixed-register result constraint describes
an ABI boundary without discarding the semantic type. Generic calls can carry
operand constraints in `MIOperationProperties` too; a nonempty constraint list
must cover every operand. The verifier checks those constraints and accepts
generic register values at constrained uses before allocation. Selection
converts them to ordinary machine result constraints before allocation.

## Lifetime checks

The verifier first solves backward liveness to a fixed point across **all**
blocks, including unreachable components and loops with no exit path. Block
arguments are local definitions whose identities do not propagate backward
to predecessors. Incoming values are ordinary uses on predecessor terminators,
so a loop-carried value and the
next iteration's block argument are not simultaneously live across the edge.
Values used directly in another block propagate through intervening blocks.

For each block, the scan starts from its computed live-out set:

1. Check outputs against live-after values. Include **all** register results,
   even unused ones, because their instructions still write the registers.
2. Remove the current instruction's results. The remaining values cross the
   instruction and must not overlap its explicit `MI_CLOBBERS` mask.
3. Add the instruction's register inputs and check their simultaneous lifetimes.

This order allows an instruction to consume a dying input and define its result
in the same register. A call can similarly read its arguments, clobber their
registers, and produce a return value there. A value that remains live across
that call cannot occupy those units. An operation that clobbers registers
without being a call, inline assembly, may write them at any point of its
text: none of its register operands or results may share a unit with its
explicit clobber mask, unless its constraint fixes it to that register
(`clobber_overlaps()` in `mir/verify_registers.py`). A class operand may
share the register of one of its fixed results, written after the reads.

Interference uses `Register.register_units`, not register-object identity. An
allocation owns all units of its base register; an instruction's subregister
selector does not grant another value ownership of the rest of that allocation.
Separately allocated physical subregisters with disjoint unit sets can coexist.
Diagnostics identify the block, instruction, phase, values, and registers.

## Final SSA is required

An edge reload or rematerialization is a new SSA definition. A successor cannot
continue referring to the original definition merely because the allocator
restored its physical register. Doing that makes the original appear live
through intervening instructions that legitimately overwrite its register.

The allocator records those restored definitions while reconciling edges, then
finishes their SSA links after emitting deferred stores: affected live-through
values get explicit block parameters and incoming operands, and uses are
rewritten to the parameter at their block's entry. This introduces no machine
instructions. The temporary records are consumed by this finalization and are
not consulted by the verifier or preserved as hidden analysis state.

The checks validate register lifetimes and constraints, not general instruction
semantics or stack-slot contents. The MIR timing model reads inputs before
writing outputs, so a result may take the register of an operand that dies
at its instruction. An early-clobber result (`x.gr64<early_clobber>` or
`x.rdx<early_clobber>`) is written before the
operands are read: `check_register_lifetimes()` rejects one whose register
shares a unit with any register operand of its instruction other than the
one tied to it, address registers of memory operands included. The
allocator reserves fixed early results before placing operands. It places
class results while the dying operands still hold their registers and
gives a tied class operand a copy when another operand reads the same
value. An opcode that writes a result early says so in its `WriteRegister`
(the generated AVX2 gathers and the guarded divide pseudos do), and
the verifier rejects such a result without the mark, so that the check
cannot be lost with it.
