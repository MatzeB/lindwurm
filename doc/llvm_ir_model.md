# LLVM IR value model

The primary LLVM model is a module-owned value graph. `llvm_parse::parse`
(or `parse_module`) builds it directly; `llvm_print::print_module` prints its
current properties and operand links. Core types use plain names: `Module`,
`Instruction`, `Block`, `Function`, `Global`, `Constant`, and `IndirectSymbol`.
Rust import aliases can distinguish them from Machine IR types in one file.

The module-owned graph is the only LLVM IR model. Source-retaining values,
reader/printer APIs and text-rewrite passes have been removed. All pass entry
points and transformation examples operate on graph handles and structured
properties. Native scalar GEP lowering, DCE, recurrence analysis, loop
preparation, LCSSA, countdown and scaled-address subpasses use this model.
Full LLVM coverage and general strength-reduction solver parity remain separate,
uncompleted goals.

The primary reader assembles lexical continuations before linking values. Calls,
inline assembly, operand bundles, attributes, constant-expression operands, and
exception clauses may span physical lines. Instruction suffixes use the parsed
opcode and bounded attribute kinds; a following instruction or block label is
kept separate. Source errors retain the starting physical line. These temporary
reader strings are discarded; the module stores structured data and links.
Branch parsing uses typed operand counts and roles, allowing `i1%condition`
and `label%destination` without relying on literal spaces after the type.
Call-argument attributes are consumed from the bounded attribute catalogue;
the ordinary value reader handles the remaining operand, including signed and
unsigned hexadecimal integer tokens. Attributes therefore do not need a second
list of supported value spellings. Both forms produce the same native operand
links/constants as their spaced/decimal equivalents.
Top-level global definitions can share a physical line or follow another module
item without a newline. A lexical fragment pass tracks comments, quotes, and
delimiter depth before assembling continuations. Definition lookahead crosses
whitespace/comments between a global name and `=`, while ordinary references
stay in their containing initializer. Each definition retains its own physical
starting line, including after a multiline initializer or function body.
Named global prefixes may wrap before their `global`/`constant` kind. The reader
uses lexical tokens (skipping quoted names and nested groups) to distinguish
that continuation from a following anonymous global definition. Complete alias
and ifunc definitions retain the same item boundary. Storage keywords also end
at type punctuation, allowing `global[...]`, `constant<{...}>` and named-type
forms without an intervening space; keyword prefixes inside identifiers remain
invalid. The native global properties and initializer links are unchanged by
these source-layout choices.
Block labels retain their role when their names match module keywords such as
`define`, `declare`, or `attributes`.
Memory/allocation flags and function/tail-call introducers recognize lexical
keyword boundaries, including tabs and adjacent punctuation. Module directive
assignments accept spacing around `=`. Compact numeric calling conventions such
as `cc42` and spaced `cc 42` resolve to the same bounded `CallingConvention`;
the printer uses its canonical spelling.
Attribute-group declaration delimiters are read independently of whitespace,
including multiline definitions, while `#N` remains one numeric token. The
type reader accepts whitespace around numeric/symbolic `addrspace` parentheses
and unsigned `u0x` hexadecimal array/vector counts, address spaces, and target
integer parameters. Values normalize to existing numeric fields and print in
decimal; checked numeric and structural bounds still apply.

Missing intrinsic declarations are inferred from normalized call-site function
types. An explicit prototype supplies fixed parameter types and its variadic
bit; trailing call arguments, bundle inputs and CFG destinations do not become
formal parameters. Calls with the same prototype share one linked declaration,
including calls with different variadic tails or equivalent alias spellings.
The declaration uses the default C convention, matching LLVM's assembler; each
call retains its own convention. Inferred variadic declarations therefore retain
direct-callee identity for analyses, including musttail forwarding.

Python-compatible implicit overload shorthand remains an extension: multiple
prototypes under a bare name can acquire a suffix from the return/first parameter
type. Reusing an existing canonical name requires matching function type and
address space. A collision with a different prototype or non-function global
is a parse error, including unverified parsing, rather than a silently merged
function identity. Use explicit complete intrinsic names where the shorthand's
simple suffix would be ambiguous; general intrinsic-specific mangling remains
separate work.

The reader upgrades legacy five-argument llvm.memcpy.*, llvm.memmove.* and
llvm.memset.* declarations/calls into their canonical four-argument overloads
before final verification, in both reader modes. A bounded internal kind tags
the three families; matching uses their byte-valued symbol names and typed
parameter lists. The discarded alignment becomes destination/source pointer
attributes, with zero removing prior alignment. Integer constants are read as
unsigned at their actual width, including the i32 sign-bit alignment. Other
parameter attributes shift with their arguments, and the removed parameter's
attributes disappear. Foldable alignment expressions use ordinary constructor
materialization; invalid/nonconstant alignments do not bypass checks.

Old declarations are renamed before target lookup, so a canonical overload can
be created or an existing compatible declaration reused. Obsolete declaration
and parameter handles are retired through checked erasure. Canonical modern
memory declarations also receive the known generated parameter/function
attributes, including volatility immarg, pointer access/capture/noalias flags
and memory effects. Generated attributes for other known families use the same
native reset path described below. New declarations use the module program address space; upgraded
calls use the replacement callee's actual address space and fixed prototype.
The conversion follows LLVM's new-call defaults for C convention and no tail
marker, while retaining native instruction identity, metadata, bundles and CFG
destination slots. Deleted function references in metadata become null;
metadata-as-value wrappers retain identity and use an empty metadata node,
following LLVM's metadata deletion canonicalization. This avoids retaining
facts about an obsolete signature. Failure discards the fresh reader-owned
module; the internal operation does not expose a partial module as a public
transformation API.

Legacy unary `llvm.ctlz.*` and `llvm.cttz.*` calls acquire a native `i1 false`
operand, preserving defined zero-input results. Two- and three-parameter
`llvm.objectsize.*` overloads acquire missing `NullIsUnknownSize`/`Dynamic`
flags with false defaults. Object-size names are rebuilt from the actual
integer result and pointer address space, including old typed-pointer names
and noncanonical four-parameter names. Compatible overloads share a canonical
declaration. Fixed and scalable integer/vector overload suffixes are built
from native type properties. Two-parameter `llvm.coro.end` acquires native
`token none`. Modern canonical signatures keep their existing operands.

Both reader modes perform these conversions on their private native module.
They reuse checked call edits and declaration retirement: call/result identity,
surviving source operand slots, bundle slots and metadata remain stable;
obsolete declaration/argument handles disappear and weak metadata references
are cleared. Canonical declaration attributes and new-call defaults follow
LLVM 21; bundles and instruction metadata are deliberately retained. This is
not full output identity with LLVM's assembler, nor a general intrinsic schema.
No printed instruction/type text is used to perform the conversion.

The reader also upgrades obsolete llvm.amdgcn.atomic.inc.* and .dec.* calls
into native atomicrmw uinc_wrap/udec_wrap instructions. The operation, ordering,
volatility, alignment and sync scope use structured IR properties. Ordering
codes follow LLVM's AutoUpgrade.cpp; invalid, unordered, non-atomic and dynamic
inputs become seq_cst. The obsolete scope operand is ignored in favor of agent;
volatility is false only for an integer zero. Default alignment is the stored
value's size, independent of ABI alignment overrides. Instruction/result identity
and pointer/value operand slots survive conversion; old call-only operands and
attributes disappear. Debug and annotation attachments survive, while other
call-specific metadata facts are dropped. Malformed calls and invoke/callbr
forms are rejected instead of replacing a terminator with an ordinary atomic.
Retired declaration metadata uses the shared weak-reference repair above.

Same-type constant bitcasts normalize to their input, including function/global
pointers and vector or symbolic integer expressions. Parser temporary cleanup
protects the returned input graph until its eventual user is linked; native
materialization retains the original constant and lets callers choose its uses.
This also exposes direct callees hidden behind no-op constant pointer casts.

LLVM's Bitcode/upgrade-memory-intrinsics.ll and Bitcode/amdgcn-atomic.ll now
roundtrip through verified native parsing. Other intrinsic upgrades and general
remangling remain pending.
Historical .ll descriptions used only to build/document .bc fixtures need
separate classification from tests that actually read the text: a positive RUN
annotation alone does not establish current text validity. Source references:
lib/IR/AutoUpgrade.cpp, lib/IR/Function.cpp, lib/IR/Module.cpp,
lib/IR/Metadata.cpp, include/llvm/IR/Intrinsics.td and IntrinsicInst.h.

## Ownership and identity

An editable module owns arenas for functions, blocks, instructions, values,
and operand slots. Handles such as `ValueId` and `InstructionId` contain an
arena identity and a slot number. They are stable for the life of the module;
erased objects leave tombstones. No `Rc<RefCell<_>>` or borrowed pointers are
needed, and a handle from another module is rejected.

Every entity usable as an operand has a `ValueId`: globals, functions,
arguments, basic blocks, instruction results, and constants. The value stores
its type, a `ValueKind` tag, and reverse uses. A separate module-owned map
assigns optional byte-valued debug names to value handles. Quoted numeric
names are distinct from numeric source slots. Source slots are discarded once
references resolve; the printer derives fresh slots in a temporary context.
Removing a name, inserting an unnamed instruction, or erasing an instruction
therefore needs no stored-number repair. The tag
lets a pass distinguish an argument, block, instruction result, constant, or
global without interpreting the printed name. Void instructions
have an `InstructionId` and no result value. An instruction stores ordered
`OperandId`s, not names. Each operand slot stores its owner, position, and
`ValueId`. A repeated operand creates two distinct uses.

```text
ValueId -> Value { type, kind: ValueKind, uses: [OperandId] }
Module.names: ValueId -> optional printed name
OperandId -> Operand { owner: InstructionId | GlobalId | Constant ValueId, position, value: ValueId }
InstructionId -> Instruction { opcode, parent: BlockId, operands, result }
```

`Module::values()` borrows all live arena values in allocation order, including
unused constants and metadata wrappers. `Module::operands()` similarly borrows
all live operand slots, including unfilled slots during staged construction.
Both skip tombstones, support reverse iteration, and allocate no snapshots.
Their order is context allocation order, which differs from program layout and
can differ from an owner's input order after role-preserving edits. Collect
handles into a worklist before mutating the module; stable handles remain valid
until explicitly erased. New values are not part of that collected snapshot.

`value_operand_owner(value)` returns its User-like role, if any.
`value_operands(value)` gives ordered input slots, or an empty iterator for
arguments, basic blocks and inline assembly. Function inputs are only their
prefix/prologue/personality slots; function bodies and block contents are
containers, not operand edges. Literals and external globals retain a user role
with zero input slots. `owner_operands(owner)` handles every owner tag uniformly,
including void instructions, metadata nodes and debug records without result
values. These borrowed iterators are allocation-free, double-ended and fused.
Metadata yields only typed LLVM value fields, preserving sparse field indices;
MetadataId references, attachments and container membership are separate graph
edges. Unfilled declared inputs retain their slots and have `operand.value ==
None`. Unresolved metadata reports InvalidMetadata; reserved field slots become
owner inputs when their fields are installed. Queries reject foreign/erased
handles and a Constant owner tag applied to a non-constant value. They inspect
the current structures; semantic verification remains a separate operation.

The module is the only writer of links. Global initializers and aggregate
constant elements and GEP constant expressions use the same operand and reverse-use mechanism as
instructions. `set_operand` removes the old reverse
use, changes the slot, and registers the new reverse use. `replace_all_uses`
does the same for every slot and checks type compatibility. Erasing an
instruction requires its result to have no uses and disconnects its operands.
`set_operands` updates a related set against its final state, supporting changes
such as replacing both comparison inputs with a different integer width or
retargeting both inputs of a block address to another function. Validation
failure restores links, reverse-use order, and formatting hints. RAUW uses this
batch operation, so shared constant inputs change together. Edits to constants
also validate their dependent constant and instruction users, including GEP
struct selectors and shuffle masks. CFG/dominance repair remains the pass's job.
`value_uses(value)` returns owned `ValueUse` snapshots with the operand handle,
referenced value, owner tag, and owner-local index in current reverse-use order.
Two inputs of one instruction remain two uses. `value_users(value)` returns
distinct immediate `OperandOwner`s in first-occurrence order, including
constants, symbols, metadata, and debug records. It does not flatten metadata
wrappers: a debug record can use a metadata value which itself uses an LLVM
value. Query that wrapper to inspect the next layer. Snapshots survive edits
as records of the old state; resolve their operand handles again for live
links (erased slots report the ordinary handle error).
`replace_uses_where(old, new, predicate)` filters original uses while passing
the unchanged `&Module` and each snapshot to the predicate. It then applies
all selected changes in one ordinary operand transaction and returns their
count. Related constant inputs therefore validate against their final state,
with full rollback on failure, while unselected executable/debug/metadata uses
remain unchanged. Types and handles validate before filtering; self-replacement
returns zero without calling the predicate. Traversal overhead is linear in the
number of uses, apart from predicate and validation work. Queries avoid
allocating a full use-snapshot vector when only distinct owners or selected
assignments are needed.
`clear_operand` disconnects one input while retaining its slot; an instruction
can also drop all input references for teardown. Batch instruction erasure
first rejects every result use outside the selected set, then disconnects the
set and erases it. This permits dead SSA cycles without leaving dangling
reverse uses, while protecting external executable and debug uses. Cleared
inputs are an intermediate state and must be filled or their owners erased
before semantic verification.

`set_phi_incomings(phi, &[(value, predecessor), ...])` replaces a PHI's complete
ordered input list atomically, including changes in its length. Result identity,
position, name, fast-math flags, and metadata stay intact. Operand handles survive
by position; extra slots are added or retired, and retired handles are not
recycled. Failure preserves links, use ordering, metadata, and formatting hints;
an identical list is a no-op. Types and function scopes are checked, and repeated
predecessors must carry identical values. Empty lists and self/forward references
support staged construction. The operation does not alter terminators or infer
CFG edges: passes repair edge multiplicity, PHI placement, and dominance before
module verification. An empty PHI is complete only in a predecessor-free block.
The existing `append_phi_incoming` and `remove_phi_incoming` remain available
for incremental edits; complete replacement can also fill previously unfilled
operand slots. This uses the same link/shape transaction as ordinary instruction
rewrites, while keeping the PHI's operation and caller-managed properties.

`begin_function_definition(function, entry_name)` turns an existing declaration
into a definition and returns its empty entry block. The caller then emits its
instructions and terminator before verification. Function/value/argument handles,
signature, attributes/groups, calling convention, metadata, module item order,
callers and existing use-list hints survive the transition. Ordinary subsequent
operand/instruction edits retain their usual hint-invalidation rules.
`begin_function_definition_with_properties` validates properties against the
final definition state in the same transaction; this supports changing an
extern_weak/dllimport declaration to an internal definition, or adding comdat
membership while defining it. Address-space changes with live function-value
uses remain rejected. All checks precede allocation; failures preserve the
complete prior graph, and existing definitions cannot be begun a second time.
Foreign and stale handles retain checked errors.

`delete_function_body(function)` performs the reverse transition while keeping
the function symbol, arguments, signature, attributes/groups, calling convention
and callers. It retires all blocks (including entry), instructions, debug records,
body-dependent constants and value wrappers when their users belong to the
removed graph. Function-data inputs (prefix/prologue/personality) and function
metadata attachments are detached. Ordinary input constants and context metadata
nodes survive. Wrappers scoped only through retained arguments/function identity
can survive; context metadata that still references erased locals pins the body
until explicitly repaired. External blockaddress users likewise prevent removal.
Aliases and ifuncs reached through constant users require a definition and pin it
even when no ordinary callers need the body. Failure preserves the full graph.

Default declaration properties use external linkage and clear comdat membership.
`delete_function_body_with_properties` validates final declaration properties
atomically. The function/value/argument handles, symbol name and module item
position survive; local handles retire without slot reuse, retained reverse uses
keep their relative order, and body-scoped use-list directives are discarded and
detached. Other use-list hints expire on successful teardown. Declarations are
no-ops under the default operation; the joint variant can edit their properties.
The returned count is retired blocks, so a staged empty definition can become a
declaration with count zero. Unfilled staged bodies can be torn down. Combine
deletion with begin_function_definition to replace a body through native APIs.
Whole-function erasure remains separate.

Function property setters, definition transitions and final verification share
linkage/storage validation. Declarations require external or extern_weak linkage;
definitions exclude extern_weak, and common/appending are invalid for functions.
Declarations and available_externally bodies cannot belong to comdat groups.
Local linkage requires default visibility/storage; dllimport requires default
visibility, no explicit dso_local and a declaration or available_externally body.
Dllexport excludes hidden visibility. Alignment, address spaces, comdat ownership
and existing ifunc-resolver linkage restrictions remain checked.

`erase_function_declarations(&[functions])` removes a checked declaration set;
`erase_function_declaration(function)` handles one. Definitions, including staged
definitions without blocks, require a different operation and are rejected.
Function, argument and owned function-data input handles become tombstones;
function arena slots are not reused and iteration skips them. Function-data
references within the selected set may be removed together. Every outside
value use, including metadata/debug wrappers, prevents the edit. Context
metadata wrappers explicitly scoped to a selected function also pin it even
without operand uses; callers retire or repair these first. Declaration
metadata and attribute groups remain separately context-owned after detachment.

All checks precede mutation, including symbol-index and reciprocal input-use
checks. Failure and empty selections preserve arenas, names, links, hints and
ordering. Actual edits free the symbol names and discard use-list hints;
directives scoped to a retired function are discarded and their scope cleared,
including incomplete directives with no target yet. Surviving handles and use
order stay intact. Callers can retarget a call, remove orphaned constant users,
and then retire an obsolete intrinsic declaration before creating/reusing its
replacement. Erased values' type annotations no longer participate in type
binding or verification; surviving staged values still require their missing
definitions. Global-variable and indirect-symbol erasure share the transaction
described below.

`erase_functions(functions)` removes complete definitions and declarations;
`erase_function(function)` handles one. This includes entry blocks, arguments,
instructions, debug records and function-data inputs. Recursive calls and
references among selected functions disappear together. The operation discovers
transitive constant and metadata-value users of erased values, including
blockaddress expressions, no-op native constant casts and wrappers used by debug
records. These dependencies can retire only if all their users are inside the
selected graph. Wrappers explicitly scoped to erased functions also retire,
including unused wrappers with no operand links. Context metadata nodes and
unrelated input constants remain context-owned. A surviving call, global,
metadata node or other outside use rejects the whole edit; callers must repair
such references first. Nothing is implicitly replaced with undef or null.

Preflight checks function/block/item ownership, value kinds, input slot indices
and reciprocal links before changing any arena. Erasure filters each affected
reverse-use list once, preserving retained-use order. All owned value, block,
instruction, debug, wrapper and operand handles become tombstones; surviving
handles retain identity. Symbol names become available for new allocations,
which do not recycle retired handles. Scoped source use-list directives are
invalidated and their scope cleared, including pending directives. Empty edits
and failures preserve state. Staged definitions without blocks are supported;
the declaration-only API continues to reject definitions.

`erase_global_values(values)` extends that transaction to mixed sets of function,
global-variable, alias and ifunc values. This permits removing a function together
with its alias/global initializer users, or mutually recursive global initializers.
Only these three `ValueKind` categories are accepted; other native values return
`InvalidGlobalValue`. The return count includes distinct selected symbols, not
transitive context dependencies. `erase_globals` / `erase_global` and
`erase_indirect_symbols` / `erase_indirect_symbol` are typed conveniences;
`erase_functions` now uses the same shared implementation.

Global and indirect-symbol arenas now also keep vacant retired slots. Accessors
reject old IDs, iterators skip them, and new allocations never reuse them. Input
slots retire and reciprocal uses are filtered without disturbing survivors.
Context metadata nodes, attribute groups, comdats and ordinary input constants
survive; metadata/debug users must be explicitly repaired before erasure. The
operation can tear down staged unfilled initializers/targets. Failed and empty
edits preserve names, items, links and use-list directives; successful edits
invalidate installed directives and clear scopes owned by erased functions.
Unfinished module-level directives without targets remain staged.

`set_global_initializer(global, Some(value))` promotes a declaration or replaces
an existing initializer without replacing the global/value handles, its symbol
name or item position. Existing slots are reused, including staged unfilled
slots. `None` demotes to a declaration and retires the initializer slot; later
promotion gets a fresh slot. Alignment, mutability, attributes and metadata stay
attached to the same object, and incoming users retain their operand links.

`set_global_properties_and_initializer(global, properties, initializer)` checks
linkage and initializer against the final state as one transaction. This permits
promoting an external declaration to an internal definition and demoting an
internal definition to an external declaration without exposing an invalid
intermediate configuration. Address space and value type remain fixed; changes
to the former require replacing the pointer value, as with set_global_properties.
The existing property checker is shared; this API does not complete LLVM-wide
global linkage/attribute/intrinsic verification.

Initializers accept constant values and global/function/alias/ifunc addresses of
the declared value type. Local values, foreign handles and nonconstant value
kinds such as inline assembly are rejected. The same initializer-kind check
applies to ordinary operand assignment and verification. Preflight also checks
slot ownership/index and reciprocal links. Failed edits and no-ops preserve
state and hints; successful edits update reverse uses without reordering retained
links and invalidate installed use-list directives. Ordinary old input constants
are retained for explicit later cleanup.

Global validation requires common definitions to be mutable, have a known null/
positive-zero initializer and have no comdat. Appending definitions require array
value types, resolving named aliases when available. Declarations and
available-externally definitions cannot have comdats. These checks are shared by
construction, property edits, initializer edits and verification. Transitive
constant operand edits and comparison-predicate changes recheck affected users
against the final graph and roll back if a common initializer stops being zero.

`set_global_constant(global, bool)` changes mutability with the same shape checks;
it preserves value/operand identities, uses and use-list hints. A common global
cannot be marked constant.

`constant_is_null_value(value)` provides a native, nonmutating classification:
`Some(true)` for null/positive zero, `Some(false)` for known non-null constant
forms (including undef/poison as LLVM's isNullValue does), and `None` for an
unevaluated expression. It memoizes aggregate/data/splat traversal and recognizes
supported integer folding, null-preserving casts and zero-index GEPs from null.
Negative floating zero is not null. Unknown expressions do not satisfy the
common-global proof; missing links and invalid/foreign handles are errors.
This is not a runtime value-range proof for undef, poison or symbolic addresses.
Full target-dependent and floating constant folding remains open.

Supported native scalar constant DAGs now print in their normalized form on
the first print: for example `sub (i32 1, i32 1)` prints as literal zero. Printing
borrows the module and preserves native constant/value/operand identities, caches,
uses and hints. Symbolic/unsupported expressions retain their structured spelling;
full pointer/vector/floating constructor canonicalization remains incomplete.

`erase_blocks(blocks)` removes a checked set of non-entry blocks, including
their instructions and debug records; `erase_block(block)` handles one block.
Repeated IDs are ignored, and batch erasure returns the distinct block count.
The block arena leaves tombstones, so surviving handles and function block
order remain stable and later insertions never revive erased handles. Erasure
also invalidates block labels, instruction results, operand slots, and debug
record handles, and removes their names. Empty blocks under construction can
be discarded through the same API.
All checks precede mutation. Block-label and instruction-result uses must be
owned by instructions/debug records in the selected set, allowing internal
CFG and SSA cycles. An outside CFG edge, PHI predecessor/value, blockaddress,
metadata, or debug-wrapper reference prevents deletion with `LiveUses`.
Wrappers are independent graph objects even if a selected record is their
only consumer; the caller must repair their value references first. The entry
block is protected with `InvalidEntryBlock`; the API does not turn a definition
into a declaration or choose a new entry. A pass can repair outgoing PHIs with
the existing edge helpers before erasing a dead region. Successful deletion
does not imply that an arbitrary selected region was semantically removable;
the transformation still proves that condition.

`set_block_order(function, blocks)` replaces layout with an exact permutation
of the function's live blocks. `move_block_before(block, anchor)` and
`move_block_to_end(block)` are conveniences within one function. Instruction
lists, operands, PHIs, debug names, and blockaddress constants retain their
identities. Printing derives new unnamed slots from the new layout, so numeric
block references need no rewrites. An identical order preserves use-list hints;
a real layout change invalidates them. Duplicate/omitted blocks report
`InvalidBlockOrder`; foreign, erased, and cross-function blocks retain their
usual errors. Checks precede mutation.
When the first block changes, linked terminators are required to check the new
entry's CFG predecessors. The entry must have none, must not begin with an EH
pad, and must not have a live blockaddress. These entry constraints are also
verified for parsed/native modules. Adding a prologue and then moving it first
can repair a staged old-entry predecessor. Passes prove the entry change's
meaning and repair dominance; ordinary non-entry layout edits also work during
construction without requiring completed terminators. Empty declaration layouts
are valid no-ops.

`constant_is_used(value)` follows constant users to an instruction, global,
function-data, or indirect-symbol user, matching LLVM's Constant::isConstantUsed.
Constant, function, global, and indirect-symbol roots are supported. Metadata
uses and chains ending only in unused constants do not count. This iterative
query follows current links, handles shared graphs without repeated traversal,
and does not prove execution reachability. Entry blockaddresses use this rule:
an unused constant chain is allowed; publishing it in a global or instruction
is rejected. Merely observing a nonempty immediate use list is insufficient.

The current verifier checks both sides of every link, ownership, opcode
operand counts and types, phi/predecessor consistency, and SSA dominance for
reachable uses. Reachable same-block uses require the definition to come first;
phi values are checked on their incoming edges. Every definition dominates an
unreachable use, including self and forward uses, following LLVM's policy.
Basic block targets and phi incoming blocks are operands as well, so CFG
edits cannot silently leave label references stale.

### Reusable CFG analysis

`Module::control_flow_graph(function)` builds a borrowed `ControlFlowGraph` with
successor and predecessor slices for every block. Queries preserve successor
operand order, predecessor function order, and parallel edge occurrences.
The view exposes `function`, `entry`, `blocks`, `successors`, `predecessors`,
`dominator_tree`, and `reachable_without_edge(source, occurrence)`. The last
query removes one occurrence for reachability analysis while preserving other
parallel occurrences; it does not mutate the module.

The module borrow prevents edits while the view is in use. Terminator targets
must be linked, but ordinary instruction inputs can remain under construction.
Declarations have no entry or blocks and return no dominator tree. Queries for
foreign or other-function blocks fail. Owned analysis results should be
recomputed after edits that change their assumptions.

Verification reuses one CFG view per function for PHI multiplicities, entry
constraints, dominance, and call-result availability. This avoids rebuilding
predecessors by scanning the entire function separately for every block.
The first block may not have predecessors, including edges from unreachable
blocks; the check follows function order/identity rather than debug names.

`Module::dominance_info(function)` and `ControlFlowGraph::dominance_info()`
build a reusable, immutable `DominanceInfo` view with a borrowed module, one
dominator tree, cached CFG successors, instruction positions, and cached invoke
normal-edge dominance.
`value_dominates_use(candidate, slot)` checks candidate availability without
changing the slot or requiring it to be filled. Type compatibility remains a
separate operand-assignment check. PHIs use their incoming predecessor; label
slots denote the same incoming-edge location. Non-instruction operand owners
return `InvalidDominanceUse`; foreign/cross-function handles are rejected.

`Module::operand_use_block(slot)` exposes this location without constructing a
dominance analysis. Ordinary slots use their owner's block; PHI value/label
pairs use the incoming predecessor. Value slots may remain unfilled, while
predecessor slots must resolve. Reciprocal owner links and function scope are
checked; this query does not imply reachability or type compatibility.
Counter-use classification and invariant-fixup collection share this API.

`insertion_point_dominates_use(before, slot)` asks whether an ordinary result
inserted immediately before an instruction would dominate the use. A point
before the user itself is sufficient; a point before a predecessor terminator
can feed a PHI edge. Unlike an invoke result, an ordinary result before invoke
can reach its unwind path. Unreachable uses follow the same policy as existing
value queries. This proves dominance only, leaving insertion legality and
speculation safety to the caller and checked editors.

`value_available_on_edge(candidate, source, successor_index)` checks a proposed
PHI input before any PHI exists. Successor indices distinguish parallel edges.
An invoke's result is available on its own normal edge, even when a bypass
prevents it from dominating the destination, and unavailable on its unwind
edge. Further edges require the normal edge to dominate their source. Callbr
results are available on every outgoing edge. Missing edges and foreign or
cross-function handles are rejected; unreachable source edges allow local
self/forward references. Type and PHI-placement checks remain separate.

Unreachable uses permit self/forward references; unreachable definitions cannot
feed reachable uses. `invoke` results exist only along their normal edge;
`callbr` results are available along all outgoing edges and use ordinary
instruction dominance, following LLVM's implementation and tests. Invoke edge
dominance uses predecessor/tree checks, including parallel edges and dominated
backedges, rather than repeating graph reachability searches. Terminators must
be in final positions, but ordinary body slots may remain staged. The verifier
uses the same value-availability queries as transformations. The underlying
tree is available through `DominanceInfo::dominator_tree()`; empty functions
have no tree. Module borrowing prevents edits while an analysis view is live.

`dominance_frontier(block)` returns unique frontier blocks in function layout
order, ignoring unreachable predecessors. It traverses the selected dominator
subtree iteratively; unreachable blocks have empty frontiers.
`iterated_dominance_frontier(definitions, live_in)` identifies PHI placement
blocks, optionally pruned by a live-on-entry block set. Liveness prunes further
propagation as well as returned blocks; an empty live-in set returns no sites.
Duplicate inputs are ignored, unreachable seeds contribute nothing, and foreign
or cross-function blocks fail even when a seed/live-in set would be unused.
Defining blocks can themselves need PHIs through backedges. The depth-priority
subtree algorithm follows LLVM's IDF traversal without building all blocks'
potentially quadratic frontier tables. These queries preserve graph handles
and use lists; inserting PHIs, selecting incoming values (including invoke-edge
availability), and rewriting uses remain the transformation's job.

### SSA reconstruction

`Module::repair_ssa_uses(function, ty, definitions, uses)` reconstructs selected
instruction operands from `(BlockId, ValueId)` definitions available at block
ends. Ordinary selected uses read the block's incoming value; PHI value operands
read the incoming predecessor's outgoing value. This follows LLVM's
SSAUpdater::RewriteUse convention: a definition in the ordinary user's own
block is considered after that use. Assign local uses after a definition
directly with `set_operand`/`set_operands`.

The helper computes live-in blocks, pruned iterated dominance frontiers and
incoming/outgoing values, then simplifies equal-input/self-referential PHI
equations before allocation. Missing paths yield `undef`, matching LLVM's
SSAUpdater. New PHIs are unnamed, returned in block layout order, and preserve
parallel predecessor occurrences. Existing instruction/result/operand handles
survive; only explicitly selected operands are rewritten. Pointer, FP, vector
and aggregate values use the same path. Token/metadata types cannot form PHIs.

CFG targets and selected operands must be linked, but input SSA may be broken
at the selected uses. Conflicting definitions for a block report
`InvalidSsaDefinition`; foreign/cross-function definitions and operands fail.
Registered values must be available on all outgoing edges. An invoke result
cannot be registered at the invoking block's end, but can be registered in its
dominated normal destination. Metadata/debug/constant owners and CFG labels
are not rewrite targets. Post-edit instruction contracts, including immarg and
musttail neighbors, are checked before success. Errors restore arena lengths,
block instruction/items order, literal interning, operand links, reverse-use
order and print hints. No-op repairs retain active use-list directives.
Unrelated staged IR still requires caller verification.

For a diamond with definitions in `left` and `right`, a pass can repair the
return operand using:

```rust
let phis = module.repair_ssa_uses(
    function, ty, &[(left, left_value), (right, right_value)], &[return_slot],
)?;
module.verify()?;
```

Native LCSSA uses this helper for downstream merges and outside predecessor
inputs after constructing explicit exit boundaries.

### Natural loops

`Module::loop_info(function)` builds a borrowed `LoopInfo` containing one CFG,
shared value-dominance analysis and a forest of natural `Loop` records. Loop
identity is the header's `BlockId`; `loop_for_header` and `innermost_loop` check
module/function ownership. `loops()` follows header layout order; `parent()`
returns an enclosing header and `depth()` starts at one. Membership includes
nested loops, and block lists follow function layout even after reordering.

Backedge discovery uses dominance and reverse CFG traversal, including natural
subloops within irreducible regions. Unreachable cycles are omitted. General
irreducible regions require CFG cycle analysis. `backedge_sources()` and
`outside_predecessors()` retain parallel occurrences. `predecessor()` finds a
unique outside block, `preheader()` additionally requires one edge and a
hoistable terminator, and `latch()` requires one backedge occurrence.
`exit_blocks()` and `has_dedicated_exits()` expose exit structure. CFG targets
must be linked and terminators in final positions; ordinary body operands may
remain staged.
The module borrow prevents mutation while this view is live. Collect header
handles and rebuild the analysis after edits. Recurrence analysis, loop
preparation and LCSSA share these queries and their cached dominance data.
`is_lcssa_form(header)` returns `Some(true/false)` for a natural loop or `None`
for a non-loop header, with the same ownership checks as loop lookup. Ordinary
reachable instruction uses must stay in the loop; PHI values are read on their
predecessor edges. Metadata/debug references and unreachable uses are ignored.
Token results are excluded, following LLVM's default LCSSA convention, because
they cannot be merged through PHIs. This checks form separately from type,
PHI-edge multiplicity and SSA dominance verification.

### General cycles and irreducible regions

`Module::cycle_info(function)` builds a borrowed `CycleInfo` for all reachable
cyclic regions, including irreducible cycles and their nested subcycles.
`cycles()` and `roots()` follow header layout order; `cycle_for_header` and
`innermost_cycle` validate module/function ownership. A `Cycle` exposes its
header, layout-ordered blocks, membership, entries, parent/child headers and
one-based depth. Entries are unique blocks, with the header first;
`is_reducible()` means that it has exactly one entry. Parallel edges do not
duplicate entries. Unreachable cycles are omitted, but an unreachable incoming
predecessor still makes its destination an entry, following LLVM CycleInfo.

This uses LLVM's reverse-successor DFS order and bottom-up backedge discovery.
Discovered child cycles are absorbed as complete regions, preserving the
innermost membership map and caching current outermost membership. Discovery,
parent-depth computation and enumeration are iterative. It is separate from
the older generic Python-style header-removal analysis and from dominance-based
natural loops. In an irreducible cycle the selected header depends on DFS order
and need not dominate the region; changing successor order may change the
forest on the next rebuild. The forest is suitable for convergence cycle rules
as well as analyses that must account for irreducible control flow.

Like the natural-loop view, it requires linked CFG targets and a valid entry
without predecessors; ordinary body operands may remain staged. Declarations
have empty forests. The immutable module borrow prevents edits while the view
is live. Rebuild after CFG edits; existing block handles remain valid.

### Named operand roles

Common instruction views expose roles without repeating operand offsets:

- `branch_operands` returns `BranchOperands::Unconditional` or `Conditional`,
  with named condition and destination slots. `destinations()` yields targets
  in true/false order, retaining parallel edges.
- `switch_operands` separates condition and default destination from `cases()`.
  Cases have named value/destination slots; `destinations()` includes the
  default first. Case iteration supports exact length and reverse traversal.
- `phi_incomings` iterates named value/predecessor pairs, including repeated
  predecessors, with exact length and reverse traversal.
- `gep_operands` exposes the base slot and ordered index slots. Source type
  and flags remain in `gep_properties`.
- `call_operands` separates callee, ordinary arguments, flattened bundle inputs,
  and destinations for call/invoke/callbr. `bundle_inputs(index)` continues to
  expose each individual bundle. Destinations are empty for call, normal/unwind
  for invoke, and default/indirect for callbr.

`Instruction::operand_roles()` provides a unified `InstructionOperands` enum
for every instruction family currently supported by the primary graph. It
includes named unary/binary/select fields; aggregate and vector lane roles;
allocation counts; memory addresses, stored values, cmpxchg expected/replacement
values; and exception parents, arguments, handlers, unwind destinations, and
resume values. Existing branch/switch/GEP/call views are variants of this enum.
PHIs use a copyable `PhiOperands` view whose `incomings()` yields the same
borrowed pairs as `phi_incomings()`.

Construction and the unified view share `InstructionForm`'s operand-count
classifier. The view matches every form exhaustively, so adding a supported
form requires an operand-role implementation. Result/operand type validation
still belongs to the module. Calls and catchswitch require initialized
properties to distinguish their variable role segments; other views can expose
slots before properties or inputs are filled.

For example, a pass can match `InstructionOperands::Store { value, address }`
and edit those slots through `Module::set_operand` without relying on numeric
positions. Values are resolved on demand, so saved slot handles continue to
reflect replacement and survive arena growth. The printer uses these roles for
selects, aggregate access, allocation counts, loads/stores, and atomic updates;
store sizedness and catchswitch handler queries use them as well.

These views borrow existing slots and do not allocate or cache resolved values.
Use `Module::operand` to resolve a slot and `set_operand`/`set_operands` to edit
it. Copying a handle out of a view permits subsequent module edits; surviving
handles retain identity. Iterators borrow the instruction's storage rather
than a temporary view wrapper. A wrong opcode or incompatible shape returns
`None`. Staged construction may expose unfilled slots and empty PHIs; call
views additionally require initialized call properties. These accessors do not
replace semantic verification. CFG queries and edits, switch/PHI printing,
call destination lookup, and scalar GEP decomposition use these views.

`Opcode` exposes enum-based arithmetic, cast, shift, comparison, call-like,
and commutative classifications. `is_unary_operator` means LLVM unary
arithmetic (`fneg`), rather than every instruction with one input;
`is_binary_operator` covers integer/floating arithmetic, excluding comparisons,
memory operations, and aggregate insertion. Integer and floating binary
subclasses and casts also drive the shared `InstructionForm` classifier.
`fixed_operand_count()` describes linked graph slots, excluding indices held in
typed properties such as extractvalue/insertvalue paths. `None` means a variable
form or currently reserved instruction spelling; it does not permit arbitrary
counts. Ret/br/alloca and calls still need their form/property checks. The
exhaustive fixed-count match requires an explicit choice when adding an opcode.
`Opcode` is a closed Copy enum with no string-valued fallback. `Opcode::ALL`
enumerates the 67 supported/reserved instruction spellings, including ptradd;
it is not a list of supported native constructors. Assembly directives are
module/function data, not opcodes. `Opcode::from_keyword` returns Option for an
exact keyword without allocating a sentinel; FromStr returns ParseOpcodeError
for an unrecognized spelling. Only diagnostics retain that spelling. The old
infallible From<&str>, Unknown variant and directive variants are removed.
These queries do not choose an instruction-data variant, infer types, establish
speculation safety, authorize reassociation, or discard arithmetic flags.

`Type::validate` checks structural type rules without a module: integer width
and address-space limits, nonzero bounded vector counts, contained-type kinds,
and function type structure. It returns a `TypeValidationError` describing the
failure. `is_first_class` and `is_valid_return_type` classify the outer kind,
following LLVM's predicates. Named references remain leaves in these checks;
resolving aliases and determining whether a type is sized require module context.
The type reader validates before upgrading legacy pointers. Module builders
and property setters reject invalid structural types before allocation or edits,
and module verification rechecks stored types. Typed function constructors,
global definition/declaration helpers, `add_constant`, and `add_inline_metadata`
return `Result`;
`add_function`, which creates a void signature, remains infallible. This is
structural validation, not complete verification of type uses or named types.

Instruction construction also checks result kinds before allocating: a present
result must have first-class type (`void` is represented by no result handle),
metadata results are restricted to call/invoke, and PHIs/selects cannot return
tokens. Instruction form queries and verification recheck the same rules after
resolving known aliases. Unknown named types remain available during staged
construction, but verification requires their definitions; defining an alias
later cannot bypass the result-kind rules. Aggregate values and `freeze token`
remain supported, as do token results of intrinsics and exception pads.

`Module::resolve_type` inspects a named body's outer type and reports missing
names or cyclic aliases. Opaque declarations have no body to expand; resolving
a body does not change nominal identity in the module. `Module::validate_type` checks
contained-type kinds after alias resolution and permits recursive identified
structs while rejecting cycles made only of non-struct aliases.
`type_size_kind` returns `Fixed`, `Scalable`, or `Unsized`, and `is_type_sized`
accepts either sized category. This needs no data layout and does not imply a
numeric byte size fits in the layout calculator. Homogeneous structs of identical
scalable vectors are sized; mixed or nested structs containing scalable data
are unsized. `contains_scalable_type` examines storage aggregates without
looking through pointers. Target extension sizedness follows the local LLVM
layout rules for `spirv.*` and `aarch64.svcount`; other extensions have an
unsized void layout.
`Type::target_extension_info()` additionally exposes `TargetExtensionInfo`:
the layout type, `has_zero_initializer` and `can_be_global` are independent
properties. In particular, `spirv.Image` has pointer layout and global-storage
permission but forbids zero initialization; other `spirv.*` types have both
permissions. `aarch64.svcount` permits zero but not global storage. Unknown
extensions have neither permission, and ordinary types return `None`.
The fragment literal reader and native constant construction reject forbidden
zero initializers while preserving undef/poison. Global construction rejects
disallowed direct target types. Final verification checks constants and global
storage after resolving named aliases, so forward spellings cannot bypass the
properties. These rules apply to the direct target extension type, following
LLVM's property checks; no recursive aggregate restriction is inferred.
Module verification checks named references and typed annotations, rejects
unsized alloca/load/store/GEP uses, and rejects scalable global storage and
GEP instructions targeting structs containing scalable vectors. Opaque global/function
declarations remain valid. Complete type-use and attribute placement
verification remain ongoing work.

Named declarations have stable, module-checked `NamedTypeId` handles.
`Type::Identified(NamedTypeId)` references nominal structs by identity, independent
of printed names. Non-struct reader aliases (integers, vectors, arrays, pointers,
and functions) are transparent: their uses normalize to the underlying type.
An alias to an identified struct resolves to that struct's handle. Declaration
handles remain available for names and printing even for transparent aliases.
The primary parser normalizes stored types before deferred operand resolution.
Native builders bind known reader-style names at
their boundaries, including nested types, properties, and attributes; a newly
declared type also resolves earlier staged references. `Type::Named` remains
the unresolved standalone type-reader form. `bind_type` binds a
standalone type, expanding transparent aliases, and `bind_type_names` normalizes
stored annotations after a preflight, rebuilding literal interning keys without changing value/operand
handles. Unverified parsing binds known names while retaining missing names
for diagnosis; verified parsing requires every name to resolve.

`llvm_print::display_type(&module, &ty)` checks ownership and returns a formatter
with the module's declaration namespace, and `llvm_print::display_named_type`
formats a checked declaration handle directly. The
primary printer uses these interfaces throughout type definitions, signatures,
constants, typed attributes, metadata, and instructions. Nested formatting
retains that context and preserves nominal struct references. Transparent alias
uses have already been expanded at construction or binding boundaries.
Standalone `Type::Display` remains available for unbound reader
types. For an identified handle without a
module it produces a diagnostic spelling, not LLVM assembly; use
`llvm_print::display_type(&module, &ty)?` for assembly. The semantic
`Module::validate_type_structure` query checks structural validity and handle
ownership while permitting staged unresolved names; full `validate_type`
additionally resolves declarations and checks aliases.

`declare_struct` creates an opaque declaration; `named_type_ref` gives its
`Type::Identified` reference, and `define_struct_body` fills it once with packed or
unpacked fields. Referenced declarations must exist but may remain opaque,
allowing mutual recursion and staged construction. Failed fills preserve the
declaration, and neither a successful fill nor arena growth changes its handle
or module item position. Module queries read the current body immediately.
`DataLayout::for_module` captures a snapshot of type bodies; rebuild it after
filling a body. Completed transformations must verify their type uses, since
refinement changes sizedness. `rename_named_type` updates the context name
without changing type identity, value/operand handles, or layout. It binds
stored references first and rejects duplicate names, foreign handles, or
unresolved references before editing the name. Layout snapshots resolve type
handles independently of subsequent name changes.

Declaration names use `TypeName::Named(Vec<u8>)` or `Number(u32)`. `%0` and
`%"0"` are distinct namespace entries, including in the reader, builder,
queries, and layout snapshots. String arguments to type lookup/construction
APIs denote named byte strings: `named_type_id("0")` looks up `%"0"`, while
`named_type_id(TypeName::Number(0))` looks up `%0`. `llvm_parse::parse_type_name`
accepts a spelling without the `%` prefix. Byte names, quoted empty names,
escaping, and the full 32-bit number range are supported; embedded NUL bytes
and larger numbers are rejected.

Comdat declarations use `ComdatName`, a byte-valued symbol without a numbered
namespace. `comdat`, `comdat_id`, and `add_comdat` accept strings, byte
vectors/slices, or a `ComdatName`. Explicit references and implicit membership
by a function/global name use bytes throughout. Numeric comdat names must be
quoted in assembly (`$"0"`); `$0` is invalid. Empty quoted comdat names are
supported with explicit membership, while unnamed globals/functions cannot
use implicit membership. Both type and comdat formatting preserve non-UTF-8
names through LLVM byte escapes, and native name edits reject NULs before
changing the module.

Memberships and definition items carry module-checked `ComdatId` handles.
`named_comdat(id)` reads the group; its `selection_kind` is `None` for an
unresolved reference and `Some(kind)` for a definition. `comdat_reference`
reserves or finds a group, and `define_comdat` fills it once at the current
module item position. `add_comdat` can fulfill a previous forward reference.
The parser supports definitions after their function/global users, including
implicit and byte-valued names, and accepts whitespace around explicit
membership parentheses. `verify_links` checks ownership, name lookup, and
definition items while allowing staging; `verify` additionally rejects
unresolved groups. Unverified printing keeps unresolved memberships without
inventing a selection policy or definition.

`rename_comdat` changes the group name while preserving memberships and
handles; `set_comdat_selection_kind` edits an already defined group's policy.
These edits affect linker grouping/policy as requested by the calling pass.
Foreign handles, duplicate definitions/names, and invalid names fail before
edits. Function/global property setters and global construction also reject
comdat handles from another module, even when the arena slot matches.

`DataLayout::type_size_in_bits`, `type_store_size`, and `type_alloc_size`
return `TypeSize::Fixed(n)` or `TypeSize::Scalable(n)`; the latter means
`n * vscale`. `type_struct_layout` returns `StructLayout<TypeSize>` with
scaled member offsets for homogeneous scalable-vector structs. ABI alignment
remains a fixed byte count. The existing `size_in_bits`, `store_size`,
`alloc_size`, and `struct_layout` methods keep their fixed-size results and
reject scalable sizes. This makes use of a minimum coefficient an explicit
choice rather than an implicit conversion. TypeSize arithmetic checks overflow
and rejects nonzero fixed-plus-scalable sums, which need an affine expression.
Layout resolves named vector element aliases and supports MMX, AMX, and the
shared target-extension layout rules. Existing scalar GEP decomposition and
lowering continue to require fixed layouts.

`DataLayout::preferred_alignment(type)` exposes the preferred byte alignment
separately from `abi_alignment`. Layout entries retain both values, including
LLVM's default i64 ABI/preferred values of 4/8 and aggregate values of 1/8.
Arrays inherit element preference. Struct preference uses the greater of the
aggregate preference and the struct's natural ABI alignment; member preferences
do not change field offsets, and packed struct preference can exceed one byte.
Scalable vectors use their minimum coefficient for vector alignment lookup.
The existing `ve` extension keeps its element-ABI fallback when there is no
explicit vector entry, for both alignment queries.
`pointer_abi_alignment(space)` and `pointer_preferred_alignment(space)` return
the respective byte values with the usual address-space-zero fallback. Preferred
values do not change allocation strides or sizes. As with type-body changes,
rebuild a layout snapshot after changing the module's target layout; old snapshots
retain the old ABI/preferred values. Unsized or unresolved storage types fail
through the same layout checks as ABI queries.

`DataLayout` also retains the target's `n` native integer widths and `ni:`
non-integral address spaces. `native_integer_widths()` exposes the explicit
list; `is_native_integer(width)` tests exact membership and
`fits_native_integer(width)` tests whether some listed width can hold it.
An absent list implies no native widths; alignment entries do not imply
native arithmetic support. Other widths remain valid LLVM integer types.
`non_integral_address_spaces()` exposes the explicit spaces, and
`is_non_integral_address_space(space)` and `is_non_integral_pointer_type(type)`
query membership. The latter tests scalar opaque or legacy typed pointers;
vectors and aggregates containing pointers are not scalar pointers.
Non-integrality does not follow pointer size/alignment fallback. Repeated
directives accumulate and retain their input order and duplicates. These
properties are immutable snapshots too. Existing non-integral pointer casts
remain valid IR, but transformations generally cannot introduce new dynamic
casts or assume stable integer representations solely from the pointer size.

`function_pointer_alignment()` returns a typed `FunctionPointerAlignment`
with an optional byte alignment and `FunctionPointerAlignmentKind`.
`Independent` (`Fi`) specifies a multiple of that alignment independently of
function alignment; `MultipleOfFunctionAlignment` (`Fn`) additionally requires
a multiple of the function's explicit alignment. This target property does not
change pointer storage size, pointer ABI/preferred alignment, or a function's
own alignment. Missing alignment and zero (`Fi0`, `Fn0`) mean unspecified;
the kind is retained even for zero. `stack_alignment` likewise uses `None`
for absent alignment or `S0`. Both directive families accept LLVM's unsigned
64-bit bit counts, convert to bytes, and reject nonzero values that are not
byte multiples and powers of two.
`mangling_mode()` returns `Option<ManglingMode>` for ELF, Mach-O, Windows COFF,
Windows x86 COFF, GOFF, MIPS, and XCOFF. Its `as_str()` gives the data-layout
letter. No mode is inferred from the triple when the directive is absent.
Repeated `F`, `S`, and `m:` directives use the last value. All remain snapshots;
the module keeps its original layout spelling for printing.

Instruction movement preserves result/operand handles and reverse uses, and
stays within one function. These low-level moves may temporarily violate SSA
or instruction placement; a completed transformation must verify the module.
Block splitting moves the suffix, including ordered debug records and the
terminator, into a new block immediately after the original. It inserts a
branch and rewrites successor PHI predecessor slots, including repeated CFG
edges and self-loop backedges. PHI/pad anchors, unterminated blocks, and split
points within musttail return sequences are rejected before mutation.
`split_edge` inserts a branch block after the source and updates destination
PHIs for one successor occurrence, preserving existing instruction/operand
handles. Parallel edges keep separate incoming pairs; the verifier requires
repeated entries from one predecessor to reference the same value. Branches,
switches, and invoke/callbr normal/default edges can be split this way. Indirect
destinations and unwind edges require specialized transformations and are
rejected before mutation. New branches inherit the source debug location.
`phi_incoming_edge(value_slot)` resolves a native PHI value operand to
`PhiIncomingEdge { source, destination, successor_index }`. Parallel occurrences
follow that predecessor's incoming-pair order, independent of other PHIs' pair
ordering. Label/non-PHI slots are rejected; a staged value is permitted when
the predecessor and source CFG resolve. This is a handle query, not a parse or
name lookup.

`split_phi_incoming_edge(value_slot, name)` splits that precise occurrence and
verifies input/output. It preserves every original PHI slot and result ID and
repairs the matching label occurrence in all destination PHIs. Rejected edits
restore block order, operands, reverse-use order, names, arena sizes and active
use-order hints, including a failure after allocation. The transaction is limited
to the existing edge splitter's allocations and CFG/PHI-label edits. Supported
edge kinds are the same as split_edge; unwind/EH and indirect destinations need
specialized transformations. Analyses must be rebuilt after successful edits.

This creates a legal expansion point after an invoke on its normal edge, even
when its destination PHI has only one incoming pair. Before-invoke expansion
cannot read that result. Native application uses phi_incoming_edge to validate
PHI value anchors. Low-level application callers explicitly prepare edges before
capturing analyses. `prepare_lsr_phi_edges(module, function, slots)` accepts mixed
ordinary instruction and PHI value slots, validates every request before edits,
and prepares supported non-header critical edges and result-producing
invoke/callbr normal edges. Shared fixups split one occurrence once; parallel
occurrences retain separate blocks and stable PHI slots. Critical invoke unwind
edges into landingpads use split_landingpad_predecessors. Shared fixups group by
landingpad destination before any edits, so splitting all its predecessors does
not invalidate later requests. Windows funclet and indirect edges remain
unchanged for specialized handling.

Automatic LSR application invokes this phase for selected fixups, then rebuilds
recurrences, candidates, selection and expansion inputs after CFG changes.
`LsrSolutionReport::prepared_edges` records the added blocks. Initial no-use or
no-solution outcomes leave the CFG untouched. A subsequent selection can decline
after preparation; those verified CFG edits remain and contribute to pipeline
change reporting. Detailed target costs remain provisional.
`predecessor_split_slots(source, destination)` returns native successor operand
slots for all supported occurrences from source to destination. It accepts
branch/switch occurrences, invoke normal edges and callbr default edges. The
query checks scope and edge kinds without verifying the whole module or EH
placement. Non-predecessors and unsupported source/edge kinds return
InvalidEdgeSplit. A callbr destination reached by both default and indirect
occurrences is rejected as a whole; grouping must route every occurrence.

`split_predecessors(destination, predecessors, name)` groups all edges from
selected supported sources through a new block immediately before the
destination. Each original PHI retains its result identity and metadata; a
common moved value is forwarded, while differing values get a new merge PHI.
Parallel occurrences remain separate merge-PHI inputs. Original block order,
source operand slots, call properties and metadata (including weights) remain
intact. Invoke unwind and callbr indirect slots remain unchanged. Destination
PHI slots survive by position. Duplicate sources are deduplicated.
The helper verifies input and completed output, and rejects empty groups,
non-predecessors, foreign/cross-function handles, unsupported source/edge kinds
and EH-pad destinations before allocation. It supports the grouped PHI repair
needed for shared loop preheaders, latch merging and dedicated exits. The
`split_predecessors` example exposes it for inspecting individual CFG edits.
`split_landingpad_predecessors(destination)` handles Itanium-style unwind
predecessors. Each invoke gets a new landingpad/branch block with copied cleanup,
catch/filter clauses and attachments. `LandingPadSplit` records its source,
block and copied landingpad. All predecessors are split, rather than selecting
a subset. The original landingpad becomes a PHI of copied exception results;
its instruction/result/name and existing uses survive. Existing destination PHI
value/label slots are preserved and their labels change to the new blocks.
Original landingpad clause slots can be repurposed or retired. The merged PHI
retains dbg/annotation attachments; copies retain complete pad attachments.

New blocks precede the destination in source function order. Input and output
are verified; failure restores layout, original pad/operand state, arena sizes,
reverse uses and active use-order hints. Empty predecessor sets, non-landingpad
destinations and non-invoke-unwind incoming edges are rejected. Windows funclet
pads need a different transformation. Analyses must be rebuilt. This API
preserves exception dispatch; insertion clients separately establish that their
code can run on an unwind path. Automatic LSR preparation uses this API for
selected critical landingpad inputs and rebuilds all analyses afterward.
Loop canonicalization also uses it to create dedicated shared landingpad exits,
including pads reached from predecessors outside the selected loop.

`select_successor` turns a branch or switch into an unconditional branch to
one existing successor occurrence. The caller proves that choosing the edge
is appropriate. It repairs successor PHIs, preserves the terminator and
surviving operand handles, and handles parallel edges and self loops. PHIs
losing every input are replaced with poison and erased, including updates to
debug references. Single-input PHIs, dead condition producers, and unreachable
blocks remain for later simplification. The replacement branch retains only
debug, loop, and annotation metadata. Unsupported terminators and malformed
PHI edge multiplicities are rejected before mutation.
`redirect_successor(source, index, destination, incoming)` changes one successor
occurrence and repairs PHIs in both destinations. It supports branches,
switches, indirectbr destinations, invoke normal edges, and callbr default
edges; unwind/funclet and callbr indirect edges need their own repair paths.
The caller supplies one `(phi, value)` entry for every PHI in the new destination.
Parallel source edges must carry identical values after empty old-destination
PHIs have been replaced with poison. References to erased PHIs in the supplied
inputs are translated through that replacement map, including debug uses.
New blocks may receive their first predecessor and staged zero-input PHIs.

The terminator, redirected operand slot, and surviving PHI slots retain their
handles; unrelated inputs and call properties/bundles are preserved. Redirects
to a different target drop `prof` attachments and use-list directives. A target
that already matches accepts no inputs or a matching complete list and leaves
metadata/directives untouched. All validation precedes edits; malformed PHIs,
missing/duplicate/wrong-type inputs, conflicting parallel values, foreign or
cross-function handles, EH-pad destinations, and new edges into the function
entry block fail without graph changes. Dominance of remaining values and the
semantic justification for redirecting the edge are the caller's responsibility.

`append_switch_case` adds a non-default case and its incoming pair in every
destination PHI. Callers supply a list keyed by PHI handle, with every PHI
present exactly once. Repeated edges from the same source must carry the same
value. `remove_switch_case` removes one case and the corresponding occurrence
in each destination PHI, applying the same empty-PHI poison policy as
successor selection. Case indices are zero-based and exclude the default;
successor indices include it. Surviving cases keep their order, and all
surviving instructions and operand slots keep their handles. Both operations
drop `prof` metadata rather than retaining stale branch weights. They leave
single-input PHIs, switches with no cases, and unreachable blocks for later
simplification. Checks precede mutation; the calling pass must prove semantic
correctness and repair any dominance violations introduced by new edges or
incoming values.
`switch` uses a linked condition and default target followed by linked
case-value/target pairs. Successor queries preserve repeated edges, which the
phi verifier needs when multiple switch arms reach the same block. Case values
may be supported scalar integer constant expressions: validation, duplicate
checks, and case insertion use their folded width-normalized values while
retaining the original linked expressions. Undef, poison, and unevaluated
cases are invalid. Editing an expression revalidates dependent switches;
transactions can swap case values against the complete final state.
The reader handles nested expressions and quoted destination names when
splitting the switch header and case table.
`indirectbr` links its pointer address and destination labels; successor
queries include each destination in operand order, including repeated labels.
`blockaddress` constants link a function value and one of its block values.
They can appear in global aggregates or instruction operands, and replacing a
block updates their printed references through the same use lists.
`block_address_targets(value)` queries scalar pointer provenance directly through
native PHI, select, pointer bitcast and addrspacecast instruction/constant links.
It returns `BlockAddressTargets { blocks, unknown }`, with deduplicated blocks in
operand discovery order. Select alternatives are unioned without interpreting
the condition. Loads, calls, freeze, pointer arithmetic, null/undef/poison and
integer round trips remain explicit unknown values. Freeze requires a separate
definedness proof before its input can safely substitute for its result.

The iterative traversal handles shared DAGs and PHI cycles. Grounded cycles reuse
their leaf results; ungrounded cyclic nodes remain unknown even when another
branch of the queried expression reaches a block address. Local types, operand
owners and followed links are checked without traversing unrelated users. The
query preserves the graph and names and returns owned handles; recompute after
edits. `is_complete()` means there are no unresolved alternatives. It does not
prove non-poison, defined address-space conversion, execution reachability,
same-function targets or membership in an indirectbr destination list. Blocks
from another function in this module can resolve completely as identities.

This provenance query does not rewrite indirect edges. LLVM's language reference
allows null comparisons for block addresses but makes equality comparisons
between label addresses undefined; an indirect-edge transformation cannot
safely identify an arbitrary dynamic target using such comparisons. Addresses
loaded from memory need additional provenance or a different CFG strategy.

`Module::add_integer_constant(type, value)` accepts Rust signed/unsigned integers,
owned or borrowed BigInt values, and IntegerValue directly. Values wrap to their
declared scalar width and i1 constants normalize to booleans before interning.
`add_constant_value` handles typed undef, poison, null, exact floating bits and
zero initializers; scalar zero normalization uses typed rules without parsing.
`add_exact_integer_float_constant(type, value)` accepts a mathematical BigInt or
Rust integer and interns it only when it is finite and exactly representable.
It uses native half/bfloat/float/double/x87/IEEE-quad encodings, including x87
integers above the host double precision limit. Inexact/overflowing values and
nonuniform PPC double-double return None; non-floating destinations are errors.
No constant is created on None, and integer zero becomes positive floating zero.
Module-owned type aliases resolve before encoding. `Type::floating_precision`
returns scalar binary significand precision, including the leading bit; PPC
and non-binary/non-scalar types have no uniform result. Format definitions now
live in the IR and are shared with the reader/printer codecs.
IntegerValue stores a BigInt directly; numeric construction and arithmetic need
no representation conversion or decimal parsing. `as_bigint` borrows it, while
`to_bigint` returns an owned copy. `is_zero` and `is_negative` expose numeric
classification without storage details. DCE, countdown and scaled
address transformations use these typed construction paths exclusively.
Source literal decoding is provided by `llvm_parse::parse_literal_constant` and
the reader convenience `llvm_parse::add_literal_constant(&mut module, ty, text)`;
neither is an IR method. LLVM integer spellings and decimal-only fields use
`parse_integer_literal` and `parse_decimal_integer` in the reader. Operand-free
literal spelling and floating encodings are exposed by the printer.

Floating constants store their exact bits in the module arena. Parsing decimal
and hexadecimal forms rounds with integer arithmetic for each LLVM format;
printing preserves signed zero and NaN payloads. Passes can inspect or replace
those constants without depending on source spellings.
Native x87 construction and integer-bitcast folding follow APFloat's encoding
normalization: unnormals become NaNs with sign/significand preserved, while
pseudo-denormals become equivalent exponent-one normal values. This happens
before literal interning and also applies at the source boundary. Ordinary
normal/subnormal values, signed zero, infinities and NaN payloads survive.
Extended hexadecimal spellings follow LLVM's lexical word boundaries even when
shortened: 0xK consumes up to four high-word digits before the low word; 0xL/0xM
consume a sixteen-digit low word only if at least sixteen digits are present,
then place remaining digits in the high word. They are not whole-number strings
that can be padded before decoding. Payloads require nonempty ASCII hex digits
and at most 20 (0xK) or 32 (0xL/0xM) digits. Canonical output uses full widths.
`scripts/compare_llvm_hex_floats.py` compares all 84 payload lengths plus direct
and integer-bitcast x87 edge encodings with Clang's IR reader, independently of
Rust reader/printer symmetry.
Scalable vector splats retain one linked scalar operand without expanding a
runtime-sized vector. Fixed splats normalize to ordinary aggregate element
slots. Scalar edits preserve element types and recheck dependent shuffle-mask
users, including constant-expression users.

`Module::shuffle_mask_lane(mask, lane)` decodes a vector-of-i32 mask lane as
`ShuffleMaskLane::Index(u32)`, `Undef`, or `Poison`. Indices use their unsigned
i32 bit pattern; the query does not check bounds against an input vector or
validate other lanes. The lane number must be within the fixed count or the
known minimum group of a scalable vector. Zero/undef/poison masks, explicit
fixed lanes, and scalable splats are supported, including scalar integer
expressions in their lanes. Lane-wise vector arithmetic, integer truncation,
fixed-vector insertions, and vector shuffles also decode through the integer
folder. Queries preserve handles and use lists. Symbolic lanes and unsupported
whole-vector expressions return an explicit error.

Shuffle validation uses the same decoder and shares folded scalar subgraphs
across lanes. Fixed indices must select from the concatenated inputs; scalable
masks must be uniformly zero, undef, or poison. Scalable expression masks
require a structural proof of uniformity through splats, whole-vector forms,
supported lane-wise operations, and validated scalable broadcast shuffles;
sampling minimum lanes is insufficient. Insertions without an intervening
uniform broadcast do not establish uniformity. Input and mask scalability must
match for both instruction and constant shuffles. Dependent users revalidate
after expression edits, with rollback on invalid bounds or scalable selectors.
Read-only module verification checks each actual shuffle consumer directly;
it does not replay a hypothetical replacement against all mask users for every
aggregate lane or splat input. Local operand/link checks remain in place, and
mutation APIs retain their checks against affected consumers.

`rebuild_constant` constructs a constant with new input handles while preserving
its type and properties. Existing users keep the original constant; an identical
rebuild reuses an existing value. This supports function-local rewrites of
constant graphs shared with global initializers or other functions.

`clone_constants_with_values(roots, mapping)` extends rebuilding to a shared
constant-expression DAG. An iterative postorder walk applies same-typed value
substitutions, copies changed ancestors through the typed builders and retains
unaffected identities. Repeated roots and shared children remain shared;
structural interning may reuse expressions outside the source graph. Properties
and result types survive, with ordinary constant operand/category checks.
Globals, functions and indirect symbols are leaves: their definitions and
initializers are not traversed. Blockaddress function and block inputs are
remapped together when moving addresses between functions; changing only the
block to another function is rejected.

Explicit mappings apply once and stop descent, including identity mappings.
This permits whole-subgraph replacement and simultaneous chains/swaps without
rewriting replacement graphs. All map entries, including unused ones, require
owned live values and equal types; duplicate identical entries are allowed and
conflicts fail. Roots and returned roots must be constants or global symbols.
Mapped locals are accepted only in roles allowed by rebuilt constants, such as
blockaddress labels. Unmapped traversed source links must be complete and
reciprocal. Cycles are rejected; ordinary constant DAGs use no recursive walk.

No folding, source decoding, publication, or changes to existing operand
assignments are implicit. Callers can supply returned roots as explicit constant
replacements to instruction/block copying, or publish them as initializers.
Errors restore fresh arenas, exact pre-existing use order (including reused
expressions outside the source graph) and hint flags. Identity/unused mappings
and interned results needing no new nodes preserve all state. Tests cover
published nested blockaddresses with verified print/reparse, simultaneous and
whole-root substitutions, global-definition boundaries, invalid maps, a
1,024-node path, and late rollback with an active use-order hint.

`decompose_gep` and `decompose_gep_constant` provide a read-only fixed-layout
analysis for scalar GEPs. The result contains a base handle, DataLayout's index
width, original index handles with byte strides, and a wrapped signed constant
offset. Arithmetic uses arbitrary precision. Consumers must sign-extend or
truncate each original index before scaling; decomposition does not distribute
that conversion through its producer. Supported scalar integer constant
expressions contribute to the constant offset after folding at their own width.
SSA values, undef, poison, and unevaluated constants retain their original
handles as terms. Vector results, scalable layouts, and bit-addressed vector
elements have explicit errors.

`strip_pointer_casts(value)` walks scalar pointer bitcasts, address-space casts,
all-zero GEPs and call/invoke/callbr results with a returned argument. Instruction
and constant-expression forms share the walk; folded integer zero indices are
recognized. `strip_pointer_casts_and_aliases` also follows aliases regardless
of linkage, while `strip_pointer_casts_same_representation` stops at address-space
casts and aliases. IFuncs, integer-pointer conversions, nonzero/dynamic GEPs,
PHIs, selects and freezes remain endpoints. Nonpointer values (including pointer
vectors) return themselves. These queries identify values without proving
provenance, dereferenceability, noninterposability or arbitrary offset equality.
`strip_inbounds_offsets(value)` instead removes all inbounds GEPs, including
nonzero/dynamic offsets; `strip_inbounds_constant_offsets` requires concrete
integer constant indices. Both retain even an all-zero GEP when it lacks
inbounds. Casts and returned-call arguments are traversed as above; aliases
remain endpoints. Native foldable integer expressions qualify as concrete
indices, while undef, poison and symbolic integers stop the constant-only walk.
The unrestricted walk needs only a GEP's flag and base link, not the index
links; the constant-only walk requires the indices it examines. Neither query
computes offsets or proves equal addresses, provenance or dereferenceability.
They allocate no IR objects, preserve links/names/use-list state, observe native
edits immediately and stop cycles at the first repeated value. Unfilled
traversed links report BrokenLink; foreign/stale handles retain checked errors.
IFunc resolver identity/validation reuse the alias-following walk.

`Module::gep_type_path(source_type, indices)` exposes an owned type-path
snapshot without a base pointer or DataLayout. `instruction_gep_type_path(id)`
and `constant_gep_type_path(value)` read current linked GEP operands directly.
Each `GepTypeStep` contains its index handle, container/result element types,
and a `GepIndexKind`: the first `Pointer` step advances over whole source
elements; later `Array`/`Vector` steps descend into elements and `StructField(n)`
selects a validated field. Named structs retain nominal type handles, including
across debug-name changes. Types describe indexed elements, independently of
the GEP result's scalar/vector pointer shape.
Sequential indices can be dynamic, negative, or outside static array bounds.
Struct indices require the existing folded uniform i32 rule, and vector index
shapes must agree. The shared walk supplies GEP validation without allocating
snapshot records or cloning type trees on the validation path. Public snapshots
do not mutate constants or names; new queries reflect operand edits, while old
records retain their original indices. Instruction type-only queries allow an
unfilled base but require all indices and source properties. Snapshots retain
type identities rather than freezing module type definitions; requery after
type-body edits. These queries do not prove source sizedness, base/result
address-space compatibility, inbounds, or byte offsets; those remain separate
validation/layout responsibilities.

`Module::gep_struct_index(value)` decodes a scalar i32 constant or a uniform
fixed vector of i32 constants. Scalar lane expressions and whole-vector
arithmetic, casts, insertions, and shuffles use the integer folder. It returns
the unsigned i32 bit pattern as a field number; the caller checks the struct
field bound. Symbolic, undef, poison, nonuniform, and scalable selectors are
invalid. GEP validation and decomposition share this query, including after
transactional edits to linked constant expressions. A compact expression with
proven uniform lanes can be checked without expanding the vector; other fixed
forms check every folded lane. Each lane must become the same concrete index.

`lower_scalar_geps` and its module-wide variant use this analysis to insert
casts, scaling, and byte GEP chains through handles. They retain vector-result
GEPs, rebuild shared constant trees locally, transfer result names and debug
locations, and replace debug references through ordinary RAUW. They validate
all decompositions before mutation and verify the completed module. Repeating
the pass leaves its canonical byte GEPs unchanged. Unreachable zero-offset GEP
cycles are broken with undef before erasure.

### Array constant forms

`Module::array_constant_form(value)` classifies an array through its current
operand links without changing handles, slots, interning, or reverse uses.
`ArrayConstantForm` distinguishes ordinary `Elements`, packed scalar `Data`,
`Zero`, `Undef`, `Poison`, and `Unevaluated` expressions. Empty and uniformly
zero/undef/poison aggregates are recognized through nested arrays, structs,
vectors, and splats; byte strings and LLVM's supported scalar data element
widths are handled as well. Positive floating zero is distinct from negative
zero. Shared subgraphs are memoized and walked iteratively. Non-array roots,
non-constant values, foreign handles, and unfilled literal aggregate slots
produce explicit errors.

Landingpad filters use this classification: ordinary element arrays and zero
aggregates are permitted regardless of element type, while known packed data,
undef, and poison forms are rejected, following LLVM's constant/verifier rules.
Dependent constant-user validation applies the same check after element edits,
so an invalid class transition rolls back the operand transaction. Supported
scalar integer expressions are folded when classifying their array elements.
Other expressions remain `Unevaluated`; the filter verifier does not prove the
final class of unsupported expressions.

### Integer constant folding

`Module::fold_integer_constant(value)` returns `IntegerConstantFold::Value`,
`Undef`, `Poison`, or `Unevaluated`, without editing the graph. The root is a
scalar integer constant. Supported native constant-expression families include
add/sub/mul/shl/xor, truncation, scalar bitcasts, null ptrtoint, and integer
comparisons. Arithmetic uses arbitrary precision with the declared width;
comparisons distinguish signed and unsigned interpretations. Values follow
`IntegerValue`'s signed width-normalized convention, including -1 for i1 true.
`IntegerValue::to_bigint` and `from_bigint` provide typed arbitrary-precision
conversion for clients; module builders apply the destination width.

Folding follows local LLVM constant-construction rules and returns a legal
replacement/refinement. Undef choices and flagged literal overflow may become
concrete wrapped values, matching those constructors. The original expressions,
flags, operand IDs, names, and use lists stay unchanged. Iterative traversal and
memoization share work across an array's integer expression subgraphs. Dependent
filter checks use the same folding after transactional constant edits.

`Module::fold_integer_vector_lane(value, lane)` returns the same result enum
for an integer vector lane, without materializing a new vector. Literal fixed
vectors and scalable splats, whole-vector zero/undef/poison, lane-wise supported
integer arithmetic/comparisons, integer truncation, and integer bitcasts that
preserve lane shape are supported. `extractelement` folds its scalar index and
follows the selected lane into these expressions. `insertelement` queries
select the inserted scalar or the corresponding original vector lane. Index
values use their own unsigned bit pattern, including arbitrary widths. Fixed
out-of-bounds and undef indices produce poison, subject to LLVM's constructor
refinements (such as zero insertion into a zero vector). Extracting from undef
also follows LLVM's refinement order. Known indices in the minimum scalable
group are usable; indices beyond it remain unevaluated because the runtime
length is unknown. Dynamic dependencies resume explicit evaluator frames;
nested extract/insert/shuffle chains do not recurse through the Rust call stack.

Shuffle queries decode the selected mask lane and follow either input vector.
Entirely undef/poison masks yield poison, while masked-off lanes of mixed fixed
masks follow LLVM's undef refinement. A cached scan tracks that distinction
without repeatedly walking mask prefixes; uniformly masked-off forms avoid
expanding vector lanes. Scalable zero-mask shuffles broadcast input lane zero,
which can establish uniformity even when the input itself is nonuniform.

Arithmetic and predicates use the element width. The requested lane must lie
in the fixed count or the known minimum scalable group. Non-vector/non-integer roots, non-constant values, foreign handles, and
invalid lane numbers produce explicit errors. Scalar and lane queries share an
iterative evaluator memoized by value and optional lane; queries do not change
operands, uses, names, or flags. Shuffle validation uses these lane results.

Symbolic pointers/indices, lane-repacking bitcasts, vector
pointer/floating casts, floating arithmetic/comparisons, general pointer-cast
chains, and other unsupported expressions may remain unevaluated.
Nonzero ppc_fp128-to-integer bitcasts remain unevaluated because their layout
needs target endianness. These scalar/lane queries have explicit gaps for
broader constant evaluation. Non-integer/non-constant roots, foreign
handles, and missing supported input links have explicit errors.

### Verified instruction movement

`move_instruction_before_and_verify(instruction, anchor)` wraps native movement
with complete source/output verification. Failed dominance, PHI, terminator or
ownership checks restore both affected blocks' exact instruction/debug-item
layouts, the instruction parent and active use-order hints. Result/operand/debug
handles and reverse uses remain stable. A self-move remains a no-op. This checks
IR legality; callers still prove that reordering execution is valid. The staged
`move_instruction_before` API remains available for coordinated construction.

### Complete instruction construction

`clone_instruction_before(source, anchor, name, remap)` and
`clone_instruction_to_end(source, block, name, remap)` copy a complete operation
with fresh instruction/result/operand identities through the checked constructor.
Typed flags, call signatures/bundles, memory and EH properties, and metadata
attachments are retained. `None` leaves the new result unnamed; void instructions
reject a supplied name. Original result users and neighboring debug records are
not copied or redirected. The caller proves duplication is valid and repairs
CFG/PHIs, placement, and dominance; terminators and PHIs support staged work.

The explicit `(old_value, new_value)` map applies once to each original direct
operand. Values must have matching types; unused entries are still checked,
identical duplicates are allowed, and conflicting entries report
`ConflictingValueMapping`. Mapping does not rewrite shared constants or metadata
internally. A copied PHI's self-reference therefore remains the original value
unless subsequently remapped. Cross-function copies require suitable operand
maps and compatible metadata scope. Metadata nodes and constant roots remain
shared; copy/remap their nested references explicitly when required. Debug
locations are copied unchanged, so source-level scope repair also belongs to
the transformation. All preflight failures and constructor failures preserve
arenas, links, use order, names, and formatting hints. Success invalidates use-list
directives like ordinary complete construction.

`clone_instruction_before_with_metadata` and
`clone_instruction_to_end_with_metadata` add an explicit final attachment list.
Pass an empty list to omit metadata, or supply already-remapped nodes for a new
function. Kinds, node ownership, and destination scope validate before allocation;
source attachments/nodes remain unchanged. The default clone methods continue
to preserve the source list. Neither variant recursively remaps shared metadata.
For alias scopes, the selective cloning/remapping helpers described below can
update copied declarations and attachments together without changing sources.

`append_instruction_with_operands(block, opcode, result, data, values)` and
`insert_instruction_with_operands_before(anchor, opcode, result, data, values)`
create an instruction with its typed properties and complete operand list in
one transaction. `result` is the optional type/debug-name pair. Operand arity
comes from the supplied handles; callers do not allocate/fill individual slots.
Local validation shares the rewrite/verification contracts for types, flags,
sizedness, ownership, function scope, and call signatures. Void returns also
check the enclosing function's return type. Branches, PHIs, and exception
instructions may use these helpers; CFG/PHI repair, placement, and dominance
remain the caller's responsibility before module verification.

Failure restores arena lengths, names, block instruction/item order, reverse-use
order, and formatting hints. Successful creation conservatively invalidates
use-list directives. The existing `append_instruction` and
`insert_instruction_before` APIs retain staged construction for self-references,
forward definitions, and SSA cycles. `CallProperties::new(return_type,
argument_types)` supplies ordinary C-call defaults in address space zero,
including one empty attribute list per argument. Native scalar GEP lowering
uses complete insertion for its casts, multiplications, and byte GEPs.

### Checked instruction rewrites

`Module::rewrite_instruction(id, opcode, data, values)` replaces an operation,
its typed `InstructionData`, and its complete operand list against their final
state. It supports value operations, allocation, memory operations, and ordinary
calls. The old and new operations must be outside CFG, PHI, and exception
families; those keep their specialized construction and repair paths.

The instruction and result handles, result type/debug name, parent, and position
stay unchanged. Operand slots survive by position up to the shorter arity;
extra slots are appended or retired, without reusing retired handles. Rewrites
can therefore turn a select into a freeze or a binary operation into a call
without an invalid intermediate operand/type combination.

The opcode must match its property variant (`InvalidInstructionData` otherwise).
Properties must be initialized, types bind to the current module, and the final
body receives the same local property/type checks as verification. Call
rewrites additionally require resolved attribute groups and valid typed
annotations. Failed checks restore the old instruction, slots, links, reverse
use ordering, metadata, and use-list directives, including after arity changes.

Actual changes retain only `dbg` and `annotation` attachments and discard
use-list directives; other metadata may assert facts invalidated by the new
operation or inputs. Exact no-op rewrites preserve all attachments/directives.
The caller remains responsible for semantic equivalence and SSA dominance.
Result-type changes still require rebuilding the affected values/users.

### Atomic call data edits

`Module::set_call_properties_and_operands(id, properties, values)` edits calls,
invokes and callbr instructions without changing their CFG edges. `values`
contains the callee, all ordinary arguments (including variadic trailing
arguments), then flattened operand-bundle inputs. Destinations are retained
from the existing instruction, with their order, values and OperandIds intact.
This permits argument type/count and bundle changes together, without an
invalid intermediate call signature or rebuilding an invoke/callbr terminator.

The callee slot survives, arguments retain their slots by argument index, and
bundle inputs retain slots by `(bundle index, input index)`. These role indices
are positional; reordering bundle tags does not match slots by tag identity.
New roles allocate fresh slots and removed roles leave tombstones. Destinations
keep their handles even when their indices move after a longer/shorter input
prefix. Instruction/result identity and type, position, names and metadata are
unchanged. As with GEP property/input setters, the caller preserves semantic
validity and metadata facts; this specialized setter does not drop attachments
as the generic operation rewrite does.

The shared replacement transaction accepts an explicit plan for surviving
operand slots. Generic operation/PHI rewrites retain their existing positional
policy. Call edits run complete local checks for types, scopes, properties,
attribute groups, typed annotations, immarg/musttail and built-in bundles before
committing. Failures restore the instruction, exact operand arena, links,
reverse-use ordering and formatting hints, including role growth/shrinkage.
No-ops retain all hints. Real edits discard use-list directives conservatively.
Dominance, function-wide convergence and CFG/EH validity still require final
module verification after the caller finishes the transformation.

### Function signature edits

`set_function_return_type(function, type)` changes the native return type without
replacing the function, its parameters, calling convention, attributes, metadata
or body. Existing return terminators must fit the new type. Declarations and
bodies ending only in unreachable/other non-return terminators need no return
rewrite. Opaque-pointer call-site prototypes/results remain the client's
responsibility, just as for parameter edits below.

`set_function_return_type_and_returns(function, type, edits)` checks selected
return inputs/shapes and the signature as one final state. Each edit is
`(ret_instruction, Some(value))` or `(ret_instruction, None)` for ret value/void.
Omitted returns keep their existing shape/input, including unfilled staged
value-return slots. Every final return must fit the signature; a return-only edit
may keep the same type. Identical duplicates are ignored, conflicting duplicates
report ConflictingReturnAssignment, and edits to non-return instructions, other
functions, foreign/stale handles or unsuitable values are rejected.

Return instruction IDs, blocks, positions and metadata persist. Value-return
operand slots are reused when possible; transitions to void retire slots, and
transitions from void allocate fresh ones. Reciprocal uses and untouched use
order are preserved. Return attributes and signature-wide returned/sret parameter
constraints are checked; an ifunc resolver cannot change to a nonpointer return
type. Inline assembly cannot be returned as an address. No attributes or call
sites are silently repaired. All checks precede mutation, failures and exact
no-ops preserve complete state/hints, and real changes discard use-list hints.
Final module verification and caller-side dominance, musttail/ABI and call-site
repair remain required. This supports native return reduction followed by DCE
and unused-parameter removal without reconstructing the function from source.

`Module::set_function_parameters(function, arguments, variadic)` selects or
reorders existing argument ValueIds and changes the variadic flag. The supplied
list contains distinct current arguments of that function. Surviving values,
types, names, uses and parameter attributes keep their identities; their
`ValueKind::Argument` indices and the function's ordered list change together.
Omitted arguments must have no uses, including metadata/debug links, and are
retired with their names removed. Replacing those uses with an appropriate
same-typed value is a separate explicit operation. The result maps each old
parameter index to its optional new index for call-site repair. New argument
values are constructed with `add_argument`.

`allocsize` indices follow argument identity. Removing a referenced parameter
drops that attribute; reordering retained parameters remaps its indices. Shared
attribute groups with changed contents are cloned for this function, preserving
other users, ordering and repeated references. Unchanged group handles remain.
Position-sensitive attributes such as sret/inalloca are checked against the
planned signature before any argument or group is changed. Rejected edits
allocate no groups or values and preserve names, indices, body and hints.
Identical arguments/variadicness are a no-op; real changes discard use hints.

The function value, return type, body, calling convention, metadata and remaining
properties stay intact. The caller repairs call-site signatures/arguments and
ABI-dependent metadata. Opaque-pointer calls can remain verifiable with the old
call-site prototype while `called_function` returns None for the changed target;
verification alone does not prove ABI compatibility. Call-site repair can use
`set_call_properties_and_operands`, retaining terminators/results/CFG links.

`set_function_metadata(function, attachments)` replaces the full ordered
attachment list, allowing repeated kinds such as multiple `!type` attachments.
It checks node ownership and local-value scope before mutation; identical lists
retain formatting hints and failed checks preserve the old list. Detaching
metadata does not destroy context-owned nodes or their value operands. This
setter permits explicit repair/removal of signature-dependent attachments after
parameter edits; their semantic payloads remain the caller's responsibility.

## Parsing and printing

LLVM source codecs are outside the semantic IR. `llvm_parse` owns type grammar,
literal decoding and source-name decoding; `llvm_print` owns literal spelling,
name formatting, module-aware type formatters and diagnostic Display
implementations for types/names. A private `llvm_text` utility shares byte escaping
and bit-exact floating conversion between the reader and printer. Production
IR and pass implementations do not call these codecs. Numeric formatting for
diagnostics and bounded enum keyword conversions remain ordinary conveniences.

The source-facing API migration is:

| Previous API | Current API |
| --- | --- |
| `Module::add_literal_constant` | Typed `add_integer_constant` / `add_constant_value`; source-reading convenience in `llvm_parse::add_literal_constant` |
| `Constant::parse` | `llvm_parse::parse_literal_constant` |
| `Constant::spelling` | `llvm_print::literal_spelling` for operand-free constants |
| `IntegerValue::from_decimal` / `from_llvm_literal` | `llvm_parse::parse_decimal_integer` / `parse_integer_literal` |
| Name types' `parse_llvm` methods | `llvm_parse::parse_value_name`, `parse_type_name`, `parse_metadata_name`, `parse_comdat_name` |
| `llvm_ir::parse_type` and address-space variant | Corresponding functions in `llvm_parse` |
| `Module::display_type` / `display_named_type` | Corresponding free functions in `llvm_print` |
| Byte/string escaping and floating codecs in `llvm_ir` | Decode/parse functions in `llvm_parse`; format functions in `llvm_print` |
| `DataLayout::new(specification)` | `llvm_parse::parse_data_layout(specification)`; native target edits use validated property setters |
| `X86_DEFAULT_DATA_LAYOUT` string | `llvm_passes::x86_default_data_layout()` borrowed target object |
| `FpClassMask::from_str` / `Display` | `llvm_parse::parse_fp_class_mask` / `llvm_print::format_fp_class_mask`; native masks use `from_bits`, class conversion and bitwise union |
| `CallingConvention::from_keyword` / `Display` | `llvm_parse::parse_calling_convention` / `llvm_print::format_calling_convention`; native construction uses numeric IDs or `from_riscv_vector_length` |
| `MetadataNodeData::Tuple::bare` | Removed; tuples store operands, the reader accepts legacy bare tuples and the printer emits canonical `!{...}` |


The `native_ir` example constructs a function and metadata from native values,
checks uses and ownership, replaces inputs and runs dead-code elimination. Its
only source-facing operation is final serialization. Calling conventions expose
`number()` and `riscv_vector_length()` queries; FP masks expose native bit and
class queries. Empty masks are valid analysis values but invalid `nofpclass`
attributes.

There are no compatibility aliases or compound source parsing methods on semantic values.
Reader helpers decode source; module builders validate and intern the resulting
typed constants. Expressions and symbolic literals still require the complete
module reader so their operands can be resolved into handles.

### Boundary audit

The final migration audit found no production `llvm_ir` or `llvm_passes` calls
into `llvm_parse`/`llvm_print`. References in IR sources are documentation and
`cfg(test)` checks. The pass formatting search finds only generated GEP debug
names. IR formatting is limited to diagnostics, unique names and intrinsic symbol
names; intrinsic names identify callable symbols rather than stored LLVM syntax.

Retained byte/string fields carry symbol/type/metadata names, source filenames,
target triples, inline assembly/constraints, string attributes, bundle tags,
synchronization scopes, section/partition/GC names, metadata/constants and summary
module paths/global names. Bounded keyword lookup/display helpers describe enum
members. No compound type/literal/layout/mask/calling-convention grammar remains
in semantic constructors. Metadata tuples carry operands without spelling flags.
Use-list ordering hints remain separate serialization directives over native
handles; analyses and transformations do not interpret source to use the graph.

This boundary is a representation guarantee, not a claim that every LLVM syntax
version or semantic rule is covered. Deeper debug referent rules, intrinsic
schemas and broader pass algorithms remain independent work.

After resolving uses to handles,
the parser discards the source numbers. A temporary
print context assigns canonical slots from the current module/function order,
including unnamed arguments, blocks, and results. It never mutates the module.
The same context disambiguates repeated local debug names with suffixes. It
reserves explicitly requested names first, so a generated suffix does not steal
another value's debug name. Arguments, blocks, and results share one namespace
per function; byte names and quoted numeric names remain distinct from slots.
Explicit numeric gaps therefore do not become part of value identity or
survive as formatting constraints.
Global variable, function, alias, and ifunc names are actual symbol names, not
SSA debug labels. The module keeps them unique during construction and renaming
and maintains byte-valued lookup through `named_global`. Symbol collisions gain
a numeric suffix; clearing a name removes it from the symbol index.
Quoted function, global, local, and block names decode to bytes for lookup and
escape again when printed. This includes non-UTF-8 names and named values such
as `"0"` that must not alias slot 0. Names remain in the module name map;
changing one updates every printed reference through its value link. Type and
comdat names also use byte-valued names in their own namespaces.

The editable model must print from opcode properties and linked operands.
Instruction-specific data now uses a typed enum; GEP source types and flags
are stored there, while base pointers and indices are operand links. GEP
constant expressions share those typed properties and linked operands, so
replacing a global updates nested constant expressions in the printed IR.
Instruction GEPs also derive a vector of pointers from a vector base or
vector index. The graph checks lane shape and address space when operands
change, and verifies the result type against the complete operand list.
`set_gep_properties` checks a fully linked instruction's current index path
against its proposed source type, including sizedness and scalable-struct
restrictions, before retaining the change. Unfilled operand slots still allow
staged construction. `set_gep_properties_and_operands` changes properties and
inputs against their joint final state, allowing a new struct layout and field
selector to be installed together. Failed rewrites restore properties, links,
reverse-use order, and use-list directives. Result and operand handles stay
stable; successful input changes conservatively discard use-list directives.
As with other operand edits, the pass repairs dominance before final verification.
Integer binary instructions share a typed operand contract for scalar and
vector integers. Wrap, exactness, and disjointness flags are checked against
the opcodes that permit them.
Integer comparisons derive scalar or vector `i1` results from their operand
shape and keep the predicate and `samesign` property as typed data. Vector
select checks that its condition lanes match the selected values.
Integer and floating predicate enums provide `inverse` and `swapped` operations;
floating inversion includes unordered NaN outcomes. ConstantPredicate delegates
these operations for functional constant rebuilding. `swap_comparison_operands`
exchanges linked inputs and updates the predicate to preserve the condition;
`invert_comparison` complements the condition seen by existing result users.
Both retain flags, metadata, result identity, and operand slot identity. The
common fast-math getter/setter supports fcmp, and `set_fcmp_predicate` preserves
its flags. During construction, supply a predicate before setting fcmp flags,
or initialize both through FcmpProperties.
Floating arithmetic and comparisons use linked operands with scalar or vector
floating types. Fast math flags and the `fcmp` predicate are typed properties;
comparison result lanes follow the operand shape.
Floating casts and selects also store fast math flags as typed properties.
The graph rejects fast math flags on casts that do not permit them and on
selects whose result is not a floating scalar or vector.
Calls carry typed fast math and tail call properties; phi nodes carry typed
fast math flags. Fast math on calls, selects, and phi nodes accepts floating
scalars, vectors, and supported homogeneous float aggregates.
Scalar constant casts also own a linked source operand. The graph validates
their source and destination types on construction and replacement, and
rejects cycles between constants before a mutation can make printing recurse.
`bitcast` validation uses the total bit width for numeric scalars and vectors,
so it supports equal-width vector regrouping and vector-to-scalar casts in both
instruction and constant expressions. Pointer bitcasts require matching
address spaces and pointer lane counts.
GEP constants have a tagged `GepInRange` constraint: a legacy index marker or
modern byte bounds relative to the result. These forms remain distinct during
printing and structural reuse. Instructions reject either inrange form.
Scalar integer `add`, `sub`, and `xor` constant expressions likewise own two
linked operands. Their wrap flags are typed properties checked by the graph.
Integer binary constants also support vector lanes, multiplication, and shifts.
Comparison constants have typed integer/floating predicates, inferred boolean
result shapes, and two ordinary operand slots. Predicate and operand edits
check operand types and preserve reverse uses and acyclicity. All constants
expose a common ordered operand accessor for traversal and link verification.
Some comparison and arithmetic constant expressions are retained for older
LLVM input versions; Python explicitly rejects forms removed from its target
version. Acceptance here does not imply compatibility with every LLVM release.
The same scalar cast type checks now apply to instruction operands, including
when a pass changes an operand after parsing.
Integer and floating point conversions also use the cast form, including
lane matched vectors. Cast flags are stored separately from integer arithmetic
flags and checked against the cast opcode.
`extractvalue` and `insertvalue` store their array/struct index paths as typed
instruction data. Their aggregate and inserted values are operand links; path
validation resolves named types and checks the selected member type.
Vector lane operations link vectors, indices, elements, and shuffle masks as
ordinary operands. The graph validates mask lane types and bounds, including
when an existing mask constant's element is replaced.
`alloca` stores its allocated type, allocation flags, alignment, and address
space in typed properties; an explicit element count is an operand link.
Named type definitions are module-owned and resolved during GEP path checks;
ordered top-level items preserve their placement relative to functions.
The editable module also owns ordered source filename, target data layout,
target triple, module assembly, and typed comdat declarations. Data layout
analyses can construct `DataLayout` directly from the editable module.
Source filenames, target triples, and module assembly store decoded LLVM
string bytes. `source_filename` and `target_triple` return optional byte
slices, their setters take `Vec<u8>`, and `module_asm` exposes ordered byte
vectors. Function/global sections and partitions, function GC names, and
alias/ifunc partitions likewise use `Option<Vec<u8>>`. LLVM escapes preserve
non-UTF-8 and NUL payloads through parsing, native edits, and printing.
The module stores a structured `DataLayout`, with no retained specification
string. `target_data_layout()` returns its optional explicit layout, while
`data_layout()` borrows the effective target properties, using LLVM defaults
when no directive exists. `set_target_data_layout(layout)` consumes validated
properties and strips any type-context snapshot. `clear_target_data_layout()`
removes that directive without changing the order of other module items.
Layout replacement can change the validity of layout-dependent IR (including
atomic access sizes); callers verify the module after completing their edits.

Native layout fields are private and edited through checked setters. `Alignment`
contains ABI/preferred byte alignments; `PointerLayout` contains pointer/index
bit widths and an alignment pair. Setters reject invalid widths, spaces,
alignments and zero native/non-integral entries before mutation. Ordered lists
retain duplicates. Alignment/pointer reset methods restore LLVM defaults, or
remove an extra entry so ordinary fallback rules apply. `DataLayout::for_module`
and `for_module_with_default` are infallible snapshots of validated target
properties and the current module's type bodies. They never parse strings or
import another snapshot's type handles. The fallback parameter is a borrowed
layout object, and is used only when the module has no explicit layout. An
explicitly empty/default layout overrides the fallback, including after printing
and reparsing. `x86_default_data_layout()` supplies the strength-reduction
driver's shared defaults through native property construction.

`llvm_parse::parse_data_layout` decodes source specifications and rejects invalid
module directives at their physical line, even for modules with no functions.
`llvm_print::format_data_layout` emits a canonical specification from target
properties. It sorts keyed entries, omits LLVM defaults/redundant assignments,
and preserves ordered native-width/non-integral lists and the function-pointer
alignment kind even when its optional minimum is absent. Thus a present layout
with LLVM-default properties prints as an explicit empty string, while an absent
layout has no directive.
The legacy reader consumes known alignment/pointer fields and leaves extra
colon-separated suffix fields uninterpreted, matching the local LLVM reader.
Those suffixes are not new layout directives. Known ABI/preferred alignments
and pointer index widths still validate normally, including required fields and
trailing separators at the final consumed field. Zero preferred type alignment
normalizes to byte alignment when compatible with the ABI value; pointer
preferred alignment remains nonzero. Ignored legacy fields and source ordering
do not survive in the semantic object or its canonical spelling.
Global `code_model` uses `Option<CodeModel>` with the five LLVM IR variants
`Tiny`, `Small`, `Kernel`, `Medium`, and `Large`; spelling is handled by the
parser and printer. An absent model leaves the choice unspecified.
Global variables carry typed linkage, visibility, DLL storage, TLS mode,
unnamed address, address space, placement, comdat, and sanitizer properties.
The graph validates property edits against declaration rules and the global
value's pointer type. Initializers remain linked operands.
Metadata is module-owned as numbered or inline nodes. Numbered references
reserve stable handles before their definitions, including cyclic references.
Named metadata and attachments link to those handles. Typed LLVM values inside
metadata use operand slots and reciprocal use lists, so passes can replace a
value without leaving stale metadata spelling behind.
Metadata strings and specialized string fields store bytes so LLVM hex escapes
roundtrip even when their contents are not valid UTF-8.

Specialized nodes use closed `DebugNodeKind` and `DebugField` enums rather than
string tags or field-name lookup. `MetadataValue::Symbols` holds typed
`DebugSymbol` values; symbol domains distinguish DWARF tags, languages, encodings,
operations, calling conventions, macro codes, DI/subprogram flags, checksums,
emission kinds and name-table kinds. Each named symbol exposes its numeric value;
an unsigned integer variant represents numeric expression/flag words. Ordinary
strings remain byte data, and custom attachment/named-metadata names stay open.

Named metadata roots now use module-owned NamedMetadataId handles.
`add_named_metadata(name, operands)` returns the new root handle;
`named_metadata(id)` checks module ownership/liveness, `named_metadata_id(name)`
looks up its semantic byte name, and `named_metadata_entries()` borrows live
roots in allocation order. ModuleItem::NamedMetadata also carries that typed
handle. The former raw-position `named_metadata(usize)` API is removed: use a
name lookup or collect handles from iteration. Retired slots are skipped and
never reused, so removing one root cannot redirect another client's handle.

`rename_named_metadata` checks nonempty/unique byte names while retaining the
root handle, operands and module item position. `set_named_metadata_operands`
replaces its ordered node references, including duplicates and forward shells,
without replacing nodes or their LLVM value operand slots. Module publication
checks follow all final descendants and reject function-local values. Subsequent
payload edits consult all live roots, including shared/cyclic graphs; erased
roots and cleared root inputs no longer impose global publication constraints.

`erase_named_metadata` removes only the root and its module item. Metadata nodes,
their contents, scopes and LLVM value uses remain context-owned; numbered
definitions and other roots can still publish them. Detached anonymous cycles
without other printing roots are no longer emitted. Names can be reused with
fresh root handles. Foreign/stale handles, invalid names, collisions and scope
violations fail before mutation. Exact no-ops and failures preserve state and
use-list hints; successful edits discard hints conservatively. Link verification
checks unique root names, live module-owned handles and one item per root.
The reader appends operands from repeated named-metadata source definitions to
the same root, including decoded equivalent name spellings, following LLVM's
get-or-insert behavior. The first root identity/item position survives; empty
repetitions add nothing and printing emits one combined definition. Native
add_named_metadata still rejects creating a second object with an existing name;
native clients explicitly edit the existing root's ordered operands instead.

`module_flags()` and `module_flag(key_bytes)` expose typed snapshots backed by
the ordinary `llvm.module.flags` metadata graph. Each ModuleFlag carries its
MetadataId, ModuleFlagBehavior, byte key and ModuleFlagValue (null, string bytes,
metadata node or constant/global ValueId). There is no parallel flag storage or
source-fragment decoding in analyses. Behavior codes are bounded tags:

| Behavior | Code | Payload |
| --- | --- | --- |
| Error / Warning / Override | 1 / 2 / 4 | Any native flag value |
| Require | 3 | Required-key/value metadata pair |
| Append / AppendUnique | 5 / 6 | Metadata node |
| Max | 7 | Known scalar integer |
| Min | 8 | Known scalar integer with a nonnegative signed value |

`add_module_flag` constructs and publishes a new triple natively;
`rewrite_module_flag` edits behavior/key/value while keeping node identity,
numbering, module item position and retained typed operand slots. Scalar-value
to node/string/null changes retire the old slot, and scalar replacements reuse
it. Behavior changes use canonical i32 constants; no-ops preserve the original
behavior width and value handle. Keys remain byte data, and non-Require
keys must be unique. Forward metadata payloads are allowed; malformed entries,
foreign/local values and invalid payload classes fail before arena allocation
or mutation. Failure and no-ops preserve hints and uses; success discards hints.

`add_module_flag_requirement`, `module_flag_requirement` and
`rewrite_module_flag_requirement` construct, inspect and edit the nested pair
through typed values. Pair IDs/numbering and reusable value slots survive edits;
shared pair consumers see the same edit. Unfilled pairs produce BrokenLink from
the requirement query. `semantic_interposition()` reads its integer flag as a
native boolean, defaulting to false only when absent and reporting malformed
data instead of inventing a default.

Module verification rechecks generic tuple shapes, known behavior codes,
non-Require key uniqueness, integer Max/Min payloads, Require pair shape,
Append node payloads and integer values for SemanticInterposition/wchar_size.
Behavior codes use unsigned bit patterns even with narrow/wide integer types;
Min tests the integer payload's signed nonnegativity. Native integer expressions
may be folded by the existing constant query. This is partial flag validation:
cross-flag Require target/value matching, linking/merge execution and additional
special-key schemas remain separate work. Requirements can
be built before their target flags; clients must finish their semantic constraints.

`call_graph_profile()` exposes ordered `CallGraphProfileEntry` snapshots from
the CG Profile flag: metadata node identity, optional from/to ValueIds and a
count ValueId. Endpoints retain their original casts and must strip to functions;
metadata null is allowed, while a typed null pointer, data address or alias
endpoint is not. Counts are scalar integer constants, including wide values and
nonliteral constants accepted by LLVM; queries neither narrow nor fold them.
Duplicate edges and shared entry nodes retain their order and identity.

`add_call_graph_profile_entry(from, to, count)` appends natively, creating an
AppendUnique flag/list if absent and retaining an existing flag's behavior and
list identity. `rewrite_call_graph_profile_entry` edits a published row while
preserving its ID/number and reusable typed operand slots. Null transitions
retire/create endpoint slots. Shared consumers observe the edit. Preflight
precedes allocation/mutation; failures/no-ops preserve graph state and hints.
An existing forward list must be completed before appending; generic forward
flag construction remains supported. Final verification rechecks list/row shape,
function endpoint roles and integer counts after arbitrary generic graph edits.
As elsewhere, live metadata uses pin functions until the client repairs the
profile (e.g. sets an endpoint to null) before deleting a function.

Require matching needs metadata equality consistent with LLVM's uniquing, not
raw equality between the model's independently editable node handles. LLVM's
Verifier.cpp compares metadata pointers, while Metadata.cpp::MDTuple::getImpl
uniques ordinary tuples. Native construction intentionally preserves separate
IDs even for equal tuple payloads. That equality dependency remains open;
checking handles alone would reject valid equal non-distinct payloads.

The checked-in schema inventory covers the pinned LLVM reader's 31 specialized
forms, 92 distinct fields and 466 named symbols. `DebugNodeKind::fields` and
`field_schema` expose allowed/required fields, value categories and numeric
bounds. Named forms reject duplicates and positional inputs; DIExpression,
DIArgList and DIAssignID have their own positional/empty contracts. Constructor
and final-module checks enforce required distinctness, nullable fields,
string/boolean categories, signed/unsigned bounds, symbol domains and flag
combinations. DIFile checksum kind/value presence is checked together.
Subprogram definitions require distinct nodes; explicit `spFlags` take
precedence over legacy `isDefinition`, including its default of true. Arg lists
cannot be distinct. Zero DI flags use numeric zero, not bookkeeping symbols.
`MetadataNodeData::debug_kind` and `debug_field` give typed inspection without
matching assembly keywords.

Metadata construction checks input ownership before installing a payload.
Forward metadata references and unfilled LLVM-value operand slots remain valid
during construction, but foreign nodes and slots owned by another node are
rejected. `define_metadata`/`add_inline_metadata` require declared sparse operand
indices to match their fields. Native setters instead assign indices from the
proposed field order. Linked input types must match the resulting payload.
LLVM value inputs retain ordinary operand/use links and RAUW behavior. Completing
a module still requires resolving forward definitions and filling declared inputs.

`set_metadata_data(id, distinct, data)` fills a reserved inline node or replaces
an installed inline/numbered node, retaining identity, numbering and module-item
order. Numbered shells still first use `define_metadata` so their definition is
published exactly once. `rewrite_metadata_data(id, distinct, data, assignments)`
also changes typed LLVM input links against that final payload. This permits a
field's type and value to change jointly. Assignments may name only slots in the
proposed payload; identical duplicates are ignored and conflicting ones fail.
`add_metadata_value_operand` can stage new slots before the edit. Failure leaves
those pre-existing staged slots exactly as they were, ready for a corrected retry.

Retained operand IDs survive field moves, with sparse indices updated. Removed
slots are retired and disconnected from value uses. Unchanged value links retain
their reverse-use order even when fields move. Failed validation restores the
payload, distinctness, indices, slots, reverse-use ordering and formatting hints;
no-ops preserve them too. Only successful changes invalidate hints. Validation
follows final metadata descendants and checks their complete publication roots,
including shared/cyclic ancestors, numbered/named module roots, attachments and
metadata wrappers. Removing edges relaxes scopes and does not require rechecking
unrelated subgraphs. Unrelated forward IFunc metadata is allowed to remain staged;
its completion is still required by module verification.

`set_debug_metadata_field(id, field, Some(value))` replaces or appends a named
debug field; None removes it. Its kind schema rejects unsupported fields,
positional forms, wrong value categories and removal of required properties.
It shares the payload transaction and slot retirement/reindexing rules.
`MetadataNodeData::values()` iterates all field values in order, including scalar
properties and node edges; `owner_operands` still visits only sparse LLVM-value
slots. `Module::metadata_nodes()` exposes context allocation order, including
forward shells. `value_function(value)` exposes local-value/wrapper scope for
analyses without source-name lookup.

The printer assigns temporary metadata assembly numbers to published anonymous
cycles (and paths leading into them), and to shared nodes safe to define at module
scope. Definitions are emitted after existing items, avoiding all reserved
numbers; native handles, stored numbers, allocation and item order remain
unchanged. Shared anonymous distinct nodes therefore retain one identity through
print/reparse instead of being duplicated by inlining. Unpublished context nodes
are not emitted. Unverified printing of a provisional local-valued cycle reports
CrossFunction instead of recursing; ordinary local-valued MDNodes already fail
normal module verification.

`scripts/generate_llvm_debug_schema.py --check` reproduces the tables from the
local LLVM checkout without modifying them. The adjacent manifest records its
LLVM revision and hashes of all six input files and generated output. Normal
Cargo tests use checked-in tables and require no LLVM checkout or Python.
Obsolete metadata fields/symbols in historical bitcode-description `.ll` files
are rejected rather than retained as opaque properties. Their `.bc` upgrade
tests do not establish that those descriptions are current textual IR.

This provides typed tags and local schemas, not full debug-info verification:
referent-class checks, semantic default/flag normalization, and DIExpression
opcode/stack validation remain work.

`set_instruction_metadata(instruction, attachments)` atomically replaces the
ordered attachment list; kinds must be nonempty and unique, and nodes must be
owned by the module with compatible local-value scope.
`set_instruction_metadata_attachment(instruction, kind, Some(node))` replaces
an existing kind in place or appends a new one; `None` removes that kind.
Removing an absent kind or installing an identical list preserves formatting
hints. Real changes invalidate hints, while failed checks leave all state intact.
The append-only `attach_instruction_metadata` still rejects duplicate kinds and
shares these validators. Registered forward nodes may be installed before their
definitions; completed module verification still requires the definitions.
Detaching an attachment does not destroy its node or disconnect the node's LLVM
value operands. Anonymous unrooted nodes can remain context-owned with local
values and later be reattached to the same function. Publishing those values
through another function or a global root is rejected. Numbered definitions are
module roots even without another consumer, so a same-function attachment cannot
make a numbered definition containing SSA locals legal.
Attribute groups are module-owned and can be referenced before definition.
Globals link to group handles and store inline attributes as typed flag,
string, integer, or type entries. Declarations can carry groups and string
attributes without an initializer. Known flag/structured suffixes also parse
through `AttributeKind`, including after initializers or global properties.
Comma-introduced alignment/sanitizer properties retain their separate fields.
Legacy alignment in a global attribute
group stays an integer attribute, distinct from the global's explicit alignment
field; inline global alignment attributes remain invalid. Group definition and
native global attribute edits share those context checks. Built-in attributes use `AttributeKind`, with
`as_str`, `FromStr`, and `ALL` for spelling and enumeration. `Attribute::kind()`
returns their identity, including attributes with specialized payloads; quoted
string attributes return `None` and retain an open byte-valued namespace.
Generic integer and type entries carry `kind: AttributeKind`, and flags carry
the kind directly. Integer payloads use `u64`, with power-of-two/maximum checks
for alignments and a nonzero requirement for dereferenceable sizes.
`AllocationSize` has named `u32` element-size and optional count argument
indices, which must be distinct. `VScaleRange` has a `u32` minimum and optional
maximum; `None` means unbounded. Bounds must be powers of two and ordered.
A single written vscale argument denotes a fixed range; a second zero denotes
an unbounded range. Printing canonicalizes equal bounds to the single argument
form. `AttributeKind::form()` describes the
expected payload category. Checked module setters reject mismatched categories
before replacing existing attributes. Legacy bare `byval`, `sret`, and `inalloca`
and old memory-effect flags remain explicit supported forms. Unknown bare
attribute names are errors; extensions must use quoted string attributes.
`AttributeKind::supports_position(AttributePosition)` exposes the allowed
function, return, and parameter locations. Native setters and verification check
these locations, value-type compatibility, integer range widths, and common
ABI/memory/extension conflicts. Legacy function memory spellings remain valid.
LLVM's historical function-alignment attribute spelling is also accepted for
functions, though normalization into the separate alignment property remains
unfinished. Analyses should use `Module::function_alignment(function)` rather
than the raw property: it resolves inline and shared-group alignment attributes,
with the last attribute winning in group reference order, overriding the separate
property as LLVM's reader does. Unresolved groups are errors. Queries preserve
group identity and reflect subsequent shared-group edits without normalizing
storage. `None` means no explicit function alignment. The printer emits inline
alignment attributes as one alignment property, dropping a conflicting raw
property from the output; group references remain intact and override it after
reparsing. This canonicalization preserves effective alignment without mutating
the source module.

`Module::function_pointer_alignment(function)` resolves the module's structured
layout; `function_pointer_alignment_with_layout` accepts an analysis layout.
These return the known pointer alignment in bytes, independently of pointer
storage ABI alignment. Independent (`Fi`) rules use only the target minimum or
one byte; multiple-of-function (`Fn`) rules take the maximum of that minimum and
the effective function alignment. In particular, `Fi0` returns one even for an
aligned function, while `Fn0` retains the function's alignment. Missing module
layout uses the default independent rule, without target inference. Both queries
reject unresolved function attribute groups. The rules follow the pinned LLVM
`Value::getPointerAlignment`; they do not infer alignment for arbitrary pointer
expressions or aliases.

`Module::pointer_alignment(value)` generalizes producer alignment queries to
scalar pointers. It resolves function-pointer target rules; explicit global
alignment; preferred placement for strong global definitions versus ABI
alignment for declarations/weak definitions; parameter alignment and `sret`
storage; alloca alignment (defaulting to its allocated type's ABI); call-site
return alignment or a matching direct callee's return attribute; and load
`!align` metadata. A load's memory-access alignment and a `byval` pointee's
alignment do not imply alignment of the pointer result/argument itself.

`global_preferred_alignment(global)` exposes LLVM's storage placement policy,
including exactly honoring explicit section/alignment pairs, ABI promotion of
small explicit alignments outside sections, and a 16-byte preference for
initialized objects larger than 128 bits. This preference alone is not a
guarantee for weak definitions or declarations; explicit global alignment
remains a separate pointer guarantee even when smaller than the ABI alignment.

Both queries have `_with_layout` variants for a supplied analysis snapshot.
Default queries snapshot the module layout and named type bodies. Explicit
snapshots need `DataLayout::for_module` to resolve named storage types and retain
their previous layout after target-layout edits. Rebuild snapshots after named
type-body edits. `PointerQueryError` (also exported as `AlignmentQueryError`) distinguishes
IR handles/links, unresolved/invalid types, and layout errors. Opaque unsized
global declarations conservatively have pointer alignment one; asking for their
preferred storage layout is an error.

Numeric pointer constants and null use pointer width, with alignment capped at
`MAX_ALIGNMENT`, following LLVM's constant reduction query. Pointer casts and
all-zero constant GEPs are stripped before this check. An `inttoptr` integer
must have pointer width to cancel a nonzero conversion pair; zero folds to null
even across widths. Other width-changing pairs,
symbolic constants and unsupported constant expressions return one. Poison and
undef also return one. These queries are nonmutating producer facts, not a
general known-bits/assumption analysis: arbitrary instruction casts, nonzero
GEPs, PHIs and aliases do not inherit facts through their operands.

`Module::pointer_dereferenceability(value)` and its `_with_layout` variant
return `PointerDereferenceability { bytes, can_be_null, can_be_freed }`. These
are producer facts at definition, with deallocation qualifications always
explicit; they do not depend on LLVM's process-wide switch between whole-scope
and point semantics. The byte count uses parameter/return attributes, ABI
parameter storage, load/inttoptr metadata, single-object allocas and sized
non-extern-weak global storage. Calls take the maximum of the site and matching
direct callee's bytes for each attribute kind. An unconditional byte promise
takes precedence over the nullable kind. No alias, PHI or GEP propagation is
performed.

ABI parameters use store size, not allocation stride; scalable ABI parameters
and allocas supply a known minimum. Non-unit/dynamic alloca counts supply no
byte promise. Ordinary global declarations and weak definitions still supply
their fixed store size; extern-weak and unsized globals do not. Malformed,
unresolved or unfilled required native inputs return `PointerQueryError`.
Explicit layout snapshots have the same named-type requirements as alignment
queries.

`pointer_can_be_freed(value)` exposes LLVM's separate conservative static-scope
classification. Constants and global symbols are protected, as are ABI memory
parameters and existing arguments of functions with both nofree (including
read-only memory effects) and nosync. The rule does not protect newly produced
instruction results in those functions. LLVM's special `statepoint-example`
collector rule applies only to address space one and only while the module has
no statepoint declaration; other GC strategies remain conservative. Queries
reflect current attribute/group, GC, symbol and layout edits without caching.
The dereferenceability query additionally protects its single-object alloca
and fixed global storage facts, following LLVM's producer helper.

Zero bytes means no size guarantee, even when `can_be_null` is false. That
flag qualifies the byte promise rather than proving nonnull. Address-space null
semantics and `null_pointer_is_valid` remain separate, including for nonzero
unconditional promises. These facts do not establish writable memory, safe
speculation, or freedom to cross lifetime boundaries. Explicit pointer metadata
queries remain available without these inferred producer facts.

Signature checks enforce unique `nest` and `returned` parameters,
unique fixed `sret`/Swift parameters, the first-or-second position for `sret`,
void function returns with `sret`, and the last-parameter position for
`inalloca`. Native argument edits and argument appends preflight these rules;
the reader checks full signatures after construction.

`Module::is_swift_error_value` classifies installed argument attributes and
alloca flags without matching source text. Verification enforces LLVM's
swifterror storage rules: an alloca stores a pointer and has an omitted or
literal-one count; ordinary users are loads, stores, calls or invokes. An alloca
may carry both `inalloca` and `swifterror` allocation markers; the allocation
markers are independent. A store
must address the swifterror value (including LLVM's permitted self-store).
Call arguments using such storage need an explicit or matching direct-callee
swifterror attribute; fixed swifterror call arguments must originate from a
marked alloca or caller argument. Aliases and mismatched call prototypes do not
provide inherited attributes. Callbr users are rejected, matching the pinned
verifier. Metadata/debug references are not ordinary LLVM Users and remain
permitted. This mirrors the verifier's use and fixed-argument checks rather
than adding stronger restrictions on variadic attributes or operand bundles.

Native operand edits, RAUW, instruction construction/rewrites, allocation/call
property edits and parameter-attribute edits share those checks. Proposed
properties are inspected without publication; changes to a callee's parameter
attribute also check direct callers. Related operand changes validate the final
batch state, preserving use order and hints on failure. PHI append rejects
swifterror input before allocating slots. Staged call inputs can wait for a
callee which may provide an inherited attribute; final verification requires
complete links. The predicate itself reports installed flags, not a proof that
an unfinished or unchecked module is valid. General function signature edits
retain their documented caller-repair responsibilities.
For a related caller/callee contract change, detach the affected call inputs
with `clear_operand`, update the flags, then relink those same operand slots.

LCSSA declines escaping swifterror storage during planning: an exit PHI would
violate both the storage-use and call-origin rules. This is an unsupported
closure case, not an exemption that makes the original loop LCSSA. Other
ordinary values and nonescaping swifterror storage retain existing behavior.

Variadic calls check
fixed and trailing operands separately, including GC statepoint's special
allowance for variadic `sret`. Callee operand assignment/replacement rechecks
that allowance before editing links. Renaming or clearing a function symbol also
checks affected calls before changing its name or global lookup entries; local
debug names remain independent of these symbol semantics.

`returned` compares type identity or LLVM's lossless vector/MMX/AMX type forms,
resolving aliases while retaining identified struct identity and scalable-vector
shape. Equal bit widths alone do not make different scalar types compatible.
Intrinsic-specific placement and remaining dependency/conflict checks are
still incomplete.

`OperandBundleKind` classifies LLVM's ten built-in bundle tags, with `tag`,
`from_tag` and `ALL`; `OperandBundle::new(kind, input_types)` constructs them
and `bundle.kind()` returns their identity. The stored tag remains bytes:
extension tags, including unknown/non-UTF-8 names and repeated extension bundles,
retain their exact identity. Memory-effect and call-argument attribute queries
use this classification while treating extensions conservatively.

Completed module verification checks built-in singleton counts and local bundle
contracts: one funclet-pad input, one CFGuard input, i32 constant ptrauth/KCFI
keys and an i64 ptrauth discriminator, no direct matching-prototype ptrauth
callee, a preallocated-setup call result, and a convergence-control intrinsic
token. Objective-C attached calls require a recognized retain/claim function
operand and a pointer return, or a void return with explicit/inherited `noreturn`
(including attribute groups). Counts for deopt/GC bundles are checked without
inventing restrictions on their input types. These checks apply to call, invoke
and callbr. Like immarg/musttail, they run at verification boundaries; staged
native edits can temporarily violate them, and the verified printer rejects
that intermediate state. Unverified parse/print entry points permit inspection.
Full intrinsic signature validation remains separate work. Convergence regions
are additionally verified as described below.

`Module::convergence_control(instruction)` identifies the entry/anchor/loop
intrinsics through `ConvergenceControlKind`, using direct function identity and
an exact call-site prototype. Other instructions and indirect/alias calls have
no control kind. `call_convergence_token(call)` returns the linked producer
instruction, checking bundle shape, token type and control identity. These
queries follow operand links rather than SSA debug names.

`instruction_is_convergent(instruction)` checks call-site or direct-function
promises, including groups and one constant bitcast. Function-attribute
inheritance permits prototype mismatches, unlike intrinsic identification and
parameter-attribute inheritance. Aliases/indirect callees contribute only
explicit call-site promises. The three convergence-control intrinsics carry
their implicit convergent property even when it is omitted from declarations;
other known intrinsic defaults are installed as ordinary attributes. Non-calls return false.
The shared control-attribute lookup also checks attached-call `noreturn` promises
through a mismatching prototype or one constant bitcast.

Module verification enforces convergence entry/anchor/loop placement, token
requirements, their token-return/no-argument/non-variadic call signature, and
consistent controlled or uncontrolled convergence within each function. Local
rules include unreachable blocks. Reachable CFG verification propagates live
token stacks in reverse postorder and intersects them at joins, so a closed
inner region cannot be re-entered. An outer token crossing into a cycle requires
a loop intrinsic at the unique reducible cycle heart; nested cycles choose the
outermost cycle still excluding the token definition. Irreducible entries and
multiple hearts fail. Uses confined to a cycle containing their definition are
allowed. Region checks omit unreachable uses, matching LLVM's verifier.

These checks use borrowed CycleInfo and freshly computed dominance; they do not
cache analysis across edits. Staged token/attribute changes update queries
immediately, and verification plus verified printing reject invalid regions
with `InvalidConvergence`. This proves the static IR rules, not that arbitrary
movement or duplication preserves a convergent operation's semantics. Broader
intrinsic signature schemas remain unfinished.

`scripts/probe_llvm_convergence.py` checks LLVM's assembler, bitcode and AMDGPU
success fixtures plus each function of its negative verifier fixture separately.
Build `examples/llvm_roundtrip`, then pass `--rust-binary` and `--report` paths;
`--llvm-root` defaults to `~/dev/llvm-project/llvm`. It runs only the Rust
roundtrip binary. Negative cases require an expected semantic error; crashes,
timeouts and syntax failures do not count as successful rejections.

`Module::call_argument_has_attribute(call, index, kind)` queries ordinary
argument attributes from both the call site and a direct function declaration
with an identical call-site prototype. `Module::called_function(call)` exposes
that function identity; signature mismatches, aliases, inline assembly and
indirect targets return `None`, following LLVM's getCalledFunction semantics.
Native constant constructor identities are followed without materialization,
so the query agrees with the canonical printed/reparsed call.
Indirect calls and aliases contribute only call-site attributes. It uses linked
callee identity and enum attribute kinds; it does not infer intrinsic attributes
from names. Bundle inputs and successor operands are excluded, and invalid
indices, foreign handles, non-calls and unlinked callees report errors.
Inherited readnone/readonly/writeonly promises account for reading/clobbering
operand bundles; explicit call-site promises still apply. Deopt/funclet bundles
may read, unknown bundles may read/write, ptrauth/kcfi bundles add no access,
and llvm.assume bundles describe facts rather than extra memory access.
Call verification enforces explicit/inherited `immarg` constraints for call,
invoke and callbr: arguments must be scalar integer/boolean/floating literals
(including scalar zero initializers). Undef, poison, symbolic expressions,
vectors and dynamic values fail. A call-site `immarg` must also exist on the
direct declaration. Native edits may stage a violation; module verification
and the verified parser/printer recheck it. Intrinsic declaration placement and
intrinsic-specific signature checks are still incomplete.

`call_returned_argument(call)` returns the first ordinary argument with a
call-site returned attribute, otherwise the first returned parameter inherited
from the direct matching-prototype function. Explicit call-site attributes take
precedence over inherited ones; aliases, nonidentity casts and signature
mismatches contribute none. Constructor identities recover the direct callee. Bundle inputs and destinations are excluded. The query supports
all call-like opcodes and integer as well as pointer arguments. A selected
unfilled argument reports BrokenLink. Resolving inheritance requires a filled
callee, while an explicit returned argument can be queried before filling it.

`musttail` verification checks the caller against the call-site prototype,
including return-type congruence, varargs and calling convention. Ordinary
conventions require matching fixed parameter types/counts and ABI attributes;
attribute payloads are compared as unordered sets, with alignment affecting
the ABI only alongside byval/byref. A matching direct llvm.* function gets
LLVM's parameter-prototype exception. Tailcc/swifttailcc instead allow differing
parameters but prohibit varargs and inalloca/inreg/swifterror/preallocated/byref
ABI attributes on either side. Inline assembly is rejected. The call must be
followed by a return, optionally through a bitcast of its result; the return
must use that result (or undef/poison). Debug records do not interrupt this
instruction sequence. Native edits may stage an invalid sequence/signature,
and verification catches it before verified printing or pass execution.

`AllocationSize` indices are checked against scalar integer parameters. Call
checks use the call's fixed signature, independently of the callee declaration;
variadic arguments do not count as fixed parameters. Native builders should add
parameters before setting signature-dependent function attributes. The reader
checks allocation indices after the full function signature has been built.
Unknown type aliases can be staged, but verification checks the resolved type.

`Module::function_attributes`, `call_attributes`, and `global_attributes` collect
inline entries followed by entries from referenced groups, preserving order and
duplicates. These queries fail for unresolved groups, so analyses cannot mistake
an incomplete definition for an empty attribute set. Return and argument
attributes remain separate signature properties. Defining or extending a used
group validates every affected consumer before changing its contents; rejected
definitions, extensions, attachments, and inline edits preserve the old graph.
Aliases and ifuncs are distinct tagged values. Each owns a checked pointer
target operand, so target replacement and reverse-use queries work like they
do for global initializers and instruction operands.
Legacy `alias i32* @target` syntax is read before pointer upgrading: the
pointee becomes the explicit aliasee value type and the target becomes a
linked pointer operand. Address spaces, function pointees, pointer-valued
storage, constant expressions and trailing symbol properties survive. Printing
uses the modern `alias i32, ptr @target` form. A missing comma after an opaque
pointer is rejected because that syntax does not specify the aliasee value type.
`set_indirect_symbol_properties` edits alias/ifunc properties while retaining
the value and target operand handles. Construction, editing, and verification
share linkage and ifunc TLS checks; rejected edits preserve the old properties
and links.
`ifunc_resolver_function` follows aliases, scalar pointer bitcasts/address-space
casts and all-zero GEPs with cycle protection. It returns the function identity,
None for a completed nonfunction/cycle, and BrokenLink for unfinished paths;
it rejects alias IDs and foreign/stale handles. Identity queries do not establish
resolver validity. Checked target edits and verification require a function
definition returning a scalar pointer, excluding available_externally functions.
IFunc linkage likewise excludes available_externally. Opaque-pointer resolvers
may have parameters, be variadic or return pointers in other address spaces.
Pending aliases and function bodies can be built incrementally; verification
requires completion. Transitive constant/alias edits, operand batches, RAUW and
comparison-predicate changes recheck affected ifunc users through reverse links.
Resolver function linkage edits also check consumers. Rejected edits preserve
links, reverse-use order and use-list hints; clear_operand remains a deliberate
construction/teardown operation that can leave an unverifiable graph.
Vector GEP constant expressions use the same linked operand and shape rules as
GEP instructions. Vector splat syntax expands to a linked aggregate constant.
Vector lane constant expressions, symbol modifiers, and pointer authentication
constants own operand slots, so their inputs are visible to use-def analyses.
Function headers carry typed placement and linkage properties, return and
parameter attributes, attribute group links, and metadata links. Prefix,
prologue, and personality constants are operands owned by the function.
Function and call conventions share a numeric calling convention identity.
Legacy `hhvmcc`/`hhvm_ccc` names retain IDs 81/82 and print canonically using
those names, matching LLVM's reserved convention slots. Compact numeric forms
and spaced forms resolve to the same IDs; keyword prefixes are not accepted.
Function and call pointer address spaces follow the module data layout and
are checked when linking calls. Symbolic address spaces resolve through an
explicit type parsing context. Undeclared LLVM intrinsics acquire linked
declarations inferred from their call signatures.
Explicit call signatures and variadic forwarding are typed call properties.
The linked parser upgrades legacy typed-pointer syntax recursively to opaque
pointers in signatures, instruction properties, aggregates, constants, and
metadata. Access types remain explicit on memory instructions and GEPs.
The standalone type parser preserves legacy pointer types for callers
inspecting older syntax; complete module parsing normalizes them.
Each call owns its signature independently of the callee's declaration, as
required by opaque pointers. Callee operands may reference pointer constants,
including casts and symbol modifiers. Symbol modifiers preserve the target's
address space; `dso_local_equivalent` requires a function, function alias, or
ifunc, while `no_cfi` accepts global values.
Return attributes, per-argument attributes, and call attributes are separate
properties. Modern memory effects, pointer capture components, initialization
intervals, allocation kinds, and integer ranges have typed payloads. Structural
checks cover these payloads and their basic signature positions/types;
intrinsic-specific and complete signature-wide verification remain future work.

`Module::function_memory_effects(function)` resolves function attributes and
groups into a `MemoryEffects` restriction, including legacy readnone/readonly/
writeonly and argmem/inaccessiblemem forms. `call_memory_effects(instruction)`
combines restrictions using `CallSite & (DirectFunction | OperandBundles)`.
Constant constructor identities recover a direct function without changing the
graph. Indirect calls, aliases and remaining pointer casts retain the conservative
call-site restriction. Deopt/funclet bundles
can add reads, unknown bundles can add reads and writes, and ptrauth/kcfi
bundles add neither. Assume bundles describe facts without adding heap effects.
Call-site restrictions still take precedence. Effects are not inferred from
function bodies or general intrinsic names. Unresolved attribute groups and
unfilled callees return errors; foreign handles retain their usual errors.
Queries inspect current links and properties, so callee/attribute edits need no
cache invalidation. Parameter memory attributes are separate from these
function-wide restrictions.

`MemoryAccess` exposes `may_read`, `may_write`, `union`, and `intersection`.
`MemoryEffects` supplies unknown/none/read-only/write-only constructors, union,
intersection, and `overall_access`. Combination works per location, preserves
the default for unclassified and future location kinds, and normalizes redundant
or repeated overrides without changing the original attribute payload.
`MemoryLocation::ALL` enumerates current named locations.
`Module::instruction_memory_access(instruction)` provides a coarse dependence
query: ordinary/unordered loads read and stores write, while volatile or
stronger atomic accesses include both directions. Fences, atomic RMW/cmpxchg,
va_arg and catchpad/catchret conservatively include both;
calls use the combined effects above. These access results do not establish
removability, speculatability, or the absence of unwinding, nontermination,
control-flow, or synchronization effects. Contextual removal also checks the
control guarantees below.

`Module::call_behavior(instruction)` exposes independent `CallBehavior`
promises: `no_unwind`, `will_return`, and `no_return`. Call-site and directly
called function attributes (including groups) both contribute; one constant
bitcast is recognized, matching LLVM's control-attribute lookup. Constant
constructor identities are resolved first. Aliases and
indirect targets contribute no inferred guarantees. False means a guarantee
is unavailable, rather than asserting its opposite. `noreturn` prohibits
normal return, while `willreturn` permits returning control through unwinding;
both may apply together. Neither implies `nounwind`. Queries read current
attributes and links and report unresolved groups/callees and foreign handles.

`instruction_will_return(instruction)` follows LLVM's instruction-level
query: calls/invokes/callbr need an explicit willreturn guarantee; volatile
stores have no guarantee; other instructions return
true. This describes the instruction itself, not whether the containing
function returns normally. It does not establish removal or speculation safety.
`instruction_may_unwind(instruction, UnwindMode)` queries escape from the current
function. Ordinary calls consult nounwind; resume always may unwind, while
catchswitch/cleanupret depend on whether they unwind to a local block or caller.
Invokes inspect the first non-PHI instruction of the unwind destination:
catch-all null clauses and empty filters catch everything, partial landingpads
may permit escape, and cleanup landingpads distinguish `CleanupOnly` from
`IncludeSearch` (phase-one search can skip cleanup). Cleanup pads themselves
also distinguish those modes. Other funclet destinations retain local invoke
handling. Non-EH unwind destinations accepted during staged construction are
conservative. These queries supply facts for analyses and contextual DCE.

`instruction_may_have_side_effects(instruction)` combines potential memory
writes (including ordering/volatile dependencies), unwinding and lack of a
willreturn guarantee. An inline assembly sideeffect flag is preserved even
alongside restrictive call-site memory attributes. A false result does not
authorize moving or speculating the instruction and does not remove structural
requirements.
`instruction_is_removable_if_unused(instruction)` additionally retains
terminators, EH pads, token producers and calls with metadata arguments
(including historical debug intrinsics). Otherwise it uses the combined effect
query. It assumes no semantic uses remain; it does not perform liveness analysis.
The opcode/property-only Instruction::is_removable_if_unused remains available
as a conservative local query. The Module query reads current linked callee
attributes and permits unused calls proven to return, not unwind and not write
memory, as well as ordinary/unordered loads. No intrinsic or library-call
semantics are inferred; unknown call contracts, ordered/volatile memory, stores,
fences, VAArg and atomic RMW/cmpxchg remain conservative roots. Foreign/stale
handles and traversed unfilled callees report checked errors.

Inline assembly is a tagged value with a function type and structured flags.
Its only valid instruction use is the callee slot of call, invoke or callbr;
it cannot be loaded, stored, returned, cast, selected, passed as an argument or
placed in a bundle by treating its pointer type as an address. The shared
instruction operand validator enforces this during construction, ordinary/batch
edits, RAUW, call edits, instruction rewrites and final verification, returning
InvalidInlineAsmUse. Failed edits preserve the graph and hints. Results produced
by an assembly call are ordinary SSA values and can be used as data.

Inline assembly cannot be wrapped as ValueAsMetadata or inserted into a typed
metadata field; those operations return InvalidMetadata before publication and
retain their existing failure guarantees. The printer omits optional use-list
directives targeting an assembly object because it has no standalone address
spelling, while preserving native hint/use state. These value-role checks do not
complete target-specific assembly constraint validation.
Operand bundles describe byte-valued tags and typed input ranges in the call's
ordinary operands. Metadata call arguments are tagged wrappers; wrapped LLVM
values have reverse uses and function scope checks, while debug forward
references do not impose ordinary instruction dominance.
Atomic memory instructions use typed orderings and operation tags. Their
synchronization scopes are interned module-owned byte strings. Property edits
validate ordering combinations and memory types, and value operands retain
the usual use, scope, and replacement checks. For `cmpxchg`, success accepts
monotonic/acquire/release/acq_rel/seq_cst; failure independently accepts
monotonic/acquire/seq_cst, including an ordering stronger than success.
`AtomicOrdering::valid_cmpxchg_success`, `valid_cmpxchg_failure`, and
`permits_failure` expose these rules. `CmpXchgProperties::merged_ordering`
returns an ordering at least as strong as both outcomes (or `None` for an
invalid pair), without altering either stored ordering. The underlying
`AtomicOrdering::cmpxchg_merged_ordering` also works without an instruction.
Atomic loads/stores, cmpxchg, and RMWs require an access size of at least eight
bits and a power of two. `Module::atomic_access_size_bits(ty, elementwise)`
exposes the shared type/size check for analyses and transformations; additional
opcode-specific operation/type restrictions still apply. Pointer value widths
come from the current data layout and the accessed value's address space,
independently of the address space of the memory address. The already supported
elementwise extension validates each scalar element rather than total vector
width. Property edits, instruction rewrites, and store value replacements reject
bad sizes. Changing the module data layout remains a staged operation; semantic
verification rechecks atomic pointer widths against the new layout.
Call terminator destinations, funclet parents, handler blocks, and unwind
destinations are operand links. Verification checks normal-edge availability
for invoke results, ordinary dominance for callbr results, and funclet parent
tags and nesting. The default
parser and printer verify semantics; explicit unverified entry points support
inspection of linked intermediate modules that fail the semantic verifier.
Unverified output can retain numbered forward metadata references while their
payloads are staged; it does not invent definitions for them. Anonymous nodes
still need payloads to be spelled. Verified output requires completed published
metadata. The temporary constant-use census respects this diagnostic behavior.
Blocks expose an ordered item sequence for instructions and distinct debug
records, alongside the instruction sequence used by analyses. Debug-record
arguments are linked metadata values, and their insertion and erasure maintain
ordinary reverse uses without becoming executable CFG instructions.
Use-list directives are typed formatting hints with value or block handles and
permutation indices. They reorder existing ordinary use slots without creating
uses. `ordinary_uses` excludes PHI predecessor labels and metadata/debug
references, matching LLVM User operands; `Value::uses` retains all graph links
for transformations. Auxiliary links keep their positions during permutation.
A use snapshot detects changed uses. Operand, ordering, erasure, and metadata
attachment edits also discard the original hints conservatively: an arena
constant can keep its operands after losing its last printed user, so the
target's arena use list alone cannot prove a permutation remains printable.
Renaming preserves the hints.
The printer additionally checks assembly visibility without mutating the module.
Its temporary plan follows actual value and metadata roots, folds supported
constants, and interns typed expression shapes after normalizing their children.
Each serialized constant User contributes its input slots once. Directives are
emitted only when their source operand slots match the target's native ordinary
uses. Merged literals/expressions, removed operands and unpublished context users
can therefore suppress a directive while unrelated directives survive. A folded
target's directive can survive if all its incoming uses still correspond. An
active native hint does not by itself promise that the printer will emit it.
`Value::is_constant()` exposes LLVM's Constant category: literal/expression
values and global/function/alias/ifunc addresses. A global address is a Constant
even when its storage is mutable; its Value.constant payload is still None.
Inline assembly, instructions, arguments, blocks and metadata wrappers are not
Constants. Blockaddress's function/block input roles remain a dedicated exception
for label references, without classifying the block itself as a Constant.

Constant builders preflight both input types and this category before allocating
values/slots. The same guard applies to ordinary constant operand edits, batch
edits/RAUW, global initializers, function data and alias/ifunc targets, and is
rechecked by verification. Inline assembly cannot enter a cast, aggregate, splat,
GEP, comparison, vector operation or pointer-authentication constant merely by
having pointer type. Rejected kind checks preserve native state, interning,
reciprocal uses and hints. Foreign/stale handles and function-local inputs retain
their checked ownership/scope errors. Inline assembly remains a valid call target.

Immutable operand-free constants share value identity by type and normalized
payload within a module. Composite builders reuse existing values with the same
type, properties, and input handles. The least used input's reverse uses index
the lookup, so operand edits cannot leave a stale cache. Empty aggregates have
no inputs and use a value scan. Editing a shared constant affects every user.
Edits that make two existing constants identical preserve both stable handles;
the module does not automatically merge them. `fold_scalar_constant` exposes a
nonmutating `ScalarConstantFold`: `Literal(Constant)` for an operand-free result,
`Value(ValueId)` for a same-type constructor identity, or `Unevaluated`. Existing literals
also pass through the query. Bitcasts and address-space-cast chains returning
to their original type can return their original same-typed input, including
pointers/vectors. Scalar-pointer
GEPs return their same-typed base for zero/undef/poison indices when no inrange
information is lost; zero is chosen as a constructor refinement for undef/poison.
An empty index list is an identity even with inrange. Nonzero/symbolic indices,
nonempty inrange paths and layout-dependent offset cancellation remain unevaluated.
GEP identity folding checks source-type sizedness before the reader can retire
the original expression. Unsized structs/functions/void cannot disappear through
normalization; a sized homogeneous scalable struct can fold before the stricter
rules for retained GEP operations apply.
Identity results are one step; the printer
resolves chains iteratively. Integer i1 results use Bool, floating bitcasts retain
raw bits, and LLVM constructor undef/poison/no-wrap refinements are shared with
materialization. The query never allocates arena values or changes caches/uses.
`materialize_scalar_constant` consumes the same query and returns an interned result for supported scalar integer folds (including
constructor undef/poison refinements) and scalar bitcasts to floating types.
It also returns the existing handle for supported pointer constructor identities.
It leaves the original handle, operands, users and hints intact; passes select
uses to replace explicitly. Nonzero PPC double-double bit reinterpretation is
left unevaluated because it depends on target endianness. General floating
arithmetic, pointer and vector constructor canonicalization remain incomplete.
The parser applies supported scalar materialization recursively before linking
uses. Unused composite construction temporaries are retired only within its
fresh context, so they cannot contaminate literal use-list counts. Source
use-list targets follow the same constructor rules; all targets resolve before
any permutations are applied. Parsed expression spelling may therefore change
into a literal, undef or poison, as LLVM's constructors require.
`materialize_call_immediates` explicitly folds only declared immarg argument
slots of matching direct calls, retaining native graph nodes and unrelated
ordinary arguments, operand bundles and destination slots. Its edits are
transactional and no-ops keep hints. Verification still requires scalar literals
for these arguments: symbolic, unsupported, undef and poison forms fail.
`erase_constants(&[values])` retires an explicit set of constant nodes and their
input slots, provided every use belongs to another selected constant. Duplicate
IDs are ignored; it returns the distinct count. `erase_constant(value)` handles
one unused node. Non-constant values and outside executable, global, function,
metadata or debug users prevent erasure. All checks precede mutation, including
reciprocal-use checks; staged unfilled input slots can be torn down. Surviving
inputs retain their identity and relative use order even if now unused. Erased
handles become invalid and are never recycled. Explicit deletion also removes
immutable literal cache entries. If type-alias binding has left equivalent
stable handles, deleting the cache representative selects the first surviving
equivalent handle in allocation order; deleting a non-representative leaves the
cache untouched. Otherwise recreating the same literal gets a fresh handle.
Unrelated cached values retain identity. Actual edits discard use-list
hints, including hints targeting a retired node; failure and empty sets preserve
hints, names, links, caches and arenas. Repeated input slots are grouped by value
for reverse-use checks and unlinking rather than repeatedly scanning one list.

`remove_dead_constant_users(value)` discovers transitive constant users and
removes the portion that feeds no outside owner. Its root may be any value,
including a block label; the root itself survives. Live shared dependencies are
retained by iterative liveness propagation through constant inputs. Input
constants outside the discovered user graph and unrelated context nodes survive.
Metadata and debug-wrapper references pin a graph even when not printed; no
metadata salvage or replacement is implicit. Callers repair those references
explicitly. This can remove unused blockaddress graphs after retargeting their
printed users, allowing checked block erasure to proceed. Cleanup is iterative
and uses the same checked batch erasure, preserving state on failure and hints
on no-ops. Parser-only temporary pruning now reuses this checked retirement,
while retaining its existing policy of keeping operand-free interned literals.

LLVM source attribute-group references without a definition become resolved
empty groups at parse completion and print without dangling references. Native
reserved groups remain unresolved until explicitly defined; verification rejects
an incomplete native module. Empty groups retain identity and may be defined
later, activating their existing references.
ThinLTO summaries have module-owned handles. `SummaryDefinition` is an enum:
`Module { path: Vec<u8>, hash: [u32; 5] }`, `Flags(u64)` and `BlockCount(u64)`
have native payloads. `kind()` derives the entry kind from its payload.
`define_summary(number, definition)` fills a numbered entry, retaining a reserved
forward handle; `set_summary_definition(id, definition)` edits an installed entry
without changing its handle or module-item position. Duplicate definitions and
foreign edit handles are rejected before mutation.

The reader requires the module path and exactly five unsigned 32-bit hash words.
Flags/block counts follow LLVM's unsigned 64-bit reader, including saturation of
oversized unsigned source integers. Native clients use the bounded integer
payloads directly; the printer serializes them canonically. Paths retain arbitrary
bytes, including embedded zero and non-UTF-8 data.

`GlobalValue(GlobalValueSummary)` contains a `GlobalValueIdentity` (name bytes or
GUID) and ordered `GlobalSummary` definitions. Each definition has a module
summary handle, native `GlobalSummaryFlags` and `GlobalSummaryData` tagged as a
function, variable or alias. Function bodies expose instruction counts, native
function flags, calls and references. Variables expose flags, references and
vtable-function/offset pairs. Alias bodies optionally link to an aliasee.
`SummaryReference`
keeps target identity and typed read/write access together. `SummaryCallProfile`
distinguishes hotness from relative block frequency; contradictory nonzero
profiles cannot be constructed as one edge. `SummaryCallFrequency` validates a
28-bit scaled value with eight fractional bits; 256 represents one call per
entry. Its native constructor rejects overflow. The source reader first checks
u32 syntax and then truncates to LLVM's 28-bit CalleeInfo storage, checking any
hotness/frequency conflict before that truncation.

Native publication, edits and verification check module/global-value reference
kinds and module ownership. Filling a reserved forward entry or changing a
definition also checks its existing users before publication, so a later edit
cannot silently change a callee into a scalar or a module into a global-value
entry. Present alias targets require an aliasee definition from the same module
path; this is checked again when an aliasee or module path changes. Checks permit unresolved
forward nodes during staging, require their definitions on final verification,
and leave node allocation, numbering, item order and definitions unchanged on
failure. Calls and references may be recursive without recursive validation.

The reader checks the common/global/variable/alias schemas and native call
properties; optional boolean flags normalize as LLVM's unsigned nonzero tests.
The printer emits flags and optional properties canonically, preserving reference
order, summary order, target handles and actual string bytes. This does not
attempt to reproduce LLVM index merging or its reference-list sorting policy.

Function summaries have direct native `type_id_info`, `allocations` and
`callsites` fields. Rare type-ID information uses an optional box containing
`FunctionTypeIdInfo`: type tests, ordinary virtual calls and constant virtual
calls, with separate assume/checked-load categories. `SummaryTypeId` distinguishes
a raw GUID from a linked summary, while `SummaryVirtualFunction` adds its offset
and `SummaryConstVirtualCall` adds unsigned constant arguments. `type_ids()`
iterates every identity in semantic field order, including repeated targets.
Linked identities must refer to type-ID or compatible-vtable summaries; forward
publication and edits recheck these constraints. Raw GUIDs need no definition.
Repeated source lists concatenate into their semantic categories. An empty
native info object is semantically absent and prints without a typeIdInfo field.

`SummaryAllocation` has version classifications and memory-profile contexts;
`SummaryMemoryProfile` stores its allocation kind and actual 64-bit stack IDs.
The four allocation classifications supported by LLVM text have bounded tags.
`SummaryCallsite` stores an optional callee, 32-bit clone numbers and stack IDs.
Null callees retain their profile data, as needed by distributed indexes. Lists
required inside these records must be nonempty; callees must link to global-value
summaries. Typed edits validate before changing any installed payload. Integer
decoding follows the LLVM reader's unsigned rules, including u64 saturation and
u32 clone overflow errors. Stack-ID order and repeated IDs are preserved; no
external index table is needed to interpret the native data.

Function `parameters` contains ordered `SummaryParameterAccess` records: a u64
parameter number, a native `SummaryOffsetRange` and linked `SummaryParameterCall`
records for callee parameter/offset information. Callee targets retain typed
access and require global-value summary kinds, including when a forward target
is filled or edited. Repeated source params lists concatenate in order.

`SummaryOffsetRange` is an exact interval on the 64-bit integer ring, with
explicit `EMPTY`/`FULL` constants and conservative full default. Checked
`from_half_open` construction permits wrapping intervals but rejects ambiguous
equal endpoints; `from_signed_inclusive` accepts ordered signed bounds and
recognizes the full signed domain. `contains`, `cardinality` and
`half_open_bounds` query the actual set. `signed_bounds` returns its signed hull,
or None for empty; a wrapping set can have holes inside that hull. Native range
construction/queries have no source-text dependency.

The reader accepts LLVM's bracketed inclusive offset syntax and normalizes
arbitrary-width decimal or signed/unsigned hex tokens to signed 64-bit offsets.
Parameter numbers instead follow unsigned u64 saturation. Summary unsigned
fields also accept LLVM's unsigned hex tokens. The printer preserves exact
modular endpoints, with `[0, -1]` for empty and `[-1, -2]` for full. These spellings
survive the pinned LLVM reader's sentinel rules. The reader also accepts the
LLVM writer's conventional signed-min/max full-domain spelling as full,
correcting a source-derived reader/writer discrepancy documented in
`doc/llvm_bugs.md`. Printing a signed hull instead would lose wrapping holes.

`SummaryDefinition::TypeId(TypeIdSummary)` has name bytes, a native
`TypeTestResolution` and an ordered map from byte offsets to
`DevirtualizationResolution`. Six `TypeTestKind` variants distinguish unknown,
unsatisfiable, byte-array, inline, single and all-ones checks. Numeric properties
have LLVM's actual widths: u32 size-minus-one bit width, u64 alignment/size/inline
bits and u8 masks. Devirtualization has three bounded kinds and a byte-string
implementation name. Its ordered argument-vector map selects
`ArgumentResolution`, with four bounded kinds and native u64 info/u32 byte/bit
properties. Defaults match LLVM's native structs. Actual strings remain bytes;
there are no semantic kind/field keywords stored as strings.

Map construction and edits use ordinary typed BTreeMaps. Source duplicate keys
select the last resolution, as in LLVM; printing orders offsets and argument
vectors canonically. All native scalar/name properties survive serialization,
including non-default properties a current resolution kind may ignore. A later
kind edit therefore does not lose that stored data. Strings use normal LLVM
byte escaping, including quoted/non-UTF-8 implementation names.

`CompatibleVTableSummary` has name bytes and ordered `CompatibleVTable` records,
each carrying an address-point offset and an access-qualified summary reference.
Targets must be global-value summaries, with the usual forward-publication and
incoming-edit checks; order and repeated address points are retained. Function
type-ID information can link to either type-ID or compatible-vtable identities,
so cycles between function and compatibility data remain ordinary handle graphs.
Clearing a compatibility list leaves its identity available to those functions.

The summary reader directly constructs all six native definition families;
`SummaryValue`, `SummaryField` and their generic reader/printer are removed.
Per-family parsing checks required/allowed fields, shapes, bounded kinds and
integer widths. Empty argument-vector keys and empty compatible-vtable lists
are native states and roundtrip with explicit empty collections. The pinned LLVM
writer emits those states but its reader rejects them; this source-derived
discrepancy is recorded separately in `doc/llvm_bugs.md`.

This completes the generic ThinLTO representation migration, not all summary
consistency verification: cross-record cloning constraints, deeper type-ID
lowering constraints and LLVM-wide semantics remain separate work. Distributed
aliases now support an optional native target, including the aliasee: null state
emitted by LLVM's writer. None records unavailable target-summary data, with no
invented summary handle. Setting a target validates ownership/kind/same-module definition
checks; clearing one removes that relationship without changing alias identity
or item order. Forward Some targets still require completion during verification.
Names and explicit use-list formatting hints do not determine value identity.
Changing an operand immediately changes printed IR through its live graph link.
Unsupported source constructs produce diagnostics; there is no fallback module
containing opaque instruction bodies. Staged native construction may retain
unresolved type names or unfilled operand slots until explicitly completed and
verified.

## Native pass pipeline

The primary pass API (`llvm_passes::eliminate_dead_code` and its module-wide
variant) provides dead-code elimination over operand handles. It follows live
inputs and metadata, retains
effectful and structural instructions, removes dead SSA cycles, and replaces
debug-only references to dead results with undef. Removal eligibility uses
Module::instruction_is_removable_if_unused and native memory/control contracts.
Unused proven calls can disappear along with their newly dead input trees;
unknown calls, EH structure and debug/control calls remain conservative roots.
Ordinary and unordered atomic loads may be removed; ordered/volatile loads stay.
Module-wide
execution verifies the module once at each pass boundary.

`llvm_passes::analyze_affine_recurrences(module, function)` recognizes
constant-stride integer PHIs using CFG, dominance, typed operands and constant
folding. Its results hold block/instruction/value handles, not names. Arbitrary
integer widths, commuted addition and subtraction are supported; the signed
step is normalized to the integer width. Results describe modular evolution,
not no-wrap facts or termination, and must be recomputed after loop edits.
Unreachable/irreducible cycles, multiple latches, non-dedicated preheaders and
updates outside the latch are excluded from this simple analysis.

`llvm_passes::reduce_simple_countdown(module, function)` uses that analysis to
rewrite count-up/distance loops with a shared header/latch or a separate latch
directly in the graph. It discovers blocks through recurrence and terminator
links, so non-entry block layout does not affect matching. It
changes PHI inputs, the update and comparison, redirects distance uses, and
erases the redundant subtraction. Surviving handles, names, calls, blocks and
branches remain intact. Existing preheaders, computations before the loop,
effectful side paths and arbitrary exit code are preserved. Every eligible
recurrence in the function is considered, including multiple independent
loops; matching does not depend on total block count or the function entry.
The pass checks each complete pattern before splitting a branching/switch
predecessor's loop-entry edge, repairs the PHI through `split_edge`, and places
the new unnamed preheader immediately before the header. Prepared loops reuse
their existing preheaders. The limit is identified from the subtraction
operand, so additional function arguments do not depend on names or positions.
The public recurrence query continues to require a dedicated preheader; the
countdown planner uses an internal mode to recognize the outside predecessor
before splitting. Nonmatching loops remain unchanged; the result reports
whether any loop was reduced. A function-wide no-op preserves the graph.
Extra induction uses, arithmetic flags and metadata on changed instructions
currently prevent the rewrite. Both pass boundaries verify the module. The
`simple_countdown` example exercises this subpass and accepts an optional
`--function NAME` selection. Differential checks can pass
`--ignore-local-names` to `scripts/compare_x86_strength_reduce.py` to compare
numbered values/blocks rather than the two passes' debug naming choices.
The primary x86_strength_reduce entry point uses the native stage pipeline.
Its report preserves unsupported/prepared-only outcomes rather than implying
full Python formula/cost solver coverage. The historical pattern-based Rust
passes have been removed; the general Python solver remains unported.

`llvm_passes::reduce_scaled_address_loop(module, function)` follows affine
induction def-use links to power-of-two multiplies feeding prepared scalar byte
GEPs and memory addresses. Starts, strides, latch layout and exit predicates do
not select the pattern. Truncation, sign/zero extension and integer bitcasts
can connect the PHI to the actual index. Scales 2/4/8 become shifts by 1/2/3;
constant bits are read unsigned at the index width, and the shift must fit that
width. Memory access types and widths do not constrain byte-offset equivalence.

All instruction, result and operand identities survive. GEPs, memory operations,
updates and their properties/attachments remain intact. Multiply no-wrap facts
are dropped as a poison refinement, using the standard metadata rewrite policy.
Multiple address scales are planned and deduplicated before edits. Recognized
latch equality comparisons are commuted once to match the Python convention,
independently of address matching; other predicates stay unchanged. Calls,
extra induction/address users, separate latches and arbitrary exit code survive.
Scoped calls process only the selected innermost loop region, preserving nested
regions for their own calls. Dedicated preheaders remain required by recurrence
analysis. Function-wide execution considers all eligible recurrences; unmatched
or unprepared scales remain unchanged and a repeat is a no-op.
The `scaled_address_reduction` example composes GEP preparation and this subpass.
With `--function NAME --prepare-header HEADER`, it first prepares that loop and
constructs LCSSA, then lowers GEPs, reduces scaled addresses and cleans up only
the returned temporary exit PHIs. The comparison driver accepts repeated
`--rust-arg` options to forward these binary arguments. This sequence covers the
migrated subpasses, not the complete x86 strength-reduction formula solver.

`llvm_passes::form_lcssa(module, header)` constructs loop-closed SSA for the
selected reachable natural loop. It returns all added boundary/reconstruction
PHIs as cleanup candidates, or `None` without mutation for unsupported cases.
It handles multi-block loops, multiple exits, downstream merges/cycles,
non-dedicated exits and repeated CFG edges. PHI uses occur on incoming edges,
so existing loop-edge exit PHIs already close those uses. A direct path retains
Python's output where dedicated exits dominate all uses. Otherwise it creates
exit boundaries and uses native SSA repair for downstream uses and reachable
outside inputs of non-dedicated exit PHIs. Exit-local ordinary uses read the
boundary PHI directly, rather than the helper's value before an end definition.
All decline checks precede mutation; original handles and CFG links survive.
Unreachable uses, metadata and debug records are left alone. Token results are
ignored, matching LLVM; escaping metadata results remain unsupported.
Loop-edge availability permits invoke normal results and excludes unwind-edge
inputs. Results need not dominate unrelated exits where they are unavailable.
The pass verifies both SSA and the selected loop's LCSSA property before success
(`InvalidLcssa` reports a failed closure postcondition). It does not recursively
close newly introduced values in other loops. The `form_lcssa` example selects
a function/header; `scripts/compare_llvm_lcssa.py` compares named natural loops
with Python, ignoring local names. `--allow-extensions` reports native success
on Python-declined cases separately from matches; mismatches remain visible.

`llvm_passes::simplify_loop(module, header)` prepares a reachable natural loop
with a single-edge, hoistable preheader, one backedge and dedicated exits. It
returns new block handles, an empty list for an already prepared loop, or
`None` without mutation when unsupported edge/EH handling is required. The
whole plan is checked before allocation. PHI merging uses predecessor-group
splitting; new blocks are unnamed and original value/block identities survive.
Shared landingpad exits use split_landingpad_predecessors for every unwind
predecessor, including outside-loop invokes. The loop's copied pads become
separate dedicated exits; the original handler becomes an ordinary continuation
with a PHI preserving its exception result. Outside copied pads remain outside
the loop. Preflight checks all pad predecessors and every other planned edit
before mutation. Windows funclets and unsupported source terminators still
return None without edits, even after earlier plans were accepted.
Analyses are rebuilt before later stages. Parallel entry/backedge occurrences
are counted separately, following LLVM's preheader/latch queries rather than
Python's distinct-block test. Normal invoke/default callbr predecessors can gain
pure branch preheaders or dedicated exits through the shared native edge query.
Indirect/funclet edges that need unsupported preparation still decline. Already
valid preheaders do not require rewriting their terminators.
The example and driver accept `--simplify` before LCSSA, optionally combined
with `--cleanup`, to exercise all three native stages.

`llvm_passes::remove_trivial_phis(module, phis)` cleans an explicit set of
temporary PHIs after loop rewrites. A PHI with one distinct non-self incoming
value is replaced through every ordinary/metadata/debug use and erased. Selected
PHI users are revisited until stable; PHIs outside the set retain their handles
even if their inputs become equal. Mutually dependent selected PHIs also collapse
when their strongly connected component has exactly one distinct external input.
Components are processed with dependencies first and current operands re-read,
so folding one component never leaves stale replacement handles in another.
Components with no external input or distinct external inputs are not collapsed
as a group; individual trivial PHIs can still simplify within them. Empty/all-self
PHIs remain. All candidates
are validated before mutation, duplicates are deduplicated, and both boundaries
verify the module. Use this after transformations finish relying on temporary
LCSSA boundaries. The `form_lcssa` example and differential driver accept
`--cleanup` to exercise construction followed by this cleanup step.

`llvm_passes::run_lsr_stages(module, function, layout)` composes the migrated
native stages. It snapshots innermost natural-loop headers, lowers scalar GEPs
first, then prepares each loop, constructs LCSSA, runs countdown and scaled-address
rewrites scoped to that header, and cleans up the returned temporary PHIs.
Loop-free functions remain unchanged. Reports distinguish reductions, preparation
without a matching reduction, unsupported preparation and unsupported LCSSA.
Successful earlier edits survive a later stage declining. `changed()` counts
stage edits, including temporary PHIs that cleanup removes; it does not promise
a net textual difference. The `native_lsr` example accepts `--function NAME`
and emits these reports to stderr with `--report`. An empty function selector
matches unnamed definitions for compatibility with the Python comparison driver.
The smaller `run_lsr_stages` subpipeline remains independently callable. The
primary x86 entry point now uses `run_lsr_pipeline`, adding native formula
generation, selection and application before temporary-PHI cleanup and DCE.
Its policy and `SelectionOptions` arguments control legality/ranking and search
budget; costs remain provisional. `formula_solution` reports the complete
selection or no-use/no-solution outcome. Application errors retain typed causes
and leave earlier verified preparation intact.

The generic `ir::Context` already implements stable IDs, operand slots, and
reverse uses. LLVM needs its own module ownership and value producers for
globals, constants, arguments, and blocks, so the first slice follows that
pattern without tying LLVM to Machine IR properties.

### Floating shadow counters

`reduce_shadow_induction_in_loop(module, header, layout, policy)` replaces at
most one eligible header-PHI integer-to-float conversion per call with a typed
floating PHI and fadd/fsub update. Native exact constants initialize it; no
assembly spelling or host floating conversion is involved. The source width
must fit the destination significand, a backedge upper bound must be proved,
and source reads must not wrap (range or widened arithmetic-flag proof).
Targets opt in through `StrengthReductionPolicy::legal_shadow_float_type`;
the x86 policy currently allows float, double and x87. Strict-FP functions are
declined because a final unused update could alter exception flags.

Emission stages a two-instruction cycle, then verifies conversion-user changes
transactionally before retiring the cast. Debug/metadata users keep their
operand slots. Stable handles distinguish shadows whose debug names coincide;
the printer allocates unique assembly names. `ShadowInduction` reports are
snapshots: the conversion is retired and later DCE may remove reported counters.
Failures retain `ShadowInductionError` and the driver has a distinct
`StrengthReduceError::ShadowInduction` cause. The default pipeline runs this
stage after LCSSA, before its countdown/address and exit preparation stages.
The standalone API can also handle a cast outside the loop; a cast whose source
has already become an exit LCSSA PHI is not a header-PHI candidate.

### Exit-test preparation

`prepare_lsr_exit_conditions(module, header, layout, policy)` analyzes exiting
counter reads using typed SSA/CFG links. It sinks single-use integer compares or
clones shared ones before their branches, preserving properties and metadata.
Eligible rotated exit reads become post-increment fixups; the earliest condition
dominating the latch anchors newly materialized counter updates. Earlier exits
with potentially shared pre-increment uses are excluded. Nonrotated loops retain
the latch terminator as anchor. Maximum/select-bound rewriting runs first through
`simplify_lsr_maximum_bounds`, followed by fresh analysis. The standalone helper
returns `MaximumBoundRewrite` snapshots (comparison, select, counter, bound and
new predicate). Equality/inequality against max(1,n) becomes a signed/unsigned
relational test for a unit counter starting at one. The signed 1+smax(0,n) form
also works when n+1 cannot wrap, proved by nsw or native range facts.

Maximum rewrites require an invariant bound and an equality edge that exits,
with the test dominating the unique latch. Comparison result/operand identities
survive; stale metadata and samesign are dropped while dbg/annotation remain.
Debug uses do not prevent a rewrite. Referenced selects remain until ordinary
DCE can salvage their debug values. `maximum_bounds()` exposes these edits on
exit preparation and `changed()` includes them.

The default pipeline rebuilds analysis after preparation. Its report owns the
marked user/value pairs and moved/cloned identities, with no borrowed analysis
or syntax data. These are preparation snapshots; later DCE may erase reported
instructions. `ApplicationPlan::prepare_with_increment_position` validates a
custom non-PHI loop anchor dominating the latch and preserves it in expansion
options/cache keys. The standalone application API can still use default latch
placement. The `lsr_exit_conditions` example prints prepared IR or fixture-summary
rows without running formula application.

### Unused induction exit values

`rewrite_lsr_exit_values(module, header, layout)` replaces a counter pair's live
exit-PHI operands with invariant expressions derived from the observed equality
exit. Unit-stride equality supplies an iteration-count residue modulo the
arithmetic width; same-width affine exit values remain correct even when the
control counter wraps. This is not a general exact trip-count query.

All live ordinary in-loop uses must belong to the PHI/update pair. Multiple exit
PHIs and predecessor edges are planned together; one unprovable edge declines
the whole pair. A shared conservative DCE liveness walk excludes already dead
arithmetic users without deleting the pipeline's temporary LCSSA handles.
Prepared preheader/unique-latch loops with one exit block, constant target
strides, matching widths and pointer bases are supported. Non-integral pointers
are outside this address model. Live recurrence uses keep their counters.

Expansion stages native SSA instructions, then commits exact operand slots in
one verified transaction. CFG, exit-PHI/result identities and predecessor slots
stay unchanged. Failure removes emitted instructions; constants and invalidated
formatting hints may remain. Ordinary DCE belongs to the caller and salvages
retired counter debug values. The default pipeline runs this stage before
LCSSA cleanup/DCE, reports `exit_values`, and retains typed `ExitValueError` /
`StrengthReduceError::ExitValues` causes. Formula reports' removed-instruction
counts include this shared pipeline cleanup, independently of selection status.
The `lsr_exit_values` inspector exposes the standalone materialization phase.

### Accounting for invariant registers used elsewhere

`CandidatePlan::collect_invariant_fixups(analysis, policy)` walks initial formula
registers through the native recurrence term DAG and their opaque value inputs.
Modeled arithmetic contributes its operands; an external opaque producer stays
one value. Invariants also read by a reachable, header-dominated unmodeled
instruction get a basic use and an explicit one-register formula. This exposes
the cost of keeping that register to the existing shared-register solver.
Globals and other constants, opaque loop-local producers, lifetime markers and
comparisons against progressing counters do not add these uses.

One representative user per invariant is sufficient for register accounting.
Repeated eligible occurrences remain distinct native operand slots. A PHI use
occurs on its incoming predecessor edge: only header-dominated edges are added,
even if the same value occurs on bypass edges of that PHI. Per-fixup and group
outside-loop flags follow those edge locations. Existing use indices remain
stable, and register-use indices identify the actual destination group.

Collection returns the number of added slots, is idempotent before generation,
and rejects calls after generation with `CollectionAfterGeneration`. Plan
updates are atomic; the IR is read-only, though expression interning may grow
on failure. The snapshot must still match its source graph and expression arena.
The primary pipeline collects invariants before generating reuse candidates;
the low-level plan constructor continues to use exactly the supplied groups.
`lsr_select --invariant-fixups` enables collection and prints added exact-slot
records before its selection report. Those slots use normal native application
transactions, including PHI-edge placement, without a separate rewrite path.

### Reusing tested invariant expressions

`ExpansionInputs::capture` retains native invariant values consumed directly by
an ICmp whose conditional branch dominates a loop header. The branch consumes
any poison in its operands. `ExpressionExpander` may therefore reuse that exact
source value, including flagged arithmetic, at an insertion point strictly
dominated by the consuming block and reached by the value's definition. The
check uses the final insertion point after loop hoisting, not the original
requested user. Availability and guard dominance are separate requirements.

Freezing the comparison, computing an unused comparison or bypassing its
branch provides no such proof. A request before the consuming branch cannot
reuse the tested arithmetic. Expressions containing any enclosing recurrence
are excluded even when invariant in an inner loop: their requested increment
phase still matters. Recurrence-free reuse is independent of those options.
Algebra-only `ExpansionInputs::from_data` records no tested-value claims.

Collection describes the immutable source graph before its module borrow is
released. The owned snapshot and expression arena must still match the graph
at expander construction; unrelated mutation is excluded by the expander's
exclusive module borrow during emission. This adds no CFG or operand edits
and uses existing emission rollback/application transactions. Source names do
not participate. The `lsr_expand --before=BLOCK` inspector can materialize an
expression at a block terminator without replacing a function return; its
default mode retains the return replacement behavior.

### Congruent induction-variable cleanup

`replace_congruent_ivs(module, header, layout)` folds constant integer header
PHIs and shares equal same-type PHIs/increments. It consumes native recurrence
analysis and exact operand identities. The private expansion expression
projection is read-only here; it emits no instructions. Cleanup inventories
every modeled header PHI rather than applying expansion's cheap eight-update
reuse heuristic. Non-integral pointers remain outside the address model.

A representative must pass expansion's shared phase-specific definedness proof:
its initial value and stride may not reintroduce poison promises or canceled
dependencies absent from the canonical expression. If no such source exists,
exact cyclic SSA congruence can still prove sharing, preserving instruction
properties, semantic metadata, predecessor identity and opaque SSA inputs.
Equal modular algebra alone is insufficient. Identical flagged updates can be
shared; different loads, calls and freeze results are not equated by syntax.
Poison-recovering shifted PHIs remain opaque in recurrence analysis.

Redundant increments are replaced only when the source reaches all target uses.
Direct add/subtract/GEP updates may move before a redundant increment when
their step is available and checked motion preserves all SSA dominance. A
failed movement declines that increment merge. PHI-edge and auxiliary debug
uses participate in verified operand replacement. CFG and surviving result/
operand identities are retained. Dead instructions remain for caller DCE;
earlier verified edits survive a later error.

The default pipeline runs this stage after formula materialization and before
exit-value rewriting/temporary-PHI cleanup/DCE. `congruent_ivs` reports constant
PHIs, merged PHIs, merged increments and moved increments. Typed causes are
`CongruentIvError` / `StrengthReduceError::CongruentIvs`; shared DCE counts
remain in the formula solution report. The `lsr_congruent_ivs` example exposes
standalone output before DCE for comparison with Python's actual helpers.

### Placing surviving integer increments

`place_lsr_increments(module, header, position)` moves existing constant-step
integer add/subtract updates of two-input header PHIs across blocks to just
before the selected position. Commuted addition is supported; reversed
subtraction, nonconstant steps, multiple latches and same-block updates decline.
The insertion point must belong to the natural loop and permit ordinary
instruction insertion. Every result use must be an instruction operand slot
dominated by that point; auxiliary/debug users conservatively retain the update.
The shared insertion-point dominance query handles ordinary and PHI-edge uses.

Arithmetic may produce unused poison on a newly executed path, but has no
immediate execution effects. Checked movement verifies operand availability and
all source uses transactionally. Failed candidate movement restores layout and
use-order hints exactly. Surviving result/operand IDs, flags, attachments and CFG
remain unchanged. Earlier successful moves survive a later error. No new
instruction is emitted. Typed setup causes are `IncrementPlacementError` and
`StrengthReduceError::IncrementPlacement`; `IncrementPlacementReport` counts
actual cross-block moves and exposes `changed()`.

The default pipeline applies this phase after congruent/exit-value rewriting,
temporary-PHI cleanup and DCE. Dead arithmetic users therefore cannot block a
move, and counters erased by cleanup report no unnecessary motion. Preparation's
selected point is a retained terminator or branch comparison; no intervening
phase rewrites CFG or deletes a live branch condition. Per-loop reports expose
`increment_placement`, including its changes in the overall outcome. Pattern-only
stage execution does not perform this general-pipeline cleanup. The standalone
`lsr_increment_placement FILE FUNCTION HEADER BLOCK [BEFORE_VALUE]` inspector
uses the block terminator when no named insertion value is supplied.

### Primary pass API migration

`x86_strength_reduce(&mut Module, FunctionId)` resolves the module target layout,
falling back to the x86 default when no layout is present. It returns a typed
`StrengthReduceError` with a loop/GEP preparation, shadow induction, exit-test preparation, congruent-IV cleanup, exit-value rewriting, increment-placement or
formula-solution cause. The explicit-
layout `x86_strength_reduce_with_layout` returns the same report and error types. Reports expose per-loop partial coverage and change
information; successful earlier edits remain when a later stage declines.
`prepare_scalar_geps_with_layout` now names the native `lower_scalar_geps`
operation and takes module/function handles too. Native recurrence results use
the plain name `AffineRecurrence`.

`x86_strength_reduce`, `native_lsr`, `loop_preheader` and `loop_lcssa` examples
parse/print the native model and use graph editors. The two strength-reduction
command names share one driver, including unnamed function selectors and
optional per-loop reporting. The loop helpers process deeper natural loops
first and report a declined stage. The old scalar_gep_syntax_preparation example
has been removed; scalar_gep_preparation is the native replacement.

Historical string-based pass helpers and signatures have been removed.
General LSR solver completion is independent of this API migration.

### Textual model retirement: shared reader and foundational tests

The native reader now imports temporary lexical helpers from
llvm_parse/lexical.rs. They scan comments, quotes, delimiters, top-level fields
and function body boundaries without constructing an alternate IR. Source
strings are temporary reader state. Historical module/constant readers and all
compatibility helper aliases have been deleted.

All fourteen foundational tests in tests/llvm.rs now use native modules, operand
handles and semantic constant/metadata/assembly data. Type-name namespace and
recursive layout diagnostics also use native modules. Numeric assembly slots
are derived by the printer rather than asserted as stored argument names.
Multiple textual terminators can start implicit blocks, matching LLVM's
AsmParser/LLParser.cpp; constructing multiple terminators in one native block
still fails verification. Unknown opcodes are rejected instead of retained as
opaque instruction text. Multiline strings are checked by their decoded bytes
and canonical roundtrip, and exception-handling input includes its required
personality. ModuleID comments are not semantic module data.

### Pass oracle retirement

All pass tests now use the native model. The historical llvm_passes::syntax
implementations and their string-based replacement/recurrence/preparation
helpers have been deleted. The twenty-four original pass cases remain as
native regressions. They check typed per-loop reports, RAUW rollback and exact
uses, structural preheader/exit/PHI links and GEP/scale behavior. The four linked
pass comparison suites retain their handle/use-list assertions without invoking
a second Rust IR model. Recurrence expectations state explicit graph facts.

Sixteen committed Python outputs in tests/fixtures/python_passes cover seven
countdowns, six load/store address cases, one non-unit-stride address pipeline
and two standalone LCSSA cases.
scripts/generate_llvm_pass_expectations.py regenerates them directly with Python
llparse; --check verifies without writing. Its manifest identifies the Python
commit, hashes the imported Python sources (including generated modules), and
records fixture transformations plus input/output hashes. Normal cargo tests
need neither Python nor LLVM. Debug names are normalized through the native
printer before comparison. These are targeted reference expectations, not a
claim of full Python strength-reduction parity.

No source, test, example or script depends on the removed syntax model.
The compatibility IR, parser/constant parser, printer, layout adapters and
historical roundtrip example have been deleted. The primary reader/printer
modules export only graph APIs. Replacement and deletion checks include native
handle/use-list invariants, verified corpus roundtrips and the full test suite.
This completes retirement of that alternate representation; it does not imply
complete LLVM IR support or full Python LSR parity. Remaining gaps include
general intrinsic schemas/upgrades, global-symbol lifecycle APIs, complete
ThinLTO field schemas and the general LSR formula/cost solver.

### Direct equality-test countdowns

The native countdown subpass also handles integer recurrences used only by
their own update and an eq/ne latch exit test, without requiring a separately
computed distance. Starts and limits must be available on the loop entry edge;
strides can be arbitrary nonzero integer constants, including negative and
wide values. The new counter is limit minus the old induction value modulo its
width, initialized with limit minus start and advanced by the negated stride.
The equality/inequality predicate is unchanged and compares the new update to
zero. This preserves exit decisions without assuming termination, no-wrap or
an invertible stride. Zero-limit comparisons are already canonical and skip.

Both operand orders and backedge orientations work; the latch may be a separate
block and unrelated side effects remain in place. Body instruction, result and
operand identities survive. Initial subtraction is folded for literal inputs
or placed before the actual preheader terminator. A branching/switch entry is
split only after checking the entire pattern, so bypass paths do not execute
new initialization. Dominance queries check entry-edge availability. Original
induction uses outside the pattern, no-wrap flags, samesign, metadata on changed
instructions, zero stride and unresolved/undef/poison constants decline without
allocating values or changing CFG. Already rewritten loops remain unchanged.

The committed Python preheader fixture checks the direct-test pattern through
both the standalone subpass and composed pipeline. A small independent graph
interpreter checks 5,040 start/limit/stride/predicate combinations over i2/i3/i4,
including wrapping and nonterminating cases. Additional cases cover separate
latches and preserved calls, i1/i7/i32/i128, strides beyond 64 bits, constant
initial-distance folding, negative-stride reversal and declines before entry
splitting. The full x86 cost/formula solver is still separate work.

### Closed opcode tags and retirement audit follow-up

Instruction keyword recognition uses Option<Opcode>; unknown tokens cannot be
stored in instruction tags. Constant-expression families bind a concrete opcode
only after recognition, leaving literal/symbol keywords in their own grammar.
Module/function use-list directives have explicit keyword boundaries, including
tabs and compact bodies, independently of instruction recognition. Labels may
still use those directive spellings. Invalid instructions keep physical source
line diagnostics in both verified and unverified readers.

The retirement follow-up also removed an orphaned llvm_ir/syntax/verify.rs that
was no longer reachable through Rust module declarations. The earlier audit
checked callers and primary paths but missed that tracked file. Tracked-file
and directory scans now accompany caller and Cargo target checks; no syntax
model sources remain. This corrects the source cleanup without changing the
already retired API surface.

## Global definition and initializer guarantees

Native symbol queries accept a `ValueId` for a function, global variable, alias
or ifunc. `global_value_linkage` and `global_value_is_dso_local` expose linkage
and explicit/implicit locality; they perform no target-dependent inference.
`global_value_is_interposable` combines arbitrary-replacement linkage with the
typed module `SemanticInterposition` flag. Weak/linkonce/common/extern-weak
linkage remains interposable even for a DSO-local symbol.

`global_value_is_definition_exact` excludes interposable symbols, ODR and
available-externally variants, and function definitions carrying `nobuiltin`
(including attributes supplied by a group). `global_value_has_exact_definition`
additionally requires a definition. Declaration queries describe the native
builder's stored definition intent; unfinished bodies/targets are allowed
during construction, and clients must verify before analyzing executable IR.

`global_value_is_declaration_for_linker` includes available-externally
definitions. `global_value_is_strong_definition_for_linker` additionally
excludes weak-for-linker linkage; it does not incorporate dynamic interposition
or `nobuiltin`, so IPO should prefer the exact-definition query. Linkage also
provides `is_interposable`, `is_discardable_if_unused` and `is_weak_for_linker`.

`global_has_definitive_initializer` permits reasoning about a global's initial
value when it has a filled initializer, is not interposable and is not
externally initialized. It does not imply immutability after initialization.
`global_has_unique_initializer` permits modifying an initializer that will reach
the final executable: a strong linker definition without externally-initialized
storage. An ODR definition may have a definitive initializer without a unique
one. Both queries report `BrokenLink` for an unfilled initializer slot rather
than offering an unusable guarantee. Queries preserve the graph and use order;
non-global, retired and foreign handles return errors. Malformed flags propagate
errors when the query depends on them, with independent answers short-circuited.

## Alias object queries and definition constraints

`alias_aliasee_object(alias_id)` returns the underlying global variable,
function or ifunc ValueId, or None when the supported walk finds no unique
object. It follows aliases, nonzero as well as zero GEP bases, bitcasts,
ptrtoint/inttoptr, and Add/Sub constant expressions. Add requires a single
object-bearing side; Sub rejects an object-bearing right side before inspecting
its left. Address-space casts and other operations stop the object walk, matching
local LLVM Globals.cpp::findBaseObject. IFuncs remain object endpoints; their
resolver is not the aliasee. The query does not prove equal addresses, a legal
alias definition, interposability or target object-file representability. Native
handle errors propagate, unfinished traversed slots report BrokenLink, and the
iterative walk terminates on cycles without changing the graph or use ordering.

Completed aliases require a global value or constant-expression target. Null,
undef, poison and other bare literal targets are invalid. Ordinary aliases may
refer to definitions and constant expressions containing definitions, including
integer address expressions; declarations and available-externally targets are
invalid. Available-externally aliases require available-externally global-value
targets throughout their chain. Alias cycles and interposable aliases in the
aliasee expression are rejected. The checker follows constant operand links and
aliases without recursing into function bodies or global initializers. Final
verification checks completed definitions independently of checked setters.

`set_operand`/`set_operands`, RAUW and constant edits revalidate alias targets and
transitive alias users using the existing final-graph operand transaction. Batches
may fix a temporary cycle when their joint final graph is valid. Unfilled links
and declarations remain usable during forward construction, but callers must
finish them before verification. Known invalid literal targets, cycles and
incompatible linkage are rejected by checked assignments.

Function/global linkage changes and global initializer removal preflight alias
users through constant expressions. Aliases pin the required definition until
the client repairs them. `set_indirect_symbol_properties` checks its own aliasee
and dependent alias/ifunc users against proposed properties, restoring the
previous properties if validation fails. No-op/failure states retain identities,
operands, reverse-use order and formatting hints. Jointly changing an alias's
linkage and target can be staged by clearing its target, changing properties and
binding the replacement before verification. Target-specific assembly-time
expression representability and broader global-property verification remain
separate work.

## Native debug-expression operations

`DebugExpression` holds LLVM DIExpression uint64 words as native numeric data.
`from_operations` constructs them from checked `DebugExpressionOperation` values;
`from_elements` preserves any raw word sequence, including unknown or truncated
ones. `elements` is lossless and independent of source spelling. Operation
constructors accept bounded DebugSymbol Operation tags and exactly the argument
count used by local LLVM DIExpression::ExprOperand::getSize. Encoding/flag tags
cannot be operation opcodes. This is LLVM's DIExpression word framing, not the
full DWARF bytecode format; known operations outside LLVM's supported expression
semantics retain its default one-word framing.

`operations()` decodes tagged opcodes and argument vectors, reporting unknown
opcodes or truncated arguments with their word offsets. Numeric arguments are
never mistaken for opcodes. Fragment and location-operand queries consume this
view: `fragment` returns the first fragment offset/size without narrowing or
end-offset arithmetic; `location_operands` returns sorted, distinct LLVM_arg
indices without counting through gaps or overflowing at u64::MAX. These are
structural inspection APIs, not expression execution, stack validation,
entry-value/fragment placement checks or target DWARF support guarantees.

Module methods `debug_expression`, `add_debug_expression`,
`define_debug_expression` and `set_debug_expression` expose native query,
construction, source-numbered definition and editing. They use the ordinary
context-owned specialized metadata payload and publication graph, with no
parallel expression store or parser dependency. Querying another metadata kind
returns None; forward shells report BrokenLink. The setter fills inline shells
or edits existing expressions, retaining identity, numbering, distinctness and
publication. Source-numbered forward shells first use the typed definition API,
following generic metadata's lifecycle. Other installed kinds are rejected.
Equal numeric words are no-ops even when source symbolic/numeric choices differ,
preserving hints and the original payload. Real edits use the checked metadata
transaction and invalidate hints. Known complete native streams use symbolic
opcode tags; unknown/truncated raw streams remain numeric and round-trip without
silently claiming semantic validity. This adds inspection/construction APIs;
existing parser, printer and verifier behavior is unchanged.

## Metadata use snapshots and reference replacement

`metadata_uses(node)` returns every immediate reference as a MetadataUse snapshot
with node ID, tagged MetadataUseOwner and index. Owners cover metadata payloads,
named roots, metadata-as-value wrappers, globals, ifuncs, functions and
instructions. Repeated edges are separate uses; `metadata_users` deduplicates
owners in first-use order. Results use deterministic category/arena/field order,
not insertion-time reverse-use order. Queries scan current context storage;
there is no second reference cache to keep synchronized. Definition module items
and source-number maps preserve identity and are not ordinary uses. Debug/call
consumers appear through their wrappers, whose ordinary Value uses can be
inspected separately. Indices in specialized metadata are actual field positions,
including intervening non-reference scalar fields.

`replace_all_metadata_uses` and `replace_metadata_uses_where` redirect immediate
references without erasing either node or changing its payload, numbering or
publication identity. Self references participate and cycles may be created.
Predicates inspect the unchanged graph; identity replacements skip the predicate.
`set_metadata_uses` applies selected (snapshot, replacement) pairs against one
final graph. Duplicate identical assignments count once; conflicting targets,
stale positions/targets and foreign/retired owners fail. It returns the number
of changed references. Snapshots are not persistent edge handles and must be
refreshed after edits that shift positions.

Replacement checks publication/function scope and native payload/operand links
through the final descendants of changed references. Failure restores all changed
edges before returning, preserving node identities, LLVM OperandIds, reverse-use
ordering, counts and hints. No-ops preserve state; real edits invalidate use-list
hints conservatively. Forward targets remain supported. The edit follows generic
metadata construction contracts; implemented module-flag checks still run in
final verification, and deeper debug referent-class checks remain incomplete.

A roundtrip regression also closes a reader gap: inline !{...} in a function
header is skipped as a balanced metadata token, so its brace is not taken as the
function body. Constant-bearing inline header tuples now print/reparse correctly;
Python already accepts those inputs. Header SSA locals remain rejected, consistent
with LLVM's ordinary metadata-node rules.

The ordinary-MDNode/local-argument-list distinction is now enforced as described
below. Native scope-transaction regressions keep provisional local tuples
explicitly unverified and repair them before checking valid source I/O.

## Metadata classes and ordinary-node verification

`MetadataNodeData::class()` and `Module::metadata_class(id)` distinguish
`MetadataClass::Node` (LLVM MDNode) from `MetadataClass::ArgumentList` (DIArgList).
Forward shells report None from the module query; foreign handles fail. Shared
context handles remain usable while class-sensitive consumers can inspect the
semantic tag without matching source names. DIArgList derives from Metadata,
not MDNode, in LLVM; its SSA-valued arguments are local metadata rather than
operands of a global metadata tuple.

Ordinary nodes cannot contain function-local LLVM values. Neither class can
wrap a metadata-typed LLVM value again as ValueAsMetadata. Complete module
verification now rejects those graphs, plus argument lists in ordinary node
fields, numbered definitions, named roots and global/function/instruction/ifunc
attachments. Context wrappers may hold argument lists, with existing operand
and function-scope validation retaining their local contracts. Valid debug
records with DIArgList inputs print/reparse through that wrapper path. Argument
lists always stay inline: shared constant-only lists cannot gain temporary global
metadata numbers either. A regression covers two debug records sharing one list
after replacing its local argument with a constant.

Known class constraints are also checked before publication and reference
replacement. Generic payload edits recheck existing consumers when a node's
class changes, rolling back the payload/slots/uses/hints on failure. Forward
references are still allowed; filling a globally published forward shell with
an argument list fails without altering the shell or its consumers. Numbered
argument-list definitions fail before allocation. A free or appropriately
wrapped provisional local tuple can be repaired in place into DIArgList while
preserving its typed LLVM operand slots.

Construction remains separate from complete verification: anonymous ordinary
nodes with provisional local operands may still be assembled for graph edits,
but they are invalid completed LLVM metadata and verify() rejects them even
when they are not printed. Tests of these staging/scope contracts use explicitly
unverified I/O and assert that final verification fails until repaired. This
closes the known ordinary-node/local-value class gap; deeper per-debug-field
referent schemas and other metadata semantic checks remain separate work.

## Native debug argument lists

`add_debug_argument_list(&[ValueId])`, `debug_argument_list(node)` and
`set_debug_argument_list(node, &[ValueId])` construct, inspect and edit DIArgList
without assembling metadata fields or parsing source. Arguments retain order,
duplicates and individual types. Native value categories and local function
scope are checked; ordinary constants/global values may mix with locals.
Queries return None for other installed kinds and BrokenLink for unfinished
shells/inputs. The setter accepts an existing list or a fresh anonymous,
non-distinct shell. Numbered nodes and other installed kinds are rejected.

Edits retain the metadata identity, wrappers and operand slots at surviving
positions, retire removed tail slots and allocate fresh growth slots. Existing
wrapper scope is checked against the final graph; failures restore payloads,
reverse uses and newly allocated slots. Equal input lists preserve all state.
Successful changes conservatively invalidate use-list hints. Raw preallocated
slots must first be installed using generic metadata construction; this API
rejects unlisted slots rather than orphaning them. Installed unfilled list
inputs can be filled through the typed setter.

This API does not renumber DW_OP_LLVM_arg references in associated expressions.
Clients must update those expressions when changing argument order or count.
The PHI cleanup regressions use the constructor to hold local-value metadata
uses through a transformation; real debug-record tests check replacement and
editing through verified printing/reparsing.

## Poison-generating instruction flags

`Instruction::has_poison_generating_flags()` identifies explicit poison promises
from typed properties: integer nuw/nsw/exact/disjoint, cast nuw/nsw/nneg/nonnull,
icmp samesign, GEP inbounds/nusw/nuw, and fast-math nnan/ninf. Fast-math handling
includes arithmetic, comparisons, casts, PHIs, selects and all call forms.
Unfilled optional properties contribute no flags; this is a structural query,
not a verification or safety proof.

`Module::drop_poison_generating_flags(id)` removes those promises and reports
whether anything changed. Result and operand handles, links, names, order and
metadata attachments survive. Reassoc/nsz/arcp/contract/afn permissions survive.
No-op and invalid-handle errors preserve all state; real edits conservatively
invalidate use-list hints. The operation uses native properties and does not
print/parse or rebuild instructions, so CFG/PHI/call identities remain intact.

The classification follows LLVM's Instruction/Operator flag helpers, extended
to modern flags already supported by this IR. Reference implementations:
[Instruction.cpp](https://github.com/llvm/llvm-project/blob/main/llvm/lib/IR/Instruction.cpp)
and [Operator.cpp](https://github.com/llvm/llvm-project/blob/main/llvm/lib/IR/Operator.cpp),
inspected on 2026-10-17, alongside the local pinned checkout. Unlike the current
upstream contextual helper, this API is limited to explicit instruction flags:
it does not inspect or change intrinsic boolean control arguments. Nor does it
remove poison-generating metadata or call attributes. A caller must separately
handle those contracts and prove movement/speculation safety; division by zero,
memory faults, operand poison and side effects remain possible.

## Merging blocks through native CFG edits

`merge_block_into_predecessor(block)` contracts a block into its one distinct
predecessor when that predecessor's branch/switch targets only this block.
Parallel edge occurrences are supported. It returns the surviving predecessor
or None for an ineligible CFG. Full module verification precedes any eligible
edit; verification failures and foreign/retired handles leave state unchanged.
Cheap CFG checks may decline staged inputs before full verification. Self loops, address-taken
blocks, cyclic entry PHIs, convergence.loop region hearts and special
predecessor terminators are ineligible. Moving a convergence.loop across the
predecessor's convergent operations could invalidate its block-sensitive region.

Entry PHIs are replaced simultaneously by resolved incoming values, including
ordinary, debug and metadata uses. Their instructions/slots/results are erased
along with the connecting terminator and old block label. Surviving instruction,
result, operand and debug-record handles stay unchanged. Records move in item
order and acquire the surviving parent, while successor PHI labels retain their
slots and redirect to that parent, including backedges and repeated edges.
The predecessor keeps its name and layout position. Removed names leave the
context name map. No new handles are allocated.

All eligibility checks precede the ordinary atomic operand transaction. After
it succeeds, teardown and splicing operate on prevalidated storage without
further fallible steps; ineligible/error paths retain the original context.
Successful merges conservatively invalidate use-list hints. Clients must rebuild
CFG/dominance/loop analysis views after mutation. Native and source regressions
cover handle/use invariants, debug records, PHI chains/cycles, parallel edges,
loop backedges, special terminators and split-then-merge reconstruction.

The llvm_roundtrip example and scripts/probe_llvm_value_corpus.py accept
`--merge-blocks` to exercise fixed-point contraction before verified
printing/reparsing, optionally followed by `--dce`. Corpus reports retain the
per-file merge count separately from DCE's removed-instruction count.

## Native integer range metadata

`IntegerRangeSet::from_intervals(bits, bounds)` validates nonempty, non-full
unions of half-open modular integer intervals. Bounds use arbitrary-precision
IntegerValues normalized to the supplied width. Their signed lower bounds must
increase; overlapping or contiguous intervals, including modular-boundary
contiguity, are rejected. Construction preserves interval order rather than
silently sorting/merging malformed metadata. `bit_width`, `intervals` and
`contains` expose native data and width-wrapped membership without source I/O.
This models !range unions, not a general analysis lattice with empty/full states.

`range_metadata(node)` decodes an ordinary context-owned tuple from its typed
value links. Bounds must be scalar integer constants (including native constant
expressions that fold to integers), with one common width. Poison/undef and
symbolic bounds are rejected. `instruction_range(id)` queries an explicit
load/call/invoke attachment; integer vector results use their scalar width.
Forward shells/unfilled operand slots report BrokenLink. Return range attributes
and inferred callee facts are separate from this query. The range is a promise
about defined results; values outside it can produce poison.

`add_range_metadata(&range)` constructs an anonymous tuple with ordinary shared
integer constants and reciprocal operand slots. `set_instruction_range(id,
Some(&range))` replaces only that instruction's attachment, leaving shared old
nodes alive; None removes it. Equal ranges/removing an absent attachment are
exact no-ops. Known opcode/type/attachment errors precede allocation. Existing
generic payload/operand editors support in-place edits of shared range nodes.

Known range contracts are checked when attaching metadata, cloning with explicit
attachments, rewriting a published payload, redirecting metadata references,
changing a bound value and changing transitive constant-expression inputs.
Simultaneous operand assignments use their final graph; rejected edits restore
payloads, identities, slots, use ordering and hints. Source-numbered definitions
and unfilled inputs can still be staged; final module verification checks the
completed shape, placement, scalar widths, intervals and bounds independently.
Invalid contracts report InvalidRangeMetadata (broken handles/links retain their
ordinary errors). Other metadata schemas remain separate coverage work.

Instruction rewrites now filter discarded metadata inside their transaction,
before validating the new operation. This lets a load/call with !range become
an operation that cannot carry it, while no-ops retain all original metadata and
failures restore it. The legacy AMDGPU atomic upgrade uses the same policy;
its existing regression retains annotation while dropping range on atomicrmw.
The range rules follow local Verifier.cpp::verifyRangeMetadata and
visitRangeMetadata. Small-width tests compare interval acceptance with an
independent bitset oracle; native and source tests cover shared graphs, wide and
wrapped bounds, vector results, edits, rollback and verified print/reparse.

## Explicit pointer-result metadata

`PointerResultMetadata` is a native snapshot of nonnull, result alignment,
dereferenceable bytes and dereferenceable-or-null bytes. `instruction_pointer_metadata`
decodes these four explicit attachments through their context-owned nodes and
typed value links. It does not infer attributes, address-space-specific null
semantics, or nonnull from dereferenceability. Result alignment is separate from
the alignment of a load's memory access. Absent byte counts and Some(0) differ;
the complete unsigned i64 range, including u64::MAX, is preserved.

Nonnull and alignment apply to scalar pointer loads; dereferenceability metadata
also applies to scalar inttoptr results. Calls/invokes use attributes instead.
Nonnull requires a node without operands. Besides empty tuples, LLVM's zero-
operand DIExpression and DIAssignID classes are accepted; expression words are
numeric data rather than MDNode operands. Numeric promises require a single
i64 constant, including supported constant expressions that fold to integers.
Alignment must be a nonzero power of two no greater than MAX_ALIGNMENT (2^32).
Zero dereferenceable byte counts are accepted, matching metadata's verifier
contract rather than the stricter attribute constructor. Pending nodes/inputs
are supported during construction and report BrokenLink from complete queries.

`set_instruction_pointer_metadata(id, facts)` edits the four promises together.
It preserves other attachment order/identity and reuses unchanged fact nodes.
Changed facts receive fresh nodes so shared old nodes remain intact. A default
snapshot removes these promises. Placement, alignment and remaining attachment
contracts are checked before allocation; semantic no-ops preserve all state.

Range and pointer metadata now share instruction publication and consumer-edit
validation. Checks cover ordinary attachment edits, cloning with explicit
attachments, final verification, shared payload/reference replacement and bound
operand/constant-expression changes. Rejected edits preserve payloads, slots,
reverse-use ordering and hints. Instruction rewrites filter discarded promises
inside their existing transaction before checking the new opcode, preserving
no-op/failure behavior. Other metadata schemas and broader semantic inference
remain separate coverage work. Rules were checked against local Verifier.cpp's
visitDereferenceableMetadata and visitInstruction, LangRef.rst's load/inttoptr
sections, and DebugInfoMetadata.h's zero-operand node constructors.

Fresh reader construction defers known instruction metadata contracts until
links, types and upgrades are complete. Verified reading then checks them;
unverified reading preserves malformed contracts for inspection/repair and
restores checked native editing before returning. This private construction
phase is not an option for native callers to disable validation. For example,
the historical Bitcode/compatibility-{3.9,4.0,6.0}.ll fixtures attach nonnull to
!{i32 1}; those graphs remain readable/printable unverified, while verified
reading rejects them under the current operandless-node rule. Their RUN lines
disassemble stored bitcode rather than verifying that textual fixture. Python
llparse also preserves a minimal version through parse/print; no Python
semantic-verifier bug is inferred from that I/O behavior.

## Alias scopes and domains

`AliasScopeIdentity` distinguishes self-reference from a metadata byte-string
name. `AliasScopeDomain` and `AliasScope` are typed snapshots retaining the native
node ID, identity, optional description and scope-to-domain link. Their module
queries validate the complete tuple schemas without source text. Domains have
one/two fields, scopes two/three, and identity edges must point to the node
itself or hold a string. Descriptions are actual optional metadata byte strings.

`add_alias_scope_domain` and `add_alias_scope` construct fresh distinct self
identities or reuse an identical nondistinct named tuple. This preserves the
normal constructor uniquing behavior for named nodes without replacing stable
IDs after arbitrary generic graph edits. `add_alias_scope_list` and
`alias_scope_list` retain scope order and multiplicity. Empty operandless nodes
are valid empty lists, including DIExpression/DIAssignID; this uses LLVM operand
counts rather than interpreting expression words as metadata edges. Forward
scopes/domains can be staged, with complete queries reporting BrokenLink.

`instruction_alias_scopes` and `set_instruction_alias_scopes` expose the
alias.scope/noalias attachments as AliasScopeAttachments. None and Some(empty)
remain distinct. Setters preserve other attachment order/identity, reuse
unchanged lists and leave replaced shared lists/scopes/domains alive. Handle,
schema and remaining attachment checks precede allocation; equal lists preserve
all state, including during forward construction.

Published lists validate their scopes and domains during attachment, cloning,
final verification and generic metadata edits. Editing a shared descendant
rechecks affected lists through fixed-depth list/scope/domain links, so cycles
cannot cause unbounded recursion. Metadata-reference transactions now recheck
known consumer contracts for visited metadata owners too, catching changes to a
scope's domain or identity. Rejected changes roll back payloads/references and
preserve hints. Reader construction keeps the existing deferred-check policy,
so malformed schemas remain inspectable and repairable unverified.

The rules follow local Verifier.cpp::visitAliasScopeMetadata /
visitAliasScopeListMetadata and LangRef's noalias/alias.scope section. These APIs
model explicit graph facts; they do not prove no-alias results or automatically
remap inlining/cloning scopes. Explicit cloning/remapping and optional declaration
domination queries are described below; complete declaration lifetimes remain
outside these attachment APIs. Generic edits retain context-owned
identities rather than performing LLVM-wide metadata uniquing; clients should
refresh snapshots after editing.

## Noalias scope declarations

`declare_noalias_scope_intrinsic` reuses or constructs the native
void(metadata) declaration for llvm.experimental.noalias.scope.decl. Existing
conflicting symbols/prototypes fail before allocation. It does not infer an
intrinsic attribute set. Calls can be built with ordinary typed CallProperties,
metadata-as-value wrappers and linked operands, without a source reader.

`noalias_scope_declaration(id)` identifies direct calls and returns a
NoAliasScopeDeclaration snapshot with wrapper, list and scope IDs. Known
declarations require the exact nonvariadic signature and declaration-only
function, an ordinary call, a metadata-as-value node argument and a list with
exactly one valid scope/domain graph. Ordinary, indirect and aliased callees
return None; malformed known declarations error. Unfinished arguments or scope
graphs report BrokenLink from complete queries.

`set_noalias_scope_declaration(id, scope)` retains the call and argument slot,
creating fresh list/wrapper nodes so other shared consumers survive. Equal
scope IDs preserve all state, including during forward construction. Failed
links restore fresh arena entries and hints. Generic argument/callee edits use
their proposed values, and simultaneous changes validate the final call graph.
Shared list/scope/domain and wrapper-reference edits recheck declaration users.
Final verification also rejects unused declarations with a malformed prototype.
Reader deferral preserves malformed known calls/prototypes unverified and
restores checked native editing before returning.

Checked instruction construction/rewrites now allow pending metadata contracts;
final verification requires completed graphs. The local LLVM references are
Verifier.cpp::verifyNoAliasScopeDecl and the intrinsic-call checks, plus
Intrinsics.td's definition. LLVM's default verifier enforces the structural
single-scope rule. Optional declaration-domination checks are described below;
no complete lifetime analysis, automatic remapping or no-alias proof is inferred.

## Optional noalias declaration-domination checks

`noalias_scope_declaration_conflict(function)` returns a deterministic
NoAliasScopeConflict witness when one declaration dominates another declaration
of an equivalent scope. The record holds both instruction IDs and the
dominator's actual scope ID. `verify_noalias_scope_declaration_dominance` is the
opt-in error-only gate. Default Module::verify behavior remains unchanged.
Both APIs require a linked CFG and complete declaration schemas, preserve all
state, and can be used independently of other instruction semantic verification.

Unreachable declarations follow LLVM's vacuous-dominance rule: any other
declaration of that scope dominates an unreachable use, even if the definition
is also unreachable. A single static declaration in a loop has no conflict with
itself. Sibling declarations do not individually dominate a join simply because
their union covers every path. These are instruction-dominance checks, not
dynamic lifetime or path-overlap analysis.

Scope grouping recognizes LLVM tuple-uniquing equivalence for nondistinct named
scopes/domains, including description fields, without merging native IDs.
Distinct nodes and self-reference identities stay separate. Thus witnesses may
refer to declarations whose native named-scope IDs differ but whose tuples
would be uniqued by LLVM. Lists' own identities do not affect scope grouping.
Groups follow first appearance in function layout; unreachable witnesses take
precedence within a group, otherwise dominator preorder and instruction order
select the pair. Results are deterministic and snapshots must be refreshed
after editing.

Reachable declarations sort by dominator-subtree preorder and local position.
An adjacent overlapping pair of subtree intervals proves a conflict; no
quadratic declaration-pair scan is needed. Group processing is O(D log D) in
addition to CFG/dominator construction and metadata decoding. All group sizes
are checked, including groups skipped by the pinned LLVM optional verifier's
32-declaration cutoff.

The reference rules come from local Verifier.cpp::verifyNoAliasScopeDecl and
Dominators.cpp's value/instruction overload. Tests cover a portable adaptation
of LLVM's optional-verifier fixture, distinct/named identities, large groups,
unreachable blocks, loops, diagnostics and readonly/error behavior. An
independent path-removal oracle checks 11,664 native four-block CFG/declaration
placements, including parallel edges and cycles. Fresh-scope editing repairs a
64-declaration conflict through the native setter.

## Cloning and remapping alias scopes

Three native helpers support callers duplicating a selected instruction region:

1. `declared_alias_scopes(instructions)` collects scopes from completed direct
   noalias declarations in first-occurrence order, deduplicating native IDs.
2. `clone_alias_scopes(scopes)` returns ordered `(old, fresh)` pairs, once per
   native input ID. Fresh scopes have distinct self identities, keep the original
   domain and optional description, and differ across calls. Equivalent
   nondistinct named tuples share one fresh scope within a generation, matching
   LLVM context uniquing without merging old native IDs. Empty input is a no-op;
   invalid/incomplete inputs fail without retaining allocations or hint changes.
3. `remap_alias_scopes(instructions, mapping)` updates declarations plus both
   alias.scope/noalias attachments on exactly those instructions, returning a
   count of changed instructions. The map applies simultaneously to original
   scopes; chains/swaps do not cascade. Equivalent named tuples match one scope,
   while distinct/self identities match by ID. Explicit entries retain their
   requested target IDs. Identity entries do not canonicalize other IDs.

For example, after copying instructions with the native instruction clone APIs,
collect the original region's declared scopes, clone them, and apply the returned
map to the copied instruction IDs. These helpers intentionally keep original
domains, following CloneFunction.cpp::cloneNoAliasScopes/adaptNoAliasScopes.
Descriptions are retained verbatim rather than adding a textual name suffix.
The caller chooses the region and proves the semantic validity of duplication;
there is no automatic inlining/lifetime analysis or instruction cloning here.

Remapping preserves list order/duplicates, absent versus empty attachments,
unrelated attachment order/identity, instruction IDs and operand slots. Changed
lists/wrappers are fresh and shared among affected selected consumers when they
shared an old root. Existing list/wrapper payloads and unselected consumers are
untouched. No global metadata RAUW is used. Selected instructions may span
functions because the scope graphs contain no local values.

All map entries are checked, including unused entries. Identical duplicates are
allowed; conflicting mappings (also for equivalent source scopes) report
ConflictingMetadataAssignment. Repeated instruction IDs count once. Complete
declaration/list/scope/domain schemas are required. Metadata lists and wrapper
values are staged, final attachments validated, and declaration arguments
changed in one operand transaction before an infallible attachment installation.
Any error restores allocations, operand links, reciprocal use order and hints;
no-ops preserve all state. Existing source number/name maps are untouched.

Tests cover shared source/copy roots, scope generations, equivalent named
identities, simultaneous swaps, native cross-function construction, empty lists,
foreign/pending inputs, readonly failures and verified print/reparse. An internal
test forces failure at the final operand transaction to verify full rollback
after staging fresh attachments and wrappers while use-list hints are active.

## Branch weights and successor swaps

`branch_weights(node)` decodes a completed branch_weights profile tuple into
ordered integer constant ValueIds. `instruction_branch_weights(instruction)`
also validates the opcode's weight count. Both return None for other named
profile families; absent instruction profiles also return None. Known malformed
schemas report InvalidBranchWeights and unfinished nodes/value links report
BrokenLink. Queries do not mutate state. Counts remain unsigned bit patterns at
the linked constants' native widths; no i32 narrowing or probability normalization
is applied. Foldable integer constant expressions are accepted like other native
constant queries; symbolic, poison, undef, vectors and nonintegers are rejected.

`BranchWeightProfile { weights, expected }` also exposes the optional origin
marker as a boolean, without classifying unmarked weights as measured data.
`branch_weight_profile` and `instruction_branch_weight_profile` return this full
snapshot; the weights-only queries omit the marker. Native construction through
`add_branch_weight_profile` and `set_instruction_branch_weight_profile` sets
weights and origin together. The weights-only setter preserves a completed
existing origin and defaults to no marker when creating or repairing a profile.
Origin-only changes receive a fresh tuple; full-profile no-ops preserve identity.

`add_branch_weights_metadata(weights)` builds a nonempty tuple from existing
integer constant handles, with reciprocal metadata operand uses. Repeats and
integer widths are preserved. `set_instruction_branch_weights(id, Some(weights))`
replaces that instruction's prof attachment with a fresh weight tuple, leaving
other consumers of the old tuple intact. Equal handle lists retain the old node
and all state. None removes a recognized branch_weights record, including a bad
count on an unsupported opcode, but retains other named profile families.
Unclassifiable malformed/pending roots still report errors. Other attachments
retain order and identity. All inputs and unused supplied weights are checked;
errors restore fresh nodes/slots, reciprocal uses and hint flags.

Weight counts follow the pinned Verifier.cpp::visitProfMetadata: branch, switch,
indirectbr and callbr use successor counts; select uses two; call uses one; invoke
uses one execution count or two normal/unwind weights. This includes a weight on
an unconditional branch, which that verifier permits despite the prose guide's
conditional-only wording. Any integer constant width is accepted by that verifier;
MDBuilder's usual native construction uses i32. The optional expected origin is
also supported, following the [LLVM branch-weight schema](https://llvm.org/docs/BranchWeightMetadata.html)
and [ProfDataUtils origin/offset helpers](https://github.com/llvm/llvm-project/blob/main/llvm/lib/IR/ProfDataUtils.cpp)
checked on 2026-10-17. It precedes the first weight and does not contribute to the
opcode's count. This addition was required by three benchmark corpus files whose
LLVM version is newer than the pinned local checkout. Unknown or repeated marker
strings are rejected rather than treated as weights or opaque semantic fields.

`swap_branch_successors(id)` exchanges conditional true/false destinations and
the corresponding two weights, retaining origin and leaving the condition unchanged. The caller
chooses when this behavior change is valid or complements the condition
separately. PHI incoming occurrences need no repair because predecessor
multiplicities stay identical, including parallel edges. Instruction IDs, operand
slots and unrelated metadata survive; shared old profiles are never rewritten.
Other named profiles are retained. Equal destinations still require a profile
swap if weights differ, while equal destinations and symmetric weights are an
exact no-op. Known malformed weights are rejected before changing the branch.
Fresh profile construction precedes one atomic operand swap; no fallible work
follows successful operand assignment.

Checked construction, attachment replacement, cloning and final verification
enforce the branch-weight schema. Generic metadata payload/reference changes,
direct or simultaneous weight assignments, RAUW and transitive constant edits
recheck the published instruction consumers against their final proposed graph.
Invalid edits restore prior payloads, links, operand/use order and hints. Completed
tuple profile records require at least two operands and a string header, including
other named profile families; their further payload schemas are not inferred.
Known operandless specialized nodes cannot satisfy this prefix. Other specialized
debug nodes retain generic class checks: their LLVM operand layouts differ from
their source fields, and deeper profile validation for these layouts remains open.

Forward metadata nodes and unfilled weight inputs remain supported in checked
construction. Definite header/count/type errors are still rejected; complete
queries and final verification require filled inputs. Fresh-reader construction
defers these contracts until binding finishes, so unverified parsing/printing can
retain malformed profiles for native repair, including bad opcode placement.
Function profiles and remaining profile-family semantics are separate coverage
work. Clients refresh weight snapshots after generic graph edits.

References are local Verifier.cpp, ProfDataUtils.cpp, MDBuilder.cpp,
Instruction.cpp and Instructions.cpp. Tests cover native construction, all supported opcode forms,
wide/zero weights, forward completion/repair, shared roots, parallel PHIs,
malformed forms, no-ops, readonly errors and verified print/reparse. A forced
late operand failure checks complete rollback with an active use-list hint.
Additional regressions exercise generic graph edits, transitive constants,
simultaneous assignments, attachment RAUW, clone rejection and rewrite metadata
filtering. A reciprocal-but-corrupted graph proves final verification checks
headers and weight values independently of the public setters.
Expected-origin regressions use minimized weight pairs from PENNANT's Parallel
and Driver inputs and Shootout hash2, including a high-bit unsigned i32 weight.

## Function entry-count profiles

`FunctionEntryProfile { count, synthetic, import_guids }` is a native snapshot
of function_entry_count or synthetic_function_entry_count metadata. The count
and each GUID are scalar integer constant ValueIds, including foldable integer
expressions. Widths, bit patterns, import order and duplicates remain explicit.
`entry_count_profile(node)` reads a completed tuple; `function_entry_profile(f)`
also checks the function role and single-prof cardinality. Other named tuple
families return None. Wrong shapes/types report InvalidFunctionProfile and
unfinished nodes/inputs report BrokenLink. Functions without prof return None,
including declarations; an attached profile on a declaration is an error.

`function_entry_count(f, allow_synthetic)` exposes LLVM's effective-count rule:
zero is a count, a real UINT64_MAX means unknown/no samples, and a synthetic
UINT64_MAX remains a count when synthetic counts are enabled. The full snapshot
retains all distinctions, including a present real unknown-count record.
`function_import_guids(f)` returns sorted unique unsigned GUIDs for real profiles,
including ones with an unknown count. Synthetic profiles contribute no effective
GUIDs, but retain their raw import list in the snapshot. Numeric queries reject
unsigned values larger than u64 instead of narrowing or asserting. Wider native
integer types with representable values still work; raw snapshots preserve values
that cannot be represented by the numeric helpers.

`add_function_entry_profile` builds a fresh tuple from existing integer handles.
Unlike LLVM's set-based builder, it retains explicit GUID order/duplicates and
scalar widths. `set_function_entry_profile(f, Some(profile))` replaces prof with
a fresh tuple, preserving shared old consumers and unrelated attachment order
and multiplicity (including repeated type metadata). Duplicate old prof entries
are repaired at their first position. None removes all prof entries, including
malformed/duplicate records and profiles on declarations. Equal single profiles
and absent removals preserve exact state. Scalar values and remaining attachment
scope/class constraints validate before allocation; errors restore new nodes,
slots, reciprocal use order and hint flags. Existing constant identities survive.

These are additive explicit APIs, without new default verifier/parser/generic
function-metadata constraints. Forward metadata graphs remain available through
existing generic construction; refresh snapshots after editing them. Integer
requirements follow the functional consumers in local Function.cpp::getEntryCount
and getImportGUIDs, rather than treating its looser minimal verifier check as a
complete usable-count schema. Other profile families remain generic metadata.
The source references are Function.cpp, MDBuilder.cpp::createFunctionEntryCount
and Verifier.cpp::verifyFunctionMetadata in the pinned LLVM checkout.

Tests cover native construction, effective real/synthetic/sentinel rules, wide
integers, shared profiles, order/duplicates, active hint no-ops, repeated other
attachments, pending completion, declaration/duplicate repair, foreign/invalid
inputs, readonly errors and verified print/reparse.

## Selective metadata copying with value maps

`clone_metadata_with_values(roots, mapping)` returns remapped roots without
changing existing metadata, operand slots, wrappers or publication roots. It
copies precisely the nodes that reach a changed typed LLVM value input;
unaffected nodes retain their identities. All roots share one mapping, so cycles,
shared paths and duplicate roots remain shared. Copies retain distinct flags and
all scalar/specialized fields but are anonymous rather than inheriting source
numbers. Output roots follow input order. Caller-controlled publication then
uses ordinary attachment/wrapper/named-root APIs and their consumer checks.

Maps apply simultaneously to original direct typed inputs. Chains/swaps do not
cascade, and constants' internal graphs are not recursively rewritten. All map
entries require owned, live, same-typed values, including unused entries;
identical duplicates are allowed and conflicts report ConflictingValueMapping.
All reachable payloads and installed typed input links must be complete and
reciprocal. Ordinary nodes cannot contain function-local values; argument lists
must have coherent original and remapped local scopes. A complete DIArgList map
can move its values to another function. Foreign, pending, wrong-type and
incoherent-scope inputs fail before allocation.

An iterative graph walk records typed inputs and reverse metadata edges.
Ancestor closure finds affected nodes, including whole affected cycles. Fresh
shells are allocated in deterministic traversal order; the complete new graph
and its sparse operand slots are staged before link/class/scope validation.
Errors restore arena lengths, exact reciprocal use order and hint flags.
Identity/unused maps preserve all state when no installed input changes.
Unchanged siblings, original numbering, named roots and shared source consumers
remain untouched. The remapper does not copy metadata-as-value wrappers or
debug records, infer inline scopes, or refresh unchanged alias/loop identities.
The block-copy API below orchestrates instruction results, records and wrappers
on top of this remapper. Inline scopes and alias/loop identities remain explicit
caller decisions.

Shared metadata reachability checks now use iterative depth-first traversal too,
preserving field/error order, forward-leaf handling and the original seen-set
effects. This lets local-scope validation coexist with deep named metadata
graphs without recursive traversal. Native tests clone a 4,096-node path while
moving a DIArgList between functions in the same context.

Tests also cover sparse specialized fields, scalar preservation, source/copy
publication, sharing, cycles, maps, class/scope failures, no-ops and verified
print/reparse. An independent path oracle checks 4,096 four-node cloning cases;
another checks reachability and visited sets across 65,536 graph/start/target/
previsited combinations. A forced late scope failure proves rollback after
fresh list slots and uses have been installed, with an active use-order hint.

## Basic-block cloning

`clone_block_to_end(source, destination, name, mapping)` appends a fresh block to
a function definition. It preserves typed instruction properties, result debug
names, metadata attachments and the exact mixed instruction/debug-record order.
All instruction definitions are allocated before installing operands, supporting
self-referential PHIs, backedges and debug records that precede their definitions.
The source must have complete, reciprocal operand links and metadata payloads;
the destination may be under construction but cannot be a declaration.

`BlockClone` exposes the new block and old/new instruction, debug-record, value
and assignment-ID pairs. Instruction pairs include void instructions. Value
pairs contain the block first, then instruction results in source order, then
changed automatically remapped metadata wrappers in first-use mixed-layout
order. Explicit caller mappings and unchanged wrappers are omitted. Assignment
IDs follow metadata discovery order. These maps support later CFG wiring and
successor-PHI repair without consulting names or printed text.

Caller maps apply once to external inputs and require live, same-typed values,
even for unused entries. Identical duplicate entries are allowed; conflicting
entries and attempts to override owned source block/result values fail.
Cross-function copies need mappings for every external local value or label.
Constants retain shared internal graphs; map complete constant roots when needed.
Explicit metadata-wrapper mappings take precedence over automatic remapping.

Attachments and wrapper roots share one selective metadata remap, preserving
shared paths and cycles. Every reachable DIAssignID receives a fresh distinct
identity, consistently substituted through copied stores, records and metadata
containers. Other unaffected roots remain shared. Value-as-metadata and
DIArgList wrappers follow copied definitions and external value mappings.
Explicit function bindings move to the destination; globally bound wrappers
remain global unless their remapped contents become local. Source wrappers,
metadata and publication roots are unchanged.

This is a staged duplication operation. The caller establishes that duplication
is semantically valid, connects incoming edges, repairs PHIs in the copied block
and external successors, and restores dominance and EH/convergence placement.
Debug inline scopes and alias/loop identity adaptation also require caller
decisions; existing alias-scope cloning APIs can provide the latter's alias
portion. Local instruction contracts, types and metadata scopes are checked.
Region copies use the batch API below. These APIs do not perform inlining or
automatic repair of CFG boundaries.

Errors restore fresh arena lengths, destination layout, exact pre-existing use
lists and use-order hint flags. Names are installed only after fallible checks,
preserving the existing name map on rejected edits. Tests exercise native
self-loops, cross-function forward debug uses, assignment tracking with a full
debug descriptor fixture, external PHI repair, landingpads, callbr exit mappings,
global-to-local argument lists and late failure after allocating copied objects.
Successful examples pass native verification and stable print/reparse checks;
these checks do not establish LLVM runtime or full inlining equivalence.

## Region cloning

`clone_blocks_to_end(sources, destination, mapping)` appends a batch of blocks in
the requested order. Each source entry pairs a BlockId with an optional new debug
name. Sources must be distinct live blocks from one function; they need not be
contiguous, in their original layout order, or closed under control-flow edges.
The destination must be a definition and may be the source function. An empty
selection validates destination/maps and otherwise preserves exact state.

`RegionClone` returns ordered old/new block, instruction, record, value and
assignment-ID pairs. Value pairs start with all selected block labels, then
instruction results in block/instruction order, then changed metadata wrappers
in mixed-layout first-use order. Explicit external maps remain separate. The
single-block API delegates to this implementation and retains its return shape.

All new block labels and instruction results exist before any operands are
installed. One complete map rewrites internal branches, cross-block PHIs and
SSA/debug references, including backedges and forward references. The region
shares one metadata remap and one fresh identity per reachable source DIAssignID,
even when the copied store and debug assignment occur in different blocks.
Mixed instruction/record layout is preserved separately in every block.
Source-function membership is indexed once for the batch, rather than scanning
the function's full layout for every copied block.

External maps have the same simultaneous, same-type rules as single-block
copying; all owned definitions in the entire selection are protected from
overrides. Cross-function external locals/labels require explicit maps. Constant
graphs retain shared identities: use clone_constants_with_values with returned
definition maps, then replace selected copied operands where necessary. No
automatic remapping of constant interiors, debug inline scopes, or alias/loop
identity decisions is implied.

Internal edges follow the copied blocks, while unmapped external exits retain
their original destinations. Callers wire incoming edges and repair boundary
PHIs, and establish duplication validity, dominance and EH/convergence placement.
A whole-function body copied to an empty compatible definition can be complete
immediately; copying a subregion may leave a staged graph until boundary repair.
Names are installed only after validation. Any failure rolls back the entire
batch, including metadata/wrappers, destination layout, exact old uses and hints.

Tests cover a reordered loop body copied across functions, cross-block forward
debug references and argument lists, shared assignment identities, explicit
external PHI repair, invoke/landingpad and callbr regions, late rollback with
active hints, invalid/empty selections and a natively constructed 1,024-block
chain. Completed examples pass native verification and stable print/reparse.
The API copies block contents; it does not copy function attributes, prototypes,
personality or function metadata, or establish full inlining equivalence.

### Inalloca call provenance

Verification checks a last actual call argument marked `inalloca`, including
attributes inherited from a matching direct callee. The shared native pointer
walk follows casts, inbounds GEPs (including dynamic offsets), and returned-call
arguments. A discovered alloca must carry the independent `inalloca` marker.
Other roots remain unknown and accepted; even zero-offset non-inbounds GEPs
stop this walk. This is conservative provenance checking, not a proof of stack
ordering, allocation lifetime or target ABI lowering legality.

Checked allocation/GEP/call property edits, parameter attribute edits, operand
replacement, RAUW and instruction rewrites recheck affected consumers through
pointer-producing users. Candidate property views or transactional final links
ensure validation sees the proposed state. A rejected change preserves links,
reverse uses and use-list hints. Missing links remain available for staged
construction; final verification requires complete links.

The checked last-actual-argument index also handles variadic frames and calls
with no fixed parameters safely. LLVM 21.1.8 instead indexes the last fixed
parameter; the resulting wrong rejection, missed check and crash are recorded
as LLVM-007 in doc/llvm_bugs.md.

### Preallocated call frames

Completed calls check the relation between preallocated parameters, tail kind,
and a native `OperandBundleKind::Preallocated` bundle. A fixed parameter marked
at the call site or inherited from a matching direct callee requires exactly
one of a preallocated bundle and `musttail`. A present bundle has one setup-call
token; that setup has the expected token/i32 signature and a concrete count
equal to the number of effective preallocated arguments. The count includes
variadic arguments. A setup frame cannot be shared by two consuming calls.
The fixed-parameter trigger follows LLVM's verifier; it does not add a new
bundle requirement for an otherwise unbundled variadic suffix.

Native creation, proposed call properties, direct parameter attributes, setup
count/callee edits, setup symbol renames, RAUW, rewrites and cloning check affected
consumers. Joint call edits and batched operand changes validate their final
state: moving a preallocated contract to another parameter or swapping two frame
tokens can succeed while the corresponding individual edits are invalid.
Rejected edits preserve exact old links, reverse uses and active hints. Missing
setup/callee/bundle links remain available for staged construction and are
checked when filled and during final verification.

The setup, argument and teardown intrinsics have bounded internal classification
and checked nonvariadic signatures. They must be declarations used through
ordinary call instructions. Setup counts must be concrete i32 literals even
without a consuming call; unused zero/negative counts remain representable.
Argument indices must be concrete, nonnegative signed i32 values below the
corresponding setup count. Argument and teardown token inputs require that
setup's actual result. Ordinary instruction uses of setup tokens must occupy
the designated intrinsic input or frame bundle; metadata/debug wrappers are
separate from LLVM instruction users.

An argument-materialization call requires a call-site `preallocated` attribute,
including one provided by its attribute groups. The declaration's attribute
does not satisfy this requirement. Staged construction supports unresolved
groups and missing links, and group definitions validate their proposed contents
before publication. Complete creation/rewrite APIs retain their existing
requirement for resolved groups. Index/count/token/callee/name/property changes,
RAUW and clones preserve these contracts or reject with exact rollback.

General intrinsic schemas remain broader coverage work. Reserved-symbol address
uses are checked as described below. These structural checks do not prove stack nesting, path-dependent
lifetime, correspondence of allocated argument types, or target ABI lowering.

## Reserved intrinsic symbols and published uses

`Module::is_intrinsic_function` queries membership in LLVM's reserved `llvm.*`
function namespace, including unknown names. It does not infer a complete
intrinsic catalog or validate overload mangling. Reserved functions must remain
declarations. Native definition construction, declaration promotion, block
construction/copying and symbol renames enforce that boundary before publication.

Intrinsic function addresses may be direct callees with matching prototypes,
metadata references, or the designated `clang.arc.attachedcall` callback.
Ordinary data uses (including globals, returns, arguments and pointer arithmetic)
are rejected with `InvalidIntrinsicUse`. Ordinary opaque-pointer function calls
retain their existing ability to use a different prototype. Invoke has the
finite LLVM exception families: donothing, SEH, coroutine resume/destroy/await,
patchpoint, statepoint and Wasm exception intrinsics. The latter includes
`wasm.throw` as accepted by the LLVM 21.1.8 validation executable; the pinned
checkout's exception list differs here.

Publication checks share native scalar constructor folding: zero GEPs and
address-space-cast chains returning to their original type can recover direct
function identity. Metadata may also retain a nonidentity constant cast of an
intrinsic function. LLVM's assume-like annotation intrinsics may consume such
casts; a direct intrinsic function passed as ordinary data is still invalid.
Changing a receiver's callee, name or properties rechecks the other inputs
because that exception depends on its consumer.

Unused context-owned construction DAGs remain legal, including old constant
handles retained after materialization. Validation follows semantic constant
roots when they are published instead of banning every raw reverse use.
Operand changes, RAUW and dependent constant edits validate affected roots;
joint edits can bypass a formerly published expression in the same transaction.
Rejected edits preserve arena lengths, reciprocal use ordering, names and hints.
Final verification independently checks all published roots and definitions.
This covers structural intrinsic uses, not complete intrinsic signatures,
automatic attributes, target lowering or path-dependent runtime contracts.


## Constructor identities in native call analyses

`strip_constant_identities(value)` follows existing-value results of
`fold_scalar_constant` iteratively, stopping at literal folds, nonidentity
expressions and nonconstants. It never allocates a replacement or edits a link,
cache, name or use-list hint. Missing links and identity cycles are errors;
foreign handles retain their ordinary ownership error. It does not strip aliases,
instruction casts or layout-dependent pointer expressions.

Native call analyses share this interpretation with the reader/printer:
matching-prototype direct-function and parameter/returned-argument queries,
function-wide memory/control effects, convergence, Swift-error and frame
contracts, noalias declarations and statepoint signature checks. Function-wide
effects retain LLVM's distinct lookup rule and can inherit from a direct function
with a mismatching call-site prototype; parameter attributes require equality.
Constant-chain users are included when revalidating declaration parameter or
protocol-name edits. Dependent constant operand transactions still check the
final published call graph and restore exact state on failure.

This is constructor normalization rather than a pointer-provenance proof:
nonzero/inrange GEPs, noncancelling address-space casts, aliases and dynamic
callees retain their previous conservative treatment. Queries inspect current
links, so editing an index from zero to nonzero removes inherited promises
immediately; restoring it recovers them without a cache rebuild.

## Weakening instruction promises

`Instruction::has_poison_generating_metadata` recognizes `range`, `nonnull` and
`align` attachments, following LLVM's classification independently of flags,
call attributes or other attachments. `has_poison_generating_flags_or_metadata`
combines the two explicit classifications. Module mutation helpers return
whether anything changed:

- `drop_poison_generating_metadata` detaches only those three kinds.
- `drop_poison_generating_flags_and_metadata` also weakens the existing explicit
  integer/cast/GEP/comparison/fast-math promises.
- `drop_ub_implying_attributes_and_metadata` removes explicit call-site parameter
  and return `noundef`, `dereferenceable` and `dereferenceable_or_null` attributes,
  and retains only annotation/range/nonnull/align and debug attachments.
- `drop_ub_implying_attributes_and_unknown_metadata(id, known)` uses the caller's
  exact retained-kind list instead of that default. Debug locations (`dbg`) and
  assignment identities (`DIAssignID`) always survive.

These are distinct operations: poison weakening retains immediate-UB metadata
such as `noundef`, while UB weakening deliberately retains poison-producing
facts. UB weakening covers ordinary calls, invokes and callbr, preserving CFG,
operand roles, bundles, function attributes and declaration contracts. Inherited
callee contracts still apply after explicit call-site attributes are removed.
No helper proves speculation safety, weakens inherent operation UB, analyzes
intrinsic controls or changes runtime lifetimes.

All operations preserve values, operand slots, reverse uses, attachment order
among survivors, shared metadata nodes and debug records. Detached nodes stay
context-owned. Native/staged construction is supported without requiring an
unrelated complete graph. Invalid handles fail before changes, exact no-ops
preserve all state and real changes invalidate use-list hints.

`examples/weaken_instruction_promises` applies these operations to an input
module. `scripts/compare_llvm_instruction_promises.py` invokes the corresponding
actual LLVM C++ members through an exported shared library, uses LLVM's C API
for traversal/verification, and compares both outputs after LLVM canonicalizes
metadata numbering and omits unreferenced metadata definitions. This requires
an LLVM library exporting the Itanium member symbols, as Nix LLVM 21.1.8 does;
it does not require headers or a matching local checkout build.

## Post-dominance and CFG control dependence

`Module::post_dominance_info(function)` and
`ControlFlowGraph::post_dominance_info()` build an immutable, module-borrowed
`PostDominanceInfo`. It includes every function block, including entry-unreachable
regions. A synthetic exit is represented only inside the analysis; no IR block
or value is allocated. Declarations have an empty real-block analysis.

`immediate_post_dominator` and `nearest_common_post_dominator` return a real
`BlockId`, or `None` when the answer is the synthetic exit. `post_dominates` is
reflexive; `strictly_post_dominates` excludes equality. All block arguments are
checked for ownership, validity and function scope. Rebuild after CFG edits;
the immutable borrow prevents using the view while mutating its module.

`roots()` exposes reverse-DFS roots: real CFG exits plus representatives of
exitless regions. Root selection follows LLVM's GenericDomTreeConstruction:
cover real exits backwards, use a function-layout-ordered forward DFS to select
the furthest uncovered node, cover its predecessors, then remove roots that can
reach another root. This gives deterministic LLVM-style results inside infinite
and irreducible regions without asserting termination or quantifying over every
infinite execution. Swapping branch successor order does not change root choice.

`virtual_exit_children()` lists all real blocks immediately below the synthetic
exit in function layout order. These are not the same as `roots()`; a branch
between returning and nonreturning regions can be a virtual-exit child without
being a selected reverse-DFS root.

`post_dominance_frontier(block)` lists blocks with a successor post-dominated by
`block` that are not strictly post-dominated by it. Results are unique and in
function layout order, including self-frontiers at cycles. It uses explicit CFG
edges and LLVM's selected-root convention, not implicit throwing/nonreturning
call behavior, and is not by itself a proof of safe instruction motion.
Parallel successor occurrences do not duplicate frontier members.

The implementation uses iterative root walks and the existing iterative
Lengauer–Tarjan dominator engine on the augmented reverse graph. The
`post_dominators` example prints immediate post-dominators. The repeatable
`scripts/compare_llvm_post_dominators.py` comparison decodes actual opt trees,
including versions that omit an explicit virtual root for a single exit, and
checks named fixtures and generated CFGs.

## Special types at function and call boundaries

Generic types still express intrinsic prototypes, including metadata/token/AMX
parameters and token/AMX results. Function and call boundaries enforce LLVM's
additional placement rules after constructor identities recover direct callees:

| Boundary | `metadata` | `token` | `x86_amx` |
| --- | --- | --- | --- |
| Function parameter | Intrinsic namespace only | Intrinsic namespace only | Intrinsic namespace only |
| Function result | Invalid return type | Intrinsic namespace only | Intrinsic namespace only |
| Nonintrinsic call's fixed parameter | Forbidden | Forbidden | Allowed |
| Variadic call argument | Allowed | Allowed | Allowed |
| Indirect/mismatched-prototype call result | Invalid return type | Forbidden | Forbidden |

Intrinsic namespace membership includes unknown `llvm.*` names; this does not
validate a complete intrinsic catalog. The fixed parameter list comes from the
call's explicit function type, or all argument types when no separate function
type is provided. Variadic arguments are deliberately separate: even ordinary
and indirect variadic calls may carry these types, as LLVM's verifier permits.
An AMX fixed parameter on an opaque indirect/mismatched call is also permitted;
this does not make an ordinary AMX function declaration valid.

Native function construction, argument insertion, return edits and namespace
renames/clearing check function placement before publication. Function placement
errors report `InvalidType`; invalid call boundaries report `InvalidCall`.
Call property/callee changes, complete construction/rewrites and dependent
constant edits validate proposed call types through the checked instruction
path, preserving exact graph state on rejection. Joint call edits can move
arguments from fixed to variadic positions without an invalid intermediate.
Generic schema checks retain the existing more specific preallocation and
statepoint diagnostic precedence.

Staged callee slots and incomplete nested constructor links may still be filled
later. Final verification independently checks installed function and call
signatures. The unverified reader retains invalid graphs for inspection and
repair. `scripts/compare_llvm_special_function_types.py` verifies acceptance
against actual opt, rejecting syntax errors/crashes as oracle failures and
checking semantic Rust errors for negative cases.

## ARC attached-call callback identity

`call_arc_attached_function(call)` resolves the callback in a unique
`clang.arc.attachedcall` bundle to a `FunctionId`. It follows native constant
constructor identities, including zero GEPs, same-type bitcasts and cancelling
address-space-cast chains, without materializing or replacing graph nodes.
Absent bundles return `None`; duplicate/incorrect cardinality, nonfunctions and
unrecognized callback names report `InvalidCall`. Missing links report
`BrokenLink`, while ownership errors retain their ordinary handle diagnostics.
This is a callback identity query; consuming-call pointer-result/noreturn
requirements remain verifier checks.

The query, bundle verifier and incremental intrinsic-use checks share one
resolver and the four LLVM/ObjC callback names. Aliases, nonzero GEPs and
noncancelling casts do not recover callback function identity. Fully resolved
invalid callback assignments, dependent constant edits and symbol renames fail
before publication with exact graph/use/hint rollback. In particular, null or
other scalar literal callbacks cannot bypass the incremental role check.
Unfilled callback links remain stageable. Existing valid handles, operand slots,
context-owned constructor DAGs and names survive queries and canonical printing.

## LLVM 21 attribute catalogue and payload classification

The native catalogue now represents all 99 built-in enum/integer/type/range/list
attribute kinds in LLVM 21.1.8's Attributes.td, plus four supported legacy kinds.
Quoted string attributes retain their open byte-valued namespace. This is a
catalogue/position inventory, not a claim of complete target-specific attribute
semantics or intrinsic schemas.

Added kinds are `HybridPatchable`, `NoDivergenceSource`, `NoExt`, `DeadOnReturn`,
`SanitizeType`, `SanitizeNumericalStability`, `SanitizeRealtime`,
`SanitizeRealtimeBlocking` and `CoroElideSafe`. They use the ordinary typed
AttributeKind/Flag APIs and parser/printer. StackAlignment now also supports
return attributes. DeadOnReturn requires a scalar pointer parameter; realtime
and realtime-blocking sanitizer attributes conflict, including across inline
attributes and groups. Native setters and group replacement/completion use the
existing atomic validation paths.

NoExt is deliberately not classified as an integer-only extension promise: LLVM
accepts it on floating/pointer/aggregate/void results and together with sign/zero
extension attributes. It does not inherit the integer type restrictions of SExt
and ZExt. This records IR validity, not target ABI lowering behavior.

`AttributeKind::is_integer_encoded()` identifies LLVM's IntAttr payload class,
which is distinct from frontend syntax/native payload forms. Memory effects,
captures, allocation sizes/kinds, FP-class masks, unwind-table levels and vector
length ranges use integer storage despite structured native payloads. Constant
ranges and initialization-range lists use different classes. This query does not
make Attribute::Integer a valid substitute for those structured constructors.

The schema inventory was compared with the official
[LLVM 21.1.8 Attributes.td](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.8/llvm/include/llvm/IR/Attributes.td).
`scripts/compare_llvm_modern_attributes.py` compares source validity with opt and
also verifies Rust's printed positive outputs using LLVM. Semantic placement
diagnostics from LLVM's parser count as rejections; syntax failures/crashes do
not. Typed assumption facts and validation build on this catalogue, as described
below. LLVM-008 in llvm_bugs.md records an independently reproduced
assumption-verifier caveat.


## Native assumption facts

`declare_assume_intrinsic()` reuses or creates a usable `void(i1)` declaration,
without inferring attributes. `assume_facts(call)` returns ordered, owned snapshots
of linked `AssumeFact` values, or `None` for other instructions/callees.
`set_assume_facts(call, facts)` replaces the facts through the checked native call
transaction. Alignment, separate-storage, built-in attribute, recognized string
attribute and ignored facts have typed variants; subjects and arguments remain
ValueIds, retaining native identities, dynamic inputs and arbitrary integer widths.
Duplicate facts and their order are preserved. Requery after graph edits.

Alignment accepts a scalar pointer, integer alignment and optional integer offset;
its integer inputs may be dynamic. Dereferenceable likewise accepts a scalar
pointer and a potentially dynamic integer length. Other integer-encoded attribute
facts require a defined foldable integer constant, including dereferenceable_or_null.
These checks follow LLVM's assumption-specific schema, rather than applying
ordinary parameter-attribute placement/type rules. They do not prove facts true:
zero/non-power-of-two alignment and identical separate-storage pointers are not
rejected on that basis. The general Attribute variant retains type/range tags as
assumption facts rather than inventing ordinary attribute payloads for them.

AssumeStringAttribute enumerates LLVM 21's fifteen recognized built-in string
tags; arbitrary quoted function attributes do not automatically become valid
assumption tags. The built-in AttributeKind catalogue includes four legacy kinds
in addition to LLVM 21's catalogue, preserving existing language compatibility.
Source parsing and printing use the same graph bundle representation as native
construction; the typed API adds no parallel storage or source dependency.

Fully resolved malformed facts, dependent constant edits and callee/name changes
are checked before publication. Rejected edits and exact no-ops preserve values,
operand slots, reverse uses and use-order hints. Successful replacement retains
the call/condition/callee identities, attributes and metadata, reusing bundle
slots by position and retiring excess slots. Staged missing links remain allowed
by incremental validation; strict queries report BrokenLink for missing fact or
callee links, and final verification rejects incomplete calls. The fact query
does not inspect the truth or availability of the condition; the setter requires
its existing link to be filled. Unused malformed llvm.assume prototypes remain
accepted by module verification, matching LLVM; calls and the declaration helper
require a usable prototype.

Every fact is validated even after an ignore/string fact. This deliberately
rejects the malformed later bundles accepted by LLVM-008. The repeatable oracle
`scripts/compare_llvm_assumptions.py` reports those exceptions separately and
verifies every successful Rust output with actual LLVM 21.1.8. These APIs do not
provide an assumption cache, dominance-based fact inference or general intrinsic
schema completeness.

## Debug field omission contracts and effective subprogram flags

The generated DebugFieldSchema now exposes `default: Option<DebugFieldDefault>`:
None for a required field, Some for each of the 165 optional field contracts.
The inventory contains 198 contracts across 31 node kinds and 92 field names.
Defaults retain integer/boolean/symbol/null/empty-string/empty-list categories.
Unspecified distinguishes presence-sensitive checksum kinds and signed-or-metadata
fields: LLVM does not use their constructor's numeric placeholder when the field
was not seen. In particular, omitted DISubrange count is not blindly made -1.
These are reader omission contracts, not fully canonicalized LLVM metadata keys.
Numeric sentinels and cross-field constructor rules remain relevant. A default
need not be legal as an explicitly supplied field, such as an empty optional
name whose explicit spelling must be nonempty.

`MetadataNodeData::debug_field_or_default(field)` returns a borrowed Explicit
value or a typed Default. Unsupported fields and missing required fields return
None. It does not allocate nodes/values, resolve links, fill fields or change
native identities. `debug_field` continues to query only supplied values. The
query does not assert that the complete node or its referents are valid.

`debug_subprogram_flags()` returns the effective unsigned 32-bit DISPFlags mask,
checking local subprogram field contracts. It converts legacy isLocal,
isDefinition (default true), isOptimized and virtuality fields, while an explicit
spFlags field takes precedence over all legacy inputs. Symbolic and numeric
masks share the same conversion; unknown bits are preserved. Other node kinds
return None. The same converter supplies the definition/distinctness check, so
native queries and validation cannot acquire separate legacy rules. Referent
classes, attachment scope and actual node distinctness remain module checks.
The debug_subprogram_flags example demonstrates parsing then querying this API.

`scripts/generate_llvm_debug_schema.py --check` verifies pinned source hashes,
generated contracts and manifest. `scripts/compare_llvm_debug_subprogram_flags.py`
compares effective native masks with actual LLVM's verified canonical output;
LLVM-009's unknown-bit printing loss is tracked separately. This does not close
module-flag Require equality: equivalence must also handle constant folding,
field ordering/defaults, constructor semantics and identity-sensitive cyclic or
distinct metadata. Independent cyclic graphs do not simply compare by
bisimulation in LLVM. No graph uniquing or cross-flag validation is added here.

### Shifted recurrence poison recovery

A lagged PHI can read a defined earlier initial value after its own initial
value was poison. Algebraic `{start,+,step}` equality alone does not preserve
that temporal behavior. The shifted-PHI description now requires its canonical
initial poison inputs to be present in the following value's start. Binary
algebra is traversed iteratively; recurrence terms stay atomic. Noundef
arguments and freeze values are known non-poison. Failed proofs retain the
actual SSA PHI as opaque, so transforms preserve its defined recovered reads.


### IV-chain operand discovery

`llvm_analysis::lsr_chains::collect_chain_uses` consumes the processed instruction
set from native counter-use collection. It returns a `ChainUseInventory` with
owned header/latch handles, the header-to-latch dominator path and ordered uses.
`ChainUseKind` distinguishes body uses from latch inputs of header PHIs. Each
record holds the source value, every exact repeated operand slot, one-level
truncation source and the native recurrence expression from this analysis arena.
Every backedge execution crosses the path; early exits can skip later blocks.

Modeled expression producers share the SCEV operand-boundary helper with
invariant-fixup discovery. Operand deduplication uses native identities and
preserves operand order. Missing unique latches decline, invalid scope/handles error, and
no IR edits occur. Rebuild the inventory and counter users after graph changes.
The inventory also retains processed terminal users that have no eligible
operand, since visiting them still updates near-user tracking.

`lsr_chains::collect_chains` builds the inventory and groups compatible operands
using typed `ChainBase` keys (constant, value, term or full expression), exact
wide-operand types and invariant deltas. It tracks near/far native instruction
users and starts at most eight chains before profitability filtering. Constant
head-relative alternatives and expensive quotient/non-existing recurrence
increments follow the reference's rejection rules. The register-count heuristic
marks survivors and captures sources before ordinary fixups can change head
operands. `ChainCollection` retains rejected chains for inspection. Its terms and
expressions belong to this analysis arena; no IR mutation occurs.

`llvm_passes::lsr_expand::ChainExpansionPlan::prepare` validates retained
sources, exact operand slots, invariant increments and analysis ownership before
preparing chain links. Folding can select a previously computed base while
retaining the unmaterialized offset for later links. Capture `ExpansionInputs`
after preparation, then call `ExpressionExpander::apply_chains` to materialize
and commit all non-head operand replacements in one verified transaction.
The expansion session can describe newly emitted SSA bases using private native
algebra storage; no printed syntax or external expression-arena mutation is used.
Raw wide values remain available to subsequent links before consumer truncation.

Reuse must preserve definedness as well as modular recurrence equality. A
conservative strict-dependency check rejects extra poison-producing sources;
novel symbolic increment expansion also needs a fixed defined value, for example
a noundef argument or frozen value. Failure removes emitted instructions and
leaves original operand slots intact. Already-interned constants may remain.
Additional congruent-header-PHI normalization remains the responsibility of the
separate checked cleanup.

`ExpressionExpander::apply_with_chains` combines ordinary formulas and chains
from the same analysis, rejecting overlapping slots and mismatched loop/function
plans. Both stages materialize before a single verified operand update; a later
failure removes emissions from both. The automatic loop solver and default
pipeline now collect chains, reserve non-head slots (also during invariant-fixup
discovery), and account for retained source registers during widening and cost
selection. Candidate factors and widths still include all original counter uses.
If chain expansion cannot establish definedness, the transaction rolls back and
the solver rebuilds ordinary fixups and costs without chains. Reports include
applied and declined chain counts. Unsupported symbolic cross-width deltas also
fall back to ordinary solving. Detailed target costs remain deferred.

Selected-formula application can reuse an available original counter operand at
its own exact fixup. Preparation records its native recurrence description,
normalizing the phase for post-increment reads. A requested whole register must
match this description and type; availability is checked at the actual insertion
point. Eligible sources are header PHIs and their direct Add/Sub/byte-GEP
backedge updates. This permits a flagged source at the use which already reads
it, without weakening the general expansion inventory's definedness rules.
Arbitrary expression producers still undergo expansion so expensive arithmetic
can become counters. Source reuse does not apply to integerized pointer offsets
whose register type differs from the original operand.

`llvm_passes::poison_unreachable_counter_uses` prepares a loop without CFG edits
or source instruction removal. It collects native counter uses and checks CFG
reachability at each exact operand slot. For a PHI this includes its incoming
predecessor, so a reachable PHI may keep its live input while the same value on
a dead edge becomes same-typed poison. Repeated ordinary operands and uses in
unreachable cycles are handled individually. All replacements use one verified
operand transaction; results and operand handles retain their identities.

Automatic solution materialization runs this preparation before fresh analysis
and selection. The report's `poisoned_unreachable_slots` is separate from formula
rewrites. These preparation edits persist if formula solving has no uses or no
solution, and trigger cleanup/changed reporting independently. Other verified
preparation edits already had this persistence behavior. The standalone helper
does not run DCE and is idempotent on unchanged graphs.

### Native instruction representation comparisons

`Module::instructions_have_same_operation` compares opcode, typed properties,
result presence/type, operand count and operand types. It ignores operand value
identities, names, placement and metadata. Native type/property equality is used;
the query does not expand attribute groups or compare algebraic expressions.

`Module::instructions_are_identical` additionally compares ordered operand value
identities and every metadata attachment except dbg. Attachment order is ignored;
metadata nodes retain their identities, including distinct nodes. Annotation and
unknown metadata are included. Debug records, debug names and result IDs are
excluded. Commuted inputs and reordered PHI pairs deliberately do not match.
Foreign/stale handles error, and matching shapes require filled operand slots,
even when an instruction is compared with itself. Neither query mutates IR.

These are representation queries, not substitution proofs. Separate calls,
allocations, mutable loads and freezes can have identical representations and
different results. Effects, dominance, poison provenance and CFG context still
need their own checks. Congruent-IV matching now uses the operation query for
native type/property comparison while retaining its own cyclic SSA matching,
PHI-edge alignment, metadata policy and definedness rules.

### Generated intrinsic immediate-parameter contracts

`IntrinsicImmediateParameters` provides the known immediate positions for 3,811
intrinsic families from the pinned LLVM TableGen records. Lookup selects the
longest matching family, observes whether overload suffixes are permitted, and
retains eight non-immediate descendants which block shorter overloaded prefixes.
It exposes native parameter indices and does not parse opcode syntax. A missing
entry means no generated immediate contract, rather than an unknown intrinsic.
Type mangling, full intrinsic signatures and other intrinsic attributes remain
outside this table's scope.

`Module::add_argument` installs required ImmArg attributes directly in the native
declaration. The reader normalizes those parameter positions when source
declarations omit the attributes or supply other attributes there; implicitly
inferred declarations use the same native constructor. Ordinary argument
attribute queries and immediate-call verification therefore read explicit graph
properties. Required constraints cannot be removed through attribute setters;
renaming into a family requires its constraints to be present, and final
verification checks them. Native construction and checked edits need no parser
or printer to obtain these facts.

Parameter-list edits check these same requirements at the proposed new indices.
Removing or moving a required immediate is rejected before retiring arguments,
changing their indices or allocating remapped attribute groups. Reorders which
preserve the requirements remain supported, with parameter attributes following
argument identity. Verification, renaming and list-edit preflight share the
same constraint checker.

The data is generated by `scripts/generate_intrinsic_immargs.py` using
`llvm-tblgen --dump-json`; `tests/fixtures/intrinsic_immargs.json` records source
revision, input hashes and generated-data hash. Checked-in data makes ordinary
Rust builds independent of TableGen. Regeneration/checking takes explicit tool
and checkout paths:

```sh
python3 scripts/generate_intrinsic_immargs.py --llvm-root /path/to/llvm-project/llvm --tblgen /path/to/llvm-tblgen --check
```

This fixes valid AMDGPU export calls whose declaration lacks explicit immediate
attributes. The same facts cover generic, x86, AArch64, RISC-V and other target
families; this is not a complete intrinsic definition or target backend model.

### Generated intrinsic declaration attributes

`IntrinsicAttributes` describes all 15,150 families in LLVM 21.1.8, sharing 437
schemas. Both generated catalogues are pinned to `llvmorg-21.1.8`, commit
`2078da43e25a4623cab2d0d60decddf709aaea28`. The original LLVM test checkout at
`096d061c1c2f91edef7186bd8b61067020f49898` is LLVM 19-era; it remains useful
as a corpus, but is no longer the source for intrinsic construction contracts.

Schemas include function flags and memory effects, return/parameter flags,
alignment/dereferenceable payloads, `captures(none)` and type-dependent integer
ranges. They implement default opt-outs, property order and LLVM's adjustment
of memory(none) when IntrHasSideEffects is present. Memory decoding includes
LLVM 21's errno location. Lookup selects the longest known family and observes
overload boundaries. It does not validate complete mangling or intrinsic types.

`function_attributes()` returns ordinary native attributes. `return_attributes`
and `parameter_attributes` take the native value type and instantiate range
bounds at its scalar integer width, including fixed/scalable vectors. Invalid
range types/widths error; named types must first be resolved. The parameter-index
iterator exposes generated positions separately from any function's prototype.
The catalogue is immutable; installed attributes remain explicit editable facts.

Function construction installs function/return defaults, and `add_argument`
installs that parameter's defaults. Analyses continue querying installed graph
attributes: removing editable promises makes their answers conservative rather
than secretly inferring promises from symbol names. Required immarg constraints
retain their separate checked-edit/verifier rules. Renaming preserves installed
attributes; it does not add or remove other construction defaults automatically.

`Module::reset_intrinsic_attributes(function)` restores the entire generated
function/return/parameter list after checking it against current types and
mandatory immediate positions. It detaches that function from attribute groups;
the groups and other users survive. Unknown families and exact no-ops return
false. Failure preserves state; success changes no values, operand slots, uses,
metadata, names or use-list hints. It does not repair the prototype or callers.

Both reader modes restore known intrinsic lists after compatibility conversions,
matching LLVM's assembler. Source groups/extra attributes on that declaration
are replaced, while unknown intrinsic names retain their supplied attributes.
Legacy memory and trailing-input upgrades use the same generated reset path.
The printer faithfully prints installed native attributes. Deliberately weakened
native intrinsic declarations can therefore gain defaults when read back, just
as LLVM's assembler refreshes them; normalization stability is not a promise to
preserve such weakened declaration attributes across source import.

`scripts/generate_intrinsic_attributes.py` uses TableGen JSON with an explicit
LLVM source path; its manifest records source revision/input/output hashes.
`--llvm-revision` supplies the source commit for archives without .git. Ordinary
Rust builds use checked-in data and need no LLVM tool. Both generators support
`--check`; use the matching revision rather than the historical corpus checkout.

The compiled-library oracle (`scripts/compare_intrinsic_attributes.py` and
`examples/llvm_intrinsic_attributes.rs`) directly compares LLVM attribute sets,
including interned capture/range payloads and overload bits. It uses Itanium C++
symbols and trivial one-pointer handles from the LLVM shared library; it does
not construct executable functions or validate intrinsic signatures. All 15,150
families match at integer widths 8, 32, 64 and 129. Native DCE tests demonstrate
pure-call removal while keeping barriers, side effects and nonreturning calls.
Full intrinsic signature validation and general auto-upgrades remain separate
work; catalogue agreement is not evidence that the entire IR goal is complete.
