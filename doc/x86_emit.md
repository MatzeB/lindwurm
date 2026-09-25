# x86 assembly emission

The x86 emitter writes GNU-style AT&T assembly for either ELF or Mach-O. The
object format is a presentation choice: instruction selection, scheduling,
register allocation, and frame layout are shared.

`cg_test.py` normally derives the format from the LLVM module target triple.
Apple Darwin and macOS triples select Mach-O; an empty or unrecognized triple
keeps the historical ELF default. `--object-format=elf` and
`--object-format=macho` override this choice, which is useful for triple-less
hand-written IR.

The generic triple helper also recognizes COFF targets. The x86 emitter rejects
COFF explicitly until its directives, symbol decoration, and relocations are
implemented.

Mach-O emission adds the ABI's leading underscore to non-private symbols, uses
`L` temporary labels, selects Mach-O sections, omits ELF `.type`, `.size`, PLT,
and GNU-stack syntax, and finishes with `.subsections_via_symbols`. The emitted
assembly can be assembled with, for example:

```bash
cg_test.py input.ll -o output.s
clang --target=x86_64-apple-macos11 -c output.s -o output.o
```

These differences live in one assembly-format descriptor in `x86/emit.py`.
The descriptor names symbols and private labels and supplies format-specific
sections, directives, relocation suffixes, and module trailers; the emission
walk itself is object-format-neutral.

On Apple Silicon, `llpc` defaults clang to an x86-64 Apple target because the
backend is x86-64-only. An explicit option such as
`--target=x86_64-apple-macos11` overrides that default. The resulting LLVM
target triple makes `cg_test.py` emit Mach-O syntax, and clang's integrated
assembler produces the Mach-O object file.
