# Generating the x86 register and instruction tables

Input: LLVM TableGen's JSON dump of X86.td (see below) and the pinned Python repository
(`python/`). Output: Rust under `OUT_DIR/x86_tables/`, written by `build.rs` and included by
`src/x86/gen_tables/mod.rs`. The tables are not in git: `cargo build` makes them, in this order
(each step is skipped when its result is there): `nix build .#tablegen --out-link build/gen`
(the dump, 199 MB, in the Nix store), `make -C python generated-x86` (Python's own tables, which the
generator imports) and `scripts/generate_x86_tables.py`. `LLPARSE_X86_DUMP` names another dump
directory, `PYTHON` another interpreter. The generator runs when a hash of its inputs changes (the generator, the
Python repository's sources, `flake.lock`, the dump's store path), not when a timestamp does; the last hash is
`OUT_DIR/x86_tables/inputs.hash`. Moving the `python/` pin regenerates them.


Keep both generator files together. `scripts/generate_x86_tables.py` loads
`scripts/tablegen.py` from its own directory, even under isolated Python.
Both files contribute to the input hash.

The optional `aarch64` Cargo feature generates a separate table set
in `OUT_DIR/aarch64_tables/` with its own input hash. The default
build requires only the x86 sources and dump. To check a feature
build, set `LLPARSE_AARCH64_DUMP` to the AArch64 TableGen dump
directory and run the following with the build's output directory.

```sh
python/.venv/bin/python -I scripts/generate_aarch64_tables.py --check-python python \
    --out "$OUT_DIR/aarch64_tables" --dump "$LLPARSE_AARCH64_DUMP"
```

## Pinned input (Nix)

`flake.nix` has a second input, `nixpkgs-llvm`, pinned to nixpkgs revision 4975466d (the one
the Python repository's tables come from; LLVM 23.1.0 is only on unstable), so the Rust
toolchain stays on 26.05. `nix build .#tablegen --out-link build/gen` produces

    build/gen/x86.json              llvm-tblgen --dump-json for X86.td
    build/gen/X86GenInstrInfo.inc   llvm-tblgen -gen-instr-info (memory/side effects LLVM infers)
    build/gen/llvm-version

Same store path as Python's `build/gen`, so the tables can be diffed against Python's. The
generator filters the records itself (superclasses `SubtargetFeature`/`Processor`, `Register`/
`RegisterClass`/`SubRegIndex`/`RegisterTuples`, `X86Inst`/...), instead of Python's separate
`build/*.json` files. `build/` is gitignored. To update LLVM: `nix flake update nixpkgs-llvm`,
regenerate, review the diff.

## The generator

`scripts/generate_x86_tables.py TABLE...` with the tables `features`, `registers`, `instructions`
and `folds`; `--dump DIR` names the dump (default `build/gen`), `--out DIR` the output.

- It filters the records of the dump itself (superclasses `SubtargetFeature`/`Processor`,
  `Register`/`RegisterClass`/`SubRegIndex`/`RegisterTuples`, `X86Inst`/...).
- The patching of the dump is Python's: `x86.llvmtables.make_instruction_defs` (`adjust`: NO_STATE,
  MXCSR, EVEX modelling, invoke forms; `evex_pairs`, `control_flow_shape`) and
  `instruction_flags` are imported from `python/`. Operand processing, traits and operand types
  are the generator's own; `--check-python REPO` compares them with Python's for every
  instruction and register.
- `features`: subtarget features, what they imply, each CPU's features and tuning.
- `registers`: a `SubRegIndex` enum, `pub const AL: Register = Register(n)`, a static table (name,
  asm name, unit set, subregisters by index) and the classes (name, size, alignment, allocatable,
  unit set, members). There are more register units than bits in a word, so a unit set is a
  fixed bitset (`RegisterUnits`, `[u64; 5]`). Types and queries: `src/x86/registers.rs`.
- `instructions`: `pub const ADD32rr: Opcode = Opcode(n)` for each supported instruction and one
  static `InstructionInfo` per opcode: name, asm string, trait bits, control-flow shape,
  properties layout, a range into a shared pool of operand specs (read/write register or class,
  state read/write/anti-dependency, immediate, address, branch target, call target, condition
  code, tied-to). Unsupported instructions get no record. Types and queries:
  `src/x86/instructions.rs`.
- `folds`: the load/compare unfolding tables, the subtraction-to-comparison table and the operand
  commutations, from Python's `x86/instruction_lists.py` and `x86/mutate.py`.

An instruction registers in the MIR context on first use, as an `OperationName` in namespace `x86`
with its trait bits (`mir::x86_instructions::instruction_op`); registering all of them for each
context would cost more than the many short-lived contexts can pay.

## Machine instructions in MIR text

- Properties of a machine instruction follow from its operand specs: address (`ConstantAddress`
  with offset, relocation, symbol/frame slot/jump table; base and index as operand indices, scale,
  segment), immediate, condition code, call target, clobber mask, successor probabilities
  (`src/x86/operands.rs`). They print as bare values in field order:
  `x.MOV32rm [(#1,#2,4)] ...`.
- Operand constraints are `mir::Type::Register` and `mir::Type::Class`: a register class with
  subregister index, early clobber, outer class (`x.vr128<in x.vr256>`), assigned register
  (`[x.rax]`), a fixed register with subregister; `$x.rdi` is a physical-register operand.
- Parsing and printing: `src/mir_parse/parse/machine.rs`, `src/mir_print/print.rs`. Verification of operand
  counts and kinds against the specs, ties, and the classes of address base and index:
  `src/mir/verify_machine.rs`.

## The machine instruction builder (`src/x86/builder.rs`)

`MachineBuilder::new(context, ADD32rr, block).reg("src1", a).reg("src2", b).build()` makes an
instruction from the inputs the description names (TableGen operand names, implicit registers by
their lowercase name, `state`, `address(name, Address)`, `imm`, `symbol`, `cond`, `clobbers`,
`high_byte`, `frame_state`, `before(op)`). It follows Python's `add_*` helpers: operands and
results in the order of the description, constraints widened the way selection does
(`GR32`/`GR16`/`GR8` read through a subregister of `GR64`, `FR32`/`FR64` are `VR128`, fixed
32-bit registers are the low half of their 64-bit register), addresses after the other operands
with `base`/`index` as operand numbers, a frame-slot address followed by the frame state.
Missing or surplus inputs are an error and nothing is made. Property fields are named in the table
(`PropField`), checked against Python's.

Tests: `tests/compiler/x86_builder.rs` (behavior and misuse) and
`tests/compiler/x86_builder_corpus.rs`, which rebuilds the machine instructions of the MIR fixtures
from their own inputs; where the ABI, the frame code or the allocator added operands, results or
pinned registers the result differs, and the test lists those by name.
