# AArch64 integer instruction descriptions

`make generated-aarch64` builds just the AArch64 tables, and
`make generated` builds both targets. The shared readers in `llvmtables/`
consume LLVM's records and inferred effects from the flake's
`tablegen-aarch64` package. For local inputs set `LLPARSE_AARCH64_JSON`
and put `AArch64GenInstrInfo.inc` beside it or set
`LLPARSE_AARCH64_INSTR_INFO`.

The writers in `aarch64/llvmtables/` emit the following modules in
`aarch64/gen/`.

- `registers.py` has integer registers, their classes in LLVM allocation
  order and NZCV. Each X register overlaps its W register and a second
  unit for the high half. Only the low half is independently addressable.
  FP and LR have the assembly spellings x29 and x30.
- `instructions.py` contains the real LLVM instructions listed in
  `OPCODES` in `make_instruction_defs.py`. Add a name there to use an
  existing layout. Generation fails on unsupported operands, constraints
  or effects. MOVK ties Rd to src. SUBS defines NZCV in addition to Rd.
  RET reads Rn and its exit edge carries state.
- `features.py` gives per-CPU defaults and transitive ISA implications
  by feature spelling. `policy.py` applies signed changes in order.
  Removing a feature removes all features that imply it. The defaults
  are Neoverse V2 on Linux and Apple M1 on macOS. Clang spells the latter
  `apple-a14`. Both spellings are accepted. Unknown CPU, feature and
  function attribute names are errors. Recognizing `+sve` and
  `vscale_range` in integer functions implies no vector support.

## Function attributes

Attributes that are only facts or permissions on every target, on
functions as on parameters, are accepted without acting on them; the
lists are shared with x86 (`llvm_ir/fact_attributes.py`). On AArch64 also
`cold`, which x86 reads for frame layout, and `vscale_range`. Attributes
of the calling convention and anything that asks for code stay refused,
as `sanitize_memtag`, which AArch64 code generation would act on.

Integer functions accept `optnone`, `optsize` and `minsize`
without acting on all their preferences yet. Stack probing
(`probe-stack`) is refused by name. For `ssp`, `sspstrong` and `sspreq`
see Stack protection, for `zero-call-used-regs` Register clearing.

Intrinsics that make no code, `llvm.assume` and the others of
`isel/discarded_intrinsics.py`, are dropped as on x86: selection passes
their state on, and a value only they read (the metadata of a scope
declaration, a condition) is neither checked nor selected.

Lifetime markers of a whole alloca become `LIFETIME_START` and
`LIFETIME_END` in state order, carrying the slot, as on x86; markers of
other pointers or of part of an object pass their state on. Each alloca's
slot carries the proof of `isel/alloca_lifetime.py`, the x86 rule as it
is: `lifetime_scoped` when every access lies within its regions, and
`does_not_escape`. An alloca nothing but markers refers to gets no slot.
Frame lowering removes the markers after layout has read them.

`llvm.memcpy`, `llvm.memmove` and `llvm.memset` are lowered before the
leaf check (`aarch64/isel/memory_calls.py`). The shared planner
in `isel/lower_memops.py` expands up to 16 copy or move stores and
32 fill stores. A final overlapping chunk stays within the range.
Use Q registers for 16-byte chunks when FP and NEON are enabled.
Under `optsize` on ELF or `minsize` on either target, limit copies and
moves to four stores and fills to eight. Keep scalar accesses for
`noimplicitfloat` and Darwin fast TLS wrappers. Zero fills below 32 bytes
use XZR. A wider fill uses MOVI for a constant or DUP for a variable byte.
MOVI takes no register input, so allocation can rebuild it after a call.
A copy from constant data keeps its Q load from the original object
unless the whole chunk is zero. An integer chunk is an immediate when it is
zero, a logical immediate, or up to 48 significant bits (MOVZ or MOVN and
up to two MOVK), and a load otherwise (`immediate_store()`, as llc; size optimization changes
nothing). Late simplification leaves vector loads
alone to avoid materializing another copy of the data. Volatile operations, strict alignment
and sizes outside the budget take the library path.

The internal `<16 x i8>` load or byte splat has only store readers. A move joins all loads before any store.
Use the ordinary addresses and their actual alignment, including for stack
objects. As in llc, a Q copy next to two X stores or loads stays wide.
Measure store forwarding on hardware before changing that choice.

A frameless leaf uses the assembler's initial unwind rules for SP and
LR. Emit `.cfi_startproc` and `.cfi_endproc` on both systems unless the
function has `nounwind`, no `uwtable` and no personality. Refuse `naked`
functions before transfer.

## Registers and operands

GPR32 and GPR64 encode register 31 as zero. Their `sp` variants encode
it as the stack pointer. The two have disjoint units. The `common`
classes exclude both. A copy uses ORR with a zero first input and no
shift, or ADD with immediate zero if either register is SP. A single
instruction cannot copy between SP and the zero register.

The FP bank has one slot per V number. B, H, S and D share the low
64-bit register unit. Q adds a second unit. Reserve the third for Z above
Q. A scalar write clears the rest of the vector, including the SVE part,
so an upper part never has an independent live range. A lane insertion
must read the old vector. The low views use `bsub`, `hsub`, `ssub` and
`dsub`, for example `a.fpr128<dsub>[a.q8]`.

Ordinary calls preserve just the low units of V8 through V15. The mask
is the same on an invoke, including a second return. A live S or D may
move to one of those registers. A live Q needs a full 16-byte slot even
in Q8. The allocator uses FMOV for S and D and ORR of two equal sources
for Q. The stack operations carry their width and class through MIR text.
Integer-only functions omit the FP bank and its incoming values.

A shifted register contributes one register use and an integer property
with the shift kind in bits 7:6 and amount in bits 5:0. Only the logical
forms allow rotate right. An extended register reads W. Bit 5 selects
sign extension, bits 4:3 select byte, halfword or word, and bits 2:0
hold a left shift from zero through four. Reject doubleword extensions
in these W-input forms. ADD immediate has a 12-bit value and a shift
of 0 or 12. MOVZ and MOVK shift a 16-bit field by multiples of 16.
`operands.py` checks these encodings.

Use X17 as a volatile register and X18 likewise on Linux unless
`+reserve-x18` is set. X18 is always reserved on Darwin. Refuse other
`+reserve-xN` and `+call-saved-xN` requests until argument passing and
callee saves honor them. BL and BLR clobber the linker scratch registers
X16 and X17. A local branch cannot acquire a veneer here. A function
stays in one section and branch planning rejects an out-of-range B,
including one reached by expanding a conditional. Revisit both registers
before splitting functions across sections.

Reserve FP and LR for now, even though LLVM
can allocate LR. The return convention needs the caller's LR as a fixed
entry argument, a fixed input to RET and a value preserved through the
exit block like other callee saves. A call clobbers LR. Frame lowering
saves FP and LR together when a frame pointer is required.

## Integer fields and constants

The tables describe immediate shifts and extensions by their underlying
UBFM and SBFM instructions. Both bit positions must fit the operand width.
EXTR with equal inputs rotates right. Register shifts use LSLV, LSRV,
ASRV and RORV. MADD and MSUB take the accumulator last.

Logical immediates use LLVM's encoded N:immr:imms field. Each mask repeats
a rotated run of ones in a power-of-two element. Neither zero nor all ones
is encodable. Decoding ignores high rotation bits outside the element.
Encoding uses the smallest period and clears those redundant bits.

`constants.materialize` plans integer moves without building MIR. It tries
one MOVZ or MOVN before a logical ORR, then a wide move and MOVK. Count
zero and all-one halfwords to choose the initial fill, preferring MOVZ
on ties. Fill the other halfwords from low to high.

An ORR base can also take MOVK patches. For one patch try clearing or
setting that halfword or copying its counterpart from the other 32 bits.
For two patches try repeating a halfword, then joining the ends of a
circular run of ones. If two encodable halfwords each occur twice,
both need two patches. Use the first from low to high. LLVM's choice in
that tie depends on hash table order.

After ORR with one patch, LLVM's `expandMOVImm` tries the other pairs
before any triples. Try ORR with another ORR, AND or EOR in that order.
For ORR, cover the bits with two repeated runs. For AND, cover the zeros
instead. For EOR, use the number of runs in one period to infer the
shorter period, then try each of the first three run starts. Finally try
a MOVN followed by EOR or EON with a shifted copy of the same register.

For three instructions prefer wide moves, then ORR with two patches,
then MOVN and MOVK with a shifted EOR or EON. In the four-wide-move
fallback, a repeated low 32-bit half needs only its first two moves and
an ORR with itself shifted left by 32.

## MIR text

Import the dialect with `a = import aarch64`. The printer always uses
`a`, including for types in generic MIR such as `i64[a.x0]`. Register
and class names are lowercase LLVM names (`a.lr`, `a.gpr64sp`).
An assigned result can read `%v:a.gpr32[a.w0]`. The subregister
`a.xzr<sub_32>` names the W view of the zero register.

Integer fields precede the register operands in brackets, in instruction
order. For instance `a.MOVKXi [42, 16] %v:a.gpr64` replaces the halfword
at bit 16. The parser checks each field against the opcode's operand
specification and reconstructs ties such as MOVK's. Logical masks and
shifted register operands use the encoded integers described above.
See `test/aarch64/registers.mi` for a complete file.

## Target lookup

Both `aarch64` and `arm64` select this backend. `aarch64/target.py`
accepts little-endian LP64 Linux and macOS, with Clang's default layout
for each when LLVM input omits it. The architecture alone does not imply
a supported ABI. Standalone MIR has the same restrictions on its triple
and layout. The generic and machine operations in a file both have MIR
opcode descriptions, so the namespace chooses the property syntax.

## Integer functions

The pipeline in `aarch64/passes.py` starts with debug and probe detachment,
loop strength reduction on LLVM IR and transfer. In functions with loops,
prepare scalar GEPs as byte additions, including constant expressions.
`aarch64/strength_reduction.py` then supplies the target policy for the
shared solver (doc/strength_reduction.md).

Selection lives in `aarch64/isel/`. `__init__.py` holds the pass, the leaf
check and the rule table from generic operations to their selectors;
`context.py` the selection context and what every part builds with
(instructions from their operand classes, constants, page references, the
extensions a carrier needs or holds); `matchers.py` the queries on generic
MIR that select nothing; `arithmetic.py` arithmetic, shifts, bit fields,
carry chains, intrinsics and the constants of operands; `conditions.py`
compares, CCMP chains, overflow flags, selects and branches; `memory.py`
transfers, atomics, allocas and jump tables; `calls.py` calls, returns and
variadic arguments. Each imports only those before it in this order:
matchers, context, conditions, arithmetic; memory and calls take context.
The ABI planning (`leaf.py`, `boundary.py`), overflow bits, memory calls,
atomics and jump tables before or beside selection live there as well.

As in LLVM's AArch64 TTI, rank register count before instruction count,
then base additions, recurrence updates, IV multiplies, scaling, immediate
and setup costs. Allow a base plus a signed nine-bit byte offset or an
unsigned twelve-bit offset scaled by the access size. An index replaces
the offset, with scale one or the access size. Charge extra for scaling
beyond one. Treat add and compare immediates alike, including negation
and the optional twelve-bit shift. No writeback preference discounts
recurrence updates. The comparison charge favours counting down to zero
even on cores with compare fusion.

After splitting values in several registers and aggregates and expanding
address calculations and integer intrinsics, the target check refuses
unsupported types and control flow. It allows integers wider than 64 bits
for wide integer lowering to split. Selection checks again. This establishes
the vector phase. Unread-load removal follows, as after vector
legalization on x86 (doc/vector_legalization.md): the members of a split
aggregate load that nothing reads, and loads left unread by the
expansions, go before wide integer lowering doubles them into limbs. The
ordinary constant, wide-integer and scalar stages can then use the same
phase checks as other targets.

The first eight integer and pointer arguments occupy W0 through W7 or their X registers,
and a result uses W0 or X0, one in several parts X0 onwards. The ABI stage marks the boundary arguments.
Selection recovers the assignment from a standalone function too. Transfers and the
return edge request their data operands on one worklist. Select each
demanded value once. Reject unsupported operations even when unused.

After selection and critical edge splitting, run the shared placement
pass with CSE and equal block argument elimination (doc/placement.md).
Keep NZCV unspillable. Count SDIV and UDIV as long latency when choosing
between equally frequent blocks. Neither traps on this target. A loop
hoist may save a division on each later round. Moving a
division off an edge after allocation can only save a jump at the cost
of an extra division on the other path. Give `hoist_edge_moves` the four
W and X forms as `no_speculation`. Both arms can still share a quotient
through CSE or by hoisting an identical prefix.

The CSE policy in `aarch64/placement.py` takes the pure register
calculations `PURE` of `aarch64/instruction_lists.py`, which holds the
instruction lists, sets and maps of every AArch64 pass with what they say
(transfer forms and widths, write-back and pair forms, frame transfers,
flag-setting forms, register branches). Its key includes the result class and subregister along with the opcode,
properties and inputs. Keep comparisons and flag readers separate so that
each NZCV definition still has one local use. Exclude all memory accesses,
even invariant loads, and all calls, even speculatable ones. ADRP may
merge for equal page references including the addend. The allocator
can recreate a page address across a call without a spill slot.

An ORR of two zero registers is eligible too. Its inputs keep the shared
pass from treating it as an operand-free constant. Sharing one across a
call can require an earlier callee save and cost an early return its
frameless path. See the AArch64 placement entry in doc/benchmark_log.md.

Run `cse_constants` before switch lowering so cases passing equal constants
to a block argument can share one mask (doc/switch_lowering.md).
Enable `local_selects` in that pass (doc/cse.md). Sharing identical
selects before splitting their flag readers avoids duplicate comparisons
and register copies for equal arguments at a join.

The generic scheduler and allocator run on the placed instructions.
For ordinary loads already ordered before the update of a loop index,
leave their placement to the data users (doc/scheduling.md, "Loop-carried
values"). A run of indexed loads need not all be live at once.
Use `carried_intermediates` to let an update take back the loop argument's
register through one three-address operation. The GPR bank budgets that
ordering and adjacent transfers. Readers of the header argument itself
still keep their usual priority.
Copies use ORR with the zero register, available as a fixed entry value.
Before frame lowering, run the shared edge-move pass (doc/block_layout.md).
Keep a compare and its adjacent B.cond together for fusion. Hoist copies
above the pair if they leave its inputs and results alone. A W write also
overwrites the corresponding X register on sibling paths. The register
unit checks cover both widths. The driver's `--check-regalloc` checks
value flow after allocation and again after edge moves, with the same
rules for incoming arguments (doc/regalloc_check.md).

Frame slots remain symbolic until frame lowering. The
emitter writes the allocated instructions between the common function
header and the object format's size and footer directives.

### Word writes and narrow integers

A W instruction allocates the containing X register and names its low
half with `sub_32` on reads and results. The allocator can thus carry the
whole physical value to a later X read. Every W write clears the high
half. A truncation only forwards the value, so an extension from i32 to
i64 after truncation, from an argument or from a call result still needs
a W write.
A W producer already provided that write. This also lets a constant
below 2^32 use the W move sequence even when its consumer reads X.

Arithmetic that needs only the low bits can run in a wider carrier.
Signed division needs both inputs sign extended and unsigned division
needs them zero extended. Neither traps. For a remainder, MSUB subtracts
the product of quotient and divisor from the dividend. It uses the same
extended operands as the division. An immediate right shift of a
narrow value extracts just the significant field with SBFM or UBFM.
For a variable right shift extend the input first. W shifts read five
amount bits and X shifts read six. Omit an AND on a variable shift or
rotate count when it preserves all those bits. Mask the count for i1
through i4 because the higher bits of an argument or a truncated value
can be arbitrary. Explicit return attributes can also require an extension.

A division or remainder by a constant becomes llc's sequence, without
SDIV or UDIV, from the plans of isel/magic_division.py. A magic number of
32 bits takes SMULL or UMULL and reads the high half by a shift, one of
64 bits SMULH or UMULH; up to 16 bits, or where a bounded dividend keeps
the product within a register, MUL and a shift. As on x86, a bound below
the divisor is the quotient 0 and the remainder the dividend, before any
plan: the bound of the product keeps the shift within the register only
from the divisor up. A signed magic number
whose sign differs from the divisor's adds or subtracts the dividend; at
32 bits ADD adds the high half to the dividend's whole register, of which
only the low half is read. An unsigned plan that rounds down increments
the dividend: at 32 bits UMADDL adds the magic number to the product, at
64 bits CMN and CSINC saturate the increment, as the largest dividend
keeps its quotient. An unsigned power of two is a shift or an AND, a
signed one adds `2^k - 1` to a negative dividend by CSEL on its sign
before the shift, or the dividend's shifted sign where the addend has no
immediate; its remainder masks the dividend and its negation and selects
by CSNEG. An `exact` division multiplies by the inverse of the odd part.
A remainder subtracts the product of quotient and divisor: by one shifted
ADD or SUB for a factor of `±2^n ± 1`, by llc's two shifted operations
for another positive odd factor, by MSUB otherwise; where a division of
the same operands in the block computes the quotient anyway, the
remainder takes it, as llc's visitREM. `minsize` keeps SDIV and UDIV for
all but unsigned powers of two and ±1, as llc's isIntDivCheap(). Before
the intrinsics are lowered, a remainder by a constant compared with a
constant becomes a divisibility test (isel/divisibility.py) and one read
only in its low bits narrows its multiplication
(`R_NARROW_DEMANDED_REMAINDER`), both but under `minsize`.

An extension changes nothing where the carrier already holds the value
extended. Selection asks `isel/carrier_extensions.py` at its first
extension of a function: what each narrow carrier holds above its source
bits, from what the AArch64 instruction of each operation leaves there.
LDRB and LDRH clear the register unless a sole sext reader turns them into
LDRSB or LDRSH. REV16 after LDRH preserves the zero upper halfword.
A truncation of a load that zero-extends at most its own
width keeps that cleared register. Compares and right shifts clear it, and a constant
narrower than a word is materialized masked to its source bits. A call
result declared `zeroext` or `signext` arrives extended to 32 bits, as
llc trusts it (AssertZext, AssertSext), but AAPCS64 leaves its high half
open. Selection forwards the result as a W value through extensions,
truncations and block arguments, so whether a read needs that half is
asked of the selected readers once selection is done
(`clean_call_results()`): where one reads all of X, directly or through
the block arguments the result reaches, one W move after the call
clears it for all of them. Then
AND, ORR, EOR, CSEL and the extensions follow by their formula on whole
registers, and block arguments meet their edges, solved from the top.
An operand constant counts by what both its signed and its masked form
hold, since CSINV makes -1 and a logical immediate can be encoded from
the signed value. An i1 select counts by its arms, so where it keeps a
boolean in a register that CSEL would first test with TST #1, it becomes
AND, BIC, ORR or ORN of the two registers only as far as those keep what the arms
promise: a zero extension survives AND and BIC, ORR only with a clean
condition, ORN never, a sign extension none of them
(`_boolean_select()`). llc makes the same logic of a select with a
constant arm. UDIV and UREM of zero-extended carriers stay zero-extended,
as a quotient or remainder never exceeds its dividend, and so do ADD, MUL
and LSL of such carriers where `unsigned_upper_bound()` proves that the
result does not wrap at the source width: the register then holds the
exact result. Legalization drops `nuw` when it widens the operation, so
the bound, not the flag, says so; an i16 product of a byte and a small
constant divided on through a chain of UDIVs needs no mask between them,
as with llc. Nothing is declared in a type, so no generic rewrite has
anything to keep true; the question comes after the last one. llc keeps
the same facts in ComputePHILiveOutRegInfo() and the known bits of its
selection DAG. x86 answers it after selection on machine instructions
(x86/extension_analysis.py).

The shared switch planner builds comparisons, branches, bit tests and
jump tables (see "Jump tables") before the target check. Use LLVM's
default bit-test limits within a 64-bit word. One, two or three targets
need at least three, five or six comparisons respectively, with at least
two for one target. A variable right shift of the mask (W for ranges
up to 32, X otherwise) puts the selected bit at bit zero for TBZ or
TBNZ. Computed results stay disabled.

### Integer intrinsics

Reject unknown llvm.aarch64 intrinsics before transfer. The generic
verifier needs the intrinsic attributes to check the ordering of a call.
Leave vector results to the type check before scalar legalization.

With the crc feature, select the eight llvm.aarch64.crc32 intrinsics
directly. The accumulator and result use W. Only the two doubleword
forms read the data from X.

Expand signed and unsigned minimum and maximum to a comparison and a
select. A population count takes CNT, as llc's: the integer, zero-extended
to 64 bits or to 128 for wider ones, moves to a D or Q register (FMOV of
the W register for an i32 clears the rest), CNT counts each byte and ADDV
sums the bytes, UMOV reads the sum back; a byte needs no sum. Vector lanes
wider than a byte add CNT's counts in pairs with UADDLP, once per doubling,
after wider vectors were split into D or Q pieces (`_population_count()`).
Without NEON, or in a CXX_FAST_TLS function, the shared integer expansion
stays. A freeze forwards its input
at selection, when all its uses read the same machine value. It does
not write W, so an i32 freeze cannot by itself remove a zero extension.

Select bit reversal with RBIT on a W or X register. For a narrower
integer, shift the high bits down to discard any input padding. Byte
swaps use REV or REV16. Count leading zeros with CLZ and trailing zeros
with RBIT then CLZ. For a narrow input align the field to the counted
end and set the next bit, so that a zero field yields its own width.
Vector lanes of up to 32 bits count leading zeros with CLZ and trailing
zeros with CLZ after RBIT, behind REV16 or REV32 for wider lanes, as llc
(`reversed_lanes()`); the reversal is selected, not rewritten, as the
shared rules fold a leading count of reversed bits back into a trailing
one. A single 64-bit lane counts in an X register; two count with CNT the
zeros of the value with its leading one smeared right, or the ones of
`~x & (x - 1)`, as llc (`_vector_bit_count()`). An inversion of a vector
is NOT.
For absolute value sign extend narrow inputs and conditionally negate
negative values with CSNEG.

Reduce funnel shift counts modulo the width. At zero select the high
input for a left shift and the low input for a right shift. For a
nonzero constant on i32 or i64, use EXTR of the concatenated inputs,
subtracting a left count from the width. Equal inputs rotate. Fold a
single-use rotate into the ROR operand of AND, ORR or EOR, using BIC,
ORN or EON for an inverted input. An inverted input without a rotate
takes BIC, ORN or EON too, with its LSL, LSR or ASR folded. Arithmetic
operands cannot encode ROR.
For a variable i32 or i64 rotate, use RORV, negating the count for a
left rotate. For unequal inputs, shift one by the register count. Shift
the other by one and then by the complemented register count. The latter
uses only the low five or six bits, so the combined shift is the full
width at zero. Narrower funnels use the generic expansion.

Integers wider than a register go to limbs before wide integer lowering
takes them: counts and reversals of i128 per limb
(`expand_i128_bit_intrinsic()`), counts and reversals of i65 to i127
through i128 (`expand_odd_bit_count()`, `expand_odd_reversal()`), population counts as the sum of the
limbs' counts, saturation and variable funnel shifts by the shared wide
expansions, absolute values as a compare, a negation and a select
(`R_ABS`). An i128 division or remainder calls `__divti3`, `__udivti3`,
`__modti3` or `__umodti3`, as llc does (isel/runtime_calls.py). That call
is made after the boundaries were split and splits its own i128 values
(`split_aarch64_call()`).

Three-way compares and saturating left shifts take the shared expansions
(`expand_three_way_compare()`, `expand_shift_saturating()`), at every
width.

Compute unsigned saturation from a comparison. Signed saturation of 32
or 64 bits is ADDS or SUBS and a CSEL on V of the bound, the result's
sign flipped by the minimum, as LLVM's expandAddSubSat(). A narrower one
is computed in 32 bits, where it cannot overflow: the sign-extended
operands (SXTH or SXTB folds into the ADD or SUB), the exact result, which
overflowed where it differs from its own truncation sign-extended (CMP
with SXTH or SXTB), and `(s >> 31) ^ MAX` as the bound. That is two
instructions fewer than llc, which clamps against both bounds with a
CMP and CSEL each.

Take `llvm.{s,u}{add,sub,mul}.with.overflow` apart where `extractvalue`
reads it (aarch64/isel/overflow.py). Of 32 or 64 bits the result becomes the
plain `add`, `sub` or `mul` and the overflow bit a builtin of its own,
`aarch64.overflow.<kind>` on the same operands. Selection makes the bit
NZCV at its reader, as a compare: a single reader in its block, a
branch, CSEL or CSINC, takes the flags; others read a CSET. Sums and
differences set the flags with ADDS or SUBS, V for signed and C for
unsigned, and the ADDS or SUBS also computes the `add` or `sub` of the
same operands in that block: the generic operation and the bit share
one instruction, whichever is selected first, so that placement cannot
sink the arithmetic away from its flags. An unsigned compare of a sum
with one of its addends in the sum's block, `a + b < a` and the swapped
and inverted forms, is the same bit, `uadd` or `uaddnc` for no carry
(`_carry_compare()`), so ADDS sets the carry as llc's does. Constant
addends keep the compare (CMP with an immediate), and so do compares
joined by `and` or `or`, which head a CCMP chain. A difference and the
compare of its operands share SUBS already (reuse_aarch64_flags()). A 64-bit product overflows if
UMULH is not zero, which a branch tests with CBNZ, or if SMULH differs
from the low half shifted right arithmetically by 63. A 32-bit product
is the low half of the SMULL or UMULL of its factors, which overflowed
if that 64-bit product differs from its sign-extended low half, or has
any of its high 32 bits set (TST). Narrower and odd widths compute in a
32- or 64-bit carrier, as llc: they overflow if extending the narrowed
result does not give the carrier's, or if the carrier overflowed for a
product of 33 to 63 bits. 65 to 128 bits go into the shared expansion
of i128 limbs (isel/overflow.py).

Wide integer lowering uses carry operations on AArch64. A link of
`g.add_carry` is ADDS without a carry in and ADCS with one, `g.sub_borrow`
SUBS and SBCS; a link whose carry nothing reads and none comes into is
plain ADD or SUB, or MADD or MSUB of a one-use product. C holds a carry as
set and a borrow as clear, so a carry stays in NZCV only between links of
one kind, where isel/carry_chain.py allows it, as on x86. A borrow from an
unsigned comparison of 64-bit limbs is the C of its CMP. Any other carry
is a value: CSET makes it, and CMP with 1 (for a sum) or a subtraction
from zero (for a difference) puts it back into C. A borrow added to a
counter, `x + 0 + borrow` or `x - -1 - borrow`, is CINC on the borrow's
condition. `g.wide_compare` is CMP of the low limbs and SBCS of each pair
above, read in its block as a compare is (LO, HS, LT, GE), else CSET.

### Combining one-use operands

Before selection, the AArch64 stage that lowers addresses and constant
expressions also runs the shared generic rewrites (`GENERIC_RULES`,
doc/isel.md) but for those that cost AArch64 instructions
(`_COSTLY_RULES` in aarch64/passes.py): rules that trade a scaled or
extended register index for a narrower access or an extension of their
own, or take the step of post-indexed accesses out of a loop. The others
give the forms selection below expects, such as `x & -16` for the trip
count strength reduction writes as a truncation and two shifts.

ADD, SUB and the logical operations can absorb a constant shift of one
input. A right shift must already be at carrier width. Only commute when
the operation permits it. An immediate ADD or SUB takes either twelve
low bits or twelve bits shifted left by twelve. Negating a constant can
exchange ADD and SUB. Prefer the cheaper materialization, with addition
winning ties.

Fold a single-use product of two variables into MADD on either side of
an addition, including pointer addition. MSUB subtracts the product
from its accumulator, so only the right operand can fold. The low bits
of the result suffice at narrower widths too. A 64-bit product of two
factors that fit 32 bits is UMADDL or SMADDL of their W registers,
UMSUBL or SMSUBL where it is subtracted (`_long_factors()`): known
leading zeros or sign bits decide, as in llc, not the shape. The
multiply reads the source of an extension of a word or of an AND with
0xFFFFFFFF, so the AND goes unless other readers keep it, and the W
register of any other factor, such as a right shift by 32. Reading the
source keeps both it and the extension live where others read the
extension too; llc makes the same choice.

Read multiplication by a power of two as a left shift, including scales
introduced by GEP. This lets arithmetic, bit-field operations and indexed
loads and stores absorb the same scales. A standalone negative power of
two uses subtraction of a shifted register from zero.

For other constant products follow LLVM's AArch64 multiply combine.
Split an odd factor one away from a power of two into an addition
or subtraction with a shift. For a scaled difference put the larger
shift in a separate instruction when it is the minuend. Prefer MADD
or MSUB for an even factor with a single accumulating use. The V2
fast shifted-register forms also cover two successive additions or
subtractions with shifts of at most four. Keep multiplication when
none of these decompositions applies.

For a single-use product by `2^n - 1` with `n >= 3`, form
`y + x * (2^n - 1)` as `(y - x) + (x << n)`. For subtraction use
`y + (x - (x << n))`. Both put the shift in the second operand,
where it folds. On Neoverse V2, shifts through four have the latency
of an unshifted ADD or SUB. Larger shifts cost an extra cycle but still
save the separate shift, as in LLVM's selection.

A shift with one reader folds into it as a shifted register operand. A
shift with several readers folds into each ADD, SUB or logical operation
only when that is free, as llc's `isWorthFoldingALU()` with ALULSLFast:
a left shift by up to four places of a value that is no zero or sign
extension (which the extended register forms take). A reader that cannot
take it keeps the shift alive, the others still fold. Larger shifts stay
one LSL for all readers. A scaled register index takes its shift
regardless of other readers.

A product wider than a register takes the high half of a 64-bit product
from UMULH, or from SMULH when both factors are sign extended, and adds
the cross products with MADD, as llc does.
An integer wider than a register that crosses an edge becomes one
block argument per i64 limb in wide integer lowering
(`limb_arguments`, doc/wide_integers.md), so selection never sees one.

ADD, SUB and CMP can absorb extension of a byte, halfword or word in
their second operand, optionally followed by a left shift of up to four.
Recognize explicit extensions and low masks.
Commute ADD or swap the comparison predicate to put the extension
second. For a narrow compare extend the first input explicitly and
the second in CMP if the width permits. Prefer a load that can supply
its own extension. An i32 definition that already writes W needs no
zero extension. Keep subtraction from zero on the shifted-register
form because the extended form reads SP for register 31.

A single-use left shift followed by a mask keeping a contiguous low
field of the input becomes UBFIZ (the wrapping form of UBFM). Ignore
mask bits below the shift and above the logical width.
A right shift followed by a low mask is UBFM when every retained bit
comes from the input. A left shift by L followed by a right shift by R
uses UBFM for a logical right shift or SBFM for an arithmetic one. The
rotation is R minus L modulo the register width. The highest source bit
is the logical sign bit minus L, even for a narrow value. If L exceeds
R, the field starts above zero low bits.
A zero or sign extension of a truncation back to the truncated value's
type is no instruction when known bits show the truncation lost nothing:
bits above the narrow width known zero for a zext, more sign bits than
it drops for a sext (`_lossless_truncation()`). LLVM's DAG drops the
mask such a zext becomes through known bits; strength reduction writes
`(n >> 3) << 3` as `zext (trunc (lshr n, 3) to i61)`. The rule is
AArch64's own: in the shared simplification it removed masks x86 shared
between several readers.
An extension of a single-use truncation of a single-use right shift by a
constant is UBFX or SBFX of the shifted value, as llc's, when the field
lies inside it (`_shifted_field()`): UBFX in either size clears what
lies above. SBFX takes the size of the extension, because an X SBFX
fills bits 32 to 63, which the free zero extension of a W result takes
as clear: a sign extension to W takes an X value's field only below bit
32, and a W field gives no sign extension to X.
A single-use AND with a low mask followed by a left shift is UBFIZ, as
llc's, the field cut at the register width (`_low_field()`). A sign
extension read only by a left shift, or by a multiplication by a power of
two, is SBFIZ (`_shift_left()`), unless it costs nothing already: the
carrier holds it, or a load gives it as LDRSW, where SBFIZ would only
replace LSL. A sign extension with other readers stays, and so does one
with a twin: another extension of the same source to the same type,
kept as SXTW by other readers and shifted alike, with which it would
share SXTW and LSL after CSE, where SBFIZ keeps the narrow source alive
beside them. Twins that both become SBFIZ share that instead. An index the address mode takes
with its extension (`[x, w, sxtw #3]`) is selected before and stays. Where the shift leaves no bit of the
extension, LSL of the narrow value does, as llc's.

A bit field inserted into another value is BFM, printed as llc's BFXIL
or BFI (`_bit_field_insert()`): `k | v`, where `v` holds exactly one run
of bits F of some register and `k` is clear in F. The operands are
disjoint, so ADD and XOR are the same as OR. `v` is an AND with the run,
optionally of a right shift (a field taken down, BFXIL) or of a left
shift by F's lowest bit, a left shift (of a low field, the UBFIZ shape),
or a logical right shift that leaves the low bits up to the top. Where
`k` is an AND of some `a` with the complement of F, BFM inserts into
`a`, and the AND dies unless other readers keep it; otherwise BFM
inserts into `k` itself, when its known bits are clear in F. A field
that lies above bit zero and is not shifted into place is brought down
first, an LSR that makes two instructions of AND, AND and ORR.
BFM ties the register it inserts into, which costs a copy where that
value lives on, and takes two cycles on Neoverse V2 where AND and ORR
take one each. So it is chosen only where it saves instructions,
counting the copy, the operations that die with it, and a shift that
ORR took as its shifted operand; a shifted field inserted into a value
already clear there (LSR and BFI against UBFX and ORR) is two either way
and keeps the shorter chain of ORR. Nor does BFM insert into a constant,
which ORR takes as an immediate, or take the field of an accumulator the
result is carried back to on an edge, `acc = (acc << 1) | bit`, where
tying the other register makes the loop copy. Integers narrower than 32
bits stay AND and ORR, which carrier extensions
(isel/carrier_extensions.py) take as computed on whole registers: BFM
keeps the padding of the value it inserts into where a dying AND may
have cleared it, and narrow inserts are too rare to teach that padding
reasoning, a source of wrong code before, a second way to compute AND
and ORR.

Before CMP, CCMP or a zero branch, a byte or halfword load already
clears the upper bits of W. For equality and unsigned comparisons,
keep the load on the left so CMP can extend the other operand. Signed
ordering still needs sign extension, except for a test of the sign alone.
Use TST of the logical sign bit for a narrow value, or TBZ/TBNZ for a
branch. Keep masks on narrower fields within a loaded byte or halfword.

Omit zero extension of a logical right shift. Its constant form extracts
only source bits and its variable form clears input padding first.
AND with a nonnegative mask within the logical width also clears
padding. A negative mask may keep padding bits and needs the extension.

As in LLVM's AArch64 machine peepholes, split a private constant that
needs multiple moves into two immediate operations when possible.
For addition and subtraction split the positive magnitude at bit twelve
and use the high part first. For AND keep the span from lowest to highest
set bit and then clear the holes. For OR and XOR use the lowest run of
ones and the disjoint remainder. Both masks must be encodable.

### Integer memory operations

Expand `llvm.experimental.memset.pattern` on LLVM IR before strength
reduction. As in LLVM's loop expansion, the count is in elements.
Skip a zero count and otherwise store one integer or pointer per iteration,
advancing by the allocation size. Limit the alignment to what the input
alignment and stride both guarantee. Keep volatile stores volatile. For
profiled functions use the usual zero-test and loop weights on the new
branches. Use this loop also for constant patterns on Darwin, where LLVM
can instead create a module constant and call `memset_pattern16`.

Merge neighbouring constant stores after address lowering, as llc does
(`merge_aarch64_constant_stores()`, doc/load_store_combining.md, "Runs of
constant stores"). Stores merge up to 8 bytes, priced by `materialize()`,
and a zero costs nothing, since WZR and XZR store it. Sixteen zero bytes
stay two 8-byte zeros, which the pairs pass makes one STP XZR, XZR: a
zero Q register would take a MOVI more. Unaligned accesses are allowed,
and under `strict-align`, where selection refuses an unaligned merged
store, nothing merges. Stores of a non-constant value stay unmerged.
Their two fields already copy as LDP and STP, as short as one vector
copy.

Pass state unchanged through the invariant memory markers. The descriptor
from `llvm.invariant.start.p0` can be arbitrary because its only consumer
is `llvm.invariant.end`, which also emits nothing.

`llvm.prefetch.p0` uses PRFM or PRFUM with the address modes of a
doubleword access. Keep the state edge for the hint. Locality zero
requests streaming at L1, and localities 1, 2, 3 select L3, L2, L1.
Encode reads, instruction fetches and writes in the top two bits of
the five-bit hint as LLVM does. Print the numeric encoding for a
write to the instruction cache.

Record lower bounds on object offsets before strength reduction drops
inbounds GEPs, or before transfer in functions without loops. This lets
load raising distinguish accesses to later fields from accesses at the
start of a global or stack object (doc/memory_disambiguation.md).

Expand pointer constant expressions with the same casts as instructions.
A pointer to integer cast keeps the low bits of the address. Converting
an integer back to a pointer zero extends to 64 bits, including after
a cast that kept only the low 32 bits without writing W.

Expand `llvm.load.relative` with the shared rule. Load a signed 32-bit
displacement at the indexed address and add it to the original base.

Before scalar legalization, use the shared byte combiner on exact runs
of up to eight bytes. It recognizes both byte orders for integer loads
and stores. A reversed run uses REV16, REV W or REV X. Ordered and
volatile accesses stay separate.

Use the generic GEP rewrite to expose byte offsets. A displacement is
unsigned in units of the access size when it fits twelve bits, otherwise
signed in bytes when it fits nine. Larger constants need a separate add.
Right before selection, `split_large_offsets()` (aarch64/isel/large_offsets.py)
turns a positive constant below 16 MiB that is out of reach into an ADD of
its high part, `lsl #12`, and keeps the low twelve bits for the accesses,
when every reader is a plain load or store that can take them. Placement
CSE then shares that ADD between the fields of one page, across blocks
where its profitability rule allows, as LLVM's CodeGenPrepare splits large
GEP offsets around a common base; a single access trades its constant and
ADD for the one ADD.
For a split access try adding its piece offset to the original constant
within the same block. For Q transfers also look through a pointer from
an earlier block so split pieces keep a common base for LDP and STP.
Keep the nearer displacement if the sum is out
of reach, the intermediate feeds its base back on a loop edge, or an
unaligned displacement would prevent pairing on a base with more than
two users.

For at least four consecutive Q loads or four consecutive Q stores in
one block, the addresses may come from a predecessor. Keep the first
address as a common base when each displacement
otherwise needs a private ADD (outside signed byte reach and not a
multiple of 16). This saves at least three ADDs for one live register.
Limit each run to 64 transfers so even its last offset fits a pair.
For a split transfer straddling the end of scaled reach, reuse the
pointer the last piece already needs. The late pairing pass still
checks intervening instructions and register conflicts.

A register index can be an X register or a sign or zero extended W
register. Absorb multiplication by the access size into the scale bit.
Base register 31 means SP, while an index or stored register 31 means zero.

Select the state graph in definition order. Keep the state mapping for
the function because any block can use the entry's unordered state, for
example for division by a nonzero constant. Carry parallel loads, joins
and volatile ordering through scheduling. Ordered divisions pass state
through. An unordered division has no state result to select.
Accept byte, halfword, word and doubleword transfers, including pointers
in the default address space. Refuse, under strict alignment, unaligned
transfers. No addressing mode writes back the base yet.

Round integer memory widths up to whole bytes. A single transfer uses
the shared scalar legalizer, which clears padding bits on stores. Loads
keep the declared width for subsequent extensions. For three, five, six
or seven bytes, apply the [shared little-endian split](isel.md#odd-width-integer-memory)
before scalar legalization. Refuse volatile accesses that need splitting
so that a single volatile operation stays a single transfer.

The generic scalar legalizer can form a shared extending load. Fold a
single extension at selection too. Keep both views of the result, since
an indexed address can still consume the low word of the loaded value.

#### Narrow loads

After scalar legalization `narrow_aarch64_loads()` narrows a plain load
of i32 or i64 whose users together tell apart only the low 8 or 16 bits,
by `demanded_low_bits()`: a truncation, an AND with a mask within those
bits, an extension of such a truncation, a compare of the masked value.
The load itself changes, never a second one beside it. It reads the same
address with its memory width narrowed and the bits extended. Zero
extension is used unless every user sign-extends a truncation of
that width, which is LDRSB or LDRSH. On little-endian targets the
low bytes come first, so the address and its known alignment stay
correct. A range or nonnull fact describes the old width and is dropped.
An AND whose mask keeps every loaded bit now reads its input unchanged
and goes, and so does an extension of the truncation back to the loaded
width. This is the result of LLVM's zextload narrowing in the DAG and of
`optimizeLoadExt` in CodeGenPrepare, which covers users in other blocks.

Volatile, atomic and elementwise loads keep their width. Two more cases
also keep the word, as LLVM's `shouldReduceLoadWidth` does for AArch64:
- An address that adds an index scaled by the word's size. LDR scales
  the index, but LDRB and LDRH would need a separate shift.
- A constant offset that only the word's immediate reaches: LDR X
  scales its offset to 32,760 bytes and LDRH only to 8,190, so a
  narrowed load would need an ADD for the rest.
- A word whose neighbour at the same base is loaded at the same width,
  anywhere in the function. Once placed beside each other the two can
  pair into LDP, and a narrowed one cannot pair.

### Global addresses

Expand constant GEPs in function bodies into the same generic address
operations as variable GEPs. Leave initializers for `asm_emit.data`.

Use ADRP for the page. For a local symbol add the low twelve bits with
ADD. A load or store can take the low relocation itself if the object
alignment guarantees the low bits discarded by its scale are zero, and
then needs only the ADRP (aarch64/isel/pages.py). A GOT access instead
loads the pointer from its entry, which is invariant during the function.

The accesses of one global decide together, unlike llc, which folds per
access. They fold when one ADRP serves every offset the function uses:
an offset whose access ends within the symbol's alignment, up to a page,
is on the symbol's page and shares its ADRP, which llc does not; an
offset beyond needs an ADRP of its own. Several pages would each take an
ADRP and a register over a loop, or be rematerialized at every access,
where one ADRP and ADD serve all offsets as immediates; a word array read
at eight neighbouring offsets in a loop took one instruction more per
round folded. A single access always folds, also at an offset that
`split_large_offsets()` split into a high and a low part: the page
folding adds the two. An access also keeps the
full address when a reader that needs it (an indexed access, an escaping
pointer, an inline assembly memory operand) runs in its block or in one
that dominates it: the ADD is executed anyway, and folding would only add
an ADRP. A symbol operand of inline assembly prints the name and needs no
register. Executed-instruction counts decided these rules; they say
nothing about ADRP and LDR fusion or about the cost of the extra
registers on real hardware.

A global plus a constant offset as a value, where no access takes it,
is built off the global's address where one ADD encodes the offset. For
a larger offset there are three ways: ADRP and ADD of symbol+offset, two
instructions that need neither the global's address nor the constant;
two ADDs off the global's address, the high part shifted by twelve; and
the constant in a register and an ADD, never cheaper than the first. The
first is taken, as llc does, within the limits of the page folding:
a positive offset below 2^20 and within the object, never for a GOT
entry. Where another offset of the same global lies on the same 4 KiB,
the two ADDs win instead: placement shares the high part, and each value
then costs one ADD. A large constant that only additions to the same
base read splits into the two ADDs as a constant of one use does
(LLVM's `splitAddSubImm()`): the constant addresses of a global are all
built in the entry block, and those additions merge into one.

Refuse nonzero module flags for branch target enforcement, return address
signing and the guarded control stack. Zero leaves these protections off.

Only the small code model is supported. Check the module flag in LLVM
input and the data of a MIR capture. Always use the GOT for `extern_weak`
symbols, even with `dso_local`. An unresolved weak symbol has address
zero, which can be outside the range of ADRP.

Otherwise use direct addressing for `dso_local` symbols, including those
whose linkage or visibility implies it. On Mach-O also address strong data
definitions in the image directly. For nonlocal function addresses use
the GOT even on Mach-O. A function's body can be absent from a capture.

A global with one constant offset can carry the offset on both halves.
Keep it positive, below 2^20 and at most the allocation size, as in
LLVM. A scaled access also needs the addend aligned to its size. Never
offset a GOT entry.

Both halves carry the same symbol reference, printed as `@name`,
`private @name` or `got @name` in MIR, with an optional `plus N`
on direct references. The opcode distinguishes the high
and low parts. ELF uses the symbol itself and `:lo12:` for a direct pair
or `:got:` and `:got_lo12:` for a GOT pair. Mach-O uses `@PAGE` and
`@PAGEOFF` or `@GOTPAGE` and `@GOTPAGEOFF` after decorating the name.

### Comparisons and control flow

Make the selected blocks and their arguments before wiring the edges.
Each block takes its own state, and an edge passes the outgoing state and
the selected data operands in order. Copy successor probabilities without
changing that order. A return in any block uses the common ABI exit.
Split critical edges before scheduling so the allocator can reconcile
the incoming register assignments.

SUBS, ADDS and ANDS define NZCV as a fixed result. Emit CMP, CMN or TST
when the arithmetic result is unused. Extend narrow operands according to
the predicate, extending constants during selection. In particular i1 true
is stored as 1 but sign-extends to -1 for signed comparisons. Try a twelve-bit
immediate with shift zero or twelve. A negative constant can use CMN with
its magnitude. Zero must stay CMP to get the carry right. A register
operand that is a constant shift takes the shifted-register form of CMP,
on either side with the predicate swapped, and equality with a negation
(`0 - b`, shifted or not) is CMN, as llc. Only a shift or negation that
nothing else reads and that stands in the compare's block folds: llc
selects block by block, and a shift computed once outside a loop stays
there rather than lengthen the source's life into the loop. If every
reader uses the result as a branch or select condition, compare at each
reader, even in another block. Like LLVM's `sinkCmpExpression`, this can
extend the lives of the inputs but avoids materializing a boolean just
to test it. A single bit can branch directly with TBZ or TBNZ. After scheduling,
`reuse_aarch64_flags` drops a compare equal to the one NZCV still holds
when only flag readers lie between; a B.cond keeps its compare beside it
for fusion. A comparison used as data or on an edge produces a
boolean with CSINC (CSET). A select compares that with zero and uses TST
on bit zero for other i1 inputs. Until emission no NZCV lifetime
crosses a block boundary; the scheduler and verifier treat the register
as unspillable. The last pass lets a compare's flags reach into single
successors ("Compares whose flags survive" below).

For a local AND tested only by a branch against zero, use TST and
B.cond. A constant mask must exclude carrier padding, and a register
mask requires full-width operands. For a private variable bit mask
`1 << n`, shift the data right by n and test bit zero with TBZ or TBNZ;
for another reader of the flags, such as CSEL, TST that bit zero. A mask
used again stays available for the TST. A private AND compared with one
of its own operands, `(x & m) == m`, asks whether x has every bit of m:
BICS of m and x (m & ~x) sets Z exactly then, with x as a shifted
register operand where it is a shift, and its result goes to the zero
register, as llc writes it. A single bit `1 << n` read by nothing else is
again bit n of x, tested with the opposite condition.

### Zeros a branch proves

On the zero side of CBZ or CBNZ the tested register holds zero until an
instruction writes it. After allocation, `drop_known_zeros()`
(aarch64/known_zeros.py) follows that fact forward over the blocks and
drops a zero move into such a register; its readers take the tested
value, which is in the same register. This is llc's
AArch64RedundantCopyElimination. A zero move that stays is such a fact
for its own register. Where ways into a block meet, all of them must
bring the fact for the same value, so the value dominates its new
readers. Any write of the register or a part of it ends the fact, calls
and inline assembly by their clobber masks, and so does a block argument
in it. Edges out of a call or inline assembly, an invoke's landing pad
and the targets of a callbr, bring none, nor does a back edge: it is
visited after its header. A TBZ or a compare with zero is not taken: it
proves a bit or sets flags, not the register.

The IR keeps the constant. Passing the tested value to the join instead
(tried) makes it live along the edge; where allocation cannot give the
join its register, a copy replaces the zero move and other values move
with it, so many functions grow for the ones that shrink. After
allocation nothing lives longer. A vote for the tested register at the
definition of such a zero, as light as a constant's at a join, found
almost no case allocation did not already place there.

A W test proves only the low half. It removes a W zero move only where
an instruction wrote the tested value's W register, which clears the
upper half: any real AArch64 instruction, or the expansion of MOVi32imm.
A block argument may hold what a truncation of an X value named without
an instruction, with a dirty upper half, and so may a reload from the
stack or an output of inline assembly; a W argument of the function has
it undefined. All of these keep the move. Readers of a join argument
extend it themselves, but a zero extension of a value an instruction
defined writes nothing (`_writes_w()` at selection), so it would read an
upper half the move no longer cleared. An X zero move needs an X test.

**Possible extension across blocks.** LLVM's AArch64ConditionalCompares
recognizes a head branching to a second comparison or a common exit.
Only the head may reach the second block. That block must branch to
the common exit or a different successor. Both paths must pass the
same arguments to the common exit. A pass after placement and before
scheduling would have to follow empty blocks on split edges. Retain
the head's edge to the common exit and the other edge of the second
block. Multiply the probabilities along that other path and give the
common exit the complement. Preserve SSA inputs, locations and probes
as for a block join.

The head condition enables the second comparison. Otherwise supply
NZCV for the common exit. CBZ and CBNZ can become compares against
zero. TBZ and TBNZ would need an extra bit test. The second compare
must have no live arithmetic result or other flag readers and must
accept a register or an unshifted five-bit immediate. Speculate only
safe arithmetic. Exclude loads, even GOT references, stores, calls and
other flag writes. LLVM bounds branch delay and resource depth on a
trace. Start with short arithmetic sequences and avoid code growth.
The trade between speculation and mispredictions needs cycle counts
(doc/benchmark_log.md).

**Chains.** Match a private tree of i1 AND, OR and integer
comparisons, with the depth limit of LLVM's `canEmitConjunction` (six
levels below the root before the leaves). Keep the accumulating result
in NZCV. AND compares again on success, otherwise supplying flags that
make the new test false. OR inverts both choices. A subtree can follow
another only if its links all use the parent connective. Put a mixed
subtree first. If neither order works, leave the root separate and try
the children independently.

Prefer a large immediate first where a plain CMP or CMN can encode it.
Also prefer a private AND compared with zero first, so TST supplies
the flags directly. The mask and width rules are those for a branch.
Later links take a five-bit magnitude (CCMP or CCMN), otherwise a
register. A local branch, select or conditional increment can read the
final flags directly. For other uses materialize the combined boolean
with CSET. The same check for a legal chain tells zero extension that
CSET clears the upper bits.

The rule includes `select i1 a, b, false` and `select i1 a, true, b`.
In machine registers even a poison input supplies a concrete bit. When
the guard ignores b, false AND b is false and true OR b is true, in
either order. We infer no fact about b, move no operation computing
its inputs out of a guard and keep the state dependencies of loads.

**Booleans and compares of other blocks.** A compare is a leaf whatever
else reads it, in the chain's block or another: the chain compares again,
as LLVM's CodeGenPrepare sinks a compare into each block that reads it
and so leaves it one reader there, where testing its CSET would cost as
much and a register more. A loop branch on `n > 1 && acc < 1000` whose
exit reads `n > 1` again is `cmp; ccmp; b.hi`, and the exit compares
once more. Its inputs
then live up to the chain instead of the boolean, which can cost a
spill. Comparing again only where the compare has no other reader, or
where each input is read in the chain's block anyway, and testing the
CSET's boolean otherwise, does not pay: it moves those spills to other
functions, which then keep the boolean and a register across a loop,
and lengthens more code than it shortens on the integer, vector and
float samples (doc/benchmark_log.md). Other i1 leaves are booleans already in a register: an argument
of the block, an AND, OR or select of another block, or an i1 that is
neither a compare nor chains itself, such as a truncation. Its bits
above bit 0 may be anything, so TST #1 tests it, and only first, as
CCMP has no bit test. Where it is 0 or 1 it may follow too, as `ccmp w,
#0`: a compare, a constant, AND, OR or XOR of those, or an argument of a
block, not the entry or a landing pad, that every edge feeds such a
value, two blocks back. Then the order is free again, and a compare
whose immediate CCMP cannot encode goes first: `cmp x1, #63; ccmp w0,
#0, #4, lo; b.eq` for `select i1 %p, i1 %small, i1 false` with a phi
%p, where CSET, TST, CSEL and TBZ tested a boolean made of both. A
chain needs one compare at least: AND or OR of two registers is
shorter. llc splits such a branch in two instead (CodeGenPrepare's
splitBranchCondition): one instruction fewer on the path that has the
boolean, one branch more.

CSEL reads the zero register for zero. On its false arm use CSINC for
a single-use increment, CSINV for a complement or CSNEG for negation.
An increment can also be a byte step on a pointer. For two constants or
two offsets from the same base that differ by one, CSINC reads the lower
value twice when the upper one has no other use.
The same transforms on zero supply one or minus one. Swap arms and
invert the condition when the true arm has the transform. The low bits
are sufficient for narrow results. Adding a zero-extended comparison
or subtracting a sign-extended one increments on true. Use CSINC with
equal inputs and the inverse predicate for a private local comparison.
Subtracting a zero-extended comparison or adding a sign-extended one
decrements on true: SBC from the zero register where the condition is LO,
a borrow, as llc, else CSET and SUB. Where the increment goes to a sum of
two registers that nothing else reads and the condition is HS, a carry,
the three terms are one ADC; a borrow taken from a difference of two
registers is one SBC (`_carry_operands()`). The flags come as for CSINC: a
condition in another block, or with another reader, keeps the old form. `x > 0 ? x : 0` (smax with zero)
is BIC of x with x shifted right arithmetically by the width less one,
`x < 0 ? x : 0` AND of the same, in either arm order, after a sign
extension of a narrow x. Keep shared computations explicit.

After scheduling, `reuse_aarch64_flags` replaces a compare with flags
from an earlier ADD, SUB or AND in the block. Stop at every NZCV read,
definition or clobber. For a branch keep the producer adjacent for
fusion. A data reader can take the flags across independent operations.
Full verification checks unspillable lifetimes before allocation and
physical register interference afterwards.

The same subtraction gives all comparison flags. Reverse the predicate
for swapped unshifted operands. A negative immediate already uses the
same ADDS as CMN. For comparison of the result against zero only N and
Z agree in general. Use MI and PL for signed LT and GE. GT and LE also
need V, so keep the compare except after ANDS, which clears V. Match
the register width and keep any sign extension of a narrow result.
A TST repeating the producer's AND mask can also take its flags.

When a branch compares a zero-extended comparison with zero for equality
or inequality, branch on the original condition or its inverse. Require
single uses of the comparison and extension and keep NZCV local.

Branches on zero use CBZ or CBNZ after clearing any undefined high bits.
Use TBZ or TBNZ for an i1, a test of one masked bit or a sign test. Read
the original sign bit even for narrow types. A truncation needs no code
and a constant right shift can move into the bit number. A bit shifted
in by a single-use arithmetic shift reads the original sign bit.
Bits below 32 use the W view even on a 64-bit input. These branches read only
the data register. The scheduler can place an unrelated flag definition between
the producer and the branch. If the producer is a call, an edge copy
into a clobbered register must stay below the call.

Generic block layout forwards empty edge blocks once no more copies
can appear in them. After layout, duplicate short conditional tails
inside loops (doc/tail_duplication.md). A predecessor that still jumps
to the tail and runs at least a quarter as often may take a copy of
up to four instructions, including the conditional branch. Skip cold
functions, functions compiled for size and jumps from or to blocks the
profile calls cold. Plan branches at emission on the final layout.

Conditional branches take edge zero when true. At emission invert
the condition if that edge can fall through. When neither edge can,
branch to the likelier one and jump to the other, as x86 does, so that a
latch whose exit lies elsewhere branches back and jumps out: by the
block's probabilities, or where a pass left it none by the static estimate
(`prefers_second()` of mir/branch_probability.py). An unconditional edge
to the next block costs no instruction. Count all remaining instructions after
allocation, with no internal padding or pools. Measure displacements from
the branch itself in four-byte units. If a signed offset overflows
(14 bits for TBZ and TBNZ, 19 for the other conditional branches),
invert the condition over a B. Recompute positions until no branch grows.
Refuse a B outside signed 26-bit reach until there is a long jump sequence.

### Atomic operations

The instructions are those llc takes with LSE (`aarch64/isel/atomics.py`). An
unordered or monotonic load or store is a plain transfer with every
addressing mode. An acquire load is LDAPR where the processor has RCPC,
LDAR otherwise; a sequentially consistent load is LDAR. A release or
sequentially consistent store is STLR, or STLUR with a nine-bit offset
under RCPC-IMMO. An acquire fence is DMB ISHLD, every other fence DMB ISH,
and one within a single thread makes no code. Each takes and gives the
state, so that nothing merges or moves them; an atomic access needs its
natural alignment, as LLVM calls the library otherwise. An unordered or
monotonic access of a half, float or double is a plain one of its H, S
or D register; an ordered one is that of its bits through a W or X
register (`integer_atomic_float_rule()` of isel/atomic_expand.py, which
x86 shares), as llc's `shouldCastAtomicLoadInIR()` has it.

An `atomicrmw` of 8 to 64 bits is one LSE instruction: SWP, LDADD, LDSET,
LDEOR and the signed and unsigned LDSMAX, LDSMIN, LDUMAX and LDUMIN; `sub`
adds the negated value and `and` clears the complement, a constant negated
or complemented at compile time. The ordering picks the A, L or AL form.
The others, `nand`, the wrapping and conditional ones, become a loop of
CAS by the shared expansion (isel/atomic_expand.py). A `cmpxchg` is CAS;
it acquires if either ordering does and releases if the success does or
the failure is sequentially consistent, as llc merges them. Before the
leaf check its success becomes a comparison of the old value with the
expected one, so that selection takes apart only the old value, which
`extractvalue 0` reads. Even an old value nothing reads gets a register:
an acquiring form that writes the zero register need not acquire.

The old value of a byte or halfword LSE instruction, and what LDARB,
LDAPRB and their halfword forms load, arrive zero-extended in their W
register; scalar legalization declares this in their types
(aarch64/isel/atomics.py), so that a following `zext` costs nothing. The old
value of a CAS is zero-extended as well but not declared: the success
comparison of a CAS loop would then read the expected value after the CAS,
and the allocator answers that with a copy on the back edge. An
`atomicrmw` or `cmpxchg` without `align` has the size of its type as its
alignment, which the parser fills in as LLVM's does.

Without LSE, where llc makes loops of exclusive accesses or calls the
helpers of `-moutline-atomics`, and at 128 bits, atomic read-modify-writes
and compare-exchanges are refused. So are atomic loads and stores wider
than 64 bits, which llc makes pairs of exclusive accesses (LDXP, STXP) or,
with LSE2, LDP and STP; wide integer lowering must not split them into
words.

What llc does better: around the CAS loops it keeps the loaded value and
the exchanged one in one register, so the loop has no copy and one
branch, while ours copies on the back edge in a block of its own; it
compares a narrow old value with `cmp w, w, uxtb` where legalization masks
both sides; and it selects the loop's new value with CSINC and CCMP.

### Indirect branches

A `blockaddress` is ADRP and ADD of the label of its block
(mir/block_address.py), as llc gives it on Linux; Darwin, where llc loads
it from a literal pool, takes the same pair. An `indirectbr` is BR, whose
edges are the possible targets and which branch planning leaves alone.
The emitter defines the label at the top of the block that carries it and
those of blocks that went away at the end of the function.

### Jump tables

The shared planner (doc/switch_lowering.md) makes a jump table of ten
clusters or more, llc's minimum on every processor; its density and size
limits are the shared defaults, which are LLVM's. The dispatch block ends
in `JUMP_TABLE_DEST64` (or `DEST32` for a W index) and BR on its result
(aarch64/isel/jump_tables.py): ADRP and ADD of the table, LDRSW of the entry,
ADR of an anchor label right behind and ADD. Each entry is a word, the
distance of its target from that anchor, in the constant section after
the function: the form llc uses without compression, and on Darwin as on
Linux. Both results of the pseudo are early-clobber, as it writes them
while it still reads the index. Branch planning counts its five
instructions.

The pseudo names its table in a property (`jt(N)` in MIR text), the
table the BR's block owns; emission takes the label from the property,
and CSE joins two only for one table. It loads the entry, which only the
range check before it makes safe, so it reads and passes the state at the
end of its block, as a load does: placement cannot speculate it above the
check, out of a loop for one, where llc's machine LICM moves only the ADRP
and ADD of the table. The anchor ties a table to one emitted pseudo, so
tail duplication does not copy it and placement's clone hook declines
it; a second user would be a second anchor, which emission rejects. An
address that nothing reads after its BR went away is not emitted.

What llc does better: it compresses the entries to bytes or halfwords of
distances in steps of four from the first target block, when all targets
lie close enough behind it, which saves table space; and it makes a
switch whose cases only choose constants a value table (its
`switch.table`), which computed results would give here.

## Stack objects and spills

Select fixed entry allocas as `a.stack_address` of a symbolic frame object.
Reserve at least one byte and honor alignments up to the ABI stack
alignment of 16. Larger alignments use the dynamic stack below.
Refuse `inalloca` and `swifterror`. A load or store retains the access alignment
and volatility in its instruction fields. State edges order the accesses.

Before placement, remove an ordinary store to a local object at a constant
offset that writes a byte outside the object
(`remove_out_of_bounds_stores()`), as x86 combining does. Executing it is
undefined, and LLVM's SROA treats such stores as dead; vectorized loops
leave them on paths a program never takes. Left in, such a store
overwrites what frame layout puts next to the object, the frame record's
saved LR among them, and the unwind rows find the caller's LR lost at
the next call. Argument areas and pushed slots are left alone.

At frame lowering, add the slot offset to each immediate displacement
that uses the address as its base. Use SP for a fixed stack and X29 for
the fixed part of a dynamic stack. Prefer the scaled form when both
encodings fit. This preserves the alignment, volatility and state of the
access. The pairs pass then sees neighbouring slots with the same base.
Keep the address calculation for other uses, including a call argument,
an address stored as data or an access outside the immediate range.
When the address stays, keep it as the base of a possible pair if the
new displacement is not a multiple of the element size.

Before placement, a constant ADD of a slot address becomes an address of
its own, the slot's with a displacement (`fold_frame_offsets()` in
aarch64/placement.py), up to one unshifted ADD immediate. An ADD from SP
costs what the ADD from the shared address does, and the shared address
then need not live across its readers. Before a call taking both the
address and a field of it in argument registers, the live address held
the register the field wanted, and the field was computed elsewhere and
copied; llc computes `add x0, sp, #520` directly. The address stays for
its other readers. Frame lowering adds the slot offset as for any
address, with two instructions where the sum no longer fits one, as the
shared address would have needed. Folding only where every reader is
such an ADD reaches almost nothing: a slot address nearly always has a
call, a store or an access beside it.

In the December 30 L2 sample at da5517591, 17,199 of 21,588 slot
addresses were live across a call, but only 19 were spilled. The
allocator rebuilt 15,491 addresses at their uses, where frame lowering
can fold them, so we keep the slot address as a value through allocation.

Measure pressure in one bank of allocatable X registers. Each W view
counts against the same slot as its X register. Filter reserved registers
by the same unit mask as allocation. Use the bank for entry budgets and
pressure costs. Carry frequently read invariants at loop headers so a
pointer can stay in a preserved register across a call on one path.
Disable `rebuild_loop_invariants` (doc/regalloc_entries.md). Cloning a MOVaddr
on entry to an inner loop can repeat ADRP and ADD on every outer round.
Leave these addresses and constants to the allocator instead.
Enable `release_sparse_recipes` (doc/regalloc_costs.md). A switch with many
arms can have a different MOVZ in each one. Holding all those constants
through the loop can force the accumulator into memory on every round.
Recreate sparse constants in the arms that read them instead, as LLVM
does, when the bank cannot hold the peak demand.

Allocation spills the complete X register, including for a W value.
`a.stack_store` and `a.stack_load` refer to the same eight-byte object
as the value checker. Both depend on `g.frame_setup`. Scheduled order
keeps the reload after the reaching spill. Rematerialization can recreate
a constant, a page or a frame-relative address with no register inputs.

Keep a complete direct symbol or block address in one input-free
`a.MOVaddr` through placement, allocation and edge moves. CSE compares
the entire reference, including its addend. A low relocation folded
into a memory access still uses a separate ADRP, as does a GOT load.
After allocation `expand_aarch64_moves` writes ADRP and ADD into the
same register. Only the final result can have external users.

An integer that takes two to four instructions is one input-free
`a.MOVi32imm` or `a.MOVi64imm`, as LLVM's pseudos of those names, with
the value as its immediate. As a chain of MOVZ and MOVK, the scheduler
saw operations without inputs and put them ahead of the state chain of
earlier calls: a function calling with a large constant fourteen times
built all fourteen at the entry and spilled them. The pseudo stays at
its reader like a single move, and allocation recreates it instead of
spilling it, as llc does with its pseudos. It counts as a long
recreation, like an address, so a value read across calls may keep a
preserved register when one is free. `expand_aarch64_moves` writes
`constants.materialize`'s sequence after allocation, every instruction
into the final register and next to each other, so MOVZ and MOVK stay
adjacent for fusion, and branch distances count the real instructions.
A constant of one instruction stays that instruction, unless it reads
the zero register: the zero (`ORR` of XZR with itself) and a logical
immediate (`ORR` of XZR with the immediate) are the pseudo too, as the
allocator rebuilds only operations without register operands. They count
as long recreations only where they expand to more than one instruction.
Expansion writes the zero as `ORRWrs`/`ORRXrs` of the zero register, as
LLVM does; neither touches NZCV. A store, compare, CSEL or MADD that takes
the zero register itself keeps taking it: those fold the constant during
selection and never see the pseudo.

Enable the preference for keeping expensive values across calls
(doc/regalloc_costs.md). A complete address qualifies. Copying it from a
preserved register costs one move, while recreating it costs two
instructions. In straight-line code an eviction before the next local
read of a locally defined MOVaddr also costs those two instructions,
so a table base can justify using a callee-saved register. At loop
entry a MOVaddr kept across calls can take a preserved register still
holding the caller's value when the bank has room. This lets nested
dispatch loops agree on the table register. A page alone takes one
instruction and does not qualify.

## Frame lowering and unwind rows

After allocation recognize spills of incoming X19 to X28 and D8 to D15 by following
whole-register copies, block arguments and reloads. Replace these
transfers with prologue saves and restores on leaving the frame.
A write to S8 or Q8 owes the caller D8. The same applies on paths with
no return, where calls may still unwind. Group X and D saves separately.
A pair instruction reads or writes two independent registers of one bank.
Linux puts the FP/LR record below the other saves. Darwin puts it above
them and saves adjacent pairs in descending order for compact unwind.

Before deleting spills, ask `regalloc/frame_placement.py` for a cheaper
block dominating every call, symbolic stack access and write of a saved
register. Count the allocator's saves too. Only the dedicated LR store
and return reloads are exempt. They keep LR live across allocation, but
the real save only needs to dominate calls. Pin the frame to entry for
local stack addresses whose uses may outlive the region, and for Darwin
asynchronous unwind where compact unwind describes just one frame.

Outside the dominated region use the caller's state. Restore before a
framed RET or a jump to a shared continuation. Join the last call into
the teardown state even when it was speculatable. Reuse the allocator's
edge arguments for ordinary saves and repair SP, FP, LR and unused Darwin
pair members with block arguments at joins. Use the repaired names at
setup too, since a loop before the frame can carry those arguments.

Keep SP fixed and 16-byte aligned in the body. Put locals and ordinary
spills below the save area, above the outgoing area, with the placement
x86 uses (`regalloc/frame_layout.py`, doc/stack_coloring.md): the most
densely accessed slots nearest SP, so that they stay within the scaled
offset range, and smaller ones in the holes alignment leaves. Then make
neighbours of slots whose spills or reloads would pair
(`_pair_neighbours()`): two accesses of one block in the same direction
and width, to different whole slots, at most 20 instructions apart with
no call between (the pairs pass's search distance), count with the
block's static frequency. The heaviest slot pairs link first, each slot
to at most two others and without a cycle, and each line of linked slots
takes the place of its most densely accessed slot in the density order,
so hot lines stay near SP and the frame does not grow. A slot whose
address escapes stays where density puts it. Where one block holds all
of a line, the pairs pass pairs from the run's start and uses every
other link only; allowing one neighbour per slot avoids that but found
fewer pairs. Running block merging before pairing, so that a pair cannot
make two mergeable tails differ, changed little. Allocas
whose lifetime regions are disjoint share storage, and so do spill slots
whose contents are never live at the same time: frame lowering rebuilds
their contents SSA (`regalloc/stack_ssa.py`) from the spills and reloads
first. The slots of the save area take no part; callee_saves() has taken
them out before, and the save point is chosen from which blocks access
slots, not from where they lie. A frame of 512 bytes or more, or one
without locals, is allocated as llc does: the first save moves SP over
the save area (STP or STR pre-indexed) and the last restore moves it
back (post-indexed), with a separate adjustment for the rest. The
512-byte limit is llc's, and keeps all save pairs in range. A smaller
frame with locals and without outgoing stack arguments puts the save
area at its bottom, below the locals, as GCC does, so that the first
save allocates the whole frame and the last restore frees it: two
instructions fewer than llc's single SUB with the saves at positive
offsets and the matching ADD. The reach of the post-indexed restore
bounds it, 496 bytes for a pair and 240 for LR alone; a larger frame,
or one with outgoing arguments that must lie at SP, keeps llc's form.
The frame record then sits at SP, so FP equals SP in the body, and the
unwind rows follow from the write-back offsets as before. Darwin keeps
llc's form: compact unwind expects the frame record at the top of the
frame with the other pairs directly below it. Protected frames also keep saves above
the locals, with the guard in between. Expand large
adjustments in shifted and unshifted parts.
For a fixed stack reserve X16 if the frame could reach 4096 times the
narrowest direct stack access. Count both argument areas, padded
objects, all saves, an eight-byte spill per SSA definition and two
temporary slots per edge transfer. Spills and saves use eight bytes.
An argument slot whose offset is no multiple of its size, a Q part of a
Darwin unnamed block packed at eight, takes the unscaled form, which
reaches -256 to 255; an incoming one, beyond a frame of unknown size, or
an outgoing one above 255 reserves X16 too (`far_offset()`). A pair never
gets such an offset.
Taking the address of a local uses the result register as its own
scratch. Before forming a distant load or store base, check that no
allocated value uses X16, including when starting from allocated MIR.
Lower each symbolic operation before block layout and branch relaxation.
Then `aarch64/pairs.py` joins adjacent loads and stores into LDP and STP
(doc/aarch64_pairs.md).

The rows come from the shared solver (`asm_emit/unwind_rows.py`,
doc/unwind_rows.md) with the classifiers of `aarch64/unwind.py` and the
frame lists of `aarch64/instruction_lists.py`: ADDXri
and SUBXri move SP and FP, and so do the write-back forms, by their
offset (FP, when loaded, loses its distance from the CFA); STR, STUR and
STP relative to SP or the frame
pointer store into the frame. Whole X and D moves, stores and reloads
(pairs too) transfer a caller's value. Track X19 to X28, FP, LR and,
when used, D8 to D15. BL and BLR write LR, so at a call LR needs a slot.
Synchronous tables get rows at calls and the body row behind the first
prologue, also in a leaf: the Mach-O assembler derives the compact unwind
encoding from them, and uses DWARF where the frame is not encodable.
For a D save in a volatile D register, emit the full rows on Darwin so
even a leaf gets the DWARF register rule (B8 is DWARF register 72).
Darwin has a 128-byte red zone, so the saves of a frame stay named until
SP moves more than that past them; Linux has none. Directives are ordered
as llc writes them.

## Integer calls

For integer and pointer arguments and results, `fastcc` uses the same
locations as the C convention on both systems.

BL names a symbol and BLR takes a register. Both carry the call state,
a fixed LR definition and a clobber mask for X0 through X18 and NZCV.
Fixed register operands carry the arguments and a fixed result carries
the return value. The source and destination follow the same register
assignment, including for an indirect call. An explicit `sret` pointer
uses X8 without consuming any of X0 through X7. The callee does not
return that pointer. Extend narrow arguments at the call when `signext`
or `zeroext` requires it. Leave unused high bits unspecified otherwise.

The incoming LR is reserved. In a function containing calls, selection
saves it in a dedicated symbolic slot before the calls and restores it
at each return. This splits the live range across the clobbers. Once
the frame record takes over, remove both transfers, including the old
reload's state dependency. Refuse unsupported conventions.

## Sibling calls

A call before a return becomes B or BR after the epilogue where llc
makes a sibling call (aarch64/isel/tail_calls.py). The reasons every
target shares are in isel/tail_calls.py: `notail`, `"disable-tail-calls"`,
a variadic caller, a result not returned unchanged, an alloca other than
the stack protector's slot unless the call is marked `tail` and passes
none (doc/x86_isel.md, "Tail calls"), byval arguments and `sret`
pointers other than the function's own. On AArch64 a caller's `zeroext` or `signext` result
needs the same promise from its callee at every width, since llc's callers
trust it; a plain result, an i1 among them, goes on as the callee leaves
it, as llc's jump does where its BL would mask. AArch64 adds: C or `fastcc`
on both sides (Darwin's `cxx_fast_tlscc` keeps its call), every argument
in a register, a result in registers part for part. A dynamic or
realigned stack is restored from the frame pointer before the jump.

Matching runs once before selection, so that a function whose only call
jumps saves no LR and needs no frame: `b g` alone. The matched call is
skipped where calls are selected; TCRETURNdi or TCRETURNri takes its
place at the return, with the arguments lowered as for BL, LR read as
RET reads it, the callee's results as its outputs on the exit edge, and
the callee-saved registers on that edge as at RET. It has no IS_CALL and
no clobbers: nothing of the function runs after it. Frame lowering puts
the epilogue before it as before RET; an indirect target is in llc's
tcGPR64, X0 to X18, which no epilogue restores. Generic MIR copies a
shared return into predecessors that end in a `tail` call
(`duplicate_returns_for_tail_calls()`), so that `return c ? f(x) : g(x)`
jumps from both arms, also through joins that only pass the value on,
past lifetime ends and after a call whose result a `void` function does
not read (doc/x86_isel.md, "Tail calls"). It asks
`aarch64_tail_obstacle()`, the reasons above, first and copies nothing for
a call that would stay one.

A `musttail` call jumps or is refused with the reason, also outside tail
position. A call that the second return of a returns-twice call can reach
ends its block as an invoke and never jumps; others do, as llc's. The
stack protector checks its guard before the jump.

## Function symbols

Read linkage, visibility and alignment from the LLVM declaration even
after transfer has discarded the body. Local functions stay local and
weak definitions remain replaceable. Darwin permits the linker to hide
a `linkonce_odr` copy with `unnamed_addr` or `local_unnamed_addr`, as in
LLVM’s `canBeOmittedFromSymbolTable`. Mach-O has no COMDAT groups.

## Constant pool

Constants that no immediate form makes are private entries of the
function's constant pool (isel/pool_entries.py), aligned to their size:
four or eight bytes for a float or double, eight for a D vector and
sixteen for a Q one. Selection keeps the pool and reads an entry as any
private global, ADRP and the low twelve bits in the load. The entries
the final code still reads follow the function, in the sections x86 uses
for its pool.

Placement shares page addresses. After scheduling, `share_aarch64_literals`
shares unordered reads of the same entry with the same base inside a block.
A clobber of the FP bank ends that reuse, including an ordinary call or
inline assembly naming V registers. A TLS descriptor call preserves the bank.

## Darwin sections

An explicit Mach-O section can name a function or a global (see
doc/asm_emit.md). Clang puts C++ initializers in
`__TEXT,__StaticInit,regular,pure_instructions`. Each function selects
its own section, so ordinary code resumes in `__TEXT,__text` afterwards.
Constructor pointers go into `__DATA,__mod_init_func`. Clang emits calls
to register destructors on Darwin. Raw `llvm.global_dtors` is refused
until the backend can synthesize those registrations.

## Stack protection

Before strength reduction `aarch64_protect_stack` uses the same LLVM IR
transform as x86. A top-level non-character array of sufficient size
also qualifies for ordinary `ssp` on Darwin. Strong protection includes
small arrays and escaping addresses, and `sspreq` always adds a guard.
MIR retains the setup or the
marked frame slot and drops the consumed attributes. The shared transform inserts the comparison before
a return, a returning tail call or a potentially throwing noreturn call.
A mismatch calls `__stack_chk_fail`. The success path restores the frame
only after the check.

On Linux and Darwin, load `__stack_chk_guard` anew on each path.
Like llc, use ADRP and a low-page load for static ELF, and an extra GOT
load for PIC and Mach-O. Both state-ordered reads include the address
in one pseudo. Thus an overflow cannot replace a spilled address to
redirect the check. Each load uses its own result register throughout.
The x86 glibc sequence reloads directly from `%fs:40`. Neither backend
scrubs the comparison registers afterwards, as in llc.

The guard store pins the frame to entry. Exclude its slot and protected
arrays from coloring. Assign offsets from low to high to ordinary
locals (including address-taken scalars), small arrays, large arrays,
the guard, then the saves. The local copy uses the usual symbolic stack
access from SP or, with dynamic allocation, FP. Out-of-range offsets
use reserved X16.

## Register clearing

`"zero-call-used-regs"` (clang's `-fzero-call-used-regs`) zeroes, in
front of every return and sibling call, the registers LLVM's
`PEI::insertZeroCallUsedRegs()` picks: of X0 to X18 and the vector
registers a callee may change, those the kind asks for, less what the
exit passes on (aarch64/zero_call_used_regs.py). The pass runs after
pairing, which may take a scratch register for a store pair anew, and
before block merging; layout and tail duplication behind it move or copy
whole blocks and tails, so nothing writes a register behind the zeroing.
Its pieces:

- Used registers are those the function's instructions name after
  allocation, as LLVM counts only explicit operands: a call's arguments,
  results and clobbers do not count, nor the register of a compare's
  unread result, which is written as the zero register. So a used kind
  zeroes what this allocation chose, which is not llc's set.
- Argument registers are X0 to X8, X15 and Q0 to Q7, as llc's
  `isArgumentRegister()`: X8 of an indirect result and X15 of `nest`
  count on Linux and Darwin. With a used kind only the arguments the
  function reads.
- X18 stays where the platform reserves it.
- A sibling call keeps its arguments and its target; a value it returns
  is the callee's.
- `mov xN, #0` and `movi vN.2d, #0` are llc's instructions without SVE.
  With SVE llc writes `mov zN.d, #0`, which a NEON write equals, and
  under `all` and `all-arg` it clears the predicate registers too;
  those two kinds are refused on CPUs with SVE, and every kind that
  clears vectors is refused without NEON.

A return repeats the whole zeroing, so block merging shares return tails
in such a function however often their blocks run, outside loops, from
three instructions as other common tails (`returns_at_any_frequency` of
`CommonTails`): one more jump costs less than another copy of the
sequence. llc's tail merging shares them too.

## ELF section layout

An explicit function section takes precedence over the text prefix and
symbol suffix. Quote the whole name, including any commas or quotes.
The shared ELF writer supplies executable flags and COMDAT membership
and distinguishes an ungrouped use of a name already used by a group.

With `-function-sections`, use the shared text prefix from attributes
and profile data. Jump tables and LSDAs use the function suffix without
that prefix. All three sections belong to the same group for COMDAT
functions. With `-data-sections`, the shared global writer chooses the
section of each definition. These options require ELF. Mach-O uses
`.subsections_via_symbols`.

## Exception handling

An invoke with a landing pad has a normal continuation and an exceptional
edge. Split a multipart result in the continuation, creating a private
one if necessary. Only the normal path can read the result. The unwinder
supplies the exception pointer in X0 and selector in W1. Split the pad
argument before aggregate lowering so each part gets its own register
constraint. The arbitrary edge operands are placeholders. The shared
rules lower `resume` to `_Unwind_Resume` and assign type IDs in the order
used by the exception table.

The shared LSDA writer describes the calls that can unwind, including
gaps where an exception must propagate. Mark the call instruction itself,
before any normal-edge copies or branch. On ELF the personality reference
is indirect through a DW.ref cell (encoding 0x9c), the LSDA pointer is
direct (0x1c), and both use signed eight-byte PC-relative displacements.
Group the code and its table together for COMDAT functions.

On Darwin, name the personality directly with encoding 0x9b. The Mach-O
assembler supplies the indirection and records the LSDA (encoding 0x10)
in compact unwind for representable frames. Place the table in
`__TEXT,__gcc_except_tab`. A type entry is a 32-bit displacement from
a local label on the field to the type's GOT entry. The assembler emits
an `ARM64_RELOC_POINTER_TO_GOT` relocation for it.

## Calls that return twice

The shared [abnormal edges](returns_twice.md) model handles `setjmp`.
A call with a dispatch successor becomes `BL_INVOKE` or `BLR_INVOKE`.
Both define LR like ordinary calls. Only the normal edge needs a branch
or fallthrough in assembly. The dispatch emits no code and requires no
exception table.

The second return supplies the scalar result in W0 or X0, fixed on the
arrival block argument. The dispatch edge carries a placeholder for it.
A `returns_twice` call may also return void. Multipart results are refused
for that call. Other calls with an abnormal edge can return several parts
or use a result slot through X8. Only their normal continuation rebuilds
or loads the result.

Keep the frame at entry so both returns find the same stack and saved
registers, including saves at the bottom of the frame. The allocator
disables loop carrying here and recovers live values from their slots
on arrival, even those in preserved registers. Skip pointer update
placement across blocks. Pairing and writeback stay within one block
and cannot cross the terminating call.

## Values in several registers

LLVM passes each leaf of a struct or array on its own and an i128 as two
i64 halves, low first, and AAPCS64 places some of them together
(`aarch64/isel/boundary.py`). `split_aarch64_boundaries()` gives the entry,
the exit and each call one value for each register or stack slot before
`split_aggregates()` runs: an `insertvalue` chain or a join of limbs
rebuilds the whole value where it arrives, and `extractvalue`,
truncations and shifts take it apart where it leaves. A call keeps its
LLVM function type, and its locations follow from that type, so that
attributes stay with the argument they belong to.

- An i128 is a pair. On Linux it starts at an even register, on Darwin at
  the next one. If both halves do not fit, it goes to the stack, aligned
  to 16 bytes.
- Any other integer wider than 64 bits takes a word for each 64 bits
  begun, low first, the bits of the last above its width anything, as
  llc's CCIfSplit rules place them: the first word in X0 to X6, on Linux
  an even one, the others in the registers after it and then on the
  stack, eight bytes each (an i256 after five i64 arguments in X6, X7 and
  two stack words). Without a register for the first word the value goes
  to the stack whole, aligned to 16 bytes, and closes X7. For two words
  this is the rule of i128.
- An array of one integer type of more than 32 bits or of pointers is a
  block in consecutive registers, an array of i128 one of their halves
  without the even start. A block that does not fit goes to the stack
  whole.
- Every other leaf is placed on its own, the members of a struct and
  those of an array of narrower integers too: such a value can end in X7
  and continue on the stack.
- A pair or a block on the stack leaves no register to later arguments;
  a single leaf there does.
- Results use X0 through X7 in leaf order with neither rule.
- A result that needs more registers returns in memory, as LLVM demotes
  it (CanLowerReturn): the caller passes the address of a frame slot in
  X8, in front of the arguments, the callee stores the result there and
  returns nothing, and the caller loads it back behind the call. It is an
  implicit `sret`, and `split_aarch64_boundaries()` makes it one store and
  one load of the whole value, which `split_aggregates()` takes apart.
  The slot is aligned to at most the stack's 16 bytes, so that a type
  aligned further, such as `<32 x i64>`, does not make it an over-aligned
  alloca after those are lowered; AArch64 loads and stores of the result
  need no more.
- Aggregates and i128 among the unnamed arguments of a variadic call are
  split as named ones; the call keeps their types in `variadic_types`
  (doc/aarch64_float.md).

## Integer stack arguments

Linux continues the ordinary argument sequence for unnamed arguments
and reserves eight bytes per stack argument. Darwin packs named stack
arguments at natural alignment. Its unnamed arguments always start on
the stack, each in an eight-byte slot. A Darwin `va_list` points just
beyond the named stack arguments rounded up to eight.

A pair or block (an i128, an array, a homogeneous aggregate) that goes to
the stack is aligned once. Its `alignstack` attribute, which Clang gives
complex numbers, replaces the alignment of its type there, at most 16 and
on Linux at least 8, as llc's CC_AArch64_Custom_Block: a `[2 x float]
alignstack(8)` starts on eight bytes on Darwin too. A single value and an
argument in registers ignore it, as in llc.

On Linux a variadic definition containing `llvm.va_start` saves the
remaining general registers through X7 and, with `fp-armv8`, Q0 to Q7.
The first unnamed register follows the last named register, including
alignment gaps. X8 for a result pointer is outside this bank. A named
integer argument on the stack exhausts the general bank, a named float
on the stack the V bank. The V offset of `va_list` starts after the
named floats (doc/aarch64_float.md). Both areas are escaping locals and
move with the local area in either frame layout.

The unnamed general and Q registers are arguments of the entry block,
saved by ordinary stores (pairs after pairing), so that the allocator
keeps each one until its store: code before the save may well define V
registers, as a named vector in Q0 to Q3 is taken apart. Only the unnamed
Q registers are saved, at the top of their area. Even with `noimplicitfloat`
or without NEON a foreign caller can supply doubles for a function such
as `vfprintf`. Only disabling FP removes that area. Both saves feed the
entry state and the dependency of the first call, even a speculatable
one. An early exit pays for the saves too.

Each start writes the incoming stack pointer past the named arguments,
the ends of both areas, and their negative byte sizes as two i32 offsets.
An empty area has offset zero and its end pointer stays untouched.
`va_copy` reads the entire cursor before writing it (four words on Linux,
one on Darwin). The copies share the saved arguments. `va_end` passes
state through. `va_arg` reads the current pointer, advances the cursor
by eight bytes, then loads the old slot as W or X. Smaller integers use
a word, as in LLVM's `LowerVAARG`; a float or double reads the slot as D
(doc/aarch64_float.md). On Linux the pointer is `__stack`, the first
field of the va_list: like llc, the instruction never reads the register
areas, and Clang expands `va_arg` in IR for them. Forwarding unnamed registers by
`musttail` is still unsupported (see "Sibling calls").

On both systems LLVM transfers i1 and i8 as bytes and i16 as a halfword.
Other integers up to 32 bits use a word and wider ones a doubleword.
This width also determines the size and alignment of Darwin named slots.
Extend a `signext` or `zeroext` argument through the last bit stored.
A plain i1 argument or result must have a byte value of zero or one,
including in a register. Honor explicit sign extension instead where
requested. A Darwin unnamed i1 fills its eight-byte slot. Skip masking
where the carrier is already clean, including CSET, an i1 byte load and
a truncation from a word known to contain only bit zero. On entry and
after a call use only the declared bits, even when the load reads a
wider slot. A forwarded call result still goes through normal return
lowering until sibling calls are selected.

Represent incoming arguments relative to the entry SP. Frame lowering
in a fixed frame adds the frame size to reach them from the body's SP
and reserves the largest outgoing area once at offset zero. Stores feed the call state. Thread
that state between calls in definition order even where attributes leave
the calls independent, as they can use the same outgoing bytes. Restore
LR after the last call even if the call has no memory effects.

## Frame and return addresses

A read of the frame pointer (`a.read_fp`) requires a frame record from
entry, even on paths where shrink wrapping would otherwise omit it. Each
level of `llvm.frameaddress` follows the link at offset zero. For
`llvm.returnaddress` above level zero, load the saved PC at offset eight
of the requested frame. As with LLVM, this walk requires frame records
in the callers. Limit the constant depth to 4096.

At level zero the return address is the incoming LR, even after another
call. In a calling function capture it with `a.read_lr` in the entry
state chain before calls can overwrite it. This value survives separately
from the save and restore of LR folded into the prologue and epilogue.
Strip the pointer authentication code with XPACI at every level. Refuse
`llvm.returnaddress` without the pauth feature.

## Dynamic stack

Before scalar legalization, `lower_aarch64_allocas` uses
`isel/dynamic_stack.py` to convert unsigned counts to bytes rounded up
to 16. This applies to variable counts, allocations outside the entry
block and alignments above 16. Refuse constant sizes of 2 GiB or more.
Select each allocation by subtracting its size from SP and rounding
down to the requested alignment. This keeps the fixed area in place.
An over-aligned fixed object after a stack save could be freed too
early by a restore, so refuse it. Stack protector and probe requests
still follow the attribute checks.

`a.read_sp` and `a.write_sp` are moves with state dependencies. Use them
also for `llvm.stacksave` and `llvm.stackrestore`. The pointer returned
by an allocation reads the updated SP, so even an unordered access
cannot run before SP moves. Thread the SP values through joins in the
same definition order as the call and memory state walk.

Mark a function that moves SP with `dynamic_stack`. Save FP and LR at
entry, above the fixed locals. Keep the CFA relative to X29 throughout
the body. Address fixed locals, incoming arguments and spills from X29
with signed unscaled offsets below it and X16 reserved for far slots.
Reset SP from X29 before the ordinary epilogue.

Open a 16-byte aligned argument area below the current SP for each
call that needs one. An invoke saves SP first. Restore it on a private
normal edge and at the start of the landing pad, where the unwinder
delivers the call-time SP. On a dispatch edge `longjmp` restores SP
itself. Refuse a returns-twice call with stack arguments in this mode
because its normal edge must reach the arrival block directly.

## Blocks without a successor

Keep both edges of `g.loop_infinite` through allocation and layout
(see [infinite loops](infinite_loops.md)). Plan an unconditional jump
or fallthrough to the first successor. The shared block filter drops
the trap behind the second edge.

Select `unreachable` as a terminator consuming the final state and
having no edges. As in LLVM, emit no instruction on Linux. On Darwin
emit `brk #1` unless the state comes from a call marked `noreturn`.
The trap counts as one instruction for branch relaxation.

`llvm.trap` is `brk #0x1` and `llvm.ubsantrap(n)` `brk #(0x5500 | n)`,
each a BRK in the state chain, and the `unreachable` behind them adds
nothing, on Darwin too. `llvm.debugtrap` is `brk #0xf000` and falls
through; its state keeps stores on their side of it. A trap with
`trap-func-name`, which llc turns into a call of that function, is
refused.

On such a path there is no return edge to keep incoming register values
live. An unwinder can still need them. When unwind tables are enabled,
include the callee-saved registers written on these paths in the frame
even if the allocator never spilled their incoming values.

## Block merging

After frame lowering and before block layout, blocks that emit the same
instructions merge, and rarely run blocks that only end alike share those
ends, with x86's limits: three instructions, the branch included, for
blocks run at most 0.05 times per call (doc/block_merging.md,
aarch64/merging.py). Outside loops, tails from two instructions that end
in B are shared at any frequency, and those that end in RET by blocks a
profile calls rare (`SHORT_TAILS`). Blocks merge only when the unwinder sees the same
frame at their tops (`unwind_entry_states()` of aarch64/unwind.py), and a
shared end starts only where the frame is the same in front of it
(`unwind_state_after()`). Copying return blocks into their predecessors in
front of it, as x86 does, adds more instructions than merging then saves.

After layout and branch relaxation, emit the target's RET in place of
an unconditional B to a block that emits only that RET. This includes
the final B after a conditional branch. No epilogue intervenes, so the
return register and frame state are already correct. Both instructions
occupy four bytes. The target stays in place for other paths. Earlier
tail duplication could also copy a RET onto a fallthrough and grow the
function.

Lead: cases of a switch that end with the same effect, such as a store to
one global, schedule it at different places among their other
instructions, so their ends differ and nothing is shared. llc puts the
store last in each case and shares it with the address load and the
return.

## Thread-local addresses

LLVM transfer gives direct references and `llvm.threadlocal.address`
the same `g.thread_local` in the entry block. Generic CSE shares equal
references. Before the resolver joins the call chain, selection uses
`sink_definitions` (doc/placement.md) on the generic addresses that need
a call. This keeps a common lookup outside a hot loop and off an early
return. A lookup used only in a rare arm of a loop can stay there if
the arm runs less often than the preheader. The local state walk then
orders resolvers by MIR definition order. Refuse an `extern_weak` reference
since an absent symbol need not have a TLS block. The module writer
handles private symbols, aliases, aligned data and zero initialization.
Emulated TLS is unsupported.

- On ELF, choose the stronger of the declared model and the model from
  linkage and relocation options (`isel/thread_local.py`). AArch64 uses
  the driver's default PIC model for libraries unless the module has a
  PIE level or the driver requests static relocation. With no module
  flags x86 assumes an executable.
- Local exec adds the high and low parts of a thread-relative offset
  to TPIDR_EL0. Initial exec reads an invariant offset from the GOT
  and adds it to the thread pointer. Both are pure. The allocator can
  rebuild the thread pointer and the GOT lookup independently.
- Both dynamic models use TLSDESC. Keep ADRP, LDR, ADD, the call
  relocation and BLR together for the linker to relax. The sequence
  overwrites X1 to hold the resolver and returns the offset in X0.
  Add the thread pointer as for initial exec.
- On Mach-O all models load the TLV descriptor into X0 and call its
  first word through X16. The resolver returns the address in X0 and
  can overwrite X16 and X17. Both resolver forms define LR and clobber
  NZCV. They follow the register saves at entry, including the incoming
  variadic arguments. The call chain orders them before LR restoration.
  Branch relaxation counts the instructions of each sequence.

Darwin C++ uses `cxx_fast_tlscc` for a thread-local wrapper with
no arguments and a pointer or void result. Use C clobbers conservatively
at callers. In the wrapper leave X1–X8 and X10–X14 unallocated alongside
the ordinary C saves. The low 64 bits of every vector register must also
survive. Integer code and the TLV stub satisfy that promise. Refuse other
calls, including invokes and helpers introduced by lowering, until we can
save these registers around a dynamic initializer.

## Inline assembly

`aarch64/isel/inline_asm.py` uses the shared LLVM syntax in
`isel/inline_asm.py`. Each direct output becomes a register result.
For a struct, selection maps the individual extracts to those results.
An indirect output consumes a pointer like an input. Ties and early
clobbers have their ordinary MIR meaning. Even an empty template keeps
its state, register operands and clobber mask. An assembly operation has
`MI_CLOBBERS` without `IS_CALL`. It has no implicit call ABI.

- A clobber of B, H, S, D, Q or V kills all three units. Include the
  incoming D8 to D15 even when only an asm uses this bank. Refuse FP
  clobbers without FP support and in a Darwin fast TLS wrapper.
- `r` takes a general register for an integer or pointer up to 64 bits.
  Fixed X and W names denote the same allocation. Clang's `{sp}` input
  with an undefined value reads SP where the template runs. Order the
  operation with stack changes. Never assign an input to SP.
- `Q` and `m` take memory through a base register. An indirect argument
  already has an address. Keep that register out of early writes and
  clobbers. A tie to indirect memory uses the same initialized memory.
- Prefer an immediate when it fits. `i` allows a number or a symbol,
  `n` a number and `S` a symbol or block address with an addend.
  `I` and `J` test the add immediate and its negation. `K` and `L` test
  the logical immediate at 32 and 64 bits, `M` and `N` a single MOV
  at those widths. `Z` takes zero. For `rZ` with a W or X modifier
  print WZR or XZR directly.
- `cc` destroys NZCV. Flag outputs such as `={@cceq}` instead
  share one NZCV result for their CSETs. Clobbering LR requires the same save and
  restore as a call, including on a shrink-wrapped path. Reserve X29
  and explicit LR operands, X18 on Darwin or with `+reserve-x18`, and
  fixed X16 when frame lowering needs scratch space. The scratch dies
  at each access, so the template may still clobber it. Reject writes to SP,
  register pairs and templates that can unwind.
- `w` takes a V register by the value's size, as llc's: H for a half,
  S for a float or i32, D for a double, an i64 or a D vector, Q for a Q
  vector. An i32 or i64 moves over with FMOV and its result back. `x`
  takes a Q vector in V0 to V15, which needs a class of its own,
  FPR128_lo. The value may live in any V register, so selection reads it
  through a copy into that class, and move expansion drops the copy that
  allocation left in its source's register. `{vN}` names the view of V
  register N the type asks for; llc takes no other spelling, nor `y`
  (SVE only), nor i8, i16 or i128 values. A function with such an
  operand needs the FP bank and saves D8 to D15 as with a clobber. In
  MIR an input in a V register is a `v` binding, so that the verifier
  knows its bank.

An unmodified general register prints as X. Modifiers `w` and `x`
choose a view, `a` brackets the address, `c` prints a constant and
`n` negates it. A V register prints as vN, so that `$0.4s` names an
arrangement, and `b`, `h`, `s`, `d` and `q` print that view; `w`, `x`
and `a` on it are refused (llc prints the Q register for `w` and `x`). ELF comments start with `//` and a semicolon separates
statements. On Darwin a semicolon begins a comment and `%%` separates
statements. Reject the Intel dialect. For branch ranges count statements,
including both kinds of separator. Directives can emit additional data
and an out-of-range displacement then requires an assembler diagnostic.

For asm goto, `INLINEASM_BR` ends the block. Edge zero is the normal
continuation. Each `!i` binds the next edge by number, so the `l` modifier
prints its final label even after edge splitting. Pass register outputs
through successor arguments. Reject flag outputs here because CSET
cannot follow a terminator. Keep the frame at entry so a shrink-wrapped
epilogue cannot precede an asm that still needs the frame.

## Code generation options

For ordinary globals `--relocation-model=static` still generates
position-independent addresses, which also work in a static executable.
The ELF writer honors `-addrsig`, including the default request from
Clang. A forced object format must agree with the triple. Refuse
`-trap-unreachable`, `-stack-size-section`, `-stack-usage-file`,
`-use-ctors` and `-align-loops` until their effects are implemented.

## Latencies

`instruction_latency()` of aarch64/latency.py gives a pass that compares
dependence chains the cycles from an operation's inputs to its results,
from LLVM's Neoverse V2 model (AArch64SchedNeoverseV2.td), as
x86/latency.py does for x86. An opcode is matched against the model's
opcode families on its first query and cached, so a compile pays only for
the opcodes it uses. Every generated instruction belongs to a family, the
ones without a result a chain waits for included; a unit test fails for a
new opcode that does not, so it cannot take a default unnoticed:

- Integer: 1 for ALU operations, moves, conditional selects and compares;
  2 for MADD, MSUB, the long multiply-adds, CRC32, BFM and an extended
  register; 3 for SMULH, UMULH and EXTR; SDIV and UDIV 12 on W, 20 on X.
- Loads: 4 into general registers, 5 for LDPSW, 6 into H, S, D and Q,
  8 for LD1 of one lane and LD1R.
  Atomic read-modify-writes are not in the model and count as loads.
- Scalar floating point: 2 for FADD, FSUB, FABS, FNEG, minimum and
  maximum, FCSEL, FCMP, FCCMP and FMOV; 3 for FMUL, FNMUL, FCVT, FRINT,
  the conversions to and from integers and FMOV from W or X (2 to them);
  4 for FMADD and its relatives; FDIV 7, 10 and 15 and FSQRT 7, 9 and 16
  for H, S and D.
- NEON: 2 by default, the scalar FCMEQ, FCMGE and FCMGT of D included; 3 for
  FMUL, FCVTL and FCVTN of two lanes and the conversions between
  integer and float lanes, 4 for those of four lanes and for MUL, FMLA
  and FMLS; FDIV and
  FSQRT 10, of two doubles 15 and 16; FRINT 3 of two lanes, 4 of four;
  across-lane integer reductions 3 of four lanes, 5 of eight, 6 of
  sixteen, FMAXV, FMINV and their NM forms 4; DUP from a general register 3, INS
  from one 5.
- Pseudos by their expansion: a MOVi32imm or MOVi64imm one cycle per
  instruction, MOVaddr and a local-exec TLS address 2, an initial-exec
  TLS address or a guard load an ADRP plus their loads, stack loads as
  loads.

Three operand rules of the model are kept: a shifted register operand
costs nothing without shift, and for arithmetic also with LSL by at most
4, otherwise 2; EXTR of one register twice is a rotate of 1; a zero MOVZ,
MOVI or MOVID is an idiom of 0. Stores, branches and prefetches have no
result a chain waits for and take 1.

Not modelled: the read advances of the model, by which an FMA's
accumulator, an MADD's addend and a CRC32 operand may arrive later than
its other inputs; the extra cycle of H and Q loads with a register
index; move elimination of register copies.

## Loop bodies after allocation

The last stage before emission, `aarch64_order_loop_bodies()` of
aarch64/loop_order.py, orders each innermost one-block loop by the
earliest start of its operations (`order_loop_bodies()`,
doc/scheduling.md, "Loop bodies after allocation") with the latencies
above: the loads and the operations that wait for nothing, such as the
counter update, move to the front, and chains that wait for loads follow.
It runs on every function: with the registers fixed it changes neither
instructions nor stack accesses. A compare stays in front of the B.cc it
feeds, which Neoverse fuses. Memory is ordered by state as everywhere,
and in addition an operation with state that is not a plain load (an
atomic, an acquiring load, a barrier, a store) orders all memory around
it.

## Compares whose flags survive

A switch tree tests its pivot for less than in one block, and the block
that branch leads to first tests the same pivot for equality: selection
compares there again, as each block compares for its own readers. Right
before emission, `reuse_surviving_aarch64_compares()` of
aarch64/flags.py drops a register compare (SUBS, ADDS, ANDS with an
unused result) when an equal one, with the same opcode, inputs and
immediate, is found walking back through its block and then through each
single predecessor, with no flag write or clobber on the way (calls and
inline assembly clobber NZCV). A join, a landing pad or the entry ends the
walk, and so do 64 operations. LLVM gets the same from MachineCSE across a
single predecessor; x86 from `reuse_surviving_comparisons()` after
allocation (doc/x86_flags.md). It runs last so that no later pass puts a
flag write or a second predecessor between the two: block merging, layout
and tail duplication are done, and emission changes no flags.

The same pass drops a CCMP of a constant. Tail duplication copies a
chain's block into a predecessor that passes its boolean as a constant,
`movz w1, #1; cmp x2, #63; ccmp w1, #0, #4, lo; b.ne`. Where its
condition holds the constant's compare gives known flags, otherwise the
immediate ones; each reader then tests the CCMP's condition, or the
opposite, on the flags before it, or the fold does not happen. The MOVZ
goes when nothing else reads it, also through arguments of blocks with
one predecessor that scheduling put it in front of.

## Fixed vectors

`aarch64/isel/vector_legalize.py` supplies the type and operation choices
to the shared legalizer described in [vector legalization](vector_legalization.md).
An integer piece uses one Q or D register. Take whole Q pieces first and
use D for a remaining eight bytes or less. Widening a tail adds lanes
only in registers. Memory still covers exactly the original range.
Split or pad after mask lowering, so comparisons already have their
register readers. Leave unsupported masks intact for the type check.
A DUP of the low D lane can fill the unused half of Q. Reading either
half back into D takes a lane move with two cycles of latency in LLVM's
Neoverse V2 model. A short constant used only by stores can instead stay
packed in a general register.

Argument promotion is a separate ABI decision. In particular, LLVM
passes a four-byte vector of four i8 lanes in D as four halfwords.

Native integer vectors of 64 and 128 bits use D and Q for block arguments,
loads and stores. A bitcast between these lane layouts and a freeze need
no instruction. Choose zero for undefined lanes before materializing a
constant. Vector arguments and results at the ABI boundary are separate
work. Keep the same NEON feature check as for memory expansion.

A pair of address-space-zero pointers fits in Q. For vector GEPs the
shared legalizer computes each address, including the sign extension
of each index and its stride. Other even pointer counts split into such
pairs, as llc takes them as doublewords. Odd counts use scalar lanes,
since their doublewords split into pairs and a D register that no
address piece matches, and so do shuffles that repeat a pair into four
pointers.
Addresses compare as doublewords (CMEQ, CMHI), any number of them in
pairs. A select of address
vectors by a mask becomes one of doublewords between two conversions,
because the shared mask lowering blends integer and floating lanes only.

A vector constant whose lanes hold addresses is built from scalar
registers, as llc builds it, before address lowering sees the scalar
constants: the lanes that hold addresses are inserted into the vector of
the numbers, and a splat is one address duplicated by DUP
(`expand_address_lanes()`, with `build_lanes()` of
isel/vector_constants.py, after the shared expansion of masks and of
expressions on whole vectors). A vector of addresses that are all
numbers becomes the conversion of the vector of those numbers, as
splitting would otherwise leave scalar address constants. The stage runs
after aggregate constants are taken apart, which can expose a member
such as `<1 x ptr>`.

Scalable vectors are refused, as there is no SVE selection; the refusal
names the first scalable value rather than a fixed vector that its
presence would leave unsplit. A mask constant that no operation reads
any more after mask lowering is removed rather than refused.

Masks made of scalar booleans (an insert into a mask, then a splat) go
through the shared mask lowering as compares of lanes do, the boolean
sign-extended to the lane. A mask read as bits or reduced with fewer
lanes than a power of two is padded with false lanes, true lanes for a
test that all are set, before the reduction (`read_bits()`).
`llvm.experimental.cttz.elts` is the shared expansion to `llvm.cttz` of
those bits. An xor reduction is the add reduction of the lanes, whose
low bit is the parity as each true lane is -1 (ADDV, as llc). Lanes read
one by one, as a masked access's expansion reads them, keep their width
and are split with the vector; only reductions narrow a wide mask to Q.

A mask constant that something reads starts the mask lowering as a
compare does: a select by it is a select of lanes. An extension of it,
such as the boundary's of a returned mask, and an and, or or xor
reduction of it, such as of a compare that mask lowering folds, become
constants, so that no mask constant is left to keep vectors unsplit.

A lane read or written at a variable index goes through a stack slot,
the index clamped to the lanes, as llc leaves it (the shared legalizer's
STACK action). Masked loads and stores take the shared expansion lane by
lane: NEON has no masked access.

NEON has no product across lanes: `llvm.vector.reduce.mul` halves the
vector, multiplying the high half into the low one, down to two lanes and
then a scalar product. `llvm.vector.partial.reduce.add` adds the pieces
of the accumulator's width and then the accumulator. Both are shared
rules (`R_INTEGER_REDUCTIONS`). `llvm.bitreverse` of lanes is RBIT on the
bytes, followed for wider lanes by REV16, REV32 or REV64.

For constants, try an immediate MOVI or MVNI (including LSL, MSL and byte
masks), or FMOV for matching bit patterns. LLVM's Neoverse V2 model gives
each immediate move two cycles of latency and a Q load six. Load other
constants from the function's pool at their natural alignment, eight or
sixteen bytes. Pool loads keep their state edge through selection.
For D constants and 32- or 64-bit splats this can mean a pool load where
llc uses DUP or FMOV from a GPR. Compare the two on hardware before
changing that choice.

A constant lane index selects UMOV or INS. Each reads the full register
named by the arrangement in assembly. The `_D` form in MIR restricts
the index to the low half and takes a D value. INS preserves the high
half, which has no independent owner. This lets a D value keep its
register over a call. Use DUP for a lane splat, directly from the scalar
when the shuffle reads a lane just inserted. The LLVM Neoverse V2
scheduling model gives DUP from a lane two cycles, DUP from a general
register three and INS from a general register five. UMOV clears the
register above the lane, so a zero extension of the lane costs nothing; a
sign extension to W or X is SMOV instead of UMOV (`sign_extended_lane()`,
as llc), also through further sign extensions when each value has one
reader.

A plain load whose one reader inserts it into a lane of the same block
becomes LD1 of that lane (`_lane_load()` of aarch64/isel/memory.py, as
llc): one instruction instead of a load and INS. Where a shuffle repeats
the inserted lane everywhere and is the insertion's one reader, or the
insertion goes into a lane other than 0 of an undefined vector, it
becomes LD1R. An integer H, S or D lane into lane 0 of an undefined
vector is LDR of that width into the vector register, with any
addressing form (`_low_lane_load()`), where it was a load into a general
register and DUP; a byte there takes LD1R, as no B load is generated. The instruction takes the load's state, so it reads memory
where the load did; the vector it writes into is a new data input, which
must not depend on what follows the load (`load_fold_would_cycle()`).
Volatile and atomic loads stay. LD1 and LD1R take a base register alone:
where the load would fold its only use of a displacement, an index, the
low part of a page address or a stack address, an ADD would come first
and save nothing, and the load stays. A lane splat that a product reads
stays a load into the scalar's register, which FMUL and FMLA take by
lane, as llc; every other splat shuffle of the inserted lane reads the
scalar behind the insertion, so the load stays there too.

A pair of address-space-zero pointers uses the same Q layout as two
64-bit integers. Each conversion between those two representations
forwards the register. Different integer widths need a separate lane
conversion. Keep symbolic addresses out of numeric literal pools.

A bitcast between an i128 and a Q vector goes through `<2 x i64>`, the
shared `lower_wide_integer_bitcasts()`: two lane moves each way, as llc.
At a plain load with one reader, or a plain store, the other type is
accessed directly (`_fold_wide_casts()`, as LLVM's DAG combiner folds
`(bitcast (load))` and `(store (bitcast))`): LDR or STR Q for the vector,
LDP for the integer. An i64 and a D vector fold the same way, LDR or STR
of D or X.

NEON integer ADD, SUB, AND, ORR and EOR work at both register sizes.
MUL takes 8-, 16- or 32-bit lanes; a product added in or subtracted with
no other reader is MLA or MLS, as llc folds it. A product of 16- or
32-bit lanes in a Q register whose factors both extend half-width lanes
the same way, or one of them a constant whose lanes fit, is SMULL or UMULL
of the halves (`multiply_narrow_lanes()`, after splitting), the low
halves of a Q register read as D, the high ones with SMULL2; a constant
pairs with either half, as a Q constant of its lanes repeated for the
high one. Such a long product added in or subtracted, of any lane width
including doublewords, is SMLAL or UMLAL, SMLSL or UMLSL
(`accumulated_product()`), as llc, whatever else reads the accumulator:
where it lives on, a copy for the tied operand makes up for the ADD, and
where its other reader can go first it needs none. Only a product with
another reader stays SMULL and ADD. Encode a constant splat
shift count
directly where the arrangement permits. USHL and SSHL read the signed
low byte of each count. A defined right shift therefore needs just NEG
on the count vector before the shift, since even the widest lane's
count is at most 63. LLVM's V2 model gives a 32-bit lane multiply four
cycles and the adds, logical instructions and shifts two.

A vector funnel with a nonzero uniform immediate takes SHL on the
high input followed by SRI into that result (two cycles each on V2).
For independent counts, reduce each modulo the lane width and use
two USHLs with opposite directions. A full-width shift gives zero,
so a zero count needs no separate select.

REV16, REV32 and REV64 reverse bytes within each integer lane. ABS
has the wrapping result for the most negative lane, which is also a
valid choice when the intrinsic permits poison. Signed and unsigned
min/max use their native 8-, 16- and 32-bit forms. For 64-bit lanes the
shared vector expansion produces a comparison and a select before mask
lowering, so selection can use CMGT or CMHI and a blend. Signed and
unsigned saturating addition and subtraction have native forms up to
64 bits. LLVM models each of these instructions at two cycles on V2.

NEON has no integer division. A division or remainder of 8, 16 or 32-bit
lanes by a constant vector stays a vector operation, which legalization
splits or widens into native D and Q pieces like any other; a short
vector divides its lanes extended to the wider ones it sits in, as llc
promotes it (`divide_by_constant()`). On a native piece:

- A power of two in every lane becomes shifts, LLVM's `BuildSDIVPow2`:
  USHR or AND for an unsigned one; for a signed one the sign's bias (SSHR
  of the sign, USHR to the low bits) is added before SSHR, negated for a
  negative divisor, and a remainder subtracts the rounded quotient's
  multiple (AND with the negated divisor). 1 or -1 in every lane is the
  dividend or its negation, and the most negative number a compare: CMEQ
  and USHR for the quotient, CMEQ and BIC for the remainder.
- Other divisors, the same in every lane or not, take the plans of
  isel/magic_division.py, the numbers x86 uses, in the sequences of
  LLVM's `BuildSDIV` and `BuildUDIV` with a constant per lane: the high
  half of the product with the magic numbers is SMULL or UMULL of the D
  halves, SMULL2 or UMULL2 for the high one, and UZP2 of the products'
  odd lanes. A signed division then adds each lane's factor of the
  dividend (-1, 0 or 1; 1 and -1 have magic number zero and the dividend
  as factor; MLA where the factors differ), shifts and adds the sign's
  bit (USRA); an unsigned one shifts first, adds the saturating increment
  (UQADD), and shifts after, a power of two being the product's high half
  with `2^(width-k)`, and takes the dividend's lane where the divisor is
  1. A remainder subtracts the quotient's multiple (MLS).
- Shifts by different counts are SSHL or USHL by the negated constants,
  and a right shift added in is USRA or SSRA, as llc folds them.

Divisions of doublewords by other than a power of two, NEON having no
product of them, and divisions by variables go lane by lane through the
scalar rules, as llc does the first.

A product of doublewords whose factors fit 32 bits in every lane is SMULL
or UMULL of their words instead. The policy keeps whole, and each
<2 x i64> piece rewrites, a product whose factors are both sign or both
zero extensions of bytes, halfwords or words, or constants that fit
(`narrow_doubleword_product()`), with a power of two of lanes, whose words
and doublewords split alike. A factor built of inserted lanes, through
extensions and arithmetic, does not count: the lanes of a masked load of
some lanes, for one, stay scalar, and SMULL would only gather them. On
each piece the extensions go and the words multiply
(`multiply_narrow_doublewords()`); the halves of one Q register pair as
SMULL and SMULL2 (`widening_product()`), so a constant factor becomes the
same half of a Q constant.

The decision to keep a product whole is made before splitting, which may
still take its factors apart for another reader that goes lane by lane,
the product of a sign and a zero extension of the same words, say. So a
kept product has its own copy of each extension that something else reads
(`own_extensions()`), and where the words under an extension are taken
apart, the product reads the gathered lanes: the inserted lanes that
count against keeping it no longer count once it is kept. NEON has no
product of doublewords to fall back on.

Other factors that fit, as llc's `isSignExtended`/`isZeroExtended` with
its known-bits fallback finds them (`_provable_product()`: more than 32
sign bits or leading zeros for SMULL, 32 leading zeros for UMULL, a splat
by its scalar), become such extensions before splitting
(`stage_narrow_product()`): the source of an extension widened to words,
the truncated scalar of a splat, or a truncation (XTN). Sign bits and
known zeros do not follow the splitter's shuffles, the extensions do.
This staging applies only in a vector graph where nothing else goes lane
by lane (`lone_products()`): among lanes taken apart, the scalar products
are shorter than gathering their lanes. A splat whose known low zeros
shifted out leave 32 bits multiplies shifted and the product shifts back,
SMULL and SHL (`stage_shifted_product()`, `x * (y << 33)` as the splat of
a scaled coefficient). Factors one bit or one lane too wide stay lane by
lane.

Vector legalization can unroll a connected group after scalar intrinsic
expansion has run. Apply the integer rules again after splitting, including
the overflow rewrites for scalar signed saturation.

After splats, match consecutive lanes as EXT (including rotation of one
source), byte reversals as REV and interleaving, deinterleaving and
transposition as ZIP, UZP and TRN. Unspecified result lanes impose no
constraint. Each of these instructions takes two cycles in the V2 model.

For a shuffle between D and Q, use Q with unspecified upper lanes on
the D side. Neighbouring lanes can move as one larger lane only if they
agree on both the source group and the position within it. Keep the
input with most lanes in place or start with a DUP, then insert from
the original inputs. A table lookup takes fewer instructions for many
lanes, with one table register each and no register group: TBL of one
input, TBX of the other into an input whose lanes stay in place, or TBL
of one and TBX of the other. A byte index past the table zeroes the lane
in TBL and keeps it in TBX. Each index constant costs the two
instructions of its load the first time a function uses it, nothing
after (`Context.table_masks`), since the pieces of one shuffle and the
iterations of a loop share the pool entry and the register placement
hoists out of the loop; selection takes the lookups only when they cost
strictly less than the inserts. A constant whose lanes are all equal
has each of them in place, so a splat field of an interleave is one TBX
into it. For stride 3, where a fold chain takes the lanes of three
registers, each step is a TBX into what is placed, where llc builds TBL
of two registers (a group) or LD3/ST3. Stride 4 comes from the splitter
as trees of UZP and ZIP (doc/vector_legalization.md), stride 2 as one of
them. The V2 model gives one-register TBL and TBX two cycles, ST3 and
ST4 of bytes several.
A shuffle folded after legalization can also need a new pool entry if
its result no longer fits an immediate.

Lower integer masks before splitting or padding the lanes. A sign
extension of a comparison reads full-width lanes directly. The legalizer
splits the comparison with this reader and pads short any/all reductions
with zero for UMAXV or all ones for UMINV. Packed bit readers weigh up
to sixteen lanes in one Q register; a mask of up to 64 lanes packs
sixteen at a time and shifts each group to its place (a width padded to
64 lanes has no group beyond its bits, whose shift would be poison), and
its any, all
or parity narrows the lanes to bytes, which the legalizer reduces from
several Q registers into one (`aarch64/isel/mask_bits.py`). NEON
has no MOVMSK. A blend of complementary masks takes BSL, or BIT/BIF
when an arm dies and the mask has more readers. The tied destination
keeps the destructive use visible to allocation. Neoverse V2 models both
the compare and the blend as two-cycle operations.

A compare with a vector of zeros or null pointers, on either side, also
one the legalizer split into an inttoptr of zeros, takes the forms with
an immediate zero (`cmeq v0.4s, v1.4s, #0`; FCMEQ, FCMGE, FCMGT, FCMLE
and FCMLT with `#0.0`, for lanes of -0.0 too, which compare as +0.0),
and a nonzero test, unsigned or not, is CMTST of the value with itself,
as llc's. The zero then needs no register.

A truncation of integer lanes to i1 is a compare of the low bit, shifted
to the sign, with zero (`_truncate_to_mask()`), as llc's SHL and CMLT,
so that mask lowering takes it like any compare. A store of a mask
stores the bitcast to an integer of as many bits: memory holds the lanes
packed, which the packed bit reader gathers.

Lanes of widths no NEON lane has, such as `<2 x i5>` or `<4 x i19>`, and
compares of them become scalar lanes in the shared legalizer, which also
packs their stores. A packed integer no access has, such as the i56 of
`<8 x i7>`, is split into pieces after legalization as a scalar store
of it is earlier (`R_SPLIT_ODD_MEMORY`). llc promotes them inside the register instead (a
truncation is free, a zero extension one AND), which would need a
promoting type action in the shared legalizer.

Widen from D to Q with SSHLL or USHLL by zero, and take the low bits
of Q lanes with XTN. These operate on the same number of lanes at
twice or half the element width. For wider conversions with whole D
registers on the narrow side, build one cast per doubling or halving
before splitting. An extension can read the low D subregister or use
SSHLL2 or USHLL2 on the high half. UZP1 takes the low bits from two
Q inputs when their truncated results are concatenated. LLVM models
all these operations with two cycles of latency on Neoverse V2. A
truncation of a right shift by a constant of at most the narrow width,
logical or arithmetic (they agree on the bits kept), is SHRN, which V2
gives two cycles as well, and of an AND whose mask keeps every narrow bit XTN
of the AND's input, as llc (`_narrowed()`); only where the truncation is
the shift's or AND's one reader. Two such truncations joined into one Q
register are SHRN and SHRN2 where both narrow a shift, and UZP1 of the
AND inputs otherwise (`_narrow_pair()`).

A two- or four-byte vector can stay in the low part of D when only
loads, stores and casts touch the short value. Use H or S memory
operands so no byte beyond the vector is read or written. The remaining
lanes are unused. The low-D variants of widening and narrowing keep
the same opcodes in assembly. When two S accesses become a pair,
preserve each register view independently since the other access may
be a scalar float.

The bytes of a widened piece past its legal vectors are loaded and
stored in D, S and H registers, the widest that fits and is aligned
within the piece, then single lanes, as llc's `FindMemType()` takes
them (`memory_piece()`): `<14 x i8>` is a D, an S and an H access, the
last doubleword of three a D one. A store of lane 0, of an integer or a
float of 16, 32 or 64 bits, stores the H, S or D view of its register,
and a store of the low half of a Q vector its D view, rather than moving
it out first. A shuffle that only widens a D vector to Q, its upper lanes
undefined, is the D register.

NEON horizontal sums use ADDV for bytes, halfwords and four words.
Pairs use ADDP instead. The same distinction applies to integer minima
and maxima up to word lanes. Keep a scalar B, H or S result in a D
register through its low-lane transfer. LLVM's V2 model gives ADDP
two cycles, ADDV of 16 bytes six and UMAXV of eight bytes five.
Without SVE, reduce logical operations by combining halves with EXT
and the corresponding bitwise operation. Minima and maxima of 64-bit
lanes, which no NEON reduction takes, combine halves too, with compares
and selects, the last pair as scalars (`_long_minmax_reduction()`). A
reduction of one lane, which splitting three or five 64-bit lanes leaves,
is that lane for every kind (`_lone_lane_reduction()`). Vector `scmp`
and `ucmp`, splices, the last active lane and arithmetic with overflow
take the shared rules of isel/vector_intrinsics.py that x86 applies too.

The mask reader takes a single lane by UMOV and truncation. For any,
all and equality tests of the packed bits against zero or minus one,
reduce the all-one or zero lanes with unsigned maximum or minimum.
An actual packed integer needs each lane's bit at its own position.
AND with successive powers of two and add the lanes. For sixteen bytes
the weights repeat after eight. Three pairwise adds produce the low
and high bytes of the answer side by side.
