# Clang external code generator

Use the absolute path to the executable `llpc_backend.py` from a checkout
with generated tables and the project's Python on `PATH`. With a Clang that
supports the external code-generator interface, pass
`-fcodegen-executable=/path/to/llparse/llpc_backend.py`.

The input is a whole optimized textual LLVM module. The entry point calls
the regular `cg_test.py` assembly driver. Each invocation is independent,
including invocations for LTO. The module supplies the target triple, data
layout, and function attributes. The output file always contains assembly.
Clang or LLD assembles it for object output.

- `-mcmodel=small` is the supported code model.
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
