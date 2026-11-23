# Generating the x86 register and instruction tables

Input: LLVM TableGen's JSON dump of X86.td (see above) and the pinned Python repository
(`python/`). Output: Rust under `OUT_DIR/x86_tables/`, written by `build.rs` and included by
`src/x86/gen_tables/mod.rs`. The tables are not in git: `cargo build` makes them, in this order
(each step is skipped when its result is there): `nix build .#tablegen --out-link build/gen`
(the dump, 199 MB, in the Nix store), `make -C python generated` (Python's own tables, which the
generator imports) and `scripts/generate_x86_tables.py`. `LLPARSE_X86_DUMP` names another dump
directory, `PYTHON` another interpreter. The generator runs when a hash of its inputs changes (the generator, the
Python repository's sources, `flake.lock`, the dump's store path), not when a timestamp does; the last hash is
`OUT_DIR/x86_tables/inputs.hash`. Moving the `python/` pin regenerates them. Regeneration
at the pin was byte-identical to the tables that used to be checked in.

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

## Scheme

- `scripts/generate_x86_tables.py [--dump DIR]` (default `~/dev/llparse/build`). It imports
  `x86.llvmtables.make_register_defs` and `make_instruction_defs` from the Python repository
  (`adjust`, `process_operands`, `control_flow_shape`, `evex_pairs`), as
  `generate_x86_features.py` does for features, so the adjustments (NO_STATE, MXCSR, EVEX
  modelling, invoke forms) are Python's while both exist. Later the logic moves here.
- Features come from the same dump (`features.json`, Python's `make_feature_defs.py`: subtarget
  features, what they imply, each CPU's features and tuning). `generate_x86_features.py`, which
  reads Python's *generated* `x86/gen/features.py`, is replaced by this generator and removed;
  `src/x86/features_table.rs` moves to `src/x86/gen_tables/features.rs`.
- Registers next: instruction operands name registers (`R_AL`) and classes (`CLS_GR32`).
  `src/x86/gen_tables/registers.rs`: `SubRegIndex` enum (10), `pub const AL: Register = Register(n)`,
  a static table (name, asm name, unit set, subregisters by index), classes (name, size, alignment,
  allocatable, unit set, members). Python has 383 registers, 86 classes, and **318 register
  units**, so units are a fixed bitset (`[u64; 5]`), not an integer.
- Instructions: `src/x86/gen_tables/instructions.rs`. `pub const ADD32rr: Opcode = Opcode(n)` for the
  18004 supported ones (4032 unsupported get no record, only a reason in a side list). One static
  `InstructionInfo` per opcode: name, asm string, trait bits, control-flow shape, properties kind,
  a range into a shared pool of operand specs. Operand specs (read/write register or class,
  state read/write/anti-dependency, immediate(bits, symbolic), address(bits, kind),
  branch target, call target, ccode, tied-to) are deduplicated into the pool.
- Registration: an instruction registers in the MIR context on first use, as an `OperationName`
  in namespace `x86` with its trait bits.
- Check: a test compares the tables with a Python dump (names, traits, shapes, asm, operand specs,
  register units, class members) for every instruction and register.

## Steps

Each step is one commit, generated from the dump by `generate_x86_tables.py` (one subcommand per
table: `features`, `registers`, `instructions`) and checked against Python's output.

1. Features: **done** (`generate_x86_tables.py features`; output equals the former
   `features_table.rs`; `generate_x86_features.py` removed).
2. Registers: **done** (`generate_x86_tables.py registers [--check-python REPO]`, which compares
   its model with Python's generated `registers.py`: 383 registers, 86 classes, 318 units, order
   included; types and queries in `src/x86/registers.rs`, `RegisterUnits` is `[u64; 5]`).
3. Instruction tables: **done** (`generate_x86_tables.py instructions --check-python REPO`).
   The adjustments of the dump (`make_instruction_defs.adjust`, EVEX modelling) are still
   imported from the Python repository; the operand processing, control-flow shapes, traits and
   operand types are ported and checked against Python for all 18004 instructions (4032 are
   unsupported). `src/x86/gen_tables/instructions.rs` is 4 MB (13495 shared operand specs);
   the lib builds in ~20 s. Types and queries in `src/x86/instructions.rs`.
3b. Registration: **done, lazily** (`mir::x86_instructions::instruction_op`; eager registration
   of all 18004 measured 14 ms per context, too much for the many short-lived contexts). Still
   open: porting `adjust` into this repository (see doc/x86_shared_python_module.md).
4. Machine instructions in MIR text (the Python reference: `x86/print.py`, `x86/parse.py`,
   `x86/operands.py`, doc/mir_syntax.md). The corpus is Python's `test/**/*.mi`: 263 files with
   `x.NAME` instructions and register-class types (`x.MOV64rm` 881 times, `x.RET64` 2505, ...).
   Check: Rust parse + print of each file equals Python's text.
   - 4a. **Done** (`x86/operands.rs`: `CondCode` checked against Python's `CCODE`, `ConstantAddress`,
     `AddressProps`, `PropValue`; each instruction has a properties layout in the table, checked
     against Python's property types; `OperationProperties.machine`). Properties of a machine instruction, derived from its operand specs (no per-opcode kind in
     the table): address (`ConstantAddress` with offset, relocation, symbol/frame slot/jump table;
     base and index as operand indices, scale, segment; kinds Plain/NoRex/XmmIndex/YmmIndex),
     immediate (`int`, or symbolic `ConstantAddress` for MOV32ri/MOV64ri/MOV64ri32), condition
     code, call target, clobber mask (`RegisterUnits`), successor probabilities. Printed as bare
     values in field order: `x.MOV32rm [(#1,#2,4)] ...`, `x.CALL64pcrel32 [@f@PLT, 0x1e7f...]`.
   - 4b. **Done** (`mir::Type::{Register(FixedRegister), Class(ClassConstraint)}`, parsed by
     `Parser::machine_constraint`; the ABI's fixed registers are typed now). Machine operand constraints in `mir::Type`: register class with subregister index,
     early clobber, outer class (`x.vr128<in x.vr256>`), assigned register (`[x.rax]`), fixed
     register with subregister; `$x.rdi` physical-register operands.
   - 4c. **Done** (`mir/parse/machine.rs`, `print.rs`; `#N` operand indices in the scanner;
     `g.arbitrary [x.gr64]`, `pushed=` and `lifetime_scoped=` on frame slots; import lines follow
     Python's `function_dialects`). Check: `tests/mir_machine_corpus.rs`, Python's canonical print of
     the 255 supported files of `tests/fixtures/x86_mir/canonical` round-trips byte for byte.
     Parse and print of `x.NAME` operations: opcode lookup by name (lazy registration),
     properties by the spec list, constraints on operands and results.
   - 4d. **Done** (`mir/verify_machine.rs`; negative tests in `tests/mir_machine.rs`). Verify (Python's `mir/verify_registers.py`, doc/mir_verify.md): operand counts and kinds
     against the specs, ties, classes of address base/index.
   Not in this step: the special opcodes outside the generated table (INLINEASM, TRAP_KEEP,
   SETCC32r, DIV64r_FAST32, FP80 families, lifetime markers, FRAME_SETUP, STATE_JOIN, ARBITRARY,
   LOOP_INFINITE).

## Step 5: the machine instruction builder (`src/x86/builder.rs`)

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

Check: `tests/x86_builder.rs` (behavior and misuse) and `tests/x86_builder_corpus.rs`, which rebuilds
every machine instruction of the corpus (4436) from its own inputs: 4005 come out identical; the rest
differ only where the ABI, the frame code or the allocator added operands, results or pinned
registers, or tests spell a class by hand (all listed by name in the test).

## Left over from step 4

- Opcodes outside the generated table: `TRAP_KEEP`, `LIFETIME_START/END`, `INLINEASM`,
  `X87_LOAD80` and the other FP80 families, `SETCC32r`, `DIV64r_FAST32`, `LOOP_INFINITE`,
  `FRAME_SETUP`/`STATE_JOIN`/`ARBITRARY` (generic ones exist). 12 corpus files use them (listed by
  error text in `tests/mir_machine_corpus.rs`).
- Function-level exception tables (`type_infos [...]`), one corpus file.
- Frame slots in addresses are by name, jump tables by their printed number: no resolution
  against `stack_objects` or the jump-table section beyond the existence check of slot names.
- The ties of results (`tied_to`) are read from the opcode's description, not stored in the
  constraint as Python's `RegisterClassResult.tied_to` is.
- Python's `mir/verify.py` checks not ported: frame-lowering states (FRAME_LAYOUTED/LOWERED),
  dominance of register definitions, landing-pad arguments, `_check_register_definitions`.
