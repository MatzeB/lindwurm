# Lindwurm Compiler Backend

![logo](doc/lindwurm_logo.webp)

Lindwurm is a compiler backend translating LLVM intermediate representation
into machine code.  It targets peak performance of the generated code.

It is a greenfield project that does not link against LLVM: it parses LLVM IR 
itself and produces assembly for the target machine.  Development makes heavy 
use of AI agents but follows high level human design ideas and review.

## Motivation

The project realizes some of my ideas for a machine intermediate
representation, register allocation and backend organization. They are easier
to implement in a backend written from scratch. This also serves as a testbed
to experiment with agentic development.

## Relationship to LLVM and other compilers

- Reads LLVM IR as input. Assumes pre-optimized inputs.
- Does not perform target-independent optimizations like inlining,
  instruction combining or vectorization.
- Uses LLVM TableGen definitions for target instructions and registers,
  target CPU features and assembler syntax, through a custom generator reading
  TableGen's JSON output.
- The design is influenced by LLVM's backend and often borrows its heuristics
  and tuning.
- Machine IR is graph-based and always in SSA form, inspired by
  [libFirm](https://libfirm.org).
- IR details like block arguments, syntax and concept names follow
  [MLIR](https://mlir.llvm.org).

## Status and Scope

- Experimental, exploratory work.
- Generated x86-64 code is competitive with `llc -O3` on benchmarks.
- Compile time:
    - Python implementation: ~30x slower than llc
    - Rust port: ~3x slower and ~3x the memory of llc

### Working

- Machine IR design
- Strength reduction
- Instruction selection
- Switch lowering
- Code placement with function-wide CSE
- Cmov conversion
- Scheduling (for register pressure reduction, no latency scheduler)
- Register allocation
- Combining/peephole algorithms
- Stack frame layout with stack coloring
- Block layout and tail duplication
- SSE, AVX, AVX2 and AVX-512 (partial) vector operations
- Exception handling and unwind tables
- Thread-local variables
- ELF and Mach-O assembly output

### Missing

Currently missing, but welcome:

- Debug information
- Uncommon calling conventions
- Other metadata (pseudo probes, stack sizes, ...)

### Out of Scope

- Generic ("middle-end") optimizations.
- Many targets: in these early stages I'd like to focus on a small number of
  popular targets, to keep refactoring cheap while core APIs still change.

### Language Choice

Lindwurm is implemented in Python. This allows for fast iteration and compact,
expressive code at the price of poor compilation performance and memory
consumption. Ideas are established here first; LLM agents then translate the
project automatically into Rust for efficient compilation. That port is in
progress.

## Development

See [doc/development.md](doc/development.md) for setting up a clone and running
the checks, [AGENTS.md](AGENTS.md) for the project layout and development
conventions, and [doc/](doc/) for backend design notes.

## License

Lindwurm is under the Apache License v2.0 with LLVM Exceptions; see
[LICENSE.TXT](LICENSE.TXT).

## Contact

Matthias Braun <matze@braunis.de> · MatzeBraun on [LLVM Discord](https://discord.gg/xS7Z362)
