# MIR text syntax

The `.mi` format is llparse's textual MIR. A complete file has target
triple/layout declarations, imports, then zero or more functions:

```text
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
g = import generic
x = import x86
func @abs {
  attributes "target-cpu"="haswell"
^entry(%0:state, %x:i32[x.rdi]):
  %zero:i32 = g.iconst [0]
  g.return
  > ^exit %0, %zero
^exit(%1:state, %2:i32[x.rax]):
}
```

Target declarations are mandatory, nonempty, and file-scoped. Imports follow
them and precede every function that uses them: `print_file()` puts them all
first, while `cg_test.py`, which writes functions as it finishes them, imports
a dialect right before the first function that needs it. Besides the
generic dialect, a file uses the dialect of its target; `g` is the canonical
alias of the generic dialect, and the target's comes with it (`x` for x86).
Files import only dialects they use, generic first. Aliases are file-scoped,
unique, and may bind only `generic` or the target's dialect. The parse, print
and verify contexts carry the target's `TargetDialect`
(`mir/target_dialect.py`), which spells its registers, register classes and
named constants; the generic layers name no target. Older spellings, such as
uppercase registers or `$CC.SIGN`, are named with their replacement only by
the target that had them, x86.
A dialect operation, register, or symbolic constant requires its dialect to be
imported. Unknown dialects, duplicate aliases, undeclared aliases, and old
unqualified spellings are errors with source line numbers.

A file is one module (`MIModule`), and the module's data comes after the
target declarations, when there is any: a `data {` line, LLVM text, and a
line holding only `}`. A file written function by function, as the driver
writes one, may have more such blocks before later functions, each holding
what that function needs past the earlier ones; together they are one
module. The LLVM text holds what a module
would hold without its function definitions: module asm, identified types,
comdats, global variables with their initializers, aliases, declarations
of the functions the code refers to, attribute groups and module flags,
without metadata attachments. The LLVM parser reads it as it is, apart from
accepting a `declare` with local linkage, which is how the data names a
function that the file defines in MIR. A global of the data is the object
that `g.global`, `g.thread_local` and the constants of every function in the
file refer to, so `g.global` names just the symbol, and the linkage,
visibility, dso_local, TLS mode and the rest come from the data. Only a
symbol that the data does not hold carries those as attributes. The printer
writes the data the functions refer to, closed over initializers, and the
symbols that their constant-pool names step around
(`mir/module_data.py`, doc/mir_self_contained.md):

```text
data {
%struct.S = type { i32, ptr }
@table = private unnamed_addr constant [1 x ptr] [ptr @callee]
declare void @callee(i32 signext)
}
```

Functions begin `func @name {`. Global names use LLVM quoting, for example
`@"name with spaces"`. SSA values use `%name`; unnamed values use `%0`, `%1`,
and so on in definition order, including state values. Block labels begin with
`^` and end in a colon. Blocks are not individually braced: a block ends at
the next label or the function's closing brace. Operations are indented two
spaces under labels. Edges use `> ^destination arguments`. Empty functions
have no block labels or operations: `func @empty { }` (normally printed over
multiple lines).

A function that is not `scheduled` holds the operations of a block in no
order that means anything, and a dump does not show the lists: it shows
every operation behind what it reads, the effects along their state chain
and a computation in front of its first reader (mir/definition_order.py),
and numbers the unnamed values in that order. The text reads from top to
bottom whatever a pass did to the lists, and reading it back and printing
it again gives the same text. A file may still write a use in front of its
definition; the parser takes the lists as written. A `scheduled` function
is shown as its lists are, which is its schedule.

Two entries before the first block carry what MIR keeps of the function's
LLVM definition, each LLVM text up to the end of its line: `attributes`
with the function attributes its policy and the generic passes read
(`policy_attribute()`: `POLICY_ATTRIBUTES` and `no-builtin-NAME`), and
`personality` with its personality, a typed constant that names a global of
the data. The policy follows from them, the triple and the module flags:

```text
func @f {
  attributes "target-cpu"="haswell" "frame-pointer"="all" uwtable
  personality ptr @__gxx_personality_v0
```

Two more entries carry what MIR holds besides its graph and the data:
`type_infos [@_ZTIi, null]` gives a
selected function's exception table its type infos by type ID, the
personality being that of the `personality` entry; and `constant_pool {`,
LLVM text, and a line holding only `}` define the function's own
read-only constants, which `g.global` names like globals of the data. There
is no other context: MIR keeps no fact that is not one of these entries,
the graph, or the module's data (doc/mir_self_contained.md). What an
argument is known to be, such as `noundef`, is an attribute of its
parameter in the function's declaration in the data, as in LLVM.

`profile entry=100 cold=1` says how often a profile saw the function
entered and up to which count its module calls code cold, from which the
blocks' coldness follows (doc/cold_code.md). A function all of whose blocks
are cold has the keyword `cold` after its name, besides `profiled` (the
profile entered it), `never_entered` (it has a profile entry count of 0)
and `hot_entry` (very often).

`debug !12 variables [!20, !21] inlined [!30] called [!40]` names the
function's `DISubprogram`, the `DILocalVariable`s its debug records named,
the subprograms inlined into it and the declared ones it calls, each list
left out when empty, nodes of the module's data, which then also holds `!llvm.dbg.cu`, every node it and the
functions' entries reach, and the `!dbg` attachments of its globals
(doc/debug_info.md). `!` is a token of its own for these references.

`block_addresses ["9", "loop"]` lists the labels of the function's blocks
that a `blockaddress` names, and `block_address="9"` after a block's
arguments marks the block an indirect branch lands in for one of them
(doc/x86_isel.md). `irr_loop_weight=300` after them, last of the block's
attributes, is a profile's count of entries into the block as a header of
an irreducible loop, from LLVM's `!irr_loop` (analysis/README.md).

`pseudo_probes=("11 2 0 0", "22 1 0 0 @ 11:3")` after a block's arguments are
the pseudo probes that count it, each as the `.pseudoprobe` directive spells
it: GUID, index, kind and attributes, then the inline stack. A call has its
own as `pseudo_probe="11 3 2 0"` among its attributes (doc/pseudo_probes.md).

`landing_pad` after a block's arguments marks where the unwinder lands
when the invoke ending the only predecessor throws, and what the
`landingpad` it stands for catches follows in parentheses, the type infos
by their symbols: `landing_pad(cleanup, catch @_ZTIi, catch null, filter
[@_ZTIc])`. The block's arguments are the unwinder's: in generic MIR the
state and the exception value, `^lpad.pad(%8:state, %9:llvm<{ ptr, i32 }>)
landing_pad(cleanup):`, after instruction selection those of a fixed
register. The invoke's edge passes them ARBITRARY values (doc/isel.md,
doc/x86_isel.md). There is no `landingpad` operation.

```text
  type_infos [@_ZTIc, null]
  constant_pool {
    @const.f.f64.4010000000000000 = private unnamed_addr constant double 4.000000e+00, align 8
  }
```

MIR comments start with `//` and run to the end of the line, except inside
quoted strings. `#` is not comment syntax.

Operations use an imported alias and a dialect spelling: `g.iconst`,
`g.select`, or `x.CMOV32rr`. Generic operation names are stored directly in each `OperationName`; the table
below lists their canonical spellings. It includes generic helpers defined in
`mir/`, LLVM-style operations in `isel/generic_ops.py`, and lowering-only
extensions in `isel/generic_ext_ops.py`. The latter defines `add_carry`,
`sub_borrow`, `umul_high`, `smul_high`, `join_integers`, `extract_integer`,
`zext_in_reg`, `sext_in_reg`, `bit_test`, `jump_table`, the prepared
byte-GEP `ptr_add`, and the base/index/scale `gather` form, and `fma` with
three same-type floating-point operands and a result of that type. On `fma`, the optional
boolean `negate_product` and `negate_addend` fields set the signs before
the single rounding, and `flags` holds fast-math flags.
They share the same `generic` dialect, aliases and property syntax; there is
no separate extension dialect or import directive.

| Generic operation |
|---|---|
| `g.add` |
| `g.add_carry` |
| `g.addr_space_cast` |
| `g.alloca` |
| `g.and` |
| `g.arbitrary` |
| `g.ashr` |
| `g.atomic_cmp_xchg` |
| `g.atomic_rmw` |
| `g.bit_test` |
| `g.bitcast` |
| `g.br` |
| `g.bswap` |
| `g.call` |
| `g.call_br` |
| `g.catch_pad` |
| `g.catch_ret` |
| `g.catch_switch` |
| `g.cleanup_pad` |
| `g.cleanup_ret` |
| `g.constant` |
| `g.dbg_record [kind="dbg_value"]` |
| `g.extract_element` |
| `g.extract_integer` |
| `g.extract_value` |
| `g.fadd` |
| `g.fcmp` |
| `g.fconst` |
| `g.fdiv` |
| `g.fence` |
| `g.fma` |
| `g.fmul` |
| `g.fneg` |
| `g.fpext` |
| `g.fptosi` |
| `g.fptoui` |
| `g.fptrunc` |
| `g.frame_setup` |
| `g.freeze` |
| `g.frem` |
| `g.fsub` |
| `g.gep` |
| `g.global` |
| `g.icmp` |
| `g.iconst` |
| `g.indirect_br` |
| `g.inline_asm` |
| `g.insert_element` |
| `g.insert_value` |
| `g.inttoptr` |
| `g.invoke` |
| `g.join_integers` |
| `g.jump_table` |
| `g.load` |
| `g.lshr` |
| `g.metadata_as_value` |
| `g.mul` |
| `g.or` |
| `g.poison` |
| `g.ptr_add` |
| `g.ptrtoaddr` |
| `g.ptrtoint` |
| `g.resume` |
| `g.return` |
| `g.sdiv` |
| `g.select` |
| `g.sext` |
| `g.sext_in_reg` |
| `g.shl` |
| `g.shuffle_vector` |
| `g.sitofp` |
| `g.srem` |
| `g.state_join` |
| `g.store` |
| `g.sub` |
| `g.sub_borrow` |
| `g.switch` |
| `g.thread_local` |
| `g.trunc` |
| `g.udiv` |
| `g.umul_high` |
| `g.smul_high` |
| `g.uitofp` |
| `g.undef` |
| `g.unreachable` |
| `g.urem` |
| `g.va_arg` |
| `g.xor` |
| `g.zext` |
| `g.zext_in_reg` |

Register constraints in type positions omit the sigil. Their grammar is a
qualified register class or register, followed by an optional subregister type
parameter, then an optional assigned-register bracket:

- class only: `x.gr64`
- class plus subregister: `x.gr64<sub_32bit>`
- class plus assigned register: `x.gr64[x.rax]`
- class, subregister, and assigned register: `x.gr64<sub_32bit>[x.rax]`
- fixed register alone: `x.rdi`
- fixed register plus subregister: `x.rdi<sub_32bit>`
- operand class read through the register of a larger class around it:
  `x.vr128<in x.vr256>`
- early-clobber result, after any subregister and before an assigned
  register: `x.gr64<sub_32bit><early_clobber>[x.rax]` or
  `x.rdx<early_clobber>` for a fixed result.

An early-clobber register result is written
before its instruction reads its operands, so its register shares no unit
with any of their registers but a tied one's (doc/mir_verify.md).

The `<in>` form is for operands only (`RegisterClassOperand.outer_class`):
the value is of the first class and gets a register of it, but the
instruction reads the register of the second class that contains that
register, its other bits undefined, as a YMM blend takes lane 0 of the
YMM register around an XMM value. Emission prints the outer register.

A result of a subregister class or with a subregister index
(`x.gr64<sub_32bit>`) is a value of just those bits. The model itself gives
the rest of the allocated register no meaning, and nothing carries it in
another value. Some operations are known to clear it: every x86 32-bit write
zeroes the upper half, and selection uses that to drop a `zext` (for example
`x86/isel/__init__.py`, "A 32-bit register write zero-extends"). That
knowledge belongs to the operation, deduced from its name, and does not hold
for operations in general: an 8- or 16-bit write keeps the old upper bits in
hardware, and the model does not say so. There is no way yet to express that
an instruction preserves them. `SETCC32r` (`x86/setcc.py`) works around this
with a full-width result tied to a pre-zeroed input; see TODO.md, "Preserved
bits".

Generic value types tell LLVM's types from the carriers that scalar
legalization assigns. `llvm<...>` holds an unlegalized LLVM type in LLVM
syntax, such as `llvm<i32>`, `llvm<ptr>`, `llvm<double>`, `llvm<<4 x i32>>` or
`llvm<%Pair>`; a function or `target(...)` type, which the MIR scanner cannot
read, is quoted: `llvm<"i32 (i64)">`. A carrier is an integer type with its
source type in angle brackets: `i32<i5>`, `i64<ptr>`. A carrier of its own
width is written without them, so a bare `i32` means `i32<i32>`. The parser
also reads non-integer LLVM types without `llvm<...>`, since nothing else can
be meant by them, but the printer always marks them.

An operand constraint has the ordinary value-annotation colon before that
form, such as `%1:x.gr64<sub_32bit>`. A fixed-register operand is `%1:x.rdi`.
The generic typed-value form can also carry a fixed register and subregister in
its register bracket: `i32[x.rdi<sub_32bit>]`. Generic MIR has no register
classes; its typed-value subregister case is the only subregister form there.
The order is always `<subregister>` before `[assigned-register]`. Subregister
indices are unqualified type parameters.

Register classes use a mechanical spelling derived from generated class names:
lowercase the class name and prefix `x.`. The registry checks that this mapping
is injective. Old names such as `GR64` fail with the qualified replacement.
Physical-register operands use lowercase `$x.rdi`, `$x.rsp`, and `$x.eflags`.
Segment values are `$x.segment.fs`. Generic symbolic values use `$g.<name>` for
predicates and `$x.<name>` for x86 condition codes. Other enum kinds keep a kind
qualifier because their spellings can collide or are clearer by category, for example
`$g.ordering.sequentially_consistent` and `$g.tail_call.none`. Qualified
predicate and condition-code forms are accepted as aliases, but the printer
emits the unqualified canonical spelling. A generic attribute with no value is
`null`; a bare `none` produces a hint to use `null`.

Operation attributes follow the operation name in brackets, ahead of the
operands, in both dialects. Generic attributes are `name=value` pairs in sorted
order, as in `g.load [align=4] %address, %0`. An attribute is left out where a
missing one reads the same: `null` and `false`, and the defaults that
`DEFAULT_ATTRIBUTES` in `isel/generic_ops.py` lists, such as `align=0`
(unknown), `calling_convention=0`, `tail_kind=$g.tail_call.none` and empty
`bundles` or `argument_attributes`; the parser still accepts them written out.
Calls use typed `CallProperties` fields (and the builtin/assembly subclasses),
with the same named `name=value` spelling. Undeclared call fields are rejected.
A call's `num_arguments` prints only when operand bundles follow its
arguments; otherwise every operand but the callee and the state is one, and
the parser counts them. An operation made from an LLVM instruction of another
kind, such as a `g.mul` split off a GEP, does not show that instruction's
attributes. Type-valued attributes use the value type spelling:
`g.call [function_type=llvm<"i32 (i64)">]`, `g.gep [source_element_type=llvm<i32>]`.
A record is written as its class and named fields, as `Attribute(name="nonnull")`
in call attributes. LLVM's alias metadata on loads and stores uses one,
`tbaa=TBAATag(access=2, chain=(2, 3, 0), path=((7, 4), (2, 0), (3, 0), (0, 0)))`,
and tuples of (scope, domain) pairs, `alias_scopes=((9, 10))
noalias_scopes=((12, 10))`; the numbers are the metadata's `!N`
(doc/mir_self_contained.md).

`bits` is the width an operation computes in, which scalar legalization
sets. It prints only where the types do not imply it: a missing width means
the logical width of the result, or for `g.icmp` that of its operands, so
`%s:i32<i8> = g.add [bits=32] %a, %b` is an `i8` addition promoted to 32 bits
and `%s:i32<i8> = g.add %a, %b` one done in 8. `memory_bits`, the width a
load or store accesses, follows the same rule with the loaded or stored
value's width. An extending integer load specifies the narrower memory
width and either `extension=$g.extension.sign` or
`extension=$g.extension.zero`. For example, a result typed `i64` with
`g.load [memory_bits=32, extension=$g.extension.sign]` reads four bytes.

Constants and globals put their payload first and without a key:
`g.iconst [-7]`, `g.fconst [0x1.8p+0]`, and `g.global [@name]`, with the pointer type spelled out only
when it is not `ptr` (`g.global [ptr addrspace(1) @name]`) and any symbol
attributes after it (`g.global [@name, dso_local=true]`); `g.thread_local`
is written the same way, plus the TLS model the IR declares where it is not
general dynamic (`g.thread_local [@x, tls=$g.tls.initial_exec]`).
Integers are always `g.iconst` and floating-point values `g.fconst`, undef
and poison `g.undef` and `g.poison`; `g.constant` holds the other constants
in LLVM syntax, `g.constant [constant="<2 x i32> <i32 1, i32 2>"]`, and
rejects one of those.

A `g.fconst` value is exact in the format of its `llvm<...>` result type and
prints as a C style hexadecimal literal: `0x1.8p+0`, `-0x0p+0`, `0x1p-1074`.
Special values are `inf`, `qnan`, `nan(0x5)` for a quiet NaN with payload 5,
and `snan(0x1)` for a signaling one, each with an optional sign. Where no
value spells the encoding, as for a non-canonical `x86_fp80` or any
`ppc_fp128`, the encoding prints in hexadecimal instead (`0x3fff0000000000000000`),
which the parser tells from a value by its missing point and exponent. The
parser also reads decimal values such as `1.5`; a constant that does not fit
its format is an error.
x86 properties are bare values in the order of the opcode's properties fields,
which are LLVM's operand names and would add little as keys:
`x.MOV32rm [(#1,#2,4)] %0:state, %1:x.gr64, %2:x.gr64`,
`x.CMOV32rr [$x.sign] %10:x.eflags, ...`, or `x.MOV32ri [42]`. An opcode
without properties has no brackets. The old `|` between x86 properties and
operands is an error with a hint.

A block with several outgoing edges may record their probabilities in
`MIBlockProperties`. For compatibility, they print last in its terminator's
brackets in both dialects: `g.br [probabilities=(0x30000000,
0x50000000)] %c`, `x.JCC_1 [$x.equal, probabilities=(0x7c000000,
0x04000000)] %f:x.eflags`, and an x86 opcode without other properties gets
brackets for them alone. There is one numerator over 2^31 per outgoing edge,
in edge order, as LLVM's MIR prints successor probabilities; the verifier
checks the count and that they sum to 1 within rounding. A block without
them gets a structural estimate (doc/branch_probability.md). A `g.select`
may separately carry a `probabilities` attribute for the branch its condition
would produce; lowering transfers that estimate to the new branch's block.
`profiled=true` beside it says the probabilities are the select's own
`!prof` weights; after a terminator's probabilities, `probabilities=(...),
profiled=true`, it says the same of the branch, or of the branch a pass
split it from. A conditional move (`CMOV16rr`, `CMOV32rr`, `CMOV64rr`)
keeps its select's hints in the same spelling after its condition,
`x.CMOV64rr [$x.less, probabilities=(0x73333333, 0x0ccccccd),
profiled=true] ...`: the probabilities of moving in the second source (the
select's true value) and of keeping the first. These are hint fields of
the generated properties, printed by name only when set and left out of
the moves' equality (`SelectHintProperties` in `x86/operands.py`).

The `.mi` spelling is intentionally distinct from LLVM's `.mir` extension.
See [Single-pass MIR tests](mir_tests.md) for capture commands, pass selection,
and the literal-output update workflow.

Frame slot names use quotes when they contain characters outside the bare
identifier grammar. For example, `"saved-reg"` names the same slot in the
frame block, in an address, and in `contents("saved-reg")`.
Bytes outside UTF-8 use hexadecimal escapes such as `\FF`.
Frame slots can carry `does_not_escape=true`, `lifetime_scoped=true`, and
`model=direct` or `model=ssa` guarantees after their size and alignment.
`lifetime_scoped` records whole-object lifetime regions checked against explicit
pointer uses. It is independent of address escape and contents SSA.
See [stack coloring](stack_coloring.md) for the required proof and preservation
rules. These flags describe compiler guarantees, not optimization requests.
`protected_array=1` and `protected_array=2` identify small and large arrays
for ordering in a protected frame.
`protector=true` marks the stack protector's copy of the guard, which frame
layout puts above the other locals. Frame layout's decisions follow them: `offset=N`, `pushed=REG` for the slot
of a callee-saved register the prologue pushes, and `pushed_store=true` for a
slot whose store the frame setup pushes ([x86 isel](x86_isel.md), "Pushing
stores at the frame setup").

Integer-pair and carry operations are defined in `isel/generic_ext_ops.py`.
Integer pairs use `%pair:llvm<i128> = g.join_integers %low, %high`, with i64
operands in low-to-high order. `g.extract_integer [indices=(0)] %pair` returns the low i64 word;
index 1 returns the high word. `g.umul_high %a, %b` returns the upper half
of the unsigned product at its operands' width; x86 and AArch64 select
i64. `g.smul_high` is the same for the signed product, which only AArch64
selects (`WideIntegerPolicy.signed_high`).
`%s:llvm<i64>, %c:llvm<i1> = g.add_carry %a, %b, %ci` returns `a + b + ci`
and its carry out, `g.sub_borrow` `a - b - ci` and its borrow out.
See [wide integer legalization](wide_integers.md).

## Special calls

LLVM intrinsic calls use `g.builtin_call` and a `callee_name` property:

```text
%result:llvm<i32> = g.builtin_call [callee_name="llvm.bswap.i32", function_type=llvm<"i32 (i32)">] %input
```

The operands are arguments followed by bundle inputs and optional state,
without a callee operand. `g.inline_asm_call` similarly holds the assembly in
`asm_string` and `constraints` byte properties, plus its boolean assembly
flags. A byte property is a byte string, `b"addl $$1, $0\n\tretq"`, as
Python writes one, where a plain `"..."` is a string property such as
`callee_name`: printable ASCII as it is, `\\`, `\"`, `\n`, `\r` and `\t`,
and any other byte as two hexadecimal digits, `\C3\A9`, as LLVM escapes
its strings (`quote_bytes()` in mir_parse/scan.py); text written in it
directly is UTF-8. Default false flags are omitted.
Both forms retain the shared call attributes. Their branching counterparts
are `g.builtin_call_br` and `g.inline_asm_call_br`; destinations remain CFG
edges. Ordinary `g.call` and `g.invoke` retain their callee as operand zero.
See doc/isel.md, "Call kinds and properties", for the property interfaces.

For x86 `INLINEASM`, a register entry such as `"r1"` or `"o2"` refers to
the result or operand constraint that supplies its default spelling. A
mixed-width tie can record a narrower spelling such as `"o2:32"` while
keeping its full register constraint. Readback also accepts older entries
that repeat the width of the constraint.
