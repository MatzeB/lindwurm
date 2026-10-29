# Tailwyrm

Experimental alternative LLVM backend.

This project contains an LLVM IR parser and x86-64 backend,
lowering `.ll` files through instruction selection, scheduling and register
allocation to assembly.

## Relationship to LLVM and other compilers

Tailwyrm is expected to be used as a backend for an LLVM 

- Expects optimized LLVM IR inputs.
- Uses LLVM TableGen definitions for target instructions and registers,
  target CPU features and assembler syntax, through a custom generator reading
  TableGen's JSON output.
- The design is influenced by LLVMs backend and if in doubt copies
  heuristics and tuning from it.
- The design is influenced by (libFirm)[https://libfirm.org].

## Motivation

The project realizes some of my ideas for a machine intermediate
representation, register allocation and backend organization. They are easier
to implement in a backend written from scratch. This also serves as a testbed
to experiment with agentic development.

## Status and Scope

This is experimental, exploratory work.

### Working

- Machine IR design
- Strength reduction
- Instruction selection
- Switch lowering
- Code placement with function-wide CSE
- Cmov conversion
- Scheduling (currently focused on register pressure reduction)
- Register allocation
- Combining/peephole algorithms
- Stack frame layout with stack coloring
- Block layout and tail duplication
- SSE and AVX vectors
- Exception handling and unwind tables
- Thread-local variables
- ELF and Mach-O assembly output

### Missing

Currently missing, but welcome:

- Debug information
- AVX-512
- Uncommon calling conventions
- Other metadata (pseudo probes, stack sizes, ...)

### Out of Scope

- Generic ("middle-end") optimizations; code expects to begin with optimized
  LLVM IR.
- Targets other than x86-64 for now, as it is the easiest to test. While the
  structure is meant to work as a library for arbitrary targets, I'd like to
  keep the number of targets low while the APIs still change often: every
  additional backend slows those changes down at this stage.

## Design

- [MIR Design](doc/mir_design.md)
- [Pass Pipeline](doc/passes_design.md)

### Language Choice

Tailwyrm is implemented in Python. This allows for fast iteration and compact,
expressive code at the price of poor compilation performance and memory
consumption. The plan is to establish ideas here and then to use LLM agents to
translate the project into a more efficient systems programming language later.

## Development

See [doc/development.md](doc/development.md) for setting up a clone and running
the checks, [AGENTS.md](AGENTS.md) for the project layout and development
conventions, and [doc/](doc/) for backend design notes.

## License

Tailwyrm is under the Apache License v2.0 with LLVM Exceptions; see
[LICENSE.TXT](LICENSE.TXT).

## Authors

Matthias Braun <matze@braunis.de>
