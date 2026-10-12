# Single-pass MIR tests

`cg_test.py` is the driver for LLVM compilation and MIR pass tests. Its stage
list is shared by both entry points; each executed MIR pass uses the usual
verification and printing hooks. `--list-passes` lists canonical qualified
names. Unique leaf names and the old aliases `combine`, `placement`, `schedule`,
`critical-edges`, `regalloc`, and `frame` also work. Unknown names are errors for
all pass flags. `*` means every pass only in `--print-before`/`--print-after`;
numeric stop/print indexes still count executed pass invocations. An explicit
name selects the first invocation of a repeated stage; captures also record
its occurrence, so resuming before the late return-duplication pass stays late.

## Capture and run

Capture an input immediately before instruction selection:

```bash
cg_test.py --capture --stop-before=x86.isel.x86_select_instructions \
  test/x86/isel/pass_abs.ll -o abs.mir
cg_test.py --run-pass=x86.isel.x86_select_instructions abs.mir
```

`--run-pass=NAME[,NAME]` runs exactly that ordered list and prints MIR. There is
no implicit preparation. `--run-pass=` only parses, verifies, and reprints. With
no run list, a capture resumes from its recorded `start_before` boundary;
`--start-before=NAME` or `--start-after=NAME` overrides that boundary. Combine a
start with `--stop-after=NAME` to inspect a range. Plain MIR without a recorded
boundary defaults to parse/verify/print. A file extension of `.mir` or a leading
`mi_function` identifies MIR input. `--function` selects functions in either
format. MIR execution prints MIR, including when the stage range runs to its end.

Ordinary stop/print dumps stay compact and retain their previous text format.
Use `--capture` when the dump will be executed independently: the optional
`context` section carries the original signature as an LLVM declaration,
referenced callee declarations and attributes, data layout and triple, target
policy overrides, identified type definitions, definedness facts, and owned
constant-pool data. Unused source symbols contribute only reserved names,
so pool naming makes the same collision decisions. It contains
no LLVM function bodies. ABI locations, extension requirements, and
materialization flags are recorded explicitly; call plans name the call's first
SSA result. Reclassifying already extended operands could give a different ABI.
Captures can also resume before ABI planning or materialization. Generated
operations may have no LLVM provenance; their MIR operands and attributes remain
authoritative.

A parsed context round-trips literally. Running a pass discards its serialized
snapshot so stale references cannot appear in the result; another `--capture`
at a stop boundary writes a fresh snapshot. This is an internal testing format,
not a version-stable interchange format. The context has a version field and
rejects unsupported versions.

## Test format and updates

The examples in `test/x86/isel/pass_{abs,load_gep,call_extend}.mir` have a first
line containing driver options:

```text
# RUN: --run-pass=x86.isel.x86_select_instructions
mi_function abs {
  ...
}
```

A header can also specify options such as `--scheduler=current`. It is parsed
as arguments, never executed as shell code. Use `--option=value` for options
with values. Explicit command-line options override header defaults; a start boundary
also overrides the header's run list. File and
output controls belong on the command line, outside the header.

The sibling `.expected` file records the complete output, including whitespace:

```bash
cg_test.py --check test/x86/isel/pass_abs.mir
cg_test.py --update test/x86/isel/pass_abs.mir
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

An outgoing edge is `> destination value, value`, with no colon after the
block name. A destination with no parameters is just `> destination`.

Named constants use `%namespace.NAME`. A namespace table resolves them before
any register lookup; unknown namespaces or members are parse errors. Registers
remain `%RDI`, `%EFLAGS`, and so on, without a dot. Integer and floating-point
predicates share `%P`: `%P.SLT`, `%P.ULT`, `%P.OLT`, `%P.ORD`, and the enum's
`%P.FCMP_TRUE`/`%P.FCMP_FALSE` spellings. Unsigned comparisons common to integer
and floating-point predicates keep the same name. x86 conditions use `%CC`,
including `%CC.SIGN` and `%CC.FLOAT_BELOW`.

The other closed enum sets use these namespaces:

| Namespace | Examples |
|---|---|
| `AtomicOrdering` | `%AtomicOrdering.ACQUIRE`, `%AtomicOrdering.SEQ_CST` |
| `TailCall` | `%TailCall.NONE`, `%TailCall.MUSTTAIL` |
| `LandingPad` | `%LandingPad.CATCH`, `%LandingPad.FILTER` |
| `Linkage` | `%Linkage.INTERNAL`, `%Linkage.EXTERNAL` |
| `Visibility` | `%Visibility.HIDDEN` |
| `DLLStorage` | `%DLLStorage.DLLIMPORT` |
| `UnnamedAddr` | `%UnnamedAddr.LOCAL` |
| `TLS` | `%TLS.LOCAL_EXEC` |

Other ad hoc spellings remain unchanged in this iteration:

| Current form | Possible namespace and tradeoff |
|---|---|
| `flags=("nsw", "nuw")` | `%Flag.NSW`, `%Flag.NUW`; a set of bits needs list conversion, unlike one enum value. |
| `operation="add"` on atomic RMW, intrinsic `kind` strings | `%AtomicRMW.ADD` and `%IntrinsicKind.*` are possible; these string fields need typed conversion before adopting the enum path. |
| `sync_scope=bytes("...")` | `%SyncScope.SYSTEM` for standard scopes, but arbitrary user-defined byte strings still need literals. |
| `pred=none`, `memory_bits=none`, `true`/`false` | `%Value.NONE`, `%Bool.TRUE`/`FALSE` are possible; these are shared null/boolean literals, not domain enums. |
| `%fs:`/`%gs:` in addresses | `%Segment.FS`/`GS` are possible; the current syntax deliberately matches assembly register prefixes. |
| `symbol@PLT`, `symbol@TPOFF` | `%Reloc.PLT`/`TPOFF` would require a new address grammar. |
| Function properties such as `scheduled` | `%Function.SCHEDULED` is possible; these currently act as header keywords. |
| ABI `signext=32`/`zeroext=32` and context JSON enum strings | `%ABIExtension.SIGN`/`ZERO`, `%FramePointer.ALL`, `%ObjectFormat.ELF`, and `%Feature.*` could fit a future structured context syntax; they currently belong to separate annotation/JSON grammars. |

Register classes and subregister indices describe operand constraints, not
constant values; their existing syntax remains appropriate. LLVM type and
constant payload strings likewise retain LLVM syntax.
