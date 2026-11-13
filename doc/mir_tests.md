# Single-pass MIR tests

The complete `.mi` grammar and the canonical generic operation list live in
[MIR syntax](mir_syntax.md). Files import the generic and x86
dialects with `g = import generic` and `x = import x86`; `null` is the only
spelling for a missing attribute value.

`cg_test.py` is the driver for LLVM compilation and MIR pass tests. Its stage
list is shared by both entry points; each executed MIR pass uses the usual
verification and printing hooks. `--list-passes` lists canonical qualified
names. Unique leaf names and the old aliases `combine`, `placement`, `schedule`,
`critical-edges`, `regalloc`, and `frame` also work. Unknown names are errors for
all pass flags. `*` means every pass only in `--print-before`/`--print-after`;
numeric stop/print indexes still count executed pass invocations. For
`--run-pass` and `--start-before`/`--start-after`, an explicit name selects
the first invocation of a repeated stage. Append `@N` to select its one-based
occurrence: `x86.passes.x86_duplicate_return_blocks@2` selects the late pass.
`--list-passes` includes these suffixes; stop/print flags retain their original
name/index matching.

Standalone llparse MIR inputs use the `.mi` extension. The `.mir` extension is
reserved for LLVM MIR, so `cg_test.py` rejects it with a rename hint.

## Capture and run

Capture an input immediately before instruction selection:

```bash
cg_test.py --capture --stop-before=x86.isel.x86_select_instructions \
  test/x86/isel/pass_abs.ll -o abs.mi
cg_test.py abs.mi
```

`--run-pass=NAME[,NAME]` runs exactly that ordered list and prints MIR. There is
no implicit preparation. `--run-pass=` only parses, verifies, and reprints. With
no explicit options, the driver uses the file's RUN header. Capture before a
pass writes `// RUN: --run-pass=NAME`; capture after a pass names the next stage,
or an empty list after the final stage. Repeated stages include their `@N`
suffix in that header. Captures therefore run exactly one pass by default.
`--reparse-after=NAME[,NAME]` or `--reparse-after=all` prints the MIR
after those passes, parses it back and goes on from what it read, which
checks that MIR holds what the remaining passes need
(doc/mir_self_contained.md). `--start-before=NAME` or `--start-after=NAME`
instead runs a range; combine it
with `--stop-after=NAME` to end that range early. Without a RUN header or CLI
selection, MIR defaults to parse/verify/print. Boundaries and occurrence numbers
are never MIR. A file extension of `.mi` or a leading
`func` after `//` comments identifies MIR input. `--function` selects functions
in either format. MIR execution prints MIR, including when the stage range runs to its end.

Every MIR file the driver writes is complete: the graph, the function
entries (doc/mir_syntax.md) and the module's data hold everything the
remaining passes need. `--capture` adds only the RUN header that resumes
at the boundary. At pre-isel boundaries, the entry and exit signatures
carry ABI registers and extensions; target conventions derive callee-saved
registers, clobbers, and argument locations, so no ABI plan is serialized.

The policy is not written: it follows from the function's
`attributes` and `personality` entries (doc/mir_syntax.md), the triple, the
module flags of the data, and the driver's options, which a test passes on
its RUN line (`--early-tail-duplication=0`). A selected function's frame
pointer follows from its code, as selection decided it.

What the functions refer to in the module is the module's data, in the
file's `data` block (doc/mir_syntax.md): the function's own
declaration with the signature the ABI reads, the declarations of callees
with the ABI attributes call selection reads, the variables, the identified
types and the module flags. A function whose declaration the data lacks
gets one recovered from its entry and exit block arguments. A pool entry is
named `const.<function>.` followed by its contents, with a suffix that steps around symbols of the module, so the
data also holds the module's symbols with that prefix; no other symbol can
change a pool name.

Of the three checked-in isel captures, `call_extend` has a frame-pointer
attribute and its data block the callee declaration, and `load_gep` a
target CPU attribute.

The RUN header is driver input, separate from the parsed function; plain MIR
reprinting omits it. This is an internal testing format, not a
version-stable interchange format.

## Test format and updates

A test is one `.mi` file. Its first line holds driver options, and the expected
output follows each input function as a fenced block of comment lines:

```text
// RUN: --run-pass=x86.isel.x86_select_instructions
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
g = import generic
x = import x86
func @abs {
  ...
}
// ```output
// func @abs {
//   ...
// }
// ```
```

A header can also specify options such as `--scheduler=current`. It is parsed
as arguments, never executed as shell code. Use `--option=value` for options
with values. Explicit command-line options override header defaults; any explicit
run list or start option replaces the header's pass selection. File and output
controls belong on the command line, outside the header. Captures of multiple
functions share one header and must use the same pass selection.

### Output blocks

`mir/output_blocks.py` implements the format:

- The printed output splits into a preamble (target declarations and dialect
  imports), one part per function, and a postamble (anything after the last
  function, normally nothing). Lines between two functions stay with the first.
- A function's `// ```output` block directly follows its closing brace; only
  blank lines may come in between. Its lines are the output lines prefixed with
  `// `, or `//` alone for an empty line. Blocks are matched to functions by
  name, so a test may hold several functions
  (`test/x86/isel/pass_two_functions.mi`).
- The preamble mostly repeats the input's header, so it is not tracked by
  default. `--preamble` adds a `// ```preamble` block after the input's own
  declarations and imports; `--postamble` adds a `// ```postamble` block after
  the last function's block. Once there, a block is compared and updated
  without the option, and stays even when its part prints nothing; delete it
  to stop tracking that part.
- Since every block line is a comment, a test with blocks reads as the same
  input.

Function boundaries come from the MIR scanner, not from the text: a function
starts with `func` as the first token of a line and ends with the brace that
closes it, which must be the last token of its line. Braces, `//`, and fences
inside quoted strings, data blocks, or comments therefore cannot move a
boundary, and hand-written files need not follow the printer's layout. Files
use `\n` line endings; a carriage return is an error.

### Checking and updating

```bash
cg_test.py --check test/x86/isel/pass_abs.mi
cg_test.py --update test/x86/isel/pass_abs.mi
git diff -- test/x86/isel/pass_abs.mi
```

`--check` runs the RUN line, verifying every pass as usual, and compares each
tracked part with its block literally. For each function that differs, it
prints a unified diff whose headers name the function and the block's lines in
the test and in `FILE.mi.err`, and it exits with status 1. `FILE.mi.err` is
the file `--update` would write: moving it over the test accepts the output,
as with a prysk `.t.err`; a passing check removes a stale one. A function
without a block, a block whose function printed nothing, a block out of place
(after something other than its function), and output for a function the test
lacks are failures as well.

`--update` rewrites the blocks in place, through a temporary file and a rename,
and prints the diffs and the blocks it added or removed. It inserts a missing
block, removes blocks of functions without output and blocks out of place, and
leaves every other line byte-identical. Updating again changes nothing.
No pattern language or FileCheck matching is involved.

pytest collects every `.mi` file below `test/` that has a `// RUN:` line as one
test (`conftest.py`), and runs the check in-process, since importing the
backend costs more than a check. `scripts/test.sh` therefore runs them with the
rest of the suite: a new test is just a new `.mi` file, without a `.t`
wrapper. `.mi` files without a RUN line, such as
`test/mir/*.mi`, are inputs of other tests and are not collected. Update from
pytest with `--update-mi`; add `-s` to see what changed:

```bash
bash scripts/test.sh test/x86/isel/pass_abs.mi
bash scripts/test.sh -s --update-mi test/x86/isel/
```

`test/x86/isel/mir_single_pass.t` compares the standalone output of the
`pass_*.mi` captures, which keep their `.ll`, with the full LLVM pipeline's
selection result, which catches drift between a captured input and the
pipeline it came from. Most `.mi` tests drop their `.ll` and are inputs of
their own: they test the pass, whatever the earlier passes now produce.
`mir_driver.t` covers start options, reprinting, and the update workflow. It
never executes generated machine code. Regenerate ordinary `.t` expectations
with `prysk -i -y --shell="$(command -v bash)" test/x86/isel/mir_driver.t`.

### Analyses

An analysis has no MIR of its own to print, so `--print-analysis=NAME[,NAME]`
prints what it says about the MIR the run prints anyway: its notes go under
a block's label or after an operation, as comment lines headed by the
analysis's short name (mir/notes.py), and the MIR still parses. A `.mi` test
of an analysis therefore captures its input after the last pass it depends
on and runs no pass at all:

```text
// RUN: --run-pass= --print-analysis=x86.unwind.cfi_rows
...
//     %10:state, %11:x.rsp = x.PUSH64r %0:state, %2:x.rsp, %9:x.gr64
//     // cfi_rows: .cfi_def_cfa_offset 16
```

`ANALYSES` in cg_test.py names the analyses; each returns `Notes`, lines keyed
by the block or operation they describe. Only what can be attached to the
function's blocks and operations has a place, which keeps an analysis honest
about deriving its results from the MIR it is given. `cfi_rows.mi` in
`test/x86/frame_layout/` is the first: the call frame information the
emitter writes, read off the final MIR (doc/x86_unwind.md). The register
allocator's analyses (`regalloc.liveness`, `.pressure`, `.loops`, `.flow`
and `.state`) are dumps of this kind too, for comparing a second
implementation of the allocator with this one (doc/regalloc.md), and so
are `cfg.frequency`, `cfg.dominators` and `cfg.postdominators`: the cases
of the frequency and dominance algorithms are `.mi` tests of them.

### Tradeoffs

Inline blocks keep a test in one file, put each function's output next to its
input, and survive renames and copies together. They cost a format of their
own: function spans have to be found, which is why they come from the
scanner, and an update rewrites the test file, which is why it keeps all other
lines untouched. The sibling `.expected` file used before needed neither, and
kept the input free of output, at the price of a second file per test and of
reading the two side by side. Literal SSA names make some unrelated naming
changes visible either way.

A conventional `.t` file with inline expected MIR remains suitable when one
input exercises several commands; it uses the same driver and prysk's existing
update workflow. A RUN header is convenient for the common one-input, one-pass
test, while explicit `.t` commands cover ranges, diagnostics, and output
comparisons.

### Assembly in single-pass tests

Tests of the final assembly were prysk `.t` files: they compiled a `.ll`
to the end and compared what `grep` and `sed` left of it. Of the 92 `.t`
files, 45 checked nothing but that assembly, and 3 more checked it beside
something else; the other 44 parse, scan or simplify LLVM IR, test the
driver's command line and messages, link and run programs, or use other
tools, and stay. The assembly tests become `.mi` tests:

- **Emission is the last stage**, `x86.emit.x86_emit_function`
  (`run_named_pass()` gives it the hooks and stop points of a pass). A RUN
  line that ends in it, as `--run-pass=...,x86.emit.x86_emit_function` or
  a `--start-before`/`--start-after` range that runs to the end, prints the
  assembly of each function where it would print MIR. For `.ll` input the
  stage is where the assembly has always been written.
- **Module output from MIR input.** After the functions, the driver writes
  what it writes after the functions of an LLVM module: the exception data
  (`DW.ref`), the globals of the module's data, and the footer. The object
  format comes from the file's triple unless `--object-format` says
  otherwise, symbols are spelled from the data, and function numbers
  (`.Lfunc_endN`, `GCC_except_tableN`) are positions in the file.
- **Output blocks.** A function's block holds the assembly its emission
  wrote, its constant pool included, and the module output goes to the
  postamble, which `--postamble` asks for as it does for MIR. The driver
  notes where each part starts (`split_marked_output()`), as assembly does
  not scan as MIR.
- **Which lines.** `--asm=body`, the default for MIR input, leaves out the
  lines of a function's output that frame it, `.text`, `.globl`,
  `.p2align`, `.type` and `.size` at the start of a line and
  `.Lfunc_endN:`, and keeps labels, instructions, `.cfi_*` directives and
  the indented `.p2align` that aligns a block; module output is never
  filtered. Emission always writes the full assembly; the driver takes
  the body as a view of its collected output (`asm_body()`), before it
  compares output blocks or writes the result.
  `--asm=full`, the default for LLVM input, keeps every line. That covers
  what the `.t` files filtered: the directive filters and the per-function
  `sed` ranges become body blocks, unfiltered output becomes `--asm=full`,
  and tests that kept a few lines with `grep` or counted them check the
  whole function instead.
- **Inputs.** A test of the whole pipeline starts right after the
  transfer: `cg_test.py --capture --capture-to-end
  --stop-after=isel.llvm2mir.llvm2mir foo.ll` writes the RUN header
  `--start-before=` the next stage, which runs the rest of the pipeline;
  the options the `.t` passed go on that line. A test of emission alone
  starts from the MIR before it: `--capture --stop-before=x86.emit.x86_emit_function`
  writes `--run-pass=x86.emit.x86_emit_function`. A capture for a test of
  global data takes all of the module's globals into its data block, not
  only those the functions refer to (`--capture-data=all`).
- **One configuration per file.** A `.t` that runs an input with several
  option sets becomes one `.mi` per set, or stays where the command-line
  option itself is the point (`cg.cmov_conversion.t`,
  `cg.tail_duplication.t`).
- `--reparse-after`, `--update` and `--check` work as for MIR output.
  `test/mir/assembly_output.mi` shows the parts.

The conversions went a directory at a time, each with the suite green;
every converted test's blocks equal what its `.t` expected, or contain
every line it checked where the `.t` filtered more narrowly. Tests whose
input runs from the transfer are named `<input>_asm.mi`. What stays `.t`
runs programs, compares two runs, tests command-line options, messages
and the driver, or parses LLVM IR.

## Text conventions

Functions use braces, but blocks do not. A label such as
`^entry(%0:state, %x:i32):` starts a block; its operations and outgoing edges
are indented two spaces farther and continue to the next label or function
brace. An empty block is just its label line. The printer writes a function with no blocks as `func @empty {` followed by a
closing `}` on the next line. Constant-pool, frame, and jump-table entries
are braced.
Edges use `> ^destination %a, %b`; a destination with no parameters is just
`> ^destination`.

MIR comments start with `//` and continue to the end of the line. This also
applies to `// RUN:` driver headers and pass debug headings. The address
operand references `#0`, `#1`, and so on are not comments. A `//` inside a
quoted string is ordinary string data; old `#` comments are parse errors.

Dialect imports are file-scoped and precede the functions that use them: `g = import generic` and
`x = import x86`. Operation names are always qualified, such as `g.icmp`,
`g.return`, or `x.CMOV32rr`; only imported dialects are printed. Symbolic
constants use `$g.slt` for predicates and `$x.sign` for x86 condition codes;
colliding enum sets keep their kind, such as `$g.ordering.acquire` and
`$g.tail_call.none`. Physical-register constraints in types omit `$` (`x.rdi`,
`x.eflags`, `x.gr64[x.rax]`), while register operands and symbolic constants
keep it (`$x.rdi`, `$x.sign`). Bare `none` is rejected with a hint; use `null`
for a missing value. See
[the syntax reference](mir_syntax.md) for the complete enum and operation maps.

Register classes and subregister indices describe operand constraints. A fixed
register is `:x.rdi`; a class is `:x.gr64`, optionally followed by
`<sub_32bit>` and then `[x.rax]` for an assigned register. Thus the four class
forms are `x.gr64`, `x.gr64<sub_32bit>`, `x.gr64[x.rax]`, and
`x.gr64<sub_32bit>[x.rax]`. Fixed-register forms are `x.rdi` and
`x.rdi<sub_32bit>`. Subregister indices are unqualified type parameters. LLVM
type and constant payload strings retain LLVM syntax.

Global symbols use LLVM naming: `func @abs {`, `@callee@PLT`, and
`@"name with spaces"`. MIR and LLVM printers share `format_name`; quoted symbols
use LLVM hexadecimal byte escapes. An address displacement is separated by a
space (`@table@RIPREL +16` or `@foo -4`), so a hyphen in a symbol is unambiguous.
Generic typed LLVM literals and constant-pool definitions already use `@name`.
Stack slots and `jt(N)` are function-local IDs, not global symbols, and retain
their local syntax. Block labels and relocations retain their own syntax;
`@PLT` and `@RIPREL` remain suffixes of symbolic addresses. `@` no longer denotes subregisters.

Every complete MIR file begins with nonempty `target triple` and `target
datalayout` declarations (after any comments). The pair applies to every
function, avoiding duplicated target information in multi-function captures.
Missing, empty, or duplicate declarations are parse errors. Capture records the
effective target: the x86 defaults shown above when LLVM input omits them, or
the explicit LLVM values otherwise. The driver and asm2mir print complete files;
`print_function` and debug hooks print function fragments, while `print_file`
prints the declarations once for a sequence of functions.

SSA definitions and uses have LLVM spelling: `%x`, `%neg`, and `%"two words"`.
User names retain their spelling; unnamed values, including state values, are
numbered `%0`, `%1`, and so on in definition order across the function's blocks.
The printer assigns numbers before walking uses, so forward references do not
affect numbering. For a function that is not scheduled, the definition order is
the one the graph gives (doc/mir_syntax.md), not that of the operation lists,
so a pass changes numbering only when it changes what is computed.

The `%` sigil is reserved for SSA values, `$` introduces register operands and
symbolic constants, and `@` names globals. Register constraints in type positions
use the x86 dialect directly without `$`. Old spellings produce a diagnostic
with the canonical replacement.

## Directory migrations

The condition tests capture the input immediately before the named pass and
record its complete output. Each capture was cross-checked against the LLVM
pipeline's output immediately after that pass. Guards retain condition
polarity, flag operands, constants and edge arguments, not just opcode counts.
Runtime checker inputs remain available to their existing callers; these MIR
and shell checks do not execute generated code.

In `test/x86/conditions/` (names below omit that directory):

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.branch_conditions.t` | `branch_conditions.mi` (split), `branch_conditions_isel.mi` |
| `cg.byte_booleans.t` | `byte_booleans.mi` (isel), `byte_booleans_widen.mi` |
| `cg.carry_fcmp.t` | `carry_fcmp.mi` (isel) |
| `cg.cmov_conversion.t` | `cmov_conversion.mi`; shell keeps CLI override/counts |
| `cg.condition_widening.t` | `condition_widening.mi`, `condition_widening_isel.mi` |
| `cg.constant_selects.t` | `constant_selects.mi` (rewrite), `constant_selects_isel.mi` |
| `cg.fcmp_branch.t` | `fcmp_branch.mi`; compound JCC emission in `fcmp_branch_asm.mi` |
| `cg.switch_lowering.t` | `switch_lowering.mi` (lower), `switch_lowering_isel.mi` |
| `cg.truncated_boolean.t` | `truncated_boolean.mi` (isel) |
| `cg.abs.t` | `abs_asm.mi`: final NEG/TEST/CMOV assembly |

In `test/x86/loops/`:

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.placement.t` | `placement.mi` (placement, tail duplication disabled) |
| `cg.demand_placement.t` | `demand_placement.mi`, `demand_placement_enabled.mi`; shell keeps CLI default/disable equality |
| `cg.fma_hoist.t` | `fma_hoist.mi` (isel state ordering before the packed store) |
| `cg.induction.t` | `induction_asm.mi`: LLVM strength reduction and final counter/exit value flow |
| `cg.lsr_nested_base.t` | `lsr_nested_base_asm.mi`: LLVM strength reduction and final nested addresses |
| `cg.loop_pointer_join.t` | `loop_pointer_join_asm.mi`, `loop_pointer_join_current_asm.mi`, `loop_pointer_join_unprotected_asm.mi`: address protection, scheduling and allocation interact |

`x86_strength_reduce` consumes LLVM IR, not MIR, so it has no standalone MIR
pass entry point. Its induction and nested-base guards stay in pipeline tests
rather than recording a later pass as though it tested strength reduction.

In `test/x86/calls/`:

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.invoke.t` | `invoke.mi` (isel); cleanup, allocation and resume together in `invoke_asm.mi`, the Mach-O table in `exception_table_macho_asm.mi` |
| `cg.invoke_lea_flags.t` | `invoke_lea_flags.mi` (isel value-map/flags reuse) |
| `cg.invoke_poison_argument.t` | `invoke_poison_argument.mi` (regalloc ARBITRARY edges) |
| `cg.invoke_result_spill.t` | `invoke_result_spill.mi` (regalloc normal-edge spill) |
| `cg.isel_indirect_call.t` | `indirect_call.mi` (isel target/state/ABI constraints) |
| `cg.isel_memory_intrinsics.t` | `memory_intrinsics.mi` (lower), `memory_intrinsics_abi.mi` |
| `cg.struct_return.t` | `struct_return.mi` (isel aggregate result registers/edges) |
| `cg.tail_call_extensions.t` | `tail_call_extensions.mi` (ABI materialization) |
| `isel.tailcall.t` | `tailcall.mi` (isel positive and negative tail-call selection) |
| `cg.tailcall.t` | `tailcall_asm.mi`: final argument permutations and frame teardown |

The call captures include detached synthesized runtime declarations where
needed. ABI tests retain source/callee signatures and record the actual fixed
operand/result constraints; allocation tests start from scheduled selected MIR.

In `test/x86/vector/` (all new pass tests use `.mi`):

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.avx_fp.t` | `avx_fp`, plus explicit AVX conversions/casts/integers/pointers captures |
| `cg.vector_bitcasts.t` | `vector_bitcasts`, `_avx`; shell keeps SSE2 rejection |
| `cg.vector_conversions.t` | `vector_conversions`, `_unsigned`, `_avx`; shell keeps SSE2 rejection |
| `cg.vector_fp_casts.t` | `vector_fp_casts`, `_avx`; shell keeps SSE2 rejection |
| `cg.vector_integers.t` | `vector_integers`, `_avx`, `vector_variable_division`, `vector_variable_shift`; shell keeps SSE2 rejection |
| `cg.vector_pointers.t` | `vector_pointers`, `_avx`, `_regalloc`, `_avx_regalloc`; shell keeps SSE2 rejection |
| `cg.vector_division.t` | `vector_division`, `_sse4`, `_avx`; shell keeps approved numeric oracle |
| `cg.vector_lane_intrinsics.t` | `vector_lane_intrinsics`, `_legalize` |
| `cg.vector_masks.t` | `vector_masks`, `_sse4`, `_avx`, `vector_mask_graphs`, `vector_mask_graphs_isel` |
| `cg.vector_piece_fallback.t` | `vector_piece_fallback` |
| `cg.vector_regrouping_bitcasts.t` | `vector_regrouping_bitcasts` |
| `cg.vector_wide.t` | `vector_wide`, `_sse4`, `_avx` (legalization), each with `_isel` |
| `cg.vector_ymm.t` | `vector_ymm` (isel), `vector_ymm_regalloc` (full-width spills) |
| `cg.vzeroupper.t` | `vzeroupper` (insertion on assigned MIR) |

Target features are explicit in captures, so SSE/AVX assertions require no host
CPU support. Wide legalization and instruction selection have separate guards
for lane/piece order; allocation records 16-/32-byte spill objects and XMM/YMM
overlap. The mask-graph test records its actual packed CMPPD/MOVMSK behavior,
correcting stale scalar-fallback prose in the old shell test.

The existing vector-division numeric oracle is a user-approved exception to
static-only migration. It remains separately guarded by Linux, x86-64, a C
compiler and AVX2 support. Its generated-code builds and execution are inside
that guard; all portable static division assertions moved to MIR tests.

In `test/x86/frame_layout/`:

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.dynamic_alloca.t` | `dynamic_alloca.mi`, `dynamic_alloca_epilogue.mi`; the assembly in `dynamic_alloca_asm.mi` |
| `cg.edge_moves_argument.t` | `edge_moves_argument.mi` (positive/negative hoisting) |
| `cg.false_dependencies.t` | `false_dependencies.mi` (insertion and real dependencies) |
| `cg.isel_alloca.t` | `alloca.mi`, `alloca_frame.mi` |
| `cg.push_pop.t` | `push_pop.mi` (prologue/epilogue) |
| `cg.stack_coloring_alloca.t` | `stack_coloring_alloca.mi`, `stack_coloring_alloca_disabled.mi` |
| `cg.tail_duplication.t` | `tail_duplication.mi`, `tail_duplication_late.mi`; the shell test stays for the options that disable it |
| `cg.unreachable.t` | `unreachable.mi` (isel); the assembly in `unreachable_asm.mi` |
| `cg.push_pop_adjust.t` | `push_pop_adjust_asm.mi`: emitted register spelling and nesting |
| `cg.shrink_wrap_cursor.t` | `shrink_wrap_cursor_asm.mi`: shrink wrapping, allocation and epilogues together |

Late duplication uses its explicit second-occurrence RUN selector. Its inputs
were captured per function using the documented numeric stop boundary, because
stop flags count executed invocations and do not accept occurrence suffixes.
Frame tests record symbolic objects and final offsets, not merely instruction
counts. The old make_heap reduction now loses its unused induction value before
allocation; a minimal positive/negative MIR pair restores the actual edge
argument-removal guard instead of recording an unrelated transformation.

In `test/x86/regalloc/` and `test/x86/regalloc_loops/`:

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.regalloc_boundary_values.t` | `regalloc_boundary_values.mi` |
| `cg.regalloc_carried_call_result.t` | `regalloc_carried_call_result.mi`; the assembly in `regalloc_carried_call_result_asm.mi` |
| `cg.regalloc_carry_fixed.t` | `regalloc_carry_fixed.mi` |
| `cg.regalloc_commute.t` | `regalloc_commute.mi` |
| `cg.regalloc_displaced_store.t` | `regalloc_displaced_store.mi`; the assembly in `regalloc_displaced_store_asm.mi` |
| `cg.regalloc_fixed_copy.t` | `regalloc_fixed_copy.mi` |
| `cg.regalloc_fold_reload.t` | `regalloc_fold_reload.mi` |
| `cg.regalloc_list_walk.t` | `regalloc_list_walk.mi` |
| `cg.regalloc_nested_lookup.t` | `regalloc_nested_lookup.mi` |
| `cg.regalloc_preserve.t` | `regalloc_preserve.mi` |
| `cg.regalloc_preserve_eviction.t` | `regalloc_preserve_eviction.mi` |
| `cg.regalloc_swap.t` | `regalloc_swap.mi` |
| `cg.regalloc_tied_edge_hint.t` | `regalloc_tied_edge_hint.mi` |
| `cg.rematerialize.t` | `rematerialize.mi` |
| `cg.spill.t` | `spill.mi`, `spill_branch.mi` |
| `cg.regalloc_loop_call_args.t` | `regalloc_loop_call_args.mi` |
| `cg.regalloc_loop_cold_pressure.t` | `regalloc_loop_cold_pressure.mi`; the assembly in `regalloc_loop_cold_pressure_asm.mi` |
| `cg.regalloc_loop_constants.t` | `regalloc_loop_constants.mi`; the assembly of `walk` in `regalloc_loop_constants_asm.mi` |
| `cg.regalloc_loop_count_call.t` | `regalloc_loop_count_call.mi` |
| `cg.regalloc_loop_exit_restore.t` | `regalloc_loop_exit_restore.mi` |
| `cg.regalloc_loop_fixed_read.t` | `regalloc_loop_fixed_read.mi` |
| `cg.regalloc_loop_restore.t` | `regalloc_loop_restore.mi`, `regalloc_loop_restore_uncarried.mi` |
| `cg.regalloc_loop_room.t` | `regalloc_loop_room.mi` |

Target-independent reconciliation with stub registers is checked by
`test/unit/test_reconcile.py`, including copies, spills, cycles, reserved
registers, rematerialization, and edge-operand assignments.

Allocation inputs are captured immediately before `x86_allocate_registers`;
outputs record assigned registers, copies, folded reloads, symbolic spill slots
and edge operands. Every new RUN also enables the allocation value-flow checker.
The invariant-carrying-disabled cases retain their explicit RUN option.

Standalone outputs match pipeline outputs. For `regalloc_carry_fixed.mi`, the
frame declaration table alone has a different order: parsing registers the
existing allocas before allocation creates spill slots, while the pipeline
names some allocas lazily. Comparing that table without declaration ordering
preserves every name, size and property; instructions and edge operands match
literally. No instruction or value-flow differences are normalized.

The reconciliation cases use target-neutral fake registers and stub hooks in
`test/unit/test_reconcile.py`. They assert the emitted copies, spills, reloads
and rematerializations, and the registers of rewritten edge operands. Their
shared helpers also support the other allocator unit tests.

In `test/x86/emit/`:

| Old test | Single-pass tests / retained shell guard |
|---|---|
| `cg.thread_local.t` | `thread_local_isel.mi`; the assembly in `thread_local_asm.mi`, `thread_local_lib_asm.mi`, `thread_local_lib_tlsdesc_asm.mi`, `thread_local_darwin_asm.mi`, `thread_local_descriptor_asm.mi` and `thread_local_got_asm.mi`; the MIR roundtrips are `test_mir_roundtrip.py`'s |
| `cg.binarytrees.t` | `binarytrees_asm.mi`: recursive calls, loop joins and whole-program final value flow |
| `cg.constant_pool.t` | `constant_pool_asm.mi`: emitted pool encodings/symbols and rematerialized operands |
| `cg.function_filter.t` | Kept: driver filtering/order, diagnostics and output handling; the assembly of a selected definition in `function_filter_asm.mi` |
| `cg.global_data.t` | `global_data_asm.mi`: data bytes, padding, relocations, visibility and constructors |
| `cg.minimal.t` | `minimal_asm.mi`: constant-return assembly and function/symbol directives |
| `cg.minimal2.t` | `minimal2_asm.mi`: argument-return assembly and fixed result-register move |
| `cg.q2.t` | `q2_asm.mi`: whole-program control/value flow and final data directives |
| `cg.simple_sub.t` | `simple_sub_asm.mi`: final subtraction/result-register copy and directives |
| `cg.stop_after.t` | Kept: stop/output/verbose behavior at multiple boundaries |
| `emit.cost.t` | Kept: post-layout reports, fallthrough/epilogue integration and CLI output |

The TLS selection capture records the FS segment, scaled TPOFF address and
initial-exec GOTTPOFF addition directly, with an output identical to the
pipeline stop-after result. Existing TLS-descriptor pass tests stay intact.
Assembly emission is the last stage, so these guards become `.mi` tests that
end in it (see "Assembly in single-pass tests").
