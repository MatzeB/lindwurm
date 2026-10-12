# Corpus survey

This records the initial survey before call support. Direct scalar SysV calls
and tail calls are now supported, and `binarytrees.ll` has a final-assembly
regression in `test/x86/emit/cg.binarytrees.t`; see
[the call model](README.md#calls-without-signatures). The totals below have not
been resampled. Indirect calls and partial-register writes remain unsupported.

Sampled every `test/*.ll` input with LLVM 21.1.8 on x86-64, using the same
default code generation as `llc -o - test/inputs/euclid.ll`. No optimization, target,
or CPU flags were changed to avoid unsupported output.

| Check | Result |
|---|---:|
| LLVM inputs accepted by llc | 38 / 38 |
| Complete files imported and re-emitted before fixes | 19 / 38 |
| Complete files imported and re-emitted after fixes | 25 / 38 |
| Individual functions imported after fixes | 80 / 99 |
| Imported complete files that also roundtrip MIR text and assemble | 25 / 25 |

Import success includes the MIR verifier. Assembling to an object checks
instruction syntax and encoding availability; it does not resolve references
to global objects, whose definitions the function importer does not retain.

## Fixes prompted by the sample

| Gap | Example | Change |
|---|---|---|
| Conditional moves excluded as codegen-only | `abs.ll`: `cmovsl %edi, %eax` | Keep the generic CMOV family and expand its condition suffixes. Preserve flags and the tied old destination. |
| Missing 32-bit LEA with 64-bit addressing | `isel.ll`: `leal 42(%rdi), %eax` | Teach the MIR generator `lea64_32mem`, selecting `LEA64_32r`. Continue rejecting unsupported 32-bit address registers. |
| Global labels mistaken for function entries | `isel_address.ll`: `g:` followed by `.long 42` | Track text/data sections and ELF object declarations. Skip global data outside functions. |
| Symbolic immediates treated as invalid integers | `isel_globals.ll`: `movl $_g_local, %eax` | Retain `ConstantAddress` in the MOV immediate properties, MIR printer/parser, and emitter, including symbol renaming and addends. |
| Conditional memory operations missing state effects | Focused `cmovsl (%rdi), %eax` dependency test | Mark memory CMOVs as loads and memory SETCC as stores in the generator's metadata adjustments. |

The six newly supported complete files are `abs.ll`, `llvm.abs.ll`,
`simple.ll`, `isel.ll`, `isel_address.ll`, and `isel_globals.ll`.
Other files, notably `heapsort.ll`, get further before encountering a call.

The new execution regression imports fresh `llc` output for `abs.ll`,
`simple.ll`, `isel.ll`, and `isel_globals.ll`, prints and reparses the MIR,
re-emits assembly, and links it with a C harness. The harness checks positive,
negative, and zero arithmetic inputs, memory operands, and actual global
pointer identities. It supplies the omitted global definitions and uses
`-no-pie` to match llc's default static/small code model.

## Remaining gaps observed

All 13 remaining complete-file failures, and all 19 remaining individual
function failures, encounter a call:

`ack.ll`, `binarytrees.ll`, `call.ll`, `fannkuch.ll`, `fib.ll`, `heapsort.ll`,
`isel_call.ll`, `miprint.ll`, `nsieve.ll`, `q2.ll`, `queens.ll`,
`rematerialize.ll`, and `tak.ll`.

An additional scan of instructions beyond the first failing call found two
further blockers: `binarytrees.ll` has a tail call spelled `jmp free@PLT`,
and `fannkuch.ll` writes a partial register with `setle %r9b`. SETCC syntax is
now recognized, but the register write still needs a merge with the preserved
bits of R9.

The next substantial step is a call model: direct/indirect target parsing,
argument and return register policy, caller-saved clobbers, state ordering,
and tail-call exit behavior. Assembly does not encode signatures, so simply
accepting `callq` as an opaque instruction would leave the SSA dependencies
incomplete. Partial-register merge semantics are a separate follow-up.

## Repeating the supported-corpus checks

```bash
make generated
uv run pytest -q test/asm2mir/test_asm2mir.py test/asm2mir/test_asm2mir_corpus.py
```

The corpus tests have an explicit list of supported fixtures. A previously
supported file failing to import is a failure, not a skipped case. The native
checks skip when llc, a C compiler, or an x86-64 host is unavailable. Changing
LLVM versions may expose new instruction forms and require extending coverage.
