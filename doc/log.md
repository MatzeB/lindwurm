# Work log

Completed chunks and their verification results live here. The [README](../README.md)
describes the current interfaces; [TODO](../TODO.md) tracks remaining work.

## 2026-10-15 — Shared GEP wrap flags

- Extended typed GEP properties with `nusw`, `nuw`, and an arbitrary-precision
  byte range for constant expressions. Instruction parsing and printing now
  handle `nusw` and `nuw`; `inbounds` canonicalizes over `nusw`.
- Added integer ordering needed to validate byte ranges. Focused graph tests,
  formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Byte string constants

- Added structured LLVM `c"..."` byte strings for fixed arrays of `i8` or
  `b8`, including two-digit hex escapes and nested aggregate elements.
- Parsing checks array length; printing emits canonical byte escapes from
  stored bytes. The string fixture matches Python's output, and full Rust
  tests, formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Aggregate constants with element uses

- Added `zeroinitializer` and array, vector, struct, packed struct, and nested
  aggregate constants to the editable graph. Aggregate elements own operand
  slots, so global and function references inside them have reciprocal uses
  and participate in RAUW.
- The direct parser resolves nested constant values after top-level symbols;
  the printer builds aggregate text recursively from linked elements. An
  empty-struct type printing bug was fixed along the way.
- The aggregate fixture matches Python's output. Full Rust tests, formatting,
  and Clippy passed in `nix develop`.

## 2026-10-15 — Globals as graph users

- Added module-owned global definitions and declarations with type,
  constness, optional alignment, and an initializer operand. Operand owners
  now distinguish instructions from globals, so a function or global used by
  an initializer has a reciprocal use and participates in RAUW.
- The parser resolves forward global/function references in initializers;
  the printer emits linked values. The global fixture matches Python, and
  tests cover cross-function rejection and global use replacement.
- Full Rust tests and formatting passed; Clippy passed after factoring the
  parsed-global fields into a named type.

## 2026-10-15 — Linked direct and indirect calls

- Added typed call properties for return and argument types. Callees and
  arguments are operand links, so replacing a callee updates use lists and
  printed IR. Direct targets are checked against declaration or definition
  signatures; incompatible edits fail before changing links.
- Deferred function operand resolution until all top-level symbols exist,
  allowing a call to reference a later declaration. The call fixture covers
  direct, indirect, variadic, and forward calls and matches Python output.
- Full Rust tests, formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Structured function declarations

- Added declaration and variadic flags to graph functions. The direct parser
  accepts unnamed declaration parameters and prints definitions and
  declarations from the same ordered module item list.
- Verification rejects blocks on declarations and empty definitions. The
  declaration fixture matches Python's canonical output; full Rust tests,
  formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Mutable phi incoming pairs

- Added `append_phi_incoming` and `remove_phi_incoming` to support CFG edits.
  Removed operand slots now become invalid handles; surviving slots keep their
  handles and get updated positions. Erasing an instruction also invalidates
  its old operand handles.
- Tested reverse uses, verifier behavior while edge counts differ, and a
  restored valid phi after edits. Full Rust tests, formatting, and Clippy
  passed in `nix develop`.

## 2026-10-15 — Editable load and store

- Added structured ordinary and volatile `load`/`store`, with alignment in a
  typed memory property and pointers and stored values as graph operands.
- Checked pointer roles, typed-pointer pointees, alignment powers of two,
  use lists, and dominance after memory operand edits. Atomic ordering and
  sync scope still need separate properties and syntax.
- The memory fixture matches Python's canonical output. Full Rust tests,
  formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Named type definitions in the value module

- Added module-owned named type definitions and ordered top-level items. The
  direct graph parser and printer now retain the order of definitions and
  functions, including forward type references and opaque definitions.
- GEP verification resolves named types before checking aggregate index
  paths, and rejects missing or opaque types used for indexing.
- The named GEP fixture matches Python's canonical output. Full Rust tests,
  formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Structured GEP instructions

- Added editable `getelementptr` with a typed source element type, `inbounds`,
  optional `inrange` index, base pointer, and linked index operands.
- The verifier checks pointer and integer operand types plus array, vector,
  and literal struct index paths. Named struct resolution is still pending.
- Four value-graph fixtures match Python's canonical output; the graph GEP
  fixture also roundtrips after operand mutation. Full Rust tests, formatting,
  and Clippy passed in `nix develop`.

## 2026-10-15 — Typed instruction payloads

- Replaced unrelated optional instruction fields with one `InstructionData`
  enum. Arithmetic flags and `icmp` predicates now live in opcode-specific
  variants; setters reject properties on the wrong opcode.
- The parser, printer, and verifier use these variants. Full Rust tests,
  formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — SSA dominance in the value graph

- Exposed a dominator tree for graph functions and used it to verify that
  instruction results dominate ordinary uses and phi incoming edges.
  Same-block forward uses are rejected; loop backedges remain valid.
- Added tests for forward uses, diamond merges, and a valid phi. Cross-block
  uses in unreachable regions are still left for a precise policy.

## 2026-10-15 — Value graph insertion and CFG edges

- Added insertion before an instruction, so passes can add values before a
  terminator without changing existing instruction or value handles.
- Added successor and predecessor queries from linked branch operands.
  Verification now checks that phis appear first in a block and that their
  incoming blocks match predecessor edges, including duplicate edges.
- Added mutation and invalid-phi tests. Full Rust tests, formatting, and
  Clippy passed in `nix develop`.

## 2026-10-15 — Structured comparison and selection instructions

- Added typed `icmp` predicates plus graph forms for `icmp`, `select`,
  `freeze`, and `unreachable`. Their operand types are checked during edits,
  and the parser and printer use semantic fields and value links.
- The new fixture and the two earlier graph fixtures match Python's printed
  output. Full Rust tests, formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Direct value-graph parser

- Reworked `parse_value_module` to read its supported function subset directly
  from `.ll` lines. It allocates definitions, resolves forward operand tokens,
  and verifies the graph without constructing the old syntax/text model.
- The direct path reports source line numbers for unknown values and rejects
  duplicate locals and unterminated functions. Its printed output still
  matches Python on both value-graph fixtures. The broad legacy parser remains
  in place for unsupported LLVM syntax while coverage grows.

## 2026-10-15 — Literal values, flags, and name side table

- The value parser now resolves integer, boolean, null, undef, and poison
  operands as typed constant values. Signed integers use arbitrary-precision
  numeric limbs; the graph no longer retains their original digit spelling.
- Arithmetic `nuw` and `nsw` flags are stored on instructions and printed
  from those fields. Type-incompatible constants are rejected.
- Moved value names into a `ValueModule` map keyed by `ValueId`. Renaming an
  argument changes all printed uses without changing any operand or use link.
- Rust tests, formatting, and Clippy pass; both value-based roundtrip fixtures
  match Python's canonical output, including i128, boolean, and null literals.

## 2026-10-15 — First value-based LLVM parse and print path

- Added `parse_value_module` for named-operand functions using `ret`, `br`,
  `phi`, and basic integer arithmetic. It allocates all definitions before
  resolving operands, including forward phi links.
- Added `print_value_module`, which emits these instructions from typed
  opcode and `ValueId` operands. RAUW changes the printed phi and return
  without any textual rewrite. Unsupported forms fail during conversion.
- Added graph verification for complete operands, result/operand types,
  terminator placement, and reciprocal links. Focused tests include a
  backedge roundtrip and invalid operand rejection.
- The value-based example matched Python's canonical output on the new loop
  fixture, including a forward phi use.
- This is a narrow path through the existing broad syntax parser. Constant
  values, declarations, metadata, and most opcodes still need graph forms.

## 2026-10-15 — LLVM value graph foundation

- Documented the migration from the source-retaining syntax model to a
  module-owned value graph in `doc/llvm_ir_model.md`.
- Added `ValueModule` with stable, module-checked handles, `ValueKind` tags,
  instruction operand slots, reverse uses, checked `set_operand` and RAUW,
  erasure, and reciprocal-link verification. Forward and cyclic links can be
  filled after definitions are allocated.
- Focused tests cover repeated uses, RAUW, a loop backedge, erasure, and
  rejection of cross-function and cross-module operands. The syntax parser
  and existing strength-reduction passes have not yet been migrated.

## 2026-10-15 — Typed LLVM opcodes

- Replaced string opcode fields in LLVM instructions and constant expressions
  with an `Opcode` enum covering current LLVM IR operations. Instruction
  dispatch, terminator detection, and pass opcode checks now use variants.
- `Unknown(String)` keeps the source-retaining frontend able to roundtrip
  newer opcode spellings. Existing parse/print behavior is preserved.

## 2026-10-15 — Standalone scalar GEP preparation

- Exposed scalar GEP preparation as a callable Rust pass and CLI example, and
  added `--stage geps` to the Python comparison driver.
- Lowered constant-expression GEP operands, including nested scalar GEP bases
  and LLVM `inrange` spelling. The pass remains atomic and idempotent.
- The preparation output matched Python for 190 of 193 original `.ll` files;
  three unchanged Python cases remain unsupported. In 500 sampled benchmark
  files at most 50 KB, 494 matched and six changing cases were unsupported,
  with no mismatches or Rust failures.

## 2026-10-15 — Single-exit LCSSA subpass

- Added a callable LCSSA helper for a self-loop with one dedicated exit. It
  inserts exit phis for loop values read after the loop, rewrites those uses,
  and accepts its own output on a second run.
- The standalone `loop_lcssa` example matches Python's `form_lcssa` after
  canonical printing on the Python unit source with an escaped increment and
  on a variant with two escaped values. Full Rust tests and Clippy pass in Nix.
- This helper is available for the next LSR rewrites; the full first stage
  still reports these exit-value loops as unsupported.

## 2026-10-15 — Countdown after preheader splitting

- The full first stage now splits a branching entry edge and applies the
  existing countdown rewrite when the isolated loop has the same complete
  `%n - %i` pattern. It commits both edits together and leaves unsupported
  branching loops unchanged.
- The new end-to-end fixture matches Python and is idempotent. Across the 193
  original files and 14 Rust fixtures, 137 match and 70 remain unsupported
  (69 of those are original files), with zero mismatches. The 500-file
  benchmark sample also has zero accepted-output mismatches. Full Rust tests
  and Clippy pass in Nix.

## 2026-10-15 — LoopSimplify preheader subpass

- Added a callable, atomic preheader split for reachable self-loops entered
  from a block that also branches elsewhere. It redirects the entry edge and
  moves each phi's incoming pair to the order Python's LoopSimplify emits.
- The standalone `loop_preheader` example matches Python's `simplify_loop`
  after canonical printing on a focused fixture and on the source of
  `test_loop_without_preheader`. This subpass is not yet part of the accepted
  full strength-reduction cases. Full Rust tests and Clippy pass in Nix.

## 2026-10-15 — Zero-offset GEP aliases

- GEP preparation now removes an all-zero GEP and rewrites its users to the
  base pointer, including chains of aliases and global bases. The function is
  only updated after every replacement reparses successfully.
- Local and global alias fixtures match Python. Full Rust tests and Clippy
  pass in Nix. Across 205 original-plus-Rust fixtures, 136 match and 69 remain
  explicitly unsupported, with zero mismatches. The 500-file benchmark sample
  still has zero accepted-output mismatches.

## 2026-10-15 — Aggregate GEP preparation

- Extended scalar GEP preparation through arrays, vectors, and named structs.
  It emits variable byte strides in order, combines constant field/element
  offsets, and keeps Python's `gep.prep.N` numbering across multiple GEPs.
- The x86 stage runner now uses Python's x86-64 default data layout when a
  module omits one; this matters for struct field offsets. Aggregate fixtures
  with and without an explicit layout match Python.
- All Rust tests and Clippy pass in `nix develop`. The 193 original files plus
  11 Rust fixtures yield 135 matches, 69 explicitly unsupported modules, and
  zero mismatches. Python's 18 inline unit sources now yield three matches and
  15 unsupported, with zero accepted-output mismatches. A 500-file sample of
  the new benchmark corpus still has zero accepted-output mismatches.

## 2026-10-15 — Scaled store addresses and benchmark corpus

- Added the x86 LSR form for a simple count-up loop storing through a
  2-, 4-, or 8-byte scaled address. The stage replaces the prepared multiply
  with a shift and byte GEP, and orders the exit comparison like Python.
  Dedicated i16, i32, and i64 examples match the Python pass.
- Fixed parameter parsing for `byval(%named.type)` so the type name is not
  mistaken for an SSA parameter. This removed two Rust errors in the new
  `~/llparse_bench_state` corpus.
- Added deterministic file sampling and size limits to the comparison driver.
  A 500-file sample (files at most 50 KB) found 151 matches, 346 explicitly
  unsupported loop modules, three rejected by Python, and no Rust failures or
  accepted-output mismatches. Python changed 341 of the unsupported modules.
- Full Rust tests, formatting, and Clippy passed inside `nix develop`.

## 2026-10-15 — Scaled load and nonzero store forms

- Extended the same one-recurrence address rewrite to integer loads and
  nonzero or parameter-valued stores, and to count updates without overflow
  flags. Both new forms matched Python on targeted programs.
- The 500-file benchmark sample remained at 151 matches and zero
  accepted-output mismatches; no sampled module gained this narrow form.

## 2026-10-15 — Multi-block affine recurrence analysis

- Extended the read-only recurrence recognizer from self-latching loops to
  loops with a distinct latch block. It uses reachable loop membership and
  requires one preheader, one latch, and an update in that latch.
- A two-block loop with a stride of two is covered by a focused test. The
  existing countdown and scaled-address pass tests still pass, along with
  Clippy in `nix develop`.

## 2026-10-15 — Two-block countdown rewrite

- Ported the `%n - %i` countdown rewrite when the phi and calls are in the
  header and the increment and exit test are in a separate latch. The pass
  checks all users before replacing the old values and recognizes its own
  output on a second run.
- The new fixture matches Python's printed result. Across the 193 original
  files and nine Rust fixtures, 133 match, 69 complex-loop modules remain
  unsupported, and none mismatch. Full Rust tests and Clippy passed in Nix.

## 2026-10-15 — Per-function strength-reduction comparison

- Added function selection to the Rust stage runner and `--per-function` to
  the Python/Rust comparison driver. `--max-functions` bounds scans of large
  modules while still checking complete module printing around each change.
- The 14 definitions in `test/x86/loops` yielded four matches, eight
  unsupported functions changed by Python, two unsupported functions unchanged
  by Python, and zero output mismatches or parser failures.

## 2026-10-15 — Simple affine recurrence analysis

- Added a reusable analysis for self-latching integer phis with constant
  add/sub steps at i8, i16, i32, and i64 widths. It records the header,
  preheader, start, update value, and stride without changing the IR.
- The countdown rewrite now checks this recurrence before applying its
  narrower output pattern. Focused tests and Clippy passed in `nix develop`.

## 2026-10-15 — Python unit-source comparison

- Added a reproducible driver that extracts 18 inline LLVM programs from
  Python's strength-reduction unit tests and compares the first codegen-stage
  output through the existing Rust/Python harness.
- Two programs match; 16 remain unsupported, including 13 that Python changes
  and three that it leaves unchanged. There are no accepted-output mismatches.

## 2026-10-15 — Countdown integer widths

- Extended the matched countdown recurrence from i64 to i8, i16, and i32;
  Python's i16 and i32 outputs were checked with dedicated fixtures.
- The Python/Rust comparison across 200 files found 131 matches, 69
  unsupported complex loops, and zero mismatches. Focused Rust tests,
  formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Dedicated exit for an inner self-loop

- Ported the LoopSimplify exit-edge split for a reachable, single-block loop
  whose exit is shared with other predecessors, provided the loop has no phis,
  GEPs, or values used outside it. The edit is atomic and idempotent.
- Python and Rust matched on `regalloc_carry_fixed.ll`, which had previously
  been unsupported, and on a small new fixture. Across 198 files, 129 matched,
  69 remained unsupported, and none mismatched.
- Full Rust tests, formatting, and Clippy passed inside `nix develop`.

## 2026-10-15 — Narrow and flagged scalar GEPs

- Extended one-index GEP preparation to use the pointer address space's index
  width, sign-extend or truncate variable indices before scaling, preserve
  `inbounds`/`nusw`/`nuw` guarantees on the emitted multiply, and handle
  constant indices. Complex GEP forms remain explicitly unsupported.
- The new inbounds i32-index fixture matches Python. Across 197 fixtures,
  127 matched, 70 complex loops remained unsupported, and none mismatched.
- Focused tests, formatting, and Clippy passed in `nix develop`.

## 2026-10-15 — Scalar GEP preparation in simple loops

- Added data-layout-aware lowering of simple, scalar, one-index GEPs to byte
  offsets. Variable indices emit a `gep.prep.N` multiply when the element
  stride exceeds one; already prepared byte GEPs remain unchanged.
- In a three-block loop without induction phis, the first codegen stage now
  runs that preparation. Python and Rust matched on the new fixture and the
  previous corpus: 126 matches out of 196 files, with 70 more complex loops
  still unsupported and zero mismatches.
- Focused Rust tests, formatting, and Clippy passed inside `nix develop`.

## 2026-10-15 — Countdown with multiple users

- Extended the first countdown rewrite to handle multiple calls that consume
  the distance value. The pass uses the local-use mutation helper, updates all
  consumers, and remains idempotent on its output.
- Python and Rust matched on both countdown fixtures and all 193 original
  `.ll` files: 125 matches, 70 unsupported loops, zero mismatches.

## 2026-10-15 — LLVM local-use mutation

- Added a token-aware, atomic local SSA use rewrite for LLVM instructions.
  It reparses changed instructions so operand references and result metadata
  stay synchronized, and leaves definitions, quoted strings, and longer names
  alone. This is a prerequisite for less shape-specific recurrence rewrites.
- The focused Rust tests and Clippy passed inside `nix develop`.

## 2026-10-15 — Strength-reduction gap inventory

- The comparison driver now runs the Python pass for unsupported Rust inputs
  and distinguishes changed from unchanged Python output. Of 70 unsupported
  files in the original `.ll` corpus, Python changes 59 and leaves 11 unchanged.
- This is a coverage count, not a claim that the 59 changes are one rewrite:
  scalar GEP preparation and recurrence/formula rewrites both occur inside the
  stage.

## 2026-10-15 — First loop strength-reduction rewrite

- Ported the narrow i64 count-up recurrence from Python's
  `test_rewrite_counts_down`: a loop using `%n - %i` and exiting when
  `%i.next == %n` becomes a countdown with `%lsr.iv`. Unrecognized loop shapes
  still fail explicitly.
- Added a fixture from the Python test and compared the post-pass printed
  module through both parsers. Across that fixture and the 193 original `.ll`
  files, 124 matched, 70 remained unsupported, and none mismatched.
- The Rust test, format, and Clippy checks passed inside `nix develop`.

## 2026-10-15 — First `cg_test.py` stage boundary (`c9d5c00`)

- Added `llvm_passes::x86_strength_reduce`, a Rust example, and a comparison
  driver for the first Python codegen stage. Loop-free functions are verified
  and left unchanged, matching Python. Reachable loops fail explicitly until
  their transformations are ported; unreachable cycles do not block the stage.
- Compared all 193 original llparse `.ll` fixtures: 123 matched, 70 reported
  unsupported reachable loops, zero mismatches, and zero parser failures.
- `cargo fmt --check`, `cargo test`, and
  `cargo clippy --all-targets -- -D warnings` passed inside `nix develop`.

## 2026-10-15 — LLVM frontend and roundtrip comparison (`7910e25`)

- Added Rust `llvm_ir`, `llvm_parse`, and `llvm_print`, with typed LLVM types,
  module/function structure, data layout, structural checks, and source-retaining
  instruction and declaration printing.
- Added a Python/Rust roundtrip comparison driver. All 193 original llparse
  `.ll` fixtures matched Python's canonical output.
- Scanned 35,246 files from the LLVM test tree: 34,481 matched, zero print
  mismatches, 763 unsupported by Python, and one Python timeout. Rust rejected
  one deliberately unclosed function that `llvm-as` also rejects.
- Fixed quote handling and multiline whitespace issues found by the corpus;
  `cargo fmt --check`, `cargo test`, and Clippy passed inside `nix develop`.

## 2026-10-15 — Checked instruction forms in the value graph

- Added explicit forms for the graph's current return, branch, phi, and integer
  binary instructions. Instruction creation now rejects unsupported opcodes,
  invalid result types, and wrong operand counts before allocating values.
- Operand replacement now checks the opcode's expected type and block role
  before changing use lists. The verifier uses the same contract.
- Full Rust tests, formatting, and Clippy passed inside `nix develop`.

## 2026-10-15 — Linked GEP constant expressions

- GEP constant expressions now own operand slots and reciprocal uses, including
  nested constant expressions. Their source type, wrap flags, and `inrange`
  bounds are typed properties. Operand replacement checks the GEP path before
  changing links.
- The value parser and printer handle these expressions through the graph. A
  fixture covering nested GEPs, flags, and `inrange` matches Python llparse's
  canonical output. Full Rust tests and Clippy passed inside `nix develop`.

## 2026-10-15 — Linked scalar cast constant expressions

- Added linked constant casts for `trunc`, `bitcast`, `addrspacecast`,
  `inttoptr`, `ptrtoint`, and `ptrtoaddr`, with source/destination type checks.
  Nested casts update when a referenced value is replaced.
- Shared constant operand mutation now rejects cycles. The cast fixture matches
  Python llparse's canonical output; full Rust tests and Clippy pass in Nix.

## 2026-10-15 — Linked scalar binary constant expressions

- Added `add`, `sub`, and `xor` constant expressions with two operand slots and
  typed `nuw`/`nsw` flags. Construction, replacement, and verification check
  operand types and reject flags on `xor`.
- Nested cast and binary expressions in the fixture match Python llparse's
  canonical output. The full Rust test suite and Clippy pass in Nix.

## 2026-10-15 — Checked scalar cast instructions

- Added graph instruction forms, direct parsing, and graph printing for
  `trunc`, `bitcast`, `addrspacecast`, `inttoptr`, `ptrtoint`, and `ptrtoaddr`.
  Operand mutation uses the same scalar cast type rules as constant casts.
- A function fixture exercises linked results and replacement. Its canonical
  output matches Python llparse.

## 2026-10-15 — Aggregate value instructions

- Added linked `extractvalue` and `insertvalue` instructions with typed index
  paths. The graph resolves named structs, checks array bounds and member
  types, and validates index path changes before storing them.
- A nested array/struct fixture roundtrips identically through Rust and Python
  llparse. Mutation tests cover replacement and rejected invalid paths.

## 2026-10-15 — Vector lane instructions

- Added linked `extractelement`, `insertelement`, and `shufflevector` forms.
  The graph checks vector and element types, integer indices, and shuffle mask
  shape and lane bounds. Mask validation also runs when an element of a linked
  mask constant changes.
- The focused vector fixture matches Python llparse's printed output. Mutation
  tests cover replacements and invalid masks.

## 2026-10-15 — Typed stack allocation instructions

- Added linked `alloca` instructions with typed allocated type, count,
  alignment, flags, and address space. The graph checks count type, alignment,
  and the result pointer's address space when properties change.
- A fixture covering plain, counted, aligned, flagged, and nonzero address
  space allocations matches Python llparse's canonical output.

## 2026-10-15 — Linked switch terminators

- Added multiline `switch` parsing and graph printing, with linked condition,
  default target, and case-value/target pairs. Case values must be integer
  constants of the condition type and cannot repeat.
- CFG successor and predecessor queries preserve repeated switch edges, and
  the existing phi verifier accepts the matching incoming multiplicity.
- The switch fixture matches Python llparse's canonical output. Full Rust
  tests, formatting, and Clippy pass in Nix.

## 2026-10-15 — Linked indirect branches

- Added `indirectbr` with a linked pointer address and linked destination
  labels. CFG queries include all destinations, including repeated edges; the
  graph rejects targets from another function.
- A fixture with populated and empty destination lists matches Python
  llparse's canonical output.

## 2026-10-15 — Linked block address constants

- Added `blockaddress(@function, %block)` as a graph constant with function
  and block operand links. Construction and operand replacement verify that
  the block belongs to the function.
- Global tables and instruction operands resolve forward block references
  after function parsing. The fixture matches Python llparse's canonical
  output and tests both replacement and rejected cross-function links.

## 2026-10-15 — Implicit blocks and unnamed values

- The editable parser now creates an entry block when a function starts with
  an instruction, accepts unnamed arguments and result-producing instructions,
  and resolves their numeric source references.
- Numeric names are canonicalized after linking. A fixture with explicit gaps
  and omitted result names, plus Python's original `simple.ll` and
  `numbering.ll`, match Python llparse's canonical output.
- In the 14 original parser `.ll` fixtures, seven previously failed immediately
  because they lacked explicit entry labels; none now fail for that reason.

## 2026-10-15 — Integer binary opcode families

- Added linked integer division, remainder, and shift instructions, including
  vector integer forms. Typed flags now include `exact` and `disjoint` and are
  checked against the opcodes that permit them.
- A fixture covering scalar and vector operations matches Python llparse's
  canonical output; mutation tests reject invalid opcode/flag combinations.

## 2026-10-15 — Integer and floating point cast flags

- Added typed `trunc` wrap flags, `zext nneg`, and `addrspacecast nonnull`,
  plus integer widening and lane matched vector casts.
- Added floating point to integer, integer to floating point, and floating
  point width conversions. The graph validates operand/result types and flags
  during mutation. Integer and floating point cast fixtures match Python
  llparse's canonical output.

## 2026-10-15 — Vector integer comparisons and selection

- Integer comparisons now support vector integer and pointer operands, with
  scalar or vector `i1` results derived from operand shape. `samesign` is a
  typed comparison property that survives predicate changes.
- Vector `select` checks its condition lane count and shape. A fixture for
  vector comparison, selection, and `samesign` matches Python llparse's
  canonical output.

## 2026-10-15 — Floating arithmetic and comparisons

- Added linked `fneg`, floating binary instructions, and `fcmp`. Fast math
  flags and comparison predicates are typed graph properties. Scalar and
  vector type checks run on operand mutation.
- A fixture covers all floating arithmetic opcodes, fast math flags, scalar
  comparisons, and vector comparisons. Its roundtrip matches Python llparse;
  Rust tests, formatting, and Clippy pass in Nix.
- The original `instruction_flags.ll` now reaches floating casts with fast
  math flags. The original `instruction_types.ll` reaches vector GEP indices.

## 2026-10-15 — Fast math on casts and select

- Floating cast properties now hold both cast flags and fast math flags.
  Parsing accepts legal interleavings such as `uitofp nneg ninf`; printing
  emits the canonical flag order. `select` stores fast math flags separately.
- The graph rejects fast math flags on unsupported cast opcodes and on
  nonfloating selects. A dedicated fixture matches Python llparse, and the
  original `instruction_flags.ll` now reaches calls with fast math flags.

## 2026-10-15 — Call and phi fast math

- Calls now carry typed fast math flags and tail call kind. Phi nodes carry
  typed fast math flags, with result type checks for floating scalars, vectors,
  and homogeneous float aggregates.
- A fixture with calls, a tail call, aggregate and vector results, and a fast
  phi matches Python llparse. The original `instruction_flags.ll` now matches
  Python llparse end to end.

## 2026-10-15 — Vector GEP instructions

- Instruction GEPs now accept vector pointer bases and vector integer indices.
  Their result pointer lanes are derived from the operands, and mutation checks
  reject inconsistent lane counts or a scalar-only result path.
- A vector GEP fixture matches Python llparse. The original
  `instruction_types.ll` now advances through vector GEP to its vector
  bitcast constant expressions.

## 2026-10-15 — Vector bitcasts

- Shared cast validation now permits equal-width numeric vector regrouping
  and vector-to-scalar bitcasts. Pointer casts retain address-space and lane
  checks. The same rule applies to linked constant expressions and
  instructions, including operand replacement.
- A fixture with vector bitcast globals and instructions matches Python
  llparse. The original `instruction_types.ll` next reaches floating literals.

## 2026-10-15 — Bit-exact floating constants

- Added typed floating graph constants that store bits for LLVM half, bfloat,
  float, double, x86 extended, IEEE quad, and PowerPC double-double formats.
  Decimal and C-style hexadecimal input uses round-to-nearest-even with
  arbitrary precision integers; LLVM bit-pattern literals preserve payloads.
- Canonical output matches Python llparse on a fixture covering all formats,
  infinities, NaNs, hex literals, and comparison operands. The original
  `instruction_types.ll` next reaches a quoted local label.

## 2026-10-15 — Quoted value names

- The editable parser and printer now handle quoted names for functions,
  globals, arguments, results, blocks, and named types. Hex escapes are
  decoded for use lookup, and printing escapes names canonically.
- A fixture with quoted names and edits to the module name map matches Python
  llparse. The original `instruction_types.ll` now matches end to end. Across
  the original 14 parser fixtures, five match; nine still reach unsupported
  syntax with no output mismatches.
- The current name map stores Rust strings, so quoted names containing invalid
  UTF-8 bytes still need a byte-oriented representation.

## 2026-10-15 — Editable module directives

- Added ordered source filename, target data layout, target triple, and module
  assembly properties to the value module. Comdat declarations have a typed
  selection kind and name lookup. `DataLayout` can read the editable module.
- A directive and comdat fixture matches Python llparse; mutation tests check
  target triple printing and data layout use. The original `globals.ll` now
  advances through all of its basic constants to global linkage properties.

## 2026-10-15 — Typed global properties

- Global variables now hold typed linkage, visibility, DLL storage, TLS mode,
  unnamed address, address space, external initialization, section, partition,
  code model, comdat, and sanitizer properties. The graph validates edits and
  keeps global pointer types aligned with their address spaces.
- A fixture covering linkage and property combinations matches Python
  llparse. The original `globals.ll` now reaches metadata attachments; Rust
  tests, formatting, and Clippy pass in Nix.

## 2026-10-15 — Linked metadata graph

- Added module-owned metadata nodes with stable handles, numbered forward
  references, named metadata, tuples, specialized nodes, and attachments on
  globals and instructions. Metadata value operands use ordinary operand slots
  and reverse use lists, so value replacement updates printed metadata.
- The direct parser and graph printer roundtrip cyclic numbered nodes, inline
  metadata, specialized fields, global references, and local value references.
  The numbered-node fixture prints exactly like Python llparse. Verification
  rejects missing or duplicate numbered definitions.
- LLVM attribute groups, aliases, and ifuncs in the original `globals.ll`
  fixture remain separate unsupported constructs after this metadata slice.
- Metadata value links now reject cross-function replacements, including when
  the value sits in a nested inline node. Attaching such a node to another
  function or named module metadata is also rejected at mutation time.
- Metadata strings and specialized string fields now store raw bytes. Hex
  escapes containing invalid UTF-8 survive parse and print exactly.

## 2026-10-15 — Shared attribute groups and global attributes

- The editable module owns numbered attribute groups with stable handles and
  forward references. Global variables link to groups and carry typed flag,
  string, integer, and type attributes. String attributes retain byte values.
- The direct parser and printer now roundtrip the attribute forms in the
  original `globals.ll` fixture, including attributes after a metadata
  attachment. A focused fixture prints exactly like Python llparse. Repeated
  definitions extend a group as in the Python implementation.
- Aliases and ifuncs are now the next unsupported forms in `globals.ll`.

## 2026-10-15 — Linked aliases and ifuncs

- Added module-owned indirect symbols with an alias or ifunc value tag, typed
  target operand, and typed linkage, visibility, DLL storage, TLS, unnamed
  address, and partition properties. Target uses are reciprocal and participate
  in value replacement. IFunc metadata attachments are linked.
- A fixture with forward resolver references, constant-expression aliasees,
  TLS aliases, partitions, and linkage prints like Python llparse. The graph
  rejects non-pointer targets and thread-local ifuncs. Function types now print
  with LLVM's spacing before their parameter list.

## 2026-10-15 — Global corpus constant forms

- The graph parser now numbers bare global definitions and normalizes numeric
  global names in encounter order. It accepts unsigned and signed hex integer
  literals, byte integers, non-hex backslash bytes in `c"..."`, vector splats,
  legacy typed pointer global declarations, and vector GEP constant expressions.
- A focused fragment from `globals.ll` roundtrips through the Rust graph.
  Python llparse prints the same scalar, splat, and vector GEP forms; it also
  inlines the `%array_alias` type and omits its definition, while Rust retains
  that named type definition in the editable module.
- A read-only corpus probe now reaches line 110 of `globals.ll`, the
  `extractelement` constant expression, after the new forms above.

## 2026-10-15 — Full globals graph roundtrip

- Added linked `extractelement`, `insertelement`, and `shufflevector` constant
  expressions with operand and mask validation. Added linked
  `dso_local_equivalent`, `no_cfi`, and `ptrauth` constants.
- Integer constants now normalize modulo their bit width and print signed;
  scalar `zeroinitializer` prints as numeric zero, floating zero, or null.
  Those changes match Python llparse on the original global fixture.
- Added `cargo run --example llvm_value_roundtrip -- <files...>` to probe the
  editable graph. It parses, prints, and reparses all of `globals.ll`.
  Six of the 14 original parser `.ll` fixtures pass. The remaining failures
  are in address-space syntax, calling conventions and headers, debug records,
  exceptions, atomics, `va_arg`, and one vector mask.
- Comparing the full printed `globals.ll` to Python leaves two semantic
  differences: Rust retains `%array_alias` and its use, while Python inlines
  that alias and drops the definition. Rust also omits blank lines between
  blocks in two functions; the parsed graph does not retain blank lines.
- Shuffle masks now accept poison for an individual lane or the whole mask.
  The original `vector_ops.ll` fixture passes graph parse, print, and reparse,
  bringing the original corpus result to seven of 14 files.

## 2026-10-15 — Calling convention identities

- Functions and calls now share a checked numeric calling convention type.
  Named LLVM conventions, `cc N`, and RISC-V vector length conventions parse
  and print canonically. Direct calls verify against the function convention.
- The original header fixture now reaches placement properties at line 16;
  the call fixture reaches variadic argument forwarding at line 20.

## 2026-10-15 — Structured function headers

- Functions now own typed linkage, visibility, DLL storage, placement, unnamed
  address, address space, comdat, alignment, and GC properties. Return,
  parameter, and function attributes and shared attribute groups are editable.
- Prefix, prologue, and personality constants use typed operand slots and
  reciprocal uses. Function metadata links to module-owned metadata nodes.
- The full original `function_headers.ll` parses, prints, and reparses. Its
  canonical Rust output matches Python llparse exactly. The original corpus
  now has eight of 14 files passing the graph roundtrip probe.

## 2026-10-15 — Layout-aware address spaces and inferred intrinsics

- The type parser accepts a typed address-space context and resolves symbolic
  `G`, `A`, and `P` spaces, including nested attribute types. The graph parser
  supplies the module data layout to type, global, alloca, function, and call
  parsing. Function and call pointer address spaces are checked together.
- Undeclared LLVM intrinsic calls infer linked declarations from their
  signatures. A name used with several signatures gets separate mangled
  declarations, following Python llparse's behavior.
- The original `address_spaces.ll` passes graph parse, print, and reparse;
  its canonical output matches Python exactly. A fresh corpus sweep confirms
  nine of 14 original fixtures passing. Earlier counts above are corrected
  to match the actual file list.

## 2026-10-15 — Explicit call signatures and variadic forwarding

- Calls can carry a typed explicit function signature and a variadic
  forwarding flag. Forwarding is checked against the musttail marker, caller
  signature, and variadic callee signature; it is not represented as a value.
- The original calls fixture now reaches inline assembly at line 30.

## 2026-10-15 — Typed inline assembly values

- Inline assembly is a tagged module-owned value with a function type, byte
  strings, dialect, side-effect, stack alignment, and unwind properties.
  Calls use the value through ordinary operand and reverse-use links.
- Call parsing finds the argument list outside quoted names and assembly
  strings. Replacing an assembly target checks the call signature.
- The original calls fixture now reaches operand bundles at line 37.

## 2026-10-15 — Linked operand bundles

- Call properties describe byte-valued bundle tags and typed inputs; bundle
  inputs occupy ordinary instruction operand slots. Bundle values therefore
  participate in use lists, replacement, erasure, scope, and dominance checks.
- Calls also carry editable attributes and shared attribute group links.
  The original call fixture now reaches metadata bundle inputs at line 40.

## 2026-10-15 — Metadata as linked call values

- Metadata arguments and bundle inputs are tagged module-owned values. They
  wrap metadata nodes, strings, null, or typed values. Typed value references
  have reciprocal uses and a checked function scope; debug references can
  point forward without being treated as ordinary SSA operands.
- Unused metadata wrappers have an erasure API that releases their value
  operand. Inferred intrinsic declarations are sorted and placed before
  trailing attribute and metadata definitions, as in Python llparse.
- The original `calls.ll` now passes graph parse, print, and reparse, and its
  canonical output matches Python exactly. This brings the original parser
  corpus to ten of 14 fixtures passing.

## 2026-10-15 — Typed atomic memory operations

- Atomic loads and stores, fences, compare-exchange, and read-modify-write
  instructions have typed orderings, operation tags, flags, and alignment.
  Synchronization scopes are byte strings interned by the module and referenced
  through stable handles. Elementwise vector atomic operations are supported.
- Mutation and verification check memory types, pointer types, valid ordering
  combinations, and compare-exchange failure strength. Values remain ordinary
  instruction operands with reciprocal uses.
- The original `memory_ops.ll` passes graph parse, print, and reparse, and
  canonical output matches Python exactly. Default `alloca i32 1` counts are
  omitted in printing as in Python. Eleven of 14 original fixtures now pass.

## 2026-10-15 — Linked variadic argument reads

- `va_arg` has a checked pointer operand and a typed result in the editable
  graph. Replacement and printing use the live operand link.
- The original `misc_instructions.ll` passes graph parse, print, and reparse;
  output matches Python exactly. Twelve of 14 original fixtures now pass,
  leaving exceptions and debug records as the remaining unsupported files.

## 2026-10-15 — Call terminators and edge-defined results

- `invoke` and `callbr` share typed call properties and link every continuation
  through block operand slots. CFG successors and predecessors include those
  edges, including repeated destinations.
- Result verification checks availability on the normal or fallthrough edge,
  including PHI edge uses and paths that bypass the normal edge. The original
  exception fixture now reaches its first landingpad at line 21.
- Calling-convention equality is enforced for musttail caller/call pairs, as
  in LLVM's verifier, rather than rejecting ordinary calls whose convention
  differs from a declaration.

## 2026-10-15 — Landingpads and exception resumption

- Landingpads store typed cleanup and catch/filter clause properties, with
  each clause constant linked through an operand slot. Resume values are linked
  ordinary operands. Both parse and print multiline exception syntax.
- Verification checks clause types and constant requirements, personality
  presence, landingpad placement, and consistent exception-value types within
  a function. The original exception fixture now reaches catchswitch at line 42.

## 2026-10-15 — Funclet tokens and exceptional control flow

- Added catchswitch, catchpad, cleanuppad, catchret, cleanupret, and the typed
  `token none` constant. Parent pads, arguments, handlers, and unwind targets
  are linked operands; unwind-to-caller is an explicit catchswitch property.
- Verification checks pad tags, parent chains, handler relationships,
  personality presence, placement, and nesting cycles. Empty PHIs are accepted
  in blocks with no predecessor edges.
- The original exception fixture contains a catchswitch after a catchpad in
  the same block, which LLVM's verifier rejects. Added explicit unverified
  parse/print APIs and a probe `--unverified` option for inspecting linked
  intermediate IR. Construction still resolves and checks operand links.
- The whole exception fixture roundtrips through that optional path. Output
  differs from Python only in blank lines and trailing whitespace on the empty
  PHI. Strict verification remains enabled by default; verified fixtures cover
  valid funclets, edge-defined call results, landingpads, and resumption.

## 2026-10-15 — Ordered debug records

- Blocks now expose ordered items containing instructions and distinct debug
  records. Their instruction-only sequence remains available to CFG and SSA
  analyses. Insertion, erasure, and link verification keep both views aligned.
- All four debug record kinds have linked metadata arguments. Forward values
  and DIArgList inputs participate in replacement and reverse uses without
  imposing executable-instruction dominance.
- A focused record fixture prints exactly like Python. The original debug
  fixture now reaches its use-list-order directive at line 16; module-level
  use-list directives, escaped metadata kind names, and ThinLTO summaries remain.

## 2026-10-16 — Typed use-list-order hints

- Module and function use-list directives retain typed value or block targets,
  permutation indices, and a use snapshot. Valid directives reorder existing
  uses without adding artificial uses; repeated directives remain ordered.
- Hints become inactive when a pass changes the target's uses and are then
  omitted by the printer. Renaming a value or block keeps a valid hint linked.
- Strict verification checks permutation shape and use counts. The explicit
  unverified path preserves inconsistent directives, such as those in the
  original debug fixture. Parsing now reaches that fixture's ThinLTO entries;
  escaped metadata kinds still need resolution before final operand linking.

## 2026-10-16 — Byte-oriented metadata names

- Attachment kinds and named metadata now use a byte-oriented metadata name
  type. Hex escapes decode to name identity, including leading digits and
  non-UTF-8 bytes; printing uses LLVM's unquoted metadata-name escapes.
- Tests cover canonical escaping and duplicate-kind detection after decoding.

## 2026-10-16 — Linked ThinLTO summaries

- Added summary arena handles, typed entry kinds, and editable trees for
  integers, byte strings, keywords, tuples, and numbered cross references.
  Forward and recursive references resolve to handles; verification catches
  missing definitions, duplicate numbers, and foreign references. Field trees
  preserve evolving summary schemas without claiming full ThinLTO validation.
- The entire original debug fixture now roundtrips through the unverified
  inspection API. Its inconsistent use-list directives remain rejected by
  strict verification.
- LLVM's memprof, vtable, summary-flags, and asm-path-writer fixtures pass
  verified parse/print/reparse checks. These exposed repeated global metadata
  attachments and LLVM's literal backslash rules, which are now supported.
- Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Shared literal constant identity

- Operand-free constants are now interned by type and semantic payload in the
  owning module. Integer widths, boolean spellings, scalar zero initializers,
  floating bits, and decoded byte strings determine identity. Positive and
  negative floating zero remain distinct.
- Literal use-list targets resolve to existing constants with their real uses.
  Tests cover linked use-list ordering, replacement across repeated literals,
  spelling normalization, and module isolation. Composite constants still have
  separate identities and mutable operand slots; their uniquing needs a
  mutation-aware design.
- Full tests and Clippy pass; all 14 original parser fixtures continue to
  roundtrip using the unverified inspection path.

## 2026-10-16 — Structured effect and range attributes

- A deterministic sample of 60 distinct benchmark filenames below 100 KB
  initially passed only two verified roundtrips. Most first failures were
  unsupported modern attributes, rather than instruction opcodes.
- Added typed memory access/location enums, capture components and locations,
  initialization intervals, and arbitrary-width integer range attributes.
  Parser and mutation APIs validate modeled range/component structure; the
  printer reads typed fields. Memory effects expose location access queries.
- Tests cover linked function attributes, edits, malformed intervals, invalid
  capture combinations, memory defaults, and overflowing range bounds. These
  checks do not yet validate every attribute's permitted placement or type.

## 2026-10-16 — Call return and parameter attributes

- Calls, invokes, and callbrs now carry separate return and per-argument
  attribute lists. Argument values remain linked operands; attribute edits
  validate list sizes and structure. Metadata arguments retain their dedicated
  value parser, including typed local values and forward debug references.
- Added roundtrip and mutation coverage. Full tests and Clippy pass.
- The same 60-file benchmark sample now passes 41 verified roundtrips, up from
  two before the modern effect attributes and call attribute handling. The
  remaining 19 files currently stop at another unsupported attribute argument.

## 2026-10-16 — Allocation kinds and benchmark sample completion

- Added typed allocation-kind components with checks for conflicting roles,
  invalid free modifiers, and incompatible zeroing modes. Printing integer
  attributes in groups now uses parentheses for allocsize and other attributes
  that require them, following LLVM's attribute writer.
- Fixed call argument classification for vector splat constants. The existing
  linked aggregate builder handles their elements; attributes remain separate.
- All 60 files in the deterministic benchmark sample now pass verified
  parse/print/reparse. This sample uses distinct basenames, files below 100 KB,
  sorted paths, and Python Random(42). It is not evidence of complete corpus or
  LLVM semantic coverage. Full tests, formatting, and Clippy pass.

## 2026-10-16 — Reproducible graph corpus probes

- The graph probe now requires printed output to remain identical after
  reparsing and reprinting. Added a corpus sampling script with size limits,
  deterministic sampling, timeouts, JSON reports, and exact report replay.
- A larger benchmark sample passes 250/250 verified stable roundtrips (500 KB
  limit, distinct basenames, seed 42). The report is local at
  `/tmp/llparse_graph_250.json`; reproduce with
  `python3 scripts/probe_llvm_value_corpus.py ~/llparse_bench_state
  --rust-binary ../llparse_rusty_target/debug/examples/llvm_value_roundtrip
  --unique-name --report /tmp/llparse_graph_250.json`.
- Compiler-generated benchmark files do not exercise the full language. The
  next probe samples LLVM's Assembler tests, including deliberately invalid
  inputs that must be distinguished from genuine support gaps.

## 2026-10-16 — Source IDs and lexical spacing

- Explicit numeric source IDs now advance the next implicit ID to their
  successor. Backward and overflowing IDs are rejected. Instructions after a
  terminator start an implicit block, as LLVM's reader does. The Assembler
  skip-value-numbers fixture now passes verified stable roundtrips.
- Name separators accept flexible whitespace and quoted delimiters. Repeated
  fast math flags combine idempotently, including flags before/after `fast`;
  the complete LLVM fast-math-flags fixture now passes too.
- The Assembler use-list fixture gets through source-ID resolution but still
  fails strict use-list validation: composite constants are not yet shared.

## 2026-10-16 — Multiline input and Python comparison

- The graph reader assembles lexical continuations for module declarations,
  constants, metadata, function headers, instructions, and debug records.
  Physical starting lines remain available for errors; comments are removed
  outside strings, and quoted string contents remain intact. The IR continues
  to store typed data and links, with no retained statement text.
- Specialized metadata fields accept a colon without a following space, and
  numbered/named metadata definitions accept flexible spacing around `=`.
- Eight recent LLVM cases (skipped IDs, fast math, five debug metadata cases,
  and memory attributes) parse in Python and match after Python canonicalizes
  Rust's printed output. These were Rust parser gaps, not newly found Python
  parser bugs. Existing invalid exception/use-list fixtures expose a separate
  semantic verification difference.
- Replaying the same 200 Assembler inputs improves verified stable roundtrips
  from 116 to 129; many remaining inputs are deliberately invalid LLVM tests.
  Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Linked comparison and vector binary constants

- Comparison constants use typed integer/floating predicates and linked
  operands. Builders infer scalar/vector boolean result types; mutation checks
  reject incompatible types, foreign/local values, and constant cycles.
- Integer binary constants now cover vectors, multiplication, and shifts with
  opcode-appropriate flags. Constants expose a common operand accessor used
  by graph traversal and reciprocal-link verification.
- Keyword/parenthesis spacing is flexible for cast, binary, vector, and GEP
  expressions. Five additional LLVM Assembler fixtures pass verified stable
  roundtrips. Python matches ConstantExprFoldCast; it deliberately rejects the
  other four because they contain removed constant-expression forms. This is
  compatibility with the local older LLVM checkout, not a Python parser bug.

## 2026-10-16 — Floating class masks and unwind table kinds

- Added typed floating point classes and class masks with membership/union
  operations. `nofpclass` accepts numeric and keyword masks and prints LLVM's
  canonical class names. The attribute rejects empty or out-of-range masks.
- Unwind tables have explicit synchronous/asynchronous kinds; bare `uwtable`
  and `uwtable(async)` normalize to the same asynchronous property.
- The complete LLVM nofpclass fixture passes a verified stable roundtrip.
  Python also parses it but preserves mask spelling/order/repetition, so the
  textual comparison reports expected normalization differences. The class
  names and mask mapping follow the local LLVM reader/writer. Tests cover all
  1,023 nonempty masks, property edits, and invalid input. Full tests, formatting,
  and Clippy pass.

## 2026-10-16 — Inferred alias expression address spaces

- Untyped alias/ifunc cast targets derive their type from the cast destination;
  GEP targets derive it from the base pointer. They no longer assume address
  space zero. Explicitly typed targets continue to resolve through the same
  operand graph and type checks.
- Cast/GEP syntax decomposition is shared with ordinary constant parsing.
  Tests cover nonzero cast/GEP/bitcast address spaces and forward global links.
  The LLVM addrspacecast-alias fixture now passes verified stable roundtrip and
  matches Python's canonical output.

## 2026-10-16 — Byte names and numeric slot identity

- The module's value-name map now uses a typed name: byte-valued debug names
  and numeric assembly slots are distinct. Quoted `"0"` names no longer alias
  slot 0 in global/local lookup, block references, or use-list directives.
- Value builders accept typed names; `set_value_name` edits arbitrary bytes.
  `name` remains a UTF-8 debug-name convenience accessor, while `value_name`
  exposes the complete tag and payload. Giving a value the debug name `"9"`
  prints a quoted name, rather than changing numeric slot identity.
- Tests cover quoted numeric globals/arguments/blocks, non-UTF-8 globals,
  callees and instruction results, renaming, reverse uses, and CFG dominance.
  LLVM's block-labels fixture passes verified stable roundtrip and matches
  Python. Type and comdat names still use their existing UTF-8 representation.

## 2026-10-16 — Printer-owned assembly slot allocation

- The parser discards numeric source IDs after linking. A temporary printer
  context assigns canonical global and function-local slots from current
  module order. Numeric IDs are no longer persisted as value debug names.
- Printing supports unnamed globals/functions, arguments, blocks, and result
  values, including after name removal, instruction insertion, and erasure.
  Empty debug names also clear a name. Printing never updates the name map.
- Regression tests strip every name from a linked function and its callee,
  insert an unnamed instruction, erase it, and verify stable parse/print output
  after both edits. Full Rust tests, formatting, and Clippy pass; all 14 original
  parser fixtures pass stable roundtrips through the unverified inspection API.
- Replaying the 250-file benchmark report still passes 250/250 verified stable
  roundtrips after the naming and numbering changes.

## 2026-10-16 — Instruction movement and CFG block splitting

- Added instruction movement before an anchor or to a block's end, preserving
  instruction/result/operand identity and reverse uses. Cross-function and
  foreign-handle moves are rejected before mutation. Low-level moves can create
  temporary SSA/placement violations while a transformation is in progress.
- Added block splitting with stable suffix handles, ordered debug-record
  movement, a new branch, function-order insertion, and successor PHI repair.
  Repeated switch edges and self-loop PHI backedges retain their multiplicity.
- Splitting rejects PHI/pad anchors, unterminated blocks, and boundaries that
  separate musttail calls from returns. Tests also split invoke blocks and
  landingpad continuation blocks, checking verification and printer roundtrips.

## 2026-10-16 — Operand disconnection and cyclic instruction teardown

- Added explicit input disconnection that retains slot identity and updates
  reverse uses, plus instruction-wide input dropping for teardown. Link
  verification supports this intermediate state; semantic verification still
  requires complete operands.
- Batch instruction erasure validates handles and every external result use
  before mutation, disconnects internal edges, then tombstones instructions and
  results. It supports dead PHI/add cycles and repeated IDs, and leaves CFG
  repair to the transformation when terminators or live-edge PHIs are erased.
- Tests cover failed erasure without changes, foreign handles, stale use-order
  hints, operand restoration, and external debug references. Debug uses must
  be explicitly replaced before their producer can be erased. Full Rust tests,
  formatting, and Clippy pass.

## 2026-10-16 — Graph-based dead-code elimination

- Added a conservative removal query over typed instruction opcodes/properties
  and a graph DCE pass for one function or an entire module. Liveness follows
  operand handles, metadata wrappers, and cyclic metadata attachments. Calls,
  synchronization, volatile memory, exception pads, and CFG terminators remain
  roots; unused ordinary loads and pure computations can be removed.
- Dead SSA cycles are erased through the batch API. Debug-record-only uses
  become undef, while live call metadata retains its referenced computations.
  Both pass boundaries verify the module.
- A regression exposed stale use permutations after a constant expression's
  last printed user was erased. Arena operands can outlive printed references.
  Operand/order/erasure and metadata-root edits now discard original use-order
  hints conservatively; renaming and no-op operand assignment retain them.
- The graph roundtrip example and corpus driver support `--dce` for running the
  transformation before verified stable roundtrips.
- All 250 benchmark inputs pass with DCE enabled (these optimized inputs remove
  no instructions). All six LLVM DCE fixtures also pass, removing three pure
  instructions in total. Reports are `/tmp/llparse_graph_250_dce.json` and
  `/tmp/llparse_graph_llvm_dce.json`. Unit tests separately exercise dead cycles,
  ordinary/volatile/atomic loads, debug replacements, and exception structure.
- Full Rust tests, formatting, and Clippy pass; the additional instruction-order
  hint regression also passes.

## 2026-10-16 — Positive LLVM audit and scalable vector splats

- The corpus probe can select annotated LLVM success tests, excluding negative,
  split-file, incomplete-IR, and verification-disabled RUN lines. The initial
  Assembler audit passed 203/216 stable verified roundtrips. This is annotation
  filtering, not a replacement for running LLVM's own test harness.
- Python parses 12 of the 13 initially failing fixtures. It rejects the older
  per-index GEP `inrange` form in the remaining fixture. Other Rust gaps include
  constant callees, wide alignment, and unreachable-region dominance checks.
- Scalable splats now have a linked scalar operand; fixed splats normalize to
  aggregate elements. Builders and edits validate element types, scope, and
  acyclicity. Shuffle-mask edits check instruction and constant-expression
  consumers. The full LLVM constant-splat fixture now passes.
- Tests cover pointer splats, RAUW, invalid edits, cycles, and scalable shuffle
  masks. Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Complete LLVM alignment width

- Widened global, function, alloca, ordinary memory, and atomic alignment fields
  to u64. LLVM's maximum supported alignment is 2^32 bytes, which does not fit
  in the previous u32 fields. Parser, mutation APIs, and verifier share checks
  for powers of two up to the explicit MAX_ALIGNMENT bound.
- The LLVM align-inst fixture now passes verified stable roundtrip and matches
  Python. Tests cover every property family at the maximum and reject the next
  larger power of two without mutating existing IR.

## 2026-10-16 — Constant callees and independent call signatures

- Call operands now resolve pointer constants, including casts and symbol
  modifiers. Argument-list parsing distinguishes a callee expression's
  parentheses from the following call arguments.
- Symbol modifiers retain their target's address space. Function aliases and
  ifuncs are valid dso_local_equivalent targets; no_cfi also accepts data globals.
  Checked operand replacement preserves these constraints and reverse uses.
- Removed declaration-prototype matching for ordinary opaque-pointer calls.
  Each call owns its signature; argument checks against that signature and
  callee address-space checks remain. The local LLVM verifier and its
  opaque-ptr-struct-types fixture confirm this distinction.
- Both dso_local_equivalent and opaque-ptr-struct-types now pass verified stable
  roundtrips and match Python's canonical output. The original positive audit
  improves from 203/216 to 207/216 after this and the splat/alignment fixes;
  the replay report is /tmp/llparse_assembler_calls.json.
- Full Rust tests (including 107 graph tests), formatting, and Clippy pass.

## 2026-10-16 — Dominance in unreachable code

- Dominance verification now follows LLVM's rule that every definition
  dominates an unreachable use, including self references and forward uses.
  PHI uses take their reachability from the incoming predecessor. Definitions
  in unreachable blocks still cannot feed reachable uses.
- Regressions cover unreachable SSA cycles, reachable PHIs with dead incoming
  edges, and rejection after making a cycle reachable or letting its definition
  escape into reachable code.
- Both original LLVM unreachable-use fixtures pass verified stable roundtrips
  and match Python. Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Shared block addresses and program address spaces

- Repeated blockaddress construction now reuses an existing value by following
  the block's reverse uses. This keeps use counts accurate without a cache that
  could become stale after operand replacement. Shared constants have shared
  operand edits; stable handles are preserved if edits converge two constants.
- Block addresses derive their pointer address space from the function, with
  matching checks in parsing, verification, and operand replacement. The parser
  also accepts whitespace before their argument list.
- Tests cover shared global initializers, nonzero program address spaces,
  replacement, reuse after edits, and rejection of address-space mismatches.
  LLVM's uselistorder_bb fixture passes and matches Python. The positive audit
  now passes 210/216; report: /tmp/llparse_assembler_blockaddresses.json.
- Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Structural reuse of operand-bearing constants

- Composite builders now reuse constants with matching types, properties, and
  input handles: aggregates, splats, GEPs, casts, binary/comparison/vector
  expressions, symbol modifiers, pointer authentication, and block addresses.
  Lookup follows the least used input's reverse uses instead of a cache that
  could become stale after edits. Empty aggregates use a value scan.
- Shared inputs have shared edits. If edits make two existing constants
  identical, both handles remain valid; automatic merging and general constant
  folding remain future work. Incomplete constants are not reused.
- Added ordinary_uses to distinguish LLVM User operands from auxiliary PHI
  predecessor and metadata/debug links. Use-list directives permute and count
  ordinary uses; all graph links remain available to RAUW and CFG edits.
- The full LLVM uselistorder fixture now passes and matches Python. Tests cover
  shared users, property/type distinctions, empty aggregates, disconnection and
  restoration, and debug references excluded from permutations but retained by
  replacement. The positive audit passes 211/216; report:
  /tmp/llparse_assembler_shared_constants.json.
- All 250 benchmark files still pass verified stable roundtrips with DCE
  enabled (zero removals in these optimized inputs). Report:
  /tmp/llparse_graph_shared_constants_250_dce.json. Full Rust tests, formatting,
  and Clippy pass, including 112 graph tests.

## 2026-10-16 — Attribute assignment spacing

- Attribute tokenization retains assignments as one borrowed source slice when
  whitespace surrounds the equals sign. String and integer attribute parsing
  trim assignment separators while preserving decoded name/value bytes.
- Regression coverage includes globals, functions, calls, groups, embedded
  equals signs, byte escapes, empty values, and malformed assignments.
- LLVM's globalvariable-attributes fixture now passes verified stable
  roundtrips and matches Python. Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Qualified ThinLTO summary references

- Summary references now carry a linked target and typed ReadWrite, ReadOnly,
  or WriteOnly access information. The default prints without a qualifier;
  restricted references print readonly/writeonly before the summary ID.
- Parsing, printing, and recursive handle validation preserve access qualifiers
  through nested summaries and forward references. Edits reject foreign handles
  without changing the definition; strict verification rejects missing targets.
- Tests inspect typed references, change access and targets, and check invalid
  qualifiers and stable roundtrips. The entire LLVM thinlto-summary fixture now
  passes and matches Python. Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Token-valued landing pads

- Landing pads can produce token values, as accepted by the local LLVM parser
  and verifier and used in its statepoint/remangling fixture. Tokens remain
  linked results, including resume uses and per-function exception-type checks.
- Added token landingpad/resume roundtrip coverage and rejection of mismatched
  resume types or missing personalities. The LLVM
  opaque-ptr-intrinsic-remangling fixture now passes and matches Python. This
  preserves its input names/types; it does not perform LLVM's intrinsic upgrades.
- Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Tagged GEP inrange constraints

- Replaced separate optional index/range fields with one GepInRange enum.
  Constant expressions support legacy index markers and modern byte bounds,
  preserving their distinct semantics in printing and structural reuse.
- Construction and verification check marker positions and range bounds;
  parsing rejects base-pointer markers, duplicate markers, and mixed forms.
  Inrange is restricted to constant expressions, as required by LLVM. This also
  corrects an earlier test that accepted it on ordinary GEP instructions.
- The full LLVM getelementptr fixture exposed a second verifier gap: fixed
  zero-initialized i32 vectors are legal struct selectors. They now work in
  instructions and constants. Nonuniform, out-of-range, negative, and scalable
  struct selector vectors remain rejected, following the local LLVM Type.cpp.
- Added typed-constraint, replacement, and selector regressions. The full LLVM
  fixture now passes verified stable roundtrips. Python deliberately rejects
  its legacy inrange syntax, so it cannot provide an output comparison.
- The positive audit passes 215/216; report:
  /tmp/llparse_assembler_gep_inrange.json. Full Rust tests, formatting, and
  Clippy pass, including 117 graph tests.

## 2026-10-16 — Empty definitions and shared source slot numbering

- Empty quoted value definitions are semantically unnamed. Global variables,
  aliases, ifuncs, function definitions, and declarations now share a monotonic
  source-slot allocator. Explicit numeric gaps advance it before subsequent
  empty or omitted names. Named values such as @"6" remain distinct from @6.
- The same allocation policy handles empty local arguments, block labels, and
  instruction results. Empty reference spellings remain rejected. Source IDs
  are still discarded after linking, and printing assigns canonical slots.
- Added mixed global-kind, quoted-number, empty-local, invalid backward-ID,
  overflow, and reference regressions. LLVM's skip-value-numbers-globals fixture
  now passes and matches Python.
- All 216 selected LLVM Assembler success fixtures pass verified stable
  roundtrips. This closes the current annotation-filtered audit, not all LLVM
  coverage. Report: /tmp/llparse_assembler_complete_positive.json.
- All 250 benchmark files also pass with graph DCE enabled (zero removals in
  these optimized inputs). Report:
  /tmp/llparse_graph_typed_constraints_250_dce.json. Full Rust tests, formatting,
  and Clippy pass, including 119 graph tests.

## 2026-10-16 — Atomic operand batches and dependent constant validation

- Added set_operands for coordinated changes validated against their final
  state. It accepts repeated identical assignments, rejects conflicts and
  foreign handles, and restores operand links, reverse-use ordering, and active
  use-order hints on validation failure. It also fills unassigned slots during
  construction. CFG/dominance repair remains the transformation's responsibility.
- RAUW now uses the batch API. Removing changed slots from each affected reverse
  use list once avoids repeatedly scanning that list for large replacements.
- Edits to shared constants recheck their dependent constant and instruction
  users. Direct instruction GEP edits now validate complete index paths, fixing
  accepted out-of-range selectors; edits inside a shared struct-index vector
  cannot silently make a GEP invalid. Whole-vector replacements are validated
  together, so a valid uniform replacement is not rejected halfway through.
- Tests cover coordinated comparison type changes, blockaddress retargeting
  across functions, shared constant/instruction GEP users, failed constant
  cycles, incomplete-slot restoration, duplicate requests, foreign values, and
  preservation/invalidation of formatting hints.
- Full Rust tests, formatting, and Clippy pass, including 124 graph tests.
  The selected LLVM Assembler audit remains 216/216 and the benchmark replay
  with DCE remains 250/250 (zero removals). Reports:
  /tmp/llparse_assembler_batch_edits.json and
  /tmp/llparse_graph_batch_edits_250_dce.json.

## 2026-10-16 — Primary linked IR API and plain entity names

- The root LLVM IR API now exposes the linked Module, Instruction, Block,
  Function, Global, Constant, and IndirectSymbol types, without Graph prefixes.
  The former ValueModule/ValueModuleItem names are Module/ModuleItem, and
  IrError implements Display and Rust's Error trait.
- llvm_parse::parse (also parse_module) builds the linked IR; the primary
  print_module prints and verifies it. Explicit unverified entry points retain
  their link/handle checks. DataLayout::for_module and its default-layout variant
  consume this model and resolve its named types.
- Moved the old source-retaining model and verifier to llvm_ir::syntax, with
  explicit llvm_parse::syntax and llvm_print::syntax APIs. Existing syntax-based
  strength-reduction passes and examples import that namespace. They still need
  migration to handles; this commit does not claim that work is complete.
- Linked DCE is exported directly from llvm_passes. The primary corpus CLI is
  llvm_roundtrip; the source-retaining CLI is llvm_syntax_roundtrip. Updated the
  corpus probe default and the API documentation. This is an intentional API
  change: callers using the old names must choose the linked or syntax model.
- A compiled API example parses, edits uses, verifies, and prints with ordinary
  Rust error propagation. Layout tests cover fallback settings, explicit module
  overrides, and named aggregate layout.
- Full tests (125 module tests and the compiled example), formatting, Clippy,
  and all example builds pass. All 216 selected Assembler fixtures and all 250
  benchmark inputs with DCE still roundtrip; the 14 original parser fixtures
  also roundtrip through the syntax CLI. Representative primary CLI output
  matches Python. Reports: /tmp/llparse_assembler_primary_api.json and
  /tmp/llparse_primary_api_250_dce.json.

## 2026-10-16 — Handle-based scalar GEP analysis and constant rebuilding

- Added decompose_gep and decompose_gep_constant, matching Python's reusable
  llvm_ir/gep.py analysis. Results contain the base handle, pointer index width,
  original symbolic index handles and byte strides, and a wrapped signed byte
  constant. Integer arithmetic uses arbitrary precision, including i1 true as
  signed -1 and index widths larger than the host integer width.
- Named aggregate layout, struct offsets, and array allocation strides use
  DataLayout. Vector element strides use store size, not allocation padding.
  Unsupported vector results, scalable layouts, and bit-addressed vector
  elements report errors. Decomposition does not inspect or distribute through
  the instructions defining symbolic indices and does not mutate the module.
- Added rebuild_constant to reconstruct a constant with new input handles while
  retaining its type/properties. Existing users retain the original constant;
  rebuilding uses the checked, structurally sharing constant builders. This is
  needed to lower constant graphs inside one function without changing globals
  and other functions that share them.
- Seven tests cover named structures, term order and identity, renaming, narrow
  address-space index widths, signed booleans, wide offsets, padded vector
  elements, unsupported layouts, foreign handles, and shared constant rebuilding.
- Added llvm_gep_offsets and compare_gep_decomposition.py for replayable Python
  comparisons. The four preparation fixtures match; replaying the established
  250-file benchmark selection also matches all files and 40,702 supported
  scalar GEP decompositions. The comparison checks operand positions, index
  widths, strides, and constant offsets, not merely printed syntax.
- Full Rust tests, formatting, Clippy, and example builds pass. These are the
  analysis/rebuilding prerequisites; the linked GEP lowering pass itself is
  still being migrated.

## 2026-10-16 — Linked scalar GEP lowering

- Added lower_scalar_geps and lower_scalar_geps_in_module. The pass uses typed
  properties, operand handles, insertion, RAUW, and erasure to emit index-width
  casts, scaling with GEP-derived wrap flags, and byte GEP chains. It retains
  vector-result GEPs and recognizes already canonical byte GEPs on subsequent
  runs, preserving their handles and reporting no change.
- Constant graphs are walked iteratively and rebuilt for the selected function.
  Globals and other functions retain the original shared constants. All GEP
  decompositions, including nested constants, are planned before mutation;
  unsupported scalable layouts and nonliteral constant-expression indices are
  rejected before modifying a function or module. Pass boundaries verify IR.
- Result names, unique temporary names, and debug locations are preserved.
  Debug records and metadata references follow RAUW through the common graph.
  Narrow address-space index widths and arbitrary-precision constant offsets
  are covered by the same decomposition used for analysis.
- The primary scalar_gep_preparation CLI now uses linked IR; the previous CLI
  is scalar_gep_syntax_preparation. The Python pass comparison driver supports
  replaying the established corpus reports.
- Eight lowering tests cover aggregates, multiple terms, casts and flags,
  constant sharing, debug references, name collisions, unsupported-input
  preflight, vectors, wide indices, cycles, and repeated application.
- Full pass output matches Python on all 250 benchmark files, with zero
  unsupported inputs or mismatches. Comparison output is recorded at
  /tmp/llparse_linked_gep_comparison.txt. The four preparation fixtures also match.
- Confirmed a Python bug with tests/fixtures/gep_unreachable_zero_cycle.ll:
  lower_geps raises AssertionError after erasing one member of a valid
  unreachable zero-offset GEP cycle. Rust initially failed with LiveUses on the
  same input. It now breaks the resulting unreachable self-alias with undef,
  updates debug references, and erases the cycle. Regression coverage includes
  direct self references and multi-instruction cycles.
- Full Rust tests, formatting, Clippy, and all example builds pass. The older
  syntax-based strength-reduction pipeline still needs migration to this API.

## 2026-10-16 — CFG edge splitting and parallel PHI consistency

- Added split_edge over a source block and successor occurrence. It inserts a
  new branch block immediately after the source, retargets the existing edge
  operand, and repairs the corresponding incoming label in every destination
  PHI. Existing instruction, result, and operand handles remain stable.
- Branches, switches, and invoke/callbr normal/default edges are supported,
  including parallel switch edges and self-loop backedges. The new branch
  inherits the source debug location. Indirect destinations and unwind edges
  require specialized transformations and are rejected before mutation.
- Local preflight rejects malformed PHI multiplicity, unsafe destinations,
  invalid successor indices, foreign blocks, and requested local-name collisions.
  Tests verify failure without changes, edge multiplicity, PHI slot identity,
  fresh dominance queries, invoke/callbr result availability, and roundtrips.
- PHI verification now requires repeated entries for one predecessor to carry
  the same incoming value, matching LLVM Verifier.cpp. An older switch test
  fixture had incorrectly used different values for its parallel edges; it is
  corrected, with a separate regression checking rejection of that invalid IR.
- Full Rust tests, formatting, and Clippy pass, including eight CFG-edit tests.
  The selected LLVM Assembler audit remains 216/216. Report:
  /tmp/llparse_assembler_cfg_edits.json.

## 2026-10-16 — Unique symbols and collision-safe local printing

- Added a module-owned byte-name index for global variables, functions, aliases,
  and ifuncs, exposed through named_global. These actual symbol names share one
  namespace. Construction and renaming resolve collisions with numeric suffixes;
  clearing or changing a name removes the old lookup. Link verification checks
  both directions of the symbol-name index.
- Local names remain debug labels. The printer assigns unique assembly names
  across arguments, blocks, and instruction results within each function while
  leaving the context's requested names and operand/use links untouched. It
  reserves all explicit names before generating suffixes, so an existing x.1
  is not displaced by a second value named x.
- Byte-valued and quoted numeric names retain their identity and remain separate
  from unnamed numeric slots. Each function has an independent printing scope;
  global symbols do not consume local names.
- Five new tests cover mixed global-kind collisions, lookup and alias references
  after renaming, clearing and reusing symbol names, non-UTF-8 names, numeric
  assembly slots, local collisions across value kinds, reserved suffixes, and
  stable printing without context mutation.
- Full Rust tests, formatting, and Clippy pass. The selected LLVM Assembler
  audit remains 216/216; report: /tmp/llparse_assembler_name_scopes.json.

## 2026-10-16 — Personality constants and register bitcasts

- Broadened the Transform corpus audit to 1,000 selected LLVM fixtures. The
  initial result was 978 stable verified roundtrips. Integer personality
  constants and MMX bitcasts exposed restrictions in the Rust type checks.
- Function personality data now accepts nonpointer constants while retaining
  typed operand updates and reciprocal uses. Function data rejects inline
  assembly values even when their pointer type matches the operand slot.
- Bitcasts account for the primitive widths of scalar x86_mmx (64 bits) and
  x86_amx (8192 bits), matching the local LLVM implementation. Pointer casts
  and unequal widths remain rejected.
- Three regression tests cover parsing, printing, operand updates, rejected
  replacements without mutation, and valid/invalid register bitcasts.
- The same 1,000-file selection now passes 987 files; remaining failures need
  individual investigation. Report: /tmp/llparse_transforms_personality_mmx.json.
  Four representative files compared against Python yielded two matches and
  two Python-unsupported inputs, with no mismatches or Rust failures.
- Full Rust tests, formatting, and Clippy pass.

## 2026-10-16 — Target extension type parameters

- TargetExt names now hold LLVM string bytes instead of UTF-8 strings. Printing
  escapes quotes, backslashes, non-UTF-8 bytes, and NULs; empty names roundtrip.
- Integer parameters use u32, matching LLParser::parseTargetExtType. The parser
  rejects negative/overflowing integers and type parameters after integer
  parameters, rather than silently reordering the supplied parameters.
- Regression tests inspect the structured fields, nested and void parameters,
  byte-name escaping, maximum integers, declaration roundtrips, and invalid
  parameter ordering/ranges. Full Rust tests, formatting, and Clippy pass.


## 2026-10-16 — Indirect branch constant addresses

- Fixed indirectbr operand parsing to split at top-level commas. A direct
  blockaddress contains a nested comma between its function and block inputs;
  this previously split the instruction before its actual destination list.
- Regression coverage checks the linked blockaddress operands, CFG successors,
  exact printing, and rejection of missing separators or extra operands.
- Both indirect-branch tests, formatting, and Clippy pass. The original LLVM
  LoopSimplify/2012-03-20-indirectbr.ll fixture now roundtrips and matches Python.
  Replaying the 1,000 selected Transform fixtures gives 988 stable verified
  roundtrips; report: /tmp/llparse_transforms_indirectbr.json.

## 2026-10-16 — Instruction keyword token boundaries

- Instruction opcodes and integer, cast, fast-math, and GEP flags now recognize
  keyword boundaries at punctuation, rather than requiring a literal space.
  Compact vector/aggregate operands and tab-separated flags parse correctly.
- Added regression coverage for structured parsing and canonical printing of
  adjacent vector and array types, casts, arithmetic flags, and GEP flags.
  Longer identifier tokens such as addnuw remain invalid.
- Three previously failing LLVM InstCombine fixtures now roundtrip and match
  Python: vector_insertelt_shuffle.ll, its inseltpoison variant, and
  matrix-multiplication-negation.ll. Full Rust tests and Clippy pass.

## 2026-10-16 — Consistent opaque pointers in the linked parser

- Routed every linked-parser type entry point through recursive opaque-pointer
  normalization. Legacy pointer spelling previously survived in function
  arguments and instruction operands but was erased for GEP results and some
  global declarations, causing incorrect operand and symbol type mismatches.
- The linked model now uses opaque pointer identity for legacy input, including
  nested aggregates, explicit call signatures, metadata, constants, attributes,
  and function data. Memory instructions retain their explicit access types.
  Standalone type parsing and the older source-retaining parser preserve the
  legacy dialect; manually constructed TypedPointer values retain their checks.
- Added a mixed-dialect regression that checks equivalent modern input, nested
  address spaces, constants, calls, metadata, and stable canonical printing.
  Updated the former parser pointee-check test to reflect LLVM's opaque-pointer
  upgrade: a legacy pointee spelling does not constrain a memory access type.
- Full Rust tests, formatting, and Clippy pass. The two affected LLVM Transform
  fixtures roundtrip and match Python. Assembler audit remains 216/216; the
  selected Transform audit is now 993/1,000 (including the preceding token fixes).
  Reports: /tmp/llparse_assembler_pointer_normalization.json and
  /tmp/llparse_transforms_pointer_normalization.json.

## 2026-10-16 — Module property assignments and numeric attribute boundaries

- Repeated source_filename, target triple, and target datalayout assignments
  now replace the previous property value, matching the local LLVM parser.
  Module item order retains one entry for each property. A regression checks
  replacement before definitions and the resulting default program address space.
- Leading align/alignstack attributes consume their numeric argument separately
  from a following value token, so align 8%src parses as alignment 8 and %src.
  A regression checks canonical printing and reparsing of adjacent local names.
- LLVM's MemCpyOpt/nonlocal-memcpy-memcpy.ll and LoopVectorize/
  interleaved-accesses-masked-group.ll now roundtrip and match Python.
- Full Rust tests, formatting, and Clippy pass. The GCOV three-element-mdnode.ll
  fixture is not a complete standalone module: its RUN commands append !10,
  which explains its unresolved metadata failure in the raw corpus audit.

## 2026-10-16 — Global initializer continuations

- Global statement assembly now accepts continuations after a complete type,
  including literals and global references on subsequent lines. A leading
  symbol counts as a new module item only when it has an assignment, so a
  standalone @reference remains part of its initializer.
- Regression coverage includes scalar literals, symbol references, packed
  aggregates, external declarations, and the next function declaration.
- The LLVM coroutine fixture coro-async-addr-lifetime-infinite-loop-bug.ll
  now roundtrips and matches Python. Full Rust tests, formatting, and Clippy
  pass. Selected audits: 216/216 Assembler and 996/1,000 Transform fixtures.
  Reports: /tmp/llparse_assembler_multiline_globals.json and
  /tmp/llparse_transforms_multiline_globals.json.

## 2026-10-16 — Adjacent metadata definitions

- Metadata definition boundaries now follow their balanced tuple or specialized
  node delimiters. Multiple definitions on one physical line become separate
  parser inputs without retaining source text in the IR.
- Regression coverage includes named and distinct metadata, forward and cyclic
  references, specialized fields, nested tuples, and strings containing apparent
  delimiters and assignments. Equivalent separated input prints identically.
- LLVM GlobalOpt/2009-03-05-dbg.ll now roundtrips and matches Python. Full Rust
  tests, formatting, and Clippy pass. Audits: 216/216 Assembler and 997/1,000
  raw Transform fixtures. Reports: /tmp/llparse_assembler_metadata_boundaries.json
  and /tmp/llparse_transforms_metadata_boundaries.json.
- Also assembled the missing !10 node required by the GCOV fixture's RUN setup
  into /tmp/llparse_gcov_three_element_complete.ll. That complete input verifies,
  roundtrips, and matches Python. The raw incomplete file remains an audit
  failure; the other two raw failures are compact function definitions.

## 2026-10-16 — Compact function bodies

- Added top-level source-token scanning that keeps quoted names, strings, and
  balanced operand groups intact. Function body openings are recognized by
  parsing candidate headers, so return aggregates, prefix data, and quoted
  braces cannot be mistaken for the body delimiter.
- Function parsing now uses a queue of source fragments. Labels, multiple
  instructions, and closing braces may share a physical line. Candidate
  instruction boundaries are checked against the instruction grammar; opcodes
  introducing constant expressions remain part of their surrounding operand.
- Continuations for invoke/callbr/landingpad are split again after assembly, so
  following compact statements remain separate. The parser retains ordinary
  operand resolution, CFG checks, SSA slots, and implicit unlabeled blocks.
- Three regression tests cover aggregate headers/returns, constants, quoted
  assembly, named and implicit blocks, multi-instruction bodies, labels and
  trailing braces, multiline invoke continuations, and invalid SSA/CFG inputs.
- Both affected LLVM fixtures (EntryExitInstrumenter/mcount.ll and
  ThinLTOBitcodeWriter/split-dsolocal.ll) roundtrip and match Python. Full Rust
  tests pass, including nine token/layout tests; formatting and Clippy pass.
- Audits: 216/216 Assembler and 999/1,000 raw Transform fixtures. Reports:
  /tmp/llparse_assembler_compact_functions.json and
  /tmp/llparse_transforms_compact_functions.json. The sole raw failure is the
  GCOV fixture requiring appended metadata, whose complete input was verified
  in the preceding work item. These audits do not establish complete LLVM IR
  coverage or complete verification of the editable API.

## 2026-10-16 — Structural type validation and checked builders

- Added Type::validate and TypeValidationError, with LLVM's integer-width and
  address-space limits, vector count bounds, container element restrictions,
  and function result/parameter shape checks. Validation traverses contained
  types iteratively. Named references remain leaves; alias resolution and
  sizedness require context and are not established by this check.
- The type parser validates before legacy pointer normalization. Checked module
  entry points preflight argument/result types, constants, globals, function
  data, aliases/ifuncs, inline assembly, and GEP/alloca/call properties. Typed
  attributes participate in structural checks, and range widths use the same
  integer limit. Module verification also validates stored structural types.
- Typed function constructors, global declaration/definition helpers, and the
  undef helper add_constant now return Result. Inline metadata construction
  also returns Result; metadata definition/fill operations preflight typed
  payloads before retaining them. Updated parser, linked GEP
  lowering, and API callers to propagate failures. The default void-function
  helper remains infallible. Undef/poison/zero constants reject function, void,
  and label types instead of accepting them unconditionally.
- Four tests cover exact legal bounds (without allocating huge constant
  payloads), invalid nesting, legacy pointer checks before upgrade, contextual
  classifications, checked helper results, and rejection without symbol,
  instruction, property, or printed-module changes.
- Python rejects the three checked invalid declarations (oversized integer,
  oversized address space, and zero-length vector), confirming these as Rust
  validation gaps. Rules were checked against the local LLVM Type.cpp,
  DerivedTypes.h, Type.h, and LLParser.cpp implementations.
- Full tests, formatting, Clippy, and the roundtrip example build pass. Selected corpus
  audits remain 216/216 Assembler and 999/1,000 raw Transform fixtures, with
  the known incomplete GCOV input as the sole raw failure. Reports:
  /tmp/llparse_assembler_type_validation.json and
  /tmp/llparse_transforms_type_validation.json.

## 2026-10-16 — Named type queries and sizedness verification

- Added Module::resolve_type and validate_type with detailed TypeQueryError
  results. Queries distinguish opaque declarations, unknown names, cyclic
  aliases, and invalid contained types revealed by aliases. Recursive identified
  structs are valid; recursion through non-struct aliases without a nominal
  struct boundary is rejected. Queries do not mutate names or type identity.
- Added TypeSizeKind (Fixed/Scalable/Unsized), type_size_kind, is_type_sized, and
  contains_scalable_type. Sizedness is independent of fixed byte-layout support
  or overflow. Homogeneous scalable-vector structs are sized; mixed/nested
  scalable structs, opaque types, and by-value recursive structs are unsized.
  Storage queries stop at pointers. Target extension classification follows the
  local LLVM Type.cpp layout rules, including spirv.* and aarch64.svcount.
- Module verification now resolves stored type references and typed annotations,
  checks sized byval/byref/inalloca/preallocated payloads, rejects unsized memory
  operations, and enforces scalable-global and scalable-struct GEP restrictions.
  Opaque declarations and supported scalable memory operations remain valid.
- Corrected an older constant-interning test that stored scalable vectors in
  globals. Its scalable cases now use two function returns; it still checks
  shared identity and both executable users while retaining the other global
  cases.
- Five new tests cover resolution, aliases hiding invalid type kinds, recursive
  graphs, unknown references, fixed/scalable/unsized distinctions, layout overflow,
  opaque declarations, memory uses, and typed attribute payloads.
- Full Rust tests, formatting, Clippy, and roundtrip example build pass. The
  selected audits remain 216/216 Assembler and 999/1,000 raw Transform fixtures.
  Reports: /tmp/llparse_assembler_type_queries.json and
  /tmp/llparse_transforms_type_queries.json.
- Rust rejects seven original LLVM Verifier fixtures annotated to fail for
  unsized/scalable struct alloca/load/store/GEP operations. A valid homogeneous
  scalable-memory example in /tmp/llparse_homogeneous_scalable_memory.ll also
  roundtrips and matches Python. LLVM binaries were not executed; rules were
  checked against the local Type.cpp, LLParser.cpp, and Verifier.cpp sources.

## 2026-10-16 — Opaque struct declaration and body lifecycle

- Named declarations now have module-checked NamedTypeId handles, returned by
  add_type_definition and stored in ModuleItem::TypeDefinition. Added lookup
  and reference helpers; the printer resolves declaration handles through the
  module. Link verification checks the type-name index and declaration items.
- Added declare_struct and one-time define_struct_body. Fields are checked
  against the current context before mutation; referenced declarations may
  still be opaque. Foreign handles, invalid fields, unknown declarations,
  aliases with existing bodies, and repeated fills leave the declaration intact.
- Body filling preserves handles, existing value/operand identities, and module
  item order. Queries immediately see new sizes and aggregate paths. Existing
  DataLayout objects retain their snapshots, so documentation now calls out
  rebuilding them after refinement. Type references themselves remain name-based.
- Three tests cover incremental allocation construction, direct/transitive size
  changes, old/new layout snapshots, stable handles across arena growth, mutual
  recursion and packed bodies, exact roundtrips, foreign ownership, duplicate
  declarations, and rejected edits without state changes.
- Full tests, formatting, Clippy, and the roundtrip example build pass. Selected
  audits remain 216/216 Assembler and 999/1,000 raw Transform fixtures. Reports:
  /tmp/llparse_assembler_struct_lifecycle.json and
  /tmp/llparse_transforms_struct_lifecycle.json.

## 2026-10-16 — Scalable data layout and register storage types

- Added TypeSize with fixed/scalable coefficients, explicit fixed conversion,
  minimum queries, and checked arithmetic. Nonzero mixed fixed/scalable sums
  are rejected rather than losing the runtime vscale term.
- Added type_size_in_bits, type_store_size, type_alloc_size, and
  type_struct_layout. StructLayout has a defaulted size parameter, preserving
  its existing fixed API while allowing StructLayout<TypeSize> offsets. Arrays
  use padded element allocation strides; homogeneous scalable-vector structs
  expose scaled offsets. Mixed/nested scalable structs remain unsupported as
  unsized, consistent with LLVM's type rules. Existing u64 layout queries reject
  scalable results; ABI alignment queries now support them.
- Added x86_mmx and x86_amx size/alignment rules, including MMX vector alignment
  overrides and AMX's fixed 64-byte ABI alignment. Named vector element aliases
  resolve before layout checks. Internal alias inspection borrows definitions
  instead of cloning them.
- Centralized target-extension storage representations on Type and reused them
  from module sizedness queries and DataLayout. Known spirv.* types use pointer
  layout, aarch64.svcount uses its scalable vector layout, and unknown extension
  layouts remain unsized. Rules were checked against local LLVM DataLayout.cpp,
  DataLayout.h, and Type.cpp; no LLVM binary was executed.
- Five new tests cover checked size arithmetic, sub-byte vectors, allocation
  padding, zero-length scalable arrays, overflow, alignment overrides, scaled
  struct offsets, packed structs, invalid mixed/nested structs, named aliases,
  and register/target-extension layouts. Full tests, formatting, Clippy, and
  all example builds pass.
- Replayed scalar GEP lowering against Python on all 250 benchmark files:
  matched=250, mismatched=0, unsupported=0, failures=0. Report:
  /tmp/llparse_geps_scalable_layout_comparison.txt. The pass retains its fixed
  layout requirement; scalable layout queries prepare the API for other passes.

## 2026-10-16 — Checked GEP property edits and atomic rewrites

- Closed a mutation gap: set_gep_properties previously retained a new source
  element type without checking an instruction's existing complete index path.
  Complete instructions now preflight both source-type constraints and that
  path. Incomplete operand slots still permit staged construction. Source checks
  are shared with semantic verification, including valid scalable vector sources
  and the restriction on structs containing scalable data.
- Added set_gep_properties_and_operands for related edits that are only valid
  together, such as moving a field to a differently shaped struct. It checks
  the joint final state through the operand transaction and restores properties,
  links, reverse-use ordering, and directives on failure. Results and operand
  slots retain their handles. Dominance repair remains the pass's responsibility.
- Scalar GEP lowering now initializes emitted GEPs through the combined API.
- Five tests cover invalid path and source edits without mutation, preserved
  use-list hints, fresh byte-offset analysis after a valid property edit,
  incomplete construction and forward struct bodies, valid scalable sources,
  joint layout/selector updates, failures before/after staging operands, foreign
  values, and restoration of an uninitialized instruction on failure.
- Full tests, formatting, and Clippy pass. All eight linked GEP lowering tests
  pass after moving its emitter to the combined API.
- Full scalar GEP preparation output still matches Python on all 250 benchmark
  files, with zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_atomic_edits_comparison.txt.

## 2026-10-16 — Typed comparison algebra and native edits

- Added inverse and swapped operations for every integer and floating comparison
  predicate, plus delegation on ConstantPredicate. Floating inversion switches
  ordered/unordered relations as required for NaN outcomes; false/true and
  ord/uno predicates are covered. Maps were checked against local LLVM
  CmpInst::getInversePredicate/getSwappedPredicate in Instructions.cpp.
- Added invert_comparison and swap_comparison_operands. Inversion complements
  the condition seen by existing result users. Swapping preserves the condition
  by updating both inputs and the predicate; result/operand handles, flags, and
  metadata remain stable. Operand reassignment uses the existing transaction.
  Missing predicates/inputs and wrong instruction kinds fail without edits.
- Fixed the common fast-math getter/setter to include fcmp, which previously
  required accessing full FcmpProperties. Added a symmetric fcmp predicate
  getter/setter; setting a predicate preserves flags. Uninitialized fcmp flags
  require an explicit predicate rather than synthesizing one.
- Six tests evaluate all byte-value pairs for every integer predicate and all
  floating outcome classes using NaNs, infinities, signed zero, and ordered
  values. Native tests cover flags, metadata, use-list directives, operand and
  result identity, incomplete construction, rejected operations, identical
  inputs, constant rebuilding without changing old users, and roundtrips.
- Full Rust tests, formatting, and Clippy pass. Existing batch operand edits
  already support changing both comparison input types, so no separate property
  transaction was necessary for comparisons.

## 2026-10-16 — Successor selection with PHI repair

- Added select_successor for reducing a branch or switch to one existing
  successor occurrence after a pass proves the choice appropriate. The
  terminator and retained operand handles stay stable, including the selected
  occurrence among parallel edges. Self-loop and successor PHIs are repaired;
  PHIs losing every input are replaced with poison and erased through one
  operand transaction, updating debug references and cyclic PHI uses.
- Single-input PHIs, unreachable blocks, and dead condition producers remain
  for later simplification. The branch retains debug, loop, and annotation
  metadata, following local LLVM ConstantFoldTerminator. Empty-PHI poison
  replacement follows PHINode::removeIncomingValue; LLVM binaries were not run.
- Invalid selections, foreign blocks, unsupported terminators, malformed PHI
  multiplicities, and unequal repeated predecessor values fail before edits.
- Seven tests cover branches, switches, parallel edges, stable handles,
  metadata, side-effecting conditions, debug records, self loops, fresh
  dominance queries, cyclic empty PHIs, roundtrips, and rejection without
  mutation. A test initially tried to read an erased value; the public API
  correctly rejects that handle, and the assertion now checks rejection.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.

## 2026-10-16 — Checked switch case edits

- Added append_switch_case and remove_switch_case over native instruction,
  block, and value handles. Adding a case takes an explicit incoming value
  for every destination PHI, keyed by PHI handle. Missing, extra, duplicate,
  wrong-type, and cross-function inputs are rejected before mutation; parallel
  edges must carry identical values. Case values must be unique integer
  literals of the condition's type, including canonical boolean comparisons.
- Removing a case repairs the matching incoming occurrence in each destination
  PHI. Shared planning/application code with select_successor preserves surviving
  handles, handles self loops, and replaces empty PHIs with poison through the
  operand transaction, including debug users and cyclic PHIs. Surviving cases
  retain their order; single-input PHIs and switches with no cases remain.
- Both edits remove prof metadata because their branch weights would be stale.
  Other attachments remain. Failed edits preserve use ordering and directives;
  successful edits discard stale directives. Semantic correctness and any
  dominance repair from newly introduced edges/inputs remain the caller's job.
- Eight new tests cover parallel cases, a new predecessor with multiple PHIs,
  arbitrary PHI input-list order, add/remove composition, stable handles,
  poison/debug repair, self loops, boolean duplicates, invalid values and PHI
  inputs, foreign handles, cross-function destinations, malformed existing PHIs,
  wrong instruction kinds, metadata, directives, and verified roundtrips.
- Checked switch operand ordering and case semantics against local LLVM
  SwitchInst definitions. LLVM's raw removeCase moves the last case into the
  removed slot; this API deliberately preserves surviving order and handles.
  No LLVM binary was executed. Full Rust tests, formatting, Clippy across all
  targets, and diff checks pass.

## 2026-10-16 — Named instruction operand views

- Added branch_operands, switch_operands, phi_incomings, gep_operands, and
  call_operands over existing operand slots. Public role types distinguish
  conditional/unconditional branches, PHI value/predecessor pairs, switch
  value/destination pairs, GEP base/indices, and callee/arguments/bundle inputs/
  call destinations. Switch and PHI iterators preserve parallel occurrences,
  support exact lengths and reverse traversal, and borrow instruction storage
  independently of a temporary view wrapper. The views allocate nothing and
  leave value resolution and checked mutation on Module.
- Getters reject incompatible opcodes/shapes without interpreting text. Staged
  construction still exposes unfilled slots, zero-case switches, and empty
  PHIs; call views require properties before determining operand boundaries.
- CFG switch queries, successor selection, switch case edits, PHI repair,
  call destination lookup, and switch/PHI printing now use named views. Scalar
  GEP analysis uses the base/index view and no longer constructs a temporary
  vector of all resolved operands; constant GEPs reuse that decomposition.
- Four integration tests cover live edits through view handles, surviving case
  identity, repeated targets, PHI iteration, GEP index replacement and reverse
  uses, direct/indirect calls, invoke/callbr destinations, ordinary arguments
  versus bundles (including an empty bundle), temporary view iteration, staged
  construction, and verified parse/print/reparse stability.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Replayed the selected LLVM corpus: Assembler 216/216, Transform 999/1000.
  The sole failure remains the raw incomplete GCOV three-element-mdnode input;
  the version completed by its RUN command also roundtrips successfully.
  Reports: /tmp/llparse_assembler_operand_views.json and
  /tmp/llparse_transforms_operand_views.json.

## 2026-10-16 — Instruction result-kind validation

- Closed a shared frontend validation gap: minimal token-valued PHIs and
  selects were accepted and roundtripped by both Rust and Python. The local
  LLVM Verifier.cpp and Instructions.cpp explicitly reject these operations;
  test/Verifier/token1-without-asserts.ll and token2.ll provide corresponding
  negative tests. Python was checked through compare_llvm_roundtrip.py before
  the fix (all three probes, including the legal freeze-token control, matched).
  The original Python checkout was not modified; no LLVM binary was executed.
- Instruction signatures now require every present result to have first-class
  type, restrict metadata results to call/invoke, and forbid token results for
  PHI/select. Void instructions use no result handle. Construction rejects
  invalid kinds before allocation; instruction form queries and verification
  apply the same rules through resolved aliases. Forward type references remain
  constructible and are checked again once their definitions become available.
- Five tests cover frontend rejection, builder insertion/append failures
  without block/name changes, known and later-defined aliases, aggregate
  PHIs/selects/freezes, freeze token, token-returning intrinsics, and funclet
  token results. The two local LLVM negative tests now fail as expected while
  the freeze-token control still roundtrips.
- Updated stale LLVM TODO entries to record the primary graph, exact integer/
  float constants, and editable annotations already implemented, while retaining
  remaining semantic verification, type identity, operand API, and pass
  migration work. This does not claim full LLVM IR coverage.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Positive corpus results remain Assembler 216/216 and Transform 999/1000,
  with only the known raw incomplete GCOV input failing. Reports:
  /tmp/llparse_assembler_result_types.json and
  /tmp/llparse_transforms_result_types.json.

## 2026-10-16 — Module-aware type printing boundary

- Traced named type references through construction, parsing, layout queries,
  and printing. Declarations already have NamedTypeId handles, but Type::Named
  references still carry strings. Primary printing previously relied directly
  on standalone Type::Display throughout, which cannot look up future type
  handles in their owning module.
- Added Module::display_type and the borrowed TypeDisplay formatter. Recursive
  formatting retains module context through arrays, vectors, structs, function
  signatures, typed pointers, and target-extension type parameters. Named
  references remain nominal rather than expanding bodies. Standalone type
  formatting shares the same implementation without module context for the
  source reader and syntax compatibility model.
- Added display_named_type for checked declaration handles and used it for
  definition headers. Foreign-handle rejection is covered alongside existing
  declaration lifecycle checks. The primary printer now uses module-aware
  formatting for signatures, globals/indirect symbols, constants, metadata,
  use-list directives, typed attributes, and every instruction type annotation.
- This is preparation for type-reference identity migration, not its completion:
  Type::Named still stores strings, and parser/builders/layout queries still
  need to move to module-owned references.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus replay remains Assembler 216/216 and Transform 999/1000, with the
  previously known raw incomplete GCOV metadata fixture as the sole failure.
  Reports: /tmp/llparse_assembler_type_formatting.json and
  /tmp/llparse_transforms_type_formatting.json.

## 2026-10-16 — Module-owned named type references

- Added Type::Identified(NamedTypeId). Primary parsed graphs now use declaration
  identity throughout their stored type annotations instead of copied names.
  Type::Named remains the unresolved type-reader/syntax compatibility form.
  named_type_ref returns the module-owned form; equal declaration bodies do not
  make distinct handles interchangeable, and same-spelled types in different
  modules remain distinct.
- Added bind_type and preflighted bind_type_names. Binding walks nested types,
  values, declaration bodies, signatures, globals/indirect symbols, inline asm,
  typed attributes/groups, metadata/wrappers, call properties/bundles, memory
  properties, and GEP constants. Literal interning keys are rebuilt alongside
  value types. Operand/value handles and use lists remain unchanged. The parser
  defers binding until operand resolution completes, preserving forward and
  recursive references; unverified parsing binds known names and retains missing
  names for diagnosis. Native builder boundaries bind known names immediately,
  and new declarations resolve earlier staged references.
- Type queries resolve both reader names and declaration IDs, with cycle sets
  keyed by identity and ownership errors exposed through TypeQueryError::Handle.
  Layout snapshots record ID-to-declaration mappings and support bound references
  independently of later renaming. Opaque refinement still requires rebuilding
  a layout snapshot when storage changes.
- Added rename_named_type. It changes the context name after binding references,
  preserving type identity, literal sharing, graph handles, and layout. Duplicate
  names, foreign handles, and unresolved references reject before name edits.
  Primary printing resolves IDs in module context. display_type now returns a
  Result and rejects foreign handles before formatting; standalone Type::Display
  uses a diagnostic spelling for IDs without a module, not assembly text.
- Five new tests cover parsing/binding across annotations, nested forward types,
  globals/constants, byval attributes, debug metadata, literal interning, failed
  binding without partial edits, repeated binding, recursive types, renaming,
  layout snapshots, foreign types in builders/properties/attributes, distinct
  declarations with identical bodies, and unchanged value/string names.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Native scalar GEP preparation still matches Python on all 250 benchmark files,
  with zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_type_identity_comparison.txt. Corpus roundtrips remain
  Assembler 216/216 and Transform 999/1000, with only the known raw incomplete
  GCOV input failing. Reports: /tmp/llparse_assembler_type_identity.json and
  /tmp/llparse_transforms_type_identity.json.
- Type/comdat byte names and distinct numbered type namespaces remain open;
  this migration does not claim complete LLVM semantic or syntax coverage.

## 2026-10-16 — Byte-valued type/comdat names and numbered type namespaces

- Added TypeName with named-byte and numbered-u32 variants. The type reader,
  module declaration indices, type binding/queries, diagnostics, printing, and
  layout snapshots now retain the difference between %0 and %"0". Native string
  arguments denote named strings; TypeName::Number selects the numbered
  namespace. The syntax compatibility reader/layout use the same tags.
- Added ComdatName for byte-valued comdat symbols. Declarations and explicit
  function/global references no longer require UTF-8, and implicit membership
  compares raw symbol bytes. Numeric comdat names use quoted spelling; a bare
  dollar-number token is rejected. Quoted empty names are supported, while
  unnamed functions/globals require explicit comdat membership.
- Removed the UTF-8 namespace conversion helper and switched type declaration
  and comdat formatting to their typed names. Escaped non-UTF-8, quotes, and
  backslashes retain exact bytes. NUL-containing type/comdat names and type
  numbers outside LLVM's 32-bit range are rejected. Native insertion/renaming
  failures preserve module state. Lexical and namespace rules were checked
  against local LLLexer.cpp and LLParser.cpp; no LLVM binary was executed.
- Five tests cover independent type identity/layout for numbered and quoted
  numeric names, compatibility-reader layout, byte and empty names, renaming,
  implicit/explicit byte-valued comdats, anonymous globals with explicit empty
  comdats, numeric boundaries, invalid spellings, NULs, and rejected native edits.
- All three new valid name probes match Python roundtrip behavior; Python
  already distinguishes string and integer type keys. These were Rust gaps.
  Native scalar GEP output still matches Python on all 250 benchmark files:
  /tmp/llparse_geps_type_names_comparison.txt. No mismatches, unsupported inputs,
  or failures occurred.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with the
  known raw incomplete GCOV input as the sole failure. Reports:
  /tmp/llparse_assembler_type_names.json and /tmp/llparse_transforms_type_names.json.

## 2026-10-16 — Comdat handles and forward-reference lifecycle

- Replaced bare comdat indices in function/global properties and module items
  with module-checked ComdatId handles. comdat_id replaces comdat_index, and
  named_comdat reads a checked handle. Property setters and global construction
  reject foreign handles before mutation, including another module's slot zero.
- Added comdat_reference and define_comdat. Unresolved groups explicitly carry
  selection_kind=None and have no definition item; add_comdat can fulfill an
  earlier reference. Definitions enter module order where defined rather than
  at first use. verify_links checks ownership, name lookup, memberships, and
  item consistency while allowing staging; verify rejects unresolved groups.
  Unverified printing preserves references without inventing an Any definition.
- Added rename_comdat and set_comdat_selection_kind. Membership handles stay
  stable across naming/policy edits and arena growth; duplicate definitions,
  collisions, invalid names, and foreign handles fail without edits. Renaming
  and policy changes intentionally affect linker grouping and selection.
- Parser headers retain a temporary comdat name until the completed declaration
  resolves it, so speculative header parsing stays read-only. Function/global
  memberships now support forward definitions, explicit/implicit byte names,
  and LLVM whitespace around membership parentheses. A shared parser helper
  handles these spellings without relaxing the dollar-name token boundary.
- Six new tests and a fixture cover definition order after users, compact
  functions, byte names, missing definitions, staged printing, native reference/
  definition/rename/policy edits, stable memberships and graph handles, arena
  growth, foreign handles, duplicates, invalid names, and whitespace variants.
- The forward-reference and whitespace probes both match Python. Source rules
  were checked against local LLParser::getComdat, parseComdat, and EOF checks;
  no LLVM binary was executed. This closes Rust gaps rather than a Python bug.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Native scalar GEP output still matches Python on all 250 benchmark files,
  with zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_comdats_comparison.txt. Corpus roundtrips remain Assembler
  216/216 and Transform 999/1000, with the known raw incomplete GCOV input as
  the sole failure. Reports: /tmp/llparse_assembler_comdats.json and
  /tmp/llparse_transforms_comdats.json.

## 2026-10-16 — Byte-valued literal properties and typed global code models

- Removed UTF-8-only storage/decoding from source filenames, target triples,
  module assembly, function/global sections and partitions, function GC names,
  and alias/ifunc partitions. These fields now store decoded byte vectors;
  getters/setters expose bytes and printing uses LLVM byte escapes. NULs in
  string payloads remain distinct from forbidden NULs in identifier names.
  Data layout and restricted attribute spellings keep their grammar decoders.
- Replaced GlobalProperties.code_model strings with Option<CodeModel>, using
  LLVM IR's Tiny/Small/Kernel/Medium/Large variants. Parsing accepts escaped
  spellings of these names, printing canonicalizes them, and native construction
  cannot insert an arbitrary unsupported model string.
- Added set_indirect_symbol_properties so native passes can edit partition and
  other alias/ifunc properties while retaining value/target handles. Linkage
  and ifunc TLS checks are shared by construction, editing, and verification.
- Four new tests and a fixture cover exact bytes across module/symbol fields,
  non-UTF-8 and NUL payloads, native property edits, stable graph handles and
  directive positions, enum code models and omitted defaults, escaped model
  spellings, invalid models, and rejected indirect-symbol edits/foreign handles.
- The new fixture matches Python roundtrip behavior. LLVM's string handling
  and accepted code models were checked against local LLLexer::ReadString and
  LLParser property readers/parseOptionalCodeModel; no LLVM binary was executed.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with only
  the known raw incomplete GCOV input failing. Reports:
  /tmp/llparse_assembler_byte_properties.json and
  /tmp/llparse_transforms_byte_properties.json.

## 2026-10-16 — Typed built-in attribute identities and payload categories

- Added AttributeKind for LLVM's bounded built-in attribute names, with spelling
  conversion, enumeration, and AttributeForm payload categories. Flag, integer,
  integer-list, and type attributes now carry enum kinds. Attribute::kind also
  exposes the identity of specialized memory/capture/initialization/allocation/
  FP-class/unwind/range payloads. Quoted string attributes retain a separate,
  open byte-valued namespace, including names that match built-in spellings.
- Checked native setters and parsing reject mismatched built-in payloads, such
  as nounwind(1), byval(4), or generic integer memory/nofpclass attributes.
  Integer-list forms are bounded to one or two entries for allocsize and
  vscale_range. Full numeric, placement, and mutual-exclusion rules remain
  incomplete; this is structural validation rather than a complete verifier.
- Retained legacy bare byval/sret/inalloca and explicit old memory-effect kinds.
  Corpus replay identified argmemonly, inaccessiblememonly, and
  inaccessiblemem_or_argmemonly outside current Attributes.td; LLVM's local
  LLParser still accepts all three. Unknown bare attribute names now fail;
  corrected an old synthetic fixture to use quoted extension attributes.
- Five new tests cover unique kind spellings, separate string namespace and
  bytes, specialized/legacy kind queries, invalid payload parsing, rejected
  function/return/argument/call/group edits without graph changes, and native
  typed byval edits retaining identified-type links across renaming.
- The corrected function-properties fixture matches Python. Local Attributes.td
  and LLParser definitions were inspected; no LLVM binary was executed. These
  changes improve Rust's model and do not establish a new Python bug.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with the
  known incomplete raw GCOV input as the only failure. Reports:
  /tmp/llparse_assembler_attribute_kinds.json and
  /tmp/llparse_transforms_attribute_kinds.json.
  Native scalar GEP output matches Python on all 250 benchmark files, with
  zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_attribute_kinds_comparison.txt.

## 2026-10-16 — Numeric attribute payloads with named fields and LLVM bounds

- Replaced arbitrary-precision generic attribute integers with u64 payloads.
  Alignment attributes now check powers of two and LLVM's 2^32 limit; stack
  alignment checks the attribute builder's 256-byte limit. Dereferenceable
  sizes must be nonzero. Parsing rejects negative values, explicit plus signs,
  and overflow, including leading return/parameter alignment spellings.
- Replaced generic integer lists with AllocationSize (u32 element-size index
  and optional count index) and VScaleRange (u32 minimum and optional maximum).
  Allocation indices must be distinct. Vscale bounds must be powers of two and
  ordered; no maximum means unbounded, while a single written argument means
  fixed. Equal explicit bounds canonicalize to the single-argument spelling.
  These semantic fields deliberately do not retain which equivalent spelling
  was used. Allocation index validity against a function signature and complete
  attribute placement/type rules remain future work.
- Four tests and a fixture cover native fields/edits, maximum alignment and
  dereferenceable size, rejected edits preserving existing attributes, numeric
  syntax/overflow failures, and fixed versus bounded/unbounded vscale meaning.
  The valid boundary fixture matches Python's roundtrip output.
- Confirmed additional validation gaps in the original Python parser/printer:
  it accepts and reproduces align=3, dereferenceable(-1), allocsize(1, 1), and
  vscale_range(4, 2). Rust now rejects them. Rules were checked against local
  LLParser, Attributes.cpp builders, and Verifier.cpp; no LLVM binary ran.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with the
  known incomplete raw GCOV input as the only failure. Reports:
  /tmp/llparse_assembler_numeric_attributes.json and
  /tmp/llparse_transforms_numeric_attributes.json.

## 2026-10-16 — Attribute positions, signature checks, and shared-group edits

- Added AttributePosition and AttributeKind::supports_position, using local
  Attributes.td's function/return/parameter rules plus supported modern and
  legacy forms. Native function, return, parameter, call, and global edits now
  validate placement and value-type compatibility through shared checks.
  Integer range widths must match scalar/vector element types; nofpclass
  accepts floating scalars/vectors and nested arrays, resolving named aliases.
- Added common ABI, extension, and memory-attribute conflict checks, including
  sret/inreg compatibility and alwaysinline/noinline conflicts across inline
  attributes and referenced groups. Allocation-size indices must identify
  scalar integer fixed parameters; calls use their own signatures rather than
  the callee declaration, and variadic operands do not become fixed parameters.
  Reader staging allows missing aliases/groups and incomplete signatures;
  final verification checks resolved attributes and complete signatures.
- Defining/extending an existing or forward-referenced group validates all
  affected functions, calls, and globals before changing the group or module
  order. Attaching groups and replacing inline attributes also preflight
  combined attributes. Rejected edits leave prior contents and graph links.
- Added Module::function_attributes, call_attributes, and global_attributes
  for analyses/passes to collect inline and group-provided entries without
  silently losing unresolved groups. Queries preserve ordering and duplicates
  and fail when a referenced group has no definition.
- Nine tests and a fixture cover positions, scalar/vector/array shapes, range
  widths (including native Byte bit widths), forward aliases, native edit
  rollback, multiple shared-group consumers, call/global group checks, fixed
  variadic signatures, conflicts, and resolved attribute queries. The new
  fixture matches Python's roundtrip output.
- Checked LLVM's local attribute declarations, LLParser, typeIncompatible, and
  verifier rules; no LLVM binary ran. Function-alignment attribute spellings
  retain their reader compatibility exception; normalizing those into the
  alignment property remains unfinished. Intrinsic-only restrictions,
  signature-wide parameter rules, and remaining dependencies/conflicts still
  need implementation; this does not complete LLVM semantic verification.
- Full Rust tests and Clippy across all targets passed; the final Byte-width
  correction also passes the targeted attribute tests. Formatting and diff
  checks pass. Corpus roundtrips remain Assembler 216/216 and Transform
  999/1000, with only the known incomplete raw GCOV input failing. Reports:
  /tmp/llparse_assembler_attribute_placement.json and
  /tmp/llparse_transforms_attribute_placement.json.
  Native scalar GEP output matches Python on all 250 benchmark files, with
  zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_attribute_placement_comparison.txt.

## 2026-10-16 — Signature-wide parameter attribute constraints

- Added shared checks for unique nest/returned parameters and unique fixed
  sret/swiftself/swiftasync/swifterror parameters. Fixed sret parameters must
  occur first or second, functions with sret must return void, and inalloca
  must be last in its fixed or variadic parameter segment, matching LLVM's
  separate checks for these segments.
- Returned parameters use LLVM's lossless type compatibility rather than
  ordinary bitcast legality: identical types, equal primitive-width vector
  forms with matching scalability, and the fixed-vector MMX/AMX cases. Named
  aliases resolve without treating different identified structs with equal
  bodies as identical. Deferred aliases receive final verification checks.
- Function argument-attribute replacements preflight the entire signature.
  Native argument appends also preflight before allocating a value, preventing
  an append from silently invalidating an earlier inalloca parameter. Reader
  construction still stages incomplete signatures until final verification.
- Call property edits check signature constraints across fixed and variadic
  arguments. Variadic sret is rejected once the callee is linked, except for
  direct llvm.experimental.gc.statepoint calls whose variadic operands describe
  a wrapped call. Callee assignment and replacement recheck that exception
  before changing operand links/use lists. Full statepoint/intrinsic semantics
  remain future work, including validating the wrapped call itself.
- Seven tests and a fixture cover invalid declarations, returned scalar/vector/
  scalable/MMX/AMX forms, nominal identity/renaming, forward aliases, rejected
  native attribute edits and argument appends, fixed versus variadic positions,
  and statepoint callee replacement rollback. The valid fixture matches Python.
  Rules were checked against local LLVM Verifier.cpp and
  Type::canLosslesslyBitCastTo; no LLVM binary ran.
- Full Rust tests and Clippy across all targets pass; the final additional
  alias/variadic cases pass their targeted tests. Formatting and diff checks
  pass. Corpus roundtrips remain Assembler 216/216 and Transform 999/1000,
  with only the known incomplete raw GCOV input failing. Reports:
  /tmp/llparse_assembler_signature_attributes.json and
  /tmp/llparse_transforms_signature_attributes.json.
  Native scalar GEP output matches Python on all 250 benchmark files, with
  zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_signature_attributes_comparison.txt.

## 2026-10-16 — Preflight symbol renaming against signature-dependent uses

- Closed a mutation bypass in the statepoint variadic-sret checks: changing or
  clearing a statepoint function's symbol name now validates its direct call
  users before committing the name change. Local debug names remain separate
  from global/intrinsic symbol semantics. Full intrinsic validation still
  remains unfinished.
- Symbol collision resolution now computes the final proposed name without
  first removing the old global lookup entry. A rejected rename therefore
  preserves both name maps, lookup entries, operand links, and reverse uses.
  Reusing one's own name does not introduce a suffix.
- Added a regression test for clearing the name, an ordinary new name, and a
  collision with an existing symbol, checking unchanged printing, lookup, and
  call uses after each failure. Existing name and signature tests pass.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  This chunk changes native symbol mutation; parser/printer corpus replay was
  not repeated.

## 2026-10-16 — Unified named operand roles for the primary instruction graph

- Added Instruction::operand_roles and the InstructionOperands enum for every
  instruction family currently supported by the primary graph. Named roles
  cover unary/binary/select inputs, aggregate members, vector lanes/masks,
  allocation counts, memory addresses/values, cmpxchg expected/replacement
  values, calls, CFG targets, and exception parents/arguments/handlers/unwind
  destinations. Existing branch/switch/GEP/call views remain available.
- Added copyable PhiOperands with a borrowed incoming-pair iterator; the
  existing phi_incomings API delegates to it. Views expose existing slots,
  permit unfilled inputs during construction, and allocate no resolved-value
  arrays. Call/catchswitch views need initialized properties to distinguish
  their variable operand segments.
- Extracted InstructionForm's structural opcode/count classification so native
  construction and unified role access share one definition. The role view's
  match over forms is exhaustive, requiring roles when a supported form is
  added. Result/operand type checks remain in the module's semantic validators.
- Select, aggregate access, alloca, load/store, cmpxchg, and atomicrmw printing
  now read named role slots. Store sizedness and catchswitch-handler queries
  also consume the shared views rather than repeating operand offsets.
- Three tests and a fixture exercise native role-based edits, atomic operand
  batches, reverse-use updates, rejected mistyped edits without graph changes,
  stable handles across arena growth, staged/unfilled instructions, optional
  exception destinations, and real instructions covering all 30 role variants.
  The new fixture matches Python's roundtrip output. This improves the Rust
  API and does not establish a new Python bug.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with the
  known incomplete raw GCOV input as the only failure. Reports:
  /tmp/llparse_assembler_operand_roles.json and
  /tmp/llparse_transforms_operand_roles.json.
  Native scalar GEP output matches Python on all 250 benchmark files, with
  zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_operand_roles_comparison.txt.

## 2026-10-16 — Atomic operation/property/operand rewrites

- Added Module::rewrite_instruction for value operations, allocation, memory
  operations, and ordinary calls. The new opcode, typed InstructionData, and
  complete input list validate against their final state. CFG, PHI, and
  exception forms stay on their specialized construction/repair paths; the
  rewrite form classifier is exhaustive over InstructionForm.
- Instruction/result identity, result type/name, parent, and position remain
  stable. Operand slots survive by position; arity growth appends slots and
  shrinkage retires slots without reusing their handles. Failed rewrites
  restore old instruction data, operand arena length, slots, links, reverse-use
  ordering, metadata, and use-list directives, even after candidate allocation.
- Exact no-op rewrites retain all metadata/directives. Actual rewrites retain
  dbg/annotation and discard other attachments whose semantic facts may no
  longer hold, along with use-list directives. The caller still proves
  semantic equivalence and repairs SSA dominance.
- Extracted shared construction defaults/property validation. Verification and
  rewriting now reject opcode/property-tag mismatches explicitly, and shared
  call validation checks return type/result agreement. Generic call rewrites
  also validate resolved groups and typed annotation sizedness, closing raw
  property-entry bypasses around existing checked setters.
- Eight tests and a fixture cover a multiply-to-shift rewrite with debug record
  uses, unchanged result/slot identity and position, metadata policy, no-ops,
  arity growth/shrinkage, retirement, rejected flags/types/arity/properties,
  invalid GEP paths with rollback and named-type binding, store/fence and call
  transitions, foreign/cross-function inputs, unsized call annotations, and
  unresolved groups. The valid fixture matches Python roundtrip output.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with only
  the known incomplete raw GCOV input failing. Reports:
  /tmp/llparse_assembler_instruction_rewrites.json and
  /tmp/llparse_transforms_instruction_rewrites.json.
  Native scalar GEP output matches Python on all 250 benchmark files, with
  zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_instruction_rewrites_comparison.txt.

## 2026-10-16 — Successor redirection with PHI repair

- Added redirect_successor for branches, switches, indirectbr destinations,
  invoke normal edges, and callbr default edges. Callers supply incoming values
  keyed by every PHI in the new destination. Redirection retains the terminator
  and edge slot, repairs the old edge occurrence, and appends the new PHI pairs
  while preserving existing slot identities and call properties/bundles.
- Reused and extended empty-PHI cleanup to return its old-value-to-poison map.
  New incoming values referencing erased PHIs translate through that map, and
  parallel-edge checks compare their final poison values. Existing graph and
  debug uses receive the same replacements. Self loops and first predecessors
  for newly constructed blocks/staged PHIs are supported.
- No-op destinations accept empty or matching complete incoming lists without
  changes to metadata/use-list directives. Actual redirects discard profile
  weights and use-list directives. Missing/duplicate/type-invalid inputs,
  conflicting parallel values, malformed existing PHIs, foreign/cross-function
  handles, EH-pad targets, and new edges into entry blocks fail before edits.
  Other values' dominance and semantic equivalence remain the caller's job.
- Eight tests and a fixture cover individual parallel occurrences, slot
  retirement/retention, no-ops and rejected edits, poison translation/debug
  uses, backedge redirection into/out of self loops, staged PHIs, normal/default
  call edges, indirect branches, ownership errors, and malformed PHIs. The
  existing CFG/switch edit tests also pass after the shared helper change.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  The new fixture matches Python's roundtrip output. No parser/printer behavior
  changed, so the broad roundtrip/GEP corpus was not replayed for this native
  graph-editing chunk.

## 2026-10-16 — Borrowed CFG queries and entry-block verification

- Added Module::control_flow_graph and a borrowed ControlFlowGraph with stable
  block order, successor/predecessor slices preserving parallel occurrences,
  entry/function queries, dominator construction, and reachability with one
  edge occurrence omitted. Ownership/membership errors are checked. Declaration
  views are empty; linked terminator targets are required while ordinary body
  inputs may still be staged. The module borrow prevents concurrent IR edits.
- Verification now builds adjacency once per function and reuses it for PHI
  multiplicities, dominance, and invoke/callbr result availability. Public
  Module::dominator_tree delegates to the same view. This removes the old
  repeated whole-function predecessor scan for each block. On one generated
  1,000-block PHI chain, debug parse/print/reparse runs measured about 0.875s
  before and 0.440s after; this observation is not a timing gate.
- Added InvalidEntryBlock verification when the first block has any CFG
  predecessor, including an unreachable predecessor. The check reuses the
  existing predecessor data and follows block identity/order rather than names.
  Confirmed the original Python reader accepts/reprints an entry self-loop;
  Rust now rejects it, following local LLVM Verifier.cpp's pred_empty rule.
  The Python checkout was not modified, and no LLVM binary ran.
- Six tests cover entry self-loops/other/unreachable/parallel/numbered
  predecessors, ordinary loops in non-entry blocks, native CFG staging and
  repair, reusable adjacency/parallel reachability queries, declarations,
  foreign/other-function handles, and CFG queries before non-CFG input binding.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus roundtrips remain Assembler 216/216 and Transform 999/1000, with only
  the known incomplete raw GCOV input failing. Reports:
  /tmp/llparse_assembler_cfg_queries.json and
  /tmp/llparse_transforms_cfg_queries.json.
  Native scalar GEP output matches Python on all 250 benchmark files, with
  zero mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_cfg_queries_comparison.txt.
## 2026-10-16 — Transparent non-struct type aliases

- A fresh 1,500-file LLVM test sample exposed a Rust gap in
  CodeGen/Generic/v-split.ll: a named vector alias was treated as a nominal
  type, preventing floating arithmetic classification. Python already handles
  this input. Local LLVM LLParser::parseNamedType maps non-struct aliases to
  underlying types; identified structs retain nominal identity.
- Added a recursive, memoized alias resolver shared by native construction,
  standalone binding, and stored-type binding. Integer/vector/array/pointer/
  function aliases normalize to semantic types; aliases to identified structs
  resolve to the original struct handle. Declaration handles/names remain
  available. Known aliases share literal interning keys. Forward staged values
  normalize on definition without changing value/operand handles. Strict binding
  rejects alias cycles atomically; staged invalid cycles remain diagnosable.
- Parser type classification now uses context when available, including constant
  operands, casts, aggregates, splats, metadata, calls, and instructions. Stored
  types bind before deferred operand linking, and pending expected types use the
  same normalization. Missing type errors consequently precede GEP validation.
- Five new tests and a fixture exercise mixed alias/underlying spellings, vector
  arithmetic and calls, constants/casts/GEPs/metadata, native interning, forward
  definitions, struct identity, renaming, and atomic cycle failure. Updated two
  existing assertions for canonical alias output and earlier diagnostics.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Python canonical comparison matches v-split.ll and the new fixture with its
  legacy icmp constant expression omitted (Python explicitly rejects that
  expression). The Python checkout was not changed; no LLVM binary ran.
- Corpus replays: Assembler 216/216; Transform 999/1000 (the known incomplete
  raw GCOV input); fresh LLVM sample improves 1465/1500 to 1466/1500 with no
  newly failing files. The remaining raw failures include substitution templates
  and separate parser gaps, so these counts are not a complete LLVM coverage
  claim. Reports: /tmp/llparse_assembler_type_aliases.json,
  /tmp/llparse_transforms_type_aliases.json,
  /tmp/llparse_llvm_type_aliases_1500.json. Native scalar GEP output matches
  Python for all 250 benchmark cases, with no unsupported inputs or failures:
  /tmp/llparse_geps_type_aliases_comparison.txt.
## 2026-10-16 — Instruction continuations across physical lines

- Replaced separate landingpad/invoke/callbr/switch continuation rules with a
  shared body reader that gathers incomplete instructions and recognized opcode
  suffixes. Calls can split their type, target, argument list, attributes, and
  operand bundles across lines. Multiline inline assembly strings retain their
  literal newlines and semicolons. Temporary reader text is discarded after
  structured properties and operand links are built.
- Instruction/block/debug/use-list boundaries remain distinct after a complete
  instruction. Constant-expression opcode prefixes are incomplete until their
  arguments arrive. Unknown following instructions retain their physical error
  line instead of becoming part of a preceding operand.
- Attribute tokenization now keeps built-in names and parenthesized arguments
  together across whitespace, preserving borrowed source spans. Required
  attribute arguments are checked during reading; legacy optional type-attribute
  forms remain supported.
- Three tests and a fixture cover call/type/target/arguments, split memory
  attributes, inline assembly and literal comments, operand bundles, GEPs,
  split constant expressions, invoke destinations, landingpad clauses, stable
  graph/printer roundtrips, and following-instruction diagnostics.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Python roundtrip comparison matches all six selected inputs: the fixture,
  Thumb2 inlineasm-mve, AMDGPU machine-function-info-long-branch-reg, BPF
  store-undo-align, X86 statepoint-spill-slot-size-promotion, and LoopSimplify
  dbg-loc. The original Python checkout was unchanged.
- Fresh LLVM sample improves 1466/1500 to 1471/1500, fixing the five original
  inputs above without regressions. Earlier corpora remain Assembler 216/216
  and Transform 999/1000 (the known incomplete raw GCOV input). Reports:
  /tmp/llparse_llvm_continuations_1500.json,
  /tmp/llparse_assembler_continuations.json,
  /tmp/llparse_transforms_continuations.json,
  /tmp/llparse_continuations_python.log. Remaining failures include templates
  and separate syntax/semantic gaps; these counts do not establish complete
  LLVM coverage.
## 2026-10-16 — Independent cmpxchg outcome orderings

- Corrected cmpxchg validation: success may use monotonic, acquire, release,
  acq_rel, or seq_cst; failure independently may use monotonic, acquire, or
  seq_cst. Rust previously imposed an extra relative-strength restriction and
  rejected valid inputs such as monotonic acquire and release seq_cst.
  Confirmed the rules in local LLVM LangRef, LLParser::parseAtomicCmpXchg,
  and AtomicCmpXchgInst::isValidSuccessOrdering/isValidFailureOrdering. This
  corrects a Rust gap; the selected original Python inputs already work.
- Exposed valid_cmpxchg_success and valid_cmpxchg_failure predicates, preserving
  permits_failure as the pair query with corrected semantics. Added
  AtomicOrdering::cmpxchg_merged_ordering and
  CmpXchgProperties::merged_ordering for analyses/passes needing an ordering
  covering both outcomes. Invalid pairs return None; queries never modify the
  stored orderings. Merging follows local LLVM getMergedOrdering, including
  release+acquire -> acq_rel and any valid success+seq_cst -> seq_cst.
- Three tests cover the full 36-pair acceptance matrix, roundtrips of all 15
  valid pairs, all 15 valid merge results, native property edits and instruction
  rewrites, stable result/operand identities, and atomic rejection of invalid
  edits. Updated the old property-rejection test to use release failure, which
  remains invalid, rather than seq_cst failure, which is valid.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  The fresh LLVM corpus improves 1471/1500 to 1474/1500 with no regressions,
  fixing AArch64/aarch64_be cmpxchg-outline_atomics and CSKY atomic-cmpxchg.
  All three outputs match Python canonical roundtrips. Reports:
  /tmp/llparse_llvm_cmpxchg_1500.json and /tmp/llparse_cmpxchg_python.log.
  The original Python checkout was unchanged; no LLVM binary ran. Remaining
  raw corpus failures and broader IR/verification gaps are still ongoing work.
## 2026-10-16 — Atomic access size queries and validation

- Added Module::atomic_access_size_bits for analyses and transformations and
  reused it in load/store, cmpxchg, RMW, and store-operand validation. Atomic
  scalar accesses must have at least eight bits and a power-of-two bit width,
  following local LLVM Verifier::checkAtomicMemAccessSize. Opcode-specific
  type/operation restrictions remain checked separately. This closes acceptance
  of invalid i1/i24/x86_fp80 atomics; floating storage padding does not make an
  80-bit access valid.
- Pointer values use their own address space's pointer width from the current
  module data layout, independently of the memory address's pointer width.
  Known aliases bind before queries and foreign handles are rejected. Existing
  elementwise support checks each scalar element and retains fixed/scalable
  vector support. Layout changes remain staged; verification rechecks sizes.
- Five tests cover integer and floating widths across all atomic families,
  pointer address spaces/defaults/layout changes, elementwise vector shape and
  scalar widths, aliases/foreign/aggregate types, and rejected property edits,
  rewrites, and store operand changes without changing properties or links.
- Confirmed the original Python reader accepts and reprints invalid i1, i24,
  and x86_fp80 atomic loads. This is a shared validation gap, rather than a
  valid-input compatibility difference. The Python checkout was not changed,
  and no LLVM binary ran.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Corpus replays have no regressions: fresh LLVM sample 1474/1500, Assembler
  216/216, Transform 999/1000 (known incomplete raw GCOV input). Reports:
  /tmp/llparse_llvm_atomic_sizes_1500.json,
  /tmp/llparse_assembler_atomic_sizes.json,
  /tmp/llparse_transforms_atomic_sizes.json. Broader IR and verifier coverage
  remains ongoing work.
## 2026-10-16 — Lexical keyword boundaries and compact calling conventions

- Added a shared keyword-boundary reader for function/tail-call introducers,
  memory/atomic flags, and alloca flags. These accept tabs and punctuation next
  to a keyword, such as volatile<2 x i64>, without accepting longer identifiers
  that merely share a prefix. Atomic RMW operation parsing uses the same lexical
  keyword reader rather than requiring a literal space.
- Module directives read assignment punctuation independently of spaces:
  source_filename="...", target triple="...", tab-separated target directives,
  and module asm"..." build the same structured properties. Module-item boundary
  detection and header assembly recognize keyword tokens as well.
- Numeric calling conventions accept compact cc42 and spaced cc 42 forms,
  retaining the existing bounded typed CallingConvention representation and
  canonical printer. RISC-V vector-length conventions allow whitespace around
  their parenthesized length and keep the same length/range checks. Confirmed
  compact cc-number handling in local LLVM LLLexer.cpp.
- Three tests plus a fixture cover actual typed memory/call properties, native
  convention numbers, canonical roundtrips, tabs and punctuation, allocation and
  atomic flags, convention bounds, and invalid keyword prefixes/assignments.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  Fresh LLVM sample improves 1474/1500 to 1477/1500 without regressions, fixing
  Mips/msa/3r_splat, AArch64/sme2-intrinsics-fp-dots, and
  Feature/callingconventions. All three plus the fixture match Python roundtrips.
  Reports: /tmp/llparse_llvm_token_boundaries_1500.json and
  /tmp/llparse_token_boundaries_python.log.
- Inspected the remaining 23 raw failures: 21 require RUN-line substitutions
  (iXLen, CODE_OBJECT_VERSION, ORDER) or uncommenting a WinEH function header;
  two are legacy Bitcode syntax gaps. Created temporary copies of those 21,
  choosing one concrete RUN-line variant per file (i64, version 600, seq_cst,
  or the Cxx header). All 21 roundtrip and match Python. This checks those chosen
  variants, not every RUN-line combination. Reports:
  /tmp/llparse_preprocessed_21_report.json and
  /tmp/llparse_preprocessed_21_python.log. Original LLVM/Python inputs remain
  unchanged; no LLVM binary ran. Broader LLVM IR coverage is still unproven.
## 2026-10-16 — Transactional complete instruction construction

- Added append_instruction_with_operands and
  insert_instruction_with_operands_before. Callers supply an opcode, optional
  result type/debug name, typed InstructionData, and complete ValueId inputs.
  Operand arity comes from the inputs, and construction shares the local
  rewrite/verifier checks for types, flags, sizedness, ownership, function scope,
  and call signatures. Void returns additionally check the parent signature.
- Failure restores arena lengths, names, block instruction/item order, reverse
  use order, and use-list hints. Success conservatively invalidates use-list
  directives. The APIs permit branches/PHIs/exception forms; callers still
  repair CFG/PHIs, placement, and dominance before full module verification.
  Existing staged APIs remain available for self references and SSA cycles.
- Added CallProperties::new for ordinary C calls in address space zero, with
  correctly sized empty per-argument attribute lists. Migrated native scalar
  GEP lowering's casts, multiplies, and byte GEPs to complete insertion, replacing
  its separate instruction allocation/property setup/operand linking steps.
- Four tests cover native arithmetic/calls/returns and diamond CFG/PHI creation,
  reciprocal repeated uses, insertion during unrelated staged construction,
  foreign and cross-function operands, mismatched types/property variants and
  return signatures, exact rollback of names/arenas/item and use order, and
  use-list hint preservation/discard behavior. Completed native graphs verify
  and print/parse stably.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  The migrated native GEP pass matches Python on all 250 benchmark cases,
  with no mismatches, unsupported inputs, or failures. Report:
  /tmp/llparse_geps_instruction_construction_comparison.txt.
- A new independently seeded LLVM sample completed at 1970/2000 stable
  roundtrips (seed 20261017, max 200 KB, positive-test filter). Its remaining
  raw failures include templates and additional cases still to inspect; this
  count is an investigation baseline, not a full coverage claim. Report:
  /tmp/llparse_llvm_fresh_2000.json. No external checkout was modified.
## 2026-10-16 — Reusable SSA availability queries and callbr dominance

- Added Module::dominance_info and ControlFlowGraph::dominance_info, returning
  a module-borrowed DominanceInfo with one dominator tree, instruction positions,
  and cached invoke edge dominance. value_dominates_use checks a candidate at
  an existing instruction operand without modifying/filling the slot or checking
  type compatibility. PHIs use incoming predecessor locations, including their
  label slots. Foreign/cross-function handles are rejected; non-instruction
  operand owners return InvalidDominanceUse. Empty functions have no tree.
- The verifier now shares this analysis with transformations. Unreachable-use
  and PHI-edge semantics are retained. Invoke normal-edge dominance uses
  predecessor/tree checks, with duplicate edges, dominated backedges, and dead
  predecessors handled explicitly, replacing repeated edge-removal searches.
  Non-final terminators are rejected; ordinary body slots may remain staged.
- Fixed a Rust gap: callbr results use ordinary instruction/block dominance and
  are available on indirect edges, rather than sharing invoke's normal-edge-only
  rule. Confirmed local Dominators.cpp's value/use implementation and positive
  GVNHoist/hoist-call.ll test. The local LangRef prose still says fallthrough-only;
  this change follows implementation and executable test expectations instead.
  No LLVM binary was run, and the original checkouts remain unchanged.
- Six tests plus a fixture cover callbr indirect/default/parallel edges and edge
  splitting; bypass paths that remain invalid; candidate queries on individual
  PHI edges and unfilled slots; self uses, scopes, and owner errors; and invoke
  dominated backedges/unreachable predecessors. An independent edge-removal
  reachability definition matches cached invoke availability on all eight block
  probe locations in each of 64 generated CFGs, including unreachable definitions.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  The fresh LLVM sample improves 1970/2000 to 1971/2000, fixing hoist-call.ll;
  the previous sample remains 1477/1500, with no newly failing files in either.
  The fixed input and new fixture both match Python canonical roundtrips.
  Reports: /tmp/llparse_llvm_dominance_queries_2000.json,
  /tmp/llparse_llvm_dominance_queries_1500.json,
  /tmp/llparse_dominance_queries_python.log. Other raw failures, including the
  separately identified landingpad filter restriction, remain to be addressed.
## 2026-10-16 — Array constant forms and landingpad filters

- Added Module::array_constant_form and the bounded ArrayConstantForm enum:
  Elements, Data, Zero, Undef, Poison, Unevaluated. Classification reads current
  operand links without changing values, slots, interning, or uses. An iterative,
  memoized graph walk recognizes empty/uniform literal aggregates through nested
  arrays, structs, vectors, and splats. Byte strings, positive versus negative
  floating zero, and LLVM's supported scalar data element widths are handled.
  Non-array/non-constant roots, foreign handles, and missing links are errors.
- Removed the incorrect pointer-element restriction from landingpad filters.
  Ordinary constant arrays and zero aggregates are valid regardless of element
  type; known packed-data/undef/poison forms are rejected. This follows local
  LLVM LandingPadInst::isFilter, Verifier::visitLandingPadInst, and the constant
  array/struct/vector/data construction rules in Constants.cpp. The graph stays
  editable even when its literal form corresponds to a folded LLVM constant.
- The existing dependent constant-user checks revalidate filters after edits.
  Direct and nested edits that produce an invalid filter form roll back links
  and reverse-use order. Expressions remain explicitly Unevaluated: the query
  does not perform arbitrary constant-expression folding, and verification does
  not prove the eventual folded class of expression-containing arrays. This is
  a remaining constant-evaluation gap, not a complete LLVM constant evaluator.
- Five tests plus a fixture cover 21 literal/filter cases, non-pointer elements,
  nested zero/undef folding, packed numeric/byte data, negative zero, ownership,
  aliases, staged missing links, expression limits, and native transactional
  edits, including transitive users through nested constants.
- Full Rust tests, focused boundary tests, formatting, Clippy across all targets,
  and diff checks pass. Fresh LLVM sample improves 1971/2000 to 1972/2000 by
  fixing Transforms/InstCombine/select.ll; the earlier sample stays 1477/1500,
  with no newly failing files. Reports: /tmp/llparse_llvm_array_forms_2000.json
  and /tmp/llparse_llvm_array_forms_1500.json.
- The new multi-filter fixture matches Python canonical roundtrips. Python
  cannot parse the full original select.ll because it rejects an unrelated
  legacy icmp constant expression at line 1499. Confirmed Python also accepts
  and prints invalid packed-data, undef, and poison filter operands; the new
  checks address shared validation gaps there. Report:
  /tmp/llparse_array_forms_python.log. External checkouts were unchanged and no
  LLVM binary ran. Broader IR coverage and constant evaluation remain ongoing.
## 2026-10-16 — Type-reader numeric forms and attribute-group spacing

- Attribute-group declarations now parse keyword, #N token, '=', and braces
  independently of fixed spaces, including multiline definitions. Split or
  malformed #N tokens and trailing garbage remain errors. Attribute data stays
  in the existing typed group model and prints canonically.
- Type addrspace parentheses permit whitespace and symbolic address-space names
  with surrounding whitespace, for opaque and legacy typed pointers. Keyword
  prefixes remain bounded. The type numeric reader accepts unsigned u0x hex
  for array/vector counts, address spaces, and target-extension integer
  parameters; signed hex, invalid hex suffixes, and overflow are rejected.
  Existing u64/u32/address-space/vector bounds remain checked. Output uses the
  existing numeric fields and canonical decimal spelling. Confirmed the unsigned
  integer token/type rules in local LLVM LLLexer.cpp and LLParser.cpp.
- Three tests cover lexical spacing/newlines, malformed groups, numeric limits,
  symbolic address-space contexts, legacy-pointer upgrading, hex counts and
  parameters, canonical printing, and parse/print stability.
- Full Rust tests, formatting, Clippy across all targets, and diff checks pass.
  The fresh LLVM corpus improves 1972/2000 to 1977/2000 with no regressions,
  fixing AMDGPU GlobalISel widen-i8-i16-scalar-loads, ARM large-stack, and three
  X86/SystemZ stack-clash inputs. All five match Python canonical roundtrips.
  The earlier sample remains 1477/1500 without newly failing inputs. Reports:
  /tmp/llparse_llvm_reader_spacing_2000.json,
  /tmp/llparse_llvm_reader_spacing_1500.json,
  /tmp/llparse_reader_spacing_python.log.
- All 23 remaining raw failures in this fresh sample are templates. Temporary
  copies with one concrete RUN-line variant each (iXLen->i64,
  SLHATTR->speculative_load_hardening, or RETTYPE/RETVAL->void/empty) all
  roundtrip and match Python. This does not cover every RUN-line combination.
  Reports: /tmp/llparse_preprocessed_23_report.json and
  /tmp/llparse_preprocessed_23_python.log. Original checkouts were unchanged;
  no LLVM binary ran. Overall IR coverage and constant evaluation remain ongoing.
## 2026-10-16 — Scalar integer constant folding over value links

- Added Module::fold_integer_constant and IntegerConstantFold with Value, Undef,
  Poison, and Unevaluated results. Supported native scalar families include
  add/sub/mul/shl/xor, truncation, scalar bitcasts, null ptrtoint, and integer
  comparisons. Arbitrary-precision arithmetic wraps to the declared width;
  signed and unsigned predicates use the operand width. Results retain the
  module's signed IntegerValue convention, including -1 for i1 true.
- The query returns a legal replacement/refinement following local LLVM
  ConstantFold.cpp and ConstantExpr::get construction behavior. Undef choices,
  identity ordering, poison propagation, overshifts, and literal no-wrap
  refinements are explicit. LLVM's constructor folds literal arithmetic before
  retaining flags, so flagged overflow can yield a wrapped value. The native
  expression, flags, handles, and use lists remain unchanged by queries.
- Iterative traversal and memoization share work over expression DAGs. Array
  classification reuses one folder across its scalar subgraphs, closing the
  earlier gap for supported integer expression inputs. Filter users revalidate
  after expression edits, including rollback when a zero array becomes packed
  data and successful related-input edits against their final state.
- Exposed IntegerValue::to_bigint/from_bigint for typed arbitrary-precision use
  by client passes. No new dependency was added.
- Six new tests and updated array-query coverage exercise widths 1/8/65/129,
  wraparound, literal flags, casts/bit patterns, all integer predicates,
  undef/poison/overshift rules, symbolic and target-dependent limits, ownership,
  immutable queries, dependent-user rollback, batch edits, and public numeric
  conversion. Nonzero ppc_fp128 bitcasts remain unevaluated, following LLVM's
  requirement for target endianness. General pointer-cast chains, vectors,
  floating arithmetic/comparisons, and other unsupported forms remain gaps.
- Full Rust tests, focused final API tests, formatting, Clippy across all targets,
  and diff checks pass. Corpus replays remain 1977/2000 and 1477/1500 with no
  regressions. Reports: /tmp/llparse_llvm_integer_folding_2000.json and
  /tmp/llparse_llvm_integer_folding_1500.json. No external checkout was modified,
  and no LLVM binary ran. This is not complete constant evaluation or full IR
  coverage; those remain ongoing work.

## 2026-10-16 — Folded GEP selectors and byte offsets

- Added Module::gep_struct_index, shared by GEP path validation and scalar
  decomposition. It folds supported scalar i32 expressions and uniform fixed
  vectors of those expressions. The query returns the unsigned i32 bit pattern;
  each GEP checks the actual struct field bound. Undef, poison, symbolic,
  nonuniform, and scalable selectors remain invalid, matching the local LLVM
  StructType::indexValid rule after constant construction.
- Sequential indices now use scalar integer folding during byte decomposition.
  Constants wrap at their source width before conversion to the target pointer
  index width. SSA values, undef, poison, and unsupported expressions retain
  their original handles as terms. Queries preserve the input graph.
- Native scalar GEP lowering consequently handles decidable constant-expression
  indices, including struct selectors. Function-local constant rebuilding keeps
  shared global initializers unchanged. Vector-result byte decomposition and
  constant GEP lowering with undecidable terms remain explicit limitations.
- Five tests cover folded struct/vector selectors, nonuniform and out-of-bound
  rejection, narrow source overflow, 128-bit indices with a 16-bit pointer index
  width, immutable queries, dependent-user validation/rollback, batch edits,
  retained unknown terms, lowering, shared global users, and pass idempotence.
- Python llparse rejects the new fixture's folded struct selectors as invalid
  getelementptr indices (lines 4 and 7). Rust accepts and roundtrips it; expected
  offsets follow local LLVM constant construction and struct-index rules. This
  fixture therefore has no Python output-parity claim. The Python checkout was
  unchanged, and no LLVM binary ran.
- Full Rust tests, the five final focused tests, formatting, Clippy across all
  targets, and diff checks pass. Corpus replays remain 1977/2000 and 1477/1500;
  every per-file result matches the previous reports. Reports:
  /tmp/llparse_llvm_gep_folding_2000.json and
  /tmp/llparse_llvm_gep_folding_1500.json. Broader IR coverage remains ongoing.
- Native GEP pass comparison against Python matches all 250 benchmark cases,
  with zero mismatches, failures, or unsupported cases. Report:
  /tmp/llparse_geps_folded_indices_comparison.txt.

## 2026-10-16 — Folded switch cases and expression-aware parsing

- Switch validation and case insertion now use scalar integer folding rather
  than literal constant tags. Supported expressions keep their linked inputs;
  duplicate checks compare width-normalized results, including i1 true and
  narrow truncation. Undef, poison, symbolic, and unsupported cases are rejected.
  The local LLVM LLParser::parseSwitch requires ConstantInt cases and rejects
  duplicates after its constant constructors have folded the inputs.
- The switch reader finds header brackets and case commas outside nested
  expressions/types and quoted names. Quoted case destinations may contain
  whitespace, commas, or brackets. The fixture includes a condition containing
  a GEP array type so its '[' cannot be confused with the case table.
- Four tests cover valid parsing/printing with retained constant expressions,
  folded duplicate detection, arbitrary-width truncation, booleans, invalid and
  undecidable cases, transitive expression-edit rollback, swapping cases in one
  batch, and native case insertion without CFG changes on failure.
- Python parses the valid fixture. It also accepts two invalid variants with
  duplicate folded case values (i8 add versus i129 truncation, and i1 truncation
  versus true). Evidence: /tmp/llparse_switch_duplicates_python.log. The Rust
  verifier rejects both. Legacy icmp constant-expression compatibility has an
  additional Rust duplicate-detection test; the valid shared fixture uses trunc
  so it does not depend on Python's unsupported legacy icmp syntax.
- Full Rust tests, the final focused fixture tests, formatting, Clippy across
  all targets, and diff checks pass. The valid fixture matches Python's
  canonical roundtrip: /tmp/llparse_switch_fold_roundtrip_python.log. Corpus
  replays remain 1977/2000 and 1477/1500 with identical per-file results:
  /tmp/llparse_llvm_switch_folding_2000.json and
  /tmp/llparse_llvm_switch_folding_1500.json. No external checkout was modified,
  and no LLVM binary ran. Unsupported constant evaluation and broader IR
  coverage remain ongoing work.

## 2026-10-16 — Typed shuffle lanes and folded mask validation

- Added Module::shuffle_mask_lane and ShuffleMaskLane::{Index, Undef, Poison}.
  The query decodes one vector-of-i32 lane without rewriting values or expanding
  whole-vector zero/undef/poison constants. Index uses the unsigned i32 bit
  pattern. The query checks the requested fixed/minimum scalable lane number;
  input bounds and other lanes remain the caller's responsibility.
- Fixed mask lanes and scalable splats now fold supported scalar expressions.
  A shared integer folder memoizes scalar subgraphs across fixed lanes during
  validation. Scalable selectors must become zero, undef, or poison; fixed
  numeric selectors must be in the concatenated input range. Unsupported
  whole-vector expressions and symbolic scalar lanes remain explicit errors.
  Local LLVM ShuffleVectorInst::isValidOperands and constant construction rules
  provide the reference behavior.
- Moved shuffle queries/validation out of the main module implementation.
  Instruction and constant users share the decoder and dependent-expression
  validation. Native constant shuffles now reject mismatched input/mask
  scalability in both directions; the earlier zero-mask fast path missed this.
- Five tests cover folded fixed/scalable masks, undef/poison refinements,
  unsigned index decoding versus source bounds, whole-mask forms, symbolic
  limits, handle ownership, immutable queries, transitive rollback and batch
  edits, shared constant users after instruction erasure, scalable splat edits,
  and native constant-shuffle scalability.
- Python rejects the modern-syntax fixture's instruction masks as invalid
  shufflevector operands (lines 4 and 9), although their lane expressions fold
  to legal selectors under LLVM construction rules. There is no Python output
  parity claim for this fixture. Evidence: /tmp/llparse_shuffle_python.log.
- Full Rust tests, five final focused tests, formatting, Clippy across all
  targets, and diff checks pass. LLVM corpus replays remain 1977/2000 and
  1477/1500 with identical per-file results. Reports:
  /tmp/llparse_llvm_shuffle_folding_2000.json and
  /tmp/llparse_llvm_shuffle_folding_1500.json. No external checkout was modified
  and no LLVM binary ran. Whole-vector constant evaluation and broader IR
  coverage remain ongoing work.

## 2026-10-16 — Integer vector lane folding

- Added Module::fold_integer_vector_lane, returning the existing Value/Undef/
  Poison/Unevaluated result for a requested fixed or minimum scalable lane.
  Literal aggregates/splats, zero/undef/poison vectors, supported lane-wise
  arithmetic and integer comparisons, truncation, and integer bitcasts that
  preserve lane shape share the scalar evaluator's width/refinement rules.
- The iterative evaluator now memoizes by value plus optional lane, sharing
  scalar leaves across lanes without expanding or editing vector constants.
  Comparison signedness uses the source element width; arithmetic and casts
  normalize to their result element width. Scalar query behavior is preserved.
- Shuffle masks can now be whole-vector arithmetic or supported cast
  expressions. Fixed-mask validation checks every decoded lane against the
  concatenated source range. Supported scalable expressions describe uniform
  lanes and must fold to zero, undef, or poison. Dependent expression edits use
  the same checks, including rollback and final-state batch edits.
- Five tests cover i8 overflow, i129 truncation to i32, i65 signed/unsigned
  comparisons and i1 normalization, scalable expressions/minimum bounds,
  undef/poison, immutable queries, source bounds for every vector-cast mask
  lane, transitive edit rollback, related input batches, type/ownership errors,
  and explicit unevaluated lane repacking. Legacy comparison constexpr syntax
  is exercised separately from the modern-syntax shared fixture.
- Python parses the fixture's ordinary vector globals, but rejects its fixed
  and scalable expression masks as invalid shufflevector operands (lines 6 and
  11). Evidence: /tmp/llparse_vector_fold_python.log. Whole-fixture output parity
  is therefore not claimed. Local LLVM ConstantFoldCastInstruction's element
  conversion and ShuffleVectorInst's mask rules provide the reference behavior.
- Vector extract/insert/shuffle evaluation, lane-repacking bitcasts, vector
  pointer/floating casts, and broader constant evaluation remain unfinished.
- Full Rust tests, five focused vector tests, existing scalar/mask query tests,
  formatting, Clippy across all targets, and diff checks pass. The ordinary
  vector-global subset matches Python's canonical roundtrip:
  /tmp/llparse_vector_fold_values_comparison.log.
- Corpus replays remain 1977/2000 and 1477/1500 with identical per-file
  results: /tmp/llparse_llvm_vector_folding_2000.json and
  /tmp/llparse_llvm_vector_folding_1500.json. No external checkout was modified
  and no LLVM binary ran. Broader IR coverage remains ongoing.

## 2026-10-16 — Dynamic extract/insert constant queries

- Integer scalar queries now evaluate extractelement by folding its index and
  following a selected vector lane. Vector-lane queries evaluate insertelement
  by selecting the inserted scalar or an original input lane. Dependencies
  revealed by index folding resume explicit evaluator frames, preserving DAG
  memoization and cycle checks without recursive graph evaluation.
- Arbitrary-width index values use their unsigned bit pattern. Fixed out-of-
  bounds and undef indices produce poison, while scalable indices beyond the
  minimum group remain unevaluated. Within that group, insertion/extraction
  supports known nonuniform lanes. Literal poison/undef and zero-insertion
  refinements follow the order in local LLVM ConstantFoldExtractElementInstruction
  and ConstantFoldInsertElementInstruction, including zero insertion before
  non-undef index bounds checks.
- Fixed shuffle masks can use insertion expressions and scalar extracts in
  their lanes. Transitive input edits revalidate dependent masks with rollback.
  Added a structural uniformity proof for scalable expression masks: insertions
  nested in arithmetic cannot pass merely because minimum lane zero looks valid.
  Insertions are conservatively excluded from this proof, even where additional
  whole-vector simplification could establish uniformity.
- Six tests cover nested operations, arbitrary-width indices, bounds, undef/
  poison/refinement ordering, insertion into poison, minimum scalable lanes,
  a one-lane scalable uniformity trap through native and parser APIs, dependent
  selector edits/rollback, symbolic indices, and a 512-level shared dependency DAG.
- Python parses the fixture's ordinary extract/insert global values but rejects
  its insertion-expression instruction mask at line 6. Evidence:
  /tmp/llparse_elements_python.log. Whole-fixture output parity is not claimed.
  Vector shuffle evaluation, lane repacking, vector pointer/floating casts, and
  broader constant evaluation remain unfinished.
- Full Rust tests, six final focused tests, existing scalar/vector/mask query
  tests, formatting, Clippy across all targets, and diff checks pass. The
  extract/insert global subset matches Python's canonical roundtrip:
  /tmp/llparse_elements_values_comparison.log. Corpus replays remain 1977/2000
  and 1477/1500 with identical per-file results:
  /tmp/llparse_llvm_element_folding_2000.json and
  /tmp/llparse_llvm_element_folding_1500.json. No external checkout was modified,
  and no LLVM binary ran. Broader IR coverage remains ongoing.

## 2026-10-16 — Integer vector shuffle queries

- Integer lane queries now evaluate shufflevector by folding a mask lane and
  following the selected lane in either input. Scalar extracts can traverse
  nested shuffles, including insert/arithmetical dependencies. Evaluation stays
  iterative through the existing dynamic dependency frames and value/lane cache.
- Followed local LLVM ConstantFoldShuffleVectorInstruction's refinement rule:
  an entirely masked-off shuffle becomes poison, while masked-off lanes in a
  mixed fixed mask become undef. A cached mask classification tracks scan
  progress rather than rewalking prefixes when more dependencies are needed.
  Uniform masked-off forms bypass scanning; a million-lane poison mask can be
  queried without allocating a million lane entries.
- Shuffle expressions can themselves serve as fixed or scalable masks.
  Validated scalable zero-mask shuffles broadcast the first input lane, proving
  uniformity even when that input is nonuniform. This provides a valid boundary
  around insertions while retaining the previous rejection of unproven
  nonuniform scalable arithmetic masks. Dependent input edits revalidate outer
  mask consumers and roll back invalid selectors.
- Six tests cover both inputs, result/source length differences, i129 values,
  wholly versus partially masked-off refinement, nested scalar extracts,
  immutable queries, dependent-user rollback/use ordering, scalable broadcasts
  from insertions, invalid outer selectors, a 256-shuffle dependency chain,
  symbolic selected values, and the million-lane compact-mask case.
- Python parses the fixture's ordinary shuffle/extract globals, but rejects
  nested shuffle expressions as instruction masks at lines 6 and 11. Evidence:
  /tmp/llparse_shuffle_eval_python.log. Whole-fixture output parity is not claimed.
  Lane-repacking bitcasts, vector pointer/floating casts, general pointer
  constant evaluation, and broader IR coverage remain unfinished.
- Full Rust tests, six new focused tests, existing vector/scalar/mask query
  tests, formatting, Clippy across all targets, and diff checks pass. Ordinary
  shuffle globals match Python's canonical roundtrip:
  /tmp/llparse_shuffle_eval_values_comparison.log. Corpus replays remain
  1977/2000 and 1477/1500 with identical per-file results:
  /tmp/llparse_llvm_shuffle_eval_2000.json and
  /tmp/llparse_llvm_shuffle_eval_1500.json. No external checkout was modified
  and no LLVM binary ran. Broader IR work remains ongoing.

## 2026-10-16 — Vector-expression GEP struct selectors

- Module::gep_struct_index now folds fixed-vector selectors through the shared
  integer lane evaluator, accepting uniform whole-vector arithmetic, truncation,
  insertion, and shuffle expressions. Every lane must become the same concrete
  i32 field index. Undef, poison, symbolic, nonuniform, and scalable selectors
  remain invalid; each GEP still checks the actual struct field bound.
- A compact expression with structurally proven uniform lanes needs only one
  lane query. Other fixed forms share one folder while checking all lanes.
  The public query remains nonmutating and uses unsigned i32 field numbers.
  Both constant and instruction GEP paths use it, including dependent-user
  validation after operand edits. Vector byte decomposition remains explicitly
  unsupported; this changes selector validation, not that analysis's scope.
- Four tests cover valid expression families in constant/instruction GEPs,
  parse/print stability, explicit vector decomposition errors, nonuniform and
  invalid field selectors, transitive edits/rollback, final-state batches, and
  a million-lane compact uniform expression without lane expansion.
- Python rejects the valid global expression selectors at lines 3-5, while
  accepting the valid instruction subset. It also accepts isolated instruction
  variants with nonuniform or poison selectors; Rust rejects both, matching
  local LLVM StructType::indexValid's fixed, uniform i32 constant requirement.
  Evidence: /tmp/llparse_gep_vector_python.log,
  /tmp/llparse_gep_vector_instruction_python.log, and
  /tmp/llparse_gep_vector_invalid_instruction_python.log. Whole-fixture output
  parity is not claimed. No external checkout was changed.
- Full Rust tests, four final focused tests, prior folded-index tests,
  formatting, Clippy across all targets, and diff checks pass. The valid
  instruction subset matches Python's canonical roundtrip:
  /tmp/llparse_gep_vector_instruction_comparison.log. Corpus replays remain
  1977/2000 and 1477/1500 with identical per-file results:
  /tmp/llparse_llvm_gep_vector_2000.json and
  /tmp/llparse_llvm_gep_vector_1500.json. No LLVM binary ran. Broader IR and
  constant-evaluation coverage remain ongoing.

## 2026-10-16 — Declaration attributes and cast token boundaries

- Audited native constant families against local LLVM LLParser and started a
  fresh 2000-file annotated-positive Transforms sample (seed 109). The initial
  result was 1995/2000. NewGVN/pr33204.ll exposed global declarations whose
  attribute suffix was mistaken for an initializer when it began immediately
  after the parsed type.
- Global attribute suffix splitting now recognizes a leading group reference
  or string attribute. Declarations retain typed groups/string attributes while
  keeping their initializer absent. Quoted symbol and byte-string initializers
  remain distinct. Added shared native global-attribute validation that permits
  legacy group-provided alignment without moving it into the explicit global
  alignment field. Inline global alignment attributes remain invalid. Local
  LLVM parseGlobal and validateEndOfModule retain global group attributes this
  way. Group redefinition/edits validate every global use before committing.
- Cast readers now split on a bounded top-level 'to' keyword rather than the
  exact substring ' to '. Tabs, continuations, and punctuation boundaries work
  for both instructions and constants. Nested expressions, quoted names/types,
  and source identifiers such as @to/%to do not become separators. Legacy
  pointer destinations still normalize to the existing opaque-pointer type.
- Three tests cover declaration/group links, string attributes, quoted symbols
  and byte strings, native group edits and rollback, invalid declaration and
  attribute cases, unresolved-group query errors, nested casts, token spacing,
  legacy quoted type names, and rejection of malformed keyword prefixes.
- Python parses both new fixtures and the original NewGVN regression. Evidence:
  /tmp/llparse_reader_boundaries_python.log. The remaining fresh-sample inputs
  include a legacy layout with trailing alignment fields, adjacent globals on
  one physical line, an intrinsic declaration with legacy incompatible
  nocapture on an integer vector, and a GCOV input that injects metadata via
  RUN commands. Those remain separate compatibility/reader work; no blanket
  relaxation of layout or attribute checks was introduced.
- The suffix reader also recognizes enum-known inline flag/structured
  attributes (such as nounwind and memory effects), closing native-edit
  print/reparse failures for those forms. Comma-introduced global properties
  are handled separately so align and sanitize_memtag remain typed properties,
  even when followed by attributes. Added explicit-alignment-versus-group-
  alignment, sanitizer-property, memory-attribute, and native flag-edit cases.
- Final full Rust tests, all 126 value-graph tests, focused reader/attribute
  tests, formatting, Clippy across all targets, and diff checks pass. Both
  fixtures, NewGVN/pr33204.ll, and the GCOV input completed with its RUN-line
  metadata all match Python's canonical roundtrip (4/4):
  /tmp/llparse_reader_boundaries_comparison.log. The final property-context
  distinction was verified after fixing alignment/sanitizer suffix regressions
  caught during development.
- The fresh replay improves 1995/2000 to 1996/2000, fixing NewGVN/pr33204.ll
  without new failures: /tmp/llparse_transforms_fresh_109_after.json. Earlier
  corpora remain 1977/2000 and 1477/1500 with identical pass/fail status per
  file: /tmp/llparse_reader_boundaries_2000.json and
  /tmp/llparse_reader_boundaries_1500.json. One remaining template diagnoses an
  earlier iXLen occurrence; failure diagnostic text is not identical. No LLVM
  binary ran, and no external checkout was modified. Broader IR work continues.

## 2026-10-16 — Adjacent global definitions and lexical source fragments

- Added a temporary lexical fragment pass before continuation assembly.
  Top-level @name assignments form definition boundaries even without a
  physical newline. Comments, quoted names/strings, nested constant/type
  delimiters, and function bodies prevent false boundaries. Lookahead spans
  whitespace/comments before '=' and distinguishes ordinary initializer
  references from new definitions, including forward and numbered globals.
- Fragments retain their physical source index and definition kind. Multiline
  names/assignments and initializer continuations assemble independently;
  diagnostics for a following global use that global's actual starting line.
  Function bodies continue through the existing instruction parser. No source
  fragments or statement text are stored in the module-owned IR.
- Five tests cover adjacent definitions/properties, aggregate/GEP initializers,
  forward links, numbered/quoted globals, string attributes and byte strings,
  multiline assembly containing apparent definitions, assignments separated by
  comments/newlines, function-to-global boundaries, scope rejection, and error
  locations after multiline initializers and for duplicate names. Legacy unnamed
  global continuations work as well. Block labels named global, constant, define,
  declare, or attributes no longer collide with module-introducer detection;
  quote/delimiter checks keep incomplete headers distinct from block labels.
- The original ObjCARC/basic.ll now verifies and roundtrips; its two globals
  joined after 'align 1' were previously read as one declaration. Both that
  original input and the new fixture match Python canonical roundtrips (2/2):
  /tmp/llparse_adjacent_globals_comparison.log. No external checkout was changed.
- Final full Rust tests, five focused tests, existing continuation/reader tests,
  formatting, Clippy across all targets, and diff checks pass. The final binary
  again matches Python for the fixture and original ObjCARC input (2/2):
  /tmp/llparse_adjacent_globals_final_comparison.log. The fresh transform replay
  improves 1996/2000 to 1997/2000, fixing ObjCARC/basic.ll without new failures:
  /tmp/llparse_adjacent_globals_transforms_2000.json. Earlier corpora remain
  1977/2000 and 1477/1500 with identical per-file results:
  /tmp/llparse_adjacent_globals_2000.json and
  /tmp/llparse_adjacent_globals_1500.json. No LLVM binary ran. Legacy layout and
  intrinsic compatibility and broader IR coverage remain ongoing work.

## 2026-10-16 — Legacy layout field consumption

- Matched local LLVM DataLayout::parseSpecifier's field consumption: i/f/v/a
  entries consume ABI and optional preferred alignment; pointer entries consume
  size, ABI, optional preferred alignment, and optional index width. Remaining
  colon-separated fields are ignored. A trailing separator with no remainder
  at the last consumed field is still an error, matching LLVM's split helper.
  Ignored suffixes do not become new native-width, stack, or other directives.
- Type preferred alignment may be zero, normalizing to byte alignment before
  the preferred-versus-ABI check. This admits aggregate zero/zero and i8:8:0
  while rejecting a normalized preference below the ABI alignment. Pointer
  preferred alignment remains nonzero. Existing required-field, numeric,
  power-of-two, i8 ABI, and pointer index-width checks remain active.
- The module retains the original target layout string. DataLayout snapshots,
  typed sizes/alignments, and scalar GEP byte decomposition consume the corrected
  interpretation. Three tests cover all type-alignment families, pointer fields,
  ignored directives, zero preference, malformed/trailing fields, layout
  snapshots, roundtrips, and the expected byte offset through an x86_fp80 struct.
- The original InstCombine/phi.ll now verifies and roundtrips. Its f80 entry's
  trailing ':n8:16:32:64' is ignored as it is by local LLVM, rather than being
  rewritten into a native-width directive. Both this original input and the
  new layout fixture match Python canonical roundtrips (2/2):
  /tmp/llparse_legacy_layout_comparison.log. No external checkout was changed.
- Also made invalid non-ASCII directive prefixes return LayoutError instead of
  slicing inside a UTF-8 character and panicking. Non-ASCII text in ignored
  suffixes remains accepted. Focused tests use nondefault ABI values so they
  verify consumed fields still affect alignment rather than being discarded.
- Full Rust tests, three final focused tests, existing fixed/scalable layout
  tests, formatting, Clippy across all targets, and diff checks pass. The final
  binary again matches Python for the new fixture and original InstCombine
  input (2/2): /tmp/llparse_legacy_layout_final_comparison.log. The fresh
  transform replay improves 1997/2000 to 1998/2000 without new failures:
  /tmp/llparse_legacy_layout_transforms_2000.json. Earlier corpora remain
  1977/2000 and 1477/1500 with identical per-file results:
  /tmp/llparse_legacy_layout_2000.json and /tmp/llparse_legacy_layout_1500.json.
  No LLVM binary ran. Intrinsic compatibility, preferred-alignment queries,
  and broader IR coverage remain ongoing work.

## 2026-10-16 — Preferred type and pointer alignment queries

- DataLayout now retains ABI/preferred pairs in integer, floating, vector,
  pointer, and aggregate entries rather than discarding the preferred value.
  Added preferred_alignment(type), pointer_abi_alignment(space), and
  pointer_preferred_alignment(space), all returning byte alignments. Defaults
  include i64 ABI/preferred 4/8 and aggregate 1/8, following local LLVM
  DefaultAlignments and getAlignment.
- Arrays inherit element preference. Structs use aggregate preference and their
  natural ABI layout, including packed structs; member preference does not
  inflate offsets or allocation sizes. Scalable vectors use minimum widths,
  register and target-extension types use their storage rules, and pointer
  queries preserve address-space fallback and bounds. The existing ve extension
  retains its element-ABI fallback when no vector entry overrides it.
- ABI layout operations still select the ABI member of each entry. Preferred
  queries validate sizedness and named/identified storage resolution first.
  Snapshots retain both old values after module layout changes; rebuilding
  captures new preferences. Omitted and zero preferences and ignored legacy
  suffixes follow the same parsed-field rules as ABI layout.
- Five tests cover defaults and integer width fallback, every scalar/vector/
  aggregate/pointer family, packed and scalable structs, nondefault preferences,
  preserved array sizes/field offsets/GEP strides, override/reset behavior,
  legacy/zero preferences, ve, MMX/AMX, target extensions, snapshot changes,
  opaque/foreign/unknown types, address-space bounds, and by-value cycles.
  Numeric preference expectations use local LLVM source rules; the Python
  layout helper does not expose an equivalent preferred-alignment query.
- Retained LLVM's separate default i1 table entry. Reusing i8 was previously
  ABI-equivalent only without intermediate integer overrides, and is incorrect
  for preferences when i8 preference changes. Under i3:32:64, i1 must retain
  ABI/allocation size 1, while i2 uses the i3 entry; explicit i1 overrides still
  work. Tests also check the resulting i1 GEP offset (3 bytes, not 12).
  The Python helper has the same missing-i1 bug and reports ABI/allocation 4
  under that layout: /tmp/llparse_preferred_align_python_i1.log. Rust follows
  the local LLVM default table for this case; numerical Python parity is not
  claimed for that bug.
- Verification: the full Rust suite passed for the alignment-pair refactor;
  after the separate i1 default correction, the fixed/scalable layout and
  preferred-alignment focused suites passed. Final formatting and Clippy across
  all targets pass. All 250 sampled scalar GEP transformations match Python:
  /tmp/llparse_preferred_align_geps_comparison.log. Corpus reports are identical
  to their baselines: 1998/2000 transforms, 1977/2000 and 1477/1500 general
  inputs (/tmp/llparse_preferred_align_transforms_2000.json,
  /tmp/llparse_preferred_align_2000.json, /tmp/llparse_preferred_align_1500.json).
  No LLVM binary ran and no external checkout was changed. Broader IR coverage
  and intrinsic compatibility remain ongoing work.

## 2026-10-16 — Native integer widths and non-integral pointer spaces

- DataLayout snapshots now retain native integer widths (`n`) and non-integral
  address spaces (`ni:`), previously validated then discarded. Added list,
  exact-native-width, fits-native-width, address-space membership, and scalar
  pointer-type queries. Repeated directives accumulate in source order with
  duplicates retained, following local LLVM DataLayout.cpp/DataLayout.h.
- Native width support is independent of alignment entries and type validity.
  An empty native list provides no inferred widths. Non-integral membership
  does not use address-space-zero layout fallback. The pointer-type predicate
  recognizes opaque and legacy typed scalar pointers, excluding aggregates and
  fixed/scalable vectors. Existing non-integral ptrtoint/inttoptr stay valid;
  these queries expose the property needed when considering new casts.
- Native widths and ni entries use LLVM's unsigned 32-bit numeric range rather
  than the old shared 24-bit bound. Actual pointer types and p layout entries
  keep their 24-bit address-space restriction. Tests distinguish these ranges
  and reject zero, missing tokens, malformed separators, and unsigned overflow.
- Four tests cover unordered/repeated native widths, exact versus fits queries,
  empty defaults, large query values, non-integral membership versus pointer
  size/index fallback, scalar/aggregate/vector distinctions, legacy pointers,
  retained casts, module parse/print stability, and snapshots after layout edits.
  Numeric and semantic rules were checked against local LLVM sources and the
  Non-Integral Pointer Type section of its LangRef. No LLVM binary ran.
- Full Rust tests (including doctests), the 12 focused layout tests, formatting,
  Clippy across all targets, and diff checks pass. The final roundtrip binary
  matches Python on the new fixture (1/1):
  /tmp/llparse_layout_target_comparison.log. Verification logs:
  /tmp/llparse_layout_target_full.log, /tmp/llparse_layout_target_focused.log,
  /tmp/llparse_layout_target_clippy.log. No external checkout was changed.
  Broader IR and intrinsic compatibility work remains ongoing.

## 2026-10-16 — Function-pointer alignment and symbol mangling properties

- DataLayout now exposes FunctionPointerAlignment (optional byte alignment plus
  FunctionPointerAlignmentKind) and Option<ManglingMode>. The F and m directives
  previously validated their fields then discarded the properties. Fi retains
  independence from function alignment; Fn additionally expresses a multiple
  of explicit function alignment. Neither changes pointer storage ABI/preferred
  alignment, pointer size, nor a function's own alignment.
- All seven local LLVM mangling modes have enum variants with data-layout
  spellings. Missing mode stays None rather than being inferred from the triple.
  F, S, and m overrides follow last-directive semantics. Existing module layout
  text remains available verbatim for printing; snapshots retain prior values.
- Corrected stack/function-pointer optional alignment parsing: S0, Fi0, and Fn0
  mean unspecified alignment, while Fn0 still retains its relationship kind.
  LLVM uses unsigned 64-bit bit counts for these directives; the old shared
  helper imposed 24 bits. Nonzero entries remain powers of two and byte
  multiples. Type/pointer ABI alignment fields keep their existing rules.
- Four tests cover all modes and kinds, default/zero/override behavior, byte
  conversion through the maximum uint64 power of two, invalid numbers and
  selectors, separation from pointer layout/function alignment, module
  roundtrips including explicit zero settings, and snapshot edits. Rules were
  checked against local LLVM DataLayout.cpp/DataLayout.h and LangRef's F/m
  descriptions. No LLVM binary ran.
- Full Rust tests (including doctests), 16 focused layout tests, formatting,
  Clippy across all targets, and diff checks pass. The new fixture and original
  LLVM atomic-overlapping/outline-inner-region fixtures match Python canonical
  roundtrips (3/3): /tmp/llparse_function_layout_comparison.log. Test logs:
  /tmp/llparse_function_layout_full.log, /tmp/llparse_function_layout_focused.log,
  /tmp/llparse_function_layout_clippy.log. No external checkout was changed.
  Broader IR coverage, intrinsic semantics, and legacy layout compatibility
  remain ongoing work.

## 2026-10-16 — Memory effects for analyses and transformations

- Added function_memory_effects, call_memory_effects, and
  instruction_memory_access queries to the linked Module. Attribute groups and
  legacy readnone/readonly/writeonly/location restrictions combine with modern
  memory attributes. Parameter attributes do not become function-wide effects.
- Calls combine call-site and direct-function restrictions using
  CallSite & (Function | Bundles), following local LLVM Instructions.cpp and
  LangRef. Deopt/funclet bundles can add reads, unknown bundles can add both
  directions, ptrauth/kcfi add neither, and assume bundles describe facts.
  Aliases, casts, and indirect callees retain conservative call-site effects;
  effects are not inferred from function bodies or general intrinsic names.
- MemoryAccess now supports read/write predicates and union/intersection.
  MemoryEffects supplies common constructors, per-location combination, and
  overall_access. Results retain unclassified-memory defaults, honor last
  overrides, and normalize repeated/redundant entries without editing source
  attributes. MemoryLocation::ALL enumerates currently named locations.
- Instruction queries follow local LLVM Instruction.cpp dependency semantics:
  ordinary/unordered loads read, stores write, but volatile/stronger atomic
  accesses include both directions. Atomic RMW/cmpxchg, fences, va_arg,
  catchpad/catchret, and unknown opcodes conservatively include both. These
  queries do not establish removability or speculation safety; existing DCE
  rules remain conservative for calls, control flow, and synchronization.
- Seven tests cover access algebra, default/last-override handling, legacy and
  modern location restrictions (including errno and target memory), groups,
  disjoint call-site/callee locations, indirect calls/aliases, bundles, assume,
  invoke/callbr/inline assembly/funclets, ordinary/ordered/volatile memory,
  foreign handles, staged construction, native edits, and stable roundtrips.
  Attribute and callee edits are reflected immediately without cached summaries;
  unresolved groups and callees report errors. Load direction can be queried
  before its pointer operand is filled.
- The seven new tests and 19 existing attribute/DCE tests pass, as do formatting,
  Clippy across all targets, and diff checks. The final fixture and existing
  funclet/call-terminator fixtures match Python canonical roundtrips (3/3):
  /tmp/llparse_memory_queries_final_comparison.log. Other logs:
  /tmp/llparse_memory_queries_final_focused.log,
  /tmp/llparse_memory_queries_existing.log,
  /tmp/llparse_memory_queries_final_clippy.log. This chunk used focused tests;
  the full Rust suite was not rerun. Semantics were checked against local LLVM
  sources; no LLVM binary ran and no external checkout was changed. Full
  intrinsic semantics and broader IR coverage remain ongoing work.

## 2026-10-16 — Call control promises and instruction unwinding queries

- Added CallBehavior with independent no_unwind, will_return, and no_return
  promises, and Module::call_behavior. Function and call-site attribute groups
  contribute promises, including LLVM's one-constant-bitcast callee lookup.
  Aliases/indirect targets remain conservative; no body or general intrinsic
  attribute inference is performed. Unresolved groups/callees report errors.
- Added instruction_will_return, following local LLVM Instruction.cpp: calls,
  invokes, and callbr require explicit willreturn; volatile stores lack a
  guarantee; ordinary known instructions return true. This query concerns the
  instruction, not normal return from the containing function. Noreturn and
  willreturn can both apply to an unwinding call; neither implies nounwind.
- Added instruction_may_unwind with typed UnwindMode (CleanupOnly or
  IncludeSearch). Calls consult nounwind; resume may unwind; catchswitch and
  cleanupret distinguish local destinations from caller escape. Invokes inspect
  their first non-PHI unwind instruction. Null catches and empty filters catch
  everything; partial landingpads may permit escape. Cleanup landingpads and
  cleanup pads expose phase-one search behavior. Non-EH invoke destinations
  accepted by the primary IR during construction are conservative, unlike
  assuming no escape from a missing EH pad. Unknown opcodes are conservative.
- Six tests cover promises from groups/call sites/direct callees, unknown and
  alias targets, simultaneous noreturn/willreturn, volatile stores, invoke
  handlers and PHIs, catch-all/partial/filter/cleanup cases, both unwind modes,
  funclet destinations, resume, callbr, constant bitcasts, native callee/handler/
  attribute edits, forward groups, staged operands, foreign handles, and stable
  roundtrips. Handler edits immediately change invoke results without caches.
  Existing call/exception DCE policy remains conservative.
- All six new tests and 21 existing memory-query/attribute/DCE tests pass;
  formatting, Clippy across all targets, and diff checks pass. Final new-fixture,
  funclet, and callbr roundtrips match Python (3/3):
  /tmp/llparse_control_effects_comparison.log. Logs:
  /tmp/llparse_control_effects_verified_tests.log,
  /tmp/llparse_control_effects_final_tests.log,
  /tmp/llparse_control_effects_final_clippy.log. This chunk used focused tests;
  the full Rust suite was not rerun. Rules were checked against local LLVM
  Instruction.cpp, Instructions.cpp, InstrTypes.h, and LangRef. No LLVM binary
  ran and no external checkout was changed. Broader IR/intrinsic coverage and
  transformation analyses remain ongoing work.

## 2026-10-16 — Use snapshots, distinct users, and selective replacement

- Added Module::value_uses returning owned ValueUse records (operand, value,
  owner, and owner-local index) in reverse-use order, and value_users returning
  distinct immediate OperandOwners in first-occurrence order. Repeated operands
  remain distinct uses of one user. Owner handles now support hashing for linear
  traversal/deduplication. Debug metadata wrappers remain an explicit graph
  layer; these queries do not flatten transitive users.
- Added replace_uses_where with an immutable Module/use predicate. Every
  predicate sees the original graph before any edits; selected assignments then
  use the existing final-state operand transaction. Failures restore all links,
  reverse-use ordering, and formatting hints. Types/handles validate before
  selection, self-replacement skips callbacks, and the result counts changed
  slots. CFG/SSA repair remains the caller's responsibility as with RAUW.
- Distinct-user and selective-replacement traversal avoid allocating an entire
  snapshot vector: only deduplicated users or selected assignments are retained.
  Owned snapshots deliberately retain old indices/values after subsequent edits;
  callers resolve operand handles again for live state.
- Five tests cover all eight owner kinds across direct and metadata-wrapper
  users, repeated instruction operands, deterministic ordering, no-use values,
  unchanged predicate-time graph state, selective instruction-only and full
  replacement, metadata/debug/constant/symbol users, foreign handles, type/no-op
  behavior, and cyclic-constant rollback. A dependent vector GEP selector rejects
  a one-lane change but accepts both selected lane edits together without
  changing an unrelated global use. Completed edits verify and roundtrip.
- Five new tests plus 136 existing value-graph/shuffle/DCE tests pass, as do
  formatting, Clippy across all targets, and diff checks. The new fixture
  matches Python canonical roundtrip (1/1):
  /tmp/llparse_use_queries_comparison.log. Verification logs:
  /tmp/llparse_use_queries_final_focused.log,
  /tmp/llparse_use_queries_verified_tests.log,
  /tmp/llparse_use_queries_final_clippy.log. This chunk used focused tests;
  the full Rust suite was not rerun. No external checkout was changed and no
  LLVM binary ran. Broader IR/intrinsic coverage and analysis support remain
  ongoing work.

## 2026-10-16 — Stable block tombstones and checked batch erasure

- Converted the private block arena to optional slots, matching instruction
  tombstones. Block access rejects erased handles; allocation never reuses old
  slots. Construction rollback, instruction movement/insertion, block splitting,
  edge editing, debug-record teardown, and link verification handle live slots
  explicitly. Function block order remains a separate list of live handles.
- Added erase_blocks and erase_block for non-entry blocks. Preflight validates
  handles, entry protection, selected inputs, and outside uses of labels/results
  before changing state. Instructions and records in the set may refer to each
  other, allowing CFG/SSA cycles. Teardown removes their operand links, names,
  debug records, values, and function-list entries. Batch IDs deduplicate and
  the result counts distinct blocks, including batches spanning functions.
- Outside CFG/PHI, blockaddress, metadata, and debug-wrapper uses reject deletion
  with LiveUses. Independent wrappers must have their value references repaired
  even when their only consumer is a selected record. This low-level operation
  neither invents replacements for outside uses nor chooses a new entry; entry
  blocks are rejected. The existing edge helpers can repair surviving PHIs
  before a dead region is erased. Callers still prove removal is appropriate.
- Six regression tests cover cyclic block/SSA teardown, debug records,
  surviving/stale handles, names and fresh allocations, block/edge splitting
  after tombstones, empty staged blocks, multi-function batches, duplicate IDs,
  foreign/stale handles, entry/outside-use rejection with unchanged roundtrips,
  external instruction/debug-wrapper/blockaddress references, and PHI repair
  followed by successful deletion.
- Full Rust tests, including the six new erasure tests and doctests, pass:
  /tmp/llparse_block_erasure_full.log. Formatting, Clippy across all targets,
  and diff checks also pass: /tmp/llparse_block_erasure_clippy.log. The new
  fixture matches Python canonical roundtrip (1/1):
  /tmp/llparse_block_erasure_comparison.log. No external checkout was changed
  and no LLVM binary ran. Automatic unreachable-region cleanup, further CFG
  editing, intrinsic semantics, and broader IR coverage remain ongoing work.

## 2026-10-16 — Atomic replacement of complete PHI incoming lists

- Added set_phi_incomings for ordered (value, predecessor) pairs. It preserves
  result identity/name, instruction position, fast-math flags, and all metadata.
  Operand handles survive by position; resizing adds or retires slots without
  recycling retired handles. Identical lists retain use ordering and active
  formatting hints. Invalid types, scopes, handles, and inconsistent values for
  repeated predecessors fail before edits.
- Extracted the existing instruction link/shape transaction for reuse by the
  PHI setter. General rewrite_instruction retains its form restrictions and
  existing metadata policy, while a PHI input edit keeps caller-managed flags
  and metadata. The shared transaction retains failure rollback and no-op
  behavior. Existing incremental PHI APIs are unchanged.
- CFG multiplicity, placement, and dominance remain the transformation's job.
  Empty lists, self/forward references, and previously unfilled operand slots
  support staged construction. Empty PHIs remain complete only without incoming
  CFG edges, matching local LLVM LLParser/Verifier behavior and existing tests.
- Five tests cover parallel inputs, metadata/flag/result/slot identity, no-op
  directives, type/scope/foreign-handle rejection, resize/retirement/re-growth,
  native branch/switch repair after PHI resizing, empty/self-referencing loops,
  and filling staged slots. General rewrite and construction regression tests
  also exercise the extracted shared transaction and its original policies.
- All 142 targeted tests pass (five new plus 137 existing construction/rewrite/
  value-graph tests), as do formatting, Clippy across all targets, and diff
  checks. The new fixture matches Python canonical roundtrip (1/1):
  /tmp/llparse_phi_edits_comparison.log. Other logs:
  /tmp/llparse_phi_edits_verified_tests.log,
  /tmp/llparse_phi_edits_final_focused.log,
  /tmp/llparse_phi_edits_final_clippy.log. The full Rust suite was not rerun for
  this chunk. No external checkout was changed and no LLVM binary ran. Broader
  CFG/analysis support, intrinsic semantics, and IR coverage remain ongoing.

## 2026-10-16 — Block layout, entry constraints, and constant-use analysis

- Added set_block_order, move_block_before, and move_block_to_end. Layout is an
  exact permutation of live blocks in one function, with preflight errors for
  duplicate/omitted, foreign, erased, and cross-function handles. No-op layouts
  keep directives; real changes invalidate them. Instructions, operand links,
  PHIs, block addresses, metadata, and debug names keep their identities. The
  printer derives new unnamed slots from layout rather than rewriting values.
- Changed entries require linked CFG terminators and no predecessor edges.
  Added shared checks rejecting EH pads at entry and live entry blockaddresses,
  used by both reordering and Module verification. New prologues can be appended
  then moved first; same-entry layout edits support unfinished construction.
  Entry semantics and dominance repair remain the transformation's job.
- Added iterative constant_is_used following local LLVM Constant::isConstantUsed.
  It accepts constant/global/function/indirect-symbol roots, follows ordinary
  constant users, and detects instruction or global/function-data/symbol users.
  Metadata-only references and dead constant chains do not count. This allows
  dead entry blockaddresses while rejecting published ones, and does not claim
  executable reachability. Shared graphs are visited once per node.
- Six tests cover layout/no-op hints, PHI/operand/blockaddress identity,
  predecessor-order queries, malformed permutations and handle errors, entry
  constraints, new prologues, staged CFGs, declarations, unnamed-slot
  renumbering, 256-level constant chains/shared arrays, metadata-only references,
  and liveness changes after native edits. Rules were checked against local
  LLVM Verifier.cpp and Constants.cpp.
- Confirmed the Python reader accepts and reprints a live entry blockaddress
  and an entry landingpad, both rejected by Rust and local LLVM source rules:
  /tmp/llparse_block_order_python_invalid.log. Python was not modified. The new
  valid fixture matches Python canonical roundtrip (1/1):
  /tmp/llparse_block_order_comparison.log.
- Full Rust tests (including doctests) and six final focused layout tests pass:
  /tmp/llparse_block_order_full.log and
  /tmp/llparse_block_order_final_focused.log. Formatting, Clippy across all
  targets, and diff checks pass: /tmp/llparse_block_order_final_clippy.log.
  The 2000-file transform replay remains 1998/2000, with a report identical to
  the baseline including every per-file result:
  /tmp/llparse_block_order_transforms_2000.json. The two pre-existing intrinsic
  attribute/GCOV metadata failures remain. No LLVM binary ran and no external
  checkout was changed. Further CFG/analysis work, intrinsic semantics, and
  broader IR coverage remain ongoing.

## 2026-10-16 — Shared GEP type paths for validation and analyses

- Added gep_type_path(source, indices), instruction_gep_type_path, and
  constant_gep_type_path. Owned GepTypeStep records include index handles,
  container/result element types, and typed Pointer/Array/Vector/StructField
  roles. The first index advances across whole source elements. Nominal struct
  identities remain module handles, including after type renaming.
- GEP validation now uses the same borrowed walk without allocating path records
  or cloning type trees. Public snapshots are collected only when requested.
  The walk validates integer index shapes and uses the existing integer folder
  for bounded uniform i32 struct fields; sequential negative/dynamic/out-of-range
  indices remain valid type paths. Scalar/vector pointer result shapes, source
  sizedness, address spaces, inbounds proofs, and byte offsets remain separate
  checks/analyses rather than being inferred from element types.
- Instruction queries read current source properties and linked indices without
  requiring a filled base pointer. Missing indices, wrong kinds, invalid paths,
  and foreign value/instruction/type handles report errors. Requerying reflects
  operand edits; old records retain original index/type identities and do not
  freeze mutable named-type definitions. Queries do not rewrite names/constants.
- Five tests cover nested pointer/array/struct/vector paths in instructions and
  constants, empty paths, nominal identity/renaming, native index edits and
  rollback, folded vector struct selectors, vector-shape mismatches, scalable
  vector elements, sequential bounds/negative indices, invalid fields/index
  kinds, staged operands, and foreign handles. Expected step behavior was checked
  against local LLVM GetElementPtrTypeIterator.h and existing validated GEP
  semantics. The new scalar fixture matches Python canonical roundtrip (1/1):
  /tmp/llparse_gep_type_path_comparison.log.
- The full Rust suite passed for the shared validator walk:
  /tmp/llparse_gep_type_path_full.log. Final focused tests also pass after
  preserving ForeignHandle for a source type from another module:
  /tmp/llparse_gep_type_path_final_focused.log. Formatting, Clippy across all
  targets, example builds, and diff checks pass:
  /tmp/llparse_gep_type_path_final_clippy.log. The rebuilt final roundtrip
  binary again matches the new fixture (1/1):
  /tmp/llparse_gep_type_path_final_comparison.log. All 250 sampled scalar GEP
  transformations match Python with no unsupported or mismatched cases:
  /tmp/llparse_gep_type_path_geps_comparison.log. No LLVM binary ran and no
  external checkout was changed. Further analysis APIs, intrinsic semantics,
  and broader IR coverage remain ongoing work.

## 2026-10-16 — Opcode families and fixed linked operand counts

- Added Opcode::ALL and enum-based queries for unary arithmetic, integer/
  floating binary operators, casts, shifts, comparisons, call-like forms, and
  commutative binary operators. Unknown tags remain unclassified even when
  manually given a known spelling. Standard classifications were checked
  against local LLVM Instruction.h; ptrtoaddr retains its existing primary
  model cast behavior.
- Added exhaustive fixed_operand_count metadata for supported fixed forms.
  Counts describe linked graph operands, excluding aggregate index properties.
  Variable forms, directives, reserved ptradd, and unknown opcodes return None;
  they still require actual form/shape validation. ALL enumerates known enum
  spellings rather than promising every spelling is a supported constructor.
- Shared InstructionForm validation now uses the integer/floating binary and
  cast classifiers instead of maintaining duplicate accepted-opcode lists.
  Other property, type, and operand-count rules and error paths remain in the
  existing validators. Classification does not select an instruction-data
  variant or authorize flag changes, reassociation, or speculation.
- Four tests cover spelling uniqueness and enum-tag behavior; boundaries between
  arithmetic, comparisons, casts, loads, and aggregate operations; native
  construction/verification/roundtrip of all 18 binary operators and 14 casts;
  and fixed counts across arithmetic/aggregate/atomic/funclet/CFG fixtures.
- All 141 targeted tests pass (four new plus 137 construction/rewrite/value-graph
  tests), as do formatting, Clippy across all targets, example build, and diff
  checks. The new fixture matches Python canonical roundtrip (1/1):
  /tmp/llparse_opcode_queries_comparison.log. Other logs:
  /tmp/llparse_opcode_queries_verified_tests.log,
  /tmp/llparse_opcode_queries_clippy.log. The full Rust suite was not rerun for
  this chunk. No LLVM binary ran and no external checkout was changed. Broader
  native IR coverage, transformation APIs, and intrinsic semantics remain ongoing.

## 2026-10-16 — Checked native instruction cloning

- Added clone_instruction_before and clone_instruction_to_end. Copies receive
  fresh instruction/result/operand handles, preserve typed properties and
  metadata attachments, and accept an explicit result name (or remain unnamed).
  Void instructions reject a supplied name. Original result users and neighboring
  debug records are unchanged; successful creation invalidates use-list hints.
- Direct operand maps apply simultaneously, require matching types, validate
  even unused entries, permit identical duplicates, and reject conflicting
  entries with ConflictingValueMapping. Shared constants/metadata are not
  recursively changed. A copied PHI's original self-reference stays original
  until a later mapping/edit. This is an instruction-copy primitive, not bulk
  graph cloning or a proof that executing a duplicate preserves semantics.
- Clones reuse complete construction and its transaction. Operand/type/scope
  and metadata-scope checks prevent partial copies, including cross-function
  failures. Constructor failures restore arenas, names, links, reverse-use order,
  and hints. Metadata nodes and debug locations remain shared/copied unchanged;
  explicit metadata and source-level scope remapping remains the caller's work.
  CFG/PHI repair, placement, and dominance also remain pass responsibilities.
- Six tests cover flags/metadata/name/result/slot identity, duplicate and
  simultaneous maps, self-referencing PHIs, cross-function operands and metadata,
  calls/bundles, atomic/void operations, branches, landingpad/resume, callbr
  destination remapping, foreign handles, unused mapping validation, staged
  inputs, and allocation-time rollback after an invalid GEP selector mapping.
  Completed copies verify and parse/print stably. Original debug records and
  result users stay attached to the originals.
- All 143 targeted tests pass (six new plus 137 construction/rewrite/value-graph
  tests), as do formatting, Clippy across all targets, and diff checks. Logs:
  /tmp/llparse_instruction_cloning_verified_tests.log,
  /tmp/llparse_instruction_cloning_final_tests.log,
  /tmp/llparse_instruction_cloning_final_clippy.log. The full Rust suite was not
  rerun for this chunk. No LLVM binary ran and no external checkout was changed.
  Metadata remapping, bulk graph cloning, intrinsic semantics, and broader IR
  coverage remain ongoing work.

## 2026-10-16 — Atomic instruction metadata edits and clone overrides

- Added set_instruction_metadata and set_instruction_metadata_attachment for
  complete ordered replacement and per-kind replacement/append/removal. Kinds
  remain nonempty and unique; ownership and function-local value scope validate
  before mutation. Exact no-ops and removal of an absent kind preserve hints;
  successful changes invalidate them. The existing append-only attach method
  now shares the complete-list validator and still rejects duplicate kinds.
- Added clone_instruction_before_with_metadata and
  clone_instruction_to_end_with_metadata. Callers can provide repaired attachment
  roots or an empty list when cloning across functions, without modifying shared
  source nodes. Default cloning still preserves source attachments. Constructor
  rollback and operand remapping guarantees remain unchanged.
- Fixed local-metadata scope inference for detached anonymous context-owned
  nodes: removing their last attachment does not invalidate their stored local
  value operands or destroy their handles. Reattachment/publication still checks
  every value's function. Numbered definitions are now checked as module roots,
  preventing a same-function consumer from legitimizing globally emitted SSA
  locals. Named/global and other-function roots remain prohibited. Same-function
  consumers skip unnecessary reachability checks when they cannot reject scope.
- Six tests cover ordered edits, preserved instruction/node identities, no-op
  hints, all-or-nothing invalid lists, duplicate/empty kinds, foreign handles,
  anonymous orphan nodes and reattachment, global/other-function rejection,
  numbered-definition scope, explicit clone metadata/omission, and forward-node
  definitions. Existing six cloning tests continue to pass. Detached nodes keep
  their operand links and uses, so attachment removal is not metadata deletion.
- Full Rust tests and doctests pass for the scope/attachment changes:
  /tmp/llparse_metadata_edits_full.log. Twelve final metadata/cloning tests,
  formatting, Clippy across all targets, example build, and diff checks pass:
  /tmp/llparse_metadata_edits_final_tests.log and
  /tmp/llparse_metadata_edits_final_clippy.log. The new fixture matches Python
  canonical roundtrip (1/1): /tmp/llparse_metadata_edits_comparison.log.
  The transform replay remains 1998/2000 with a report identical to its baseline,
  including every per-file result: /tmp/llparse_metadata_edits_transforms_2000.json.
  The two pre-existing attribute/GCOV metadata failures remain. No LLVM binary
  ran and no external checkout was changed. Other metadata-owner edit APIs,
  recursive remapping, bulk graph cloning, and broader IR coverage remain ongoing.

## 2026-10-16 — Native recurrence analysis and simple countdown migration

- Moved the first loop strength-reduction case onto the primary graph. New
  analyze_affine_recurrences uses CFG/dominance, PHI operand roles, producer
  handles and constant folding without instruction text or name lookups.
  Results preserve start/update identities and represent width-normalized
  arbitrary-precision steps. Commuted add, sub, folded constants and odd/wide
  integer types work. This is modular evolution, not a no-wrap/termination proof.
- Added reduce_simple_countdown for the three-block count-up/distance pattern.
  It edits the original PHI/update/comparison, redirects subtraction users and
  erases that subtraction. Surviving instruction/result/block identities and
  call properties are retained. Extra induction uses, arithmetic flags,
  attachments on changed instructions, and other loop shapes skip without
  mutation. Both boundaries verify the module. The simple_countdown example
  exposes this native subpass; the complete legacy x86 pipeline remains intact.
- Nine new tests cover recurrence parity on existing LSR fixtures, arbitrary
  widths, modular subtraction, name removal, symbolic/poison/undef strides,
  foreign handles, unlinked updates, unreachable loops, non-latch updates,
  surviving identities, repeat-run no-ops, roundtrips and conservative skips.
  All nine plus the existing 24 pass tests pass (33 total):
  /tmp/llparse_linked_strength_final_tests.log. Formatting, diff checks and
  Clippy across all targets pass: /tmp/llparse_linked_strength_final_clippy.log.
- Direct comparison of native output with Python strength reduction matches
  all four applicable countdown fixtures after normalizing local debug names:
  /tmp/llparse_linked_countdown_python.log. Rust tests additionally compare
  normalized output against the legacy Rust pass. No LLVM binary ran, no full
  corpus replay was needed for these opt-in pass additions, and no external
  checkout changed. Other countdown shapes, LCSSA/loop preparation and scaled
  address rewrites still need migration; broad IR coverage remains ongoing.

## 2026-10-16 — Native countdowns with a separate latch

- Extended reduce_simple_countdown to handle the header/latch pattern through
  the same checked PHI/use/rewrite APIs as the self-loop case. Header, latch
  and exit now come from recurrence/terminator links rather than block-list
  positions. Both patterns retain the original block order and surviving
  instruction/result identities; the PHI backedge names the actual latch.
- Tests cover all six non-entry layouts for the separate-latch pattern and
  both self-loop layouts, odd integer widths, multiple calls, preserved call
  attributes/metadata, correct PHI incoming values/blocks, and conservative
  skips for extra counter uses/flags. Existing parity/identity tests now also
  include the separate-latch fixture and check survivors in every block.
- The example accepts --function NAME. Added --ignore-local-names to the
  Python differential driver so native passes retaining existing debug names
  can compare against Python's generated names without weakening structural
  comparisons of operands, types, properties, block order or instructions.
  The option is off by default. Five fixtures match Python both module-wide
  and per-function (5/5 each): /tmp/llparse_two_block_native_python.log and
  /tmp/llparse_two_block_native_per_function.log.
- All 36 targeted tests pass (7 countdown, 5 recurrence, 24 existing passes):
  /tmp/llparse_two_block_native_tests.log. Formatting, diff checks, example build
  and Clippy across all targets pass: /tmp/llparse_two_block_native_build.log
  and /tmp/llparse_two_block_native_clippy.log. No external checkout changed
  and no LLVM binary ran. Branching-entry preparation, LCSSA and scaled-address
  cases remain on the legacy pipeline; the broader IR goal remains active.

## 2026-10-16 — Native branching-entry countdowns and preheader repair

- Extended the native countdown planner to recognize the unique outside
  predecessor before it is a dedicated preheader. This internal recurrence
  mode shares the typed analysis; the public query still requires a dedicated
  preheader. The limit is taken from the subtraction operand and checked as a
  function argument, allowing additional arguments without name/position rules.
- A conditional entry may bypass a self-loop or separate-latch loop through a
  distinct void-return block. All shape, flags, metadata and use checks precede
  mutation. Only a matching loop gets its entry edge split; split_edge repairs
  the PHI and the unnamed preheader is placed before the header. Original
  blocks/instructions/results and bypass semantics remain intact apart from
  the planned subtraction removal and countdown operation/input changes.
- Added a branching separate-latch fixture and four tests covering both loop
  shapes, PHI repair, both entry-edge orders, reversed non-entry layouts,
  unnamed local values, legacy output parity, survivor identities, repeat-run
  no-ops and unsupported loops remaining unchanged without speculative blocks.
  All 40 targeted tests pass (11 countdown, 5 recurrence, 24 existing passes):
  /tmp/llparse_branching_native_final_tests.log. Formatting, diff checks,
  example build and Clippy across all targets pass:
  /tmp/llparse_branching_native_build.log and
  /tmp/llparse_branching_native_clippy.log.
- The native example matches Python on all seven applicable fixtures after
  local-name normalization, both module-wide and per-function (7/7 each):
  /tmp/llparse_branching_native_python.log and
  /tmp/llparse_branching_native_per_function.log. The new separate-latch case
  was checked directly against Python; the old Rust branching rewrite handles
  only the shared header/latch case. No LLVM binary ran or external checkout
  changed. General loop preparation/LCSSA, scaled addresses and migration of
  the complete x86 pipeline remain; the broad IR objective is still active.

## 2026-10-16 — Native scaled-address loop reduction

- Added reduce_scaled_address_loop over prepared byte GEPs. Typed recurrence,
  GEP, memory and branch operand roles recognize the simple count-up load/store
  pattern. The scale multiply becomes a shift through rewrite_instruction;
  swap_comparison_operands commutes the exit equality to Python's LSR form.
  No instruction/result/operand IDs are replaced, and no IR infrastructure
  additions were needed. Names and non-entry block order do not select values.
- Matching memory accesses retain their full properties/metadata, including
  atomic/volatile/alignment. Existing update flags survive. Multiply no-wrap
  facts are intentionally dropped as a poison refinement; standard rewrite
  metadata handling retains dbg/annotation and removes other scale metadata.
  Prepared i16/i32/i64 accesses with scales 2/4/8 are handled. Unprepared and
  other loop shapes return false without mutation. The example explicitly
  composes scalar GEP preparation and this native subpass, with optional
  --function selection; it is not the complete x86 LSR pipeline.
- Five tests exercise six load/store width variants against the legacy Rust
  pass, stable handles/slots, roundtrips, repeat-run no-ops, preserved memory
  facts, conservative skips, commuted multiplies, unnamed values, reversed
  block order, i32 indices in address space 3, and foreign handles. All 45
  targeted tests pass (5 scaled-address, 11 countdown, 5 recurrence, 24 existing
  passes): /tmp/llparse_native_scaled_final_tests.log. Formatting, diff checks,
  example build and Clippy across all targets pass:
  /tmp/llparse_native_scaled_build.log and /tmp/llparse_native_scaled_clippy.log.
- Direct Python comparison matches all six generated load/store cases after
  normalizing local names, both module-wide and per-function (6/6 each):
  /tmp/llparse_native_scaled_python.log and
  /tmp/llparse_native_scaled_per_function.log. Inputs are in
  /tmp/llparse_native_scaled_cases, generated from the existing scaled-address
  fixture for i16/i32/i64 loads and stores. No LLVM binary ran and no external
  checkout changed. General loop preparation/LCSSA, full pipeline composition
  and broader IR coverage remain ongoing.

## 2026-10-16 — Native loop-closed SSA construction

- Added form_lcssa(module, header), using loop discovery, dominators and real
  value-use/operand handles. It plans exit PHIs for escaping ordinary uses,
  treating PHI inputs as edge uses. Multi-block natural loops, multiple
  dedicated exits, repeated edges, existing exit PHIs and downstream PHI uses
  work. Original instruction/result/operand handles and CFG links survive.
- Planning precedes mutation. A use needing general SSA reconstruction,
  non-dedicated exit, or escaping token/metadata/invoke result declines with
  None. Unreachable, metadata and debug uses are left unchanged. Complete
  passes return added PHI handles; already closed loops return an empty list
  without graph edits. This replaces the old three-block syntax restriction
  for native callers while retaining the legacy API during pipeline migration.
- Seven tests cover legacy parity on one/two escaped values, handle stability,
  idempotence/roundtrips, multi-block loops, existing exit PHIs, parallel exit
  edges, downstream PHI inputs, unchanged declined plans, unnamed/unreachable
  uses and foreign/non-loop headers. All 52 targeted tests pass:
  /tmp/llparse_native_lcssa_final_tests.log. Formatting, diff checks, example
  build and Clippy across all targets pass: /tmp/llparse_native_lcssa_build.log
  and /tmp/llparse_native_lcssa_clippy.log.
- Added the form_lcssa example and a reusable Python differential driver for
  independently selected named loops, normalizing debug names. Focused parity
  is 3/3: /tmp/llparse_native_lcssa_python.log. A sample of LLVM LCSSA's
  basictest.ll, unreachable-use.ll and unused-phis.ll matches all four named
  loops: /tmp/llparse_native_lcssa_llvm_sample.log. These comparisons use the
  Python pass, not LLVM opt. No LLVM binary ran or external checkout changed.
  General SSA reconstruction and full strength-reduction pipeline migration
  remain, along with the broader IR objective.

## 2026-10-16 — Edge availability and invoke results in native LCSSA

- Added DominanceInfo::value_available_on_edge(value, source, successor_index)
  to check proposed PHI inputs before constructing a PHI. It distinguishes
  successor occurrences, invoke normal/unwind paths, callbr's outgoing edges,
  bypass paths and unreachable sources. A result may exist on an invoke's
  normal edge without dominating the destination. Queries enforce ownership,
  function scope and edge existence independently of value types/PHI placement.
- Native LCSSA now uses one dominance view and validates every actual incoming
  edge for each proposed exit PHI. Removed the blanket invoke-result decline;
  a normal exit can receive an invoke result through its new PHI. All checks
  still precede mutation. Token/metadata values, non-dedicated exits and uses
  needing general SSA reconstruction retain the explicit unsupported result.
- Added an invoke/retry-loop fixture and its LCSSA regression. Extended edge
  query tests with normal/unwind availability, destination bypasses, callbr
  parallel edges, dead definitions/edges, invalid indices, scope/ownership
  errors and the existing 64 generated CFGs' edge-removal oracle. All 60
  targeted tests pass: /tmp/llparse_invoke_lcssa_final_tests.log. Formatting,
  diff checks, example build and Clippy across all targets pass:
  /tmp/llparse_invoke_lcssa_build.log and /tmp/llparse_invoke_lcssa_clippy.log.
- Python comparison matches all four focused fixtures and five named LLVM
  sample loops, including invoke-dest.ll, with no mismatches or errors:
  /tmp/llparse_invoke_lcssa_python.log and
  /tmp/llparse_invoke_lcssa_llvm_sample.log. No LLVM binary ran or external
  checkout changed. The broader IR and pipeline migration goal remains active.

## 2026-10-16 — Native cleanup of selected temporary PHIs

- Added remove_trivial_phis(module, phis) for the cleanup after loop rewrites.
  PHIs with one distinct non-self incoming value are replaced through every
  graph use and erased. A worklist revisits selected PHI users to a fixed point;
  roots are deduplicated and PHIs outside the explicit set remain intact.
  Empty/all-self PHIs stay unchanged. All candidate handles/kinds are checked
  before mutation and the module is verified at both boundaries.
- Six tests cover reverse-order cascading folds, duplicate roots, selection
  scope, self inputs, metadata operand replacement, empty/all-self/nontrivial
  no-ops, LCSSA construction/cleanup restoring original IR, and foreign/non-PHI
  candidate errors leaving valid candidates untouched. All 66 targeted tests
  pass: /tmp/llparse_phi_cleanup_final_tests.log. Formatting, diff checks,
  example build and Clippy across all targets pass:
  /tmp/llparse_phi_cleanup_build.log and /tmp/llparse_phi_cleanup_clippy.log.
- Added --cleanup to the native LCSSA example and comparison driver. Construction
  followed by cleanup matches Python on all four focused fixtures and five
  named LLVM sample loops (9 total): /tmp/llparse_phi_cleanup_python.log and
  /tmp/llparse_phi_cleanup_llvm_sample.log. The default construction-only mode
  still matches all four fixtures: /tmp/llparse_phi_cleanup_lcssa_regression.log.
  No LLVM binary ran or external checkout changed. Full native pipeline
  composition and broader IR coverage remain ongoing.

## 2026-10-16 — Grouped predecessor splitting and PHI merging

- Added Module::split_predecessors(destination, predecessors, name), the graph
  operation needed to build shared preheaders/latches and dedicated loop exits.
  All edges from selected branch/switch predecessors move through one new block
  before the destination. Common PHI inputs are forwarded; differing inputs
  create unnamed merge PHIs. Original PHI/result identities and metadata survive,
  operand slots survive by position, and parallel edges keep their multiplicity.
- Source branch slots and metadata, including switch weights, remain intact.
  All original blocks keep their identities and relative order. Verified input
  and output are required; invalid groups, non-predecessors, ownership/scope
  errors, other source terminators and EH-pad destinations reject before
  allocation. Duplicate predecessors do not duplicate edges. New local names
  use the module's debug-name model. No syntax parsing/text rewriting is used.
- Six tests cover distinct/common merges, parallel edges, stable handles and
  metadata, duplicate roots, loop backedges and mixed entry/backedge groups,
  foreign/cross-function/invalid groups, unsupported invoke/EH splitting and a
  dedicated exit with no PHIs. All 29 targeted CFG/dominance/LCSSA tests pass:
  /tmp/llparse_pred_split_final_tests.log. Formatting, diff checks, example
  build and Clippy across all targets pass: /tmp/llparse_pred_split_build.log
  and /tmp/llparse_pred_split_clippy.log.
- Added the split_predecessors example. Six direct comparisons with Python's
  predecessor-splitting helper match after local-name normalization:
  /tmp/llparse_pred_split_python.log. Cases include the new parallel-edge
  fixture, the existing shared-exit fixture and cyclic PHIs. No LLVM binary
  ran or external checkout changed. Native loop-preparation integration and
  the broader IR/pipeline objective remain ongoing.

## 2026-10-16 — Native loop preparation and composed LCSSA pipeline

- Added simplify_loop(module, header) to prepare reachable natural loops with
  a shared single-edge preheader, one backedge and dedicated exits. Grouped
  predecessor splitting merges PHI values while retaining original block/value
  identities. Merged latches are placed after their last original source; other
  new blocks precede their destinations. Results return created block handles,
  an empty list for already prepared loops, or None for unsupported handling.
- All groups are planned and checked before mutation, including late exits.
  Confirmed Python can return False after partial edits on the new unwind test
  (8 blocks become 10): /tmp/llparse_python_loop_partial_decline.log. The native
  pass leaves this case unchanged. This is a stronger failure guarantee.
- Fixed a Python canonicalization gap for parallel edges: its distinct-block
  tests report the new parallel fixture ready with four header predecessor
  occurrences and no new blocks: /tmp/llparse_python_parallel_loop_form.log.
  Native preparation creates a single-edge preheader and single backedge,
  following local LLVM GenericLoopInfoImpl.h::getLoopPreheader/getLoopLatch.
  Special terminators are not hoistable preheaders, following BasicBlock.cpp.
  These corrections are deliberately checked by structural goldens rather
  than requiring Python's unchanged output for these cases.
- Seven tests cover simultaneous preheader/latch/exit merges, preserved IDs,
  idempotence/roundtrips, existing countdown/shared-exit inputs, unsupported
  plans, irreducible/non-loop/foreign headers, parallel edge canonicalization,
  special terminators and preparation -> LCSSA -> cleanup. All 42 targeted
  tests pass: /tmp/llparse_native_loop_simplify_final_tests.log. Formatting,
  diff checks, example build and Clippy across all targets pass:
  /tmp/llparse_native_loop_simplify_build.log and
  /tmp/llparse_native_loop_simplify_clippy.log.
- The LCSSA example/driver now accept --simplify and rebuild dominance after
  preparation. Both preparation/LCSSA and preparation/LCSSA/cleanup match all
  six focused supported cases, with one agreed unsupported case and no errors:
  /tmp/llparse_native_loop_simplify_python.log and
  /tmp/llparse_native_loop_simplify_cleanup_python.log. The composed sequence
  also matches six named loops in LLVM phi-node-simplify.ll, merge-exits.ll and
  2010-12-26-PHIInfiniteLoop.ll: /tmp/llparse_native_loop_simplify_llvm_sample.log.
  Default LCSSA parity remains 4/4: /tmp/llparse_native_loop_simplify_default_regression.log.
  No LLVM binary ran or external checkout changed. Full strength-reduction
  integration and the broad IR objective remain active.

## 2026-10-16 — Countdown composition with prepared and multiple loops

- Reworked native countdown matching around each typed recurrence rather than
  the whole function's block count or entry identity. Existing prepared
  preheaders, computations before a loop, effectful side paths and arbitrary
  exit code are preserved. Branch/switch entry edges can still be split after
  complete pattern checks. Every recurrence is considered; an unsupported loop
  does not prevent another eligible loop from being reduced. The public result
  reports whether any loop changed. Original use/flag/metadata safety checks
  remain in place, and the module is verified at both pass boundaries.
- Added sequential countdowns with live code between/after them. Four new tests
  cover consumption of native prepared preheaders through LCSSA/cleanup,
  multiple eligible loops with preserved outside instruction/operand identities,
  switch entry and effectful bypass/exit code, and mixed supported/unsupported
  loops. The former conservative bypass-side-effect rejection is now a positive
  case. All 65 targeted tests pass: /tmp/llparse_countdown_composition_final_tests.log.
  Formatting, diff checks, example builds and Clippy across all targets pass:
  /tmp/llparse_countdown_composition_build.log and
  /tmp/llparse_countdown_composition_clippy.log.
- Direct Python strength-reduction comparison matches all nine inputs after
  local-name normalization: /tmp/llparse_countdown_composition_python.log.
  Composing native preparation -> LCSSA -> countdown also matches Python's full
  strength-reduction output on those same nine inputs, including sequential
  loops and switch/effectful bypasses: /tmp/llparse_countdown_native_pipeline_python.log.
  Intermediate prepared inputs are in /tmp/llparse_countdown_native_pipeline.
  No LLVM binary ran or external checkout changed. General strength-reduction
  formulas, other native subpass composition and broader IR coverage remain.

## 2026-10-16 — Scaled-address composition with prepared and multiple loops

- Reworked native scaled-address matching around each eligible recurrence,
  reusing dedicated preheaders rather than requiring the function entry and
  three-block function shape. Multiple loops, preheader computations and
  arbitrary surrounding/exit code are supported. Each matching scale changes
  in place; original instruction/result/operand identities and memory facts
  survive. Nonmatching loops remain unchanged and the result reports any change.
- Three new tests/fixtures cover sequential i32/i64 memory loops with live code
  between/after them, mixed supported/unsupported scales, and an escaping load
  through native preparation -> LCSSA -> GEP lowering -> scaled reduction ->
  temporary-PHI cleanup. All 73 targeted tests pass:
  /tmp/llparse_scaled_composition_final_tests.log. Formatting, diff checks,
  example build and Clippy across all targets pass:
  /tmp/llparse_scaled_composition_build.log and
  /tmp/llparse_scaled_composition_clippy.log.
- The scaled-address example accepts --prepare-header with --function to expose
  that composed sequence. Added repeatable --rust-arg forwarding to the strength
  comparison driver. Direct module-wide and per-function comparison each match
  all seven cases (six width/load/store cases plus sequential loops):
  /tmp/llparse_scaled_composition_python.log and
  /tmp/llparse_scaled_composition_per_function.log. Prepared per-function runs
  also match 7/7, including the branching escaping-load case:
  /tmp/llparse_scaled_composition_prepared_python.log. Local names are normalized.
  No LLVM binary ran or external checkout changed. General formula selection,
  unified native pipeline traversal and broader IR coverage remain ongoing.

## 2026-10-16 — Shared natural-loop analysis for native pipeline traversal

- Added Module::loop_info(function), borrowing the module and sharing one CFG
  and value-dominance view with a natural-loop forest. Public Loop/LoopInfo
  queries expose header-based identity, layout-ordered membership, parent/depth,
  innermost membership, outside predecessors, backedge occurrences, strict
  preheaders/latches, exit blocks and dedicated-exit status. Scope/ownership
  errors are explicit. Linked CFG targets/final terminators suffice; ordinary
  operands may remain staged. The module borrow prevents stale live analyses.
- Discovery follows LLVM's dominance-backedge/reverse-traversal rule instead
  of treating SCC nesting as loop nesting. This finds natural self-loops inside
  irreducible regions that the former SCC-header filter could miss. Dead cycles
  are omitted. Parallel occurrences remain distinct for canonical form checks.
  Body layout is sorted from members rather than rescanning every function
  block for every loop; nesting/innermost maps use dominance-header order.
- Native recurrence analysis, loop preparation and LCSSA now consume this shared
  view, removing their repeated SCC discovery and membership/dominance setup.
  Six new tests cover CFG/value-query reuse, canonical forms with parallel
  edges, nested loops under layout changes, a natural subloop in an irreducible
  region and its preparation, staged body operands, dead cycles, empty functions,
  invalid entry edges and foreign/cross-function queries.
- Full Rust tests and doctests pass: 579 passed, zero failed/ignored:
  /tmp/llparse_loop_info_full_tests.log. Formatting, diff checks, example builds
  and Clippy across all targets pass: /tmp/llparse_loop_info_build.log and
  /tmp/llparse_loop_info_clippy.log. Python pipeline comparison remains 12
  matches plus one agreed decline: /tmp/llparse_loop_info_pipeline_comparison.log.
  Countdown comparison remains 9/9, and direct/prepared scaled-address checks
  each remain 7/7: /tmp/llparse_loop_info_countdowns_comparison.log,
  /tmp/llparse_loop_info_scales_comparison.log and
  /tmp/llparse_loop_info_prepared_scales_comparison.log. No LLVM binary ran or
  external checkout changed. Unified pipeline orchestration, general formula
  selection and broader IR coverage remain active work.

## 2026-10-16 — Unified native strength-reduction stage pipeline

- Added run_lsr_stages over innermost natural loops: scalar GEP lowering,
  preparation, LCSSA, scoped countdown/scaled-address rewrites, and temporary-PHI
  cleanup. Reports distinguish reduced/prepared loops and unsupported stages.
  Earlier successful edits survive a later decline; change reports count edits,
  including transient PHIs, rather than net printed differences. Loop-free
  functions remain unchanged. Added native_lsr with --function and --report;
  empty selectors support unnamed definitions like the Python driver.
- Seven new tests cover repeated runs, escaping values, independent countdown
  and scaled-address loops, unsupported preparation/LCSSA, innermost traversal,
  ownership errors, and preparation edits retained across an LCSSA decline.
  All 86 targeted tests pass: /tmp/llparse_native_pipeline_final_tests.log.
  Example build, formatting and Clippy across all targets pass:
  /tmp/llparse_native_pipeline_build.log and
  /tmp/llparse_native_pipeline_clippy.log.
- Focused Python comparison matches 19/19 inputs with local names normalized:
  /tmp/llparse_native_pipeline_python.log. A deterministic 20-file LLVM LSR
  sample checks 27 functions: 3 matches, 20 output mismatches, zero Rust failures,
  and 4 Python errors (recursion depth or unsupported ssp attributes):
  /tmp/llparse_native_pipeline_llvm_sample.log. The probe exposed and fixed
  unnamed-function CLI selection. These results establish a baseline, not full
  strength-reduction parity: general recurrence/formula selection remains.

## 2026-10-16 — Linked call argument attribute queries and immediate constraints

- Added Module::call_argument_has_attribute for call-site plus direct-declaration
  attributes. Queries use enum kinds and linked function identity, exclude
  bundles/destinations, and report invalid indices, non-calls and foreign handles.
  Indirect calls and aliases contribute no inherited attributes.
- Verified call/invoke/callbr operands now obey explicit/inherited immarg:
  scalar integer/boolean/FP literals and scalar zero initializers are accepted;
  dynamic values, undef, poison, vectors and symbolic expressions are rejected.
  Call-site immarg also requires the matching direct declaration attribute.
  Native edits may stage violations; verified parser/printer/module boundaries
  catch them. Based on local LLVM Verifier.cpp's visitCallBase checks and the
  LLVM language reference: https://www.llvm.org/docs/LangRef.html#parameter-attributes.
  Intrinsic registration/name inference and full declaration placement checks
  remain incomplete; this change does not claim complete intrinsic verification.
- Five tests cover inherited/site attributes, indirect calls, scope/kind/index
  errors, literal categories, native edits, roundtrips, invoke/callbr and bundle
  separation. A deterministic sample of 100 positive LLVM Transforms tests
  containing immarg passes verified parse/print/reparse, 100/100:
  /tmp/llparse_call_constraints_corpus.json. Clippy across all targets passes:
  /tmp/llparse_call_constraints_clippy.log.
- Full tests and doctests pass, 591 passed with zero failures/ignored:
  /tmp/llparse_call_constraints_full_tests.log. The final callbr test uses
  inline assembly and checks rejection of a call-site-only immarg; all five
  focused tests pass after that fixture refinement:
  /tmp/llparse_call_constraints_tests.log. Formatting and diff checks pass.

## 2026-10-16 — Musttail contracts and precise direct-call argument queries

- Module verification now enforces LLVM's musttail caller/call-site contract:
  congruent return types, matching varargs/calling convention, fixed prototype
  and ABI-attribute agreement for ordinary conventions, the direct llvm.*
  prototype exception, and tailcc/swifttailcc's relaxed parameters with restricted
  ABI attributes/no varargs. ABI payloads compare independently of source order;
  align matters only with byval/byref. Inline assembly is rejected. Linked
  instruction order requires call -> optional result bitcast -> return of the
  result or undef/poison. Existing stable handles/uses remain unchanged.
- Added Module::called_function, matching LLVM's exact call-site/declaration
  prototype query. Signature-mismatched opaque-pointer calls remain legal but
  do not inherit parameter attributes or receive the intrinsic musttail
  exception. Fixed the prior argument query/immarg verifier accordingly.
  Inherited readnone/readonly/writeonly also respect reading/clobbering bundles;
  explicit call-site promises survive, matching CallBase::paramHasAttr.
- Implementation follows local LLVM lib/IR/Verifier.cpp::verifyMustTailCall,
  include/llvm/IR/InstrTypes.h::getCalledFunction, Function.h::isIntrinsic,
  and lib/IR/Instructions.cpp's argument/bundle queries. No LLVM binary ran or
  external checkout changed. General intrinsic signature/attribute verification
  and the previously documented broader IR gaps remain active work.
- Five new musttail tests and two additional argument-query tests exercise
  positive/negative sequences, native edits, ABI payloads, calling conventions,
  varargs, opaque-pointer signature mismatches and operand bundles. All 138
  focused tests pass: /tmp/llparse_musttail_tests.log. A deterministic 100-file
  positive LLVM sample containing musttail has 95 stable verified roundtrips:
  /tmp/llparse_musttail_final_corpus.json. The five failures are legacy Bitcode
  compatibility inputs (3.9/4.0/5.0/6.0 unknown attributes, 3.7 indirect-symbol
  target syntax); none reports a musttail verification failure.
- Final full tests/doctests pass, 598 passed with zero failures/ignored:
  /tmp/llparse_musttail_final_full_tests.log. Formatting, diff checks, example
  build and Clippy across all targets pass: /tmp/llparse_musttail_final_build.log
  and /tmp/llparse_musttail_final_clippy.log. The four attribute failures are
  legacy hhvmcc/hhvm_ccc calling-convention spellings; the 3.7 failure is the
  old alias syntax combining pointee type and target without a comma.

## 2026-10-16 — Legacy symbol syntax upgrades into linked IR

- Added hhvmcc/hhvm_ccc as the canonical names for convention IDs 81/82,
  matching local LLVM CallingConv.h/LLParser.cpp/AsmWriter.cpp. Numeric compact
  and spaced forms share identity on functions and calls, including musttail.
  Keyword-prefix lookalikes are still rejected.
- The primary reader now accepts old alias syntax such as alias i32* @target.
  It reads the typed pointer before upgrading it, stores the pointee as the
  aliasee value type, and resolves the target through the ordinary linked
  operand path. Address spaces, function/pointer-valued pointees, constant
  expressions, forward references and trailing properties survive. Printing
  emits modern explicit value-type/target syntax. Opaque-pointer aliases still
  require the comma/value-type form; invalid legacy targets and mismatched
  address spaces fail. Modern aliases retain the same representation.
- Four new tests cover numeric convention identity, token boundaries, alias
  value types, stable target slots and reverse uses under native RAUW,
  constant-expression targets, properties, canonical roundtrips and malformed
  input. All 148 targeted tests pass across legacy symbols, token boundaries,
  value graph, byte properties, type identity and names:
  /tmp/llparse_legacy_symbols_final_tests.log. Formatting, diff checks, example
  build and Clippy across all targets pass: /tmp/llparse_legacy_symbols_build.log
  and /tmp/llparse_legacy_symbols_clippy.log.
- Replaying the exact prior musttail corpus improves verified stable roundtrips
  from 95/100 to 100/100: /tmp/llparse_legacy_symbols_corpus.json. This resolves
  all five observed legacy Bitcode compatibility failures (3.7, 3.9, 4.0, 5.0,
  6.0), rather than omitting those inputs. No LLVM binary ran or external
  checkout changed. Complete LLVM IR coverage remains active work.

## 2026-10-16 — Dominance frontiers and pruned SSA PHI placement queries

- Added DominanceInfo::dominance_frontier and iterated_dominance_frontier.
  Both use linked BlockIds and return unique blocks in function layout order.
  Unreachable definitions/predecessors do not contribute; loops can require a
  PHI in a defining block itself. Optional live-on-entry sets prune results and
  propagation. All inputs are ownership/scope checked, including unused live-in
  blocks and empty seed sets; duplicate inputs are accepted as sets.
- Single frontiers walk dominator subtrees iteratively. Iterated frontiers use
  the depth-priority traversal from local LLVM's
  include/llvm/Support/GenericIteratedDominanceFrontier.h, avoiding construction
  of full frontier tables. DominanceInfo now caches CFG successors and reuses
  them for edge-availability queries as well. The module borrow prevents stale
  analyses after mutation. These queries plan PHI sites; general SSA value
  reconstruction and broader native LCSSA support remain future work.
- Five new tests cover loops/merges, liveness pruning, duplicate/parallel edges,
  layout changes, empty functions and ownership errors. An independent oracle
  computes dominance by removing blocks and checking reachability over all
  512 edge relations among three body blocks after a fixed branching entry:
  2,048 single-frontier checks and 40,960 definition/live-in IDF comparisons.
  Another test uses placement results to insert a native PHI, repair a return,
  verify use links and roundtrip the transformed graph.
- All 33 targeted tests pass across frontiers, value dominance, LoopInfo,
  native LCSSA and the native LSR pipeline: /tmp/llparse_frontiers_final_tests.log.
  Formatting, diff checks and Clippy across all targets pass:
  /tmp/llparse_frontiers_clippy.log. No LLVM binary ran or external checkout
  changed. Complete LLVM IR coverage and transformation usability remain active.

## 2026-10-16 — SSA reconstruction from end-of-block definitions

- Added Module::repair_ssa_uses(function, ty, definitions, uses), operating on
  linked value/block/operand identities. Ordinary uses read incoming values;
  PHI value uses read predecessor outgoing values, matching LLVM
  SSAUpdater::RewriteUse's treatment of local end definitions. The immutable
  planner computes liveness, pruned IDF placement, dominator-tree renaming and
  trivial PHI equations before materialization. Missing paths use undef, as in
  local LLVM SSAUpdater.cpp; explicit undef definitions share that same plan
  value. Existing handles survive and parallel edges retain separate pairs.
- The input may have broken SSA at selected uses. Definitions are checked for
  type/function scope and availability on outgoing edges; conflicting values
  registered for one block report InvalidSsaDefinition. Invoke results may be
  registered in dominated normal destinations, but cannot be treated as values
  available on the unwind edge. Token/metadata types and non-instruction/CFG
  label targets are excluded. Post-definition local uses can be assigned
  directly with existing setters. Unrelated staged IR still needs verification.
- Materialization checks selected instruction contracts and musttail neighbors,
  catching constant-only operands and immarg/musttail violations. A bounded
  transaction snapshot restores arenas, block items, literal interning, operand
  links, exact reverse-use ordering and formatting hints on failure. New PHIs
  are unnamed and returned in function layout order; no-op repairs preserve
  active use-order directives. No external checkout changed or LLVM binary ran.
- Ten integration tests cover broken diamond SSA, loops, existing/parallel PHI
  uses, undefined paths, trivial equations, pointer/FP/vector/aggregate values,
  invoke availability, invalid input, call contracts and no-op hints. Generated
  tests check repaired uses along CFG walks through 64 cyclic/merging graphs
  and verify/roundtrip each result. A separate internal test checks exact arena,
  cache, use-order and hint restoration after a late failure, both with a new
  and a preexisting undef constant. The generic native LCSSA planner has not yet
  been expanded to use this helper for downstream merges.
- Full tests and doctests pass, 618 passed with zero failures/ignored:
  /tmp/llparse_ssa_repair_final_full_tests.log. Formatting, diff checks and
  Clippy across all targets pass: /tmp/llparse_ssa_repair_final_clippy.log.
  The focused SSA checks also pass independently:
  /tmp/llparse_ssa_repair_final_targeted_tests.log. Complete LLVM IR coverage
  and transformation usability remain active work.

## 2026-10-16 — Native LCSSA downstream reconstruction and form verification

- Expanded form_lcssa to construct exit boundaries and invoke native SSA repair
  for downstream merges/cycles and outside inputs of non-dedicated exit PHIs.
  Existing instruction/result/operand identities and CFG links survive. The
  direct dedicated-exit path retains Python-compatible output; exit-local uses
  explicitly read the new boundary rather than an end-definition input. All
  boundary/reconstruction PHIs are returned as cleanup candidates. Unavailable
  unrelated exits are skipped; invoke loop-edge availability is checked.
- Added borrowed LoopInfo::is_lcssa_form with scope checks, incoming-edge PHI
  semantics and unreachable-use exclusion. Tokens are ignored, following LLVM
  LoopInfo.cpp/isLCSSAForm's default IgnoreTokens convention; they cannot be
  merged through PHIs. The pass now verifies this postcondition in addition to
  ordinary SSA, reporting InvalidLcssa on a failed closure check. It closes the
  selected loop without recursively closing new values in other loops.
- Seven new tests cover ordinary downstream merges, early exit uses, parallel
  pairs, non-dedicated and dead predecessor inputs, cycles, conditional values,
  invoke results, tokens and form-query ownership. Tests check actual closure
  and roundtrips, idempotence before cleanup and cleanup of temporary merges.
  Pipeline tests now expect prepared/reconstructed outcomes for these cases and
  count transient edits on repeated construction/cleanup. All 44 focused tests
  pass: /tmp/llparse_lcssa_general_final_tests.log.
- Comparison driver --allow-extensions reports native success on Python-declined
  cases separately. Prepared focused cases and their cleanup each have 6
  matches, 1 agreed preparation decline and 1 native extension, no errors or
  mismatches: /tmp/llparse_lcssa_general_python.log and
  /tmp/llparse_lcssa_general_cleanup_python.log. Direct parallel-edge LCSSA
  matches 1/1: /tmp/llparse_lcssa_general_parallel_direct.log. Preparation retains
  the previously documented LLVM edge-occurrence rules that differ from Python.
- A reproducible 20-file LLVM LCSSA sample checks 41 named-loop cases:
  38 matches, 2 native extensions, 1 reference mismatch, zero errors:
  /tmp/llparse_lcssa_general_llvm_sample.log. After cleanup it has 39 matches,
  2 extensions and no mismatches/errors:
  /tmp/llparse_lcssa_general_llvm_cleanup_sample.log. Paths are recorded in
  /tmp/llparse_lcssa_general_llvm_selection.json. Every successful native LCSSA
  run checks the selected loop's actual closure before optional cleanup.
- Two Python gaps are confirmed independently: it leaves a next-value use on
  an outside predecessor edge unclosed in a non-dedicated exit
  (/tmp/llparse_lcssa_python_closure_check.log and
  /tmp/llparse_lcssa_general_non_dedicated_reference.log), and inserts an illegal
  phi token for LLVM's mixed-catch.ll. The latter input explicitly checks that
  catch2 has no PHI; Rust follows that check and local LLVM's token convention.
  Native output keeps dead predecessor inputs unchanged, preserving this
  project's unreachable-use policy. No LLVM binary ran or external checkout
  changed. Formatting, example builds, Python script compilation and Clippy
  pass: /tmp/llparse_lcssa_general_build.log and
  /tmp/llparse_lcssa_general_final_clippy.log.
- Full Rust tests and doctests pass, 625 passed with zero failures/ignored:
  /tmp/llparse_lcssa_general_full_tests.log. Complete LLVM IR coverage and
  transformation usability remain active work.

## 2026-10-16 — Cleanup of mutually dependent temporary PHIs

- Extended native remove_trivial_phis to collapse selected PHI components with
  exactly one distinct external input, including cyclic LCSSA exit boundaries.
  Uses the existing iterative graph SCC/DFS utilities; processes dependencies
  first and re-reads current operands after upstream replacements. The ordinary
  single-PHI worklist revisits affected selected users after component removal.
  All ordinary/metadata/debug links use Module replacements and group erasure;
  unselected instruction and operand identities survive. Components with no
  external input or distinct inputs are not collapsed as a group; existing
  individual trivial folds can still simplify them. Empty/all-self PHIs remain.
- Six additional tests exercise uniform cycles, distinct and source-free cycles,
  partial selections, metadata uses, dependent components in either candidate
  order, stable unselected users and operand handles, and rings of 2/3/8/31/64
  values. An end-to-end LCSSA case has mutually reachable non-dedicated exits:
  verifies actual loop closure before cleanup and returns exactly to the
  original printed module afterward. All 44 focused cleanup, LCSSA, native
  pipeline and SSA repair tests pass:
  /tmp/llparse_phi_scc_final_targeted.log.
- Rebuilt form_lcssa and repeated the previous 20-file LLVM cleanup comparison:
  39 matches, 2 native extensions, zero mismatches/errors:
  /tmp/llparse_phi_scc_python_sample.log. This confirms compatibility on that
  sample; it does not imply complete LLVM coverage. Example build, formatting,
  diff checks and Clippy across all targets pass:
  /tmp/llparse_phi_scc_build.log and /tmp/llparse_phi_scc_final_clippy.log.
- Python reference issues now have a persistent index and a verified reproduction
  script in doc/python_bugs.md (committed separately as 6c03788). General LLVM
  IR coverage and transformation usability remain active work.

## 2026-10-16 — Built-in operand bundle identities and contracts

- A fresh annotated LLVM Assembler/Transforms sample roundtrips 250/250 before
  this chunk, with independently replayable paths and outcomes:
  /tmp/llparse_ir_gap_probe.json. Auditing LLVM's CallBase verifier then exposed
  missing built-in bundle contracts in the native model.
- Added OperandBundleKind for LLVMContext's ten built-in tags, with byte-tag
  classification and enumeration, OperandBundle::new and OperandBundle::kind.
  Extension tags remain arbitrary bytes, including repeated and non-UTF-8
  names. Native memory-effect and call-argument attribute queries now use the
  enum, retaining their previous conservative handling of extension bundles.
- Completed module verification checks built-in singleton counts, funclet pad
  identity, CFGuard cardinality, literal i32 authentication/KCFI keys, the i64
  authentication discriminator and restriction to non-direct callee identity,
  preallocated setup provenance, convergence control token provenance, and
  Objective-C attached-call function identity plus pointer/noreturn result
  rules. Implementation checked against local LLVM Verifier.cpp and
  ConvergenceVerifier.cpp. Staged edits remain possible; verified parse/print
  reject invalid intermediate states, as with immarg and musttail. Convergence
  region/nesting and complete intrinsic schemas are still unfinished.
- Seven new tests check valid/invalid contracts, duplicate known vs unknown
  bundles, byte tags, literal vs dynamic keys, matching vs mismatching direct
  prototypes, EH/setup/convergence producers, all four accepted ObjC helper
  symbols, inline/inherited/group noreturn, and native mutation followed by
  verified-printer rejection and repair. Together with call-argument, memory
  and control-effect tests, all 27 focused tests pass:
  /tmp/llparse_bundle_final_targeted.log.
- A focused LLVM Transforms/CodeGen sample containing built-in bundles has
  98/100 verified stable roundtrips: /tmp/llparse_bundle_corpus.json. One raw
  input is wineh-noret-cleanup.ll, a template requiring the RUN-line sed step;
  materialized Cxx and Seh variants both roundtrip successfully. The other,
  windows-seh-EHa-RegisterLiveness.ll, is XFAIL and applies allocsize(0) to the
  void zero-argument llvm.seh.scope.begin declaration. Its InvalidAttribute
  rejection is separate from the new bundle checks. Neither is evidence of a
  regression or reason to weaken validation. Example build, formatting, diff
  checks and Clippy across all targets pass:
  /tmp/llparse_bundle_build.log and /tmp/llparse_bundle_final_clippy.log.
- Full tests and doctests pass, 638 passed with zero failures/ignored:
  /tmp/llparse_bundle_full_tests.log. The final explicit preallocation-token
  guard and its regression also pass the 27 focused tests and final Clippy
  checks recorded above. LLVM IR expressiveness and usability remain active
  work; these gates do not establish complete LLVM coverage.

## 2026-10-16 — Borrowed cycle analysis for irreducible control flow

- Added Module::cycle_info and native Cycle/CycleInfo views. LLVM's convergence
  verifier requires a cycle forest including irreducible regions; natural-loop
  analysis and the older generic Python-style decomposition are not substitutes
  for LLVM's DFS header rules. The new analysis follows local LLVM's
  GenericCycleImpl.h: reverse-successor DFS, bottom-up backedge discovery,
  absorption of complete child cycles, original innermost membership and cached
  current outermost membership. Traversal and depth assignment are iterative.
- Exposes header lookup, innermost membership, parent/child headers, one-based
  depth, roots, all member blocks, distinct entries and reducibility. Enumerated
  cycles/blocks/children follow function layout, while entries retain the chosen
  header first. Irreducible headers depend on DFS order and need not dominate
  their regions. Dead cycles are omitted; dead outside predecessors still add
  entries to reachable cycles, matching LLVM's construction. Parallel edges do
  not duplicate entries. Module/function scope and invalid entry predecessors
  are checked. Declarations have an empty forest. A borrowed CFG is available;
  the immutable module borrow requires rebuilding after edits.
- Seven new tests cover reducible nesting, irreducible nesting in both DFS
  orientations, parallel edges and dead inputs, empty/scope/invalid-entry cases,
  CFG edits with stable block handles and rebuilding, and 256 nested levels.
  Generated checks compare all 512 three-node graphs plus 128 six-node graphs
  against an independent transitive-closure SCC oracle with recursive header
  removal. They also independently check entries, parent containment, child
  links and innermost membership paths. Together with existing CFG, natural
  loop and dominance-frontier tests, all 21 focused tests pass:
  /tmp/llparse_cycles_final_targeted.log.
- Formatting, diff checks and Clippy across all targets pass:
  /tmp/llparse_cycles_final_clippy.log. This adds an analysis without changing
  parser/printer or existing transformation behavior. It supplies the cycle
  model needed for subsequent convergence region validation; that validation
  and complete LLVM IR coverage remain unfinished.

## 2026-10-16 — Convergence regions, loop hearts and linked call queries

- Added ConvergenceControlKind and Module queries for control intrinsic identity,
  linked token producers and convergent instruction promises. Ordinary SSA names
  are irrelevant. Control identity follows direct matching-prototype function
  identity; convergent function attributes instead follow LLVM's separate
  hasFnAttrOnCalledFunction rules, including prototype mismatches and exactly one
  constant bitcast. Aliases/indirect targets contribute only call-site promises.
  The three control intrinsics carry implicit convergence even when omitted from
  declarations; broader intrinsic defaults/schemas remain unfinished.
- Completed module verification checks entry/anchor/loop placement and token
  requirements, token-return/no-argument/non-variadic control-call signatures,
  and controlled vs uncontrolled convergence consistency, including dead blocks.
  Reachable region checking uses reverse-postorder token stacks, join
  intersection, dominance and the borrowed native CycleInfo. Outer-token uses
  entering cycles require a unique loop heart at the reducible header of the
  outermost cycle still excluding the definition. Irreducible entries, closed
  inner regions and multiple hearts fail with InvalidConvergence. Unreachable
  uses skip region checks, matching local LLVM GenericConvergenceVerifierImpl.h.
- Shared control-attribute lookup also fixes attached-call noreturn inheritance
  through a mismatching prototype or a constant bitcast. The existing parameter
  attribute/prototype rules remain distinct. Local bundle validation now shares
  control identity rather than keeping another intrinsic-name list.
- Ten new tests cover placement, call promises, implicit control attributes,
  inherited groups/bitcasts/prototype mismatches, path-sensitive joins, nested
  and irreducible cycles, dead uses, linked identities and native token/attribute
  edits followed by rejection and repair. An independent token-stack oracle
  checks all 81 four-use sequences over three token definitions. Together with
  bundle, control-effect and cycle tests, all 30 focused tests pass:
  /tmp/llparse_convergence_final_targeted.log.
- Added scripts/probe_llvm_convergence.py, checking LLVM's three assembler,
  bitcode and AMDGPU success fixtures and the 19 negative functions separately.
  It requires a semantic rejection, not a crash/timeout/syntax failure, and
  writes source/case outcomes to JSON. All 22 checks pass with the final example:
  /tmp/llparse_convergence_final_llvm_cases.json. The separate annotated positive
  corpus selection has 4/4 stable roundtrips:
  /tmp/llparse_convergence_corpus.json. No LLVM executable ran or external
  checkout changed. Example build, Python compilation, formatting, diff checks
  and final Clippy across all targets pass:
  /tmp/llparse_convergence_final_build.log and
  /tmp/llparse_convergence_final_clippy.log.
- Full Rust tests and doctests pass, 655 passed with zero failures/ignored:
  /tmp/llparse_convergence_full_tests.log. General LLVM IR coverage, intrinsic
  defaults and schema validation remain active work; this chunk establishes
  the convergence static rules for the represented control/attribute model.

## 2026-10-16 — Preserve inferred intrinsic function prototypes

- Fixed implicit intrinsic declarations to use the normalized call-site function
  type, preserving fixed parameters and the variadic bit. Calls with different
  trailing argument counts/types now share one declaration rather than gaining
  spurious overload names or making their trailing values formal parameters.
  Equivalent explicit/inferred fixed prototypes and normalized aliases also
  share identity. Inferred declarations retain default C convention, following
  LLVM LLParser.cpp's Function::Create; each call keeps its own convention.
  Python comparison independently exposed the previous convention mismatch.
- Native called_function now recognizes inferred stackmap/patchpoint varargs and
  musttail forwarding correctly. The private implicit-function builder accepts
  the actual variadic bit. Implicit invokes preserve their ordinary arguments
  and both CFG destinations while using the correct declaration prototype.
- Overload shorthand retains its existing Python-compatible extension behavior
  where unambiguous. Reusing a generated canonical symbol checks its function
  return/parameter/variadic types and address space; conflicting declarations or
  non-function globals fail explicitly, even in unverified parsing. This avoids
  silently inventing one function identity for distinct inferred prototypes.
- Eight new tests cover actual stackmap/patchpoint prototypes with aliases and
  differing tails, zero-fixed varargs, explicit/inferred fixed prototypes,
  invokes, canonical declaration reuse/collision, musttail forwarding and
  independent calling conventions. All 170 focused primary/legacy parser,
  value-graph, argument-constraint, alias and convergence tests pass:
  /tmp/llparse_implicit_final_targeted.log.
- Confirmed and recorded Python extension bug PY-005 in doc/python_bugs.md:
  two overload prototypes with the same result suffix silently reuse the first
  declaration. The document's reproducer was executed against the recorded
  Python revision. It explicitly distinguishes extension behavior from standard
  LLVM's consistent unresolved-name prototype requirement; no downstream
  miscompile is claimed. The variadic and convention fixes themselves follow
  Python's correct output.
- Python roundtrip comparison checks 16 files: 12 matches, zero text mismatches,
  four original parser-fixture rejections:
  /tmp/llparse_implicit_final_python.log. The rejected fixtures cover debug
  use-list permutations with the wrong ordinary-use count, a catchswitch after
  a catchpad in the same block, unknown bare attribute keywords, and a global
  blockaddress of an entry block. These are independent semantic/extension
  differences; the new stackmap/patchpoint fixture and calling-convention case
  both match Python. Final example build, formatting, diff checks and Clippy
  across all targets pass: /tmp/llparse_implicit_final_build.log and
  /tmp/llparse_implicit_final_clippy.log. Complete intrinsic schemas, defaults
  and mangling remain unfinished, and the broader IR goal stays active.

## 2026-10-16 — Atomic signature and bundle edits for call terminators

- Added Module::set_call_properties_and_operands for call/invoke/callbr. The
  supplied values contain callee, ordinary arguments and bundle inputs only;
  existing CFG destinations retain their values, order and operand handles.
  Properties and inputs validate together, allowing argument type/count and
  bundle changes without rebuilding a terminator or exposing an invalid
  intermediate call signature. Instruction/result identity and type, parent,
  position, names, metadata and result users stay intact. Metadata facts and
  semantic validity remain the caller's responsibility, matching specialized
  property/input setters rather than generic opcode replacement policy.
- Callee and argument slots survive by argument position, bundle inputs by
  bundle/input position, and destination slots survive input-prefix resizing.
  Fresh roles append slots; removed roles retire slots without recycling. The
  shared replacement transaction now accepts an explicit surviving-slot plan;
  generic instruction/PHI rewrite callers retain their positional policy.
  Final local types/scopes, call flags, groups/type annotations, immarg/musttail
  and built-in bundles are checked before commit. Dominance, convergence regions
  and CFG/EH remain final module gates. No-ops preserve use hints; real edits
  invalidate directives conservatively. Rejected edits restore all state.
- Five integration tests exercise invoke growth/shrink/regrowth with stable
  normal/unwind slots, PHI/result links, metadata and ordinary/bundle slots;
  callbr assembly/prototype changes with stable indirect-edge slots/results;
  no-op hint preservation and real-edit invalidation; built-in/attribute/type
  failures and foreign/cross-function/non-call inputs. An internal regression
  checks exact operand-arena and reverse-use restoration, including late
  failure after both growth and removal of role slots. Tests roundtrip verified
  outputs and check indices after success and rejected invoke rewrites.
- All 38 focused library, call-edit, generic rewrite, PHI edit, native pipeline
  and SSA-repair tests pass: /tmp/llparse_call_edits_final_targeted.log.
  Formatting, diff checks and Clippy across all targets pass:
  /tmp/llparse_call_edits_clippy.log. Nix reported ignored evaluation-cache lock
  contention during concurrent startup, then successfully ran the checks; the
  flake did not need changes. General LLVM IR and transformation coverage
  remain active work.

## 2026-10-16 — Checked function parameter removal, ordering and metadata edits

- Added set_function_parameters for selecting/reordering existing argument
  values and changing variadicness. Surviving handles/types/names/uses and
  parameter attributes retain identity; Argument indices change with the ordered
  signature. Omitted arguments require no ordinary/metadata/debug uses and are
  retired with their names removed. Returns old-index to optional new-index for
  caller repair. Function value, return type, body and remaining properties
  remain intact. An end-to-end unused-parameter test repairs the caller using
  the new atomic call editor, retaining body/result/operand identities.
- Allocsize indices follow argument identity; removing a referenced parameter
  drops the attribute. Changed shared groups are copied for only this function;
  unchanged groups and all other users stay intact, including repeated group
  references. Group copies preserve ordered attributes and group positions.
  Multi-parameter/position/type constraints preflight before any mutation.
  Planned fresh group numbers avoid collisions with existing/reserved numbers.
  No-ops preserve hints; real edits invalidate directives conservatively.
- Added set_function_metadata with ordered full-list replacement, repeated
  function metadata kinds, scope/ownership checks, failure preservation and no-op
  hint retention. Parameter editing preserves metadata; callers can explicitly
  repair ABI-dependent attachments. Opaque-pointer call verification does not
  prove ABI compatibility after signature changes, so caller repair is explicit.
- Eight integration tests cover unused removal and caller repair, live argument
  reordering with attributes/metadata uses, allocsize remapping/drop and shared
  group isolation, debug/metadata-use protection and RAUW before removal,
  no-op/variadic/empty signatures, ownership/list errors, repeated function !type
  kinds/scope checks, and unnamed slot renumbering through linked users. An
  internal test proves a late inalloca position failure does not allocate planned
  group copies or change arenas, tags, lists, group maps or printed output.
- All 46 focused library, parameter, metadata, call edit/constraint and signature
  attribute tests pass: /tmp/llparse_parameter_edits_targeted.log. Formatting,
  diff checks and Clippy across all targets pass:
  /tmp/llparse_parameter_edits_clippy.log. Existing complete LLVM IR and
  transformation usability goals remain active; function/call ABI semantics and
  signature-dependent metadata still require pass-specific proofs/repair.

## 2026-10-16 — Scalar constant materialization and source attribute completion

- Replayed a deterministic sample of 250 benchmark files and swept 216 annotated
  positive LLVM Assembler fixtures. The benchmark sample passed initially; the
  Assembler sweep found two valid source gaps: constructor expressions at immarg
  arguments and missing attribute-group definitions. Both now pass, giving
  250/250 benchmark and 216/216 Assembler verified stable Rust roundtrips. Reports:
  /tmp/llparse_constructor_bench.json and /tmp/llparse_constructor_assembler.json.
- Added materialize_scalar_constant for explicit, non-replacing native scalar
  normalization. It reuses the memoized integer folder, including constructor
  undef/poison refinements, and materializes scalar integer-to-floating bitcasts
  while preserving raw bits across half, bfloat, float, double, x86_fp80 and
  fp128. Nonzero PPC double-double reinterpretation remains target dependent;
  zero and same-type identities are supported. Native original handles, operands,
  users and use-order hints survive; callers choose replacements explicitly.
- Added transactional materialize_call_immediates for only declared immarg slots
  of matching direct calls. Unrelated arguments, bundle inputs and CFG slots
  remain linked to their original values. Unsupported/symbolic/dynamic/undef/
  poison inputs remain for the strict verifier to reject. A failed preflight
  keeps arenas, caches, reciprocal links, use ordering and hints unchanged.
- Parsing materializes supported scalar constructors recursively in globals,
  instruction operands, metadata and use-list targets. It retires only unused
  composite construction temporaries inside its fresh context, avoiding phantom
  uses from expressions LLVM would already have folded. Native builders retain
  their context-owned graphs. All source use-list targets resolve before any
  permutation is applied, so constructing a later target cannot discard an
  earlier directive or hide a malformed permutation.
- Missing source attribute groups resolve to empty groups at reader completion,
  following LLParser::validateEndOfModule. Printing omits empty group references
  and definitions. Handles remain available for later explicit definition, which
  emits a definition and activates existing references. Native forward groups
  remain unresolved and complete-module verification rejects them.
- Eleven integration regressions cover scalar literals, raw floating bits,
  retained native nodes/slots, hints, strict immarg failures, real/missing/late
  groups, invoke/callbr references, nested/global/metadata folds and use-list
  targets/counts. Existing edit tests now construct expression nodes explicitly
  through native builders instead of relying on the parser retaining foldable
  spelling; their cycle/type/dependent-user and rollback checks remain intact.
- Compared both original failing Assembler files with Python llparse: both parse
  in both implementations, with two canonicalization differences (Python keeps
  expression spelling and missing group references). These are not new confirmed
  Python bugs; doc/python_bugs.md remains the record for actual reference bugs.
  Comparison: /tmp/llparse_constructor_python.log. Python checkout HEAD is
  25e56113b6db2ba06884855ef1eb7b9d163d6f68; LLVM checkout HEAD is
  096d061c1c2f91edef7186bd8b61067020f49898. LLVM source references are
  lib/AsmParser/LLParser.cpp and lib/IR/ConstantFold.cpp; no LLVM executables were
  needed. Complete floating, pointer and vector constructor normalization and
  broader LLVM IR usability remain ongoing work.
- Final Nix checks: all 689 tests across 106 targets pass
  (/tmp/llparse_constructor_final_full.log); formatting, diff checks and
  Clippy across all targets with warnings denied pass
  (/tmp/llparse_constructor_final_clippy.log). The initial suite exposed old
  expression-shape expectations; those tests were updated and the complete
  final suite was rerun successfully.

## 2026-10-16 — Uniform borrowed value and operand traversal

- Added Module::values and Module::operands for allocation-free borrowed traversal
  of live arena entries, including otherwise unused context-owned constants,
  metadata wrappers and unfilled operand slots. Tombstones are skipped. Both
  are double-ended/fused iterators in allocation order, independent of program
  layout. Passes can collect stable handles into worklists before mutation.
- Added value_operand_owner to expose a value's User-like role, value_operands
  for ordered inputs or an empty leaf iterator, and owner_operands covering all
  eight owner kinds. Void instructions, metadata and debug records need no
  synthetic result values. Functions expose prefix/prologue/personality inputs;
  block/function contents remain container edges. Metadata fields expose only
  typed LLVM value inputs with their original sparse indices. MetadataId
  references and attachments retain their separate representation.
- Owner traversal borrows existing slices/fields through a private iterator enum,
  avoiding per-owner allocations or a duplicate ownership table. It includes
  unfilled declared slots, rejects foreign/erased handles, distinguishes real
  Constant owners from fabricated tags, and reports unresolved metadata rather
  than presenting it as a leaf. Reserved metadata slots become owner inputs
  when their fields are installed. Queries do not mutate links, hints or text.
- Seven integration tests cover every live link and owner kind, reverse and
  mixed-ended/fused iteration, sparse metadata fields, leaf/container semantics,
  void calls and inline assembly, staged metadata completion, tombstones and
  ownership errors. A call-growth regression distinguishes owner role order
  from arena allocation order. A native constant-folding transformation collects
  arena handles, materializes results, rewrites users and verifies the completed
  module while retaining unused original constants.
- Added a compiled public traversal example and documented the API contracts in
  doc/llvm_ir_model.md. Focused library, traversal, reverse-use, constructor,
  call-edit and value-graph tests pass (159 tests):
  /tmp/llparse_traversal_targeted.log. Both documentation examples pass:
  /tmp/llparse_traversal_docs.log. The final traversal test also checks that
  completing a staged metadata input restores full module verification:
  /tmp/llparse_traversal_final.log.
- Formatting and diff checks pass. Clippy across all targets with warnings
  denied passes: /tmp/llparse_traversal_clippy.log. Concurrent Nix startup
  reported ignored evaluation-cache contention and then completed successfully.
  This slice adds read-only traversal APIs; existing parser/printer and editing
  semantics remain covered by the focused checks above. Broader LLVM coverage
  and transformation usability remain active work.

## 2026-10-16 — Checked constant erasure and dead constant-user cleanup

- Added erase_constant and erase_constants for explicit retirement of selected
  constant values and owned input slots. A selected graph may refer internally
  to other selected nodes, but any outside user blocks the entire edit. All
  handle, owner/index and reciprocal-use checks precede mutation. Duplicate IDs
  are ignored, staged unfilled inputs may be torn down, and input dependencies
  outside the selected set survive. Handles become tombstones and names are
  removed; empty edits and failures preserve caches, links, order and use hints.
- Literal erasure removes its cache representation. Review found that forward
  type-alias binding can leave equivalent literals with distinct stable handles:
  erasing a non-representative preserves the existing cache, and erasing its
  representative selects the first surviving equivalent in allocation order.
  With no survivor, later interning allocates a fresh handle. Composite-only
  erasure requires no arena scan for this fallback. Batched reverse-use checks
  and filtering group repeated inputs rather than scanning per operand.
- Added iterative remove_dead_constant_users for the transitive constant-user
  graph of any value, including block labels. Outside executable/symbol/metadata/
  debug users pin their graphs; liveness propagates through shared dependencies.
  The queried root, unrelated constants and outside input dependencies survive.
  No metadata salvage/replacement is implicit. Removing otherwise unused
  blockaddress graphs now allows the caller to perform checked block erasure.
- Parser construction-temporary cleanup reuses the checked teardown while
  preserving its policy of retaining operand-free interned literals. Nine
  integration tests cover selected groups, all main literal families and empty
  composites, cache re-interning and alias duplicates, failures/no-ops/hints,
  shared live/dead users, metadata wrappers, block deletion, staged inputs,
  repeated 1024-input aggregates and a 512-node user chain. An internal test
  injects late missing/duplicate reciprocal uses and checks complete rollback
  for both APIs, including a selected cached literal before the broken node.
- The full Nix suite passed 705 tests across 108 targets:
  /tmp/llparse_constant_erasure_full.log. After the cache/alias edge-case fix,
  final library, erasure, alias and constructor checks passed all 31 tests:
  /tmp/llparse_constant_erasure_final_targeted.log. Final Clippy across all targets
  with warnings denied passes: /tmp/llparse_constant_erasure_final_clippy.log.
- A new deterministic LLVM Transforms sample passed 350/350 before and after
  parser integration; the final replay is /tmp/llparse_constant_erasure_transforms.json.
  A separate Bitcode/Verifier/Other sample passed 334/350:
  /tmp/llparse_ir_next_audit.json. Most failures are historical .ll descriptions
  of prebuilt .bc inputs, including obsolete grammar and a duplicate function.
  Two actual text-reader fixtures expose pending intrinsic upgrades:
  Bitcode/amdgcn-atomic.ll and Bitcode/upgrade-memory-intrinsics.ll. Both roundtrip
  in native unverified mode and parse in Python, but verified Rust rejects the
  obsolete forms. LLVM's LLParser::validateEndOfModule calls
  UpgradeCallsToIntrinsic before verification; that compatibility conversion is
  still missing here. Python comparison: /tmp/llparse_ir_legacy_upgrade_python.log.
  These are Rust compatibility gaps, not newly confirmed Python bugs. The LLVM
  constructor opcode review matches current Constants.cpp/LLParser.cpp supported
  sets; obsolete select/zext/etc. expressions in .bc reference sources are not
  evidence for adding invalid modern constant-expression nodes. General LLVM
  IR coverage, compatibility conversion and pass usability remain active work.

## 2026-10-16 — Checked function-declaration retirement

- The memory-intrinsic upgrade needs to replace obsolete declarations with
  canonical overloads, including reusing an existing canonical symbol. Added
  erase_function_declaration and erase_function_declarations as the native
  lifecycle prerequisite. Definitions, including staged definitions without
  blocks, are rejected. Function-data references inside a selected declaration
  set can be removed together; all outside function/argument uses prevent the
  edit. Context metadata wrappers scoped to a selected function also pin it,
  even without operand uses. Callers repair or retire these explicitly.
- Converted the function arena to optional slots, matching block/instruction
  tombstones. Public lookup rejects retired IDs and iteration skips them without
  renumbering surviving IDs. Removed function/argument values and owned input
  slots are retired, symbol/debug names are removed and available for reuse,
  and module items are removed. Metadata nodes, attribute groups, constants and
  other symbols retain their separate context ownership.
- Checks of names, argument ownership, input slots and reciprocal reverse uses
  precede every mutation. Failure/empty sets preserve all state; repeated IDs
  count once. Grouped input disconnection preserves surviving use order. Actual
  edits discard use-list hints, and directives scoped to retired declarations
  lose their scope and are discarded even if their target was still pending.
- Testing exposed an existing tombstone issue: erased values' unresolved type
  annotations still blocked type binding and verification. Both now skip erased
  values. Live staged values still require definitions; deleting a declaration
  does not hide unrelated unresolved types or delete separately owned metadata.
- Seven integration tests cover lookup/iteration/name reuse and argument
  retirement, call retargeting and orphaned constant cleanup, closed prefix-data
  cycles, failure preservation, metadata argument users and scope-only pins,
  pending hints, staged unfilled inputs and unresolved-type cleanup. The call
  replacement case also builds a CFG and runs native DCE with a hole in the
  function arena. An internal test injects late missing/duplicate input reverse
  uses and checks that earlier symbols, arenas, namespace indices and pending
  hint state remain untouched on failure.
- Focused declaration, constant, parameter and block erasure checks pass:
  /tmp/llparse_declaration_erasure_targeted.log. Final declaration integration
  checks pass (7 tests): /tmp/llparse_declaration_erasure_final_targeted.log.
  Both public documentation examples pass: /tmp/llparse_declaration_erasure_docs.log.
  Clippy across all targets with warnings denied passes:
  /tmp/llparse_declaration_erasure_clippy.log. Nix reported ignored evaluation
  cache contention during concurrent startup and completed the checks.
- The intrinsic compatibility conversion is not implemented by this prerequisite
  commit; the two previously recorded legacy memory/AMDGPU upgrade fixtures still
  need it. Function-definition and global-symbol erasure also remain separate
  lifecycle work. No new confirmed Python bugs were found in this native API
  slice; the broader LLVM IR goal remains active.
- Full Nix suite: all 714 tests across 109 targets pass:
  /tmp/llparse_declaration_erasure_full.log. Formatting and diff checks pass.

## 2026-10-16 — Native reader upgrade for legacy memory intrinsics

- Added a reader-owned native conversion for five-parameter memcpy/memmove/
  memset intrinsics. The internal family tag is bounded; recognition uses
  symbol bytes and structured parameter types. The canonical overload uses
  destination/source address spaces and the length type. All obsolete names
  are freed before canonical lookup, supporting typed-pointer old names and
  reuse of an existing compatible modern declaration. Old declaration and
  parameter handles are retired with the checked erasure API.
- Removed alignment argument 3 and its attributes, retaining ordinary parameter
  attributes 0/1/2/4. Its unsigned literal value replaces pointer alignment
  attributes: zero removes earlier alignments, a nonzero value must be a valid
  power of two, and sign-bit i32 constants retain their unsigned meaning.
  Actual constant widths are respected for mismatching old call prototypes too;
  oversized/negative-wide/nonconstant values do not escape verification.
  Supported constant expressions fold through the normal constructor machinery.
- Refreshes the known plain memory-intrinsic declarations with attributes from
  Intrinsics.td/IntrinsicEmitter: nocallback/nofree/nounwind/willreturn, argmem
  effects, pointer nocapture/access flags, memcpy noalias and volatility immarg.
  Existing canonical four-parameter declarations get the same refresh. General
  intrinsic schema/default-attribute generation remains separate work.
- Uses the native call editor, retaining instruction identity, bundle slots,
  metadata and invoke destinations. C convention and no tail marker follow
  LLVM's new-call defaults; explicit prototypes become the canonical fixed
  signature. New declarations use the module program address space and calls
  use the replacement callee's actual space. LLVM metadata deletion rules clear
  references to retired function symbols; metadata value wrappers keep their
  handles and use an empty node. Typed metadata fields become null, avoiding
  facts that refer to an obsolete function signature.
- Conversion runs after source use-order binding and before final verification
  in both reader modes. It owns a fresh context: an error discards the module,
  so a partial rewrite cannot escape the parser. It is not a public pass with
  an implied module-wide rollback contract. Generic declaration erasure still
  conservatively protects metadata users; this compatibility operation performs
  its explicit metadata repair before retirement.
- Ten integration tests and an internal identity/hint test cover all three
  families, zero/nonzero/large/invalid alignments, retained/dropped attributes,
  typed-pointer names and canonical collisions, defaults on modern declarations,
  invoke edges, metadata/bundles, calling convention/tail/prototype changes,
  program address spaces, weak metadata deletion, staged unverified parsing,
  untouched sibling intrinsics and repeated upgrade no-ops. A tracked fixture
  captures the old signatures. Full suite and final focused results are below.
- LLVM's Bitcode/upgrade-memory-intrinsics.ll now passes verified parse/print/
  reparse. The deterministic Transforms and Assembler replays pass 350/350 and
  216/216: /tmp/llparse_memory_upgrade_transforms.json and
  /tmp/llparse_memory_upgrade_assembler.json. The mixed Bitcode/Verifier/Other
  replay improves from 334/350 to 335/350: /tmp/llparse_memory_upgrade_bitcode.json.
  Remaining failures include historical .bc reference text and the separate
  AMDGPU atomic upgrade, which is still pending.
- Python parses the original and upgraded memory fixture; the comparison has
  one expected canonicalization mismatch and no parse/reparse errors:
  /tmp/llparse_memory_upgrade_python.log. Python preserves the old signature
  spelling; that is not a newly confirmed Python bug. LLVM source references:
  AutoUpgrade.cpp, Function.cpp, Module.cpp, Metadata.cpp, IntrinsicInst.h,
  Intrinsics.td and IntrinsicEmitter.cpp. No LLVM executables were used.
- All 725 full-suite tests across 110 targets pass:
  /tmp/llparse_memory_upgrade_full.log. Final focused library, upgrade, call
  constraint, attribute and implicit-declaration checks pass all 42 tests:
  /tmp/llparse_memory_upgrade_final_targeted.log. Formatting, diff checks and
  Clippy across all targets with warnings denied pass:
  /tmp/llparse_memory_upgrade_clippy.log. Broader LLVM IR support remains active.

## 2026-10-16 — Native legacy AMDGPU atomics and constructor identities

- Converts obsolete llvm.amdgcn.atomic.inc/dec calls into structured atomicrmw
  uinc_wrap/udec_wrap instructions in both reader modes before verification.
  The conversion uses a bounded family enum and native opcode/properties;
  target instruction and register descriptions are unnecessary. LLVM reference:
  lib/IR/AutoUpgrade.cpp, upgradeAMDGCNIntrinsicCall, and IRBuilder.h.
- Matches LLVM's ordering code mapping and conservative defaults: invalid,
  unordered, non-atomic or dynamic order becomes seq_cst; scope becomes agent
  regardless of the obsolete scope operand; nonconstant volatility becomes true.
  Integer codes respect unsigned source width. Alignment uses stored value size,
  including layouts whose ABI alignment differs. Malformed shapes, bundles with
  extra input operands and invoke/callbr forms are rejected rather than producing
  broken control flow. Fresh-reader failures discard the context.
- Preserves SSA instruction/result identity and the original pointer/value slots;
  retires obsolete call operands and declarations. Retains debug/annotation
  attachments and drops unrelated call metadata. Memory and AMDGPU conversions
  now share declaration retirement and weak metadata repair.
- Same-type constant bitcasts return their input, exposing direct callees hidden
  behind no-op pointer casts. Native folding retains the original graph. Parser
  temporary cleanup protects operandful returned inputs until the actual user
  is linked, including vectors and symbolic integer expressions.
- Nine regression tests cover the two atomic operations, integer widths/address
  spaces, ordering codes and fallbacks, volatility, layout overrides, metadata,
  result users, DCE effects, malformed calls, both reader modes, unused
  declarations, no-op callee casts and operandful constructor result lifetime.
- LLVM's Bitcode/amdgcn-atomic.ll now passes verified parse/print/reparse.
  Deterministic replays pass Assembler 216/216 and Transforms 350/350; mixed
  Bitcode/Verifier/Other improves from 335/350 to 336/350, with that fixture the
  only changed result. Reports: /tmp/llparse_amdgpu_upgrade_assembler.json,
  /tmp/llparse_amdgpu_upgrade_transforms.json and
  /tmp/llparse_amdgpu_upgrade_bitcode.json. Historical .bc fixture descriptions
  remain separately classified; this does not establish complete LLVM support.
- Python parses both original and upgraded forms; its preserved obsolete calls
  produce one expected comparison mismatch, with no parse/reparse failures:
  /tmp/llparse_amdgpu_upgrade_python.log. No new confirmed Python bug was found.
  Existing confirmed issues remain in doc/python_bugs.md. No LLVM executable
  was used and external source checkouts were not modified.
- All 736 tests across 98 targets pass. The first full run exposed one
  old alias test expecting a preserved same-type pointer bitcast; updated it to
  assert direct target identity and canonical alias printing. Successful targets
  from /tmp/llparse_amdgpu_upgrade_full.log were retained; the corrected and
  remaining targets pass in /tmp/llparse_amdgpu_upgrade_remaining.log. Documentation
  tests pass in /tmp/llparse_amdgpu_upgrade_docs.log. Clippy across all targets
  with warnings denied, formatting and diff checks pass. The broader IR goal
  remains active, including intrinsic schemas and general symbol lifecycle APIs.

## 2026-10-16 — Checked complete function erasure

- Added Module::erase_functions and erase_function for definitions and
  declarations, including staged definitions without blocks. Removes entry/body
  blocks, instruction results, arguments, function-data inputs and debug records
  together. Recursive references between selected functions are supported.
- Traverses dependent constant and metadata-value user graphs iteratively,
  retiring internal blockaddress/cast chains and local debug wrappers. Wrappers
  with explicit selected-function scope also retire when unused. Ordinary input
  constants and context metadata nodes survive. Outside calls, global
  initializers, metadata nodes or dependent wrappers with surviving users reject
  the complete edit; no implicit undef/null replacement or partial edit occurs.
- Preflight checks symbol/value identity, block parents and instruction/item
  order, slot ownership/index and reciprocal links before any mutation. Grouped
  input disconnection preserves surviving use order. Every retired handle is a
  tombstone; symbols can be recreated with fresh IDs. Scoped use-order hints,
  including pending targets, are discarded and their scope cleared. The older
  declaration-only API retains its stricter contract and rejects definitions.
- Six integration tests cover recursive batches, outside-reference rollback,
  entry blocks and indirect branches, blockaddress global pins and repair,
  debug/context metadata lifetime, retained use order, fresh allocation/name
  reuse, staged/foreign/stale handles, declaration/definition data cycles and
  dependent constant chains. An internal corruption test checks late missing or
  duplicate reverse links fail before retiring any function or changing hints.
  CFG construction and DCE on survivors run after function slots are removed.
- All 44 distinct focused tests pass: library plus declaration/block/constant
  erasure and borrowed traversal in /tmp/llparse_function_erasure_targeted.log,
  with the six final function tests in /tmp/llparse_function_erasure_final.log.
  Clippy across all targets with warnings denied passes:
  /tmp/llparse_function_erasure_final_clippy.log. Formatting and diff checks pass.
  This adds an opt-in editing API; ordinary parser/printer behavior is unchanged.
  No new confirmed Python issue was found.
- General symbol erasure and intrinsic schemas remain unfinished. Strength
  reduction's native pipeline covers migrated preparation/countdown/address
  stages; the general Python formula/cost solver remains unported. The legacy
  Rust entry point is itself pattern-based. Finishing caller/API migration can
  remove textual dependencies independently of completing that general solver.

## 2026-10-16 — Native primary pass entry points and transformation examples

- Primary x86_strength_reduce now takes &mut Module and FunctionId, resolves
  the explicit module layout or x86 fallback, and returns LsrPipelineReport.
  The explicit-layout variant runs the same native stages. StrengthReduceError
  preserves typed layout/pipeline causes. Prepared-only/declined outcomes remain
  visible; these entry points do not claim general Python solver coverage.
  prepare_scalar_geps_with_layout now names native lower_scalar_geps and takes
  module/function handles. Native recurrence results use plain AffineRecurrence.
- Moved historical text-based passes and helpers under llvm_passes::syntax;
  the primary pass module no longer imports syntax Function/Instruction/ValueRef
  or text parsing. Historical comparison tests explicitly select syntax APIs,
  retaining their differential coverage. This is a breaking signature/namespace
  migration for users of the old primary helpers. The compatibility code still
  exists and is not counted as complete textual-model removal.
- x86_strength_reduce and native_lsr examples now share the native driver,
  including --report and unnamed-function selectors. loop_preheader and
  loop_lcssa use native natural-loop analysis/editors, deepest loops first,
  and report declined stages. Removed scalar_gep_syntax_preparation; the native
  scalar_gep_preparation replaces it. llvm_syntax_roundtrip is now the only
  example importing the historical syntax IR/parser/printer.
- Four entry-point regressions cover graph handle preservation, repeated noops,
  explicit 32-bit module layout versus x86 fallback, typed ownership/stale-handle
  errors, native GEP preparation and prepared-only reports. All 80 focused
  library/native-pipeline/countdown/address/recurrence/LCSSA/historical comparison
  tests pass: /tmp/llparse_native_api_targeted.log. All-target compilation,
  example builds, Clippy with warnings denied, formatting and diff checks pass:
  /tmp/llparse_native_api_check.log, /tmp/llparse_native_api_build.log and
  /tmp/llparse_native_api_clippy.log.
- Six CLI checks pass: native loop preparation on branching-entry and parallel
  edges, LCSSA on simple and multi-block inputs, and unnamed/missing selectors
  for both LSR command names. Edited outputs pass verified parse/print/reparse:
  /tmp/llparse_native_api_cli.json.
- The migrated primary CLI matches Python on 17/19 checked-in LSR fixtures,
  with zero Rust/Python failures: /tmp/llparse_native_api_python.log. The two
  native coverage gaps are strength_reduce_preheader.ll (countdown without a
  distance expression) and strength_reduce_lcssa.ll (power-of-two address
  scaling with nonzero recurrence start/non-unit step). These are next concrete
  reduction tasks, not newly confirmed Python bugs. The previous 19/19 report
  used a focused input set; it does not establish parity on this fixture set.
- Full textual removal still requires replacing historical comparison oracles
  and retiring the compatibility IR/parser/printer and layout adapters. General
  recurrence/formula selection and the x86 cost solver remain unported.

## 2026-10-16 — Separate native lexical utilities and migrate foundational tests

- Extracted model-independent lexical scanning into llvm_parse/lexical.rs:
  comments, quotes, delimiter depth/matching, top-level splitting and body
  boundaries. The native reader imports these directly. Moved the historical
  module/constant parsers into llvm_parse/syntax, leaving the primary module
  with native entry points, diagnostics and explicit compatibility exports.
  Lexical helper implementations are unchanged apart from location/visibility.
- Migrated all fourteen tests in tests/llvm.rs from syntax-model assertions to
  native graph queries and verified canonical roundtrips, retaining the original
  type/layout, aggregate rejection, CFG, instruction/result, attribute, multiline
  assembly/metadata and source-boundary cases. Type-name namespace layout and
  recursive preferred-alignment diagnostics also use native module snapshots.
  The latter uses unverified native construction so its invalid recursive body
  can reach the layout diagnostic intentionally.
- Tests now check decoded assembly/metadata bytes rather than retained source
  spelling. Numeric argument slots are printer-assigned, while byval type links
  remain identified native types. Unknown opcodes are rejected instead of
  accepted as opaque text. ModuleID comments are not stored as semantic data.
  The exception-handling test supplies a required personality for verification.
- An old CFG expectation rejected two textual returns after one label. LLVM's
  AsmParser/LLParser.cpp parses a new implicit block after a terminator, as the
  native reader already does. The migrated test checks two implicit blocks and
  separately proves that two terminators constructed in one native block fail
  verification. This is a legacy Rust test/model discrepancy, not a confirmed
  Python bug. No new Python bug was recorded.
- All 177 focused tests pass: /tmp/llparse_lexical_final_targeted.log covers
  foundational/native graph, type names, preferred alignment, instruction
  continuations and historical pass regressions. Clippy across all targets with
  warnings denied, formatting and diff checks pass:
  /tmp/llparse_lexical_clippy.log and /tmp/llparse_lexical_fmt_check.log.
- Deterministic verified parse/print/reparse replays retain Assembler 216/216,
  Transforms 350/350 and mixed Bitcode/Verifier/Other 336/350. The mixed sample's
  per-file pass/fail classifications are identical to the preceding baseline:
  /tmp/llparse_lexical_assembler.json, /tmp/llparse_lexical_transforms.json and
  /tmp/llparse_lexical_mixed.json. Historical fixture descriptions remain outside
  current accepted text coverage; no LLVM executables were used.
- Remaining test dependencies on syntax IR are five files rather than eight:
  the countdown/address/recurrence/LCSSA differential comparisons and the legacy
  pass tests. Next is replacement of these historical oracles and migration of
  their assertions, then deletion of compatibility passes/model/parser/printer,
  syntax layout adapters and llvm_syntax_roundtrip. Textual retirement and the
  broader LLVM IR goal remain incomplete.

## 2026-10-16 — Replace historical pass oracles and remove text-based passes

- Generated fourteen committed reference outputs directly with Python llparse:
  six countdown variants, six scaled load/store width cases and two standalone
  LCSSA cases. scripts/generate_llvm_pass_expectations.py records the reference
  commit, imported source hashes, fixture transformations and input/output
  hashes in a manifest. --check reproduces all fourteen without writing. Cargo
  tests read the fixtures without external Python/LLVM dependencies.
- Replaced the four linked-pass suites' old Rust pass invocations with these
  reference outputs or explicit recurrence facts. Original handle, operand-slot,
  use-list, repeat-run and verified roundtrip assertions remain. Every one of
  the twenty-four legacy pass test cases now runs on native graph APIs. New
  reports replace legacy unsupported-error expectations; block/PHI links replace
  generated-name assertions. RAUW checks foreign/wrong-type rejection and exact
  use counts while preserving inline assembly bytes. GEP cases retain their
  original inputs, flags, ordered scales, unique names and zero-base checks.
- Deleted llvm_passes::syntax and its nine implementation files, including text
  mutation, source-string recurrence matching and old preparation/countdown/
  address helpers. Removed their reader helper aliases. No tests depend on the
  syntax IR, parser, printer or layout adapters anymore.
- All sixty focused pass tests pass: /tmp/llparse_oracle_migration.log. Python
  fixture regeneration checks pass: /tmp/llparse_oracle_check.log. Clippy across
  all targets with warnings denied and formatting pass:
  /tmp/llparse_oracle_clippy.log. No new confirmed Python issue was found.
- This step removes the historical pass implementation, not the compatibility
  IR/parser/printer. Those remaining files, layout adapters and the historical
  roundtrip example are next; complete textual retirement still needs final
  source/caller audits, full-suite and corpus validation.

## 2026-10-16 — Complete retirement of the alternate textual LLVM model

- Deleted llvm_ir::syntax and its name-only ValueRef/source-retaining entities,
  the historical module/constant readers, the historical printer entry points,
  both DataLayout::for_syntax_module adapters and llvm_syntax_roundtrip. The
  primary reader/printer modules now export only native graph APIs. Temporary
  lexical scanning remains separate from the IR; instructions have opcode,
  properties and linked operands, with no retained instruction text/reference
  list. Semantic strings such as assembly/metadata bytes and layout specifications
  remain their structured properties, not fallback instruction bodies.
- The retirement audit finds no definitions or callers of the removed models,
  APIs or string-rewrite helpers in source, tests, examples or scripts. Removed
  files/directories are absent; Cargo metadata contains no syntax example
  targets. All twenty-four original pass cases and fourteen foundational cases
  are retained. The fourteen direct Python expectations and native handle/use
  assertions replace the old comparison model. Audit evidence:
  /tmp/llparse_text_removal_audit.json and
  /tmp/llparse_text_removal_metadata.json.
- All 747 tests across 100 targets pass, including every one of the 98 integration
  targets and two documentation tests: /tmp/llparse_text_removal_full.log. All
  example builds, Clippy across all targets with warnings denied, formatting and
  diff checks pass: /tmp/llparse_text_removal_build.log,
  /tmp/llparse_text_removal_clippy.log and
  /tmp/llparse_text_removal_fmt_check.log.
- Verified parse/print/reparse replays retain their exact per-file success/failure
  classifications: Assembler 216/216, Transforms 350/350, benchmark corpus 250/250
  and mixed Bitcode/Verifier/Other 336/350. Reports:
  /tmp/llparse_text_removal_assembler.json,
  /tmp/llparse_text_removal_transforms.json,
  /tmp/llparse_text_removal_bench.json and
  /tmp/llparse_text_removal_mixed.json. The fourteen mixed historical-description
  failures remain unchanged; this does not establish acceptance of all LLVM IR.
- README and the model document now describe a single IR and the removed API
  boundary; historical entries in this log remain as the development record.
  No new confirmed Python bug was found, and no external checkout was modified.
- Textual-model retirement is complete. The overall LLVM IR objective remains
  active: general intrinsic schemas/upgrades, global-symbol lifecycle APIs,
  complete ThinLTO schemas and full Python LSR formula/cost solving are still
  unfinished. The two known native reduction fixture gaps remain separate work.

## 2026-10-17 — Native countdowns without a distance expression

- Extended the existing native countdown subpass to integer recurrences used
  only by their update and a direct eq/ne latch exit test. The new counter is
  limit minus the original induction value modulo its bit width, starts at
  limit minus start and advances by the negated nonzero constant stride.
  Preserving the original predicate and testing zero preserves each branch
  decision without assuming termination, no overflow or an invertible stride.
- Supports invariant/nonzero starts, negative and wider-than-64-bit strides,
  commuted comparisons, either backedge orientation and separate latches.
  Existing side effects and all body instruction/result/operand handles survive.
  Literal initial distances fold; other initial subtractions execute in the
  actual preheader. Branching/switch entries split only after complete pattern,
  use, metadata and entry-edge availability checks, protecting bypass paths.
- Existing zero comparisons are canonical noops, preventing repeat-run reversal.
  Extra induction/update users, flags/samesign, attachments on changed
  instructions, zero stride, variant/unavailable limits and non-foldable or
  undef/poison constants decline without allocation or CFG edits. Dominance is
  checked through the native analysis; no textual IR logic was reintroduced.
- Six regressions cover the original branching-entry gap, preserved identities,
  separate latch calls and preheader dependencies, unchanged late declines,
  i1/i7/i32/i128, large/minimum-signed strides, initial-distance folding and
  repeat noops. An independent interpreter executes real graph operands/blocks
  for 5,040 i2/i3/i4 start/limit/stride/predicate combinations, including wrap
  and nontermination; original and rewritten termination times agree.
- Added a direct Python output for strength_reduce_preheader.ll and extended the
  reproducible generator/manifest to fifteen cases. All fourteen prior cases
  and imported reference hashes are unchanged. --check passes:
  /tmp/llparse_direct_countdown_oracle_check.log. The fixture matches through
  both the standalone subpass and composed native pipeline.
- The full checked-in LSR fixture comparison improves from 17/19 to 18/19 with
  zero Rust/Python failures: /tmp/llparse_direct_countdown_python.log. The one
  remaining mismatch is address scaling in strength_reduce_lcssa.ll, whose
  recurrence has a nonzero start and non-unit step. It remains separate work;
  general formula selection and x86 costing remain unported. No new confirmed
  Python bug was found.
- All sixty-four focused countdown/native entry/pipeline/address/pass tests
  pass: /tmp/llparse_direct_countdown_final_tests.log. The final six direct tests
  including the added wide-stride assertions pass:
  /tmp/llparse_direct_countdown_wide.log. Example builds, Clippy across all
  targets with warnings denied, formatting and diff checks pass:
  /tmp/llparse_direct_countdown_build.log,
  /tmp/llparse_direct_countdown_final_clippy.log and
  /tmp/llparse_direct_countdown_fmt_check.log. Broader LLVM IR work stays active.

## 2026-10-17 — Address scales matched through native def-use graphs

- Replaced the fixed seven-instruction, zero-start/unit-stride matcher with
  native graph traversal from affine induction values through integer casts.
  Prepared scalar byte GEP indices and load/store address roles identify the
  actual scale uses. Separate latches, arbitrary exit predicates, nonzero starts,
  non-unit/negative strides, extra uses, calls and unrelated instructions no
  longer prevent an otherwise valid power-of-two address rewrite.
- Scales 2/4/8 become shifts 1/2/3 at the actual index width, including truncated
  and extended indices. Negative literal representations of i2/i3/i4 sign-bit
  scale constants are interpreted unsigned; shifts must fit the width. Larger
  negative factors cannot match, avoiding needless large integer expansion.
  Address equivalence depends on index bits, so load/store value types and
  widths no longer constrain matching. Integer, float, vector and pointer memory
  accesses retain their original typed operands and properties.
- Plans and comparison edits are deduplicated before mutation. Every body
  instruction/result/operand handle survives. No-wrap multiply facts are dropped
  as a poison refinement; other instructions and memory/debug properties remain
  unchanged. Existing Python-compatible latch equalities commute once even for
  multiple address scales. Scoped calls operate within the selected innermost
  loop region, preserving nested regions for their own calls. Dedicated
  preheaders and affine recurrence discovery are still required; this is not
  the general formula/cost solver.
- Added seven regressions for the escaped non-unit recurrence, multiple scales
  and a single comparison swap, casts/separate latches and extra users, narrow
  signed-bit and i128 indices, positive cases formerly rejected by start/test
  shape, nested scope isolation, and access-type/width independence. Original
  negative cases now exercise genuine unprepared/non-power-of-two/dynamic
  scales; old incidental start/predicate/access-width restrictions have explicit
  positive tests instead. Existing identity/metadata/repeat checks remain.
- Added a direct Python full-pipeline reference for strength_reduce_lcssa.ll;
  the generator/manifest now covers sixteen cases, with all fifteen prior
  outputs and imported reference source hashes unchanged. --check passes:
  /tmp/llparse_address_graph_oracle_check.log.
- The checked-in LSR fixture matrix now matches Python on 19/19 with zero Rust
  or Python failures: /tmp/llparse_address_graph_python.log. A broader LLVM
  LoopStrengthReduce probe selected twenty evenly spaced files under 100000
  bytes, at most two functions per file, using --ignore-local-names and
  --per-function: 24 cases, 3 matches, 20 output mismatches, zero Rust failures
  and one Python error for unsupported ssp. Evidence:
  /tmp/llparse_address_graph_llvm_sample.log. This is a new capped sample, not
  a same-input comparison to earlier broad samples. Full parity remains
  unproven and incomplete; no new confirmed Python bug was found.
- All 58 focused address/native-pipeline/pass/GEP/entry-point tests pass:
  /tmp/llparse_address_graph_final_tests.log. Example builds, Clippy across all
  targets with warnings denied, formatting and diff checks pass:
  /tmp/llparse_address_graph_final_build.log,
  /tmp/llparse_address_graph_final_clippy.log and
  /tmp/llparse_address_graph_fmt_check.log. The broader LLVM IR goal stays active.
## 2026-10-17 — Close instruction opcodes and audit retired source files

- Opcode is now a closed Copy enum; source recognition uses from_keyword or
  fallible FromStr with ParseOpcodeError. Removed Unknown(String), directive
  pseudo-opcodes and their unreachable effect-query cases. Constants and
  use-list directives retain separate structured grammar paths.
- Added unknown-token physical-line diagnostics and directive regressions for
  compact bodies, tabs and blocks named uselistorder/uselistorder_bb, in both
  reader modes. Removed an unreachable retired verifier source file missed by
  the earlier caller-focused retirement audit; no second active IR was exposed.
  Audits now include orphaned files and the retired syntax directory.
- The local LLVM lexer's 65 instruction spellings are all recognized. The two
  additional native/reserved spellings are ptradd and ptrtoaddr; this does not
  imply constructor support for every reserved opcode. Source inventory:
  /tmp/llparse_bounded_opcode_audit.json.
- 185 distinct focused tests across nine integration targets passed, including
  native value graphs, instruction cloning/call edits and intrinsic upgrades.
  Evidence: /tmp/llparse_bounded_opcode_targeted.log,
  /tmp/llparse_bounded_opcode_final_tests.log and
  /tmp/llparse_bounded_opcode_final_api.log. All-target Clippy with warnings
  denied, example build, formatting and diff checks passed.
- Final verified roundtrip replays retain identical per-file acceptance:
  Assembler 216/216, Transforms 350/350, benchmark 250/250, mixed LLVM 336/350.
  The fourteen mixed failures are unchanged. Reports:
  /tmp/llparse_bounded_opcode_final_{assembler,transforms,bench,mixed}.json.
  This verifies the bounded-tag cleanup, not full LLVM coverage or LSR parity.

## 2026-10-17 — Typed constant construction for transformations

- Added Module::add_integer_constant, accepting primitive signed/unsigned Rust
  integers, IntegerValue and owned/borrowed BigInt values. It uses the existing
  type checks, modular width normalization, i1 boolean canonicalization and
  literal interning. Non-integer types are rejected.
- DCE constructs typed undef values; countdowns construct typed zero, negative
  steps and entry distances; address scaling constructs typed shift amounts.
  The public native-construction example also uses the typed builder. An audit
  finds no literal parsing or numeric format-to-parse paths in LLVM passes.
- IntegerValue::from_bigint now converts numerically into its base-10^9 limb
  storage, rather than formatting and parsing decimal text. LLVM hexadecimal
  reading also avoids that intermediate conversion. Scalar zero initializers
  normalize by type directly, retaining exact positive floating zero bits,
  pointer nulls, i1 booleans and aggregate zero forms.
- Added five regressions covering numeric sign/limb boundaries, all primitive
  integer bounds, modular wrapping through i512 and interning, exact floating
  zeros across seven formats, invalid-type rejection without values, and a
  native wide-integer global edit through RAUW/use lists and verified printing.
- All 218 focused tests across eleven integration targets pass:
  /tmp/llparse_typed_constants_final.log. All-target Clippy with warnings denied
  and formatting/diff checks pass: /tmp/llparse_typed_constants_clippy.log.
  Literal source helpers remain for the subsequent reader/printer boundary
  migration; specialized metadata, ThinLTO schemas and broader LLVM coverage
  remain unfinished. No new Python bug was found.

- The complete Rust suite passes, including doctests:
  /tmp/llparse_typed_constants_full.log. This run includes the preceding opcode,
  direct-countdown and address-matching additions as well as typed constants.

## 2026-10-17 — Move source codecs out of the semantic LLVM IR

- Moved the complete type grammar, literal/decimal/LLVM-integer decoding and
  byte-valued name decoding into llvm_parse. Literal spelling, name formatting,
  module-aware type formatting and type/name Display implementations now live
  in llvm_print. Shared byte escaping and bit-exact floating codecs live in a
  private llvm_text utility; its floating algorithms/spellings are unchanged.
  Semantic float-width/encoding checks remain in the IR through the new scalar
  Type::floating_bit_width query.
- Removed the old source entry points from Module, Constant, IntegerValue and
  the name types, as well as their old llvm_ir exports. No compatibility aliases
  retain those locations. Updated every caller; most constant scaffolding now
  constructs typed values directly, while actual source cases use reader
  functions. The model document includes an API replacement table.
- IntegerValue now wraps BigInt directly, removing the unnecessary custom
  decimal-limb representation and conversion overhead exposed by moving its
  decoder. Owned numeric inputs move into storage; borrowed numeric inputs clone
  without encoding changes. Numeric ordering, hashing, wrapping and canonical
  zero are preserved. Added borrowed as_bigint, is_zero and is_negative queries;
  constant-array and summary queries no longer inspect storage details.
- Added Module::validate_type_structure for semantic shape/ownership checks on
  staged types, including unresolved names. Printer formatters use this query;
  full validate_type still requires resolution and checks aliases. No source
  parser or formatting helper is needed to validate native type annotations.
- Five new regressions cover decimal/hex grammar boundaries and large integers,
  reader-to-native interning and invalid-type rejection, arbitrary-byte names
  and numeric namespaces, exact floating/byte literal spelling, and staged versus
  foreign-handle type validation/printing. All 153 focused tests across seven
  integration targets passed: /tmp/llparse_text_boundary_targeted.log.
- All-target Clippy with warnings denied, formatting, diff checks and the native
  roundtrip/strength-reduction example builds pass:
  /tmp/llparse_text_boundary_final_clippy2.log and
  /tmp/llparse_text_boundary_build.log. The source audit finds no retired method
  callers, orphaned old codec files, or direct production IR/pass dependencies
  on reader/printer codecs: /tmp/llparse_text_boundary_audit.json.
- Verified corpus replays preserve identical per-file acceptance: Assembler
  216/216, Transforms 350/350, benchmark 250/250, mixed LLVM 336/350, with the same
  fourteen failures. Reports: /tmp/llparse_text_boundary_{assembler,transforms,
  bench,mixed}.json. The checked-in strength-reduction matrix still matches
  Python on 19/19 cases with no failures:
  /tmp/llparse_text_boundary_python_lsr.log. This does not establish general
  strength-reduction parity or full LLVM coverage. No new Python bug was found.
- The next planned work is structured module data-layout storage, followed by
  typed specialized debug metadata and ThinLTO schemas. Those remain unfinished.
- The complete Rust suite passed: 773 tests across 103 targets, including 101
  integration targets and both doctests. Evidence:
  /tmp/llparse_text_boundary_full.log. This includes the migrated native/pass
  tests and Python golden-output checks, without requiring Python for Cargo.

## 2026-10-17 — Structured module target layouts and native configuration

- Module now stores Option<DataLayout>, with a borrowed effective data_layout
  query for target properties and an optional target_data_layout query for
  explicit directive presence. Native replacement consumes a validated layout;
  clearing removes only the target-layout module item. Replacement preserves
  value/operand identity and does not implicitly repair layout-dependent IR.
- Layout target fields are private. Added checked native setters, copied
  Alignment/PointerLayout property records, ordered property iterators, and reset
  operations for integer/float/vector/pointer overrides. Invalid requests leave
  all properties unchanged. Byte alignments, bit widths, address-space bounds,
  optional function/stack alignment and nonzero ordered lists retain the
  existing accepted bounds. Duplicate native widths/non-integral spaces survive.
- Moved the complete specification grammar from DataLayout::new to
  llvm_parse::parse_data_layout. Native IR, atomics, parser address-space queries,
  intrinsic upgrading and printing borrow target properties without reparsing
  strings. Invalid source directives report their physical line in both reader
  modes, including modules with no functions.
- DataLayout::for_module and for_module_with_default now return snapshots
  directly; the latter accepts a layout object. Installing a snapshot strips
  its type context, and snapshots bind only the current module's definitions.
  Old snapshots remain independent. Explicit default/empty layouts override a
  supplied fallback; only absence selects it. This removes a dependency on
  whether equivalent LLVM defaults were spelled as empty text or as e.
- The canonical printer emits keyed entries in deterministic order, omits
  LLVM-default properties and redundant assignments, and discards ignored legacy
  suffixes. Ordered lists and Fn0's alignment kind remain lossless. A present
  LLVM-default layout prints an explicit empty string; absent layouts have no
  directive. Updated the two old raw-spelling/default-size expectations.
- Replaced the source-string x86 fallback constant with a shared native
  x86_default_data_layout object. Its validated construction matches the prior
  configured target properties. Configuration errors now belong to source/native
  layout construction; the strength-reduction driver retains pipeline errors.
- Added seven tests for all-property native construction and serialization,
  absence versus explicit defaults/clearing, failed-edit preservation, source
  error lines, equivalent legacy/canonical specifications, foreign snapshot
  isolation, and current atomic queries plus reset/inheritance behavior. Final
  focused gates pass: 179 tests across six targets in
  /tmp/llparse_structured_layout_final_tests.log; other layout-specific gates
  passed before the final expectation corrections. All-target Clippy with
  warnings denied, example builds, formatting and diff checks pass:
  /tmp/llparse_structured_layout_clippy.log and
  /tmp/llparse_structured_layout_build.log. Native source-layout parsing audit:
  /tmp/llparse_structured_layout_audit.json.
- Verified corpus replays have identical per-file acceptance: Assembler
  216/216, Transforms 350/350, benchmark 250/250, mixed LLVM 336/350, with the same
  fourteen failures. Reports: /tmp/llparse_structured_layout_{assembler,
  transforms,bench,mixed}.json. Strict Python LSR comparison is 18/19, with no
  Rust/Python failures. The sole diff is the equivalent layout spelling
  e-i64:64 versus i64:64; every other printed line in the nineteen cases agrees.
  Evidence: /tmp/llparse_structured_layout_python_lsr.log. This is an intentional
  canonicalization difference, not a Python bug or a formula/cost-solver change.
- Typed specialized debug metadata and ThinLTO schemas remain the next planned
  representation work. Full LLVM coverage and general LSR parity remain open.
- The complete Rust suite passed with --no-fail-fast: 780 tests across 104
  targets, including 102 integration targets and both doctests. Evidence:
  /tmp/llparse_structured_layout_full.log.

## 2026-10-17 — Typed specialized metadata kinds, fields and symbols

- Replaced specialized metadata kind/field strings with closed Copy enums
  DebugNodeKind and DebugField. Replaced MetadataValue::Keyword string lists
  with Symbols containing typed DebugSymbol values. Numeric words are unsigned
  integers; symbol domains distinguish DWARF tags, encodings, languages, calling
  conventions, virtuality, macro/operation codes, DI/subprogram flags, checksums,
  emission and name-table kinds. Native consumers have numeric symbol values
  and typed debug_kind/debug_field queries rather than keyword matching.
- Added a reproducible generator using the local LLVM reader/metadata/DWARF
  definitions: 31 node forms, 92 fields, 466 accepted named symbols. The manifest
  pins the LLVM revision and hashes six inputs and the generated output.
  Generator --check and Ruff lint/format pass. Tables are checked in, so normal
  Cargo tests need neither Python nor an LLVM source checkout.
- Per-kind schemas enforce allowed/required fields, duplicates, positional
  versus named forms, booleans, byte strings, nullable metadata, numeric bounds,
  symbol domains and legal flag combinations. DIExpression words, DIArgList
  value inputs and empty DIAssignID nodes have separate contracts. Constructors
  and final verification enforce these contracts. DIFile checksum fields are
  paired; compile units/assign IDs and subprogram definitions require distinct
  nodes. Explicit spFlags override legacy isDefinition defaults. Arg lists
  cannot be distinct; flag Zero/Largest bookkeeping is not a source keyword.
- Metadata installation now checks child module ownership, sparse operand
  owner/index and already-linked input types before publication. Forward nodes
  and unfilled declared slots remain supported. Failed construction preserves
  the reserved node, module items and existing links/uses. IR-value inputs keep
  ordinary reciprocal slots and RAUW behavior.
- Added eight regressions for inventory/schema/domain queries, native forward
  construction, field/width/flag/distinctness errors, positional forms, numeric
  flag terms, exact roundtrips, sparse uses/RAUW, foreign and reused-slot errors,
  and physical-line reader diagnostics. Corrected old test payloads that used
  a DIFile without directory, DIFile flags, LLVM values inside DIExpression,
  and an invented TestNode. Their original byte-string, graph, scope and sparse
  iterator assertions remain, using valid metadata forms instead.
- The current focused run passes 155 tests across four targets:
  /tmp/llparse_debug_schema_current_targets.log. All-target Clippy with warnings
  denied and the native roundtrip/strength-reduction builds pass:
  /tmp/llparse_debug_schema_complete_clippy.log and
  /tmp/llparse_debug_schema_complete_build.log. Schema/string-storage audit:
  /tmp/llparse_debug_schema_audit.json.
- Final verified corpus results: Assembler 216/216, Transforms 350/350 and
  benchmark 250/250 retain identical per-file acceptance. Mixed LLVM is 328/350:
  its fourteen prior failures plus eight historical bitcode descriptions now
  rejected for removed fields/symbols or missing distinctness. Every additional
  rejection has RUN lines reading .bc, not assembling that .ll. Current local
  LLVM source independently confirms the removed syntax. Case-by-case evidence:
  /tmp/llparse_debug_schema_historical.json. Corpus reports:
  /tmp/llparse_debug_schema_complete_{assembler,transforms,mixed,bench}.json.
- Strict Python LSR comparison remains 18/19 with no Rust/Python execution
  errors. The sole diff is the already documented equivalent data-layout
  spelling; no new transformation diff was found in these fixtures:
  /tmp/llparse_debug_schema_complete_python_lsr.log. No new Python bug was found.
- This completes the typed-tag/local-schema foundation. Referent-class checks,
  semantic defaults/flag normalization, DIExpression semantics and installed
  payload editing remain; this is not full debug-info or LLVM verification.
  ThinLTO's generic field/keyword trees and general LSR parity are also open.
- The complete current Rust suite passes with --no-fail-fast: 788 tests across
  105 targets, including 103 integration targets and both doctests:
  /tmp/llparse_debug_schema_complete_full.log. The corrected traversal fixture
  also passed its focused rerun and Clippy gate:
  /tmp/llparse_debug_schema_current_targets.log and
  /tmp/llparse_debug_schema_traversal_clippy.log.

## 2026-10-17 — Prioritize the remaining textual removal work

- Re-audited the remaining representation and pass dependencies. ThinLTO still
  has SummaryValue::Keyword(String) and optional string field names, with lexical
  rather than per-family semantic validation. Production llvm_passes has no
  reader/printer dependency or literal format/parse bridge; its remaining format!
  constructs a debug name.
- Updated doc/textual_removal_plan.md with three bounded priorities: typed
  ThinLTO payloads, checked installed-metadata editing, then the final source
  boundary audit and verification. The boundary audit includes compound codecs
  such as FpClassMask::from_str, while distinguishing real string data and enum
  keyword mappings from opaque semantic representations.
- Separated deeper metadata validation, full LLVM coverage, intrinsic upgrades,
  symbol lifecycle conveniences and the general LSR solver from this cleanup's
  completion criteria. This is a documentation-only plan update; checked the
  diff, with no code changes or test reruns.

## 2026-10-17 — Native ThinLTO module and scalar payloads

- Replaced SummaryDefinition's independently selectable kind/value pair with an
  enum. Module records now contain a byte-string path and [u32; 5] hash; flags
  and block counts contain u64 values. kind() derives the tag from the payload.
  define_summary now accepts the native definition directly. Installed edits,
  reserved forward handles and module-item positions retain their identities.
- Moved the summary reader into llvm_parse/summary.rs. Module parsing follows
  the pinned local LLVM LLParser.cpp schema: ordered path/hash fields and exactly
  five unsigned 32-bit words, with no extra fields. Scalar parsing follows
  parseUInt64's getLimitedValue behavior, including saturation on oversized
  unsigned source integers; hash overflow is rejected as in parseUInt32. The
  printer serializes native payloads without building generic field trees.
- Migrated existing summary graph/edit tests and added five tests for native
  byte paths and integer limits, malformed module/scalar payloads, overflow
  saturation, duplicate/foreign edit rejection, stable identity and multiline
  source locations. The final focused suite passes 131 tests across two targets:
  /tmp/llparse_summary_native_final_tests.log. All-target check and Clippy with
  warnings denied pass; logs: /tmp/llparse_summary_native_check.log and
  /tmp/llparse_summary_native_final_clippy.log. The roundtrip example rebuild,
  formatting and diff checks pass as well.
- All twelve summary-containing cases selected from the four previous corpus
  reports retain successful verified print/reparse stability. This also covers
  all positive summary-containing Assembler cases selected with the existing
  RUN-line filter. Reports: /tmp/llparse_summary_native_baseline.json and
  /tmp/llparse_summary_native_roundtrips.json. No new Python bug was found;
  no transformation logic changed.
- Global-value, type-ID and compatible-vtable payloads still contain generic
  field/keyword trees. Their per-family schemas, reference-kind validation and
  native edits are the remaining ThinLTO migration; this commit does not claim
  complete summary semantics or full LLVM-IR coverage.

## 2026-10-17 — Native global-value summary properties and edges

- GlobalValue summary definitions now contain native name/GUID identities and
  ordered GlobalSummary records. Each record has a module handle, typed linkage,
  visibility and boolean flags, and a function/variable/alias payload. Function
  bodies expose bounded instruction counts, ten native flags, call edges and
  references; variables expose four flags, references and vtable functions;
  aliases expose their aliasee. SummaryReference carries identity and read/write
  access together. Multiple definitions per GUID and recursive links survive.
- Added native hotness/profile tags and a checked SummaryCallFrequency type:
  28 scaled bits, eight fractional bits. Source decoding follows LLParser.cpp
  and CalleeInfo in the pinned ModuleSummaryIndex.h: unsigned nonzero flags,
  saturating u64 GUIDs/offsets, checked u32 instruction counts/frequencies, and
  frequency truncation to CalleeInfo's 28-bit storage. Hotness/nonzero-frequency
  conflicts are checked before truncation. Canonical printing omits false flags
  and preserves summary/reference order, without imitating index merging/sorting.
- Added pre-publication final-state checks for incoming and outgoing typed
  references. Calls/refs/vtable entries require global-value targets; module
  fields require module targets. Alias targets need a definition from the same
  module path, including separate handles for the same path. Filling a forward
  declaration and changing an aliasee or module path recheck existing consumers.
  Rejection leaves arena allocation, numbering, item order and payloads intact.
  Staged unresolved references remain supported; verification requires completion.
- Isolated summary publication/validation in module/summary_edits.rs and the
  global summary reader/printer in dedicated modules. Migrated existing native
  reference edits away from string field lookup. Corrected a Rust-only variable
  fixture missing LLVM's required varFlags field; no Python bug was found.
- Seven new tests cover native flags/edges/byte names, forward/cyclic graphs,
  aliases/vtables, foreign handles, source shapes/ranges/profile conflicts,
  28-bit frequency storage, incoming-kind failures and atomic edits. Final gates:
  138 tests across three targets in /tmp/llparse_global_summary_final_tests.log;
  all-target Clippy with warnings denied in
  /tmp/llparse_global_summary_complete_clippy.log; example build, formatting and
  diff checks pass. No transformation logic changed.
- Captured the previous executable before rebuilding. All nine annotated
  positive global-summary corpus cases pass before and after; reports:
  /tmp/llparse_global_summary_before.json and
  /tmp/llparse_global_summary_complete.json. The previous twelve summary-containing
  corpus cases also retain verified print/reparse stability:
  /tmp/llparse_global_summary_complete_prior_corpus.json.
- Function TypeIdInfo/Parameters/Allocations/Callsites extension bodies still
  retain generic field trees and basic reference checks. Parameter offset ranges
  remain unsupported by that reader. Top-level type-ID/compatible-vtable payloads
  also remain generic. Those semantic schemas and their deeper reference rules
  are the next migration work, not completed by this commit.

## 2026-10-17 — Native function type-ID and memory-profile schemas

- Replaced the function extension vector with direct semantic fields. Optional
  FunctionTypeIdInfo distinguishes raw GUIDs from linked SummaryTypeId identities
  and exposes all five LLVM type-test/virtual-call categories. Virtual functions
  carry a type identity and offset; constant virtual calls add unsigned arguments.
  type_ids() visits every identity without decoding fields or losing repeats.
- Added native allocation/version/context and callsite records. Allocation kinds
  use four bounded tags; memory profiles store actual u64 stack IDs, and callsites
  store optional callees plus u32 clone numbers. Nullable distributed-index
  callsites keep their profile data. Required nested lists are checked before
  publication; source unsigned decoding matches LLParser.cpp, including saturated
  u64 values and rejected u32 overflows. Source duplicate lists concatenate into
  semantic categories; printing canonicalizes their order and preserves contents.
- Native verification and publication now check every type-ID reference against
  type-ID or compatible-vtable entry kinds, and every callsite target against
  global-value kinds. Existing incoming checks apply when filling forward nodes
  or editing targets. Foreign handles, wrong kinds and incomplete profile records
  fail before changing allocations, items or installed data.
- Added seven tests for native construction without source field trees, all
  type-ID positions, forward/cyclic links, raw GUID/offset/argument limits,
  nullable callsites, memory-profile lists, failed edits, source schemas and
  semantic normalization. Fixed two new test-fixture expectations during the
  initial run: one missing closing parenthesis and the diagnostic location of a
  forward target whose wrong kind becomes known at its definition. Final focused
  suite: 145 tests across four targets in /tmp/llparse_nested_summary_final_tests.log.
  All-target check and Clippy with warnings denied pass:
  /tmp/llparse_nested_summary_check.log and /tmp/llparse_nested_summary_clippy.log.
  The roundtrip example rebuild, formatting and diff checks also pass.
- Verified corpus stability remains 9/9 global-summary cases, including LLVM's
  complete type-ID and memprof Assembler fixtures, and 12/12 previous summary
  cases. Reports: /tmp/llparse_nested_summary_global_corpus.json and
  /tmp/llparse_nested_summary_prior_corpus.json. No transformation logic changed
  and no new Python bug was found.
- Function parameter accesses still use a generic field list and do not yet
  support source offset ranges. Top-level type-ID/compatible-vtable payloads
  also remain generic. Cross-record cloning consistency and deeper summary
  semantics are not claimed complete by these local schema checks.

## 2026-10-17 — Correct signed hexadecimal token widths

- Parameter-range source auditing exposed an existing Rust literal-reader bug:
  s0x080 was decoded as positive 128 by counting leading hexadecimal digits.
  LLVM's pinned LLLexer.cpp truncates tokens to their active bit width before
  applying signedness, making s0x080 negative 128 and s0x7f negative 1.
- Corrected the shared source codec and its old positive expectation. Added
  coverage for leading zeros, zero, low/high active bits, arbitrarily wide
  signed magnitudes, native constant interning, LLVM type truncation and verified
  global/instruction roundtrips. The focused text-boundary/value-graph targets
  pass: /tmp/llparse_signed_hex_tests.log. Formatting and diff checks pass.
- Python Scanner was directly checked with six signed/unsigned examples at
  the pinned Python revision and already agrees with LLVM. This was a Rust bug;
  no new entry in doc/python_bugs.md is warranted. The remaining parameter
  schema work continues separately.

## 2026-10-17 — Native parameter summaries and exact offset ranges

- Function parameters now contain SummaryParameterAccess and SummaryParameterCall
  records, with native u64 parameter numbers, linked/access-qualified callees and
  SummaryOffsetRange sets. This removes the last generic field tree from function
  summaries. Native publication/edits check callee ownership and global-value
  kinds, including incoming references when forward targets are filled or edited.
- Added an exact 64-bit modular range type with explicit EMPTY/FULL, conservative
  full default, checked half-open and signed-inclusive construction, membership,
  cardinality, exact endpoints and signed bounding queries. The native semantic
  API has no source parser/formatter dependency and cannot construct ambiguous
  equal-endpoint intervals. Wrapping holes remain part of range identity.
- The reader supports LLVM bracketed offset ranges, arbitrary-width decimal and
  signed/unsigned hexadecimal inputs, with 64-bit truncation for offsets versus
  u64 saturation for parameter indices. Repeated params lists concatenate.
  Summary unsigned fields now also accept u0x tokens, as LLVM's integer lexer
  allows. The printer emits exact modular endpoints, not their lossy signed hull.
- Added doc/llvm_bugs.md for two pinned LLVM source discrepancies: full-domain
  range printing/readback becomes empty, and signed-wrapping range printing loses
  holes. These are source-derived findings, not runtime LLVM comparisons. Rust
  accepts the LLVM writer's conventional full-domain input as full and emits the
  pinned reader's full sentinel [-1, -2]; empty emits [0, -1]. This deliberate
  compatibility handling is covered by native/source regressions.
- Eight new tests cover native range operations, signed boundaries, empty/full
  and wrapping sets, linked parameter calls, source numeric/schema rules,
  foreign/wrong-kind targets, failed edits and verified exact-set roundtrips.
  Final focused gates pass 159 tests across six targets:
  /tmp/llparse_parameter_summary_tests.log. All-target check and Clippy with
  warnings denied pass: /tmp/llparse_parameter_summary_check.log and
  /tmp/llparse_parameter_summary_clippy.log. Example rebuild, formatting and diff
  checks pass as well.
- Extracted fifteen distinct exact offset pairs from LLVM FileCheck annotations
  in Bitcode/thinlto-function-summary-paramaccess.ll and
  Analysis/StackSafetyAnalysis/ipa.ll into standalone summary inputs. The previous
  executable rejected all fifteen; the new reader verifies stable roundtrips for
  15/15. These are annotation-derived inputs, not the original fixtures assembled.
  Origins/inputs: /tmp/llparse_parameter_range_inputs.json; before/after reports:
  /tmp/llparse_parameter_range_{before,after}.json. Global-summary replay remains
  9/9 and Assembler replay 216/216:
  /tmp/llparse_parameter_summary_{global,assembler}_corpus.json. No transformation
  logic changed and no new Python bug was found.
- Top-level type-ID and compatible-vtable payloads remain the generic ThinLTO
  representations. Their schemas and deeper summary consistency remain open;
  full LLVM-IR expressiveness and general LSR parity are not claimed complete.

## 2026-10-17 — Native type-ID resolutions and compatible-vtable payloads

- Replaced the remaining generic ThinLTO payloads with TypeIdSummary,
  TypeTestResolution, DevirtualizationResolution, ArgumentResolution and
  CompatibleVTableSummary records. Resolution kinds use closed enums (six type
  tests, three devirtualization kinds, four argument-resolution kinds). Fields
  use native u8/u32/u64 widths and actual byte strings. Ordered maps key
  devirtualizations by offset and argument vector, with LLVM's last-duplicate-wins
  source normalization and deterministic key ordering.
- Compatible vtables retain ordered address-point offsets and linked,
  access-qualified global-value targets. Forward fills and native edits check
  both outgoing and existing incoming kinds before mutation. Cycles through
  function type-ID information remain handle graphs. Clearing a compatibility
  list retains its type identity; failed foreign/wrong-kind edits preserve state.
- Removed SummaryValue, SummaryField and their generic reader/printer/checker.
  Readers directly construct typed payloads; shared helpers handle only lexical
  fields, numbers and references. Printers retain every native scalar/name field,
  including non-default fields a current resolution kind may ignore, and escape
  arbitrary byte strings. Audit: /tmp/llparse_type_summary_audit.json reports zero
  generic summary tree/codec references across Rust sources and tests.
- Empty argument-vector keys and empty compatibility lists remain representable
  and roundtrip. Added LLVM-003 to doc/llvm_bugs.md: the pinned LLVM writer emits
  these collections, but reader do-loops reject them. This is a source-derived
  discrepancy, not an LLVM executable comparison. No new Python bug was found.
- Eight tests cover all kind inventories and payload fields, integer limits,
  map normalization, defaults, byte names, empty collections, source schemas,
  foreign/forward/cyclic references and native edit guarantees. Focused gates
  pass 167 tests across seven targets in /tmp/llparse_type_summary_focused.log.
  All-target Clippy with warnings denied and the roundtrip example build pass:
  /tmp/llparse_type_summary_clippy.log and /tmp/llparse_type_summary_build.log.
- Four verified corpus replays retain identical per-file acceptance: Assembler
  216/216, Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the
  same twenty-two failures. Reports: /tmp/llparse_type_summary_{assembler,
  transforms,bench,mixed}.json. No transformation logic changed.
- The generic representation migration is complete; full LLVM coverage is not.
  Source review also found distributed aliases whose omitted aliasee is emitted
  as null. The current native alias requires a reference and the Rust reproducer
  /tmp/llparse_distributed_alias.ll fails with expected summary reference. This
  separate coverage fix precedes the larger metadata payload-edit API. LLVM's
  corresponding writer/reader discrepancy is recorded as LLVM-004.
- The complete Rust suite passed with --no-fail-fast: 824 tests across 110
  targets, including both doctests. Evidence: /tmp/llparse_type_summary_full.log.
  This is the final full-suite gate for retiring the generic summary model;
  formatting and diff checks also pass.

## 2026-10-17 — Omitted distributed alias targets

- Changed native summary aliases to Option<SummaryReference>. None records the
  omitted target-summary state emitted by LLVM's distributed-index writer as
  aliasee: null. The reader/printer now preserve this state without allocating
  an invented target or weakening required module/flag validation.
- Some targets retain ownership, kind, same-module definition and forward-fill
  checks. Native edits may install or clear a target while preserving alias
  identity and item order. Clearing a relationship permits later target-kind
  edits; rejected reinstallations leave the omitted state intact. An unresolved
  Some target still prevents final verification, unlike explicit None.
- Migrated existing alias construction tests and added three regressions for
  native/source roundtrips, target lifecycle/atomic edits, malformed null forms,
  wrong modules and preservation of present-target checks. Focused gates pass
  151 tests across four targets: /tmp/llparse_distributed_alias_tests.log.
  All-target Clippy with warnings denied and the roundtrip example build pass:
  /tmp/llparse_distributed_alias_clippy.log and
  /tmp/llparse_distributed_alias_build.log. Formatting and diff checks pass.
- The previously failing /tmp/llparse_distributed_alias.ll now has a verified
  stable roundtrip. Existing global-summary corpus replay remains 9/9:
  /tmp/llparse_distributed_alias_corpus.json. The prior full-suite gate remains
  recorded for the generic-tree retirement; this narrow follow-up uses the
  focused runtime gates and all-target compilation/linting rather than claiming
  a new full-suite run.
- Updated LLVM-004's Rust status in doc/llvm_bugs.md. The pinned LLVM reader's
  source discrepancy remains unchanged; no LLVM runtime comparison or new
  Python bug is claimed. Checked metadata payload editing is next.

## 2026-10-17 — Checked metadata payload/field edits and native graph printing

- set_metadata_data now fills inline shells or replaces installed inline/numbered
  payloads while retaining MetadataId, number and module-item position. Added
  rewrite_metadata_data for joint payload/type/value-link edits, and
  set_debug_metadata_field for schema-checked replacement/removal of named fields.
  Numbered shells still first use define_metadata for one-time publication.
- Reused LLVM operand slots keep their IDs while moving among sparse field
  positions. Removed slots retire and unlink uses. New slots may be staged with
  add_metadata_value_operand; failed edits restore their previous index/link
  state. Duplicate payload slots, foreign owners/values/types and conflicting
  assignments fail. Retained unchanged links keep reverse-use order. Rollback
  restores payloads/distinctness, operand states, exact use vectors and hints;
  identical edits preserve hints, while real successful changes invalidate them.
- Final-state validation walks the edited node's descendants and checks their
  complete publication roots, including shared/cyclic ancestry and metadata
  wrappers. This catches local-value publication through changed node edges even
  when the edited node has no direct LLVM input. Forward nodes and unfilled
  inputs still permit staged construction. Removed an unrelated IFunc-completion
  check from metadata_local_scope; verification still requires that forward
  definition, without blocking independent local edits during construction.
- Added native MetadataNodeData::values, Module::metadata_nodes and public
  value_function queries for field traversal, arena traversal and value/wrapper
  function scope without source-name lookup.
- The first cyclic payload test exposed recursive overflow in anonymous metadata
  printing. Added an iterative assembly-slot plan over published metadata: it
  numbers anonymous cycles/paths into cycles and safe shared nodes, reserves all
  existing numbers, and emits generated definitions after original items. Native
  node numbers, handles and item order stay untouched. Shared anonymous distinct
  nodes retain one identity after reparse. Unpublished nodes are not emitted;
  local-value cycles that cannot be hoisted yield CrossFunction instead of an
  overflow. This and the forward-IFunc issue were Rust issues; no new Python bug
  was found or inferred.
- Fourteen new tests cover sparse moves/retirement/addition, RAUW, joint type/link
  changes, schemas/field edits, no-ops/hints, exact failed-edit restoration,
  new-slot retries, shared/cyclic scope checks, numbered/named/wrapper roots,
  forward staging, shared print identity and print scope diagnostics. Final
  focused gates pass 154 tests across four targets:
  /tmp/llparse_metadata_payload_complete_tests.log. All-target Clippy with
  warnings denied and the roundtrip example rebuild pass:
  /tmp/llparse_metadata_payload_complete_clippy.log and
  /tmp/llparse_metadata_payload_complete_build.log.
- Corpus replays retain identical per-file acceptance: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the same
  twenty-two failures. Reports: /tmp/llparse_metadata_payload_{assembler,
  transforms,bench,mixed}.json. No transformation logic changed.
- This closes the planned native metadata-editing gap. Deeper debug referent
  classes/defaults/expression semantics remain open. P2's reader/printer boundary
  audit is next, including compound codecs and remaining spelling flags such as
  metadata tuples' bare flag; full LLVM-IR expressiveness is not claimed complete.
- The complete Rust suite passed with --no-fail-fast: 841 tests across 111
  targets, including both doctests. Evidence: /tmp/llparse_metadata_payload_full.log.
  Formatting and diff checks pass. No further full-suite process is pending.

## 2026-10-17 — Final semantic/I/O boundary migration

- Moved compound FP-class mask and calling-convention decoding/formatting from
  llvm_ir into explicit llvm_parse/llvm_print APIs, with private shared alias
  tables. Masks retain native bit/class operations; calling conventions retain
  numeric identities and gain RISC-V vector-length construction/query methods.
  Module parsing now constructs RISC-V conventions directly instead of formatting
  and reparsing a string. Signed vector-length tokens are rejected consistently.
- Removed metadata tuples' bare spelling flag. Legacy bare tuple input remains
  accepted; the semantic payload stores operands and output is canonical !{...}.
  Existing native constructors were migrated. Empty FP masks serialize as numeric
  zero for standalone codec roundtrips; nofpclass still rejects empty masks.
- Added boundary regressions over all 1024 mask values and calling-convention
  identities, every native RISC-V vector length, malformed fragments and legacy
  tuple canonicalization. Focused gates pass 153 tests across four targets:
  /tmp/llparse_final_boundary_focused.log. All-target Clippy with warnings denied
  and the three example builds pass: /tmp/llparse_final_boundary_clippy.log and
  /tmp/llparse_final_boundary_build.log.
- Added examples/native_ir.rs: native function/instruction/metadata construction,
  ownership/use inspection, RAUW updating instruction and metadata inputs, and
  real dead-code elimination before final serialization. The output
  /tmp/llparse_native_ir.ll passes verified stable roundtrip. The introductory
  IR doctest now also constructs its function without reading source.
- Audited compound codecs, string fields, keyword helpers and production source
  dependencies. No production IR/pass imports or calls reader/printer codecs;
  IR-source references are documentation or cfg(test), and the sole pass format
  operation generates a GEP debug name. Legitimate byte/string data, diagnostics,
  intrinsic names and bounded enum lookups are classified in llvm_ir_model.md.
  Audit evidence: /tmp/llparse_final_boundary_audit.json and companion search files.
- Four corpus replays preserve identical acceptance per file: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the same
  twenty-two failures. Reports: /tmp/llparse_final_boundary_{assembler,transforms,
  bench,mixed}.json. The Python strength-reduction fixture comparison retains
  18/19 matches when local debug names are ignored; the sole exact-output diff is
  equivalent e-i64:64 versus canonical i64:64 layout spelling. There are no Rust
  execution errors or Python unsupported cases. Raw debug-name diffs are also
  retained in /tmp/llparse_final_boundary_python_lsr.log; the numbered comparison
  is /tmp/llparse_final_boundary_python_lsr_numbered.log. No pass logic changed.
- The complete Rust suite passed with --no-fail-fast: 844 tests across 111
  targets, including both doctests. Evidence: /tmp/llparse_final_boundary_full.log.
  Formatting and diff checks pass. This completes P2 and the planned textual
  representation cleanup. Full LLVM coverage, deeper debug semantics and the
  general strength-reduction solver remain open; the broad IR goal stays active.
## 2026-10-17 — Checked erasure of mixed global-symbol graphs

- Added erase_global_values for mixed function, global-variable, alias and ifunc
  sets. Recursive calls/initializers and references between selected categories
  can retire together. This extends the existing complete-function transaction;
  erase_functions now delegates to it. Added typed erase_globals/erase_global and
  erase_indirect_symbols/erase_indirect_symbol conveniences. Non-symbol ValueIds
  return InvalidGlobalValue; stale and foreign handles retain their own errors.
- Global and indirect-symbol arenas now use vacant retired slots, matching the
  function arena. Accessors reject retired IDs and iterators skip them. New
  allocations never reuse those IDs. Updated type binding/type validation,
  global attributes, comdat checks and metadata-scope walks to ignore retired
  slots while continuing to validate surviving objects.
- Preflight discovers dependent constants and metadata-value wrappers and checks
  all owned operand roles, reciprocal uses and external consumers. Failure and
  empty selections preserve state. Success retires owned slots/objects/values,
  releases names and filters reverse uses without disturbing surviving order.
  Ordinary input constants, context metadata, groups and comdats survive.
  Metadata/debug/outside symbol users must be explicitly repaired first. Staged
  unfilled initializers/targets can be torn down. Installed use-order directives
  expire; unfinished module directives with no target remain staged.
- Eight integration regressions cover native mutual initializers and dependent
  wrappers/constants, mixed function/global/alias/ifunc retirement, shared live
  inputs, metadata/call/global blockers, staged/foreign/stale/wrong-kind handles,
  vacant-slot traversal/type binding, name reuse, blockaddresses and active hints.
  Added internal mixed-selection corruption checks for absent/duplicate reverse
  links, asserting exact state preservation. Final focused gates pass 33 tests:
  /tmp/llparse_symbol_erasure_complete_focused.log. All-target Clippy with warnings
  denied and the roundtrip example build pass: /tmp/llparse_symbol_erasure_clippy.log
  and /tmp/llparse_symbol_erasure_build.log.
- A test initially expected unfinished module hints to expire; source inspection
  showed they deliberately remain staged. Replaced that assertion with an actual
  active-directive regression. The queued full run was cancelled before running
  tests, then the corrected focused gate passed before starting the final run.
  No LLVM/Python bug or pass-algorithm change is claimed.
- The complete Rust suite passed with --no-fail-fast: 853 tests across 112
  targets, including both doctests. Evidence: /tmp/llparse_symbol_erasure_full.log.
  Formatting and diff checks pass. Four corpus replays preserve identical per-file
  acceptance: Assembler 216/216, Transforms 350/350, benchmark 250/250 and mixed
  LLVM 328/350 with the same twenty-two failures. Reports:
  /tmp/llparse_symbol_erasure_{assembler,transforms,bench,mixed}.json. This closes
  the checked global-symbol erasure gap; broader LLVM coverage and deeper
  semantics remain open, and the broad IR goal remains active.
## 2026-10-17 — Native global initializer and definition transitions

- Added set_global_initializer to promote declarations, replace initializers and
  demote definitions while preserving global/value identity, name, incoming uses,
  item position, alignment, mutability, attributes and metadata. Existing slots
  are reused while present; demotion retires the slot and later promotion uses
  a fresh slot. Staged unfilled slots can be filled or retired.
- Added set_global_properties_and_initializer for joint final-state validation.
  An external declaration can become an internal definition, and an internal
  definition can become an external declaration, without an invalid intermediate
  state. Existing property validation is shared. Address space and value type
  remain fixed; full LLVM linkage/attribute/builtin-global verification is still
  separate work rather than an implied guarantee of this API.
- Both APIs check ownership, types, global-constant value kinds, slot roles and
  reciprocal links before mutation. Failed and identical edits retain state,
  reverse-use order and hints. Success updates only changed links, retains input
  constants and invalidates installed use-list directives.
- Fixed the shared ordinary global operand checker to reject nonconstant value
  kinds such as InlineAsm. It previously checked only scope/type and could accept
  a native pointer-valued assembly object. Pinned LLVM source has InlineAsm as a
  Value subclass (include/llvm/IR/InlineAsm.h:34), and GlobalVariable initializer
  accessors/setInitializer take Constants (include/llvm/IR/GlobalVariable.h and
  lib/IR/Globals.cpp:459). This is a Rust validation gap; no Python bug or LLVM
  runtime comparison is claimed.
- Six integration tests cover full declaration/definition/initializer lifecycles,
  stable users and slots, joint linkage edits, foreign/local/wrong-type/address-
  space failures, staged/stale handles, assembly rejection and hint/no-op behavior.
  An internal corruption regression checks owner/index/absent/duplicate/spurious
  reverse links and exact failed-edit state preservation. Focused gates pass
  151 tests across four targets: /tmp/llparse_global_edits_complete_focused.log.
  All-target Clippy with warnings denied and the roundtrip example build pass:
  /tmp/llparse_global_edits_clippy.log and /tmp/llparse_global_edits_build.log.
- Final native/lib tests pass 17/17 after lint-only changes:
  /tmp/llparse_global_edits_final_tests.log. Four corpus replays retain identical
  per-file acceptance: Assembler 216/216, Transforms 350/350, benchmark 250/250,
  mixed LLVM 328/350 with the same twenty-two failures. Reports:
  /tmp/llparse_global_edits_{assembler,transforms,bench,mixed}.json. Formatting and
  diff checks pass. The prior complete 853-test suite remains recorded under
  symbol erasure; this bounded follow-up uses focused runtime tests, all-target
  linting and corpus replay rather than claiming another full-suite run.
## 2026-10-17 — Common/appending global validation and native null queries

- Enforced common globals' mutable/zero-initializer/no-comdat constraints and
  appending globals' array value types. Declarations and available-externally
  global definitions cannot have comdats. Shape checks are shared by native
  construction, property edits, initializer edits and verification; staged
  unresolved type aliases are checked once resolved during final verification.
  The pinned LLVM rules are in lib/IR/Verifier.cpp:771-839, revision
  096d061c1c2f91edef7186bd8b61067020f49898.
- Added constant_is_null_value, a nonmutating native query returning Some(true)
  for null/positive zero, Some(false) for known non-null constant forms, and None
  for unevaluated expressions. The memoized classifier handles aggregates, data
  arrays, splats, supported integer expressions, null-preserving casts and
  zero-index GEPs from null. Negative floating zero, undef/poison and symbol
  addresses are not null forms. Address-space casts are not assumed to preserve
  zero. This follows LLVM's normalized Constant::isNullValue intent, not runtime
  value-range reasoning; full floating/target-dependent folding remains open.
- Added checked set_global_constant, retaining identities, uses and hints while
  rejecting constant common definitions. Direct and transitive constant-operand
  edits now recheck common initializers against the final graph. Comparison
  predicate edits also validate dependent users and restore the old predicate on
  failure; identical predicates are no-ops and real successful changes invalidate
  installed use hints. This closes a separate mutation path around the guard.
- Seven new regressions cover source validity, scalar/aggregate/cast/GEP zeros,
  nonzero/negative-zero/undef/poison rejection, shape preflight, mutability,
  comdats, joint final-state edits, exact failure preservation, dependent operand
  batches, comparison-predicate rollback and side-effect-free null queries.
  Final focused gates pass 144 tests across four targets:
  /tmp/llparse_global_rules_complete_focused.log. Additional comparison,
  constructor/use-list normalization and scalar/vector folding gates pass 28
  tests across four targets: /tmp/llparse_global_rules_constant_tests.log.
- All-target Clippy with warnings denied and the roundtrip example rebuild pass:
  /tmp/llparse_global_rules_clippy.log and /tmp/llparse_global_rules_build.log.
  Four corpus replays preserve identical acceptance per file: Assembler 216/216,
  Transforms 350/350, benchmark 250/250, mixed LLVM 328/350 with the same twenty-two
  failures. Reports: /tmp/llparse_global_rules_{assembler,transforms,bench,mixed}.json.
  Formatting and diff checks pass. This bounded follow-up does not claim a new
  full-suite run or a new Python/LLVM bug.
- The native expression test exposed an existing printer normalization gap:
  a native sub(1, 1) DAG prints as an expression, then the reader folds it to
  literal zero. The semantic roundtrip is correct; byte-exact first-print
  stability is incomplete. The regression checks the semantic zero and stable
  normalized reprint, and the limitation is documented in llvm_ir_model.md.
  Native constant printer canonicalization, including its use-list traversal
  effects, is a concrete next step; broad LLVM expressiveness remains ongoing.
## 2026-10-17 — Native scalar constant print normalization and use-list projection

- Added nonmutating fold_scalar_constant with ScalarConstantFold::Literal,
  Value and Unevaluated results, sharing the existing scalar integer and floating
  bitcast constructors. Integer i1 results normalize to Bool; same-type bitcasts
  expose their inputs. Materialization consumes the same query while preserving
  stable existing literal handles. Querying/printing never allocates module arena
  values, edits caches/uses/names or invalidates native hints.
- The printer now emits supported scalar expression folds as literals, undef or
  poison, and resolves same-type cast chains iteratively. Unsupported/symbolic
  forms (including target-dependent nonzero PPC double-double bitcasts) retain
  structured spelling. Empty aggregates remain structural constants even though
  they have no inputs. The previously documented native sub(1, 1) print/reparse
  difference is fixed; the common-global test now requires stable first output.
- Added a temporary typed serialization plan following printed value/metadata
  roots. It groups literal identities and typed expression shapes after child
  normalization, counts each serialized constant User's input slots once, and
  compares visible slots with native ordinary uses before emitting use hints.
  Hints affected by literal/parent-expression merging, eliminated inputs or
  unpublished context graphs are omitted without changing the native directive.
  Unrelated hints survive, as can a folded target's hint with unchanged inputs.
- A new regression reproduced a second-order merge: two distinct symbolic
  parents become identical after a scalar child folds. The initial plan emitted
  a phantom two-use directive and reparsing failed with InvalidUseListOrder:
  /tmp/llparse_constant_print_parent_repro.log. Stopped the running full gate,
  added typed parent-shape interning and reran the focused gate before starting
  the final full run. This was a new Rust implementation issue, not a Python bug.
- Nine native regressions cover scalar wrapping, Bool results, constructor
  no-wrap refinements, poison propagation, exact floating bits, identity chains,
  symbolic expressions, literal merges, metadata-only publication, dead context
  users, preserved/suppressed hints, parent merges and failed cycle edits. Print
  tests assert exact module state preservation and stable first-print/reparse.
  Existing graph tests retain link/rollback checks with canonical output
  expectations. Final focused gates pass 153 tests across four targets:
  /tmp/llparse_constant_print_complete_focused.log. All-target Clippy with warnings
  denied and both example rebuilds pass: /tmp/llparse_constant_print_final_clippy.log
  and /tmp/llparse_constant_print_build.log.
- Four corpus replays retain identical per-file acceptance: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the same
  twenty-two failures. Reports: /tmp/llparse_constant_print_{assembler,transforms,
  bench,mixed}.json. Python strength-reduction fixtures retain 18/19 matches when
  local names are ignored, with the sole equivalent e-i64:64 versus canonical
  i64:64 layout diff, no Rust execution errors and no Python unsupported inputs:
  /tmp/llparse_constant_print_python_lsr.log. No pass algorithm changed.
- The complete Rust suite passed with --no-fail-fast: 876 tests across 115
  targets, including both doctests. Evidence: /tmp/llparse_constant_print_full.log.
  Formatting and diff checks pass. A separate native staging probe found that
  the new census rejects an unresolved numbered metadata reference in unverified
  diagnostic output (/tmp/llparse_pending_metadata_print.log). A narrow follow-up
  will preserve that existing diagnostic behavior; verified printing still
  requires completed metadata. Full pointer/vector/floating canonicalization,
  LLVM-wide validation and the general strength-reduction solver remain open;
  the broad IR goal stays active.

## 2026-10-17 — Preserve pending metadata in unverified print diagnostics

- Follow-up to b5fe4ca: the constant-use census now skips unfinished numbered
  metadata payloads, allowing the existing unverified printer to emit references
  such as !tag !42 without inventing a definition. Anonymous unfinished nodes
  still return InvalidMetadata, and verified output still requires completed
  published metadata. Once the numbered definition is filled, ordinary verified
  normalization and stable printing resume.
- Added a regression checking linked staging, verified rejection, unchanged
  module state, absence of invented definitions, completion and anonymous-node
  rejection. Focused gates pass 150 tests across native constant printing,
  metadata payload edits and the value graph:
  /tmp/llparse_pending_metadata_print_tests.log. This is a narrow diagnostic
  correction after b5fe4ca's recorded full-suite gate, not a new full-suite run.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_pending_metadata_print_clippy.log. Formatting and diff checks pass.
## 2026-10-17 — Enforce LLVM Constant input categories throughout the graph

- Reproduced a native validation gap: add_cast_constant accepted pointer-valued
  InlineAsm as an operand, returning a new constant rather than InvalidConstant.
  Before-fix evidence: /tmp/llparse_constant_inputs_before.log. Pointer type and
  absence of function-local scope do not make an LLVM Value a Constant. LLVM's
  Constants.h:1145 takes Constant* for getCast; InlineAsm.h:34 derives InlineAsm
  from Value, while GlobalValue.h:48 derives addresses from Constant. These are
  source checks against the pinned checkout, not an LLVM runtime comparison or
  a confirmed Python bug.
- Added Value::is_constant for the bounded LLVM category: literal/expression,
  global, function, alias and ifunc values. This is independent of a global's
  mutable/constant storage flag and independent of the optional literal/expression
  payload on Value. Inline assembly, locals, blocks and metadata wrappers are not
  Constants. Blockaddress keeps its dedicated function/block-label operand roles.
- Added one shared kind/scope check for constant operands. Splat, aggregate, GEP,
  vector-operation, pointer-authentication, cast, binary and comparison builders
  now preflight it before allocation/interning. Symbol modifiers already have a
  stricter symbol-kind check. Ordinary operand edits, batch edits/RAUW, global
  initializers, function data, alias/ifunc targets and verification share the
  guard. Failed kind checks preserve arenas, caches, names, reverse-use order and
  hints; foreign/stale/local inputs retain ownership/scope diagnostics.
- Six integration regressions cover all pointer-constant builder families,
  exact failed-construction state, ordinary/batch/RAUW rejection, alias/ifunc
  targets, address-category queries, valid blockaddress labels and checked
  foreign/stale/local errors. An internal verifier regression constructs the
  formerly accepted cast with reciprocal links and verifies semantic rejection.
  Final focused gates pass 158 tests across five targets:
  /tmp/llparse_constant_inputs_complete_focused.log. All-target Clippy with
  warnings denied and the roundtrip example build pass:
  /tmp/llparse_constant_inputs_clippy.log and /tmp/llparse_constant_inputs_build.log.
- Four corpus replays preserve identical per-file acceptance: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the same
  twenty-two failures. Reports: /tmp/llparse_constant_inputs_{assembler,transforms,
  bench,mixed}.json. Formatting and diff checks pass. This bounded validation
  follow-up uses focused runtime gates and all-target linting; the preceding
  full-suite gate remains recorded under b5fe4ca rather than claiming a new one.

## 2026-10-17 — Restrict inline assembly to call-target value roles

- Reproduced a native constructor accepting ret ptr <InlineAsm>, even though
  LLVM's Verifier.cpp:5039 permits InlineAsm only in a CallBase's called operand:
  /tmp/llparse_inline_asm_uses_before.log. Added InvalidInlineAsmUse and placed
  the role guard in the shared instruction operand checker, used by both edits
  and final verification. A verifier regression caught that final verification
  called this checker directly rather than the assignment wrapper; moving the
  guard there closes both paths.
- Assembly remains valid as the callee of call/invoke/callbr. Loading, storing,
  returning, casting, selecting, passing or bundling the assembly object as
  pointer data is rejected. Values produced by assembly calls retain normal SSA
  data roles. Complete constructors and existing ordinary/batch/RAUW, call-edit
  and rewrite transactions preserve state on failure.
- Rejected InlineAsm in ValueAsMetadata construction and typed metadata slots,
  including joint metadata rewrites. LLVM Metadata.cpp::ValueAsMetadata::get
  requires Constant/Argument/Instruction values and excludes InlineAsm. Wrapper
  construction checks this before allocation; metadata edits use the shared
  assignment validator and preserve their rollback guarantees.
- A shared-assembly use-list regression also reproduced invalid serialized
  directives: /tmp/llparse_inline_asm_hint_before.log. The printer now omits hints
  targeting an assembly object, which has no standalone address spelling, while
  retaining native directive activity and use order. This is an optional spelling
  decision and does not erase native values or uses.
- Seven integration regressions cover constructor rollback (including named
  results), pointer data roles, batches/RAUW, argument/bundle/call edits, rewrites,
  metadata wrappers/fields, valid call/invoke/callbr, pointer results and use hints.
  Constructor snapshots compare names by value ID rather than private hash-map
  iteration order. An internal semantic-verifier regression builds the rejected
  return with reciprocal links and checks InvalidInlineAsmUse.
- Final focused gates pass 168 tests across six targets:
  /tmp/llparse_inline_asm_uses_complete_focused.log. All-target Clippy with warnings
  denied and the roundtrip example rebuild pass:
  /tmp/llparse_inline_asm_uses_clippy.log and /tmp/llparse_inline_asm_uses_build.log.
  Formatting and diff checks pass. No Python bug or LLVM runtime comparison is
  claimed; deeper target-specific constraint validation remains open.
- Four corpus replays preserve identical per-file acceptance: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the same
  twenty-two failures. Reports: /tmp/llparse_inline_asm_uses_{assembler,transforms,
  bench,mixed}.json. This bounded role-validation follow-up uses focused runtime
  gates and all-target linting rather than claiming a new complete-suite run.

## 2026-10-17 — Native ifunc resolver queries and checked edits

- Added Module::ifunc_resolver_function, an iterative, cycle-safe identity query
  following aliases, pointer bitcasts/address-space casts and all-zero GEPs.
  Unfilled paths return BrokenLink; completed nonfunction/cyclic paths return
  None. Alias IDs, foreign handles and stale handles retain checked errors.
- Target assignment and final verification now require resolver function
  definitions returning scalar pointers. Declarations, available_externally
  definitions, nonfunction targets and nonzero GEP offsets are rejected; ifunc
  linkage also excludes available_externally. Pending alias targets and function
  bodies remain constructible. Parameters, variadic resolvers and pointer return
  address spaces are unrestricted, matching the pinned LLVM opaque-pointer rules.
- Constant and alias edits follow reciprocal uses to revalidate dependent ifuncs.
  Direct assignments, batches, RAUW and comparison-predicate edits validate the
  final graph and preserve operand links, reverse-use ordering and use-list hints
  on rejection. Joint edits may bypass an invalidated old resolver expression.
  Resolver function linkage edits preflight affected ifunc consumers. Explicit
  clear_operand remains a construction/teardown operation.
- Rules were checked against the local LLVM sources: lib/IR/Verifier.cpp's
  visitGlobalIFunc, lib/IR/Globals.cpp's getResolverFunction, lib/IR/Value.cpp's
  PSK_ZeroIndicesAndAliases and include/llvm/IR/GlobalIFunc.h's linkage rules.
  No LLVM runtime comparison or new Python bug is claimed.
- Eight public regressions cover native forward construction, query ownership,
  aliases/casts/GEPs, invalid kinds/linkage/signatures, rollback, final-state
  batches, predicate edits and RAUW with explicit use-list hints. An internal
  regression independently constructs a reciprocal but invalid resolver graph
  to check both the identity query and semantic verifier. The original failing
  null-resolver reproducer is recorded in /tmp/llparse_ifunc_resolvers_before.log.
- Focused runtime gates cover 184 distinct tests across seven targets: library,
  ifunc resolvers, metadata payload edits, symbol erasure, constant inputs, value
  graph and instruction rewrites. Evidence: /tmp/llparse_ifunc_resolvers_final_focused.log
  and /tmp/llparse_ifunc_resolvers_final_unit.log (the latter includes the final
  internal regression). All-target Clippy with warnings denied, formatting,
  diff checks and the roundtrip example build pass; logs use the same prefix
  with _clippy.log and _build.log. No new full-suite run is claimed.
- Four corpus replays retain identical per-file acceptance: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350 with the same
  twenty-two failures. Reports: /tmp/llparse_ifunc_resolvers_{assembler,transforms,
  bench,mixed}.json. All five positive LLVM Assembler/*ifunc*.ll fixtures also
  pass verified stable Rust roundtrips: /tmp/llparse_ifunc_resolvers_llvm.json.
  Broader alias semantics and complete LLVM coverage remain open.

## 2026-10-17 — Native pointer identity walks and returned-argument queries

- Added strip_pointer_casts, strip_pointer_casts_and_aliases and
  strip_pointer_casts_same_representation. They walk native instruction and
  constant forms of scalar pointer bitcasts, address-space casts and all-zero
  GEPs, plus returned call arguments. Alias following is explicit; the
  representation-preserving variant retains address-space casts. IFuncs remain
  endpoints. Nonzero/dynamic offsets, integer-pointer casts, PHIs, selects,
  freezes and pointer vectors are not stripped. These are identity queries,
  not arbitrary underlying-object/provenance or alias-interposition proofs.
- Added call_returned_argument for call/invoke/callbr, using bounded attribute
  tags and linked argument roles. Call-site returned attributes take precedence
  over inherited direct-function parameters. The latter require the existing
  matching-prototype called_function contract; aliases/casted callees and
  signature mismatches inherit none. Bundle inputs and destinations are excluded.
  Scalar integer returned arguments also work. Explicit argument queries can
  operate before filling a callee; traversed unfilled links report BrokenLink.
- Reused the general alias-following pointer walk for ifunc resolver identity
  and validation, deleting its separate traversal. Walks are iterative and stop
  at the first repeated value; staged graphs and foreign/stale handles retain
  checked errors. Queries leave the IR, reverse uses and names unchanged and
  observe subsequent edits directly. Native construction/RAUW and verified
  stable print/reparse are covered without source-based semantic operations.
- Semantics were checked against local LLVM lib/IR/Value.cpp's
  stripPointerCastsAndOffsets and lib/IR/Instructions.cpp's
  CallBase::getArgOperandWithAttribute. No LLVM runtime or Python comparison is
  claimed for these additive APIs.
- Eight pointer-query regressions pass. Focused runtime gates cover 168 distinct
  tests across six targets: library, call argument constraints, call edits,
  ifunc resolvers, pointer queries and value graph. Evidence:
  /tmp/llparse_pointer_queries_focused.log and /tmp/llparse_pointer_queries_final.log
  (the latter adds the final native construction/RAUW regression). All-target
  Clippy with warnings denied, formatting, diff checks and the roundtrip example
  build pass: /tmp/llparse_pointer_queries_{clippy,build}.log. This additive-query
  and traversal-sharing item does not claim a new full-suite run.
- Corpus replays retain identical per-file acceptance: Assembler 216/216,
  Transforms 350/350, benchmark 250/250 and mixed LLVM 328/350, with the same
  twenty-two failures. Reports: /tmp/llparse_pointer_queries_{assembler,transforms,
  bench,mixed}.json. The five positive LLVM ifunc assembler fixtures still pass
  verified stable Rust roundtrips: /tmp/llparse_pointer_queries_ifunc.json.

## 2026-10-17 — Contextual instruction effects and DCE eligibility

- Added instruction_may_have_side_effects, combining native memory writes,
  ordering/volatile dependencies, possible unwinding and lack of a willreturn
  guarantee. Explicit inline-assembly sideeffects remain observable even when
  call-site memory attributes are restrictive. This query does not establish
  speculation safety or satisfy structural requirements.
- Added instruction_is_removable_if_unused. It retains terminators, EH pads,
  token producers and metadata-argument calls (including historical debug
  intrinsics), then uses the combined memory/control effects. Native linked
  callee attributes and call-site restrictions supply contracts; unknown calls
  remain roots. No intrinsic/libcall semantics are inferred. The existing local
  Instruction query remains conservative; the Module query is contextual and
  assumes that the client has established no semantic uses remain.
- DCE now uses the Module query. It can remove unused calls proven to return,
  not unwind and not write memory, along with newly dead input trees. Ordinary
  and unordered atomic loads may disappear; ordered/volatile memory, stores,
  fences, VAArg, atomic RMW/cmpxchg, EH machinery and debug/control calls stay.
  Live pure-call results remain live; debug-only results become undef using the
  existing linked metadata/debug replacement path. No source strings are used
  for semantic construction, effect inspection or transformation.
- The original reproducer retained an unused memory(none)/nounwind/willreturn
  call and its input add, returning zero removals instead of two:
  /tmp/llparse_removal_queries_before.log. Seven new regressions cover contract
  combinations, indirect/alias call-site restrictions, bundles, ordering, assembly,
  EH/debug/control retention, live/debug-only results, native construction,
  attribute edits and checked foreign/stale/unfilled handles.
- Semantics were checked against local LLVM lib/IR/Instruction.cpp's
  mayHaveSideEffects, willReturn and memory queries, and lib/Transforms/Utils/Local.cpp's
  wouldInstructionBeTriviallyDead structural/effect checks. The Rust query is
  deliberately conservative for metadata-argument calls, token producers and
  explicitly effectful assembly; it does not implement LLVM's intrinsic or
  target-library special cases. No LLVM runtime comparison or Python bug is
  claimed.
- Focused runtime gates cover 42 distinct tests across six targets: removal
  queries, value passes, control effects, memory queries, convergence and inline
  assembly uses. Evidence: /tmp/llparse_removal_queries_focused.log and
  /tmp/llparse_removal_queries_native.log (the latter adds the final native
  construction/edit regression). All-target Clippy with warnings denied,
  formatting, diff checks and both roundtrip/strength-reduction example builds
  pass: /tmp/llparse_removal_queries_{clippy,build}.log.
- All four saved corpus selections retain identical per-file acceptance after
  DCE plus verified print/reparse: Assembler 216/216, Transforms 350/350,
  benchmark 250/250 and mixed LLVM 328/350 with the same twenty-two failures.
  DCE removes 128, 554, 0 and 690 instructions respectively (1,372 total).
  Reports: /tmp/llparse_removal_queries_{assembler,transforms,bench,mixed}.json.
  The Python strength-reduction fixture comparison remains 18/19 after ignoring
  local names; the sole difference is equivalent e-i64:64 versus canonical
  i64:64 layout spelling, with zero Rust failures or Python unsupported cases:
  /tmp/llparse_removal_queries_python_lsr.log.
- The full run exposed three failures sharing value_graph_byte_properties.ll:
  its ifunc resolver was only declared, contrary to the resolver definition
  contract added earlier. Commit 4dea6b7 gives it a pointer-returning definition
  without changing the byte-property assertions or symbol order. The repaired
  fixture passes verified stable printing exactly equal to source; all four
  llvm_byte_properties tests pass in
  /tmp/llparse_removal_queries_fixture_repair.log.
- Complete-suite coverage is 916 tests across 120 targets, including both
  doctests. The --no-fail-fast run completed with 913 passes and exactly the
  three old-fixture failures in llvm_byte_properties (exit 101); every other
  target passed. The corrected target's four tests all pass on rerun, covering
  the final state without repeating unaffected targets. Evidence:
  /tmp/llparse_removal_queries_full.log and
  /tmp/llparse_removal_queries_fixture_repair.log. This records the initial
  failure and successful repair explicitly rather than claiming a single green
  full-suite invocation.

## 2026-10-17 — Define existing function declarations through native APIs

- Added begin_function_definition and its joint-properties variant. Clients can
  supply a declaration's implementation while keeping the FunctionId, value,
  arguments, signature, calling convention, attributes/groups, metadata, callers,
  module item position and existing use-list hints. The operation returns an
  empty entry block; clients finish its instructions/terminator before verifying.
  Existing definitions are rejected. All validation precedes allocation, and
  foreign/stale handles retain checked errors.
- Joint property validation permits declaration-only linkage/storage to change
  directly to valid definition properties, including extern_weak/dllimport to
  internal, comdat membership and address-space changes without live symbol uses.
  Live function-value uses still forbid address-space changes. The native test
  builds an ifunc resolver from an existing declaration without replacing its
  identity or routing semantic data through a parser.
- Function properties now share checks in setters, definition transitions and
  final verification: external/extern_weak declarations, emitted definitions
  excluding extern_weak, no common/appending functions, no comdat for declarations
  or available_externally bodies, and local visibility/DLL-storage constraints.
  DLLimport requires default visibility, no explicit dso_local and a declaration
  or available_externally body; dllexport excludes hidden visibility. Alignment,
  address-space structure, comdat ownership and ifunc linkage restrictions retain
  their existing checked errors. Ordinary append_block uses the same allocation
  helper after its existing declaration check.
- The previous roundtrip binary accepted define common void @f(); the current
  one rejects it with InvalidFunctionProperties. Evidence:
  /tmp/llparse_function_definitions_{before,after}.log. Rules were checked against
  local LLVM lib/IR/Verifier.cpp's visitGlobalValue/visitFunction and linkage
  definitions in include/llvm/IR/GlobalValue.h. No LLVM runtime comparison or new
  Python bug is claimed.
- Seven public regressions cover caller/parameter/attribute/hint identity,
  atomic property transitions, ifunc use, rejection without allocation, ownership,
  valid/invalid linkage forms, comdat/address-space handling and DLL properties.
  An internal regression constructs invalid properties behind checked setters
  and verifies independent final rejection. The initial hint assertion was
  corrected to check the transition itself: appending the return afterward is
  a separate operand edit with its normal hint invalidation.
- Focused runtime gates pass 174 tests across seven targets: library, function
  definitions, byte properties, comdats, ifunc resolvers, parameter edits and value
  graph. Evidence: /tmp/llparse_function_definitions_final_focused.log. All-target
  Clippy with warnings denied, formatting/diff checks and the roundtrip example
  build pass: /tmp/llparse_function_definitions_{clippy,build}.log. This bounded
  lifecycle/property item uses focused runtime gates and the broader corpus;
  it does not claim a new full-suite or Python pass comparison run.
- Four corpus replays retain identical acceptance per file after DCE and verified
  print/reparse: Assembler 216/216, Transforms 350/350, benchmark 250/250 and mixed
  LLVM 328/350 with the same twenty-two failures. DCE removal counts remain
  128/554/0/690. Reports: /tmp/llparse_function_definitions_{assembler,transforms,
  bench,mixed}.json. Existing-body deletion/replacement and complete intrinsic
  function schemas remain separate work.

## 2026-10-17 — Checked function body deletion retaining symbol identity

- Added delete_function_body and delete_function_body_with_properties. They
  retain the function/value/argument handles, signature, attributes/groups,
  calling convention, callers, symbol name and module item position while
  retiring entry/non-entry blocks, instructions, debug records and dependent
  constant/value-wrapper graphs. Function-data inputs and metadata attachments
  are cleared; ordinary input constants and context metadata nodes survive.
  Argument-only wrappers and function-only scopes can survive because their
  owners remain alive. Native begin_function_definition can then rebuild the
  same function without call-site repair or source reconstruction.
- Default final properties use external linkage with no comdat, producing a
  valid declaration from local/comdat definitions. The joint API checks explicit
  final declaration properties before any mutation. An existing declaration is
  a default no-op; the joint API may edit its properties without clearing data.
  Return values count retired blocks, including zero for a staged empty
  definition that still changes into a declaration. Unfilled bodies can be
  torn down. Foreign/stale handles retain checked errors.
- Reused the checked symbol-graph erasure planner with a retained-function mode,
  preserving the existing whole-symbol mode. Reciprocal input links, local
  ownership and dependent user closure are validated before mutation. Local
  handles become tombstones without slot reuse; retained uses keep relative
  order. Success discards hints and detaches body-scoped directives; failures
  and declaration no-ops preserve the prior graph and active hints.
- External references to locals/blockaddresses and retained context metadata
  pin a body. Alias/ifunc definition consumers reached through constant users
  also pin it until repaired, even if ordinary call sites could use a declaration.
  These checks prevent introducing invalid alias/resolver targets. Context-owned
  metadata is not implicitly rewritten or erased; callers explicitly repair it.
- Behavior was compared with local LLVM Function::deleteBody/deleteBodyImpl in
  include/llvm/IR/Function.h and lib/IR/Function.cpp: linkage becomes external,
  and function data/metadata and blocks are removed while symbol/args remain.
  The checked Rust API also clears default comdat membership and rejects outside
  blockaddress/local/definition consumers instead of silently rewriting them.
  No LLVM runtime or Python comparison, or new Python bug, is claimed.
- Eight public regressions cover recursive loops/callers, parameters and
  attributes, function data/metadata, retired handles and retained reverse-use
  order, blockaddresses, alias/ifunc pins, explicit declaration properties,
  result versus argument wrappers, context metadata repair, staged bodies,
  declaration no-ops, hints and deletion/redefinition. An internal regression
  corrupts a late body-input reverse link and proves complete failure rollback.
  The first recursive-loop test's retirement oracle was corrected to include
  the native local-value wrapper created for its debug record.
- Final focused gates pass 66 tests across eight targets: library, function
  body/definition lifecycle, whole-function/symbol/declaration/block erasure and
  ifunc resolvers. Evidence: /tmp/llparse_function_body_final_focused.log.
  All-target Clippy with warnings denied, formatting/diff checks and the roundtrip
  example build pass: /tmp/llparse_function_body_{clippy,build}.log. This bounded
  erasure-planner extension does not claim a new full-suite run.
- Four corpus replays retain identical per-file acceptance and DCE counts after
  verified print/reparse: Assembler 216/216 (128 removed), Transforms 350/350
  (554), benchmark 250/250 (0), mixed LLVM 328/350 (690) with the same twenty-two
  failures. Reports: /tmp/llparse_function_body_{assembler,transforms,bench,mixed}.json.

## 2026-10-17 — Native function return-type and terminator edits

- Added set_function_return_type and set_function_return_type_and_returns.
  Function/value/parameter identity, calling convention, attributes, metadata,
  blocks and body instruction IDs survive. The signature-only API checks all
  existing returns against the proposed type; the joint API accepts selected
  (ret, Some(value)) or (ret, None) changes against the final signature. Unedited
  returns retain their shape/input, including unfilled staged value-return slots.
  Identical duplicate edits are ignored; conflicts report the bounded
  ConflictingReturnAssignment error.
- Return operand slots are reused for value-to-value changes, retired for void
  transitions and allocated fresh when returning a value from a former void
  return. Metadata and return-instruction positions/identity persist. Planning
  validates all local shape/type, module/function ownership and reciprocal input
  links before committing any signature or operand changes. Failed edits and
  exact no-ops preserve complete graph state and use-list hints; successful
  changes filter old reciprocal uses, preserve untouched use order and discard
  hints. Inline assembly cannot be returned as an ordinary pointer.
- Reused native return-attribute and signature-wide returned/sret checks. An
  ifunc resolver reached through aliases/casts/zero GEPs cannot change to a
  nonpointer return type; other pointer return address spaces remain allowed.
  Call-site prototypes/results and musttail/ABI/dominance repair are explicit
  caller responsibilities, matching existing parameter-edit semantics. Opaque
  call sites can remain verifiable with their old prototypes while the native
  called_function query stops recognizing an exact match. No attributes or
  callers are silently rewritten.
- Eight public regressions cover declaration/caller identity, joint multi-exit
  rewrites and slot retirement/reallocation, metadata, duplicate/conflicting
  requests, wrong scope/handles/types/roles/assembly, attribute and ifunc guards,
  staged inputs, functions without returns, hint preservation and native pass
  composition. The native flow drops a result, runs real DCE on its newly dead
  producer and removes the unused parameter without source reconstruction.
  An internal regression removes a late return operand's reverse link and proves
  failure leaves the earlier planned return and function signature unchanged.
- Return shape/type rules were checked against local LLVM
  lib/IR/Verifier.cpp::visitReturnInst; attribute and ifunc checks share the
  existing native validation. No LLVM runtime/Python comparison or Python bug
  is claimed. Complete intrinsic/calling-convention ABI schemas remain separate.
- Focused gates cover 63 distinct tests across seven targets: library, return
  edits, parameter edits, signature attributes, function body/definition lifecycle
  and ifunc resolvers. Evidence: /tmp/llparse_return_edits_focused.log plus
  /tmp/llparse_return_edits_native_flow.log (the latter adds the final native-flow
  regression). All-target Clippy with warnings denied, formatting/diff checks and
  the roundtrip example build pass: /tmp/llparse_return_edits_final_clippy.log and
  /tmp/llparse_return_edits_build.log. These additive APIs are exercised by native
  mutation/verified print-reparse tests; existing production passes and I/O do
  not call them yet. No new broad corpus or complete-suite run is claimed.

## 2026-10-17 — Owned named-metadata roots and repeated-definition merging

- Replaced raw named-metadata vector positions with module-owned
  NamedMetadataId handles, including ModuleItem::NamedMetadata. The arena keeps
  retired slots and never reuses them. add_named_metadata returns the root ID;
  named_metadata checks ownership/liveness, named_metadata_id looks up decoded
  byte names, and named_metadata_entries iterates live roots. Printer metadata
  census and emission use the same checked handles. Existing callers of the
  raw-position getter were migrated to lookup/iteration.
- Added rename_named_metadata, set_named_metadata_operands and
  erase_named_metadata. Ordered/repeated references and forward shells remain
  supported. Renaming retains root identity and item position; removal retires
  only that root/item, preserving context nodes and their LLVM value uses.
  Surviving root handles cannot be redirected by arena compaction. Names may be
  reused with fresh IDs. Failed/no-op edits preserve state and active hints;
  successful edits conservatively invalidate hints.
- Publication checks traverse proposed descendants before editing and consult
  only live roots afterward. Shared roots continue to pin a node globally after
  one is removed; clearing the last relevant input permits function-scoped
  payloads. Republishing local values fails without mutation. Unreferenced
  anonymous cycles stop printing when their root is erased; numbered definitions
  and other context/publication roots remain independent.
- Link verification now checks unique/nonempty names, live module-owned IDs and
  exactly one module item per root. Independent internal regressions construct
  missing, retired and foreign item references and check rejection; mutations
  reject malformed item membership without changing the arena.
- The LLVM reader audit found a real Rust acceptance gap: repeated named-metadata
  definitions append operands to one root through getOrInsertNamedMetadata in
  lib/AsmParser/LLParser.cpp::parseNamedMetadata. Rust formerly rejected the
  second definition with DuplicateName. The reader now appends using native root
  editing, preserving first identity/item position and merging equivalent escaped
  names; printing emits one combined definition. Empty repetitions add nothing.
  Before/after evidence: /tmp/llparse_named_metadata_{before,after}.log and
  /tmp/llparse_repeated_named_metadata.ll. No LLVM runtime comparison was used.
- Python llparse at 25e56113b6db2ba06884855ef1eb7b9d163d6f68 accepts the same
  repeated-definition input and retains separate entries with all operands;
  its module_flag lookup scans all of them. The source remains valid when
  printed that way, so no Python bug is filed from this comparison. Observation:
  /tmp/llparse_named_metadata_python.log (three named entries with lengths 1/2/0,
  plus the other root). The earlier rejection was Rust-specific.
- Five public regressions cover stable handles, rename/replacement/removal,
  byte names, name reuse, foreign/stale ownership, rollback/no-op hints,
  shared/publication scopes, forward/cyclic graphs and repeated source definitions.
  Final focused gates pass 179 tests across six targets: library, named metadata,
  metadata payload/attachment edits, parser tokens and value graph. Evidence:
  /tmp/llparse_named_metadata_repeated_focused.log. All-target Clippy with warnings
  denied, formatting/diff checks and the roundtrip build pass:
  /tmp/llparse_named_metadata_final_{clippy,build}.log. No new full-suite run is
  claimed; specialized module-flag/debug-root schemas remain separate work.
- Final four corpus replays retain identical acceptance and DCE counts per file
  after verified print/reparse: Assembler 216/216 (128 removed), Transforms 350/350
  (554), benchmark 250/250 (0) and mixed LLVM 328/350 (690), with the same
  twenty-two failures. Reports: /tmp/llparse_named_metadata_final_{assembler,
  transforms,bench,mixed}.json.

## 2026-10-17 — Typed module-flag queries, construction and editing

- Added bounded ModuleFlagBehavior tags for LLVM's eight merge policies and
  typed ModuleFlag/ModuleFlagValue/ModuleFlagRequirement views over the existing
  metadata graph. module_flags/module_flag expose node handles, byte keys and
  null/string/node/constant-value payloads without source parsing or a second
  flag representation. semantic_interposition reads its native integer flag,
  returning false only when absent and checking malformed data.
- Added native add_module_flag/rewrite_module_flag and requirement-pair helpers.
  They retain flag/pair IDs, numbering, module positions and reusable value slots.
  Scalar-to-node/string/null edits retire old slots; later scalar values get
  fresh slots. Behavior changes use native i32 constants while no-ops preserve
  original behavior widths/handles. All validation precedes arena allocation
  and mutation; failures/no-ops preserve graph state and hints, and real changes
  update reciprocal uses and invalidate hints. Global values/constants are
  allowed; local SSA and foreign values are rejected. Shared pair consumers see
  the same native pair edit. Forward payload shells remain constructible.
- Final module verification now checks canonical flag triple/pair shapes,
  behavior codes, unique non-Require keys, integer Max/Min payloads (Min signed
  nonnegative), Append node payloads and integer SemanticInterposition/wchar_size
  values. Generic metadata edits are rechecked. Behavior codes decode unsigned
  bit patterns at their original widths, including i1 true and i4 -8, while
  native integer folding supplies scalar constant results without graph mutation.
- Scope is explicitly partial flag validation: cross-flag Require target/value
  equality, linking/merge execution and additional special-key schemas such as
  CG Profile remain open. Native requirements can be built before their targets;
  callers must complete those semantic constraints. This does not claim that
  module verification matches every LLVM module-flag rule.
- Rules were checked against the local LLVM include/llvm/IR/Module.h behavior
  definitions and lib/IR/Module.cpp/Verifier.cpp flag decoding/entry checks.
  No LLVM runtime or new Python comparison/bug is claimed.
- Seven public regressions cover all behaviors/value classes, native creation
  and rewriting, identity/slots/uses, requirements and forward payloads, widths
  and signed Min values, malformed inputs, key collisions, scope/ownership,
  no-op/rollback hints and revalidation after generic edits. An internal
  regression corrupts a retained flag input reverse link and checks failure
  before allocating a new behavior literal or operand.
- Focused runtime gates pass 186 tests across six targets: library, foundational
  LLVM, module flags, named metadata, metadata payload edits and value graph.
  Evidence: /tmp/llparse_module_flags_focused.log plus the final lint-guard
  correction's /tmp/llparse_module_flags_final_core.log. All-target Clippy with
  warnings denied, formatting/diff checks and the roundtrip build pass:
  /tmp/llparse_module_flags_final_{clippy,build}.log. No new complete-suite run
  is claimed; the focused gate includes existing module-flag fixtures.
- Four corpus replays retain identical acceptance and DCE counts per file after
  verified print/reparse: Assembler 216/216 (128 removed), Transforms 350/350
  (554), benchmark 250/250 (0), mixed LLVM 328/350 (690), with the same twenty-two
  failures. Reports: /tmp/llparse_module_flags_{assembler,transforms,bench,mixed}.json.

## 2026-10-17 — Native global-definition and initializer guarantees

- Added module queries for global-value linkage, explicit/implicit DSO locality,
  declaration state, linker declaration/strong-definition state, interposability
  and exact definitions. Functions, global variables, aliases and ifuncs share
  the same native ValueId entry points; wrong-kind, retired and foreign handles
  return errors. No parser/printer or source spelling is used by these queries.
- Interposability combines arbitrary-replacement linkage and the typed module
  SemanticInterposition flag. Explicit/implicit locality does not remove weak,
  linkonce, common or extern-weak interposability. Exactness additionally excludes
  ODR/available-externally variants and nobuiltin function definitions, including
  group-supplied attributes. Linker classifications remain separate from IPO
  guarantees and do not incorporate dynamic interposition or nobuiltin.
- Global initializer queries distinguish a definitive initial value from a
  unique initializer whose edits reach the executable. Both reject unfilled
  initializer slots and exclude externally-initialized storage; ODR definitions
  can be definitive without being unique. Native declaration queries describe
  stored construction intent, so clients must verify unfinished definitions
  before analyzing executable IR.
- Linkage exposes bounded interposable, discardable-if-unused and weak-for-linker
  classifications. Rules were checked against local LLVM GlobalValue.h,
  GlobalVariable.h and Globals.cpp (including mayBeDerefined/isNobuiltinFnDef).
  This is a source comparison; no LLVM runtime or new Python bug is claimed.
- Seven public regressions cover all linkage classes, visibility/locality,
  module-flag changes, externally-initialized globals, initializer lifecycle,
  native staged definitions, inline/group nobuiltin, alias/ifunc classification,
  invalid handles, malformed flag propagation, unchanged graph snapshots and
  verified print/reparse. This is an additive query layer; existing passes,
  parser, printer and verification behavior are unchanged.
- Verification passes 55 tests across six targets: library, global queries,
  global edits, function definitions, ifunc resolvers and module flags.
  Evidence: /tmp/llparse_global_queries_focused.log. All-target Clippy with
  warnings denied passes (/tmp/llparse_global_queries_clippy.log); formatting
  and diff checks pass. No new full-suite or corpus replay is claimed for
  these additive APIs; the public regressions verify print/reparse directly.

## 2026-10-17 — Typed native call-graph profiles and schema verification

- Added CallGraphProfileEntry and call_graph_profile() over the CG Profile module
  flag. Ordered snapshots retain entry-node identities, nullable endpoint ValueIds
  (including original pointer casts), and count ValueIds without narrowing or
  folding. Duplicate edges and shared row nodes remain explicit.
- Added native add_call_graph_profile_entry and rewrite_call_graph_profile_entry.
  Appending creates an AppendUnique flag/list when absent; existing flag behavior,
  list/node identities and numbering survive. Rewrites preserve typed input slots,
  retire null endpoints and create fresh slots when an endpoint returns. Existing
  metadata users of a shared row/list observe the edits. Checks precede allocation;
  failures/no-ops preserve full state and hints, and changes invalidate hints.
- The CG Profile schema is checked on typed flag construction/query and final
  verification: node lists of triples, function-or-null endpoints after stripping
  pointer casts, and scalar integer constant counts. Typed null pointers, data
  globals, wrong row shapes and noninteger counts are rejected. Generic graph
  edits cannot bypass final checks. Forward list/row construction remains allowed;
  typed querying/appending requires filled inputs. Profile references follow the
  existing live-use deletion contract: clear/redirect endpoints before erasing a
  referenced function; no new implicit metadata-deletion behavior is introduced.
- Rules were compared with local LLVM Verifier.cpp::visitModuleFlagCGProfileEntry
  and its module-flags-cgprofile.ll negative fixture. No LLVM runtime or new
  Python-bug claim is made. Require target/value matching remains incomplete:
  Verifier.cpp compares metadata pointers after LLVM uniquing, whereas this
  model preserves separately editable equal tuple identities. Metadata.cpp's
  MDTuple::getImpl supplies that uniquing. The equality prerequisite is now
  explicit in the model documentation; raw native-handle comparison would reject
  valid equal non-distinct payloads.
- Six public regressions cover native construction, wide/undef counts, duplicate
  edges, casts, shared nodes, retained slots, null transitions, generic edits,
  invalid/foreign inputs, rollback, forward shells, repair before function deletion
  and verified print/reparse. An internal test breaks a retained count's reverse
  use and checks both typed mutations fail before allocating or changing state.
- Focused gates pass 60 tests across six targets: library, call-graph profiles,
  global queries, metadata payload edits, module flags and named metadata.
  Evidence: /tmp/llparse_cg_profile_focused.log. The roundtrip example builds
  (/tmp/llparse_cg_profile_build.log). No new complete-suite run is claimed.
- Four verified print/reparse/DCE corpus replays match the previous module-flags
  baseline for every file's acceptance and removal count: Assembler 216/216
  (128 removed), Transforms 350/350 (554), benchmark 250/250 (0), mixed LLVM
  328/350 (690), with the same twenty-two failures. Reports:
  /tmp/llparse_cg_profile_{assembler,transforms,bench,mixed}.json.
- All-target Clippy with warnings denied passes after moving the internal
  test module after production items (/tmp/llparse_cg_profile_final_clippy.log).
  Formatting and diff checks pass.

## 2026-10-17 — Alias object identity and definition validation

- Added alias_aliasee_object over native Alias/Constant operand links. It returns
  the underlying global, function or ifunc identity through aliases, nonzero/zero
  GEPs, bitcasts and ptrtoint/inttoptr with Add/Sub address expressions. Multiple
  object bases, unsupported operations and address-space casts stop the walk.
  Sub inspects its right side first and declines without touching a staged left
  side if the right has an object base. Iterative tasks avoid recursive Rust
  stack growth and terminate on malformed cycles. This is an identity query,
  not proof of alias validity, equal addresses or object-file representability.
- Completed alias verification checks global-value/constant-expression targets,
  definition requirements, available-externally chains, cycles and interposable
  aliases throughout constant operands. It stops at global objects instead of
  traversing global initializers or function bodies. Literal null/undef/poison
  targets, declaration leaves and ordinary aliases of available-externally
  objects are rejected; valid absolute integer address expressions remain valid.
- Checked assignments, batches, RAUW and constant rewrites use the alias checker
  through existing final-graph operand transactions. Forward declarations and
  unfilled target links remain supported during construction; final verification
  requires completion. Function/global definition/linkage changes preflight alias
  users through constant expressions. Alias property edits check their proposed
  properties and dependent alias/ifunc uses, restoring properties on failure.
  Tests check exact rollback and a batch whose intermediate cycle is repaired by
  the final assignment. Global initializer removal cannot silently leave an
  alias pointing to a declaration.
- LLVM rules were inspected in Globals.cpp::findBaseObject and Verifier.cpp's
  visitGlobalAlias/visitAliaseeSubExpr, with LangRef's Aliases section supplying
  the intermediate-weak-alias restriction. The pinned verifier's constant-operand
  branch skips the intermediate alias's own linkage checks; Rust checks it.
  Source-derived discrepancy LLVM-005 records this explicitly. No LLVM runtime
  or Python bug is claimed from that source comparison.
- Repaired existing test assumptions exposed by the stricter rules: the linked
  constant-callee fixture now defines the aliased function; native alias-cycle
  construction checks rejection and preserves its unfilled slot; the ifunc
  linkage test must repair ordinary alias uses as well as retargeting the ifunc.
- Six public regressions cover expression/object identity, casts, ifunc endpoints,
  invalid targets/linkages, forward construction, ownership/stale handles,
  definition/property edits, batches, rollback and verified print/reparse. An
  internal test builds reciprocal alias-cycle links independently of setters,
  verifies structural links and checks both semantic rejection and query
  termination without mutation.
- The final native query/library gate passes 28 tests (22 library and six
  alias regressions): /tmp/llparse_alias_verified_core.log. All-target Clippy
  with warnings denied passes (/tmp/llparse_alias_verified_clippy.log), as do
  formatting/diff checks and the roundtrip build. The earlier complete-suite
  snapshot predates the query-only Sub short-circuit refinement; this focused
  gate checks that refinement and the additional property/batch regressions.
- Four verified print/reparse/DCE corpus replays retain identical per-file
  acceptance and removal counts against the call-graph-profile baseline:
  Assembler 216/216 (128 removed), Transforms 350/350 (554), benchmark 250/250
  (0), mixed LLVM 328/350 (690), with the same twenty-two failures. Reports:
  /tmp/llparse_alias_{assembler,transforms,bench,mixed}.json.
- The broader no-fail-fast cargo test run is still executing at this commit;
  results will be recorded after the process completes. Its evidence path is
  /tmp/llparse_alias_full.log. This entry does not claim a completed full gate.

### Alias verification fixture repair

- The ongoing complete-suite run found an additional invalid assumption in
  llvm_names::global_symbols_share_a_unique_namespace_and_update_lookup_on_rename:
  its native alias referred to a global declaration. The fixture now creates a
  definition with an integer-zero initializer; all naming/collision assertions
  remain intact. The affected target's six tests pass on rerun:
  /tmp/llparse_alias_names_repair.log. The full run is still continuing with
  no-fail-fast, so this is a targeted repair gate rather than a fresh full run.

### Alias validation: completed broader verification

- The no-fail-fast full run completed 128 targets with 975 passing tests and
  one failing test. Its sole failed target was llvm_names, repaired in 20002f7;
  all six tests in that target passed on the recorded rerun. The original full
  run's other targets passed, including 126 value-graph regressions, eight pointer
  queries, eight ifunc-resolver tests and both doctests. Full evidence:
  /tmp/llparse_alias_full.log; repair: /tmp/llparse_alias_names_repair.log.
- This is explicitly a complete run plus the repaired target rerun, not a claim
  of a subsequent single green full invocation. The final native query/library
  gate additionally passes 28 tests, covering the query-only Sub short-circuit
  refinement and the two public regressions added after the full-run build
  snapshot (/tmp/llparse_alias_verified_core.log).
- Formatting/diff checks and all-target Clippy with warnings denied pass after
  the fixture repair (/tmp/llparse_alias_fixture_clippy.log). Corpus outcomes
  and per-file removal counts remain unchanged as recorded above. No remaining
  failure was observed in these gates. Broader LLVM IR completeness, including
  target-specific alias expression representability, remains ongoing.

## 2026-10-17 — Native DIExpression operation queries and construction

- Audited the remaining mixed corpus failures before choosing this item. All
  twenty-two are historical Bitcode fixtures (old syntax, upgrades or obsolete
  metadata), not evidence of missing current debug-node kinds. A fresh positive
  DebugInfo sample roundtrips 349/350 files with 47 DCE removals. Its sole raw
  failure is WebAssembly/tls_pic_globals.ll, which contains [[TLS_MODE]] source
  placeholders replaced by the LLVM RUN commands before parsing. Both exact
  localexec/generaldynamic substitutions roundtrip successfully. Evidence:
  /tmp/llparse_debug_info_audit.{json,log} and
  /tmp/llparse_debug_info_template_variants.{json,log}. No parser acceptance
  change or LLVM/Python bug is claimed from that audit.
- Added DebugExpression, checked DebugExpressionOperation, fragment descriptions
  and offset-bearing decoding errors. Expressions retain LLVM uint64 words;
  operation constructors use bounded DebugSymbol Operation tags and exact LLVM
  DIExpression word arities. Known opcode symbols are distinct from numeric
  arguments, encoding tags and flag domains. Numeric source spellings map to
  the same native data as named symbols. Unknown/truncated raw streams remain
  lossless; checked decoding reports their errors without fabricating boundaries.
- Fragment and explicit location-operand queries inspect tagged operations and
  retain full-width offsets/sizes/indices. Location indices are deduplicated and
  sorted without adding one to u64::MAX or requiring contiguous inputs. This is
  structural inspection and construction, not stack execution, complete
  DIExpression semantic validity or general DWARF bytecode decoding. Arity and
  first-fragment rules were checked against local DebugInfoMetadata.cpp's
  ExprOperand::getSize and getFragmentInfo implementations.
- Module queries/constructors/definition/edit APIs use the ordinary context-owned
  metadata graph: debug_expression, add_debug_expression,
  define_debug_expression and set_debug_expression. No parallel persistent
  expression store, text parser or printing bridge is introduced. The setter
  preserves IDs, numbering, distinctness and publication; equal words preserve
  original symbolic choices and active hints. Changes use the existing checked
  metadata transaction. Inline shells can be filled by the setter; source-numbered
  shells use the typed definition API. Wrong kinds and foreign handles fail
  before mutation. Raw unknown/truncated streams serialize numerically.
- Six public regressions cover arities and domains, argument boundaries, named
  versus numeric input, fragment/location queries, malformed streams and exact
  numeric roundtrips, native creation/numbered definition/editing, shell lifecycle,
  wrong kinds/ownership, no-op hints and identity/distinctness preservation.
- Focused gates pass 69 tests across six targets: library, foundational LLVM,
  debug expressions, debug metadata, metadata payload edits and named metadata.
  Evidence: /tmp/llparse_debug_expression_focused.log. The final typed numbered
  definition helper is additionally checked by the six-test rerun:
  /tmp/llparse_debug_expression_final_tests.log. These are additive APIs;
  existing reader/printer/verifier paths are unchanged. No new full-suite or
  repeat of the earlier four corpus manifests is claimed for this item.
- All-target Clippy with warnings denied passes on the final API and test
  sources (/tmp/llparse_debug_expression_final_clippy.log), and formatting/diff
  checks pass. The original lint invocation overlapped the addition of the
  numbered helper and used a stale library snapshot; the final invocation is
  authoritative for that helper and its client test.

## 2026-10-17 — Metadata uses and atomic reference replacement

- Added MetadataUse/MetadataUseOwner snapshots and metadata_uses/metadata_users
  queries covering payload node edges, named-root operands, metadata-as-value
  wrappers, global/ifunc/function/instruction attachments and repeated edges.
  Specialized field indices include intervening scalars. Queries scan current
  storage in deterministic category/arena/field order, without a second cached
  use graph. Definition items and source-number maps remain identity/publication
  records, not ordinary uses. Debug/call users are reached through wrappers and
  their existing LLVM Value uses.
- Added replace_all_metadata_uses, replace_metadata_uses_where and
  set_metadata_uses. Edits use original snapshots and one joint final graph;
  duplicate identical assignments count once, conflicts have a dedicated error,
  stale/foreign/retired owners fail, and identity/no-op edits preserve state.
  Replacements can form cycles and use forward nodes. IDs, payloads, numbers,
  publication identities, ordinary OperandIds and LLVM reverse-use ordering
  survive. Real edits invalidate hints after validation succeeds.
- Final-descendant validation checks native schema/input links and publication
  scope, including shared/cyclic ancestors and context wrappers. A failure restores
  every changed reference before returning. Predicates see the unchanged graph.
  No payload or arena is allocated/retired by reference replacement; existing
  metadata/class semantic-validation limitations remain explicit.
- The native scope-swap test exposed the reader mistaking the opening brace in
  a header !{...} attachment for the function body. source_token_end now skips
  the balanced inline tuple as one token. Empty and nested constant-bearing
  function-header attachments print/reparse correctly. Python at
  25e56113b6db2ba06884855ef1eb7b9d163d6f68 already accepts those valid forms:
  /tmp/llparse_metadata_header_valid_python.log. No Python bug is filed.
- Reference checks also clarified a broader existing gap: ordinary LLVM MDNodes
  reject LocalAsMetadata operands (Verifier.cpp::visitMDNode), with DIArgList
  represented separately. LLParser.cpp::parseMDNodeVector uses no function state;
  Python likewise rejects SSA locals in a header tuple. Rust's scope-oriented
  graph verifier still permits some provisional anonymous local tuples. That
  class/validation distinction remains open. The attempted header-local binding
  expansion was removed; reader acceptance retains that rejection. Scope tests
  exercise current native staging contracts and clear provisional tuples before
  checking source roundtrips. Observation: /tmp/llparse_metadata_header_python.log.
- Eight public regressions cover every immediate owner, repeated/sparse fields,
  selection, no-ops, hints, duplicate/conflicting/stale assignments, cycles,
  forwards, ownership, shared global roots, cross-function wrappers, joint scope
  swaps, debug-record wrapper identity and verified print/reparse of completed
  source graphs. An internal test corrupts a retained descendant's reverse value
  use and checks late failure restores the whole reference graph exactly.
- Initial focused gates pass 201 tests across nine targets:
  /tmp/llparse_metadata_uses_focused.log. After narrowing the reader fix to valid
  global metadata, the final core rerun passes 31 tests (23 library/eight public)
  in /tmp/llparse_metadata_uses_final_core.log. Final reader gates pass 159 tests
  across foundational LLVM, adjacent globals, metadata payload edits and all
  126 value-graph regressions: /tmp/llparse_metadata_uses_reader_gates.log.
- All-target Clippy with warnings denied passes on the final sources
  (/tmp/llparse_metadata_uses_final_clippy.log); the roundtrip example builds
  (/tmp/llparse_metadata_uses_final_build.log). No fresh complete-suite run is
  claimed for this item.
- Five final verified print/reparse/DCE corpus replays retain identical results
  for every path's acceptance/removal count: Assembler 216/216 (128 removed),
  Transforms 350/350 (554), benchmark 250/250 (0), mixed LLVM 328/350 (690),
  DebugInfo 349/350 (47). The mixed sample retains the same twenty-two historical
  failures; DebugInfo retains the known unexpanded TLS template. Reports:
  /tmp/llparse_metadata_uses_{assembler,transforms,bench,mixed,debug}.json.
  Formatting and diff checks pass. The remaining ordinary-MDNode/local-metadata
  class distinction is a concrete subsequent validation item, not a completed
  part of this change or a reason to mark the overall IR goal complete.

## 2026-10-17 — Metadata classes and ordinary-node/local-value validation

- Added MetadataClass and native class queries on payloads/module handles.
  Ordinary MDNodes and DIArgList have distinct contracts; forward shells remain
  unclassified until filled. DIArgList is a Metadata subclass, not an MDNode,
  in local LLVM DebugInfoMetadata.h. Verifier.cpp::visitMDNode rejects local
  ValueAsMetadata inputs and metadata-typed value roundtrips; visitDIArgList
  handles local inputs separately. No LLVM runtime comparison is claimed.
- Final module verification now rejects function-local value inputs in ordinary
  nodes, metadata values wrapped again as ValueAsMetadata, and argument lists in
  node-only fields, numbered definitions, named roots and attachments. Context
  wrappers still support argument lists with their existing function-scope rules.
  Native staging can retain provisional local tuples, but they cannot pass full
  verification. This closes the concrete class gap recorded in ffdc218.
- Publication/reference APIs check known classes before accepting node-only
  references, including generic node edges, named roots, function/instruction/
  global/ifunc attachments and module-flag node payloads. Generic payload edits
  recheck existing users when a class changes and restore payload/slots/uses/hints
  on failure. Forward completion cannot silently turn a published node into a
  local argument list. Numbered argument-list definitions fail before allocation.
  Free/scoped-wrapper-only local tuples can be repaired in place into DIArgList
  without replacing their typed operand slots.
- Class-focused testing exposed a real printer bug: two debug records sharing
  a constant-only argument list caused temporary global metadata numbering and
  an invalid DIArgList definition. The before regression fails with one rendered
  list instead of two inline uses (/tmp/llparse_metadata_classes_shared_before.log).
  MetadataSlots now always leaves argument lists inline; malformed cyclic lists
  error instead of recursive inlining. The corrected case verifies and roundtrips.
- Added six public regressions covering proper debug-info/argument-list source,
  class querying, valid local wrappers, ordinary local-tuple rejection and repair,
  value-metadata-value roundtrips, numbering/nesting/attachment/replacement errors,
  forwards, ownership, exact rollback and shared constant-list printing. An
  internal regression bypasses constructors to build structurally linked wrong-
  class roots/children and proves final verification independently rejects them.
- Updated older tests whose anonymous local tuples had been incorrectly treated
  as complete LLVM metadata. Scope/transaction tests now explicitly use unverified
  staging I/O and assert final rejection; completed-source checks use repaired
  graphs. The call-edit fixture uses constant metadata. Parameter live-use tests
  use real ValueAsMetadata wrappers, PHI cleanup tracks locals in DIArgList/context
  wrappers, and cross-function cloning retains its provisional scope rejection
  plus exact state rollback. The new final-verifier checks were not weakened.
- Initial repair/focused gates pass 195 tests across eight targets, plus the five
  initial class tests. After the printer and final flag-payload guard, the final
  library/class/module-flag gate passes 37 tests (24 library, six public, seven
  flag tests): /tmp/llparse_metadata_classes_verified_core.log.
- A no-fail-fast complete run finished 131 targets with 991 passing tests and
  eight failures confined to three fixture targets: instruction cloning,
  parameter edits and PHI cleanup (/tmp/llparse_metadata_classes_full.log). All
  three repaired targets pass on rerun: six cloning tests
  (/tmp/llparse_metadata_classes_cloning_repair.log) and twenty parameter/PHI tests
  (/tmp/llparse_metadata_classes_pass_fixtures_final.log). Other full-run targets
  and both doctests pass. This is a complete run plus targeted repair reruns;
  the final core gate covers the shared-list correction added after that build
  snapshot. No subsequent single green full invocation is claimed.
- Final all-target Clippy with warnings denied and the roundtrip build pass:
  /tmp/llparse_metadata_classes_verified_{clippy,build}.log. Formatting/diff checks
  pass. Deeper specialized referent schemas and other LLVM semantic checks remain
  separate work; the overall IR objective is ongoing.
- Five replays using the final roundtrip build retain identical acceptance and
  removal counts for every path: Assembler 216/216 (128 removed), Transforms
  350/350 (554), benchmark 250/250 (0), mixed LLVM 328/350 (690), DebugInfo
  349/350 (47). Historical failures and the raw TLS template remain unchanged.
  Reports: /tmp/llparse_metadata_classes_verified_{assembler,transforms,bench,mixed,debug}.json.

## 2026-10-17 — Native debug argument-list construction and edits

- Added Module::add_debug_argument_list, debug_argument_list and
  set_debug_argument_list. Native clients pass ordered ValueId slices rather
  than reserving operand slots and assembling specialized metadata payloads.
  Mixed types, duplicate arguments, empty lists and local/global inputs retain
  their native identities. Invalid value categories and mixed local-function
  scopes are rejected.
- Editing preserves list/wrapper identities and surviving positional slots;
  removed tails retire and growth allocates fresh slots. Final publication-scope
  failure restores the complete original graph, including newly allocated
  operand slots and reverse-use ordering. Queries/edits detect broken retained
  reverse links. No-ops preserve state; real edits use generic metadata's hint
  invalidation. Fresh anonymous shells and installed unfilled list inputs can
  be completed; arbitrary kind conversion and orphan raw slots are rejected.
- Migrated PHI-cleanup metadata users to the native constructor. Added native
  construction/edit regressions and real debug-record replacement/edit roundtrips.
  Callers remain responsible for associated DW_OP_LLVM_arg indices when changing
  argument order/count; this is not full debug-expression semantic validation.
- Focused Nix tests pass 70 tests across six targets (library, argument lists,
  metadata classes, payload edits, metadata uses and PHI cleanup):
  /tmp/llparse_debug_argument_lists_verified.log. This additive helper does not
  change parser/printer behavior; no new whole-suite or corpus run is claimed.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_debug_argument_lists_clippy.log. Formatting and diff checks pass.

## 2026-10-17 — Native poison-generating flag queries and removal

- Added Instruction::has_poison_generating_flags and
  Module::drop_poison_generating_flags. Analyses and transformations can inspect
  and weaken explicit instruction promises without matching opcode spellings,
  rebuilding instructions, or duplicating property-layout knowledge.
- Covers integer nuw/nsw/exact/disjoint; cast nuw/nsw/nneg/nonnull; icmp
  samesign; GEP inbounds/nusw/nuw; and fast-math nnan/ninf on every native
  fast-math payload. Other fast-math permissions, identities, operand slots,
  reverse uses, metadata and non-flag properties survive. No-op/error paths
  preserve state; real changes conservatively discard use-list hints.
- Checked the pinned local Instruction.cpp/Operator.cpp and current upstream
  versions (sources linked in llvm_ir_model.md). Modern upstream also handles
  intrinsic boolean controls contextually. This API explicitly covers flags;
  intrinsic operands, call attributes and metadata contracts remain separate.
  Removing flags alone does not prove speculation or movement safe.
- Native arithmetic construction tests cover every flagged integer opcode.
  Source-to-native edit/verified print/reparse tests exercise sixteen modern
  cast/GEP/comparison/fast-math operations, retaining attachments and other
  permissions. No-op hints and foreign/erased handle errors preserve snapshots.
- Focused Nix tests pass 143 tests across poison flags, comparison edits,
  instruction rewrites and the complete value-graph target:
  /tmp/llparse_poison_flags_focused.log. This is an additive native API; no
  new whole-suite or corpus run is claimed.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_poison_flags_clippy.log. Formatting and diff checks pass.

## 2026-10-17 — Native block merging with PHI and debug-use repair

- Added Module::merge_block_into_predecessor. Branch/switch connections with
  one distinct predecessor and one distinct successor can contract, including
  parallel occurrences. Returns the surviving predecessor or None when
  ineligible. Existing split/redirect/delete APIs no longer require clients to
  reconstruct this common CFG operation themselves.
- Entry PHI inputs resolve simultaneously through chains, with ordinary,
  metadata and debug uses redirected before erasure. Successor PHI labels
  preserve slots and multiplicity, including loop backedges. Surviving
  instruction/result/operand/debug-record handles and attachments retain their
  identity; records move in item order and receive the surviving parent.
  Removed block/PHI/terminator names and handles are retired. No new native
  handles are allocated. Rebuild analysis views after editing.
- Address-taken blocks, self loops, PHI cycles and special predecessor
  terminators decline. Review of convergence validation exposed another
  block-sensitive constraint: convergence.loop can no longer follow a
  predecessor's convergent instructions after splicing. Such region hearts
  decline with an exact-state regression. No Python or LLVM runtime bug is
  claimed. Reference algorithm: local BasicBlockUtils.cpp's
  MergeBlockIntoPredecessor/FoldSingleEntryPHINodes, with native convergence
  constraints accounted for separately.
- Local CFG eligibility checks precede full module verification so scanning
  ineligible blocks does not repeatedly run the whole verifier. Every actual
  edit still requires successful verification and an atomic final-link
  transaction before infallible teardown/splicing. Failures/no-ops preserve
  state; merges conservatively invalidate hints. An initial benchmark replay
  using the pre-optimization binary was intentionally stopped, then restarted
  against the improved implementation; its partial run is not test evidence.
- Added --merge-blocks to llvm_roundtrip and the corpus probe script. It runs
  fixed-point contraction, optionally followed by DCE, and verifies stable
  print/reparse. Per-file reports record merge and DCE counts separately.
- Focused tests pass 51 tests across merging, CFG edits, convergence,
  instruction cloning, PHI cleanup and predecessor splitting:
  /tmp/llparse_block_merging_verified.log. After moving the eligibility check,
  all nine merge regressions pass again:
  /tmp/llparse_block_merging_final_core.log. This includes native construction,
  repeated edges, backedges, unreachable PHI chains/cycles, address-taken/EH
  declines, invalid input rollback and exact split/merge debug reconstruction.
- Final merge-then-DCE corpus replays retain identical acceptance per file:
  transforms 350/350 with 92 merges and 550 DCE removals; debug 349/350 with
  20 merges and 47 removals; benchmark 250/250 with no eligible merges or DCE
  removals. The only failure is the same unexpanded WebAssembly TLS template.
  Reports: /tmp/llparse_block_merging_final_{transforms,debug,bench}.json.
  DCE counts intentionally differ where merging already erased PHIs/branches;
  acceptance was compared per path rather than assuming identical removal counts.
- Final example build, formatting, Python syntax compilation and diff checks
  pass. All-target Clippy with warnings denied passes on the final source:
  /tmp/llparse_block_merging_final_clippy.log. No fresh whole-suite run is claimed.

## 2026-10-17 — Typed integer ranges and checked range metadata

- Added IntegerRangeSet and IntegerRangeError. Native half-open modular unions
  preserve ordered interval bounds at arbitrary integer widths; empty/full,
  overlapping, contiguous and unordered inputs are rejected. Signed ordering,
  modular-boundary adjacency and width-wrapped membership are explicit, with
  no source parsing or numeric string conversions. A small-width independent
  bitset oracle checks all two-interval combinations at i3.
- Added Module::range_metadata, instruction_range, add_range_metadata and
  set_instruction_range. Ordinary context-owned tuples, shared integer constants
  and reciprocal operand slots remain the representation. Scalar/vector
  load/call/invoke results use scalar-width bounds. Foldable integer constant
  expressions are accepted; symbolic/undef/poison bounds are rejected. Queries
  do not infer return range attributes or treat the promise as a proof that an
  instruction cannot produce poison.
- Attachment, clone, metadata payload/reference, direct operand and transitive
  constant-input edits now check known range consumers against their final
  state. Joint assignments can change both endpoints atomically. Rejected
  changes preserve original slots, nodes, reverse uses and hints. The typed
  instruction setter leaves shared old nodes intact and avoids allocation on
  semantic no-ops or known opcode/width/attachment errors. Pending construction
  remains supported; final verification checks completed range contracts.
- Integration required moving metadata filtering into the instruction rewrite
  transaction, before validating the final opcode/data. Previously public
  rewrites and the fresh-reader AMDGPU atomic upgrade discarded range only
  after validating a temporary operation that still carried it. No-ops retain
  original metadata, and rollback restores it. Existing AMDGPU upgrade coverage
  plus a new load-to-arithmetic/no-op/failure regression verify this ordering.
  This is Rust integration work, not a Python bug report.
- Range rules were checked against local LLVM Verifier.cpp::verifyRangeMetadata
  and visitRangeMetadata. An internal regression constructs reciprocal but
  invalid endpoints to prove final verification rejects them independently of
  checked setters. Native and source tests cover wide/wrapped unions, fixed
  vectors, calls/invokes, shared graphs, transitive constant edits, metadata
  replacement, invalid clone attachments, rollback and verified print/reparse.
- Focused Nix gates pass 221 tests across ten targets:
  /tmp/llparse_range_metadata_focused.log. The final library/range rerun includes
  the additional rewrite regression and passes 34 tests (26 library/eight range):
  /tmp/llparse_range_metadata_final_core.log. All-target Clippy with warnings
  denied passes (/tmp/llparse_range_metadata_clippy.log); the roundtrip example
  builds and formatting/diff checks pass. No new whole-suite run is claimed.
- Five verified print/reparse/DCE corpus replays preserve every per-file
  (ok, removed) result and failure message: assembler 216/216 (128 removals),
  transforms 350/350 (554), benchmark 250/250 (0), mixed 328/350 (690), debug
  349/350 (47). Historical mixed failures and the raw TLS template are unchanged.
  Reports: /tmp/llparse_range_metadata_{assembler,transforms,bench,mixed,debug}.json.

## 2026-10-17 — Native pointer-result metadata and shared contract checks

- Added PointerResultMetadata plus instruction_pointer_metadata and
  set_instruction_pointer_metadata. The snapshot exposes explicit nonnull,
  pointer-result alignment, dereferenceable bytes and dereferenceable-or-null
  bytes through context-owned metadata/value links. It preserves zero byte
  counts and all unsigned i64 values, and does not infer call attributes,
  address-space null behavior, nonnull from dereferenceability or load-access
  alignment. Native setters reuse unchanged fact nodes and preserve other
  attachment order/identity; changed facts leave shared old nodes alive.
- Validate scalar-pointer placement (load for nonnull/alignment, load/inttoptr
  for dereferenceability), operand counts/types, integer constants and alignment
  powers/limits. Pending nodes/slots remain available during construction.
  Checked the local Verifier.cpp, LangRef.rst load/inttoptr sections and
  Value.h's MaximumAlignment. Zero dereferenceable bytes are valid metadata,
  unlike the stricter attribute constructor. DebugInfoMetadata.h confirms that
  DIExpression and DIAssignID have no MDNode operands, so nonnull accepts those
  classes without confusing expression words with metadata edges.
- Range and pointer contracts share one instruction-publication and
  metadata-consumer dispatcher. Known constraints are checked for attachments,
  clones, shared payload/reference edits, direct bound changes and transitive
  constant-expression edits. Final verification checks contracts independently.
  Native typed setters preflight all remaining known attachments before
  allocation. Rejected changes and semantic no-ops preserve graph state/hints;
  rewrites retain their transactional final-metadata filtering behavior.
- Tests cover native construction, readonly queries, unchanged node identity,
  shared consumers, scalar pointer address spaces, zero/max counts, the maximum
  alignment, malformed shapes/placement, staged completion, generic editing,
  transitive constants, cloning, rewrite no-ops/failures, and stable verified
  print/reparse. An internal test bypasses setters to construct a reciprocal
  but invalid alignment graph and confirms final verification rejects it.
- Focused Nix gates pass 211 tests across nine targets (library, pointer/range
  metadata, payload/reference edits, cloning, rewrites, call edits and the value
  graph): /tmp/llparse_pointer_metadata_verified.log. No fresh whole-suite run
  is claimed for this item.
- Corpus review identified three historical Bitcode compatibility fixtures
  (3.9/4.0/6.0) using nonnull !{i32 1}. Modern Verifier.cpp requires zero
  operands; their RUN lines disassemble .bc and do not assert that this textual
  IR passes verification. These are intentional new verified rejections, not
  evidence that modern valid nonnull metadata needs a compatibility exception.
- Fresh-reader construction now defers the known range/pointer contracts until
  linking, type binding and upgrades finish. Verified reading then checks them;
  unverified reading retains malformed promises as native graphs and restores
  checked editing before returning. A regression roundtrips malformed nonnull
  and range metadata unverified, repairs nonnull through the native setter,
  and proves later checked attachment edits reject the old invalid node. All
  three full historical files pass unverified stable print/reparse:
  /tmp/llparse_pointer_metadata_historical_unverified.log.
- Python llparse parse/print at the pinned revision also preserves the minimal
  nonnull !{i32 1} input. Its I/O acceptance alone is not a semantic-verifier
  bug, so no Python bug entry is filed. Local LLVM source rules, not a built
  LLVM verifier run, establish the expected current verified rejection.
- Final verified print/reparse/DCE replays cover the same 1,516 inputs.
  Assembler 216/216 (128 removals), transforms 350/350 (554), benchmark 250/250
  (0) and debug 349/350 (47) preserve every result and failure message. Mixed
  now passes 325/350 (336 removals), with exactly the three explained historical
  nonnull rejections; all other per-file results/messages are unchanged. The
  removal-total difference comes solely from excluding those three files.
  Reports: /tmp/llparse_pointer_metadata_final_{assembler,transforms,bench,mixed,debug}.json.
- Final example build, formatting and diff checks pass. All-target Clippy with
  warnings denied passes: /tmp/llparse_pointer_metadata_final_clippy.log.

## 2026-10-17 — Typed alias scopes, domains and checked descendant edits

- Added AliasScopeIdentity, AliasScopeDomain, AliasScope and
  AliasScopeAttachments. Native queries expose self/string identities,
  descriptions, scope/domain links and ordered alias.scope/noalias lists through
  ordinary context-owned metadata. Repeated scopes and absent versus empty
  lists remain distinct; metadata strings retain arbitrary bytes.
- Added native domain/scope/list constructors and a joint instruction setter.
  Self identities are fresh distinct nodes; identical nondistinct named tuples
  are reused. Attachment edits keep other attachments and unchanged list IDs,
  leaving replaced shared nodes alive. Invalid handles/schemas and other known
  attachment errors precede allocation; equal lists retain exact state, including
  when a domain is still forward. Constructors preserve pending graph assembly.
- Instruction publication/final verification checks list, scope and domain
  schemas. Shared descendant payload edits recheck affected list roots through
  fixed-depth dependencies rather than recursive traversal of identity cycles.
  Metadata-reference transactions now recheck known contracts for visited owners
  too, catching scope-domain/identity edge changes. Failed edits restore graph
  state and hints. Existing reader deferral preserves malformed source for
  unverified inspection and restores checked native editing afterward.
- The schema follows local Verifier.cpp::visitAliasScopeMetadata /
  visitAliasScopeListMetadata and LangRef's noalias/alias.scope section. Empty
  DIExpression/DIAssignID nodes can also serve as empty lists, using their actual
  MDNode operand count; the operandless-node helper is shared with nonnull.
  This does not infer alias proofs, remap cloning/inlining scopes automatically,
  enforce noalias.scope.decl lifetimes/domination or add global metadata uniquing
  after arbitrary graph edits. Those broader contracts remain open.
- Seven public regressions cover source/native queries, descriptions, identity,
  constructor reuse, repeated lists, staging/no-ops, shared payload/reference
  rollback, foreign handles and malformed/cyclic graph shapes. A library test
  bypasses setters to prove final verification rejects an invalid domain even
  with intact metadata links. Verified and unverified I/O paths are exercised.
- Focused Nix gates pass 214 tests across nine targets (library, alias scopes,
  metadata uses/payloads, pointer/range metadata, cloning, rewrites and value
  graph): /tmp/llparse_alias_scopes_focused.log. No fresh whole-suite run is
  claimed for this item.
- Final five-corpus verified print/reparse/DCE replays retain every per-file
  acceptance, failure message and removal count across 1,516 inputs: assembler
  216/216 (128 removals), transforms 350/350 (554), benchmark 250/250 (0), mixed
  325/350 (336) and debug 349/350 (47). The previous historical failures are
  unchanged. Reports: /tmp/llparse_alias_scopes_{assembler,transforms,bench,mixed,debug}.json.
- The roundtrip example builds; formatting and diff checks pass. All-target
  Clippy with warnings denied passes: /tmp/llparse_alias_scopes_clippy.log.

## 2026-10-17 — Native noalias scope declarations and checked consumers

- Added NoAliasScopeDeclaration and Module::noalias_scope_declaration, exposing
  a direct call's actual wrapper/list/scope handles. Known declarations require
  a declaration-only void(metadata) nonvariadic prototype, an ordinary call,
  metadata-as-value node input and exactly one valid scope/domain. Unused bad
  prototypes are rejected by final verification too. Ordinary/indirect/aliased
  callees are not inferred to be declarations.
- Added declare_noalias_scope_intrinsic for source-free construction with the
  existing typed call/metadata builders, and set_noalias_scope_declaration for
  replacing a call's scope. The setter retains instruction/argument-slot IDs,
  leaves shared old wrappers/lists alive and preserves equal-scope no-ops. Link
  failures restore fresh metadata/wrapper/value entries and hint flags. No
  intrinsic attribute set, no-alias proof or lifetime inference is added.
- Direct operand edits check proposed callees/arguments, including simultaneous
  final call changes. Shared list/scope/domain and wrapper-reference edits
  revalidate declaration users through the existing metadata contracts. Checked
  instruction construction/rewrites accept pending metadata graphs, while final
  verification requires completion. Reader deferral retains malformed known
  declarations for unverified inspection and native repair.
- Checked local Verifier.cpp::verifyNoAliasScopeDecl, the intrinsic-call rules
  and Intrinsics.td's definition. This implements the default structural
  single-scope rule. The reference's optional declaration-domination check,
  automatic scope remapping and broader lifetime analysis remain open.
- Seven public regressions cover native creation, constructor reuse, shared
  wrappers, identity-preserving edits, callee/argument previews, metadata graph
  rollback, malformed calls/prototypes, unverified repair, forward construction
  and foreign handles. Temporary ordinary metadata-function targets in the
  operand-transaction test are construction-only and erased before verified I/O.
  An internal test deliberately corrupts a parent to force failure after fresh
  allocation, proving exact arena/state rollback while a use-list hint is active.
- Focused Nix gates pass 227 tests across eleven targets:
  /tmp/llparse_noalias_declarations_focused.log. No fresh whole-suite run is
  claimed for this item.
- Five final verified print/reparse/DCE corpus replays retain every per-file
  acceptance, failure message and removal count across 1,516 inputs: assembler
  216/216 (128 removals), transforms 350/350 (554), benchmark 250/250 (0), mixed
  325/350 (336) and debug 349/350 (47). Reports:
  /tmp/llparse_noalias_declarations_{assembler,transforms,bench,mixed,debug}.json.
- The roundtrip example builds; formatting and diff checks pass. All-target
  Clippy with warnings denied passes: /tmp/llparse_noalias_declarations_clippy.log.

## 2026-10-17 — Optional noalias declaration dominance analysis

- Added noalias_scope_declaration_conflict and the opt-in
  verify_noalias_scope_declaration_dominance gate. NoAliasScopeConflict exposes
  actual scope and instruction handles for diagnostics or native repair. The
  default module verifier remains unchanged; queries do not mutate state.
- Grouping recognizes equivalent nondistinct named scope/domain tuples while
  preserving distinct and self-reference identities. Reachable declarations use
  sorted dominator-subtree intervals and instruction positions, avoiding a
  quadratic pair scan. Unreachable uses follow LLVM's vacuous-dominance rule;
  one static declaration never conflicts with itself.
- Checked local Verifier.cpp and Dominators.cpp source rules and adapted the
  LLVM noalias_scope_decl.ll fixture. Unlike the pinned optional verifier's
  32-declaration cutoff, all group sizes are checked. No LLVM executable
  comparison or general lifetime/no-alias proof is claimed.
- Eight new tests cover diamonds, loops, unreachable blocks, named/distinct
  identities, deterministic witnesses, errors and readonly behavior. An
  independent path-removal oracle checks 11,664 native four-block CFG and
  declaration placements. Fresh native scopes repair a 64-declaration conflict.
- Focused Nix gates pass 66 tests across seven targets:
  /tmp/llparse_noalias_dominance_focused.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_noalias_dominance_clippy.log. This additive,
  optional analysis does not change default reader, printer or pass behavior;
  no fresh whole-suite or corpus replay is claimed for this item.

## 2026-10-17 — Native alias scope cloning and atomic selective remapping

- Added declared_alias_scopes, clone_alias_scopes and remap_alias_scopes for
  transformation clients duplicating selected instruction regions. Fresh scopes
  retain original domains/descriptions and receive distinct self identities.
  Repeated native inputs deduplicate; equivalent nondistinct named tuples share
  one fresh scope within a generation. Separate calls produce fresh generations.
- Remapping updates declarations and alias.scope/noalias attachments together,
  applying the map once to original scope identities, including equivalent named
  tuples represented by different native IDs. Explicit target IDs survive;
  identity entries do not canonicalize other IDs. Conflicting mappings for one
  scope identity fail, including unused entries. Maps may contain chains/swaps.
- Selected consumers share new roots when they shared an old list/wrapper;
  unselected/source consumers and old payloads remain intact. Instruction and
  operand IDs, list order/duplicates, absent/empty distinctions and unrelated
  attachments survive. All final attachments are checked before a single
  declaration-operand transaction; installation then has no fallible step.
  Errors restore fresh arenas, reciprocal uses and formatting hints exactly.
- Checked local CloneFunction.cpp::cloneNoAliasScopes/adaptNoAliasScopes and
  Cloning.h. Domains remain original as in LLVM's helpers; descriptions here
  remain verbatim rather than acquiring a textual suffix. Region selection and
  semantic duplication/lifetime proofs remain the transformation's job.
- Seven public tests cover cloned loads/declarations, generations, equivalence,
  simultaneous maps, shared wrappers, native cross-function construction,
  malformed/foreign/pending inputs, no-ops and verified print/reparse. An
  internal test corrupts the final argument owner to force rollback after fresh
  attachments/wrappers are staged, with an active use-list hint.
- Focused Nix gates pass 73 tests across seven targets:
  /tmp/llparse_alias_scope_cloning_focused.log. These are additive APIs; default
  reader/printer/verifier/pass behavior is unchanged, and no fresh whole-suite
  or corpus replay is claimed for this item.
- Formatting and diff checks pass. All-target Clippy with warnings denied
  passes: /tmp/llparse_alias_scope_cloning_clippy.log.

## 2026-10-17 — Native branch weights and profile-aware successor swaps

- Added branch_weights and instruction_branch_weights, returning ordered native
  integer constant handles without narrowing unsigned bit patterns or widths.
  Queries distinguish other named profile families, reject known malformed
  shapes/types/opcode counts and report unfinished graph inputs as BrokenLink.
- Added add_branch_weights_metadata and set_instruction_branch_weights for
  source-free construction/replacement. Reciprocal metadata value uses remain
  explicit. Changed weights get fresh tuples, preserving old shared consumers;
  unrelated attachments retain order/identity. Removing recognized branch
  weights can repair bad counts/placement while retaining other profile families.
  Equal handle lists and absent removals preserve exact state.
- Added swap_branch_successors for conditional branches. It exchanges existing
  destination values and corresponding weights while retaining the condition,
  instruction/operand IDs and PHIs. Predecessor multiplicities do not change,
  including parallel edges. Differing weights swap even for equal destinations;
  equal destinations and symmetric weights are exact no-ops. The caller proves
  that the behavior change is appropriate or complements the condition separately.
- Checked local Verifier.cpp::visitProfMetadata, ProfDataUtils.cpp, MDBuilder.cpp,
  Instruction.cpp::swapProfMetadata and Instructions.cpp::swapSuccessors. Count
  rules include select/call/invoke/callbr and the pinned verifier's allowance for
  unconditional branch weights and arbitrary integer widths. The expected-string
  form is outside this pinned schema. No LLVM executable comparison is claimed.
- Six public tests cover every supported opcode/count family, native construction,
  wide/zero weights, shared roots, parallel PHIs, forward completion/repair,
  other profiles, malformed schemas, errors, no-ops and verified print/reparse.
  A library test forces the final branch-operand transaction to fail after new
  profile slots/uses are installed, checking complete rollback and active hints.
- Focused Nix gates pass 79 tests across seven targets:
  /tmp/llparse_profile_weights_focused.log. These additive APIs leave default
  parser/printer/verifier and generic metadata-edit coverage unchanged. Whole
  profile-family validation remains open; no fresh whole-suite or corpus replay
  is claimed for this item.
- Formatting and diff checks pass. All-target Clippy with warnings denied
  passes: /tmp/llparse_profile_weights_clippy.log.

## 2026-10-17 — Published profile contracts and native expected provenance

- Checked instruction construction, attachments, cloning and final verification
  now enforce branch-weight placement/count/type rules. Published tuple profiles
  also require the common two-operand/string-header prefix. Generic payload,
  operand, simultaneous assignment, value RAUW and metadata-reference edits
  recheck affected consumers against the proposed final graph, including
  transitive constant changes. Rejected edits preserve exact prior graph/use
  order and hints. Generic non-profile metadata remains unrestricted by this
  consumer-specific schema.
- Forward nodes/unfilled weights remain supported during checked construction;
  definite shape/type errors still fail. Reader deferral preserves explicit
  unverified inspection and native repair. Known operandless specialized nodes
  fail the profile prefix; other specialized debug nodes retain generic class
  checks because their actual LLVM operand layouts differ from source fields.
  Full specialized-profile layouts, function profiles and other profile-family
  payload semantics remain separate coverage work.
- The first corpus replay exposed three newly rejected benchmark inputs using
  the expected marker, absent from the pinned local LLVM checkout. Added
  BranchWeightProfile with native weights and an expected boolean, complete
  node/instruction queries, construction and checked setters. Weights-only
  setters retain completed provenance; full setters support origin-only edits.
  Successor swaps retain provenance. Unknown/repeated markers fail schema checks.
- Marker behavior follows the official LLVM BranchWeightMetadata documentation
  and ProfDataUtils origin/offset helpers, checked on 2026-10-17; other rules
  follow local Verifier.cpp at 096d061c1c2f91edef7186bd8b61067020f49898.
  No LLVM executable comparison or Python verifier bug is claimed. The initial
  three-file regression report is retained at
  /tmp/llparse_profile_contracts_without_expected_bench.json.
- Seven new public regressions cover malformed verified/unverified readers,
  shared/generic graph edits, rollback/hints, forward completion, transitive
  constants, clone rejection, rewrite filtering and expected provenance from
  minimized PENNANT Parallel/Driver and Shootout hash2 inputs. Existing weight
  tests now exercise marked profiles across all supported opcode/count families.
  A new library test corrupts a prefix or weight while preserving reciprocal
  links to prove final verification independently rejects both.
- Fresh before/after verified print/reparse/DCE replays retain every per-file
  result, failure message and removal count across 1,516 inputs: assembler
  216/216 (128 removals), transforms 350/350 (554), benchmark 250/250 (0), mixed
  325/350 (336), debug 349/350 (47). Reports:
  /tmp/llparse_profile_contracts_{before,after}_{assembler,transforms,bench,mixed,debug}.json.
- The roundtrip example builds; formatting/diff checks and all-target Clippy
  with warnings denied pass: /tmp/llparse_profile_contracts_final_clippy.log.
- The full Nix Rust suite passes 1,084 tests across 142 targets, including
  doctests: /tmp/llparse_profile_contracts_full_suite.log.

## 2026-10-17 — Native function entry profiles and effective count/GUID queries

- Added FunctionEntryProfile with native count/GUID ValueIds and a synthetic
  flag, complete node/function queries, source-free construction and checked
  replacement/removal. Integer widths/bit patterns, GUID order/duplicates and
  synthetic import hints remain represented rather than normalized away.
- Added effective function_entry_count and function_import_guids queries using
  local Function.cpp's rules. Real UINT64_MAX means unknown, synthetic counts
  require explicit inclusion, zero remains a count, and only real profiles
  contribute effective import GUIDs. Numeric queries return checked unsigned u64
  values or errors, while full snapshots preserve wider integer values. Effective
  GUID sets are sorted for deterministic output without rewriting raw lists.
- Setters isolate shared old tuples, preserve unrelated attachment order and
  repetition, repair duplicate prof records at the first old position and allow
  removal from declarations. Equal profiles/absent removals preserve exact state.
  Input/class/scope checks precede fresh nodes/slots; defensive rollback restores
  fresh arenas, reciprocal uses and hints on errors. No constants are reformatted
  or re-created by the profile builders.
- Checked pinned Function.cpp::getEntryCount/getImportGUIDs,
  MDBuilder.cpp::createFunctionEntryCount and Verifier.cpp::verifyFunctionMetadata.
  The explicit APIs require the integer forms used by functional consumers;
  default parser/verifier and generic function-metadata behavior is unchanged.
- Seven new regressions cover native creation, real/synthetic/unknown counts,
  high-bit and wide integers, GUID sets versus raw lists, shared roots, repeated
  type attachments, no-ops/hints, pending completion, malformed/declaration/
  duplicate repair, foreign inputs and verified print/reparse.
- Focused Nix gates pass 28 tests across four targets:
  /tmp/llparse_function_profiles_focused.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_function_profiles_clippy.log. These additive APIs
  do not justify another corpus replay or whole-suite run; no fresh broad gate
  is claimed for this item.
- Formatting and diff checks pass.

## 2026-10-17 — Selective metadata value remapping and iterative scope reachability

- Added clone_metadata_with_values, returning native roots while preserving
  original nodes, slots, wrappers, numbering and publication. Changed typed
  inputs seed an ancestor closure; only affected nodes/cycles are copied.
  Unchanged siblings and identities survive. Roots, shared paths, cycles,
  distinct flags, specialized/scalar fields and sparse input positions retain
  their structure. Maps apply once, including chains/swaps, with ownership/type
  checks for unused entries as well as installed inputs.
- Ordinary nodes cannot gain local values, and DIArgLists require coherent
  original and remapped scopes. Complete argument maps can move a list between
  functions without touching the source wrapper. Full fresh graphs are staged
  before validation; failures restore new arenas, reciprocal use order and hint
  flags. Identity/unused maps with no affected input are exact no-ops. Constants'
  internal graphs and wrappers are not remapped implicitly.
- Replaced shared recursive metadata reachability with iterative depth-first
  traversal, preserving field/error order, forward-leaf handling and seen-set
  effects. Deep local-scope checks now coexist with long named metadata paths.
  Block cloning still needs instruction/result/record/wrapper orchestration;
  this is its metadata-remapping prerequisite, not an implemented block clone.
- Seven public regressions cover native argument lists, source/copy publication,
  sharing/cycles, sparse specialized fields versus scalar properties, maps,
  invalid/foreign/pending inputs, scope/class errors, no-ops and verified I/O.
  An independent oracle checks 4,096 four-node copy graphs; a 4,096-node path
  exercises deep copying and scope validation alongside local lists. Library
  tests check 65,536 reachability/previsited combinations and traversal error
  order, plus forced late failure after allocation with exact rollback/active hints.
- Focused Nix gates pass 87 tests across eight targets:
  /tmp/llparse_metadata_cloning_final_focused.log. No fresh whole-suite run is
  claimed for this item.
- Five verified print/reparse/DCE corpus replays preserve every per-file result,
  failure message and removal count against the latest recorded baseline across
  1,516 inputs: assembler 216/216 (128 removals), transforms 350/350 (554),
  benchmark 250/250 (0), mixed 325/350 (336), debug 349/350 (47). Reports:
  /tmp/llparse_metadata_cloning_{assembler,transforms,bench,mixed,debug}.json.
- The roundtrip example builds and all-target Clippy with warnings denied passes:
  /tmp/llparse_metadata_cloning_clippy.log.
- Formatting and diff checks pass.

## 2026-10-17 — Native staged basic-block cloning

- Added clone_block_to_end and BlockClone maps for blocks, instruction results,
  instructions (including void), debug records, changed metadata wrappers and
  fresh assignment IDs. Copies preserve typed properties, names and mixed
  layout. Reserving all definitions before operand installation supports self
  PHIs, backedges and forward debug uses without textual reconstruction.
- External maps apply once with same-type/ownership checks, including unused
  entries. Owned definitions cannot be overridden. Cross-function copies reject
  unmapped external locals. Constants' internal graphs remain shared.
- Selectively remapped attachments and wrappers share metadata copies. Fresh
  DIAssignIDs propagate through metadata containers and copied store/record
  consumers. Wrapper scope follows the destination and remapped contents,
  including globally bound constant-only DIArgLists becoming local. Existing
  source objects and publication roots remain untouched.
- Copies are staged: callers prove duplication valid, wire incoming CFG edges,
  repair copied/external PHIs and restore dominance, EH and convergence rules.
  Inline debug scopes and alias/loop identity choices remain caller decisions.
  This API is not a complete region-cloning or inlining implementation.
- Preflight checks complete source links; rejected edits restore fresh arenas,
  destination layout, exact old use lists and hints. Debug names are installed
  only after fallible validation, preserving the existing name map on errors.
- Nine new regressions cover native self-loops, cross-function debug records,
  assignment tracking with compile-unit/subprogram/variable/location metadata,
  external successor-PHI repair, late rollback, invalid maps/targets, wrapper
  scope transitions, landingpads and callbr. Successful cases pass native
  verification and stable print/reparse; no LLVM runtime comparison is claimed.
- Focused Nix gates pass 73 tests across seven targets:
  /tmp/llparse_block_cloning_final_focused.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_block_cloning_final_clippy.log. No fresh whole-suite
  or corpus replay is claimed for these additive APIs; existing metadata clone
  regressions are included in the focused gate.
- Formatting and diff checks pass.

## 2026-10-17 — Selective constant graph remapping

- Added clone_constants_with_values for transformations that need to retarget
  symbols or blockaddresses inside shared constant-expression graphs. Iterative
  postorder traversal rebuilds changed ancestors through existing typed builders,
  preserving properties, result types, shared children and repeated roots.
  Unchanged nodes retain identity and changed expressions use normal interning.
- Explicit substitutions stop traversal and apply once, supporting identity
  barriers, whole-subgraph replacements, chains and swaps. Every map entry,
  including unused entries, requires owned live values of equal type. Globals,
  functions and indirect symbols are leaves rather than traversed definitions.
  Blockaddress function/block inputs can be mapped together across functions;
  mapping only a block into another function is rejected.
- Preflight checks complete reciprocal source links and source operand contracts.
  Rejected rebuilding restores fresh arenas, exact old use lists and hint flags,
  including uses of interned results outside the source graph. Only changed
  operand-bearing nodes are rebuilt, so literal caches and names are untouched.
  No folding, publication or changes to existing operand assignments are implicit.
  Instruction/block copy callers can supply returned constants as explicit maps.
- Six regressions cover native nested blockaddresses, published original/copy
  global initializers with verified print/reparse, sharing/interning, simultaneous
  substitutions, root barriers, global-definition boundaries, readonly errors,
  a 1,024-node path and late invalid-GEP rollback with an active use-order hint.
- Checked the pinned ValueMapper.cpp's explicit-map precedence, global-value
  boundary and blockaddress function/block remapping. This API preserves types
  and uses existing native constructors; LLVM's type remapper, lazy materializer
  and broader constructor folding are separate capabilities. No LLVM runtime
  differential comparison is claimed.
- Focused Nix gates pass 70 tests across six targets:
  /tmp/llparse_constant_cloning_final_focused.log. This additive API does not
  change default parser/printer/pass paths; no fresh corpus or full-suite run is
  claimed for this item.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_constant_cloning_clippy.log. Formatting and diff checks pass.

## 2026-10-17 — Extended hexadecimal float words and native x87 normalization

- Audited 1,000 fresh annotated-positive LLVM test inputs (seed 20261017).
  Transform/Feature/Linker/Instrumentation inputs roundtrip 499/500; CodeGen
  roundtrips 488/500. The selector is heuristic: raw failures include a Linker
  FileCheck driver, eight RISC-V iXLen templates, an AMDGPU version template,
  an NVPTX file whose RUN commands append missing metadata, an ARM file with
  34 hexadecimal fp128 digits, and a BPF call-site vararg immarg contract failure.
  These results do not establish that all selected files are standalone valid
  LLVM input, or settle the BPF verifier discrepancy. Audit reports:
  /tmp/llparse_ir_{coverage,codegen_coverage}_audit.json.
- Inspection of pinned LLLexer.cpp::HexToIntPair/FP80HexToIntPair exposed a real
  Rust decoding bug independently of those raw failures: zero-padding shortened
  fp128/ppc_fp128 tokens before splitting placed bits in the wrong words, while
  x86_fp80 tokens were incorrectly decoded as whole integers. The reader now
  follows LLVM's component consumption at every accepted payload length.
- An independent Clang comparison then exposed x87 unsupported-encoding
  normalization. Added a native semantic helper following APFloat.cpp's x87
  import/export rules. Unnormals become NaNs preserving sign/significand, and
  pseudo-denormals use exponent one. Native literal creation canonicalizes before
  interning; scalar integer-bitcast queries/materialization, reader and printer
  use the same rule. Ordinary signed zeros, subnormals, normals, infinities and
  NaN payloads retain their encodings. This is native semantics, with no source
  codec dependency introduced into IR or transformations.
- Hex payloads require nonempty ASCII digits before component slicing; signs,
  separators, Unicode and oversized extended payloads fail cleanly. This also
  closes empty 0xL/0xM acceptance and radix-parser leading-plus acceptance.
- Four regressions cover exact independent expected words at length boundaries,
  native values/canonical module output, malformed payloads, and x87 direct
  construction, interning, scalar-fold queries and materialization.
- Added scripts/compare_llvm_hex_floats.py. Nix Clang 21.1.8 agrees on 104/104
  emitted literal encodings: all 84 accepted extended payload lengths plus ten
  x87 edge encodings in direct and integer-bitcast form. The comparison ignores
  unrelated Clang module/global properties and tests IR reading/emission, not
  execution or target machine code. Evidence: /tmp/llparse_hex_float_final_oracle.log.
- Focused Nix gates pass 201 tests across seven targets:
  /tmp/llparse_hex_float_final_focused.log. The rebuilt roundtrip example replays
  both exact new manifests with identical per-file successes and failure text:
  499/500 and 488/500. Reports: /tmp/llparse_hex_float_final_{core,codegen}_corpus.json.
  No fresh full-suite run or Python bug/comparison is claimed for this item.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_hex_float_final_clippy.log. Formatting, Python syntax and diff
  checks pass.

## 2026-10-17 — Effective function and function-pointer alignment queries

- Added Module::function_alignment, resolving the separate property and legacy
  inline/group attributes. The last alignment attribute in reference order wins,
  rather than the largest value. Shared groups retain their native identities;
  later group edits remain visible. Unresolved groups and foreign/retired function
  handles are errors, and queries do not mutate the graph or its source hints.
- Added function_pointer_alignment and an explicit-layout variant. Independent
  Fi rules use only the target minimum (or one); Fn rules combine it with the
  effective function alignment. In particular, Fi0/default and Fn0 differ for
  aligned functions. Pointer storage size/ABI alignment remain separate.
- Followed the pinned LLVM reader's validateEndOfModule and AttrBuilder merge,
  plus Value::getPointerAlignment for pointer rules. Nix Clang 21.1.8 independently
  accepts/emits seven declaration/definition cases covering explicit properties,
  overriding groups, reference order, duplicate attributes and repeated groups:
  /tmp/llparse_function_alignment_reference{,.out}.ll. This compiler reference is
  not claimed to be the exact pinned LLVM checkout or a runtime execution test.
- A native print/reparse regression exposed an existing printer bug: inline
  alignment attributes were emitted before a conflicting raw property, which
  could override them on reparse. The printer now emits one winning inline
  alignment as the property, retaining shared group references and their later
  precedence. Native storage itself is unchanged.
- Five new tests cover native construction/edits, unknown groups, alignment
  precedence, target-rule combinations, wide values, pointer-storage independence,
  declaration/definition agreement, invalid handles and verified stable output.
- Focused Nix tests pass 146 tests across five targets:
  /tmp/llparse_function_alignment_focused.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_function_alignment_final_clippy.log. Formatting
  and diff checks pass. No fresh full-suite or broad corpus replay is claimed;
  the printer change only affects native inline legacy alignment attributes,
  which the reader already represents as the separate property.
  This is a native analysis API improvement; general strength-reduction solver
  coverage and complete LLVM expressiveness remain open.

## 2026-10-17 — Atomic native region cloning

- Added clone_blocks_to_end and RegionClone, accepting ordered source-block/new
  debug-name pairs and returning old/new blocks, instructions, records, values
  and assignment IDs. Sources are distinct blocks from one function; selection
  need not be contiguous, layout ordered or CFG closed. The destination may be
  the source function or another definition in the same module.
- Generalized single-block copying rather than adding a separate remapper.
  clone_block_to_end delegates and retains its existing BlockClone shape. Every
  selected block label and instruction result is reserved before any operands
  are installed. Cross-block PHIs, SSA uses, branches, forward debug references
  and backedges use one complete definition map. Mixed item layout is restored
  independently in each block.
- The whole region shares one metadata copy and one fresh DIAssignID per source
  identity, including stores and assignment records in different blocks.
  Wrappers and DIArgLists follow the complete local map. Typed properties and
  result debug names retain their existing copying behavior.
- Source-function membership is indexed once for batch validation, avoiding a
  full source layout scan per selected block. Empty selections still validate
  destination/maps but preserve exact state. Duplicate/mixed-function/foreign
  selections and overrides of any owned definition fail without mutation.
- Copies remain staged at CFG boundaries: callers wire incoming edges, repair
  boundary PHIs and establish dominance, duplication validity and EH/convergence
  placement. Constants remain shared internally; the constant remapper can use
  returned definition maps for explicit follow-up edits. Function properties,
  debug inline scopes and alias/loop identities require caller decisions. This
  is not a complete function-inlining or cross-module import implementation.
- Rejected edits roll back every block in the batch, metadata/wrappers, new
  arenas, destination layout, exact old uses and hint flags. Names are installed
  only after validation. Eight new regressions cover reordered loop bodies across
  functions, cross-block debug/list remapping, assignment identity sharing,
  external PHI repair, invoke/landingpad and callbr regions, late failure with
  active hints, invalid/empty selections and a 1,024-block native chain.
  Completed cases check native verification and stable print/reparse.
- Focused Nix gates pass 76 tests across seven targets:
  /tmp/llparse_region_cloning_final_focused.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_region_cloning_final_clippy.log. Formatting and
  diff checks pass. No default parser/printer/pass path uses the new batch API;
  the existing single-block regressions cover the delegated implementation.
  No fresh full-suite, corpus replay or LLVM/Python runtime comparison is claimed.

## 2026-10-17 — Wrapped and punctuation-adjacent global storage kinds

- A fresh annotated-positive CodeGen sample (2,000 inputs, seed 20261018)
  roundtripped 1,967 files and exposed a genuine parser gap in NVPTX/nofunc.ll.
  Its named global prefix ends with externally_initialized on one physical line;
  the next line begins with global. The collector treated that kind as a new
  anonymous definition rather than continuing the unfinished named prefix.
- Added lexical kind detection that skips quoted names and nested tokens.
  A global/constant kind can complete a wrapped prefix while complete named
  globals, aliases and ifuncs retain following anonymous-item boundaries. Named
  definition lookahead still prevents an incomplete prefix from swallowing the
  next named definition. Error locations retain the starting physical line.
- Global/constant kinds now use the reader's existing bounded keyword scanner,
  accepting type punctuation without required spaces, including anonymous
  globals. Identifier prefixes such as globali32 remain invalid. The value graph
  continues to receive native properties and linked initializers only.
- Three new token regressions check wrapped native properties, quoted names
  containing all kind words, anonymous-item separation, compact array/packed
  struct syntax, keyword guards, aliases/ifuncs and rejected-source locations.
- The raw NVPTX reproducer now roundtrips and is also accepted/emitted by Nix
  Clang 21.1.8. Python llparse accepts it; the comparison's sole difference is
  canonical omission of explicit default little-endian e in the data layout.
  Global contents/properties agree. Evidence: /tmp/llparse_global_prefix_python.log
  and /tmp/llparse_global_prefix_clang.{log,ll}. No Python bug is claimed.
- Exact replay improves CodeGen acceptance to 1,968/2,000, with only nofunc.ll's
  result changing. Every other per-file status/error is identical. Raw failures
  include templates, a BPF call-site immarg constraint and the 30-second timeout
  for Hexagon/autohvx/align-128b.ll; these remain separate follow-up work, not
  successful roundtrips. Reports: /tmp/llparse_target_coverage_audit.json and
  /tmp/llparse_global_prefix_target_after.json.
- The assembler manifest remains 216/216 with 128 DCE removals, with every
  per-file result/removal count unchanged:
  /tmp/llparse_global_prefix_assembler_after.json.
- Focused Nix gates pass 182 tests across eight targets:
  /tmp/llparse_global_prefix_focused.log. All-target Clippy with warnings denied
  passes: /tmp/llparse_global_prefix_clippy.log. No fresh full-suite run is claimed.
- Formatting and diff checks pass.

## 2026-10-17 — Avoid repeated shuffle-user validation during final verification

- Profiled the existing timeout on Hexagon/autohvx/align-128b.ll using macOS
  sample. The unmodified debug roundtrip eventually completed; the captured
  stack shows final verification repeatedly checking a whole mask's consumers
  for each aggregate operand, rebuilding integer-folding state each time.
  Evidence: /tmp/llparse_shuffle_sample.txt and
  /tmp/llparse_shuffle_profile_run.log.
- Separated installed constant-input checks from hypothetical assignment checks.
  Final verification retains local type/category/link checks and validates each
  actual instruction/constant shuffle consumer through its existing verifier.
  Aggregate/splat lanes no longer replay consumer checks individually. Public
  mutation paths retain their full replacement/dependent-user validation and
  rollback behavior; no persistent validation cache or module flag was added.
- Added a reciprocal-but-invalid graph regression for fixed aggregate and
  scalable splat masks, each used by instructions and constant shuffles. All
  four cases still fail final verification with InvalidShuffleMask.
- Focused Nix gates pass 53 tests across four targets:
  /tmp/llparse_shuffle_verification_focused.log. The expanded four-case consumer
  matrix also passes explicitly: /tmp/llparse_shuffle_verification_consumer_matrix.log.
- The rebuilt debug binary completes the original verified print/reparse case
  in a measured 8.832 seconds under the existing 30-second timeout:
  /tmp/llparse_shuffle_verification_timing.log. This is a single local timing,
  not a runtime guarantee or a timed assertion in the Rust tests.
- Exact 2,000-input CodeGen replay improves to 1,969/2,000. The shuffle timeout
  is the only changed per-file outcome; all other successes/errors are identical.
  Report: /tmp/llparse_shuffle_verification_target_after.json. Remaining raw
  template/constraint failures are retained; no fresh full-suite run is claimed.
- All-target Clippy with warnings denied passes on the final consumer matrix:
  /tmp/llparse_shuffle_verification_final_matrix_clippy.log. Formatting and diff
  checks pass.

## 2026-10-17 — Pointer producer alignment and preferred global placement

- Added Module::pointer_alignment and an explicit-layout variant. Native
  producers provide function-pointer target alignment, global guarantees,
  parameter align/sret facts, alloca alignment/default ABI alignment, call-site
  or matching direct-callee return alignment, and load !align metadata. Memory
  access alignment and byval pointee storage do not imply pointer alignment.
- Added global_preferred_alignment and an explicit-layout variant, following
  LLVM's global storage preference: explicit section/alignment pairs are exact,
  small explicit alignments outside sections receive ABI promotion, and large
  initialized objects prefer at least 16 bytes. Pointer guarantees use this
  preference only for strong linker definitions; declarations and weak
  definitions use ABI alignment unless explicitly aligned.
- Default queries snapshot module layout/type bodies. Explicit snapshots remain
  usable after module layout edits. AlignmentQueryError retains distinct native
  IR, type-resolution and layout causes. Queries preserve arenas, operand/use
  links, source names and hints; unsized opaque declarations conservatively
  return one while requests for their preferred storage layout fail.
- Numeric constants/null use pointer width and LLVM's maximum alignment clamp.
  Nonzero width-changing inttoptr pairs conservatively return one, matching the
  upstream OnlyIfReduced conversion query; zero folds to null across widths.
  Constant casts/all-zero GEPs are stripped. Other symbolic constants, nonzero
  GEPs, PHIs, aliases and unsupported producers remain conservative; this does
  not add general known-bits or assumption analysis.
- Compared against the pinned Value::getPointerAlignment and
  DataLayout::getPreferredAlign source. Independently invoked both helpers in
  the local Nix LLVM 21.1.8 dylib for 53 producer/preference/numeric facts. The
  temporary probe uses LLVM 21's one-byte Align ABI on this macOS machine; it is
  not a portable C API or an exact-version claim about the pinned checkout.
  Evidence: /tmp/llparse_alignment_reference.py and
  /tmp/llparse_alignment_reference.log. Its numeric expectations are asserted;
  the fixture tables agree with the emitted producer/preference facts.
- Five new tests cover native construction and edits, layout snapshots, named
  storage, linker distinctions, call/metadata precedence, numeric widths,
  unknown types, unfilled callees, foreign handles and stable verified output.
- Focused Nix gates pass 30 tests across five targets:
  /tmp/llparse_alignment_queries_final_focused.log. Formatting and diff checks
  pass. All-target Clippy with warnings denied passes:
  /tmp/llparse_alignment_queries_final_clippy.log.
  No fresh full-suite or corpus replay is claimed: these additive queries
  do not change existing reader/printer or pass behavior.
  Full LLVM expressiveness and general strength-reduction parity remain open.

## 2026-10-17 — Native dereferenceable-byte and deallocation facts

- Added PointerDereferenceability and Module::pointer_dereferenceability, plus
  an explicit-layout variant. Facts contain bytes, nullable-byte qualification
  and possible deallocation independently. They describe the value at definition
  without relying on LLVM's optional process-wide whole-scope/point switch.
- Arguments combine explicit byte attributes with byval/byref/preallocated/
  inalloca/sret storage. Calls take the maximum of site and matching direct
  callee bytes per kind; unconditional promises precede nullable ones. Loads and
  inttoptr use typed metadata queries, including zero-count fallback. Single
  allocas and non-extern-weak sized globals supply storage bytes. Store size,
  not allocation stride, matters; scalable allocas/ABI parameters supply their
  known minimum. Array allocas remain conservative.
- Added pointer_can_be_freed following the pinned LLVM static-scope helper:
  constants/global symbols and ABI memory parameters are protected; existing
  arguments in nofree/read-only plus nosync functions are protected, but fresh
  instruction results are not. The existing typed IR's statepoint name helper
  supports LLVM's special statepoint-example/AS1 collector rule, which observes
  current module declaration presence. Other collectors remain conservative.
- Shared pointer/type/layout failures now use PointerQueryError. Existing
  alignment APIs keep AlignmentQueryError as an alias, preserving their public
  signatures and variant matching. These APIs never infer nonnull from a
  zero-byte result; address-space null semantics, null_pointer_is_valid,
  writability, speculation and general lifetime/known-bits analysis remain
  separate.
- Followed pinned Value::getPointerDereferenceableBytes, canBeFreed,
  Argument::getPointeeInMemoryValueType and call return-attribute rules. Local
  Nix LLVM 21.1.8 verifies the new fixture. A temporary dylib probe enables its
  point-semantics option and asserts all 37 named fixture expectations against
  the actual C++ helper, with zero mismatches. Evidence:
  /tmp/llparse_pointer_facts_reference.py and
  /tmp/llparse_pointer_facts_reference.log. This version-specific local ABI
  probe is not a portable C API or an exact pinned-version claim.
- Five tests cover native construction/edits, shared contracts, store/alloc size,
  nullable metadata, scalable storage, call inheritance, GC declaration edits,
  nonmutation, errors and verified stable output. General LLVM expressiveness
  and strength-reduction solver coverage remain open.
- Focused Nix gates pass 33 tests across five targets:
  /tmp/llparse_pointer_facts_focused.log. Formatting and diff checks pass.
  All-target Clippy with warnings denied passes:
  /tmp/llparse_pointer_facts_clippy.log. Nix reported ignored evaluation-cache
  SQLite contention during concurrent startup; both gates completed successfully.
  No full-suite/corpus replay is claimed; production reader/printer and existing
  pass behavior are unchanged by these additive queries and the error re-export.

## 2026-10-17 — Target extension layout and legality properties

- Audited scalable/target storage against the pinned verifier. Existing final
  checks already reject scalable globals and unsized memory operations. Found
  missing HasZeroInit/CanBeGlobal handling for target extension types instead.
- Added Type::target_extension_info and TargetExtensionInfo, separating layout,
  zero-initializer support and global-storage permission. The existing layout
  query delegates to that table. spirv.Image retains pointer layout/global use
  but forbids zero; other spirv.* types allow both. aarch64.svcount allows zero
  but not globals. Unknown extensions have void layout and neither property.
  Byte-valued names and type/integer parameters remain native data.
- Native/fragment zero construction rejects forbidden initializers. Native
  global construction rejects direct disallowed target types. Final verification
  rechecks resolved constants/global storage, including named/forward aliases.
  Undef/poison remain legal first-class values. Aggregate-member restrictions
  are not invented beyond the pinned LLVM checks on direct target types.
- Four integration tests cover properties, prefix/exact-name distinctions,
  native rejected-construction snapshots, parameters, valid graph uses and
  stable roundtrips. Two internal tests construct reciprocal but invalid
  constant/global graphs and confirm final verification catches both.
- Nix LLVM 21.1.8 opt verifies the same 12 zero/undef/global cases as the rebuilt
  Rust roundtrip binary, with 12/12 acceptance decisions agreeing. Evidence:
  /tmp/llparse_target_extension_llvm_reference.log and
  /tmp/llparse_target_extension_rust_reference.log. This independent compiler is
  not claimed to be the exact pinned checkout version.
- Confirmed Python accepts/prints the forbidden spirv.Image/unknown zero
  initializers and unknown global. Recorded PY-006 in doc/python_bugs.md, with
  reproducers and source references. The external checkout remains unchanged.
  /tmp/llparse_target_extension_python_reference.log records the observations;
  all eight accepted matrix cases match Python through the differential driver:
  /tmp/llparse_target_extension_python_positive.log.
- Focused Nix gates pass 149 integration tests across six targets and both new
  internal verifier tests: /tmp/llparse_target_extension_focused.log and
  /tmp/llparse_target_extension_verifier.log. No fresh full-suite run is claimed.
- Exact assembler/DCE replay remains 216/216 with 128 removals. Every per-file
  status/error/removal count is unchanged from the previous manifest:
  /tmp/llparse_target_extension_assembler_after.json. General LLVM expressiveness
  and strength-reduction solver coverage remain open.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_target_extension_clippy.log. Formatting and diff checks pass.

## 2026-10-17 — Swift error storage contracts and safe LCSSA decline

- Added Module::is_swift_error_value for installed argument/alloca tags. Shared
  native checks enforce pointer/single-object allocation, allowed instruction
  users, store-address use, marked call arguments and fixed-parameter origins.
  Explicit and matching direct-callee attributes contribute; aliases and
  mismatched prototypes do not. Callbr, escaping arithmetic/casts and PHI uses
  are rejected. Metadata/debug references are not ordinary LLVM Users.
- Proposed operand, allocation, call and parameter-attribute changes use a
  read-only view of their final flags/inputs, including callers inheriting a
  callee attribute. Native creation, property edits, RAUW, rewrites and batched
  links share validation and existing rollback machinery. PHI append rejects
  forbidden values before allocating slots. Staged inputs support a valid
  caller/callee transition without publishing mismatched contracts.
- Kept LLVM's exact user/fixed-argument rules, including permitted self-stores
  and separate variadic/bundle behavior. Full signature checks are only needed
  when a direct callee actually marks the candidate parameter, avoiding a new
  quadratic prototype scan for ordinary large call argument lists.
- LCSSA preflight now declines escaping swifterror storage without edits.
  Found that Python and LLVM 21.1.8 both create an illegal exit PHI here. The
  original and Python-roundtripped input verify; Python's transformed output
  fails verification, while LLVM's own LCSSA invocation aborts on its inserted
  PHI. Recorded PY-007 and LLVM-006 with the checked-in reproducer. No external
  checkout was changed and no full-pipeline miscompile is claimed. Evidence:
  /tmp/llparse_swift_error_lcssa_reference.py and its .log/before/after files.
- Added scripts/compare_llvm_swift_error.py, comparing verifier acceptance and
  verified Rust roundtrips with opt. Nix LLVM 21.1.8 agrees on all 23 cases,
  covering allocation shape, use escape, inherited/explicit provenance, invoke,
  indirect calls, mismatched prototypes, variadic attributes and callbr.
  Evidence: /tmp/llparse_swift_error_llvm_comparison.log.
- Focused gates passed 41 tests across six targets. The final ten-test Swift
  target additionally exercises staged multi-object contract changes:
  /tmp/llparse_swift_error_focused.log and
  /tmp/llparse_swift_error_final_target.log. All-target Clippy passed, and the
  final test target's lint also passed:
  /tmp/llparse_swift_error_clippy.log and
  /tmp/llparse_swift_error_final_target_clippy.log.
- Exact corpus replays preserve all per-file statuses/errors/removal counts:
  assembler 216/216 with 128 DCE removals, transforms 350/350 with 554 removals,
  bench 250/250 with no removals. Reports:
  /tmp/llparse_swift_error_{assembler,transforms,bench}_after.json and
  /tmp/llparse_swift_error_corpus_comparison.log.
- The complete Nix Rust suite passes 1,163 tests across 153 targets, including doctests:
  /tmp/llparse_swift_error_full_tests.log. Formatting and diff checks pass.
  General LLVM expressiveness and the general strength-reduction solver remain
  open; this adds native contract enforcement and fixes one unsupported stage.

## 2026-10-17 — Permit combined inalloca/swifterror allocation markers

- The Swift audit independently confirmed that LLVM 21.1.8 accepts an alloca
  carrying both allocation markers. Rust's old setter and final-data checks
  rejected this combination with InvalidAlloca; the pre-fix observation is
  /tmp/llparse_swift_error_both_flags_rust_before.log.
- Removed that mutual exclusion. Both flags remain independently represented;
  shared Swift pointer/count/use checks still apply. A native regression covers
  complete construction, toggling inalloca through the setter, rejected integer
  storage with exact rollback, tag classification and verified stable output.
- Expanded the LLVM comparison with valid combined markers plus invalid
  integer-storage and array-count controls. This is a compatibility correction,
  not a weakening of the new Swift storage contracts.
- Focused Nix gates pass 141 tests across three targets:
  /tmp/llparse_swift_combined_focused.log. All-target Clippy with warnings denied
  passes: /tmp/llparse_swift_combined_clippy.log. The full suite above precedes
  this bounded follow-up; no additional full-suite run is claimed.
- The rebuilt Rust binary agrees with Nix LLVM 21.1.8 on all 26 acceptance
  cases: /tmp/llparse_swift_combined_llvm_comparison.log. Formatting and diff
  checks pass. The broader LLVM expressiveness goal remains open.

## 2026-10-17 — Inbounds pointer walks for native provenance queries

- Audited LLVM's inalloca call check: it follows stripInBoundsOffsets to a
  backing alloca, requiring a different walk from zero-offset pointer identity.
  Added Module::strip_inbounds_offsets and strip_inbounds_constant_offsets as
  complete native queries sharing the existing iterative pointer walker.
- Both modes require inbounds, retaining even zero-index non-inbounds GEPs.
  The unrestricted mode follows dynamic/undef/poison indices without reading
  unneeded index links. Constant-only mode requires concrete integer indices,
  including native foldable expressions; symbolic/undef/poison indices stop it.
  Casts and returned-call arguments are followed; aliases and other producers
  remain endpoints. Neither query computes offsets or proves equal addresses.
- Three new tests cover instruction and constant forms, negative/dynamic
  indices, zero-GEP barriers, returned-call chains, casts, alias boundaries,
  folded constants, required/unneeded staged links, cycles, native edits and
  foreign handles. Queries preserve complete native state and stable output.
- Independently invoked both actual helpers in Nix LLVM 21.1.8's dylib for the
  13 instruction cases: all 26 results agree. The temporary local probe passes
  a no-op function_ref callback using that version's C++ ABI; this is not a
  portable C API or an exact pinned-checkout executable comparison. Evidence:
  /tmp/llparse_inbounds_pointer_reference.py and its .log file.
- Focused Nix gates pass 11 tests across the new/existing pointer-walk targets:
  /tmp/llparse_inbounds_pointer_focused.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_inbounds_pointer_clippy.log. No fresh full-suite
  or corpus replay is claimed for this additive query API.
- Native inalloca call-provenance enforcement is the next consumer; it is not
  claimed complete by these queries. The broader LLVM IR goal remains open.

## 2026-10-17 — Checked inalloca provenance and transitive pointer edits

- Added conservative call-provenance validation through native inbounds pointer
  walks. A discoverable backing alloca must carry inalloca; unknown roots and
  non-inbounds GEP boundaries remain accepted. Fixed callee attributes are
  inherited only for a matching direct signature; explicit call attributes
  apply to indirect and variadic calls as well.
- Extracted the Swift candidate-property view into shared StorageContractView.
  Inalloca checks read proposed alloca/GEP/call properties and direct parameter
  attributes, including returned-argument propagation. Property setters reject
  invalid transitive consumers before publishing changes. Pointer operand
  assignments use transactional final links; batched changes, RAUW and native
  rewrites roll back exact reverse-use ordering and active use-list hints.
- Six native/source regressions cover complete creation, staged links,
  transitive casts/inbounds GEPs/returned calls, unknown-root boundaries,
  callee/attribute edits, rejected property-only joint GEP edits, successful
  simultaneous base/flag edits and exact failed-edit snapshots. Final verify
  rejects independently parsed invalid graphs even when their links are valid.
- Reproduced LLVM-007 in Nix LLVM 21.1.8: the verifier checks the last fixed
  parameter instead of the marked last actual argument. This causes wrong
  rejection, missed provenance and a SIGBUS with zero fixed parameters. Rust
  safely checks the actual marked argument; variadic native regressions and a
  checked-in valid fixture cover this intentional discrepancy. The pinned LLVM
  source has the same expression; no executable checkout-version claim is made.
- The repeatable scripts/compare_llvm_inalloca.py matrix agrees with LLVM 21.1.8
  on all 24 ordinary acceptance cases, including inherited and indirect
  attributes, dynamic inbounds walks, zero-offset barriers and invoke:
  /tmp/llparse_inalloca_llvm_comparison.log. The known crashing variadic case is
  documented separately. The positive provenance fixture also verifies in LLVM.
- Focused Nix gates pass 54 tests across eight targets; the final six-test
  provenance target also passes after adding the property-only joint-edit
  rollback and checked-in variadic fixture assertions. Evidence:
  /tmp/llparse_inalloca_focused.log and
  /tmp/llparse_inalloca_final_target.log. All-target Clippy with warnings denied,
  formatting and diff checks pass:
  /tmp/llparse_inalloca_final_clippy.log.
- Exact corpus replays preserve every per-file status/error/removal count:
  Assembler 216/216 with 128 DCE removals, Transforms 350/350 with 554 removals,
  benchmark 250/250 with no removals. Reports:
  /tmp/llparse_inalloca_{assembler,transforms,bench}_after.json.
- The full Nix run finished with 1,173 tests passing across 155 targets,
  including doctests: /tmp/llparse_inalloca_full_tests.log. Selected focused
  targets were rebuilt during the subsequent preallocated work, so this run
  is not claimed as a fresh single-state full gate for that later chunk.
- This does not claim stack-order/lifetime/target-lowering validation, complete
  LLVM expressiveness, or additional general strength-reduction solver coverage.
  No new Python bug is asserted by this work.

## 2026-10-17 — Checked preallocated call/frame relations

- Independent LLVM probes exposed Rust accepting fixed preallocated parameters
  without their required bundle/musttail alternative, and setup bundles on
  calls with no preallocated arguments. The pre-fix acceptance audit is under
  /tmp/llparse_preallocated_audit. The old operand-bundle producer regression
  used the latter invalid form; it now supplies a real preallocated parameter.
- Added native call/frame validation. Fixed effective preallocated parameters
  require exactly one of a preallocated bundle and musttail. A present bundle
  requires one correctly typed setup token, the expected setup call signature,
  a concrete count matching all effective preallocated arguments, and at most
  one consuming call per setup. The required-bundle trigger follows LLVM's
  fixed-parameter loop; variadic attributes still count when a bundle exists.
- Candidate call/parameter properties, setup count/callee edits, setup symbol
  renames, joint call edits, RAUW, rewrites and cloning recheck affected
  consumers. Integer count edits use the same unpublished input view as pointer
  edits; batched operand changes see final links. Missing links support staged
  construction. Failures preserve exact old native state and use-list hints.
- Eight new regressions cover source verification, entirely native creation,
  staged setup links, inherited/explicit contracts, rejected property/callee/
  count/name edits, successful joint callee/parameter changes, exact noops,
  token RAUW, atomic frame-token swaps and cloning. Isolated consumer cloning
  rejects shared frames, while whole-block cloning creates an independent
  setup and remains verified/stable after printing and reparsing.
- Focused Nix gates pass 56 distinct tests across eight targets, including the
  final eight-test preallocated target. Evidence:
  /tmp/llparse_preallocated_final_focused.log and
  /tmp/llparse_preallocated_cloning.log. The overlapping preallocated target
  grew from six to eight tests between those gates.
- The repeatable scripts/compare_llvm_preallocated.py acceptance matrix agrees
  with Nix LLVM 21.1.8 on all 20 cases: inherited and explicit parameters,
  indirect calls, tail markers, setup counts, shared frames and invoke.
  Evidence: /tmp/llparse_preallocated_llvm_comparison.log. This is a call/frame
  verifier comparison, not machine-code lowering or a pinned-checkout build.
- Exact corpus replays preserve every file's status, error and DCE count:
  Assembler 216/216 (128 removals), Transforms 350/350 (554), benchmark 250/250
  (0). Reports: /tmp/llparse_preallocated_{assembler,transforms,bench}_after.json.
- All-target Clippy with warnings denied, formatting, Python script syntax
  and diff checks pass: /tmp/llparse_preallocated_final_clippy.log. The fresh
  full-suite gate for that Rust state passes 1,181 tests across 156 targets,
  including doctests: /tmp/llparse_preallocated_full_tests.log. It started after
  fe718480 and completed while subsequent Rust edits/builds were isolated in
  a separate worktree and target directory, preserving this gate's state.
- General preallocation intrinsic schemas, standalone setup uses,
  preallocated.arg index/attribute rules and teardown-token rules remain open.
  These are subsequent protocol checks, rather than claims made by this chunk.
  No new Python bug is asserted. The broad LLVM IR goal remains active.

## 2026-10-17 — Audit the remaining preallocation intrinsic protocol

- Kept the Rust sources at fe718480 unchanged while its fresh full-suite gate
  runs. Read pinned Verifier.cpp's call_preallocated_setup/arg/teardown cases,
  the three Intrinsics.td signatures, and LangRef's protocol sections.
- An independent 15-case LLVM 21.1.8/Rust probe establishes eleven remaining
  rejection gaps: unused dynamic/undef setup counts; missing arg call-site
  attributes; negative/out-of-range/dynamic/undef argument indices; wrong arg
  and teardown tokens; setup tokens used as ordinary intrinsic arguments; and
  preallocated function attributes on ordinary calls. All LLVM rejections are
  ordinary verifier diagnostics, not crashes. Evidence and complete inputs:
  /tmp/llparse_preallocated_protocol_audit.{py,json,log} and
  /tmp/llparse_preallocated_protocol_cases/.
- Four follow-up probes establish three more gaps: declaration-provided
  preallocated does not satisfy an arg call's required call-site attribute;
  a group-provided attribute on an ordinary call is invalid; and an unused
  setup declaration with an i64 count violates the intrinsic signature.
  A call-site attribute group on preallocated.arg is a valid positive control.
  Evidence: /tmp/llparse_preallocated_protocol_attribute_audit.json.
- Added these nineteen cases to the checked-in comparison script behind
  --protocol. The default frame matrix still passes 20/20. With --protocol the
  combined result is 25/39: exactly fourteen LLVM rejections remain accepted by
  Rust, with all positive controls matching. This optional mode intentionally
  exits nonzero until the protocol gaps are implemented. Evidence:
  /tmp/llparse_preallocated_protocol_regression.log. Reproduce with
  python3 scripts/compare_llvm_preallocated.py --protocol --opt <opt-path>
  --rust-binary ../llparse_rusty_target/debug/examples/llvm_roundtrip.
- Positive controls also establish that LLVM accepts unused literal zero and
  negative setup counts. Do not replace the required literal check with an
  unconditional positive-count constraint. Argument indices use signed i32
  comparisons against their corresponding setup count. Runtime acceptance is
  not proof of defined stack/lifetime behavior or valid target lowering.
- Next implementation: classify the three intrinsic operations, validate their
  signatures and standalone local rules, check setup users and matching token
  origins, and extend candidate views/affected-user checks to index edits and
  call-site attribute-group definitions. Cover forward groups and staged links,
  exact rollback, native construction, token/callee/name changes, cloning and
  joint edits. Call-site groups count as call-site attributes; declaration
  attributes must not be inherited for this requirement.
- Keep nesting, dynamic stack lifetime and target ABI lowering separate from
  structural verifier checks. The LangRef describes additional runtime/UB
  conditions not established by these probes. No new Python or LLVM bug is
  asserted by this audit. The broad LLVM IR goal remains active.

## 2026-10-17 — Native preallocation intrinsic protocol checks

- Implemented the fourteen independently reproduced gaps through a bounded
  Setup/Argument/Teardown classifier. These nonoverloaded intrinsic declarations
  and calls now validate return/parameter signatures, nonvariadic shape and
  ordinary-call opcode. Standalone setup counts require literal i32 constants.
  Argument indices require literal, nonnegative signed i32 values below their
  corresponding setup count. Argument and teardown tokens must be actual setup
  results. Ordinary IR setup-token uses must occupy the designated intrinsic
  input or frame bundle; metadata/debug wrappers are not ordinary LLVM users.
- Argument materialization requires the call-site preallocated type attribute,
  including referenced groups. Declaration attributes are deliberately not
  inherited for this rule. Candidate group contents validate before publication;
  forward groups and missing links remain supported by staged APIs. Complete
  creation/rewrites continue requiring resolved groups, as their existing API
  regressions require. Reused the shared setup-count/schema query in frame
  validation, removing the duplicate producer-name/signature implementation.
- Integer-index edits join the existing count/token/callee/property/name/use
  checks. Setup edits validate standalone argument users even without a consuming
  call. Failures preserve exact snapshots and active hints. Selective RAUW,
  staged index/count repair, group-definition rollback, argument materialization
  clones and whole-block frame clones have native regressions.
- Seven new tests include entirely native forward-group construction and source
  negatives with independently valid use links. One old bundle regression now
  expects InvalidPreallocated for a malformed intrinsic declaration; unrelated
  bundle failures retain their exact InvalidCall expectation. Focused Nix gates
  pass 57 tests across eight targets:
  /tmp/llparse_preallocated_protocol_final_focused.log. All-target Clippy with
  warnings denied passes: /tmp/llparse_preallocated_protocol_clippy.log.
- Expanded the repeatable comparison with the complete protocol fixture,
  reader-folded count/index constants and forbidden setup invoke. All 42 cases
  agree with Nix LLVM 21.1.8:
  /tmp/llparse_preallocated_protocol_final_llvm_comparison.log. The prior optional
  protocol mode's fourteen Rust/LLVM mismatches are all closed. The complete
  positive fixture also verifies directly with LLVM opt.
- Used /Users/matze/dev/llparse_rusty_protocol and a separate target directory
  while the main worktree's full gate ran. The protocol sources are now frozen
  for the complete Nix gate, which passes 1,188 tests across 157 targets,
  including doctests: /tmp/llparse_preallocated_protocol_full_tests.log.
- Exact corpus replays preserve all per-file statuses, errors and DCE counts:
  Assembler 216/216 with 128 removals, Transforms 350/350 with 554 removals,
  benchmark 250/250 with none. Reports:
  /tmp/llparse_preallocated_protocol_{assembler,transforms,bench}_after.json.
  Formatting, Python comparison-script syntax and diff checks pass.
- Runtime nesting/lifetime/type-correspondence proofs and general intrinsic
  schemas/address-use rules remain open. No new Python or LLVM bug is asserted;
  the broader LLVM IR goal stays active.
- Fast-forwarded the verified protocol commit 2e6ae16a into rusty, rebuilt the
  main worktree's roundtrip binary and repeated the expanded comparison there:
  42/42 agree. Evidence: /tmp/llparse_preallocated_protocol_main_build.log and
  /tmp/llparse_preallocated_protocol_main_comparison.log. Removed the clean
  temporary worktree/branch after its tests and corpus processes finished.
- Follow-up LLVM probes reject storing an intrinsic function address in a
  global and passing it as an ordinary pointer argument. These general intrinsic
  use rules remain a concrete follow-up; constructor preflight/rollback and
  folded callee forms need coverage before imposing them across the native IR.
  Inputs: /tmp/llparse_preallocated_protocol_cases/address-{global,argument}.ll.

## 2026-10-17 — Native pointer constructor identities before intrinsic-use validation

- Audited intrinsic function uses against pinned Function::hasAddressTaken and
  instruction verification, then independently probed Nix LLVM 21.1.8. Globals,
  ordinary arguments/returns/comparisons, nonzero/inrange GEP callees and reserved
  namespace definitions expose remaining Rust validation gaps. Metadata and
  direct/constructor-folded callees are positive controls. Evidence:
  /tmp/llparse_intrinsic_uses_audit.json and
  /tmp/llparse_intrinsic_constant_callees_audit.json. General intrinsic-use rules
  remain open; enforcing them without native constructor folding would reject
  valid LLVM inputs.
- Extended fold_scalar_constant/materialize_scalar_constant with same-type
  scalar-pointer GEP identities (zero, undef/poison-refined or folded-zero
  indices, plus empty paths) and inverse address-space-cast pairs, including
  vectors. Nonempty inrange paths retain their constraints; nonzero/symbolic
  paths and layout-offset cancellation remain unevaluated. Native construction
  nodes, stable handles, reverse uses, active hints and caches remain unchanged
  by queries/materialization. Reader/printer share this semantic query.
- The source reader now recovers direct function identity, inherited returned
  attributes and the three preallocation intrinsic protocols through folded
  callees. The new complete positive fixture previously failed Rust with
  InvalidPreallocated despite verifying in LLVM:
  /tmp/llparse_pointer_constructor_before.log. Native graph tests check direct
  call/returned queries; source parsing no longer needs to retain those identity
  expressions to represent their values.
- Broad tests exposed an existing printer issue: an expression folded to an
  ifunc resolver symbol omitted its pointer type. The indirect-symbol writer
  now chooses grammar from the canonical native/literal form, fixing malformed
  `ifunc void (), @b` output. Empty-path and editable resolver tests now build
  native expressions explicitly. Nominal/nested source-path fixtures use genuine
  nonidentity GEPs; array/null tests retain both canonical identity facts and
  unevaluated nonzero coverage.
- Before finalizing, independent invalid-input probes caught identity folding
  erasing unsized struct/function/void source types. The fold now checks
  sizedness before returning its input. A second LLVM control established that
  sized homogeneous scalable structs can fold despite restrictions on retained
  GEPs; the guard deliberately checks the constructor precondition, not that
  later operation restriction. Native/source regressions cover both directions.
- Added scripts/compare_llvm_pointer_constructor_folds.py for actual LLVM
  initializer results, including zero/undef/poison/folded indices, no-wrap flags,
  empty/inrange paths, inverse/vector casts and unsized-source rejections.
- The final Nix suite passes 1,193 tests across 158 targets, including five new
  pointer-fold tests and both doctests:
  /tmp/llparse_pointer_constructor_sized_full_tests.log. All-target Clippy with
  warnings denied passes: /tmp/llparse_pointer_constructor_sized_clippy.log.
  Roundtrip and strength-reduction example builds, formatting, Python script
  syntax and diff checks pass.
- The independent Nix LLVM 21.1.8 comparison agrees on all 31 constructor folds
  and all three invalid unsized-source rejections, including the positive sized
  scalable-struct control: /tmp/llparse_pointer_constructor_sized_llvm_comparison.log.
  Both the complete new protocol/callee fixture and the revised nested-GEP
  fixture also verify directly with LLVM opt.
- Exact final corpus replays retain every file's status, error and DCE count:
  Assembler 216/216 (128 removals), Transforms 350/350 (554), benchmark 250/250
  (0). Reports: /tmp/llparse_pointer_constructor_sized_{assembler,transforms,bench}_after.json.
  Python strength-reduction fixtures retain 18/19 matches after ignoring local
  names, with zero Rust failures/unsupported cases and the same equivalent
  e-i64:64 versus i64:64 layout spelling difference:
  /tmp/llparse_pointer_constructor_sized_python_lsr.log.
- The general intrinsic address-use project still needs publication/context
  checks, constructor preflight/rollback and folded callee handling. No new
  Python or LLVM bug is asserted. Full LLVM expressiveness and general
  strength-reduction solver coverage remain open.

## 2026-10-17 — Reserved intrinsic functions and checked publication

- Added `Module::is_intrinsic_function` for the reserved `llvm.*` function
  namespace, including unknown names. Intrinsic definitions, ordinary data uses
  of their addresses, incompatible call prototypes and nonpermitted invokes now
  fail with `InvalidIntrinsicUse`. Definitions are checked before native arena
  allocation, declaration promotion and renames; block construction/copying also
  enforce the boundary.
- Publication checks follow semantic constant roots, preserving unused native
  construction DAGs and old handles retained after materialization. Shared
  zero-GEP/bitcast/address-space-cast folding recovers valid direct callees.
  Extended inverse address-space-cast folding from pairs to chains returning to
  the original type, with query/materialization snapshots proving no mutation.
- Preserved LLVM's exceptions: direct metadata references, metadata-only casts,
  constant casts consumed by assume-like annotation intrinsics, and designated
  ARC attached callbacks. Direct intrinsic arguments remain invalid. Receiver
  callee/name/property changes recheck all inputs so exceptions cannot silently
  survive an invalidating edit. Joint edits may detach an expression while
  changing its internals; rejected publication, RAUW and dependent constant
  edits restore exact uses, arena lengths, names and active hints.
- Audited local LLVM `Verifier.cpp`, `Function.cpp::hasAddressTaken`,
  `IntrinsicInst.h::isAssumeLikeIntrinsic` and `Function.h::isIntrinsic`.
  `scripts/compare_llvm_intrinsic_uses.py` agrees with actual LLVM 21.1.8 on all
  36 source cases, including statepoint, patchpoint, coroutine, SEH and Wasm
  invokes, folded callee chains and positive/negative metadata/annotation cases.
  Evidence: `/tmp/llparse_intrinsic_uses_llvm_comparison.log`. The executable
  permits invoking wasm.throw, unlike the pinned checkout's narrower list; both
  wasm.throw/rethrow are covered. Full intrinsic catalogs, overload mangling and
  automatic attributes remain separate coverage work.
- Added nine native/source integration tests covering namespace queries,
  definition preflight, ordinary opaque-pointer call controls, exact rollback,
  publication/dependent constant edits, metadata/annotation distinctions,
  invoke-callee edits and constructor folding. Updated older tests that had
  treated forbidden invokes or mismatched intrinsic prototypes as valid:
  allowed patchpoints retain invoke/prototype/argument-position coverage, and
  deliberately invalid IR remains inspectable through the unverified reader.
  The memory-intrinsic upgrade test retains CFG checks and now asserts rejection
  by final verification. No Python or LLVM bug is asserted by this work.
- Final frozen-source Nix verification passes 1,202 tests across 159 targets,
  including both doctests: `/tmp/llparse_intrinsic_uses_frozen_tests.log`.
  All-target Clippy with warnings denied passes:
  `/tmp/llparse_intrinsic_uses_clippy_final.log`. Formatting, script syntax,
  diff checks and both example builds pass; the usual main target's example
  binaries were rebuilt as well.
- Exact corpus replays preserve every per-file status/error/removal count:
  Assembler 216/216 (128 DCE removals), Transforms 350/350 (554), benchmark
  250/250 (0). Reports:
  `/tmp/llparse_intrinsic_uses_{assembler,transforms,bench}_after.json`.
  Python strength-reduction fixtures retain 18/19 matches with local names
  ignored, zero Rust failures and the same equivalent data-layout spelling
  difference: `/tmp/llparse_intrinsic_uses_python_lsr.log`.
  Full LLVM expressiveness, intrinsic-schema completeness and the general
  strength-reduction formula/cost solver remain open.

## 2026-10-17 — Consistent native constructor identities in call analyses

- Found a native/query inconsistency after the intrinsic-use work: zero GEPs
  and cancelling address-space-cast chains printed/reparsed as direct callees,
  but most call analyses still treated the original native graph as indirect.
  Added public `strip_constant_identities`, an iterative nonmutating query over
  existing-value scalar constructor folds. It stops at nonidentity/literal
  expressions, preserves graph identity and hints, and reports foreign handles,
  missing inputs and identity cycles explicitly.
- Integrated the same interpretation into matching-prototype callee/parameter/
  returned queries, memory/control effects, convergence, Swift-error and
  preallocation contracts, noalias declarations and statepoint signature checks.
  Kept LLVM's distinct lookup rules: function effects may come from a direct
  function with a mismatching prototype, while parameter attributes require
  prototype equality. Aliases, dynamic targets and nonidentity expressions
  retain their conservative behavior. Checked protocol/parameter name edits
  now traverse constant users, preventing those wrappers from hiding consumers.
- Evidence comes from local `InstrTypes.h::getCalledFunction` and
  `Instructions.cpp::{hasFnAttrOnCalledFunction,getMemoryEffects}`, together
  with the constructor-fold comparisons recorded in the preceding chunks.
  Queries recognize constructor identities rather than general pointer
  equivalence or offset cancellation. No Python/LLVM bug is asserted.
- Added seven integration tests. Native nested GEP/bitcast/address-space-cast
  wrappers preserve query snapshots and canonical print/reparse across control,
  memory, returned parameters, convergence, noalias, Swift-error and frame
  fixtures. Tests also cover mismatching prototypes, changing an index away
  from/back to zero, DCE removing a pure wrapped call, ownership and missing
  links, native-only construction, parameter/rename rollback and staged edits.
- A staged-construction test exposed newly strict nested-link checks rejecting
  otherwise repairable property edits. Checked construction now defers missing
  nested callee inputs, including setup frames used by consumers; public
  analyses and final verification stay strict. Restoring the link produces
  verified stable output. Focused evidence:
  `/tmp/llparse_call_identities_native_frozen.log` and
  `/tmp/llparse_call_identities_focused_frozen.log`.
- Final frozen-source Nix suite passes 1,209 tests across 160 targets including
  both doctests: `/tmp/llparse_call_identities_frozen_tests.log`. All-target
  Clippy with warnings denied passes:
  `/tmp/llparse_call_identities_clippy_final.log`. Formatting, diff checks and
  both example builds pass; the main target's examples were rebuilt too.
- Actual LLVM 21.1.8 comparison retains all 36 matching intrinsic-use cases:
  `/tmp/llparse_call_identities_llvm_comparison.log`. Exact corpus replays retain
  all per-file statuses/errors/DCE counts: Assembler 216/216 (128 removals),
  Transforms 350/350 (554), benchmark 250/250 (0). Reports:
  `/tmp/llparse_call_identities_{assembler,transforms,bench}_after.json`.
  Python strength-reduction fixtures remain 18/19 with local names ignored,
  zero Rust failures and the same equivalent layout spelling difference:
  `/tmp/llparse_call_identities_python_lsr.log`. Full LLVM expressiveness and
  the general strength-reduction solver remain open.

## 2026-10-17 — Poison metadata and UB-implying call-site promise weakening

- Added the missing native companions to poison flag removal: metadata and
  combined queries, metadata/combined weakening, and UB-implying attribute plus
  metadata weakening with default or explicit retained metadata kinds. Poison
  metadata is range/nonnull/align; UB attribute removal covers explicit
  parameter/return noundef/dereferenceable/dereferenceable_or_null. Debug
  locations and assignment IDs survive. These operations retain declaration and
  function contracts, operand roles, bundles, graph identity and context-owned
  shared nodes. No-ops/errors preserve hints; actual changes invalidate them.
- The two classifications are intentionally separate. Poison removal preserves
  immediate-UB metadata; default UB weakening preserves annotation and the three
  poison metadata kinds. Neither operation proves motion/speculation safety or
  removes inherent operation UB, inherited callee contracts or intrinsic control
  semantics. Staged calls with unset properties remain supported.
- Audited local LLVM Instruction.cpp's companion helpers,
  Attributes.cpp::getUBImplyingAttributes and
  Metadata.cpp::dropUnknownNonDebugMetadata. The latter preserves DIAssignID;
  debug locations live separately in LLVM and must be explicitly retained in our
  attachment model. No Python/LLVM bug is asserted.
- Added five native/source tests for each classification, metadata/node/use
  identity, call/function contract separation, exact retained-kind order,
  no-op/hint/error behavior, native construction, unfinished calls and
  invoke/callbr CFG/operand/result preservation. Fixtures include real debug
  locations, assignment IDs, poison/UB facts, explicit and inherited attributes,
  operand bundles, flags and unknown attachments.
- Added examples/weaken_instruction_promises and the repeatable
  scripts/compare_llvm_instruction_promises.py oracle. It calls actual exported
  LLVM Instruction members via the shared library, verifies both results and
  compares LLVM-canonical output, accounting for numbering and orphan metadata.
  LLVM 21.1.8 agrees on all eight cases across the two fixtures and four modes:
  `/tmp/llparse_instruction_promises_llvm_comparison_final.log`.
- Final Nix verification passes 1,214 tests across 161 targets including both
  doctests: `/tmp/llparse_instruction_promises_full_tests.log`. All-target Clippy
  with warnings denied passes: `/tmp/llparse_instruction_promises_clippy.log`.
  Formatting, diff checks and all three relevant example builds pass; the main
  target's roundtrip, strength-reduction and weakening examples were rebuilt.
  Existing passes/parser/printer paths are unchanged by these new explicit
  operations; no broader corpus/Python solver parity claim is made here.
  Full LLVM expressiveness and the general strength-reduction solver remain open.

## 2026-10-17 — Native post-dominance and control-dependence queries

- Added `PostDominanceInfo` through Module/CFG constructors, complementing
  forward dominance. Queries provide immediate/common post-dominators,
  reflexive/strict relations, selected reverse-DFS roots, virtual-exit children
  and ordered unique post-dominance frontiers. Every public block argument is
  ownership/scope checked; declarations have no real nodes. The view borrows
  the module immutably and is rebuilt after CFG edits.
- Covered all blocks, including unreachable and exitless/irreducible regions.
  Root selection follows local GenericDomTreeConstruction.h::FindRoots and
  RemoveRedundantRoots: backward coverage of real exits, layout-ordered LIFO
  forward DFS, reverse coverage of a furthest node and redundant-root pruning.
  The synthetic exit is an analysis-only Option tag, never an allocated IR
  value/block. Selected roots are distinct from all virtual-exit tree children.
  Infinite-region results follow LLVM's convention, not a termination proof or
  a universal claim about infinite execution. Frontiers describe explicit CFG
  control dependence, not implicit call effects or speculation safety.
- Reused the iterative Lengauer–Tarjan engine over an augmented reverse graph.
  Added five tests covering diamonds, multiple/different exits, parallel edges,
  unreachable regions, self/infinite/irreducible cycles, independent path
  avoidance for every block pair, immediate/common relations and frontiers,
  ownership/scope errors, no mutation, declarations and native reconstruction
  after edits. A 12,000-block exitless native graph verifies iterative behavior.
  Focused evidence: `/tmp/llparse_postdom_native.log`.
- Added the post_dominators example and repeatable actual-opt comparison script.
  LLVM 21.1.8 agrees on all 301 inputs (the eight-function fixture plus 300
  generated CFGs, seed 42): `/tmp/llparse_postdom_llvm_final.log`. A separate
  invoke/landingpad/resume and callbr fixture also matches:
  `/tmp/llparse_postdom_llvm_eh_callbr.log`. The decoder handles opt's omission
  of an explicit virtual-root node for a single real exit. No Python or LLVM
  bug is asserted.
- Full Nix suite passes 1,219 tests across 162 targets including both doctests:
  `/tmp/llparse_postdom_full_tests.log`. The final focused target also passes
  after strengthening its edit test: inserting an earlier exit changes selected
  roots and removes the old root's post-dominance of the entry chain, while
  retaining the disconnected infinite region. Evidence:
  `/tmp/llparse_postdom_native_final.log`. Final all-target Clippy with warnings
  denied passes: `/tmp/llparse_postdom_clippy_final.log`; formatting and diff
  checks pass, and the example is built in validation and main targets.
  This adds an explicit analysis without changing existing parser/printer/pass
  paths. Full LLVM expressiveness and the general strength-reduction solver
  remain open; no broader corpus or Python parity claim is made by this item.

## 2026-10-17 — Intrinsic-only types and fixed/variadic call boundaries

- The boundary audit found missing semantic restrictions on metadata, token
  and x86_amx. An independent 32-case LLVM 21.1.8/Rust probe found sixteen Rust
  overacceptances (correcting an initial commentary miscount):
  `/tmp/llparse_special_types_audit.json`. Local Verifier.cpp::visitFunction and
  visitCallBase establish the function/call distinctions, independently of a
  complete intrinsic catalog.
- Ordinary functions cannot take metadata/token/AMX parameters or return
  token/AMX. Nonintrinsic calls cannot have fixed metadata/token parameters;
  indirect or mismatched-prototype calls cannot return token/AMX. Preserved
  LLVM's accepted exceptions rather than banning the types globally: variadic
  positions may carry all three, including on ordinary/indirect calls, and
  AMX fixed parameters are permitted on opaque indirect/mismatched calls.
  Generic Type::Function construction remains capable of intrinsic prototypes.
- Added native constructor/argument/return/name preflight, checked call-context
  validation and independent final verification. Proposed property/callee
  states and dependent constant edits use shared constructor identity queries;
  failed edits/complete construction retain exact graph/arena state. Joint
  fixed-to-variadic edits work without an invalid intermediate. Missing callee
  links remain stageable and invalid graphs remain readable unverified.
- Preserved more specific protocol diagnostics: preallocation/frame checks run
  before the new generic call check, and statepoint rename constraints run before
  generic namespace/type placement. Updated older controls that had ordinary
  metadata consumers/token producers or ordinary AMX prototypes to use valid
  test intrinsic declarations, preserving metadata retirement, producer/schema
  rejection, namespace rollback and lossless-return compatibility coverage.
- Added six tests for native function and call creation, return/name/callee edits,
  rollback, generic type construction, namespace clearing, dependent constant
  roots, staged links, unverified sources and joint variadic edits. The new
  complete fixture also covers actual produced token/AMX values and metadata
  passed through ordinary/indirect variadic calls. Focused evidence:
  `/tmp/llparse_special_types_focused_frozen.log`.
- Added repeatable scripts/compare_llvm_special_function_types.py; actual LLVM
  21.1.8 agrees on all 36 cases, including folded intrinsic callees:
  `/tmp/llparse_special_types_llvm_final.log`. Syntax errors and crashes do not
  count as successful negative checks. No Python/LLVM bug is asserted.
- Final Nix suite passes 1,225 tests across 163 targets including both doctests:
  `/tmp/llparse_special_types_full_tests.log`. All-target Clippy with warnings
  denied passes: `/tmp/llparse_special_types_clippy.log`. Formatting, diff checks
  and both roundtrip/strength-reduction example builds pass; main-target
  binaries were rebuilt too.
- Exact corpus replays preserve every per-file status/error/DCE count: Assembler
  216/216 (128 removals), Transforms 350/350 (554), benchmark 250/250 (0).
  Reports: `/tmp/llparse_special_types_{assembler,transforms,bench}_after.json`.
  Python strength-reduction fixtures retain 18/19 matches with local names
  ignored, zero Rust failures and the same equivalent layout spelling difference:
  `/tmp/llparse_special_types_python_lsr.log`. Full LLVM expressiveness,
  intrinsic-catalog completeness and the general strength-reduction solver
  remain open.

## 2026-10-17 — Shared ARC callback identities and checked callback edits

- Reproduced a native inconsistency: installing a zero-GEP identity in an ARC
  attached-call bundle succeeded, but Module::verify rejected it as InvalidCall
  while the reader/printer recognized the same function identity. The original
  regression fails in `/tmp/llparse_arc_callback_before.log`.
- Added `call_arc_attached_function` and a shared constructor-identity resolver
  for public queries, final bundle validation and incremental use checks.
  Centralized the four supported callback names. Queries preserve the original
  graph and return a typed function handle, None for no bundle, or checked
  cardinality/name/kind/link errors. Consuming-call pointer/noreturn checks remain
  separate. Aliases and nonidentity pointer arithmetic remain invalid callbacks.
- Found and closed a second incremental hole: scalar literal folding had let a
  null callback bypass the attached-call role check. Resolved invalid callback
  assignments, dependent index edits and symbol renames now reject with exact
  graph/active-hint preservation; missing links remain stageable. Source syntax
  and parser/printer implementations did not need changes.
- Added three integration tests covering all callback names and nested
  identities, pure queries, preserved native operand roots, stable print/reparse,
  null/index/name rollback with active hints, malformed/duplicate/absent bundles,
  foreign handles and staged callback links. Focused tests, existing bundle
  schemas and intrinsic-use tests pass:
  `/tmp/llparse_arc_callback_focused_frozen.log`.
- Extended the actual-LLVM intrinsic-use oracle with 19 ARC cases, including
  identities and alias/null/empty/nonzero rejections. LLVM 21.1.8 agrees on all
  55 cases: `/tmp/llparse_arc_callback_llvm_comparison_final.log`. Oracle crashes and
  LLVM syntax failures no longer count as successful negative cases; Rust
  negatives must report semantic errors. No Python
  or LLVM bug is asserted.
- Final Nix suite passes 1,228 tests across 164 targets including both doctests:
  `/tmp/llparse_arc_callback_full_tests_final.log`. All-target Clippy with
  warnings denied passes: `/tmp/llparse_arc_callback_clippy_final.log`.
  Formatting/diff checks pass and roundtrip binaries were rebuilt in validation
  and main targets. This fixes native callback handling without changing source
  grammar or existing pass algorithms; broader corpus/Python solver comparisons
  were not repeated for this isolated resolver change. Full LLVM expressiveness
  and general strength-reduction parity remain open.

## 2026-10-17 — Complete the LLVM 21 built-in attribute catalogue

- The assumption API audit exposed a prerequisite: nine LLVM 21 built-in kinds
  were absent from the frontend, and alignstack lacked its return position.
  Comparing the official llvmorg-21.1.8 Attributes.td with the native table
  identified HybridPatchable, NoDivergenceSource, NoExt, DeadOnReturn,
  SanitizeType, SanitizeNumericalStability, SanitizeRealtime,
  SanitizeRealtimeBlocking and CoroElideSafe. Added all nine and the missing
  return position. The final inventory covers all 99 modern built-in kinds,
  payload classes and required positions, retaining four legacy entries:
  `/tmp/llparse_modern_attribute_inventory_after.json`.
- Shared native/source validation now checks dead_on_return's scalar-pointer
  parameter placement and the sanitize_realtime/sanitize_realtime_blocking
  conflict, including calls, inline/group combinations and proposed group
  replacement/completion. Native failures preserve exact graph state. Actual
  LLVM probes established that noext accepts noninteger/aggregate/void results
  and coexists with sign/zero extension; no extra restriction was invented.
- Added AttributeKind::is_integer_encoded, separating LLVM IntAttr encoding
  from structured frontend payloads. This includes memory/captures/FP masks/
  allocation information/unwind/vector-length payloads, but excludes enum,
  type, constant-range and initialization-list classes. It does not weaken
  typed constructor validation. This is needed to decode assumption facts
  without mistaking all structured attributes for noninteger attributes.
- Four new integration tests exercise native construction, source roundtrips,
  placement/type constraints, inline/call/group conflicts, atomic failed group
  replacement and forward completion, and payload classification. The complete
  fixture covers inline/group function attributes, call/return/parameter uses
  and aggregate noext. Focused evidence:
  `/tmp/llparse_modern_attributes_focused_final.log`.
- Added scripts/compare_llvm_modern_attributes.py. Actual LLVM 21.1.8 agrees on
  all 48 cases and independently verifies each positive Rust output:
  `/tmp/llparse_modern_attributes_llvm_final.log`. Rejections require semantic
  diagnostics (including LLVM parser placement diagnostics), not crashes or
  unsupported syntax. The initial 22-case audit had nineteen valid inputs
  rejected by the old Rust frontend: `/tmp/llparse_modern_attribute_audit.json`.
- The assumption probe also reproduced LLVM-008: ignore or a recognized string
  attribute bundle can bypass validation of a later malformed assumption.
  Recorded actual sources/status/diagnostics in doc/llvm_bugs.md and
  `/tmp/llparse_assume_ignore_verifier_audit.json`. No Python bug is asserted.
  Typed assumption APIs and assumption-specific validation are still open;
  this chunk completes their catalogue prerequisite rather than claiming that
  feature implemented or the broad IR goal complete.
- Final Nix suite passes 1,232 tests across 165 targets including both doctests:
  `/tmp/llparse_modern_attributes_full_tests.log`. All-target Clippy with
  warnings denied passes: `/tmp/llparse_modern_attributes_clippy.log`.
  Formatting/diff checks and both example builds pass; validation and main
  roundtrip/strength-reduction binaries were rebuilt.
- Exact corpus replays retain every per-file status/error/DCE count: Assembler
  216/216 (128 removals), Transforms 350/350 (554), benchmark 250/250 (0).
  Reports: `/tmp/llparse_modern_attributes_{assembler,transforms,bench}_after.json`.
  Python strength-reduction fixtures remain 18/19 with local names ignored,
  zero Rust failures and the same equivalent layout spelling difference:
  `/tmp/llparse_modern_attributes_python_lsr.log`. Full LLVM expressiveness,
  assumption APIs/validation and general strength-reduction parity remain open.

## 2026-10-17 — Typed native assumption facts and checked edits

- Added AssumeFact and AssumeStringAttribute with native Module::assume_facts,
  set_assume_facts and declare_assume_intrinsic APIs. Typed snapshots preserve
  subject/argument ValueIds, arbitrary integer widths, repeated facts and order.
  Variants cover alignment/offset, separate storage, built-in attribute facts,
  LLVM 21's fifteen recognized string tags and ignored facts. No parallel IR or
  source decoding is used by the query/editor. The helper does not infer
  intrinsic attributes, matching the existing noalias-scope helper policy.
- Added assumption schemas to incremental operand/call/name checks, dependent
  constant validation and final verification. Complete malformed edits fail
  atomically; missing links remain stageable. Replacement preserves the original
  call, condition and callee constructor root, attributes and metadata. Bundle
  slots are reused/retired through the shared call transaction; exact no-ops and
  rejected edits preserve arenas, links and active use-order hints.
- LLVM 21's verifier has a dedicated dereferenceable case accepting dynamic
  integer lengths, unlike dereferenceable_or_null and other integer-encoded
  attribute facts. Corrected the initial constant-only restriction after the
  external comparison exposed it. Alignment integers/offsets can also be
  dynamic. The schema checks do not assert truth, power-of-two alignment or
  normal parameter-attribute subject type rules that LLVM does not impose here.
- Actual LLVM accepts unused malformed llvm.assume declarations. Final native
  verification preserves this behavior, checking the prototype when called;
  the declaration helper requires a usable void(i1) declaration. Calls resolve
  through the existing native constant-identity query. Legacy attribute tags
  remain supported by the frontend's older language compatibility catalogue.
- Fixed Rust's acceptance of LLVM-008 malformed later facts: all bundles are
  checked even following ignore or recognized string attributes. Updated
  doc/llvm_bugs.md with the implemented rejection and native repair behavior.
  No Python bug or new LLVM bug is asserted.
- Seven native tests cover fact families, wide arguments, dynamic lengths, all
  string variants, source-free construction, repeated ordering, no-op hints,
  exact rollback, dependent constant edits, cross-function scope, callee/name
  changes and malformed graph repair. Focused evidence:
  /tmp/llparse_assumptions_native_corrected.log.
- Added scripts/compare_llvm_assumptions.py. Actual LLVM 21.1.8 agrees on the
  expected outcomes of all 178 cases, with the two documented LLVM-008
  acceptances reported separately. Each successful Rust output is independently
  verified by LLVM; negative cases require semantic diagnostics rather than
  crashes or unsupported syntax. Evidence: /tmp/llparse_assumptions_llvm_final.log.
- Exact DCE corpus replays preserve every per-file status/error/removal count:
  Assembler 216/216 (128 removals), Transforms 350/350 (554), benchmark 250/250
  (0). Reports: /tmp/llparse_assumptions_{assembler,transforms,bench}_after.json.
  Python strength-reduction fixtures remain 18/19 with local names ignored,
  zero Rust failures and the same equivalent layout spelling difference:
  /tmp/llparse_assumptions_python_lsr.log. This chunk changes no solver logic.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_assumptions_clippy.log. Validation and main roundtrip/strength
  examples were rebuilt; formatting and diff checks pass. General intrinsic
  schemas, full LLVM expressiveness and the general strength-reduction solver
  remain open; assumption facts do not supply dominance-based inference.
- The final Nix full suite passes 1,239 tests across 166 targets, including both
  doctests: /tmp/llparse_assumptions_full_tests.log. No test process remains
  pending for this chunk.

## 2026-10-17 — Native debug omission contracts and effective subprogram flags

- Investigated the open cross-flag Require equality dependency. Actual LLVM
  probes distinguish equal acyclic tuples from independent self/two-node cycles
  and distinct nodes, while reordered/defaulted debug fields and folded integer
  expressions can compare equal. A graph-handle comparison or simple cyclic
  bisimulation would be incorrect. Require matching remains open pending native
  constant/metadata identity semantics; this chunk supplies debug prerequisites.
- Extended the pinned schema generator to record all 165 optional field defaults
  among 198 field contracts across 31 kinds/92 field names. Required fields have
  no omission default. DebugFieldDefault distinguishes integer, boolean, symbol,
  null, empty string/list and presence-sensitive Unspecified states. Unseen
  checksum and signed-or-metadata fields do not acquire the constructor's unused
  numeric placeholder. The generator manifest retains source hashes/revision
  and now records contract/default counts; --check is reproducible.
- Added MetadataNodeData::debug_field_or_default, exposing borrowed explicit
  values versus typed omission defaults without constructing graph nodes,
  changing fields or resolving references. Defaults are reader contracts, not
  canonical metadata keys or a promise that an explicit default spelling is
  accepted. Native handles, explicit presence, field ordering and links remain
  available through the existing graph APIs.
- Added debug_subprogram_flags, which checks local field contracts and computes
  the effective u32 mask. Explicit spFlags takes precedence; otherwise the shared
  converter combines legacy booleans, true-by-default isDefinition and virtuality.
  Validation's definition/distinctness check now uses the same converter. Unknown
  bits survive; no graph ownership, referent or scope rules are weakened.
- Four native regressions cover omission completeness and exceptional defaults,
  pure explicit/default queries, 24 legacy combinations, numeric/symbolic explicit
  precedence, malformed fields, distinctness and unknown-bit stable roundtrips.
  The focused debug/payload/module-flag suites pass:
  /tmp/llparse_debug_defaults_focused_final.log.
- Added the debug_subprogram_flags example and actual-LLVM oracle. All 79 cases
  have their expected results against LLVM 21.1.8, with two separately counted
  LLVM-009 printing exceptions: /tmp/llparse_debug_defaults_llvm_final.log.
  Positive LLVM inputs pass verification with no diagnostics. The oracle exposed
  that LLVM drops unknown high bits when printing a mixed mask. Independent
  Require comparisons prove the high bits remain in LLVM's internal metadata;
  recorded sources/outputs in /tmp/llparse_debug_flags_unknown_audit.json and
  doc/llvm_bugs.md. Rust preserves those bits rather than matching printing loss.
  No Python bug is asserted.
- Generator --check, formatting/diff checks and all-target Clippy with warnings
  denied pass: /tmp/llparse_debug_defaults_clippy.log. Main roundtrip,
  strength-reduction and debug-query examples were rebuilt:
  /tmp/llparse_debug_defaults_main_build.log. No source grammar or transformation
  algorithm changed; broader corpus/Python solver comparisons were not repeated
  for this query/schema improvement. Full LLVM expressiveness, native metadata
  identity comparison, cross-flag Require validation and general LSR parity remain
  open.
- Final Nix full-suite verification passes 1,243 tests across 166 targets,
  including both doctests: /tmp/llparse_debug_defaults_full_tests.log. All gates
  for this chunk are finished. Following the user's steering, the next work item
  returns directly to the general strength-reduction port; further IR gaps will
  be addressed as the solver requires them.

## 2026-10-17 — Start the general LSR port with native recurrence algebra

- Returned directly to strength reduction following the user's steering.
  Inspected Python's recurrence, formula, expansion and target-policy code and
  the actual native pipeline. Added doc/strength_reduction_port.md with the
  implementation order and independent comparison points. The general solver
  remains open; existing selected-pattern execution is unchanged.
- Added llvm_analysis::recurrence with canonical modular Linear forms, native
  value and whole-form extension terms, arbitrary-width coefficients, duplicate
  combination, modulo-zero removal, addition/scaling/truncation and Python's
  exact signed stride quotient. Equality/ordering uses context IDs and native
  value identities, never source names or expression text. Explicit extensions
  retain the source width, preserving truncation before re-extension. Pointer
  widths come from target layout; unsupported nonscalar values return None.
- A shared arena interns terms without recursively owning expression trees.
  Context/width/foreign-module checks reject malformed operations without arena
  changes. RecurrenceExpressions borrows the module while analyzing, then
  into_data moves the owned ExpressionData arena out for mutable expansion.
  Existing Linear roots retain their IDs; the handoff requires no tree clone.
  These remain snapshots, not automatically refreshed facts after IR edits.
- Added generate_recurrence_algebra_expectations.py and a committed 588-case
  TSV/manifest from Python llparse, including direct recurrence/formula source
  hashes, reference revision and output hash. All native results agree with
  Python on widths 1, 8, 32, 64, 127 and 257, signed/unsigned extension, wrapped
  coefficients/constants, cancellation and exact stride quotients (including
  the reference's zero/zero identity convention). --check reproduces the files.
- Six new native tests include an independent bitvector evaluator, identity and
  ownership rejection, target pointer size versus index width, unsupported
  types, extension interning, 8,192-term construction/drop and the handoff to a
  mutable module with preserved value identity. Existing recurrence and native
  pipeline suites also pass: 18 tests across three targets in
  /tmp/llparse_recurrence_algebra_frozen_tests.log. This chunk adds no PHI/value
  description, invariant-product/quotient/min-max terms, candidate generation or
  solver execution yet; those remain the next porting stages, not IR audit work.
- Final all-target Clippy with warnings denied passes:
  /tmp/llparse_recurrence_algebra_clippy_frozen.log. Formatting, diff and generated
  expectation reproducibility checks pass. Validation is the focused suites plus
  all-target compilation/linting; the full suite and broad pass-output corpora
  were not rerun because this new analysis module is not wired into execution.
  No Python or LLVM bug was found by this algebra comparison. Next is native
  per-loop expression description and PHI recurrence discovery using these forms.

## 2026-10-17 — Native per-loop value descriptions and PHI recurrences

- Added LoopRecurrences and Expression over the native algebra/value graph.
  Descriptions retain type, modular start/step and a separate pointer base.
  describe filters unmodeled loop-local terms; describe_any preserves them.
  has_zero_step, has_variant_terms and is_loop_invariant make the distinction
  explicit instead of implying that every opaque zero-step expression is an
  invariant. Shared context/data handoff supports later formula search/expansion.
- Added native description of add/sub/disjoint-or, constant mul/shl, complement,
  truncation, invariant extensions, ptrtoint and scalar byte GEPs where pointer,
  index and offset widths agree. Derived arithmetic outside the loop is opened
  as well. Header PHIs support symbolic strides, updates spanning instructions,
  multiple agreeing entries/backedges and zero-step recurrences. Equivalent
  nonheader PHIs merge; conflicting or unsupported dependencies remain opaque.
- Evaluation uses an explicit event stack. PHI-dependent intermediates are not
  cached before resolution. Distinct provisional-PHI depths allow an update to
  be queried before its PHI without prematurely caching an opaque cycle; the
  initial native implementation's query-order bug was fixed and covered in
  reverse-order comparisons. Ownership/function scope, invalid headers and
  missing links retain typed errors. Queries leave IR, names and uses unchanged.
- Added four LLVM-verified fixtures and 56 generated Python descriptions, with
  source/input hashes and a reference revision manifest. All descriptions agree
  in both forward/reverse query order (112 observations), including pointer
  bases/differences, symbolic steps, multi-entry/latch cases, zero-step PHIs,
  extensions, opaque local loads and nonheader merges. The normal cargo tests
  need neither Python nor LLVM; generate_loop_recurrence_expectations.py --check
  reproduces the committed reference data.
- The native 8,192-instruction update test is stack safe and checks both update
  and PHI facts, starting with the update. Actual LLVM 21.1.8 verifies the same
  graph shape, while Python raises RecursionError at its default limit 1000.
  Recorded PY-008 in doc/python_bugs.md and evidence in
  /tmp/llparse_loop_recurrence_python_depth.json. No Python source was edited.
- Added the recurrence_descriptions example and updated the port roadmap. This
  is analysis-port progress, with no transformation/output coverage change.
  General products, quotient/mask/min-max terms, guarded extensions, shifted PHIs
  and enclosing recurrence terms remain open before the full use/formula/solver
  and native expansion port. Broader IR audits remain deferred to solver needs.
- Frozen validation passes 22 focused tests across four targets:
  /tmp/llparse_loop_recurrences_frozen_final_tests.log. All-target Clippy with
  warnings denied passes: /tmp/llparse_loop_recurrences_frozen_final_clippy.log.
  Formatting/diff checks and both expectation generators' --check pass. Main
  and validation description examples were rebuilt. The generator's live-binary
  mode also matches Python on all 56 values:
  /tmp/llparse_loop_recurrences_live_comparison.log. The example identifies
  function/header/value to distinguish multiple functions in one input.
  Full-suite and broad transformation corpus runs were not repeated because
  this analysis is not yet connected to the transformation pipeline.
- A final target-semantics check found PY-009: Python describes subtraction of
  two distinct ptrtoint operations on a non-integral pointer as constant zero.
  LLVM's contract explicitly allows those conversions to differ. The reproducer
  verifies under actual LLVM 21.1.8; evidence and the reference observation are
  in /tmp/llparse_nonintegral_recurrence_audit.json. Recorded the invalid analysis
  fact without claiming an observed end-to-end miscompilation.
- Native description now leaves non-integral ptrtoint instructions opaque using
  the supplied DataLayout. Distinct local conversions cannot cancel as a shared
  integer pointer term; repeated use of the same integer SSA result still can.
  Added a native positive/negative regression. The updated focused gate passes
  23 tests across four targets: /tmp/llparse_loop_recurrences_nonintegral_tests.log.
- Final non-integral-aware all-target Clippy passes:
  /tmp/llparse_loop_recurrences_nonintegral_clippy.log. Rebuilt main/validation
  examples and reran the live Python comparison: all 56 ordinary descriptions
  still match (/tmp/llparse_loop_recurrences_verified_live.log). Formatting/diff
  checks pass. PY-009 is an intentional separately tested semantic difference,
  not a hidden mismatch or a reason to weaken the native pointer guard.

## 2026-10-17 — Invariant products and common-factor recurrence normalization

- Added Product terms and typed Term/Sum factors to the shared native algebra.
  Multiplication flattens same-width products, extracts scalar coefficients and
  keeps nonconstant sums grouped. Narrowed wider terms remain explicit sum
  factors, preserving truncation semantics. Common-factor normalization handles
  x + x*y and x*y + x*z, including wrapped coefficients and cancellation.
- Shared factor/term ranks provide stable complexity/rank ordering. Linear/add/
  scale/truncate constructors can now intern newly canonicalized expressions and
  take mutable contexts. Scaling by one is an exact no-op. Width/ownership
  checks still precede changes for rejected operations, and ExpressionData retains
  the existing owned handoff. Terms contain arena IDs rather than owned trees.
- Loop descriptions now multiply a progressing expression by a runtime-invariant
  factor, including symbolic product starts/steps. Products of two progressing
  counters or of a counter and a varying local value remain opaque. Product
  walkers inspect both atomic/sum factors for local variation, ownership/scope
  and unresolved PHI references. Zero-step products with opaque local terms are
  retained by describe_any and excluded by describe.
- Expanded pinned Python algebra expectations from 588 to 924 cases and loop
  descriptions from 56 to 76. All match, including both loop query orders.
  Added an LLVM-verified invariant-product fixture and native independent modular
  evaluations, commutative/associative product identity, common-factor sharing,
  grouped sums, retained widths and long flat-product construction tests.
- The initial direct port reproduced Python's redundant single-product subset
  exploration. Native normalization now returns early when there cannot be two
  summands to combine and finds a partner before constructing remainder products.
  A sixteen-factor product stays flat with bounded arena growth. Confirmed and
  recorded PY-010 with a successful four-factor Python control and a bounded
  sixteen-factor timeout: /tmp/llparse_product_subexpressions_python.json.
  Mathematical reference outputs are not asserted wrong; native ranks do not
  intentionally reproduce unused reference allocation side effects.
- Focused algebra/loop/old recurrence/native pipeline gates pass 25 tests across
  four targets: /tmp/llparse_products_flat_tests.log. This includes 924 reference
  algebra observations and 152 loop-description comparisons. No transformation
  pipeline behavior changed. Quotient/mask/min-max and enclosing recurrence
  terms, guarded extensions and the general formula/cost/expansion port remain
  open. No Python source was modified.
- Frozen all-target Clippy with warnings denied passes:
  /tmp/llparse_products_frozen_clippy.log. Formatting/diff checks and both pinned
  expectation generators' --check pass. The new fixture verifies with actual
  LLVM 21.1.8. Main/validation description examples were rebuilt and live Python
  comparison matches all 76 values: /tmp/llparse_products_live.log. Full-suite
  and broad transformation-output replays were not repeated because the new
  analysis still is not connected to transformation execution.

## 2026-10-17 — Invariant unsigned quotient, shift and mask terms

- Added typed Quotient terms with a native Linear numerator and arbitrary-width
  unsigned divisor. unsigned_divide/logical_shift_right preserve the source
  width, fold unsigned constants and share exact no-op forms. Zero divisors and
  out-of-range shifts return None without an invented numeric result. Signed
  literal encodings are interpreted as bit patterns of the numerator's width.
- Added mask_contiguous: one run of set bits becomes quotient/truncation/zero
  extension/scaling. Zero/all-ones masks shortcut; noncontiguous masks decline.
  Explicit reference grouping is retained when a symbolic form narrows to zero,
  preserving the Python representation rather than adding unrelated folds.
- Loop descriptions recognize UDiv/LShr/And only with a fully modeled invariant
  numerator and constant IR right operand. Unsupported masks, variable divisors,
  invalid shifts/division and operations on progressing counters remain opaque.
  Walkers inspect quotient numerators for variant terms and PHI dependencies;
  product factor complexity/rank ordering now includes quotient terms.
- Added an LLVM-verified quotient/mask fixture with nested quotients, unsigned
  constant boundaries, runtime strides, scaled addresses and supported/declined
  cases. The pinned description inventory expands from 76 to 107; native tests
  match each in both query orders (214 comparisons). The 924 existing algebra
  expectations remain unchanged, with new quotient-aware diagnostic codecs.
- New independent native tests cover all 8-bit numerator/divisor combinations,
  logical shifts, contiguous mask boundaries, negative literal encodings,
  divide-by-zero rejection, 257-bit values and divisors, quotient interning,
  retained numerator widths, product ordering and foreign-context checks before
  no-op shortcuts. Focused gates pass 27 tests across four targets:
  /tmp/llparse_quotients_fixed_tests.log. No new Python bug was found or inferred.
- This completes the unsigned quotient/mask portion of the recurrence port.
  Min/max and enclosing recurrence terms, guarded extensions, uses/formulas,
  cost selection and native expansion remain open. The transformation pipeline
  is unchanged; no broader IR audit was started.
- All-target Clippy with warnings denied passes: /tmp/llparse_quotients_clippy.log.
  Formatting/diff checks and both expectation generators' --check pass. The
  quotient fixture verifies with actual LLVM 21.1.8. Main/validation description
  binaries were rebuilt; live Python comparison matches all 107 values:
  /tmp/llparse_quotients_live.log. Full-suite and broad transformation-output
  replay were not repeated because this new analysis is not connected to pass
  execution. No required validation process remains pending for this chunk.


## 2026-10-17 — Invariant integer min/max recurrence terms

- Added typed signed/unsigned minimum/maximum terms with constant folding,
  duplicate removal, same-kind flattening and shared context ordering. Width and
  ownership checks precede mutation. Truncation is a flattening barrier.
- Loop descriptions recognize scalar min/max intrinsics with matching declaration,
  call prototype and actual argument types, plus all eight ordered integer
  compare/select predicates in either branch order. Progressing or opaque local
  inputs, unrelated calls/selects and malformed intrinsic signatures stay opaque.
  Term walkers inspect min/max operands for variation and PHI dependencies.
- The ordinary pinned Python inventory grows from 107 to 156 descriptions, each
  checked in both query orders (312 comparisons). Live native/Python comparison
  matches all 156 values: /tmp/llparse_minmax_live.log. Existing 924 algebra
  expectations remain current. No Python source was modified.
- Confirmed PY-011: Python flattens a wider min/max through truncation, creating
  mixed-width operands and an i16 expansion for a requested i8 expression. Added
  a separately verified reproducer and native width/semantic regressions;
  intentional correctness differences are excluded from ordinary parity cases.
- Focused gates pass 32 tests across four targets, including 262,144 independent
  8-bit min/max pair comparisons: /tmp/llparse_minmax_corrected_tests.log.
  All-target Clippy with warnings denied passes: /tmp/llparse_minmax_clippy.log.
  Main and validation description examples were rebuilt; both new fixtures
  verify with LLVM 21.1.8. Formatting, diff checks and expectation checks pass.
- This analysis is not wired into transformation execution. Full-suite and broad
  pass-output replay were not repeated, and general solver/output coverage has
  not changed. Enclosing recurrences, guarded extensions, uses/formulas, costs
  and native expansion remain work toward the general strength-reduction port.


## 2026-10-17 — Enclosing-loop recurrence terms and nested descriptions

- Added typed Recurrence terms carrying native header/start/step handles. Shared
  algebra validates loop membership, widths, context/function ownership and
  invariant start/step forms; invalid constructors do not allocate terms.
  Loop forests are cached per function and released with the immutable borrow.
- Canonicalization combines same-loop recurrences, cancels zero strides, folds
  invariant additions into starts and groups nested sums under the innermost
  loop. Truncation narrows both forms. Multiplication distributes only invariant
  factors; unrelated recurrences and nonlinear products retain separate terms.
  Product complexity/order and common-factor guards now include recurrences.
  Forms without recurrences bypass recurrence normalization without cloning DAGs.
- Per-loop description prepares ancestor header PHIs outside-in and caches each
  header preparation, keeping analysis calls iterative. Nested scalar counters
  and pointer offsets retain enclosing loop identities and pointer bases. Term
  scope/variation and PHI-dependency walkers understand the new representation.
- Unproved extensions of progressing/truncated recurrences retain the original
  narrow SSA operand rather than distributing widening across wrapped arithmetic.
  Guarded/no-wrap extensions, ranges and shifted PHIs remain open. No additional
  Python defect was inferred from the supported nested-loop cases.
- Added an LLVM 21.1.8-verified fixture with two/three loop levels. Pinned Python
  descriptions expand from 156 to 254, checked in both query orders (508
  comparisons). Existing 924 algebra observations remain current. Independent
  native tests evaluate 1,500 nested arithmetic cases across widths 1–257, 512
  unrelated-loop sum/product cases, scope errors, opaque local factors, stride
  cancellation and owned arena handoff.
- Focused gates pass 35 tests across four targets:
  /tmp/llparse_enclosing_frozen_tests.log. All-target Clippy with warnings denied,
  formatting and diff checks pass: /tmp/llparse_enclosing_frozen_clippy.log.
  Main/validation description examples were rebuilt; live Python comparison
  matches all 254 values: /tmp/llparse_enclosing_frozen_live.log. Both expectation
  generators' --check pass. No Python checkout sources were modified.
- This new analysis still is not connected to transformation execution. No
  full-suite or broad pass-output replay was repeated for this chunk; the general
  strength-reduction solver and its use/formula/cost/expansion port remain open.


## 2026-10-17 — Recurrence range proofs, entry guards and backedge bounds

- Added inclusive signed/unsigned ValueRange queries over every current algebra
  term kind, with iterative DAG evaluation and width checks. Native opaque-value
  bounds cover masks, extensions, shifts/quotients, or and bounded PHI unions.
  Products and min/max combine interval corners; enclosing recurrences use
  proven nonwrapping backedge bounds. None denotes an unavailable proof.
- Added typed entry-guard extraction through single-predecessor chains (up to
  32 blocks), including native predicate inversion/swapping, constant offsets,
  intersection and endpoint inequality refinement. Prior-iteration PHI inputs
  do not inherit entry guards. Added cached outside-in loop count preparation.
- Count proofs use header/latch tests that dominate all backedge sources, exact
  modeled constant strides and invariant bounds. They check the actual final
  counter, including non-unit-step overshoot, and decline possible wrap/bypass.
  Confirmed Python defects PY-012 (3 reported backedges versus 23 actual) and
  PY-013 (2 reported versus unbounded, plus an incorrect [0, 2] counter range).
  LLVM 21.1.8 verifies both reproducers; the committed read-only reproduction
  script records /tmp/llparse_recurrence_range_python_bugs.json.
- Added recurrence_ranges diagnostic, native fixtures and pinned expectations:
  418 observations checked in both query orders (836 checks), with 417 exact
  Python matches and one explicitly recorded native precision improvement.
  The guarded masked extension retains [0, 96] natively; Python's broader
  signed [-128, 120]/unknown unsigned result is conservative, not a bug.
- Independent tests enumerate every 8-bit input for 500 guard shapes, simulate
  720 counter loops, exhaust quotient/contiguous-mask result bounds, cover opaque
  instruction/PHI bounds and retain a stack-safe 8,192-extension DAG. Wide
  257-bit constants, vector/pointer declines, ownership errors, a nonwrapping
  overshoot control and both Python bug cases are covered.
- Focused verification passes 43 tests across five targets:
  /tmp/llparse_ranges_verified_tests.log. All-target Clippy with warnings denied
  passes: /tmp/llparse_ranges_verified_clippy.log. Formatting/diff checks pass.
  Main/validation analysis examples were rebuilt. Live range checks are recorded
  in /tmp/llparse_ranges_frozen_live.log; all existing 254 ordinary descriptions
  also match: /tmp/llparse_ranges_descriptions_live.log. The 924 algebra
  expectations remain current. No Python checkout sources were modified.
- Range proofs are not yet wired into guarded/no-wrap extension descriptions
  or transformation execution. That integration and shifted PHIs are next;
  uses, formulas, cost selection and native expansion still remain for the
  general strength-reduction solver. Full-suite/broad pass-output replay was
  not repeated for this analysis-only chunk; pass-output coverage is unchanged.


## 2026-10-17 — Proof-aware widened recurrence reads

- Added describe_extended/describe_extended_any for scalar signed/unsigned wider
  reads, with checked widths, no-op equal-width behavior and pointer/vector
  declines. Ordinary sext/zext instructions use the same native analysis path.
- Unified ordinary, extended and enclosing-loop queries on the iterative event
  stack. Cache/provisional-PHI identities include header/value/extension; a
  separate bootstrap cache phase prepares count facts before proof-enabled
  descriptions. This replaces eager ancestor-PHI scans and prevents provisional
  range failures from hiding later proved descriptions.
- Typed NSW/NUW flags distribute widening through add/sub/mul/shl and PHI
  updates, including symbolic invariant multipliers. Compatible cast chains
  collapse; whole-value extensions preserve unproved arithmetic and truncation
  barriers. Count/range proofs widen bounded counters and enclosing recurrences.
  Signed-boundary crossings and unproved unsigned decrements remain opaque;
  flagged NUW subtraction handles proved decrementing counters.
- Direct-query comparison caught an escaping-PHI precision regression in the
  initial implementation: merging an opaque local input pulled it past the
  exit. Extended exit PHIs now retain their own SSA value when the recurrence
  cannot be proved, and comparison covers the fix in both query orders.
- Added an LLVM 21.1.8-verified extension fixture. Ordinary Python descriptions
  grow from 254 to 327 (654 forward/reverse checks); range observations grow
  from 418 to 539 (1,078 checks), retaining one documented native precision
  refinement. Existing 924 algebra observations remain current.
- Added 594 direct sign/zero-extended Python queries checked in both orders
  (1,188 checks): 526 exact matches and 68 explicitly recorded invariant folds.
  The companion alternatives are derived using Python's ordinary strict
  descriptions, range proofs and algebra, never Rust output. The original
  reference TSV remains intact. These conservative differences are not Python
  correctness defects; no new Python bug was recorded or source modified.
- Independent tests check defined narrow execution of flagged symbolic
  arithmetic, all input bounds of a bounded 8-bit loop, a signed-boundary
  crossing, unsigned decrement declines/NUW proofs, mutually dependent PHIs,
  width/scope/no-op contracts and an 8,192-instruction extended update queried
  before its PHI. Focused gates pass 48 tests across five targets:
  /tmp/llparse_extensions_focused_tests.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_extensions_clippy.log. Formatting/diff checks pass.
- Main/validation description and range examples were rebuilt. Live ordinary,
  extended and range comparisons pass: /tmp/llparse_extensions_ordinary_live.log,
  /tmp/llparse_extensions_final_extended_live.log and
  /tmp/llparse_extensions_ranges_live.log. All expectation generators' --check
  pass. Full-suite/broad transformation replays were not repeated because this
  analysis still is not connected to transformation execution; pass-output
  coverage is unchanged. Shifted PHIs, additional nonnegative refinements and
  the general use/formula/cost/expansion solver remain open.


## 2026-10-17 — Shifted PHIs and widened exit-value scope

- Added a single-backedge shifted-PHI fallback after ordinary self-update
  analysis fails. An entry s and independently modeled update {s+d,+,d}
  produce {s,+,d}, retaining native pointer bases and modular widths. Full
  expression-DAG invariance checks reject opaque local/provisional PHI terms.
  The normal successful path does not run the fallback or clone update forms.
- The shared iterative evaluator handles symbolic strides, lag chains, pointer
  counters and widened reads. Mismatched starts, different pointer bases,
  multiple backedge occurrences, zero-step sources and mutually dependent PHIs
  retain conservative opaque descriptions, matching the reference's scope.
- The bounded fixture exposed a remaining exit-PHI case in range-based widening:
  an escaping narrow recurrence was treated as a progressing widened read.
  Progressing range proofs now require an in-loop source. Escaping values retain
  their own opaque extended SSA value, consistent with Python. Enclosing-loop
  invariant recurrence widening remains supported.
- Added an LLVM 21.1.8-verified fixture. Pinned ordinary descriptions grow from
  327 to 381 (762 checks in both query orders); direct extended queries grow
  from 594 to 690 (1,380 checks), with 72 reference-derived invariant refinements
  and 618 exact matches. Range observations grow from 539 to 625 (1,250 checks),
  retaining one documented precision improvement. The 924 algebra expectations
  remain current. No new Python correctness defect was found or source changed.
- New independent tests simulate simultaneous PHI updates for wrapping integers,
  pointer offsets and defined NSW/NUW widened lag chains. Tests also cover
  decline cases, stable bounded exit values and a 2,048-PHI chain queried at its
  final lag before its source counter. Focused gates pass 52 tests across five
  targets: /tmp/llparse_shifted_focused_tests.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_shifted_clippy.log. Formatting/diff checks pass.
- Main/validation description and range examples were rebuilt. Live comparisons
  pass: /tmp/llparse_shifted_ordinary_live.log,
  /tmp/llparse_shifted_extended_live.log and /tmp/llparse_shifted_ranges_live.log.
  All expectation generators' --check pass. Full-suite/broad transformation
  replays were not repeated because this analysis is not yet wired into pass
  execution; final-pass output coverage is unchanged. Next is interesting-use
  collection, with additional nonnegative refinements driven by concrete cases;
  the general formula/cost/expansion solver remains unported.


## 2026-10-17 — Native IVUsers collection and exact operand snapshots

- Added llvm_analysis::iv_users with iterative depth-first collection from loop
  header PHIs. Native reverse links discover users; precomputed reverse function
  layout orders them. Legal integer/pointer widths and describe_any progression,
  escaping PHIs, already processed users and PHI cycle boundaries match Python.
- CounterUse groups a native user/source ValueId and retains every matching
  OperandId in operand-index order, plus its expression and an initially false
  post-increment flag. Repeated call arguments and store value/address roles
  stay distinct. Metadata/debug wrappers are ignored as noninstruction users.
  CounterUses exposes processed instructions; seeded walks validate function
  scope and preserve the caller's set on error. LoopRecurrences now provides
  immutable module/function/loop-info views to native analysis clients.
- Added iv_users diagnostic, scalar-GEP preparation integration and pinned
  expectations: 61 uses and processed sets for 37 loops, totaling 98 exact
  Python observations. Native tests check both loop orders (196 comparisons).
  Shared the diagnostic expression codec with recurrence_descriptions.
- Independent tests cover repeated slots, debug-only users, variant terms,
  escaping PHIs, processed seeds, invalid scope/links, error rollback and an
  explicit use-list permutation that changes links' order without changing the
  collection. An 8,192-addition side chain completes on the native event stack.
- Confirmed and recorded PY-014: after all 8,198 instruction descriptions warm
  successfully, Python's recursive collector overflows at limit 1,000 after
  entering 998 instructions. A 32-addition control succeeds. Both inputs verify
  with LLVM 21.1.8; the read-only reproduction script records
  /tmp/llparse_iv_user_python_depth.json and its _control counterpart. No Python
  checkout source was modified.
- Focused gates pass 57 tests across six targets:
  /tmp/llparse_iv_users_frozen_tests.log. All-target Clippy with warnings denied
  passes: /tmp/llparse_iv_users_frozen_clippy.log. Formatting/diff checks pass. The new
  corpus fixture verifies with LLVM 21.1.8. Main/validation analysis examples
  were rebuilt and live IVUsers comparison passes:
  /tmp/llparse_iv_users_final_live.log. Existing ordinary/extended/range live
  checks and all 924 algebra expectations remain current.
- Collection is ready for native consumers; post-increment classification,
  typed use/fixup grouping and the formula/cost/search/expansion solver remain.
  Transformation execution is not yet connected to these new analyses, so no
  broad final-pass corpus or full-suite replay was repeated for this chunk and
  final-pass output coverage is unchanged.


## 2026-10-17 — Post-increment and exact-slot LSR classification

- Added lsr_uses with typed use categories, post-increment decisions and owned
  classified snapshots. Every snapshot's source/user scope, arena roots, types,
  widths and complete repeated operand slots are checked against the current
  graph. Input records and IR are unchanged; existing post marks are retained.
- Outside uses are post-increment when the unique latch dominates the user or
  every matching PHI incoming edge. In-loop uses remain pre-increment; missing
  unique latches and unreachable dominance lookups decline inference. Native
  normalization subtracts the stride from the start without modifying the
  retained raw expression. PHI placement records each predecessor edge.
- Exact load/store/atomicrmw/cmpxchg address slots carry their accessed type.
  Repeated store-value slots remain Basic. EQ/NE with an invariant bound becomes
  a typed compare-to-zero difference when compatible bases cancel. Self compares
  and incompatible pointer bases remain Basic. Special is reserved for later
  formula candidates; target-aware offset extraction/grouping are still open.
- Added an LLVM 21.1.8-verified fixture. Raw IVUsers expectations grow from
  61 uses/37 loops to 80 uses/42 loops (122 observations); the new classified
  inventory also has 122 observations, checked in both loop orders. Classified
  expressions/post flags follow actual Python helpers. Two explicit per-slot
  role refinements correct the pair-level classification of stored pointers;
  the manifest preserves their provenance rather than claiming exact parity.
- Independent tests cover modular EQ/NE differences and post-read execution,
  PHIs with mixed incoming placement, nonunique latches, all memory families,
  same/different pointer bases, a 32-bit pointer layout with i64 memory accesses,
  existing-mark idempotence, stale/foreign snapshot errors and unreachable users.
  Confirmed PY-015: a legal dead-block counter use raises KeyError in Python's
  post-increment helper, with a reachable positive control. The committed
  read-only reproducer records /tmp/llparse_post_increment_unreachable_python.json;
  an end-to-end pipeline failure was not claimed. No Python source was modified.
- Focused gates pass 64 tests across seven targets:
  /tmp/llparse_lsr_uses_focused_tests.log. All-target Clippy with warnings denied
  passes: /tmp/llparse_lsr_uses_clippy.log. Formatting/diff checks pass. Main and
  validation analysis examples were rebuilt; raw and classified live checks
  pass: /tmp/llparse_lsr_uses_raw_live.log and
  /tmp/llparse_lsr_uses_classified_live.log. Existing recurrence/extension/range
  live checks and all 924 algebra expectations remain current.
- These APIs prepare native inputs for fixup grouping. Register/immediate
  operations and target offset legality are next, followed by exit preparation
  and the general solver. Full-suite/final-pass corpus replay was not repeated
  for this analysis-only chunk; transformation execution/output coverage is
  unchanged.

## 2026-10-17 — Target-aware fixup grouping and register arithmetic

- Added native lsr_registers arithmetic, pointer-base cancellation, symbol/unknown
  extraction and iterative immediate extraction through recurrence starts.
  Register operations validate arena, loop scope, native scalar widths and bases.
  Shared expressions are hashable for grouping and expose type-layout widths.
- Added typed target policy hooks with the reference x86 small/PIC address rules,
  signed32 immediates and feature options. Cost fields/order remain provisional;
  detailed cost modeling is explicitly deferred until more of x86 is modeled,
  per user direction. Further decomposition/division/extension register helpers,
  formulas, general selection/expansion and exit preparation remain open.
- Added target-aware exact-slot fixup groups: foldable offsets, reconciled spans,
  mixed access types, latest-group lookup, retained post flags and PHI placement.
  Classified snapshots now retain their loop header to reject cross-loop inputs.
  Neither inputs nor IR are changed by grouping.
- Extended iv_users with --groups. Pinned actual Python _get_use and
  _reconcile_new_offset observations cover 74 groups, 95 exact-slot fixups and
  43 processed sets (212 observations), with three documented stored-pointer
  slot-role refinements. Tests compare both loop orders and independently
  reconstruct modular address reads. New offset fixture is LLVM 21.1.8 verified;
  checks cover signed32 span splits, wide constants, symbols, scale constraints,
  overflow, preserved pointer bases and foreign-expression rejection.
- Confirmed PY-016: Python drops high bits when extracting an i64 immediate
  from an i128 constant with nonzero low bits. The committed read-only reproducer
  checks reconstruction and two passing controls. Rust retains the high remainder
  and tests widths 1–257. This is a helper-level bug, not a demonstrated final-pass
  miscompilation. Python source was not modified.
- Gates pass: 69 focused tests across eight targets
  (/tmp/llparse_fixup_groups_focused_tests.log), all-target Clippy with warnings
  denied (/tmp/llparse_fixup_groups_clippy.log), formatting and diff checks.
  The affected diagnostic was rebuilt in the main target. Raw/classified live
  comparisons retain all 122 observations each; the grouped comparison passes
  all 212. Logs: /tmp/llparse_fixup_groups_{raw_live,classified_live,live}.log.
- General transformation execution and final-pass parity remain unchanged;
  this is an analysis/grouping chunk, so full-suite and broad corpus replay were
  not repeated. The roadmap now states the backend handoff criterion: general
  rewrites and native expansion must work end to end with understood corpus
  differences; target selection/cost limitations should then drive x86 work.

## 2026-10-17 — Register decomposition and exact coefficient division

- Added checked zero/constant and enclosing-recurrence queries, from_base and
  register summation. Subexpression collection follows the reference complexity
  order, separates progressing starts/steps and splits enclosing recurrence
  starts up to three levels while retaining pointer bases at the cutoff.
- Added exact signed coefficient division, including enclosing starts/steps,
  with an explicit work stack and memoized DAG results. Zero divisors and
  nonmultiples decline; pointers support only identity division. Native widths,
  arena ownership and scope checks run before identity/zero shortcuts.
- Added lsr_registers diagnostics and a pinned Python generator. The inventory
  covers 474 source descriptions and 4,639 predicate, decomposition and division
  observations across eleven fixtures; all match the actual Python methods in
  both loop orders. Reconstruction checks sum the parts and multiply accepted
  quotients back. Independent modular execution covers wrapping counters and
  nested pointer strides. Additional cases cover depth-limited pointer bases,
  32-bit address spaces, wide signed coefficients and foreign/invalid inputs.
  The new fixture passes LLVM 21.1.8 verification. No new Python bug was found.
- All 75 focused tests across nine targets pass:
  /tmp/llparse_register_operations_tests.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_register_operations_clippy.log. Formatting and
  diff checks pass. The new diagnostic was rebuilt in the main target, and its
  live comparison passes: /tmp/llparse_register_operations_live.log.
- This chunk adds register operations for formula construction; it does not
  change transformation execution. Full-suite/final-pass corpus replay was not
  repeated. Next are typed formulas, initial construction and legality, then
  candidate generation and native expansion. Any-extension remains open, and
  detailed cost modeling stays deferred per user direction.

## 2026-10-17 — Typed formulas, initial matching and target legality

- Added native Formula and ScaledRegister. Nonzero scales are paired with their
  operands; base-register presence is derived from the operand list. Formula
  canonicalization, unscaling and last-element deletion retain repeated operands.
  Register-count maps preserve multiplicity for later candidate uniquing.
- Initial matching partitions modeled progression/invariant terms and opaque
  loop-local terms, including local pointer bases, then canonicalizes the result.
  Formula legality checks target foldability over complete offset intervals and
  the reference unit-scale base-sum fallback. Reconstruction validates scope and
  arena ownership and uses typed register arithmetic without graph edits.
  Target foldability alone is not an instruction-placement proof.
- Added iv_users --formulas and actual Python initial-match/canonicalization/
  legal_use expectations: 77 formulas, 98 exact-slot fixups and 44 processed
  sets, totaling 380 observations including formula operands. Both loop orders
  match with the existing documented store-slot refinements. Every group formula
  reconstructs its original expression. Additional tests exercise opaque local
  integer/pointer operands, canonicalization idempotence/multiplicity, malformed
  context/width/pointer combinations, globals, signed offset endpoints/overflow
  and unit-scale fallback. The new fixture passes LLVM 21.1.8 verification.
- All 80 focused tests across ten targets pass:
  /tmp/llparse_initial_formula_focused_tests.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_initial_formula_clippy.log. Formatting/diff checks
  pass. The affected diagnostic was rebuilt in the main target; all four live
  modes pass: /tmp/llparse_initial_formula_live_{0,1,2,3}.log. No new Python bug
  was established. The Python checkout remains unchanged.
- Formula APIs are not connected to general rewrite execution. Candidate
  generation/selection, native expansion, any-extension and remaining exit
  preparation still need work; detailed cost tuning remains deferred. Full-suite
  and broad final-pass corpus replay were not repeated for this analysis-only
  chunk, and final-pass parity numbers remain unchanged. The backend handoff
  criterion has not yet been met.

## 2026-10-17 — Local formula reuse candidates

- Added CandidateInputs with ordered stride ratios, EQ/NE negated factors and
  multiple interesting widths, collected from validated native counter snapshots.
  Added CandidatePlan with five staged generators: bounded reassociation,
  invariant combination, symbolic offsets, constant offsets and exact stride
  scales. Outside Basic groups can become Special for negated-register reuse.
- Candidate insertion requires canonical target-legal formulas. Per-use dense
  register IDs key an order-independent multiset, preserving multiplicity and
  first-seen register order. Plans retain exact fixup slots and cloned groups;
  inputs/IR remain unchanged. Foreign expressions, stale source slots, invalid
  ranges and completed-plan context errors are checked.
- Symbolic extraction exposed a Rust formula reconstruction gap: a pointer
  register whose base was extracted supplies byte offsets alongside the explicit
  symbol. Reconstruction now handles both base and unit-scaled slots without
  materializing a null pointer. Wide immediate/offset moves retain high bits;
  this extends the existing PY-016 protection, with no new Python bug claim.
- Added iv_users --candidates and actual Python input/generator expectations.
  The inventory covers 83 groups/104 fixups across 46 loops, 701 final local
  formulas and 3,296 staged observations, all matching in both loop orders with
  the existing documented store-slot refinements. Every generated formula
  reconstructs the original expression and has a unique register multiset.
  Independent execution tests all candidates for the scaled-address fixture
  across wrapping inputs. Additional checks cover legal local/external symbols,
  outside negations, wide constants, stage completion and validation errors.
  The added fixture passes LLVM 21.1.8 verification.
- All 85 focused tests across eleven targets pass:
  /tmp/llparse_local_candidates_focused_tests.log. All-target Clippy with warnings
  denied passes: /tmp/llparse_local_candidates_clippy.log. Formatting/diff checks
  pass. The diagnostic was rebuilt in the main target. Raw/classified/grouped/
  initial-formula/local-candidate live comparisons pass; logs are
  /tmp/llparse_local_candidates_live_{0,1,2,3,4}.log.
- The comparison calls individual local generators before the remaining compare
  rescaling, widening and cross-use offset stages; it is not full Python plan()
  parity. Search/native expansion, remaining exit preparation, chains and
  invariant fixups are still open. Detailed costs remain deferred per user
  direction. General transformation execution/final-pass corpus numbers are
  unchanged; broad final-pass replay and a full-suite run were not repeated for
  this analysis-only chunk. The backend handoff criterion has not been met.

## 2026-10-17 — Any-extension and widening reuse

- Added checked Registers::any_extend and integer truncation. Any-extension
  preserves low bits without promising specific high bits: signed constants,
  recovered truncated values, compatible cast signedness, whole-form sums and
  enclosing recurrence starts/steps use the reference normalization recipes.
  Recurrence work is memoized over an explicit DAG stack. Pointers decline.
- Added a guard-independent loop range query, retaining proven enclosing counts,
  for reusable register normalization. Borrowed contexts now expose term widths
  consistently with owned ExpressionData. Formula reconstruction can truncate
  wider integer registers to the use's width while rejecting pointer-width
  changes and narrower inputs.
- Added the widening candidate stage and register-use tracking across groups.
  A wider formula must have target-free truncation and share a register with
  another use. Tracking incorporates newly accepted candidates from earlier
  groups in this stage. Chain-only register reuse remains deferred with chains.
- Added lsr_extensions diagnostics and actual Python any-extension observations:
  1,467 queries over 489 descriptions. 1,464 match exactly; three explicit
  alternatives fold an extension of zero to zero using Python's own algebra,
  independently of Rust output. Raw reference observations remain intact. These
  are normalization differences, not a new Python correctness bug.
- Tests independently check modular low bits in both loop orders, all 8-bit
  input values with selected wider inputs, recovered truncations/signed casts,
  equal start/step roots, width/ownership errors, guard independence and an
  8,192-node extension DAG. Staged candidate expectations now include actual
  _generate_truncates calls: 91 groups/112 fixups across 48 loops, 731 final
  formulas and 4,273 observations, all matching with the existing store-slot
  refinements. Positive/unshared counters and a target denying free truncation
  are tested. Both new fixtures pass LLVM 21.1.8 verification.
- All 91 focused tests across twelve targets pass:
  /tmp/llparse_widen_focused_tests.log. All-target Clippy with warnings denied
  passes: /tmp/llparse_widen_clippy.log. Formatting/diff checks pass. Main-target
  iv_users, lsr_extensions and lsr_registers diagnostics were rebuilt. All five
  user/candidate modes pass live checks: /tmp/llparse_widen_live_{0,1,2,3,4}.log.
  Register and extension checks also pass:
  /tmp/llparse_widen_{registers,extensions}_live.log.
- Compare rescaling, cross-use offsets, selection/native expansion and remaining
  exit/chain/invariant preparation remain. Detailed cost tuning stays deferred.
  General rewrite execution/final-pass corpus numbers are unchanged; full-suite
  and broad final-pass replay were not repeated for this analysis/candidate-only
  chunk. The backend handoff criterion has not yet been met.

## 2026-10-17 — Cross-use offsets and ordered register-use tracking

- Added one ordered RegisterUses tracker, updated on every accepted formula.
  Widening now uses it as well. CandidatePlan exposes immutable header/input/use/
  tracker accessors so external consumers cannot invalidate use indexes by
  editing the lists. Per-use register multisets and source fixups are retained.
- Added cross-use constant-offset generation: first/last/nearest-above-midpoint
  choices, stable signed ordering and work deduplication, folded scaled offsets,
  explicit-add fallback and reference constant-cancellation filters. Midpoints
  use i128 without i64 overflow; signed64 differences wrap as in Python. Uses
  wider than 64 bits decline moves whose offset arithmetic would lose high bits.
  The complete work list is collected before candidate insertion.
- Extended the actual Python generator with _generate_cross_use_constant_offsets
  and final ordered _RegUses observations. All 6,535 observations match, including
  632 tracker entries and 959 final candidates across 101 groups/123 fixups and
  50 loops. Both loop orders are checked. Tracker membership is independently
  recomputed from accepted formulas; each candidate reconstructs the original
  expression or preserves its low bits for widened registers.
- Added concrete tests for scaled address offsets, explicit adds that reuse a
  neighboring counter, and signed64 MIN/MAX reuse with wrapping execution. A
  separate BigInt oracle covers midpoint endpoints and rounding toward zero.
  The fixture passes LLVM 21.1.8 verification. No new Python correctness bug was
  established, and the reference checkout remains unchanged.
- All 92 focused integration tests across twelve targets pass:
  /tmp/llparse_cross_use_focused_tests.log. The focused midpoint unit test also
  passes: /tmp/llparse_cross_use_initial_tests.log (93 tests total). All-target
  Clippy with warnings denied passes: /tmp/llparse_cross_use_clippy.log. Formatting
  and diff checks pass. The diagnostic was rebuilt in the main target; all five
  live comparison modes pass: /tmp/llparse_cross_use_live_{0,1,2,3,4}.log.
- Compare rescaling, selection/native expansion and remaining exit/chain/
  invariant preparation remain. Detailed costs stay deferred. Candidate APIs
  still are not connected to general rewrite execution, so final-pass parity
  and the backend handoff status have not changed. Full-suite/broad final-pass
  replay was not repeated for this analysis-only chunk.

## 2026-10-17 — Native strength-reduction instruction emitter

- Added the native LSR instruction-emission kernel: scalar folding/arithmetic,
  plain-operation reuse, availability-bounded hoisting, casts, byte GEPs,
  signed/unsigned min/max, counter PHIs and pre/post-increment reads. All operands
  use native ValueIds with reciprocal uses and typed instruction properties.
- Added an owned placement snapshot under the exclusive module borrow, and a
  native dominance query for insertion points including operand-free instructions.
  Invoke results and EH-pad anchors retain their placement restrictions. Counter
  updates must dominate the latch; failed operations erase newly inserted cycles
  and clear corresponding cache entries so emission can continue. Possibly-zero
  udiv operations are not hoisted. Interned constants can remain after rollback.
- Preserved LLVM pointer/index-width semantics for byte offsets and declined
  nonintegral-pointer casts. Literal folding uses BigInt directly rather than
  inventing unsupported LLVM constant-expression opcodes. Tests cover i1 sign
  extension, wide shifts, wrapping arithmetic and poison for invalid operations.
- Added ten emitter tests, including exhaustive 8-bit evaluation of all four
  min/max kinds, rollback after incomplete PHIs, unavailable conditional updates,
  and external LLVM verification when LLVM_OPT is configured. All 40 tests across
  six relevant integration targets pass with LLVM_OPT set:
  /tmp/llparse_emitter_focused_tests.log. The main-target lsr_emit diagnostic was
  built and its artifact /tmp/llparse_native_emitter.ll independently accepted by
  LLVM 21.1.8 opt -passes=verify. All-target Clippy with warnings denied and fmt
  checks pass: /tmp/llparse_emitter_clippy.log.
- No new Python correctness bug was established. This is the instruction kernel,
  not the full expression scheduler or general rewrite driver. Selection, formula
  application, compare rescaling and remaining preparation still need work; broad
  final-pass parity was not rerun for this isolated kernel. Cost modeling remains
  deferred and the x86-backend handoff threshold has not yet been reached.

## 2026-10-17 — Iterative native expression expansion

- Added ExpressionExpander over owned ExpressionData with iterative projection
  and scheduling, plus a private flat/interned expansion DAG. Every native term
  kind has a lowering path: opaque values, enclosing/current counters, min/max,
  products, quotients, extensions and truncations. Sum ordering, subtraction,
  power-of-two shifts, grouped pointer offsets and invariant pointer-base
  absorption follow the reference expansion strategy. No textual IR API is used.
- Added whole-root rollback around the instruction emitter. A later failure
  removes completed child counters and their use links without disturbing prior
  successful expansions. Cache contexts distinguish post-increment sets and
  requested update positions; invalid positions are checked before shortcuts.
  Counter starts/steps must be invariant in their own loop; a changing affine
  coefficient is not silently accumulated as a changing PHI increment.
- Kept pointer-width and index-width arithmetic distinct. The affine expansion
  domain explicitly declines mismatched widths; primitive GEP emission still
  supports them. Tests cover pointer32-to-integer truncation, nonintegral GEPs,
  forbidden casts, nulls, foreign expression arenas, cached unbased pointer
  conversions and recovery after a failed root.
- Added the lsr_expand diagnostic for native analysis, expansion and replacement
  of a selected return operand. All 312 strict descriptions from the candidate
  fixture inventory expand after native loop preparation; every resulting module
  passes LLVM verification and parse/print stability. An 8,192-node quotient DAG
  expands and drops without recursive ownership or traversal.
- All 62 tests across six focused targets pass with LLVM_OPT set:
  /tmp/llparse_scheduler_focused_tests.log. LLVM execution checks 320 original vs
  expanded scalar/pointer/nested-loop calls and 64 modular post-increment cases.
  All-target Clippy with warnings denied and formatting checks pass:
  /tmp/llparse_scheduler_clippy.log. Rebuilt lsr_expand/lsr_emit in the main target.
- Added compare_lsr_expansion.py, which checks the reference checkout revision
  and invokes its actual Expander. LLVM verifies and executes a combined module;
  all 320 Python and 320 Rust results match original loops:
  /tmp/llparse_scheduler_python_comparison.log. This establishes equivalence for
  the tested executions, not exact printed output or full final-pass parity.
  No new Python correctness bug was established; its checkout is unchanged.
- Remaining work: existing-PHI reuse, formula selection/fixup application,
  compare rescaling and remaining preparation. General driver execution and
  broad final-pass parity are unchanged. Cost modeling remains deferred; the
  backend handoff threshold has not yet been reached.

## 2026-10-17 — Existing-counter reuse with definedness and read-context checks

- Added ExpansionInputs::capture to retain original PHI descriptions alongside
  the consumed recurrence arena. Roots and source counters share one arena and
  canonical ordering; no reanalysis context or textual comparison is needed.
  The expander checks captured function identity. Algebra-only construction is
  explicit through ExpansionInputs::from_data.
- Added source-order matching of plain header counters with preheader-available
  add/sub/byte-GEP update chains of up to eight instructions. Pre reads reuse
  the PHI without emission; post reads use its complete backedge update where
  available, or compute one full step locally. New-counter increment-position
  requests do not alter existing counters. The diagnostic accepts post-increment
  header options so these contexts can be inspected directly.
- Reuse checks the modeled dependency slice with native poison-flag/metadata
  queries and typed call/declaration attributes. It stops at opaque SSA inputs,
  whose exact values already belong to the requested expression. Harmless
  annotations and function attributes remain eligible; source flags/uses are
  untouched. Start/step dependencies read post-increment prevent reuse because
  they change the counter's initialization. Dependency walks are iterative.
- Confirmed and documented PY-017/PY-018 in doc/python_bugs.md. Actual pinned
  Python decisions match twelve of seventeen reuse cases; five intentionally
  differ to avoid introducing poison from promises absent in wrapping nodes.
  The i8 127+1 reproducer checks actual nsw reuse and signed overflow; no optimizer
  refinement of poison is treated as a definedness oracle. A separate nested
  outer-post example is verified and executed with LLVM: native returns the
  requested address 4144, Python's reused inner PHI returns 4128. These are
  expansion-helper findings, not claimed full-pass miscompilations.
  Reproducer log: /tmp/llparse_reuse_python_comparison.log. Reference source is
  unchanged; its existing untracked generated files were left alone.
- All 58 tests across six focused targets pass with LLVM_OPT configured:
  /tmp/llparse_reuse_focused_tests.log. Coverage includes matching/tie order,
  eight/nine-step chains, flagged and opaque inputs, raw inbounds updates,
  early/full-chain post reads, wrong-function snapshots and rollback of newly
  completed child counters while retaining reused counters. Existing 312 strict
  descriptions and the 8,192-node DAG still pass. LLVM execution adds 64 nested
  pre/post-inner cases; the separate common execution comparison still has all
  320 native and 320 Python calls matching original loops:
  /tmp/llparse_reuse_execution_comparison.log.
- All-target Clippy with warnings denied, formatting and diff checks pass:
  /tmp/llparse_reuse_clippy.log. Rebuilt the lsr_expand diagnostic in the main
  target. General formula selection/fixup application, compare rescaling and
  remaining preparation still need work. Cost modeling stays deferred. General
  driver execution/final-pass parity and the backend handoff status are unchanged.

## 2026-10-17 — Native selected-formula application and verified operand commits

- Added Module::set_operands_and_verify: the existing operand transaction now
  optionally runs complete module verification before committing, restoring
  exact links/reverse-use order and active use-order hints on failure. The
  staged set_operands path retains its behavior. Tests cover self/non-dominating
  PHI inputs, related pointer-to-integer compare operand changes, active hints
  and incomplete construction state.
- Added ApplicationPlan::prepare and consuming ExpressionExpander::apply.
  Selected groups retain exact source/partner slots, PHI incoming insertion
  points, computation widths and target foldability. Register materialization
  preserves the formula's sharing/decomposition, with offsets, scale, globals,
  widened integers/final truncation and Eq/Ne compare-side adjustments. Symbolic
  bases use integer offset counters instead of null-based pointer counters.
- All operand replacements commit together through the verified module editor.
  If a later expansion or final operand contract fails, source slots are restored
  and newly materialized instructions/counter cycles are erased. Consuming the
  expander prevents reuse of analysis snapshots after source mutation. Candidate
  generation remains responsible for formula/source semantic equivalence.
- Added lsr_apply for inspecting caller-selected candidates through native use
  collection, classification/grouping, the current generation stages, application
  and native DCE. Defaults select formula zero per group; explicit USE:FORMULA
  pairs select alternatives. This is not a cost solver or default-driver switch.
- Eight application tests perform 690 LLVM execution checks: 320 original vs
  transformed loop checks, 240 pointer-compare/PHI-edge checks, 64 explicit-symbol
  byte loads, 64 widened-register checks across i8 wrap, and two negative-scaled
  compare inputs. Stored-pointer value/address roles stay independent. Failures
  after completed fixups and at immarg commit leave valid original source IR.
- Confirmed PY-019 in the actual Python legal_use/_rewrite/_expand_fixup helpers:
  a legal -iv-5+5 formula with fixup 42 turns iv==42 into iv==32. Both truth tables
  are LLVM-verified/executed. Recorded the helper bug and its scope in
  doc/python_bugs.md; no default-search/full-pass miscompilation is claimed.
  Reproducer: scripts/reproduce_python_icmp_unfolded.py.
  Log: /tmp/llparse_application_python_bug.log. Python source remains unchanged.
- All 179 tests across nine focused targets pass with LLVM_OPT configured:
  /tmp/llparse_application_focused_tests.log. The active-use-hint verified-editor
  regression additionally passes: /tmp/llparse_verified_operands_tests.log.
  All-target Clippy with warnings denied passes: /tmp/llparse_application_clippy.log.
  Formatting/diff checks pass. Built lsr_apply in the main target and verified its
  phi_edges output with LLVM: /tmp/llparse_applied_phi_edges.ll.
- Next: automatic selection with provisional costs, general-driver connection,
  compare rescaling and remaining preparation. This layer makes no CFG edits;
  critical-edge/invoke/callbr scheduling and EH preparation remain separate.
  Samesign compare promises are currently declined before mutation. Detailed
  cost tuning stays deferred; broad final-pass parity and the backend handoff
  status are unchanged.

## 2026-10-17 — Automatic LSR selection and opt-in application

- Added iterative reference-order formula selection with shared-register reuse
  and root pruning. Costs are deliberately provisional; detailed x86/setup/spill
  modeling remains deferred. The default 100,000-attempt work limit returns a
  complete solution with an explicit LimitReached status, never partial indices.
  Exhausted heuristic searches can report no solution; no global optimum claim.
- Added apply_lsr_solution_in_loop for prepared loops and lsr_apply --auto. The
  default x86 pipeline remains separate pending integration/corpus validation.
- Recorded choices/costs from actual pinned Python _solve using the same simple
  callback and the existing pinned Python candidate inventory. Live comparison
  matches all 50 loops: /tmp/llparse_selection_live.log. No Python bug added.
- Four solver unit tests pass, including 8,192-use iterative search/backtracking:
  /tmp/llparse_selection_gate.log. All 29 integration tests across selection,
  application, expansion and candidates pass with LLVM_OPT configured:
  /tmp/llparse_selection_integration_gate.log. New selection tests include 384
  LLVM execution comparisons, useful sharing, budget fallback, read-only source
  graph checks and arena validation. Empty plans legitimately need no term arena.
- Built both diagnostics in the main target. Automatic affine output passes
  LLVM verification: /tmp/llparse_selection_auto.ll.
- Remaining: default-driver wiring, compare rescaling, exit/chain/invariant and
  critical/EH edge preparation, followed by broader final-pass comparisons.
  Strength reduction is not yet at the x86-backend handoff point.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_selection_clippy.log. Formatting and diff checks pass.

## 2026-10-17 — Zero-preserving compare rescaling

- Added LoopRecurrences::expression_range for a complete scalar expression,
  with entry/enclosing-loop context, arbitrary-precision endpoints and an
  explicit extra-iteration count. Signed displacements also support unsigned
  value ranges. Pointer/opaque variant expressions, missing bounds and possible
  wrap decline; invariant values need no trip count. ValueRange exposes checked
  width containment and mathematical scaling, preserving invalid intervals.
- Added Registers::scale_for_zero_compare. Odd factors are invertible modulo
  2^bits. Even factors require bounds on the original expression/product,
  including one extra iteration. A modular product that already lost bits is
  not accepted as a no-wrap proof.
- Added CompareScale to normal candidate generation before ordinary scales.
  It proves the whole comparison equation, including its fixup offset, then
  scales registers/offsets. Separate register products cannot certify a sum.
  Existing seven-stage candidate/solver oracles explicitly replay their original
  inventory using GenerationOptions/--no-compare-scales; normal automatic
  generation includes the new stage. They still match 6,535 Python observations
  and 50 actual solver choices with provisional costs. Logs:
  /tmp/llparse_compare_scales_candidates_oracle.log and
  /tmp/llparse_compare_scales_selection_oracle.log. No eight-stage parity claim.
- Confirmed and recorded PY-020 with actual Python compare generation, legality
  and rewrite helpers. Multiplying i8 {0,+,64} by 4 produces a zero recurrence,
  making iv==0 always true. LLVM verification and ten executions demonstrate
  the difference. Reproducer: scripts/reproduce_python_compare_scale.py;
  log: /tmp/llparse_compare_scale_python_bug.log. No default-search/full-pass
  miscompilation is claimed; Python source remains unchanged.
- All 51 tests across seven focused targets pass with LLVM_OPT configured:
  /tmp/llparse_compare_scales_focused.log. Eight new tests cover source/post
  bounds, signed boundaries, all i8 patterns for odd factors, wide constants,
  ownership, complete sums and offset ranges. All twelve generated bounded
  candidates execute correctly for both Eq and Ne over eighteen inputs each
  (432 LLVM execution checks).
- Opt-in automatic application succeeds and LLVM-verifies for all fifty pinned
  loops: /tmp/llparse_compare_scales_auto_replay.json. This checks integration
  and structural legality; it is not execution or final-pass differential parity.
- Default-pipeline integration, exit/chain/invariant and critical/EH edge
  preparation, broader corpus comparisons and even-scale flag-only proof
  opportunities remain. Detailed costs stay deferred; backend handoff is pending.
- All-target Clippy with warnings denied passes; the final interval-validity
  change also passes focused Clippy and all eight compare-scale tests:
  /tmp/llparse_compare_scales_clippy.log,
  /tmp/llparse_compare_scales_final_clippy.log and
  /tmp/llparse_compare_scales_final_tests.log. Formatting/diff checks pass.
  Diagnostics rebuilt in the main target. Python main was subsequently updated
  at the user's request; reference reconciliation is the next separate chunk.

## 2026-10-17 — Verify upstream Python fixes

- Fetched and updated ~/dev/llparse/main with git pull --rebase, as authorized,
  from 25e56113 to af583f584cd339bab94fe36ddfd19d3b73b85670. The ten fix
  commits address PY-001 through PY-020; recorded their mapping in python_bugs.md.
  Preserved the existing untracked generated files; no Python source was edited.
- All 63 focused Python unit tests pass (loop simplification, recurrence,
  strength reduction and the two expansion targets):
  /tmp/llparse_fixed_python_tests.log. Both targeted parser transcripts pass:
  /tmp/llparse_fixed_python_parser_tests.log.
- Extended PY-019/PY-020 reproducers with --expect-fixed. Actual Python helpers
  now preserve the correct truth tables under LLVM verification/execution:
  /tmp/llparse_fixed_unfolded.log and /tmp/llparse_fixed_compare_scale.log.
  Both historical reproduction modes also pass against the old revision:
  /tmp/llparse_historical_unfolded.log and
  /tmp/llparse_historical_compare_scale.log.
- Preserved the old pin in ~/dev/llparse_reference_25e56113, with generated
  support linked from the current checkout. Existing frozen oracle hashes are
  unchanged. Rebasing those expectations and final-pass comparisons onto the
  fixed main revision remains the next reference-integration item.

## 2026-10-17 — Rebase oracles onto fixed Python main

- Regenerated all twelve algebra/recurrence/range/register/use/candidate/solver
  manifests from af583f584cd339bab94fe36ddfd19d3b73b85670. Their TSV expectations
  are unchanged; revision and source hashes now identify fixed Python main.
  Current expansion/selection checks use the new pin; historical PHI-reuse and
  bug reproducers explicitly retain HISTORICAL_REFERENCE.
- Live native diagnostics pass against fixed Python: 381 ordinary descriptions,
  690 extended queries, 625 range observations, 4,639 register operations,
  1,467 extension operations, 122 IV users, 122 classified uses, 212 grouping
  observations, 380 formula observations, 6,535 seven-stage candidate
  observations and 50 actual solver results with provisional costs. Previously
  documented constant/slot/range refinements remain explicit. Logs are
  /tmp/llparse_fixed_live_*.log and /tmp/llparse_fixed_oracle_selection.log.
- Original/native/fixed-Python expansion results match across all 640 LLVM
  executions: /tmp/llparse_fixed_expansion_execution.log.
- Regenerated all sixteen native-pass snapshots and complete imported-code
  provenance. Six scaled-address cases now drop reused counter wrap flags due
  to PY-017. The native pattern rewrite retains its source flags without adding
  counter uses. Its comparison asserts the exact flag difference before
  normalizing only that update; all remaining IR compares exactly.
- All 62 tests across countdown, LCSSA, scaled-address and pass targets pass:
  /tmp/llparse_fixed_pass_oracle_tests.log. Snapshot regeneration is reproducible:
  /tmp/llparse_fixed_pass_oracle_check.log.
- The refreshed candidate/solver inventory still has seven stages. CompareScale
  is covered separately by native zero-equivalence and LLVM execution tests.
  This refresh does not establish full eight-stage search or final-pass parity;
  default-driver integration and remaining loop/edge preparation are next.
- Focused Clippy with warnings denied passes for the changed comparison target:
  /tmp/llparse_fixed_oracle_clippy.log. Formatting and diff checks pass.

## 2026-10-17 — Connect general selection/application to the default pipeline

- Added run_lsr_pipeline with target policy and SelectionOptions. The default
  x86 entry points now run its general formula phase after native preparation,
  LCSSA and the existing countdown/address rewrites. run_lsr_stages remains the
  independently callable pattern subpipeline; both share orchestration code.
- Split internal materialization from DCE. The full pipeline cleans up its
  explicit temporary LCSSA handles before DCE can erase instructions. The
  standalone per-loop application API retains materialize-and-DCE behavior.
- Per-loop reports carry formula_solution, including complete choices, cost,
  examined work and explicit LimitReached status. Formula edits/cleanup count
  toward changed/reduced reports. Both x86 entry points now retain typed
  StrengthReduceError preparation or solution causes. A samesign comparison
  regression checks the exact application error, intact source operands/flags
  and verified earlier preparation.
- Pattern-shape tests use the pattern subpipeline explicitly; general choices
  can legitimately replace next==0 with iv==1 or remove a shift via a recurrence.
  Default entry-point tests cover reports, repeated noops, ownership, matching
  explicit policy/layout execution and typed 32-bit GEP index operands.
- All 64 tests across six focused targets pass with LLVM_OPT configured:
  /tmp/llparse_pipeline_integration_gate.log. New default-path executions cover
  320 original/transformed scalar/pointer/nested cases plus 64 actual byte loads
  through useful sharing and zero-budget fallback. Those memory tests also
  check temporary PHIs are constructed/removed before DCE.
- Default x86 execution succeeds and LLVM-verifies for all 46 distinct functions
  in the pinned 50-loop inventory: /tmp/llparse_default_pipeline_replay.json.
  The Python unit-source probe now exports complete literal assignments/call
  arguments, excluding fragments in joined lists/f-strings. It accepts an
  explicit Rust binary and name normalization. Current fixed-Python comparison:
  23 cases, 3 exact matches, 20 mismatches, zero Rust/Python failures:
  /tmp/llparse_pipeline_python_unit_comparison.log. This is structural output
  comparison, not an execution-equivalence claim for those 23 cases.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_pipeline_clippy.log. Remaining exit/chain/invariant and critical/EH
  edge preparation, even-scale flag-only proofs and broader corpus parity still
  need work. Costs remain provisional; backend handoff is not yet reached.
- Formatting/diff checks pass. Rebuilt x86_strength_reduce, native_lsr and
  lsr_apply in the main target: /tmp/llparse_pipeline_build.log.

## 2026-10-17 — Prepare rotated exit tests and counter update anchors

- Added prepare_lsr_exit_conditions over native counter uses and CFG/dominance.
  It marks eligible rotated exit reads post-increment, checks possible earlier
  counter reuse through exact strides/target address scales, and finds their
  earliest dominating update anchor. Nonrotated loops retain the latch anchor.
  Compare placement recomputes sharing as edits progress: single-use compares
  move; shared compares clone with properties/metadata and original users intact.
  Non-compare conditions receive read/anchor facts without being moved/cloned.
- Added Module::move_instruction_before_and_verify. Failed whole-module
  verification restores source/destination layouts, debug-item order, parent
  links and use-order-hint activity exactly. New regressions cover ordinary SSA,
  PHI-edge and terminator failures, foreign anchors and self-move noops.
- The default pipeline prepares exits after pattern rewrites, then rebuilds
  analysis and applies marked fixups. ApplicationPlan accepts a validated
  increment position, included in expansion options/cache keys. Per-loop
  exit_preparation reports and StrengthReduceError::ExitPreparation retain
  diagnostics. Custom anchors reject PHIs, outside blocks and bypassable paths.
- Added lsr_exit_conditions and a live fixed-Python helper comparison. All ten
  loop cases match in markings, moves/clones and anchor identity:
  /tmp/llparse_exit_prep_python.log. The oracle performs Python's normal GEP
  preparation and checks the reference revision/input hashes; native graph
  analysis already handles the fixture's byte GEPs.
- A poison-stride check found a full-pass bug also present on fixed Python main
  (PY-021, now documented with an executable reproducer). Native expansion now
  canonicalizes post-read start+step before emission, using a private algebra
  fork that retains term IDs/order. Existing increment reuse remains available
  when shifting preserves initial dependencies. PHI reuse validates initial
  and update provenance separately, preventing canceled stride dependencies
  from poisoning a defined initial value. Simple/factored strides and unrelated
  poisonous matching counters have focused regressions.
- All 102 tests across 12 relevant targets pass with LLVM_OPT configured:
  /tmp/llparse_exit_poison_final_gate.log. These include the movement rollback,
  algebra/recurrence/range/register, expansion/application, native pipeline and
  exit preparation suites. New executions compare 160 original/native cases,
  every i8 input for a truncation branch (256 checks), and two poison-stride exits;
  the poison regressions also assert exact native operand/PHI provenance.
  Both reusable and flagged (freshly emitted) source counters pass:
  /tmp/llparse_exit_poison_fresh_counter.log.
- Default output succeeds and LLVM-verifies on all 46 pinned functions:
  /tmp/llparse_exit_poison_corpus.log. Fixed Python unit-source comparison improves
  from 3 to 6 exact matches, with 17 output mismatches and zero failures:
  /tmp/llparse_exit_poison_unit_comparison.log. Costs remain provisional.
- All-target Clippy with warnings denied passes:
  /tmp/llparse_exit_poison_clippy.log.
- Remaining: maximum-bound simplification, shadow IVs, chains, exit-value and
  invariant handling, critical/EH edges and broader corpus parity. The backend
  handoff point is still pending.

## 2026-10-17 — Recover relational tests from maximum trip bounds

- Added simplify_lsr_maximum_bounds over native SSA/CFG/recurrence APIs. Unit
  counters starting at one now compare directly with signed/unsigned bounds
  hidden by max(1,n) selects. All ordered select predicates and both equality
  operand orders work. Signed 1+smax(0,n) selects use <= / > when source nsw or
  native range facts prove n+1 cannot wrap; wrapping cases are declined.
- Exit preparation runs maximum simplification before rebuilding recurrence
  uses/placement. maximum_bounds reports retain comparison/select/counter/bound
  snapshots; changed() includes these edits. Existing compare results and
  operand slots survive. Rewrites drop samesign/unknown metadata and preserve
  dbg/annotation. Debug-only select references do not suppress optimization;
  normal DCE later salvages and removes the unused maximum calculation.
- Matching alone is insufficient: the equality edge must exit, the comparison
  block must dominate the unique latch, and the bound must be invariant. Tests
  cover reversed continuation, bypassed targets, changing bounds and signed
  offset wrap. Invalid headers fail before edits; i2/i64/i257 output verifies
  and roundtrips with native graph identities retained.
- The focused eight-target gate passes 56 tests:
  /tmp/llparse_maximum_final_gate.log. The additional debug-reference regression
  and final six-test maximum suite pass with LLVM_OPT configured:
  /tmp/llparse_maximum_debug_tests.log (57 unique tests across the two runs).
  Maximum tests execute 6,908 defined original/native pairs after standalone
  preparation and another 6,908 after the full pipeline (13,816 comparisons).
- Seventeen ordinary cases match actual pinned Python OptimizeMax predicates
  and operand identities: /tmp/llparse_maximum_python_helpers.log. Six more
  native cases exercise signed offsets and commuted equality. The live helper
  script checks the reference revision/input hashes.
- Found PY-022 on fixed Python main: its full pass rewrites a maximum even when
  equality continues the loop. LLVM verifies both programs and executes output
  1 before the pass, i8 -64 afterward. Added an --expect-fixed-capable reproducer
  and recorded the finding in doc/python_bugs.md. No Python source was changed.
- All 46 pinned corpus functions still succeed and LLVM-verify:
  /tmp/llparse_maximum_corpus.log. Fixed Python unit-source comparison improves
  from 6 to 7 exact matches, with 16 structural differences and zero failures:
  /tmp/llparse_maximum_unit_comparison.log. This is not execution equivalence
  for that separate 23-program comparison set.
- All-target Clippy passes: /tmp/llparse_maximum_clippy.log. Final library and
  maximum-test Clippy passes too: /tmp/llparse_maximum_final_clippy.log. Rebuilt
  x86_strength_reduce, native_lsr and lsr_exit_conditions in the main target:
  /tmp/llparse_maximum_final_build.log. Formatting/diff checks pass.
- Remaining: shadow IVs, chains, exit-value/invariant handling, critical/EH edges
  and broader corpus parity. Detailed costs remain deferred. Backend handoff is
  not yet reached; the overall native IR/transform goal remains active.

## 2026-10-17 — Native exact integer-to-float constants for transforms

- Preparing the shadow-counter port exposed a missing native numeric builder.
  Added Module::add_exact_integer_float_constant: half/bfloat/float/double/x87/
  IEEE-quad values encode directly from mathematical integers, without source
  spelling or host floating arithmetic. It rejects rounding/overflow with None
  and interns successful literals through the ordinary constant arena. Invalid
  non-floating types are errors; aliases resolve before construction.
- Type::floating_precision exposes scalar binary significand precision. PPC
  double-double is explicitly nonuniform and is not handled by this exact
  binary builder; its existing raw-bit representation is unaffected.
- Moved the shared binary format definitions/encoding primitives from the text
  codec into llvm_ir::floating. The reader/printer retain their existing codec
  implementation and use those native definitions. Parser spelling is not a
  construction dependency for a transform.
- All 34 tests across the numeric-float, hex-float, native printing, constructor
  normalization and typed-constant targets pass with LLVM_OPT configured:
  /tmp/llparse_exact_float_final_tests.log. New regressions cover all six
  precisions, sign/zero/interner identity, type aliases, sparse exact integers,
  inexact values, largest finite integer values and exponent overflow. Failed
  exactness checks preserve the module unchanged.
- LLVM independently folds 54 integer conversions/bit comparisons against the
  native constants to true, including x87/quad values beyond 53-bit precision
  and integers near their maximum finite exponents. These are LLVM APFloat
  checks rather than host/target execution assumptions about extended formats.
- Library/new-target Clippy with denied warnings passes:
  /tmp/llparse_exact_float_clippy.log. Shadow-counter pass wiring is next; this
  commit provides the required native constant construction.

## 2026-10-18 — Floating shadow induction preparation

- Added reduce_shadow_induction_in_loop: native sitofp/uitofp header-PHI reads
  become typed floating PHIs and fadd/fsub updates, one per invocation. Native
  exact integer-to-float constants initialize the cycle; source widths must fit
  the destination significand. A real backedge upper bound and nonwrapping
  range or widened flag proofs establish the integer progression. No textual
  matching or host floating conversion is used.
- Added StrengthReductionPolicy::legal_shadow_float_type (generic default off,
  x86 float/double/x87). Strict-FP functions are declined, including attributes
  supplied through groups. The unused final FP update could otherwise change
  exception flags. New instructions carry no fast math assumptions.
- Two-instruction emission rolls back on failure; conversion users change
  through verified operand transactions. Debug users retain operand slots and
  owner identities. Repeated calls emit distinct handles independently of
  coinciding debug names; the printer resolves assembly-name collisions.
- Default pipeline runs shadow preparation after LCSSA and reports it through
  shadow_induction, changed()/Reduced outcomes, and typed ShadowInductionError /
  StrengthReduceError::ShadowInduction causes. Standalone outside-loop casts
  work when their source is the header PHI; casts already rewritten to exit
  LCSSA PHIs remain for future exit-value handling.
- The six-target gate passes 36 tests: /tmp/llparse_shadow_final_gate.log.
  Final six-test shadow suite, including an additional unsigned-flag fixture,
  also passes: /tmp/llparse_shadow_unsigned_flag_tests.log. Execution checks
  compare 104 defined original/native pairs after standalone preparation and
  another 104 after the full pipeline. nsw/nuw poison executions are excluded;
  unflagged wrapping cases must retain the cast. Other cases cover target
  precision/type declines, reverse subtraction, unknown counts, nonconstant
  starts, invalid headers, grouped strictfp, multiple casts and debug uses.
- x87 2^64-8 receives an exact initial-bit assertion and LLVM verification. The
  ARM macOS JIT cannot compile x87; execution modules remove extended-format
  functions through the native function-erasure API. No x87 runtime claim is
  made. The separate exact-float constructor gate verifies large encodings
  against LLVM's APFloat folding.
- Actual pinned Python helper agrees on 15/17 cases including exact encodings:
  /tmp/llparse_shadow_python_helpers_final.log. Native additionally proves the
  unsigned decrement safe and declines strict-FP. These are recorded decision
  differences, not additional claimed Python miscompilations. No Python source
  was edited and no new Python bug number was assigned.
- All 46 pinned corpus functions still succeed/LLVM-verify:
  /tmp/llparse_shadow_corpus.log. Fixed Python unit-source comparison remains
  7 exact matches, 16 structural differences and zero failures:
  /tmp/llparse_shadow_unit_comparison.log.
- All-target Clippy with denied warnings passes:
  /tmp/llparse_shadow_final_clippy.log. Rebuilt x86_strength_reduce, native_lsr
  and the new lsr_shadow_iv inspector: /tmp/llparse_shadow_final_build.log.
  Formatting/diff checks pass. Detailed costs remain deferred. Chains,
  exit-value/invariant handling, critical/EH edges and broader corpus parity
  remain; backend handoff and overall goal completion are still pending.

## 2026-10-18 — Closed-form exit values and shared DCE liveness

- Added rewrite_lsr_exit_values over native PHIs, operand slots, CFG and
  recurrence algebra. Unit-stride equality supplies a backedge-count residue;
  same-width constant-stride target counters can use their invariant exit value
  even when the controlling counter wraps. Both current and updated reads,
  negative unit control strides and matching-base pointer comparisons work.
- Plan all live exit-PHI uses of each otherwise unused counter pair together.
  Multiple PHIs and multiple exiting predecessors into one exit block are
  supported; an unprovable edge declines the complete group. Live body uses,
  missing preheaders/latches, multiple exit blocks, nonunit tests, differing
  widths and non-integral pointer controllers/results decline without edits.
  The existing small expansion-budget heuristic limits materialization.
- Extracted DCE's read-only conservative liveness walk for shared use. Pure
  already-dead arithmetic users no longer block the exit optimization, without
  erasing temporary LCSSA handles before the pipeline cleans them up. DCE's
  mutation order and metadata/effect roots are retained.
- Native expansion stages instructions; one verified operand transaction commits
  the selected slots. Failure removes emitted instructions, although constants
  and invalidated formatting hints may remain. CFG, exit-PHI results/operand
  slots and predecessor links are unchanged. Normal DCE salvages debug values
  when it removes the dead counter pair.
- Default driver runs exit-value rewriting after formula application and before
  temporary-PHI cleanup/DCE. exit_values reports and typed ExitValueError /
  StrengthReduceError::ExitValues causes expose the phase. Shared DCE counts
  remain in formula_solution's removed-instruction field even when selection
  itself made no replacements. Added the lsr_exit_values inspector.
- All 50 tests in eight focused targets pass with LLVM_OPT configured:
  /tmp/llparse_exit_values_final_gate.log. The exit-value suite performs 6,672
  original/native execution comparisons across standalone/full-pipeline runs,
  plus 16 store/LCSSA pipeline checks that assert actual counter elimination.
  Cases include i8 wrap boundaries, multiple edges/PHIs, poison bounds on skipped
  entry, pointer counts/results, grouped decline, invalid headers, i257 output,
  non-integral pointers, live-use retention, dead users and debug salvage.
  Existing DCE metadata/effect/debug/cycle regressions pass too.
- Actual pinned Python edge expressions agree in 13/16 cases after GEP prep:
  /tmp/llparse_exit_values_python_helpers_final.log. Native additionally handles
  commuted updates, dead arithmetic users and grouped current/update exit PHIs.
  These are extra optimization cases, not new claimed Python miscompilations.
  No Python source or bug ledger entry changed in this chunk.
- All 46 pinned functions still succeed and LLVM-verify:
  /tmp/llparse_exit_values_final_corpus.log. The Python inline-source comparison
  remains 7 exact / 16 structural differences / zero failures:
  /tmp/llparse_exit_values_final_unit_comparison.log. Its trip-count exit-value
  example now removes the unused counter and differs only in equality operand
  order; earlier it still carried that counter through the loop.
- All-target Clippy with denied warnings passes:
  /tmp/llparse_exit_values_final_clippy.log. Rebuilt x86_strength_reduce,
  native_lsr and lsr_exit_values: /tmp/llparse_exit_values_final_build.log.
  Formatting/diff checks pass. Remaining: chains, invariant/tested-value reuse,
  congruent-PHI/increment cleanup, critical/EH edges and broader parity. Costs
  remain provisional, and backend handoff/overall goal completion are pending.

## 2026-10-18 — Preserve poison recovery in shifted recurrence analysis

- Congruent-IV cleanup development exposed an unsafe shifted-PHI description:
  `{x,+,-x}` may be a strict counter that stays poison, or a lag reading another
  counter's defined initial zero on its second iteration. Equal modular algebra
  does not permit replacing the recovered value with the strict counter.
- Shifted analysis now compares canonical strict poison inputs of the initial
  and following-start forms. Recurrences are atomic; their future stride inputs
  do not establish current poison. Noundef arguments/freeze values preserve the
  safe affine cases. Unproved lags stay opaque to transformation clients.
- Confirmed the same issue through actual pinned Python cleanup helpers and
  recorded PY-023 with a reproducer. It changes recovered return zero to poison;
  both modules LLVM-verify. This is a two-iteration strict-poison dataflow check,
  not a runtime detector or a full-pass selection claim:
  /tmp/llparse_python_poison_lag_repro.log.
- The 40-test gate covers new flat/nested recovery, safe non-poison cases,
  primary-pass poison-input execution, existing shifted/extended/long-chain
  recurrence descriptions, expansion and ranges:
  /tmp/llparse_poison_lag_final_gate.log. One regression exercised the in-progress
  congruent cleanup; the committed three-test analysis suite stands alone.
  Library/new-target Clippy passes: /tmp/llparse_poison_lag_clippy.log.
- Congruent-IV cleanup remains the active next work item. It uses the shared
  expansion provenance proof and exact cyclic SSA congruence for promised
  computations, with checked increment placement. No goal completion claimed.

## 2026-10-18 — Share congruent PHIs and safely place their increments

- Added native replace_congruent_ivs with typed errors and counts for folded
  constant PHIs, shared PHIs/increments and moved updates. The default pipeline
  runs it after formula materialization, before exit values and shared DCE.
  The standalone lsr_congruent_ivs inspector preserves dead nodes for review.
- Shared expansion's phase-specific source-definedness proof. Cleanup considers
  every modeled header PHI, independently of expansion's eight-update cheap
  reuse heuristic. A safe representative can refine stronger poison sources;
  equal algebra alone cannot introduce canceled inputs or stronger promises.
- Added exact cyclic SSA congruence when no canonical source is safe, retaining
  properties, semantic metadata, predecessor identities and opaque input IDs.
  Identical flagged computations can share; unrelated opaque producers cannot.
  Non-integral pointers and cross-type merging remain outside this model.
- Increment sharing proves dominance at all ordinary/PHI-edge users. Direct
  add/subtract/GEP updates can move only when their step is available and
  checked motion preserves SSA. Operand replacements include auxiliary/debug
  users and use verified transactions. Dead nodes remain for ordinary DCE.
- All 64 tests across eight focused targets pass with LLVM_OPT configured:
  /tmp/llparse_congruence_final_gate2.log. The new seven-test suite includes
  3,328 original/transformed executions across standalone/full-pipeline modes,
  plus a poison-input execution regression. It covers same/cross-block motion,
  unavailable steps, flagged/weaker sources, canceled/different dependencies,
  constants, invariants, pointers, long chains, debug users and repeat noops.
- Actual pinned Python helper retirement/placement agrees in 10/13 fixtures:
  /tmp/llparse_congruence_python_helpers.log. Native chooses weaker sources or
  declines differing poison dependencies in the other three. Recorded PY-024:
  actual Python cleanup can replace a defined counter with a poisoned initial
  computation whose extra dependency canceled algebraically. Both modules
  LLVM-verify; the reproducer evaluates strict poison, not runtime detection:
  /tmp/llparse_python_poison_initial_repro.log. Python source was not modified.
- Checked Python main with git pull --ff-only: already current at af583f58.
  All 46 pinned corpus functions transform and LLVM-verify:
  /tmp/llparse_congruence_final_corpus.log. The 23 Python inline-source cases
  remain 7 exact / 16 structural differences / zero failures:
  /tmp/llparse_congruence_final_unit_comparison.log.
- All-target Clippy with denied warnings passes:
  /tmp/llparse_congruence_final_clippy.log. Rebuilt primary drivers and cleanup
  inspector: /tmp/llparse_congruence_final_build.log. Formatting/diff checks
  pass. Remaining: chains, invariant/tested-value reuse, critical/EH edges and
  broader parity. Costs stay provisional; backend handoff is not reached.

## 2026-10-18 — Reuse invariant arithmetic consumed by dominating branches

- ExpansionInputs::capture now retains native invariant instruction values
  directly consumed by an ICmp/conditional branch on a header's dominator
  chain. Collection uses the borrowed source graph and the same expression
  arena as formula application. Algebra-only inputs make no tested claims.
- Expression scheduling can reuse that exact source, including overflow
  promises, only where it is available and the consuming block strictly
  dominates the final insertion point after hoisting. No CFG/operand mutation
  is needed; ordinary expansion rollback and application transactions remain.
  Computing an unused comparison, freezing its condition or taking a bypass
  establishes no such proof. Before-branch reuse is rejected.
- Excluded expressions containing enclosing recurrences, even when invariant
  in an inner loop, because their pre/post-increment interpretation matters.
  Recurrence-free tested sources may be reused with either increment option.
  No source names or syntax participate in matching.
- Extended lsr_expand with --before=BLOCK to inspect expansion at a block
  terminator without replacing a return. Existing return mode remains. The
  diagnostic reports instruction counts and source identity reuse.
- All 45 tests across six focused targets pass with LLVM_OPT configured:
  /tmp/llparse_tested_final_gate.log. Six new tests cover exact identity reuse,
  guard/sibling/bypass placement, frozen/unconsumed conditions, enclosing
  recurrence phase, algebra-only inputs and a real tested-remainder pipeline
  fixture imported from fixed Python. Execution checks compare 3,584 defined
  original/transformed calls across standalone/full-pipeline modes, including
  overflow inputs on paths leaving flagged values unconsumed. The imported
  fixture's main verifies its transformed stores/results too.
- Actual pinned Python helpers agree in 7/8 guard/anchor cases:
  /tmp/llparse_tested_python_helpers2.log. For the other request, native loop
  placement requires a canonical preheader and keeps expansion below a
  conditional entering block; Python hoists to its unique outside predecessor
  despite multiple successors. Native can safely reuse the tested value at
  its later point. This is an optimization/placement difference, not a new
  Python correctness finding; the bug ledger is unchanged.
- All 46 pinned functions still transform and LLVM-verify:
  /tmp/llparse_tested_corpus.log. The broader 23-case comparison stays at
  7 exact / 16 structural differences / zero failures:
  /tmp/llparse_tested_unit_comparison.log. Primary driver/inspector build passes:
  /tmp/llparse_tested_final_build.log. All-target Clippy passed before the final
  algebra-only test addition (/tmp/llparse_tested_clippy.log); library/new-target/
  inspector Clippy also passes afterward (/tmp/llparse_tested_final_clippy.log).
  Formatting/diff checks pass.
- Remaining work includes invariant fixups, chains, reused-increment placement,
  critical/EH edges and broader output parity. Detailed target costs remain
  deferred. The full IR goal and backend handoff remain incomplete.

## 2026-10-18 — Account for invariant formula inputs used elsewhere

- Added CandidatePlan::collect_invariant_fixups before candidate generation.
  It walks native expression terms (including products, quotients, extensions,
  min/max and enclosing recurrences) and opaque value inputs, then follows
  their actual use links to a representative header-dominated user. Modeled
  producers contribute inputs; external opaque producers stay individual
  registers. Constants, loop-local opaque values, lifetime/debug-only users,
  unreachable uses and comparisons against progressing counters add no use.
- Each qualifying invariant gets a basic formula so the solver accounts for
  keeping its register live. Native records retain repeated operand slots and
  classify PHIs on their incoming edges, including only edges dominated by the
  header. A bypass occurrence in that same PHI is not claimed. Outside-loop
  flags follow edge placement. Register-use indices identify the actual group.
- Collection is read-only for the IR and atomic for the plan, is idempotent,
  validates existing slot/expression snapshots and rejects calls after the
  first generation stage. Expression interning may grow on failure. Primary
  materialization now collects before generation; low-level constructors keep
  exactly their supplied groups for existing stage inspectors/oracle replays.
  lsr_select --invariant-fixups prints added exact-slot records and selects with
  the augmented plan. Application uses the existing native transaction path.
- All 50 tests across eight focused targets pass with LLVM_OPT configured:
  /tmp/llparse_invariant_gate.log. Four new tests check precise repeated slots,
  modeled/opaque boundaries, pointer sources, lifetime exclusions, reachability,
  PHI edges, outside users, nested algebra/recurrences, index accounting,
  idempotence, generation ordering and foreign-arena rejection. The new
  application test compares 1,152 original/transformed calls across standalone
  and full-pipeline modes. Its final run includes signed-width wrap boundaries:
  /tmp/llparse_invariant_wrapping_gate.log. Pointer/lifetime fixture functions
  are LLVM-verified; the executed subset covers scalar/opaque/nested cases.
- Actual pinned Python helpers choose the same nine additional invariant/user
  pairs across twelve loops: /tmp/llparse_invariant_python_helpers.log. Native
  represents them as sixteen exact slots, rather than whole-user fixups. This
  comparison checks representative users; native edge/slot scope has separate
  regressions. No Python source or bug ledger changes were needed.
- All 46 pinned functions still transform and LLVM-verify:
  /tmp/llparse_invariant_corpus.log. The broader 23-case comparison remains
  7 exact / 16 structural differences / zero failures:
  /tmp/llparse_invariant_unit_comparison.log. Driver/inspector build passes:
  /tmp/llparse_invariant_build.log. All-target Clippy with denied warnings passes:
  /tmp/llparse_invariant_clippy.log. Formatting/diff checks pass.
- Remaining work includes chains, reused-increment placement, critical/EH edges
  and broader parity. Detailed target costs remain deferred. The full IR goal
  and backend handoff have not been reached.

## 2026-10-18 — Expose operand use locations and hypothetical insertion dominance

- Added Module::operand_use_block for native instruction slots, including PHI
  incoming-edge locations and repeated predecessor edges. Value slots may be
  staged; predecessor slots must resolve. Auxiliary owners return a typed
  InvalidDominanceUse. Reciprocal links and predecessor function scope are
  checked. No reachability or type-equivalence claim is implied.
- Added DominanceInfo::insertion_point_dominates_use to test a hypothetical
  ordinary result immediately before an instruction. It handles the anchor's
  own uses, predecessor terminators, bypasses and unreachable uses, separately
  from operand availability, insertion legality and execution speculation.
  An ordinary result before invoke can reach its unwind path; invoke's result
  itself retains its normal-edge-only rule.
- Existing value dominance, counter-use classification and invariant-fixup
  collection now share the module use-location query instead of duplicating
  PHI-edge decoding in the analyses. This supplies the next increment-placement
  work item with native checks usable by other transformation clients too.
- The 20-test focused gate passes (dominance, counter-use classification and
  invariant collection), including over 400 comparisons between hypothetical
  insertion queries and actual inserted-result dominance across all anchors
  and operand slots of a CFG with loops, bypasses, parallel PHI edges and a dead
  predecessor: /tmp/llparse_insertion_point_tests2.log. Staged/owner/scope errors
  and source-graph immutability have separate cases. Final invoke assertion is
  rechecked in /tmp/llparse_insertion_point_final_gate.log.
- Library/affected-target Clippy with denied warnings passes:
  /tmp/llparse_insertion_point_clippy.log. No Python or target-cost changes.
  Reused-increment placement remains the active next transformation item;
  overall IR coverage and backend handoff remain incomplete.

## 2026-10-18 — Place surviving constant-step integer increments

- Resumed the paused worktree and completed place_lsr_increments. It moves
  existing direct constant-step add/subtract updates of two-input header PHIs
  across blocks to the selected point. Commuted addition is supported; reversed
  subtraction, variable steps, multiple latches and same-block updates decline.
  All result uses must be instruction slots dominated by the insertion point;
  auxiliary/debug users conservatively retain their source placement.
- Uses the shared native insertion-point dominance query and checked motion.
  Pure add/subtract can speculate unused poison without immediate effects;
  operand availability and all existing SSA uses are verified transactionally.
  Failed candidate motion rolls back. CFG, operand/result IDs, flags and
  attachments are preserved; earlier successful moves survive later errors.
  Setup errors have typed IncrementPlacementError / StrengthReduceError causes.
- Integrated final placement after temporary-PHI cleanup and ordinary DCE.
  A concrete retained counter had an unused header arithmetic user blocking
  movement before DCE. Placing after cleanup sinks the surviving update while
  retaining all temporary LCSSA handles until their scheduled cleanup:
  /tmp/llparse_increment_dead_users_final.ll. Counters erased by exit-value
  cleanup report no unnecessary movement. The selected point remains a live
  branch comparison or terminator. Per-loop increment_placement reports actual
  moves and contributes to overall change/outcome reporting. Pattern-only stage
  execution retains its existing scope.
- Added lsr_increment_placement inspector and pinned helper comparison. Actual
  Python cleanup instruction order matches in all ten fixture functions:
  /tmp/llparse_increment_placement_final_python_helpers.log. No Python source
  or bug ledger changes were required; detailed target costs remain deferred.
- All 49 tests across seven focused targets pass with LLVM_OPT configured:
  /tmp/llparse_increment_placement_final_gate2.log. Six placement tests include
  exact identity/property preservation, noops, invalid loop/point/scope errors,
  debug retention, dead-user placement and avoiding motion of retired counters.
  Standalone/full-pipeline outputs execute identically to originals in 4,608
  cases, including wrapping values, commuted/subtractive/reversed updates,
  variable steps, early uses, PHI bypass edges and unused speculated nsw poison.
- All 46 pinned functions still transform and LLVM-verify:
  /tmp/llparse_increment_placement_final_corpus.log. The broader inline-source
  comparison stays at 7 exact / 16 structural differences / zero failures:
  /tmp/llparse_increment_placement_final_unit_comparison.log. Driver/inspector
  build passes: /tmp/llparse_increment_placement_final_build.log. All-target
  Clippy passed before final cleanup-order refinement:
  /tmp/llparse_increment_placement_clippy.log. Library/new-target/inspector
  Clippy also passes on the final code:
  /tmp/llparse_increment_placement_final_clippy2.log. Formatting/diff checks pass.
- Remaining: IV chains, critical/EH-edge application and broader output parity.
  The full IR goal remains active; backend handoff has not been reached.

## 2026-10-18 — Resolve and split exact PHI incoming edges

- Added PhiIncomingEdge and phi_incoming_edge(value_slot), resolving native
  operand handles to ordered CFG successor occurrences. Value slots are checked;
  label/non-PHI slots are rejected. Parallel edges resolve independently of
  other PHIs' incoming-pair ordering. Native formula application shares this
  query instead of decoding PHI predecessor operands itself.
- Added split_phi_incoming_edge with input/output verification and rollback of
  allocations, block layout, names, operands, reverse-use order and use-order
  hints. Original instruction/result/operand identities survive successful
  splits. Branch/switch, invoke-normal and callbr-default edges are supported;
  unwind/indirect edges explicitly reject without mutation. Analyses must be
  rebuilt after CFG mutation.
- A real equivalent widened formula reading an invoke result fails safely at
  the original insertion point, then applies after normal-edge preparation.
  LLVM verifies the output and eight boundary inputs execute identically.
  Added native-construction, parallel-edge, callbr, staged-slot and unwind
  cases, plus injected late-failure rollback with debug/use-order hints.
- Recorded PY-025: the Python rewrite helper places casts before their defining
  invoke for this caller-selected formula. The reproducer confirms LLVM's
  rejection and verifies the same helper after explicit normal-edge splitting.
  This does not establish that the automatic Python solver selects the formula.
- The 38-test focused gate passes (CFG edits, dominance, application, native
  pipeline and new PHI edges): /tmp/llparse_phi_edges_final_gate.log. The final
  internal rollback test passes: /tmp/llparse_phi_edges_resume_unit.log.
  Final library/new-target/application Clippy with denied warnings and fmt
  pass: /tmp/llparse_phi_edges_resume_clippy.log and
  /tmp/llparse_phi_edges_resume_fmt.log.
- Automatic pipeline edge preparation is still pending: CFG edits must precede
  rebuilding recurrence/candidate/application snapshots. IV chains, specialized
  EH/indirect handling and broader parity remain unfinished. Target costs stay
  deferred; the full IR goal remains active.

## 2026-10-18 — Prepare selected PHI edges before rebuilding LSR analysis

- Added prepare_lsr_phi_edges over native operand slots. It validates every
  supplied slot/function before mutation, ignores ordinary instruction slots,
  and prepares supported non-header critical edges plus result-producing
  invoke/callbr normal edges. Shared fixups split once; parallel occurrences
  retain independent blocks and original PHI slot identities. Normal-result
  edges are conservatively prepared even if the eventual formula needs no
  instruction reading that result. Unwind/indirect edges remain unchanged.
- Automatic formula application now selects, identifies required edge edits,
  drops all recurrence/candidate/selection state, prepares the CFG, then
  rebuilds analysis and selection before expansion. No expression arena is
  carried across mutation. Each pass through preparation removes the selected
  edge's need for preparation. The same path serves standalone automatic
  application and the default pipeline.
- LsrSolutionReport records prepared_edges. Initial no-use/no-solution outcomes
  still avoid graph edits; a new selection can decline after preparation and
  those verified edges remain reported. Pipeline changed() accounts for these
  edits without calling an edge-only preparation a completed reduction.
  Individual splits roll back failures; earlier successful splits remain.
- Added five preparation tests: shared fixups, validation before mutation,
  parallel occurrences, retained header/indirect edges, cross-function errors,
  normal invoke/callbr edges and repeated noops. Actual automatic selection
  prepares a critical exit edge, rebuilds analysis and executes equivalently
  on twelve inputs under both normal and zero-budget selection (24 comparisons).
  The existing widened invoke expansion now uses the preparation pass and still
  verifies/executes equivalently; unwind preparation retains the original graph.
- All 23 focused tests pass across preparation, selection, native pipeline and
  raw PHI edges: /tmp/llparse_auto_edges_final_gate2.log. Final budget coverage:
  /tmp/llparse_auto_edges_budget.log; final unwind assertions:
  /tmp/llparse_auto_edges_final_unwind.log. All-target Clippy passes:
  /tmp/llparse_auto_edges_final_clippy.log; final focused Clippy also passes:
  /tmp/llparse_auto_edges_final_focused_clippy.log. Formatting/diff checks pass.
- Rebuilt drivers and replayed all 46 pinned functions: all transform and
  LLVM-verify (/tmp/llparse_auto_edges_corpus.log). Python inline comparison
  remains 7 exact / 16 structural differences / zero failures across 23 inputs:
  /tmp/llparse_auto_edges_unit_comparison.log. No new Python bug is claimed.
- Remaining: specialized EH/indirect application, IV chains, broader parity and
  continued general IR coverage. Detailed x86 costs stay deferred. The full IR
  goal remains active; backend handoff is still pending.

## 2026-10-18 — Split landingpad unwind predecessors natively

- Added split_landingpad_predecessors and LandingPadSplit. Each invoke unwind
  predecessor gets an anonymous landingpad/branch block in function source
  order before the original destination. Clones preserve cleanup/catch/filter
  clauses and pad attachments. Every predecessor is split, rather than grouping
  a selected subset. Windows funclets and empty predecessor sets are rejected.
- The original landingpad becomes a PHI of the copied exception values while
  retaining its instruction/result/name and existing uses. Existing destination
  PHI value/label slots and invoke operand slots remain stable. Only original
  landingpad clause slots can be repurposed/retired. Valid dbg/annotation facts
  remain on the merged PHI, while copied pads retain full attachments.
- Verified input/output with dedicated rollback of layout, original pad and
  operand state, arena sizes, exact reverse uses and active use-order hints.
  The injected failure after completed splitting restores the whole Debug
  snapshot and permits a subsequent successful split. No text/name matching
  participates in the implementation; callers must rebuild analyses.
- All 22 focused integration tests pass (landingpad splitting, PHI edges, LSR
  preparation and predecessor grouping): /tmp/llparse_landingpad_final_gate.log.
  Includes actual C++ exceptions executed through both original/transformed
  functions at fourteen branch/input combinations, checking both parity and
  independent expected results, including signed integer boundaries. This run
  enables LLVM_OPT and LLVM_CXX=/usr/bin/clang++; execution coverage is optional
  when those tools are absent. Native LLVM verification and print/reparse checks
  cover single/multiple predecessors, catch/filter clauses and metadata facts.
- Internal late rollback test passes: /tmp/llparse_landingpad_rollback.log.
  Library/new-target Clippy with denied warnings passes:
  /tmp/llparse_landingpad_clippy.log. Formatting/diff checks pass.
- Automatic LSR preparation still leaves unwind edges unchanged; integration
  with this new API is the next separate work item. Windows funclet and indirect
  edges, IV chains, broader parity and general IR completeness remain pending.
  Detailed x86 costs remain deferred; no new Python bug is claimed.

## 2026-10-18 — Prepare critical landingpad inputs for native LSR

- Extended prepare_lsr_phi_edges to use the specialized landingpad splitter for
  selected critical invoke unwind edges. It plans shared landingpad destinations
  once before any mutation, then prepares all their unwind predecessors. Mixed
  normal/unwind requests retain ordinary operand handles without consulting
  changed predecessor labels. Existing PHI/result identities remain stable.
- Standalone automatic application and the default pipeline share the existing
  select/prepare/rebuild path. The new fixture has canonical loops with both
  invoke predecessors inside the loop; normal and zero-budget selections each
  prepare two pad blocks, rebuild analysis and apply complete solutions.
- Actual C++ throw execution compares original/native behavior and independent
  expected values on 240 cases: standalone/default pipeline under both budgets,
  plus an equivalent caller-selected widened formula. The latter emits a trunc
  after the copied landingpad, proving low-level PHI expansion uses a legal EH
  insertion point. Inputs include both predecessor paths, early/later throws,
  normal completion and signed integer boundaries. Requires LLVM_OPT and
  LLVM_CXX; this run uses LLVM21 opt/lli and /usr/bin/clang++.
- Added shared-pad/duplicate-fixup, prevalidation-without-mutation, mixed normal
  and unwind request order, repeated-noop and Windows-funclet preservation
  checks. The 26-test gate passes across unwind preparation, ordinary edge
  preparation, raw edges, selection and native pipeline:
  /tmp/llparse_lsr_unwind_final_gate.log. Final four-test unwind target including
  the extra Windows case passes: /tmp/llparse_lsr_unwind_final_funclet.log.
  Library/new-target Clippy with denied warnings passes:
  /tmp/llparse_lsr_unwind_final_clippy.log. Formatting/diff checks pass.
- Rebuilt the default driver. All 46 pinned functions transform and LLVM-verify:
  /tmp/llparse_lsr_unwind_corpus.log. The 23 Python inline cases remain 7 exact /
  16 structural differences / zero failures:
  /tmp/llparse_lsr_unwind_comparison.log. Python can instead expand before the
  invoke on these unwind inputs; no new Python bug is claimed for this different
  legal placement strategy.
- Remaining: loop canonicalization for shared EH exits with outside
  predecessors, Windows funclet and indirect edge handling, IV chains and broader
  final-pass parity. Detailed x86 costs remain deferred. Full IR completeness
  and backend handoff remain unfinished.

## 2026-10-18 — Canonicalize shared landingpad loop exits

- Extended simplify_loop with an explicit landingpad split plan alongside
  ordinary predecessor groups. Shared landingpad exits split every unwind
  predecessor, including outside-loop invokes. The loop's copied pads become
  dedicated exits while outside copies remain outside the loop. The original
  handler and exception result survive as a continuation and exception PHI.
- Preflight validates all pad predecessors and every other planned edit before
  mutation. Windows funclets, special terminator preheaders and other unsupported
  edge groups still return None without edits. Earlier verified splits can
  remain after a later error. Analyses are rebuilt before LCSSA and later passes.
- Preserved the old shared-Itanium fixture as loop_simplify_shared_unwind.ll and
  changed the unsupported-exit fixture to a Windows cleanup funclet, retaining
  its late-decline regression. That check now compares the complete Debug graph
  rather than only printed text. Both fixture sources independently LLVM-verify.
- Added shared-EH structural checks for preheader/dedicated exits, original block
  order and instruction/result identities, preserved exception uses, subsequent
  LCSSA and exact repeated noops. The arithmetic fixture has a shared entry/loop
  handler and checks that its original PHI operand slots survive preparation.
- Simplification plus LCSSA/cleanup, pattern stages and both full-pipeline
  selection budgets execute like the original on 192 branch/input cases with
  actual C++ throws, checking independent expected results too. These include
  throws before loop entry, throws from either loop predecessor, normal exits
  and signed integer boundaries. The existing 240 unwind comparisons also pass;
  the two execution tests use distinct temporary directories when run together.
- All 25 focused tests pass across loop preparation, unwind application,
  selection and native pipeline: /tmp/llparse_shared_eh_initial.log. The final
  eight-test preparation target with the stronger no-mutation assertion passes:
  /tmp/llparse_shared_eh_final_declines.log. Library/affected-target Clippy with
  denied warnings passes: /tmp/llparse_shared_eh_clippy.log. Formatting/diff
  checks pass. C++ execution used LLVM_OPT and LLVM_CXX=/usr/bin/clang++.
- Rebuilt the default driver; all 46 pinned functions still transform and
  LLVM-verify: /tmp/llparse_shared_eh_corpus.log. Python HEAD remains af583f58;
  its 23 inline cases remain 7 exact / 16 structural differences / zero failures:
  /tmp/llparse_shared_eh_comparison.log. No new Python bug is claimed.
- Remaining: other special-terminator preheader/exit groups, Windows funclet and
  indirect handling, IV chains, broader final-pass parity and full general IR
  coverage. Detailed x86 costs stay deferred; backend handoff is not reached.

## 2026-10-18 — Group invoke-normal and callbr-default predecessors

- Added predecessor_split_slots, a read-only native query for complete supported
  predecessor occurrences. Branch/switch, invoke-normal and callbr-default
  slots share one capability rule. Non-predecessors and unwind/indirect edges
  reject; a callbr destination shared by default and indirect occurrences rejects
  as a whole because grouped splitting must route all occurrences. Scope errors
  remain typed. The query does not claim whole-module/EH-placement validation.
- Extended split_predecessors through that query. Grouped invoke results can
  feed merge PHIs on their new normal edges; source operand IDs, call properties,
  metadata and untouched unwind/indirect destinations survive. Existing PHI
  results and positional operand slots retain the established guarantees.
- Loop preparation uses the same query before mutation, supporting normal/default
  predecessor groups as pure preheaders, latches or dedicated ordinary exits.
  Updated regressions to accept invoke-normal splitting and retain an unsupported
  indirect edge that actually needs preparation. Single-successor indirectbr
  preheaders can already be valid; no LoopInfo behavior was changed.
- Added mixed invoke/callbr/parallel-branch groups, live invoke-result merging,
  preserved call state, foreign/unsupported no-mutation cases and the shared
  default/indirect-destination guard. A callbr fallthrough loop gains a pure
  branch preheader; a normal invoke exit gains a dedicated exit and LCSSA PHI.
- Extended the shared-EH runtime fixture with a direct invoke-to-loop header and
  a live invoke-produced seed. Simplification/LCSSA/cleanup, pattern stages and
  both full-pipeline budgets execute correctly through entry and loop exceptions,
  normal completion and wrapping arithmetic at signed boundaries. This adds 192
  C++ comparisons to the existing 432, plus 24 mixed-edge/callbr comparisons.
- All 36 focused tests pass with LLVM_OPT and LLVM_CXX configured:
  /tmp/llparse_normal_groups_final_gate.log. This includes 648 edge-specific
  execution comparisons in addition to existing selection execution coverage.
  Library/affected-target Clippy with denied warnings passes:
  /tmp/llparse_normal_groups_clippy.log. Formatting/diff checks pass.
- Rebuilt the default driver; all 46 pinned functions transform and LLVM-verify:
  /tmp/llparse_normal_groups_corpus.log. The 23 Python inline cases remain
  7 exact / 16 structural differences / zero failures:
  /tmp/llparse_normal_groups_comparison.log. No new Python bug is claimed.
- Remaining: Windows funclet preparation, indirect edge rewriting, IV chains,
  broader output parity and general IR completeness. Detailed target costs stay
  deferred; backend handoff is not reached.

## 2026-10-18 — Query native block-address provenance

- Investigated indirect edge splitting against the local LLVM LangRef's
  Addresses of Basic Blocks section: equality comparisons between label
  addresses are undefined, so a pointer-compare/select remapping scheme is not
  a valid general transformation. Loaded address tables also require additional
  provenance; indirect rewriting remains unfinished.
- Added block_address_targets and BlockAddressTargets over native value/operand
  identities. Pointer PHIs, selects and pointer-preserving instruction/constant
  casts resolve block IDs in operand discovery order. Loads, calls, freeze,
  pointer arithmetic, null/undef/poison and integer round trips remain explicit
  unknowns. No opcode strings, names, printed syntax or pointer comparisons are
  involved. Completeness is deliberately separate from non-poison, reachability,
  address-space and same-function/destination-list validity proofs.
- Iterative graph traversal and reverse grounding handle shared DAGs, seeded
  PHI cycles and cycles with no leaf. An anchored alternative does not hide a
  separate ungrounded cyclic component. Local validation avoids walking unrelated
  users. Typed errors and exact graph preservation cover foreign/non-pointer
  roots and incomplete followed instructions.
- All six tests pass with LLVM_OPT configured:
  /tmp/llparse_block_address_final_gate.log. Includes a native 4,096-node shared
  select DAG, scalar instruction/constant address-space casts, actual indirectbr
  address consumption, frozen/loaded/integer-roundtrip unknowns, ungrounded and
  mixed cyclic alternatives, cross-function block identities and no-mutation
  errors. Fixture graphs LLVM-verify and print/reparse stably.
- Library/new-target Clippy with denied warnings passes:
  /tmp/llparse_block_address_clippy.log. Formatting/diff checks pass. The query
  is not wired into the default transformation pipeline, so the previous
  corpus/parity results were not rerun or claimed as new evidence here.
- Remaining: sound indirect edge rewriting, Windows funclet preparation,
  IV chains, broader parity and full IR coverage. Detailed x86 costs remain
  deferred; no Python bug is claimed.

## 2026-10-18 — Discover native IV-chain operand candidates

- Started the IV-chain port with collect_chain_uses and typed ChainUseInventory /
  ChainUse / ChainUseKind. Discovers progressing terminal counter uses on the
  header-to-latch dominator path followed by header-PHI latch inputs. Records
  exact slots, repeated operands, original/wide values and native expressions;
  only one truncation is looked through. Missing unique latches decline.
- Path semantics explicitly cover every backedge execution, not early-exiting
  iterations. Body use order follows block/instruction/operand order; optional
  branch blocks are excluded. Operand grouping is linear in instruction arity.
  Foreign/cross-function processed handles and invalid headers have typed errors;
  the native IR graph is unchanged. Expression handles belong to the analysis.
- Shared the existing SCEV operand-boundary/callee helpers with invariant-fixup
  collection instead of copying its opcode/constant rules. Focused invariant
  tests still select/apply correctly after the extraction.
- Added lsr_chain_uses inspector and a pinned Python comparison instrumenting
  actual _collect_chains at the chain-construction hook. Seven loops and all 23
  candidate operands/slot indices match: /tmp/llparse_chain_inventory_final_python.log.
  Covers linear/diamond/early-exit paths, multiple latches, repeated operands,
  nested truncations, constant versus variable masks and pointer byte GEPs.
  Python receives its required GEP lowering before recurrence analysis.
- All seven focused tests pass (three inventory, four invariant-fixup):
  /tmp/llparse_chain_inventory_final_gate.log. Fixture LLVM verification passes.
  Library/affected-target/inspector Clippy with denied warnings passes:
  /tmp/llparse_chain_inventory_final_clippy.log. Inspector build and formatting/
  diff checks pass. No default pipeline integration or new corpus replay is
  claimed by this analysis-only chunk; no Python bug was found.
- Next: chain grouping/base identity, invariant increments and near/far user
  tracking, followed by profitability, source capture, fixup suppression and
  generation. Windows funclet/indirect rewriting and broader parity also remain.
  Detailed target costs stay deferred; the full IR goal remains active.

## 2026-10-18 — Group native IV chains and retain profitable sources

- Added collect_chains, ChainCollection, Chain, ChainIncrement and typed ChainBase
  keys for constants, values, terms and whole-expression fallbacks. Compatible
  base/type operands link through invariant deltas; quotient/absent enclosing-PHI
  costs and constant-relative-to-head alternatives follow the reference checks.
  Eight chains can be started before filtering, matching MAX_CHAINS.
- Extended the discovery inventory with every processed terminal body user,
  including visits with no accepted operand. Grouping consumes this ordered
  stream to clear near users at the correct time, promotes them to far users
  across nonzero increments and retains exact native instruction/value handles.
- Ported the simple reference register-count heuristic, including returning-PHI
  discount, multiple constant increments and repeated symbolic deltas. Captures
  sources of retained chains before ordinary fixups could replace head operands.
  Rejected chains remain inspectable. Full-expression base keys are boxed to
  avoid inflating the common value/term variants. No operands are rewritten.
- Extended lsr_chain_uses with --groups and added a pinned comparison against
  actual Python construction/profitability, including rejected chains. All 33
  chains / 65 links / three profitable sources match, along with constant deltas,
  near/far sets, base categories and membership:
  /tmp/llparse_chain_groups_verified_python.log. Symbolic deltas are tagged, not
  text-compared; this is not chain-generation or execution-equivalence evidence.
- Expanded fixtures for optional-path far users, pointer PHI closure, repeated
  symbolic offsets, nine competing bases/eight-chain cap, extended/scaled scalar
  bases and high-cost quotient increments. Discovery comparison also matches
  all 14 loops and 69 candidate operands/exact slots:
  /tmp/llparse_chain_groups_verified_discovery.log. Fixture LLVM verification
  passes. Native tests check invariant deltas, stable repeated collection,
  captured sources, original graph preservation and foreign expression arenas.
- All nine focused tests pass (five chains, four invariant-fixup):
  /tmp/llparse_chain_groups_final_gate.log. Library/affected-target/inspector
  Clippy with denied warnings passes: /tmp/llparse_chain_groups_final_clippy.log.
  Final inspector build and formatting/diff checks pass. No Python bug is found.
- Next: suppress ordinary fixups for non-head links, expand chains and integrate
  with selection/application and cleanup. Default-pipeline corpus parity is not
  newly claimed by this analysis-only chunk. Detailed x86 costs remain deferred;
  Windows funclet/indirect rewriting and full IR/LSR completion remain pending.


## 2026-10-18 — Expand retained native IV chains independently

- Added ChainExpansionPlan and apply_chains: validate captured sources,
  expression ownership, consecutive invariant deltas and exact source slots;
  materialize non-head links and commit all replacements in one verified
  transaction. Prior bases and pending offsets follow the reference generation
  algorithm. Keep wide intermediate values before narrowing consumer operands.
- Expansion-private native algebra can refer to newly emitted SSA values without
  changing the caller's expression arena. No textual representation is involved.
  Failures remove emitted instructions and preserve original slots; interned
  constants can remain. Source instructions and head slots retain their IDs.
- Added conservative strict-dependency and symbolic-increment definedness guards.
  Modular equality cannot justify introducing overflow poison or duplicating
  unfrozen undef-bearing values. Exact already-chained reuse remains possible.
  Symbolic fixture parameters now state noundef where the contract is required.
- Confirmed and recorded PY-026: actual Python collection/generation rewrites two
  defined stores to depend on an overflowing nsw head. The permanent reproducer
  checks constants and strict SSA paths; both modules LLVM-verify. This is a
  helper-stage finding, not an automatic-pipeline or runtime-poison claim.
- All 24 focused integration tests pass: seven chain expansion, five chain
  inventory/grouping, eight ordinary application and four invariant-fixup tests.
  Expansion execution checks cover 50 original/transformed pairs, including
  symbolic strides, pointer offsets, wrapping narrow values and prior-base
  selection with pending offsets. Internal failure-after-emission rollback test
  also passes. Logs: /tmp/llparse_chain_resume_tests.log and
  /tmp/llparse_chain_resume_rollback.log.
- Rebuilt inspector: Python comparison still matches 14 loops / 69 candidate
  operands and 33 chains / 65 links / three retained sources. Constant deltas and
  near/far sets agree; symbolic deltas remain tagged rather than structurally
  compared. These are collection results, not full generation parity.
- Library, expansion test and inspector Clippy with denied warnings passes;
  formatting and diff checks pass. Logs: /tmp/llparse_chain_resume_clippy.log
  and /tmp/llparse_chain_resume_fmt.log.
- Next: ordinary non-head fixup suppression, chain-register accounting and
  combined default-pipeline application with safe fallback. Additional congruent
  PHI tail normalization remains with checked cleanup. Detailed x86 costs remain
  deferred; default-pipeline corpus baseline is not newly rerun in this chunk.


## 2026-10-18 — Integrate IV chains into native solution application

- Added apply_with_chains: ordinary formulas and retained chains materialize
  against the same source graph, then replace their disjoint exact slots in one
  verified transaction. Mismatched loop/function plans and overlapping slots are
  rejected. Failure after ordinary counter emission and a later chain link
  removes both stages' emissions and leaves source operands intact.
- Automatic loop application and the default pipeline now collect/prepare chains
  before grouping ordinary fixups. Reserve non-head slots from ordinary uses and
  invariant-fixup discovery; retain all original interesting widths/factors.
  Retained head registers have zero marginal register/update cost and qualify as
  widening reuse inputs. Detailed x86 costs remain deliberately provisional.
- An unproven chain definedness check rolls back all materialization and reruns
  collection, grouping, generation and selection without chains. No suppressed
  fixup is lost. Symbolic cross-width deltas without proven extension similarly
  fall back before emission. Reports expose applied and declined chain counts.
  Fallback currently declines all retained chains for that loop rather than
  searching subsets. PHI edge preparation includes chain slots and rebuilds
  analyses after CFG changes, as ordinary application already does.
- Eleven expansion tests now pass, including 128 additional original/native
  execution comparisons through automatic application and the default pipeline
  with normal and zero search budgets. Existing standalone 50 comparisons remain.
  Added overlap rejection, zero marginal cost/foreign-arena tests, and poison
  fallback with independently expected stores; symbolic undefinedness fallback
  is also checked. Logs: /tmp/llparse_chain_pipeline_final_execution.log and
  /tmp/llparse_chain_pipeline_final_gate.log (seven candidate and four invariant
  tests also pass). Expanded internal combined rollback test passes:
  /tmp/llparse_chain_combined_rollback.log.
- Existing selection, PHI/unwind-edge, normal-predecessor, predecessor-splitting
  and extension tests pass with LLVM_OPT and LLVM_CXX configured:
  /tmp/llparse_chain_pipeline_gate.log. Library/affected tests/default driver
  Clippy with denied warnings passes: /tmp/llparse_chain_pipeline_clippy.log.
  Formatting and diff checks pass.
- Rebuilt the default driver and replayed all 46 pinned file/function pairs:
  all transform and LLVM-verify (/tmp/llparse_chain_pipeline_corpus.log).
  Python inline comparison remains seven exact / sixteen structural differences
  / zero failures out of 23 (/tmp/llparse_chain_pipeline_comparison.log).
  These checks establish no new full-output parity or larger-corpus result.
- Remaining: classify/reduce broader final-output differences, additional
  congruent-PHI tail normalization and unsupported indirect/Windows-funclet
  preparation. Detailed costs stay deferred. Chain generation is now integrated;
  this does not by itself establish the full strength-reduction handoff goal.


## 2026-10-18 — Reuse cheap source counters at their own exact fixups

- Investigated the Python inline differences. In the scaled-address example a
  flagged counter update was correctly excluded from general reuse, but this
  also created a redundant shifted counter for its original comparison.
- Application now retains a native source description for eligible header PHIs
  and direct Add/Sub/byte-GEP backedge updates, normalizing post-increment phase.
  A selected whole register may use that exact source operand only when the
  expression/type match and it is available at the actual insertion point.
  This is confined to the fixup that already reads the source; unrelated roots
  remain subject to the existing canonical definedness checks.
- Restricted the shortcut to cheap counter sources after checking that arbitrary
  whole-source reuse would preserve expensive expression producers and prevent
  useful strength reduction. Existing expression-expansion, selection and exact
  stored-pointer/address-slot tests retain their transformation assertions.
  The application rollback test uses an equivalent shifted register plus an
  unfolded -1 so it still forces materialization before its later failure.
- Added an LLVM fixture for flagged integer/inbounds-pointer own-use reuse and
  the scaled-store case from Python. Own uses retain their exact values without
  new instructions, for both pre/post description forms. The normal pipeline
  leaves one counter; zero-budget initial formulas can retain a separate
  countdown. Both budgets execute across 36 original/native memory comparisons,
  checking every one of 64 buffer elements for each case.
- All 44 focused tests pass (10 application, 11 expansion, 11 chain, five
  selection and seven congruent-IV), including existing poison and canceled
  stride guards: /tmp/llparse_source_reuse_gate.log. Library/affected-target
  Clippy with denied warnings passes: /tmp/llparse_source_reuse_clippy.log.
  Formatting and diff checks pass.
- Rebuilt the default driver: all 46 pinned functions still transform and
  LLVM-verify (/tmp/llparse_source_reuse_corpus.log). Inline Python comparison
  remains seven exact / sixteen differences / zero failures out of 23
  (/tmp/llparse_source_reuse_final_comparison.log). The scaled-address difference
  is now just the order of equality operands, rather than a second counter.
  No new Python bug is claimed. Detailed x86 costs remain deferred; broader
  final-output classification, preparation gaps and full IR coverage remain.


## 2026-10-18 — Poison native counter operands on unreachable paths

- Compared the remaining final-pass differences with Python's actual
  _unreachable_operands/_poison_unreachable_operands. The Rust pipeline retained
  dead consumers and dead PHI inputs which kept old counter cycles alive.
- Added poison_unreachable_counter_uses over native IV-user snapshots, CFG
  reachability and operand_use_block. Each PHI incoming edge is checked
  individually; reachable slots sharing the same value remain intact. Repeated
  pointer operands and dead cycles are covered. Same-typed poison replacements
  commit in one verified operand transaction without CFG or instruction edits.
- Integrated preparation before fresh formula analyses in automatic application
  and the default pipeline. Reports expose poisoned_unreachable_slots separately
  from solution rewrites. Preparation persists on NoUses/NoSolution; it triggers
  cleanup and changed/outcome reporting independently. A counter used solely by
  dead consumers can now be eliminated even when no formula solution is needed.
- Four new tests verify exact source identities/live slots, expected poison
  types/counts, idempotence, invalid/foreign headers, no-use cleanup and execution
  through both automatic/default drivers at normal and zero search budgets.
  Runtime compares 48 original/native calls, including actual multi-iteration
  pointer counters and both reachable branch choices. All pass with LLVM_OPT:
  /tmp/llparse_unreachable_initial.log. Existing selection/native-pipeline tests
  also pass there. Related IV-user/use/chain/PHI-edge tests pass:
  /tmp/llparse_unreachable_related_gate.log.
- Library, new/affected tests and default driver Clippy with denied warnings
  passes: /tmp/llparse_unreachable_clippy.log. Formatting/diff checks pass.
- Rebuilt driver: all 46 pinned functions transform and LLVM-verify
  (/tmp/llparse_unreachable_corpus.log). Python inline comparison remains seven
  exact / sixteen differences / zero failures out of 23
  (/tmp/llparse_unreachable_comparison.log). The unreachable-use example now
  differs only in equivalent counter phase and PHI incoming order: both outputs
  poison dead inputs and keep one live counter. No new Python bug is claimed.
- Remaining: classify other final-output differences, broader corpus coverage,
  unsupported indirect/Windows-funclet preparation and full IR coverage.
  Detailed target costs remain deferred; the overall goal remains incomplete.


## 2026-10-18 — Add native instruction representation comparisons

- Investigated repeated scaling in the unrolled-offset comparison. Python also
  emits repeated shifts; this is not evidence of missing Rust-only CSE. The
  outputs choose different pointer bases/offsets, whose selection remains a
  separate final-pass comparison question. No cost-model work was introduced.
- Added Module::instructions_have_same_operation for opcode, typed properties,
  result type/presence, operand count and operand types. Operand value identity,
  names, placement and metadata are deliberately outside this shape query.
- Added Module::instructions_are_identical for operation shape plus ordered
  operand value IDs and non-dbg metadata. Attachment order is ignored using
  native metadata identities; annotation/unknown attachments remain significant.
  Commuted operands and reordered PHI pairs do not become identical. Native
  types/property annotations are compared directly, without textual rendering,
  algebraic equality or attribute-group expansion.
- Both queries validate handles, including self-comparison, and require filled
  slots when comparing matching shapes. They are representation queries, not
  CSE/substitution proofs: matching calls, allocations, loads and freezes can
  produce different values. Tests include loads separated by writes and native
  metadata distinctness, in addition to regular instruction fields.
- Congruent-IV cyclic matching now calls the operation query instead of manually
  comparing result types/opcodes/data. Its PHI-edge alignment, allowed-producer
  whitelist, metadata policy and definedness proofs remain separate.
- All 22 focused tests pass (four new comparison, seven congruent-IV, eleven
  expansion): /tmp/llparse_instruction_comparison_final_gate.log. The fixture
  LLVM-verifies. Tests cover flags, input/output types, GEP/atomic properties,
  allocation types/alignment, aggregate indices, shuffle masks, call attributes
  and bundle values/tags, void stores/branches, PHI order, cross-block identity,
  debug/annotation/custom metadata and foreign/stale/unfilled handles.
- Library/affected-target Clippy with denied warnings passes:
  /tmp/llparse_instruction_comparison_clippy.log. Formatting and diff checks
  pass. No new final-pass corpus/parity result is claimed for this API/refactor
  chunk. Broader native IR coverage and strength-reduction parity remain open.


## 2026-10-18 — Generate native intrinsic immediate-parameter contracts

- Revalidated broader reader/printer coverage with new seed 20261018: 498/500
  annotated positive LLVM CodeGen/Transforms files and 250/250 benchmark files
  initially passed verified stable roundtrips. Selection uses unique basenames,
  a 500 kB limit and the existing probe. Reports:
  /tmp/llparse_ir_coverage_20261018_{llvm,bench}.json.
- One LLVM failure is a lit template with iXLen substituted by its RUN commands.
  Materialized both i32/i64 variants: both Rust-roundtrip and LLVM21-verify.
  The other failure, CodeGen/AMDGPU/llvm.amdgcn.kill.ll, is valid under LLVM21
  and accepted by Python, but Rust rejected it with InvalidAttribute. Isolated
  a minimal exp.f32 call: LLVM supplies omitted declaration immarg attributes,
  whereas Rust previously required those constraints to be explicitly stored.
- Added generate_intrinsic_immargs.py using llvm-tblgen --dump-json and the
  pinned checkout 096d061c1c2f91edef7186bd8b61067020f49898. From 13,644 intrinsic
  names it emits 2,959 immediate families plus nine non-immediate descendants
  which block shorter overloaded prefixes. The manifest records source hashes,
  revision and generated-data hash. No TableGen dependency is needed to build
  Rust from the checked-in data. --check regenerates and verifies the files.
- Added IntrinsicImmediateParameters and Module::intrinsic_immediate_parameters.
  Family lookup observes overloaded/non-overloaded names and longest-prefix
  precedence. This describes immediate indices only, not full intrinsic
  signatures, mangling validation or all implicit attributes. Names are actual
  intrinsic symbol data; no opcode/text representation is introduced.
- Native argument construction installs required ImmArg attributes. The reader
  normalizes required declaration positions, including omitted or other source
  attributes there; inferred declarations use the same native builder path.
  Ordinary attribute queries and immediate-call verification now see explicit
  native facts. Attribute removal and renaming into a family are checked, and
  final verification requires the stored constraints. Native construction and
  rejected operand edits are tested without a source parser.
- Updated the modern memcpy inline/atomic regression to retain its original
  classification/prototype assertions while expecting its newly modeled immediate
  parameters. Four new tests cover generic/target positions, overload/shadow
  boundaries, all generated families, missing/inferred declaration attributes,
  dynamic/poison/undef rejection, native construction, attribute removal,
  rename rejection and verified operand rollback.
- All 84 focused tests pass across intrinsic, call, attribute, parameter editing,
  implicit-declaration and legacy memory/AMDGPU upgrade targets with LLVM_OPT:
  /tmp/llparse_intrinsic_immargs_final_gate.log. Five native entrypoint tests
  also pass in /tmp/llparse_intrinsic_immargs_gate2.log. A minimal source and
  native-built output LLVM-verify. Python accepts the AMDGPU reproducer:
  /tmp/llparse_intrinsic_immargs_python.log; no Python bug is claimed.
- Library/affected-target Clippy with denied warnings passes:
  /tmp/llparse_intrinsic_immargs_clippy.log. Regeneration --check, formatting and
  diff checks pass (/tmp/llparse_intrinsic_immargs_regenerate.log and
  /tmp/llparse_intrinsic_immargs_fmt.log).
- Replayed the exact corpus selections: 499/500 raw LLVM files and 250/250 bench
  files now roundtrip, with only the iXLen template remaining as raw input.
  Reports: /tmp/llparse_ir_coverage_20261018_{llvm,bench}_after.json.
  Expanded-template checks: /tmp/llparse_intrinsic_template.log. These are Rust
  verification/stability results; the two template variants and AMDGPU source
  were also checked with LLVM21, not the entire 750-file sample.
- Remaining: full intrinsic signatures/other implicit attributes, broader native
  IR coverage and final strength-reduction parity. This closes the concrete
  acceptance bug without claiming the whole IR goal is complete.

- Final library gate: all 46 unit tests pass, plus the four new intrinsic tests
  (/tmp/llparse_intrinsic_immargs_lib_final.log). The staged native legacy-upgrade
  fixture now prepares its required immediate attribute before renaming into
  the intrinsic family. The new edit regression also checks the successful
  prepared-rename path, in addition to rejection without the contract.


## 2026-10-18 — Preflight intrinsic constraints during parameter edits

- Reviewed native editing against the newly installed immediate contracts.
  Reproduced a gap in set_function_parameters: removing localrecover's required
  immediate returned success and retired the argument, leaving a declaration
  that final verification would reject. Pre-fix native regression:
  /tmp/llparse_intrinsic_parameter_preflight_before.log.
- Extracted the immediate-attribute checker so final verification, renaming and
  parameter-list preflight use one rule. Planned parameter attributes are now
  checked at their new indices before the edit commits groups, arguments or
  value kinds. Ordinary parameter edits retain their existing behavior and
  call-site repair remains the caller's separate responsibility.
- Added native regressions for dropping/moving a required immediate and for
  permitted reorders. The internal case includes allocsize group remapping:
  rejection must leave value/operand/group/item counts, group-number mappings,
  names and all source state untouched. Successful pointer-argument reordering
  preserves the existing group handle and updates surviving Argument indices.
- The integration case reorders compatible AMDGPU export parameters while
  retaining immediate positions, checks surviving identities/attributes,
  rejects invalid subsequent edits, and LLVM-verifies the resulting declaration.
  These modules are constructed with native APIs, without source parsing.
- All 67 focused tests pass with LLVM_OPT: 47 library units, five intrinsic,
  eight parameter-edit and seven signature-attribute tests:
  /tmp/llparse_intrinsic_parameter_preflight_gate.log. Library/affected-target
  Clippy with denied warnings, formatting and diff checks pass:
  /tmp/llparse_intrinsic_parameter_preflight_clippy.log and
  /tmp/llparse_intrinsic_parameter_preflight_fmt.log.
- No reader/printer or corpus acceptance changes are claimed for this edit
  invariant fix. Broader IR coverage, intrinsic signatures/other implicit
  attributes and final strength-reduction parity remain open.


## 2026-10-18 — Upgrade legacy trailing intrinsic operands natively

- Audited the Assembler/Bitcode probe's two LLVM21-accepted failures:
  auto_upgrade_intrinsics.ll and objectsize-upgrade-7.0.ll. Legacy declarations
  lack newer mandatory inputs, so enforcing intrinsic immediate constraints
  exposed them before the reader could produce a modern native signature.
- Added a bounded internal family enum and typed reader conversion for unary
  ctlz/cttz, two-/three-parameter objectsize and two-parameter coro.end.
  Count-zero calls append false (zero remains defined); objectsize appends
  missing false NullIsUnknownSize/Dynamic flags; coro.end appends token none.
  Objectsize also canonicalizes nonmodern four-parameter names using actual
  result/pointer types. Fixed/scalable vectors and pointer address spaces use
  native semantic overload mangling, independent of assembly type printing.
- Canonical declarations are reused only with compatible fixed prototypes;
  multiple old names can converge on one declaration. Temporary ordinary
  names avoid reclassifying incomplete signatures through the modern immarg
  registry and skip user-symbol collisions. Legacy variadic declarations with
  exactly the original fixed inputs become fixed modern prototypes, as LLVM
  does. Incompatible declarations/calls fail without publishing a module.
- Calls are edited through set_call_properties_and_operands. The native unit
  regression proves instruction/result, original source slots, return uses,
  bundles, instruction metadata and metadata-as-value wrapper identity survive.
  Old declaration/argument handles are retired; weak metadata references null
  out. New declaration attributes and call defaults follow LLVM21. Bundles and
  instruction metadata are deliberately preserved; exact LLVM printed-output
  identity is not claimed. Both reader modes normalize before final checking.
- Added five integration tests covering shared modern declarations, two/three/
  four-parameter objectsize, typed-pointer spellings, address space 3, fixed and
  scalable vector count-zero operations, coroutine token defaults, metadata
  deletion, temporary-name collisions, modern flags/tail attributes, variadic
  prototypes and rejected signatures/collisions. Source and printed fixtures
  LLVM-verify with LLVM_OPT set.
- Executable checks cover all 256 i8 inputs for both ctlz/cttz, four i42 inputs
  for each operation, and global/null object sizes. LLVM21 instcombine plus lli
  independently checks the original legacy and Rust-upgraded programs against
  expected results. Coroutine/scalable-vector cases are verified structurally,
  not executed. LLVM_OPT and LLVM_LLI were explicitly set for this run.
- All 90 focused tests pass: 48 library units, nine AMDGPU-upgrade, five call-
  edit, eight implicit-intrinsic, five immarg, ten memory-upgrade and five new
  trailing-upgrade tests. Gate: /tmp/llparse_trailing_intrinsic_gate.log.
  Library/affected-target Clippy with denied warnings passes:
  /tmp/llparse_trailing_intrinsic_clippy.log.
- Repeated the exact seed 20261019 Assembler/Bitcode selection (500 requested,
  442 eligible, unique basenames, 500 kB limit, annotated positives). Result:
  407/442 verified stable native roundtrips, including both identified files.
  LLVM21 rejects every one of the remaining 35 as raw text. This is not a claim
  of bitcode-upgrade support or validation of every successful file by LLVM.
  Reports: /tmp/llparse_trailing_intrinsic_corpus.{json,log} and
  /tmp/llparse_trailing_intrinsic_llvm_audit.json. Printed output of both source
  reproducers also independently LLVM-verifies. LLVM checkout remains pinned
  at 096d061c1c2f91edef7186bd8b61067020f49898.
- Python at af583f584cd339bab94fe36ddfd19d3b73b85670 accepts both reproducers
  but retains their old signatures. The roundtrip comparison therefore reports
  two output differences and zero Rust/Python parse failures; this is an
  intentional compatibility conversion, with no new Python bug claimed.
  Comparison: /tmp/llparse_trailing_intrinsic_python.log.
- Broader native IR coverage, complete intrinsic schemas/implicit attributes
  and final strength-reduction parity remain open. This closes the identified
  valid raw-input failures without declaring the overall IR goal complete.


## 2026-10-18 — Parse branch and call operands by their own grammar

- Reviewed native lifecycle/cloning/edit APIs and sampled previously untested
  input coverage before choosing another representation change. ThinLTO's 134
  eligible positive, unique-name files all native-roundtrip:
  /tmp/llparse_thinlto_ir_probe.{json,log}. This sample does not establish full
  summary-schema coverage.
- A fresh seed 20261020 CodeGen/Transforms sample initially passed 691/700
  verified stable roundtrips. LLVM21 accepts two of the nine failures:
  Attributor/dereferenceable-1.ll and AMDGPU/llvm.amdgcn.bitreplicate.ll.
  Reports: /tmp/llparse_ir_next_probe.{json,log} and
  /tmp/llparse_ir_next_llvm_audit.json.
- Reproduced both failures with new regressions before changing the reader
  (/tmp/llparse_reader_operands_before.log). Branch dispatch tested literal
  `i1 ` / `label ` prefixes, rejecting the valid token boundary `i1%c`.
  Call argument scanning treated s0x/u0x integers as attribute names because
  they were absent from a parallel whitelist of value spellings.
- Branch parsing now splits the one/three typed operands and checks their
  native types/roles, independent of whitespace between type and local name.
  Call arguments consume only bounded attribute kinds/quoted attributes, then
  delegate the remaining operand to the ordinary value reader. Removed the
  duplicated list of value spellings/opcodes instead of adding hex prefixes
  to it. Unknown attributes/malformed values still fail native input parsing.
- Two regression tests cover compact/tabbed/quoted branch operands with actual
  condition and predecessor/successor links, invalid types/counts, and signed/
  unsigned hex call constants through i129. Calls with/without noundef/signext
  retain their native attributes and normalized integer values. Both reader
  modes handle the constants. Sources and canonical output LLVM-verify when
  LLVM_OPT is set (explicitly enabled in this gate).
- All 204 affected tests pass across reader spacing/tokens/text boundaries,
  calls/implicit intrinsics/immargs, operand bundles, attribute placement and
  signatures, modern attributes and the primary value-graph suite. Logs:
  /tmp/llparse_reader_operands_{gate,calls}.log. Library/changed-test Clippy with
  denied warnings passes (/tmp/llparse_reader_operands_clippy.log).
- Exact 700-file replay improves to 693/700, with no prior successes lost:
  /tmp/llparse_ir_next_probe_after.{json,log}. Both repaired files' printed
  output independently LLVM21-verifies. Remaining raw failures are five iXLen
  templates, one CODE_OBJECT_VERSION template, and a file using icmp constant
  expressions rejected by LLVM21. Expanded the five templates to i32/i64 and
  the AMDGPU version template to its RUN-command 400/500/600 variants; all 13
  LLVM-verify and native-roundtrip. Report:
  /tmp/llparse_reader_operands_templates.json. No current raw-input acceptance
  claim is made for those unexpanded templates or the obsolete constexpr file.
- Python accepts both repaired originals and Rust output. AMDGPU output matches;
  Attributor differs only because Python retains two undefined empty #0 group
  references that Rust and LLVM's assembler omit. No semantic difference or new
  Python bug is claimed. Comparison: /tmp/llparse_reader_operands_python.log;
  LLVM canonical output: /tmp/llparse_reader_operands_attributor_llvm.ll.
- This fixes reader boundaries while preserving the existing typed model and
  native transformation APIs. Full IR support and intrinsic schemas remain
  broader goals; green sampling is not proof that those goals are complete.


## 2026-10-18 — Generate complete intrinsic declaration attribute defaults

- Reproduced a native analysis gap with a declaration-only llvm.bswap.i32:
  omitted source attributes left memory/unwind/return queries conservative, so
  native DCE retained an unused pure call. LLVM21 supplies these promises as
  declaration attributes. Reproducer: /tmp/llparse_intrinsic_effects_before.ll.
- Version audit found that the existing source checkout/pin 096d061c1c2f is
  LLVM 19-era, despite using LLVM21 tools. Kept that checkout unchanged as the
  historical corpus and fetched only the small TableGen/source inputs for
  llvmorg-21.1.8, commit 2078da43e25a4623cab2d0d60decddf709aaea28. A full Nix
  source fetch failed for lack of disk space; removed only the two regenerable
  Rust incremental caches used by this work. Subsequent builds disable
  incremental output. No source files or repository history were removed.
- Added generate_intrinsic_attributes.py, a checked-in table and an input/
  revision/output-hash manifest. It describes all 15,150 intrinsic families
  through 437 shared schemas: function flags, memory effects, return/parameter
  flags, integer payloads, captures(none), and width-dependent ranges. Property
  ordering, default opt-outs, IntrHasSideEffects adjustment and LLVM21's errno
  memory location follow its CodeGenIntrinsics/IntrinsicEmitter/ModRef sources.
  Generation fails on an unmodeled property rather than silently omitting it.
- Regenerated immediate contracts from that same LLVM21 pin: 3,811 immediate
  families and eight descendant blockers. Generators now require an explicit
  source path; archive inputs accept --llvm-revision. This avoids accidentally
  regenerating from the older default checkout. Modern inline-copy length is
  no longer an immarg in LLVM21; a dynamic-length regression is independently
  accepted by LLVM21's verifier, while volatility retains its immediate rule.
- IntrinsicAttributes exposes family/overload facts, ordinary function
  attributes, typed return/parameter instantiation and parameter indices.
  Integer range bounds use the native scalar integer width, including fixed/
  scalable vectors and widths above 64; invalid range types/bounds error.
  It does not parse assembly types or validate complete intrinsic mangling/
  prototypes. Full intrinsic signature support remains open.
- Native function/argument construction installs these ordinary graph
  attributes. Added reset_intrinsic_attributes to restore a known family's
  complete attribute lists with checks before mutation. It detaches only that
  function's group references; groups/other users, all graph handles/links,
  metadata, names and use-list hints survive. Unknown families and exact no-ops
  do nothing. Failed resets preserve the previous state. Renaming does not
  silently change defaults; normal setters can weaken editable promises, and
  analyses use the installed facts rather than secretly recovering defaults.
- Both reader modes normalize complete known intrinsic attributes after
  compatibility upgrades, as LLVM's assembler does. Unknown families retain
  source attributes. Replaced the memory/trailing upgrade helpers' handwritten
  attribute lists with this shared generated path, including captures(none).
  The printer still reports actual installed attributes; deliberately weakened
  native declarations may regain defaults on source re-import, just as in LLVM.
- Added llvm_intrinsic_attributes example and compare_intrinsic_attributes.py.
  The oracle calls compiled LLVM21 Intrinsic::getAttributes with typed
  placeholders via its exported Itanium C++ ABI. AttributeList/Set/Attribute
  are verified trivial pointer handles; context-interned attribute identity
  compares full capture/range payloads. Every family and overload bit matches
  through attribute index 20 at i8/i32/i64/i129: 60,600 family-width comparisons,
  zero mismatches. This tests schema equality, not valid executable signatures.
  Logs: /tmp/llparse_intrinsic_attributes_oracle{,_i8,_i32,_i129}.log.
- Native tests prove pure-call DCE, conservative answers after weakening,
  restored guarantees after reset, and retention of side effects, barriers and
  nonreturning calls. Other regressions cover unknown names, shared groups,
  incomplete-signature rollback, implicit declarations, return alignment/
  noundef/nonnull, both reader modes and scalar/vector ranges. The bswap source
  now prints without its unused call under DCE and LLVM-verifies:
  /tmp/llparse_intrinsic_attributes_dce.ll. LLVM_OPT/LLVM_LLI were explicitly set.
- All 258 affected tests pass (the 257-test gate plus the final six-test target
  replacing its earlier five-test run). This covers all library units, native
  pipeline/entrypoints, value graph, memory/control queries, constructor
  normalization, intrinsic uses/immargs, call edits, implicit declarations and
  memory/trailing upgrades. Logs: /tmp/llparse_intrinsic_attributes_gate.log and
  /tmp/llparse_intrinsic_attributes_final_target.log. Existing expectations now
  reflect explicit intrinsic defaults, including assume's inaccessible-memory
  write effects, stackmap immediate parameters and umax declaration attributes.
- Exact historical assembler replay remains 407/442; the 35 raw failures were
  already LLVM21-invalid. The CodeGen/Transforms replay is 692/700 versus the
  prior 693: the newly rejected vlsegff-rv32-dead.ll has signatures LLVM21 also
  rejects as incorrect return types. Other failures remain five iXLen templates,
  one version template and obsolete icmp constexpr syntax. Fresh benchmark
  sample (250 files, seed 20261020) passes 250/250. Reports:
  /tmp/llparse_intrinsic_attributes_assembler.{json,log},
  /tmp/llparse_intrinsic_attributes21_corpus_final.{json,log} and
  /tmp/llparse_intrinsic_attributes_bench.{json,log}. These are native verified
  roundtrips, not independent LLVM verification of every successful corpus file.
- Python accepts the minimal original and Rust output but retains the omitted
  attributes on the original; the comparison differs only in the new explicit
  declaration attributes. No new Python bug is claimed:
  /tmp/llparse_intrinsic_attributes_python.log. Both generated-data --check
  commands, formatting/diff checks and library/example/changed-test Clippy with
  denied warnings pass. Clippy: /tmp/llparse_intrinsic_attributes_clippy.log.
- Full LLVM IR coverage, complete intrinsic signatures and general historical
  upgrades remain open; neither schema agreement nor these corpus samples
  establish completion of the overall IR objective.

## Share newly emitted pre/post strength-reduction counters

- Continued final-pass comparison against Python af583f584cd339bab94fe36ddfd19d3b73b85670.
  The 23 inline source programs run without unsupported cases or failures;
  raw comparison remains seven exact matches and sixteen differences. This
  count includes PHI input/equality operand ordering and deliberate stronger
  DCE, as well as substantive remaining counter/formula differences.
- Post-increment reads now use the base recurrence's update instead of always
  creating a separate shifted PHI. Newly emitted pre/post reads share one PHI
  in either query order. Keep canonical shifted expansion when start/step
  cancellation would retain poison dependencies, and when an existing shifted
  source counter avoids allocating another PHI. An intermediate unconditional
  base-reuse change created an extra PHI in the scaled-sum example; the latter
  guard prevents that regression and has a direct execution regression.
- Python's narrow-compare example now uses one wide counter instead of two;
  shadow-counter phase also matches. Those examples now differ only in PHI
  input/equality operand order. The scaled-sum case keeps its original single
  counter with an equivalent phase and fewer updates than Python.
- Added source-free expansion tests with both query orders and 64 modular
  execution checks, shifted-source execution, and the pinned narrow-compare
  source with 64 original/native array-sum comparisons. Existing cancelled-
  poison, nested post-increment, source-chain reuse and rollback tests pass.
- All 57 related expansion/application/selection/chain/congruence/unreachable/
  native-pipeline tests pass, plus the new full-pipeline narrow-compare test.
  LLVM_OPT was explicitly set, so LLVM verification and execution ran. Logs:
  /tmp/llparse_lsr_post_phase_final_gate.log and
  /tmp/llparse_lsr_post_phase_pipeline.log. The 46 pinned candidate functions
  transform and LLVM-verify: /tmp/llparse_lsr_post_phase_corpus.log.
  Comparison: /tmp/llparse_lsr_post_phase_final_comparison.log.
  Library/changed-test Clippy with denied warnings, formatting and diff checks
  pass. Full strength-reduction parity remains incomplete; phase sharing with
  other source counters and remaining final-output choices are next.

## Prefer emitted selected counters over old source phases

- The Python loop-without-preheader case retained an unnecessary source PHI:
  its exit compare was processed before an ordinary call-argument fixup emitted
  the selected shifted counter. Added a recurrence/options cache for emitted
  counters and establish ordinary reads before post reads during application.
  Cache identity ignores only the counter's own phase, preserving outer phases
  and increment positions without relying on changing first-insertion anchors.
  Own-slot source reuse yields when that selected counter is already emitted.
  Root rollback clears emitted handles alongside expression results.
- The example now has two header PHIs (one selected counter plus running sum),
  matching Python modulo incoming-pair order. A pinned fixture and regression
  check that count and 40 original/native executions, including the skip path.
  Existing poison cancellation, flagged own-slot reuse, nested post phases,
  rollback and zero-budget tests remain green.
- All 59 related tests pass with LLVM verification/execution enabled:
  /tmp/llparse_lsr_emitted_counter_gate_retry.log. The first gate stopped at a
  disk-full fixture write, not an optimizer failure. Removed only stale .rcgu.o
  compiler objects older than an hour in our two regenerable target directories
  (983,658 files, about 86 GiB logical size); source, commits, compiled libraries
  and executable outputs were preserved. The retry completed all test targets.
- All 46 pinned functions transform and LLVM-verify:
  /tmp/llparse_lsr_emitted_counter_corpus.log. Raw inline comparison is now
  six exact/seventeen differences/zero failures:
  /tmp/llparse_lsr_emitted_counter_ordered_comparison.log. The extra mismatch
  is independent instruction ordering in exit-test-without-maximum after
  ordinary/post scheduling; formulas and arithmetic are unchanged there.
  Library/changed-test Clippy with denied warnings, formatting and diff checks
  pass. Remaining exact-output differences still need separate classification;
  these results do not establish complete strength-reduction parity.

## Classify narrow ordering differences and retain final-pass artifacts

- Added --classify-operand-order to the final-pass and Python-inline comparison
  drivers. Exact mismatch counts and exit status remain unchanged. The separate
  classifier parses both outputs, sorts whole PHI value/predecessor pairs and
  operands of symmetric integer EQ/NE comparisons, then compares printer output.
  It preserves instruction order/count, flags, predicates, attributes, CFG and
  counter phases. Uses are updated through Python's native set_operand API;
  production Rust transformations are unaffected.
- Added --output-dir for per-case input, expected/canonical/raw Rust output and
  stderr artifacts, plus report.json with counts, reference checkout/revision
  and original function/path. The destination must be empty to avoid mixing
  old artifacts with a new comparison.
- check_lsr_comparison_normalization.py passes eight equivalent permutations
  and six negative graph changes (PHI associations, predicate, opcode, flags,
  instruction order, ordered-compare swapping), checking use indices and
  idempotence after every normalization. Python compilation and diff checks pass.
- Inline comparison: six exact, eight further operand-order-only, nine remaining
  differences; all 23 run without unsupported cases or failures. Artifacts:
  /tmp/llparse-lsr-classified-02; log /tmp/llparse_lsr_classified_02.log.
- Broadened final comparison to all 46 definitions in the 17 pinned candidate
  fixture files: thirteen exact, four further operand-order-only, twenty-nine
  remaining differences; no unsupported cases or failures. Artifacts:
  /tmp/llparse-lsr-candidate-final-01; log
  /tmp/llparse_lsr_candidate_final_comparison.log. These are final-pass results,
  distinct from the already matching candidate/solver oracle inventories.
- Inspection found a concrete remaining gap: the own-slot cheap-source shortcut
  accepts delayed PHIs whose backedge is another PHI, retaining extra counter
  cycles in recurrence_shifted.ll scalar/bounded. Other differences include
  stronger Rust DCE, intrinsic defaults, phase/formula choices and instruction
  ordering; they remain unclassified rather than assumed equivalent.

## Stop treating delayed PHIs as free source counters

- Tightened own-slot cheap-source eligibility for header PHIs: the incoming
  update must reach the same PHI through at most eight Add/Sub/byte-GEP nodes.
  Another PHI on the path is a delay, not a self-updating counter. Previously
  the shortcut accepted every header PHI and could retain multiple counter
  cycles for a one-register selected solution. Genuine flagged counters remain
  available only at their original slots; general expansion keeps its separate
  definedness checks. Analysis continues rejecting poison-recovering lags.
- recurrence_shifted.ll scalar drops from two counters to one; bounded drops
  from three to one. The multiple-backedge example now matches Python exactly.
  Scalar/bounded keep equivalent phase choices relative to Python rather than
  adding work solely to imitate its printed phase.
- Added a finite delayed-counter fixture and 128 wrapping original/native
  execution comparisons under normal and zero search budgets, checking modular
  expected results as well. A separate bounded narrow post-compare regression
  checks one PHI and the expected result nine.
- All 63 related tests pass (application/expansion/selection/chains/congruence/
  unreachable/native pipeline plus poison-lag analysis/execution), followed by
  the bounded narrow regression: 64 tests total. LLVM_OPT was explicitly set.
  Logs: /tmp/llparse_lsr_delayed_counter_gate.log and
  /tmp/llparse_lsr_delayed_counter_bounded.log. Formatting/diff checks and
  library/application Clippy with denied warnings pass.
- Final comparison over 46 functions: fourteen exact, four further operand-
  order-only, twenty-eight remaining differences, zero unsupported/failures.
  All 46 saved raw Rust outputs LLVM-verify. Artifacts:
  /tmp/llparse-lsr-delayed-candidate-final-01; logs:
  /tmp/llparse_lsr_delayed_counter_comparison.log and
  /tmp/llparse_lsr_delayed_counter_verify.log. Inline comparison remains six
  exact/eight further operand-order-only/nine remaining/zero failures:
  /tmp/llparse_lsr_delayed_counter_inline.log. Stronger DCE, intrinsic defaults,
  phase/formula choices and ordering still need investigation; full parity is
  not established.

## Isolate reader normalization in broader final-pass comparisons

- Added optional --rust-roundtrip PATH/llvm_roundtrip to both comparison drivers.
  Python's pass starts from the verified native reader/printer output while
  Rust's pass still reads the original file. The default comparison is unchanged.
  This prevents data-layout spelling, installed intrinsic attributes and legacy
  syntax normalization from obscuring the actual strength-reduction comparison.
  Artifacts keep input.ll and normalized-input.ll, and report.json records the
  normalizer binary, pass binary and forwarded arguments.
- Rebuilt the existing llvm_roundtrip inspector; it verifies parse/reparse and
  stable printing. No production pass/parser changes were needed. Existing
  operand-order classifier positive/negative/use-list/idempotence checks pass.
- Expanded to ~/llparse_bench_state/ll_files/ir: thirty evenly spaced files at
  most 20,000 bytes, up to three definitions each. All 55 function cases run
  without unsupported cases or failures. Starting Python from normalized input
  gives 42 exact matches, three further operand-order-only matches and ten
  remaining differences. All 55 raw Rust outputs independently LLVM-verify.
  Artifacts: /tmp/llparse-lsr-bench-final-02; logs:
  /tmp/llparse_lsr_bench_final_02.log and
  /tmp/llparse_lsr_bench_verify_02.log. Without normalization the same 55 cases
  are all raw mismatches, including unchanged functions differing only in
  data-layout spelling (/tmp/llparse_lsr_bench_final_01.log).
- Normalized-input replay of the 46 candidate functions remains fourteen exact,
  four further operand-order-only and twenty-eight remaining differences, with
  zero unsupported cases/failures: /tmp/llparse_lsr_normalized_candidates.log.
  These new results separate reader behavior from the pass; they do not erase
  raw mismatch counts or establish complete strength-reduction parity.

## Expand enclosing counters through conditional entry predecessors

- Extended the benchmark replay to 100 evenly spaced files of at most 50,000
  bytes, up to two definitions per file. The 151 function cases exposed two
  Rust failures where Python succeeds: gnugo/9_findsavr.ll @findsaver and
  Rodinia_backprop/1_backpropKernel.ll @bpnn_train_kernel. Both reported
  NonCanonicalLoop while expanding a recurrence from an enclosing loop.
  Before-fix report: /tmp/llparse-lsr-bench-final-03 and
  /tmp/llparse_lsr_bench_final_03.log (98 exact, five further operand-order-only,
  46 remaining differences, two Rust failures).
- The selected inner loop is prepared, but enclosing loop headers can have a
  unique outside predecessor that also branches around the loop. Python accepts
  that entry predecessor. Native expansion incorrectly required a dedicated
  preheader, including when checking reusable enclosing source counters.
- Placement now retains both the unique entry predecessor and the stronger
  hoistable preheader. Counter start emission/reuse/congruence use the entry
  predecessor; general invariant hoisting still requires the dedicated
  preheader. Existing value availability, canonical definedness, plain emission,
  latch and transaction checks remain in force. No enclosing CFG split or
  textual transformation was introduced.
- Added a reduced nested-sum fixture with conditional outer entry, flagged/plain
  outer updates, zero/normal search budgets and a loop-skipping branch. The test
  checks unchanged block identities and 128 original/native executions against
  closed-form expected sums. Fresh git-archive checkout with a separate target
  directory fails before the fix with the same NonCanonicalLoop:
  /tmp/llparse_lsr_conditional_entry_before_isolated.log. The shared-target
  attempt was discarded because Cargo reused its current binary; only the
  fresh isolated build is pre-fix evidence.
- All 86 related tests pass with LLVM_OPT set, covering application, chains,
  emitter/expansion, selection, congruence, native pipeline, poison lags,
  invariant fixups/tested invariants and unwind edges. Logs:
  /tmp/llparse_lsr_conditional_entry_gate.log and
  /tmp/llparse_lsr_conditional_entry_placement.log. Library/application/emitter
  Clippy with denied warnings, formatting and diff checks pass.
- Both benchmark failures now transform and LLVM-verify. The complete 151-case
  replay has 98 exact, six further operand-order-only, 47 remaining differences,
  zero unsupported cases/failures. All 151 saved Python outputs and all 151 raw
  Rust outputs independently LLVM-verify:
  /tmp/llparse-lsr-bench-final-04,
  /tmp/llparse_lsr_bench_final_04.log,
  /tmp/llparse_lsr_bench_verify_04.log. These are verification results, not
  execution-equivalence proofs for the benchmark functions.
- Pinned 46-function final comparison remains fourteen exact/four further
  operand-order-only/twenty-eight remaining/zero failures; inline 23-case
  comparison remains six exact/eight further operand-order-only/nine remaining/
  zero failures. Logs: /tmp/llparse_lsr_conditional_entry_candidates.log and
  /tmp/llparse_lsr_conditional_entry_inline.log. Full parity remains unproven.

## Share constant offsets of enclosing counter terms

- Compared scalar integer/pointer PHI counts in the 151-function benchmark
  replay. Spectral-norm eval_A_times_u had nine versus Python's five: expansion
  independently emitted parent counters at offsets zero through four. This is
  an expansion-sharing gap, separate from the deferred detailed target costs.
- Added a native index for counter terms with equal header/type/pointer base,
  exact initial-value terms and exact stride, differing only in initial modular
  constant. When expanding an enclosing term, read a proven available source
  or a newly emitted plain counter plus an integer/byte-GEP offset. Preserve
  actual increment phase and all other phase/position options. Keep the start-
  dependency cancellation guard; never reuse a source with extra poison terms.
  Current-loop selected registers are left to the solver's existing choices.
- Source ordering is deterministic; aliases do not masquerade as emitted PHIs.
  Rollback clears the offset inventory along with discarded emitted handles.
  Adjusted the rollback test to change stride as well as constant, ensuring its
  failed root still emits a counter instead of taking the new sharing path.
- Added 256 kernel execution checks over integer/pointer offsets, wrapping
  values, both phases and captured/new sources. A separate poison regression
  checks distinct initial dependencies. Fresh isolated pre-fix build fails the
  positive test with four PHIs versus one:
  /tmp/llparse_lsr_outer_offsets_before.log. New pipeline fixture combines
  adjacent products of parent/child counter sums; its normal/zero-budget runs
  keep one emitted enclosing counter and pass 64 original/native executions
  plus mathematical expected sums, including loop skipping.
- All 73 related tests pass, followed by the additional whole-pipeline test:
  74 total, with LLVM_OPT explicitly set. Logs:
  /tmp/llparse_lsr_outer_offsets_gate.log and
  /tmp/llparse_lsr_outer_offsets_pipeline.log. Library/changed-test Clippy with
  denied warnings, formatting and diff checks pass.
- Scalar integer/pointer PHI counts (Python / Rust before / Rust after):
  spectral 5/9/5, timestep 24/26/24, dbisect 23/25/24, backprop 36/56/54,
  internet_checksum 13/14/14. Counts identify progress, not equal target costs
  or proof that the remaining differences are harmless. Count report:
  /tmp/llparse_lsr_outer_offsets_counts.log.
- Independently executed original, Python and Rust spectral eval_A_times_u over
  sixteen sizes (-3, 0, 1, 2, 3, 4, 5, 7, 8, 15, 16, 17, 31, 32, 63, 64),
  resetting output buffers each time. All 2,048 bitwise output comparisons
  match (1,024 Python and 1,024 Rust), including untouched output tails.
  Host-neutral extraction retains executable instructions and arithmetic flags
  while omitting module target settings, target-tuning string attributes and
  metadata. Artifacts/log:
  /tmp/llparse_lsr_outer_offsets_spectral_execution.{ll,log}.
- Final benchmark comparison remains 98 exact/six further operand-order-only/
  47 other differences/zero failures. All 151 raw Rust outputs LLVM-verify:
  /tmp/llparse-lsr-outer-offsets-bench-01,
  /tmp/llparse_lsr_outer_offsets_bench.log,
  /tmp/llparse_lsr_outer_offsets_verify.log. Pinned 46-function and inline
  23-case raw counts remain unchanged with no failures:
  /tmp/llparse_lsr_outer_offsets_{candidates,inline}.log.
  Remaining extra counters (especially backprop), formula/phase choices and
  other final-output differences still prevent claiming full parity.

## Share defined invariant initial offsets of enclosing counters

- Investigated the remaining backprop counter excess. Beyond constant phases,
  parent pointer counters began at different loop-invariant symbolic offsets
  but advanced with the same stride and pointer base. Extended the enclosing
  counter index to compare these initial differences in native recurrence
  algebra, retaining exact header/type/base/stride matching.
- Reuse requires the delta DAG to be guaranteed defined and stable. It reuses
  the chain guard for opaque SSA leaves (noundef/frozen/safe plain dependencies)
  and checks constant division/shift safety. Unfrozen potentially undef/poison
  arguments decline. This matters because an original PHI chooses its initial
  value once, while a factored offset can be read on multiple iterations.
  Common unknown terms can cancel to a safe constant delta as before.
- Offsets are projected and scheduled iteratively, with the source recurrence's
  phase/availability checks. Cache algebraic deltas privately and clear them on
  rollback. Pointer base identity/address spaces remain exact; no speculative
  freeze, weakening of old source flags, CFG edit or target cost change was added.
- Added integer/pointer tests under unfrozen, noundef and frozen offsets in both
  pre/post phases: 384 concrete execution checks and structural checks that
  unsafe offsets keep separate counters. A fresh isolated build of 0560cdf7
  fails the defined-offset test with two PHIs versus one:
  /tmp/llparse_lsr_invariant_offsets_before_fixed.log. The first pre-fix attempt
  was discarded after a test-fixture annotation replacement matched a longer
  SSA name; the corrected test changes only function parameter declarations.
- All 75 related tests pass, including the existing poison-dependency guard,
  rollback, deeply nested projection and full-pipeline adjacent products:
  /tmp/llparse_lsr_invariant_offsets_gate.log. The final 16-test expansion replay
  also passes with LLVM_OPT set:
  /tmp/llparse_lsr_invariant_offsets_final_test.log. Changed-test/library Clippy
  with denied warnings and formatting/diff checks pass.
- Backprop scalar integer/pointer PHIs drop from 54 to 40 (Python 36), compared
  with 56 before constant-offset sharing. Remaining counter differences still
  need investigation. The same 151-case benchmark replay completes without
  unsupported cases/failures, at 98 exact/six further operand-order-only/47 other
  differences. All 151 raw Rust outputs LLVM-verify. Artifacts/logs:
  /tmp/llparse-lsr-invariant-offsets-bench-01,
  /tmp/llparse_lsr_invariant_offsets_bench.log,
  /tmp/llparse_lsr_invariant_offsets_verify.log.
- Pinned candidate and inline final-pass counts remain unchanged with no failures:
  /tmp/llparse_lsr_invariant_offsets_{candidates,inline}.log. These are improved
  expansion-sharing results, not completion of overall strength-reduction parity.

## Prove safe constant shifts and unsigned division in chain dependencies

- Chain dependency checks now traverse scalar shl/lshr/ashr with a constant
  count below the bit width and udiv with a nonzero constant divisor. This
  recognizes power-of-two strides lowered to shifts. Replacement arithmetic
  must still have plain properties; original poison promises are retained.
- Added static rejection cases for invalid/variable shifts, zero divisors,
  exact/nuw/nsw flags and unfrozen arguments, including i129 boundaries.
  The full-pipeline shift-stride test executes 64 original/transformed cases
  under normal and zero search budgets. It fails on the previous commit in
  a fresh isolated target: /tmp/llparse_lsr_defined_shift_before.log.
- Final library and chain tests pass (49 + 12), including LLVM verification
  and execution; Clippy with denied warnings and formatting pass. Logs:
  /tmp/llparse_lsr_defined_shift_final_test.log,
  /tmp/llparse_lsr_defined_shift_clippy.log.
- The 151-case comparison remains 98 exact/six operand-order-only/47 other
  differences, with no unsupported cases or failures. All outputs LLVM-verify.
  Artifacts: /tmp/llparse-lsr-defined-shift-bench-01 and
  /tmp/llparse_lsr_defined_shift_{bench,verify}.log.
- Backprop still declines two chains: their head uses flagged multiplications
  not present in later original operands. A speculative stable-versus-defined
  split did not resolve this and was removed. Investigate the earlier head
  dereference as evidence of definedness before later chain links instead.

## Retain chains after an earlier dereference proves their head defined

- Reduced the two backprop declines to reuse of a flagged pointer head. Its
  nuw/nsw multiplication was absent from later original operands, but a load
  had already consumed that head earlier in the same block. The old dependency
  guard did not use this evidence.
- Allow head dependencies only when a direct load/store address use strictly
  precedes the replacement, either in the same block or in a dominating block.
  The head must also be stable: all dependencies trace to noundef arguments,
  frozen values or other stable leaves. Existing flags may make it poison;
  the prior dereference provides the separate non-poison proof on defined
  executions. Do not relax the delta guard or change any source flags.
- Added 14 static cases covering early load/store addresses, late accesses,
  stored pointer values, frozen addresses, dominating/sibling blocks, each
  with a noundef versus potentially undef base. Existing poisoned-head and
  unfrozen-stride rejection/rollback tests still pass.
- Added an eight-lane two-pointer-family regression reduced from backprop.
  It retains one chain and executes 32 comparisons under full/zero budgets,
  checking original/native results against independently computed checksums.
  The isolated fresh pre-fix build fails with zero chains versus one:
  /tmp/llparse_lsr_consumed_head_before.log. All 127 related library/integration
  tests pass: /tmp/llparse_lsr_consumed_head_gate.log. Clippy with denied warnings,
  formatting and diff checks pass.
- Backprop now retains both previously declined chains, with zero declines;
  scalar integer/pointer PHIs fall from 40 to 38 (Python 36). The remaining two
  are in the later unrolled inner loops, where selected formula/initial-phase
  choices still differ. Full strength-reduction parity remains unfinished.
- The 151-case replay remains 98 exact/six operand-order-only/47 other
  differences, with no failures or unsupported inputs. All raw outputs
  LLVM-verify. Pinned 46-case and inline 23-case comparison counts remain
  unchanged with no failures. Artifacts/logs:
  /tmp/llparse-lsr-consumed-head-{bench,candidates,inline}-01,
  /tmp/llparse_lsr_consumed_head_{bench,verify,candidates,inline}.log.

## Identify the remaining backprop search-budget difference

- Compared Python on_plan output and native selected formulas on a consistently
  named backprop input. The two remaining extra counters are in the unrolled
  b25/b31 inner loops. Both default native searches hit the 100,000-state cap.
- A diagnostic-only 1,000,000-state budget completes both searches after
  308,279 states each, under the unchanged provisional cost model. The result
  has 36 scalar integer/pointer PHIs, matching Python's count, and LLVM-verifies.
  The default result remains 38. This is evidence of a bounded-search gap,
  not proof that all final-output differences are target costs or equivalent.
- No default budget, cost model, candidate order or pipeline behavior was
  changed. Temporary diagnostic source edits were restored, and the protocol
  example binary was rebuilt from the committed source. Artifacts:
  /tmp/llparse_backprop_named_input.ll,
  /tmp/llparse_lsr_backprop_{formula_diagnostic,python_plans_named}.log,
  /tmp/llparse_lsr_backprop_million_states.{ll,log}.
- Broadened the live comparison to 300 evenly spaced benchmark files up to
  100,000 bytes, two functions each. A gnugo/suicide case eventually completes
  after a long native analysis; a live process sample attributes the time to
  describe_iterative/opaque_read during counter-user discovery. Current code
  deliberately avoids caching results while PHIs are active, which is a likely
  source of repeated work. Preserve cycle/query-order safety when investigating
  provisional caching. Sample: /tmp/llparse_suicide_sample.txt. The expanded
  corpus totals are recorded below.

## Broader 300-file corpus comparison

- Completed 486 per-function cases from 300 evenly spaced benchmark files up
  to 100,000 bytes, selecting up to two functions per file. Native reader
  normalization remains explicit and both original/normalized inputs are saved.
- Results: 327 exact matches, 17 additional operand-order-only differences,
  142 other differences, no unsupported cases and no Rust/Python failures.
  Independently LLVM-verified all 486 raw Rust outputs and all 486 Python
  outputs: 972 verifications, zero failures.
- Artifacts: /tmp/llparse-lsr-broader-300-01/report.json,
  /tmp/llparse_lsr_broader_300.log,
  /tmp/llparse_lsr_broader_300_verify.log. Reference remains af583f584cd339ba.
  The broader run proves wider successful coverage, not full behavioral or
  optimization parity. Continue with recurrence-analysis repeated work,
  bounded-search efficiency and classification of remaining output differences.

## Cache recurrence descriptions within provisional PHI scopes

- The gnugo/suicide process sample showed repeated traversal of shared DAGs
  while PHIs were active. Keep an evaluation-local provisional cache, journal
  additions at each PHI entry, and discard its child descriptions when that PHI
  resolves. Only the completed PHI description survives in its enclosing scope.
  Persistent caching and opaque cycle boundaries remain separate.
- A 48-level shared backedge DAG would otherwise expand 2^48 paths. Its test
  checks the +1 recurrence and the full doubled expression in both query orders;
  it also catches stale provisional descriptions escaping to subsequent queries.
- All 158 related library/recurrence/pipeline tests pass, including Python
  algebra expectations, extended query orders, range proofs, poison lags and
  chain rollback. Clippy with denied warnings, formatting and diff checks pass.
  Logs: /tmp/llparse_lsr_provisional_{gate,clippy,fmt}.log.
- gnugo/suicide completes in 0.566 seconds in the debug build, compared with the
  previously sampled run still executing after 85 seconds. Its output is
  byte-identical. Replaying every Rust case in the broader 486-case corpus
  produces byte-identical output for all 486, with no failures, in 140 seconds.
  Thus the earlier Python comparison counts and independent verifier evidence
  remain applicable. Artifacts: /tmp/llparse_lsr_provisional_suicide_timing.log,
  /tmp/llparse_lsr_provisional_replay.log,
  /tmp/llparse-lsr-provisional-replay-01/report.json.

## Find shared-counter solutions before the existing search cap

- Add an admissible bound on the remaining selected-formula cost, retaining the
  provisional target weights, formula order and default 100,000-state budget.
  Split each register cost among all uses that can reference it; take each
  remaining use's minimum discounted cost per component, sum, then round up
  because actual costs are integers. Shares round down first. Repeated register
  occurrences count once. Negative weights disable the bound; large values
  saturate without overflowing. Prune only branches unable to improve the best
  complete solution. Preserve the reference root-register visited boundary.
- Exhaustively check the bound against every completion of generated small
  shared/repeated-register problems, for every suffix and present-register set.
  Check all eight components, large weights and negative-weight rejection.
  Capture the actual backprop solver problem independently of IR emission.
  Default-budget and completed searches now select the same two-counter
  solution; the pre-fix isolated build fails this regression:
  /tmp/llparse_lsr_search_bounds_before.log.
- The real backprop result now has 36 scalar integer/pointer PHIs at the unchanged
  default budget, matching Python's count. Its two affected searches still
  honestly report LimitReached, but find the better solution before the cap.
  Detailed x86 cost modeling remains deferred; no runtime-performance parity
  is claimed from equal counter counts.
- All 110 related library/pipeline tests pass (final 53 library tests plus the
  57 integration checks), as does Clippy for the library and all tests with
  denied warnings. Logs: /tmp/llparse_lsr_search_bounds_{gate,final_lib,clippy_tests}.log.
- The 486-function replay remains 327 exact/17 operand-order-only/142 other
  differences with no failures; all raw outputs LLVM-verify. Five outputs change:
  dec_viterbi_F retains 41 scalar PHIs; init drops 3 to 2; compress 36 to 35;
  Jacobi 50 to 49; and main in the Rodinia backprop benchmark 4 to 3. Final
  instruction counts can increase even when this provisional objective improves.
  The counter inventory is /tmp/llparse_lsr_search_bounds_counter_changes.log.
- Original 151-case replay remains 98 exact/six operand-order-only/47 other
  differences, zero failures; all raw outputs LLVM-verify. Pinned 46-case and
  inline 23-case counts remain unchanged with no failures. Artifacts/logs:
  /tmp/llparse-lsr-search-bounds-{bench,151,candidates,inline}-01,
  /tmp/llparse_lsr_search_bounds_{bench,151,verify,151_verify,candidates,inline}.log.
  Remaining final-output differences still need classification; parity is not
  established by these counter improvements or verifier results alone.

## Classify and execute the remaining Python inline differences

- Reviewed all nine inline mismatches beyond operand ordering. They involve
  equivalent counter phases/origins, pure instruction placement, stronger dead
  code removal, and one extra Rust address calculation. Record the individual
  algebra and limits in doc/strength_reduction_differences.md. Raw comparison
  counts remain six exact/eight operand-order-only/nine other differences.
- Added scripts/check_lsr_inline_differences.py, consuming a saved fresh inline
  comparison. It executes original, Python and Rust programs together against
  independent expected returns, callback hashes, and full memory checks.
  Includes 64-bit list layout, allocation sentinel initialization, all untouched
  buffer/list fields, exhaustive i8 equality inputs, and poison confined to
  dead arithmetic. Nonterminating and undefined executions are not run.
- All nine generated modules LLVM-verify and pass 1,107 function calls over
  369 scenarios. Three verified negative controls reject a wrong return,
  discarded callback argument and extra store. Reports retain the reference
  revision and source digests. Ruff formatting/checking pass.
  Artifacts: /tmp/llparse-lsr-inline-execution-03,
  /tmp/llparse_lsr_inline_execution_03.log.
- This explains the small inline cases without claiming full corpus parity.
  The broader 142 non-order differences remain to be classified.

## Isolate the largest remaining extra-counter case

- Inventoried all 159 broader raw mismatches: 18 have more scalar integer/
  pointer PHIs in Rust, five fewer and 136 equal. The 17 order-only cases
  are included in the equal count; among the other 142, 119 have equal counts.
  This is triage, not a semantic classification of all 142.
- All eight extra compress PHIs are in one unrolled header (ten versus Python
  two). Native selection completes, without declined chains. The first plan
  shares one step-nine recurrence, but edge preparation triggers replanning;
  newly split outside-loop edge blocks make formerly Basic PHI uses eligible
  for Special formulas. The second plan then selects ten recurrences.
- Diagnostic-only suppression of Basic-to-Special promotion yields 26 scalar
  PHIs overall versus the normal 35 and Python's 27, with one in that header.
  LLVM verifies it. This isolates the source of the excess without proving the
  altered whole compressor equivalent or removing Special from production.
- Restored all temporary source edits and rebuilt the protocol example binary.
  The normal binary remains unchanged. Next investigate preservation of the
  original PHI-edge planning context across automatic splitting, with reduced
  multiple-exit execution tests. Details/artifacts are recorded in
  doc/strength_reduction_differences.md.

## Preserve original PHI-edge planning context across preparation

- Automatic PHI-edge splitting had made original in-loop fixups look outside
  the loop on reanalysis, enabling Basic-to-Special promotion and changing
  the selected register pool. Track the new forwarding blocks' in-loop origins
  in the current materialization context and preserve that profitability
  annotation across retries. Keep CFG-based dominance, expression analyses,
  placement and operand checks fresh. Existing outside-loop blocks retain
  their ordinary eligibility; no target cost weights or budgets change.
- Propagate origins through newly created forwarding chains, including the
  specialized unwind splitter. Preserve this context if chains are declined
  and the ordinary solution is rebuilt. The driver retains its existing
  reporting and persistent preparation behavior.
- Reduced compressor regression: a nine-lane loop with ten exits now has one
  header counter instead of ten under the normal budget. Execute 456 original/
  native comparisons with independent expectations across standalone/full
  pipeline and normal/zero budgets, covering all exit lanes, the final latch
  exit and wrapping i32 input additions. The isolated ce02f99d build fails with
  ten PHIs versus one: /tmp/llparse_lsr_edge_context_before.log. A separate
  test verifies that independently prepared outside-loop uses still admit
  Special formulas.
- All 148 related tests pass, including ordinary/unwind edges, poison guards,
  chain fallback and pipeline execution. Clippy for library/all tests with
  denied warnings and formatting/diff checks pass. Final strengthened regression
  also requires actual slot rewrites, avoiding a no-solution false positive:
  /tmp/llparse_lsr_edge_context_{gate,clippy,final_test}.log.
- Compressor scalar PHIs drop 35 to 26 (Python 27); the affected header drops
  ten to one (Python two). Instructions rise 544 to 562 (Python 569), so no
  runtime performance claim follows. The broader 486-case replay retains raw
  counts 327 exact/17 operand-order-only/142 other differences, no failures;
  all raw outputs LLVM-verify. Only compress changes versus the prior run.
  Original 151-case replay retains 98/six/47 with no failures and verifies;
  pinned 46-case and inline 23-case counts remain unchanged. The fresh inline
  checker still passes 1,107 calls and rejects three negative controls.
  Artifacts/logs: /tmp/llparse-lsr-edge-context-{bench,151,candidates,inline}-01,
  /tmp/llparse-lsr-edge-context-inline-execution-01,
  /tmp/llparse_lsr_edge_context_{bench,verify,151,151_verify,candidates,inline}.log.
- Largest remaining extra-PHI case is Jacobi, 49 versus 44. Its extras occur
  in two enclosing headers and one inner header; inventory:
  /tmp/llparse_lsr_jacobi_loop_inventory.log. Full parity remains unfinished.

## Clean up congruent counters in affected enclosing loops

- Jacobi's extra counters included exact duplicates created in parent headers
  while expanding inner-loop expressions. Per-loop cleanup visited only the
  selected innermost header. A read-only probe with the existing cleanup found
  five mergeable outermost PHIs and four in the next enclosing header.
- After general formula application, run that same phase/poison-safe cleanup on
  strict ancestors of applied inner solutions, ordered outermost first. Rebuild
  analyses for each header and run DCE after the sweep. Leave the pattern-only
  subpipeline unchanged and skip unrelated parents of no-use inner loops.
- Extend LsrPipelineReport with enclosing_congruent_ivs (header/count pairs)
  and enclosing_removed_instructions. Include them in changed(), retaining the
  meaning and count of innermost stage entries. No target costs, solver budget,
  recurrence algebra, or congruence/definedness proof was weakened or extended.
- Two-/three-level regressions execute 178 original/native comparisons with
  independent expected sums under normal/zero budgets. Check ancestor order,
  cleanup reports, original flagged updates, actual DCE and no-use no-ops.
  The isolated 4bc72c01 build fails the old-compatible counter regression with
  four parent PHIs versus a maximum of three:
  /tmp/llparse_lsr_parent_cleanup_before.log.
- All 144 related tests pass, including nested poison-recovery execution,
  nonintegral-pointer conservatism, phi/unwind preparation and native pipeline
  reports. Clippy with denied warnings for library/all tests and formatting/
  diff checks pass: /tmp/llparse_lsr_parent_cleanup_{gate,clippy,fmt}.log.
- Jacobi drops from 49 to 40 scalar PHIs (Python 44), with nine parent merges,
  five plus four, and 29 final DCE removals. The broader 486-case replay also
  reduces fasta main 30->28 (Python 30), sgesl 60->58 (Python 58), and
  Crystal_Cholesky 60->59 (Python 65). All 486 raw outputs LLVM-verify. Raw
  comparison counts remain 327 exact/17 order-only/142 other differences.
- Original 151-case replay verifies every output and retains 98/six/47 raw
  counts; fasta and deliver change (deliver 22->21 PHIs, Python 24). Pinned
  46-function and inline 23-case counts are unchanged, with no failures.
  The inline checker still passes 1,107 calls and rejects three negative
  controls. Restored and rebuilt the diagnostic example after its temporary
  DCE probe. Artifacts: /tmp/llparse-lsr-parent-cleanup-{bench,151,candidates,inline}-01,
  /tmp/llparse-lsr-parent-cleanup-inline-execution-01,
  /tmp/llparse_lsr_parent_cleanup_{bench,verify,151,151_verify,inventory,inline}.log.
- The broader mismatch inventory now has 15 cases with more scalar PHIs in
  Rust, eight fewer and 136 equal. Largest remaining excesses are two each
  in G_do_miller, bmha_init and genG__align11. Full parity remains unfinished;
  these counts do not prove general equivalence or runtime performance.


## 2026-10-18 — Share casts and cancel inverse offsets during LSR expansion

- Cancel only plain inverse Add/Sub constant offsets modulo scalar width.
  Share exact dominating plain casts through native use lists, choosing by
  function layout. Insert new casts at the first legal selected-block point
  when their source is available, supporting reversed request order without
  moving existing instructions. Preserve poison, nonintegral pointer, EH,
  cross-function ownership and rollback guards.
- bmha_init drops nine to seven scalar PHIs, matching Python; these were two
  redundant exit merges rather than loop counters. Added a reduced fixture
  with 40 original/native/expected executions checking callback traces under
  normal/zero budgets. The isolated previous commit fails (three casts vs one).
  Unit tests cover wide modular cancellation and cast safety. All 84 related
  tests, Clippy and formatting pass.
- Fresh broad486 and original151 replays have no pass failures and all raw
  outputs LLVM-verify. Counts become 326/16/144 and 98/5/48. Pinned46 becomes
  13/4/29; inline23 stays 6/8/9. Inspected losses of raw textual matches are
  independent cast placement or plain inverse-offset cancellation; details
  and artifact paths are in doc/strength_reduction_differences.md. All 1,107
  inline calls and three negative controls pass. No new Python bug found.
- Fourteen broader mismatches still have more scalar PHIs, eight fewer and
  138 equal. Full parity and whole-program bmha_init execution remain unproven;
  target cost modeling stays deferred.


## 2026-10-18 — Admit safe emitted shifts in congruent-counter provenance

- Diagnose pcmp's extra counter: power-of-two expansion emits plain Shl, but
  the reuse proof rejected every shift. Admit only plain scalar Shl by folded
  in-range constant, reusing the existing chain-definedness guard. Preserve
  operand dependency traversal, poison promises and opaque/cancelled guards.
  Costs, formula order and search settings are unchanged.
- A reduced regression fails before the fix (zero merges vs one). Start/step
  regressions execute 350 original/native/expected cases across wrapping
  updates, and reject eight flagged/dynamic/out-of-range variants. A reduced
  pcmp fixture adds 48 memory-loop executions under normal/zero budgets;
  normal search uses two PHIs, zero-budget fallback may use three. All 111
  related tests and Clippy pass; formatting and diff checks pass.
- Broad486 replay has no failures and every raw output LLVM-verifies. pcmp
  drops five to four scalar PHIs, TC 13->12 and RTC 15->14, matching Python;
  Jacobi drops 40->39 (Python 44). Crystal_Cholesky swaps two generated
  counter names and their references, preserving recurrences and counts; no
  other function changes. Raw counts remain
  326/16/144. Inline counts stay 6/8/9; all 1,107 execution calls and three
  negative controls pass. Artifacts and proof limits are recorded in
  doc/strength_reduction_differences.md.
- Remaining broader mismatch inventory: eleven cases with more scalar PHIs,
  eight fewer and 141 equal. No new Python correctness bug; full parity is
  unfinished and detailed cost modeling remains deferred.


## 2026-10-18 — Execute and classify the actual corpus checksum difference

- Investigate the remaining eleven extra-PHI functions. internet_checksum's
  extra recurrence is the original scalar residual plus two; its final
  expression subtracts four, agreeing with the original residual minus two.
  Its vector trip setup truncates a quotient to i28, which is lossless on
  positive i32 input lengths. Record the algebra and remaining quality gap.
- Add scripts/check_lsr_checksum_difference.py, consuming saved comparison
  outputs and the actual three function definitions. Keep instruction promises;
  remove only reviewed TBAA/loop hints and target groups in the test program.
  Check against an independent u64-wrapping checksum oracle, rather than only
  comparing transformed versions to each other.
- Pass 2,070 original/Python/Rust calls across 690 scenarios, six data patterns,
  negative lengths, every length 0..96 and vector/odd/even boundaries through
  2,048 bytes. Reject LLVM-valid wrong-return and lost-complement mutants.
  Ruff lint/format and diff checks pass. Artifacts:
  /tmp/llparse-lsr-checksum-execution-02 and
  /tmp/llparse_lsr_checksum_execution.log. Source hashes/revision are recorded.
- Six independent Crystal_Cholesky reruns produce identical bytes; the prior
  name swap does not reproduce as process nondeterminism. No production IR
  change or new Python bug this chunk. All eleven extra-PHI quality items
  remain; full parity is unfinished.


## 2026-10-18 — Avoid duplicate counters for private phase changes

- Trace checksum's extra scalar PHI to materialization of a full formula equal
  to its own cheap source update, with a phase offset hiding the equality from
  register-only source reuse. Check full normalized formulas and types, then
  retain source operands only when every selected register consumer is a cheap
  read of the same physical PHI. Distinct counters, expensive consumers and
  already emitted registers retain normal sharing. Exclude scaled/global and
  IcmpZero formulas; preserve all source promises and target cost settings.
- Reduced scalar-tail regression fails before the fix (two PHIs vs one).
  Integer/pointer tests execute 288 original/native/expected pairs covering
  normal/zero budgets, nsw retention, scan addresses and sharing guards. All
  114 related tests and Clippy pass; formatting/diff checks pass.
- Broad486: no failures and all raw outputs LLVM-verify. G_do_miller 23->21,
  TreeCCParse 84->83, checksum 14->13 and list_print_n 4->3 match Python;
  sgesl 58->54 is below Python's 58. Fifteen functions change. Raw comparison
  counts become 326 exact/15 order-only/145 other. The new non-order-only
  alabel difference removes redundant pointer phase arithmetic; inspected and
  documented alongside the pointer execution regression.
- Actual checksum checker passes all 2,070 calls/two negative controls; inline
  stays 6/8/9 with 1,107 calls/three negative controls. Artifacts and exact
  proof limits are in doc/strength_reduction_differences.md. Seven broader
  extra-PHI cases remain, nine have fewer and 144 equal among raw mismatches.
  No new Python bug; full parity remains unfinished. Detailed costs stay TODO.


## 2026-10-18 — Reuse equal-phase PHIs for otherwise redundant increments

- Diagnose simulator main's excess IV: its original increment equals the
  emitted address PHI, but cleanup previously compared only matching current
  PHIs and their increments. Reanalyze after normal congruence cleanup and
  match direct updates against canonical-safe already-live PHIs. Require
  integral address domains, identical types, dominance, and an original PHI
  with no other live ordinary user. Use verified operand replacement; emit
  no instructions or CFG changes. Report through merged_increments.
- The initial broad prototype revived delayed counter chains; existing tests
  caught it. Source liveness and increment-only target guards prevent that.
  A reduced positive regression fails before the fix; 183 new execution pairs
  check signed boundaries, lookahead addresses, return values, callback hashes
  and counts under normal/zero budgets. Six negative variants cover stronger
  promises, wrong phase/stride and canceled initial/step dependencies. All 117
  related tests, Clippy, formatting and diff checks pass.
- Fresh broad486 replay changes only simulator main (eight to seven scalar
  PHIs, matching Python). No failures; every raw output LLVM-verifies. Raw
  counts remain 326/15/145. Actual checksum still passes 2,070 calls and two
  controls; inline remains 6/8/9 with 1,107 calls and three controls. Artifact
  paths and proof limits are in doc/strength_reduction_differences.md.
- Six broader functions retain extra scalar PHIs, nine have fewer and 145
  equal among the 160 raw mismatches. No new Python bug. Full parity and
  remaining difference classification are unfinished; detailed costs stay TODO.


## 2026-10-18 — Reuse guarded stable enclosing counters

- Reuse an enclosing current-value recurrence after a consuming comparison
  branch when its choices are stable, its source is available, and the guard
  strictly dominates the insertion point. Preserve that insertion point while
  considering guarded sources; reject post-increment phase substitutions.
  Reuse the existing dependency analysis and native operand graph.
- Add a failing-before nested-loop fixture, 140 original/native/expected
  execution comparisons with callback counts, four unsafe-source/guard
  negatives, and cache-order/current-versus-post regression checks. Preserve
  the original flagged update and use its actual value as the offset source.
  All 142 focused tests pass; the final identity assertion also passes.
  Clippy, formatting and diff checks pass.
- Fresh 486-case replay has no failures and every raw output LLVM-verifies.
  Four functions change: sgesl scalar PHIs 54->53 (Python 58),
  Crystal_Cholesky 59->57 (Python 65), nodeListPrettyPrint 5->4 (Python 4),
  and Jacobi instruction output changes with 39 PHIs unchanged (Python 44).
  Raw comparison stays 326 exact/15 order-only/145 other; five functions
  retain extra scalar PHIs. Counts are triage, not semantic proof.
- Inline execution passes 1,107 calls/three controls; actual checksum execution
  passes 2,070 calls/two controls. No new Python bug. Full parity remains
  unproven. At the user's request, finish this patch and pause parity work
  before discussing structure and iteration speed.


## 2026-10-18 — Bound source reuse decisions and shorten refactor iteration

- Move request-dependent source reuse into scheduler/sources.rs. Exact reads
  and offset candidates share plain-counter phase/availability checks; exact
  reads retain their unavailable-update reconstruction behavior. Guarded-source
  placement checks live beside them. Name captured guarded witnesses instead
  of storing value/guard tuples. Keep source preference and emitted output.
- Add scripts/check_lsr_replay.py: replay saved inputs and Rust arguments,
  compare raw output bytes, optionally LLVM-verify, select cases/functions,
  run bounded parallel jobs, and retain diagnostics in a fresh directory.
  No Python llparse pass or canonicalization runs. Five tool tests cover saved
  inputs, selection, changed output, process/verifier failure and preflight.
- All 142 relevant Rust tests, Clippy, formatting, Ruff and diff checks pass.
  Fresh saved-output replay completes 486 cases in 49.094 seconds (four jobs):
  every output is byte-identical and LLVM-verifies. Artifacts:
  /tmp/llparse-lsr-structure-replay-01/report.json and
  /tmp/llparse_structure_{tests,build,clippy,replay}.log.
- Add doc/strength_reduction_development.md with a concise completion matrix,
  source-reuse responsibilities, staged validation commands and a bounded next
  queue. Further difference classification and runtime profiling remain open;
  this refactor does not advance or claim Python parity. Parity work stays
  paused while addressing structure/iteration at the user's request.


## 2026-10-18 — Resume parity with explicit groups and a case ledger

- Write doc/strength_reduction_parity_plan.md with correctness/support,
  missing-transform, formula, cleanup and deferred-cost groups, an ordered
  work sequence and a completion gate. Preserve unclassified cases explicitly.
- Generate doc/strength_reduction_cases.json for all 160 raw differences from
  the saved 486-case comparison (Python af583f58, Rust output unchanged through
  549b8446). Record input identity, output hashes, graph inventories and review
  state. Triage: 15 operand-order-only, 15 promise-only, five counter excesses,
  nine counter reductions, 11 equal inventories, 105 other formula/cleanup.
- Add graph-based scripts/classify_lsr_differences.py and 14 boundary checks.
  Promise removal is diagnostic only; changed flags/associations/constants/live
  uses remain open. Raw counts remain 326/15/145; no parity claim or production
  behavior change. Begin reviewing recurring families before new transforms.


## 2026-10-18 — Account for placement and the gnugo counter difference

- Add a conservative graph-bijection check for block-local movement of total
  pure integer/cast/GEP instructions. Preserve block/PHI/opaque-instruction
  sequences and verify all properties and operand edges in a final full-module
  comparison. Memory, calls, division, freeze and terminators stay anchored.
  Account for five broad cases; four equivalent graph tests and 11 unsafe/
  distinct mutation guards pass, alongside 14 triage boundary checks.
- Review gnugo main's excess PHI: it accompanies a countdown and shared pointer
  recurrence, with 17 fewer GEPs. Prove the p+19*t+k address identity and both
  19-row termination conditions. Extract the actual original/Python/Rust loops
  using their graphs; all 1,083 callback address/order events and board contents
  agree. Omitted-read and shifted-address negative controls are LLVM-valid and
  fail the oracle. Outside-loop graphs agree after the reviewed abstraction;
  a separate outside-store mutation is detected. This is not whole-program
  gnugo execution and introduces no production behavior change.
- Record evidence and dispositions in the case ledger and parity plan. Twenty
  raw differences are structurally accounted for, one has scoped execution and
  a remainder check, and 139 remain open. Raw comparisons remain 326/15/145.
  Ruff and diff checks pass. No new Python bug; detailed costs remain deferred.
  Artifacts: /tmp/llparse-lsr-gnugo-parity-execution-05/report.json and
  /tmp/llparse_lsr_parity_inventory_placement.log.


## 2026-10-18 — Account for all 15 promise-only cases

- Add a native source-identity audit and saved-output reviewer. All 21 differing
  adds retain their original properties, operands, recursive dependency graph
  and use sites. Permit only empty forwarding blocks in PHI origins and
  eq/ne operand swaps on the same user. One netbench-url comparison swaps its
  inputs; two ack variants move updates from a header to a latch.
- Every audited pass output canonicalizes exactly to the saved baseline; full
  Python/Rust graphs differ only in retained input overflow promises and the
  previously established operand ordering. Keep production flags. This is
  scoped evidence for preservation of original promises, not arbitrary-input
  equivalence of the entire pass. No Python bug or production fix is needed.
- Seven native audit tests, 14 triage checks and three new review-scope controls
  pass; Clippy, Ruff and formatting pass. Record all per-instruction evidence in
  the ledger. Remaining open cases fall 139->124; raw counts stay 326/15/145.
  Next: six equal-inventory cases, then recurring formula/cleanup causes.
  Artifacts: /tmp/llparse-lsr-promise-review-03/report.json and
  /tmp/llparse_promise_provenance_{build,tests,clippy}.log.


## 2026-10-18 — Account for three block/PHI layout differences

- Add optional CFG-directed layout matching to the existing graph checker.
  Pair reachable blocks by entry and ordered successors, and PHIs by result
  type, then require the complete mapped graph to match. Keep ambiguous
  equal-type ordering conservative and reject unreachable-region matching.
- Account for pmul's block layout and getopt/gen_crc_table's PHI/pure placement.
  Three layout positives and five association/property/effect mutations pass,
  along with the existing four placement positives, 11 negatives and 17 triage/
  promise-scope checks. Ruff and diff checks pass; no production code changes.
- Remaining equal-inventory leads: summarize combines placement and promises,
  emptyTT reassociates byte GEPs, find_byte_order changes pointer phase. Keep
  those open. Ledger now has 121 open cases; raw counts remain 326/15/145.
  Selected six-case review: /tmp/llparse_lsr_layout_review.json. No broad replay
  is needed for this diagnostic-only change.


## 2026-10-18 — Finish the three equal-inventory reviews

- Account for summarize's combined placement/promise difference through the
  existing graph bijection and native source audit. Preserve original Rust
  instruction positions during pairing. Add three controls for paired promise
  location, changed computations and outside-function promise changes.
- Account for six emptyTT byte-GEP commutations and two find_byte_order pointer
  phase adjustments with tightly scoped graph projections. Preserve flags and
  effects; restrict pointer widths, incoming phases and every affected use.
  Complete module graphs match after the reviewed projections. Two positive
  and 13 projection boundary checks pass, with existing graph/scope tests.
- Actual emptyTT functions pass nine full-table/guard/counter checks; actual
  find_byte_order functions pass 2,268 calls over 756 scenarios including
  aliases and sentinel/boundary cases. Four LLVM-valid omitted-store/address
  mutants are rejected. Ruff and diff checks pass. Artifacts:
  /tmp/llparse-lsr-mixed-promise-review-01/report.json and
  /tmp/llparse-lsr-pointer-review-01/report.json.
- Remaining open cases fall 121->118: four counter excesses, nine reductions,
  105 other formula/cleanup differences. Raw counts stay 326/15/145. Production
  output is unchanged; no new Python bug. Next group the larger family by cause.

## 2026-10-18 — Group formula differences; account for fifteen cleanup cases

- Classify all 105 formula/cleanup cases from saved, hash-checked outputs.
  Account for ten dead-pure cases, four exact stable-reuse cases and ReadDict's
  empty forwarding blocks through guarded projections and complete graph
  matching. Preserve effects, promises, freeze/undef choices and PHI edges.
- Add focused projection guards and reciprocal use/parent checks. All thirty
  projected modules LLVM-verify; existing placement/layout and triage/scope
  checks pass, with Ruff and diff checks. No production code changes or broad
  pass replay. Verified report: /tmp/llparse_lsr_formula_families_verified_02.json;
  graph witnesses: /tmp/llparse-lsr-cleanup-review-02/.
- Remaining 90 formula cases split into eight investigation families; preserve
  four counter excesses and nine reductions separately. Overall open reviews
  fall 118->103. Next review five counter negations and every affected use/exit.
  Raw counts remain 326/15/145; no new Python bug was established.

## 2026-10-18 — Review the five negated-countdown cases

- Account for eight plain modular counters through a guarded sign projection
  and complete module graph matching. Counter reads are restricted to updates
  and zero tests, with no live-outs. All ten projected modules LLVM-verify.
- Audit two retained original overflow promises by native identity and prove
  lists1's nonnegative extension from its constant/signed-max inputs. Boundary
  tests reject changed phases/effects, escaping counters, flags, unsupported
  ranges and incomplete provenance. Native outputs still match the baseline.
- Pass 15,360 reduced calls over every i8 start and bounded early/wrapping exits;
  execute the actual C random computation for 423 original/Python/Rust calls
  against an independent oracle. All five LLVM-valid negative controls fail.
  Existing graph/triage/cleanup checks and Ruff/diff checks pass.
- Open reviews fall 103->98. Sign/setup target costs remain deferred; no
  production code changes, broad pass replay or new Python bug. Reports:
  /tmp/llparse-lsr-counter-negation-review-04/report.json and
  /tmp/llparse-lsr-counter-execution-05/report.json. Next: four counter excesses.

## 2026-10-18 — Fix dbisect's redundant current counter

- Investigate four extra-counter leads. Find a missing reverse phase reuse:
  a current PHI can read an available live counter increment. Require literal
  integer steps, canonical source definedness and dominance of every use;
  rebuild proofs after each edit. Recheck after retired source/LCSSA uses and
  late placement no longer block the earlier check. Move no instructions.
- Failing-before cleanup and nested-pipeline regressions now pass. Ten rejection
  cases preserve promises, poison dependencies, phase, early reads and source
  liveness. Pass 16,384 reduced original/Rust calls and 1,125 nested
  original/Python/Rust calls against independent expectations.
- dbisect loses one PHI and two adds; both outputs have 23 scalar PHIs. Keep
  its other formulas open. The other three extra-counter cases retain distinct
  address/exit/destination roles and remain open. Frozen reduced Python output
  documents its different enclosing-counter choice.
- Fresh pinned Python is unchanged for all four leads. All 486 Rust replay
  outputs LLVM-verify; only dbisect changes, in 48.081 seconds. Raw counts stay
  326/15/145. Ninety relevant Nix tests, Clippy, fmt and diff checks pass.
  Reports: /tmp/llparse-lsr-current-increment-replay-01/report.json and
  /tmp/llparse-lsr-extra-counter-review-02/report.json. Open reviews remain 98;
  no new Python bug. Next review the three cast-width/reuse cases.

## 2026-10-18 — Review cast reuse and separate pointer-phase differences

- Account for runTestbench's two repeated sign extensions using exact stable
  casts from a dominating block. Preserve types, flags, operand identity and
  attachment boundaries; move no instruction. Complete module graphs match
  after the existing dead-pure/forwarder cleanup. Both LLVM-verify.
- Add definedness, opcode/flag/metadata, sibling-block, reciprocal-use and
  idempotence checks. The saved 105-case cleanup review accounts for sixteen
  cases under these projections; all thirty-two witnesses LLVM-verify. Ruff
  and diff checks pass. Production code is unchanged from 3a429368.
- showboard and new_Array2D_double also change pointer origin/read phase; move
  them to that family and keep them open. Open reviews fall 98->97; raw counts
  remain 326/15/145. Report: /tmp/llparse_lsr_dominating_cast_review.json;
  witnesses: /tmp/llparse-lsr-dominating-cast-review-01/. No new Python bug.
  Next review the two newly identified pointer cases.

## 2026-10-19 — Account for two pointer-phase follow-ups

- Account for showboard's three scalar address origins, global-base offsets,
  final pointer origin and fixed-trip exit predicates (3/5/5 iterations).
  Prove the first exit modulo each width, candidate update definedness and
  periods; preserve display counters, effects and all flags. Account for
  new_Array2D_double's private -8 initialization offset moving to its load.
  Complete module graphs match; all four projections LLVM-verify.
- Actual original/Python/Rust and both projected functions pass 320 board calls
  against byte-output/cell/global oracles and 345 allocation calls against
  size/result/memory/free-count oracles. Exclude already undefined early-row
  allocation failures in the input. Reduced checks add 150 backward-load calls
  and 5,150 fixed-trip/wrapping/early-exit calls. Six LLVM-valid controls fail.
- Scope/flag/use/layout/period and reciprocal-link checks pass, with existing
  pointer/layout/cleanup checks, Ruff and diff checks. Production stays at
  3a429368; raw counts stay 326/15/145. Open reviews fall 97->95. No new Python
  bug. Reports: /tmp/llparse-lsr-pointer-phases-review-01/report.json and
  /tmp/llparse-lsr-pointer-phase-execution-03/report.json. Next: remaining 22
  pointer-phase/sharing cases.

## 2026-10-19 — Review the remaining pointer family

- Triage all 22 remaining pointer-phase/sharing leads with the established
  guarded rules. Account for S_wordcpy, TreeCCHashString, bstr_i and strcmpic
  using one additional stable private recurrence rule: shift the origin by a
  step, preserve every latch read with the existing increment and remove the
  private initializer. All full module graphs match; eight witnesses verify.
- Actual original/Python/Rust and both projections pass 12,165 calls against
  independent string/return/memory oracles. Eight defined wrong-reader-step
  controls verify and fail. Scope/definedness/use/layout checks, existing
  graph/cleanup/pointer checks, Ruff and diff checks pass.
- Open reviews fall 95->91; 18 pointer leads remain open, including conservative
  loaded-base declines and unmatched uses/structure. Rust already shares the
  increments in the four accounted cases; production stays at 3a429368, raw
  counts at 326/15/145. No new Python bug. Reports:
  /tmp/llparse-lsr-pointer-family-review-01/report.json and
  /tmp/llparse-lsr-pointer-increment-execution-02/report.json.
  Next: loaded pointer origins in S_skipword/encode, then reads outside the latch.

## 2026-10-19 — Review previously consumed loaded-pointer phases

- Account for S_skipword/encode with the existing private phase rule, using a
  local proof that the exact loaded pointer was directly accessed by a nonempty
  scalar load before initialization. Reject bypasses, later/empty accesses,
  freezes, repeated loads and stored data; ordinary CSE remains conservative.
- Complete module graphs match, four witnesses LLVM-verify, and 4,165 calls of
  the actual input/Python/Rust and both projections pass independent cursor and
  hash/mapping-state oracles. Four defined wrong-reader controls verify and
  fail. Explicitly exclude encode's grammar/reallocation paths from execution
  claims; the full graph match includes those paths.
- All 31 source/projected guard fixtures verify; existing graph/cleanup/pointer
  checks, Ruff and diff checks pass. Previous four string witness hashes stay
  unchanged. Open reviews fall 91->89; 16 pointer cases remain open. Two partial
  loaded-base rewrites in set_fderives do not close that complete function.
  Production stays at 3a429368; raw counts stay 326/15/145. No Python bug.
  Reports: /tmp/llparse-lsr-consumed-pointer-review-02/report.json and
  /tmp/llparse-lsr-loaded-pointer-execution-01/report.json.
  Next: set_fderives update placement, then pointer reads outside the latch.

## 2026-10-19 — Review set_fderives update placement

- After the two previously established phases, place one stable plain pointer
  update in its dominating header, after PHIs. Preserve all operands, flags,
  effects and incoming edges. Complete module graphs match; both verify.
- Actual input/Python/Rust and both projections pass 565 calls across 113
  controlled grammars, with independent incoming first-set and final rule-set
  oracles around a controlled RTC interface. Four defined reader controls fail.
  Execute ntokens=0 to avoid the inherited input's negative inbounds bias;
  general positive-token execution and the external RTC implementation are not
  claimed covered. Real zeroed allocation sizes/free counts are checked.
- All six earlier functions pass 16,330 calls and twelve defined controls with
  the changed witnesses. Forty-five LLVM guard fixtures, existing graph/pointer
  checks, Ruff and diff checks pass. Seven full graphs/fourteen witnesses verify.
  Open reviews fall 89->88; 15 pointer leads remain. Production stays at
  3a429368, raw counts at 326/15/145. No new Python bug. Reports:
  /tmp/llparse-lsr-pointer-placement-review-01/report.json and
  /tmp/llparse-lsr-pointer-placement-execution-02/report.json.
  Next: pointer reads outside the latch, starting with the fsm constructor.

## 2026-10-19 — Review fsm constant field addresses

- Finish the fsm constructor after its two existing private pointer phases by
  folding three stable plain nested byte offsets to +4/+8. Keep the +12 carry
  updates and all observed inner pointers. Full module graphs match; both verify.
- Actual input/Python/Rust and both projections pass 1,185 calls across 237 edge
  tables, checking allocation size/object fields and every transition cell.
  Real fresh allocations start nonzero; empty tables, all characters 0..127,
  duplicate overwrite order and long lists pass. Four defined field/store
  controls verify and fail. Exception/destructor/negative-character execution
  is explicitly outside this harness's scope.
- Seventeen new association guard/witness fixtures verify, with existing scope,
  graph and cleanup checks, Ruff and diff checks passing. Seven earlier witness
  pairs retain their hashes. Eight family graphs/sixteen witnesses now verify.
  Open reviews fall 88->87; 14 pointer leads remain. Production stays at
  3a429368, raw counts at 326/15/145. No new Python bug. Reports:
  /tmp/llparse-lsr-pointer-offsets-review-02/report.json and
  /tmp/llparse-lsr-pointer-offset-execution-01/report.json.
  Next: inverse phases/derived origins, starting with alabel.

## 2026-10-19 — Review alabel inverse phase and escaped label

- Account for C=[base-1,C+1] versus D=[base,D+1], preserving every observed
  C+1 as D and only advancing the recurrence edge. Check the private initializer,
  stable roots, all current reads/properties and inverse literal steps. This
  includes the escaped printf label. Whole graphs match; both witnesses verify.
- Actual original/Python/Rust and both projections pass 4,640 calls over 928
  scenarios against an independent byte/format/coordinate oracle. Check return,
  bitwise globals and draw events. Four defined live-out/event controls verify
  and fail their intended checks. Finite numeric styles and controlled ctype/
  draw behavior bound the execution claims. All 64 phase guard fixtures verify.
- Current projections find only this new match among all 87 formerly open saved
  cases. Eight prior witness pairs are unchanged; nine family graphs/eighteen
  witnesses verify. Existing scope/graph/cleanup checks, Ruff and diff checks
  pass. Open reviews fall 87->86; 13 pointer cases remain. Production stays at
  3a429368, raw counts at 326/15/145. No new Python bug. Reports:
  /tmp/llparse-lsr-inverse-pointer-review-02/report.json and
  /tmp/llparse-lsr-inverse-pointer-execution-01/report.json.
  Next: shared global/address-index origins, beginning with RESET_DEVICES.

## 2026-10-19 — Review shared global/index origins in RESET_DEVICES

- Associate shared global offsets with stable indexed addresses; preserve every
  observed inner value. Extend constant i64 origin compensation to current/
  updated EQ/NE tests with shifted literal bounds. Reject ordered/samesign
  tests, promises, metadata, variable bounds and escaping values. Remove only
  stable plain zero GEPs. Complete module graphs match; both verify.
- Actual input/Python/Rust and both projections pass 720 calls over 144 device
  tables, checking all fields/padding and close order/count. A controlled close
  interface preserves nofree/capture contracts; real FILE lifetimes are not
  claimed covered. Reduced wrapping/current/update EQ/NE checks pass 1,008 calls.
  Six defined controls verify and fail. All 43 new scope fixtures verify.
- Nine earlier family pairs and both follow-up pairs retain witness hashes.
  Existing graph/phase/cleanup checks, Ruff and diff checks pass. All 86 formerly
  open cases were triaged; only this new full match closes. Ten family graphs/
  twenty witnesses verify. Open reviews fall 86->85; 12 pointer cases remain.
  Production stays at 3a429368, raw counts at 326/15/145. No new Python bug.
  Reports: /tmp/llparse-lsr-global-index-review-03/report.json and
  /tmp/llparse-lsr-global-index-execution-03/report.json.
  Next: shared pointer origins under indexed reads (examboard), then remaining
  getmove/suicide phases. Origin/setup target costs remain deferred.

## 2026-10-19 — Review stable pointer views and indexed bases

- Preserve all current-pointer reads as D+K while rebasing a private stable
  C=[base+K,C+S] recurrence to D=[base,D+S]. Associate stable indexed bases
  without changing observed inner results. Keep all properties/effects;
  decline unstable choices, nonprivate updates and unsuitable layouts/pads.
- examboard and bmh_init complete graphs match; their four witnesses verify.
  Actual input/Python/Rust and both projections pass 5,940 calls with independent
  whole-board/global/event and skip-table/shift oracles. Eight defined controls
  verify and fail. Controlled eval, bounded patterns and explicit prefix
  storage for legacy empty input delimit the execution claim.
- Twenty-eight new scope fixtures and existing graph/cleanup/phase/triage checks
  pass. Eight prior family witness pairs are unchanged; changed string/fsm
  witnesses pass 13,350 calls and twelve controls. Ruff/diff checks pass.
  Add --all-open review: among 85 open saved cases, sturm/fillrand/zeromatrix
  also fully match but stay open pending execution. Twelve family graphs and
  24 witnesses verify. Open reviews fall 85->83, pointer leads 12->10.
  Production remains 3a429368, raw counts 326/15/145. No new Python bug.
  Reports: /tmp/llparse-lsr-indexed-pointer-review-02/report.json,
  /tmp/llparse-lsr-indexed-pointer-execution-02/report.json and
  /tmp/llparse-lsr-all-open-indexed-pointer-triage-01/report.json.
  Next: execute the three stable-base matches; keep partial phase leads open.

## 2026-10-19 — Execute sturm/fillrand/zeromatrix stable bases

- Account for three more full graph matches under the existing stable indexed-
  base rule; no additional projection or production change. Six witnesses verify.
- Actual input/Python/Rust and both projections pass 16,130 calls and fourteen
  defined controls. Check ordered Sturm counts (zero pivots/NaN/Inf/unrolled
  tails), random bytes and all persistent state over sequential calls, and all
  matrix backing bytes/table pointers with reversed/shared rows and guards.
- Found a shared corpus defect: LP64 fillrand stores i64 into static char r[4].
  Test original four-byte storage on controlled non-regenerating paths; use
  explicit eight-byte backing for regeneration without changing function bodies.
  This does not establish that the original whole program is defined and is
  not a new Python pass bug. The ledger and differences document retain scope.
- Ruff, ledger/hash checks and diff checks pass. Open reviews fall 83->80;
  address-scale/width leads 32->29. Production remains 3a429368 and raw counts
  326/15/145. Report: /tmp/llparse-lsr-stable-base-execution-02/report.json.
  Next: investigate common causes in the remaining address-scale/width leads.

## 2026-10-19 — Combine projected graphs with original overflow promises

- Account for test0 and list_print_n after established base/duplicate-sharing/
  forwarding projections and one original overflow promise each. Fresh native
  audits prove retained instruction identity/properties/inputs/dependencies/uses;
  raw outputs still equal the saved baseline. Both counters also have a direct
  signed-limit range argument. No production rewrite or new Python bug.
- Share promise pairing with the countdown reviewer, preserving raw coordinates
  through projections and keeping every flag in executable witnesses. Expose
  explicit audit mode; strict matches remain false, graph_accounted records the
  combined proof. Without audit both cases stay open. Four witnesses verify.
- All 80 formerly open cases checked; only these two qualify. New mapping/
  property/identity/scope controls pass. Nix audit build, five countdown reviews
  (ten identical witness hashes), existing triage/provenance checks, Ruff and
  diff checks pass. No new actual-function runtime claim for these two cases.
  Open reviews fall 80->78, address leads 29->28, integer phase/exit 17->16.
  Production stays at 3a429368 and raw counts at 326/15/145. Reports:
  /tmp/llparse-lsr-all-open-projected-promises-01/report.json and
  /tmp/llparse-lsr-projected-promise-counter-regression-01/report.json.
  Next: byte versus element counter units in Crystal_pow and related cases.

## 2026-10-19 — Review bounded counter units in Crystal_pow

- Scale a private element counter and all its observed shifted values only
  after proving a positive aligned bound and no wrap before the first exit.
  Use dominating uniquely entered branch guards, not successor dominance alone.
  Keep all flags/effects and invariant dependencies. Ordinary constant-count
  AS0 allocations supply stable pointer identities without sharing allocations.
- Crystal_pow full graphs match; both witnesses verify. Interval checks cover
  640 i4 predicates/arms/orders, 180 expression ranges and the diamond pitfall.
  Four positives/19 guards (27 LLVM fixtures) and 3,134 reduced executions/two
  defined controls pass. Actual five bodies pass 1,800 calls/four controls for
  initialized in-bounds n=4..12, using host pow and a binary64 return oracle.
  Larger fixed-array inputs and uninitialized small-input returns are outside
  execution scope; stack cells/errno/FP exceptions are not separately exposed.
- Twelve earlier family pairs keep their hashes. Changed sturm/zeromatrix tail
  witnesses still match and pass execution; the three-case suite passes 16,130
  calls/14 controls. Existing cleanup/phase/graph/triage checks, Ruff/diff pass.
  All 78 open cases checked; only Crystal_pow closes. Others with partial unit
  projections stay open. Reviews 78->77, address leads 28->27. Production stays
  3a429368, raw counts 326/15/145. No new Python bug. Reports:
  /tmp/llparse-lsr-counter-units-review-02/report.json,
  /tmp/llparse-lsr-counter-units-execution-03/report.json and
  /tmp/llparse-lsr-counter-units-actual-execution-02/report.json.
  Next: Crystal_Cholesky's remaining formulas after its three unit projections.

## 2026-10-19 — Review shared initializer views and pointer recurrence equality

- Preserve shared/dominating initializer GEPs and add fresh compensated header
  views. Share pointer PHIs only for exact stable seeds, incoming edges, types
  and byte steps, retaining observed update values and all properties. Nested
  cleanup reaches a fixed point. Existing phase scopes keep their defaults.
- Account for Cholesky's eight redundant pointer PHIs: projected counter counts
  57/57, total PHIs 82/82. Remaining scalar/control graphs still differ. Move it
  to remaining formulas after pointer sharing; sgesl loses one duplicate with
  four counter gaps remaining. All 77 open cases triaged; no new full matches.
- Add --keep-open-witnesses to verify/execute partial graphs while keeping them
  open. Actual five Cholesky bodies pass 1,680 calls/four defined controls against
  independent complete matrix/vector effects, including overlapping RHS/output
  buffers. n<=12 uses SPD matrices; larger explicitly allocated LLVM contexts
  exercise fixed-stride row overlap without a C subarray-definedness claim.
  Exact untouched bits, numeric tolerance and NaN/Inf classification bound scope.
- All 22 new sharing fixtures, 150 reduced calls/two controls and 33 initializer
  fixtures pass. Twelve earlier family witness pairs keep hashes. Existing
  scope/graph/phase/cleanup checks, Ruff and diff checks pass. Open reviews stay
  77; unexplained reduction cases 9->8, with Cholesky formulas tracked separately.
  Production stays 3a429368, raw counts 326/15/145. No new Python correctness bug.
  Reports: /tmp/llparse-lsr-pointer-congruence-review-04/report.json,
  /tmp/llparse-lsr-pointer-congruence-execution-01/report.json and
  /tmp/llparse-lsr-cholesky-pointer-execution-03/report.json.
  Next: Cholesky conditional countdown/narrow counters/scalar phase and promises.

## 2026-10-19 — Review conditional countdowns and modular integer views

- Account for conditional countdown entry via plain negation, preserving root
  use counts and bypass poison behavior. Move only private negation initializers
  whose operand is available before the predecessor branch; keep CFG/block-use
  guards. Share constant-seeded plain integer recurrences through exact low-bit
  views, preserving observed updates and rejecting potentially poison promises.
  Normalize plain trunc/zext views to masks with checked dominating reuse.
- Cholesky's two i3 PHIs retire. Both projected CFGs have 68 blocks; Python has
  80 total/55 counter PHIs versus Rust 82/57. Complete graphs remain different:
  back substitution pointer/index phases and reconstructed exit values are next.
  All 1,680 actual/source/projected memory checks and four defined controls pass.
- Reduced checks pass 5,008 exhaustive seed/step identities, thirty integer-view
  and thirteen conditional-entry LLVM fixtures, 2,456 calls and four controls.
  Include modular wrap, observed updates, early stops and bypass poison/undef.
  Twelve earlier pointer pairs retain hashes; four changed reviewed pairs pass
  17,930 actual calls/eighteen controls. Both retained-promise audits still pass.
  All 77 open cases triaged with no new full matches; count stays 77. Scope/
  graph/triage checks, Ruff and diff checks pass. Production stays 3a429368,
  raw counts 326/15/145. No new Python correctness bug. Reports:
  /tmp/llparse-lsr-cholesky-counter-bits-01/report.json,
  /tmp/llparse-lsr-counter-bits-execution-03/report.json and
  /tmp/llparse-lsr-conditional-countdown-execution-02/report.json.

## 2026-10-19 — Hoist safe updates to retire shifted current counters

- Fix a native gap found in Cholesky: an already proved literal-step update
  can move after the header PHIs to supply an earlier current read. Keep phase/
  definedness proof, input/use dominance, transactional movement and EH guards.
  Reject new motion for promised/attached updates and debug/metadata users.
  Report motion in early cleanup and the pipeline's late recheck.
- Cholesky loses three raw PHIs/two adds (57->54 counter PHIs); PASS2 loses one
  PHI (13->12). The failing-before regression now passes. Check expansion's
  guarded-source rejection at that stage, before later plain-phase cleanup.
  All 85 related Rust/auditor tests, Clippy, Ruff and scope/triage checks pass.
  Counter execution covers 81,920 original/native calls plus two poison-bypass
  calls; diagnostic views verify 38 fixtures and pass 800 calls/two controls.
- PASS2 remains accounted for after constant phase sharing and its original
  overflow promise. Changed operand handles require a new native constant-input
  proof, original properties/block and no new consuming use sites; the old
  unchanged-dependency audit correctly declines. Retain flags. No new complete
  PASS2 runtime claim. Current-output snapshots can use verified Rust replays.
- All 486 outputs LLVM-verify; only Cholesky/PASS2 change beyond earlier dbisect.
  Fresh pinned Python output for both is unchanged with normalized baseline
  inputs. Twelve earlier pointer witness pairs retain hashes. All 77 open cases
  triaged with no new full matches. Fresh Cholesky and its projections pass
  1,680 calls/four controls; residual projections have 53/54 counter PHIs and
  78/79 total. Keep its back substitution pointer/index and exit formulas open.
  Open count stays 77; raw counts 326/15/145. No new Python correctness bug.
  Reports: /tmp/llparse-lsr-hoisted-current-replay-02/report.json,
  /tmp/llparse-lsr-hoisted-current-review-04/report.json and
  /tmp/llparse-lsr-hoisted-current-cholesky-execution-02/report.json.

## 2026-10-19 — Share low-observed integer recurrences

- Fix Cholesky's remaining wide counter whose users observe only low 32 bits.
  Prove congruent seeds/steps, matching entry/latch and stable strict dependency
  sets; preserve cancelled poison dependencies. All reads must pass through
  plain arithmetic into plain truncations. Reject wider reads, promises,
  metadata/debug escapes and dead sources. Use checked emission for the source
  plus offset; rebuild proofs after replacements. No bounded-trip assumption.
- A failing-before regression now passes. Six positives include i129 and
  Add/Sub/upper-step/zero-offset forms; twenty-two guards check poison and
  observation boundaries. A 6,144-scenario hash oracle checks 12,288 original/
  native calls plus 6,144 wrong-offset control calls. All 88 related Rust/
  auditor tests and Clippy pass, with LLVM verification/execution enabled.
- Cholesky raw counter PHIs 54->53, total 79->78, instructions 857->853. Current
  projections have equal 53 counter/78 total PHIs but still differ as full graphs:
  four extra adds/one extension and pointer/index phases need review. Actual
  Cholesky and projections pass 1,680 memory calls/four controls again.
- All 486 raw outputs verify; only Cholesky changes since 9fc952b5. The fourteen
  strict promise audits still pass. Open count stays 77, raw counts 326/15/145;
  no new Python correctness bug. Next: repeated scalar setup, then remaining
  pointer/index origins. Reports: /tmp/llparse-lsr-low-observed-replay-01/report.json
  and /tmp/llparse-lsr-low-observed-cholesky-execution-01/report.json.

## 2026-10-19 — Reuse dominating arithmetic during expansion

- Fix repeated scalar setup: expansion now finds exact ordered plain integer
  arithmetic through native operand uses. Require stable operands, no promises/
  attachments and availability at the actual, possibly hoisted, insertion point.
  Compare integer literals by typed bits. Preserve independent choices and reuse
  the original ValueId; share availability/order logic with existing cast reuse.
- The failing-before emitter regression passes. Four new tests cover all six
  supported opcodes, distant values, cast reuse and promise/metadata/choice/
  dominance/hoisting guards. All 104 related Rust/auditor tests, Clippy, Ruff,
  graph/scope and diagnostic cleanup checks pass.
- All 486 raw outputs verify. Eighteen change since 8032a304, removing 117
  instructions and one Jacobi PHI. Cholesky raw instructions 853->838; both
  projections now have 709 instructions, 53 counter/78 total PHIs. Its full
  graph remains open: remaining pointer/index phases and exits need review.
- Fresh execution checks pass 1,680 Cholesky, 1,800 Crystal_pow, 345 allocation
  and 320 board calls, plus twelve defined controls. Reduced backward/fixed-trip
  checks pass 5,300 calls/two controls. Keep existing input/allocation/FP scopes.
  Four previously accounted changed cases keep full matches; twelve earlier
  pointer pairs and five dedicated countdown pairs keep witness hashes. The
  fourteen strict original-promise audits pass.
- One new case accounted for: wc's duplicate dominating Add plus one retained
  original overflow promise. Complete graph/provenance evidence preserves all
  stream calls/effects; no whole C++ runtime execution claim. All 77 formerly
  open cases triaged; 76 remain open. Frozen raw counts stay 326/15/145. No new
  Python correctness bug. Reports:
  /tmp/llparse-lsr-dominating-binary-replay-01/report.json,
  /tmp/llparse-lsr-dominating-binary-review-01/report.json and
  /tmp/llparse-lsr-dominating-binary-open-triage-01/report.json.

## 2026-10-19 — Account for Cholesky's remaining affine views

- Resolve the remaining inner-loop difference: Rust carries an absolute index
  and matrix pointer; Python uses local indices plus outer origins. Add opt-in
  diagnostic affine cycle/address views. Every current/update use receives its
  exact modular value from a defined local iteration and a stable invariant
  seed. Preserve opaque/zero-coefficient poison dependencies and independent
  choices; refuse promised/attached updates, other widths and EH-pad headers.
- Cancel equal power-of-two EQ/NE factors only for a self-loop's first exit,
  with a stable positive invariant bound below the no-wrap limit. Keep canonical
  state updates distinct from consuming arithmetic when pairing original flags.
  Both complete Cholesky graphs now pair apart from two original Add nuw nsw.
  The native constant-input/subset-use audit accepts both; strict unchanged
  input/dependency/use fields remain false. Executable witnesses retain flags.
- All 1,680 actual/source/projected memory/FP calls and four defined controls
  pass with the prior allocation/overlap/numeric scope. Make the wrong-address
  control operate on the first scalar matrix load, independent of expression
  spelling. Reduced checks pass 37 LLVM fixtures, 1,315,840 modular identities,
  465 bounded first-exit relations, 6,600 recurrence/address/footprint calls,
  524 scaled-test calls and three controls. Cleanup, graph/scope and Ruff pass.
- Cholesky is accounted for; open count 76->75. All 76 formerly open cases
  triaged: ParseInputFile, PSEUDO_BYTE, simulator main and strncmpic also have
  complete graph matches. Their eight witnesses verify, but their cases remain
  open pending execution/observer review. Native production stays 573c8ac2;
  existing all-486 verification and raw counts 326/15/145 stay bound to the
  unchanged source/binary hashes. No new Python correctness bug. Reports:
  /tmp/llparse-lsr-affine-cholesky-review-01/report.json,
  /tmp/llparse-lsr-affine-cholesky-execution-02/report.json,
  /tmp/llparse-lsr-affine-counters-check-04/report.json and
  /tmp/llparse-lsr-affine-open-triage-01/report.json.

## 2026-10-19 — Execute the four affine graph-match leads

- Account for strncmpic, ParseInputFile, PSEUDO_BYTE and simulator main after
  independent actual/source/projected observer checks: 207,925 calls and twelve
  defined failing controls. Bind all five source/witness hashes to the earlier
  complete graph reviews. Share input/revision/attribute-group validation.
- strncmpic passes 201,940 calls: exact signed-byte folding, three ctype tables,
  bound extremes, null bypasses, long prefixes, aliasing and complete storage.
  ParseInputFile passes 350 normal calls over real files plus five missing-file
  exits; check all 800 IMAGE bytes and every numeric global. Inputs cover all
  names, misses, duplicates/order, whitespace, blank stops, EOF and narrowing.
- PSEUDO_BYTE passes 4,790 calls using its actual corpus helpers and real host
  temporary streams/formatted IO. Check complete operand storage, location/
  guards, memory-limit flag and every output byte. Bridge the old-style byte
  argument to the real helper's i8 signext signature; retain semantic attributes.
  Exercise all bytes, quote/digit errors, lengths and memory-limit boundaries.
- Simulator main passes 840 calls with real puts/printf and controlled backend
  interfaces. Check complete call/IO order, filename/mode arguments, globals,
  argv storage, status-driven debugger calls and return values. Fresh malloc
  handles honor fopen's noalias contract. Explicit padding keeps exhausted and
  nonpositive argc cases defined; full backend loading is outside execution.
- All witnesses/harnesses and controls LLVM-verify; Ruff and ledger bindings
  pass. Four cases close, 75->71 open. Native production and projection rules
  stay unchanged; existing all-486 verifier evidence and raw counts 326/15/145
  remain bound to source/binary hashes. No new Python correctness defect.
  Reports: /tmp/llparse-lsr-affine-strncmpic-execution-01/report.json,
  /tmp/llparse-lsr-affine-parameter-execution-01/report.json,
  /tmp/llparse-lsr-affine-pseudo-byte-execution-01/report.json and
  /tmp/llparse-lsr-affine-simulator-execution-01/report.json.

## 2026-10-19 — Account for private counter phases and inverse offsets

- Finish the pending comparison changes with shared local proofs and reduced
  execution rather than a separate application harness for every corpus copy.
  Four ADPCM coder/decoder loops observe only their private decrement test;
  Python's updated value and Rust's current value agree modulo i32 each turn.
  Basicmath main, NumberOfBitsNeeded and internet_checksum additionally match
  after cancelling plain inverse integer offsets at comparisons or a return.
- Pair ambiguous same-type PHIs by operand/user roles, then require the existing
  exact full-graph check. Restore valid instruction order before the fallback;
  graph coloring alone never accepts a pair. Twelve reordered cyclic graphs
  match and nine changed edges/values/properties/effects/choices are rejected.
- All seven complete graphs match, with seven retained original overflow
  promises passing strict unchanged instruction/property/input/dependency/use
  audits. All fourteen executable witnesses verify and retain their flags.
  Thirty rule fixtures and 164,352 reduced executions pass, including all i8
  seeds, ten integer predicates, early exits, modular wrap and shared-inner
  observations; two defined wrong-phase controls fail as intended.
- All 71 previously open cases were triaged; these seven are accounted for,
  leaving 64 open. The previous five affine witness pairs retain their hashes.
  Existing graph, promise-scope, cleanup and Ruff checks pass. No Rust production
  or cost change, no new Python bug, and no new whole-application execution
  claim. Native production remains 573c8ac2 with its existing 486-case verifier
  evidence and raw counts 326/15/145. Refresh the development overview to remove
  stale counts and make shared family evidence the normal local-review path.
- Reports: /tmp/llparse-lsr-private-counter-check-04/report.json,
  /tmp/llparse-lsr-private-phase-regression-01/report.json,
  /tmp/llparse-lsr-inverse-integer-review-01/report.json and
  /tmp/llparse-lsr-private-test-phase-open-triage-01/report.json.

## 2026-10-19 — Group fixed first-exit formulas by their modular solution

- Account for init, getmove, two glibc_compat_srand copies, initialize,
  new_Random_seed and new_Random using complete strict graph matches. Their
  canonical header counter is I=[1,I+1]; compared plain constant arithmetic
  has the form a*I+b == c modulo its exact width. Solve the congruence for its
  first positive solution, rather than unsafely cancelling an even scale.
  Preserve other observers, all effects, flags and early exits.
- Cover self loops and separate latches in natural loops, including an exit
  before the latch body. Reject opaque dependencies, promises/attachments,
  noncanonical seeds/steps, non-exiting equality branches and no-solution
  congruences. A second application is a no-op.
- Twenty-four fixtures LLVM-verify; 86,870 exhaustive small-width congruences
  and 672 reduced execution calls pass, with two defined wrong-exit controls
  returning failure. Existing 30 fixtures/164,352 phase/inverse calls and their
  controls pass too. Graph/scope checks, Ruff and ledger bindings pass.
- Check all 64 open cases: only these seven gain complete matches. All fourteen
  new witnesses verify without differing promises. All twelve previously
  accounted affine witness pairs retain their hashes and complete dispositions.
  The ledger now has 57 open reviews. Native production remains 573c8ac2; raw
  counts and all-486 verifier evidence stay unchanged. No new application
  execution or machine-cost claim, and no new Python correctness bug.
- Reports: /tmp/llparse-lsr-fixed-iteration-open-triage-02/report.json,
  /tmp/llparse-lsr-fixed-iteration-check-04/report.json and
  /tmp/llparse-lsr-fixed-iteration-regression-01/report.json.

## 2026-10-19 — Preserve single-read seeds and audit the GEP preparation boundary

- Account for sphereflake main, qbsort main and assembler main. The first two
  have private decrement-test phases with an opaque initializer read exactly
  once; retiming its plain offset does not duplicate that read. Preserve
  samesign comparisons because both operand bit patterns remain identical.
  Assembler instead cancels inverse plain offsets at one comparison read.
  Shared unstable initializers and multi-read unstable inverse results decline.
- Extend the native provenance diagnostic with a separate snapshot after the
  driver's initial scalar-GEP lowering. The three retained original Add nsw
  operations have unchanged properties, direct inputs and use sites. Their
  strict original dependency fields stay false; dependencies from the explicit
  preparation boundary stay unchanged. Never relabel this as strict original
  preservation. A native test rejects subsequent load-address and PHI changes.
- Ten native audit tests and Clippy pass. Thirty-nine fixtures and 172,544
  reduced phase/inverse calls pass, including unannotated seeds, same-sign
  comparisons, volatile/undef/poison structural guards and two defined controls.
  The 24 fixed-exit fixtures/86,870 congruences/672 calls/two controls still pass.
  Graph/scope, cleanup and Ruff checks pass. Undefined paths are not executed.
- Check all 57 open cases; three gain dispositions, leaving 54. Nineteen earlier
  affine pairs remain accounted; eighteen keep executable witness hashes.
  Final phase cleanup removes four Cholesky forwarding blocks per witness;
  rerun its existing 1,680 actual/source/projected calls and four controls
  successfully. Fresh native diagnostics reproduce all 22 selected saved raw
  outputs. Production transformations/costs stay unchanged at 573c8ac2, with
  existing all-486 verifier evidence and raw counts 326/15/145. No new Python bug.
- Reports: /tmp/llparse-lsr-private-seed-open-triage-02/report.json,
  /tmp/llparse-lsr-single-seed-check-02/report.json,
  /tmp/llparse-lsr-single-seed-regression-01/report.json and
  /tmp/llparse-lsr-single-seed-cholesky-execution-01/report.json.

## 2026-10-19 — Private unit counters and stable integer update placement

- Add opt-in --integer-counters comparison views. A private +/-1 counter
  equality becomes a zero-based increasing counter with an exact modular
  distance bound. Require invariant stable seeds/bounds, one comparison
  observation and no stores/calls/exits observing either counter phase.
  Keep strict dependencies and decline promises on changed instructions.
- Canonically place existing literal-step Add/Sub updates after header PHIs.
  Require natural loops and stable choices; retain every flag and consumer.
  These operations can speculate unused poison but cannot speculate a trap.
  Reject other opcodes, metadata, independent choices and EH-pad conflicts.
- Account for TreeCCParse's one later-block update and nodeListPrettyPrint's
  private count-up/count-down test. Both complete graphs pair apart from one
  retained original overflow instruction each; strict native audits pass.
  All four executable witnesses LLVM-verify. Check all 54 open cases; only
  these two gain a disposition, leaving 52 open.
- Fix an EQ/NE matcher limitation: choose the ready key after symmetric
  operand normalization, rather than only normalizing the final graph. New
  tests retain flags and reject ordered swaps or changed samesign promises.
- Twenty-eight fixtures, 65,536 private-unit calls, 288 defined promised-update
  bypass calls and two defined controls pass. Existing phase/fixed-exit,
  graph/scope and Ruff checks pass. All 22 default regression pairs retain
  their executable witness hashes. Production/costs remain unchanged at
  573c8ac2, with existing 486-case verification and raw counts 326/15/145.
  No new whole-application execution claim or Python correctness bug.
- Reports: /tmp/llparse-lsr-unit-counter-open-triage-02/report.json,
  /tmp/llparse-lsr-unit-counter-check-04/report.json,
  /tmp/llparse-lsr-unit-counter-previous-check-01/report.json and
  /tmp/llparse-lsr-unit-counter-default-regression-01/report.json.

## 2026-10-19 — Stored counter streams and exact exit-PHI transport

- Account for yylex's single stored-current phase through an exact modular
  recurrence rotation. Preserve the seed's single read and every stored value,
  address and memory property. Twenty LLVM fixtures, 69,120 reduced calls
  with whole-storage/alias checks and two defined controls pass.
- Account for G_do_miller's two duplicate plain adds after explicit noundef
  consumption of the same current PHI instances in the sole predecessor.
  Keep this local proof separate from ordinary stable-value sharing. Record
  Python's identity-only literal scan as missed optimization PY-027, with an
  actual-helper reproducer and a read-only full-pipeline probe.
- Add a separate native exit-PHI transport audit. New collectors must be
  plain PHI/branch blocks with single-use carrier results and exact original
  edge/value associations. Changed values, extra consumers and extra
  operations decline. Strict dependency/use fields remain false on factored
  PHIs. Twelve audit tests, Clippy, cleanup/scope guards and Ruff pass.
- Check all 52 open cases; only these two gain dispositions, leaving 50.
  Four new executable witnesses retain flags and verify. Both previous
  integer-family pairs retain their hashes. No new whole-application execution
  claim; native production/costs stay unchanged at 573c8ac2, with existing
  all-486 verifier evidence and raw comparison counts 326/15/145.
- Reports: /tmp/llparse-lsr-stored-and-call-open-triage-01/report.json,
  /tmp/llparse-lsr-stored-phase-check-01/report.json,
  /tmp/llparse-lsr-stored-and-call-previous-01/report.json and
  /tmp/llparse-lsr-reference-literal-scan-01.json.

## 2026-10-19 — Exact-width observed phases and affine equality views

- Extend shared affine comparison helpers to explicit scalar widths and add
  the opt-in --scalar-affine-views profile. Independent modular iterations
  preserve every observed current/update value, including stores and exits.
  Plain EQ/NE tests retain the full difference and strict opaque dependencies;
  never divide even coefficients or cancel ordered/samesign promises.
- Account for Q_do_exact, count, suicide and update_crc. Q_do_exact's differing
  original Add nsw passes strict native provenance; three other full graphs
  match directly. An ablation identifies which need the equality rule. All
  eight executable witnesses retain flags and LLVM-verify.
- Twenty-two LLVM fixtures, 147,456 reduced observed-phase calls and two
  defined controls pass. Include both directions/EQ/NE, modular wrap, even
  coefficients with multiple solutions, all storage and returned counts.
  Existing 64-bit checks pass 37 fixtures, 1,315,840 identities, 465 exit laws,
  6,600 recurrence calls, 524 scaled-test calls and three controls.
- Check all 50 open cases; four gain dispositions, leaving 46. Under their
  original profiles, all 22 prior default and four prior integer-family pairs
  retain their witness hashes. Native production/costs remain 573c8ac2 with
  existing all-486 verification and raw 326/15/145 counts. No new Python bug
  or whole-application execution claim.
- Reports: /tmp/llparse-lsr-scalar-affine-open-triage-02/report.json,
  /tmp/llparse-lsr-scalar-affine-check-05/report.json,
  /tmp/llparse-lsr-scalar-affine-64-regression-01/report.json,
  /tmp/llparse-lsr-scalar-affine-default-regression-01/report.json,
  /tmp/llparse-lsr-scalar-affine-integer-regression-02/report.json and
  /tmp/llparse-lsr-scalar-affine-ablation-01.json.

## 2026-10-19 — Associate single-use byte addresses without stabilizing bases

- Add an exact local address view for same-block single-use plain byte-GEP
  chains. Stable offsets combine modulo 2^64; the opaque pointer keeps its
  single read, allocation root and all outer observers. No flags, memory
  operations, effects or global stability assumptions change.
- Account for BubbleSort and benchmark main cases 00353/00358/00359. Eight
  executable witnesses LLVM-verify and all four previous scalar-affine pairs
  keep their hashes. Check all 46 open cases; four close, leaving 42.
- Twenty-three LLVM fixtures and 2,304 reduced pointer-bit calls pass, with
  two defined controls. Check returned/stored addresses, guard cells and the
  original volatile-loaded pointer slot. Formed addresses are never
  dereferenced; poison/undef checks are structural. Existing pointer/cleanup
  guard checks and Ruff pass. No whole-application execution or Python bug.
- Native production/costs stay at 573c8ac2, with existing all-486 verification
  and raw 326/15/145 counts. Next inspect direct-callee noundef returns in
  remaining allocation-derived address views before assuming a cast-width gap.
- Reports: /tmp/llparse-lsr-single-use-gep-open-triage-01/report.json,
  /tmp/llparse-lsr-single-use-gep-check-01/report.json and
  /tmp/llparse-lsr-single-use-gep-scalar-regression-01/report.json.

## 2026-10-19 — Honor explicit defined-return contracts in comparison views

- Treat an explicit call-site/direct-callee noundef return as a defined
  particular SSA instance. Keep calls effectful, distinct and in place, even
  when their result is unused. Arguments/contracts/effects remain intact.
  Argument-only noundef, nonnull/noalias and string attributes do not qualify.
- Account for mkmatrix through the existing affine address views over its
  allocation bases. Both full graphs match and executable witnesses verify
  with all flags/effects retained. Check all 42 open cases; 41 remain open.
- Thirty-one LLVM fixtures, cleanup guards and 6,912 reduced pointer-bit calls
  pass, including both return-contract locations and exact side-effecting call
  counts. Two defined controls fail. Formed addresses are not dereferenced;
  no new whole-application execution or Python bug is claimed.
- All 34 selected earlier pairs remain accounted; 29 keep their witness
  hashes. Cases 00013/00365/00366/00358/00359 gain further contract-justified
  views/sharing. Native production and costs remain unchanged at 573c8ac2,
  with existing all-486 verifier evidence and raw 326/15/145 counts.
- Reports: /tmp/llparse-lsr-noundef-return-open-triage-01/report.json,
  /tmp/llparse-lsr-noundef-return-check-02/report.json and
  /tmp/llparse-lsr-noundef-return-regression-{default,integer,scalar}-01/report.json.

## 2026-10-19 — Keep executable promises while comparing bounded address models

- Account for pcmp's bounded setup arithmetic and private pointer-load phase.
  Independently prove its i16-derived scales/setup fit signed and unsigned i64.
  Save explicit model flag discharges separately from executable witnesses,
  which retain promises. Every proof records source positions and intervals.
- Canonicalize literal shifts with exact bit/poison domains, excluding nsw
  sign-bit factors. Retiming a private update-only pointer load preserves its
  observed address and single opaque initializer read, without general CSE.
- Pass 13,324 reduced-domain laws, 6,896 defined arithmetic calls, 32 shift,
  13 range and 13 pointer LLVM fixtures, 1,440 pointer-stream calls, four
  defined undef/poison zero-trip bypass calls and one defined origin control.
  No invalid access/overflow path or corpus pcmp application is executed.
- Complete model graphs match; both model and executable pairs verify. Check
  all 41 open cases; 40 remain. Five selected earlier witness pairs keep hashes.
  Native production/costs stay at 573c8ac2 with existing 486-case verification
  and raw 326/15/145 counts. No new Python bug. Next inspect counter selection
  and expansion stages directly for a concrete remaining transformation gap.
- Reports: /tmp/llparse-lsr-pcmp-range-focused-02/report.json,
  /tmp/llparse-lsr-range-views-open-triage-01/report.json,
  /tmp/llparse-lsr-range-view-check-03/report.json and
  /tmp/llparse-lsr-range-views-regression-{default,integer,scalar}-01/report.json.

## 2026-10-19 — Locate the Viterbi counter-choice divergence

- Trace the actual dec_viterbi_F Python/native candidates, selections and
  pre-expansion IR under common names. Both exact saved canonical outputs
  remain unchanged. Remove the temporary native logging and rebuild the
  ordinary binary; production and Python source remain untouched.
- In original header bb39, Python generates the native destination-counter
  alternatives, keeps them through earlier filters, then removes them during
  winner-register complexity pruning. Its actual scorer rates the full native
  recipe set at 6 estimated instructions/9 registers versus the selected 8/9.
  The native set trades an extra recurrence for fewer additions. Earlier
  dedicated filtering also removes two other address spellings in that set.
- Do not force an equal PHI count or alter costs on this evidence. This is
  selection-cause evidence, not measured target quality or a complete function
  equivalence proof. The case and all 40 remaining reviews stay open. Record
  the trace in the ledger so this counter-count investigation is not repeated.
- Evidence: /tmp/llparse-lsr-viterbi-trace-01/summary.json and its hashed
  candidate, counterfactual and pre-expansion artifacts. No new Python bug.
- Refresh stale aggregate review counts from the existing case records;
  this trace does not change any case's review status.
- Pause requested by the user after this completed trace/documentation step.
