# Self-contained MIR

MIR holds the information the backend needs about a function after
`llvm2mir`. Passes read its blocks, SSA values, typed operation properties
and function properties, together with the compilation unit's module data.
They do not use the LLVM definition's instructions, blocks or arguments.
Printing and parsing a `.mi` file preserves the information needed to resume
the pipeline and produce the same assembly.

Module data uses the LLVM data model: global variables and initializers,
aliases, ifuncs, comdats, identified types, module flags, file-scope assembly
and symbol declarations. LLVM types and constants are also retained where
MIR needs them. LLVM function definitions are kept outside this shared data.

## Compilation unit

`MIModule` (`mir/mimodule.py`) owns:

- `target`: the `MITarget` triple and data-layout declarations.
- `data`: the LLVM module containing the compilation unit's data and
  symbol declarations, or `None` for a module that needs no data.
- `data_layout`: the resolved layout for the declared MIR target.
- `functions`: the `MIFunction`s currently owned by the compilation unit.

`MIFunction.module` leads back to its owner. Function-level passes read the
layout through `function.data_layout`. A driver that compiles functions
individually adds each function when transferring it and removes it after
compilation; the module can hold only the functions in flight.

A `.mi` file is one `MIModule`. `parse_file()` reads it and `print_file()`
writes it. The target declarations precede a `data` block in LLVM syntax:

```text
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "..."
data {
%struct.S = type { i32, ptr }
@table = internal constant [2 x ptr] [ptr @f, ptr @g]
@tls = external thread_local(initialexec) global i32
declare internal fastcc signext i8 @f(ptr byval(%struct.S) align 8, ...)
declare void @g()
declare i32 @__gxx_personality_v0(...)
!llvm.module.flags = !{!0}
!0 = !{i32 8, !"PIC Level", i32 2}
}
g = import generic
x = import x86
func @f {
  ...
}
```

An optional `addrsig ["f", "g"]` line follows the target declarations.
It stores the symbols with significant addresses and LLVM IR uses before
transfer strips the bodies. Resuming with `-addrsig` emits the stored
list. The data block includes declarations for those symbols.

The block ends at a `}` alone at the start of a line. `llvm_print` writes
the data and the LLVM parser reads it. A declaration for a function defined
in MIR preserves its linkage, including `declare internal`; the `.mi`
reader permits this inside `data`.

The data block keeps `!llvm.ident` for the ELF assembly footer. Frontend
identities use LLVM's assembler string escaping and appear in metadata
order before Lindwurm's identity, once per distinct byte string.

Capture includes the data its functions reference, closed over constant
initializers. When a module has file-scope assembly, its first data block
retains all symbol declarations and global variables, since the assembly
can name them without an IR reference. The capture still contains only the
selected MIR function bodies. `mir/module_data.py` discovers IR references
through `ReferencesSymbols`, implemented by generic payloads, TLS preparation
properties and x86 addresses. References are `GlobalValue` objects or
`SymbolName` values. The latter is a nominal string type from
`mir/symbol.py`, constructed at parsing and selection boundaries.

## Function properties

`MIFunction.declaration` identifies the function's symbol in module data.
It supplies linkage, visibility, DLL storage, dso_local, unnamed_addr,
section, comdat, alignment and the function signature. The signature
includes varargs, calling convention, and parameter and return attributes.
ABI planning, entry setup, `va_start` and tail-call checks read this
declaration. The emitter reads the symbol's emission attributes from it.

Definition-specific information belongs to the MIR function:

- `attributes`: code-generation attributes such as `frame-pointer`,
  `target-cpu`, `tune-cpu`, `target-features`, `optsize`, `minsize`,
  `uwtable`, `nounwind` and `no-jump-tables`, using LLVM attribute values.
- `personality`: the personality constant, referring to module data.
- `policy`: the target policy derived from the function, target and module
  flags. `x86/policy.py:mir_policy()` derives the x86 policy; driver
  overrides apply on top, and frame-pointer selection resolves the policy
  for the selected code. The policy is derived when parsing captures.
- `exceptions`: selected unwind information, including the numbered type
  infos used by selection and emission.

Attributes and personality print before the first block:

```text
func @f {
  attributes "frame-pointer"="all" "target-cpu"="core2"
  personality @__gxx_personality_v0
^entry(...):
```

A MIR function without an explicit declaration gets one reconstructed by
`x86/parsed_mir.py`. Entry and exit signatures provide its parameter and
return types; captures retain declarations where ABI details require them.

## Symbols and constants

A generic global payload, including a global nested in a constant, refers
to the module's `GlobalValue`. Parsing resolves names against `data`,
preserving identity, linkage, TLS mode, address space and initializers.
`g.global` prints additional symbol attributes only when module data does
not supply them.

Selected x86 operands carry decoded `SymbolName` references. The emitter
uses module data to choose symbol spelling and relocations. Lowering can
introduce declarations for runtime routines and intrinsics through
`isel/rewrite_utils.py:declare_function()`. A name without a declaration in data
can be represented by a detached external declaration.

Generic scalar constants use `IConstProperties` and `FConstProperties`;
undef and poison have empty properties. Other constant, global and metadata
payloads use `LLVMSourceProperties`. See `doc/isel.md` for their construction
and querying interfaces.

Constant-pool entries are detached LLVM `GlobalVariable`s owned by the
function and emitted beside its code. They print in a per-function
`constant_pool` block using LLVM syntax. Pool names avoid symbols already
present in module data.

## Instruction properties and metadata

Every generic operation declares its property schema through
`MIOperationName.properties_type`. `llvm2mir` snapshots the instruction
fields into the corresponding typed record. Operations whose meaning is
entirely in operands, result types and CFG edges use plain
`MIOperationProperties`.

The records contain flags, predicates, alignment, ordering, call information
or other fields appropriate to the opcode. Builders copy semantic fields
only when rebuilding the same opcode, except a memory access's alias facts,
which describe the source's bytes and are copied only when given. Readers use `op.props(PropertiesType)`
for checked, typed field access; updates use the declared record fields. `mir/verify.py` delegates property checks to
`isel/generic_verify.py`, which checks the declared type and dispatches field
checks through `isinstance` on property classes.
Opcode-specific tables supply predicate and flag restrictions where their
meaning differs between instructions. `doc/isel.md` specifies each schema.

LLVM attachments carry kind IDs in LLVM's fixed order. The source module
registers custom names on first use, and the LLVM printer writes those names.
Metadata interpreted by a pass is represented explicitly in MIR:

- `!unpredictable` becomes a boolean property on branches and selects.
- `!prof` branch weights on a select become its `probabilities`, marked
  `profiled`.
- `!nonnull` and `!range` become value facts on the relevant records.
- `!tbaa`, `!alias.scope` and `!noalias` on loads and stores become the
  `tbaa`, `alias_scopes` and `noalias_scopes` fields of
  `MemoryAccessProperties` (`llvm_ir/alias_metadata.py`). A tag holds the
  type path that LLVM's rules look at, and a scope list holds (scope,
  domain) pairs, each type, scope and domain named by its `!N`. A module
  shares equal facts across operations and prints them inline
  (doc/memory_disambiguation.md).
- `!prof` and static estimates for a select become its true/false
  `probabilities`, computed during transfer while its LLVM condition is
  available. Actual edge probabilities belong to the block's
  `MIBlockProperties`.

Debug records do not become operations: the pipeline's first stage takes
the function's subprogram and the variables its records name off the LLVM
function, the transfer puts them on `MIFunction.debug`, and the data block
holds the debug metadata they and `!llvm.dbg.cu` reach (doc/debug_info.md).
`g.dbg_record`, with `DbgRecordProperties`, stays an opcode of MIR text.

## Enforcement and validation

The command-line driver strips a transferred LLVM definition to its
module-data declaration (`strip_definition()` in `llvm_ir/transform.py`,
controlled by `CGContext.strip_definitions`). Its blocks, instruction uses,
metadata attachments and definition-specific references are removed. The
`Function` object and declaration attributes remain because globals,
constants and callers refer to that symbol. Callers that compile an LLVM
function repeatedly can leave stripping disabled.

`StageContext.source` is supplied for LLVM stages preceding MIR. MIR
stages use `MIFunction` and its module; `plan_x86_abi()` takes no LLVM
function definition. The MIR verifier rejects LLVM `Instruction`,
`BasicBlock` and `Argument` objects in operation payloads.

`--reparse-after=PASS[,PASS]` or `--reparse-after=all` prints a function with
its referenced module data, parses it back and resumes with the parsed
data and derived policy. For a multi-function MIR file the other functions
stay in their original module. Emit its data once using the original set of
defined names even after the last function has moved to a parsed module.
`test/mir/test_mir_roundtrip.py` exercises this across the `.ll`
corpus and compares assembly with direct compilation.
`scripts/bench.py` can pass the option for whole-program checks.

`cg_mir()` runs the requested stages on parsed MIR and verifies their
results. It prints MIR at intermediate boundaries or assembly when the
selected stages reach emission. See `doc/mir_tests.md` for capture commands
and `doc/mir_syntax.md` for the file grammar.
