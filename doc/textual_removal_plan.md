# Completing textual API removal

Status and priorities audited on 2026-10-17.

## Current decision and next priorities

The textual representation migration is complete; no further representation
rewrite is a prerequisite for returning to passes. A fresh source search confirms
that reader/printer references under llvm_ir are documentation or test code,
and llvm_passes has no such dependencies. Source I/O remains public by design.

Prioritize subsequent work as follows:

1. **Resume strength reduction against Python.** Classify the broader sample's
   mismatches by transformation stage, select a minimal reproducer for the
   largest missing family, and implement that family through native APIs.
   Commit each family with native graph/use checks and Python comparisons.
   The existing 18/19 fixture matches (after ignoring local names) leave one
   equivalent data-layout spelling difference; they do not establish general
   solver parity. The broader 24-file sample had 3 matches, 20 mismatches and
   1 Python-unsupported case, with no Rust execution errors.
2. **Improve IR APIs against concrete pass needs.** Add missing queries,
   construction/edit operations and semantic checks when a transformation
   exposes the need. Defer unrelated modern syntax, deep debug semantics and
   intrinsic-schema expansion to separate work items.
3. **Finish optional API conveniences as bounded items.** A typed DIArgList
   construction/edit helper is currently in progress. Generic native metadata
   construction already supports argument lists, so this helper is not a textual
   removal blocker. Finish its focused tests and commit separately if retained;
   do not expand it into full debug-info validation.
4. **Keep broader LLVM coverage on a separate backlog.** Deep debug referent
   rules/expression semantics, remaining module-flag constraints, intrinsic
   schemas/upgrades and historical syntax compatibility are semantic coverage
   projects. Pick them when a pass or corpus failure demonstrates a need.

### Latest boundary audit

A fresh search of src/llvm_ir and src/llvm_passes for reader/printer imports,
source parsing/spelling methods, generic keyword-string payloads and retired
syntax paths found only documentation examples and test code using source I/O.
There are no such dependencies in production pass code. Opcode tags, linked
values, structured data layout, debug tags and ThinLTO payloads have already
migrated. The remaining actual LLVM strings are intentional data.

Textual removal therefore has no outstanding implementation prerequisite.
Keep the P0–P2 completion criteria below closed. For the next pass family, the
acceptance gate is native construction/transformation, valid operand/use links,
rollback on rejected edits, verified print/reparse, and Python comparison of
minimal fixtures plus the affected corpus sample. General strength-reduction
parity remains open; the recorded fixture/sample counts are historical evidence,
not a new comparison run from this audit.

For pass changes, check native construction and transformation without source
parsing, operand/use invariants, rejected-edit rollback, verified print/reparse
and the affected Python comparisons. Run focused tests and lint per item;
reserve broader corpus/full-suite gates for changes that affect shared IR or
the reader/printer boundary. Remaining actual names, strings and assembly are
LLVM data and need no removal.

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

## Completion status

P0–P2 are complete. Their requirements and execution order are retained below
for reference. Verification and limitations are recorded in doc/log.md; the
broader LLVM-IR expressiveness goal remains active.

### P0 — Replace ThinLTO's generic semantic trees

Implemented across all families; verification is recorded in doc/log.md. The
former representation blocker was `SummaryValue::Keyword(String)` and optional
string field names. They have been deleted. Native type-ID/devirtualization maps
and compatible-vtable records complete the migration, with per-family source
decoding and checked handle kinds. P1 and P2 have also landed.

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
Present targets retain their existing link/definition checks. P1 has also landed.

### P1 — Make installed metadata payloads editable through native APIs

Implemented: set_metadata_data replaces installed payloads as well as filling
inline shells, rewrite_metadata_data supports joint value-link edits, and
set_debug_metadata_field handles checked named fields. Native identity, numbering
and item order survive; slots are reindexed/retired with reciprocal uses intact.
Forward construction remains supported and failed edits preserve prior state.
The printer now numbers published anonymous cycles/shared nodes without mutating
their native identities. P2 is also complete.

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

Small enum keyword lookup helpers are not an opaque IR representation. Compound
source grammars and spelling-only fields still belong at the I/O boundary.

Implemented: FP-class mask and calling-convention codecs live in the
reader/printer, native RISC-V vector-length construction/queries are available,
and metadata tuples no longer carry the spelling-only `bare` flag. Legacy bare
input is accepted and output is canonical `!{...}`. The native_ir example and
introductory doctest construct/edit IR without a source reader. The audit is
recorded in llvm_ir_model.md. All-target Clippy and the full suite pass (844 tests,
111 targets); four corpus replays retain identical per-file acceptance. The
Python fixture comparison retains its prior single layout-spelling diff after
ignoring local names. Detailed evidence is in doc/log.md.

P2 followed this order:

1. **Finish the existing boundary migration.** Check public fragment readers and
   module parsing agree on accepted forms, especially RISC-V length tokens.
   Add boundary regressions covering FP masks, calling conventions and canonical
   tuple output. Keep native constructors independent of the source readers.
2. **Prove native use end to end.** Add a small example that constructs a module,
   edits linked values/metadata, inspects uses and runs an existing pass without
   parsing LLVM source. Serialize only at the end; verify/reparse that output in
   the integration gate. No new pass algorithm is required.
3. **Close the audit.** Inventory production semantic/pass dependencies on source
   parsing, printed-text matching, compound codecs and spelling flags. Classify
   legitimate strings (names, byte strings, attributes, assembly, constraints).
   Document permitted bounded enum lookup helpers and diagnostic formatting.
   Resolve concrete remaining semantic-text dependencies before declaring done.
4. **Run the final gates and commit.** Run focused regressions, formatting,
   all-target Clippy and the complete Rust suite. Replay the existing four corpus
   manifests and compare acceptance per file. Run the existing Python strength-
   reduction comparisons; retain exact diffs where canonical spelling differs.
   Record evidence and API migrations in the model documentation and log, then
   commit the completed migration.

Done when no supported semantic object or pass needs a source fragment to
construct, query or edit its data; the audit accounts for remaining lexical
helpers/strings; and native-use and regression gates pass. An LLVM source parser
and printer naturally remain public I/O APIs.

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
