# x86-64 instruction selection

The x86 patterns of `x86/isel/__init__.py`, with address matching in
`x86/isel/_isel_address.py`, switch dispatch selection in `x86/isel/_isel_switch.py`, and
the calling convention in `x86/calling_convention.py`. The
target-independent machinery — selection on demand, the worklists, the state
chain, block arguments — is described in `doc/isel.md`. References are to
function names, which outlive line numbers.

The x86 LLVM parser resolver preserves explicit triples and data layouts and
fills omissions with the fixed defaults in `x86/target_info.py`, independently
of the host. Programmatically supplied modules receive the same normalization
at backend entry. LLVM preparation and MIR lowering then use their owning
modules' parsed layouts; layout-dependent MIR passes require module ownership.

## MIR rewrite boundary

`x86_select_instructions()` accepts legalized generic `MIFunction` input and
returns unscheduled x86 MIR. `VALUE_RULES` and `STATE_RULES` dispatch by generic
operation name and pass native MIR operations to rules. Compound patterns
inspect defining operations, SSA values, real use lists, and block edges
directly. LLVM constants, types, and retained instruction attributes remain
frontend payloads. They do not provide the operand or state graph for selection.
Register-operand builders accept only MIR `Value`s. Constants from opaque
aggregate payloads are selected at the expansion boundary before reaching them.
In `x86/isel/__init__.py`, `_isel_value()` and `_isel_value_now()` accept MIR `Value`s.
Data worklist entries hold those values; state entries hold MIR operations.
LLVM constants are inspected directly inside the `I_Constant` and `I_Global`
rules and never queued.
Instruction handlers take `Operation`; operand and width helpers take `Value`.
The `_isel_*` helper modules use these same native types; their opaque constant
helpers accept LLVM `Constant`s explicitly. Vector operation selection and
opaque vector constant selection have separate entry points.
Every value operation, including constants, enters the same `VALUE_RULES`
dispatch. Arithmetic and conversion handlers choose scalar, vector, or fp80
lowering internally; there is no type-based interception before opcode dispatch.

Scalar pointer register and memory widths come from `LegalizedScalarType`.
Logical address spaces remain available for ABI and intrinsic validation.
Integer comparisons, casts, and memory accesses still use their logical
widths where required, independently of their carrier width.

The selector copies generic ABI constraints from entry/exit arguments and
call operands/results, and preserves explicit state edges. Its output includes
the register constraints, call clobbers, stack
objects, and callee-save values required by the existing machine passes.
`x86/isel/lowering.py` owns the convenience LLVM-to-generic-to-x86 pipeline;
callers wanting per-phase hooks use `cg_test.py`.

Coverage is transitional. Vector and memory legalization run on generic MIR;
loop strength reduction remains an explicit LLVM pass before transfer.
`x86/parse.py` accepts both dialects, including the `I_X86FloatNeg`,
`I_X86FloatAbs`, and `I_X86FPToUI64` preparation operations, so every MIR
boundary can be inspected with `cg_test.py`. Generic types and attributes
are described in `doc/isel.md`; the machine syntax below is unchanged.
For executable standalone captures and single-pass tests, see
[mir_tests.md](mir_tests.md).

## Non-negative integer-to-float conversions

Scalar `uitofp nneg` uses the signed conversion at the input width: negative
inputs are poison, so the signed and unsigned interpretations agree on every
defined input. The same shortcut applies when known extension facts prove the
sign bit zero, including a zero-extended i32 converted to floating point from
i64. The fact must cover the sign bit of the LLVM input, not merely the
unspecified upper bits of a physical register. AVX-512F targets can convert
unrestricted unsigned i32 and i64 with scalar EVEX conversions, including
folded loads of the exact input width. The upper SIMD lanes are unused,
and the false-dependency pass chooses the merge register. The scalar EVEX
constraints use the allocator's whole XMM register model. Without AVX-512VL
the result stays in the low XMM bank, where the full-width spill and reload
can use VEX moves. Other targets
widen unsigned i32 to signed i64. On those targets unsigned i64 to float uses the
rounded-half sequence (convert `(x >> 1) | (x & 1)`, double it, select by
the sign); to double it takes LLVM's five instructions instead of that
sequence's thirteen: `movq` the value into a vector, `punpckldq` its halves
into the mantissas of 2**52 and 2**84 (the exponent words come from the
constant pool), `subpd` those two biases, exactly, and add the two lanes
(`shufpd`, `addsd`), the only rounding (`_isel_u64_to_double()`).

`test/x86/arith/fp_conversion_nneg.mi` covers both FP precisions,
unrestricted unsigned inputs, zero-extension, and a masked source;
`cg.u64_to_double.t` checks the double sequence at run time against the
signed-conversion reference, and `u64_to_double_asm.mi` its code.

## Round trips through an integer

A scalar `sitofp`/`uitofp` of an `fptosi`/`fptoui` of a float or double
truncates toward zero, as C's `(float)(long)x` does. Selected one by one,
the value goes from its XMM register to a GPR and back
(`cvttss2si`/`cvtsi2ss`), which costs latency for the crossing between the
register files on top of both conversions. `_isel_fp_round_trip()` selects
two packed conversions of the low lane instead and leaves the value in its
register, as LLVM's `lowerFPToIntToFP()` does:

- signed through i32: SSE2's `cvttps2dq`/`cvttpd2dq`, then
  `cvtdq2ps`/`cvtdq2pd`;
- through i64, or unsigned: AVX-512DQ with VL, `vcvttps2qq`,
  `vcvttpd2uqq` and the like, then `vcvtqq2ps`, `vcvtuqq2pd` and the like.
  A `uitofp nneg` counts as signed. Unsigned i64 is lowered before
  selection (`I_FPToUI64`) and keeps that sequence.

The packed forms write the whole register, so unlike `cvtsi2ss` they need
no source for the upper lanes and have no false dependency. Those lanes
convert whatever the register holds and are never read, which assumes
masked floating-point exceptions, as every ordinary conversion here does.

LLVM sees the pair only within one block's DAG; here the conversions may
be in different blocks. Both packed conversions go into the `sitofp`'s
block, and placement moves them like any other operation. Like LLVM, the
rule does not ask whether the integer has other readers, which keep their
own scalar `cvttss2si`. In Misc/pi a float
recurrence runs through such a round trip, and on Zen 4 the GPR crossing
made the loop's critical path longer than llc's.
`test/x86/arith/fp_round_trip.mi`, `fp_round_trip_asm.mi` and
`cg.fp_round_trip.t` cover the cases, the last with a runtime oracle.

## Values and registers

- **Every integer lives in a 64-bit register**, whatever its LLVM width, and
  every `float`/`double` in an XMM register. A narrow value is represented by
  its low bits; what the register holds above them is unspecified.
  `_adjust_regop_constraint()` and `add_reg_res_direct()` turn the x.gr32, x.gr16
  and x.gr8 constraints of the instruction specs into x.gr64 with a subregister
  index, and x.fr32/x.fr64 into VR128.
- **Consequences.** `trunc` is free (`Forward`). Narrow loads zero-extend
  (`movzbl`, `movzwl`) so that the whole register is written, or
  sign-extend where more of their users sign-extend them. Where the high
  bits matter, selection extends explicitly (`_isel_extended()`):
  `sext`/`zext`, narrow `inttoptr`, division and remainder, right shifts
  (zero-extending for `lshr`, sign-extending for `ashr`) and `llvm.abs`.
- **Known extensions.** [The register analysis](#known-register-extensions)
  records that any 32-bit write clears bits 32 to 63. `movzx`/`movsx`
  extend from 8 or 16 bits and pass a narrower fact of
  their operand on; `setcc` leaves 0 or 1 in the low byte; `and` with a low
  mask, constants and right shifts by a constant leave the bits above them
  defined, and `shr` moves its operand's zero extension down, a left shift
  and a scaled index up. A LEA summing zero-extended terms is zero above
  the widest of them plus one bit per further term. Dword adds and
  multiplies likewise bound their result by the input widths, so a narrow
  byte product can feed a wider logical right shift directly. `_isel_extended()`,
  `sext` and `zext` skip an extension that is
  already true (a `zext` then forwards its operand). A `zext` of a `trunc`
  does so too where the truncated value fits, by the `nuw` flag or the range
  metadata of its load, and its register is zero above it: a C `bool` loaded
  and passed as a `zeroext i1` argument is a `movzbl` alone, as in llc
  (`_zero_after_truncation()`). Combine removes the
  `movzx`, `movsx`, `movl %r, %r` and masking `and` that turn out redundant
  once block arguments are known — a 32-bit loop variable extended to 64
  bits, for instance. Late combine enables facts through transparent
  forwarding cycles, so a byte-table index carried unchanged around a loop
  needs no clearing move when each entering definition is a
  32-bit write. A raw truncated input still needs its extension; an LLVM
  integer width alone promises nothing about the upper physical bits.
  Keep cycle inference disabled before allocation: bypassing an extension
  there can widen a preserved value and its spill slot. Late inference
  removes redundant physical self-copies after locations and slots are fixed.
  Operations whose low result bits depend only on the low operand bits use
  32-bit instructions for narrower values: constants
  (`movl`, also the `%al` count of a variadic call, which can then share a
  register with another zero), `add`, `sub`, `and`, `or`, `xor`, `mul` and
  left shifts. As an exception, `add`, `sub`, `and`, `or` and `xor` fold an
  eligible byte/word load using the native 8/16-bit memory form, preserving
  the exact access width. Commutative operations try either source; `sub`
  only folds its right source. The logical result width already makes every
  upper bit unspecified, even with multiple uses; a later `zext`/`sext` still
  defines those bits explicitly. x86 has no `add r32, m8` with implicit
  zero-extension. A genuinely wide operation on an extended narrow load is
  left wide; this rule does not analyze demanded bits through casts.
  This is legalization's promotion, not a choice of selection: a narrow
  integer has a 32-bit carrier, and its `add`, `sub`, `mul` and logic
  compute in it (`operation_bits`, doc/isel.md). So narrow arithmetic
  forms a `lea` as 32-bit arithmetic does, where no load folds and no flag
  is wanted: `i8` `a + b` is `leal (%rsi,%rdi), %eax`, a shift by 1 to 3
  or a product by 3, 5 or 9 scales an index, and the terms of the address
  expand as 32-bit ones (`_promoted_integer()` in
  `x86/isel/_isel_address.py`); the low bits of the sum are the value.
  The forms that read or write memory stay real byte and word
  instructions (`addb (%rdi), %al`, `addb %sil, (%rdi)`), as do the
  comparisons below. Widened flags stand in for no narrow
  `test`, since they describe the 32-bit result; the new narrow memory forms
  also retain separate comparisons for now.
  Comparisons of narrow values are narrow (`cmpb`, `testw`), since the high
  bits are garbage.
- **Extensions compared with LLVM.** Outside vectorized functions, which
  the scalar vector fallback expands lane by lane (doc/x86_vectors.md),
  we and llc emit about as many `movsx`/`movzx`; the excess is in a few
  shapes, handled in this order:
  1. a load with an extension and other users loads unextended and then
     extends: the generic rewrite lets the extension take it
     (`free_load_extensions`, doc/isel.md);
  2. signed `i8`/`i16` division by a constant extended, widened to 64 bits
     and multiplied by a 32-bit magic number: the dividend's extension now
     loads, and the magic number of the value's width goes into a 32-bit
     `imul` (Arithmetic, below);
  3. switch selectors were always sign-extended for the ordered comparisons
     of a split: small switches now compare one cluster after another and
     zero-extend (doc/switch_lowering.md);
  4. extensions of extensions fold (doc/isel.md).
  5. a narrow load that its users sign-extend more often than they
     zero-extend loads with `movsx` (`_sign_extended_by_users()`, after
     LLVM's ExtendUsesToFormExtLoad), so a comparison in a loop reads it
     as it is instead of extending it every iteration. Promoted arithmetic
     and logical right shifts vote for sign and zero extension too; their
     count operands do not vote. Ties retain zero extension, and mixed users
     still receive whichever explicit extension they require;
     a trial promotion of shared byte loads through closed block-argument
     graphs to a signed 64-bit view was rejected by the full-suite byte
     check. It removed the hash loop's separate MOVSX while preserving
     exact accesses and state order, but regressed mafft and anagram.
     The current split load/extension representation remains. The task-5
     benchmark entry records the negative result; `shared_byte_load.mi`
     and its assembly/runtime companions retain the signedness, volatile
     overwrite, upper-bit observation and frozen-poison guards for future
     work on a costed version.
  6. a comparison result read as more than a byte goes into a register
     zeroed in front of the comparison before allocation
     (doc/x86_flags.md), instead of `setcc` and `movzbl`;
  7. a wider load followed only by low masks or truncations reads the narrow
     bytes in generic rewriting (doc/isel.md). A bitfield such as GCC's
     `rtx.code` then uses `movzwl (mem)` or, for an in-range comparison,
     `cmpw` against memory. Atomic, volatile and full-width users keep the
     original access.
- **Undef and poison** select as zero (`_match_immediate_simple()`) where
  the instruction takes an immediate, and as an `ARBITRARY` instance of
  their own otherwise, which costs neither an instruction nor a register
  (doc/arbitrary_and_undef.md).
- **Copies, spills and reloads keep the width.** A value whose type has a
  subregister index (`x.gr64<sub_32bit>`, `<sub_16bit>`, `<sub_8bit>`,
  `<sub_8bit_hi>`) is narrow: the allocator copies it with `movl`, swaps two
  of them with `xchgl`, and spills it to a 4-byte slot with `movl` both ways
  (`is_narrow()`, `make_copy()`, `make_spill_slot()`, `spill()` and
  `reload()` in `x86/mutate.py`), without the REX.W prefix and in a smaller
  frame. A 32-bit write zero-extends, so no partial register is written;
  the copy, and a reload, are narrow values again, as is an argument the
  allocator adds for one, so a chain of them stays narrow. What these moves
  change is the upper half of the register, which they clear, and nothing
  reads that but as zero: the facts of `x86/extension_analysis.py` say a 32-bit
  write leaves zeros there, and zeros above a value survive. A sign
  extension above bit 31 would not. Only a block argument, the meet of its
  incoming values, can have one with a narrow type, and
  `_widen_sign_extended_arguments()` (`x86/regalloc.py`) makes such an
  argument a full register value before allocation; selection itself gives
  `phi`s full registers. A narrow value that an instruction with a memory
  form reads as a whole register, such as a zero-extended `i32` subtracted
  from an `i64`, keeps an 8-byte slot (`folded_whole_reads()`), so that the
  instruction can still read it from there (`subq 8(%rsp), %rax`); from a
  4-byte slot `fold_reload()` would read past it and declines.
- **Values read narrow move narrow.** A value of a whole register whose
  readers all read 32 bits or fewer of it moves as a narrow value too
  (`narrow_reads()` in `x86/mutate.py`, before allocation): an `i64` read
  truncated, the 64-bit result of a load or an argument register of an
  `i32` argument, and the `phi`s of `i32` and narrower values, to which
  selection gives whole registers. A reader is an operand of a subregister
  (`operand_bits()`), the base or index of a 32-bit `lea`, of whose sum only
  the low half is kept and depends on the low halves of its terms alone,
  or an edge into a block argument that is narrow or read narrow itself;
  the analysis starts from every candidate and drops those read whole and
  then what reaches a dropped argument, so loop arguments that only read
  each other stay narrow. The arguments of the exit block, what the
  function returns and the callee-saved registers it gives back, count as
  read whole. Such block arguments become narrow values by type; the
  results of instructions keep theirs, which says what the instruction
  writes and which emission prints, and `_NarrowMoves`
  (`x86/regalloc.py`) copies, swaps and slots them as narrow values, and
  gives the arguments the allocator adds for them a narrow type
  (`RegAllocContext.stand_in_type`). Nothing reads the upper half these
  moves clear, so the facts of zeros that a reload or copy has instead are
  true and none of a reader's change. Late combining removes `movl %eax,
  %eax` where every reader of its result is an operand of 32 bits or fewer;
  a reader through a block argument counts as whole there, so the facts of
  the arguments behind it, which other rewrites may already have used,
  stay true. Values of 64 bits that something reads whole, among them the
  callee-saved registers', pointers, and the arguments of calls and the
  returned value, which selection passes as whole registers whatever their
  type, and
  values sharing a slot with one (doc/regalloc.md) keep `movq` and
  8 bytes.
- **A spilled boolean is stored by its SETCC.** After allocation and its
  edge moves, `store_spilled_setcc()` (`x86/setcc_spill.py`) replaces a
  `setcc` whose one reader is the only store to a slot by `setcc` into the
  slot, where nothing accesses the slot between the two; the slot shrinks
  to one byte. Every read of it has to be byte-wide: a byte store does not
  forward to a wider load, which would wait for the store to complete. A
  memory form reading the low byte qualifies, and a 32-bit reload whose
  readers all read only the low byte becomes `movzbl`. miniGMG's `smooth`
  combines 30 such booleans per row, two at a time, after a call; llc
  stores them the same way.

## Known register extensions

A value narrower than its register is defined only in its low bits. Whatever
reads the bits above — a right shift, an extension, a comparison of the whole
register — has to make them definite first, unless the instruction that
produced the value left them zero or copies of its sign already.
`x86/extension_analysis.py` keeps track of that:

- An `Extension(bits, kind, width)` says that bits `bits` to `width - 1` are
  zero or sign copies. The facts describe the register, not an LLVM type, and
  they are attached to MIR values, not to the value map: several LLVM values
  may select to one MIR value (`Forward`), and a value zero-extended from 8
  bits is zero-extended from 16 as well.
- `KnownExtensions` computes the facts of a value on demand using the x86
  instruction rules for operation results. A block argument has the facts all its
  incoming values share. With `infer_argument_cycles=True`, transparent cycles
  of forwarding arguments meet their entering definitions' facts instead of
  treating a backedge as unknown. Each contributing component must have a
  path to a real definition; a separate unseeded cycle cannot borrow another
  input's guarantee. Operations remain boundaries governed by the x86
  transfer rules. Unknown
  entry bits, unresolved edges and unseeded cycles establish no facts. The
  default stops at cycles, preserving value boundaries until a consumer
  explicitly chooses the stronger analysis.
- Selection asks before it extends and skips what is already true. It sets
  `infer_block_arguments=False`: incoming edges are built lazily, so even if
  every current input is extended, a later edge can invalidate that fact.
  This restriction also applies when looking through another operation's
  operands. The combine pass uses a fresh analysis with inference
  enabled once the whole function is selected, removing extensions that
  turned out redundant.

## High-byte registers

Bits 8 to 15 of RAX, RBX, RCX and RDX have names of their own: AH, BH, CH
and DH. A Huffman decoder stores the symbol of a table entry while the
entry's low byte shifts its bit container (`movb %ah, (%rdx)`), and a byte
histogram indexes its second table with the second byte of a loaded word
(`movzbl %dh, %esi`). Without the names each takes a copy and a shift
first.

- **Selection.** `x86/combine.py` matches what LLVM matches on x86-64: a
  `MOVZX32rr8` or a byte store `MOV8mr` whose operand is a shift right by 8
  (`SHR` or `SAR`, 32 or 64 bits) without flags anyone reads and without
  another reader (`srl_su`) becomes `MOVZX32rr8_NOREX` or `MOV8mr_NOREX`,
  which read the shift's operand in place. The masks reach it as
  `MOVZX32rr8` (`_combine_mask()`), the stores after their extensions are
  stripped. A shift that something else reads stays: the high-byte read
  beside it would only add constraints.
- **Encoding.** No instruction that names AH, BH, CH or DH can have a REX
  prefix, and every register numbered 8 to 15, at any width, needs one, as
  do SIL, DIL, BPL and SPL. In an address too: `movb %ah, (%r9)` does not
  exist. So the other registers of these instructions must do without one
  as well. LLVM's forms say so in their classes, which the generator
  takes over: `MOVZX32rr8_NOREX` reads `GR8_NOREX` and writes `GR32_NOREX`,
  `MOV8mr_NOREX` stores `GR8_NOREX` through `i8mem_NOREX`, an address of
  `GR64_NOREX` registers.
- **Constraints.** The high byte is a subregister operand,
  `x.gr64_abcd<sub_8bit_hi>` (`add_high_byte_op()`): a value of a 64-bit
  register of RAX to RDX, read through `sub_8bit_hi`. The extension's
  result is `x.gr64_norex<sub_32bit>`. `i8mem_NOREX` becomes a
  `NoRexAddress`, whose base and index operands ask for `x.gr64_norex`.
  The verifier checks after allocation that every register lies in its
  operand's class; with these classes none of an instruction naming a high
  byte needs a REX prefix. Emission checks the same from the registers it
  prints (`_check_high_byte_encoding()`), so the two cannot disagree
  silently. Reload folding leaves a high-byte operand alone: the byte lies
  at offset 1 of the slot.
- **Getting values into the classes.** The allocator gives a value a
  register of its own class and moves it only within that class, so the
  value has to carry the class its readers need. Before allocation,
  `constrain_operand_classes()` (`regalloc/class_constraints.py`) gives
  each value read by an operand of a smaller class that class, as LLVM's
  instruction emitter does with `constrainRegClass()`, or a copy in that
  class in front of the reader. The copy is taken where narrowing would
  leave fewer than 4 allocatable registers (LLVM's `MinRCSize`), where the
  value lives beyond its block (edges out of its block count as its end),
  and where, at some point of the value's life in the block's order, the
  values already narrowed to the class or to one within it, and the copies
  already made, take all of its allocatable registers: an address in
  `x.gr64_norex` counts the words narrowed to `x.gr64_abcd`, whose
  registers it shares. The count is of what is live at once, not of
  everything the value's life overlaps, so the output pointers of a
  Huffman loop, live through all of it, stay narrowed beside the table
  entries that come and go. A narrowed value keeps the class for its whole
  life, and the allocator cannot split it; a copy holds a register for an
  instruction, which is what LLVM's live-range splitting arrives at. The
  state words of AES rounds, each read for all four of its bytes and
  overlapping the next round's, would otherwise fill RAX to RDX between
  them and spill the rest. The combine copies a fixed register
  outside the class first, such as an argument in R8: the verifier does not
  let a fixed register feed an operand whose class it is not in.
  `copy_register_class()` answers with the narrowed class, so preservation
  copies and split loop invariants stay in it. An edge hands the value to a
  block argument, which has a class of its own: what the edge recreates or
  copies for it may be in any register its instruction writes
  (`_set_register()`). A reload for
  a reader of a wider class lands in the value's own class
  (`_reload_class()`), and a restored or copied value keeps the class where
  its register lies in it (`_keep_class()`). A value that still arrives
  outside an operand's class, restored into a fixed register for another
  reader for instance, is copied into it for that operand
  (`_copy_into_class()`).
- **What is left.** The limit counts only values narrowed within one
  block in their scheduled order, and the copies made before a value is
  decided on, not those its later readers will need: values narrowed early
  can fill the class, so that a later copy spills one of them
  (`copied_twice` in `test/x86/regalloc/regalloc_high_byte_classes.mi`).
  A value read by two high-byte operands, and not narrowed, takes a copy
  for each where one would serve both. Fixed registers of the class, such
  as RCX for a shift count or RAX and RDX for a division, take from the
  same four without being counted, and neither the pressure scheduler nor
  the allocator's choice of what to spill sees the class. A narrowed value
  read across a call needs RBX or a spill. LLVM's third use,
  `xor %ah, %al` for the last step of a parity computation, is not
  selected, nor are 16-bit shifts.

## Fixed vectors

Fixed vectors use XMM registers, with SSE2 selection in `_isel_vectors.py` and
wide memory legalization in `vector.py`. See [x86_vectors.md](x86_vectors.md)
for supported operations, representation, benchmark priorities and the remaining
legalization/ABI work.

## Switches

`lower_x86_switches` supplies the policy for `isel/lower_switch.py`, which
materializes the plans described in `doc/switch_lowering.md` before scalar
legalization. The policy enables equality/range decisions, signed
splits, destination masks, constant phi results, affine maps, packed constants
and masks selecting between two integer constants. Multiple phi results share
one index and its guards. Floating-point constants are supported when every
case in a result group supplies the same encoding. Jump tables are enabled by
default; memory result tables remain disabled. `X86Policy.jump_tables` and the
LLVM function attribute `"no-jump-tables"="true"` can disable indirect dispatch.

Jump-table entries select outgoing edge slots owned by the dispatch block (see
`doc/switch_lowering.md`). Position-independent selection emits a RIP-relative
table base, a signed 32-bit offset load, an add and `JMP64r`. Static ELF
selection uses one `JMP64m` whose indexed displacement names the table.
Repeated complete transfer actions share an outgoing slot, preserving
their phi/state inputs. The table load consumes
the dispatch block's state and supplies every outgoing edge, keeping the load
below the unsigned bounds check. A 32-bit selector with a zero cluster base
gets an explicit 32-bit move to clear unspecified upper register bits before
addressing. Unreachable default holes reuse a defined action.

The initial jump-table cost is two comparison/branch units plus any required
range check, a coarse estimate for the base/load/add/indirect-jump sequence.
A table qualifies when at least 10% of its range are cases, or 40% in an
`optsize` or `minsize` function (`X86Policy.jump_table_density`), LLVM's
thresholds; until benchmarks say otherwise we follow them rather than tune.
Profile-aware indirect-branch costing and tuning remain future work. See
`doc/x86_emit.md` for table encoding and relocation assumptions.

Lowering accepts integer selectors of 1 through 64 bits. It sign-extends the
selector once, to 32 bits or, when wider, to 64, and tests at that width:
case bounds are signed, so they fit an immediate there, and a signed split is
`cmp` and `jl` without a bias. A cluster's index `selector - base` lies in
`[0, size)` exactly for the cluster's values, since clusters do not wrap in
signed order, so the range test needs no masking. At 64 bits a bound that
does not fit 32 bits goes through a register. Computed results take the
index zero-extended to 64 bits. Packed values use a guarded variable shift;
a destination mask is one `bt` of the index in the mask, with CF telling.
An exhaustive mask node takes its last action without another test. Range
checks remain unless the planner proves them unnecessary on that path.
Arithmetic result operations wrap at their result width.

Costs are estimates. A mask costs the same as a comparison (`bit_test_cost`
0): `bt` and `jb` are two micro-ops where `cmp` and `jcc` fuse into one, but
a mask replaces several comparisons and their branches. LLVM decides by
count instead (`isSuitableForBitTests()`: a mask where a tree would take
three comparisons for one destination, five for two, six for three), and
richards' state dispatch, three destinations over 0 to 7, gets masks either
way. Since the micro-ops are not counted, a mask has to save a comparison
to be a candidate: one destination takes two comparisons or more
(`min_bit_test_comparisons`, LLVM's `getMinimumBitTestCmps()`). Masks of one
value each would only add the index subtraction and the mask constants, and
with equal costs they used to win over comparisons of the invariant
selector in `ZSTD_compressBlock_lazy2_row`.

`lower_x86_switches()` creates real generic MIR blocks and edges as each plan
is chosen. Internal edges carry state; final edges carry the original or
computed block arguments. Reachability cleanup removes bypassed blocks unless
another reachable edge needs them. LLVM remains unchanged. There is no planned
predecessor map or switch-plan storage in the selector: it walks `block.ins`.
The lowered graph is printable with `--stop-after=x86.isel.lower_switch.lower_x86_switches`.

`I_BitTest` exposes a word bit test returning i1, which selection uses as `bt`
flags directly for branches and conditional moves. `I_JumpTable` takes a bounded
i64 index and owns ordinary successor edges via its block. `_isel_switch.py`
only selects these two operations; it does not construct decision blocks.
Generated arithmetic and FP constants pass through ordinary scalar legalization.

## Atomics

`x86/isel/_isel_atomics.py` selects atomic memory operations as LLVM's X86
lowering does. It reads ordering and scope from the generic typed atomic
records (`doc/isel.md`), and RMW names from `AtomicRMWProperties`, without a
dynamic attribute dictionary. x86's ordinary loads and stores are acquire and release, so
atomic loads and non-`seq_cst` stores are plain moves; locked instructions
are full barriers.

| LLVM | x86 |
|---|---|
| `fence seq_cst` | `mfence` |
| other fences, `syncscope("singlethread")` | nothing; the state chain keeps the compiler's order |
| `store atomic ... seq_cst` | `xchg`, which later loads cannot pass |
| `cmpxchg` | `lock cmpxchg`, expected value in RAX; success is `sete` |
| `atomicrmw xchg` | `xchg` |
| `atomicrmw add`/`sub`, old value read | `lock xadd`, of the negated operand for `sub` |
| `atomicrmw add`/`sub`/`and`/`or`/`xor`, old value unread | `lock add` etc. on memory, immediate where one fits, `lock inc`/`dec` for a step of one where the policy allows |
| the same, result only compared as its flags decide | the LOCK form and `setcc` of its flags, or a branch on them |
| other `atomicrmw`, `and`/`or`/`xor` whose old value is read | a loop of `lock cmpxchg` before selection (doc/isel.md, "Read-modify-writes as compare-exchange loops") |
| `atomicrmw xchg` of `float`/`double` | `xchg` of the bits |
| `atomicrmw or`/`and`/`xor` of one bit, 16 to 64 bits, the old value read only for that bit | `lock bts`/`btr`/`btc` and `setb`, or a branch on CF |
| `atomicrmw xor` of the sign bit, old value read beyond that bit | `lock xadd` of it |
| `llvm.x86.atomic.bts`/`btr`/`btc` and their `.rm` forms | the same bit tests |
| `cmpxchg` of `i128` (CX16) | `lock cmpxchg16b`, expected value in RDX:RAX, new one in RCX:RBX |
| `load atomic` of `i128` | with AVX one aligned vector load; else `lock cmpxchg16b` of zero with zero |
| `store atomic` of `i128` | with AVX one aligned vector store, `mfence` after a `seq_cst` one; else a `lock cmpxchg16b` loop |
| `atomicrmw` of `i128` | a `lock cmpxchg16b` loop after two plain loads |

Each takes and makes a state; the generator gives `LCMPXCHG*`, `XCHG*rm`
and the fences the memory effects LLVM infers from their patterns, and the
emitter writes the `lock` prefix that LLVM's encoding flags carry. Widths
are 8 to 64 bits, and 128 with CX16. `native_atomic_rmw()` in
x86/isel/_isel_atomics.py says which read-modify-writes are selected as
above; isel/atomic_expand.py makes the others loops, those of `half` and
`bfloat` computed in `float`. Not done: atomic floating-point and vector
loads and stores, and `i128` atomics without CX16 or 16-byte alignment,
which LLVM makes libatomic calls (`__atomic_*_16`); they raise.

### Atomics of 128 bits

`x86/isel/atomic_pairs.py` lowers the atomic accesses of `i128` among the
lowering rules, before wide integers become i64 limbs, which leaves atomic
accesses whole (doc/wide_integers.md). A `cmpxchg` becomes
`x86.cmpxchg_pair` of the expected and new values' halves, low first,
with a struct `{i64, i64, i1}` of the old halves and success, which the
`extractvalue`s read joined; selection makes it LOCK CMPXCHG16B with its
fixed registers and SETE, and fills the struct's parts as for `cmpxchg`.
A `cmpxchg` read whole raises: wide integers have no `insertvalue`.

With AVX an aligned 16-byte vector access is atomic, as Intel and AMD
document and LLVM relies on: a load is a volatile `<2 x i64>` load and
its two lanes, a store one of the joined lanes, and `fence seq_cst` after
a `seq_cst` store. Without AVX a load is the compare-exchange of zero with
zero (it writes, as in LLVM) and a store an `atomicrmw xchg` whose result
nothing reads. The compare-exchange expansion then makes that and every
other RMW of `i128` a loop; `atomic_widths()` adds 128 to its widths with
CX16, and its first load is plain above 64 bits, two `mov`s, as the
exchange checks what they read. LLVM uses `lock or $0, (%rsp)` as the
`seq_cst` fence where `mfence` comes here. The flags of CMPXCHG16B are
recomputed from its SETE (`_flag_of_setcc()`, doc/x86_flags.md).

### Locked bit tests

`x86/isel/atomic_rewrites.py` runs among the lowering rules, before the
compare-exchange expansion, as LLVM's
`X86TargetLowering::shouldExpandLogicAtomicRMWInIR()` and
`emitBitTestAtomicRMWIntrinsic()` do. An `or`, `and` or `xor` of 16 to 64
bits that sets, clears or flips one bit, a constant or `shl 1, %n`, and
whose old value only `and`s with that bit read, becomes
`llvm.x86.atomic.bts.rm`, `btr.rm` or `btc.rm` of the bit's position:
LOCK BTS, BTR or BTC, whose CF is the old bit. An `icmp eq/ne` of the
`and` with zero compares the intrinsic's i8 instead, which selection
reads as CF; another reader of the `and` reads `zext(bit) << position`.
A variable position is masked to the width: `shl` is poison beyond it,
and BT with a register operand on memory would address another word.
Bytes have no BT and stay loops, as in LLVM. The `llvm.x86.atomic.bts`,
`btr` and `btc` intrinsics that return the bit in place become the `.rm`
form shifted back, and `.rm` selects the immediate form for a constant
position below the width.

An `xor` of the sign bit whose old value is read otherwise becomes an
`add` of it, the same operation, which is LOCK XADD rather than the loop.
LLVM uses XADD also where only the bit is tested; BTC and SETB are
shorter there.

### Flags of locked read-modify-writes

`R_ATOMIC_FLAG_TEST` of the same module takes an `add`, `sub`, `and`, `or`
or `xor` whose result is read only by comparisons the flags of its LOCK
form decide, as LLVM's `shouldExpandCmpArithRMWInIR()` does, and makes it
`llvm.x86.atomic.<op>.cc` of that condition: the LOCK form on memory and
SETcc of the condition, its readers comparing that byte with zero. Read
may be the new value `op(old, v)`, compared with 0 for equality or with 0
or -1 for its sign, or the old value compared as that condition: `old ==
v` for `sub` and `xor`, `old == -v` for `add`, and, for `sub`, any integer
comparison of `old` with `v`, which is that of `cmp`. All comparisons must
test one condition or its negation. LLVM leaves out the sum of an `add`,
any `sub` comparison beyond equality, and more than one reader. A step of
one is `lock inc` or `lock dec` where the condition does not read CF and
the policy uses INC and DEC, as for an RMW whose result is unread.

Where the old bit is read both as a value and as a condition, the SETB
of the value and the condition share CF, and a shift between them
clobbers it. The bit test cannot be repeated; `recompute_flags()` gives
`bt $0` of the SETB's zero-extended byte, CF again, and the same for the
ZF and SF of the other locked tests. Where no SETcc reads the flags, as
for a branch after a call or a join, the scheduler adds one right after
the locked instruction and tests its byte there (`_capture_flags()`,
doc/x86_flags.md).

## ELF function and data sections

`-function-sections` and `-data-sections` give definitions separate input
sections for linker garbage collection. Their names use the LLVM
section-kind prefix and the ELF symbol spelling. A function's profile or
attributes can choose `.text.hot` or `.text.unlikely`. An IR section
prefix such as `startup` also survives transfer and MIR captures.
An explicit section keeps its name and can collect multiple definitions
with compatible flags. Ordinary and thread-local data use their own
read-only, writable, zero-fill, and relocatable read-only section kinds.
Address-insignificant literals can share mergeable string or fixed-width
constant sections. A common symbol still uses `.comm`.

`-unique-section-names=false` keeps the section-kind name and uses the
assembler's `unique` identifier when independent sections need the same
name. A non-deduplicating group keeps the symbol suffix because both
assemblers require COMDAT selection for a grouped section with a numeric
identifier. `llvm.used` symbols get ELF retention flags.

Jump tables belonging to a separately sectioned function go in their own
read-only section. Mergeable pool constants can be shared and any remaining
pool constants of a removable function follow its jump table. The function
and its associated data keep their COMDAT membership where applicable.
The FDE refers to the function's code section. Its LSDA, when present,
uses the corresponding `.gcc_except_table` section and links to the
function with `SHF_LINK_ORDER`, as llc does with modern binutils enabled.
DWARF groups ranges by the actual section identity, including numeric
identifiers when section names repeat.

## Inline assembly

File-scope `module asm` is emitted once before generated functions and data.
The block starts in `.text`, is delimited by `#APP` and `#NO_APP`, and
restores the text section and AT&T syntax afterward. The assembly text keeps
its original bytes. Fragment options such as `target_cpu` and
`target_features` survive LLVM and MIR round trips. As with LLVM's
external-assembler path, those options do not add X86 directives to the
assembly stream.

The target emits its generated instructions in AT&T syntax. With
`-x86-asm-syntax=intel`, the preamble explicitly selects AT&T before that
code and selects Intel syntax inside the file-scope assembly block. An
LLVM `asm inteldialect` call stores its dialect through selection and MIR
printing. Its template selects the Intel alternatives, substitutes Intel
registers, addresses and immediates, and restores AT&T before any
generated instructions or flag reads.

A call of inline assembly becomes `INLINEASM` (`x86/inline_asm.py`,
selection in `x86/isel/_isel_inline_asm.py`). ABI planning leaves such a
call alone: its constraints say where its operands go. The operation takes
the call's state and makes one, whether or not the assembly has side
effects, so it stays where the program put it; it carries the clobbered
registers as a mask the allocator and scheduler read as they do a call's.
It is no call: it has `MI_CLOBBERS`, whose mask register allocation,
scheduling and the verifier read, but not `IS_CALL`, so it gives the
function no aligned frame, no `vzeroupper` in front of it, no call site in
the exception table, and tail duplication may copy it. Unlike a call, it
may write its clobbers before reading its operands, so the allocator keeps
its operands and results out of them unless a constraint fixes one there
(doc/regalloc_operations.md, "Operands and results of inline assembly").

Without AVX-512VL, a fixed XMM or YMM register above 15 takes a vector
or floating-point input through a ZMM copy. The asm names the requested
view and defines the whole register. An extract takes the low 128 or
256 bits of a result. The ZMM transfer is visible to vzeroupper insertion.

LLVM numbers the constraints outputs first. A direct output is a result,
a struct of results where there are several (the parts of the call, as for
the overflow intrinsics); an indirect output (`=*m`) and each input take
the call's arguments in order:

| Constraint | Operand |
|---|---|
| `r`, `q`, `l`, `g` | a general-purpose register of the value's width, with bitwise transfers for float and double |
| `Q` | the same from RAX, RBX, RCX and RDX, which have a high byte (`x.gr64_abcd`) |
| `R` | the same from the eight legacy registers (`x.gr64_norex`); for `i8` from RAX, RBX, RCX and RDX, as in llc |
| `x`, `v`, `Y` (`float`, `double`, a vector of 128 bits) | an XMM register |
| `x`, `v`, `Y` (a vector of 256 or 512 bits) | a YMM or ZMM register of the corresponding width |
| `{eax}`, `a`, `b`, `c`, `d`, `S`, `D` | the named GPR family at the operand type's width; high-byte names address the high byte for `i8` |
| `{xmm1}`, `{ymm1}`, `{zmm1}` | that vector register; its width must match the vector type, as in llc. Integer and pointer transfers to and from XMM16–31 use EVEX VMOVD or VMOVQ. |
| `{k0}` through `{k7}`, `^Yk` | a named mask register or the writemask class (k1 through k7), for a scalar integer |
| `0`-`9` | the output's register, tied; an output in memory shares its memory |
| `=&r` and the like, `+&r` | an early-clobber result, in a register of its own apart from every input but its tied one (doc/mir_verify.md); a named output (`=&{eax}`) keeps its fixed register |
| `i`, `n`, `e` and the like, with a constant | an immediate, `$42` |
| `i` with a symbol | a relocatable immediate, with a constant addend when present |
| `^Ws` | a global symbol with an optional addend, or a block label. Use `${N:p}` for a bare global symbol |
| `p`, `ip` | an effective address with `${N:a}`. `ip` first tries the immediate form |
| `={@ccc}` and other `={@cc…}` outputs | an integer 0 or 1 from the requested x86 condition |
| `*m` (`=*m`) | memory at the argument's address, e.g. `8(%rax,%rcx,4)` |
| `r\|m`, `x\|m`, `=*r\|m,0` | alternatives chosen together for all operands |

A comma between alternatives in a source constraint becomes a bar in
LLVM IR. `isel/inline_asm.py` tries one column at a time, repeating each leading
modifier across its row. All rows have the same length except ties,
labels and clobbers, which do not choose. A read-write output (`+` in
the source) comes with a matching input. The tie of `=*r|m,0` names
the same memory, already initialized by the caller. Even an empty
template keeps the operation, its state, operands and clobbers.

A column has to work as a whole. Parse it as ordinary constraints and
check the bindings against the types, target registers and constants
before adding any operands. Indirect operands use their existing memory
and direct outputs need registers. Prefer immediates for constants and
foldable loads for memory inputs, minimizing register inputs, first on
ties. Selection never creates a slot just to satisfy a memory constraint.
Only the chosen bindings reach machine IR.

For a direct `rm`, `g`, `imr` or `xm` input, selection can read an
exact-width load at the asm. The read must have one user in its block
and cross no effect outside its group of parallel reads. Use the load
matcher to exclude volatile, atomic, extending or cyclic reads. Contract
each chosen load out of the input state and map its state to the asm
result. Column choice tries these same contractions without creating
joins. An operand modifier keeps the direct input in a register.

A template can write through a pointer before reading the input. Clang
can preserve the original value in a temporary in this case. Reading the
source in place could silently substitute the new value. Keep a separate
load with a memory clobber or unless `accesses_disjoint()` proves that
every indirect output is separate, using its real `elementtype` size.
This restriction concerns the original load. A private spill slot cannot
be written through the original pointer.

Unlike llc, which can store a direct value to a temporary and then read
it back, we prefer a register to that round trip. A template allowing
two memory inputs must accept them together. Clang 23 passes both inputs
of a two-input `rm,rm` comparison in memory and its assembler rejects
the resulting memory-to-memory comparison.

An untied direct input that still accepts memory prints as `"o2:64:m"`
for operand 2 reading 64 bits. Only plain template references qualify.
Width, high-byte, vector and other modifiers keep the register spelling,
even in an unselected dialect variant. For a separate memory column,
permission requires the other rows to stay identical. Grant at most one
such switch, since two alternatives need not be legal together. Ordinary
mixed codes like `rm` in the chosen column stay independent.
Selection and verification use `permits_reload()` for the register class
and width. A mask input such as `^Yk|m` can use a mask register, but the
conversion into that register has no spill-slot form for the asm input.

The allocator can then read an existing spill slot (doc/regalloc_operations.md,
"Reading a spilled operand from its slot"). MIR prints `"m:64:2" slot`
where operand 2 now supplies frame readiness. Resolving the frame leaves
an ordinary address. An indirect output, a tie, a fixed register or an
input in a naked function or with a moving stack pointer cannot fold a
reload. Selection still prefers an immediate, then a load at its original
address, before asking for a register.

These are llc's classes in 64-bit mode, where `q` and `l` mean any
general register. With several of these codes the first of `r`, `q`, `l`,
`Q` and `R` decides, as in llc: `Qr` is Q, so `${N:h}` works with it, and
`rQ` any register; `g` counts only alone. An input in one of the narrower classes goes in through
a copy into the class (`_isel_constrained_register()`), since the value may
be fixed in a register outside it, an argument in RSI. `${N:h}` of an
operand that got a register without a high byte is refused input, as llc
refuses it (`InlineAsmOperandError`, at emission).

Scalar float and double operands constrained to general-purpose registers
cross between XMM and the integer register with MOVD or MOVQ, as do 32- and
64-bit integer and pointer operands in named XMM registers. A vector in a
general-purpose register is rejected. Selection resolves each register
binding once, including the part of the register and any transfer between
register banks. A tied input uses the output's binding. If integer widths
differ, the binding keeps the larger width for allocation and uses the
output width for the default template spelling. Vector legalization keeps
a vector the assembly
reads or makes whole, in one register, as it does at a call
(`_abi_boundary()` in `x86/isel/vector_legalize.py`): a 256-bit one takes
YMM pieces with its graph, and a part of a struct of such results, which
`extract_value` takes, counts as the call's.

Scalar mask operands transfer through KMOV. AVX-512F alone supports
operands up to 16 bits, with KMOVW also used for allocator copies, spills
and reloads. Wider mask operands require AVX-512BW.

An `i1` register input uses a byte register. LLVM can leave bits above
the low bit unspecified. We choose zero for those bits, so wider
template modifiers also read 0 or 1. For a flag output, the template sets
EFLAGS and the emitter appends SETcc inside the same machine operation.
Outputs wider than a byte use MOVZX, so several outputs can read the same
flags. Each flag output occupies its LLVM operand number and has no
printable template operand. Keeping flag capture inside INLINEASM
prevents the scheduler from inserting an intervening flag clobber.

Memory entries carry the ordinary x86 address. The base and index are
register operands subject to clobbers and early-clobber outputs. MIR
keeps the short form `"m1:16"` for a base alone and prints a full address
as `"m:16" 8(#1,#2,4)`. A symbolic stack address participates in frame
layout like a load or store, including the frame readiness dependency.

The properties map each `$N` to a result, an operand or an immediate, with
the value's width; MIR prints them `x.INLINEASM ["fnstcw $0", ("m1:16"),
ties=(2: 1), 0x...]`. Emission writes the template between `#APP` and
`#NO_APP`, line by line: `$$` is `$`, `$(att$|intel$)` takes the first
variant, `${N:b}`, `${N:h}`, `${N:w}`, `${N:k}` and `${N:q}` name a part of
the register, `${N:x}`, `${N:t}` and `${N:g}` the XMM, YMM or ZMM register
of a vector operand's number, `${N:c}` an immediate without `$`, `${:uid}` a number unique
to the instance. Clobbers name registers in any width, `cc`/`flags`
(EFLAGS), `dirflag`, `fpsr` and `memory`, which the state already covers.
No operand or result of a register class, nor an address register of a
memory operand, may lie in a clobbered register; one fixed to a register
(`{eax}`, `a`) may, as llc accepts it (doc/mir_verify.md).

xz's default x86 range decoder (`range_decoder.h`) has asm with up to ten
early-clobber outputs, most tied to their inputs (`+&r`), and immediates.

minisat's `_FPU_GETCW`/`_FPU_SETCW` change the x87 control word. Like llc,
we do not order x87 arithmetic against them; only fp80 values use x87 here.
Other constraints raise `InlineAsmError`. See
[inline assembly](../TODO.md#inline-assembly).

### Asm goto

A `callbr` of inline assembly, GCC's `asm goto`, may leave its text by a
jump to one of the labels it lists. It becomes `INLINEASM_BR`, the same
operation as the terminator of its block, with the control-flow shape
`ASM_GOTO`: its edges are the call's destinations in order, `outs[0]` the
default one, where the text runs to its end, then one per indirect
destination. LLVM 23 lists those in brackets and gives each an `!i`
constraint, which takes no argument; the template names it `${N:l}`. Its
entry in the properties is a label (`"l2:0"`), whose index is the edge's
position in `outs`, so it prints as the label of the block the edge leads
to at emission, whatever critical-edge splitting, forwarding and layout
made of it. The indirect destinations get labels like any target of a
taken branch; the default one gets a `jmp` behind the template unless it
comes next.

The outputs exist on every edge, as LLVM defines them since version 16,
not only on the default one, as an invoke's result does. Once a function
is selected, `pass_asm_goto_results()` gives each successor the terminator
alone enters an argument per output, and rewrites the reads past the
terminator's own edges to those, through new arguments where paths from
several destinations meet (`ir/ssa_construction.py`). The results then
live on the terminator's edges only, and critical-edge splitting gives
every edge with operands a block of its own, as for an invoke's normal
edge: the copies into the destinations' registers run behind the
template, which writes its outputs and clobbers there. An edge that needs
no copy is forwarded again, so the template's jump lands straight in the
destination, as with HHVM's range checks of thrift's `Protocol.h`.

What would have to run behind the template before the jump is refused: a
flag output, whose `setcc` follows the text, and a float output in a
general-purpose register, which needs a move into an XMM register.

## Computed gotos

An `indirectbr` jumps to a `blockaddress(@function, %label)`, the address
of one of its function's blocks; selection makes it an indirect jump with an edge
to each block it lists, a block listed twice getting a single edge. Where
the address lands is a label, which MIR writes as the block's position in
its LLVM function, never its name or a number that counts named values, as
names must not change the output (`block_address_labels()`,
`mir/block_address.py`):

- `llvm2mir` marks the block an `indirectbr` edge enters with its label
  (`MIBlockProperties.block_address`, printed `block_address="label"` after
  the block arguments), and lists in `MIFunction.block_addresses`
  (`block_addresses ["label", ...]` before the first block) every label of
  the function that a `blockaddress` anywhere in the module names.
- An `indirectbr` edge is critical where its block has other predecessors,
  as the handlers of an interpreter that the first opcode reaches through a
  switch. Critical-edge splitting gives it a block of its own like any other
  edge, and the label moves to that block: the branch lands there, and the
  moves into the join's arguments happen there. Block layout never forwards
  or removes a labeled block, so the label always marks the edge's moves.
- A block that two `indirectbr` enter would need both to leave its
  arguments in the same places, without an edge of its own for the moves.
  Clang makes all computed gotos of a function go through one
  `indirectbr`; other optimizers duplicate them into the handlers, which
  is the shape interpreters want. `llvm2mir` merges the `indirectbr`s that
  share a target, directly or through others, into one in a dispatch block
  of their own (`_merge_indirect_branches()`), as clang emits them: each
  source jumps there with its values for every target's arguments,
  undefined for a target it does not reach, and its targets are the
  group's, in the order they first appear, with the sources' odds
  averaged. A value a target used without a phi, which its one source's
  dominators defined, may not dominate it behind the dispatch any more; it
  gets block arguments where the paths meet (`ir/ssa_construction.py`),
  undefined on paths that never passed its definition. Where every source
  reads its target from memory as its last effect, the read moves into the
  dispatch, with the pure address arithmetic that all sources share
  (`_unify_sunk()`): what differs, such as the opcode, goes on the edges,
  what they share, such as the table, is used in place, and an operation
  that reads a load stays next to it, so that a sign extension still folds
  into the load. A source that writes after its read keeps it. Tail
  duplication copies the dispatch back into the sources after allocation
  (`doc/tail_duplication.md`), so each handler jumps on itself again.
- A `blockaddress` in code is `lea` of a RIP-relative symbol of LLVM's
  spelling, `blockaddress(@f, %label)`, which the emitter turns into the
  label; data refers to the same label (`doc/x86_emit.md`).
- When the module only declares the function, as MIR's data does once its
  definition is transferred, a `blockaddress` names a `BlockLabel` rather
  than a block (`strip_definition()`, and the parser for MIR's data).

A sole target-table read becomes `JMP64m`, folding the read into
`jmp *table(,%index,8)`. The ordinary load matcher excludes volatile/atomic
reads, shared target values and intervening effects. Its output state must
be unused, feed the outgoing edges directly, or reach them through a state
join that only the edges read and whose other inputs are reads, the
block's incoming state or the read's own input, as an interpreter's
dispatch joins the opcode's read with the table's
(`_dispatch_state_join()`). The jump's state result then replaces the
read's, or the join's: the jump reads after the join's other inputs, which
changes nothing it reads, and no state join depends on the terminator in
its own block. Other shapes keep `JMP64r`; in particular, an intervening
store must not change the target already read. Both forms retain the same
outgoing edges, label ownership and probabilities.

The dispatch is duplicated into each handler after allocation, as llc's
tail duplication of indirect branches does (`doc/tail_duplication.md`).
Values used by only some handlers can make the shared dispatch reload or
rematerialize unneeded inputs; that requires placement and
register-allocation evidence, not replacing LEA with ADD by itself.

## Addresses

A shared address can replace two live inputs with one register, or
keep an extra register live when both inputs are needed anyway.
The liveness alternative in libfirm's `mark_non_address_nodes()`
keeps a shared sum or scale when neither input is immediate and
both die in the defining block. For a loop the relevant lifetimes
depend on where placement leaves each consumer. The survey in
doc/benchmark_log.md found no single-use arithmetic across blocks
that would justify opening those expressions alone.

Selected incoming byval pointers and allocas keep symbolic stack-object
addresses. `_isel_address_op()` recognizes an already selected stack LEA
through the value mapping when forming another address, so a field pointer
becomes one stack-object-plus-offset LEA rather than a register-based chain.
`_MemoryAccess.address()` uses the same `selected_stack_address()` matcher
for byval loads and other ABI accesses. The memory operation retains its
original state and gains the frame-ready dependency; no load is reordered
across a store or call. Constant stack references stay rematerializable
without preserving a computed pointer in a callee-saved register. Arbitrary
register-based, truncated and segmented addresses retain their dependencies.
Indexed stack accesses retain the consumer's index and scale while folding
only the constant frame base. For an unscaled sum whose frame object arrives
as the index, selection exchanges the terms so that frame lowering supplies
the base register. This applies equally to loads and stores, without treating
an indexed LEA itself as a constant or relaxing narrow-index wrapping rules.
Frame layout and prologue lowering choose RSP or a maintained RBP, including
functions with dynamic outgoing call areas. This is done during selection,
without an allocator-policy change or a later combine workaround.


`match_address()` takes a native MIR pointer or integer `Value` and produces
`base + index << scale + displacement`, possibly with a symbol. `AddressMatch`
holds `Value | None` for `base` and `index`; callers matching an operation
pass its result. The matcher does not mutate MIR. Pointer constant expressions
are expanded by `lower_x86_mir` before legalization, so their native operands
participate in address matching.

- It opens `PtrAdd` (the byte offsets GEP preparation produces), `add`, `sub`
  by a constant, `shl` and `mul` by suitable constants, and pointer/integer
  casts between equal widths. It opens an instruction only if the address is
  its single use in the same block, or if it is the root of an LEA
  (`fold_root`), so shared arithmetic stays shared. Integer add/subtract by a
  constant can also open with multiple uses in the address's block: the
  memory access absorbs the displacement while other consumers retain the
  original sum. Across blocks it stays intact, avoiding extra overlapping
  lifetimes for the index and its increment that can prevent coalescing
  and increase register pressure. This applies
  to a constant on either side of add and to `or disjoint`; subtraction keeps
  its existing comparison/flags-sharing restriction. Width checks precede
  folding, so wrapping i32 arithmetic cannot become i64 address arithmetic,
  and an unencodable signed-32-bit displacement stays in a register.
  Before selection, `protected_addresses()` finds pointer sums needed by
  register-value consumers, including edge arguments, stored values, calls
  and comparisons. Protection requires those uses to collectively cover
  every path from the sum's defining block. A single post-dominating use
  suffices, as do uses in every arm of a branch. Edge operands count only
  on their own edges. Uncovered exits, cycles, a return to the defining
  block, and searches exceeding 64 blocks conservatively leave the sum
  foldable. The defining-block condition is stricter than checking each
  memory use separately, but bounds the analysis to one walk per sum.
  A register use confined to a cold branch must not force a LEA onto a
  hotter path where only an address operand needs it. No static frequency
  prediction is required. Like libfirm's non-address-mode prepass, these marks
  prevent ordinary address matching from unfolding a computation that must
  already materialize. Selecting its defining LEA can still open the root.
  In particular, unfolding a shared `next = old + 1` in a successor's load
  would keep `old` live alongside `next`, preventing an in-place loop update.
  Post-selection structural CSE cannot recover sharing between a LEA and
  arithmetic embedded in a memory operand. LLVM's block-local SelectionDAG
  keeps such cross-block pointers as values at selection time.
  Within its own block, too, folding a protected sum into its accesses
  saves no instruction: the register use keeps the LEA, and the accesses
  keep the sum's base and index live up to them. It does save latency: a
  load through the LEA waits for it, a load of the whole sum does not, and
  the LEA runs beside it. `latency_address_folds()` opens such a sum, or
  one used in other blocks, for the loads of its block where that pays:
  the block is in a loop and not entered only through rare edges (a local
  estimate from the branch weights, no frequency solve), the load's
  result reaches the block's conditional branch or, through the loop, a
  header's block argument. The sum's register uses must be on edges or in
  other blocks: one in its own block, a stored or compared pointer, would
  turn an in-place ADD into a LEA and a copy. One input must vary in the
  loop, as a sum of invariants belongs before it in one register, and one
  must stay live anyway, invariant in the loop or read elsewhere, so that
  at most one more register lives, up to the loads: two inputs dying at
  the sum cost zlib's second-level lookup two copies and its gain. None
  may be a carried value that the sum replaces, passed back to the header
  argument the input came from: such an input dies at the sum whatever
  its other uses, and folding keeps both. In stepanov's `deque_test` the
  allocator then spilled the carried pointer (0.8% more executed
  instructions). Stores never
  take part, and neither does a function optimized for size
  (`isel_am_latency_folds`).
  zlib's decoders are the case: `here = lcode + 4 * (hold & mask)` feeds
  block arguments on both edges, and its length and type loads sit on the
  bit buffer's loop-carried chain and the literal branch. Read through the
  LEA they took a cycle more per decoded symbol on Raptor Cove than llc's
  `movzbl 1(%r12,%rdi,4)`. This is what LLVM's block-local selection does
  without asking: a memory operand folds the add whatever its uses, and
  the value live out of the block is selected once more, as a LEA.
  A same-block pointer select controlled by a comparison of that load
  also qualifies. A constant pointer advance read by such a select
  gets its own base, index, and displacement, so CMOV conversion can
  sink each address into the branch arm that needs it.
  `X86OptimizeLEAs`, which reads addresses through an existing LEA, runs
  only where LLVM optimizes for size, under a profile in cold blocks.
  `--no-x86-isel-am-latency-folds` disables the rule.
  `cg_test.py` and `llpc` accept `--no-x86-isel-am-protect` to disable the
  prepass for experiments; `--x86-isel-am-protect` enables it explicitly.
  A scalar constant update also stays intact when it feeds the block
  argument it increments, a same-block branch comparison tests it, and
  another constant add reads its result. Generic
  rewriting preserves this `next + c` form; address selection must not
  flatten it back into `old + (step + c)` and extend the old value across
  the update. Selecting the update's own LEA still opens its root. The
  check shares `is_tested_carried_add()` with generic rewriting and does not
  alter any memory dependencies or register-allocation policy.
  Unprotected pointer-plus-constant calculations can become displacements.
  Pointers used only as load/store addresses also remain foldable:
  `(%rbx,%r8,4)` in both accesses needs no separate pointer value, and a LEA
  would only cost an instruction and a register. This also follows a bounded
  graph of constant-offset pointer descendants: loading from `p` and `p + 32`
  does not make `p` a register use. A descendant returned, passed as data, or
  extended by a variable offset keeps the shared pointer materialized,
  unless every use of the pointer is in its block and either addresses
  memory or adds a constant: then each use takes the whole sum, as LLVM's
  matcher does. A binary search's probe `p + 4 * i` and the pointer past it
  become `cmp %key, (p,i,4)` and `lea 4(p,i,4)` rather than a LEA of the
  probe that both read, which kept the load out of the comparison; once
  the next pointer moves behind the branch (doc/x86_cmov_conversion.md),
  the probe path computes nothing but the comparison. A use in another
  block keeps the pointer a register, since the inputs would otherwise
  stay live up to it. The normal address-encoding checks still reject a
  third register or a displacement outside the signed 32-bit range.
  Compare complete instruction sequences when evaluating this policy:
  a three-address LEA can replace a two-address ADD, and a pointer passed
  as a call argument needs a register value. Folding a shared pointer
  into a memory operand can extend the base/index lifetimes and require
  copies elsewhere. Fewer LEAs alone therefore establish neither fewer
  executed instructions nor better address sharing. Check the complete
  paths and distinguish address arithmetic from register reconciliation.
  Folding memory consumers also cannot sink a shared pointer past the
  common dominator of register consumers in several branch arms. Those
  consumers retain one SSA definition even when some paths need no
  materialization; duplicating that definition is a placement decision.
  An index scaling by 2, 4 or 8, a `shl` by 1 to 3 or the `mul` by the
  stride that GEP lowering emits, opens with several uses when every use
  is the offset of a `PtrAdd` in its block that only addresses memory: an unrolled loop reading and writing two rows at
  `4 * j` puts `j` in the scale of each access, rather than an `lea` that
  computes `4 * j` into a register. LLVM's matcher folds a shift into the
  scale whatever its other uses. A use as data, or one in another block,
  keeps the scaling a value, which the addresses then read: folding it
  as well would keep the index live alongside it. Other factors stay out
  for the same reason, as no address behind a pointer can take them; an
  address whose base already takes two registers still cannot, which the
  rule does not check.
- Generic rewriting enables `fold_pointer_offsets`: a join of fixed
  fields of one base merges their offsets, so selection can use
  `(base, offset)` instead of retaining several derived pointers across
  a loop and calls. See `doc/generic_simplify.md`. This is the restricted
  common-base case of LLVM CodeGenPrepare's `AddressingModeCombiner`,
  which can merge differing displacements when no scaled index is used.
- It sums constants into the displacement, keeps at most two registers and a
  scale of up to 8, and puts a `dso_local` global without an index in as a
  RIP-relative displacement.
- It keeps an `add` with a single-use load as either operand, so that the load
  folds into the `add` instead, and a `sub` that a comparison of the same
  operands sits next to (`sub_has_comparison()`), so that CSE can share their
  flags (`doc/x86_cse.md`).
- With `bits=32` it matches 32-bit arithmetic for `LEA64_32r`, wrapping
  modulo 2^32; memory addresses always use 64 bits.
  A 64-bit pointer may have a narrower index layout: generic rewriting
  performs its low-bit addition separately and preserves the base's upper
  bits before address matching. This also applies to segment offsets;
  it is not a 32-bit address-size override. Pointer representations other
  than 64 bits remain unsupported.
- A pointer in address space 256, 257 or 258 is an offset from the `%gs`,
  `%fs` or `%ss` segment base (LLVM's `X86AS`, clang's `__seg_gs` and
  `__seg_fs`). The root's type gives the segment
  (`SEGMENT_ADDRESS_SPACES`), so every memory operand through such a pointer
  carries it, whichever terms the match opens. A `dso_local` global still
  becomes a RIP-relative displacement, as in llc's `%gs:x(%rip)`: the
  symbol's address is the offset either way. A LEA computes the offset
  alone and takes no segment. An `addrspacecast` between address space 0
  and these keeps the 64-bit value (`_isel_addrspacecast()`). Then only the
  segment of the accesses changes, as with llc, whose
  `isNoopAddrSpaceCast()` says otherwise for these spaces but which selects
  no instruction for the cast.

Users: loads, stores, folded loads, arithmetic LEAs (`_isel_arithmetic_lea()`)
and standalone addresses (`_isel_address()`). A static alloca as the base,
or as an index of scale 1, becomes the stack slot itself
(`_isel_address_op()`): `stack.N+52(,%idx,s)`, which frame lowering turns
into a displacement off RSP, as LLVM's x86 `selectAddr()` folds a frame
index. Only an alloca's address as a value, passed to a call or stored,
takes a LEA.

## Folding loads

`_match_load_address_operand()` lets an instruction read an operand straight
from memory. The load must

- have a single use, by an instruction in the same block. A pure consumer
  that computes a value takes the load where the load stands: it has no
  place of its own among the effects of the block, and the instruction
  reads memory at the load's input state whatever comes behind it. A
  consumer with a place (an effect, or a comparison the terminator reads,
  whose flags do not keep) has to stand right behind the load: ordinary
  sibling loads with the same input state may intervene, other effects
  block the fold unless the load can read after them instead (below). The
  consumer's other operands must not depend on the load's data or state
  output, which would create a cycle in unscheduled MIR;
- be non-atomic and non-volatile;
- not be selected yet.

A `freeze` of a load with no other user folds with it: the instruction
reads fixed bits from memory, which is all the freeze asks for. The
freeze is then never selected. Its user counts as the load's for the
checks above, so a merged comparison that froze its loaded second value
still reads it as `orq (%rsi), %rdi` (doc/isel.md, "Poison in generic
MIR").

Selection reads state inputs directly from operation operands and block ends
from outgoing edges; it does not plan or parallelize state again, and it
does not read the order of a block's operation list, which says nothing in
unscheduled MIR. `standing_states()` (isel/mir_state.py) gives every
operation the state it stands at, for conservative matching: an effect
stands at the state it reads, the terminator at the state the block ends
with, and a pure operation where the earliest of its readers in the block
stands, as the scheduler puts operands in front of their first reader. A
reader of the arbitrary state, such as a builtin call without effects,
counts as pure. It never supplies a state dependency. Folding preserves the load's incoming state and maps its
outgoing state to the memory instruction's state result, so joins still wait
for every read. The graph dependency check remains necessary even when list
order permits a fold. Loads from immutable memory with ARBITRARY input state
and unused output state may also be folded repeatedly, across blocks.

Scalar and packed FMA selection can additionally hoist a pure computation to
its single-use load (`hoist_consumer` in the matcher). The load and its memory
access stay at their original state position: mapping its outgoing state to
the FMA's outgoing state keeps intervening stores and calls after the fused
read, including when their addresses alias. No effect behind the load is
a barrier for this case, as for any pure consumer of a value. The load's
sole user must be exactly the FMA. The signed FMA is already explicit in
MIR, so the dependency walk uses the three actual instruction inputs.
The FMA must be in the load's block, and its other operands
must not transitively depend on the load's data or state outputs. A factor
loaded after an intervening store fails that dependency check, since
hoisting would create a cycle. The aliasing cases in `fma_addends.ll` cover
both scalar and packed addends, including a sign that also has an
observable store outside the FMA.
Atomic, volatile, shared and already-selected loads retain their restrictions.

Where effects stand between the load and a consumer with a place, the load
may move to read at the state the consumer stands at instead
(`_sink_load_to_user()`, `isel/mir_state.py:sink_load_state()`). Each of the
following refuses the move:
- the shared contents query shows the effects in between may write the
  load's bytes ([memory_disambiguation.md](memory_disambiguation.md));
- one of them does not come before that point in the state graph;
- an effect at that point is already selected and may write the bytes (a
  store selected before its value keeps the state it took);
- an edge reads the state at that point, as it does for a comparison the
  terminator reads behind the last effect of its block;
- the move would close a cycle.

Then the instruction reads memory where the consumer stands, as the
read-modify-write of `test/x86/memory/disjoint_folds.ll` does after the
store 8 bytes away.

A returning block ends in a tail jump when its last state comes from the
call, or when the call computes the returned value and nothing waits for
its state, as with a libcall on the arbitrary state (`_last_call()`). A
read-modify-write takes the load among the reads its store comes right
after (`_rmw_read_before()`), or sinks one to the store.

An indirect tail jump reads its target from a register that is neither
callee-saved, as the epilogue restores those before the jump, nor R10.
Selection copies the target into that class (`gr64_tc`), and allocation
coalesces the copy with the source where it can. It cannot where the jump
passes the target on as an argument, as an interpreter that hands each
handler its own address does: the argument's fixed register and the class
would be two reads of one value in two registers, `movq %rsi, %rax; jmpq
*%rax`. There `_combine_tail_target()` reads the target in the argument's
register, `jmpq *%rsi`, which holds it at the jump however the arguments got
there. The allocator places two operands that read one value in the same fixed
register once (`_duplicate_fixed_operands()`).

Scalar `fadd` additionally folds a sole volatile float/double read by moving
the pure add to the read's original state position. The memory operand reads
exactly the original width and address; the instruction consumes the original
input state and replaces the original output state. Intervening volatile
reads, writes and calls therefore stay after that access. No state edge is
contracted. The load and add must share a block, and the other addend must not
depend on any output of the load. A later dependent read prevents hoisting
the first read; it can still fold into the add at its own state position.
Shared, atomic and already-selected reads keep their separate accesses.
Other scalar operations and packed operations keep the volatile restriction.
This uses the default FP environment described below: constrained arithmetic
is not matched. `volatile_fadd.mi` checks access width and state order;
its runtime companion checks arithmetic, aliasing overwrites and shared uses.
The access count, kind and order follow LLVM's
[volatile rules](https://llvm.org/docs/LangRef.html#volatile-memory-accesses).

Floating scalar loads with splat users can instead select a memory
broadcast at the load itself (`_isel_vectors.select_splat_load()`,
doc/x86_vectors.md). The load's state edges and access width are retained,
and its scalar and vector users share the result. This lets a later splat
reuse the original read even after aliasing stores or calls. A YMM
broadcast requires a same-block demand to avoid widening the value only
for another control-flow path. It also avoids materializing a scalar
load before selecting its vector user.

Scalar floating-point and packed binary selection share `_match_binary_load()`
to choose between legal memory operands. For commutative operations, an
ordered single-use load takes priority over an independent read such as a
constant-pool load. The latter can then stay in a register, allowing CSE and
placement to share and hoist it. Folding the constant instead would force
both a separate ordered load and another constant read on every iteration.
Noncommutative operations still fold only the right operand, and each
family's legality checks (including legacy SSE vector alignment) still apply.

A comparison folds a load when its flags stay in its block: when a `setcc`
turns them into a value right there, or when all its users are
instructions of that block (branches, selects, `setcc`). Several users
share one selection of the comparison (`ctx.shared_flags`), as LLVM
selects a node once for all its users; each selecting a comparison of its
own would fold the load into the first and load it again for the others,
or, as integer comparisons did, keep the load in a register for all. A
tree search's step, `cmovge` of the node and `setl` of the child's index,
now compares the key in memory, `cmp %key, 32(%node)`, as llc does.
`ucomiss`/`ucomisd` share their flags the same way. Where the users' flag
lifetimes overlap, the scheduler repeats the comparison, unfolding the load
into a register first (`x86/flags.py`). Flags that reached another block
would have the scheduler repeat the comparison there, which it cannot do
for one that reads memory. A comparison whose `zext` or `sext` an
addition or subtraction reads is not shared: that user's `adc`/`sbb`
wants a carry from `cmp` with swapped operands or an adjusted constant, a
comparison of its own, and the others keep theirs. Sharing it anyway gave
the users a `setcc`, `movzx` and `add` instead, and a `shl`/`sar` pair for
the `sext`; PAQ8p's context mixing has such comparisons. Before the `setcc` case was recognized, every
comparison whose result was returned or stored loaded first and compared
registers; llc's sqlite3 executes 144M more ALU instructions with a memory
operand than ours did, `add mem, reg` alone 89.6M against 0.95M.

Another reader of a comparison, in another block or as the mask of an FP
select, may select its operands again after a branch's comparison folded
the load. The load then gets an instruction of its own as well, and
`_isel_load()` joins the states of the two, so that a later store follows
both reads. A comparison with a folded load that was only tried, and whose
flags nobody reads, goes at the end of selection (`_drop_unread_folds()`).

Folding instructions: either operand of `add`, `and`, `or` and `xor`, which
commute -- an add that reads its left operand from memory is an `add`, not a
LEA -- and the right operand of `sub` and the SSE arithmetic; the divisor
of 32/64-bit `div`/`idiv`;
either factor of `imul`; the source of `movsx`/`movzx`;
either side of `cmp` and `test`; an indirect call target (`call *mem`),
except where `fold_call_target_loads` is off.

Zen 2 and later tuning CPUs call through a register instead, `mov mem,
%reg; call *%reg`, unless the function is optimized for size. On Zen 5 a
loop that keeps a value in a stack slot across a `call *mem`, a counter
it decrements in memory or a slot it reloads and stores, takes up to
three cycles more per call than with the register form; with the value
in a register, or other work as long, both cost the same. It looks as if
the memory call took the slot's accesses out of the memory renaming Zen 2
introduced, which is why Zen 2 on are included, measured on Zen 5 only.
folly's function_ref benchmarks, which keep both callee and counter in
memory, are such loops; llc happened to call through a register there.
Tail jumps keep the memory form: they push no return address, and only
calls were seen to suffer. A call target that register allocation left in
a stack slot follows the same policy: the allocator reads it from the slot,
`call *slot`, where loads fold, and reloads it into a register on Zen 2 on
(doc/regalloc_operations.md, "Reading a spilled operand from its slot"); that is the
shape measured, a callee kept in a stack slot across calls. A tail jump
reloads its target in either case, since the epilogue frees the slot first. LLVM folds the load for every CPU but those
with `slow-two-mem-ops` (Atom, Silvermont, Knights Landing).
An extension reads nothing but its load, so it takes the load's state and
folds it even where a store follows the load in the block's unscheduled
order (`hoist_consumer`, as for conversions to floating point): NPB's
`rank` increments a count it also uses as an index, `movslq (mem)`, `lea
1`, store.

A store of `add`, `sub`, `and`, `or` or `xor` of a load from the same pointer
becomes one instruction on memory, `orl $4, 24(%rdi)`
(`_isel_read_modify_write()`), for 8 to 64 bits, where the store is the
load's state successor, neither is atomic or volatile, and the loaded value
has no other use except the ADD carry comparisons described below; `sub`
only with the loaded value on the left. The
instruction takes the load's input state and stands for the states of both.
A load further back, with effects between it and the store, first moves to
read at the store's input (`sink_load_state()`), under the same conditions
as for a memory operand above. Then stores to other bytes stay in front of
the instruction on memory: `movl $7, 8(%rdi); addl %esi, (%rdi)` in
`rmw_offset` of `test/x86/memory/disjoint_folds.ll`. The same applies to a
store to another global, through another argument than a `noalias` one, or
into the function's own alloca.
An address only the load and the store use is opened as if it had one use.

The computed value may also be compared with zero in the store's block, at
8, 16, 32 or 64 bits: `addw $65535, (%rdi); je`. The comparison takes the
flags of the instruction on memory (`ISelContext.memory_flags`) where they say what it
asks, as flag reuse decides for a register: equal, not equal and the sign
after `add` and `sub`, every comparison with zero after `and`, `or` and
`xor`. Whichever of the store and a comparison is selected first makes the
instruction; a comparison selected first would otherwise compute the value
in a register and load it again.

A 32- or 64-bit ADD also keeps its carry comparisons in the memory form:
`sum <u addend`, its reversed form, and their no-carry inverses observe CF.
The loaded addend may appear in those comparisons as well as in the ADD;
other uses of the loaded value or register sum still prevent folding.
`_add_carry_flags()` asks for the memory form before materializing a register
sum, and the comparison shares its EFLAGS through `memory_flags`. This does
not extend to promoted byte/word carries or borrow comparisons of SUB.

Where something between the instruction
and the flag user clobbers the flags, the scheduler's preparation hook
(`x86_prepare_flag_rematerialization()`) turns the instruction back into
load, register operation and store, and the register operation's flags can
be moved or repeated. Byte and word updates unfold to a zero-extending
load followed by a native-width register operation and store, preserving the
original memory state and exact flag semantics. In particular, word wraparound
must set ZF at 16 bits. This does not relax the separate restriction on reusing
flags from widened register arithmetic: a 32-bit register ADD's flags do not
necessarily describe its logical byte/word result. Narrow immediate bit patterns
(including 255/65535 for -1) are preserved by unfolding.
libfirm does the same in `ia32_turn_back_dest_am()`;
it forms such instructions only for a value the store alone uses, and takes
their flags only for a `Cmp` of the same operands as a `Sub`
(`find_parallel_sub()`).

## Generic expansion boundary

`x86/isel/lower_generic.py:lower_x86_mir()` runs after vector and switch lowering and before
ABI planning and scalar legalization, and with the lowering it does the
generic rewrites (doc/isel.md). It expands integer
min/max, three-way comparisons, saturating arithmetic, population count,
absolute differences, byte funnel shifts, `is.fpclass` and unfused fmuladd.
It also lowers memory/libm calls, `modf`, `frexp`, `eh.typeid.for` and unwind resume,
expands constant expressions and struct/pointer-vector constants, and rounds
dynamic alloca sizes. For integers of 17 to 63 bits other than i32,
use the [shared odd-width memory rule](isel.md#odd-width-integer-memory).
Reject volatile or atomic accesses of those widths.

`x86_lowering_rules(policy)` returns the local rules in first-match order:
the `R_*` constants of x86/isel/lower_generic.py, the shared resume and
type ID rules of isel/exceptions.py, and the rules for round,
libm calls, `fmuladd` and `ctpop`, which it binds to the policy.
`x86_rewrites(policy)` builds one registry of them, the thread-local rule
and the generic rules, which `lower_x86_mir` runs through
`rewrite_generic_mir` with x86's limits, in complete scans to one
fixpoint. The lowering rules take a plain `RewriteContext`, the layout
coming from the function, so they run with the generic context as well.
They come first where both sets have rules for a key: `llvm.abs.` (the
absolute difference of an `nsw` subtraction before the generic expansion
of the others), loads (odd sizes split before the generic narrowing); in that order
they ran when the lowering had its own fixpoint, before the generic one. The thread-local rule follows the
lowering rules, as constant expressions they expand may hold the addresses
it replaces. Dynamic allocas and subtracted constant divisions precede that
runner. `expand_round(operation, policy)` also
remains usable directly by vector legalization.

The ordered local rules have the following dispatch domain. Registration
preserves first-match order for rules sharing a key, including FP-to-unsigned
conversion and call families; callee keys never overlap. Constant payload and result-type tests narrow
these opcode domains; they do not require an unkeyed rule. Callbacks rely on
the registered keys, without repeating opcode/name membership guards.
Expansion helpers called only from the intrinsic callback also require a
call; `expand_round`'s vector-legalization caller enforces the same precondition.

| Rule, in first-match order | Operation or callee keys | Remaining eligibility |
|---|---|---|
| `_lower_constant` | `I_Constant` | constant expressions, structs, and vectors of pointers or with an address in a lane |
| `expand_round` | `llvm.round.` | SSE4.1, scalar/vector float or double, one correctly typed argument, no bundles |
| `R_FORM_FMA` | `llvm.fma.`, scalar and vector `llvm.fmuladd` | FMA3, float or double lanes, matching prototype and no bundles |
| `contract_sum_rule()`, `R_NEGATE_FUSED`, before all others | `I_FAdd`, `I_FSub`; `I_FNeg` | FMA3, float or double lanes, `contract` on sum and product, no longer recurrence |
| `R_FOLD_FMA_NEGATIONS` | `I_FMA` | absorb eligible negations into the product and addend signs |
| `_lower_libm_call` | libm prefixes below and `llvm.fma.` (after `R_FORM_FMA`) | scalar float, double or extended precision, SSE4.1 roundings stay native, prototype checks, no bundles |
| `_lower_runtime_function` | exact `llvm.ldexp`, `llvm.powi` of f32/f64/f80 with an i32; `llvm.maxnum.f80`, `llvm.minnum.f80` | prototype checks, no bundles |
| `_lower_memory_call` | `llvm.memcpy.`, `llvm.memmove.`, `llvm.memset.` | the memory matcher's checks, no bundles |
| `_lower_fmuladd` | scalar and vector `llvm.fmuladd` | extended precision or no FMA3, no bundles |
| `_lower_minmax` | `llvm.smin.`, `llvm.smax.`, `llvm.umin.`, `llvm.umax.` | vectors shed call state; scalar widths 1-64; no bundles |
| `_lower_ctpop` | `llvm.ctpop.` | POPCNT keeps native scalar counts; no bundles |
| `_expand_intrinsic` | `llvm.bitreverse.`, `llvm.bswap.`, the `.sat.` adds and subtracts, `llvm.abs.`, `llvm.scmp./ucmp.`, exact `llvm.fshl/fshr.i8`, exact `llvm.is.fpclass.f32/f64`, exact `llvm.{max,min}{num,imum,imumnum}.f32/f64`, each with its expander | the expander's own matching, no bundles |
| `rewrite_atomic_bit_test`, `rewrite_atomic_flag_test`, `rewrite_atomic_sign_xor` (x86/isel/atomic_rewrites.py) | `I_AtomicRMW` | a single-bit `or`/`and`/`xor` read only for that bit; a result read only by conditions of the LOCK form's flags; a sign-bit `xor`, in that order before the expansion |
| `atomic_pair_rules()` (x86/isel/atomic_pairs.py) | `I_AtomicCmpXchg`, `I_Load`, `I_Store` | i128 compare-exchange and atomic load and store; CX16 and 16-byte alignment, else they raise |
| `expand_atomic_rmw` | `I_AtomicRMW` | not one `native_atomic_rmw()` selects; integer of a LOCK CMPXCHG width (128 with CX16), or half/bfloat/float/double (isel/atomic_expand.py) |
| `_lower_i128_runtime` | `I_SDiv`, `I_UDiv`, `I_SRem`, `I_URem`, `I_SIToFP`, `I_UIToFP`, `I_FPToSI`, `I_FPToUI` | i128 result/source and supported float/double conversion |
| `_lower_float_helpers` | `I_FNeg`, `I_FPToUI`; exact `llvm.fabs.f32/f64`, `llvm.copysign.f32/f64` | scalar float/double; conversion to unsigned i64; no call bundles |
| `_float_logic` | `I_BitCast` | float/double of an `and` or `or`, read only there, of two bitcasts from that type: `x86.float_and`/`float_or`, ANDPS/ORPS in XMM registers (the signed zeros of `float_minmax()`) |
| `_lower_resume` | `I_Resume` | explicit exception/state replacement |
| `_lower_type_id` | `llvm.eh.typeid.for` prefix | landing-pad type table and constant type info |
| `_lower_float_pair` | f32/f64/f80 `llvm.modf`, `llvm.sincos`, and `llvm.frexp` with an i32 exponent | libm pair, frame slots and state chain (isel/math_intrinsics.py) |
| `_widen_overflow_arithmetic` | `llvm.{s,u}{add,sub,mul}.with.overflow.` prefixes | shared `widen_overflow_arithmetic()` of isel/overflow.py; scalar widths without an instruction whose flags report the overflow (not 8, 16, 32 or 64; `smul` of 8, `umul` of 8 and 16): the arithmetic in a wider type, overflow where extending the narrow result again differs |
| `_lower_frem` | `I_FRem` | float, double or extended precision |
| [R_SPLIT_ODD_MEMORY](isel.md#odd-width-integer-memory) | `I_Load`, `I_Store` | odd integer accesses |

`_lower_libm_call` recognizes the intrinsics of libm's elementary functions and
roundings (`LIBM_FUNCTIONS` of isel/runtime_calls.py, which builds the calls
of this paragraph for both targets). `_lower_runtime_function` calls `ldexp`, for
extended precision `fmaxl` and `fminl` and, for an `llvm.powi` that was not
multiplied out (doc/intrinsic_lowering.md), the runtime's `__powisf2`,
`__powidf2` or `__powixf2`. The SSE4.1 rounding
immediates stay native; strict `llvm.fma` uses libm without FMA3 and always for
extended precision, while scalar `llvm.fmuladd` may split into multiply/add.
Integer families are `llvm.bitreverse.`, `llvm.ctpop.`, signed/unsigned
add/subtract `.sat.`, `llvm.smin/smax/umin/umax.`, `llvm.abs.`,
`llvm.scmp/ucmp.`, exact byte `llvm.fshl.i8`/`llvm.fshr.i8`, and exact
`llvm.is.fpclass.f32/f64`. POPCNT keeps supported native population counts;
vector min/max sheds conservative call state before remaining native. Round's
prefix chain tries `expand_round` before the libm call; registration refuses
an exact scalar key that would shadow that chain. The
memory matcher retains its ordinary/inline, address-space, volatile and
unsupported-overload checks. Unknown calls remain untouched.

`x86/generic_ops.py` supplies three preparation operations: scalar FloatNeg and
FloatAbs with explicit mask operands, and FPToUI64 with an explicit 2**63
threshold. This lets constant legalization choose their materialization while
selection still uses the floating-point register bank. No generic operations
or scalar legalization run from the selection worklists.

## Constants and global addresses

- `I_Constant`, `I_IConst`, `I_Global`, `ARBITRARY`, `I_UndefValue`, and
  `I_PoisonValue` have entries in `VALUE_RULES`, like arithmetic operations,
  and so has `I_FConst`. `_isel_constant()` interprets opaque LLVM payloads,
  vectors and constant expressions; `_isel_native_int_constant()` reads a MIR
  integer and `_isel_float_constant()` a zero `float` or `double` or any
  `x86_fp80` encoding. Constant-expression and aggregate children become
  native MIR during `lower_x86_mir`, then pass through scalar legalization.
  Null pointers and integer constants therefore enter selection as
  `I_IConst`.
  Scalar legalization turns supported undef/poison into `ARBITRARY` and null
  pointers into `I_IConst(0)`. Selection assigns arbitrary values their
  register class; remaining vector and fp80 undef/poison materialize zero.
  The readers of a freeze of a scalar undef/poison read one `ARBITRARY`
  instance, committed to an uninitialized register where they are more
  than one read in the freeze's block (doc/arbitrary_and_undef.md,
  section 4).
- Integer constants are materialized in the entry block by `_isel_int_constant()`:
  `movl` for values below 2^32 (the 32-bit write zero-extends), `movq $imm32`
  for sign-extendable ones, `movabs` otherwise. The value is the constant
  in the width of its carrier: an `i16` -5 in 32 bits is a `movl` of
  4294967291, not of 65531. The carrier of a narrow constant counts as
  extended (`constant_extension()` in isel/extensions.py), so no extension
  follows where one is needed, as for a `signext` argument, whose callee may
  rely on it. The `movl` of a negative value is two bytes shorter than the
  `movq` of it sign-extended to 64 bits, which nothing asks for.
- Float constants are legalized by the `I_FConst` rule registered in
  `x86/isel/legalize.py`. Positive zero stays an exact-bits constant selected as
  `V_SET0`/`xorps`. Other scalar float/double constants become ordinary `I_Load`
  operations, preserving negative zero and NaN payloads. Their addresses are
  `I_Global` references to private read-only entries owned by
  `MIFunction.constant_pool`. Entries are interned by format and exact encoding,
  named after their function, and avoid collisions with source symbols. The
  source LLVM module remains unchanged, including when compiling it repeatedly.
  The rule runs after ABI planning, which supplies the source symbol namespace.
- Pool loads take ARBITRARY state and have unused outgoing state. Placement,
  CSE and rematerialization can therefore treat them as independent reads.
  The regular load matcher can duplicate such a read at multiple users or
  across blocks. Ordinary ordered reads retain the existing single-use and
  dependency checks. Float arithmetic, comparisons and FMA use this common
  matcher; there is no separate floating-point constant-pool operand path.
  Add/multiply can commute a load into the right operand, comparisons respect
  predicate operand order, and FMA uses its `213` addend or `132` factor form.
  Float sign masks and conversion thresholds become explicit operands during
  `lower_x86_mir` and go through the same legalization rule. Selection copies
  pool entries into the output MIR for emission beside the function.
- Scalar constant-expression casts (`inttoptr`, `ptrtoint`/`ptrtoaddr`,
  `bitcast`, `trunc`) and add/sub/xor become ordinary generic instructions through
  `isel/expand.py`. Their widths follow scalar legalization; global initializers
  remain intact. Constant GEPs become byte pointer additions in the same pass.
- A `dso_local` global is a RIP-relative LEA in PIC code, including PIE.
  Explicit static ELF relocation lets selection materialize its small-model
  address with a zero-extending move. An indexed access folds the symbol
  into the displacement when the addend fits. With one unscaled address
  register, it becomes the base, which usually saves a SIB byte and
  preserves Intel micro-fusion where the instruction supports it. A memory
  access to a symbol alone keeps RIP-relative addressing. A 64-bit `cmp`,
  `test` or store takes the address as its sign-extended 32-bit immediate
  (`_match_symbol_immediate()`), also where other users want it in a
  register, as LLVM does: the linker places everything below 2 GB, and an
  offset of 0 to 16 MB stays there. The other arithmetic, 32-bit uses,
  atomic stores and symbols of another code model keep the register; an
  addition to memory, which LLVM folds too, also does. That is selection's
  choice alone: the property of every immediate field, 8 and 16 bits
  included, is a number or a symbol's address (`IMMEDIATE` of
  `make_instruction_defs.py`), which MIR text, emission and asm2mir accept
  everywhere. Only the rounding mode of an EVEX prefix is always a number.
  What computes with an immediate asks `immediate_number()` of
  `x86/operands.py` and gets None for an address, whose bits only the linker
  knows: no negation, mask, count or sum of it exists as a relocation.
  Addresses compare and hash by value, so CSE merges equal ones. Preemptable
  globals use the GOT (`_isel_got_address()`). The dynamic linker fills the GOT
  before the program runs and nothing writes it afterwards, so the load takes the
  ARBITRARY state, as a pool load: placement moves it to its uses or out of
  loops, CSE merges loads of one symbol, and the allocator recreates the
  address where it is needed instead of keeping it in a register through a
  loop or spilling it (`test/x86/loops/got_placement.mi`,
  `test/x86/regalloc/got_remat.mi`).
- Everything made in the entry block is sunk to its uses by code placement;
  constants are not uniqued, and CSE merges the duplicates.

Immediates: 32-bit operations take a 32-bit immediate, 64-bit ones a
sign-extended 32-bit immediate (`_match_arithmetic_immediate()`); comparisons
of narrow values take one of their own width.

## Thread-local variables

The address of a thread-local variable differs from thread to thread, so
unlike a global's it is no link-time constant. `llvm2mir` makes a reference
to one an `I_ThreadLocal` (the variable as payload, like `I_Global`), and
`llvm.threadlocal.address(@var)` is the same value: the call becomes no
operation of its own. `I_ThreadLocal` is pure, since a thread's variables do
not move while a function runs; `cse_constants` shares it like a global.

### Models

`isel/thread_local.py:tls_model()` decides as LLVM's
`TargetMachine::getTLSModel()`. Code for a shared library cannot know where
its variables are relative to the thread pointer: a variable of its own
(`dso_local`) is at a known offset in the module's TLS block (local dynamic),
any other needs `__tls_get_addr` (general dynamic). An executable knows the
offsets of its own variables at link time (local exec) and finds those of
the others in the GOT (initial exec). The module flags say which: a "PIC
Level" without a "PIE Level" is a shared library (`X86Policy.shared_library`).
The model the IR declares wins where it is more specific (later in GD, LD,
IE, LE). Since this backend always writes position-independent code
otherwise, IR without the flags gets the executable models, as `llc` without
`-relocation-model=pic` does.

The sequences, as `llc` writes them:

| model | address of `x` | load of `x` |
|---|---|---|
| local exec | `movq %fs:0, %r`; `leaq x@TPOFF(%r), %r` | `movl %fs:x@TPOFF, %eax` |
| initial exec | `movq %fs:0, %r`; `addq x@GOTTPOFF(%rip), %r` | `movq x@GOTTPOFF(%rip), %r`; `movl %fs:(%r), %eax` |
| local dynamic | `leaq x@TLSLD(%rip), %rdi`; `call __tls_get_addr@PLT`; `leaq x@DTPOFF(%rax), %r` | the call; `movl x@DTPOFF(%rax), %eax` |
| general dynamic | `data16 leaq x@TLSGD(%rip), %rdi`; `data16 data16 rex64 call __tls_get_addr@PLT` | the call; `movl (%rax), %eax` |

The general dynamic sequence is padded to 16 bytes and must stay together:
the linker rewrites it in place into initial or local exec when it can.

### Expanding before ABI planning

`thread_local_rule()`, among `lower_x86_mir()`'s rules, replaces each
`I_ThreadLocal` by operations of `x86/generic_ops.py`, all without operands
and pure. They declare `MIOperationName` schemas just like generic MIR:
`ThreadPointerProperties` holds the segment-folding hint,
`TLSSymbolProperties` holds the referenced symbol, and `TLSOffsetProperties`
adds the existing LLVM `ThreadLocalMode`. Symbol-bearing records expose their
references to module-data capture; they retain no attribute dictionary or
source chain. Their MIR spellings stay unchanged. Floating-point preparation
operations in the same module use empty `MIOperationProperties`, with their
mask constants carried in SSA operands.

- local and initial exec: `I_PtrAdd(I_X86ThreadPointer, I_X86TLSOffset)`;
- local dynamic: `I_PtrAdd(I_X86TLSModuleBase, I_X86TLSOffset)`;
- general dynamic: `I_X86TLSAddress`;
- general and local dynamic with TLS descriptors: the thread pointer plus
  `I_X86TLSDescriptor` (see below);
- Mach-O: `I_X86TLVAddress`.

This is the design the task suggested, and it was taken for what it buys:
the sum is an ordinary pointer addition, so the address matcher, GEP offsets
and the protection of materialized addresses apply unchanged, and the parts
that cost something are separate values for CSE and placement to share.
Every module base of a function names the same symbol (the first local
dynamic variable expanded), so CSE leaves one `__tls_get_addr` per function,
where LLVM needs a pass of its own (X86CleanupLocalDynamicTLS); placement
then hoists it out of loops and sinks it to the least frequent block that
dominates its uses, off a path that never needs it. Expanding at selection
time instead would have had to repeat the address matching for each model.
What it leaves out is the target choice of the model before
`rewrite_generic_mir`; nothing there needs to see through it.

The calls take no memory state: what `__tls_get_addr` returns depends on its
argument and the thread alone, and the allocation it may do on first access
cannot be observed. A state would pin them to their block, keep CSE from
merging them and order them against every store. They do read the
frame-ready state, as every call does for its aligned stack, which placement
does not count as pinning; they carry the clobbers of a call (`MI_CLOBBERS`),
so allocation saves what lives across them, and they are calls (`IS_CALL`):
`has_calls()` gives the function a frame, and the vzeroupper pass treats them
as calls. A tail call needs no
care: its arguments are computed before the epilogue, the TLS call among
them, and shrink wrapping puts the frame only where the call is.

### Selection

The address matcher (`x86/isel/_isel_address.py`) folds the parts that take
no register into memory operands: a local exec or local dynamic offset is the
symbolic displacement (`x@TPOFF`, `x@DTPOFF`), and the thread pointer is the
`%fs` segment, as LLVM's `matchLoadInAddress()` folds the load of `%fs:0`.
That relies on `%fs:0` holding the thread pointer itself, which LLVM assumes
for glibc, Android and Fuchsia only (`X86Policy.thread_pointer_segment`);
elsewhere the thread pointer stays a register. `llvm.thread.pointer` is the
same value and folds alike (`thread_pointer_rule()`). A LEA ignores segments, so
`_isel_address()` matches with `segment=False`, and `AddressProperties`
carries the segment for every pass that copies an address.

What is left is selected in `x86/isel/_isel_tls.py`: the thread pointer as
`movq %fs:0` and an initial exec offset as a GOT load, both on the ARBITRARY
state like a constant pool load, so that they move and are recreated freely;
a pointer plus an initial exec offset as `addq x@GOTTPOFF(%rip)`; a constant
offset as `movq $x@TPOFF`. The calls are `TLS_addr64`, `TLS_base_addr64` and
`TLSCall_64`, whose generated definitions the table generator rewrites into
calls with a clobber mask and RAX as result; `x86/emit.py` writes their
sequences.

Darwin has its own scheme for every model: `movq _x@TLVP(%rip), %rdi` loads
the address of the variable's descriptor, and `callq *(%rdi)` calls the
function in it, which returns the address in RAX and keeps every other
register but RDI, the flags and the vector registers (LLVM's
`CSR_64_TLS_Darwin`).

### TLS descriptors

`X86Policy.tls_descriptors` replaces `__tls_get_addr` by a call through
the variable's TLS descriptor. It is LLVM's default on Fuchsia
(`Triple::hasDefaultTLSDESC()`), and what `-mtls-dialect=gnu2` asks for
elsewhere. Clang does not record that in the IR, so `cg_test.py
--enable-tlsdesc` (llc's `-enable-tlsdesc`) sets it, and `llpc` passes it on
from `-mtls-dialect=gnu2`:

| model | address of `x` | load of `x` |
|---|---|---|
| general dynamic | `leaq x@tlsdesc(%rip), %rax`; `callq *x@tlscall(%rax)`; `addq %fs:0, %rax` | the call; `movl %fs:(%rax), %eax` |
| local dynamic | the call for `_TLS_MODULE_BASE_`; `movq %fs:0, %r`; `leaq x@DTPOFF(%r,%rax), %r` | the call; `movl %fs:x@DTPOFF(%rax), %eax` |

The descriptor's function returns an offset from the thread pointer, not an
address. So `I_X86TLSDescriptor` is an i64 like `I_X86TLSOffset`, and the
expansion is the thread pointer plus that offset. Local dynamic adds the
offset the descriptor of `_TLS_MODULE_BASE_` gives for the module's block
to the variable's `@DTPOFF` in it.

Every function names the same symbol for the block, so CSE leaves one call,
as it does for `__tls_get_addr`; the linker defines the symbol. The block
offset and the variable offset are added first, and the thread pointer to
that sum. The address matcher opens one term at a time and keeps only steps
that still fit an address. Adding the call's result to the thread pointer
first would leave three registers at the step that brings in an index.
Ordered this way, segment, base register, displacement and index all fit.
`select_tls_add()` folds the `%fs:0` load into the `addq` that forms an
address, as llc does.

The function keeps every register but RAX and the flags (the x86-64
TLSDESC ABI), so `TLS_desc64` carries a clobber mask of those two, and
allocation keeps everything else in registers across the call. It still
counts as a call for the frame, which keeps the stack aligned as llc does.
The vzeroupper pass treats only a call that clobbers every YMM register as
one that wants the upper halves clean: a YMM value may live across a
descriptor call, and a `vzeroupper` in front of it would destroy it.

### `-fno-plt`

Clang's `-fno-plt` sets the module flag "RtLibUseGOT"
(`X86Policy.rtlib_use_got`). The emitter then writes `callq
*__tls_get_addr@GOTPCREL(%rip)` in both `__tls_get_addr` sequences, as llc
does. That call is two bytes longer than the one through the PLT, so the
general dynamic sequence drops one `data16` and stays at 16 bytes.

For ELF, selection also uses `CALL64m` with a RIP-relative GOT address for
preemptible callees declared `nonlazybind`, including attributes in a group.
`TAILJMPm64` carries the same address for an eligible tail call, emitting
`jmpq *f@GOTPCREL(%rip)`. Invokes use `CALL64m_INVOKE` and retain their normal
and exceptional edges. These are real memory operations in MIR, with the
call's state, ABI arguments and frame dependency; a tail jump has the same
exit edge and epilogue requirements as its direct form. A `dso_local`
callee keeps a direct branch. Other object formats keep their existing call
sequences.

Calls introduced by memory-intrinsic or floating-point lowering carry
`runtime_call=true` on the generic call. With `RtLibUseGOT`, this selects
the same GOT forms without changing the callee declaration. An explicit
source call of the same symbol still follows its own declaration: the module
flag alone does not bypass its PLT. The marker survives standalone MIR
captures and parsing. Both forms preserve interposition; bypassing the PLT
also avoids its stub jump.

### Not done

The large code model and x32, which this backend supports nowhere else
either; their TLS sequences belong with them. Thread-local aliases fail
like all aliases. Darwin calls through the descriptor for each access, as
llc does: there is no module base to share, so CSE can only share the calls
for one variable, which it does, where llc calls again.

## Arithmetic

- **`add`/`sub`** (`_isel_add_sub()`) prefer a LEA whenever the address
  matcher covers them: three-address, no flags, no tie, so no copy when the
  input lives on. A folded load or a flag user changes that: `add`/`sub` with
  a memory operand, or the flag-setting form for flag reuse (below), where
  late combining can choose `inc`/`dec`. After allocation, late combining
  also rewrites LEA back into arithmetic where input and output share a register.
  During allocation, a LEA adding two registers whose one value is in a
  spill slot only becomes `add` from the slot into the other register, where
  that one dies there and no flags live on across it
  (`x86/mutate.py:_fold_lea()`). The allocator says which registers hold
  values that live on past the LEA, so flags a predecessor computed for a
  branch in this block or a later one count as well as those of the block.
  A check of the block alone missed the first, and the allocator then had
  to keep them through the `add`: it spilled EFLAGS through a general
  register, which the verifier rejects.
  An `or disjoint` is an `add` to both, as in LLVM's address matching: its
  operands share no set bit, so nothing carries. Its flags agree with
  `or`'s (no carry, no overflow), so flag reuse need not tell them apart.
  Scalar legalization keeps `disjoint` when it widens the operation: carries
  only move up, so the low bits still add.
- **`mul`** (`_isel_mul()`): by 2, 3, 5 or 9 a LEA, by another power of two a
  shift, by an encodable constant `imul r, r/m, imm`, else `imul r, r/m`.
- **Division** (`_isel_divrem()`): `sdiv`, `udiv`, `srem` and `urem` support
  scalar widths 1 through 64. Signed division uses `cdq`/`cqo` and `idiv`.
  Unsigned runtime division at 8 and 16 bits uses `divb` and `divw` directly.
  The byte form zero-extends the dividend into AX and returns AL and AH;
  an explicit read of AH uses a NOREX extension. The word form clears DX
  and divides DX:AX. Wider unsigned division uses `div` with a zeroed high
  half. Odd widths and promoted signed operations extend their operands
  to the selected width. The selected result is the quotient or remainder.
  All forms take state, since they may trap, and model their EFLAGS clobber.
  A single-use divisor load can fold if its access width matches the
  instruction. Contracting the input state retains sibling reads and maps
  both the load and division outputs to the new state.
  For unsigned i64 operations, the upper-bound analysis can prove both operands
  fit i32 and select a single native 32-bit divide; it counts the unsigned
  comparisons with constants that the branches into the divide's block took
  (`dominated_upper_bound()`), as a loop guard bounds a trip count's divisor. If only the divisor fits,
  `x86/division.py` supplies a balanced pseudo that tests the dividend's upper
  half and chooses DIV32 or DIV64. Both paths produce full-width quotient and
  remainder; DIV32 zeroes their upper halves. The divisor's proven bound is
  essential: an arbitrary i64 divisor must never be truncated. The pseudo
  retains the fixed RAX input, RAX/RDX outputs, state and flag clobber.
  The width test writes RDX before reading the divisor, so its fixed
  early-clobber result keeps the divisor in another register.
  Where neither bound is proven, `guard_wide_divisions` of the policy (LLVM's
  `TuningSlowDivide64`, off when optimizing for size) selects pseudos of the
  same contract that test at run time, as LLVM's BypassSlowDivision does: the
  upper halves of both operands, or for a dividend proven to fit, whether the
  divisor exceeds it, which gives quotient 0 and the dividend as remainder
  without a divide. This latter pseudo reads the usual incoming zero in
  RDX for its DIV32. A signed divide takes DIV32 for operands that fit 32
  bits unsigned, which are non-negative, and CQO and IDIV64 otherwise.
  Operands that look like hashes (`_likely_wide()`: XOR, multiplication by
  a constant wider than 32 bits, block arguments fed only by such values)
  keep the plain divide, since they seldom fit. The test needs the divisor
  in a register, so a guarded divide does not fold its load, as with LLVM,
  whose guard is in place before selection. A narrowed logical i64 divisor load stays
  separate, so its access width and state are preserved.
  Before selection, `x86/isel/divrem.py` pairs a quotient and remainder of
  the same SSA operands, logical width and signedness in one block. They
  share an input state or have a state chain from the first to the second,
  optionally through ordinary loads and stores. One native divide supplies
  both fixed-register results. It keeps the first member's state input even
  when the worklist requests the second first. Once the first divide has
  completed, an identical duplicate cannot trap; eliminating it forwards its
  own incoming state, retaining every intervening memory effect. Equal input
  states retain the native divide's output for both members. Calls, volatile
  and atomic accesses, different blocks, additional state dependencies and
  reversed state order remain barriers. Constant divisors retain their
  arithmetic lowering. A shared divisor load currently stays separate,
  because the existing load-folding rule requires a single generic use.
- **Division by a constant** (`_divide_by_constant()`) needs no `div`, which
  takes tens of cycles. The constants come from `isel/magic_division.py`:
  the classic round-up magic number where one fits the register, Robison's
  round-down variant (`(x + 1) * magic`) where rounding up would need one bit
  more, both chosen with the tight bounds of Lemire, Bartlett and Kaser
  (2021), and Hacker's Delight's construction for signed division. Up to 32
  bits the dividend is extended to 64 and one 64-bit `imul` gives the high
  half, the increment then needing no care; at 64 bits `mul`/`imul` leave it
  in `rdx`, and the increment saturates (`add $1; sbb $0`). With BMI2,
  unsigned high products use `MULX64Hrr`: RDX supplies the dividend, the
  result can use any general register, and flags are untouched. The emitter
  repeats the destination in both output positions of `mulx`, as LLVM's
  `X86MCInstLower` does, retaining the high half without a scratch register.
  Signed products still use `imul`; overflow intrinsics still need `mul`'s
  flags. An even divisor whose round-up magic number would need one bit more
  shifts the dividend right by its trailing zero bits instead and divides by
  the odd part, as LLVM's `BuildUDIV` does: `x / 10^9` is `shr $9`, a
  multiplication by `0x44b82fa09b5a53` and `shr $11`, where the increment
  would put `add $1; sbb $0` in front of the multiplication. On 32 bits the
  pre-shift zero-extends the dividend as well. Only odd divisors increment.
  Where the tuning CPU's 64-bit `mulx` gives its high half as quickly as
  `imul` its product, Zen 3 on (`high_multiply_division` of x86/policy.py),
  a 32-bit dividend that would need the increment or the pre-shift is
  multiplied by its 33-bit round-up magic number instead, placed at the top
  of a 64-bit constant (`bounded_unsigned_division()` with the largest
  32-bit dividend), so that the high half of `mulx` is the quotient: one
  operation deep where `x + 1`, `imul` and the shift are three, as LLVM
  does for every CPU. Folly's `x % 7` on a latency chain is a cycle shorter
  per step on Zen 5. On Skylake the `mulx` is a cycle slower than `imul` and
  two micro-ops, so the chain is as long and the throughput worse; it and
  generic tuning keep the `imul` sequence, and so does a function optimized
  for size, whose 10-byte constant would not pay.
  Powers of two are shifts. A signed division by `±2^k` adds `2^k - 1` to a
  negative dividend before the arithmetic shift: for 2 the sign bit, for
  `k` up to 31 a `lea` of the biased dividend that a `cmov` on the sign of a
  `test` picks, as LLVM's `buildSDIVPow2WithCMov` (two operations deep, where
  the sign bits shifted down to `k` low ones take three); a larger bias
  takes those shifts, since no displacement holds it. The remainder masks
  the biased dividend. The sign bit that rounds a signed quotient towards
  zero is read before the quotient's last arithmetic shift, which keeps the
  sign, so the two shifts run side by side. A division with LLVM's `exact`
  flag shifts out the divisor's factors of two (arithmetically when signed)
  and multiplies by the inverse of its odd part modulo `2^width`
  (`exact_division()`, LLVM's `BuildExactUDIV`/`BuildExactSDIV`).
  ±1 is the dividend or its
  negation; the remainder is `x - q * d`. A signed dividend of at most 16
  bits uses the magic number of its own width
  (`signed_division(d, bits)`), whose product with the sign-extended value
  fits a 32-bit `imul`: the bits from `bits` up are `mulhs`, so no 64-bit
  product or `movslq` is needed, as LLVM's `BuildSDIV` after promotion; the
  dividend's `movsx` takes its load (`movsbl (mem)`). Where its users read only its
  low `n` bits (`demanded_low_bits()`), `d` counts as its `n`-bit signed
  value when that is smaller: `x % 255` stored as a byte is `x + q`, as
  LLVM's demanded-bits simplification of its expanded remainder gets it.
  The demand query here stops at users with poison flags; such a
  remainder, `trunc nuw (urem x, 255)` as clang writes `x % 255` stored as
  a byte, became `x + x / 255` before selection, with the flag dropped
  (doc/isel.md): a `nuw` left on it would let a zero extension of the
  truncation take the register of `x + q` as it is
  (`_zero_after_truncation()`). Nothing traps any more, so the
  operation passes its state on. A divisor of zero keeps the `div`.
  An unsigned dividend with a known upper bound (`isel/generic_analysis/bounds.py`:
  a remainder, a mask, a shift, arithmetic that cannot wrap) takes the
  smallest magic number for dividends up to it
  (`bounded_unsigned_division()`), as LLVM's `BuildUDIV` uses known leading
  zeros. Where that fits an immediate and the product 64 bits, the quotient
  is one `imul` and a shift: Shootout/random's `(r * 3877 + 29573) % 139968`
  multiplies by `0x1df75681` and shifts by 46, as llc does. Otherwise the
  bound still goes into the choice of the high-half magic number, which may
  then need no pre-shift or increment. A bound below the divisor gives the
  quotient 0 and the remainder the dividend, before any plan: from the
  divisor up, `2^shift <= divisor * magic <= bound * magic < 2^64`, below it
  nothing bounds the shift (2^64 + 1 = 274177 * 67280421310721: a dividend
  below 2^45 would shift by 64). `test/x86/arith/cg.divisor_above_bound.t`.
  Vector divisions by constants run this scalar expansion per lane.
  `test/x86/arith/division_by_constant.mi` shows the sequences, and
  `test/x86/arith/cg.division_by_constant.t` checks every form against llc's build.
- **Comparison carry masks** (`_isel_sext()`): a same-block integer
  comparison sign-extended from i1 to a native scalar width can use the
  carry-only comparison selected by `_carry_flags()`. Its generated LLVM
  `SETB_C32r`/`SETB_C64r` pseudo reads only EFLAGS and defines the entire
  destination plus the EFLAGS clobber. Emission writes `sbb reg, reg`:
  subtracting the same physical bits cancels them, leaving zero or all ones
  according to CF, with no initialized scratch value or register tie needed.
  Opposite carry polarity inverts that mask with XOR. Unsigned orders and
  equality/inequality against zero reuse the existing carry matcher, including
  its width, immediate and state-safe load restrictions. Carry-only flag
  recovery recognizes these pseudos alongside ADC/SBB users.

  The comparison must have only the sign extension as its data user; shared,
  cross-block and frozen predicates keep their existing materialization.
  Signed ordering and other predicates that need more than CF fall back to
  ordinary sign extension. No promise is made about arbitrary upper bits of
  an incoming i1 parameter: this rule requires the defining comparison.
  The destination's flags are modeled as written even though the mask has
  no data inputs; schedulers therefore retain the carry dependency and
  cannot move another flag definition across it. Fresh literal-oracle
  runtime checks and captured MIR live in `test/x86/arith/carry_masks*`.
- **Constant divisibility**: a remainder by a constant compared for
  equality reaches selection already as an inverse multiplication and an
  unsigned comparison (doc/isel.md, "Divisibility tests"). Selection gives
  the comparison its usual forms: `cmp limit+1` and the carry where the
  boolean is added, a 32-bit `cmp` of the zero-extended value for a 16-bit
  limit (no length-changing prefix), and the rotate as `ror`. Fresh IR and
  MIR in `test/x86/arith/divisibility*` guard the patterns; two runtime
  checkers cover signed extrema, negative and even divisors, large
  unsigned divisors, nonzero remainders, every i8 and i16 dividend, and
  branch consumers.
- **Shifts** take an immediate count modulo the width, or a variable count.
  Under BMI2, variable shifts use `shlx`/`shrx`/`sarx`: separate destination,
  a general register for the count, and no EFLAGS clobber. Otherwise the
  legacy form takes `cl`. Immediate shifts keep the smaller legacy encoding.
  A full-width left shift by 1 to 3 is a LEA (`lea (%r,%r)`, `lea (,%r,4)`),
  untied like LLVM's convertToThreeAddress makes it where the source lives
  on; late combining turns it into `add %r, %r` or `shl` where the registers
  coalesce.
  BMI2 may fold an adjacent single-use 32- or 64-bit load, with the usual
  state and ordering checks; narrow loads retain their original access width.
  Right shifts still extend narrow sources before shifting. Counts narrower
  than five bits are zero-extended so register garbage cannot change them.
  An `and` that only keeps a count below the width goes where the value has
  the register's width, as for `bt` (`_strip_count_mask()`): the register
  forms take the count modulo their width themselves, and a count the `and`
  would have cut down leaves the LLVM result poison anyway.
- **`llvm.smin`/`smax`/`umin`/`umax`** select scalar integers from `i1`
  through `i64` using the shared `expand_minmax()` helper before legalization.
  It builds an `icmp` and `select`, freezing nonconstant inputs so
  both uses see the same value. Ordinary comparison and select matching then
  choose `cmp`/`test` and a signed or unsigned `cmov`, including immediate
  comparisons for constant operands. Loads stay separate, shared by the
  comparison and move, and the intrinsic forwards its incoming state. Vector
  overloads and integers wider than 64 bits are not supported.
- **`llvm.abs`** expands at its logical width to freeze, signed comparison,
  subtraction and select before legalization. Legalization extends the signed
  comparison and chooses a 32- or 64-bit subtraction. The selector respects that
  operation width, including widths such as i33 carried in 64 bits.
  For `abs(sub nsw a, b)`, x86 first opts into the shared
  `expand_abs_difference()` helper. It builds generic forward and reverse
  differences and selects between them using the reverse difference's sign.
  Ordinary selection reuses SUB's flags for CMOV; normal MIR CSE can share the
  forward difference with other users. Both operands are frozen before being
  duplicated; x86 forwards these freezes to the already fixed MIR values.
  The new subtractions wrap so `INT_MIN` remains valid when abs's poison flag
  is false. Other forms use the generic abs expansion.
- Odd-width scalar `ctlz` and `cttz` first zero-extend to a supported width.
  The leading count subtracts the padding. A trailing count with defined
  zero sets the first padding bit so a zero input counts the original width.

- **Bit counts and byte swaps** (`x86/isel/_isel_intrinsics.py`) use LZCNT,
  TZCNT (BMI) and POPCNT where the policy's features have them, in LLVM's
  forms: `llvm.ctlz` is `lzcnt`, which counts the width for zero, of an `i8`
  zero-extended to 32 bits less 24; `llvm.cttz` is `tzcnt`, for `i8` and
  `i16` in 32 bits with the bit above the width set unless zero is poison;
  `llvm.ctpop` is `popcnt`, of `i8` and `i16` zero-extended to 32 bits. A
  load of the instruction's width that only the count reads folds into it,
  where the call is off the state chain, as the attributes LLVM gives these
  intrinsics put it whether a declaration spells them or not
  (`_count_value()`, doc/isel.md). On processors with TuningPOPCNTFalseDeps or
  TuningLZCNTFalseDeps the destination gets a zeroing `xor` where it was
  written recently (doc/false_dependencies.md). Without those features,
  `llvm.ctlz` is `bsr`
  and an `xor` with width-1 that turns the index of the highest set bit into
  the count. `bsr` leaves its destination alone for a zero source, which the
  tables model as a tied `fallback` operand: a fallback of 2*width-1 comes out
  of the `xor` as the width, and where zero is poison the fallback is an
  ARBITRARY value. An `i8` is zero-extended and counted in 32 bits, since
  whatever lies above its bits would be found first. `llvm.cttz` is `bsf`
  with the width as fallback; for `i8` and `i16`, an `or` of the bit just
  above the width stops the search there, and bits above it do not matter.
  Generic `I_BSwap` (including normalized `llvm.bswap`) is `bswap`, or for
  `i16`, `rol $8`. `x86/isel/_isel_bswap.py` folds a compatible load or store
  into `MOVBE16/32/64rm/mr` when `FeatureMOVBE` is enabled. Load folding uses
  the normal single-use/state/dependency checks; store folding requires a
  single-use swap and an exact memory-width match. MOVBE stores keep the
  prepass's protected pointers materialized, as ordinary stores do. Only
  loads may use the approved shared-address latency exceptions. Atomic and
  volatile accesses are not folded. Without MOVBE the wide access remains, with a
  separate swap. MOVBE is guaranteed by x86-64-v3, not x86-64-v2; explicit
  feature overrides are respected. LLVM uses the same load/bswap and
  bswap/store patterns in
  [X86InstrMisc.td](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Target/X86/X86InstrMisc.td).
  The instruction-table generator marks these memory forms as loads/stores,
  giving them state operands, results and the corresponding memory traits.
  Byte-tree recognition happens earlier in generic MIR (see
  [Combining byte accesses](isel.md#combining-byte-accesses)), enabled for
  unaligned accesses up to eight bytes in both x86 pipeline drivers.
  Before vector legalization, `isel/loaded_bytes.py` also recognizes exact
  native-order byte reconstruction through vector shuffles, extensions,
  shifts and OR reductions. x86 enables unaligned result loads up to
  32 bytes; legalization splits them where the target lacks a native form.
  This removes byte-column construction before its type expansion, rather
  than selecting each intermediate shuffle independently. The generic
  [byte reconstruction proof](isel.md#recovering-loaded-words-from-vector-byte-reconstruction)
  retains state observers and rejects holes and reordered bytes.
  SSSE3 can still handle reordered bytes by shuffling the original
  vector (see [vector selection](x86_vectors.md)).
  `llvm.bitreverse` uses GFNI or SSSE3 when available (doc/x86_vectors.md).
  Its odd scalar widths up to 127, and those of `llvm.bswap` (Clang forms i48
  for a six-byte network number), are zero-extended to the next supported
  width (8, 16, 32, 64 or 128) in `isel/expand.py`. Reversing that value places
  the original bits at the top, so a logical right shift by the added width
  precedes truncation back to the original type. The widened intrinsic
  remains available for GFNI or SSSE3 selection.
  Its baseline expansion is
  `bswap`, then nibbles, pairs of bits and single bits swapped with masks,
  shifts and `or`, as LLVM expands it without GFNI. Without POPCNT, scalar
  `llvm.ctpop` expands into masked pairwise sums in `isel/expand.py`; with
  it, so do only the odd widths, which count at the next byte width. The saturating
  `llvm.{u,s}{add,sub}.sat` wrap and then select their bound where they
  overflowed, which the unsigned forms see by comparing the result with an
  operand and the signed ones from the signs. `llvm.is.fpclass` tests the
  bits of its operand. Inputs are frozen before duplication.
  `llvm.scmp`/`llvm.ucmp` expand to the difference of the two zero-extended
  comparisons (doc/intrinsic_lowering.md); for `ucmp`, flag reuse turns the
  second into `sbb $0` on the first's borrow.
- **Prefetches and BZHI** (`x86/isel/_isel_intrinsics.py`) follow LLVM's
  patterns. A data `llvm.prefetch` is `prefetcht0`, `t1`, `t2` or `nta`
  for locality 3 down to 0, and a write prefetch `prefetchw` where the CPU
  has PRFCHW; an instruction prefetch is `prefetchit0` or `t1` for
  locality 3 and 2 with PREFETCHI, and dropped otherwise. The tables give these instructions state, as LLVM's `prefetch`
  node has a chain, and the pointer is an address use like a load's
  (`call_address_operand()` in isel/address_uses.py), so its sum folds into
  the memory operand. `llvm.x86.bmi.bzhi.32`/`.64`, which only code
  compiled for BMI2 calls, is `bzhi`, and `llvm.x86.bmi.bextr.32`/`.64`,
  for BMI, is `bextr`.
- **`llvm.pdep` and `llvm.pext`**, into which LLVM 23 upgrades the
  `llvm.x86.bmi.pdep`/`pext` intrinsics, are BMI2's `pdep` and `pext` of
  i32 and i64. As LLVM promotes them, i8 and i16 use the 32-bit forms: PDEP
  deposits the source's low bits at the mask's set bits in order, so mask
  bits above the width only fill result bits nobody reads and the operands
  go in as they are; PEXT packs the selected bits from the bottom, where a
  stray mask bit above the width would land among the low ones, so its mask
  is zero-extended. A full-width load of the mask that only the call reads
  is the memory operand, the call moving to the load's state; the source has
  no memory form. LLVM's `TuningSlowPDEP`/`TuningSlowPEXT` (Excavator, Zen 1
  and 2, where both are microcoded and take a time that grows with the
  mask's set bits) only stop it from vectorizing them: scalar calls still
  get the instructions, and so they do here. Without BMI2,
  x86/isel/lower_generic.py expands them as LLVM's `expandPDEP()` and
  `expandPEXT()` do (Hacker's Delight 7-4 and 7-5, in isel/expand.py):
  log2(width) rounds that each move the bits that travel an odd multiple of
  a power of two, their masks from the parallel suffix XOR of the mask's
  complement (LLVM's `clmul(x, -1)`); the code is as long as llc's.
- **CRC32**: `llvm.x86.sse42.crc32.32.8`, `.32.16`, `.32.32` and `.64.64`,
  which clang's `_mm_crc32_u8` to `_u64` and `__builtin_ia32_crc32qi` to
  `di` call, are `crc32b`, `crc32w`, `crc32l` and `crc32q`
  (`x86/isel/_isel_intrinsics.py`). The CRC operand is tied to the result;
  a load of the data of its width that only the call reads is the memory
  operand. LLVM's x86 intrinsics are `memory(none)` but not `speculatable`,
  so llvm2mir keeps the call in the state chain; as it has no effects, the
  fold moves it to the load's state like other pure consumers. LLVM selects
  them with the `crc32` feature only, which `-msse4.2` and `-mcrc32` give,
  and so do we; without it, selection refuses, as llc cannot select them
  either. The 64-bit form reads only the low half of the CRC it continues
  and writes the 32-bit CRC zero-extended: `operand_bits()` of
  x86/mutate.py says the first, x86/extension_analysis.py the second, so late
  combining drops the `movl %eax, %eax` that clang's `zext`/`trunc` around
  `_mm_crc32_u64` leaves, which llc keeps in the loop. LLVM's
  former `llvm.x86.sse42.crc32.64.8`, which it upgrades on reading, is not
  read (TODO.md, "Remaining atomics, bundles and intrinsics").
- **Carry-less multiplication**: `llvm.x86.pclmulqdq` (clang's
  `_mm_clmulepi64_si128`) is PCLMULQDQ with the `pclmul` feature, its VEX
  form under AVX (x86/vex.py) and its EVEX form with VL and `vpclmulqdq`
  (x86/evex.py); `llvm.x86.pclmulqdq.256` is VPCLMULQDQ's YMM form with the
  `vpclmulqdq` feature, in a graph of YMM pieces, so it needs AVX2 here
  where llc takes AVX (`_carryless_multiply()` in
  x86/isel/_isel_vectors.py). Bit 0 of the immediate picks the qword of
  the first operand, bit 4 that of the second. A load that only the call
  reads is the memory operand, as for CRC32 moving the call to the load's
  state; a load of the first operand takes the second's place with the
  immediate's halves exchanged, as LLVM's `PCLMULCommuteImm` does. The SSE
  form, as LLVM's `memop`, folds only a load aligned to 16 bytes; VEX
  folds any. `llvm.x86.pclmulqdq.512` has no legal type: vectors of 512
  bits are YMM pieces at most and a target intrinsic is not taken apart
  (doc/x86_vectors.md). AVX-512's `pternlog` intrinsics are in
  doc/x86_vectors.md, "Ternary Boolean expressions".
- **AES-NI**: `llvm.x86.aesni.aesenc`, `aesenclast`, `aesdec`, `aesdeclast`,
  `aesimc` and `aeskeygenassist` (clang's `_mm_aes*_si128`) are their
  instructions with the `aes` feature, the VEX forms under AVX (x86/vex.py)
  and EVEX with VL and VAES (x86/evex.py); the `.256` rounds are VAES's YMM
  forms with `vaes`, the `.512` ones its ZMM forms with `vaes` and
  `avx512f` (`_aes()` in x86/isel/_isel_vectors.py), or two YMM rounds in a
  graph of YMM pieces (x86/isel/wide_intrinsics.py). A load of the
  round key, or of the one operand of AESIMC and AESKEYGENASSIST, that only
  the call reads is the memory operand, aligned for SSE as with PCLMULQDQ;
  the state of a round is never one, as LLVM does not commute them. The
  `.512` rounds have no legal type.
- **`lddqu`**: `llvm.x86.sse3.ldu.dq` and `llvm.x86.avx.ldu.dq.256`
  (`_mm_lddqu_si128`, `_mm256_lddqu_si256`, snappy's 32-byte copies) are
  rewritten into unaligned loads before vector legalization
  (`unaligned_load_rule()` in x86/isel/memops.py), with SSE3 and AVX as
  LLVM selects LDDQU: as a target intrinsic the 256-bit one would need
  YMM pieces, which a graph with AVX alone or a costlier YMM choice does not
  take, while a load splits. LDDQU reads what MOVDQU reads; it differed only
  on CPUs before Core 2, for loads crossing a cache line, so the plain load
  is what llpc emits where llc writes `lddqu`.
- **Lowest-bit and highest-bit-index idioms**: for scalar i32/i64,
  `x & (x - 1)` selects BMI's BLSR when the decrement has one use. Both
  AND operand orders, `add x, -1` (either order) and `sub x, 1` match.
  Zero still produces zero; overflow flags on the source decrement only
  make additional inputs poison. Narrow logical widths, a shared decrement
  and targets without BMI keep ordinary selection.

  `x & -x` selects BLSI, the lowest set bit, when the negation (`sub 0, x`)
  has one use, and `x ^ (x - 1)` BLSMSK, the bits up to and including it,
  when the decrement does, in the same forms and widths as BLSR. A load of
  the full width that only the idiom reads, though twice, folds into the
  memory form (`_isel_lowest_bit_idiom()`): the AND or XOR moves to the
  load's state, which keeps it before later stores, as other pure users of
  a folded load do. Volatile and atomic loads, loads with other users and
  loads in other blocks stay apart.

  BLSR's ZF and SF describe the result, so zero/sign consumers may reuse
  them and the scheduler may reconstruct them with TEST. CF instead tests
  whether the input was zero, and PF is undefined: BLSR is deliberately
  classified as a partial flag producer. BLSI and BLSMSK are too: BLSI's
  CF says whether its input was nonzero, and BLSMSK clears ZF, which is
  right for its result, never zero. Other conditions retain their own
  comparison, including signed-greater even though these clear OF.

  An AND that only a zero or sign test of its block reads is selected for
  its flags where it is BLSR, BLSI, ANDN (`x & ~y`) or BZHI, instead of the TEST
  of its operands, which takes a second instruction for the decrement,
  negation or complement (`_bmi_and_idiom()`). ANDN clears OF and CF, but
  its PF is undefined: it is a partial flag producer as well. LLVM's subset
  test `(x & y) == y`, and `!=`, is ANDN of `~x & y` and its ZF when the AND
  has no other user (`_isel_subset_test()`). LLVM also selects BLSR, BLSI
  and BLSMSK for 8- and 16-bit values in 32-bit registers; we do not yet.
  See the [Intel instruction reference](https://cdrdv2-public.intel.com/835757/325383-sdm-vol-2abcd.pdf).

  `ctlz(x, true) xor (width - 1)` selects BSR directly for i32/i64 when
  the count has one use. Zero is already poison; `ctlz(x, false)` must keep
  its defined zero result. An intervening freeze, a different XOR constant
  or a shared count prevents the fold. As in
  [LLVM's BSR combine](https://reviews.llvm.org/D141464), a target with both
  LZCNT and `TuningFastLZCNT` keeps LZCNT/XOR. BSR uses the existing tied
  ARBITRARY fallback operand; its destination dependency remains subject
  to allocation, and fewer instructions alone do not establish lower
  latency. This fold does not change allocation or false-dependency policy.
  BSR's flags describe its input, so a comparison of the resulting index
  needs a separate TEST. Loads remain separate in this register-form fold.
- **Masked shift counts and low-bit extraction** (`x86/isel/__init__.py`):
  a full-width register shift or register `bt` reads only the low count bits.
  Selection bypasses zero extensions whose source defines every hardware
  count bit, even without an AND, and an AND preserving all those bits.
  It keeps narrower masks and does not apply this rule to narrow logical
  data widths. A sign extension, truncation or freeze stops this traversal.
  Only one AND is bypassed: recursively removing nested masks can extend
  the raw count's live range while a shared range test still needs the
  intermediate masked count.
  This removes the count computation at target selection, not by introducing
  an unmasked generic shift: an explicitly masked, defined source stays
  defined even when the original input count exceeds the data width.

  With BMI2, a mask of the `n` low bits of scalar machine-width data is
  BZHI with index `n`, after LLVM's `matchBitExtract()`: `x & ((1 << n) -
  1)`, `x & ~(-1 << n)`, `x & (-1 >> (width - n))` and `(x << (width - n))
  >> (width - n)`, where `n` may be the width, and `(1 << n) - 1` alone,
  BZHI of all ones (`_isel_low_bit_mask()`, `_isel_low_bits_by_shifts()`,
  `_isel_low_bit_mask_alone()`). On defined LLVM executions BZHI keeps
  exactly the bits the mask does, including an empty result for zero;
  out-of-range source shifts are poison, and the selected result may be
  concrete there. See the
  [LLVM shift semantics](https://llvm.org/docs/LangRef.html#shl-instruction).
  The shift building a mask must have no other reader; the mask itself may
  have several, as long as all are such ANDs: each becomes a BZHI and the
  mask goes. LLVM takes a mask other instructions read as well, which
  leaves it computed and saves nothing; we keep the AND then. LLVM also
  takes a shift amount other than `width - n` and subtracts it from the
  width itself, a `mov` and a `sub` for the shifts it saves; llc's code is
  longer for it, and we keep the shifts.
  Constant qword masks keeping more than 32 and fewer than 64 low bits use
  BZHI too: their register-sized mask becomes a small shared index, and the
  result has no destination tie. Encodable immediate masks, the free
  zero extension of a dword, noncontiguous masks, and constants with other
  readers retain their ordinary forms (`_wide_constant_low_bit_mask()`).
  BZHI uses the low byte of its index and saturates rather than wrapping at
  the data width ([Intel instruction reference](https://cdrdv2-public.intel.com/671110/325383-sdm-vol-2abcd.pdf)).
  Consequently its original count, including any explicit mask, is retained,
  but a zero extension of the count from 8 bits or more is not needed
  (`_bzhi_index()`). A full-width load of `x` that only the mask's AND (or
  the shifts) reads is the memory operand, volatile too: BZHI reads it once
  at its width, and moves to the load's state.
  Its ZF and SF describe the result, as the AND's would; CF says whether the
  index reached the width, and PF is undefined, so a zero or sign test reads
  them as it does BLSR's (`FLAG_PRODUCERS`). A guard such as `n >= width ?
  x : x & mask` stays a comparison and a `cmov`, as in llc. Narrow data and
  targets without BMI2 keep ordinary selection.

  On a CPU with BMI and a fast BEXTR (`TuningFastBEXTR`: AMD's Jaguar,
  Piledriver to Excavator, every Zen, and Hygon's), `(x >> shift) & (2^n - 1)`
  for scalar i32 and i64 in a loop without calls is BEXTR, as in
  LLVM's `matchBEXTRFromAndImm()`: the control word `shift | n << 8` is a
  constant in a register, which placement hoists out of loops, and BEXTR does
  not overwrite `x`, so the copy and the AND of `shr; and` go. The shift may
  be logical or arithmetic: the field ends at or below the top bit, which
  `shift + n <= width` requires, so it holds no copies of the sign. A
  full-width load of `x` folds into the memory form. Like LLVM, selection
  keeps `(x >> 8) & 255`, which `movzbl` of the high-byte register reads, a
  shift with other users and CPUs whose BEXTR is slow; TBM's immediate form
  and BMI2's `bzhi`/`shr` for fields wider than 32 bits are not done. BEXTR's
  SF is undefined, so it is no flag producer. LLVM selects BEXTR everywhere;
  we keep `shr; and` outside loops and when the innermost containing loop
  or one of its children makes a call. In short straight-line code the
  control word needs its own instruction, and keeping it live across calls
  can cost a callee-saved register and its save and restore. A call in an
  enclosing loop alone is fine: the inner loop reuses the same control
  without crossing that call. Under pressure the allocator can rematerialize
  the immediate instead of keeping a spill slot for it.
- **Overflow intrinsics**: `llvm.{s,u}{add,sub,mul}.with.overflow` is the
  arithmetic instruction and `seto`, or `setb` for an unsigned sum or
  difference. Unsigned products are `mul` with its fixed `rax`/`rdx` (32 and
  64 bits), signed ones `imul` (16 to 64 bits); `mul` sets OF exactly when
  the high half is not zero. The `{iN, i1}` result selects member by member
  like the structs of exception handling (`aggregate_parts`). Of 65 to 128
  bits they expand into i128 limbs before selection
  (`expand_wide_overflow()` of isel/overflow.py): an `extractvalue` takes
  its part, and a pair returned or passed whole is built again from both.
- **`and`/`or`/`xor`**: immediate, then a folded load, then registers. `or` of
  two shifts that together form a rotate or double shift becomes
  `rol`/`ror`/`shld`/`shrd` (`_match_or_funnel_shift()`), as do the
  `llvm.fshl`/`fshr` intrinsics. BMI2 selects `rorx` for constant 32- and
  64-bit rotates, reversing a left rotate's count modulo the width. This
  exposes an independent destination without defining flags. A load of the
  rotated value of the rotate's width that only the rotate reads is its
  memory operand, as llc folds it, volatile too since RORX reads it once at
  its width: the intrinsic, off the state chain, moves to the load's state,
  and the OR absorbs both shifts reading it (`_match_rotated_load()`). Variable rotates
  and funnels with distinct inputs keep their legacy forms. All BMI2 choices
  use the function's shared subtarget policy, including CPU defaults and
  explicit feature disables; they do not require AVX or BMI1. Bytes and
  words rotate with `rolb`/`rorb` and `rolw`/`rorw`; a funnel of two words
  is `shldw`/`shrdw` with a variable count masked to 15, since those take
  it modulo 32 and leave the result undefined past 16. A funnel of two
  bytes, which has no instruction, expands before selection
  (`expand_byte_funnel_shift()`): both bytes side by side in 32 bits,
  shifted by the count modulo 8, as llc does.
  Generic free-width rewriting also exposes 32-bit pairs originally
  expressed with 64-bit operations and masks. A wide right shift retains
  its width when meaningful high bits reach the demanded low word; such a
  pair must not become a 32-bit rotate. Narrowing the surrounding bitwise
  operations remains possible without changing that shift. Table-address
  residency is separate: an indexed address needs a base register because
  x86 cannot combine a RIP-relative displacement with a scaled index.
- **`select`** is `cmov` on the flags of its condition (see below).
  Scalar floating-point selects driven by a same-width `fcmp`
  stay in XMM registers through masks, blends, or exact min/max patterns;
  preparation turns profitable integer-conditioned FP computations into
  diamonds. Remaining floating-point selects transfer their bits through
  integer registers.
- **Floating point** uses scalar SSE: `addss`/`addsd` and friends with a
  folded right operand, `xorps`/`andps` with a sign mask for `fneg`/`fabs`
  (which keeps NaN payloads and signed zero), for `copysign` an `andps`
  clearing the magnitude's sign, one keeping the other operand's sign alone,
  and an `orps` of the two, `andps`/`orps` for an `and`/`or` of two values'
  bits cast back (`_float_logic()`), `sqrtss`/`sqrtsd`, and
  `g.fma` for native `llvm.fmuladd` and `llvm.fma` forms when the
  function has FMA. A rule on `g.fma` moves eligible operand negations
  through products and lane splats and folds them into its sign flags.
  Selection sees `g.fma` and uses those signs to choose `vfmadd`, `vfnmadd`,
  `vfmsub` or `vfnmsub` (`FMA_FORMS`).
  Selection folds the memory operand in a 213 form
  (loaded addend) or a 132 form (loaded factor). Allocation chooses the tie
  using last uses: it can swap the two factors of 213 or retie 132/231 to
  the dying factor/addend while keeping the memory address and state in
  place. Register 213/231 reties and factor swaps likewise cover scalar,
  packed XMM and packed YMM forms. Live operands remain intact; when both
  register inputs live on, the required copy stays. The registry derives
  the forms from `FMA_FORMS` (`x86/instruction_lists.py`, `x86/mutate.py`).
  Otherwise, `expand_fmuladd()` supplies generic `fmul` and
  `fadd` expressions for ordinary selection; `llvm.fma`, which rounds only
  once, becomes a call of the C library's `fma()` or `fmaf()` instead, as
  in LLVM, and vector legalization unrolls a vector one into a call per
  lane (packed `vfmadd` with FMA). Conversions to and from unsigned
  64-bit integers use the
  usual branch-free sequences. Single-use, ordinary i32/i64 loads fold
  into signed `cvtsi2ss`/`cvtsi2sd` memory operands when the memory and
  conversion widths agree. The state matcher also permits moving a pure
  conversion to the load's original state across unrelated effects. Narrow,
  volatile, atomic and shared loads retain their ordinary load selection;
  unsigned i32 conversion still zero-extends to i64 unless `nneg` proves a
  signed conversion valid. VEX memory conversions carry an ARBITRARY
  upper-lane input, selected after allocation by the same clearance policy
  as register conversions (doc/false_dependencies.md).
- **Casts**: `sext`/`zext` use `movsx`/`movzx` for supported native widths.
  `sext` also handles odd widths by shifting; `zext` masks them. Both support
  scalar extensions up to 64 bits. An extension is free where its source's
  register already holds it, and where no user reads its result above the
  source's width (`_demanded_low_bits()`): the users are followed through
  `add`, `sub`, `mul`, `and`, `or` and `xor`, whose low result bits depend on
  the low operand bits alone, to an `and` with a constant mask, a `trunc`,
  or a `shl` by a constant, which drop the rest; anything else reads every
  bit, and the search stops after four levels. CRC32's table index
  `(crc ^ zext(c)) & 255` needs no `mov %eax, %eax`. LLVM does this with
  `SimplifyDemandedBits`, which turns such an extension into an
  `any_extend`. `bitcast` between
  integer and float registers uses `movd`/`movq`.

## Internal extended precision

`x86/isel/_isel_fp80.py` selects internal `x86_fp80` values without rounding them to
binary64. Opcode and scratch-property definitions live in `x86/fp80.py`, so the
MIR parser can load them without importing instruction selection. Their 80 meaningful bits occupy the low bits of ordinary x.vr128 SSA
values, so existing copies, phis and spills preserve the full representation.
Arithmetic and conversions use custom MIR pseudos with balanced x87 sequences.
`x86/fp80_expression.py` describes a postfix expression program, independently
of selection, so the MIR parser and emitter share its operand model. Selection
covers local single-use arithmetic, exact float/double extensions, and
64-bit integer conversions that stand at the same state as the expression. Inputs load through private scratch, while intermediate
results remain on the x87 stack. Repeated inputs already on that stack use
`fld st(i)`; popping arithmetic consumes both operands. Truncation, signed
integer conversion and comparison can terminate the expression directly.

Expressions have bounded operation count, input-register demand and stack
depth. Shared arithmetic, calls, effects and block arguments remain XMM
boundaries in MIR; single-op pseudos handle expressions that cannot be covered.
The ordinary expansion balances each pseudo. The costed region planner below
can retain a value in the x87 stack or in a local scratch slot. The program records its variadic operand indices and register
classes so verification, register allocation and operand remapping see every
input. The emitter validates stack depth and balance before expansion.

Supported operations are add/subtract/multiply/divide, fneg, comparisons,
selects, constants, phis, exact-width loads/stores, `fabs`, `copysign`, `sqrt`,
float/double extension and truncation, signed and
unsigned integer conversions through i64, and `llvm.fmuladd.f80` (separate
multiply/add, even on FMA targets). Integer conversion uses `fisttp` when SSE3
is enabled: it truncates independently of the ambient rounding mode without
changing the x87 control word. Older targets temporarily select truncation in
the control word, then restore it. Narrow results use a signed conversion wide
enough to contain every valid result. Unsigned i32 uses the signed i64 form;
unsigned i64 conditionally subtracts the exactly representable upper-half
threshold and restores the high bit after signed conversion. Unsigned i64
inputs convert as signed and add the exactly representable correction for a
negative input. All these sequences balance the x87 stack. Out-of-range and
NaN integer conversions retain LLVM's poison semantics. Ordinary
default-environment FP semantics apply; constrained operations are unsupported.

Scalar bitcasts between `x86_fp80` and `i80` expose the two integer limbs
before wide-integer legalization. The lower limb is the XMM carrier's low
64 bits, and the upper limb zero-extends its fifth word. The reverse cast
puts the low limb in an XMM register and inserts the upper word. MOVQ,
PEXTRW and PINSRW preserve the bit pattern in either direction.

The scratch area is private and shared by these indivisible pseudos. They depend
on FrameSetup, so placement cannot move them before stack allocation. They
expose source/destination registers, frame addresses and EFLAGS clobbers to the
normal backend. Comparisons materialize a boolean inside the pseudo; subsequent
branches test that value, avoiding an unrematerializable flags dependency across
blocks. The assembler expands each pseudo's instruction sequence after register
allocation. Fusion removes scratch traffic within expression trees. The cost
model expands each pseudo's template,
counting instructions and each scratch read/write, including control-word
accesses and register-stack duplicates. Labels cost nothing. Conditional
conversion sequences conservatively include both paths in their static cost;
these weights do not estimate execution latency or ambient rounding effects.

`x86/fp80_regions.py` plans bounded stack residency over the final allocated
and laid-out MIR, without changing MIR or allocator decisions. It retains a
single extended value as a stack mirror, while keeping the XMM boundary copy
for ordinary allocation, spilling and reconciliation. Subsequent expressions
read the mirror through stack-register duplicates. A last use at the start of
a program consumes it directly; simple binary expressions can reverse their
input order with a reverse subtraction/division where needed. Nearest future
use chooses which result to retain. A block argument or dominating value may
remain resident only when every predecessor can provide the corresponding
value without an edge reload. Conflicting demands and unavailable incoming
values fall back to balanced boundaries.

The other live value can use a local ten-byte spill. The spill stays in the
existing private scratch slot across compatible pseudos in the same block.
A later expression loads it directly with `fldt`; any instruction that
may overwrite that slot or obscure its address ends the spill's lifetime.
The emitter skips the XMM copy only when every allocated use is served by
the stack or this spill. It tracks actual reads during expansion because a
program can consume a stack input and later read the same input again.
Copies, block arguments, allocator spills, and opaque operations still
require a register copy when they read the result. Narrowing conversions
reload their binary32 or binary64 result with a matching scalar move.

Calls, inline assembly, opaque x87 operations, and expressions needing the
whole physical stack terminate residency. An edge leaving a region pops its
mirror. A shared pop goes before the terminator; a path-specific pop uses a
small emission trampoline. The trampoline preserves the source's unwind row
with paired CFI state directives. No new scratch access occurs outside an
existing frame-dependent pseudo, and epilogues need no private memory access.
The planner counts expanded instructions and memory accesses, including
retention duplicates, pops and edge jumps, weighted by block frequencies.
It admits only a cheaper plan. Post-layout cost reports use the selected
expansions and edge costs. `--no-fp80-stack-regions` in `cg_test.py` and `llpc`
selects the balanced expansion for comparisons. Stack scheduling for multiple
residents and edge reloads remain future work.

Before allocation, a scalar x87 return from an ordinary call can use its own
16-byte frame slot. The call drains ST0 there with `fstpt`, and x87 readers
load the ten significant bytes with `fldt` and depend on that call's state.
Separate homes let an earlier return survive a later call without either an
XMM carrier or a shared scratch lifetime. This requires every use to be a
supported x87 reader in the call's block. Edge uses, opaque bit readers, and
exceptional or multi-result calls keep the ordinary register representation.

An x87 reader or a scalar x87 return can load an extended literal directly.
Positive zero and one use `fldz` and `fld1`. Exact normal binary32 or binary64
encodings, including the narrower encoding of negative zero, use `flds` or
`fldl` from the constant pool. Other values use `fldt` with the original bits.
In particular, narrowing to a subnormal could introduce a denormal-operand
exception on a load of an originally normal value.

Explicit fp80 memory operations use balanced load/store pseudos. Their user
memory operand is exactly ten bytes (`fldt`/`fstpt`), even when unaligned or
volatile; sixteen-byte transfers access only private frame scratch. The
normal state chain orders the access and frame dependencies protect scratch.
Bare load/store sequences preserve the extended encoding, including NaN
payloads and signed zero. Atomic fp80 accesses are rejected.

`fabs.f80` and `copysign.f80` clear/copy bit 79 in the internal representation,
so they preserve the payload and do not use the x87 stack. `sqrt.f80` uses a
balanced `fsqrt` sequence and retains the extended exponent range. Constrained
intrinsics remain unsupported. External fp80 arguments occupy aligned ABI
stack blocks; selection loads their ten significant bytes into the internal
representation and stores outgoing values through the same memory pseudos.
`va_arg` reads only the overflow area, aligns its cursor and advances by the
ABI slot size; it consumes no GP or XMM save-area slot.

Extended return members use ST0/ST1. A stateful bridge populates those fixed
registers before the return epilogue. Every other returned value is a dependency
of that bridge, so its computation finishes before the native stack fills.
`x86/fp80_call.py` combines each native call and its ST0/ST1 drain into one
indivisible scheduling unit, producing ordinary XMM results. Its factory
registers the opcode object, so the cost model recognizes the call by identity.
The native-call parser table references the generated CALL/INVOKE opcodes;
result-layout names remain a MIR serialization format, not a classifier.
Opaque native x87 stack barriers come from the generated `X87_STACK_BARRIERS`
set rather than instruction-name prefixes. Independent
arithmetic and calls cannot execute while an undrained native result exists.
Third/fourth float or double aggregate members use the same bridges, with
rounding to their semantic type when consumed. Unused call results are still
drained. An invoke's drain executes immediately after the native call on its
normal path; an exception leaves from the call before any result access. Thus the internal representation crosses CFG edges normally,
and every actual call begins with an empty x87 stack. These boundary values
need no ordinary x87 spill allocator or allocator policy change. Tail-call
optimization is conservatively declined where a bridge or fp80 stack argument
is needed. Results too large for the register return ABI use the existing
hidden result pointer and exact-width member loads/stores.

The scalar libm intrinsic lowering also accepts f80, calling the `l` variants;
`frem` uses `fmodl` and `fma.f80` uses the single-rounding `fmal` helper.
Ordinary default FP environment semantics apply. The sweep input is
`test/x86/arith/fp80_sweep.ll`; mixed LLVM/llpc ABI runtime tests cover both
calling directions, precision, NaN/zero encodings and unwinding.

## Scalar floating-point selects

A scalar `fcmp` may feed multiple FP selects and other boolean users. Each
same-width select can still use an XMM compare mask or an exact min/max
pattern. Placement CSE shares identical compare masks among the selects;
boolean users retain their ordinary flags/SETcc lowering. This avoids
moving each selected arm through a GPR just because the condition is shared.

Before selection, `x86/isel/lower_selects.py` supplies the generic MIR select-diamond
policy described in `doc/isel.md`. It considers `float` and `double` results
with integer or boolean conditions, keeping FCmp conditions (including a
frozen FCmp) available for the XMM patterns below. A movable arm qualifies
when it contains an ordinary FP division, at least three FP arithmetic
instructions, or a loop-carried arithmetic update. For the latter, the other
arm must be a block argument in the same block, fed by the select on a backedge,
and read by an FP
arithmetic instruction in the movable slice. This lets the unchanged path
bypass both the arithmetic and the FP-to-GPR CMOV round trip. Selects of
every scalar type whose profile gives one side more than 99% become
branches as well (doc/isel.md, "Select diamonds"). Other `float` and
`double` selects on the same condition go along with such a branch as merge
arguments; integer ones stay conditional moves, which are cheap between
general registers.

A select that stays branchless and is not on an FCmp becomes an integer
CMOV of the arms' bits, each moved to a general register. An arm that is a
floating-point constant, or a load of the constant-pool entry scalar
legalization made of one, is the integer immediate of its bits instead
(`_float_in_gpr()`): no memory read and no XMM move, and allocation
rematerializes it rather than spilling a moved register. Selects of two
constants that only stores read are integer selects before that already
(`R_SELECT_FLOAT_CONSTANT_BITS`, isel/float_bits.py), and their stores
store the general register.

This is a static heuristic: a loop recurrence does not prove its condition
predictable, and mispredictions may outweigh the saved work. Cheap isolated
adds, sign changes, shared computations, `!unpredictable`, and size-optimized
functions stay branchless. `X86Policy.select_diamonds` defaults to true;
`optsize`/`minsize` disable it. `cg_test.py --no-select-diamonds` and
`CGContext(select_diamonds=False)` disable the preparation for comparisons.
No diamonds are inferred from scalar selects synthesized later by ISel.

For a single-use freeze of a comparison, branch selection uses the
comparison's flags directly. The machine flags provide one concrete choice
without materializing an integer boolean. A shared freeze is retained so all
of its uses observe the same chosen value (doc/arbitrary_and_undef.md);
other users of the comparison itself need not observe it, so they do not
stop the bypass.

`_isel_fp_select.py` matches `float` and `double` selects before the general
flags/CMOV lowering. The condition must be a single-use `fcmp` with the same
operand type as the selected values. Shared conditions, integer conditions,
and mixed comparison/result widths that remain after preparation keep the
existing fallback. This avoids
duplicating a comparison already needed as flags or as an integer boolean.
Constant `fcmp true`/`false` conditions forward the selected arm.

For the general match, `cmpss`/`cmpsd` produces all-one or all-zero bits in
the low scalar lane. SSE2 combines the arms as `(mask & true) | (~mask & false)`
with ANDPS, ANDNPS and ORPS. The unused high lanes do not affect the scalar
result. No GPR temporaries or EFLAGS dependencies are introduced. Ordinary
loads remain separate and retain their state edges and access widths.

SSE4.1 uses BLENDVPS/BLENDVPD with its fixed XMM0 mask operand. AVX uses the
three-source VBLENDVPS/VBLENDVPD forms, allowing any XMM mask register and an
independent destination. Feature decisions use the function's `X86Policy`;
`select_vex` also converts mask comparisons, logical operations and min/max
to their VEX forms. Selecting against positive zero needs just AND or ANDNOT
after the comparison, so it bypasses blends. Negative zero does not qualify.

SSE has direct predicates for twelve nonconstant LLVM relations, swapping
comparison operands where needed. Ordered-not-equal (`one`) and
unordered-equal (`ueq`) need AVX's extended predicate encodings; before AVX
they retain the flags/CMOV fallback. Masks preserve the selected operand's
bits, including NaN payloads and signed zero. As with the rest of ordinary
FP selection, this assumes LLVM's default floating-point environment, not
constrained exceptions or dynamic environment changes.

When the select arms are the comparison operands, four exact patterns also
work without fast-math permissions (write `min(a,b)` with `b` as the second
machine source):

| LLVM expression | Machine operation |
| --- | --- |
| `select (fcmp olt a,b), a,b` | `min(a,b)` |
| `select (fcmp ogt a,b), a,b` | `max(a,b)` |
| `select (fcmp ule a,b), a,b` | `min(b,a)` |
| `select (fcmp uge a,b), a,b` | `max(b,a)` |

Swapped arms are handled by swapping the comparison relation. MIN/MAX return
their second source for equal or unordered inputs, so operand order matters.
The `ole`, `oge`, `ult` and `ugt` forms choose different arms for those two
cases and do not fold: that would change signed zero or NaN propagation.

This follows the mask/blend choices in LLVM's
[`X86TargetLowering::LowerSELECT`](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Target/X86/X86ISelLowering.cpp).
The exact min/max matches use the second-source rules in Intel's
[instruction reference](https://cdrdv2-public.intel.com/774492/325383-sdm-vol-2abcd.pdf).
This scalar lowering does not add vector-select IR support or branch-based
selection. After selection, `doc/x86_cmov_conversion.md` turns CMOVs of
innermost loops into branches where the loop's critical path profits.

## Subtracting a quotient

Before lowering scalar constants, `_fold_subtracted_constant_divisions()`
rewrites `C - (x / K)` as `(x / -K) + C` for finite scalar constants and a
nonzero divisor, when the quotient has no other reader. Putting the constant
on the right of addition permits a pool memory operand; x86 subtraction
cannot read its left operand from memory.

In LLVM's [default floating-point environment](https://llvm.org/docs/LangRef.html#floating-point-environment),
round-to-nearest is symmetric under negation, including overflow and
underflow. Flipping the divisor's sign therefore negates the rounded
quotient exactly. Adding that quotient has the original subtraction's
signed-zero result. Neither operation is reassociated and the intermediate
rounding remains. NaN results retain LLVM's permitted sign and payload
choices. Shared quotients, variable divisors, vectors, non-finite constants
and zero divisors keep the original subtraction. Constrained operations do
not match this rewrite.

`constant_sub_div.mi` and its assembly and runtime companions cover both
precisions, SSE and AVX, exceptional inputs, signed-zero results and the
unmodified shared quotient.

## Half precision

x86 has no `half` or `bfloat` arithmetic before AVX512-FP16, so these
values live as their i16 bits, as with LLVM's SoftPromoteHalf type action.
`legalize_x86_vectors` first runs the rules of isel/half_promotion.py to
a fixed point: loads and stores move the bits, bitcasts to and from i16
and shuffles of `half` lanes move them unchanged, `fpext` converts to
`float` (then extends), `fptrunc` of a `float` converts back, and `fcmp`
compares the two values extended to `float`, which holds every `half`
exactly. `fadd`, `fsub`, `fmul` and `fdiv` compute in `float` and round
back after each operation, as llc: `float` has more than twice the
precision plus two bits, so the double rounding is exact. `fneg` flips the
sign bit, `fabs` and `copysign` mask it, and a `select` chooses between
bits. `frem`, `sqrt`, the roundings, minima, maxima and the other math
intrinsics of `_THROUGH_FLOAT` compute in `float` too; `fmuladd` is the
two operations, each rounded, and `fma` computes in `double`, whose one
rounding back is the right one. `fptosi`, `fptoui`, `sitofp` and `uitofp`
convert through `float`, as llc. `fptrunc` of a `double`
converts directly, since rounding twice through `float` can differ. An
`fpext` of a constant folds. `extractelement` and `insertelement` move
lanes of words. The vector checks that follow then never meet
a `half` lane. Arguments, returns and block arguments keep their type; a
block argument of `half` is an XMM register, as the argument of a function
is.

The SysV calling convention (x86/calling_convention.py) passes `half` and
`bfloat` as SSE scalars, their bits in the low 16 bits of an XMM register,
and vectors of them as the vectors of their width, `<8 x half>` in one XMM
register and `<16 x half>` in a YMM one, as llc. A bitcast between the i16
bits and the `half` argument or result is a `movd`, except where the bits
are lane 0 of an XMM vector or become that of an undefined one: the
register is forwarded (`low_word()` in x86/isel/_isel_vectors.py), so that
a `half` inserted, broadcast or extracted takes no general register.

The conversions are the target's choice (`HalfConversions`). Without F16C
they are compiler-rt's `__extendhfsf2` and `__truncsfhf2`, called with the
bits in XMM0, as llc; a vector converts lane by lane through them. `fptrunc`
from `double` always calls `__truncdfhf2` (`__truncdfbf2` for `bfloat`),
F16C having no such conversion. With F16C (x86/isel/half_conversions.py) a
scalar converts in lane 0 of an XMM register, `vmovd` and `vcvtph2ps` one
way, `vcvtps2ph $4` and `vmovd` the other, as llc; `<8 x half>` is one
`vcvtph2ps` to YMM that folds its load, `<4 x half>` the XMM form, and
`<16 x half>` one ZMM conversion with 512-bit vectors and two YMM ones
otherwise; narrowing is `vcvtps2ph` of the same widths, 16 lanes two YMM
conversions joined by `vinserti128`. These are the shapes in which Clang 23
emits `_cvtsh_ss()`, `_mm_cvtph_ps()`, `_mm256_cvtph_ps()` and
`_mm512_cvtph_ps()`, and the loop vectorizer `fpext` and `fptrunc` of
`<N x half>`. Other counts up to 16 convert at the next of these widths with
undefined lanes above, so that `<2 x half>`, such as a pair of scale and
bias, is `vmovss` and one `vcvtph2ps`; longer vectors convert lane by lane.
`bfloat` always takes the integer arithmetic of isel/half_bits.py, shared with the atomics
of `half`.

A `half` argument that is converted at once still goes from XMM0 to a
general register and back (`vmovd %xmm0, %eax; vmovd %eax, %xmm0`) before
`vcvtph2ps`, where llc converts XMM0 directly: the i16 bits are a general
register value between the two.

## Quadruple precision

x86 has no instruction for `fp128`; SysV passes one like a vector of 16
bytes. `lower_fp128()` (isel/quad.py), the first rewrite after the transfer,
therefore gives each value the type `<2 x i64>` and makes arithmetic,
comparisons and conversions calls of the runtime functions LLVM calls:
`__addtf3` and its kin of compiler-rt and libgcc, and for `frem` and the
math intrinsics glibc's `fmodf128`, `sqrtf128` and so on. Everything after it
sees ordinary vectors and calls: a bitcast to `i128` reads two lanes, and a
sign change is a logic operation. A comparison calls the function named for
it, whose result on a NaN makes the ordered comparison false; an unordered
one negates its opposite. `one` and `ueq` take two calls.

Only the function types of calls still say `fp128`, for the calling
convention (`_sse_vector()`).

## Floating-point environment

The rounding mode is kept twice, in the x87 control word (bits 10 and 11)
and in MXCSR (bits 13 and 14), and both are read and written only through
memory. `x86/isel/_isel_rounding.py` selects the two intrinsics that access
it as LLVM does (LowerGET_ROUNDING, LowerSET_ROUNDING):

- `llvm.get.rounding` stores the control word with `fnstcw` and maps its
  rounding control to FLT_ROUNDS with a shift of a constant table,
  `(0x2d >> ((cw >> 9) & 6)) & 3`.
- `llvm.set.rounding` computes the rounding control from FLT_ROUNDS,
  `(0xc9 << (2 * mode + 4)) & 0xc00`, folded for a constant mode, and puts
  it into the control word (`fnstcw`, `fldcw`) and, three bits further up,
  into MXCSR (`stmxcsr`, `ldmxcsr`), each through a stack slot.

The environment is not modeled as registers. The ordinary floating-point
instructions drop their MXCSR use (x86/llvmtables/make_instruction_defs.py)
and assume the default environment, as LLVM's do outside constrained
intrinsics. The four control instructions also drop their FPCW, FPSW and
MXCSR operands and order by state instead, each like a store, so that a
change of the environment stays where it is among the calls and the reads
of the environment.

What that does not order is ordinary arithmetic: MIR folds, moves and
shares it as if the environment never changed. A function that may change
it is `strictfp`, and LLVM requires such a function to use constrained
intrinsics for its floating-point operations. The policy accepts the
attribute, and `llvm2mir` refuses the operations that assume the default
environment in such a function (`_validate_strictfp()` in
`isel/llvm2mir.py`). The constrained intrinsics themselves are not
selected. Further support is excluded because rounding and exceptions
would have to follow every floating-point operation through MIR for a
rare use case. Functions without the attribute may be called with another
rounding mode and round by it at run time, but anything folded at compile
time assumes round to nearest, as in LLVM.

Scalar `lrint` and `llrint` of float or double use the rounded integer
conversion when the result is i32 or i64. The instruction takes state
because it reads MXCSR and can set exception flags. The long-double
forms and the ties-away `lround` and `llround` use libm as appropriate.
Half and bfloat sources are promoted exactly to float before lowering.

Scalar `fptosi.sat` and `fptoui.sat` through i64 use the ordinary
truncating conversion in range. Ordered comparisons select the integer
limits outside the interval and zero for NaN. The upper cutoff is an
exact power of two, so a rounded floating-point representation of the
integer maximum cannot move it.

## Comparisons

Integer comparisons support widths from `i1` through `i64`. Native 8/16-bit
comparisons ignore unspecified high bits. Other non-native widths extend both
operands to 32 or 64 bits according to the predicate's signedness before CMP.
This is shared by direct `icmp` instructions and expanded min/max intrinsics.

An `icmp` used by a `br` or `select` is selected where they need its flags
(`_isel_condition()`), and each use selects it anew, with CSE merging the
copies. A private `xor i1` with true on a comparison in the same block
negates its flag condition, including the parity test for floating-point
comparisons. A negation used as data still has a Boolean result.
Used as a value an `icmp` is `setcc` + `movzx`, 0 or 1 in the whole
register, so a `zext` of it is free. `_isel_icmp_flags()` picks the
instruction by the shape of the comparison, the first match winning:

1. `(a & b) ==/!= 0` with the `and` used nowhere else, where it isolates one
   bit — `x & (1 << n)`, `(x >> n) & 1`, or a 64-bit mask bit at 31 or above
   that `test`'s sign-extended immediate cannot hold: `bt`, which leaves the
   bit in CF (`jae` for equal to zero, `jb` otherwise). Always on a register:
   register-indexed memory `bt` addresses a bit string instead of wrapping
   its index within the word, so a load stays a load (`_match_bit_test()`).
2. `(a & b) <pred> 0` otherwise, the `and` used nowhere else: `test a, b`,
   a constant mask in a narrower `test` where that says the same (narrow
   tests, below).
3. `x <pred> 0` where the instruction computing `x` sets flags that say what a
   `test` of it would: reuse them (flag reuse, below).
4. `x <pred> 0`: `test x, x`, or `cmp $0, mem` for a folded load, since `test`
   cannot take memory twice.
5. A native word equal/not-equal to a private `(x >> n) & 1`: `bt` puts
   the bit in CF and `sbb $0, word` sets ZF for the equality. Either
   comparison operand order matches. Both the shift and mask must have one
   data use and remain unselected in the comparison's block; the condition's
   users must also be local. The count must be proven in range, including
   explicit masks. Full-width register BT permits bypassing a redundant
   count mask; an immediate index uses the immediate form. Shared shifts,
   wider masks and unbounded counts keep the ordinary comparison path.
   Narrow words retain their low-register comparisons, avoiding dependence
   on unspecified upper bits. Memory-backed inputs retain a word load:
   register-indexed memory BT treats memory as a bit string and cannot
   inherit the register form's modulo-count behavior. The subtraction's
   tied destination preserves a still-live comparison word with an ordinary
   copy. Only its equality flags are used here.
6. A local unsigned branch comparing a register with a large aligned
   threshold: shift the register and compare against the smaller
   immediate. For `x < C` and its complement, the low bits below
   the alignment of `C` cannot affect the result. Keep ordinary
   comparisons when the constant is shared or the input can fold
   from memory.
7. Anything else: `cmp`.

A condition that is no comparison but `trunc i1 (x >> n)`, n a constant
and x a 32- or 64-bit word, tests bit n of x itself
(`_private_shifted_bit()` in `_isel_condition()`), where otherwise the
shift is computed and `test $1` reads its low bit: with `test` and the
bit's mask where n is below 32, in the narrowest form that holds it
(`_isel_narrow_test()`) and fused with its branch, and with `bt` above,
as LLVM's `LowerAndToBT` chooses. Shift and truncation
must have no other reader; a freeze of the truncation that only the
condition reads is looked through, and the pair may stand in a block
before the branch, as the lane tests wide-integer lowering makes of a
packed mask do.

LLVM's `LowerAndToBT`, `getBT` and `combineAddOrSubToADCOrSBB` in
[`X86ISelLowering.cpp`](https://github.com/llvm/llvm-project/blob/f7e8e3d0bf7c9f5bfc8e7693ecad67cceda074ae/llvm/lib/Target/X86/X86ISelLowering.cpp)
provide the corresponding bit-to-carry lowering. This equality match does
not add memory BT or bit-modifying BTS/BTR/BTC selection, nor change the
existing boolean-extension and carry-arithmetic rules.
LLVM's [BT memory/register forms](https://github.com/llvm/llvm-project/blob/f7e8e3d0bf7c9f5bfc8e7693ecad67cceda074ae/llvm/lib/Target/X86/X86InstrMisc.td)
likewise have no selection pattern for register-indexed memory operands.
Its immediate memory forms have patterns; those safe folds remain outside
this register-only match.

`_match_flag_operands()` then picks the operand form, in order: an immediate
second operand, with the first from memory if it folds (`mi`) or a register
(`ri`); a folded load as the second operand (`rm`, or `mr` for the commutative
`test`); a folded load as the first (`mr`); two registers. Unlike arithmetic,
whose memory-destination forms write back, `cmp` only reads, so memory can be
on either side and go with an immediate. Tables map family, width and form to
the opcode (`_CMP_FORMS`, `_TEST_FORMS`).

Further rules:

- Selection folds a load into a comparison only if all its users are in
  its own block. The scheduler can repair local and cross-block conflicts by
  unfolding the comparison into one ordered load and register comparisons
  (`x86/flags.py`), integer ones as well as `ucomiss`/`ucomisd` and their
  VEX forms (`UNFOLD_COMPARISON`).
- A load read by comparisons in two blocks, such as `icmp eq` before a
  branch and `icmp ugt` on its exit, stays a load at selection. Placement's
  CSE merges the two comparisons into one, and `fold_compared_loads()` then
  folds a load whose only reader is an integer CMP or TEST of its block into
  it, the inverse of the unfolding above, as LLVM's peephole folds a load
  MachineCSE left a single reader. The comparison takes the load's place in
  the state chain: its state operand and result. It does so unless what it
  compares the load with depends on the load, as a second load ordered after
  it does. Only the register view the memory form reads is accepted, the low
  byte of a `movzbl` for `cmpb` for instance.
- LLVM puts constants on the right, so the forms above never need to swap
  operands; a non-canonical constant on the left swaps them and commutes the
  condition (`CCODE_INVERTED`, which maps a condition to its form for swapped
  operands — not to its negation).
- A 16-bit `cmp` with an immediate that is no signed byte compares both
  sides extended to 32 bits instead (`_isel_promoted_compare()`), as LLVM's
  `EmitCmp`: `cmpw $imm16` has a length-changing prefix, which stalls the
  legacy decoders of Intel cores. Signed conditions sign-extend, the others
  zero-extend, and equality sign-extends a register known to be so already;
  an extension known to be there costs nothing. A load the `cmp` would fold
  stays `cmpw` on memory, and so does everything under `minsize` and on
  CPUs with fast 16-bit immediates (`fast-imm16`, AMD's Zen among them;
  `promote_imm16_compares` of the policy).
- Against zero, `test` and `cmp` leave OF clear, so `< 0` and `>= 0` are the
  sign tests `js`/`jns`; `x > -1` is how LLVM writes `x >= 0`.
- A comparison next to a `sub` of the same operands shares the `sub`'s flags
  through CSE (`doc/x86_cse.md`); selection always emits the `cmp`.
- `fcmp` is `ucomis`, the operands swapped for `olt`, `ole`, `ugt` and `uge`
  so that one condition code decides each predicate but `oeq` and `une`. A
  branch, `select` or byte tests the flags with the floating-point condition
  codes of `doc/x86_flags.md`, which also says how the two tests of `oeq`
  and `une` are emitted.
  For `ord`/`uno` with a native floating constant known not to be NaN,
  selection compares the other input with itself. Only parity is observed,
  so the constant is unnecessary. This removes the zero materialization in
  scalar NaN tests. Constants already lowered to pool loads keep their
  ordinary selection; two variable inputs and NaN constants do too.
  The self-compare reads a register twice, never a register and another
  memory access. An ordered or volatile source load keeps its state chain.
  `nan_self_compare.mi` and its assembly/runtime companions cover both
  scalar widths and the unchanged predicates.

### Narrow tests

A `test` of a constant mask can read less than the whole value, since only
the mask's bits matter (`_isel_narrow_test()`), as LLVM's selection of
`X86ISD::CMP` and, for memory, `SimplifySetCC` narrow it:

- A mask within the low byte tests that byte: `testb $2, %dil` for `x & 2`,
  three bytes or four instead of six.
- On memory, a mask within any one byte tests that byte at its offset:
  `testb $8, 1(%rdi)` for a 16-bit `x & 0x800`. A register's second byte
  would be AH, which only four registers have; LLVM no longer tests it, and
  neither does this.
- A 16-bit register with a wider mask is tested in 32 bits, whose bits above
  16 the mask clears: `testw $imm16` has a length-changing prefix, which
  stalls the legacy decoders of Intel cores. A 16-bit `test` on memory stays,
  as loading the value first costs an instruction.
- A 64-bit value with a mask of 32 bits is tested in 32, without REX.W.
- A zero extension's source of at least the mask's width is tested itself,
  so that a load the extension would have read folds into the `test`: scalar
  legalization narrows `load i32` read through a byte mask to a byte load and
  its `zext`. Only an extension in the block of the `and` qualifies: its
  load folds where the extension is, and a `test` in another block would
  read it there.

ZF is the same for every narrow test, CF and OF are clear in all, and PF,
which only floating-point conditions read, need not be kept. SF is the top
bit of the narrow test; a condition that reads it allows narrowing only
where that bit is the top bit of the value too, as for the top byte in
memory, or where the mask has neither bit, which leaves SF clear in both
tests.

### Storing conditions

`_setcc()` materializes a condition as `SETCCr` followed by `MOVZX32rr8`,
so register arithmetic can read a full 32-bit boolean. After selection,
`x86.combine._combine_mask()` turns a 32- or 64-bit register AND with 255 or
65535 into an untied `MOVZX32rr8` or `MOVZX32rr16` when its EFLAGS result is
unused. The mask may be an immediate or a register constant on either side.
Reading only the low byte or word avoids a copy when another use retains the
source; the 32-bit destination also clears bits 32 through 63. Other masks and
ANDs with live flags stay unchanged, and an already extended source is handled
first by redundant-extension removal.

The ordinary MOVZX operand constraints select `gr64<sub_8bit>` or
`gr64<sub_16bit>`. Low-byte access includes SIL/DIL and R8B through R15B with
REX; it never selects AH/BH/CH/DH or the NOREX opcode. This follows LLVM's
preference for MOVZX on `zext_inreg` masks in
[X86ISelDAGToDAG.cpp](https://www.llvm.org/doxygen/X86ISelDAGToDAG_8cpp_source.html).
`test/x86/arith/combine_masks.mi` covers the rewrite and its exclusions;
`mask_zero_extend_asm.mi` checks assembly for a masked shift and a retained source.

`x86.combine._combine_byte_store()` bypasses register extensions for a
byte store: the low byte is unchanged, and upper bits are discarded. An
extension stays available to any other user that needs its wider value.
This also removes extensions when a byte is stored more than once.

When the byte store is the only remaining user of a `SETCCr` in the same
block, combine replaces the pair with `SETCCm`. It retains the store's
input/output state and complete address, writing one byte at the original
store position. Wider stores, sign-extended booleans (0/-1), shared
conditions and compound floating-point predicates retain their register
computations. Flag scheduling handles intervening clobbers; unfolding a
memory comparison retains the original read before a call or aliasing
store rather than repeating that read at the new flags consumer.

### Flag reuse

After `add`, `sub`, `and`, `or` or `xor` the flags already describe the
result, so comparing that result against zero needs no `test`
(`_reuse_flags()`):

- After `and`, `or` and `xor` the flags are exactly those of `test`, OF and CF
  cleared, so any condition works. After the arithmetic ones only ZF and SF
  agree, so only `==`, `!=`, `< 0` and `>= 0` qualify (`ZERO_SIGN_CONDITIONS`);
  greater than zero keeps its `test` unless `nsw` were taken into account.
- Immediate `shl`, `lshr` and `ashr` results at their full 32- or 64-bit
  register width can also reuse ZF/SF. The hardware-masked count must be
  nonzero: a zero count leaves the previous flags unchanged. Variable counts,
  BMI2 shifts (which preserve flags), rotates, and promoted narrow results
  do not establish this contract. CF and OF do not describe comparison with
  zero, so unsigned ordering and signed greater/less-or-equal retain TEST.
  This follows the SAL/SAR/SHL/SHR flags contract in the
  [Intel instruction reference](https://www.intel.com/content/dam/www/public/us/en/documents/manuals/64-ia-32-architectures-software-developer-vol-2b-manual.pdf).
  `flag_producer_kind()` shares the immediate-count check between selection
  and scheduler reconstruction; the latter restores TEST of the shift result
  across clobbers rather than repeating a tied shift. Regression coverage is
  `test/x86/conditions/shift_flags_asm.mi`, its LLVM runtime checker, and
  `test/x86/schedule/shift_flags.mi`.
- An `add`/`sub` not selected yet is selected in its flag-setting form rather
  than as a LEA; one already selected as a LEA of two registers or a register
  and a displacement becomes the `add` it stands for.
- The tie of the flag-setting form may cost a copy where a LEA would not have
  needed one. Whether saving the `test` compensates for that copy depends on
  the generated code and CPU; fusion and move elimination should not be
  assumed to make the tradeoff free. Measure with and without flag reuse
  (TODO.md).
- `REUSE_FLAGS` switches it off; `cg_test.py --no-flag-reuse` does that.
- Across blocks or intervening clobbers, the scheduler can restore flags
  using `x86.flags.recompute_flags()`: CMP of SUB's operands, TEST of an
  arithmetic result when every consumer permits it, or CMP of the expected
  and old values for a compare-exchange. Memory comparisons use
  a separate unfolding hook; see `doc/x86_cse.md`.

The design went through two other versions: comparisons used to start as
`sub` so that the old block-local CSE could merge them with real
subtractions, and flag reuse was first planned as a post-allocation peephole
like libfirm's `peephole_ia32_Test`. Selecting the final instruction directly
works because neither decision depends on register allocation, while the
choice between LEA and `add` for other uses does.

### Booleans read as bytes

Used as a value, a comparison is `setcc` and `movzx`: 0 or 1 in the whole
register. Where every reader looks at the low byte alone, the `movzx` is
for nothing (`_byte_boolean()`): branches and selects on the boolean, which
test that byte, and `and`, `or` and `xor` of booleans read that way, which
are then done on bytes themselves (`_isel_byte_logic()`, `andb` and the
like, and `xorb $1` for a negation), as are their logical forms `select a,
b, false` and `select a, true, b`, which C's `&&` and `||` become. A
branch or select on such a byte operation reuses its flags, which are
those a `test` would set, unless it is in a loop the operation is computed
in front of (`_flags_pin_into_loop()`): reading the flags pins the
operation to the branch (doc/placement.md), and a loop-invariant `&&` would
be repeated in every iteration, with a copy for its tied destination. That
branch gets a `test` of the byte, as in LLVM, which selects block by
block. A branch in another block outside such a loop still reads the
flags: those of an or of ands, split into one branch per and
(`split_x86_conditions`), each sit in the block before.
PathFinder's `findNextLabel` returns early unless four pointers are set:
four `test`/`setne` and three `andb`, the last of which the branch reads,
where it extended each byte and tested the 32-bit `and`. A logical and/or
whose own value is read in full is 32-bit arithmetic, and its operands are
extended.

Testing the whole byte relies on it holding 0 or 1, as a compare's boolean
does, and a constant's, a load's and logic or a select of such booleans
(`_zero_or_one()`). A `trunc` to i1 needs no instruction and leaves the bits
above bit 0 as they were, so a branch or select on any other boolean tests
bit 0 alone (`testb $1`), where LLVM zero-extends its promoted boolean
in-register; the extensions that scalar legalization inserts for other
readers mask with `and $1` the same way. A `trunc` of a source known to be
0 or 1 tests the byte as LLVM does: `trunc nuw`, a byte loaded with range
metadata within [0,2) (a C++ `bool`), a zero-extended boolean, or a value
whose bounds say so. The source must be a byte or wider: the carrier of a
narrower one may hold other bits in its low byte. On Zen 4, folly's
`Try<void>` move loop was much slower with `testb $1` on its loaded `bool`
than with `testb %al, %al`, the only difference in the loop.

For a logical select lowered to AND/OR, that proof must inspect both logical
operands, including the select condition. Canonical select arms alone do not
prove a canonical machine result: `select (trunc byte to i1), true, other`
becomes an OR whose upper byte bits can come from `byte`. Its branch must
test bit 0 rather than reuse the OR's zero flag. Ordinary conditional moves
still inherit canonicality from their selected arms.

### Carry arithmetic

Adding the outcome of an unsigned comparison to a value, or taking it away,
needs no boolean: after `cmp a, b` the carry flag is `a <u b`, and `adc`/`sbb`
add or subtract it (`_isel_carry_arithmetic()`), as LLVM's combines do.
huffbench's decoder advances its input pointer by `zext(bit < 2)` this way,
one `adc $0` in place of `setb`, `movzx` and `add`.

- The pattern is an `add`, `sub` or `ptradd` of a `zext` or `sext` of an
  `icmp` that nothing else reads. A `sext` takes the condition away where a
  `zext` adds it. The other operand may be a constant, which goes into the
  register first: the generic rewrite turns `c ? 43 : 42` into
  `42 + zext(c)`, and for `x == 0` that is `cmpl $1; movl $42; adcl $0`.
- `_carry_flags()` puts the outcome in the carry: `<u` and `>=u` as they
  are, with the same `cmp` a branch or `cmov` on the comparison selects, so
  CSE shares it; `>u` and `<=u` with the operands swapped, or against a
  constant with the next one (`a >u c` is `a >=u c + 1`). For a private
  comparison the new bound can also be materialized in a register when it
  does not fit the sign-extended immediate, as in a counted divisibility
  test. The transformation requires a successor in the unsigned domain.
  `== 0` and `!= 0` use `cmp $1`. Signed comparisons and other equalities
  keep `setcc`. A comparison of floats or doubles
  qualifies where the carry of `ucomis` alone says its outcome
  (`_fcmp_carry_flags()`): it sets CF for less and for unordered, so `oge`,
  and `ole` with swapped operands, hold exactly when CF is clear, NaN
  included, and `ult`, and `ugt` swapped, exactly when it is set. The other
  predicates read ZF or PF too. Misc/pi counts `x <= 1.0` this way.
- With the carry set when the condition holds, adding is `adc $0` and taking
  away `sbb $0`. With it set when the condition fails, `sbb $-1` adds one
  less the carry and `adc $-1` takes one away and gives the carry back.
- Sums narrower than 32 bits use the 32-bit forms, whose low bits are right.
- The other operand, a sum `x + y` (a difference `x - y`) that nothing else
  reads, goes into the `adc` (`sbb`): `adc y, x` adds the carry to it,
  as LLVM folds an addition into the ADDCARRY of a carry. Not where `x` or
  `y` is a carry term itself, which `adc $0` folds better
  (`_fused_carry_operands()`).
- The carry out of an addition as C writes it, comparing the sum with an
  operand, `a + b <u a` (or `<u b`), `a >u a + b` and the negations, is the
  carry flag of the `add` that computes the sum, not a `cmp`
  (`_add_carry_flags()`), as LLVM's DAG combiner makes such a comparison
  the overflow of an UADDO. Such a sum is selected as an `add`, not a LEA
  (`_carry_compared()`). OpenSSL's portable bignum loops,
  `bn_mul_add_words` among them, compute every carry so.
- Where another instruction's flags come in between, the scheduler computes
  such a carry again as `cmp` of the sum with the first operand
  (doc/x86_cse.md), one instruction more. An `adc` therefore reads them
  only where the other operand is not computed from that sum
  (`_schedulable_carry_term()`), else the operand's own flags would come
  in between. `bn_add_words` sums two carries per limb,
  `zext(s + b <u s) + zext(s <u c)`: the `adc` takes the later carry, of
  `s + b`, and adds the earlier one, which `setb` saved, as llc does. The
  walk back from the operand gives up on huge blocks and keeps `setcc`.
- The `adc`/`sbb` reads EFLAGS, so placement leaves it where the comparison
  is; the scheduler orders it after the other readers of those flags.

`x & 0xffffffff` of 64 bits is `movl` of the low half, which clears the
rest, as LLVM selects that zero extension.

`0 - x` is `neg` (`_isel_negation()`), as the generic rewrite makes
`c ? -1 : 0` of a condition that is no comparison. `x ^ -1` is `not`, as is
`-1 - x`, which the generic rewrite makes `x ^ -1`, and with BMI
`x & ~y` is `andn` (`_isel_and_not()`), untied and with no `not` of its
own: `smax(x, 0)` is `sar $31` and `andn`. Only `x` has a memory form, so
a load of `x` of the operation's width folds into it, as into SHLX's
source; `~y` stays in a register.

With BMI, x86 opts into `R_XOR_PARALLEL_BIT_CHOICE` through
`rewrites_of()` in `x86_rewrites()`. This implements combinespec's
`combine.xor.parallel-bit-choice`: `((a ^ b) & mask) ^ b` becomes
`(a & mask) | (b & ~mask)` for dwords and qwords. AND and ANDN can execute
independently before OR, shortening the dependent XOR/AND/XOR chain without
adding instructions. Both interior values must have only one reader.
Constant operands retain their immediate-folding choices, and targets
without BMI retain the XOR form. Direct undef/poison and uncommitted
ARBITRARY operands, and one-reader local freezes of them, stay on the
immediate-selection path.

The representation uses ordinary generic AND/XOR/OR operations, with XOR
of all ones for complement: no generic ANDN opcode is needed. The rewrite
freezes a potentially undefined mask once and shares that observation
between both arms; an existing freeze stays at its definition. It preserves
unrelated readers and adds no poison promises. This happens before selection
splits undefined reads, so both arms cannot choose independent mask bits.

`_isel_parallel_and_or()` selects this canonical group as ANDN, AND and OR,
in that order, keeping the untied ANDN ahead of the tied operations and
preserving their register choices. It does not recognize the source XOR
tree or decide whether to normalize it. ANDN complements its first MIR
source, the mask; AT&T assembly prints that source after the other input.
Both mask reads select through one value-map entry; a shared freeze that
forwards to ARBITRARY becomes one committed instance.

GEP scaling can expose `lshr x,k` multiplied by `2**k`, including a zero
extension between them. `R_SHIFT_SCALED_FIELD_MASK` recognizes this equal
opposite-shift case without requiring an explicit intermediate AND
(combinespec's `combine.shift.opposite-constant`). A single high-bit mask
replaces both shifts; known-zero source bits trim that mask. Shared shift
results and unequal counts do not use this extension. Fresh operations
drop the old promises: in particular, restoring the sign bit can invalidate
`nneg` on an intervening zero extension.

### Branches on an and/or

x86 keeps the parts of an and/or together (`x86/isel/branch_conditions.py`)
with LLVM's `x86-br-merging-*` defaults without CCMP: a budget of 2 latency
units for what only the right-hand part needs, 3 for an `and` of two
equality tests, never for an `or` of two equality tests, and a split
wherever the branch probably needs only the first part. `latency()`
approximates LLVM's TCK_Latency costs: 4 for a load and a floating-point
comparison, 3 for floating-point arithmetic and selects and integer
multiplication, 0 for casts that need no instruction and for address
arithmetic, 1 otherwise. See `doc/isel.md`. A floating-point comparison
on the right is thus never worth computing along: folly's
`tryTo<float>(double)` tests `!isinf(x) && fabs(x) > FLT_MAX`, which
became `setne`, `setp`, `or`, `seta`, `and` and one branch, a longer chain
than LLVM's two branches, the first on an integer test of the bits
(`expand_infinity_compare()`, doc/intrinsic_lowering.md).

SQLite's `patternCompare` illustrates why cross-block comparison leaves
matter. Its branch on `(%escaped != 0) | (%escape != %character)` reuses
`%escaped != 0` from an earlier block. LLVM clones that comparison in
CodeGenPrepare; the generic MIR splitter instead accepts the dominating
comparison directly. Its bounded RHS dependency walk through the character
phi already requests splitting, regardless of branch probabilities. This
avoids carrying a `setne` boolean and combining it with another `setne`.
The integer OR and logical-select forms follow the same decision; shared
logical subtrees stay materialized rather than being duplicated.

Spill folding of an integer register-register CMP can swap its operands to
read a spilled left operand from memory. The existing comparison commutation
hook first checks every flags user, then changes all its branch, CMOV and
SETcc conditions to match the swapped comparison. Equality keeps its
condition; signed and unsigned orderings use their corresponding reverse.
Conditions such as SF alone have no reverse and keep the separate reload.
Branch edges and probability slots stay in their original order. If the
memory fold fails, the operand swap and condition changes are undone.

Spill folding also recognizes `TEST x,x` at 8, 16, 32, or 64 bits when `x`
is only in a private spill slot and dies at that instruction. It becomes
a same-width memory `CMP` against zero, consuming both register inputs and
preserving the modeled flags. The value-flow checker maps both old inputs
to the slot. Ordinary folds still reject repeated inputs if another copy of
the input would need a reload. This only handles a reload at its use: a value
already reloaded at a block boundary and held in a register is not folded by
this hook.

## Calls

- **SysV** (`decide_calling_conv()`): integer and pointer arguments in `rdi`,
  `rsi`, `rdx`, `rcx`, `r8`, `r9`, floating-point ones in `xmm0`–`xmm7`, the rest
  on the stack; results in `rax` or `xmm0`. A struct or array of scalars,
  such as C's `_Complex double` or a C++ `std::pair` of pointers, returns
  member by member as in LLVM's `RetCC_X86_64_C`: integers and pointers in
  `rax`, `rdx` and `rcx`, `float` and `double` in `xmm0` and `xmm1`; each
  member is its own value (`aggregate_parts`), through calls, tail calls,
  invokes and `ret`. As an argument it passes as its members, each assigned
  as if it were an argument of its own (`aggregate_members()`), as LLVM
  splits first-class aggregates: in the next register of its class, or the
  next stack slot once those are taken; such a call is never a tail call.
  A result with more integer members than `rax`, `rdx` and `rcx` hold, or
  more than four floating-point ones, goes to memory, as LLVM demotes it to
  a hidden `sret` argument (`CallingConvention.return_pointer`): the caller
  passes a frame slot in `rdi`, in front of the arguments, and loads the
  members back after the call, or at the start of an invoke's normal
  destination; the callee stores them, poison ones left out, and returns the
  pointer in `rax`. Calls returning in memory are not made tail calls. Third
  and fourth float or double members, and extended members, use x87's `st0`
  and `st1`, with explicit bridges to the internal representation.
- **Vectors at a boundary** are SysV's SSE class: one of 16 bytes of floats,
  doubles, pointers or whole-byte integers takes the next XMM register as
  argument and as result, and past `xmm7` a 16-byte stack slot of that
  alignment; one of 32 bytes a YMM register with AVX, one of 64 bytes a ZMM
  register where LLVM makes 512-bit vectors legal (`zmm_registers()`). Every
  other one crosses in another form, alone or as the member of a struct, as
  llc takes it apart (`vector_members()`): `<2 x i8>` and `<3 x float>` as
  the low lanes of a whole register, a mask `<N x i1>` as the vector of lanes
  that fill one, bytes at least, of which only the lowest bit counts
  (`promoted_mask()`), one wider than the registers as its halves or
  quarters, and each lane as a scalar where there is a single one or no
  register holds the next power of two, as of `<3 x i8>`, `<1 x i64>` or,
  without AVX, `<3 x i64>`. As in LLVM the function's own features decide,
  whatever the other side's are: a caller without AVX passes 32 bytes in XMM
  halves, and an AVX callee expects them in a YMM register, which llc does
  not reconcile either.
  `legalize_boundary_values()` (x86/isel/boundary_values.py) gives the values
  these types before `split_aggregates()`: what a function returns on the
  edges into its exit block, the result of an invoke past its normal edge. A
  result that goes straight from a call to the return keeps its form, so that
  the call can be a tail call. Refused are a vector of 32 bytes or more on
  the stack, which needs an area aligned to its size, and as an argument of a
  variadic function, where LLVM puts it there too; lanes of odd widths; and
  `<64 x i1>` with 512-bit vectors but without AVX-512BW.
- **Results in memory** have the bytes a store of each member writes, no
  more (`memory_pieces()`): a member may be the last thing in the caller's
  memory. `i1` and `i24` are zero-extended to whole bytes, the latter stored
  as two bytes and one, `half` is an i16, and a vector goes 16 bytes at a
  time with the rest as `double`, `float` and integers. Where such a type is
  aligned to more than 16 bytes, the slot has room to align the pointer
  (`_allocate_result()`): llc's callees store with aligned moves.
- **Clobbers**: a call clobbers caller-saved
  general-purpose registers, EFLAGS and all XMM registers; callee-saved
  registers are preserved.
- **Calling conventions** (`convention_rules()` in
  x86/calling_convention.py): C, `fastcc` (which changes the ABI only under
  `-tailcallopt`) and `x86_64_sysvcc` take the rules above. `coldcc`,
  `preserve_mostcc` and `preserve_allcc` assign as C, but their callees
  save more registers: calls of them are treated as C calls, which keeps
  less in registers across them than it could, and a definition, whose
  callers would rely on registers it changes, is refused. So is any other
  convention (`ghccc`, `tailcc` with its callee-popped arguments, ...); a
  convention is never silently taken for C.
- **preserve_none** (`preserve_nonecc`, LLVM's `CC_X86_64_Preserve_None`),
  which clang emits for tail-call interpreters: i32, i64 and pointer
  arguments take `r12`, `r13`, `r14`, `r15`, `rdi`, `rsi`, `rdx`, `rcx`,
  `r8`, `r9`, `r11` and `rax`, in that order: the registers C's callees
  save come first, so a handler can call C functions without saving its
  own arguments. Everything else falls through to C's rules, sharing the
  registers taken: an `i8` or `i16` (and `i1`) promotes to i32 there and
  takes the first of `rdi` ... `r9` still free, so that `(i8, i64)` passes
  in `edi` and `r12`. An i128's words take a register each, or both a
  16-byte stack block; one split between `rax` and the stack crashes llc
  23 and is refused. Floating-point and vector arguments, byval memory
  (on the stack, ahead of the register rules, as LLVM 23 has it; LLVM 21
  still passed the pointer in a register), results and the hidden result
  pointer (the first free integer register, `r12`) are as in C, as is the
  `rax` of an `sret` function. The callee saves `rbp` alone
  (`CSR_64_NoneRegs`): a definition's only callee-save values are RSP and
  RBP, and a call clobbers RBX and R12 to R15 too
  (`PRESERVE_NONE_CALL_CLOBBERS`), so a C function calling one saves them
  in its prologue and spills what lives across the call, as llc does.
  The registers a function saves for its caller are derived from its exit
  block's arguments (`saved_registers()` in regalloc/callee_saves.py): push and
  pop slots, unwind rows and `UNREACHABLE_KEEP` (whose other operands read an
  uncommitted ARBITRARY) follow them, and the R12 to R15 a preserve_none
  function receives arguments in are no caller's values. Variadic
  preserve_none functions are refused.
- **Narrow integers**: a `signext` or `zeroext` argument of fewer than 32
  bits arrives extended to 32, in a register or a stack slot, and so does an
  `i1` result to 8 (`_return_extension()`). The side that sends a value
  extends it, because LLVM compiles the other one to rely on it.
  `materialize_x86_abi()` does this for every call, invoke and return before
  it looks at locations, so it does not matter how a call is lowered:
  variadic, `musttail`, with stack or memory arguments. The result of a call
  declares the extension it arrives with, and the argument of an exit block
  that takes an extended value is constrained to RAX, where every narrow
  integer returns: the register marks the boundary. Our callees do not rely on an
  argument's extension unless the whole signature is planned in registers,
  so a missing one shows in programs that mix our code with LLVM's;
  test/x86/calls/cg.narrow_extensions.t links the two.
- **preserve_none between versions of LLVM**: we follow 23.1. LLVM 21
  passes the pointer of a `byval` argument in a register, where 23 copies
  the memory to the stack, and the development version of 24 passes
  integers of up to 16 bits in R12 and the registers after it, where 21 and
  23 take C's. Otherwise the convention is the same in 21 and 23.
- **Call instructions**: `call sym` (through the PLT unless `dso_local`),
  `call *mem` for a folded load or a GOT call under `-fno-plt`, `call *reg`
  otherwise. Stack arguments are stored into the outgoing area before the
  call, on the state chain. Calls using the fixed outgoing area in one
  block are ordered by their data and state dependencies. Selection
  connects each call's result state to the next setup where their existing
  states are independent, so a pure or read-only call's arguments stay in
  place until the call consumes them. Folding
  the callee load contracts its state dependencies: sibling loads precede both
  those stores and the call, and the consumed load output is excluded from the
  incoming join. See [state DAG integration](x86_state_dag.md). A variadic call sets `al` to the number of vector registers used by all
  arguments.
- **Memory arguments** (`byval`, `sret`): a `byval` pointer takes no
  register. The memory it points to is the argument, passed on the stack as
  LLVM's `CCPassByVal<8, 8>` places it: its allocation size at the next
  offset aligned to at least 8 bytes, or more as its `align` attribute (else
  its type's ABI alignment) asks, with the following 8-byte slots after it
  (a `StackBlock` location, `memory_arguments()` in
  x86/calling_convention.py). The caller copies it into its outgoing block
  in the call's state chain (`_copy_byval()`), as LLVM's
  `CreateCopyOfByValArgument`. It uses the same feature/tuning, alignment,
  chunk and store-budget policy as small memcpy expansion. The source's
  explicit alignment, or its byval type's ABI alignment, is retained
  separately from the destination's ABI alignment: raising the latter to
  eight does not strengthen a four-byte source promise. YMM bit transfers
  need AVX alone, XMM transfers need SSE2, and scalar moves cover the tail
  or targets without those features. The selected loads/stores stay in the
  call's state chain. Copies beyond the plan's budget use `rep movsq` and
  a bounded tail (`_repeat_move_quadwords()`), since a byval copy must be
  inline. Tail chunks may overlap within the private copy's byte range;
  different byval inputs may overlap each other. This does not permit
  aliasing an outgoing argument block with its source; a `musttail` call,
  which stores its byval blocks over the incoming ones, copies through
  temporaries where a source may be one of them (below).
  If any outgoing argument requires more than sixteen-byte alignment, the
  function uses dynamic call areas. For an over-aligned call it saves RSP,
  rounds the bottom of the outgoing area down and restores the saved RSP
  after the call. The frame pointer anchors the locals and unwind rows.
  An invoke saves and restores RSP on its regular and exceptional paths.
  A musttail call can reuse incoming memory only if it also meets the
  callee's alignment requirement. The callee's pointer is
  the address of its incoming block, which it may write. An `sret` pointer
  is an ordinary first argument, but a function defined with one returns it
  in `rax`, as SysV requires and C callers may rely on (`sret_argument`);
  a call ignores that result, but for a tail call that passes the
  function's own `sret` pointer on as the callee's: as in llc, it jumps, and
  the callee's RAX is the function's result. Other calls from functions
  with `sret` arguments, and calls passing `byval` memory, are not tail
  calls, unless `musttail`; llc also jumps where an incoming `byval` block
  goes on unchanged to the same stack position.
- **Tail calls** (`_match_tail_call()`, `_tail_call_obstacle()`): a `ret`
  of a call's result whose arguments are all in registers (none in
  several parts), with no allocas in the function unless the call is
  marked `tail` (see below), no byval-like
  attributes and a non-variadic caller becomes `jmp sym`, or a memory jump
  through the GOT under `-fno-plt`. The callee has to keep every register
  the caller saves for its own caller: a preserve_none function may jump
  to a C one, not the other way round. An indirect call with the caller's
  calling convention becomes `jmp *reg` or `jmp *mem`. A void wrapper may
  also jump to a call whose integer or pointer result in a general-purpose
  register it discards. This lets a terminal memory intrinsic use its C
  library routine as a tail call. The LLVM `tail` marker is not needed:
  without allocas the callee cannot reach the frame it replaces. With
  allocas the marker is LangRef's promise that the callee accesses none
  of them, and llc trusts it without looking further: a marked call
  jumps, also from a dynamic or realigned frame, whose epilogue restores
  RSP from RBP first; a plain one stays a call. Only a marked call one of
  whose arguments visibly comes from an alloca (through address
  arithmetic, casts, selects and block arguments) stays a call, which llc
  breaks, because a wrong marker that works today should keep working.
  A `notail`
  call stays a call, and in a function with `"disable-tail-calls"="true"`
  every call but a `musttail` one does, as in llc's `LowerCall()`
  (`tail_calls` in the policy). The checks every target shares are in
  isel/tail_calls.py (`tail_call_obstacle()`), those of x86 in
  `_tail_call_obstacle()`. The stack protector's slot, which only the
  protector reads, is no alloca in this sense: a protected function checks
  its guard and jumps, as llc's does. A `zeroext` or `signext` result the caller
  promises must be the callee's promise too only for an i1, whose whole
  byte callers may trust; an i8 or i16 one jumps whatever its callee
  promises, where llc calls, because x86 callers, ours, llc's and GCC's,
  extend such a result again after the call, and GCC jumps as well.
  A lifetime end between the call and the return is passed over, as in
  llc: it stays where it is, emits nothing and ends a frame the jump ends
  anyway; a call that may reach its alloca stays a call by the rule above.
  The call has to be in the returning block;
  `duplicate_returns_for_tail_calls()` (isel/tail_returns.py), CodeGenPrepare's
  `dupRetToEnableTailCallOpts`, copies a block that only returns its
  arguments into the predecessors that end in a `tail` call passing it the
  call's state and result (only a `musttail` one under
  `"disable-tail-calls"`; also in a function compiled for size, which
  copies no other returns, since a call that jumps often needs no frame
  at all), so that `return c ? f(x) : g(x)` and the cold `sqrtf` call
  of `rewrite_sqrt_libcall()` jump to their callee. The way there may pass
  joins that only pass values on, the returning block may end lifetimes,
  which the copy repeats behind the call, and a function that returns
  nothing takes a call whose result nobody reads, all as in llc. The shared
  reasons of `tail_call_obstacle()` are asked first: where the call would
  stay a call, no return is copied; x86's own reasons need selection's
  context and are not asked. A join left with one predecessor then returns
  that edge's values directly, so that their computation sinks below the
  branch.
  Only ordinary calls take the aligned-body frame-readiness operand. Tail
  jumps use the restored incoming stack; their argument stores and stack
  targets retain their own frame dependencies. This lets frame shrink wrapping
  keep a fast tail path outside a frame needed by a slower ordinary call.

  Indirect dispatch uses LLVM's `GR64_TC` class for the target and every
  folded address register. Its allocatable members are caller-saved, so
  restoring RBX, RBP or the other callee-saved registers cannot overwrite
  the jump's target or base/index. Explicit copies into that class also
  handle values fixed to a callee-saved register by inline assembly. The
  copies can coalesce when their source already occupies a suitable register.
  A volatile target load, a shared load or an intervening memory barrier
  stays a separate load. Variadic targets are materialized in a register:
  AL holds their vector-argument count, leaving too few free target registers
  for some base-plus-index addresses after the integer arguments are placed.
  Private spill reloads have no tail-jump memory fold; the target is read
  before the epilogue deallocates its slot.

  The exit edge carries the same callee-save restoration operands as a
  direct tail jump. Frame lowering inserts its ADD/POP sequence before
  either form, and unwind emission describes the restored CFA and registers
  at the jump. A callee that throws unwinds to the original caller through
  that caller's return address. An `invoke` retains its exceptional edge
  and cannot become a sibling jump. The generic call-rewrite phases and
  their boundary around return duplication are unchanged.

  LLVM's `isEligibleForSiblingCallOpt` additionally handles incoming stack
  arguments already at matching offsets and some forwarded byval cases.
  Calls other than `musttail` ones keep to the register-only subset: an
  outgoing stack area cannot survive our epilogue, and only a `musttail`
  call's prototype guarantees that its stack arguments fit the incoming
  area. Byval, inalloca, preallocated and frame-local arguments stay
  ordinary calls; sret forwarding must pass the function's own sret
  pointer.
- **`musttail`**: the call must jump, `"disable-tail-calls"` or not, and
  what `_tail_call_obstacle()` finds in its way is an error naming it
  (`Unsupported musttail call: ...`), as is a `musttail` call selection
  meets anywhere but before its return; it never stays a call. The LLVM
  verifier makes its prototype, convention and ABI attributes the
  caller's, and the marker promises that the callee touches none of the
  caller's allocas, so these lift the restrictions above:
  - Stack arguments take the places of the incoming ones, as in llc's
    LowerCall: the jump's stores write the caller's incoming slots, the
    same `StackObject`s the entry loads read (`_incoming_slot()`), so the
    loads stay in front of them on the state chain; a function with a
    `musttail` call never uses `stack_argument_homes`, whose reloads could
    follow the stores. An argument passed on in its own incoming slot, a
    scalar or a byval block, is not stored again (`_passed_in_place()`).
    The loads happen at the entry: a value lives in a register or the
    frame from there, which can keep a fast path in the frame (see
    TODO.md).
  - byval memory is copied into the incoming block before the epilogue,
    directly from an alloca or a global, otherwise through a temporary in
    the frame, copied first (`_tail_byval_sources()`), since the source
    may be an incoming block itself, as when a call swaps two.
  - Allocas do not keep the call from jumping; a byval copy of one is
    made before the epilogue frees it.
  - A variadic caller forwarding its variadic arguments (`...` in the
    call) hands on what it received: entry arguments for the integer and
    vector argument registers the named arguments leave and for RAX (AL
    counts the vector registers), operands of the jump in those
    registers; stack ones stay where they are. Thunks get
    `addq $8, %rdi; jmp target`, as from llc.

  Refused: a result in memory or on the x87 stack, an sret pointer other
  than the caller's, and an indirect target for which the arguments leave no register of
  GR64_TC (all twelve of preserve_none's taken; llc runs out of registers
  there).
- **Small memory intrinsics**: generic MIR expansion handles constant-size,
  nonvolatile `llvm.memcpy`/`memmove`/`memset` in address space zero before
  vector and scalar legalization, and `llvm.memcpy.inline`/`memset.inline`
  at every constant size. The store budgets decide what expands;
  `X86Policy.memory_inline_max_bytes` (1024) only admits what they cover,
  and zero keeps the libcall path for every size. Chunks use 64-byte
  vectors for memory that the function accesses that way, 32-byte vectors
  with AVX, 16-byte vectors where SSE2 and tuning permit, plus 8/4/2/1-byte
  integers. Store budgets and overlapping tails are described below. Memcpy uses parallel load/store pairs, joined at the end. Memmove
  joins all parallel reads before a serial store sequence; memset joins
  parallel stores. See [memory expansion](isel.md#small-memory-intrinsics).
  Volatile copies in address space zero use an ordered `rep movsb`. A
  register count handles variable lengths and zero performs no accesses.
- **Loads and stores of structs and arrays** become one for each scalar
  before vector legalization (`split_aggregates()`, isel/aggregates.py).
  Those of a volatile one thread one state chain in layout order; the
  padding is never accessed.
- **`memcmp` and `bcmp`** of small constant sizes expand into loads and
  comparisons before that (`rewrite_memcmp()`, doc/isel.md "Comparing
  memory") with LLVM's x86 choices (`memcmp_policy()` in
  x86/isel/memops.py): at most two load pairs, none with `minsize`;
  equality with 32-byte vectors under AVX and 16-byte ones under SSE2,
  whose whole-vector test is a `ptest` with SSE4.1 and `pcmpeqb` +
  `pmovmskb` with SSE2 alone (doc/x86_vectors.md, "Zero tests");
  three-way results with integers of up to 8 bytes, byte-swapped by
  `bswap`, or `movbe` loads where the CPU has them.
- **Library calls**: `expand_memory_intrinsic()` builds ordinary calls for
  memory intrinsics left after MIR expansion, including large and variable
  lengths. Lengths narrower than the 64-bit `size_t` are zero-extended, as is memset's byte to
  the 32-bit C `int`. The ordinary call selector handles ABI constraints,
  clobbers and frame setup, using the intrinsic's original state position.
  The unused pointer return is discarded. Volatile and atomic variants,
  the `.inline` ones of a size not known, and lengths wider than `size_t`
  require other lowering and are rejected.
  The elementary functions such as `llvm.pow` call the libm function of
  the same name (with `f` for `float`) the same way, and so do
  `llvm.floor`, `ceil`, `trunc`, `rint`, `nearbyint` and `round` without
  SSE4.1, as in LLVM. With SSE4.1 those and `llvm.roundeven` are one
  `roundss`/`roundsd`, the VEX form with AVX reading the source twice for
  its upper lanes as `vsqrtsd` does; the immediate is LLVM's: bits 1:0 the
  direction (nearest even, down, up, toward zero), bit 2 MXCSR's direction
  instead, bit 3 no precision exception, so `floor` 9, `ceil` 10, `trunc`
  11, `rint` 4, `nearbyint` 12, `roundeven` 8 (`ROUNDING_IMMEDIATES` in
  x86/instruction_lists.py). Their vectors are `roundps`/`roundpd`
  (doc/x86_vectors.md), which read a whole vector load from memory where
  `_foldable_load()` allows it. The scalar forms do not fold a load, as in
  LLVM outside of `optsize`: `roundsd` from memory writes only the low
  lane and so waits for the register's previous writer. `llvm.round`, halfway cases away from zero, is
  LLVM's LowerFROUND: `trunc(x + copysign(0.5 - ulp, x))`, the sign taken
  with `andps` and set into the constant with `orps`, then `roundsd $11`
  (`expand_round()` in x86/isel/lower_generic.py). One half exactly would
  round 0.49999999999999994 up, whose sum with 0.5 rounds to 1. Vectors
  of it expand before vector legalization, with integer `and`/`or`, and
  stay packed. `llvm.modf` calls `modff`, `modf`
  or `modfl` with a frame slot for the integral part, read back after the
  call, and rebuilds its pair with `insertvalue`. Scalar `llvm.frexp` with an
  i32 exponent follows the same path with `frexpf`, `frexp` or `frexpl`,
  and the slot holds the exponent; `llvm.sincos` calls glibc's `sincos`,
  which writes both results (`_lower_float_pair()`).
  A scalar `frem` calls `fmodf`, `fmod` or `fmodl` by type (`_lower_frem()`),
  which computes the same remainder, and a vector `frem` unrolls into them
  lane by lane. Like LLVM's libcall, which hangs off the entry chain, the
  call takes the ARBITRARY state: `frem` orders nothing, and `fmod` at most
  sets `errno`, which LLVM does not order either. `frem` of `x86_fp80` waits
  through the explicit fp80 ABI bridges (`fmodl`).
- **Invokes** (`x86/isel/_isel_eh.py`): the call becomes the terminator of its
  block (`CALL64pcrel32_INVOKE` and friends, which `adjust()` in
  `x86/llvmtables/make_instruction_defs.py` copies from the calls), with the
  `INVOKE` control-flow shape: `outs[0]` to the normal destination, `outs[1]`
  to a landing pad. As every edge copy goes in front of the terminator, all
  of them happen before the call, which is what the landing pad needs: when
  the call throws, nothing behind it runs. The result exists on the normal
  edge only. Where the normal destination has no other predecessor, the
  result reaches it through an argument with the result's fixed register,
  which the allocator can spill like any argument. Otherwise
  critical-edge splitting gives the edge a block, and the result serves
  whatever the normal edge dominates; a spill of it goes at the top of that
  block, as nothing follows the call in its own.
- **Landing pads**: each invoke has a block of its own, marked `landing_pad`
  in its `MIBlockProperties`, which LLVM-to-MIR transfer made (doc/isel.md):
  its arguments there are the state and the exception value `{ptr, i32}`.
  Selection maps it as it maps any block, but for its arguments. The
  unwinder lands there with the exception
  pointer in `rax` and the selector in `rdx`: the block's arguments with those
  fixed registers, the two members of the exception value, fed on the edge
  by ARBITRARY values, which the allocator
  does not transfer. Register allocation may add ordinary arguments, such as
  a value it keeps in a callee-saved register across the call; only the
  fixed-register ones come from the unwinder. The block jumps on to the IR's
  landing block, which
  several invokes may share, with the two values and the phi inputs of the
  invoke's edge: the selection of the pad's own `g.br`. Block layout never
  removes a landing pad or lets the unwind
  edge fall through, and treats it as taken one time in a million. The
  exception value's `{ptr, i32}`, phis of it, `insertvalue` and `extractvalue`
  select member by member; `resume` calls `_Unwind_Resume`.
  `llvm.eh.typeid.for` is the constant type ID its landing pads compare the
  selector with: the type info's position from 1 among those the function's
  landing pads name, each one's clauses counted from the last, as LLVM's
  `addLandingPadInfo()` and `getTypeIDFor()` number them
  (`exception_type_ids()` in `mir/exceptions.py`, over the pads in the
  order of the blocks); the LSDA's type table follows that numbering
  (doc/x86_unwind.md).
- **Variadic functions**: when a function calls `llvm.va_start`, its entry
  block saves all argument registers into a register save area, and
  `va_start`, `va_copy` and a branch-free `va_arg` (three `cmov`s on the
  offset check) implement the SysV `va_list`.

## Memory intrinsic policy

`x86/isel/call_rewrites.py` supplies two preparation stages using the generic
call snapshot runner. `x86_rewrite_libcalls` selects scalar math libcalls then
memcmp; `duplicate_returns_for_tail_calls`, `legalize_boundary_values` and
`split_aggregates` run next;
`x86_rewrite_memory_calls` selects ordinary/inline memory intrinsics then
masked accesses. This order preserves cold sqrt tail calls and duplicates
returns while tail memory calls are still present. Each registry binds
`x86_fast_sqrt`, the policies below or `masked_memory_legality`; the generic
dispatcher has no x86 instruction or feature knowledge. The pass-driver
pipeline and `lower_to_x86()` convenience driver use the same stages.
See doc/isel.md, "Call preparation", for the registry contract.

`x86/isel/memops.py` translates `X86Policy` into the generic MIR expansion policy,
with the function's disambiguation policy for splitting reads at earlier
stores (doc/isel.md, "Small memory intrinsics").
`memory_inline_max_stores` defaults to 8 for memcpy/memmove;
`memset_inline_max_stores` defaults to 16. Function `optsize`/`minsize` attributes
reduce these budgets to 4 and 8. The copy budget also bounds the number of
simultaneously live source chunks in memmove. These match LLVM's
[x86 store budgets](https://github.com/llvm/llvm-project/blob/f613ead38efdc327c78d4b00f9195e84092c2d57/llvm/lib/Target/X86/X86ISelLowering.cpp#L2858),
which alone decide in LLVM: the byte limit, 1024 by default, is what 16
stores of 64 bytes cover, so it decides nothing unless set lower.

A load whose bytes lie in two 32-byte stores of the store buffer waits until
both retire: fbgemm's int8 kernel clears four ZMM accumulators in memory per
row and loads them again a few instructions later. So where the function may
use ZMM registers (`zmm_registers()`) and loads, stores or passes to a call a
vector of 512 bits or more through a pointer into the same object, the first
type is a 64-byte vector, of byte lanes with AVX512BW and dword lanes without
(`x86_memory_intrinsic_rule()`). One walk over the function joins the
pointers computed from each other into classes (`isel/pointer_classes.py`),
and each memory intrinsic looks up the class of its pointers. LLVM decides by
the CPU alone, 64 bytes everywhere where it prefers 512 bits and nowhere on
Skylake, whose tuning prefers 256. Here Skylake gets the 64-byte stores too,
and a function without 512-bit vectors never starts to use ZMM registers for
its copies. Accesses in a caller or callee are not seen, nor those through a
pointer that was loaded (TODO.md). Byval copies stay at 32 bytes.

With AVX the next type is a 32-byte vector, unless the CPU prefers 128-bit
vectors (`TuningPrefer128Bit` without `TuningAllowLight256Bit`, as LLVM's
`useLight256BitInstructions()`); with SSE2 a 16-byte one; then
i64/i32/i16/i8. The vectors have byte lanes with SSSE3, so that a memset
splats its byte with one `pshufb` (`vpbroadcastb` with AVX2), as LLVM's
`v16i8` and `v32i8` do; with SSE2 alone they have dword lanes, splatted by
`pshufd` from the byte multiplied by 0x01010101, as a byte splat would take
a shift per lane. A last vector overlaps the one before where no integer
access covers the rest in one, as in LLVM's `findOptimalMemOpLowering()`:
80 bytes are three 32-byte stores from one splat, not two and a 16-byte
one from a second. Targets with
`TuningSlowUAMem16` require both ends to have 16-byte alignment before using a
vector. A 32-byte access also requires 32-byte alignment when
`TuningSlowUAMem32` is set; otherwise the smaller permitted types are used.
Final overlapping accesses must satisfy their width's alignment too. With SSE2
disabled, only integer accesses are offered. All accesses fit within the
original byte range, so unaligned instructions need no extra dereferenceability
assumptions. Vectors up to 128 bits use XMM registers; eligible 256-bit
operation graphs use YMM registers under AVX2, and wider vectors are split into
legal pieces before selection where the function keeps to 256 bits; see
[x86_vectors.md](x86_vectors.md).

Late byval copies use raw YMM moves with AVX, without introducing integer
vector arithmetic that would require AVX2. `x86_insert_vzeroupper` handles
their dirty upper lanes before ordinary calls; a live YMM call argument
prevents a destructive cleanup. This changes AVX state and can affect
frequency on some processors; an instruction-count reduction alone does
not establish a cycle improvement. The minimum original-IR vector-width
attribute is not a cap on implicit copy moves. Tuning features control
light 256-bit use; unsupported `noimplicitfloat` and `prefer-vector-width`
function attributes remain explicit attribute errors, never ignored promises.

LLVM's
[`getOptimalMemOpType`](https://github.com/llvm/llvm-project/blob/f7e8e3d0bf7c9f5bfc8e7693ecad67cceda074ae/llvm/lib/Target/X86/X86ISelLoweringCall.cpp)
chooses 64-byte vectors with AVX-512 and a suitable preferred vector width,
32-byte vectors with AVX and suitable tuning, or 16-byte vectors with SSE2.
It checks size, slow unaligned 16-byte accesses and `noimplicitfloat`;
its source leaves the optimal-type check for slow unaligned 32-byte accesses
as a TODO, while `isMemoryAccessFast` reports that cost separately. Our
shared policy conservatively enforces the width-specific alignment above.
x86-64's scalar
fallback is i64 for at least eight bytes, otherwise i32. Its current SSE2
preference is `<16 x i8>`, letting later legalization pick a splat sequence.
Where the store budget does not cover a constant size up to 128 bytes, LLVM
uses `rep movsb` (with ERMSB) or `rep movsq`/`movsl` and `rep stos` for
4-byte aligned ranges, and with `minsize` always `rep movsb`/`stosb`; with
32-byte vectors no such size is left on AVX targets, and we call the
library instead (TODO.md, "Library calls LLVM's backend expands").

## Late combining

A plain 64-bit LEA with just a base and zero displacement becomes a MOV.
Both preserve flags, so this also works across a live comparison. An RSP
base saves the SIB byte that LEA requires; equal source and destination
registers then use ordinary identity-copy removal when there is no ordering
input. Frame-ordering inputs remain on the MOV. State-producing frame anchors,
relocations, indexed/scaled addresses and narrowing LEAs retain their forms
in this copy rule.
`test/x86/frame_layout/identity_lea.mi` covers these boundaries.

A whole-register `MOV64rr` whose allocated source and destination agree is
removed, redirecting its result's SSA uses to the input. This includes
preservation copies that stayed in their input register under pressure. A
32-bit self-move clears the register's upper bits, as selection's `movl`
zero extension does on purpose, and goes only where they are zero already
(`x86/extension_analysis.py`). That holds after any 32-bit write, which
produces most narrow values the allocator copies this way.

`x86_late_combine()` (`x86/late_combine.py`) runs after register allocation,
frame layout and prologue/epilogue lowering, so that it sees the frame's own
instructions too. Coalesced 32/64-bit LEAs become ADD/SUB for a displacement,
ADD for two unscaled registers, or ADD of a register to itself for a doubled
index. Introducing a flags result requires dead EFLAGS. Source and destination
must already share a register, so no copies or rescheduling are needed.

On tunings with `TuningSlow3OpsLEA`, a LEA with a base, an index and a
nonzero integer displacement can use a simpler LEA followed by an add
in the same assigned destination. The split requires dead EFLAGS and
leaves stateful or symbolic forms alone. As in LLVM's `X86FixupLEAs`,
equal unscaled input registers can become one scaled term. An RBP or
R13 base can move to the unscaled index, or the wide form can add it
after computing the scaled part if the destination preserves it.
The liveness walk collects splits before any length-growing edits.

An addition of a negation that nothing else reads, where neither reads
flags, becomes a subtraction: `neg %r; add %r, %d` is `sub %r, %d`, and
`mov %x, %r; neg %r; add %b, %r` is `mov %b, %r; sub %x, %r` at the ADD
when nothing in between writes the register of `%x`; the copy may be the
`movl` of a narrow `%x` whose upper half is zero. The register holds
the value before the negation where it held the negation, so no
assignment changes. GEPs stepping back by a computed amount take this
form, such as the bit-stream reloads of zstd's Huffman, FSE and sequence
decoders (`ptr -= bitsConsumed >> 3`), which llc selects as `sub`.
Selection keeps `neg` and an address, `lea (p,x)` or an `add`, because
its LEA ties no register: a SUB selected for `p + (0 - x)`, as LLVM's DAG
combiner folds `add a, (sub 0, b)`, made the allocator copy the pointer
it still needed and spill around the SUB in the sequence decoder's loop.
A negation that also feeds an address, or a LEA into a third register,
stays.

`X86Policy.use_inc_dec` enables INC/DEC formation for +/-1, including existing
ADD/SUB. Used ADD/SUB flags permit conversion only when every consumer is a
known condition that ignores carry. Disabling the policy leaves ADD/SUB forms;
instruction selection itself no longer forms INC/DEC.

For Zen 5, a 32-bit multiply by `1 + 2**s` can use a shift and add when
its two uses feed a local shift/XOR, and that result feeds another
multiply in the same loop block. This shortens a serial dependency.
Size-optimized functions and products with independent users keep IMUL.

A multiplication by a constant 1 + f * 2**s, f a LEA factor (3, 5, 9) and
2**s an index scale (2, 4, 8), becomes two LEAs: `imul $19, %x, %r` is
`lea (x,x,8), r; lea (x,r,2), r`. That is 7, 11, 13, 19, 21, 37, 41 and 73,
the two-step part of LLVM's combineMulSpecial() (LLVM writes 7 as
`(x << 3) - x`); its three-step forms (22, 23, 26, 28, 29) are no faster
than `imul`. The LEAs take two cycles on x's chain where `imul` takes three
(`x86/latency.py`), which matters on chains that multiply by the constant
again and again: x25519 reduces modulo 2**255 - 19 and multiplies each
carry by 19. Both LEAs read x, which `imul` read once, so the first needs
a register besides x's: r where the allocator gave the product a register
of its own, or else a caller-saved register dead after the `imul`, the
registers a pop takes (`POP_REGISTERS`); with none dead `imul` stays. The
rewrite waits for allocation for that reason: splitting before it, in
generic MIR, keeps x live across the first LEA wherever `imul` overwrote x
in place, and the allocator then spills under pressure, as it did in
x25519's unrolled field arithmetic. Read flags (overflow) and CPUs with
TuningSlowLEA keep `imul`, as LLVM's combineMul does. Products of LEA
factors and powers of two (`9 * 5`, `3 * 8`) need no extra register and
are split in generic MIR (`R_MUL_CHEAP_FACTOR_SPLIT`, doc/isel.md).

Late combining also turns `movl $0, %r` into MOV32r0, the pseudo LLVM uses
for zeroing, where EFLAGS is dead; emission writes it as `xorl %r, %r`, which
is shorter and which the CPU handles at register renaming. Where the flags are
live, between a compare and its branch for instance, the pass first searches
backward for a point before their local definition. It moves the constant there
only if no crossed instruction reads, writes, or clobbers its allocated register,
including overlapping subregisters. The search stays within the block and checks
at most 32 preceding instructions. Incoming live flags and register conflicts
leave the `movl` in place. This does not move the compare or any side effect.

Repeated constants reuse an earlier materialization of the same constant
in the same assigned register when a backward search proves it unchanged:
vector zeroes (`V_SET0`, `AVX_SET0` and their EVEX forms), and general
register immediates (`MOV32ri`, `MOV32r0`, `MOV64ri32`, `MOV64ri`) of the
same register view that leave the same bits, a `movl $0` and a `MOV32r0`
alike. The search examines at most 64 operations, follows only unique
predecessors, and stops at overlapping register writes, call clobbers,
block arguments, joins and cycles. The old constant's SSA result replaces
the redundant result; no instruction moves and no flags change, and a
`MOV32r0` whose flags someone reads stays. XMM and YMM zeroes remain
distinct so the rewrite does not infer wider register contents from a
narrower value. Edge moves hoisted in front of successive branches leave
such repeats: a loop flag that is true on three edges into a join was
materialized before each of the three tests (Stanford Queens' `Try`).

After SETCC fixup, late combining removes repeated register CMP/TEST operations
whose exact flags survive a bounded unique-predecessor walk. It requires equal
SSA inputs and operand views and stops at flags writes, clobbers, joins and
cycles. Memory comparisons stay intact. See `doc/x86_flags.md` for the proof
and tests. This happens before liveness queries are built, so the surviving
flags constrain subsequent arithmetic rewrites across the exit edge too.

One `RegisterLivenessQuery` tracks EFLAGS for the whole pass. LEA and zero-move
matchers call `live_after(operation)` themselves once the other match conditions
hold. Its backward cursor scans only as far as each query needs, killing writes
and clobbers before adding reads. Queries follow the pass's reverse schedule
order; changing blocks automatically resets the cursor. The cursor reads the
current instruction list so it sees replacements when advancing past them.
Moving a zero resets the local cursor; it preserves block-boundary liveness.

Block-exit seeds search successors to the first read, definition or clobber,
include outgoing edge operands, and cache summaries and reachability proofs
for later block queries. Cross-block flag uses therefore constrain only the
paths that carry them. Rewrites preserve boundary flag liveness and liveness
at the cursor: new flag definitions appear only where flags are dead, and
existing flag consumers retain their inputs. No separate liveness walk or
dead-flags marker is needed in the pass driver.

### Implicit multiply constants

For a full signed or unsigned 64-bit multiply, late combining can replace
`MOV x,RAX; MOVABS c,r; IMUL/MUL r` with `MOVABS c,RAX; IMUL/MUL x`.
The full product is commutative, including the signed high half and defined
overflow/carry flags. Both inputs must have exclusive multiply uses, and the
constant must already be materialized locally after the copy. A bounded scan
proves x's original physical register retains its bits until the multiply,
ignoring the constant's old destination because that write is retargeted.
The original variable cannot be in RAX. No instruction moves and no extra
constant materialization is introduced. Shared or hoisted constants and
earlier overwrites retain their original allocation. This is a late local
rewrite; allocator policies and division arithmetic are unchanged.

`multiply_constant.mi` covers signed/unsigned products, overflow users,
source/destination aliases, shared constants and intervening overwrites.
Its LLVM runtime checker checks the motivating signed constant quotients
against independent bit-serial division over boundary and generated inputs.

### One-slot stack adjustments

A frame of one slot beyond its pushes is common: a function that calls
needs RSP 16-byte aligned at the call, so after the return address and an
even number of pushes it subtracts 8 at the entry and adds 8 back before
every return. Late combining makes `subq $8, %rsp` a push and `addq $8,
%rsp` a pop, as LLVM's `emitSPUpdate()` does at every optimization level:

```
before                      after
  subq    $8, %rsp            pushq   %rax
  callq   h@PLT               callq   h@PLT
  incl    %eax                incl    %eax
  addq    $8, %rsp            popq    %rcx
  retq                        retq
```

A push or pop is one byte, the ADD or SUB with an 8-bit immediate four.
Neither names RSP as an operand, so the stack engine, which tracks the
offset that pushes, pops, calls and returns add to RSP, needs no
synchronization uop before it, whereas an explicit `sub` or `add` right
after a push or a call does. The push stores and the pop loads 8 bytes,
which the store and load ports take in addition; LLVM judges that worth
the bytes, and so do we.

The push writes bits nobody reads into a slot the function has not used
yet, so its operand is the function's ARBITRARY value of GR64
(`mir/arbitrary.py`), which needs no register to be free and which
emission names `%rax`, the first of the class, as LLVM pushes an `undef`
RAX. The pop defines a register, which must be dead after it: liveness of
the candidates, by a second `RegisterLivenessQuery`, takes the first of
RAX, RCX, RDX, RSI, RDI, R8, R9, R11 (LLVM's `GR64_TC` order) and R10 that
no later instruction or edge reads. A return value in RAX thus leaves RCX,
a tail call's arguments their registers. LLVM only looks at the return or
tail call right behind the adjustment, so after callee-saved pushes, whose
pops come between, it keeps the ADD; liveness lets us pop there too. With
every candidate live the ADD stays (`push_pop_adjust_kept.mi`).

Memory stays as it was: the slot is the same, every RSP-relative offset
after the setup and before the teardown is unchanged, and the slot holds
nothing yet at the push and nothing anymore at the pop; no red zone is
used. A push and a pop leave EFLAGS alone, but the rewrite takes only an
ADD or SUB whose flags result nobody reads, so it never changes which
flags are live. The frame's ADD and SUB carry the state chain
("Stack" below), and the PUSH64r and POP64r replacing
them take it over along with the RSP value, so the MIR verifier checks
the result like any other allocated instructions.

Only adjustments of exactly one slot qualify. A 16-byte frame would take
two pushes and two pops, saving two bytes on each side for twice the
stores and loads, and needs two dead registers in the epilogue; LLVM does
not do it, and neither do we. An adjustment by 4 cannot occur: frames are
multiples of 8 that keep RSP 16-byte aligned for calls, and 64-bit mode
has no 4-byte push.

The rewrite is part of late combining rather than of the lowering, which
LLVM does it in: late combining runs after prologue/epilogue lowering
already, asks the same kind of liveness query about EFLAGS, and treats
every one-slot adjustment alike, at the entry, under shrink-wrapping and
before tail calls, while the lowering stays about where the frame goes.

Frame records are lowered directly as `pushq %rbp; movq %rsp, %rbp`,
with `popq %rbp` at the return. They need no one-slot allocation or release,
so this rewrite never substitutes a dummy push/pop for the record. A separate
alignment slot below other callee saves can still take the rewrite.

A shared 64-bit LEA of a base plus scaled index can fold into nearby memory
users after allocation. Every use must be a plain address base in the same
block, with no existing index. The original base and index registers must
keep their contents through the last address read; writes and call clobbers
stop the fold. The check bounds both the number of users and the instruction
window. Displacements, segment overrides and memory state ordering stay on
each original reader; other uses and address forms keep the LEA.

A shared doubling `x+x` may instead feed exactly two displacement-only
64-bit LEAs. The same source-register stability proof lets each read `x+x`
directly, including when the last reader overwrites x's register. An earlier
overwrite, a narrowing LEA, a frame dependency or another use rejects the
fold. Restricting this case to two readers also keeps their added SIB bytes
below the removed doubling instruction's size. The producer is still a pure
LEA when examined; a flag-producing ADD with live flags is never removed.
Loads, TESTs and CMOVs stay in their original positions, and wraparound is
unchanged. `double_leas.mi` and its assembly/runtime companions cover this.

## Stack

Static allocas in the entry block become stack objects, one each
(`_alloca_slot()`), which loads and stores address directly (see
"Addresses"); their offsets are assigned by frame layout after register
allocation. Every access and LEA of a stack object depends on the function's
`FrameSetup` state, as do direct accesses to incoming/outgoing argument
slots and the varargs save area. That state holds in every block the entry
dominates, so it neither pins a LEA of a stack slot to its block
(`doc/placement.md`) nor keeps the allocator from recreating it instead of
spilling it: an alloca's address is computed where it is used. Calls also depend
on setup because even a call without stack arguments needs an aligned stack.
Register allocation reuses the same setup for spills, creating it if needed.

A direct access names its object and a constant offset into it, so
combining (`_combine_out_of_bounds_store()` in `x86/combine.py`) can see
an ordinary store that writes a byte outside the object. Executing it would
be undefined, and the combine removes it, as LLVM's SROA treats such
accesses as dead. The vectorizer leaves them behind: a loop filling a
local array, with a trip count it does not know to be bounded by the
array, is unrolled into constant stores far past its end, on paths taken
only for counts the array cannot hold (403.gcc's `find_reloads`, ClamAV's
`nsis_BZ2_bzDecompress`). llc emits them. Kept, such a store would
overwrite whatever frame layout puts next to the object, the pushed
callee-saved registers and the return address among them, on a path the
unwind tables then could not describe (doc/x86_unwind.md). Loads outside
the object only read, and stay; so do writes other than ordinary stores,
which keep or read some of the old contents.

An alloca outside the entry block or of a size known only at run time, a C
variable-length array, is dynamic. Selection in
`x86/isel/_isel_dynamic_stack.py` uses the shared helpers for the
[dynamic stack](isel.md#dynamic-stack). Every
execution takes new memory below the stack pointer. Before selection each
becomes an `alloca i8` of its size in bytes, rounded up to 16 so that RSP
stays aligned for calls. It selects as llc does: a copy of RSP, a `sub` of
the size from it, a copy of the difference into RSP, and a copy of the new
RSP out as the pointer, so that what uses the pointer follows the write;
calls, which read no RSP in MIR, too. RSP thereby holds a new value after
each, so once the CFG is complete, SSA construction threads it: each copy of
RSP reads the value current at its position, the exit edges the one at the
returns, with block arguments where paths meet. The allocas are selected up
front in program order, which orders those of a block. A second alloca in a
block subtracts from the first one's pointer instead of copying RSP again,
so an RSP value has just one reader there. The scheduler cannot spill RSP to
repair two RSP values live at once, which a subtraction from RSP itself
caused when the first pointer was used after the second alloca (oggenc's
`vorbis_lpc_from_data`). The allocator never moves RSP and so takes such a
value where its definition put it.

An alloca aligned beyond the stack's 16 bytes is dynamic too, even a
static one in the entry block: the copy of RSP minus its size is rounded
down to its alignment with an `and` before it goes into RSP, as llc does
for an over-aligned dynamic alloca. LLVM realigns the whole frame instead,
`and` of RSP in the prologue, which leaves the frame pointer unaligned:
locals then go through RSP, and with dynamic allocas besides, which move
RSP, through a base pointer, RBX, reserved for the function. Allocating
only the over-aligned objects below the frame keeps everything else as it
is, RBP addressing the frame and no register reserved; it costs the bytes
the rounding skips per object rather than once, and a `sub`/`and` per
object, in the entry block where they run once. Spill slots never need
more than 16 bytes, as vectors spill with unaligned moves. The transfer
keeps such an alloca in the state chain, unlike the fixed ones of the entry
block (`_fixed_entry_alloca()` in `isel/llvm2mir.py`), so that its write of
RSP is ordered like a dynamic one's. As it has to outlive any restore, one
after an `llvm.stacksave` of the entry block is refused; frontends put the
allocas first.

Such a function has the `DYNAMIC_STACK` property: it always gets a frame
pointer, which addresses its stack objects, and the epilogue restores RSP
from RBP before releasing the frame.

The new memory starts at RSP, where the outgoing argument area of a fixed
frame lies, so such a function has no such area: a call with stack
arguments allocates its own, as LLVM does without a reserved call frame. A
LEA of RSP minus the area's size, rounded up to 16, into RSP, the stores of
the arguments relative to that RSP, the call, and a LEA adding the size
back form one stretch of the state chain, and SSA construction threads the
two RSP writes with the allocas'. A LEA rather than SUB/ADD leaves the flags
alone. A tail call needs no area: a `musttail` one stores into the
caller's incoming slots, which the frame pointer addresses, and any other
with stack arguments stays an ordinary call (Calls). An invoke cannot
release its area behind itself, being its block's terminator, and the
unwinder enters the landing pad with RSP as it was at the call, which llc
leaves so, losing the area on each catch. Before selection,
`save_stack_around_invokes()` puts an `llvm.stacksave` in front of each
invoke with stack arguments and an `llvm.stackrestore` of it at the start
of the landing pad and of a new block on the normal edge, which the
threading below handles like any other; selection then allocates the
invoke's area without the releasing LEA. Frame layout therefore never sees
outgoing argument slots in it. Unwind information needs no care either: with RSP's distance from
the CFA unknown, an RSP-relative store can only be such an argument
(`_written()` in `x86/unwind.py`).

`llvm.stacksave` and `llvm.stackrestore` read and write the same RSP value
and are selected up front with the allocas, in program order: a save is a
copy of RSP, or the pointer of the block's previous alloca, which equals
RSP; a restore is a copy of the saved value into RSP, and a function with
one is `DYNAMIC_STACK` too. An alloca after a save subtracts from the saved
value; one after a restore copies RSP again. SSA construction threads them
with the allocas.

That threading orders the reads and writes of RSP among themselves, but not
a restore against what still uses the memory it releases: the loads, stores
and calls on an array, and any call, whose return address and frame would
land in that memory. Two designs would order it: give the restore a state
operand, or give calls an RSP operand. The restore takes state, as LLVM's
SelectionDAG chains its STACKRESTORE:

- The state chain already orders every load, store and call. A restore
  that takes and produces state follows all of them and precedes what comes
  after, with nothing new in the scheduler or in placement.
- An RSP operand would order only calls, not the loads and stores of the
  array. A call reading the old RSP value would not even keep the restore,
  which defines a new one, behind it: that takes an anti-dependence, which
  the scheduler does not have, and as RSP can be neither spilled nor
  copied, two of its values live at once could not be repaired either.
  Every call of every function would carry the operand besides.

The other reads of RSP that a later write has to follow take the state as
well: an alloca's copy into RSP and its copy out as the pointer, and a
save's copy of RSP. Every RSP value then has its readers before the next
write, as they either precede it in the state chain or feed it, as the copy
of RSP an alloca subtracts from does. The state also keeps them in their
block, so that placement cannot carry a read past a write. Allocas, saves
and restores then keep their order with the memory accesses around them,
which LLVM's chain does as well.

Frame layout records the size and each stack object's concrete offset, then
sets `FRAME_LAYOUTED`. Symbolic addresses still refer to those objects, so the
assigned offsets can be verified and printed independently. The following
`x86.prologue_epilogue.x86_prologue_epilogue` pass replaces `FrameSetup` with
the pushes of the callee-saved registers layout chose (below) and an ordinary
`SUB64ri32` for the rest of the frame, at entry or where shrink-wrapping puts
it (below), and inserts `ADD64ri32` and the pops before every return or tail
call the frame reaches. It records the RSP and EFLAGS results, replaces uses
of the incoming RSP with the body value, and feeds restored RSP values to the
ABI exit. The
adjustments also carry state: setup users depend on the prologue, and a tail
call consumes the epilogue's state; late combining later turns a SUB or ADD
of one slot into a push or a pop ("One-slot stack adjustments"). It also
resolves symbolic stack addresses
to numeric displacements with explicit RSP or RBP base operands. Traps have no
epilogue. A zero-sized frame simply forwards the setup state without adjustments.

`x86/policy.py` defines an immutable `X86Policy`, built from each LLVM function's
attributes by `x86_policy()`. What depends on the selected code is not known
then: whether the function keeps a frame pointer is UNDECIDED until the end of
instruction selection, which decides it (`decide_frame_pointer()`) and stores
the decided copy of the policy as `MIFunction.policy`. Scheduling, register
allocation, frame layout, prologue/epilogue lowering and late combining take
that one (`function_policy()`) unless given another; asking an undecided
policy about the frame pointer asserts. MIR does not spell the attributes, so
parsing MIR decides as for a function without any (`frame-pointer=none`);
callers resuming from parsed MIR pass the policy they want explicitly.

The LLVM `"frame-pointer"` attribute controls RBP:

- `none` (default): RBP is available to the allocator; no frame record is needed
  for the currently supported fixed-size frames.
- `reserved`: leave the caller's RBP intact without creating a frame record.
- `non-leaf`: reserve RBP in all functions, and establish a record in functions
  with ordinary selected calls. A tail-call-only function is still a leaf.
- `all`: establish a record even in leaf functions.

These decisions match LLVM's [frame-pointer policy implementation](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/MachineFunction.cpp)
and [x86 register reservation](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Target/X86/X86RegisterInfo.cpp).
LLVM also forces frame pointers for dynamic allocas and for stack
realignment, as this backend does for both (below).

With a frame pointer, layout reserves eight bytes immediately below the return
address. The first push saves the caller's RBP, and `movq %rsp, %rbp` establishes
the usual `[rbp]` previous-frame and `[rbp+8]` return-address record. Other
callee-saved pushes follow, then allocation of locals and alignment padding.
Local/spill and incoming-argument addresses use RBP; outgoing call arguments
remain relative to the body's RSP. Pushed slots are excluded from stack coloring
and lie below the frame record, above the locals.

A fixed-stack epilogue releases locals and padding, pops the saved registers in
reverse order, then pops RBP. A dynamic-stack epilogue discards both variable
allocations and fixed locals with `lea -8k(%rbp), %rsp`, where `k` counts the
other pushes, before those pops. With no other pushes, a copy of RBP into RSP
suffices. The record is restored before a return or tail jump. The pushes,
copy and pops are allocated operations with explicit register and state
values; the exit edge hands on the RSP and RBP the final pop defines.
A record-only frame has no separate stack adjustment. CFI follows these final
instructions, using RBP as the CFA register while it holds the frame pointer
(`doc/x86_unwind.md`).

The pass sets `FRAME_LOWERED`; frame setup cannot be requested afterwards.
Emission and costing now consume those ordinary instructions. A prologue at
the entry goes before all scheduled entry instructions, so its flags result
cannot overwrite a live flags value.

`llvm.frameaddress(0)`, which CPython's checks of the C stack read, is a
copy of RBP's entry value and marks the function `FRAME_ADDRESS_TAKEN`
(`frame_address_taken` in MIR). `decide_frame_pointer()` then gives it a
frame pointer, as LLVM's `setFrameAddressIsTaken()` makes `hasFP()` true,
whatever its `"frame-pointer"` attribute says. Setting the frame up pushes
the caller's RBP below the return address and copies RSP into RBP. It replaces
the body's reads of RBP's entry value with the frame pointer.

`llvm.returnaddress(0)` reads the incoming return slot, at the entry
RSP. `llvm.addressofreturnaddress` and `llvm.sponentry` both expose that
slot's address on x86-64. The symbolic incoming slot resolves against the
final frame base, including when dynamic allocas move RSP.

Nonzero `llvm.frameaddress` and `llvm.returnaddress` levels require
`"frame-pointer"="all"` on the function. Each level loads the saved RBP
from the preceding frame record. The return address is one word above
the saved RBP in the requested record. The caller chain must retain these
records for the requested depth.

### Pushing callee-saved registers

Apart from a required frame record, callee-saved registers are not saved
by the prologue as such: the caller's value of each arrives as an entry
argument, and the allocator spills it like any other value, where pressure first needs the register, and reloads it
before the returns (doc/regalloc.md). Where a spill slot only ever holds the
caller's value of one register, a push in the prologue and a pop in every
epilogue do the same as those spills and reloads, and move the stack pointer
besides: `lea_flags` in `test/x86/calls/invoke_lea_flags.ll` went from a `sub`, three
stores, three loads and an `add` per return to three pushes and three pops.

`regalloc/callee_saves.py` finds the slots (doc/regalloc_spills.md, "Callee-saved
registers in the prologue"), with x86's registers and instructions from
`X86_CALLEE_SAVE_HOOKS` (x86/callee_saves.py). When no other access uses the
slot, frame layout
(`_pushes()` in `x86/frame.py`) pushes the register, and places the slots
at the top of the frame, below a frame record if present and otherwise below
the return address, in LLVM's order (RBP, R15, R14, R13, R12, RBX). A frame
record already saves RBP and the other saves start at R15. The prologue pushes
before it subtracts the rest. The rest shrinks by eight bytes per push, and a frame of
nothing but an odd number of pushes needs no SUB/ADD at all. Before
choosing, `_pushes()` drops the saves of registers nothing but the
caller's value occupies (`drop_unwritten()`, doc/regalloc_spills.md, "Callee-saved
registers in the prologue").

The push goes where the frame is set up, so it saves the register on paths
where the allocator did not, and the pop restores it on every path leaving
the frame. Frame layout therefore only pushes a register if the blocks the
allocator stored it in run at least as often, in total, as the block the
frame is set up in. A push costs about what a store does and a pop what a
reload does; smaller encodings alone do not justify increasing execution
frequency. The block is the shrink-wrapping save point where there is
one, with a frame pointer too (`setup_block()`). This test does not credit
possible SUB/ADD elimination in advance.
A function that needs its frame at entry but borrows a callee-saved register
only on a conditional path keeps that register's spills (`cold` and `half`
in `test/x86/frame_layout/push_pop.ll`).

In a function compiled for size, bytes count rather than executed
instructions, and a push and a pop take one byte each where a store and a
reload of the register take four or five, at every place the allocator put
them. There frame layout pushes a register as long as at most a share of
the setup block's weight returns without passing one of the allocator's
stores of it or a loop (`X86Policy.size_push_share`):

- every register in a function with `optsize` or `minsize` and no profile,
  and in one with the `cold` attribute and no profile;
- where at most half returns unsaved in a function compiled for size that
  has a profile (`function_entry_count`): one cold as a whole by its profile
  (doc/cold_code.md), and an `optsize` or `minsize` function with a profile
  alike.

The half keeps the pushes out of functions whose calls mostly return early.
A profile is reliable about the paths training ran, but a function cold by
its profile that does run, runs paths training missed, and those pay the
pushes. With a profile the `cold` attribute alone changes nothing: the
profile adds it to the functions it saw entered rarely or never, and those
cold as a whole are compiled for size anyway.

The unsaved weight (`_unsaved_returns()`) counts the returns that pass
neither a store nor a loop. A push and a pop cost about two instructions:
they matter on a short early exit, and hardly at all on a path that runs a
loop first, so a block inside a loop that does not contain the setup block
stops the walk as a store does (loops around the setup block are not
entered). It asks for each block's innermost loop, which also holds for an
irreducible loop entered by any of its blocks. On the paths left there are
no cycles, and the setup block's weight flows along the branch
probabilities to the returns. A return block that paths with and without a
store share counts only the flow that came around the stores: its whole
weight would refuse the push wherever returns are not copied
(doc/tail_duplication.md). `test/x86/frame_layout/size_pushes_asm.mi` has
both sides of the split, such a shared return, an unsaved early path that
refuses the push straight and pushes through a loop or an irreducible loop,
and the unwind rows of the pushes and pops with an early exit and a landing
pad.

The prologue pushes the value holding the caller's value in the register
itself, at the entry the entry argument. Each epilogue pops in reverse order
after its ADD, and the pop's result becomes what the exit edge, or a
shrink-wrapped frame's edge back to a shared block, hands on in that
register. The spills go; the reloads, copies and block arguments that
carried the value to the returns are then unused and go too
(`remove_unused()`, which, like the analysis, has to treat block arguments
feeding each other round a loop as unused together). A reload something
still needs stays, now reading the pushed slot.

The shrink-wrapping save point (below) is chosen before and after layout
alike, and a block qualifies with pushes only if each pushed register still
holds its caller's value at its top, and if a pop on an edge leaving the
blocks it dominates overwrites nothing but that value, which the edge has to
pass as an operand for the pop to replace. Otherwise the frame is set up at
the entry, where all callee-saved registers hold their callers' values.

A pushed register has one save slot from the push to the pops, whatever
register the value happens to be in meanwhile. Call-frame information derives
that location from the final push (`doc/x86_unwind.md`).

### Stack probes

With `"probe-stack"="inline-asm"`, every full probe step of a fixed
allocation is subtracted and touched before the next one. The initial
frame record and callee-save or compact-frame pushes touch their own
slots. Frame lowering probes the remaining space at the actual setup
point, including a shrink-wrapped prologue. It uses individual adjustments
and stores for short frames and when flags or R11 are live, and a loop
with an R11 limit for larger ones. The final partial step is left for
ordinary stack accesses. A fixed adjustment smaller than one step keeps
its usual instruction sequence.

Dynamic allocations compute the aligned destination first. The probe
touches the old tip to cover any partial step left by a preceding fixed
frame, then walks down to the destination, including a final partial
step. The same operation handles outgoing argument areas below a dynamic
frame. It threads RSP and memory state, with an early-clobber scratch
distinct from the destination. Fixed loops use a temporary CFA base when
there is no frame pointer. Dynamic frames use their established RBP.

### Pushing stores at the frame setup

The block that sets the frame up often starts by storing values into their
slots: arguments that live across the calls to come, or a sum computed
from them. Such a store needs nothing of the frame but its slot, so until
the first operation that uses the frame otherwise, the setup can push the
value instead, at the store's place, and subtract the rest of the frame
after the last such push. `subq $24, %rsp; ...; movq %rax, (%rsp); movq
%rsi, 8(%rsp)` becomes `...; pushq %rax; pushq %rsi; subq $8, %rsp`: a push
is 1 or 2 bytes where the store was 4 to 8, executes where the store did,
and the frame is the same size. Seen the other way round, the SUB moves
down past the register operations in front of these stores.

`setup_stores()` in x86/frame.py finds them, scanning the setup block
(`setup_block()`: the shrink-wrapping save point, or the entry where
there is none or the frame pointer has to undo dynamic allocations) from its top. A store qualifies if it writes a whole register
to offset 0 of an 8-byte object of its own (not an ABI area) that no
earlier store in the scan wrote, and its state result is unused, as a
spill's is. The scan passes over the stores into callee-saved slots that
the prologue pushes anyway, and stops at the first operation that needs
the frame: one that addresses a stack object, calls, takes the
frame-ready state, or reads or writes RSP. Later accesses to the object,
reloads and folded reads alike, are unaffected, as the push writes what the
store would have. Functions with dynamic stack allocation keep their
stores.

Frame layout (`_spill_pushes()`, `_profitable_spill_pushes()`) marks the
slots it pushes (`pushed_store=true` in MIR) and puts them right below the
pushed callee-saved registers, in store order. A pushed slot keeps its
stack color where the push can be the slot of all its members
(`_push_holds()`): they fit its eight bytes, and no other member is
pushed. The push writes the slot where the store did, before anything else
uses the frame, so the members' contents, which coloring found disjoint
from the store's, stay so, and they take the pushed slot's offset. A
spilled argument read after a call can then give its slot to the save of
a callee-saved register on a colder path, where leaving that save its own
slot would make the hot path subtract and add the frame around the push.
A slot whose color the push cannot hold leaves coloring and is pushed all
the same, and the other members take a slot of their own: a push is worth
a few bytes of stack. Layout leaves a slot a store only where its reloads
would need a 32-bit displacement at the top of the frame where its place
by density gives them an 8-bit one, as in a large frame without a frame
pointer, which costs more bytes of code than the push saves. With
`--compact-frame` (`compact_frame` in the x86 policy) the frame keeps its
size instead: a slot that coloring shares, where the push cannot hold its
color, stays a store, and nothing is pushed if alignment padding would
still grow the frame. Since a store that
stays one needs the frame, the pushed stores are always the first ones of
the scan: the first slot that stays a store ends them.

Prologue lowering (`_set_up()` in x86/prologue_epilogue.py) pushes in place
of the stores, the push defining the slot's contents as the store did, and
subtracts what is left of the frame after the last push, with a LEA where
a flags value lives across that point. The epilogues are unchanged: their
ADD releases the pushed slots with the rest. `--no-prologue-spill-pushes`
keeps the stores.

LLVM's frame lowering does not do this; its prologue allocates the whole
frame before any spill, and its spill slots are only ever stored by
`mov`.

### Shrink-wrapping

Register allocation must first leave the frame-free paths free of preservation
copies. Copying an incoming argument to a callee-saved register at entry forces
an entry spill and a restore at a shared return, even if only a guarded slow
path needs the argument across a call. The allocator preserves values at
actual register conflicts and carries their current SSA representatives
across blocks (`doc/regalloc.md`). Its edge reconciliation keeps the caller's register
value on the fast path and restores it on the slow path before their join.
The existing frame-user analysis can consequently move both the callee-save
push and allocation of local stack objects together.

The [shared frame decision](regalloc_spills.md#frame-placement-after-allocation)
uses the blocks collected by `save_point()` in
`x86/frame.py`. They include blocks taking
`FrameSetup`'s state, which stack accesses and calls do, and those
addressing a stack object. The pass sets the frame up at the top of their
nearest common dominator instead of the entry, as LLVM's ShrinkWrap does,
when that block

- lies outside every loop: a dominator inside one moves out, to the
  immediate dominator of the loop's header, so that the frame is not set up
  once per iteration;
- runs less often than the entry, going by the static block frequencies;
- and every edge leaving the blocks it dominates, other than to the ABI
  exit, is a plain jump, which critical edge splitting provides.

The teardown then goes before the returns and tail calls of the blocks the
setup dominates, and on each edge from them to a block that paths without a
frame reach as well. Such a block gets the stack pointer as a block
argument, since RSP holds a different SSA value on each kind of path; the
update is Braun et al.'s simple SSA construction, over that one variable,
which leaves no argument where every edge brings the same value. The
predecessor walk uses an explicit stack and exposes a join argument before
visiting its incoming edges so a loop backedge can refer to it. The base
case of a recursion, `n < 2` in fib, then returns without touching the
stack.

A frame pointer moves with the frame: the save point pushes the record
first and copies RSP into RBP, and every teardown pops it last. Outside
the blocks the setup dominates RBP holds the caller's value or the value a
teardown popped, a second variable for the same SSA update, so an edge
into a block that framed and frameless paths share hands on the popped
RBP. Folly's rapidhash, with `"frame-pointer"="all"`, then hashes up to 16
bytes without touching the stack, as llc's code does. Only a function
with both a frame pointer and dynamic allocations keeps the setup at the
entry (`may_shrink_wrap()`), since its teardown recovers RSP from RBP.
The frame also stays at the entry when a flags value is read outside the
block defining it, since the moved SUB or ADD could clobber it on the way.
Split edge blocks can forward state without having a state argument. In that
case setup retains its original readiness input, while its block anchors its
execution. Teardown edges must carry state so the restored state can be threaded.

LLVM's [ShrinkWrap](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/ShrinkWrap.cpp)
likewise treats uses and definitions of callee-saved registers, frame indices,
and relevant stack accesses as requiring a frame. Its save point dominates
these instructions and its restore point postdominates them, subject to loop
and frequency constraints. It can split a shared restore block to separate
paths that need a frame from paths that do not.
[PrologEpilogInserter](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/PrologEpilogInserter.cpp)
uses those points for callee-save spills/restores and prologue/epilogue insertion.
Here callee-saved values are explicit SSA inputs; allocation first places
their stores and reloads, and frame lowering can restore on multiple region
exits. Neither scheme can ignore an argument copy that already overwrites a
callee-saved register at entry.

Lifetime markers emit no code and let stack objects share storage
(doc/x86_stack_coloring.md). `llvm.invariant.start`
gives an ARBITRARY pointer, and `llvm.invariant.end` is discarded.

### Unreachable

`unreachable` selects to a terminator without edges that emits nothing
(`UNREACHABLE` of x86/trap.py), as in llc. Nearly all of them follow a call
that does not return, where an instruction would be two dead bytes. Behind
`llvm.trap` it is `TRAP`, `ud2`: `llvm.trap` is only accepted when its state
result directly feeds `unreachable`, which provides the instruction. Pure
operations may intervene in the unscheduled operation list. With
`--trap-unreachable` every `unreachable` is a `ud2`, as with llc's option of
that name; a program that gets there all the same then faults, where it
otherwise runs on into whatever comes next. Functions with unwind tables have
variants that keep the caller's values alive (doc/x86_unwind.md, "Keeping
the caller's values recoverable").

What follows such a call, with no instruction in between, may be another
block, a landing pad, another function or the end of the section, and the
call's return address is an address there. That is fine for everything that
asks about the call:

- An unwinder looks up the frame description, its row and the call site with
  the return address minus one, which is in the call (`_Unwind_GetIPInfo()`;
  only signal frames use the address itself). Debuggers and profilers do the
  same for every frame but the innermost. A row that begins at the return
  address, as that of the next block, does not apply yet.
- The range of the call site ends at the return address and does not include
  it, so it may be empty space or the landing pad itself that begins there.
- A tool that looks up the return address itself, as `backtrace_symbols()`
  of glibc does, names the next function. It does so for llc's code as well;
  `--trap-unreachable` avoids it.

A block that holds nothing but `unreachable` is an empty block: a jump to it
goes to whatever comes next, and falling into it runs on there. A function
that holds nothing else is empty, as with llc on ELF:

- Its symbol has size 0 and the address of what comes next in the section,
  usually the next function. The two compare equal although LLVM takes
  distinct functions to have distinct addresses, which can only be seen by a
  program that compares them, and a symbolizer may name either of them.
- Calling it runs the next function with whatever is in the argument
  registers, and that one returns to the caller. With one section per
  function the next function is the linker's choice; at the end of a section
  it may be padding or data. All of this is undefined behavior in the source
  program, so no correct program gets there. `--trap-unreachable` makes it a
  fault, and gives every function an address of its own.
- It has no frame description, which llc does emit. With one, two
  descriptions begin at the same address, and LLD keeps only the first in the
  table the unwinder searches: that of the empty function, with no address in
  it. An exception thrown through the next function then ends in
  `terminate`. No address is in an empty function, so nothing can miss its
  description.

Mach-O follows llc's other default: `ud2`, except directly behind a call that
does not return (`TrapUnreachable` with `NoTrapAfterNoreturn` in LLVM). With
`.subsections_via_symbols` the linker moves functions one by one, so none may
be empty.

## Not supported

Raises: operand bundles (except on the intrinsics that select to nothing,
such as `llvm.assume`), unhandled intrinsics, invokes of intrinsics, structs
other than those of scalars that exception handling and the overflow
intrinsics pass around, volatile
memory intrinsics,
`i1` stores, atomic floating-point loads and stores,
integers wider than 64 bits in the calling convention, more than one return
value, address spaces other than 0 and the segments' 256 to 258 for
`PtrAdd`, and data layouts other than 64-bit little-endian. `scripts/backend_inventory.py` measures what the
benchmarks run into.


### Products and sums that may be contracted

With FMA, an `fmul` and the `fadd` or `fsub` that reads it become one `g.fma`
where both carry `contract` (`isel/contraction.py`), as clang's
`-ffp-contract=fast` and `-Ofast` mark them. LLVM does the same, but also for
sums that a loop carries, and that is slower on many CPUs: in
`sum += a[i] * b[i]` each iteration then waits for the fused operation of the
one before, not for an addition. The rule therefore compares the recurrences
with and without the fusion by the latencies of the CPU the function is tuned
for. They come from LLVM's scheduling models (`FLOAT_LATENCIES` in
`x86/gen/features.py`, for `WriteFAdd`, `WriteFMul` and `WriteFMA`):

| Tuned for | Addition | Fused | A carried sum |
|---|---|---|---|
| Haswell, Broadwell, Zen 1 and 2 | 3 | 5 | stays apart |
| Zen 3 to 5, Alder Lake, Sapphire Rapids | 3 | 4 | stays apart |
| Skylake, Ice Lake | 4 | 4 | is fused |

The model is LLVM's: it has Zen 5 like Zen 4, whose addition takes 3 cycles;
on Zen 5 an addition can take 2, which only widens the difference.

Code built with `-march=haswell` and no `-mtune` counts as tuned for Haswell
and keeps such a sum apart. That is also the safe choice for what such code
usually runs on: newer Zen gains by it, and on Skylake, where both take
4 cycles, the chain is as long either way and the loop has one more operation
per product. Fusing there would cost Zen the difference in every iteration.

With many accumulators the chains no longer limit a loop, the ports do, and
fusing saves operations; the rule does not consider that (TODO.md, "Carried
sums with many accumulators"). Functions optimized for size fuse everything.

### Chains of sums as trees

`balance_sums()` (`isel/sum_trees.py`) runs after the lowering fixpoint, once
products are fused. A loop with four accumulators ends in
`((s0 + s1) + s2) + s3`, three additions one after the other; as
`(s0 + s1) + (s2 + s3)` two are. LLVM does this in its MachineCombiner, on
selected instructions that carry the fast-math flags. Here generic MIR is the
place: the flags do not go beyond it, a fused operation is one operand and
cannot be taken apart, and the latencies it needs are those that decide the
fusion. It does not see the schedule. It sees the ports only as a bound: the
cycles the pipes of the tuning CPU need for the additions, multiplications
and fused operations of a block, at least, taken from the resources of the
`WriteFAdd`, `WriteFMul` and `WriteFMA` records of its scheduling model
(`FLOAT_PORTS`). A recurrence no longer than that does not limit the loop,
and its chain stays. Haswell adds on one pipe, Zen 4 on two, and their
multiplications share two; on Zen 4 a fused operation holds its pipe for
two cycles. A vector counts as one operation, whatever its width.
A tree that only makes a result ready earlier is not built where as many
floating-point values are alive at once as there are registers.

Integer chains are balanced after selection (`x86/reassociation.py`), where
LEA and the folded loads are known. Functions optimized for size keep their
chains: a tree needs a register or two more and saves no instruction.

### Preselection cleanup

Before lowering floating-point helpers, targets with FMA enable generic MIR
negation propagation (`isel/fma_negation.py`). Negations move through products and
lane-zero splats only when all uses of the new negated result lead to
`llvm.fmuladd` or `llvm.fma` factors or addends. Other uses retain their
original sign flip. A negation on a factor of an ordinary multiply can move to that
multiply's result, then be absorbed as the subtraction of an FMA addend:
`fmuladd(a, b, (-c) * d)` becomes `fmsub(a, b, c * d)`. The intervening
multiply still rounds at the same point; this does not combine two
multiplies into one FMA or reassociate arithmetic, which only flags allow
("Products and sums that may be contracted" below). Product flags are
preserved, and the new result negation receives no copied `nnan`/`ninf`
promises: a product can become NaN or overflow even if its input did not.

The shared FMA registry covers scalar SS/SD and packed PS/PD for both
product signs and both addend signs. Its memory forms and generated YMM
variants feed the existing load folds, tie permutations and value-flow
checker; no allocator policy changes are needed. Table generation gives
the subtract families the same default-FP-environment treatment as the
add families, without an implicit physical MXCSR operand. Constrained
intrinsics and dynamic rounding remain unsupported by this selection.
`test/x86/arith/fma_addends*.mi` covers selection and propagation, and
`cg.fma_addends.t` runs the LLVM checker for fused rounding, signed zero,
NaNs, packed lanes, memory operands and independently used signs.

After selection, unused internal block arguments are removed with their edge
operands. This eliminates transfers of unused aggregate fields, including the
selector field when a landing pad only resumes unwinding. Entry/exit arguments
and state arguments stay intact. Constant-pool cleanup examines selected
address operands, retaining folded memory references while dropping unused
sign masks absorbed by FMA.


Void invokes produce state without a data result. Normal-edge phi operands
therefore pass through unchanged; only scalar-returning invokes substitute
the selected return value. Aggregate results are expanded member by member.

Before allocation, the x86 edge-splitting pass also splits normal invoke edges
whose operands have not already moved to an edge block. This is required even
when the normal successor has just one predecessor: edge copies run before
their source terminator, so placing a phi copy directly before the invoke can
put it into a register that the call clobbers. The edge block places copies
and reloads after the invoke. Unwind edges retain their landing-pad model.

## Wide integers

The generic [wide integer pass](wide_integers.md) expands computations on
integers wider than 64 bits into i64 limbs before scalar legalization.
Selection carries each `g.join_integers` as one value per limb and resolves
`g.extract_integer` without code. The same multiple-value mapping as struct
results handles block arguments of any wide width (`scalar_parts()` in
`x86/isel/_isel_eh.py`), calls and returns. An integer wider than 128 bits
passes as llc passes it, as the i64 parts of its store size, each like an i64
argument; a result of more than three parts goes through memory, as an
aggregate that does not fit the return registers
([wide integers](wide_integers.md#calls-and-returns)).
Before vector legalization, i128/vector bitcasts bridge through two i64
lanes. Packed vectors keep the register representation across changes of
lane shape; the ordinary insert/extract rules move the two words between
general registers and XMM registers.
`g.umul_high` on i64 selects unsigned `mul`, whose RAX input and RDX output
are ordinary fixed-register constraints; its low result and EFLAGS are also
modeled. The low half a `g.mul` of the same factors computes in the same
block comes from the same instruction (`_full_product_low()`), as LLVM's
UMUL_LOHI gives both. Under BMI2 it is `mulx`, as LLVM selects UMUL_LOHI
and MULHU there: one factor in RDX, both halves in any registers, and the
flags untouched, so an `add`/`adc` chain around it keeps its carry and a
loop-invariant factor stays in RDX. Without a `g.mul` taking the low half,
LLVM's high-only pseudo `MULX64Hrr`, or `MULX64Hrm`, names one destination
twice and needs no dead register (the emitter repeats it). A 64-bit load of
either factor that only the product reads is the memory operand. Of two
register factors, one already in RDX, an argument or a call result, goes
there, as LLVM's `orderRegForMul()` puts it; the allocator does not commute
fixed-register operands. `llvm.umul.with.overflow` keeps `mul`, whose OF it
reads, and signed products keep `imul`. The generator lists `MULX64Hrm` in
`LOAD_ONLY`: LLVM guesses side effects for this pattern-less pseudo, but it
only loads. The links of carry chains, `g.add_carry` and `g.sub_borrow`, are
`add`/`adc` and `sub`/`sbb` with the carry in CF from one link to the next,
or `setb` and `bt $0` where it leaves the chain
([carry chains](wide_integers.md#carry-chains)).

`lower_x86_mir` expands i128 signed and unsigned division/remainder to
`__divti3`, `__udivti3`, `__modti3` and `__umodti3`. The call inherits the
original state input and replaces its state output, including when the data
result is unused. Quotient and remainder currently use separate helper calls.
The native scalar division-sharing rule does not apply to these calls.

Conversions between i128 and float, double or `x86_fp80` also use compiler
runtime helpers: `__floattisf`, `__floattidf` and `__floattixf` for signed
inputs, `__floatuntisf` and so on for unsigned ones, and `__fixsfti`,
`__fixdfti`, `__fixxfti` or `__fixunssfti` and so on in the other direction.
Direct conversion to the
requested floating-point format avoids double rounding through an intermediate
double. These pure conversions use an arbitrary input state, like `frem`;
the returned data orders consumers. The runtime must supply these symbols,
as libgcc or compiler-rt does. Their implementations are documented in
compiler-rt's [division helper](https://github.com/llvm/llvm-project/blob/main/compiler-rt/lib/builtins/divti3.c),
[integer-to-float helper](https://github.com/llvm/llvm-project/blob/main/compiler-rt/lib/builtins/floattisf.c),
and [float-to-integer helper](https://github.com/llvm/llvm-project/blob/main/compiler-rt/lib/builtins/fixunsdfti.c).
Other floating-point formats still require ABI and conversion support.

The SysV convention passes i128 in two consecutive available general
registers, low first, or in one 16-byte-aligned stack area. If only one
register remains, neither word uses it and a later scalar argument may use
that register. Stack alignment can leave gaps, so `va_start`'s overflow
pointer follows the largest occupied stack offset, not the number of stack
words. Returns use RAX for the low word and RDX for the high word. The
classification follows LLVM's `CC_X86_64_I128` in
[X86CallingConv.cpp](https://llvm.org/doxygen/X86CallingConv_8cpp_source.html).

Nonstandard widths i65..i127 also use low/high i64 words, but assign each
argument word independently to the next general register or eight-byte stack
slot. They can straddle the last register and the stack and do not use i128's
sixteen-byte stack alignment or register rollback. Returns use RAX and RDX.
Upper bits of the final word are unspecified at a call boundary; generic
wide legalization masks them before computations that can observe them.
Non-atomic i65..i128 memory accesses use their exact byte size. The generic
wide pass splits a partial high word into power-of-two accesses, so selection
only sees native byte, word, dword and qword loads/stores.

ABI planning leaves these multiple-word boundaries for selection, which
expands incoming and outgoing arguments using the original logical signature.
The source declaration and call signatures remain i128 in standalone MIR.
Tail calls with i128 arguments currently use ordinary calls; they need a
separate eligibility check for outgoing stack placement. Wide atomic memory
accesses and variadic retrieval of i128 remain unsupported. An i128 member of
a struct or array passes as two independent words, which may straddle the
registers and the stack, unlike an i128 argument; wider ones are refused.

## Explicit special calls

Generic MIR distinguishes ordinary, builtin and inline-assembly calls before
selection. ABI planning considers ordinary calls; intrinsic selection reads
`BuiltinCallProperties.callee_name`, and inline-assembly selection reads its
text, constraints and flags from `InlineAsmCallProperties`. Argument readers
use `g.call_arguments` rather than assuming a callee precedes the arguments.
Aggregate-result handling recognizes all three nonterminating call kinds.
Unsupported branching intrinsic and assembly forms receive explicit diagnostics.

Scalar FP selects under an FP comparison keep their value bits in XMM even
when the comparison and result use different precisions. A double mask's
low dword already selects a float; a float mask is duplicated to cover the
low qword before selecting a double. Predicate availability still controls
the SSE/AVX fallback; scalar min/max folding still requires matching arms.

### Equality conjunctions

The x86 rewrite registry opts into `R_EQUALITY_CONJUNCTION`: an equality
and an equal-width integer zero test become one zero test of the equality's
XOR joined with the integer by OR. A subset test `(x & m) == x` gives
`x & ~m` instead of `(x & m) ^ x`: one `andn` with BMI, whose memory
form folds a reload of x. Where the AND has other users or x is a
constant, the XOR stays: the AND is computed anyway, and a constant x
would need a register for `andn`. Integral pointers use their layout width;
non-integral pointers and mismatched widths retain their comparisons. The
word operations let selection use their zero flag and fold a memory operand
without materializing both booleans. The comparisons are in the block of
the operation that joins them and wait for the same calls of it, those
whose results or states they read: the rewrite does not carry the word
operands of one comparison across a call that only the other one waits
for, where a bit used to cross it. For a short-circuit select, freeze the
term belonging to its conditional comparison before evaluating it
unconditionally, preserving the select's poison suppression.

### Recovering masked whole-word updates

After free-width demotion, `R_WIDEN_MASKED_RMW` restores a zero-extended
masked narrow load to the width written immediately back to the same address.
The single-use value chain and sole load-to-store state edge prove that no
intervening effect can change the bytes. The store proves that the wider
access lies within writable storage; the mask discards the added bits.
Neither access may be volatile or atomic. The rule keeps the load at its
original state position and alignment, allowing ordinary RMW selection to
contract the whole-word load, AND and store. It runs after the narrowing
fixpoint so that narrowing cannot immediately hide the recovered idiom.

### Truncated machine-word fields

`R_TRUNCATED_FIELD` exposes a dword truncated from a shifted qword as a
contiguous qword mask after free-width demotion. This is
`combine.bitfield.extract`: the shift has one user and the field lies wholly
inside its source. x86 opts in only with BMI and fast-BEXTR tuning, and only
in a call-free loop nest, retaining the selector's existing control-word
hoisting cost gate. A competing destructive low-word mask must justify the
untied result: a shift followed by a free truncation alone retains its
single instruction instead of acquiring a control register. The selector encodes the start in the low control byte
and the length in the next byte; arithmetic shifts are also valid when the
truncated field contains no replicated sign bits. Extension analysis records
BEXTR's zeroed upper bits for constant controls, including lengths clamped
at the end of the source and out-of-range starts returning zero. This avoids
a redundant zero-extending move after a narrow field extraction.

### Indexed pointers needed only at loop exits

A local load can open a shared `PtrAdd` root when its invariant base already
stays live across iterations and every materializing use is an edge leaving
the loop. Other local loads may share the address. Placement can then delay
materializing the sum until an exit, while the loop's loads use the base and
index directly. `_fold_loop_exit_address()` retains constant pointer updates,
local register consumers, bases defined in the loop block and pointers passed
through a backedge. A bounded local index walk must reach a genuinely updated
loop argument; invariant sums retain their single materialized address. Those cases can require the old and updated pointers to
remain live together, so the ordinary protected-address policy still applies.

## Signed zeros in minnum and maxnum

Without `nsz`, ordering negative zero below positive zero would require
the extra compare, logical operation and blend of `maximum` on ordinary
library calls. Defer that change while llc also leaves the zeros unordered
(LLVM issue 174730). Our tie chooses the second operand, llc the first.
On AVX-512DQ consider VRANGEPS and VRANGESD if this is reopened.

## Scaled carry constants

A general upper-dword CMOV for a scaled carry can keep a constant live
and add a callee save. The tradeoff depends on reuse and loop placement.
Avoid an unconditional rule or a test for a particular limb count.
See the scaled carry trial in doc/benchmark_log.md.
