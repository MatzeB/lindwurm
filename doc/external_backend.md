# Clang external code generator

Use the absolute path to the executable `llpc_backend.py` from a checkout
with generated tables and the project's Python on `PATH`. With a Clang that
supports the external code-generator interface, pass
`-fcodegen-executable=/path/to/llparse/llpc_backend.py`.

The input is a whole optimized textual LLVM module. The entry point calls
the regular `cg_test.py` assembly driver. Each invocation is independent,
including invocations for LTO. The module supplies the target triple, data
layout, and function attributes. The output file always contains assembly.
It and the stack-usage report replace an earlier file only once a compile
has succeeded: they are written to temporary files beside it and renamed at
the end, and a failed compile leaves no new file (`replaced_file()` in
cg_test.py). A target that is no regular file, such as /dev/null, is written
directly, and so is one named through a descriptor (/dev/stdout,
/dev/fd/N, a link to one) whatever it has open: through the descriptor
itself where it is the compiler's own, so that a redirect of several
commands into one file keeps their output in order.
Clang or LLD assembles it for object output.

The IR's `"warn-stack-size"` attribute compares the fixed frame against its
byte limit. A frame above the limit produces an LLVM-style warning on
stderr and still emits assembly successfully.

- `-mcmodel=small` is the supported code model; a `"Code Model"` module flag
  other than small is refused as well, also in IR compiled with `cg_test.py`.
- `-mrelocation-model=static` enables small-model absolute addressing on
  ELF. Link that assembly into a non-PIE executable.
  `-mrelocation-model=pic` uses position-independent addressing for both
  PIE and shared libraries. TLS policy also reads the IR's PIC and PIE
  metadata.
- `-mtls-dialect=gnu` uses the driver's default TLS path.
  `-mtls-dialect=gnu2` forwards `--enable-tlsdesc`.
  `-fno-emulated-tls` is accepted. Emulated TLS is unsupported.
- `-S` is optional. Supply the input path and `-o` for the assembly path.
- Clang's external-codegen adapter must forward `-ffunction-sections`,
  `-fdata-sections`, and `-fno-unique-section-names` as
  `-function-sections`, `-data-sections`, and
  `-unique-section-names=false`, using the effective target options for
  regular builds and LTO. The switches are absent from the input IR.
  `cg_test.py` and `llc` accept the same backend spellings for standalone
  comparisons. Lindwurm implements this layout for ELF.
- `-addrsig` emits the ELF address-significance table for the input module,
  including post-LTO modules. Clang and LLD normally pass it for ELF.
  `-fno-addrsig` on the Clang side suppresses the argument. Assembly with
  these directives requires LLVM MC.
- `-nozero-initialized-in-bss` puts ordinary zero-initialized definitions
  in file-backed sections. Common symbols and explicitly placed
  definitions retain their section rules. `-separate-named-sections`
  gives explicit sections independent assembler identities.
- `-align-loops=N` overrides the preferred loop alignment in bytes, with
  a power of two or zero for the default. Clang forwards it only for an
  explicit `-falign-loops=N`. Without it, the backend chooses each loop's
  alignment and cache-line placement itself (line runs); an explicit N
  replaces both with a fixed alignment for every loop, as llc does.
  `-use-ctors` requests the ELF
  `.ctors` and `.dtors` initialization scheme.
- `-stack-size-section` adds ELF records linked to each function's text
  section. Functions with dynamic stack allocations are omitted.
  `-stack-usage-file=PATH` writes LLVM-style `.su` rows for all emitted
  functions and creates the file even when there are no rows. Paths for
  side outputs are local to the invocation and stay out of MIR captures.
- `-trap-unreachable` ends every block that LLVM ends in `unreachable` with
  `ud2` (doc/x86_isel.md, "Unreachable"). Clang has no option of its own for
  it and never passes it by itself: `-mllvm -trap-unreachable`, or the
  linker's `-mllvm` under LTO, sets it inside the Clang or LLD process, and
  nothing in the IR records it. It takes effect here only if the adapter
  forwards it. Clang's `-fsanitize-trap=unreachable` is another matter: it
  puts calls of `llvm.ubsantrap` into the IR, which are not supported yet.
  LLVM's `-no-trap-after-noreturn` is an unknown argument, hence an error.
- `-function-splitting=none` is accepted. The remaining block-section,
  partitioning and call-graph options are listed in TODO.md
  and diagnosed as unsupported by both drivers.
- `-x86-asm-syntax=intel` is the Clang adapter's spelling for
  `-masm=intel`. The assembly starts with `.att_syntax prefix` so the
  Intel-mode assembler reads Lindwurm's generated instructions correctly.
  File-scope assembly uses the requested Intel dialect. Function inline
  assembly follows the dialect on each LLVM `asm` call.
- `-split-dwarf-file NAME` turns on split DWARF (`-gsplit-dwarf`): NAME,
  the logical name LLVM passes (task-specific under LTO), becomes the
  skeleton unit's `DW_AT_dwo_name` (`DW_AT_GNU_dwo_name` for DWARF 4). The
  `.dwo` sections go into the same assembly file at `-o`; LLVM's assembler
  moves them into the `.dwo` file, or keeps them in the object for
  `-gsplit-dwarf=single`. `-split-dwarf-output PATH` is accepted and
  ignored: the backend neither records that temporary path nor creates the
  file. Without debug information both change nothing
  (doc/debug_info.md, "Split DWARF").

Unsupported options and option values produce a diagnostic on stderr and
exit with status 1. To exercise the interface without a patched Clang, call
it directly with the arguments Clang supplies.

```sh
/path/to/llparse/llpc_backend.py -mcmodel=small -mrelocation-model=pic \
    -mtls-dialect=gnu2 -fno-emulated-tls -S input.ll -o output.s
```
