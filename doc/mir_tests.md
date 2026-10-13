# Single-pass MIR tests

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
`--start-before=NAME` or `--start-after=NAME` instead runs a range; combine it
with `--stop-after=NAME` to end that range early. Without a RUN header or CLI
selection, MIR defaults to parse/verify/print. Boundaries and occurrence numbers
are never function context fields. A file extension of `.mi` or a leading
`func` after `//` comments identifies MIR input. `--function` selects functions
in either format. MIR execution prints MIR, including when the stage range runs to its end.

Ordinary stop/print dumps stay compact and omit standalone context.
Use `--capture` when the dump will be executed independently: the optional
`context` section carries the original signature as an LLVM declaration,
referenced callee declarations and attributes, target
policy overrides, identified type definitions, definedness facts, and owned
constant-pool data. Unused source symbols contribute only reserved names,
so pool naming makes the same collision decisions. It contains
no LLVM function bodies. ABI locations, extension requirements, and
materialization flags are recorded explicitly; call plans name the call's first
SSA result. Reclassifying already extended operands could give a different ABI.
Captures can also resume before ABI planning or materialization. Generated
operations may have no LLVM provenance; their MIR operands and attributes remain
authoritative.

The RUN header is driver input, separate from the parsed function; plain MIR
reprinting omits it. A parsed context round-trips literally. Running a pass
discards its serialized snapshot so stale references cannot appear in the result; another `--capture`
at a stop boundary writes a fresh snapshot. This is an internal testing format,
not a version-stable interchange format. The context has a version field and
rejects unsupported versions.

## Test format and updates

The examples in `test/x86/isel/pass_{abs,load_gep,call_extend}.mi` have a first
line containing driver options:

```text
// RUN: --run-pass=x86.isel.x86_select_instructions
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
func @abs {
  ...
}
```

A header can also specify options such as `--scheduler=current`. It is parsed
as arguments, never executed as shell code. Use `--option=value` for options
with values. Explicit command-line options override header defaults; any explicit
run list or start option replaces the header's pass selection. File and output
controls belong on the command line, outside the header. Captures of multiple
functions share one header and must use the same pass selection.

The sibling `.expected` file records the complete output, including whitespace:

```bash
cg_test.py --check test/x86/isel/pass_abs.mi
cg_test.py --update test/x86/isel/pass_abs.mi
git diff -- test/x86/isel/pass_abs.expected
```

`--update` runs and verifies the requested passes before replacing the expected
file. `--check` prints a unified diff and fails on any difference. No pattern
language or FileCheck matching is involved. The `.t` wrapper checks the three
examples and compares their outputs against full LLVM pipeline selection;
it never executes generated machine code. Regenerate ordinary `.t` expectations
with `prysk -i -y --shell="$(command -v bash)" test/x86/isel/mir_single_pass.t`,
or move its generated `.t.err` into place and inspect the diff.

The sibling format keeps the input directly parseable and avoids a custom
trailing-section grammar. It costs one small output file per input, and literal
SSA names make some unrelated naming changes visible. A conventional `.t` file
with inline expected MIR remains suitable when one input exercises several
commands; it uses the same driver and prysk's existing update workflow. A RUN
header is convenient for the common one-input, one-pass test, while explicit
`.t` commands cover ranges, diagnostics, and output comparisons.

## Text conventions

Functions use braces, but blocks do not. A label such as
`^entry(%0:state, %x:i32):` starts a block; its operations and outgoing edges
are indented two spaces farther and continue to the next label or function
brace. An empty block is just its label line. The printer writes a function with no blocks as `func @empty {` followed by a
closing `}` on the next line. Context, frame, and jump-table objects remain
braced entries.
Edges use `> ^destination %a, %b`; a destination with no parameters is just
`> ^destination`.

MIR comments start with `//` and continue to the end of the line. This also
applies to `// RUN:` driver headers and pass debug headings. The address
operand references `#0`, `#1`, and so on are not comments. A `//` inside a
quoted string is ordinary string data; old `#` comments are parse errors.

Named constants use `$namespace.NAME`. A namespace table resolves them before
any register lookup; unknown namespaces or members are parse errors. Physical
registers use `$RDI`, `$EFLAGS`, and so on, without a dot. Integer and floating-point
predicates share `$P`: `$P.SLT`, `$P.ULT`, `$P.OLT`, `$P.ORD`, and the enum's
`$P.FCMP_TRUE`/`$P.FCMP_FALSE` spellings. Unsigned comparisons common to integer
and floating-point predicates keep the same name. x86 conditions use `$CC`,
including `$CC.SIGN` and `$CC.FLOAT_BELOW`.

The other closed enum sets use these namespaces:

| Namespace | Examples |
|---|---|
| `AtomicOrdering` | `$AtomicOrdering.ACQUIRE`, `$AtomicOrdering.SEQ_CST` |
| `TailCall` | `$TailCall.NONE`, `$TailCall.MUSTTAIL` |
| `LandingPad` | `$LandingPad.CATCH`, `$LandingPad.FILTER` |
| `Linkage` | `$Linkage.INTERNAL`, `$Linkage.EXTERNAL` |
| `Visibility` | `$Visibility.HIDDEN` |
| `DLLStorage` | `$DLLStorage.DLLIMPORT` |
| `UnnamedAddr` | `$UnnamedAddr.LOCAL` |
| `TLS` | `$TLS.LOCAL_EXEC` |

Other ad hoc spellings remain unchanged in this iteration:

| Current form | Possible namespace and tradeoff |
|---|---|
| `flags=("nsw", "nuw")` | `$Flag.NSW`, `$Flag.NUW`; a set of bits needs list conversion, unlike one enum value. |
| `operation="add"` on atomic RMW, intrinsic `kind` strings | `$AtomicRMW.ADD` and `$IntrinsicKind.*` are possible; these string fields need typed conversion before adopting the enum path. |
| `sync_scope=bytes("...")` | `$SyncScope.SYSTEM` for standard scopes, but arbitrary user-defined byte strings still need literals. |
| `pred=none`, `memory_bits=none`, `true`/`false` | `$Value.NONE`, `$Bool.TRUE`/`FALSE` are possible; these are shared null/boolean literals, not domain enums. |
| `$fs:`/`$gs:` in addresses | `$Segment.FS`/`GS` are possible; the lowercase spelling follows the assembly register name. |
| `@symbol@PLT`, `@symbol@TPOFF` | `$Reloc.PLT`/`TPOFF` would require a new address grammar. |
| Function properties such as `scheduled` | `$Function.SCHEDULED` is possible; these currently act as header keywords. |
| ABI `signext=32`/`zeroext=32` and context enum strings | `$ABIExtension.SIGN`/`ZERO`, `$FramePointer.ALL`, `$ObjectFormat.ELF`, and `$Feature.*` could fit a future typed context syntax; they currently belong to separate annotation/data grammars. |

Register classes and subregister indices describe operand constraints. A fixed
register is `:$RDI`; a class is `:GR64`, optionally followed by `[$RAX]` for an
assigned register. The latter retains the original class when parsed. A
subregister follows another colon: `%5:GR64:sub_32bit` or `%5:$RDI:sub_32bit`.
LLVM type and constant payload strings likewise retain LLVM syntax.

Global symbols use LLVM naming: `func @abs {`, `@callee@PLT`, and
`@"name with spaces"`. MIR and LLVM printers share `format_name`; quoted symbols
use LLVM hexadecimal byte escapes. An address displacement is separated by a
space (`@table@RIPREL +16` or `@foo -4`), so a hyphen in a symbol is unambiguous.
Generic typed LLVM literals and constant-pool definitions already use `@name`.
Stack slots and `jt(N)` are function-local IDs, not global symbols, and retain
their local syntax. Block labels and relocations retain their own syntax;
`@PLT` and `@RIPREL` remain suffixes of symbolic addresses. `@` no longer denotes subregisters.

Context values use one nested data syntax rather than escaped JSON blobs:

```text
  context {
    version: 1,
    policy: {},
    abi: {
      materialized: true,
      entry_extensions: [null],
    },
  }
```

Objects preserve key order and print one key per line with trailing commas.
Identifier keys are unquoted; other keys and all string values are quoted.
Arrays stay inline when short, otherwise each item gets its own line. Values
are objects, arrays, strings, integers, booleans and `null`; finite decimal
numbers also represent policy thresholds. The parser accepts optional trailing
commas and diagnoses malformed or duplicate keys with line numbers. LLVM
signatures, declarations, types and constant-pool definitions remain string
values in their original LLVM syntax. `policy`, `abi`, `defined_values` and
`reserved_symbols` are actual objects or arrays, not quoted encodings.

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
affect numbering. Captures record SSA references in context strings with the
same `%` spelling. A pass can change numbering when it changes definition order.

`$` serves both physical registers and named constants. The mandatory dotted
namespace makes `$P.SLT` distinct from `$RDI`, so a separate sigil adds syntax
without resolving an ambiguity. This keeps `%` exclusively for SSA references
(and LLVM type payloads), and avoids another escaping rule in test commands.
Old bare SSA names, percent-prefixed registers/constants, and `@sub_32bit`
annotations are rejected with format-specific diagnostics.
