# Instruction selection

The frontend transfers LLVM into generic machine IR (MIR). Instruction
selection then rewrites legalized generic MIR into target instructions whose
operands carry register constraints. This document describes the
target-independent machinery in `isel/` and the design decisions behind it.
Target-specific details — register model, addressing modes, patterns and
strategies — are described in `doc/<target>_isel.md`.

## Module layout ownership

LLVM modules store a parsed, immutable `DataLayout`, retaining its original
specification for printing. The parser's optional `resolve_target` callback
receives the input triple and layout bytes before definitions are parsed and
returns the effective triple and parsed layout. Without a callback, an omitted
layout retains LLVM defaults and no target headers are invented. Resolving the
headers first makes program address-space defaults and symbolic `G`/`A` address
spaces available while parsing definitions. Target directives must precede
module definitions.

LLVM function passes read `function.parent.data_layout`. Layout-dependent MIR
passes and context builders require an owning `MIModule` and use
`function.data_layout`, a checked accessor for `function.module.data_layout`.
Detached MIR remains useful for transformations that need no layout. Type,
constant, address and operation-fragment helpers still take a layout explicitly.
Instruction selection keeps the owning module when it replaces its input.

## Generic MIR transfer

Transfer finishes by normalizing infinite loops with never-taken exits
(`isel/infinite_loops.py`, doc/infinite_loops.md). This is part of the
`llvm2mir` boundary for all callers, rather than a separate pipeline pass.

Block arguments and operation results are both `ir.Value`, with a `ValueProducer`
owner and a `number` selecting the owner's argument or result. `Block` and
`Operation` are producers: an operation has its instruction opcode, and every
block has the reserved `BLOCK` opcode. Matchers can dispatch directly on
`value.owner.name`; passes that need instruction operands or incoming CFG edges
check the owner kind. `ir.ir.value_block(value)` gives the defining block for either
kind. Block arguments are defined at block entry,
while operation results are defined at their instruction.

`Operand.value` and `Operation.block` are direct, non-optional fields.
Unresolved operands start at `INVALID_VALUE`; detached operations start at
`INVALID_BLOCK`, which is also returned by `value_block()` for their results.
Clearing an operand or invalidating an operation restores those sentinels.
Use `Operand.set()` and `clear()` to update use lists; `INVALID_VALUE` itself
never records uses. Verification rejects sentinels in completed IR, and the
text format writes unresolved operands as `$INVALID_VALUE`.

`isel/llvm2mir.py:llvm2mir()` currently gives each defined LLVM function an
unscheduled MIR function. Before transfer, `x86_strength_reduce` keeps loop
strength reduction on LLVM IR, expanding scalar GEPs in functions with loops.
Vector GEPs remain for MIR legalization. `cg_test.py` then runs vector
legalization, early constant CSE, switch lowering, the generic rewrite,
select-diamond lowering, x86 ABI planning, scalar type legalization,
x86 ABI materialization, and scalar
operation legalization, then x86 selection and the remaining machine passes
through assembly emission. Verification runs after every MIR phase; stop options
can print LLVM IR, generic MIR, or selected MIR.

Transfer indexes each phi's inputs by predecessor as it creates the
corresponding MIR block argument. Edge construction looks up one input per
phi and preserves the order of duplicate inputs from the same predecessor.
Landing pads are collected in that same scan.
The private pads on invoke edges are collected by destination and inserted
before it in a single pass over the block order. Their labels remember the
next free suffix to try for each repeated stem.

Comparison simplification records the function's result-less `llvm.assume`
calls once per context. The calls stay in function order. A query tests
dominance before examining an assumption's condition, and still checks
same-block positions against the current operation list.

The generic
names in `isel/generic_ops.py` currently correspond to many LLVM instruction
classes: `Add` becomes `I_Add`, for example. Undef and poison become distinct
`I_UndefValue` and `I_PoisonValue` operations with no operands or payload; their
single result carries the type. An integer constant is an `I_IConst`, whose
`IConstProperties` holds its value, and a floating-point constant an `I_FConst`,
whose `FConstProperties` holds its encoding; neither keeps an LLVM payload, from
the transfer on. Other constants, vectors, aggregates, null pointers and
constant expressions, use `I_Constant`, and LLVM global values use `I_Global`;
either operation holds its source object without copying the
constant-expression operands. `constant_operation_name()` and
`constant_properties()` in `isel/generic_ops.py` choose the form, so that
every pass that makes a constant makes the same one; the MIR parser rejects
a `g.constant` of an integer, a float, undef or poison, and the verifier an
operation whose payload is one. A thread-local variable becomes an
`I_ThreadLocal` instead, since its address is no link-time constant but
depends on the thread, and `llvm.threadlocal.address(@var)` is that same
value rather than a call; targets expand it per TLS model (for x86 see
doc/x86_isel.md). Instruction operations retain the required flags, predicates,
attributes and metadata in typed property records for subsequent lowering.
LLVM types initially remain attached to SSA values. Later phases can replace
them with legalized carrier types or fixed register constraints.
`LLVM_TO_GENERIC` in `isel/llvm2mir.py` maps LLVM classes to these generic
operation names explicitly. `isel/generic_ops.py` also owns the generic value
types and properties, including retained LLVM types and source records.

Target-independent lowering operations without a direct LLVM IR form live in
`isel/generic_ext_ops.py`: `I_AddCarry`, `I_SubBorrow`, `I_UMulHigh`,
`I_JoinIntegers`, `I_ExtractInteger`, `I_ZExtInReg`, `I_SExtInReg`,
`I_BitTest`, `I_JumpTable`, `I_PtrAdd`, `I_Gather` and `I_FMA`. Targets opt
into the lowering representations they support, through policies such as
`WideIntegerPolicy`,
vector legalization, switch lowering and masked-gather legality. The gather
form uses scalar base/vector index/scale operands rather than LLVM's vector
of pointers. `I_PtrAdd` is the prepared, unflagged byte-GEP form: the
repository's LLVM-layer `PtrAdd` class prints as `getelementptr i8`, rather
than naming an LLVM opcode. Its transfer mapping therefore also names the
extension operation. LLVM intrinsics and frontend value definitions stay in
`generic_ops.py`.

Both modules define operations in the same `generic` dialect. The extension
inventory joins the core inventory when the parser registers that dialect;
the module boundary changes no textual spelling, properties or operand
contract. `GatherProperties` is defined alongside `I_Gather`; extension
operations reuse `CastProperties` and `IndicesProperties` from the core.
`add_carry`/`sub_borrow` follow the unsigned carry/borrow semantics of
combinespec's backend `adc`/`sbb` vocabulary, keeping their MIR names.

The transfer creates a MIR block per LLVM block, an ABI exit block, entry
arguments for LLVM parameters, and block arguments for phis. Incoming phi
values move onto the corresponding CFG edges, including duplicate edges from
one predecessor. Constants and global references become definitions in the
entry block. The early `isel/cse.py` pass shares equal scalar constants and
global references using the common dominance-aware CSE infrastructure, before
lowering decisions compare their SSA identities (see `doc/cse.md`).
No machine instruction has been chosen and the function
does not have MIR's `SCHEDULED` property.

## Generic MIR text

`isel/generic_ops.py` holds LLVM-style operations, semantic types and shared
properties; `isel/generic_ext_ops.py` holds lowering-only extension operations.
`isel/generic_print.py` and `isel/generic_parse.py` print and parse the generic
dialect through the MIR hooks. The target reader
registers both generic and machine opcodes. Generic operands may be bare SSA
names; machine operands still require their constraints. Both use the same
explicit `    > destination %value, %value` block exits.

Block labels and SSA names live in `MIFunction.value_names`, shared by blocks,
block arguments, and operation results. Block labels have their own namespace:
a block and an SSA value may have the same spelling. `set_value_name()` reserves
names in `block_names` or `names` accordingly; `get_value_name()` also supplies
stable names for unnamed objects. Entry-block argument names use the same
registry; they have no special role in the signature or calling convention.

Types distinguish transfer from legalization even when the widths agree:

- `llvm<i32>` is an LLVM logical type; `i32` is a legalized 32-bit carrier of
  an `i32`, short for `i32<i32>`.
- `i32<i5>` retains a five-bit integer in a 32-bit carrier.
- `i64<ptr addrspace(3)>` retains a pointer's address space.
- `i32<i5>[x.rdi,signext=32]` also records its ABI register and extension.
- Every LLVM logical type is written `llvm<...>` in LLVM syntax: `llvm<double>`,
  `llvm<<4 x i32>>`, `llvm<%Pair>`. A function or `target(...)` type, which
  the MIR scanner cannot read, is quoted: `llvm<"i32 (i64)">`.

Properties are named, for example `I_Load [align=4, ordering=$AtomicOrdering.ACQUIRE,
volatile=true] pointer, state`. Predicate enums, arithmetic flags, memory widths,
GEP element types, call signatures, calling conventions and argument attributes
survive parsing as typed attributes. Attribute-group contents are flattened into
call attributes. Native integer constants use `[value=-7]`; native floating-point
constants use `[bits=0x...]`. Opaque LLVM constants use a quoted typed literal,
such as `[constant="i32 -7"]`, read by `llvm_parse/fragments.py`. Symbol payloads
also record linkage, visibility and preemption properties. Printing constants
does not depend on installing LLVM `str()` helpers.

Names requiring quoting, including names that collide with structural keywords,
roundtrip through the same scanner. Strings escape quotes, backslashes and
newlines. Duplicate attributes, malformed carriers, bad ABI annotations, unknown
opcodes and trailing tokens in LLVM literals are errors.

This format supports verified graph and text roundtrips at every MIR phase,
and a dump resumes compilation where it was written: the module's data,
the function entries and the graph hold everything later passes read
(doc/mir_self_contained.md). Debug metadata is not kept, and ABI planning
objects are recomputed.

The generic rewrite pass walks the transferred MIR operations to a fixed point
and applies local rules. A rule inserts new operations before its anchor, replaces all
uses of the old result, and removes the old operation. Generated operations
keep the originating LLVM value and the flags or predicate they need for
later selection. The pass does not mutate LLVM IR. Re-running it leaves
already rewritten operations alone.

Multiplication by an exact scalar +2.0, or a fully specified vector splat of
it, becomes `g.fadd %x, %x`. Both operand orders are supported and the
original flags are retained, but no fast-math flag is required. Addition
doubles the same significand with the same rounding, overflow, signed-zero,
infinity, and NaN behavior. Negative or merely nearby constants and mixed
vector constants do not match. Constrained intrinsics are not rewritten.

The GEP rule decomposes scalar `I_GetElementPtr` with the module data layout
and emits sign extensions or truncations, scaled index multiplications, and
`I_PtrAdd` byte offsets. It transfers `inbounds`/`nusw` and `nuw` promises to
the scale multiplication as `nsw` and `nuw`, following the earlier LLVM-IR
preparation. GEP forms that need a more capable selector remain generic.
Opaque constant-expression GEPs remain `I_Constant` for a later phase.

The abs rule expands scalar `llvm.abs.iN(x, is_int_min_poison)` calls to a
frozen input, signed comparison with zero, wrapped negation, and select. When
`is_int_min_poison` is true, the negation carries `nsw`, so `INT_MIN` produces
poison; when false, it wraps back to `INT_MIN`. The removed call's state result
is replaced by its incoming state, preserving neighboring effects.

The freeze rule removes `I_Freeze` when its operand is already defined: a simple
non-poison constant or global address, an earlier Freeze result, a `noundef`
function parameter, or a call result marked `noundef`. It retains Freezes of
possible `undef` or `poison` values. The fixed-point walk also checks Freezes
created by the `llvm.abs` expansion in the same pass. Parameter definedness
is the `noundef` attribute of the parameter in the function's declaration
(`g.noundef_argument()`), for the entry argument it belongs to.

An integer `add`, `sub`, `mul`, `and`, `or`, `xor`, or a floating-point
`fadd`, `fsub`, `fmul`, that is the only user of a block argument fed loop
invariants, different ones on different edges, moves into the edges: each
edge's source computes a copy on the values that edge brings, and the
argument takes the copies (`isel/invariant_phis.py`). That undoes LLVM
SimplifyCFG's sinking of the operation shared by two paths. Both invariants
stay live through the loop, so the argument shares a register with neither,
and each way in paid a copy, from slot to slot once the invariants are
spilled; now each pays the operation, which can read its invariant from the
slot. Code placement moves the copies onto their edges after critical edge
splitting. An edge that brings integer constants for both operands, as a
GEP's scaled index does when the index is a constant on each path, gets
the constant the operation computes rather than a copy: no later rule
folds an operation of two constants.

An extension or truncation of an integer constant becomes the constant of the
new width, as SelectionDAG folds it when the node is created. LLVM IR rarely
has one, but lowering makes them: a call to `memset` passes its `i8` fill
byte as an `int`, and `zext i8 -1` would otherwise cost a `movzbl` of a
materialized -1 instead of `movl $255`.

`unsigned_upper_bound()` (`isel/generic_analysis/bounds.py`) queries scalar
integer ranges on generic MIR for instruction selection. It follows constants,
unsigned division/remainder, masks, shifts, extensions, nonwrapping arithmetic,
selects and block arguments, with a path-local cycle check and a depth limit
of 12. It remains separate from the known-bit query: an upper endpoint can be
more precise than independent bit facts (selecting 1 or 2 is at most 2, though
both low bits are unknown), and the queries have different operation coverage
and PHI budgets. Bounded division uses the endpoint to choose magic constants
from `isel/magic_division.py`; the latter only computes the constants and does
not traverse MIR.

A multiplication by a constant whose product is read only in its low `n`
bits (`isel/generic_analysis/demanded_bits.py`: users that pass on low bits alone, up to a
truncation, a mask or a constant shift) multiplies by the constant's `n`-bit
signed value where that is smaller, as LLVM's SimplifyDemandedBits shrinks
constants: `trunc(x - q * 255) to i8` multiplies by -1. The wrap flags go,
since they spoke of the bits above. A narrowed factor of 1 leaves `x` and
one of 0 the constant 0. `x * -1` then becomes `0 - x` and
`x * -2**k` `0 - (x << k)`, and `a - (0 - b)` and `a + (0 - b)` fold into
`a + b` and `a - b`, so `x - q * 255` read as a byte is `x + q`.

The generic vector rewrite can replace an integer splat by all ones when
the two agree on every lane bit read by any user. It follows masks,
constant shifts and truncations, and includes the lower bits that can
carry into a demanded arithmetic result. An unknown use demands every
bit. The rewrite clears poison flags that depend on changed bits. An AND
with the resulting all-ones operand disappears, and an OR becomes the
all-ones value.

A subtraction of a constant mask of the value itself, `x - (x & m)`, is
`x & ~m` (`R_MASKED_SUBTRACTION`, combinespec's `combine.sub.mask`, as
InstCombine's visitSub and DAGCombiner's visitSUB fold it): one `and` where
there were a copy, an `and` and a `sub`. With the negation fold above it
also takes `x + (0 - (x & m))`. A mask narrowed to a free width, `zext
((trunc x) & m)`, counts as `x & m`.

A pointer rounded down the same way, `p + (0 - (ptrtoint p & m))`, as
jemalloc finds the page of an address, becomes `inttoptr (ptrtoint p &
~m)` (`R_ALIGNED_POINTER`, `combine.ptradd.aligned-base`): LLVM keeps the
GEP in IR, for its provenance, and folds it in the DAG where the pointer is
an integer. The integer form hides the object the pointer points into from
the memory queries (`underlying_object()`), so only a pointer that names no
object for them anyway is rewritten: a loaded one, not one based on an
alloca, a global or an argument.

A subtraction from all ones, `-1 - x`, is the complement `x ^ -1`
(`R_COMPLEMENT_SUBTRACTION`), the form DAGCombiner's visitSUB and
InstCombine's visitSub give it: a target selects a NOT, or folds it into
what reads it, rather than subtracting from a materialized -1. It applies at
every integer width, `true` being all ones of `i1`, and to integer vectors;
the constant is the subtraction's own, so a legalized carrier stays, and
the wrap flags go, since a complement does not wrap. LLVM IR arrives with
the complement already, so what the rule finds are the subtractions our own
passes make: strength reduction expands `-1 - 4*x` as `-1 - (x << 2)`, a
complement of the shifted value, as SCEVExpander leaves it to the DAG
combiner, and lowering may make one of a constant select (`c ? -2 : -1` is
`-1 - zext c`).

The same bounded user query carries low-bit demand backwards through a
constant logical right shift: observing the low `d` output bits can observe
the low `d + count` input bits, capped at the input width. Variable counts,
out-of-range counts and unrecognized users conservatively demand every bit.
All uses contribute, including a second use that observes the full value.
Flagged arithmetic and casts observe every input bit by default: their
poison promises can depend on discarded sign, overflow or underflow bits.
A rewrite that drops those flags may read through them instead, as LLVM's
SimplifyDemandedBits drops the poison-generating flags of what it
simplifies through (combinespec: combine.demanded-bits.trunc, `.add`,
`.sub`, `.low-operands`). It passes a list to `demanded_low_bits()`,
receives the flagged users and, if it changes the value, clears their
flags with `drop_poison_flags()`. The multiplication above does, and so
does narrowing a load read only through truncations. Instruction
selection never does: it changes no other operation's flags.

A remainder by a constant `c` read only in its low `n` bits, where `c`'s
`n`-bit signed value is smaller, becomes `x - (x / c) * c` before
selection, where a target opts in (`R_NARROW_DEMANDED_REMAINDER`, x86;
combinespec: combine.rem.demanded-low-bits). The multiplication then
narrows as above: clang writes `x % 255` stored as a byte as `trunc nuw
(urem x, 255) to i8`, and it becomes `x + x / 255`, whose truncation loses
its `nuw`. The dividend is read twice, so it is frozen unless known
defined, reusing a freeze already there; the quotient keeps the full width
and the original divisor, and the target divides by the constant as it
would have for the remainder. A divisor that is a multiple of `2**n`
agrees with the dividend in those bits: the remainder becomes the
dividend, with no division.
An existing quotient of the same defined dividend serves, unless it is
`exact`, which may be poison where the remainder is defined. Otherwise
the remainder stays: a target that expands it does so as before.

### Divisibility tests

A remainder by a constant compared for equality needs neither quotient
nor remainder (`R_DIVISIBILITY_TEST`, isel/divisibility.py; x86 opts in).
`urem x, c == k` with `k < c` and `srem x, c == 0`, at 8 to 64 bits,
become `ror(x * inverse + bias, t) <=u limit` (`!=` is `>u`), where
`c = odd * 2^t` and `inverse` is odd's inverse modulo `2^width`; the
rotate is an `llvm.fshr` of the value with itself, there only for even
divisors. Multiplying by the inverse maps the multiples of `c` onto
`2^t * q`, the quotients from zero up; the rotate moves any nonzero low
bits above them. Signed multiples start at `-2^(w-1) / |c|`, which the
bias moves to zero; an unsigned `k` is subtracted (`x - k` is a multiple
where `x >= k`, and wraps above the limit where `x < k`).
`divisibility_test()` in isel/magic_division.py derives the constants,
and test/unit/test_divisibility.py checks them exhaustively at small
widths. This is LLVM's `buildUREMEqFold` and `buildSREMEqFold`, with the
same reach: LLVM has no signed form for `k != 0` either.

As a rewrite of the comparison rather than a choice of instruction
selection, it reaches every user of the boolean: a branch, a select, a
SETcc, or a carry where the boolean is added (`cmp limit+1; adc`). The
dividend is read once, so undef and poison behave as before. The remainder
must have the comparison as its only user; otherwise it is computed
anyway, and the target's division by a constant stays.

When a target has a packed multiply, it can apply the same inverse test
to fixed integer vectors with an odd splatted divisor before vector
legalization. The compared remainder must also be a splat, including a zero
initializer. Each lane follows the scalar rule. This keeps the remainder
from forcing legal surrounding operations into scalar lanes.

With a target's `free_narrow_bits`, bitwise AND/OR/XOR and constant left and
logical right shifts may be evaluated at that width and zero-extended back.
Every discarded result bit must be known zero or unobserved by all users.
A right shift also requires the discarded source bits to be known zero,
or the demanded output plus the shift count to fit in the narrow width.
Truncating a right-shift result alone does not justify truncating its input.
Counts must remain strictly below the new width; new arithmetic drops wrap,
exact and disjoint flags. Existing narrow operands behind zero extensions
are reused, and dead cast wrappers are removed so they do not obscure
one-use shift pairs from instruction selection. An all-ones low-word mask
becomes the truncation itself. This implements combinespec's target-dependent
`combine.bitwise.free-width`, the free-width counterpart of
`combine.trunc.tree-arithmetic` and `combine.trunc.tree-shifts`; it also
accepts known-zero discarded bits without an explicit truncation root.

The target runs this demotion after whole-word load/store combining and
integer-slice reconstruction, within the same lowering stage. Those recognize
the original word before its byte-extraction shifts are narrowed. The final
fixpoint includes cast, mask and comparison cleanup and ordinary-load
narrowing, so new word operations can still fold their memory operands
before selection. Comparisons of zero-extended words shrink to their word
width with unsigned predicates where needed; the cast must not hide a mask
from TEST or bit-test selection.

An extension of an extension is one: `sext(sext x)` and `zext(zext x)`
use the inner kind, and `sext(zext x)` is a `zext`. A truncation of an
extension can reuse the original value or use a narrower cast.

The extension-through-add combine can reuse a dominating sign extension.
When a plain load has the same sign extension in a later block and the
target supports a free extending load, the combine can build a dominating
view for the add. Scalar legalization then shares it with the later cast.

`ashr (shl x, c), c` that leaves 8, 16 or 32 bits is `sext (trunc x)`, as
DAGCombiner makes a sign_extend_inreg of it: one `movsx` instead of two
shifts, and where `x` is a load, the narrowing of loads below lets the
extension read the low bytes from memory (`movsbl (mem)`).

A load whose readers only truncate or mask it loads just the bytes they
need (`R_NARROW_LOADED_BITS`). Often they read a merge of the load and
something else: a struct with a one-byte type is passed by value as two
words, and where the type is unset, a constant takes the word's place.
`R_NARROW_MERGED_LOAD` (isel/merged_loads.py) follows the loaded word
through block arguments, loops included, selects, freezes, truncations,
zero extensions and `and`, where the bits the other operand is known to have zero do not
count. If no reader looks above the low 8, 16 or 32 bits, the load becomes
`zext (load iN)`. Nothing else changes: the merged values may differ above
those bits, which nobody reads, so the other inputs need not narrow and no
edge gets a truncation. LLVM does the same in CodeGenPrepare
(`optimizeLoadExt()`), through phis only and only where a mask of exactly
the demanded width is among the readers. The gain is less in the bytes
than in the store before: a word of which the program has just stored one
byte waits for that store to reach the cache.

Three things keep it valid and cheap. Truncations on the way lose their
`nuw` and `nsw`, which speak of the bits that change. An `llvm.assume`
whose comparison reads the whole word is removed with the narrowing, as
it need not hold for the narrowed one; LLVM has dropped it by then too.
And a load stays as it is where its one reader is an `and` of its block
with a variable, which takes it as a memory operand, or where an equal load
of the same state would no longer be shared. The rule runs after the
whole-word idioms are recognized, with the free-width rules.

The extension moves through an `add nsw` of a constant where `sext(x)` is
already at hand, as CodeGenPrepare's type promotion does: `sext(x + c)` is
`sext(x) + c`, and the narrow sum's other users read that truncated. A
relaxation's first index after the diagonal, `a[i] + 1`, compared and
extended, then needs one `leaq 1(%r8), %r9` and compares its low half.
An extension that only indexes memory, directly or scaled by a constant,
of a sum that is also used narrow stays: the address takes `c` as its
displacement anyway, and a narrow sum read from `sext(x)` instead of `x`
only keeps both alive. In a loop such as
TSVC's s123, where `j + 1` and `j + 2` index stores and leave on two edges,
`x` then outlived the extension, and the copy on one edge moved in front of
the branch, onto both ways. A sum that only the extension uses still
goes, and the addresses of all blocks then share the `sext(x)` at hand,
where address matching would extend `x` again in each block (gobmk's
`board[pos + 20]`, `board[pos - 1]`, ...).

Through an `add nsw` of two values, `sext(x + y)` is `sext(x) + sext(y)`
where neither extension costs anything where the sum runs: it is already
at hand, it widens an existing zero extension, the target folds it into
the load of the value, or the value is
defined outside the innermost loop around the `add`, so that the new
extension, put right behind the value's definition, runs less often than
the sum. gobmk's influence loop adds a loop-invariant direction offset to
each square taken from a queue, which is loaded extended for its own
index: each neighbour is then one 64-bit `lea`, where it was a 32-bit
`lea` and a `movslq`. LLVM gets there in two steps, type promotion in
CodeGenPrepare when the sum forms an address, which extends the offset
next to the `add`, and MachineLICM, which hoists that extension out of the
loop. Here a sum of two values is promoted whatever its users: the narrow
users read the wide sum truncated, which is free, and with both extensions
free the 64-bit `add` replaces the 32-bit one and the extension. An
extension of a value computed in the loop, which is neither a load nor
already extended, would only move the extension in front of the `add`, so
such a sum stays.

A block argument that every incoming edge passes the same value as another
argument of the block, or undef or poison, which may become any value, is
that other argument. The loop vectorizer's join after a remainder loop has
two such sums: one for the exit, poison on the edge that cannot leave, and
one for the unrolled loop, the start value on that edge. Apart, they get
two registers and a copy on each way in, in front of a branch that mostly
skips the unrolled loop.

Ordinary integer loads whose data users all truncate or mask off high bits
read only the demanded low bytes, rounded up to a native byte, word or
dword access. This rewrite requires little-endian layout, keeps the original
address, alignment and state dependencies, and excludes atomic and volatile
loads. A zero extension restores the users' original type; redundant masks
and extension chains then disappear. A full-width user prevents narrowing.
Demand is deliberately not followed through arithmetic here: changing high
input bits could make a previously defined `nsw` or `nuw` operation poison.
Truncation users lose their wrap flags: restoring a negative loaded value's
low bytes by zero extension must not introduce poison at a signed truncation.

A logical right shift of such a load by whole bytes, its only reader, loads
just the bytes it brings down, at their offset, where its users read no more
of them than a byte, word or dword (DAGCombiner's `reduceLoadWidth()`):
`trunc (lshr (load i16 p), 8)` is the byte at `p + 1`. The shift's zeros
above count as unread, so `lshr i32 x, 16` is a zero-extended word. The
narrow load keeps the state position, and its alignment is what the offset
leaves of the original one. zlib's `put_short()` stores the second byte of
its bit buffer this way; on x86 the shift alone would become a store of the
high-byte register (doc/x86_isel.md, "High-byte registers"), which ties the
loaded value to one of four registers and, in a loop that needs them all,
forces spills.

Two comparisons of scalars with the same constant, joined by `and` or `or`,
become one comparison of the values joined bitwise, as DAGCombiner's
foldLogicOfSetCCs does: `x != 0 || y != 0` is `(x | y) != 0`, `x == 0 &&
y == 0` is `(x | y) == 0`, either sign set is the sign of `x | y`, and
with -1 the join is an `and`. One `or` sets the flags a branch reads,
where each comparison would materialize its own `setcc` and the join test
them again. Pointers compare with null as integers. The `select` forms of
`and` and `or` (`select a, true, b`) become bitwise too, with the second
comparison's value frozen: the `select` kept a poison `b` from mattering
when `a` decided, and the `or` reads it always ("Poison in generic MIR"
below). Each comparison must have no other user, or both would stay. `x == 0 || y == 0` has no such join and stays.
Two `and`s with one mask, each read only by its comparison, join before
it, `(x & m) | (y & m)` being `(x | y) & m`: gcc's register bit sets ask
`!(a & bit) && !(b & bit)`, which stays one `bt` of `a | b` instead of a
mask computed up front and a test of each `and`.

A comparison of a zero extension with a constant in the source's unsigned
range compares at the source width. Signed predicates become unsigned,
since the extended value is nonnegative even when its source's sign bit is
set. Out-of-range constants keep the wide comparison. Together these rules
let x86 select `movzwl (mem)` for a masked bitfield read and `cmpw` directly
against memory when the load-folding state and use checks permit it.
`test/x86/memory/load_narrowing{,_check}.ll` and the corresponding rewrite
and assembly captures cover the boundaries.

Two rules look at masked right shifts, which GEP expansion turns into scaled
table indices (DES's S-box lookups `sp[(x >> c) & 63]`, a bytecode
interpreter's operand fields):

- `((x >> c) & m) << s` with `c <= s` is `(x & (m << c)) << (s - c)`, and
  the same for a multiplication by `2**s`. The right shift only made room for
  bits the left shift puts back; an address then scales by `2**(s - c)` and
  no shift is left, as in LLVM's x86 `foldMaskedShiftToScaledMask`. The
  result is the same integer, so the flags stay. Both inner operations must
  have no other use, or the rewrite would add work. A zero extension of a
  truncation to an odd width, back to the original type, counts as the mask
  it becomes in scalar legalization: strength reduction expands a vector
  loop's trip count `n & -8` as `zext(trunc i61 (n >> 3)) << 3`, and that is
  one `and` again.
  With `c > s`, the target's `shift_pair_masks` makes it `(x >> (c - s)) &
  (m << s)`: one shift and the mask already scaled, as LLVM's
  `SimplifyDemandedBits` makes the shift pair one shift once
  `visitShiftByConstant` has pulled the mask out, since the mask clears the
  bits the left shift would. An interpreter decoding an
  operand into 16-byte slots, `((insn >> 14) & 0xff) * 16`, then needs
  `shr $10; and $0xff0` where it had `shr; movzbl; shl`. A zero extension
  of the field may lie between mask and scale; the field is rebuilt in its
  own width and extended. The mask must be a low mask that fits its width
  once scaled, below a 32-bit signed immediate. The right shift must have
  no other use: otherwise it stays anyway, and the rewrite would trade the
  narrow mask and the shift for a second shift and the mask. An index an
  address scales by one of `index_scale_shifts` (x86: by 2, 4 or 8) keeps
  its narrow mask, `movzbl` and the scale: that is as short, with the
  smaller encoding. x86 sets `shift_pair_masks` on every CPU: LLVM's
  tuning for fast scalar shift masks keeps only a bare shift pair, without
  a mask. With one, `llc -mcpu=znver5` also turns jemalloc's radix tree
  lookups, `((key >> 12) & 0x3ffff) * 16`, into `shr $8; and $0x3ffff0`.
- `(x >> c) & (2**n - 1)` of an integer wider than the target's
  `free_narrow_bits`, with `c + n` equal to that width, is the narrow shift
  of the truncated `x`, zero-extended: it leaves just `n` bits, so the mask
  goes. The low mask must be nonzero and the count must be in range for
  the new width: a zero mask at the boundary must not introduce a poison
  narrow shift. LLVM reaches the same `shrl $26` through demanded-bits narrowing.
  The target states the width (32 on x86, where truncation is a
  subregister and 32-bit results are zero-extended); zero disables it.

A target may also name `cheap_factors`, constants it multiplies by in one
cheap instruction (x86: 3, 5 and 9, a LEA). A multiplication by such a
factor times a power of two, or by a product of two of them, then splits:
`x * 24` becomes `(x * 3) << 3` and `x * 45` becomes `(x * 9) * 5`, as in
LLVM's x86 `combineMul`. Two one-cycle instructions beat a three-cycle
`imul`, and where the product is an index, the shift becomes the address
scale: GEP strides of 24 for three-pointer structs are everywhere in
SQLite. A cheap factor or a power of two alone stays whole.

With `R_FOLD_CONSTANT_SELECT` among its rules, a select between two integer
constants becomes arithmetic on its condition (`isel/constant_selects.py`), as
LLVM's `DAGCombiner::foldSelectOfConstants` and x86
`combineSelectOfTwoConstants` do. With `d` the true constant less the false one, `c ? A : B` becomes
`B + zext(c)` for `d = 1`, `B + (zext(c) << k)` for `d = 2**k` and
`B + zext(c) * d` where `d` is a cheap factor or splits into them, the last
then split by the multiplication rule; a zero base is left out. A negative
`d` inverts the comparison instead, a copy with the inverse predicate (for
`fcmp`, ordered and unordered swap: `olt` becomes `uge`), which the target's
CSE can merge with the original where that has other users. A condition
that is no comparison only turns `c ? -1 : 0` into `0 - zext(c)`; selects
with any other difference stay for a conditional move. The target picks the
instructions: on x86 `setcc` for the `zext`, `adc`/`sbb` where the
comparison leaves its outcome in the carry, LEAs for small multiples. No
carry operations are needed in generic MIR for that: the add or subtract
of a zero-extended comparison already says it, and the target matches it.

The same rule takes the selects that bound a value by 0 or 1, as min/max
expand to: `umax(x, 1)` becomes `x + zext(x == 0)`, which x86 makes
`cmp $1; adc`, and `smax(x, 0)` and `smin(x, 0)` mask `x` with its sign,
`x & ~(x >>s n-1)` and `x & (x >>s n-1)`, as LLVM does. Other bounds keep
the select.

A fourth rule widens a narrower-than-destination big-endian byte composition
straight to its final width, dropping the intermediate extend: `sext i32
(Or-tree of sign/zero-extended, shifted byte loads) to i64` becomes the same
tree built directly at i64, each byte extended once. SQLite decodes N-byte
(N<4) signed big-endian integers this way (`sqlite3VdbeSerialGet`):
sign-extend the most significant byte to i32, zero-extend the rest, shift
into place, or together, then sign-extend the i32 result to i64 for storage.
Selection otherwise computes this literally, needing a separate `movslq`
after the whole i32 tree; building directly in 64-bit registers from a
sign-extending byte load, as the tree's own shape already justifies, needs
none. This holds exactly because the most significant byte (the term with
the largest shift) is the one sign-extended, and leaves genuine headroom in
the i32 (`shift + 8 < 32`, so at most 3 bytes): its sign bit, replicated by
i32 sign-extension up through bit 31, is then replicated again by the outer
i32->i64 sign-extension up through bit 63 -- exactly what sign-extending
that byte straight to i64 and shifting it there does. The other
(zero-extended, lower-positioned) terms only ever touch bits below the top
term's, so composing them directly at i64 changes nothing there either. A
composition that fills the whole i32 (N=4, no headroom: the top byte's own
bit 7 *is* bit 31, a data bit, not something to replicate again) is not
eligible and is correctly left to compute at i32 and extend at the end, as
is any tree mixing more than one signed leaf. New leaf extends are anchored
at the old leaf extend's position, not bunched at the outer extend far
away, so x86 selection still finds the sign-extending load adjacent to its
load and folds it, as it already does for a bare `sext i8` (see
`doc/x86_isel.md`, "Folding loads"). A `zext nneg` as the outer extend
counts as `sext`; a plain `zext` keeps the i32 composition, whose negative
values it extends with zeros. The new shift of the signed byte carries
`nsw` alone: a negative byte shifts ones out, which `nuw` would make poison.
The rule is combinespec's `combine.sext.byte-composition`, a backend,
target-dependent choice for a target whose extending byte load reaches the
final width for free.

## Vector legalization

doc/vector_legalization.md has the redesign of this pass after LLVM's type
legalization, per value type and per operation, and how far its steps got;
this section describes the pass as it is.

`isel/vector_legalize.py:legalize_vectors()` operates on unscheduled generic
MIR before scalar type legalization and ABI materialization. A target's
`VectorLegalizationPolicy` says what each vector type becomes
(`type_action()`: legal, split into its `pieces()`, or lanes) and which
operations go lane by lane (`operation_action()`). The x86 entry point is
`x86/isel/vector_legalize.py:legalize_x86_vectors()`; it also checks features before
rewrites can remove vector operations. Both codegen drivers run this phase,
and `--stop-after=legalize_x86_vectors` exposes its result.

Before it, a target may give `<N x i1>` masks integer lanes
(`isel/vector_masks.py:lower_vector_masks()`): each mask group becomes
integer vectors of the width of the compare that makes it, all ones or
zeros per lane, with blends for selects and the target's `movmsk` for
bitcasts and reductions of masks (doc/x86_vectors.md, "Masks"). A compare
whose only readers are the sign extensions that make its mask is then built
chunk by chunk by those extensions when its operands split.

Each connected vector graph is decided on its own (`_components()`):
operations joined by the vector values they define or read, block arguments
by the values their edges pass; constants join nothing, each user makes its
own pieces of them. The policy may pick another policy for a graph first
(`for_component()`): x86 gives a graph wider pieces where all of its
operations have forms for registers of that width (doc/x86_vectors.md, "YMM
registers"). Operations the policy rejects go lane by lane, and so do
their neighbors where that is cheaper than converting between lanes and
vectors (`_decide()`, doc/vector_legalization.md, "Unrolling"); the others
keep their packed operations, and those of values wider than a legal
vector split into the policy's pieces. A split
lane-wise operation works on chunks of lanes that lie within one piece of
every vector operand (`chunk_lanes()`: the smallest first piece among them,
pieces holding a power of two lanes): a shuffle takes a chunk out of a
larger piece, and the chunks' results are put together into the result's
pieces by shuffles that concatenate. `sext <16 x i8>` to `<16 x i32>` thus
extends four chunks of four bytes, each shifted down out of the one source
piece; mafft's `fptrunc` of a `<4 x double>` load to `<4 x float>` converts
the two halves and puts them together. Shuffles, inserts and bitcasts that
keep the bytes of each piece rewrite piece by piece; a reduction combines
the pieces lane by lane with its operation and reduces what is left. A split
load whose lanes are only extracted loads each lane on its own, as
unrolling would. Operations splitting cannot rewrite (a vector GEP, an
unknown call) go lane by lane (`_must_unroll()`).
Constants are split lazily. The `Context` dataclass carries
the policy, layout, piece cache and produced states; module-level functions
perform the rewrites directly on MIR operations and values. LLVM SSA is never
modified or consulted for current operands.

Block argument pieces are created before expanding incoming edge operands,
including backedges and mutually dependent arguments. Each memory piece uses
its exact byte range and alignment adjusted for its offset. A split load keeps
its original incoming state, and a state join replaces its old output. With
`parallel_loads=False`, the pieces instead form a serial chain. Split stores
and potentially trapping lane operations always form a serial chain. Reductions
forward the incoming state. Arbitrary incoming state on an independent load
remains arbitrary.

The pass currently handles scalar arithmetic, same-lane-count casts,
comparisons/selects, constant-index lane operations, vector GEPs (directly to
scalar byte offsets; where a gather of the same pointers already multiplied
the vector index by its stride in that block, the lanes come from that
product instead of multiplying each lane again), integer reductions, little-endian vector-to-integer bit
packing, and lanes at a variable index, through a stack slot. Masked
memory and gathers are expanded before it. It rejects scalable vectors,
vector ABI splitting, atomic splitting, packed-bit memory and
unsupported vector calls. Scalar legalization then
assigns carriers and legalizes the newly exposed scalar operations; memory
widths are derived from their MIR types and piece alignment is preserved.

Keep this phase separate for now. Vector legalization changes the number of
SSA values, block arguments and state outputs, while scalar legalization mostly
changes carriers and local operations. Sharing the pass runner and generic
operation representation already makes them compose. A future conversion
driver could coordinate both policies, but fusing their graph mutation now
would make intermediate verification and debugging harder.

## Wide integer legalization

`lower_wide_integers()` expands i128 computations into i64 words after target
expression expansion and generic rewriting. Explicit joins and extracts
preserve logical types at CFG and ABI boundaries. See
[wide integer legalization](wide_integers.md) for arithmetic, shifts, memory
ordering and the remaining widths and operations.

## First legalization and ABI phases

`x86/isel/abi_phases.py:plan_x86_abi()` classifies the source function signature
and ordinary calls using LLVM types before legalization changes value types.
It reuses `x86/calling_convention.py:decide_calling_conv()`. The plan records register and
stack locations, return registers, and call clobbers on the `MIFunction`.
Unsupported signatures remain without a function plan, and special calls
remain without a call plan. This is partial conversion: no later pass may
infer that every call has been lowered merely because ABI planning ran.
ABI-changing attributes such as `byval`, `sret`, `inreg`, `nest`, and
`swifterror` leave the boundary generic (x86 selection then places `byval`
memory and returns `sret` pointers itself, doc/x86_isel.md), as do variadics and non-C calling
conventions. Direct calls combine call-site and declaration attributes.

Planning and materialization remain separate inspection points. No SSA
rewrite may replace calls between them without rebuilding the plan; a stale
call entry is diagnosed. `ABIPlan.materialized` means the pass ran, while
`entry_materialized`, `returns_materialized`, and each call plan's
`materialized` flag record the actual converted boundaries.

`isel/legalize.py:legalize_scalar_types()` asks the target for integer and
pointer carrier widths, using the owning MIR module's `DataLayout` for pointers.
`LegalizedScalarType(source_type, carrier_bits)` retains the logical integer
or pointer type, including a pointer's address space. The MIR printer spells
an i5 in a 32-bit carrier as `:i32<i5>` and a pointer in a 64-bit carrier as
`:i64<ptr>`. Native-width integers print simply as `:i32` or `:i64`, which is
why the unlegalized types before this pass print as `:llvm<i32>`.
For integers, only the low source-width bits are meaningful; higher carrier
bits are unspecified. Consumers extend when they need those bits. This
changes SSA values, including block arguments and edge destinations,
together. It does not change an operation's source-type meaning.

The initial x86 policy in `x86/isel/legalize.py` uses 32 bits for integer source
widths up to 32, and 64 bits for widths up to 64. It gives address-space-zero
pointers a 64-bit carrier when the data layout specifies 64-bit pointers.
Pointer carrier widths are independent of GEP index widths. Unsupported
integer widths and pointer representations remain unchanged for later rules.
The base policy leaves pointers unchanged; targets opt in through
`pointer_carrier_bits()`.

Integer constants are `I_IConst` from the transfer on; type legalization
only gives their results a carrier. Their `IConstProperties` hold the
parser-normalized signed integer (i1 remains 0 or 1), with no LLVM payload;
the result retains its logical and carrier type. Selection must materialize
that signed value in the carrier, since extension proofs rely on it. Masks
introduced by legalization also use `I_IConst`. An integer wider than any
carrier keeps its `LLVMValueType` (`lower_wide_integers` splits such values
before), and aggregate or constant-expression payloads remain opaque.

Floating-point constants are `I_FConst` from the transfer on, whose
`FConstProperties` retain the exact encoding. Their value type stays
`LLVMValueType`: choosing a materialization does not change the
floating-point representation. A target adds an `I_FConst` rule to its
policy's rules. A rule that changes the opcode hands the operation on to the
rules of the new one, so a constant x86 turns into an `I_Load` reaches the
load rule in the same visit. Remaining legal constants are left for selection;
x86 expands nonzero `float` and `double` encodings into ordinary `I_Load`
operations and selects an `x86_fp80` one as its bits. Negative zero,
infinities and NaN payloads keep their exact bits.

Pool entries belong to `MIFunction.constant_pool`, not to the source LLVM module.
An address uses an ordinary `I_Global` with a legalized pointer result; a load
uses ARBITRARY incoming state and leaves its outgoing state unused.
Selection preserves the MIR pool. The x86
materialization policy and load folding are described in `doc/x86_isel.md`.

Null pointers with a legalized scalar type also become `I_IConst(0)`;
their result retains its logical pointer type and address space. Scalar
`I_UndefValue` and `I_PoisonValue` become `ARBITRARY` once their result type
is legalized. These definitions have no register class until selection.
Unsupported types keep their original operations. A freeze consuming an
arbitrary value must still choose stable bits.

A constant that simplification creates after legalization goes through the
same rules, one operation at a time (`legalize_operation()`,
doc/generic_simplify.md). `legalize_type()` supplies carrier types for
aggregate members exposed during selection.

The operation legalizers are rewrite rules (isel/rewrite.py), exported as
`R_LEGALIZE_*` constants: null pointers, undef/poison, the binary
operations, comparisons, loads and stores, together
`SCALAR_LEGALIZATION_RULES`. `ScalarLegalizationPolicy` builds its registry
from the rules it is given, by default those; x86's policy adds
`R_POOL_FLOAT_CONSTANTS` (`X86_SCALAR_RULES`), which loads a float or
double constant from the function's constant pool (isel/pool_entries.py)
unless the policy's `float_immediate()` selects it directly, and a policy that wants a
rule of its own ahead of or instead of a generic one passes that list. The
rules take a `ScalarLegalizationContext`, the function with the policy whose
width choices they ask, and `legalize_scalar_operations()` is one scan of
`apply_rewrites()`; each rule asserts its required operand and result shape.

`legalize_scalar_operations()` handles constants and integer add, subtract,
multiply, AND, OR, and XOR at narrow and native widths. Each handled operation
gets explicit width properties. These operations preserve the low source bits
without result masking; poison-producing flags such as `nsw`/`nuw` are dropped
as a valid refinement. A native-width integer compare
can use 8, 16, 32, or 64 bits even when its values live in wider carriers.
Odd-width comparisons use the carrier width, inserting sign or zero extension
as required by the predicate. A local proof avoids constructing an extension
for constants, mask results, and matching incoming ABI guarantees. This is not
yet a general instruction simplifier.

Integer loads and stores use the target's native memory widths independently
of their value carrier. Thus an i5 load or store accesses one byte; an i5
store masks its value before writing. An i24 access needs three bytes and
remains generic for a later splitting rule. The preceding wide-integer pass
already splits non-atomic i128 accesses. Atomic odd-width accesses are
rejected. The load/store state edges stay on the original operation.
Other operations and flags remain generic until rules can preserve their
meaning.

`materialize_x86_abi()` handles the first register-only scalar subset. Entry
arguments and call results carry fixed-register result constraints alongside
their semantic types. Call argument operands carry fixed-register operand
constraints; exit block arguments constrain the values on return edges. The
original SSA values and call state operands/results stay in place. Selection
copies these constraints to machine MIR, where allocation handles any required
moves at constrained uses. Stack arguments, variadics, invokes, `musttail` calls,
aggregates, and special calling conventions stay generic. The call operation
is not yet a selected x86 instruction; its ABI plan retains clobbers for later
selection. A `tail` or `notail` marker is a hint and changes
nothing here: such a call extends its arguments like any other.

ABI planning also records parameter, call, and return `signext`/`zeroext`
requirements. Materialization inserts required extensions before outgoing call
arguments and returns. Entry argument and call result types retain incoming
extension guarantees through scalar type legalization. The x86 policy
extends narrow arguments to 32 bits for this contract. Results follow
LLVM's x86 `getTypeForExtReturn`: outside Darwin the ABI does not extend
`i8` and `i16` results, whatever the attribute says, and an `i1` result
only to 8 bits, so a caller relies on no more, and a function extends
its result no further either, as llc does. A returned comparison, or its
zero- or sign-extension to `i8`, is its `setcc` byte, negated for the sign,
with the bits above AL left as they are (`_returned_condition_byte()` in
`x86/isel/__init__.py`); an `i16` result of one is extended to its 16 bits.
fastcc boundaries follow the same rules, as LLVM's CC_X86_64 assigns them as
C ones. Darwin
extends `i8` and `i16` results to 32 bits for code that relies on clang's
old behaviour, and so do we there (`is_darwin()` in `llvm_ir/target.py`). ABI materialization runs
before operation legalization so those guarantees can avoid redundant
extensions in comparisons. No import/export marker operations are needed.

The passes are separate stop points for inspecting MIR. Their current
legality is deliberately partial; target selection must check for remaining
generic operations and unsupported types before scheduling or emission.

Every block starts with a `StateType` argument. The transfer uses
`isel/state.py:compute_state_plan()` to wire effects. Ordinary non-atomic,
non-volatile loads can share their incoming state; their state results join
before the next ordered effect or block exit. `--serial-state` keeps loads
strictly ordered. Stores, atomic operations, fences, `va_arg`, and effects
without a specific proof remain ordered. Each outgoing edge carries the
final state to its destination's state argument; returns carry it to the
ABI exit, with return data carried only on that edge. An invoke's state
result feeds both its normal and unwind edges. Edge-less exits such as
`unreachable` and `resume` consume the final state directly. Funclet pads
are explicitly ordered, and adding an opcode mapping alone never classifies
an instruction as pure.

All the following policies are on by default and independently selectable.
`--constant-load-state` gives a load an `ARBITRARY` state input when it reads
a defined, local, non-TLS constant global without atomic or volatile access.
`--pure-call-state` does the same for
an ordinary direct call with no operand bundles whose attributes guarantee
`speculatable`, `willreturn`, `nounwind`, and `memory(none)` (or `readnone`).
LLVM gives an intrinsic its attributes by its name, replacing whatever its
declaration says when it reads a module (`Intrinsic::getAttributes()`,
applied by `UpgradeIntrinsicFunction()`), so `llvm.cttz` declared without
attributes is as free as clang's declaration. A declaration with attributes
is taken as written: clang writes what LLVM assigned. An intrinsic declared
without any, as hand-written tests do, takes them from a table generated
from LLVM's `Intrinsics.td` with the x86 tables (`llvm_ir/intrinsics.py`,
loaded only then), for the target-independent and x86 intrinsics; it
resolves overloaded names (`llvm.cttz.i32`) as
`Intrinsic::lookupIntrinsicID()` does, and a name it does not know keeps
the declaration's attributes. The parsed declaration is left as written.
`--llvm-intrinsic-attributes` makes the parser do what LLVM's reader does
instead: every intrinsic declaration the table knows gets its attributes in
place of those it was written with, also where they were wrong.
These operations keep a state result, but the result does not enter the
ordered chain. Their state inputs let later placement and scheduling treat
them as independent. Arbitrary pointer loads and calls with only `readnone`
are still ordered; `!invariant.load` alone does not establish that a load is
safe to execute on another path. Each switch has a `--no-...` form and can
be set independently in `CGContext` or `llvm2mir()`.

`--safe-div-state` detaches scalar integer division
or remainder with a constant nonzero divisor, or unsigned division/remainder
with a divisor formed by OR-ing a nonzero constant mask, uses `ARBITRARY`
state and produces no state result. Signed division/remainder also has the
`INT_MIN / -1` overflow case, so a divisor of `-1` qualifies only with a
constant dividend that is not `INT_MIN`. Unproved operations stay on the
ordered state chain. This is a local proof; it does not yet use ranges or
control-flow facts.

`--fixed-alloca-state` leaves a constant-size alloca in the entry block without
a state operand or result; dynamic and non-entry allocas stay ordered.
`--transparent-intrinsics` does likewise for direct, void, bundle-free
`llvm.assume` and `llvm.dbg.*` calls. Their generic
operations and data operands remain available to later passes.
Lifetime intrinsic calls are validated during LLVM-to-MIR transfer, before
state planning and scalar type legalization, regardless of the transparency
policy. Both the pointer-only and older constant-i64-size-plus-pointer forms
are accepted. Lifetime calls stay on the ordered state chain: whole-object
markers for fixed allocas become dependency-only x86 pseudos, allowing stack
contents reconstruction to cut off old contents at a lifetime boundary.
Unknown pointers, dynamic allocations and partial extents are discarded by
selection without materializing an address. Transparent markers in older MIR
captures cannot authorize reuse because they lack ordering against accesses.
See [x86_stack_coloring.md](x86_stack_coloring.md).
`--constant-load-state` also recognizes constant-offset GEPs, byte pointer
adds, and pointer bitcasts rooted at a local constant global. The load must
fit inside the global's allocated size and meet its alignment under the
module data layout; otherwise it stays on the ordinary load state group.
With a variable offset (almabench's `@kp[planet][j]`), or one that does not
fit, the load may be out of bounds on a path that skips it, so it must not
run elsewhere; but the pointer, based on the global, addresses only that
global's bytes (LLVM's `pointsToConstantMemory()` reasons the same way from
the underlying object), and nothing writes them. The same switch makes such
a load read its block's incoming state, and no join waits for its output
(`unordered` in `compute_state_plan()`): the state keeps it in its block,
while the block's stores and calls no longer order it. The coefficients
almabench loads before `sin` and `cos` then fold into the arithmetic after
the calls instead of being spilled across them. A load that an ordered
effect other than a pure call reads stays in the chain, since selection
folds a load into such an effect only along it: Misc/evalloop's computed
goto after a call would otherwise load its target into a register before
`jmpq *%rax` instead of jumping through the table operand.
`--parallel-read-calls` lets direct, bundle-free calls marked
`speculatable`, `willreturn`, `nounwind`, `nosync`, and `memory(read)` (or
`readonly`) share the incoming state with ordinary loads. Their state results
join before the next ordered effect. `--serial-state` disables this grouping
along with parallel loads.

## Dynamic stack

`isel/dynamic_stack.py` normalizes dynamic allocations to 64-bit byte
counts rounded to a 16-byte stack boundary. An over-aligned entry
allocation can also use this path. A target allocating stack arguments
per call supplies their size to `save_stack_around_invokes()`. Save the
stack pointer before such an invoke and restore it on a private normal
edge and in its landing pad. A dispatch edge needs no restore because a
non-local jump restores the stack pointer itself.

The target selects stack reads and writes in state order and records
them by source operation. `thread_stack_pointer()` connects those
accesses in SSA form across the selected CFG, from the fixed entry
register to the exit argument. The state chain orders a restore after
uses of the storage it releases.

## Generic MIR to target MIR

Before selection, `sink_guarded_loads()` moves ordinary reads at fixed global
addresses needed only on one side of a guard into that successor. Dynamic
bases and indices stay in place until a profitability model accounts for
carrying them through the guard. It requires a unique incoming edge,
dominance of every data use, and unchanged bytes through the source's remaining
effects. The shared memory-disambiguation query supplies that last proof; the
pass rewires the destination's read/ordered-effect frontier explicitly. It
never speculates a read onto an additional path or moves it into a nested loop.
See [guarded reads](placement.md#guarded-reads) for the execution and state rules.

`x86_select_instructions(MIFunction, policy)` consumes the generic MIR after
legalization and ABI materialization. It returns a separate, unscheduled MIR
function containing selected instructions and register constraints. It no
longer accepts an LLVM function. `x86/isel/lowering.py:lower_to_x86()` is a
convenience pipeline for clients starting with LLVM; `cg_test.py` runs the
same phases separately for verification, printing, and stop points.

Rules receive native MIR `Operation` objects. Nested patterns test the defining
operation's name and read its SSA operands; uses are the actual `OpOperand`
and `BlockEdgeOperand` objects. Block parameters and CFG edges are consumed
directly. Selection maps source SSA results to output values, and source
operations to output states. No graph, instruction, parameter, or use views
are created. Rule arguments and matched loads/stores use `Operation`; SSA
operands and computed values use `Value`. Data worklist entries contain only
MIR values, and state/terminator entries contain MIR operations. Forwarding
refers to a MIR value, including the exact state result when forwarding state;
LLVM payloads never enter the queues.

`isel/matchers.py` shares small opcode, logical-type, and constant-payload
queries on MIR values and operations. Rules with an `Operation` compare its
`name` directly; `matches()` is only for SSA values, whose definition may be
an operation result or a block argument. Payload, type, constant-bit, mask, and
single-input queries take SSA values only. `data_inputs()` takes an operation
and returns its non-state operands. Operation callers pass explicit data results
to value queries; void calls use their function type for the return type.
`isel/generic_build.py` owns construction helpers;
`isel/rewrite_utils.py` edits existing operations. Their operands are MIR
values: an LLVM constant becomes one through its definition, which `build_constant()` and the builders of
the native constants make. Opaque LLVM constants/globals
and retained non-SSA attributes remain frontend payloads; their instruction
operands and use lists are never the selection graph. Expansions build native generic operations in the input CFG
before selection, so ordinary legalization and ABI planning see their results.
Because input and output both contain MIR values, paths accepting either check
which function owns a value before deciding whether it needs selection.

`mir/mistate.py` finds an operation's state edges: `state_operand()`,
`input_state()` and `state_result()` require exactly one, and
`optional_input_state()` also accepts a pure operation. `isel/mir_state.py`
reads explicit state operands, block state arguments, and edge state values. Selection materializes existing `StateJoin` nodes and
maps effect outputs onto selected state results. It does not infer an order
from the old LLVM instruction list. Load contraction walks the actual MIR
data/state dependencies and refuses a contraction that would introduce a cycle.

The x86 value and state rules dispatch through dictionaries keyed by generic
`OperationName`. Register import/export operations forward the current MIR
value, including extensions inserted by ABI materialization; returns consume
the value on the ABI exit edge. Unsupported demanded operations raise an
opcode-specific diagnostic. Output verification still checks constraints,
state flow, CFG structure, and dominance before the next machine pass.

Generic rewriting expands `llvm.load.relative.iN` in `isel/relative_loads.py`:
sign-extend or truncate the byte index to the pointer index width, load a signed
i32 displacement with alignment four, and add it to the original base pointer.
The suffix gives the index width, not the displacement width. The new load
takes the original call's state input and replaces its state result, preserving
ordering without editing LLVM IR. This runs before scalar legalization, so the
result uses ordinary pointer-add and load selection.

This is an ongoing migration. Native scalar, floating-point, vector, call,
switch, and exception rule families have been ported, but their full coverage
has not been restored. Vector scalarization and wide vector memory splitting
now run as a MIR phase, as does bounded memory intrinsic expansion. Loop
strength reduction remains an explicit LLVM preparation pass before transfer. Store merging and floating-point negation propagation now operate
on generic MIR as well; opaque constant GEPs expand before scalar legalization.
Selection removes unused internal block arguments (including unused aggregate
fields) and drops pool entries whose users were absorbed into instructions.
Entry/exit interfaces and state arguments are preserved.

The sections below retain the earlier algorithms as migration background.
The active LLVM preparation runs only scalar GEP expansion for loops and
strength reduction; the other preparation steps described below are legacy.

## Before and after

A target's selector first runs `isel_preparation()` (`isel/preparation.py`),
the one transformation on the LLVM input: every `getelementptr` becomes a
chain of `PtrAdd` byte offsets, so that address matching has one shape to deal
with, and loop counters whose exit test reads the old value get their update
rotated to the top of the loop, and loops that exit at `i == n` and compute
`n - i` count down to zero instead (`doc/induction.md`). A target can supply
a policy for general loop strength reduction. Conditional computations are
exposed by the generic MIR select-lowering pass. A target with signed
multiply-add forms can form `g.fma` from `llvm.fmuladd` or `llvm.fma` once
the target can select a fused instruction. The sign rewrite starts at `g.fma`
and follows products and splats to signs that the fused operation can absorb
(`isel/fma_negation.py`). Every use of a changed product or splat must reach an
absorbable operand. Independently observed values retain their sign. The
transform preserves the original rounding points without reassociating
arithmetic. Such a target can also form `g.fma` from an `fmul` and the `fadd`
or `fsub` that reads it, where both carry `contract`
(`isel/contraction.py`, which has the conditions). That rounds once instead
of twice, and it takes the target's latencies: a sum whose addend goes around
a loop is slower fused where a fused operation takes longer than an addition.
After that, chains of sums or products with `reassoc` and `nsz` can be
balanced into trees by the same latencies (`isel/sum_trees.py`).
Targets may run fixed-vector scalarization before this
preparation so vector GEPs become
ordinary scalar GEPs. Selection itself never changes the LLVM function.


After selection come the target's combine pass, critical edge splitting,
code placement (`doc/placement.md`) with CSE inside it (`doc/cse.md`),
scheduling, register allocation, frame layout and emission, which
includes block layout (`doc/block_layout.md`). Every pass, or merged run of
small passes (`doc/passes.md`), is followed by the MIR verifier.

## Select diamonds

`isel/lower_selects.py:lower_selects()` works on unscheduled generic MIR,
after generic expansion and before ABI materialization and scalar legalization.
`x86/isel/lower_selects.py` supplies the profitability policy and exposes the
`lower_x86_selects` pass. The default budgets allow 32 diamonds per function
and 32 operations per arm. Existing protected arms count against the budget
when the pass runs again. `--no-select-diamonds` disables it.

The pass follows operands to find each arm's exclusive arithmetic slice.
An operation moves only when all its uses belong to that arm. Dependencies
shared between arms, loads, calls, integer division and other stateful or
unsupported operations remain unconditional. Ordinary unconstrained floating
point arithmetic may move under LLVM's default floating-point environment.
The target prefers scalar FP recurrence updates, division, and larger arms;
small expressions and FP comparisons keep their branchless patterns.

A select its profile predicts becomes a branch whatever its arms compute,
empty slices included, as CodeGenPrepare forms one
(`isFormingBranchFromSelectProfitable()`): its own `!prof` weights
(`SelectProperties.profiled`; `__builtin_expect` leaves them too) give one
side more than `SelectLoweringPolicy.predictable_percent` of their sum,
LLVM's `-predictable-branch-threshold` of 99. A predicted branch takes the
selected value off the path of the condition and of the arm not taken,
which a conditional move waits for. Probabilities the static heuristics
made of the condition do not count, nor does a select of `i1`, which is a
logical operation of two conditions. These selects have a budget of their
own, `max_predictable`, 256 per function. With two empty slices the rare
arm gets an empty block, so that the two edges of the branch do not join
the same pair of blocks.

With `SelectLoweringPolicy.load_arms`, which x86 sets, a select whose arm
is a load that nothing else reads becomes a branch as well, with the load
moved into that arm; it shares the `max_predictable` budget. This is what
LLVM's X86CmovConverter does with a CMOV that folded such a load
(`x86-cmov-converter-force-mem-operand`, in every block): a conditional move
waits for the load on both paths, and the load runs where its value is not
wanted. libstdc++'s `push_back` shows the cost: after SimplifyCFG,
`capacity()` reads the heap capacity, which shares its word with the local
buffer, even for a local string, where the read waits for the byte stores
of the previous call that it cannot be forwarded from. The load must be
neither volatile nor atomic, in the select's block, and its state passed on
only to what goes behind the merge: directly, through state joins of the
block or over its edges. In front of the branch, the uses of its state then
take its input state; in the arm, it reads the arm's state, after everything
in front of the branch that it was ordered after or independent of, and the
arm passes its state on. An `!unpredictable` select keeps its conditional
move here too, and so does a select that reads or feeds another select: a
chain of them, such as the scalarized extraction of a vector's last active
lane, would become a branch per lane.

With `SelectLoweringPolicy.siblings`, a diamond takes the block's other
selects on the same condition value along as further arguments of its
merge, where the policy accepts them (x86: `float` and `double` results):
each arm edge passes that select's arm value. Once the branch has resolved
the condition, the other selects need no conditional move: on x86 an FP
select that stays branchless moves both arms to general registers and back.
Their arm values stay in front of the branch, as what a slice computes has
no other reader, and their readers go behind the merge with the select's
(`_dependent_operations()`). A sibling that reads or feeds another select,
or that the select or its slices read, stays a select, and so does an
`!unpredictable` one; the condition is frozen once. With `load_arms`, a
select with an arm that is a load only it reads waits for a branch of its
own, which moves the load into the arm: taken along, the load would run
in front of the branch on every path. One cell of a
lattice-Boltzmann loop has its divide on such a branch and two more FP
selects on the same condition, which then ride on the edges.

Splitting follows SSA users. Every operation in the block that depends on the
select result moves to a merge block, together with the original terminator
and outgoing edges. Independent stateful operations following the select also
move there, with their users: they remain unconditional on both paths. The
select's input definitions stay in the prefix even if unscheduled storage
order places them later. State-only pseudos follow their dependencies. A merge argument replaces the
select result. This preserves repeated successor edges and loop backedges
without reconstructing predecessor maps. Jump tables move with their dispatch
terminator and ordered successor edges. State dependencies crossing the split
join before the branch and pass through the arm and merge state arguments.
A read of the arbitrary state stays one: it is ordered after nothing, and a
division by a constant, which reads it, writes no state that a real one
would need (zstd's `ZSTD_estimateCCtxSize_usingCCtxParams_internal` with a
profile).
Keeping suffix loads behind the diamond avoids extending their result
lifetimes across the comparison and branch. The list traversal in
`test/x86/schedule/macro_fusion.ll` can compare the current node, conditionally
update its sum, and then advance the pointer in place. Dependencies between
parallel prefix loads remain intact.

The branch condition is frozen unless it is already a freeze. A poison select
result may be unobserved; branching directly on poison would introduce immediate
undefined behavior. Constant conditions, vector selects, identical arms, unused
selects and `!unpredictable` selects do not form diamonds. Branch weights and
debug metadata are retained as provenance without editing the LLVM graph.

Every arm that computes something gets `MIBlockProperties.no_edge_hoist`. Selection copies
this property to x86 MIR, and the MIR reader/printer retain it. Placement can
sink exclusive work into the arm, but edge-move hoisting must not speculate
that work again. An empty arm branches directly to the merge, making a triangle.

## Branches and selects on an and/or

A condition that combines two comparisons need not be computed as a value:
`isel/branch_conditions.py` uses its parts one at a time, as LLVM does
during instruction selection. Both rewrites run on unscheduled generic MIR
right after the select diamonds, the way LLVM's SelectionDAG work follows
CodeGenPrepare (`x86/isel/branch_conditions.py:split_x86_conditions()`),
and accept `I_And`/`I_Or` of `i1` as well as their logical forms,
`select a, b, false` and `select a, true, b`.

- **Selects:** `select (and c1, c2), x, y` becomes
  `select c1, (select c2, x, y), y`, and `select (or c1, c2), x, y` becomes
  `select c1, x, (select c2, x, y)`, when the condition has no other use
  and the result is a scalar integer, pointer, `float` or `double`. That is
  DAGCombiner's normalization to select sequences, which x86 wants without
  CCMP: two compares and two conditional moves instead of two `setcc`, their
  combination and a test.
  The select's probabilities split as a branch's do (below): the outer
  select, now on `c1`, gets the share of the first part, the inner one on
  `c2` that of the second, and both keep the `profiled` mark. Otherwise the
  outer select would keep the probabilities of the whole condition for
  `c1` alone, and the inner one would have none.
  It is a rewrite rule, `R_SELECT_CONDITION_CHAIN`, keyed on `I_Select`:
  a select it splits keeps splitting while its new condition is an and/or,
  and so does each inner select it makes, which the scan would not visit
  because they are inserted in front of it. One scan therefore suffices,
  and x86 runs it alone, before splitting branches.
- **Branches:** a conditional branch on an and/or with no other use gets
  one branch per part (SelectionDAGBuilder::FindMergedConditions()). The
  parts branch in order, each after the first in a new block: an `and`
  leaves for its false destination at the first false part, an `or` for its
  true destination at the first true one. A tree of one kind flattens into
  all its parts; a part is a value of the block itself, a function argument,
  a constant, or a comparison defined in a dominating block. LLVM first
  clones cross-block comparisons into their users in
  `CodeGenPrepare::sinkCmpExpression()`, then requires local parts in
  `FindMergedConditions()`. Our SSA selector can consume the comparison
  directly and the scheduler repairs its flags locally. Applying LLVM's
  same-block restriction without that preparation would leave shared
  comparisons materialized as booleans. A part that is a comparison nothing else
  uses moves into the block that tests it; code placement sinks what only
  it needs after it. Each new block has a state argument of its own. The
  edge only the last part takes moves to the last new block; each new block
  gets a copy of the edge the parts leave by, with its own state.
- **When to keep the parts together**, as a target's policy
  (`BranchSplitPolicy`) decides like LLVM's
  getJumpConditionMergingParams() and shouldKeepJumpConditionsTogether():
  - Whatever only the right-hand part needs, and nothing else uses, costs
    its latency. MIR-only state uses are not independent data uses: counting
    them would incorrectly remove every state-threaded load from the cost.
    Like LLVM, which walks phi operands, the walk continues
    from a block argument to its incoming values. Up to a budget, computing it is cheaper than a branch
    around it, and the combined condition stays.
  - Where the branch probably needs only the first part, it always
    splits: an `and` whose true edge is hot, an `or` whose false edge is.
    Hot edges come from LLVM's static heuristics: staying in a loop rather
    than leaving it, and not going where only `unreachable` follows.
  - `!unpredictable` branches and `extractelement`s of one vector stay
    combined, as do two comparisons of the same values, `x == null & y ==
    null` and `x != null | y != null`, which fold into one comparison
    (ShouldEmitAsBranches()).
- **Freezes:** each new branch tests its part frozen, unless the part is
  known to be defined (`g.known_defined()`: a constant, a freeze, a
  `noundef` argument or call result). A branch on undef or poison is
  undefined, and the combined condition can be defined where a part is
  not: `and undef, false` is false, as is the logical
  `select undef, false, false`, but a branch on the undef part alone is
  undefined. combinespec's split-logical-condition family requires the
  freezes for this reason. Machine code would not mind, since the branch
  tests whatever bits the register holds, and no pass after the split folds
  a branch on undef. But generic MIR keeps LLVM's semantics up to selection
  ("Poison in generic MIR"), and the freezes cost nothing: selection drops
  them and branches on a comparison's flags through a single-use freeze.
  LLVM's FindMergedConditions() splits in SelectionDAG, below LLVM IR, and
  freezes nothing. The select chain needs no freeze: with an undef or
  poison part it chooses between arms the combined condition could choose
  as well, or is poison where the source select was too.
- A kept `select i1 a, b, false` is selected as `and` of the two booleans,
  `select i1 a, true, b` as `or`: they differ only in poison, which machine
  code does not have.

Left: `!prof` branch weights and LLVM's other probability heuristics (cold
calls, pointer and zero comparisons) for hot edges; inverting a part behind
a `not`, which FindMergedConditions() looks through; probabilities for the
new edges.

## GEP preparation

`isel_preparation()` lowers scalar, fixed-layout `getelementptr` instructions to a
chain of `PtrAdd`s (`llvm_ir/instructions.py`): exactly two operands, a
pointer and an integer byte offset of the address space's index width, with
the base's type and the semantics of an unflagged `getelementptr i8` — not
integer addition on the pointer, so a narrower index width leaves the higher
pointer bits alone. There is no element type and no implicit scale. A
`PtrAdd` prints as `getelementptr i8`; reading that back gives a GEP, and
preparing again gives the same `PtrAdd`, as the pass is idempotent. The LLVM
preparation runs before strength reduction in loops. The normal pipeline
also lowers GEPs in `rewrite_generic_mir()`, after LLVM-to-MIR transfer and
constant-expression expansion. Both use `decompose_gep()` and the same data
layout, target defaults included.

The normal form, after LLVM's `emitGEPOffset` and `collectOffset`:

- The source type is walked once. The first index steps by its allocation
  size, later array indices by the element's allocation size, vector indices
  by the tightly packed element store size (`getSequentialElementStride`);
  struct indices add the field offset. Non-byte-addressable vector elements
  are refused. All sizes come from `DataLayout`.
- Each sequential index is sign-extended or truncated to the index width
  before it is multiplied by its stride, and the arithmetic wraps there.
  Constants fold, zero strides drop out, and a zero offset uses the base.
- One `PtrAdd` per variable term, in index order, then one for the combined
  constant. Existing pointer chains and shared values stay; the arithmetic
  producing an original index is not reassociated or widened, so an i32 add
  still wraps at i32 before its extension. The exception is a constant
  added to an index (`_peel_constant()`), which joins the combined constant
  as LLVM's SeparateConstOffsetFromGEP moves it: `sext(x +nsw c)` is
  `sext(x) + c`, as is a narrower index the GEP extends itself, since the
  `nsw` add does not wrap; an index of the full width may wrap like the
  address. Address matching then puts the constant in the displacement:
  Prolangs-C++/life reads `grid[row - 1][col - 1]` as
  `-328(%rax,%rcx,8)`, the loads of `row` and `col` folded into `movslq`,
  where it decremented both. The scaling multiplication of such a term
  loses its flags, which held for the index with its constant. In a
  function with loops, `lower_geps()` has already made `PtrAdd`s of the
  GEPs before strength reduction, and `_peel_ptradd_offset()` does the same
  for a `PtrAdd` whose index is `sext(x +nsw c)`, scaled or not: gobmk's
  neighbour squares `board[pos + 20]` become `20(%rax,%rdi)` with one
  `movslq` of `pos`, where each had a `lea` and a `movslq` of its own. A
  sum with other readers stays for them.
- `inbounds`/`nusw` and `nuw` become `nsw` and `nuw` on the multiplication
  that scales an index, which strength reduction relies on as SCEV does; the
  `PtrAdd`s and other new arithmetic are unflagged.

`getelementptr [33 x i32], ptr %p, i32 %row, i32 %col` becomes

```llvm
%row64 = sext i32 %row to i64
%col64 = sext i32 %col to i64
%row_bytes = mul i64 %row64, 132
%col_bytes = mul i64 %col64, 4
%row_ptr = getelementptr i8, ptr %p, i64 %row_bytes
%result = getelementptr i8, ptr %row_ptr, i64 %col_bytes
```

The chain exposes common intermediate addresses to CSE and strength
reduction, and the address matcher still folds a single-use chain into one
address. GEP constant expressions become `PtrAddConstantExpr`s, recursively,
and stay constants, also on phi edges, when their indices are literal
integers. Symbolic indices, such as a `ptrtoint` of a global or a difference
of symbol addresses, keep the typed GEP constant expression during LLVM
preparation: LLVM constant expressions cannot spell the required sign
extension and multiplication. `lower_x86_mir()` exposes these as ordinary
MIR GEPs and expands their index expressions; the generic GEP rewrite then
applies the same casts and scales as for instruction indices. Constant
graphs are copied, so shared users and global initializers stay unchanged.

For integral pointers whose index width is smaller than their representation,
the generic rewrite expands `PtrAdd` into integer operations: retain the
base's high bits, add the offset to its low bits at index width, zero-extend
that result and join the two disjoint parts. This implements LLVM's
[GEP wrapping semantics](https://llvm.org/docs/LangRef.html#getelementptr-instruction)
without letting an address-mode fold carry or borrow into the upper bits.
The final pointer keeps its address space, including a segment's. Non-integral
pointer representations are left for a target-specific lowering. The x86
strength-reduction wrapper skips narrow-index layouts until recurrence
analysis and expansion stop assuming full 64-bit pointer sums.

Upstream LLVM points the same way: InstCombine splits GEPs with several
non-zero offsets
([#151333](https://github.com/llvm/llvm-project/pull/151333)) and turns
source element types into byte arrays
([#180745](https://github.com/llvm/llvm-project/pull/180745)), and
`IRBuilder::CreatePtrAdd` builds an i8 GEP. Preparation goes further and
always makes the scale arithmetic. LLVM's SelectionDAG and GlobalISel still
take general GEPs; the explicit normal form is this project's choice.

## Generic operation names

Generic MIR opcodes use `MIOperationName` with `asmstring=None`: a pseudo
instruction must be lowered, rewritten or removed before emission. A target
emitter may explicitly implement an expansion, and `NO_CODE` operations are
removed from the emitted stream. An empty assembly string is a valid empty
template; it is not the sentinel for missing lowering.

Generic opcodes retain semantic operands. Their property type defaults to
empty `MIOperationProperties`; opcodes that need semantic properties declare
their schema explicitly. Integer and floating constants use `IConstProperties` and
`FConstProperties`. Other constant/global/metadata payloads use
`LLVMSourceProperties`. Undef/poison use empty `MIOperationProperties` with
no semantic payload. All property classes derive from `MIOperationProperties`,
which owns operand constraints. Successor probabilities belong to
`MIBlockProperties` instead. Opcode construction checks property-class
inheritance, and the verifier checks each operation's property type.
They do not acquire the `MI_OPERATION` trait, which marks operations whose
operand constraints and fixed register/state specs are enforced.
Parsing and selection distinguish those roles by the trait, rather than the
Python opcode class.

## Operations without semantic properties

Operations whose meaning is entirely in their operands, result types and CFG
edges use plain `MIOperationProperties`. It holds only machine operand
constraints, independently allocated for each operation; it has no attribute
dictionary or origin chain. This covers:

- `return`, `unreachable`, `jump_table`, and `indirect_br`;
- `bit_test`, `bswap`, `ptr_add`, `join_integers`, `umul_high`,
  `smul_high`, `add_carry`, and `sub_borrow`;
- `extract_element`, `insert_element`, and `shuffle_vector` (including its
  mask operand);
- `freeze` and `va_arg`;
- `resume`, `catch_pad`, `cleanup_pad`, `catch_ret`, and `cleanup_ret`.

Builders and the MIR parser reject semantic attributes for these operations.
Rewriting a call or another operation into one of them drops the source's
properties. In particular, `freeze` carries no call signature or instruction
flags, and `ptr_add` is an unflagged byte offset rather than a GEP with wrap
promises. Jump tables and successor probabilities remain block properties.

Having no instruction flags does not always mean having no properties:
aggregate extraction/insertion and `extract_integer` need indices, and
exception handlers can need clause or unwind information. Their typed schemas
are described below. Every generic opcode now declares either a typed semantic
record or the empty common machine record.

## Debug record properties

`dbg_record` uses `DbgRecordProperties`, with a required nonempty `kind` string
such as `dbg_value`, `dbg_declare`, `dbg_label` or `dbg_assign`. This is the
frontend record name, including names added by newer LLVM versions. Metadata
arguments stay in SSA operands, represented by `metadata_as_value` definitions.
Their existing opaque payload and MIR-placeholder behavior is unchanged.
The record kind prints as `kind="..."` and is checked by the MIR verifier.

All generic operations now have declared property schemas. Builders use each
opcode's constructor directly, reject unknown fields and opcodes with no
declared schema, and typed records contain no
attribute dictionary, source link or opcode provenance tag. Rebuilding the same
opcode copies its semantic fields into a fresh record; other operations require
their own fields. Read fields through `op.props(PropertiesType)`; the verifier
checks that each record matches its opcode. Semantic cross-record queries such
as `g.range_bounds(operation)` have explicit result types and inspect the
record classes carrying that fact. There is no arbitrary string-key reader.
Opaque constant/global/metadata payloads remain in `LLVMSourceProperties`.

## Branch, aggregate and exception properties

`br` and `switch` use `BranchProperties`, containing only the boolean
`unpredictable` hint. Conditions, switch case values and destinations remain
SSA operands and CFG edges; successor probabilities remain on
`MIBlockProperties`. Branch splitting copies hints through the typed builder,
without linking the new branch to the old operation's properties. A branch
emitted for another opcode starts with its own defaults.

`extract_value`, `insert_value` and `extract_integer` share
`IndicesProperties`. Its required `indices` tuple is a nonempty path of
nonnegative integer indices. Aggregate operations can have nested paths;
integer extraction uses exactly one limb index. `split_aggregates()`
(isel/aggregates.py, whose docstring describes it) leaves structs and arrays
only at calls, returns and landing pads. Rebuilding the same opcode
copies its path, while creating a different opcode requires an explicit path.
The existing `indices=(...)` MIR spelling is unchanged.

A `landingpad` has no operation. Transfer gives each invoke that unwinds to
one a landing-pad block of its own, between the invoke and the IR's landing
block:

```
    %2:llvm<{ ptr, i32 }> = g.arbitrary [state]
    %7:state = g.invoke [function_type=llvm<"void (i32)">] %f, %x, %0
    > ^done %7
    > ^lpad.pad %7, %2
  ^lpad.pad(%8:state, %9:llvm<{ ptr, i32 }>) landing_pad(catch @_ZTIi):
    g.br
    > ^lpad %8, %9
  ^lpad(%10:state, %lp:llvm<{ ptr, i32 }>):
```

The pad is where the unwinder lands. Its block property says so and holds
what the `landingpad` catches, by symbol (`LandingPadActions` in
mir/exceptions.py): the clauses in their order and the cleanup flag. Its
arguments are the state and the exception value, which the unwinder sets:
the invoke's edge passes an ARBITRARY value, which stands for nothing the
invoke computes, and nothing may replace the argument by it. The pad jumps
on to the landing block with the phi inputs of the invoke's edge and the
exception value, which that block takes as arguments like any other; several
invokes share it, each through its pad. Selection binds the pad arguments to
the target's exception and selector registers. The shared rules in
`isel/exceptions.py` lower `resume` to a call to `_Unwind_Resume` and
`llvm.eh.typeid.for` to a constant. Type IDs count type infos in block
order (`exception_type_ids()`). A pad stands in front of its landing
block, so this matches the order of the `landingpad`s in LLVM.

`catch_switch` uses
`CatchSwitchProperties`, with a boolean `unwinds_to_caller` marker indicating
whether its outgoing edges have no local unwind destination. False is the
existing MIR default; the edges retain their current order and meaning.

Transfer, parsing and builders all construct these records. The verifier
checks the booleans, index tuples and LLVM clause enums, including the number
of clause operands. None of the records retains an attribute dictionary,
LLVM instruction or origin chain. Opcode declarations and verification establish
which record applies. Builders copy fields only for the same opcode, so indices
or exception markers cannot become attributes of another instruction through
provenance.

## Select and floating negation properties

`select` uses `SelectProperties`: LLVM fast-math flag bits, a boolean
`unpredictable` hint, optional `probabilities` and `profiled`, which says
that they are the select's `!prof` weights rather than a static estimate. The probabilities describe
a future branch on the condition, with true first and false second; they stay
on the select until branch lowering transfers them to block metadata. They
are two integer numerators with denominator `2^31`. The verifier checks their
range and sum, allowing the same rounding tolerance as block probabilities.
The MIR spelling stays `probabilities=(...)`, with hexadecimal numerators.

`fneg` uses `FNegProperties`, containing its LLVM fast-math flag bits. Both
opcodes derive their allowed flags from the frontend's existing LLVM flag
table. LLVM transfer, parsing, matching, negation rewrites and select lowering
share the same records. Builders copy a record only when rebuilding the same
opcode; a new operation starts with its own flags and hints unless its
builder supplies them explicitly.

These records have no dictionary or provenance chain. In particular, a
select expanded from an intrinsic has no call-signature fields. Arbitrary
attributes are rejected by constructors and MIR parsing; lexical tests of
attribute strings, null and symbolic constants use the attribute decoder
without attaching fake fields to a real instruction.

## GEP properties

`gep` uses `GetElementPtrProperties`: a required LLVM `source_element_type`
and the boolean promises `inbounds`, `nusw` and `nuw`. The fields match the
frontend model, without a second type encoding or flag enum. The base pointer,
indices and result address space remain in SSA. `ptr_add` stays a distinct,
unflagged byte-address operation and does not acquire a GEP record.

Transfer, constant-expression expansion, builders and standalone MIR construct
the same record. `g.gep_of()` reads the typed fields when making the temporary
LLVM view used by offset planning; no original LLVM instruction is required.
Vector legalization, gather decomposition, nonnull reasoning and pointer-cast
simplification read the same properties. The record retains no dictionary or
provenance chain, and rebuilding another opcode does not inherit its promises.

MIR retains `source_element_type=llvm<...>` and boolean flag spellings. Parsing
requires the source type, and verification checks the LLVM type and boolean
promises. These checks preserve the frontend's distinction between explicit
`inbounds`, `nusw` and `nuw` fields rather than rewriting their spelling.

## Allocation properties

`alloca` uses `AllocaProperties` with a required LLVM `allocated_type`, integer
`align`, and boolean `inalloca`, `swifterror` and `dynamic_size_lowered` fields.
The count remains an SSA operand, and the result type retains the address
space. These fields use the frontend's existing LLVM type model; no type
string or original LLVM instruction is stored.

Builders and standalone MIR require the allocated type unless rebuilding the
same alloca. Dynamic stack preparation copies the record when converting an
allocation to byte sizing, preserving the old record and marking the new one
with its lowered type, alignment and state. The stack selector reads those
fields directly; unsupported allocation promises retain their diagnostics.
The MIR keys and SSA numbering are unchanged.

## Memory access properties

`load` and `store` use distinct `LoadProperties` and `StoreProperties` records,
with a shared `MemoryAccessProperties` base for `align`, `volatile`, `ordering`,
`sync_scope` and the optional legalized `memory_bits`. `ordering` reuses LLVM's
`AtomicOrdering` enum; the synchronization scope is bytes or absent. The value
and pointer types remain on SSA operands/results. Neither record retains a
dictionary or provenance chain.

Only loads carry `elementwise` and the recognized `nonnull`, `range` and
`unpredictable` value facts. Stores do not acquire load facts through a source
record. Ordinary access builders need no instruction flags or empty metadata
lists. Transfer and standalone MIR parsing construct the same schemas, and
field consumers use `op.props(LoadProperties)`, `op.props(StoreProperties)` or
the shared base where opcode dispatch already admits either.

Scalar legalization copies the access record when assigning `memory_bits`,
keeping ordering, scope, volatility and alignment without mutating shared
records. Explicit widths make repeated legalization a no-op. Wide-integer
pieces are fresh accesses with only their explicitly supplied attributes,
matching the splitter's existing rule that whole-load value facts do not
implicitly describe a piece.

An extending scalar integer load has an explicit `memory_bits` narrower than
the logical result and an `extension` of sign or zero. Access-range queries
use `memory_access_size()` with the access record; same-type value forwarding
requires the access to represent the whole value. Generic passes form an
extending load or truncating store only when the target supports the exact
access width, value type and conversion, either natively or through its core
instruction selector. The intended representation for a truncating store is
a narrower `memory_bits`, with the low bits of its input written to memory.

The generic scalar legalizer shares one extending load for compatible
extensions and narrow users, even across blocks. Its target policy supplies
the supported extension kinds and memory and result widths. X86 takes those
forms from its selector's opcode table and keeps ordinary 32-bit zeroing
loads as they are. The original address and state
dependencies stay in place. Narrow users read a truncation of the wider
result. A sign extension can also serve a `zext nneg` of the same width;
both agree on nonnegative inputs. For a negative input the extending load
still defines its low bits, which narrow users can read on any path. A
load range that excludes values with the source sign bit set also lets
plain zero and sign extensions of the same width share one load. The load
uses a concrete extension supported by the target and retains the range
with endpoints expressed at the wider width.

## Gather and atomic properties

`gather` uses `GatherProperties` from `isel/generic_ext_ops.py`: a required
address `scale` of 1, 2, 4 or 8 and `align` (zero if unspecified). Its base, vector indices, mask, pass-through
value and state are SSA operands. Gather formation constructs the record
directly and retains no intrinsic call signature or source chain. The existing
`align=..., scale=...` MIR spelling is unchanged, including explicit scale 1.

Atomic accesses share `AtomicAccessProperties`: alignment, volatility and an
optional byte-string synchronization scope. These common fields are keyword
arguments; the subclasses require their own semantic fields:

- `AtomicCmpXchgProperties` requires LLVM `AtomicOrdering` values for
  `success_ordering` and `failure_ordering`, and adds the boolean `weak` marker.
- `AtomicRMWProperties` requires `operation` and `ordering`, and adds the
  boolean `elementwise` marker. The operation is the frontend's existing LLVM
  spelling, validated against `ATOMIC_RMW_OPERATIONS`; the ordering reuses the
  LLVM enum.

`fence` has its own `FenceProperties`, containing only a required LLVM ordering
and an optional byte-string scope. It does not acquire access-specific fields
such as alignment or volatility. Loads and stores keep their existing
`MemoryAccessProperties` hierarchy, which permits non-atomic accesses and
records scalar legalization widths.

Transfer, builders and MIR text construct the same records. The verifier checks
ordering enums, RMW names, booleans, scopes, alignment and gather scales. Opcode
declarations establish which fields apply; cloning another kind cannot inherit
its weak marker, operation or addressing scale. The records have no attribute
dictionary or provenance chain. Scalarized masked accesses and memcmp expansion
also build their typed child operations without preserving a source chain.

These schemas describe the LLVM operations independently of which ones a target
selects. x86 keeps its existing atomic-width and RMW-operation restrictions and
its masked-gather policy; unsupported forms retain their current diagnostics.

## Comparison properties

`icmp` and `fcmp` use one `CompareProperties` class with a required
`pred: llvm_ir.instructions.Predicate`. This is the LLVM enum itself, also
used by the frontend and the existing MIR named constants; there is no second
predicate enum or integer encoding. Read it with
`op.props(CompareProperties).pred`. MIR keeps its `pred=$g.slt` spelling.

The opcode decides which enum members are valid. The unsigned relations
`ult`, `ugt`, `ule` and `uge` belong to both families, with the floating-point
forms meaning unordered comparisons. `fcmp` also accepts its always-true and
always-false predicates. The family sets live with `Predicate` in `llvm_ir`
and are shared by the LLVM parser and MIR verifier.

`flags` has the existing integer bitset representation: `icmp` permits
`samesign`, and `fcmp` permits fast-math flags. The MIR verifier uses LLVM's
existing allowed-flag table for both. An explicit positive `operation_bits`
records the width selected by integer comparison legalization. That pass
copies the record, preserving predicates, flags and value facts without
mutating a record another operation may share, and skips a recorded width.
The recognized `nonnull`, `range` and `unpredictable` facts remain fields.

Transfer, parsing and rewrite builders construct the record directly.
Rebuilding the same opcode copies fields with explicit overrides. Building
a different comparison requires its own predicate; a comparison's fields do
not become properties of an unrelated operation. No dictionary or source
chain is retained. Parsing requires an enum-valued predicate, and verification
rejects predicates or flags from the wrong family. Old capture inputs must
omit stale call-only fields on comparisons.

## Binary operation properties

Arithmetic, bitwise operations and shifts use one `BinOpProperties` class.
Read the fields through `op.props(BinOpProperties)`. Integer and floating-point
operations share a record shape; their opcodes determine the valid promises.
Comparisons, multi-result carry/borrow operations and flagless helpers are
not included in the binary-operation family.

`flags` stores the instruction flag bits. The MIR verifier checks the allowed
bits for each opcode, using the same `ALLOWED_FLAGS` table as the LLVM parser:

| Operations | Allowed flags |
| --- | --- |
| `add`, `sub`, `mul`, `shl` | `nuw`, `nsw` |
| `udiv`, `sdiv`, `lshr`, `ashr` | `exact` |
| `or` | `disjoint` |
| Floating-point arithmetic | Fast-math flags |
| `and`, `xor`, integer remainders | None |

The optional `operation_bits` records the legalized computation width and
prints as `bits=` when the types do not imply it. Operand/result types still
carry the semantic types. Scalar legalization builds a fresh record, preserves
`disjoint` where it applies, and drops wrap promises that would not hold above
the logical width. An explicit width makes repeated legalization a no-op.

The recognized `nonnull`, `range` and `unpredictable` value facts remain typed
fields. Transfer, parsing and builders materialize records directly, without
an attribute dictionary or provenance chain. Reconstructing the same opcode
copies its fields with explicit overrides; a different opcode starts with its
own defaults. Unrelated attributes are rejected. Dynamic-allocation sizing no
longer attaches unused cosmetic `name=` properties to arithmetic intermediates.
Binary operations in old capture inputs must also omit call-only fields such
as `function_type`.

## Cast properties

Integer, floating-point and pointer casts, including `sext_in_reg` and
`zext_in_reg` from `isel/generic_ext_ops.py`, use the shared `CastProperties`
from `isel/generic_ops.py`. Read their
fields through `op.props(CastProperties)`. The source and destination types
remain on the SSA operand and result; the properties do not duplicate them.

`flags` holds the instruction flag bits, including the integer promises
`nneg`/`nuw`/`nsw` and fast-math flags. `operation_bits` is the optional width
chosen during scalar legalization and prints as `bits=` when the types do not
imply it. The recognized `nonnull`, `range` and `unpredictable` value facts
remain typed fields so transfer and standalone MIR retain the existing
metadata behavior.

Transfer, parsing and rewrite builders construct the same property class.
When a builder reconstructs the same cast opcode, it copies typed fields and
applies explicit overrides. A different opcode starts with its own defaults;
it does not inherit the anchor's promises. No cast retains an attribute
dictionary, LLVM instruction or provenance chain. Unknown cast fields are
rejected by construction and parsing, and the verifier checks the opcode's
property schema. Comparison predicates do not belong to casts; vector mask
extensions no longer inherit them from their comparison. MIR spellings and
flag lists remain unchanged.

## Call kinds and properties

Transfer distinguishes ordinary calls (`I_Call`), LLVM intrinsic calls
(`I_BuiltinCall`) and inline assembly (`I_InlineAsmCall`). Recognized C library
functions such as `sqrt` and `memcmp` remain ordinary calls. LLVM's frontend
still uses its original `Call`, `Invoke` and `CallBr` classes.

`CallProperties` in `isel/generic_ops.py` derives from `MIOperationProperties`
and stores the shared call schema in fields: `function_type`, `num_arguments`, `calling_convention`,
`tail_kind`, fast-math `flags`, call-site `attributes`, argument/return
attributes, bundles, variadic forwarding and runtime-call status. Interpreted
result metadata (`nonnull`, `range`) and the copied intrinsic declaration
attributes are fields too. Attribute groups are flattened during transfer.
Calls retain no dynamic dictionary, origin chain or provenance tag.
Builders and parsing infer an omitted argument count once operands are present.

`BuiltinCallProperties.callee_name` contains the full intrinsic name directly.
`InlineAsmCallProperties` contains `asm_string` and `constraints` as bytes, and
`side_effects`, `align_stack`, `intel_dialect` and `can_unwind` flags. Both derive
from `CallProperties`; their ordinary and branching opcodes declare the
corresponding concrete property class. Ordinary calls and invokes declare
`CallProperties`. The verifier checks these schemas.

Intrinsic declaration return/parameter attributes are copied as
`callee_return_attributes` and `callee_argument_attributes`, so queries still
work in standalone MIR without declarations. The ordinary-call callee remains
operand zero. The generic `Operation.properties` member has type `object`;
consumers must narrow it before reading fields. Every operation exposes
`op.props(PropertiesType)`, which checks `isinstance` and returns that static
type without copying the properties.
`g.call_properties(call)` delegates to it to obtain the typed shared fields;
selectors and rewrites read the fields directly. Queries over multiple
operation kinds narrow the properties to their concrete classes.

Use `g.call_arguments(call)` for arguments and
`call.props(BuiltinCallProperties).callee_name` for an intrinsic's name.
Ordinary direct calls resolve their callee operand to a function payload.
Special calls start arguments at operand zero; ordinary calls and invokes
start them after their callee.
Bundle ranges refer to the actual MIR operand list, including that difference;
transfer copies and adjusts ranges without changing the LLVM source. State
operands/results and CFG edges retain their existing roles.

Branching special calls are `I_BuiltinCallBr` and `I_InlineAsmCallBr`.
The generic MIR retains their fallthrough and additional edges. For asm goto,
`isel.inline_asm.pass_results` passes the terminator's data results as
edge arguments to its successors and builds arguments at joins. `I_Invoke` retains its
existing ordinary callee and normal/unwind edge representation. Inline assembly
invokes remain unsupported. There is no generic `I_CallBr` or standalone
inline-assembly callee-value operation.

`isel/inline_asm.py` reads the LLVM constraint syntax at selection.
Each alternative column binds the whole operation. The parser keeps output
and indirect markers, ties, early clobbers and label operands together.
The target resolves names, clobbers and constraint letters, then scores
each feasible column. The first minimum wins. The same module expands
templates at emission with the target's operand printer, comment string
and private symbol prefix.

## Registered rewrites

`isel/rewrite.py:Rewrites` dispatches unscheduled generic MIR by operation
name (`on_operation`), exact callee name (`on_call`) or callee-name prefix
(`on_call_prefix`); each takes one key or a tuple of them. Each key has an
ordered callback chain, a repeated key appending to it; the first True wins.
Callee keys do not overlap: registering an exact name that a prefix covers,
or a prefix that covers or extends another key, raises, so a callee name
selects at most one chain and no rule can hide another by being more
specific. Callee keys are dispatched by an operation rule: the first callee
key installs one at the head of the chains of `I_Call` and `I_BuiltinCall`,
which looks up the call's `callee_name()` and runs the selected chain, so a
call tries its callee chain before the other rules of its opcode. The
runners therefore dispatch by operation name alone.

A module exports its rules as `RewriteRule` constants named `R_*`, each the
callback with its keys (`operations`, `callees`, `callee_prefixes`), and a
client builds the registry its situation wants with `rewrites_of(*rules)`,
whose order is the order in which rules sharing a key are tried. Rules that
need configuration take it from the context, which is per function anyway;
a factory returning a `RewriteRule` is for the rest. The chains hold the
rules themselves, so a rule keeps its identity where it runs.
`rewrites_of()` refuses a rule without a key, which would never run, and a
callback given twice for one key, which would only be tried twice.

Callbacks that return False must leave MIR unchanged. A registered callback
may rely on its opcode/callee keys; it keeps the eligibility checks for
types, target features, bundles and other semantics. Many still test their
own opcode as well, as `rewrite_generic_mir`'s rules do: redundant under
their keys, but it keeps a rule correct where it is also called outside the
registry. Shared matchers used outside dispatch check their own input
domains.

`apply_rewrites(rewrites, ctx, fixpoint=False)` runs over `ctx.function`; it
snapshots the blocks at the start of each scan and each block's operations
when it reaches that block. Emitted operations in that block wait for
another scan, as do blocks a rule adds; operations added to a later block
can be visited in the current scan. An erased snapshot entry is named
`INVALID`, which has no rules, so dispatch skips it without a further check.
A rule that changes its operation's opcode in place, as scalar legalization's
constants do, hands the operation on to the chain of the new name in the
same visit, until a chain leaves the name alone or has no rules; a name met
twice on the way raises, as rules that change opcodes in a cycle would never
stop. `rewrite_operation()` applies the chains to one operation the same
way, for a pass that makes a single operation outside a scan. Fixpoint mode repeats complete function scans until none changes anything,
preserving the old lowering loops' order rather than using a worklist.
Callbacks must converge: after a fixed number of scans the runner raises,
naming the operations whose rules still changed something, rather than
looping on rules that undo each other. `rewrite_calls()` refuses a registry
with rules for operations other than calls, which it would never run; a
builtin call that branches and an invoke get no callee rules.

**Watching a run.** `isel/rewrite_debug.py` can take the place of the
runners' walk of a chain (`set_observer()`, installed for a block of code
by `rewrite_debugging()`); without it the runners test one module variable
per visit and nothing else. A `RewriteDebug` counts the calls and
applications of each rule, limits how often a rule applies, and checks the
rule contract, each on request:

- `cg_test.py --rewrite-statistics` prints the counts per rule.
- `--rewrite-limit RULE=N` lets a rule apply N times and skips it from
  then on, zero switching it off, and reports the rule's last application:
  first which rule a difference in the output comes from, then which
  application. Limiting a rule that lowers what selection cannot take
  makes the compilation fail instead.
- `--check-rewrites` compares the function before and after every rule
  call (blocks, edges, operations with operands, results, types and
  properties): a rule that declines must leave it as it was, and one that
  accepts must have changed it. That is a walk of the function per rule
  call, so it is off unless asked for; `test/unit/test_rewrite.py` runs a
  handful of whole compilations with it.

A rule goes by its `R_*` constant there, found in the module of its
callback, or by the callback's name where a factory made it; a
`RewriteRule` may also state a `name`.

`RewriteContext` holds the function and lazy shared `BlockNames`. Passes can
derive contexts with layout or policy state, and bind callback parameters
with `functools.partial`. A callback asks `isel/calls.py` about the call it
gets: `callee_name()` (the builtin's typed property or the direct callee's
name), `direct_callee()`, and the library-call eligibility of
`library_function()`, `call_writes_memory()` and `builtin_disabled()`, each
read from the call itself rather than a cached lookup; value builders are in
`isel/generic_build.py`, replacements in `isel/rewrite_utils.py`, and state-edge
queries in `mir/mistate.py`.

`rewrite_generic_mir` runs a registry of `RewriteRule`s in fixpoint mode
with a `GenericRewriteContext`, which derives from the shared base. x86's
`lower_x86_mir` calls it after its dynamic-stack/FMA preparation with one
registry, its lowering rules (operation and intrinsic keys), thread-local
addresses and the generic rules. After whole-word memory and slice combining,
it applies `FREE_WIDTH_REWRITES` to choose narrow register computations, with
cast, comparison and load cleanup in the same final fixpoint. Their opcode/callee audit is in
doc/x86_isel.md, "Generic expansion boundary". isel/generic_rewrite.py exports each rule as an `R_*` constant beside
its function, keyed by the operations its guard accepts, `llvm.abs.`,
`llvm.load.relative.` and `llvm.bswap.` by callee prefix. `GENERIC_RULES`
lists the rules every target can use, in the order of the single list they
were once all tried in, so the first match among rules sharing a key is the
same; `GENERIC_REWRITES` is their registry and the default. A target builds
its own with `rewrites_of()`: x86's `x86_rewrites(policy)`
(x86/isel/lower_generic.py) puts its lowering rules first and adds
`R_FOLD_CONSTANT_SELECT`, after `R_ICMP_MERGE_BIT_TESTS`, the other generic
rule of `I_Select`. A rule a target may
leave out needs no flag; numbers the rules compute with,
such as `free_narrow_bits` and `cheap_factors`, and target facts such as
`free_load_extensions`, are fields of a `GenericRewritePolicy`, as are the
limits of the combining steps around the fixpoint. A target makes one
policy (`x86_rewrite_policy()`) and hands it to `rewrite_generic_mir()` and
to the context of every later run, so a rule reads the same target in
whichever registry it is listed; the context reaches it as `ctx.policy`.

A context holds what a run shares and nothing that builds: the builders of
`isel/generic_build.py` are plain functions of a block or a function.
`build()` makes an operation without results. Callers that need the
operation can add its results explicitly. `build_value()` returns a single
data value and simplifies during construction.
`build_values()` returns the results of one operation in the requested
type order, including state when requested. `build_iconst()`,
`build_fconst()`, `build_splat()`,
`build_undef()`, `build_poison()` and, for any other LLVM constant,
`build_constant()` make constants of a function, in its entry block:
placement puts them where they are used (doc/placement.md). The type of
a result is its LLVM type throughout.
`replace_pure()` retires an operation for a value and `replace_call()` for
a call. A replacement takes the name of the value it replaces unless it has
one of its own, so a dump after lowering still says `%sum`; a number is not
a name, as the definitions without one are numbered anew at every print.

**Where a new operation stands.** Generic MIR has no schedule: the
verifier asks for a definition in front of its uses only once a function
is scheduled, and the state chain alone orders effects. One position of
a block's list means something: the terminator is its last operation
(`Block.terminator()`, which the structural verifier checks). Nothing
reads where any other operation stands:

- Selection takes the place of an operation from the state edges
  (doc/x86_isel.md, "Folding loads").
- A dump shows the definition order, not the list (doc/mir_syntax.md).
- The passes whose result follows the order in which they visit
  operations, or that ask what stands behind what, put the lists into
  the definition order first (`sort_into_definition_order()`):
  `lower_x86_mir` and `legalize_scalar_operations`, whose rewrite
  runners scan the lists, `lower_wide_integers`, select lowering, which
  takes selects while its budget lasts, `simplify_generic_mir()`, where
  an assumption holds for what stands behind it, and the scheduler, for
  its ties.
- A rule that looks for a value computed already asks the graph: any
  pure operation of the block serves, and one that reads a state serves
  where its readers are ordered behind that state too.

`test/mir/test_mir_roundtrip.py` holds all of this together: a compilation
that reads its own dump back after every pass, lists and use lists made
anew in the order of the text, has to give the same assembly.

Whatever makes an operation appends it: `append_operation()` puts it at
the end of its block, in front of the terminator, and `move_operation()`
does the same in another block. The builders use them, and so do the
passes that construct an `Operation` by hand; none searches the list for
the place of the operation it replaces.

Select lowering moves what reads a select behind its diamond, and with
it the effects of the block that are ordered with neither side. What
the select reads stays in front of the branch, states included, and so
does what its readers are ordered behind, such as a call in front of a
store of the selected value. An effect neither waits for, an
independent load, goes behind the diamond, so that it does not sit
between a comparison and its branch; the lists do not say on which side
it stood.

Both builders take MIR values as operands and a completed typed property
record, including an explicit `MIOperationProperties()` for opcodes with
no semantic fields. Pass state inputs in the operand list and append state
results explicitly after the data results. A rewrite constructs its own
record for each new operation.
To copy semantic fields when splitting an opcode, pass the result of
`piece_properties()`. A memory piece supplies its own alignment and
restates any alias facts that still apply. The helper clears the original TBAA and alias scopes by default.

Call creators prepare a `CallProperties` record with
`build_call_properties()`. For callee-first operands, `build_call()`
specializes builtin and inline assembly targets and fills an omitted
argument count. MIR text and LLVM transfer decode their fields separately.

**Relation to combinespec's phases.** combinespec's phase `backend` is this
`isel/` rewriting, and a rule marked `backend, target-dependent` is one a
target may use or not: that is the registry. A target opts in by listing the
rule's `R_*` constant in its `rewrites_of()` call, and out by leaving it
out; there is no flag in the context for it. `GENERIC_RULES` is the set
every current target takes, AArch64 without the few that cost it
instructions, each named with the reason in aarch64/passes.py
(`_COSTLY_RULES`), so a `target-dependent` rule in it, such as
`R_ICMP_MERGE_BIT_TESTS`, `R_SHIFT_FREE_WIDTH_MASK` or
`R_MUL_CHEAP_FACTOR_SPLIT`, is no deviation from the specification: a
target that prefers the other form builds a registry without it. What the
rule needs of the target for its guard (`free_narrow_bits`,
`cheap_factors`) is the `prefer` side and stays a number in the policy.
The family a rule implements is named in the comment at its function.


### Call preparation

`isel/rewrite.py:rewrite_calls(rewrites, ctx)` runs a call-preparation
snapshot over unscheduled generic MIR, before vector and scalar legalization.
Targets construct a `Rewrites` registry per family and choose which
families and policies to register. A family's callee keys are exact names
(`on_call`) and overloaded-intrinsic prefixes (`on_call_prefix`). Callbacks
for the selected key run in registration order until one returns True.

The runner snapshots ordinary direct calls and builtin calls.
Indirect or unregistered calls remain untouched; erased snapshot entries
are skipped, and newly emitted calls are not revisited. A callback receives
`RewriteContext` with the function and lazy shared `BlockNames`;
`library_function()` applies prototype, linkage, builtin-disabling,
strict-FP, bundle and musttail checks. Callbacks finish eligibility checks
and planning before mutation, and return True when they remove, replace or
rewrite a call.

Callbacks follow snapshot program order. Where block splits and names
depend on which family expands first, a stage runs one family's registry
after the other, each with its own snapshot, and passes them one context,
whose lazy name allocator they share; the next stage's allocator includes
the names already present in the function. The families' keys are
disjoint, so a later family's snapshot sees the calls an earlier one
emitted only to decline them.

Each call family returns its rules for a client to combine:
`partial_libcall_rule(fast_sqrt)` for scalar math libcalls,
`memcmp_rules(policy)` for memory comparisons (none where the policy allows
no loads), `memory_intrinsic_rule(policy, parallel_loads=...)` for
ordinary/inline memory intrinsics and `masked_memory_rules(legal)` for
masked accesses. They take the `FastSqrt`, `MemCmpPolicy`,
`MemoryLoweringPolicy` and `MaskedMemoryLegality` hooks that decide
eligibility and expansion, which is why they are functions and not `R_*`
constants. Targets build each family's registry with `rewrites_of()` and
may leave families out or add rules of their own. The families share no
pass module: they build with `isel/generic_build.py`, and read argument
alignments and the constant globals a copy reads from with
`isel/matchers.py`'s `argument_alignment()` and `constant_source()`.

The x86 pipeline uses two named stages in `x86/isel/call_rewrites.py`:
`x86_rewrite_libcalls` runs the scalar math libcall family, then the memcmp
family, then `expand_vector_constants`, `duplicate_returns_for_tail_calls`, `legalize_boundary_values`
and `split_aggregates` run, then
`x86_rewrite_memory_calls` runs ordinary/inline memory intrinsics, then
masked accesses, each family a registry of its own.
Return duplication must see the cold sqrt calls created by libcall rewriting
and tail-marked memory calls before their expansion erases those calls. Memcmp
expansion precedes duplication, so its new blocks and results are already in
place. Unread-load removal and masked-mask lowering after vector legalization
remain separate.

## Small memory intrinsics

`plan_memory_accesses()` in `isel/lower_memops.py` is a pure planner shared
with late ABI copies. The caller supplies source/destination alignment,
legal access types and a store budget; the result lists offsets and types
within the copied byte range, or rejects a plan beyond the budget. The
generic builder emits ordinary loads/stores before legalization, whereas
a late target consumer must provide a selected move for each planned width.
An overlapping final chunk repeats bytes within that range; it does not
authorize overlapping memcpy source/destination objects. Memmove still
requires its separate read-before-write ordering.

`isel/lower_memops.py:rewrite_memory_intrinsic()` expands ordinary nonvolatile
`llvm.memcpy`, `llvm.memmove` and `llvm.memset` calls in address space zero.
It rewrites unscheduled generic MIR immediately after `llvm2mir`, before vector
and scalar legalization, as a registered call rewrite.
`--stop-after=x86.isel.call_rewrites.x86_rewrite_memory_calls` exposes
expanded memory operations. `x86.isel.call_rewrites.x86_rewrite_libcalls`
is the earlier libcall/memcmp boundary. The original LLVM function remains unchanged.
The target supplies a `MemoryLoweringPolicy`: a byte limit, copy/set store
budgets, and a descending tuple of `MemOpAccess(type, minimum_alignment)`.
Types can be integer scalars or fixed integer vectors of any power-of-two byte
width; the target promises they are legal and profitable at the supplied
alignment. The list ends in an unaligned i8 access. A zero byte limit disables
expansion. A constant unsigned length must fit both the byte and store budgets;
otherwise the call remains available for target lowering. Planning finishes
before any mutation, so a rejected expansion leaves no partial work.

The planner walks the types from large to small, checking both source and
destination alignment at each offset. `allow_overlap` permits a final access
ending exactly at the range end if it replaces multiple smaller accesses, or
if it is a vector and no integer access covers the rest in one, as LLVM
leaves the rest after a vector to integers. It rechecks alignment at that
adjusted offset. For example, with 16/8/4/2/1-byte
types, 31 bytes become two 16-byte accesses at offsets 0 and 15; 23 bytes become
16 at offset 0 and 8 at offset 15; 24 bytes use 16 plus 8 without overlap.
With a 32-byte type first, 80 bytes are 32-byte accesses at 0, 32 and 48.
Without overlap, the planner partitions the range exactly. Neither mode
accesses bytes outside the range. Source and destination alignments are taken
independently from call operands; absent alignment means one byte. `PtrAdd`
offsets use the data layout's pointer index width. A zero-length call disappears
without a memory access.

The pass replaces each call's state output with explicit dependencies:

- Memcpy gives every chunk the incoming state, threads its load into its store,
  then joins all store outputs. Each load/store pair can be scheduled together
  without keeping every loaded value live at once.
- Memmove gives every load the incoming state, joins all load outputs, then
  threads that join through a serial store sequence. The complete source range
  is read before any write, preserving arbitrary overlap and overlapping tails.
- Memset gives every store the incoming state and joins the store outputs.

`parallel_loads=False` serializes memcpy/memset chunks and memmove loads;
memmove still finishes all reads before its store sequence.
Memset replicates constant bytes at compile time. Variable bytes use integer
extension/multiplication for scalar patterns and insert/shuffle for vector
splats, reusing each pattern across stores. Budgets bound code growth and the
number of simultaneously live loaded values.

A copy whose source is a constant global at a constant offset stores
immediates instead of loading: `llvm_ir/constant_bytes.py` reads the
initializer's bytes, and every integer chunk becomes a constant store without
a state-threaded load, unless the policy's `immediate` finds the value dearer
than a load (LLVM's `shouldConvertConstantLoadToIntImm()`): such a chunk
stays a load marked `keep_constant`, which simplification does not fold. The global must be `constant`, with a linkage whose
initializer cannot be replaced at link time (not weak, linkonce, common or
extern_weak), not `externally_initialized` and not thread-local. Bytes holding
an address keep the whole copy as loads, since only the linker knows them.
A vector chunk keeps its load unless its bytes are all zero: a nonzero vector
constant would itself be a load from a constant pool. Memmove from such a
source needs no snapshot for the folded chunks.

A copy's reads end where the stores before it end. A read of bytes that
several stores wrote, or one store only in part, cannot take their data
from the store buffer and waits until they retire: std::function's move
stores a pointer and a null word into its 16-byte buffer and copies it
out at once, as one 16-byte read. With a `disambiguation` policy,
`stored_ranges()` of `isel/memory_disambiguate.py` walks the copy's input
state back through its block: over reads, joins, calls that cannot write
the source and stores proven disjoint, recording the bytes each store at a
known distance writes that no younger store found before covered. An
effect it cannot see past ends only its own path. `split_at_stores()`
then plans each chunk that one of those ranges cuts again, from the same
accesses, in pieces between the edges; the store budget does not bound
them. A piece that one store wrote whole is then the ordinary
forwarding of a stored value to a load (`R_STORED_LOAD`, "Forwarding
values through explicit memory states"), and the copy stores the value
without reading it back. Reads a store covers completely, and copies
with nothing stored before them in the block, keep their plan. LLVM
splits such reads after selection instead
([`X86AvoidStoreForwardingBlocks`](https://github.com/llvm/llvm-project/blob/f613ead38efdc327c78d4b00f9195e84092c2d57/llvm/lib/Target/X86/X86AvoidStoreForwardingBlocks.cpp)),
for x86 copies of vector loads and stores within a window of instructions,
and still reads the pieces back.

The pass reads current MIR operands and replaces state uses through the normal
IR mutation helpers. Generic loads/stores then use the ordinary legalization,
scheduling and selection machinery. Only debug locations are copied: whole-copy
metadata such as `tbaa.struct` cannot describe arbitrary slices unchanged.
Use lists are maintained, and a second invocation does nothing.

`llvm.memcpy.inline` and `llvm.memset.inline` must not call the library;
like LLVM's `AlwaysInline` lowering they expand at every constant size,
whatever the byte limit and store budgets. A size not known has no
lowering yet.

The intrinsic recognizer is shared with the libcall fallback. Atomic
variants, volatile accesses, other address spaces, operand bundles,
non-default calling conventions, musttail calls and lengths wider than the
target pointer require other lowering. Copies also remain intact in modules
whose layout declares non-integral pointers: integer accesses may lose
[external pointer state](https://llvm.org/docs/LangRef.html#pointers-with-external-state).
### LLVM comparison

The design follows LLVM's
[`findOptimalMemOpLowering`](https://github.com/llvm/llvm-project/blob/f613ead38efdc327c78d4b00f9195e84092c2d57/llvm/lib/CodeGen/SelectionDAG/TargetLowering.cpp#L217):
ask the target for an optimal type, reduce widths for tails, and bound the
number of stores. If the target supplies no preference, LLVM finds a legal
integer type compatible with source/destination alignment. For nonvolatile
operations it may overlap the final access when unaligned accesses are fast;
vector tails otherwise fall back to scalar types. Our explicit type list
makes these choices target policy and also permits smaller vector tail types.

LLVM's
[`getMemmoveLoadsAndStores`](https://github.com/llvm/llvm-project/blob/f613ead38efdc327c78d4b00f9195e84092c2d57/llvm/lib/CodeGen/SelectionDAG/SelectionDAG.cpp#L9620)
loads every piece, joins their chains with a TokenFactor, then issues stores.
It rechecks alignment for shifted final accesses. Our preparation produces
ordinary LLVM operations; the existing state planner supplies the equivalent
read join. Stores remain serial under our current state model. Constant-source copies follow
[`getMemcpyLoadsAndStores`](https://github.com/llvm/llvm-project/blob/f613ead38efdc327c78d4b00f9195e84092c2d57/llvm/lib/CodeGen/SelectionDAG/SelectionDAG.cpp#L9430),
which stores `getMemsetStringVal()` immediates for scalar integer chunks and
zero vectors. LLVM can also raise destination stack alignment. That, libc/REP cost comparisons and vector
instruction legalization remain separate from this pass.

## Comparing memory

`isel/memcmp.py:rewrite_memcmp()` expands `memcmp` and `bcmp` calls of small
constant sizes into loads and comparisons, as LLVM's
[`ExpandMemCmp`](https://github.com/llvm/llvm-project/blob/f613ead38efdc327c78d4b00f9195e84092c2d57/llvm/lib/Transforms/Scalar/ExpandMemCmp.cpp)
pass does before LLVM's instruction selection. It runs on unscheduled
generic MIR as a registered callback. Its family follows scalar libcalls
and precedes memory intrinsics. Tail returns are duplicated after the whole
call-rewrite pass. A call qualifies through `library_function()`
(TargetLibraryInfo's checks): it calls the
external C function with its prototype, is not `nobuiltin` and has no
bundles, the calling function has neither `"no-builtins"` nor
`"no-builtin-memcmp"` (or `-bcmp`), clang's -fno-builtin, as
TargetLibraryInfo reads them (`builtin_disabled()`), and its size is a
positive constant. Memory intrinsics are no library calls: `llvm.memcpy`
and its kin still expand under these attributes, as in LLVM. The target's `MemCmpPolicy`
gives the number of load pairs a call may take (zero expands nothing) and
the widths of the loads, one list for equality and one for three-way
results.

Only equality matters for `bcmp`, and for a `memcmp` whose result every
user compares with zero for equality. All pairs are then compared in one
block: each pair's `xor`, zero-extended to the widest, the `or` of them
pairwise, compared with zero; one pair is just compared. Widths above
eight bytes are vectors of bytes, and their zero test is the `or` bitcast
to one integer compared with zero, the shape whole-vector zero tests take
(doc/x86_vectors.md, "Zero tests"). Each comparison of the result with
zero becomes that test with the comparison's predicate; any other use of a
`bcmp`, such as its return, reads the test extended to `i32`.

A three-way result compares the bytes as big-endian numbers:

- One load per side: one or two bytes are subtracted as `i32`, after a
  `bswap` of two. Wider ones are byte-swapped and compared: by the
  unsigned predicate their result's only user asks (`< 0`, `<= 0`, `> 0`,
  `>= 0`, `> -1`, `< 1`, or `lshr 31`, the sign), else by `llvm.ucmp`.
- More loads: the call's block is split behind it (`split_after()`); each
  load pair gets a block, which compares the byte-swapped numbers,
  zero-extended to the widest, and goes on to the next block if they are
  equal and to `res_block` with them if not. `res_block` selects -1 or 1
  by an unsigned comparison of the pair it got. A one-byte pair, which
  greedy splits leave last, is subtracted instead and the difference goes
  to the end block, which takes 0 from the last equal pair.

Loads read the call's state, and their states join into what follows; in
the blocks they read the block's state argument. A side that is a constant
global at a constant offset (`constant_source()`, the same rules as for
copies) is its bytes: integers become immediates, vectors constants.

The loads follow LLVM's choice: greedy, widest first, unless that needs
more than the policy allows or more than two loads, where loads of the
widest width that fits overlap at the end if they are fewer. For equality
overlapping loads also win a tie: 24 bytes are two 16-byte vectors at 0
and 8 rather than 16 and 8 bytes, which would need a zero extension into
the vector; 5 bytes two 4-byte loads at 0 and 1. LLVM keeps the greedy
split there.

The x86 policy (doc/x86_isel.md) allows two load pairs, as LLVM's
`MaxLoadsPerMemcmp`, and none with `minsize`. LLVM's x86 options put two
loads in a block, so its equality expansions are one block too; a policy
with more loads than that would branch between blocks in LLVM, and still
compares in one block here.

## Masked memory intrinsics

`isel/masked_memory.py:rewrite_masked_memory()` replaces `llvm.masked.load`
and `llvm.masked.store` with ordinary memory operations before vector
legalization, as a registered callback for targets without masked memory
instructions, as LLVM's
`ScalarizeMaskedMemIntrin` does. Clang's vectorizer uses them for the
remainder of a loop: the lanes past its end must not be touched, as they may
lie outside the object, so the expansion may access only the active lanes.

- A mask of all ones becomes the vector access itself, which vector
  legalization then splits or scalarizes like any other.
- A mask of all zeros, `zeroinitializer` as well as a vector of `false`,
  or an undefined one accesses nothing, as LLVM's `maskIsAllZeroOrUndef()`
  folds it: a load or gather is its pass-through operand, a store or
  scatter goes away. Such a call goes without asking the target either,
  and one whose mask turns out so only after vector masks were lowered
  goes there (`lower_masked_memory_masks()`).
- Another constant mask becomes one scalar access per active lane, in the
  call's block. Stanford/Queens stores rows of ones this way; the lanes of
  a constant vector are constants rather than extracted lanes.
- A load or store of an odd number of lanes that the target takes
  widened to the next power of two (`MaskedAccess.widened`, with the
  constant mask it would have) becomes that call, as LLVM's type
  legalization widens one (`WidenVecRes_MLOAD`): the added lanes are off
  in the mask, so the memory it may touch stays that of the call, a
  stored value or pass-through takes undefined lanes there, and a loaded
  value comes out through a shuffle of its first lanes. A shuffle that
  read the odd vector reads the widened one instead (`_read_wide()`) and a
  constant mask is a constant of the new width, so that no vector of the
  odd width remains to keep the graph from wider pieces. A load with a
  constant mask also tells the target the size of a byte tiling that its
  active lanes complete (`masked_load_tiling()` of isel/loaded_bytes.py),
  so that it can keep the lanes for the combine below.
- A variable mask branches around each lane's access. The block splits at
  the call: the operations that read the call's results, transitively, and
  the terminator with its edges move to the last join. Each lane tests its
  mask bit (frozen, so a poison bit picks an arbitrary arm rather than
  being undefined behavior), branches to a block with its scalar access, and
  joins with the state and, for a load, the lane's value or the
  pass-through lane as arguments. The last join builds the loaded vector
  from those arguments with `insertelement`.

When expanded to scalar accesses, `llvm.masked.gather` and
`llvm.masked.scatter` follow the same rules. Lane `i`'s address is lane
`i` of their vector of pointers, with the
call's alignment; clang's vectorizer makes them for conditional indexed
accesses (espresso, ispell, SPASS, smg2000, CLAMR). A gather of every lane
loads each lane from the call's incoming state, as the pieces of a split
load do, and joins their states; ScalarizeMaskedMemIntrin does the same
where the target has no gather.

A target keeps the calls it can select through a legality hook, as LLVM's
`isLegalMaskedLoad`, `isLegalMaskedStore`, `isLegalMaskedGather` and
`isLegalMaskedScatter` let ScalarizeMaskedMemIntrin skip them: the hook
receives a `MaskedAccess` with the kind of call, the vector type and the
promised alignment, and the call stays for vector legalization and
selection where it answers yes. A load or store of every lane becomes the
plain access without asking, and one of no lane nothing. x86's hook is
`masked_memory_legality()` in `x86/isel/memops.py`.

Lane `i` of a load or store is at byte `i` times the element's store size,
its alignment the call's reduced by that offset. The accesses keep the call's metadata, its
branches and freezes none. The lanes keep the call's place in the state
chain; once the block splits, effects in it that the call is not ordered
against go in front of the first lane, the order a sequential reading of
the block would give anyway. LLVM 21 passes the alignment as an argument,
later versions as an attribute, which the expansion does not read yet: it
then takes the lanes as unaligned.

The code is plain: x86 tests each lane's bit of the mask separately where
the mask comes from a comparison it can repeat per lane, and otherwise from
a `setcc` per lane computed up front. LLVM moves the mask into an integer
with `movmsk` and tests its bits; with AVX it also selects `vmaskmov`.

## Square roots that set errno

C's `sqrt` and `sqrtf` set `errno` to `EDOM` for a negative argument, so
unless clang was told `-fno-math-errno` the call reaches the backend as a
call, `memory(errnomem: write)`, and not as `llvm.sqrt`. Compiled as a call
it costs the call and, worse, the spills and reloads of every value live
across it. `isel/partial_libcalls.py:rewrite_sqrt_libcall()` runs as a
registered callback after the transfer and does what LLVM's PartiallyInlineLibCalls IR pass does
in its codegen pipeline:

    %r = call llvm.sqrt(%x)              // the instruction
    br (fcmp oge %x, 0.0), ^bb.split(%r), ^call.sqrt
  ^call.sqrt:
    %r2 = call sqrt(%x)                  // sets errno; its result is NaN
    br ^bb.split(%r2)

The instruction's result is right for every argument, a NaN for a negative
or NaN one; only `errno` needs the call. `fcmp oge %x, 0.0` is the check
LLVM's x86 cost model picks (`isFCmpOrdCheaperThanFCmpZero` is false), one
`ucomisd` against zero and a `jb`; -0.0 passes as it should, its root is
-0.0. The block splits behind the call as for masked memory
(`isel/split_block.py:split_after()`): what reads its results, transitively,
and the terminator with its edges move into the join, which takes the
state and the root as arguments; the other operations of the block stay in
front of the branch. The instruction takes the ARBITRARY state, ordered
after nothing like the pure intrinsic calls of the transfer, and the call
keeps its place in the chain.

A call that writes no memory at all (`memory(none)` or `memory(read)`, or
`readnone`/`readonly`, on the call or the callee) becomes `llvm.sqrt`
alone, as SelectionDAGBuilder selects `FSQRT` for one. The same pass turns
such calls of `floor`, `ceil`, `trunc`, `rint`, `nearbyint` and
`roundeven`, and their `f` forms, into their intrinsics, as
SelectionDAGBuilder's `visitUnaryFloatCall()` does; they never set
`errno`, but one that is not declared to write no memory stays a call, as
in LLVM. A call qualifies as
TargetLibraryInfo would recognize it: a callee of external linkage named
`sqrt` or `sqrtf` with the C prototype, a call that is neither `nobuiltin`
(on the call, or on the callee without `builtin` on the call) nor
`strictfp` nor `musttail` and has no operand bundles, in a function without
`"no-builtins"` or `"no-builtin-sqrt"`, and a type the target
has a fast square root for (`fast_sqrt`, LLVM's `haveFastSqrt`; on x86
`x86_fast_sqrt()` in x86/isel/lower_generic.py, float and double). `sqrtl`
stays a call, as in LLVM.

One difference: LLVM leaves the new branch without weights, and its
branch probabilities give it 50/50. Here the branch carries the weights of
an unordered comparison, 2^20-1 : 1 (`FPH_ORD_WEIGHT`, `FPH_UNO_WEIGHT`), as
the argument is negative only in programs that already go wrong. Block
layout then puts the call after the return, and the register allocator
keeps its spills and reloads there; LLVM's block placement reaches the same
layout through its own rules.
## Read-modify-writes as compare-exchange loops

`isel/atomic_expand.py:expand_atomic_rmw()` expands each `atomicrmw` the
target cannot select into a compare-exchange loop, as LLVM's
AtomicExpandPass does with `expandAtomicRMWToCmpXchg()`:

    %init = load atomic monotonic %p
    br ^atomicrmw.start(%init)
  ^atomicrmw.start(%loaded):
    %new = <operation> %loaded, %value
    %pair = cmpxchg %p, %loaded, %new <ordering> <failure ordering>
    %old = extractvalue %pair, 0
    br (extractvalue %pair, 1), ^atomicrmw.end, ^atomicrmw.start(%old)

It is a rule on `g.atomic_rmw` that runs with the target's lowering rules
before legalization, so the operation in the loop is ordinary generic MIR:
nand is AND and XOR with -1, the minimums and maximums are a comparison
and a select of the frozen operand, `uinc_wrap`, `udec_wrap`, `usub_cond`
and `usub_sat` comparisons and selects of their LangRef definitions.
Legalization then widens the 8- and 16-bit ones, and selection makes the
cmpxchg LOCK CMPXCHG, whose RAX result is both the loop's next expected
value and the operation's result. The target supplies two facts: which
operations it selects (`native_atomic_rmw()` on x86: xchg, add and sub,
and and/or/xor whose old value is unread) and its compare-exchange widths.

- The block splits behind the operation as for the square root
  (`split_after()`); what reads the old value or the state after the
  operation moves into `^atomicrmw.end`, which only the loop's exit
  reaches, so the loop's `%old` dominates it. Equal to `%loaded` on
  success, it is the result: the register that holds it is the one the
  exchange leaves it in. The context discards its cached loop tree after
  the split so subsequent rules see the new retry loop.
- The initial load is atomic and monotonic, where LLVM loads plainly: any
  value is right, the exchange checks it, but a plain load could be split
  or narrowed by later rewrites. It keeps the operation's volatility.
- The failure ordering is the strongest the success ordering allows
  (`AtomicCmpXchgInst::getStrongestFailureOrdering()`). On x86 every
  ordering is the same LOCK CMPXCHG.
- The exit is predicted taken with `__builtin_expect`'s weights, 2000:1,
  where LLVM leaves the branch without weights and its loop heuristic
  predicts the retry: an exchange that fails needs another thread writing
  the word in between.
- Floating-point operations work on the bits: the loop carries the integer
  of the type's width, and the operation casts it to the type and back.
  `fmax`/`fmin`, `fmaximum`/`fminimum` and `fmaximumnum`/`fminimumnum`
  use `float_minmax()` of isel/expand.py (doc/intrinsic_lowering.md). A
  floating-point `xchg` is the `xchg` of the bits, as LLVM's
  `shouldCastAtomicRMWIInIR()` has it, and no loop.
- `half` and `bfloat` are computed in `float`, as LLVM promotes them for
  a target without their arithmetic: the loop converts the 16 loaded bits
  to `float`, computes, and rounds back to nearest even, and the operand
  is converted once in front of the loop. Rounding twice is exact for
  `fadd`, `fsub`, the minimums and the maximums, as `float` has at least
  twice either type's precision plus two bits. The conversions are
  generic integer code on the bits (`isel/half_bits.py`), so no `half` or
  `bfloat` value reaches selection: `bfloat` is the upper half of a
  `float`, shifted in and rounded out; `half` rebiases the exponent and
  takes subnormals through a `float` addition or subtraction of a power
  of two (Fabian Giesen's conversions). LLVM calls `__extendhfsf2`,
  `__truncsfhf2` and `__truncsfbf2` here, or uses F16C's `vcvtph2ps` and
  `vcvtps2ph` for `half`, which would be shorter (TODO.md).

Vector operations and widths without a compare-exchange stay as they are
and raise in selection.

## Store merging

Generic MIR rewriting optionally merges stores of constants to adjacent
addresses (`isel/store_merging.py`, after LLVM's MergeConsecutiveStores):
within a block's run of stores linked by exclusively used state results,
the stores of constants to one object, sorted by address, become stores
of 2, 4 or 8 bytes up to the target limit (8 bytes for x86 and AArch64),
or one zero vector store of 16 (x86), so that Dhrystone's `Array1Glob[8] = 7;
Array1Glob[9] = 7` is one 64-bit store of a constant in a register. The
stores they pass must be disjoint by the alias query; a state fork, join,
intervening load or block edge ends a run, and volatile and atomic stores
stay as they are. A target can price the merged constant against the
ones it replaces (`constant_cost`; AArch64). Two adjacent fields copied by separate loads and stores
become one vector copy. [load_store_combining.md](load_store_combining.md)
has the design, "Runs of constant stores" and "Copies of adjacent fields".

## Combining byte accesses

`isel/byte_combine.py` runs within `rewrite_generic_mir`, after GEP expansion
and before scalar legalization. Targets opt in with `combine_access_bytes`,
the maximum profitable unaligned access size (8 for x86). This is a MIR-to-MIR
transformation: selection sees ordinary wide loads/stores and `I_BSwap`,
without needing to recognize the original byte tree again.

For loads, the matcher collects an OR/ADD tree of zero-extended i8, i16 or i32
loads, with optional shifts by multiples of eight. Clang's own combining
often leaves such a mixed tree behind: an i16 load of the low two bytes, with
the other two bytes of a word loaded singly. The leaves must exactly tile
2, 4, or 8 low bytes of the result, without overlap, and no leaf may be
shifted partly out of it. Exact disjoint fields also prove that additions
cannot generate a carry into another field; overlapping additions are rejected.
Each leaf contributes the address of every byte it
covers, in the target's order within the leaf. Those addresses must be
consecutive from one base, ascending or descending with significance.
Intermediate expressions and load results must have one use. Native byte
order becomes a wide load; reversed order adds `I_BSwap`. A wider original
result adds `I_ZExt`. `DataLayout.little_endian` determines native order:
both little- and big-endian modules are supported. A reversed composition
with a wider leaf would need that leaf's bytes swapped on their own, and its
addresses are not monotonic, so it is rejected.

The loads must be in one block and share an input state, or form an exclusive
serial chain. Every old state output is replaced by the wide load's output,
preserving consumers including state joins. A serial chain with an external
observer is rejected. Pointer/state dependency checks prevent cycles when
operations appear in an arbitrary unscheduled order.

For stores, the matcher follows an exclusive state chain in one block. Each
byte must be a truncation of the same integer, optionally shifted right
(logically or arithmetically). Complete low-byte groups become one wide
store, truncating the source first if necessary and swapping it for reversed
byte order. An intermediate load, call, trap, state fork or join prevents
merging. This does not parallelize stores or use alias analysis.

Both directions reject volatile and atomic accesses, duplicate byte
positions, holes and unsupported byte permutations. They access exactly the
original bytes. The lowest-address access supplies alignment (one when
unspecified); narrow-access metadata is dropped rather than attached to the
wide access. Pointer decomposition conservatively rejects combining across
narrow pointer-index wrapping.

`I_BSwap` reverses bytes within the logical integer width; legalization's
carrier width does not change that meaning. Scalar `llvm.bswap.i16/i32/i64`
calls normalize to the same operation. Register operands therefore need no
special extension before a swap; extensions for consumers remain the usual
legalizer/selector responsibility.

This follows LLVM's separation: `DAGCombiner::MatchLoadCombine` builds wide
loads and optional `ISD::BSWAP`, while `mergeTruncStores` recognizes stores of
integer slices before operation legalization. LLVM also handles broader byte
providers, richer address equivalence, and target memory-access profitability
checks. See [DAGCombiner.cpp](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/SelectionDAG/DAGCombiner.cpp).

Halves of a word that are loaded and computed apart before their join, and
small vectors loaded for their integer bits, combine as R_ rules
(`isel/combined_halves.py`); [load_store_combining.md](load_store_combining.md)
describes them, with the variants LLVM combines and those still open.

### Recovering loaded words from vector byte reconstruction

`isel/loaded_bytes.py` recognizes the other direction before vector type
legalization. A bounded, memoized query follows the bytes of each integer
lane through constant shuffles, insert/extract element, zero extension,
truncation, shifts by whole bytes and OR. It also follows an integer
`llvm.vector.reduce.or` across lanes. A byte is either zero or the exact
byte of an ordinary load. OR can join a loaded byte with zero or with
itself; two different byte providers cannot occupy the same position.
Poison, unknown values, variable indices, partial-byte shifts and unsupported
operations make the query decline. Unselected poison lanes are never read.
Before masked accesses expand, `masked_load_tiling()` runs the same query
with the active lanes of masked loads with constant masks counted as
loaded bytes, and the address check only: whether expanding such a load
would let the combine read one tiling. Only the combine proves contents.

Every byte of the final result must name an existing read, in consecutive
native memory order. A hole, duplicate position, permutation or constant
byte prevents replacement, including masked-off lanes that originally read
nothing. Source accesses may be shared: the replacement rereads their bytes,
and dead reads disappear only when their data is no longer used. This handles
SLP's byte columns and reductions before they expand into many independent
vector shifts, shuffles and extensions. It introduces no hash-specific
operation or arithmetic rule.

A separate query, `byte_columns()`, stops at a byte vector of a given
type instead of looking for loads. It returns byte indices for one SSA
source, including repeats, and -1 for proven zero bytes. Each intermediate
must have a single use. An unknown lane or bytes from two sources in
the final mask fail the query. Shifts and truncations can discard all
bytes of a traced input. Every input vector and constant stays outside
the chain of operations to retire, including those discarded inputs.
This case has no memory transformation.

The target opts in with a maximum unaligned read size. The current form
requires a little-endian layout. The replacement loads the result's own
type, covering exactly its bytes; normal vector legalization may split that
load into supported pieces. Alignment comes from the original access at
the first byte, adjusted for its byte offset. Narrow-load metadata is not
applied to the new wider access.

The source loads must be in the root's block. The last of them is one
that the state graph orders behind the others: the input states of all
source loads are among the ancestors of its own. `load_unchanged_at()`
proves that each source retains its bytes at that input state, including
across proven-disjoint stores. Unknown writes and synchronization reject
the fold. The replacement reads that input state; a join makes the last
original load's outgoing observers wait for the replacement as well.
Every earlier source load's observer must either precede the chosen state
frontier or already wait for that last load; a bounded state walk proves
this separately from the byte-contents query. Loads of one state all
qualify by order, and the first one that passes these proofs is taken,
from the highest byte down; where the operations stand in their list
plays no part.
Thus a shared load can still feed an aliased store without allowing that
store to change the replacement read. Address dependencies on the source
reads are rejected, and queries have work/depth limits. Dead reconstruction
is removed before the type legalizer visits it.

### Reassembling an integer in vector lanes

The same module supplies `R_INTEGER_SLICES`, an `InsertElement` rule in the
generic rewrite registry. A complete chain putting the nonoverlapping
byte, word or dword fields of one integer into their native vector lanes
is a bitcast of that integer. Logical and arithmetic right shifts agree
on these fields because each lies wholly within the source word. Lane
order follows the data layout, including its endianness; insertion order
need not follow lane order. Every lane must be covered exactly once by the
matched suffix, with the same scalar source and the exact field offset.
Holes, duplicate indices, different sources and other permutations do not
qualify. Fully overwriting the vector makes its initial value irrelevant.

The rewrite leaves intermediate operations with other users intact. It
also looks through bitcasts of the source, so converting floating-point
bits into a vector need not move them through an integer register first.
This is a bit-preserving cast, including signed zero and NaN payloads;
it performs no floating-point arithmetic or memory access. The scalar word
is restricted to the native bitcast widths, 32 and 64 bits, with integer
lanes of 8, 16 or 32 bits. It runs after vector legalization and therefore
does not introduce a new wide-integer/vector bridge that legalization
would need to split. No unaligned-access profitability option is required
for this register-only rewrite.

### Bounded memory disambiguation

Whether two accesses can share a byte, and whether a load's bytes are
unchanged at a later state, are queries of `isel/memory_disambiguate.py`.
[memory_disambiguation.md](memory_disambiguation.md) describes them: the
affine addresses, the objects LLVM's alias rules tell apart, the bounded
walk over the state graph, and what is planned. The two rules below are
its clients.

### Forwarding values through explicit memory states

`R_STORED_LOAD` uses the shared
`isel/memory_disambiguate.py:stored_load_value` query. An ordinary scalar or
fixed-vector load can take the SSA value
of a same-type ordinary store to the same byte address. The store remains;
the removed read's state users take its input state. There is no speculative
load, write motion or cross-block memory dataflow.

The proof walks backward through the load's explicit memory history,
allowing ordinary reads and provably disjoint ordinary stores. Every
required input of a state join must reach a matching store of the same SSA
value. A missing store, different stored value, unknown alias, partial
overlap, type mismatch, call, atomic or volatile effect stops the proof.
Control-flow boundaries and the walk's budget also stop it. This applies
to byte-sized native integer lanes and float/double, without byte
reinterpretation or aggregate-padding reasoning.

Whether a store in between is disjoint from the load, including two row
pointers of an unrolled recurrence that keep a fixed distance, is the
shared alias query ([memory_disambiguation.md](memory_disambiguation.md)).

### Consecutive windows from loaded lanes

`isel/load_window.py` supplies `R_LOAD_WINDOW` to the same registry. It
recognizes inserting a loaded scalar in lane zero of an exclusively used
shuffle that shifts a vector load up by one lane. It also recognizes the
equivalent shuffle of a scalar inserted in the first input and consecutive
lanes from the second input. The vector load must
start one element after the scalar's address. A load starting at the
scalar then supplies the complete window without the shuffle/insert pair.
The element types are byte-sized integers and ordinary float/double; the
new load has the original vector load's already legalized type. Its range
is covered by the original scalar and vector reads, with no new addresses
accessed. Some bytes are reread: this trades register reconstruction for a
memory operand, not fewer memory accesses in every case.

The scalar's value must still be in memory at the vector read's input
state. The shared `isel/memory_disambiguate.py:load_unchanged_at` query
proves this, following every required state-join input back to the scalar
read's input through ordinary reads and proven-disjoint ordinary stores.
Unknown writes, calls, synchronization,
volatile accesses and control-flow boundaries stop the proof. This follows
explicit state edges rather than operation-list order. The prefix and
vector reads must be in the replacement's block. A loop-carried scalar or
an otherwise shared shuffle stays unchanged.

The new read uses the vector read's input state and the scalar address's
alignment. Its output state joins the original vector read before all
existing state users, so even an overlapping write between the window's
construction and its later data use stays after both reads. Original
loads and intermediate values keep their other users. This ordering also
allows selection to fold the new read into a packed arithmetic instruction
where its normal state/dependency checks permit it.

## Selection on demand

Selection starts from the end, not the beginning. The roots are the
terminators of the blocks without successors — returns and `unreachable` —
and everything else is selected because something already selected needs it.
Components not covered by those roots, including closed loops, receive
additional terminator roots.
Switch lowering in `isel/lower_switch.py` materializes each chosen plan into
generic MIR before scalar legalization. Decisions, computed results and edge
arguments are explicit; unreachable case blocks are removed. Selection uses
ordinary block predecessors for these functions too, including closed loops.

`ISelContext` (`isel/isel.py`) holds two maps and two worklists:

- `value_map`, from an LLVM value to the MIR value it became, and
  `state_map`, from an LLVM instruction to the state value it produced (see
  below).
- `worklist` for SSA values and terminators, and `low_priority_worklist` for
  the state chain.

A target keeps its own state in a subclass with a default for every field it
adds, and passes the class to `isel_begin_function()`, which makes the
context without knowing those fields. It also transfers the source
function's name, declaration, attributes, section prefix, personality,
block addresses, debug information and profile, including its hot and cold
flags. The target sets its own fields and handles the exception tables,
constant pool and function policy. x86
selects with `X86ISel` (`x86/isel/isel_context.py`), which adds the function's
`X86Policy` and its variadic-argument areas, and its selection functions
take that class.

A selection function creates its MIR operation first and adds the operands
without values: `isel_set_or_enqueue()` fills an operand at once when its LLVM
value is already in `value_map`, and otherwise queues a `WorklistSSAValue`
that fills it once the value has been selected. The target's driver
loop takes items off the worklists, selects what is not mapped yet, records
the result and sets the operand.

A selection function may return `Forward(other)` to say "the same MIR value
as that LLVM value" — a `trunc`, a same-width `ptrtoint`, a same-type
`bitcast`. The driver follows the chain and maps the final value.

What this buys:

- **Matchers can absorb instructions.** A pattern that covers a load or an
  address computation simply reads the LLVM operands of the instruction it
  absorbs; the absorbed instruction is never selected
  on its own if nothing else asks for it. No dead-code elimination is needed
  afterwards.
- **Folding decisions see the whole picture.** Whether a load may fold into
  its user depends on it not being selected yet. Values are demanded through
  the high-priority worklist, the state chain through the low-priority one,
  so a consumer usually gets to fold a load before the state chain reaches it
  and selects it as a separate instruction.
- **Unused pure instructions cost nothing.**

The costs:

- Order within a block means nothing until the scheduler runs:
  `new_mi_operation()` appends terminators and puts everything else in front
  of the last operation.
- An operand may still be waiting on the worklist when a pattern looks at the
  operation it belongs to, so patterns that rewrite operations after the fact
  have to check that its operands are resolved.
- A few patterns select an operand synchronously instead of queueing it, when
  they need to see what it became. That is safe because selection is memoized
  in `value_map`.

## Reusing carried constant updates

Combining `(x + c1) + c2` into `x + (c1 + c2)` must retain useful SSA
sharing. A scalar constant add whose result feeds the block argument it
increments and is tested by a same-block branch comparison is already
materialized on the exit path too. Keep a non-cancelling constant add of
that result as `next + c`: rebuilding it from the old argument can extend
the old lifetime into an exit and overlap it with `next`, forcing a copy
on every backedge. Complete cancellation still simplifies to the old argument.

`is_tested_carried_add()` in `isel/generic_analysis/loop_values.py` recognizes
this direct edge relationship without CFG or liveness analysis. It requires
a scalar integer, a nonzero constant step and a direct comparison consumed
by the same block's branch. An independent branch test leaves the update
under ordinary reassociation, so it need not be forced onto an exit path.
Feeding another argument does not qualify, and vectors retain ordinary
constant reassociation. Targets that match nested arithmetic into an address
must preserve this sharing too. This changes neither memory dependencies
nor the allocator's rules for overlapping values; a real use of the old
argument still keeps it live.

Retaining sharing is a cost preference, not a proof of globally optimal
register assignment. An alternative value already available on a cleanup
path can make reassociation cheaper there, and layout or branch encodings
can change after a copy disappears. The regression ledger distinguishes
loop-body savings, cleanup work and padding rather than counting static
copies alone.

## Expression expansion before legalization

`isel/expand.py` supplies pure expression builders; `isel/libcalls.py` supplies
ordinary call builders. `isel/generic_build.py` constructs operations in the
anchor's real block; `isel/rewrite_utils.py` replaces data/state uses. There are
no temporary blocks owned by instruction selection and no special state anchor for replacement calls.

A target chooses expansions in a MIR pass before ABI planning and scalar
legalization. Pure expansions bypass the old state; libcalls replace its state
output and participate in the normal state walk. Their argument conversions
and result types are legalized normally, and ABI planning sees the actual MIR
call signature and attributes. Generated library calls carry
`runtime_call=true`, independently of their callee declaration, so a target
can apply its runtime linkage policy without affecting explicit source calls
of the same symbol. The marker is retained in textual MIR. Global declarations
used by generated calls are detached payloads; the input LLVM module is
unchanged.

Expansions must preserve integer overflow and poison semantics. Duplicating
potentially undefined operands may require `freeze` ("Poison in generic
MIR" below). Logical widths remain
available through legalization, while selectors use the chosen operation width
for arithmetic and the logical width where comparisons or conversions need it.
For example, `llvm.abs.i33` expands at i33 before legalization; its subtraction
executes at the target's 64-bit width, and signed comparisons extend from i33.

There can eventually be expansions on both sides of legalization. The contract
for a later rewrite is to produce legal operations or return new operations to
the legalizer. The current expansions run early; selection consumes the result
and creates target instructions, without constructing another generic graph.
See `doc/intrinsic_lowering.md` for implemented helpers and candidate expansions.

### Odd-width integer memory

Little-endian targets with 64-bit pointer indices can use
`R_SPLIT_ODD_MEMORY` in `isel/odd_memory.py` before scalar legalization.
For integers of 17 to 63 bits other than i32, the rule rounds the
width up to whole bytes. It zero extends before a store to clear the
padding bits and truncates after a load.

An access of three, five, six or seven bytes becomes power-of-two
pieces on the state chain, largest first at the lowest address. Each
piece keeps the alignment guaranteed at its offset. Loads join the
pieces with zero extensions, shifts and ORs. Stores shift the value
down and truncate for each piece. For whole-byte widths a store fed by
a truncation from i32 or i64 can shift that source directly. The piece
truncations discard the excess bits. The rule rejects volatile and
atomic accesses. Targets that handle some widths directly can filter
them before invoking the rule.

## Poison in generic MIR

Generic MIR keeps LLVM's undef and poison from transfer until x86
selection; doc/arbitrary_and_undef.md states the rules of both levels:
target MIR after selection avoids undef and poison and uses `ARBITRARY`,
which is `freeze(undef)`. An `add nsw` that overflows, a shift by the
width or more, or a
`gep inbounds` out of its object is poison, and poison passes through
arithmetic, comparisons and bitwise logic. A `select` passes it on only
from its condition and the arm it chooses, a branch on it is undefined
behavior, and `freeze` makes it one fixed, arbitrary value. Instruction
simplification works with these rules (doc/generic_simplify.md), and so
do rewrites: the GEP rule turns `inbounds` into `nsw` multiplications, a
sign extension moves through an `add nsw` of a constant, and a `freeze` of
a value known to be defined (a constant, a global, a `noundef` parameter
or call result) goes.

So a rule must not create poison where the original had none. Dropping a
flag is always allowed: the result is defined in more cases than before,
which LLVM calls a refinement. Scalar legalization drops `nsw` and `nuw`,
and the load narrowing drops the wrap flags of the truncations it
rewrites. A rule that reads a value the original read only on some paths
must freeze it, or know that it is defined:

- Two comparisons merged into one (generic rewrite): `select a, true, b`
  becomes an `or` that reads `b` always, so its value is frozen.
- A select becoming a diamond freezes the condition (Select diamonds): a
  poison select result may go unused, but a branch on poison is undefined.
- A branch on an and/or split into one branch per part freezes each part
  (Branches and selects on an and/or): `and undef, false` is defined, but a
  branch on its undef part is not.
- An expansion that uses an operand twice, as `llvm.abs` does, freezes it
  so that both uses see the same value.

A `freeze` costs nothing in machine code (doc/arbitrary_and_undef.md,
section 4). Scalar legalization turns undef and poison into `ARBITRARY`,
and a `freeze` of one gives its readers one instance of it. x86
selection forwards any other `freeze` to its operand, and folds a load
through it into a memory operand: the bits an instruction reads from
memory are fixed, as the freeze wants them (doc/x86_isel.md). Selection
can therefore treat `select i1 a, true, b` as `or` (Branches and selects
on an and/or): there is no poison left by then.

LLVM draws the same line. InstCombine turns a `select` into an `or` only
when the second value cannot be poison (isGuaranteedNotToBePoison), which
a loaded value rarely is: that is why `a || b` of two null tests reaches
the backend as a `select`. SelectionDAG keeps poison too, and DAGCombiner
writes `select c, true, f` as `or c, freeze(f)` (foldBoolSelectToLogic).
Instruction selection drops the freeze.

## State dependencies

`isel/state.py` plans dependencies after preparation, before the core selection
worklists run. Ordinary nonvolatile, non-atomic loads share a state input;
`StateJoin` collects their outputs before an ordered effect or block end.
The construction and source research are in [state_dag.md](state_dag.md),
with target integration and folding rules in
[x86_state_dag.md](x86_state_dag.md). `cg_test.py --serial-state` disables
parallel load groups for comparison.

MIR orders side effects with explicit state values rather than a fixed
instruction order. `llvm_instruction_needs_state()` lists what takes part:
calls (including intrinsics, whose pure ones just pass their state on), loads,
stores, integer divisions and remainders (they may trap), `va_arg`, and atomic
RMW/cmpxchg/fences (currently rejected explicitly by selection). A division
that cannot trap reads the arbitrary state and writes none
(`_safe_division()` of isel/llvm2mir.py), as LLVM's
`isSafeToSpeculativelyExecute()` would let it move: a constant divisor
other than zero, and for a signed one other than -1 or with a dividend that
is not the smallest, and for vectors a constant divisor of such lanes
(nonzero, and not -1 when signed). A loop vectorized and unrolled around
`x / 7` is the case: ordered, each step's division would hold the next
step's loads behind the join of this step's, and after the division became
a multiplication the next loads waited for all of them, which kept dozens
of vectors live at once.

- Every block has a leading block argument of `StateType`.
- A stateful instruction consumes its planned input and produces a new state
  value. Loads in a group share the last ordered effect's output or the block
  entry state. Pure arithmetic does not close the group; ordinary SSA edges
  still order loads with dependent addresses.
- An edge carries the state at the end of its source block into the
  destination's state argument.
- Reaching the start of a block on the chain queues the terminators of its
  predecessors in the current MIR CFG: that is how selection
  spreads backwards through the CFG. The driver additionally seeds components
  not covered by exit roots, including closed loops.
- A pattern that folds a load takes the load's state operand and maps its own
  state result as the load's state, so joins retain that effect. Compound
  folds use `contract_load_state()` to retain sibling dependencies and the
  load's input while excluding its consumed output. Retained state/data paths
  back to either folded effect reject the fold.
- `ARBITRARY_STATE` (`mir/arbitrary.py`), one per function in the start
  block, is the state for reads that order against nothing: memory that is
  written before the program runs and never changes, the constant pool and
  the GOT. A branch or a return hands on no state; selection records it
  as selected with none.
- `mir.mistack.frame_setup(function)` lazily creates one `FrameSetup` in the entry
  block, consuming entry state and producing a frame-ready state. Frame
  addresses and accesses depend on that result; their ordinary memory chains
  remain separate. It has the `UNSCHEDULED` trait; we store unscheduled
  operations at the beginning of the block's instruction list, and normal
  SSA rules order their definitions before uses.

CSE, placement and scheduling rely on these dependencies. A state operand or
result pins an operation to its block; dependency edges determine its legal
order within that block. A new side-effecting operation must participate in
the state plan. Dynamic-alloca blocks currently retain serial state.

## Blocks, phis and the function boundary

MIR has no phis. A block gets its state argument and one argument per LLVM
phi, which the phi maps to; an edge's operands are the state at the end of the
source block and each phi's incoming value for that edge. Edge operands take
their register constraints from the destination's arguments.

Every function has an `entry` and an `exit` block of its own:

- `entry` has the state argument, one fixed-register argument per argument
  register of the calling convention, and one per callee-saved register.
- `exit` has the state, the return-value registers and the callee-saved
  registers. It holds no instructions; every return is an edge into it.

Callee-saved registers are therefore ordinary SSA values that flow from
`entry` to every return. The allocator may spill them under pressure and
reload them into their register at the return, with no prologue/epilogue code
of its own.

## Constraints

Every MIR operand and result carries a constraint derived from the
instruction's operand spec (`make_operand_constraint()`,
`make_result_constraint()`): a register class, a fixed register, or state.
Two-address instructions tie a result to an operand; the constraint records
the tie on both sides and the allocator honors it. The target adjusts the
constraints to its register model, for instance by keeping narrow values in
wider registers and selecting their width through subregister indices.

## What a register holds above a value

Integer legalization declares how a carrier extends its logical value
using `isel/extensions.py`. Machine instructions can also establish
facts about the bits of a selected value. A target can use those facts
to avoid redundant extensions during selection and combine. See
[the x86 analysis](x86_isel.md#known-register-extensions).

## What happens on failure

A value without a pattern prints `No ISEL pattern for …` and leaves its operand
unset, so the verifier after selection rejects the function. A state without
a pattern raises `NotImplementedError`, including for unused effects.
Patterns raise for inputs they recognize but do not support (widths, calling
convention cases and the like). `scripts/backend_inventory.py` counts both
across a compile database.
