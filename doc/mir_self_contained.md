# Self-contained MIR

MIR should say everything the backend needs to know about a function. After
`llvm2mir` no LLVM function is reachable from MIR or from the pass driver:
neither the function being compiled, nor the functions it calls, nor its
personality, nor any of its instructions. Whatever a later pass, selection
or the emitter reads is a property of MIR, printed and parsed in `.mi`
files. A capture then runs exactly as the in-memory pipeline does, which
makes it a test that MIR can express what the backend needs.

The LLVM module stays as data, and that part is allowed: a pass or the emitter
may read global variables and their initializers in it, and add data such
as constant-pool entries. Types (`llvm_ir/types.py`) and constants that
mention no global are plain values and stay in MIR as they are.

This document records what is linked today, what the data model replaces
it with, how the cut is enforced, and the steps that get there.

## What reads LLVM today

The audit covered every stage after `llvm2mir` in `cg_test.py`, the helpers
they call, the emitter, capture and restore. Two halves of the pipeline
behave differently.

**After selection nothing reads LLVM.** No pass from `x86_combine` through
`x86_break_false_dependencies` imports `llvm_ir` or reads a payload. They
read MIR and `function.policy`, an `X86Policy` of plain values. x86
operation properties refer to globals by name strings (`ConstantAddress`).
What is left after selection is in the driver and the emitter (part (b)
below).

**From `llvm2mir` up to selection, four routes lead back into LLVM:**

- `g.source_function()` (`isel/matchers.py`). It gives the LLVM `Function`
  through `MIFunction.source_signature`, set only by `restore_context`, or
  through `ABIPlan.source`, set by `plan_x86_abi`, which the driver hands
  `StageContext.source`.
- Payloads (`LLVMSource`) of `g.global`, `g.thread_local` and
  `g.constant`. These are LLVM `GlobalValue`s, callee `Function`s among
  them, and constants whose operands are such globals.
- Origin chains. `GenericAttributes.source`, `LLVMSource.value` and
  `GeneratedSource.origin` lead to the LLVM instruction an operation came
  from. `g.attr()` falls through to its fields.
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

### Where today's MIR and the in-memory function disagree

These are all places where `g.attr()` or a payload read sees more than the
printer writes, so a capture compiles differently from the pipeline:

- `g.attr()` ignores `GenericAttributes.kind` and falls through to the
  anchor instruction. The I_FMul and I_FAdd that `expand_fmuladd` makes
  read the fast-math flags of the `llvm.fmuladd` call, and a `g.ptr_add`
  split off a GEP reads the GEP's `inbounds`/`nuw`. The printer drops both.
- `generic_rewrite._known_defined` reads `return_attributes` only from a
  bare `LLVMSource(Call)`, so on parsed MIR a `freeze` of a noundef call
  result stays.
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

The rule: `llvm2mir` copies every fact out of the LLVM function into MIR,
and from then on passes read only MIR. Facts that are worth having only
until selection, such as argument attributes or the personality, are MIR
properties just the same. The split above only says how long a property
has to survive selection: `x86_select_instructions` copies the (b) facts
onto the function it builds, and drops the (a) ones.

### Function properties

`MIFunction` gets:

- `symbol: SymbolAttributes`. Linkage, visibility, DLL storage class,
  dso_local, unnamed_addr, alignment, section and comdat: the
  `DEFAULT_GLOBAL_ATTRIBUTES` that `g.global` already prints, plus the last
  three. The emitter reads linkage and visibility from it instead of from
  driver arguments, and could start honoring section, comdat and alignment.
- `signature: FunctionSignature`. The LLVM `FunctionType` (varargs
  included), argument and return attributes, and the calling convention.
  These are LLVM types and attribute values, not links. `plan_x86_abi`,
  entry-argument setup, `va_start` and tail calls read it.
  `source_signature`, `ABIPlan.source`, `source_function()` and
  `_synthetic_source` are removed.
- `personality: str | None`. The symbol name, set by `llvm2mir`. Selection
  builds `exceptions` from it, which closes the TODO about captures before
  selection losing the personality.
- `policy`. Computed by the driver from the LLVM function before
  `llvm2mir` and stored on the MIR function by it. Passes read
  `function.policy`, not `state.policy`. It prints as a diff against the
  default policy of the file's triple, not against a policy computed from a
  stub LLVM function, so restoring needs no LLVM function.
- `target: MIRTarget`. Set by `llvm2mir`. Passes take the `DataLayout` from
  it, replacing `state.layout`.

Syntax: symbol attributes go in brackets after the name, spelled as on
`g.global` with defaults omitted. The other properties are entries before
the first block, as `context` is today:

```text
func @f [linkage=internal, unnamed_addr=global] {
  signature fastcc signext i8 (ptr byval(%struct.S) align 8, i32 noundef, ...)
  personality @__gxx_personality_v0
  policy { target_cpu: "core2" }
^entry(...):
```

`signature` is written in LLVM's syntax for a function type with parameter
attributes, and parsed with the LLVM parser's fragment support, as typed
constants already are.

### Symbols

Every global that a function refers to gets one `Symbol` per function: a
MIR object, not an LLVM one. It holds the name and whether it is a function
or a variable, its symbol attributes, its TLS mode and address space. For a
function it also holds the declaration's argument and return attributes and
its linkage, which selection and `select_probabilities` read. `g.global`
and `g.thread_local` payloads become these `Symbol`s. `llvm2mir` copies
constants that mention globals, putting the `Symbol` in place of each
`GlobalValue` operand, so a symbol nested in a constant keeps its
attributes. The `Symbol`s are what identity-keyed CSE and same-base tests
compare.

The table survives selection as `MIFunction.symbols`. x86 operands keep
their name strings, and the emitter spells each name from its symbol's
linkage. That replaces `x86_symbol_names()` over the LLVM module for
functions, and runtime routines made during lowering get symbols of their
own.

It prints once per function, before the blocks:

```text
  symbols {
    @g [dso_local=true]
    @tls [tls=initialexec]
    @memcpy [function, arguments=(noundef, noundef, noundef)]
    @.str [linkage=private, unnamed_addr=global]
  }
```

`g.global` then prints only the name. The `declarations` context goes away.

### Instruction fields

`llvm2mir` copies the fields of each instruction into the operation's
`GenericAttributes`, keeping only values that differ from the defaults.
That is a snapshot, not a link. The fields are those the printer writes
today: `flags`, `align`, `ordering`, `volatile`, call attributes, GEP flags,
predicates. A derived operation gets what its builder gives it and nothing
by fall-through: `expand_fmuladd` passes the flags on explicitly, and the
GEP split sets the flags its parts have. `LLVMSource.value`,
`GeneratedSource.origin` and the fall-through in `g.attr()` are removed.

Metadata stays behind except where a pass interprets it, and there it
becomes an attribute:
- `!unpredictable` becomes `unpredictable=true` on `g.br` and `g.select`;
- `!prof` and the static heuristics on a select become
  `successor_probabilities` on `g.select`, computed in `llvm2mir` while the
  LLVM condition is at hand, as for terminators.

`!dbg` copies are dropped until debug information is emitted.

### Global data

Variables, their initializers and comdats stay in the LLVM module. Passes
reach them through an explicit data handle, a `DataModule` holding the
LLVM `Module`, which looks variables up by symbol name. This is the
allowed link. `lower_memops` reads constant initializers through it, and
pool naming checks names against it.

A `.mi` file carries the data its functions read in a file-level `data`
block: the identified struct types and the global variables whose contents
a pass reads, all in LLVM syntax. In practice these are the variables with
definitive constant initializers that a copy reads. Capture writes it, and
the parser builds a `DataModule` from it. That block replaces the `types`
and `reserved_symbols` context entries.

The constant pool stays as it is: detached LLVM `GlobalVariable`s that
legalization creates, owned by the function and emitted beside it. It
moves out of the context into a `constant_pool { ... }` entry of its own,
in LLVM syntax.

With the signature, the personality, the policy, the symbols and the data
in place, the capture context has nothing left except `defined_values`,
which becomes a first-class entry too, and the context goes away.

## Enforcement

- `llvm2mir` takes the LLVM function, the data handle and the policy, and
  returns a complete `MIFunction`. After it, `StageContext.source` becomes
  a sentinel that raises on any access. Only `x86_strength_reduce`, which
  works on LLVM IR, comes before it.
- The driver then strips the definition from the module. The blocks,
  metadata, function attributes, attribute groups, personality, and prefix
  and prologue data go, so the function is left as a declaration. Whatever
  still reaches it finds nothing to read, so there is no stale answer.
  The `Function` object itself stays, for three reasons:
  - global initializers, aliases and the constants of other functions refer
    to it by identity;
  - the data emitter spells its name;
  - functions transferred later that call it read what a caller reads of a
    callee: type, calling convention, parameter and return attributes,
    linkage and dso_local.

  A new kind of global ("this symbol is defined in MIR") would make every
  `isinstance(..., Function)` fail loudly. But it would have to carry those
  caller facts all the same, which makes it a declaration under another
  name, and every check of a callee's kind would have to learn about it.
  Where the driver needs to know which functions it defines (the function
  numbers for local labels), it keeps its own list instead of asking for
  blocks.
- Stripping catches reads through the function, but not instructions that
  MIR still holds through an origin link: Python keeps those alive with
  their fields. The verifier rule below catches those.
- `MIFunction.source_signature`, `ABIPlan.source` and `source_function()`
  no longer exist, and `plan_x86_abi` takes no LLVM function.
- A verifier rule, enabled in tests, walks every operation's properties and
  the function's fields, and rejects LLVM `Function`, `BasicBlock`,
  `Argument` and `Instruction` objects, along with any constant that has a
  `GlobalValue` operand.
- A test compiles every `.ll` input under `test/` (as
  `test_mir_roundtrip.py` collects them) twice: once directly, and once
  printed after `llvm2mir`, parsed back and continued. The two assemblies
  must be identical. A driver option `--reparse-after=PASS` does the
  reparse, so `scripts/bench.py` can check whole programs the same way.
- `cg_mir` loses its synthetic LLVM function and learns to emit assembly
  from a `.mi` file. The function's name, linkage and visibility come from
  MIR, and symbol spellings from its symbols.

## Migration

Each step keeps the suite green. Each adds a `.mi` test that parses and
reprints the new properties (`--run-pass=`), and, where a pass reads them,
a single-pass `.mi` test showing that reading. Captures checked into
`test/` are regenerated in the step that changes their context.

1. **Target and data layout.** `llvm2mir` sets `MIFunction.target`. Passes
   take their `DataLayout` from the function, and the `state.layout`
   argument goes away after `llvm2mir`.
2. **Function symbol attributes.** Add `MIFunction.symbol` and print it in
   the header. The emitter takes name, linkage and visibility from MIR.
3. **Signature.** Add `MIFunction.signature`, printed as `signature`.
   `plan_x86_abi` reads it, and so do selection's entry arguments,
   `va_start`, tail calls and the `g.attr(entry_arg, "attributes")` path.
   `source_signature`, `ABIPlan.source`, `source_function()` and
   `_synthetic_source` are removed. Varargs and attributes now survive
   captures taken after materialization.
4. **Policy and personality.** `llvm2mir` stores the policy and the
   personality. Passes read `function.policy`. `policy` becomes a
   first-class entry, diffed against the triple's default.
5. **Symbols.** Add the `Symbol` class, `MIFunction.symbols` and the
   `symbols` entry. `g.global`/`g.thread_local` payloads and globals in
   constants become symbols. Callee declaration facts move into them, and
   the `declarations` context is retired. The emitter spells symbols from
   the table, and the table survives selection. If it turns out large, this
   splits into callees first, then variables and nested constants.
6. **Data module.** Add the `DataModule` handle and the file-level `data`
   block. `lower_memops` and pool naming use the handle. `types` and
   `reserved_symbols` leave the context, and the constant pool and
   `defined_values` become entries of their own.
7. **Instruction snapshots.** `llvm2mir` copies instruction fields, and the
   interpreted metadata becomes attributes. Derived operations set their
   flags explicitly. The fall-through in `g.attr()`, `LLVMSource.value` and
   `GeneratedSource.origin` go away, and `_known_defined` and `_rewrite_gep`
   keep only their MIR paths. Code can change here where today's
   fall-through gave an operation flags the printer never showed. Such a
   change is a fix, and each one gets checked.
8. **Enforcement.** The `StageContext.source` sentinel, stripping the
   definition after `llvm2mir`, the verifier rule,
   `--reparse-after`, the whole-input reparse test, and `.mi` to assembly
   in `cg_mir`. `doc/mir_syntax.md` and `doc/mir_tests.md` are updated in
   each step as its syntax lands.
