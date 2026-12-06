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

Unsupported options and option values produce a diagnostic on stderr and
exit with status 1. To exercise the interface without a patched Clang, call
it directly with the arguments Clang supplies.

```sh
/path/to/llparse/llpc_backend.py -mcmodel=small -mrelocation-model=pic \
    -mtls-dialect=gnu2 -fno-emulated-tls -S input.ll -o output.s
```
