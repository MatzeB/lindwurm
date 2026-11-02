# Generating the x86 register and instruction tables

Input: LLVM TableGen's JSON dump of X86.td, as the Python repository filters it
(`build/registers.json`, `instructions.json`, `instruction_flags.json`). Output: checked-in Rust
under `src/x86/gen/` (no `build.rs`: the dump is 199 MB).

## Scheme

- `scripts/generate_x86_tables.py [--dump DIR]` (default `~/dev/llparse/build`). It imports
  `x86.llvmtables.make_register_defs` and `make_instruction_defs` from the Python repository
  (`adjust`, `process_operands`, `control_flow_shape`, `evex_pairs`), as
  `generate_x86_features.py` does for features, so the adjustments (NO_STATE, MXCSR, EVEX
  modelling, invoke forms) are Python's while both exist. Later the logic moves here.
- Registers first: instruction operands name registers (`R_AL`) and classes (`CLS_GR32`).
  `src/x86/gen/registers.rs`: `SubRegIndex` enum (10), `pub const AL: Register = Register(n)`,
  a static table (name, asm name, unit set, subregisters by index), classes (name, size, alignment,
  allocatable, unit set, members). Python has 383 registers, 86 classes, and **318 register
  units**, so units are a fixed bitset (`[u64; 5]`), not an integer.
- Instructions: `src/x86/gen/instructions.rs`. `pub const ADD32rr: Opcode = Opcode(n)` for the
  18004 supported ones (4032 unsupported get no record, only a reason in a side list). One static
  `InstructionInfo` per opcode: name, asm string, trait bits, control-flow shape, properties kind,
  a range into a shared pool of operand specs. Operand specs (read/write register or class,
  state read/write/anti-dependency, immediate(bits, symbolic), address(bits, kind),
  branch target, call target, ccode, tied-to) are deduplicated into the pool.
- Registration: each supported instruction registers in the MIR context as an
  `OperationName` in namespace `x86`, in table order after the generic and x86 preparation ops, so
  `OpId = base + n`.
- Check: a test compares the tables with a Python dump (names, traits, shapes, asm, operand specs,
  register units, class members) for every instruction and register.

## Order of work

1. Registers (generator, `Register`/`RegisterClass`/unit-set types, test against Python).
2. Instruction records and operand-spec pool; opcode constants; registration.
3. Properties kinds (address, immediate, clobbers) and MIR parse/print/verify of machine ops.
