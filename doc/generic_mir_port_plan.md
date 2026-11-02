# Plan: typed generic MIR in Rust

Source: `~/dev/llparse/isel/generic_ops.py` (592 lines) with its companions
`generic_symbols.py` (50), `generic_verify.py` (276), `generic_print.py` (316) and
`generic_parse.py` (676). Consumers, which this plan sequences but does not cover in
detail: `matchers.py` (307), `rewrite_utils.py` (201), `rewrite.py` (281),
`generic_simplify.py` (353) with `isel/simplify/`, `generic_rewrite.py` (2283),
`llvm2mir.py` (857), `legalize.py`, `isel.py`.

## 1. What the Python definition is

**Opcodes.** 89 `OperationName`s in namespace `generic` (`g.add`, `g.load`, ...), each
with traits (`TERMINATOR`, `KEEP`, plus the jump-table and block-address terminators from
`mir/`), a *properties type*, and no register constraints: operands are typed by
semantic types, not register specs. Families:
- terminators: `return unreachable br switch jump_table indirect_br resume invoke
  inline_asm_call_br builtin_call_br catch_switch catch_ret cleanup_ret`
- memory: `alloca load store gather atomic_cmp_xchg atomic_rmw fence`
- calls: `call builtin_call inline_asm_call invoke landing_pad catch_pad cleanup_pad`
- scalar/vector: 18 binops (`BinOpProperties`, flags per opcode), 17 casts
  (`CastProperties`), `icmp fcmp select fneg freeze`, `extract/insert_element`,
  `shuffle_vector`, `extract/insert_value`, `gep ptr_add`, `va_arg`
- legalization helpers: `join_integers extract_integer umul_high add_carry sub_borrow
  zext_in_reg sext_in_reg bit_test bswap`
- constants: `iconst fconst undef poison constant global thread_local metadata_as_value`
  (payload first, no key; `constant` holds only what has no opcode of its own)
- `dbg_record`.

**Property records.** 26 dataclasses derived from `MIOperationProperties` (which also
holds `operand_constraints`). The opcode names its record class; the verifier checks the
instance matches. Common fields: `flags` (LLVM instruction flag bits), `operation_bits`
and `memory_bits` (legalized width), `nonnull`/`range`/`unpredictable` value facts,
`probabilities`, `align/volatile/ordering/sync_scope`, call fields (`function_type`,
`calling_convention`, `tail_kind`, attributes, bundles, ...), GEP/alloca/landing-pad
payloads, `IndicesProperties`. Records are mutable; some are hashable for CSE.

**Types.** `LLVMValueType(llvm_type, abi_extension)` (printed `llvm<i32>`) and
`LegalizedScalarType(source_type, carrier_bits)` (printed `i32<i5>`), both
`RegisterValueType`s that may carry a fixed register constraint (`i32[x.rdi<sub_32bit>]`).
Ordering types `state`, `anti_dependency` come from `mir/`.

**Closed symbol sets** (`generic_symbols.py`): predicates (unqualified `$g.slt`),
orderings, tail-call kinds, landing-pad clauses, linkage, visibility, dll storage,
unnamed_addr, TLS mode. Spellings are explicit and stable, not derived from enum names.

**Text format** (doc/mir_syntax.md): `g.op [name=value, ...] %operands`, attributes sorted,
omitted when equal to `DEFAULT_ATTRIBUTES`; constants/globals payload-first; float
literals as C hex floats; `num_arguments` printed only when operand bundles follow the
arguments; `bits` printed only when the types do not imply it.

**Verification** (`check_generic_properties`): record class matches the opcode, per-field
range/type checks, allowed flags per opcode, predicate sets for `icmp`/`fcmp`, select
probabilities sum, landing-pad clause count equals clause operands, no payload that
refers into an LLVM function, no payload for constants that have an opcode.

## 2. Where the Rust port stands

`src/ir` (core SSA IR) and `src/mir` (1990 lines: parse, print, scan, verify, dead code)
exist. Generic operations are an untyped shell:
- `generic_operation(name)` splits a hard-coded name list and adds traits by string
  compare. No properties type per opcode.
- `OperationProperties { payload: Option<DataValue>, attributes: BTreeMap<String,
  DataValue>, operand_constraints, successor_probabilities }`: every attribute is a
  string-keyed `DataValue`; only `pred` is checked by the verifier.
- `mir::Type::Llvm(String)` keeps the LLVM spelling as text. There is no
  `LegalizedScalarType`/ABI extension and no fixed-register form in generic types.
- The parser only accepts the `generic` alias; the x86 dialect is out of scope here.

Available on the Rust side to build on: `llvm_ir::Type` (structural, hashable, with
`Identified`/`Named` for nominal types), `Predicate`, `AtomicOrdering`, `TailCallKind`,
`LandingPadClause`, `OperandBundle`, `Attribute`, `Linkage`, `Visibility`,
`ThreadLocalMode`, `UnnamedAddr`, the instruction flag structs, `llvm_parse` and
`llvm_print` for types, constants and float literals.

## 3. Design decisions to settle first

1. **Typed properties.** Replace the attribute map by one closed enum
   `GenericProps { None, IConst, FConst, LlvmSource, DbgRecord, Cast, BinOp, Compare,
   Select, FNeg, Branch, Indices, LandingPad, CatchSwitch, Gep, Alloca, Load, Store,
   Gather, AtomicCmpXchg, AtomicRmw, Fence, Call(CallProps) ... }`, with `CallProps`
   shared by call, builtin, asm and invoke (builtin/asm add a variant payload). A closed
   enum gives exhaustive matches and derives `Eq`/`Hash` for CSE. Keep `Context`'s
   `Box<dyn Any>` slot but store one `MirProps { generic: GenericProps,
   operand_constraints, successor_probabilities }` so that machine dialects can add
   their own enum later without touching generic code. Recommended over per-record
   `dyn Any` types.
2. **Opcode registry.** One static table `OpInfo { spelling, traits, props_kind,
   control_flow }`, indexed by a `GenericOp` enum, replacing the `NAMES` string.
   `OperationName` stays the core-IR identity (`Arc<OperationName>`), obtained from the
   table. Allowed-flag tables (`BINOP_ALLOWED_FLAGS`, ...) live next to it.
3. **LLVM types in MIR.** Use `llvm_ir::Type` directly in `Type::Llvm(llvm_ir::Type)`.
   `Identified` types must be resolvable in MIR without the LLVM module: carry a small
   `TypeTable` (names to bodies) in `mir::Module`, filled from the `data {}` section
   or from type definitions in the file (check what Python prints in that case).
4. **Constants and globals.** `LLVMSourceProperties.value` is an LLVM constant. Python
   pools them; the printed form is self-contained text. Rust: keep a canonical typed
   representation parsed by `llvm_parse` (owned `GenericConstant`), not a `ValueId`
   into a LLVM `Module`. First step may store the canonical text and validate it by
   parsing; second step swaps in the parsed value.
5. **Flag bits.** Reuse Python's flag-bit layout (`ALLOWED_FLAGS`, `FLAG_KEYWORDS`) as a
   small `bitflags` set in `mir` rather than the `llvm_ir` flag structs, so printing and
   the allowed-flag checks stay table driven and match the text format.
6. **Symbols.** One macro-generated `enum` per namespace with explicit spellings and the
   unqualified-predicate rule; generated from `generic_symbols.py` by a script and
   checked in CI for drift.
7. **Generation vs hand port.** Emit the opcode table, record schemas, defaults and
   symbol sets from Python with a script (`scripts/generate_generic_mir_tables.py`),
   like the existing intrinsic tables, so the Rust definition cannot drift while Python
   still moves. Hand-write the verifier, printer and parser.

## 4. Phases

Each phase ends with `cargo test` green and a differential check against Python.

**P0 ground truth (small).** `scripts/generate_generic_mir_tables.py` dumps from Python:
opcode name, namespace, traits, properties class and field list (name, type, default),
allowed flags, predicate sets, symbol namespaces, `DEFAULT_ATTRIBUTES`. Also
`scripts/generate_generic_mir_expectations.py` runs Python parse then print over the
corpus (`test/mir/*.mi`, outputs of `cg_test.py --stop-after=isel.llvm2mir.llvm2mir` on
`test/inputs` and `test/x86`) and records the canonical text, the field values and the
verifier's messages. Deliverable: fixtures under `tests/fixtures/generic_mir/`.

**P1 registry and typed properties.** `src/mir/generic/{ops,props,symbols}.rs`:
`GenericOp`, `OpInfo`, `GenericProps`, symbol enums, defaults. Port `generic_properties()`
(rebuild from attributes, copy semantic fields, reject unknown fields). The old
`generic_operation()` becomes a thin lookup. Unit tests compare the table with the P0
dump.

**P2 value types.** `Type::Llvm(llvm_ir::Type)`, `LegalizedScalar`, fixed-register
constraint (parsed and printed, checked later with registers), `ABIExtension`. Parser
and printer for `llvm<...>`, quoted function/target types, `i32<i5>`, `i32[x.rdi<...>]`.
Keep reading the old `Type::Scalar` spellings.

**P3 verifier.** Port `check_generic_properties` field by field into
`src/mir/verify.rs` (or `generic/verify.rs`), reporting through the existing verify
context. Cases: record/opcode match (now structural), flags per opcode, predicate sets,
select probabilities, landing-pad clause count, memory/binop width, GEP/alloca/atomic
fields, constant payload rules. Negative tests come from P0 (each Python message).

**P4 text format.** Rewrite attribute parsing and printing on top of `GenericProps`:
sorted `name=value`, default omission, payload-first constants and globals, float
literals via `llvm_ir` float formatting (exact encodings, `inf/qnan/nan(0x5)`), call
fields with `num_arguments` rule, `bits`/`memory_bits` omission rule, probabilities
placement, `$g.` symbols with the unqualified aliases and the `null` / `none` hint.
Gate: parse then print is the identity on the P0 corpus and equals Python's output.

**P5 module data and constants.** `data { ... }` globals/constants referenced by
`g.global [@name]`, `g.constant [constant="..."]`, `metadata_as_value`, TLS globals;
`constant_globals` (which symbols a payload references) for dead-data pruning.

**P6 queries and construction helpers.** Port `matchers.py` and `rewrite_utils.py` as
typed accessors on `GenericProps` (logical types, `data_inputs`, `constant_source`, wrap
LLVM constants). These are the API every later pass needs, so they come before any
pass.

**P7 consumers (separate plans, in this order).** (a) `llvm2mir` frontend over the Rust
`llvm_ir` (857 lines, depends on P1 to P6 and on the preparation passes in
`isel/preparation.py`, which the Rust side partly has); (b) `generic_simplify` and
`isel/simplify/` (rules come from combinespec specifications, so generate Rust from the
same specs rather than hand port); (c) `generic_rewrite` (2283 lines, split by rule
family, each with a differential test); (d) legalization and x86 selection, which also
need register classes and the x86 dialect.

## 5. Validation

- Differential tables (P0 to P1) and differential text (P4) against current Python
  `main`; regenerate fixtures with the script, as with `generate_lsr_*_expectations.py`.
- Round trip of every `.mi` under `test/` and of the generic MIR produced by Python
  for `test/inputs/*.ll`.
- Property tests on the verifier: mutate one field of each record and require the
  Python message class.
- A drift check in CI: regenerate tables, fail if the checked-in Rust tables differ.

## 6. Risks and open questions

- **Python moves.** Opcodes and record fields change weekly; the generated tables plus
  a drift check are the mitigation. Agree with the Python orchestrator which fields are
  stable.
- **Mutable records.** Passes mutate properties in place (`replace(...)`, `props()`);
  the Rust passes will need `properties_mut` borrow patterns; check the `Context`
  borrow story early with one pass (dead code, already ported).
- **LLVM constant ownership** (decision 4) and **nominal types** (decision 3) are the
  two places where Python relies on shared objects; settle them before P2.
- **Hash/Eq semantics.** CSE (`cse.py`) relies on `unsafe_hash` of records; confirm
  which fields are excluded (`operand_constraints`) before deriving `Hash`.
- **Scope of the dialect parser.** The Rust parser accepts only the generic alias;
  x86 lives in a later plan, but fixed-register type syntax must already parse.
- **Size.** Definition, verifier, printer, parser, symbols: about 1900 Python lines,
  roughly 3000 to 4000 in Rust with tables. The consumers (P7) are about 4000 Python
  lines more, with `generic_rewrite.py` alone 2283.
