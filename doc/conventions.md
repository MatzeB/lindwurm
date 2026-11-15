# Non-obvious conventions

The long form of the conventions AGENTS.md lists: what each rule is, why,
and where the code enforces it. AGENTS.md keeps the rule in a few lines;
change both together.

- **Op identity**: `OperationName`, `Value` and `Block` use
  `object.__eq__`/`__hash__` — always compare with `is`, never `==`
  (`test/unit/test_identity.py` checks subclasses).
- **Identity keys**: use objects directly as dict/set keys when their classes
  have identity equality and hashing. For unhashable or value-equal objects,
  `identity_key(obj)` from `llvm_ir/identity.py` gives a strong, hashable wrapper that
  compares with `is`; it also works inside tuple keys. A raw `id(obj)` does not
  retain the object, so its address can be reused while a stale key survives.
  `scripts/lint.sh` runs `scripts/check_identity.py` to reject raw `id` calls,
  callback references and builtin imports/accesses. A reviewed exception needs
  `# id-ok: reason` on the use's line or the preceding comment line; explain
  what retains the objects or why the address is only diagnostic output.
- **SSA definitions**: block arguments and operation results are `Value`s with
  `owner: ValueProducer` and `number: int`. `Block` and `Operation` are producers;
  blocks use the reserved `BLOCK` opcode. Dispatch on `value.owner.name`, or
  check the owner's class when accessing block- or operation-specific fields.
  `value_block(value)` gives the defining block, or `INVALID_BLOCK` for a
  detached operation.
- **Operand lists**: `Operation.operands` contains instruction inputs as
  `OpOperand`s. `Block.ins` and `Block.outs` contain `BlockEdge`s, whose
  `BlockEdgeOperand`s feed the destination's block arguments. Edge uses occur
  after the source terminator's results are defined. `ControlFlowShape` on an
  opcode describes its ordered outgoing edges; branch targets are implicit.
  A `NORETURN` terminator (x86 `TRAP`, selected for `unreachable`) has no edge
  at all, so not every block reaches the exit block: anything walking the CFG
  backwards has to start from every block without successors, as
  `compute_liveness()` does.
- **IR mutation**: use helpers in `ir/mutate.py` (e.g. `replace_uses_with`) or
  `Operand.set()`/`clear()` rather than modifying `value` and use lists
  directly. `Operand.value` and `Operation.block` are non-optional fields:
  unresolved or cleared operands use `INVALID_VALUE`, and detached operations
  use `INVALID_BLOCK`. Compare these sentinels by identity; they are not valid
  IR definitions, and `INVALID_VALUE` never collects uses.
- **Typed properties**: `Operation.properties` is `object`, so narrow it
  before reading fields. GEP uses `GetElementPtrProperties` with the LLVM source
  element type and wrap promises. Allocations use `AllocaProperties` with a required
  LLVM allocated type. Loads/stores use `LoadProperties`/`StoreProperties`,
  sharing `MemoryAccessProperties` and LLVM's `AtomicOrdering`. Gathers use
  `GatherProperties`; compare/exchange and RMW use typed subclasses of
  `AtomicAccessProperties`, while fences use `FenceProperties`. Atomic
  orderings and RMW names reuse the LLVM model. Comparisons use `CompareProperties` with the existing
  LLVM `Predicate` enum. Branch hints use `BranchProperties`, aggregate/limb
  paths use `IndicesProperties`, and the funclet marker `catch_switch`
  uses `CatchSwitchProperties`.
  Selects use `SelectProperties` for fast-math flags and branch hints;
  floating negation uses `FNegProperties`. Both reuse LLVM's flag table.
  Generic binops use `BinOpProperties`, casts use
  `CastProperties`, and calls use their
  corresponding `CallProperties` classes in `isel/generic_ops.py`.
  Operations fully described by operands, result types and edges use plain
  `MIOperationProperties`; they reject semantic attributes and retain no origin
  chain. Debug records use `DbgRecordProperties`; all generic opcodes have
  declared schemas, with no dynamic property dictionaries or origin chains.
  `op.props(PropertiesType)` checks `isinstance` and
  returns the existing properties with the requested static type. Use it
  instead of repeating a property read and a narrowing assertion. When opcode
  or trait dispatch establishes a shared field contract across generated
  property classes, cast to the narrow protocol in `x86/operands.py` or
  `mir/mioperation.py`; do not cast to `Any`.
- **Clobbers and calls are two traits**: `MI_CLOBBERS` says an operation
  overwrites the registers of its properties' `clobbers` mask, which
  `clobbered_register_units()` reads; allocation, scheduling, placement and
  the verifiers care about that. `IS_CALL` says it calls other code: an
  aligned frame (`has_calls()`), a return address below RSP, `vzeroupper`,
  call sites for unwinding, tail duplication. Calls have both; inline
  assembly only clobbers. Test whichever property the code depends on.
- **Operands carry constraints**: every MIR instruction operand has an entry in
  `operand_constraints()`. Add and remove them with `add_mi_operand()` /
  `remove_mi_operands()`, never with the raw `ir/` equivalents, or the two
  lists drift apart. Generic passes in `ir/` therefore take an
  `OperandsRemapped` hook when they reshuffle operands; `remap_mi_operands()`
  is the MIR one. Edge operands take their constraints from destination block
  arguments and do not need this hook.
- **Operand indices stored elsewhere**: `MIOperandSpec.operand_index` sits on
  the `MIOperationName` shared by every instance of an opcode, so an operand at
  such a position can never move — `remap_mi_operands()` asserts this rather
  than trying to fix it. Indices held *per operation* can move: a properties
  value that implements `ReferencesOperands` (x86's `AddressProperties`, whose
  `base`/`index` name operands) gets remapped automatically.
- **`ir/` is shared with the pycompile project**: a file there is meant to be
  either byte-identical in both or absent from one. Keep changes portable, and
  copy them across rather than letting a file drift. **Currently out of
  sync**: `__init__.py` and `critical_edges.py` are identical in both;
  `ir.py`, `mutate.py`, `verify.py`, `print.py` and `ssa_construction.py`
  differ. pycompile has the explicit block-edge model (`BlockEdge`,
  `BlockEdgeOperand`), `Block.properties` and the `print_block_attributes`
  hook too (its commit 89a02e7, 2026-09-28), so the difference is what each
  side changed since. Bringing a file back in step means reconciling both
  versions and adapting the users on each side; until that happens, do not
  copy these five files across in either direction.
- **Verification is two layers**: `ir/verify.py` checks structure only — links,
  numbering, use lists, terminator placement — and knows nothing about
  machines. `mir/verify.py` owns the walk and interleaves the MIR checks
  (register constraints, ties, state types) with the generic ones. It also
  checks that every definition dominates its uses, and once the function is
  scheduled that it comes before them within a block. Use `describe_operation()`
  for an opcode and `ctx.block_name(block)` for block names in verifier messages.
  Other MIR diagnostics use `get_value_name(block)`; generic `describe_block()`
  identifies a block by its region position without importing MIR naming.
- **Printing is two layers** the same way: `ir/print.py` does the walk and calls
  out through `value_names`, `print_type` and `print_operand_type`;
  `mir_print/print.py` supplies register constraints and the function's own
  value names. The format lives entirely in the generic half, so both projects
  print alike.
- **LLVM constants are normalized by the parser**: a `ConstantInt` holds the
  signed value of its width (`i8 255` is -1; `i1` stays 0 or 1), a `ConstantFP`
  holds the encoding of its value in its own type's format rather than a
  Python `float`, and `zeroinitializer` of a scalar becomes that scalar's zero
  (`ConstantInt` 0, `ConstantPointerNull`, `ConstantFP` +0.0), so only
  aggregates yield `ConstantAggregateZero`. Create module-owned literals with
  `module.constants` (`llvm_ir/constant_pool.py`): equal typed scalar encodings
  and immutable literal graphs share one Value and its combined use list.
  Different literal spellings remain distinct. Reference-bearing expressions
  and aggregates stay unpooled because reference resolution can mutate their
  operands; direct constructors and temporary MIR builder payloads also have
  no uniquing guarantee. Do not mutate pooled contents or assume identity
  equality for those unpooled cases (doc/llvm_constants.md).
  `_parse_constant()` checks every constant
  against the type it is expected to have, the way LLVM's
  `convertValIDToValue()` does.
- **Generic MIR constants have native forms**: an integer is `I_IConst`
  (`IConstProperties`), a floating-point value `I_FConst` (`FConstProperties`),
  undef and poison `I_UndefValue` and `I_PoisonValue`, from LLVM-to-MIR
  transfer on; `I_Constant` keeps an LLVM payload only for the others
  (vectors, aggregates, null, constant expressions). Make constants with
  the builders of `isel/rewrite_utils.py` (`emit_iconst()`, `emit_fconst()`,
  `emit_constant()`, ...), which put them into the entry block, or through
  `constant_operation_name()`/`constant_properties()`, and read them with
  `g.int_constant()`/`g.float_constant_bits()`; the parser and the verifier
  reject a scalar payload.
- **Function attributes are checked**: `x86_policy()` refuses a function
  with an attribute it does not know to handle or to be safe to ignore
  (`check_attributes()` in `x86/policy.py`), such as a stack protector. Add a
  new attribute to one of its lists with the reason, rather than dropping the
  check. `llpc` and `scripts/bench.py` compile without hardening for this.
- **Metadata is carried, not interpreted**: `llvm_ir/metadata.py` keeps
  `!DIFoo(...)` nodes as their name and fields, enough to parse and print them.
  Globals, functions, and instructions carry metadata attachments.
  Metadata objects compare and hash by identity and use `object.__repr__`;
  compare their explicit fields when content matters. The identity checks
  include metadata subclasses so a dataclass cannot silently change this.
- **MIR uses block arguments**: contrary to LLVM IR there are no phi
  operations. Isel maps each LLVM `Phi` to a `Block.arguments` entry, fed by
  operands on incoming block edges (see `_add_block_arguments` in
  `x86/isel/__init__.py`).
- **Invokes and landing pads**: an `invoke` is its call as terminator
  (after selection with the `INVOKE` shape): `outs[0]` normal, `outs[1]`
  its landing pad. There is no `landingpad` operation. LLVM-to-MIR
  transfer gives every invoke a landing-pad block of its own
  (`MIBlockProperties.landing_pad`, with what it catches as `actions`,
  printed `landing_pad(cleanup, catch @_ZTIi)`), which has that edge as
  its only in-edge and jumps on to the IR's landing block; the
  `landingpad` value is an argument of that block as its phis are. The
  pad's arguments arrive from the unwinder: before selection the
  exception value `{ptr, i32}` behind the state, after it the
  fixed-register ones (RAX, RDX). The edge feeds them ARBITRARY values
  (`mir/arbitrary.py`), and an edge operand of an ARBITRARY value is
  never transferred; do not replace such an argument by what its edge
  passes (`is_landing_pad()`). Other arguments are ordinary ones, such as
  those the allocator adds for values kept in callee-saved registers
  across the call. See doc/x86_isel.md.
- **Flag-register lifetimes must not overlap**: a flag register such as EFLAGS
  has a single physical instance and cannot reasonably be copied or spilled by
  the allocator. The scheduler moves a flag-defining operation closer to its
  consumer when another definition would overlap its live range. If movement
  cannot solve a conflict, it rematerializes flags locally or across blocks.
  Target hooks in `x86/flags.py` offer cheaper CMP/TEST computations and unfold
  memory comparisons while keeping each load in its original state chain.
  Unsupported recovery and unspillable block arguments are rejected.
  `UNSPILLABLE_REGISTERS` in `x86/regalloc.py` lists the registers this applies
  to.
- **Symbolic addresses**: `SymbolName` from `mir/symbol.py` distinguishes
  global symbol references from arbitrary strings in address operands and
  symbol-reference enumeration. Wrap decoded names at parser and LLVM-to-MIR
  boundaries. It is a `typing.NewType`, so runtime values remain strings;
  block labels, SSA names, and display text keep their existing types.
- **Unscheduled lists have no order**: before `SCHEDULED`, where an
  operation stands in `block.operations` means nothing, with one
  exception: the terminator is the last operation of its block
  (`Block.terminator()`, checked by `ir/verify.py`). Nothing may read
  any other position. A dump shows the definition order
  (`mir/definition_order.py`): every operation behind what it reads,
  effects along their state chain. New operations go in with
  `append_operation()` of `isel/rewrite_utils.py`, which the builders
  there use: at the end, in front of the terminator. Do not search a
  list for the place of an anchor. A pass whose result follows the order
  in which it visits operations, or that asks what stands behind what,
  calls `sort_into_definition_order()` first, and one that walks a use
  list for more than membership sorts what it finds by position: a use
  list holds the order its uses were made in.
  `test/mir/test_mir_roundtrip.py` compiles every input once more with
  the dump read back after each pass and fails if the assembly differs.
- **State values order side effects**: every block also carries a leading
  argument of `StateType`, and side-effecting operations take a state operand
  and produce a state result. This chain is what keeps loads/stores/calls
  ordered — CSE and scheduling rely on it, so a new side-effecting operation
  must thread state or it will be reordered incorrectly.
- **Generated files**: everything in `x86/gen/` (registers, instructions,
  subtarget features and each CPU's features and tuning), `asm2mir/gen/` and
  `llvm_ir/gen/` (the function attributes of intrinsics) is produced by `make generated` from LLVM tablegen JSON dumps and is
  gitignored; intermediate files go to `build/`. Don't edit them. `make` builds the dump itself with the Nix
  flake's `tablegen` package (`flake.nix`, pinned by `flake.lock`, currently
  LLVM 23); see `x86/llvmtables/README`. The same flake pins bench.py's
  compilers and DynamoRIO (doc/bench.md, "Toolchain"), which `make` never
  builds. An instruction gets at least the memory and
  side effects LLVM infers for it (from `-gen-instr-info`), and with them
  state; one that should not take state goes into `NO_STATE` in
  `x86/llvmtables/make_instruction_defs.py` with the reason, and a pseudo
  LLVM guesses side effects for that only loads into `LOAD_ONLY`.
