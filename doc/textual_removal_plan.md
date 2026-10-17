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
  per-kind schemas. Deeper debug semantics and payload editing remain.
- ThinLTO summary fields still contain generic semantic keywords.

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
reader/printer support. Remaining work includes referent-class constraints,
semantic defaults/flags, expression semantics and installed-payload edits.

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

Summary references and entry kinds are already linked/typed, but
`SummaryValue::Keyword` and named field trees remain generic. Replace those
semantic keywords/fields with typed payloads per summary kind and validate their
shapes. Retain actual byte strings and summary handles.

Done when supported summaries need no string field lookup or semantic keyword
matching, with recursive-reference and corpus roundtrip tests. Lowest priority
for the current pass pipeline.

## Completion checks and scope

After each item, run focused semantic tests and relevant roundtrip samples;
run the full Rust suite at the final boundary migration. Audit production code
for parsing/printing used by transformations and for generic keyword storage,
classifying actual string data explicitly rather than banning all strings.
Commit each completed item and record results in `doc/log.md`.

Items 0–3 complete the immediate pass-facing cleanup. Items 4–5 finish the
remaining generic semantic keyword representations across the supported model.
Full LLVM syntax coverage, intrinsic upgrades/schema inference, symbol lifecycle
APIs and the general strength-reduction formula/cost solver are separate goals;
they should not expand this cleanup's completion criteria.
