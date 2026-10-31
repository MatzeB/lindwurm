# Self-contained MIR

MIR should say everything the backend needs to know about the functions it
generates code for. After `llvm2mir` no LLVM function definition is
reachable from MIR or from the pass driver: neither its blocks nor its
instructions, its function attributes, its metadata or its personality
reference. Whatever a later pass, selection or the emitter reads about such
a function is a property of MIR, printed and parsed in `.mi` files. A
capture then runs exactly as the in-memory pipeline does, which makes it a
test that MIR can express what the backend needs.

Everything else in the compilation unit stays in the LLVM module and is
data: global variables and their initializers, aliases, comdats, identified
types, module flags, and the declarations of the symbols the code is
linked against: external functions, intrinsics, personality routines. A
pass or the emitter may read these, and add data such as constant-pool
entries. A function defined in MIR keeps a declaration there as well, the
symbol that data and calls refer to. Types (`llvm_ir/types.py`) and
constants are plain values and stay in MIR as they are.

This document records what is linked today, what the data model replaces
it with, how the cut is enforced, and the steps that get there.

## What read LLVM

The audit below is the state the migration started from; the migration at
the end of this document is done, but for emitting assembly from a `.mi`
file.

The audit covered every stage after `llvm2mir` in `cg_test.py`, the helpers
they call, the emitter, capture and restore. Two halves of the pipeline
behave differently.

**After selection nothing reads LLVM.** No pass from `x86_combine` through
`x86_break_false_dependencies` imports `llvm_ir` or reads a payload. They
read MIR and `function.policy`, an `X86Policy` of plain values. x86
operation properties refer to globals by `SymbolName` references in
`ConstantAddress`. `mir/symbol.py` defines this nominal string type;
parsing and selection wrap decoded names at their construction boundaries.
Its runtime representation remains a string.
What is left after selection is in the driver and the emitter (part (b)
below).

**From `llvm2mir` up to selection, four routes lead back into LLVM:**

- `g.source_function()` (`isel/matchers.py`). It gives the LLVM `Function`
  through `MIFunction.source_signature`, set only by `restore_context`, or
  through `ABIPlan.source`, set by `plan_x86_abi`, which the driver hands
  `StageContext.source`.
- Payloads (`LLVMSourceProperties`) of `g.global`, `g.thread_local` and
  `g.constant`. These are LLVM `GlobalValue`s, callee `Function`s among
  them, and constants whose operands are such globals. Integers,
  floating-point values, undef and poison have no payload: `g.iconst`,
  `g.fconst`, `g.undef` and `g.poison` define them.
- Historical origin chains led to the LLVM instruction an operation came
  from, and attribute queries fell through to its fields. These chains have
  since been removed in favor of declared typed property records.
- Driver arguments. `state.layout` is a `DataLayout` from the LLVM module
  and `state.policy` is computed from the LLVM function. Both are passed
  beside the MIR function. `MIFunction.target` is not set until capture.

### (a) Facts only selection needs

These are read from `llvm2mir` up to and including `x86_select_instructions`:

| Fact | Readers | In `.mi` today |
|---|---|---|
| Function type, varargs, argument and return attributes, calling convention | `plan_x86_abi`; selection's entry-argument setup, `va_start`, tail-call checks (byval, sret, return type), the calling-convention fallback | Only before `materialize_x86_abi`, as the `source` declaration in the context. Later captures rebuild a synthetic source that is never variadic, always uses the C convention, and keeps only signext/zeroext |
| Personality | `function_exceptions` (`_isel_eh.py`), `policy.unwind_table` | Not before selection; afterwards in `exceptions` |
| Callee declarations: argument and return attributes, being a function, the name | `plan_x86_abi` call extensions, `_match_tail_call`, intrinsic dispatch by name, `_known_defined` (noundef), `select_probabilities` (local linkage of comparison library calls) | The `declarations` context, for top-level `g.global` ops only |
| Symbol facts of referenced globals: dso_local, TLS mode, address space, name | RIPREL vs GOT vs PLT, the TLS model | Printed on `g.global` / `g.thread_local`, but not for a global inside a constant |
| Initializers of constant global variables | `lower_memops` (constant sources of copies, `llvm_ir/constant_bytes.py`) | No; parsed MIR never folds these copies |
| Instruction fields: flags, alignment, ordering, volatile, call attributes, GEP flags, predicates | Every pass, through `g.attr()` | Printed when the operation has the kind of its anchor instruction; not when it falls through to another kind |
| Metadata: `!unpredictable`, `!prof` on selects | `lower_selects`, `branch_conditions`; `select_probabilities` walks the LLVM condition | No |
| Data layout | Many passes through `state.layout`; selection through `source_function().parent` | The file header, but not on `MIFunction.target` during the pipeline |
| Module symbol names with the pool prefix | Pool naming (`x86/isel/legalize.py`) | `reserved_symbols` |
| Policy inputs: function attributes, module flags, triple | `x86_policy()` in the driver, before `llvm2mir` | Context `policy`, as a diff against a policy computed from a stub LLVM function |

### (b) Facts needed after selection

| Fact | Readers | In MIR today |
|---|---|---|
| Function linkage and visibility | `x86_emit_function` (symbol spelling, `.globl`/`.weak`/`.hidden`) | No; the driver passes them from the LLVM function |
| Function alignment, section, comdat | Nobody: the emitter always uses `.text` and the policy's alignment | No (a gap of its own) |
| Linkage of every referenced symbol: a private global spells `.Lx`, `\x01` names lose the marker | `symbol_names` from `x86_symbol_names(llvm_module.globals)` | No; only the relocation choice survives on operands |
| Constant-pool entries | `x86_emit_globals` with the LLVM `DataLayout` | LLVM `GlobalVariable`s on `MIFunction.constant_pool`, printed as LLVM text in the context |
| Personality, type infos | LSDA emission | `MIFunction.exceptions`, strings |
| Policy | Passes, emitter arguments, `cfi_notes` | `MIFunction.policy`; printed only in the context |
| Function number for local labels | The emitter | Driver state, not a fact of the function; it stays an argument |

The policy, `exceptions` and the constant pool already live on the MIR
function. The function's symbol attributes and the spelling of referenced
symbols are missing.

### Where MIR and the in-memory function disagreed

These are all places where `g.attr()` or a payload read sees more than the
printer writes, so a capture compiles differently from the pipeline:

- The former dynamic attribute reader ignored its opcode tag and fell
  through to the anchor instruction. The I_FMul and I_FAdd that `expand_fmuladd` makes
  read the fast-math flags of the `llvm.fmuladd` call, and a `g.ptr_add`
  split off a GEP reads the GEP's `inbounds`/`nuw`. The printer drops both.
- `generic_rewrite._known_defined` reads `return_attributes` only from a
  bare `LLVMSourceProperties(Call)`, so on parsed MIR a `freeze` of a noundef
  call result stays.
- `select_probabilities` walks the LLVM condition. Parsed MIR has no origin,
  so its select diamonds get no probabilities.
- A global inside a constant payload prints as a bare `@x`. Its TLS mode,
  dso_local and linkage default on reparse, and a TLS variable referenced
  only there becomes an ordinary global.
- `restore_context` relinks only top-level `g.global` payloads to their
  declarations. A function referenced both directly and inside a constant
  becomes two objects, which identity-keyed CSE and same-base tests then
  tell apart.
- `!unpredictable` and copy folding from constant globals are invisible in
  `.mi` (see (a)).

Each of these goes away once the in-memory function holds only what the
printer writes.

## Data model

The rule: `llvm2mir` copies every fact about a defined function out of LLVM
into MIR, and from then on passes read only MIR and the module's data. The
split above says only how long a property has to survive selection:
`x86_select_instructions` carries the (b) facts over to the function it
builds and drops the (a) ones.

### MIModule

`MIModule` (`mir/mimodule.py`) is one compilation unit:

- `target: MITarget`, the triple and data layout of the file header.
- `data`: an LLVM `Module` holding no function definitions. It contains the
  global variables, aliases, ifuncs, comdats, identified types and module
  flags, and a declaration for every function that a variable, a call or
  another function's constant refers to.
- `functions`: the `MIFunction`s that code is generated for, in module
  order. Each one names its declaration in `data`.

`llvm2mir` gets the module and the LLVM definition. The driver makes the
`MIModule` once, keeps the module as its `data`, and has each definition
transferred and then stripped (see Enforcement). A `.mi` file is one
`MIModule`, and `parse_file()`/`print_file()` read and write one;
`MIFunction.module` leads back to it. Passes reach the data layout as
`function.module.data_layout` (also exposed by the checked
`function.data_layout` accessor), in place of the driver's `state.layout`.

The text puts the data in the LLVM syntax that `llvm_print` writes, in a
`data` block after the header and before the functions. That needs no syntax
of our own, and the LLVM parser reads it back as it is:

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

The block ends at a `}` alone at the start of a line, which `llvm_print`
never writes. A declaration for a function defined in MIR keeps its linkage, so
`declare internal` appears. LLVM rejects that, and so the `.mi` reader
accepts it inside `data` only. Capture writes only the data its functions
refer to, closed over initializers, so a single-function test does not carry
a whole module. The driver writes the block before the first function, which
it can do because compiling adds nothing to the module: pool entries belong
to their function.

### Function properties

The declaration in `data` holds what a reference to the function needs. That
is its name and linkage, visibility, DLL storage, dso_local, unnamed_addr,
section, comdat and alignment, and its signature: the function type with
varargs, parameter and return attributes, and the calling convention. MIR
reads these from the declaration as module data and does not copy them:

- The emitter takes the function's name, linkage and visibility from it,
  instead of from driver arguments, and could honor section, comdat and
  alignment.
- `plan_x86_abi`, entry-argument setup, `va_start` and tail calls read the
  signature from it.
- `source_signature`, `ABIPlan.source`, `source_function()` and
  `_synthetic_source` go away.

What belongs to the definition becomes MIR:

- `attributes`: the function attributes that matter to code generation,
  `frame-pointer`, `target-cpu`, `tune-cpu`, `target-features`,
  `optsize`/`minsize`, `uwtable`, `nounwind` and `no-jump-tables`, as LLVM
  attribute values. `check_attributes()` runs on the LLVM function before
  the transfer, as now. Attributes it lists as safe to ignore are dropped.
- `personality`: a reference to its declaration in `data`. Selection builds
  `exceptions` from it, which closes the TODO about captures before
  selection losing the personality.
- `policy`: not printed. `x86_policy()` derives it from MIR alone: the
  function's `attributes` and `personality`, the triple, and the module
  flags in `data`. The driver's options (`configured_policy()`) apply on
  top, and `decide_frame_pointer()` decides the rest from the selected code,
  as it already does. That leaves one derivation path, and replaces the
  diff in captures against a policy computed from a stub LLVM function,
  with its special case for overridden features.

It prints as entries before the first block, the attributes in LLVM syntax:

```text
func @f {
  attributes "frame-pointer"="all" "target-cpu"="core2"
  personality @__gxx_personality_v0
^entry(...):
```

### Symbols

A `g.global` or `g.thread_local` payload, and a global inside a constant,
is the module's own `GlobalValue` in `data`. On parsing, names resolve
against the `data` block, so a global nested in a constant has the same
object and the same TLS mode, linkage and dso_local as in the pipeline. A
function referenced directly and inside a constant is a single object again.
The attributes that `g.global` prints today repeat what `data` says, and
are dropped. The `declarations` context goes away: callee declarations are
in `data`.

x86 operands keep their name strings. The emitter spells each name from the
linkage of its global in `data`, as `x86_symbol_names()` does now. Runtime
routines that lowering calls (`libcalls`, `lower_generic`) stay detached
external declarations, and are not added to `data`, so compiling leaves the
module as it was. A name that `data` does not declare reads back as such an
external declaration, as the parser does today.

### Instruction fields

`llvm2mir` copies each instruction's fields into the operation's declared
property schema; instructions with no semantic properties use plain
`MIOperationProperties`. All schemas are typed records, including the debug
record name. These are snapshots, not links; no dictionary or provenance
chain remains. The fields are those the printer writes
today: `flags`, `align`, `ordering`, `volatile`, call attributes, GEP flags,
predicates. A derived operation gets what its builder gives it and nothing
by fall-through: `expand_fmuladd` passes the flags on explicitly, and the
GEP split sets the flags its parts have. `LLVMSourceProperties` holds only
payloads, `GeneratedSource` is gone, and `g.attr()` reads attributes kept for an
operation of the same kind only, as the printer writes them.

Metadata stays behind except where a pass interprets it, and there it
becomes an attribute:
- `!unpredictable` becomes `unpredictable=true` on `g.br` and `g.select`;
- `!nonnull` becomes `nonnull=true`, and `!range` its bounds, `range=(...)`;
- `!prof` and the static heuristics on a select become
  a `probabilities` attribute on `g.select`, computed in `llvm2mir` while
  the LLVM condition is at hand. Actual edge probabilities belong to the
  block's `MIBlockProperties`.

`!dbg` copies are dropped until debug information is emitted.

### What stays per function

The constant pool stays as it is: detached LLVM `GlobalVariable`s that
legalization creates, owned by the function and emitted beside it. It moves
out of the context into a `constant_pool { ... }` entry of its own, in LLVM
syntax. Pool names step around the symbols of `data`, so `reserved_symbols`
goes away. `defined_values`, the `noundef` arguments, repeated what the
parameter attributes of the function's declaration say, and goes away
(`g.noundef_argument()`). With that, the capture context has nothing left,
and it goes away.

## Enforcement

- `llvm2mir` takes the LLVM definition and the `MIModule`, and returns a
  complete `MIFunction`. On the command line the driver then strips the
  definition to a declaration (`strip_definition()` in
  `llvm_ir/transform.py`, `CGContext.strip_definitions`): the blocks with
  the uses they made, the metadata attachments, the personality, and the
  prefix and prologue data go. Whatever still reaches the function finds
  nothing to read, rather than a stale answer. The `Function` object stays
  as the declaration, because initializers, aliases, calls and constants
  refer to it by identity. Its attributes stay too: functions compiled
  after it read what a caller reads of a callee, such as its memory
  effects, as LLVM keeps them on declarations. What MIR needs of them it
  holds in `MIFunction.attributes`. Callers of `cg_function()` that compile
  a function more than once leave it alone.
- `StageContext.source` is the LLVM function only for the stages before
  the transfer, `x86_strength_reduce` and `llvm2mir`, and None for MIR
  input. `MIFunction.source_signature`, `ABIPlan.source` and
  `source_function()` no longer exist, and `plan_x86_abi` takes no LLVM
  function.
- Stripping catches reads through the function. It does not catch an
  instruction that MIR still holds through some link, since Python keeps
  such an object alive with its fields. The verifier catches those: every
  operation's properties, along their chain, must hold no LLVM
  `Instruction`, `BasicBlock` or `Argument` (`mir/verify.py`).
- `--reparse-after=PASS[,PASS]` or `--reparse-after=all` prints the
  function in hand with its module's data after those passes, parses it
  back, and goes on with what it read: the parsed data, the derived policy,
  the ABI plan recomputed as `cg_mir` does. `test_mir_roundtrip.py`
  compiles every `.ll` input under `test/` that way, stripping definitions,
  reparsing after every pass, and compares the assembly with that of the
  direct compilation; they are identical. `scripts/bench.py` can pass the
  option to check whole programs. Passes that call functions the source
  did not, such as runtime routines and intrinsics of legalized vectors,
  add their declarations to the data (`declare_function()`), so that the
  text names them as it names any other.
- What is left: `cg_mir` still prints MIR at the end of the pipeline
  rather than emitting assembly from a `.mi` file; the reparse path is the
  same code from the parsed function on, so this is driver work only.

## Migration

Each step keeps the suite green and adds a `.mi` test that parses and
reprints what it introduces (`--run-pass=`). Where a pass reads the new
data, a single-pass `.mi` test shows that reading. Captures checked into
`test/` are regenerated in the step that changes them, and
`doc/mir_syntax.md` and `doc/mir_tests.md` follow each step.

1. **MIModule** (done). Add the class, holding the target and the functions, with
   `MIFunction.module`. `parse_file()`, `print_file()`, `cg_test.py` and
   `cg_mir` work on it. Passes take the data layout from
   `function.module.data_layout`; the driver retains `state.layout` only for
   emission, rather than passing it to function-level transformations.
2. **Data.** In three parts:
   - (done) `MIModule.data` and the `data` block. Payloads and nested
     globals resolve against it, and `g.global` prints attributes only for a
     symbol outside it. `mir/module_data.py` collects what the functions
     refer to through `ReferencesSymbols`, which generic payloads and x86
     addresses implement. The interface yields `GlobalValue` objects or
     `SymbolName` references, rather than arbitrary strings.
   - (done) The driver gives its module the LLVM module as data and
     writes, before each function, a data block with what that function
     needs past the earlier blocks.
   - (done) The `declarations`, `types` and `reserved_symbols` context
     entries are gone, and the tests that had them hold data blocks.
3. **The function's declaration** (done). Each `MIFunction` names its
   declaration (`MIFunction.declaration`; `g.function_declaration()`).
   The emitter takes name, linkage and visibility from it, and the ABI and
   selection read the signature from it. `source_signature`,
   `ABIPlan.source`, `source_function()` and `_synthetic_source` go away,
   and varargs and parameter attributes now survive captures taken after
   materialization.
4. **Attributes, personality, policy** (done). `llvm2mir` copies the
   attributes (`POLICY_ATTRIBUTES`) and the personality. `mir_policy()`
   derives the policy from MIR and the module's data, and the `policy`
   context entry goes away. The `exceptions` entry stays for selected
   functions: their type infos are numbered by selection, which the code
   relies on, so they cannot be derived.
5. **Instruction snapshots** (done). `llvm2mir` copies instruction fields
   (`instruction_attributes()`), and the metadata a pass interprets becomes
   attributes: `unpredictable`, `nonnull`, `range`, and the probabilities
   of a select. `g.attr()` honors `kind` as the printer does. Legalization
   and generic rewrites record what they decide as attributes, as the
   parser reads them, so `GeneratedSource` is gone; `LLVMSourceProperties` holds
   payloads only. `_known_defined`, `_rewrite_gep`, the simplifier's value
   tracking and ranges read MIR (`g.gep_of()` stands a GEP in for LLVM's
   offset arithmetic). No code changed for the test inputs.
6. **The rest of the context** (done). `type_infos` and `constant_pool`
   are entries of their own, `defined_values` is read from the parameter
   attributes of the declaration, a pool entry being what
   `g.global` names. `context`, `capture_metadata` and `mir/data.py` are
   gone; `x86/parsed_mir.py` adds a missing declaration and the policy.
7. **Enforcement** (done, but for assembly from `.mi` in `cg_mir`).
   Stripping the definition after `llvm2mir`, the verifier rule,
   `--reparse-after`, and the reparse test over every input.
