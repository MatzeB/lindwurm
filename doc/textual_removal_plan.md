# Completing textual API removal

Status and priorities audited on 2026-10-17.

## Target

Passes and analyses should construct, inspect and edit LLVM semantics through
typed objects and handles. They should never need to print an object and parse
it again, or recognize an instruction, operand or property by its source text.
The parser and printer own LLVM spelling and escaping.

Strings which are actual LLVM data remain: symbol names, source filenames,
string attributes, target names, assembly, constraints and metadata strings.
Debug names already live in the module name map rather than value identity.

## Current position

- The alternate textual IR, reader, printer and pass implementations are gone.
  The remaining reader builds the module-owned graph directly and the printer
  follows its typed properties and operand links.
- Commit `763cf20` closes `Opcode`, makes unknown spellings a
  parse error, removes directive pseudo-opcodes and deletes an orphaned source
  file from the retired verifier. Focused tests, linting and four corpus
  replays passed with unchanged per-file acceptance.
- Passes now construct literal constants through typed APIs; numeric conversion
  and zero-initializer normalization also avoid formatting/parsing roundtrips.
- Type/literal/name source helpers now live in the reader and printer, with
  private shared codecs. Semantic values have no source parsing/spelling methods;
  native integer storage is BigInt and needs no decimal representation bridge.
- Module target layouts are now structured, natively editable and printed
  canonically; source specifications are decoded by the reader only.
- Specialized debug kinds, fields and symbols now use bounded tags with
  per-kind schemas. Checked payload/field edits now preserve operand slots and
  validate final graph scopes; deeper debug semantics remain.
- All six ThinLTO definition families now have native payloads in a tagged
  SummaryDefinition enum, including nested function schemas, type-ID resolutions
  and compatible-vtable lists. Generic SummaryValue/SummaryField trees and their
  codecs are removed. Typed maps, integer fields, bounded resolution kinds and
  linked references replace semantic keyword/field strings.

## Remaining work, prioritized

The historical steps below describe what has already landed. Use this list for
the remaining execution order; these are separate, committable work items.

### P0 — Replace ThinLTO's generic semantic trees

Implemented across all families; verification is recorded in doc/log.md. The
former representation blocker was `SummaryValue::Keyword(String)` and optional
string field names. They have been deleted. Native type-ID/devirtualization maps
and compatible-vtable records complete the migration, with per-family source
decoding and checked handle kinds. P1 is the next implementation priority.

1. Inventory the pinned LLVM reader's summary forms and our supported fixtures.
   Define typed payloads for module/global-value/type-ID/compatible-vtable
   entries, plus scalar flags and block counts. Use enums and typed records for
   nested properties; merely replacing strings with interned strings is not enough.
2. Migrate one family at a time, updating native construction, reader, printer
   and validation together. Start with scalar entries and module records, then
   global-value summaries, then type-ID and compatible-vtable records. All have
   migrated, preserving summary handles and forward/recursive resolution.
3. Delete the generic keyword/named-field representation once all supported
   families have migrated. Unsupported semantic forms must produce explicit
   errors, rather than survive as opaque source fragments.

Done when no supported summary needs semantic string matching or a source parser
to construct it. Verify native construction, wrong-kind references, invalid
payloads, recursive references and verified print/reparse for each family.
Record any corpus acceptance changes individually. This was the largest
remaining textual-removal item; ordinary scalar passes did not depend on it.

Coverage follow-up completed: distributed aliases can now represent an omitted
aliasee with an optional native target, accepting and printing aliasee: null.
Present targets retain their existing link/definition checks. P1 is next.

### P1 — Make installed metadata payloads editable through native APIs

Implemented: set_metadata_data replaces installed payloads as well as filling
inline shells, rewrite_metadata_data supports joint value-link edits, and
set_debug_metadata_field handles checked named fields. Native identity, numbering
and item order survive; slots are reindexed/retired with reciprocal uses intact.
Forward construction remains supported and failed edits preserve prior state.
The printer now numbers published anonymous cycles/shared nodes without mutating
their native identities. P2 is the remaining boundary-cleanup priority.

Add checked payload/field replacement while retaining metadata identity.
Changes must preserve reciprocal value uses, correctly reindex or retire sparse
operand slots, and check final types, module ownership and local-value scope,
including consumers reached through other metadata nodes. Preserve forward and
cyclic construction. Rejected edits must leave the module unchanged.

Done when a native client can edit both metadata references/scalars and typed
value inputs, then verify and print/reparse the result without reconstructing
source. Cover shared/cyclic nodes, uses/RAUW, rejected cross-function inputs,
rollback and no-op edits. Keep this bounded; deeper debug semantics are separate.

### P2 — Close and audit the reader/printer boundary

Audit semantic construction, analyses and passes for source parsing, printed-text
matching and format/parse bridges. The current pass search finds only generated
debug-name formatting, which is legitimate string data. Keep that distinction.

Small enum keyword lookup helpers are not an opaque IR representation. However,
compound source codecs still deserve a final placement check: for example,
`FpClassMask::from_str` currently decodes a numeric or whitespace-separated source
form inside `llvm_ir`. Move such grammar to the reader when closing the strict
boundary; retain native bitmask construction and queries in the IR. Classify
remaining spelling flags too, including metadata tuples' `bare` flag: decide
whether canonical serialization removes the need for that semantic-model field
or whether it belongs with separate formatting hints.

Done when the audit accounts for remaining strings and lexical helpers, and a
native construction/edit/analysis example needs no reader/printer calls until
explicit serialization. Then run the full suite, Clippy, relevant corpus replays
and the existing pass comparisons. Compare semantic results where canonical
spelling intentionally differs; retain the exact-output diff as evidence.

## Explicitly outside this cleanup

- Deeper debug referent-class rules, default/flag normalization and DIExpression
  execution semantics. These improve validation/analysis but the existing typed
  tags do not require source strings to use them.
- Full modern LLVM syntax coverage, historical bitcode upgrades and intrinsic
  schema completion.
- Global symbol lifecycle conveniences and a general strength-reduction
  formula/cost solver.

Those tasks remain useful, but are not prerequisites for declaring textual
representation removal complete. After P0–P2, return to pass work and improve
semantic APIs against concrete needs.

## Ordered work

### 0. Finish the existing opcode cleanup

Completed in `763cf20`. Audit both active
callers and orphaned tracked files. Keep LLVM instruction tags bounded; module
directives belong to their own structured objects.

Done when keyword/error/directive regressions pass and corpus acceptance has
no unexplained regression. These checks passed; details are in `doc/log.md`.

### 1. Remove literal text from pass and semantic construction paths

Implemented, with verification recorded in `doc/log.md`.

Use `add_constant_value` with `Constant` and `IntegerValue`; add ergonomic typed
builders only where they improve callers. IntegerValue already supports
`from_bigint`, so countdown arithmetic need not stringify its results.

Migrate DCE, countdown, scaled-address code and public construction examples
away from `add_literal_constant`. Replace the core's own
`Constant::parse(..., "zeroinitializer")` normalization with typed logic.
Preserve integer wrapping, i1 normalization, constant interning and float bits.

Done when passes have no literal parsing or numeric formatting-to-parsing
paths, and typed construction works without reading LLVM source. Check wide
and narrow integers, zero/undef/poison, and existing pass results. This has the
highest immediate benefit for further pass work.

### 2. Establish the reader/printer boundary

Implemented, with API replacements in `doc/llvm_ir_model.md` and verification
recorded in `doc/log.md`.

Move `Constant::parse`, `Constant::spelling`, LLVM literal decoding, type parsing
and source-name escaping to reader/printer modules or shared lexical utilities.
Keep semantic type checks, integer arithmetic and constant normalization in IR.
Replace public textual construction entry points with reader helpers; migrate
callers before deleting the old entry points. Numeric Display implementations
for diagnostics are fine, but semantic algorithms must not depend on them.

Done when constructing and transforming native IR requires no LLVM source
parser, and no pass imports reader/printer helpers. Test native construction,
mutation, verification, printing and verified reparsing together, checking
operand identities/uses as well as output.

### 3. Make the module's data layout a semantic object

Implemented, with verification recorded in `doc/log.md`. The module stores
`Option<DataLayout>`; native configuration is validated, snapshots are infallible,
and source grammar/formatting are in the reader/printer.

The requirement was to replace `Option<String>` storage with a
validated layout object, expose it directly to analyses, and print a canonical
specification. Define behavior for an absent layout and preserve the distinction
between absence and an explicitly empty specification where needed.

Done when semantic queries never reparse the module's layout string and invalid
layouts fail at the API boundary. Verify default/address-space rules and layout
roundtrips. This removes another real semantic dependency on source spelling.

### 4. Type specialized debug metadata

Typed-tag/schema foundation implemented: 31 node kinds, 92 fields and 466 named
symbols from the pinned LLVM sources, with checked native construction and
reader/printer support. Installed-payload editing is implemented in P1 above. Referent-class
constraints, semantic defaults/flags and expression semantics are subsequent
semantic work, not remaining string representations.

The requirement was to replace string kinds/field names in
`MetadataNodeData::Specialized` and keyword lists in `MetadataValue::Keyword`.
Introduce bounded metadata kinds,
field identifiers and typed enums/flags for supported debug forms, using LLVM's
metadata definitions as the inventory. Add per-kind field validation rather
than requiring consumers to interpret those strings. Keep real metadata
strings, generic tuples and existing metadata/value links.

Done when supported specialized metadata can be constructed and queried without
keyword matching. Check forward/cyclic references and value replacement/deletion
as well as debug-heavy roundtrips. This is a sizeable separate work item;
ordinary scalar passes do not need to wait for it.

### 5. Type ThinLTO summary schemas

Implemented across module, flags, block-count, global-value (all nested function
schemas included), type-ID and compatible-vtable definitions. Native typed
payloads replace generic keyword/field trees. Actual byte strings and summary
handles remain. Source decoding checks each family's shape and integer widths;
native references retain ownership and kind checks through forward resolution
and edits. Ordered maps model keyed devirtualization data.

Done when supported summaries need no string field lookup or semantic keyword
matching, with recursive-reference and corpus roundtrip tests. Lowest priority
for the current pass pipeline.

## Completion checks and scope

After each item, run focused semantic tests and relevant roundtrip samples;
run the full Rust suite at the final boundary migration. Audit production code
for parsing/printing used by transformations and for generic keyword storage,
classifying actual string data explicitly rather than banning all strings.
Commit each completed item and record results in `doc/log.md`.

Items 0–3 and the typed-tag portion of item 4 complete the immediate pass-facing
representation cleanup. Item 5/P0 removes the remaining generic semantic keyword
representation. P1 closes metadata editing and P2 checks the final boundary.
Full LLVM syntax coverage, intrinsic upgrades/schema inference, symbol lifecycle
APIs and the general strength-reduction formula/cost solver are separate goals;
they should not expand this cleanup's completion criteria.
