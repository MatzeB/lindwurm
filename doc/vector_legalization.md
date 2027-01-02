# Vector legalization

How fixed vectors of LLVM IR become vectors a target can hold, and the
redesign of `isel/vector_legalize.py` after LLVM's type legalization. The
first part describes the pass the redesign started from and why it had to
change, the second the design, the third the migration in steps and how
far it got. What x86 decides is in doc/x86_vectors.md, "Type and operation
actions".

## Where it started: one decision per connected graph

`legalize_vectors()` runs on unscheduled generic MIR after masked memory
expansion and before scalar legalization (doc/isel.md, "Vector
legalization"). It grouped operations into connected vector graphs
(`_components()`: operations joined by the vector values they define or
read, block arguments by what their edges pass) and decided each graph as a
whole:

- **pieces**: values wider than the target's registers split into the
  policy's pieces (`pieces()`), lane-wise operations on them work on chunks
  that lie within one piece of every operand (`chunk_lanes()`), shuffles,
  inserts and bitcasts rewrite piece by piece; legal values stay whole. A
  bitcast of split pieces to one integer puts the lanes together in it
  (`_scalarized_bitcast()`), floating-point lanes through an integer of
  their width;
- **scalar fallback**: if any operation of the graph is one the policy
  rejects (`scalarize()`), or one that splitting cannot rewrite
  (`_pieces_suffice()`), every vector value of the graph becomes lanes, legal
  ones included, and every operation becomes one per lane.

Two passes in front of it make their own graph-level decisions:
`lower_vector_masks()` gives `<N x i1>` masks the integer lanes of the
compare that makes them, but leaves masks of graphs the fallback takes as
`<N x i1>` (`_scalar_graph_values()`), and x86's `for_component()` gives a
graph YMM pieces only where every one of its operations has a 256-bit form.

That one rejected operation decided for everything connected to it was the
root of most of what was left:

- A legal value is scalarized because something three operations away is
  not. make_dparser's mask packing emits `llvm.x86.sse.movmsk.ps`; all-active
  gathers in the same loop take the graph to the fallback, which then has to
  scalarize the target intrinsic and cannot ("Cannot scalarize vector
  call").
- What the fallback cannot take apart fails the whole graph: an
  `extractelement` at a variable index (TSVC Searching-dbl and -flt), vectors
  inside aggregates ("Cannot legalize vector operation insert_value",
  Bullet), vector constants that only the fallback reaches ("Cannot legalize
  vector source constant", JM/lencod, Prolangs-C/football).
- Quality: a vector rebuilt from fallback lanes for a packed user costs a
  mask, a shift and an or per byte lane on SSE2 (`and`/`pslldq`/`or`), and
  masks go through a pre-pass with its own grouping instead of being one
  more type to legalize.
- Every new operation needs three forms: packed, in pieces and in the
  fallback, and the policy has to predict per graph which of them will be
  used.

## LLVM's design

SelectionDAG legalizes in two separate phases, both per node rather than
per connected graph (llvm-project `f7e8e3d0bf7c`; functions named here are
in llvm/lib/CodeGen/SelectionDAG unless a file is given):

- **Type legalization** (`DAGTypeLegalizer`, LegalizeTypes.cpp,
  LegalizeVectorTypes.cpp) makes every value type legal. The target gives
  each type an action, computed once per machine type in
  `TargetLoweringBase::computeRegisterProperties()` from the target's
  `getPreferredVectorAction()`: legal, promote the elements, widen to more
  lanes, split in halves, or scalarize a one-lane vector. The action is a
  property of the type alone: a legal `v4f32` stays whole however the rest
  of the function looks. The driver (`DAGTypeLegalizer::run()`) visits nodes
  operands first. A node with an illegal result is rewritten by the result's
  action (`SplitVectorResult()`, `WidenVectorResult()`,
  `ScalarizeVectorResult()`, `PromoteIntegerResult()`), one with an illegal
  operand by the operand's (`...Operand()`); each handler first offers the
  node to the target (`CustomLowerNode()`), and fails hard where neither has
  a rule. Replacement maps hold the halves, widened value or scalar of each
  original value, and new values of a still illegal type go back on the
  worklist: a `v16f64` splits to `v8f64`, then to `v4f64` and on to
  `v2f64`; a `v3i8` widens to `v4i8`, then to `v16i8`.
- **Operation legalization** (`VectorLegalizer`, LegalizeVectorOps.cpp, then
  LegalizeDAG.cpp) asks, for each node on legal types, the target's action
  for that opcode and type (`setOperationAction()`): legal, custom (the
  target lowers it to its own nodes), expand (a generic expansion into other
  operations of the same type, `VectorLegalizer::Expand()`), promote, or
  libcall. A custom lowering that declines falls through to expand, and
  where no expansion exists, `SelectionDAG::UnrollVectorOp()` scalarizes
  that one node: extract each lane, the scalar operation, a `BUILD_VECTOR`
  of the results. The rest of the function stays vector. Unrolling can
  create illegal scalar types, so type legalization runs once more after
  it (`SelectionDAGISel::CodeGenAndEmitDAG()`); for us scalar legalization
  comes after vector legalization anyway.

Some things never reach either phase:

- IR passes expand what the target has no instruction for:
  ScalarizeMaskedMemIntrin (masked loads, stores, gathers, scatters,
  expand-loads, compress-stores; on x86 every one without AVX, and gathers
  without AVX2's fast gathers), ExpandReductions (ordered floating-point
  reductions serially, and on x86 also `add`, `fadd`, `fmul`, `fmin`,
  `fmax` as a shuffle tree of halves; `and`, `or`, `xor`, `mul` and the
  integer min/max stay for x86's custom lowering). SelectionDAGBuilder
  makes `llvm.experimental.cttz.elts` a node whose expansion
  (`TargetLowering::expandCttzElts()`) is a select of the lane numbers
  counted down, an unsigned maximum reduction and a subtraction.
- SelectionDAGBuilder splits aggregates into their members
  (`ComputeValueVTs()` in CodeGen/Analysis.cpp, `visitInsertValue()`,
  `visitExtractValue()`), so `insertvalue` and `extractvalue` vanish and a
  vector inside a struct is a vector value like any other; returns split
  each member into calling-convention parts.
- Target intrinsics are built with the call's types and selected as they
  are. Type legalization has no rule for them: an illegal operand type is a
  fatal error. Their signatures use only types legal under the feature they
  need.

Several cases the fallback cannot handle have direct LLVM counterparts:

| Case | LLVM |
| --- | --- |
| `extractelement` at a variable index | `ExpandExtractFromVectorThroughStack()`: store the vector to a stack slot, load the lane at the index clamped by `clampDynamicVectorIndex()` (`and` with N-1, or `umin`); x86 declines all variable indices, memory being faster than its alternatives |
| `insertelement` at a variable index | `ExpandInsertToVectorThroughStack()`: store, store the lane at the clamped index, reload; x86 instead selects a splat of the lane where a splat of the index equals the lane numbers, but only for SSE4.1 float/double lanes or with AVX-512 |
| a split vector at a variable index | the whole vector through the stack (`SplitVecOp_EXTRACT_VECTOR_ELT()`, `SplitVecRes_INSERT_VECTOR_ELT()`) |
| a build of non-constant lanes | target `BUILD_VECTOR` lowering: x86 has broadcasts, blends, `pinsrw`/`pinsrb` into zero, `insertps` chains, and last an unpack tree; all-constant builds become pool loads |
| `<N x i1>` without AVX-512 | promoted by type to the first legal integer vector of as many lanes (`v4i1` to `v4i32`, `v16i1` to `v16i8`); a compare makes its mask at the compare result type (`getSetCCResultType()`, a same-width integer vector) and extends or truncates to that (`PromoteIntRes_SETCC()`) |
| an odd or short lane count | x86 widens every vector of more than one lane to a legal one, extra lanes undefined (`v2f32` to `v4f32`, `v8i8` to `v16i8`); operations that may trap work on legal pieces without the extra lanes (`WidenVecRes_BinaryCanTrap()`), loads and stores touch only the original bytes unless alignment allows more (`GenWidenVectorLoads()`, `GenWidenVectorStores()`) |
| 256 bits with AVX but not AVX2 | all 256-bit types legal; integer operations custom-lowered as two 128-bit halves |

## The design

One pass, `legalize_vectors()`, keeps its place in the pipeline and its
interface to the target, now made of three questions the policy answers per
type and per operation instead of per graph.

### Type actions

`VectorLegalizationPolicy.type_action(typ)` returns one of:

- **legal**: the value stays whole;
- **split**: the policy's pieces, as `pieces()` gives them today: legal
  vectors of the same element type that hold the lanes in order;
- **widen**: a legal vector with more lanes, the extra lanes undefined;
  operations that may trap (division) work on pieces without them, and
  memory accesses touch only the original bytes;
- **promote**: integer lanes of another width, as `<N x i1>` masks get the
  lanes of the compare that makes them, or `<4 x i24>` gets `i32` lanes;
- **scalarize**: a one-lane vector, or lanes no vector of the target holds
  (wider than 64 bits), as separate scalars for scalar legalization. x86
  scalarizes integer lanes of any width but 8, 16, 32 and 64 bits this way
  (`lane_only()`), `<2 x i2>` and `<4 x i24>` too, rather than promoting
  them; its policy leaves such types out wherever it sizes the vectors of
  a graph, as it does masks.

The action depends on the type and the target's features alone, not on the
operations around the value. Block arguments, constants and the values
operations define are legalized by the same table, so an edge always
passes what the argument expects. Function arguments and results take the
calling convention's types: a legal vector is passed whole (XMM registers
for up to 16 bytes); one that would have to be split
or widened at the boundary stays an error until the ABI covers it.

Masks are the one type whose promotion depends on what makes them. LLVM
promotes by type and converts at each compare; we keep what
`isel/vector_masks.py` does, which saves those conversions: a mask
takes the lane width of its compare (`MaskTarget.compare_width()`), and
a mask made from other masks the width that needs the fewest conversions
between widths (`_settle_widths()`): each `sext` or `trunc` of a mask
counts once, whether a source has to be converted for the mask or the mask
for a reader, and a conversion that a reader needs anyway is free for
everyone else. The tail mask of a folded loop over qword indices, combined
with a compare of the dwords a masked load read under it, so stays in
dword lanes for the masked store that follows, rather than being widened
for the `and` and narrowed again. Without a difference in that count a
mask keeps the width of its first source, and masks that no compare or
truncation feeds keep the default of 32 bits. That stays a pre-pass,
deciding each group on its own (step 8). A group stays `<N x i1>` where it has an
operation without an integer form, or where its compares' lanes are only
extracted and nothing else in the graph is promoted, and where what its
data readers make goes only to operations that unroll; vector
legalization unrolls what makes or reads such a mask, which gives scalar
compares and selects, as LLVM's DAG combiner makes the lane of a compare
the compare of the operands' lanes.

The lane-only-reader decision must distinguish an operation that requires
unrolling from a compare whose packed mask is still pending. Before mask
promotion, a vector compare can appear illegal because its result is still
`<N x i1>`. If the target can compare its operand lanes in packed form, that
compare must not force the preceding select's mask group to stay scalar.
The x86 policy checks packed compare support, including the feature needed
for qword comparisons, before using the ordinary operation rejection test.
This keeps compare/select/bounds chains packed while retaining the lane
fallback for consumers that have no packed form.

A mask that stays `<N x i1>` because only the compare's sign extension
reads it is legal as one piece, whatever its lane count, and has no
pieces of its own: the extension takes it chunk by chunk, each chunk the
compare of the operands' chunks (`_subvector()`), so its chunks are those
of the extension's pieces. The mask's type does not count where
`_chunked()` sizes the chunks: the mask of a `<3 x i32>` compare goes in
the one `<4 x i32>` piece its extension widens to, as LLVM makes the mask
at the widened compare result type, rather than in chunks of three lanes
that no piece of the data has.

Chunks are as wide as the narrowest first piece of the operation's values,
and only the last piece of a split vector may be shorter, so a chunk never
spans two pieces but may reach past a short last one: a `<5 x i32>` splits
into four lanes and one, while its truncation to `<5 x i16>` widens to one
`<8 x i16>` piece, whose second chunk asks for lanes 4 to 7. Lanes 5 to 7
are beyond the vector's end, in the reader's padding, and the chunk leaves
them undefined (`_subvector()`). A load that only extensions read loads
each chunk on its own at its offset, but only a chunk that ends within the
vector: one that reaches into the padding takes the widened load's piece,
whose own legalization reads none of the bytes beyond.

### Operation actions

After the types, `VectorLegalizationPolicy.operation_action(operation)`
decides for an operation on legal types:

- **legal**: selection has a form for it (x86 calls this custom where it
  takes several instructions; to legalization it is all the same);
- **expand**: a generic expansion into other vector operations, which are
  then legalized themselves: a reduction into a shuffle tree of halves, a
  min/max into compare and select, an `abs` into `(x ^ s) - s` with the
  sign s, a byte shift into word shifts and masks.
  Before any of this, a chain of shuffles whose lanes come from constants
  and one scalar is composed into one blend of a splat with a constant
  (isel/shuffle_chains.py), as LLVM's DAG combine composes shuffles, so
  that legalization splits a single shuffle rather than each step. The x86
  target also composes chains of whole-byte shifts, byte masks and
  shuffles into one PSHUFB (x86/isel/byte_shuffles.py);
- **unroll**: this operation alone, lane by lane (LLVM's `UnrollVectorOp()`):
  each lane of each vector operand extracted, the scalar operation or
  intrinsic per lane, the result built with `insertelement`;
- **stack**: `extractelement` and `insertelement` at a variable index
  through a stack slot (`I_Alloca`), the index clamped to the lanes;
- **error**: what no rule covers, as a target intrinsic on an illegal type.

Splitting composes with these: a lane-wise operation on split values is
judged at its chunks, as now (`chunk_lanes()`), so a split `add <8 x i32>`
is two legal `add <4 x i32>`; an operation unrolled on split operands takes
its lanes from the pieces, and builds result pieces.
A chunk can be legal for the result but too narrow for an operand: the
last piece of a `<5 x i32>` is one lane, legal at 32 bits, but its lane of
a `<5 x i16>` source has 16, below any vector register. An extension
judges the source on its own, as LLVM's type legalization does with
`*_EXTEND_VECTOR_INREG`: each chunk extends the low lanes of a source chunk
of at least 32 bits in the register (`zext_in_reg`, `sext_in_reg`;
`_extend_in_register()`), the lanes past the vector's end the padding of
its piece. A load that only extensions read loads such lanes on its own,
one by one and extended (`_chunk_by_lanes()`), as it must not read past
its end; other operations whose chunk is too narrow for an operand go lane
by lane the same way, each operand lane taken out of its piece
(`_operand_lane()`). The chunks and lanes a narrowed load takes come from
one helper (`_narrowed_load()`).

The short last piece of a widened vector, the `<1 x i32>` after the
`<4 x i32>` of a `<5 x i32>`, has fewer lanes than its neighbors. A
shuffle that reads it together with a whole piece widens it to the whole
piece's lanes first (`_widen_sources()`), within its register, so that one
two-source shuffle takes both, as LLVM's padded pieces of one width do.

Unrolling keeps each lane's scalar in a cache, as the piece cache does: an
`extractelement` of an unrolled operation's lane, or another unrolled
operation reading it, takes the scalar, and the `insertelement` chain is
built only for a packed reader. A graph whose every operation unrolls
therefore becomes lanes without inserts or extracts in between; a graph
with one unrolled operation pays for that one. A load whose every use takes
a constant lane loads the lanes one by one, as a split load does
(`_extract()`) and LLVM's `scalarizeExtractedVectorLoad()` does, so the
lanes of a loaded vector need no extracts either.

### Cutting a graph

One decision per graph fails where two operations of a graph contradict each
other: a target intrinsic that exists for 512 bits only, and a byte shift
that has no form of 512 bits. Either choice of pieces leaves one of them
without code. LLVM's type legalizer has no such conflict, since each value
has its type's registers, and an operation without a form at that width
takes its operands apart and joins its results by itself.

`cut_graph()` (isel/vector_cuts.py) does that for a group of operations at
once. A vector that crosses into or out of the group is taken apart into
vectors legal on both sides and put together on the other; the shuffles
between the two, the bridges, belong to no graph, so nothing joins the two
sides any longer, and both are legalized as if they had always been graphs
of their own. Inside the group, values keep their pieces, which is why the
group is as large as possible: the target cuts where the need ends, not
around each operation.

The target names the bridges (`VectorLegalizationPolicy.bridges`), and
`vector_components()` leaves them out. Bridges are legal operations on legal
types, and legalization does not touch them. A vector they read or make is
one piece on either side, which the target has to keep in mind when it
chooses pieces: a graph needs at least the width of its widest bridge
operand.

Vectors of `i1` and vectors whose lanes no register holds have no such
pieces. The operations they connect stay on one side.

### Unrolling

Which operations go lane by lane is decided per connected graph
(`_decide()`), but no longer for the graph as a whole. An operation must
unroll where the policy says so (`operation_action()`), where one of its
values has a type that is scalarized, or where it touches a split value and
has no form for pieces (`_must_unroll()`). An operation without a form for
lanes, a target intrinsic or an atomic access, must stay whole, and so must
the vector arguments and results of the function. A volatile access splits
as LLVM's does: each piece volatile and each byte accessed once, the pieces
of a load in one chain of state (`_parallel_load()`). Everything else is free
to go either way, and goes the cheaper way: as LLVM's DAG combiner turns an
operation whose operands are built from lanes and whose result is taken
apart again into scalar operations, an `add` between a division that
unrolls and the store of its result goes lane by lane too, while a long
packed chain around one sine stays packed and pays for taking the sine's
operand apart and putting its result together.

That choice is a partition of the graph's operations and block arguments
into two sides of least cost, which a minimum cut finds exactly
(graph/min_cut.py):

- An operation costs one per piece when it stays whole and one per lane
  when it unrolls. Shuffles and inserts cost nothing as lanes, they only
  pass lanes on; a load as lanes costs the lanes its readers take, so a
  load whose lanes are only extracted loads just those.
- Where a value and its reader take different forms, the reader pays for
  the conversion per lane: an insert per lane to put lanes together for a
  reader of vectors, an extract per lane to take a vector apart for one of
  lanes. The policy prices both (`lane_costs()`; x86 has an insert of a
  dword lane cost a mask, a shift and an or on SSE2, one `pinsrd` with
  SSE4.1). A constant-index extract takes the form of what it reads and
  adds an extract where that stays whole.
- `<N x i1>` masks that are left after the mask pass have no conversion:
  their maker and their readers take one form.
- Every cost counts as often as its block runs, by the static block
  frequencies of mir/branch_probability.py in whole multiples of the entry
  (`_block_weight()`): an operation's cost and a conversion for it at the
  operation's block, a conversion for a block argument at the end of each
  block that passes it. A graph within one block decides as before. One
  that crosses a loop's boundary pays for what runs on every round: the
  values a loop leaves with, which its exit takes apart, stay vectors to
  be taken apart after the loop, not split on the exit edge at the end of
  every round (n-body after full LTO), and a sum of lanes a loop's
  division makes stays lanes instead of being put together on every
  round. LLVM's DAG combiner works on one block at a time and keeps a
  vector phi a vector.

The cut does not see registers. Weighted by frequency, lanes that a loop's
operations take without a conversion win easily, and a loop's header
arguments that go lane by lane occupy as many registers through the loop
as they have lanes. Adobe-C++/simple_types_constant_folding sums sixteen
quotients in four `<4 x i64>` vectors: as sixteen scalars they were spilled
on every round. So where the vector arguments of one loop header that the
cut takes apart have more lanes of one kind, integer or floating point,
than the policy's `carried_lanes()`, the cut runs again with the arguments
that have a packed type kept whole (`_crowded_headers()`). Types that
require scalarization, such as vectors of i128 lanes, keep their scalar
block arguments through both cuts. x86 allows half the registers the
lanes take: seven integer lanes, eight floating-point lanes, sixteen with
AVX-512's 32 XMM registers.

A counter counts as one lane there, whatever it has: an argument that
every edge from inside its loop passes plus a constant
(`_counts_by_constant()`). Lane by lane it is counters that step by
constants. Where they start from constants too, each is another one plus a
constant and folds into the addresses that read it, so one register carries
them; otherwise each costs one addition a round. Kept whole, every reader
that goes lane by lane takes all its lanes out of the vector on every
round. That reader is the usual one for an index vector: a loop vectorized
for AVX-512 scatters through it, and the scatter's stores go one by one
(the gates of 462.libquantum, 445.gobmk clearing its reading cache). A
header that other arguments crowd keeps its counters whole with them: the
vector they are selected into stays one, as in the loop of jpeg's
`encode_mcu_AC_refine` that remembers the last index of a hit.

Ties go to vectors, so a graph with nothing that must unroll keeps its
vectors and pieces, and one where everything is cheaper as lanes comes out
as the old scalar fallback made it, without inserts or extracts in
between. A value is made in the form of the operation that defines it
(`_lanes()`); a reader of the other form converts it, `_get_piece()` with
`_reassemble()` putting lanes together in front of the definition, where
every reader can share them, `_get_lane()` with `_extract()` taking a lane
out in front of the reader. Readers that are not rewritten at all, an
operation on legal types next to an unrolled one, get the vector put
together (`_reassemble_for_others()`).

### Expansions before legalization

As in LLVM, intrinsics the target has no instruction for become other
vector operations before types are legalized, independent of them. Those
local rewrites, and x86's combines before legalization (zero tests, word
products, shuffle chains, permuted reductions, vector `llvm.round`, the
narrowed truncations and the `movmsk` pairs after it), are rewrite rules
(doc/isel.md, "Registered rewrites"): `R_*` constants, or functions that
bind target features. Two registries run to a fixpoint on either side
of wide integer bitcast lowering. The first handles lane extracts, divisibility
and masks. The second composes shuffles and products, expands intrinsics and
reductions, and recognizes high products on a later visit to what a vector
`with.overflow` of words expanded into. Byte shuffles wait until serialized
scalars have been recognized. The later narrowing of truncations and their
conversion to shuffles retain separate scans, since the latter takes what
the former makes (doc/passes.md, "Order before selection").

- `R_LOAD_WORD_FOR_LANES` (`isel/extracted_lanes.py`), first of all: a
  plain load of an integer vector of 16, 32 or 64 bits, whose lanes scalar
  code reads in the load's block while no vector reader stands there, is
  read as one word: frozen, cast to the integer of its size, each
  `extractelement` at a constant index a shift and a truncation of the
  word, the vector for its other readers the word cast back. x86 loads
  the word into a general register, takes the lanes with a copy and a
  shift, and moves the word to a vector register where the vector is
  read, which placement sinks to that block. This is how LLVM loads the
  pair of fields that SLP vectorization reads once, guards with as scalars
  and computes with as a vector (SIBsim4's `link_msps`,
  test/x86/vector/extracted_lanes.ll): no move from a vector register in
  front of the guards, and still one load. The freeze keeps a poison lane
  from making the whole word poison. Not done by loading the lanes on
  their own beside the vector load: where the bytes miss the first-level
  cache each further load of the line waits for the same fill, which
  measured slower than the moves it saves. Vectors of more than 64 bits
  keep their extracts, and so do those with a vector reader in the load's
  block or with lanes read only elsewhere.
- `R_EXTRACT_TRUNCATED_LANE` (`isel/truncated_lanes.py`), in the same
  scan: `extractelement (trunc V), k` at a constant k, the truncation
  from W-bit to N-bit lanes, reads lane `k * W / N` of V cast to N-bit
  lanes, and through a truncated `lshr V, C` whose lane k shifts by a
  multiple of N below W, lane `k * W / N + C_k / N`; on a little-endian
  target. The truncation is then not built for these readers: OpenSSL's
  last AES round truncates the top bytes of four dwords and reads them
  one by one as table indices, which x86 selected as a shift, two packs
  with the shifts that make them exact and a move out before each byte
  read, and now as one `pextrb $4k+3` each (`pextrw` and a shift on
  SSE2), as llc does; its decryption shifts each lane by another amount
  (`<24, 0, 8, 16>`), which the index takes the same way. combinespec
  has the pieces for one reader of a cast only (moving the extract in
  front of the cast, then `combine.trunc.vector-element-slice` of the
  scalar truncation); LLVM's DAG combines the several readers.
- `rewrite_masked_memory()` (`isel/masked_memory.py`): masked loads and
  stores, gathers and scatters, all-active gathers included (step 6): one
  scalar load per lane and `insertelement`, as ScalarizeMaskedMemIntrin
  does, except for the calls the target keeps through its legality hook,
  also those of an odd number of lanes it keeps widened to the next power
  of two, the added lanes masked off (doc/isel.md, "Masked memory
  intrinsics"). Poison pass-through lanes need no insertion. When a constant-mask
  load's sole consumer is a lane permutation, the expansion builds that
  permutation directly while preserving the scalar loads' order.
  A kept call reads its mask as integer lanes after the mask pass, splits
  into calls on the pieces of its data and mask, each in the state chain
  after the one before (`_masked_part()`), and has no lane form: it never
  unrolls, and a neighbor that does hands it its lanes put together.
- `R_FLOAT_REDUCTIONS` (`isel/vector_intrinsics.py`):
  `llvm.vector.reduce.fadd`/`fmul`, by halving with `reassoc`, otherwise in
  lane order. It runs with the half promotion, which takes the operations on
  `half` it makes.
- `VECTOR_INTRINSIC_RULES` (`isel/vector_intrinsics.py`):
  `llvm.experimental.cttz.elts`, and
  `llvm.experimental.vector.extract.last.active`. Last-active extraction
  selects each lane over the previous result in increasing lane order,
  starting from the supplied fallback. This keeps the highest active lane,
  preserves its bits, and returns the fallback for an empty mask.
  `llvm.{u,s}{add,sub,mul}.with.overflow` of vectors become vector
  arithmetic and a compare, as LLVM's expandUADDSUBO, expandSADDSUBO and
  expandMULO: products of lanes up to 32 bits in twice the width, their
  high half compared with zero or with the low half's sign; wider lanes
  the scalar intrinsic each. The `extractvalue`s of the struct read the two
  vectors directly, and an `extractelement` at a constant index the lane
  that went in, so a flag nobody reads costs nothing.
- Packed memory (`_packed_memory()` in `expand_vector_operations()`): the
  data layout packs lanes that are no whole bytes, lane 0 in the low bits,
  and pads the vector only to a whole byte, so a load or store of
  `<4 x i2>` is one of `i8`, a bitcast taking the integer apart or putting
  it together lane by lane, as LLVM's `scalarizeVectorLoad()` and
  `scalarizeVectorStore()` go through an integer. The access keeps its
  attributes and state; element-wise accesses are left alone.
- Aggregates with vector members: `insertvalue`/`extractvalue` of a
  vector of a legal type need nothing. An illegal one would have to be
  taken apart into its members first, as `ComputeValueVTs()` does (step 5
  has the details).

### Constants that hold addresses

A lane of a vector constant may be an expression on addresses, and LLVM has
expressions on whole vectors: casts, `add`, `sub`, `xor`, GEPs, and
`insertelement`, `extractelement` and `shufflevector`.
`expand_vector_constants()` (isel/vector_constants.py) runs before
legalization and leaves three kinds of vector constants:

- A vector of scalar constants. An expression on whole vectors becomes one by
  taking the same expression of the operands' lanes, so that

      add (<2 x i64> ptrtoint (<2 x ptr> <ptr @a, ptr @b> to <2 x i64>),
           <2 x i64> <i64 1, i64 2>)

  is `@a + 1` and `@b + 2`, each a single address. Lanes that hold no
  address are computed.
- A GEP, whose base and indices the gather expansion matches. Its lanes are
  taken where it is split or lowered.
- A bitcast that regroups the bits of lanes with addresses, as an operation.
  A lane of `bitcast (<2 x i64> <i64 ptrtoint (ptr @a to i64), i64 7> to
  <4 x i32>)` is half an address, for which there is neither a constant
  expression nor a relocation. `I_BitCast` of the vector below it is, and the
  expressions that read it become operations too. Without an address the bits
  are regrouped here, in the byte order of the data layout.

Legalization therefore meets no bitcast inside a constant, and splits or
unrolls the operation as any other. Masks with an address in a lane are built
by insertions here too, as masks are legalized from the operations that make
them. An address space cast is never computed, as its effect on a number is
the target's. Constants in aggregates are covered; initializers of globals are
data and go their own way (`asm_emit/data.py`). After legalization the target
inserts the lanes that hold addresses into the vector of the others
(`build_lanes()`; doc/x86_vectors.md).

### Saturating arithmetic

`isel/vector_saturation.py`, called first in `expand_vector_operations()`,
before masks become integer lanes. As LLVM's DAG combines, it forms
`usub.sat` and `uadd.sat` from their other spellings where the target has an
instruction for the lanes (`native_saturation()`): `a >u b ? a - b : 0` and
its inversions, `umax(a, b) - b` and `a - umin(a, b)`, and `a >u a + b ? -1
: a + b` with the sum compared below either operand; `>=` is no such
compare, as it admits a zero `b`. It narrows a `usub.sat` of a zero-extended
`a` that only truncations back to `a`'s type read to `usub.sat(a,
trunc(umin(b, max)))`: the difference fits that type, and a `b` from its
maximum up leaves nothing either way. A `b` extended from the same type
needs no bound, a constant one is bounded at once. This is the loop the
vectorizer makes of zlib's `fill_window`, `m >= wsize ? m - wsize : 0` on
`unsigned short`, computed in `int`; LLVM's DAG combiner narrows it the same
way.

A saturating operation the policy expands (`OperationAction.EXPAND`)
becomes other vector operations, as LLVM's `expandAddSubSat()` and x86's
`LowerADDSAT_SUBSAT()` build them: `usub.sat` as `umax(a, b) - b` where the
target has `umax` (`native_minmax()`), else `a >u b ? a - b : 0`; `uadd.sat`
as `umin(a, ~b) + b`, else `a >u a + b ? -1 : a + b`; the signed ones as the
wrapped result `s`, or where it overflowed, where `s < a` differs from `b <
0` (`b > 0` for a difference), `(s >> (bits - 1)) ^ min`. The mask pass
makes the selects against zero and all ones an `and` and an `or`. Operands
are frozen, as compare and arithmetic must see one choice of an undefined
lane. The min/max a narrowing or an expansion makes is legalized after it,
so a target without it expands that too.

### Target intrinsics

A target preparation step may form a packed idiom before type legalization
splits its inputs. On x86, `word_product_rule()` recognizes adjacent
signed word products from even/odd shuffles and represents their dword sum
with the PMADDWD intrinsic of the widest vectors the target may use (of
SSE2, AVX2 or AVX-512), wider sums by pieces of it joined by shuffles.
This keeps the original packed inputs visible to selection; unsupported
shapes retain generic arithmetic. The pieces of the graph are not decided
yet, so a hook before the per-graph loop splits each PMADDWD wider than
the pieces its graph takes into intrinsics of their width
(`narrow_target_intrinsics()` in x86/isel/vector_legalize.py), as LLVM's
type legalization would have split the operations it came from.
After the intrinsics expand, `word_high_product_rule()` represents the
high half of a product of extended words, `trunc(lshr(mul(ext, ext), 16))`,
with PMULHW or PMULHUW, and the low halves of the same product with a word
multiply, as LLVM's `combinePMULH()`; the overflow flag of word products
comes out of that.

A call of a target intrinsic (`llvm.x86.*`, `target_intrinsic()`) is legal
or an error, never unrolled: unrolling `movmsk` has no meaning. Its vector
types must be legal, or `_check_target_intrinsics()` reports the illegal
one; `lower_vector_masks()` emits them on 128-bit chunks, which are legal by
construction. As an operation without lanes it stays whole in the cut, and
an operation next to it that unrolls hands it its lanes put together.

### Strided shuffles

A shuffle of a split vector takes each result piece from the pieces that
hold its lanes (`_shuffle()`): one or two of them in one shuffle, more of
them folded in one at a time (`_fold_sources()`), each step a shuffle of
what is placed so far with the next source. The columns of a matrix, a
shuffle taking every eighth lane of a `<64 x i32>` value, read one lane of
each of four 128-bit pieces per result piece. Folded, every column costs
three irregular two-source shuffles of its own (`shufps` pairs and
`pshufb` on x86), and the eight columns of one transpose share none of
them.

Where each lane of a result piece comes from a different source, all at
the same lane index k, the piece is built as a transpose tree instead
(`_transpose()`): the sources in pairs, each pair interleaved by its low
or high halves, whichever holds lane k (`punpckldq`/`punpckhdq`), then the
results in pairs by units of two lanes (`punpcklqdq`/`punpckhqdq`), and so
on until one value is left. Each step keeps the lane wanted at a known
position in its unit, so the next step knows which half to take. The
columns of one transpose differ only in k, so they build the same
interleaves at the lower levels, and CSE leaves the instructions of a
transpose: eight for a 4x4 matrix of dwords, rather than three per column
piece, as LLVM's shuffle lowering gets from its unpack patterns. A unit of
several lanes is shuffled as one integer lane of its width, between
bitcasts, so that the second level of a word transpose is an interleave
of dwords (`punpckldq`) rather than a word shuffle that selection would
build with `pshufb`.

The sources may have more lanes than the result, as long as their count
is a multiple of the result's: mpeg2's `Reference_IDCT` takes four word
lanes, one from each of four `<8 x i16>` pieces. The tree then works at
the sources' width, and after its last level the column is one unit of as
many lanes as the result, which a last shuffle takes out: the low half of
a register as it is, the high half by a byte shift.

Some transposes need not be built at all. `HadamardSAD8x8` adds up the
eight columns of a matrix and reduces the sum, which is the sum of the
matrix: an integer reduction of a tree of its own operation over shuffles
that take every lane of one vector exactly once reduces that vector, the
shuffles gone (`R_REDUCE_WITHOUT_PERMUTATIONS`, isel/permuted_reductions.py,
before legalization). The vectorizer repeats the `abs` the columns read
for each column, so calls of one element-wise intrinsic on the same
arguments count as one vector. With its shuffles gone, the `abs` graph
takes YMM pieces.

Where the target's interleaves work on parts of a register by themselves,
as x86's `vpunpck*` do on the 128-bit halves of a YMM register, the policy
says so (`interleave_lanes()`), and the tree starts within the parts: each
half of a value interleaves the halves of its sources, so that after the
levels below a half each half holds a column of its own, the low half
column k and the high half column k plus half the lanes. The levels above
then join halves (`vperm2i128`). An 8x8 transpose of dwords in YMM
registers is 24 instructions, as llc makes it. The x86 policy gives such
shuffles a 256-bit form, so a graph with a transpose can take YMM pieces,
and prices a column at one instruction per level of its tree.

That covers the transposes of JM lencod's `HadamardSAD8x8`, in YMM
registers with AVX2, and of mpeg2's `Reference_IDCT`. Not yet covered:
sources contributing more than one lane each.

The loop vectorizer's interleaved accesses of stride 4, one field of four
pieces for a load or four fields interleaved for a store, have a tree of
their own where the policy asks for it (`stride_trees()`,
`_stride_tree()`): a field is the even or odd lanes of pairs of pieces,
and then of those results, whichever holds the field's offset at each
level, as LLVM's `InterleavedAccess` lowering takes it apart without a
structure load; four fields interleave by the low or high halves of the
even and of the odd fields and then of those two. The fields of one
access share the four shuffles of the first level, so CSE leaves eight
for the four fields of a load piece or the four pieces of a store,
rather than twelve. A piece of three lanes or fewer takes them inserted,
which is no longer; stride 2 is already a single shuffle, and stride 3
has no such tree: the target's selection takes what folding leaves
(doc/aarch64_isel.md).

### Unread pieces

A split load becomes a load per piece, or per lane where its readers
unroll, whatever the readers take of it. LLVM's DAG combiner deletes the
pieces nobody reads, as it deletes any load whose value is unused
(visitLOAD). Here that is `remove_unread_loads()` (`isel/unread_loads.py`),
the pass after vector legalization: dead code removal (`mir/dead_code.py`)
in which a load that is neither volatile nor atomic lives only if its value
is needed. Where only its state is, that stands for the state the load
read, and the state users of a load that goes take that state instead; a
join left with an input twice, or with one the producer of another input
reads, loses it. The interleaved loads of the loop vectorizer need this
most: the even lanes of `<8 x i64>`, a field of 16-byte records, unroll
into scalar compares, and the odd lanes' loads have no reader.

Lowering wide integers into limbs (`lower_wide_integers()`) leaves more
unread loads behind, so that pass ends with the same removal. A vector of
doubles cast to an i768, of which a shift and a truncation keep two lanes
(n-body after full LTO, `_scalarized_bitcast()`), is made of a load per
lane; the limbs of the ten other lanes have no reader once lowered, and
their loads went to the assembly
(test/x86/vector/bitcast_float_lanes_limbs.mi).

The pass removes what has no reader after legalization. It does not ask
which lanes a reader needs: a vector `add` of a shuffle whose result is
extracted at one lane still takes all the pieces the shuffle names, where
LLVM's `SimplifyDemandedVectorElts()` follows the demanded lanes back
through the operations and the shuffle to the one piece a lane comes from.

One case of that, unread inserted lanes, the generic rewrites before
selection take care of (`R_SKIP_UNREAD_INSERTS`, isel/generic_rewrite.py):
a shuffle whose mask reads no lane that an `insertelement` at a constant
index sets reads the insert's vector instead, through a chain of such
inserts. Splitting makes them: ecbdes's `des_encrypt` widens a
`<2 x i64>` to eight lanes, inserts a rotated scalar at lane 2 and shuffles
the eight lanes `<0,0,0,0,1,1,1,2>`. The whole shuffle reads lane 2, but
the first piece is a splat of lane 0. Before the rule that splat read the
insert, and the first gather of each round waited for the scalar rotate
and the insert. LLVM's `SimplifyMultipleUseDemandedVectorElts()` likewise
looks past an insert whose lane is not demanded, even where the insert
has other readers, as here: the shuffle's operand changes, not the insert,
which goes once no reader is left. InstCombine leaves such an insert with
other readers alone. Both operands the same value change together, so the
shuffle keeps one source. An insert that stays keeps its chain whole: the
shuffle does not skip to an insert in the middle of a chain of inserts,
which selection would then build in two parts, as it did for a vector of
eight lanes that JM lencod's `distortion8x8` builds, stores and reads the
low half of.

### What went away, and what stayed

The scalar `Context` mode, `_pieces_suffice()` and x86's
`_scalar_graph_values()` are gone. `_components()` stays: a connected
vector graph is the natural unit of the unrolling decision, which is a
minimum cut over its operations, and of the YMM choice (step 9), but no
longer of what goes lane by lane. `for_component()` stays for that choice.
Element-wise intrinsics keep `lane_intrinsic()` for unrolling, and
`_step_casts()` the extensions and truncations by more than a factor of
two that split types would otherwise take in chunks too narrow.

## Migration

Each step keeps the full suite green, ends with one commit, and removes a
case from the scalar fallback, until the fallback is gone. The tests of a
step are `.mi` captures of `legalize_x86_vectors`; a change in generated
code shows in the existing captures and is checked there.

1. **Type action interface** (done). `type_action()` beside `pieces()`,
   x86's from the existing rules (`_legal_bits()`, `pieces()`);
   `scalarize()` became `operation_action()` returning legal or unroll. No
   change in output.
2. **Unroll instead of the graph fallback** (done). Operations unroll on
   their own, their neighbors with them where that is cheaper ("Unrolling"
   above); the graph keeps its other operations. Fixes make_dparser's
   `movmsk` (test/x86/vector/vector_unroll.ll). No existing capture
   changed. The masks pass still keeps the masks of a graph with an
   operation that has to unroll as `<N x i1>`, their compares and selects
   then unrolling as well; step 8 takes that apart.
3. **Target intrinsics** (done). Legal or error
   (test/x86/vector/target_intrinsics.mi; the error in
   test_vector_legalize.py).
4. **Variable lane indices** (done). `extractelement` and `insertelement`
   through a stack slot (`OperationAction.STACK`, `_stack_extract()`,
   `_stack_insert()`): the vector stored part by part to a new slot in the
   entry block, the index clamped to the lanes, with `and` for a power of
   two and a compare and select otherwise, the lane loaded, or stored and
   the vector loaded back. The slot's accesses chain from the block's state
   on their own, as nothing else can reach the slot. The operation works on
   pieces or lanes, whichever the cut gives the vector. TSVC Searching-dbl
   and -flt (test/x86/vector/vector_variable_index.mi).
5. **Constants and aggregates** (done). A vector constant expression is
   taken apart lane by lane (`constant_lane()`): a cast, `add`, `sub`,
   `xor` or GEP of the lanes of its vector operands, a scalar operand
   standing for every lane; pieces of it are constant vectors of those
   lanes. JM/lencod's and football's gathers read the lanes of a GEP of a
   vector of indices that way (test/x86/vector/vector_constants.mi).
   Bullet's vectors inside aggregates, `{ <2 x float>, <2 x float> }` and
   `{ <2 x float>, float }`, are legal and stay whole since step 2: an
   `insertvalue` or `extractvalue` has no form for lanes, so it keeps its
   vector, and an operation next to it that unrolls converts. An aggregate
   with a member that splits or goes lane by lane is still refused; the
   benchmark IR has none. LLVM never sees one, as SelectionDAGBuilder takes
   aggregates apart into their members (`ComputeValueVTs()`); doing the
   same on generic MIR, for `insertvalue`, `extractvalue`, aggregate loads,
   stores, block arguments and selects, is the way to support them.
6. **Gathers** (done). All-active gathers expand in
   `rewrite_masked_memory()` with the other masked accesses: one load per
   lane from the call's incoming state, their states joined; vector
   legalization has no gather rule left (test/x86/memory/masked_gather.mi).
7. **Widening** (done). `TypeAction.WIDEN`: the policy's pieces may hold
   more lanes than the type, the last one padded to the next legal width,
   and everything that works on pieces works on padded ones. What reads
   or writes bytes keeps to the type's own: a load or store of a padded
   piece goes in the widest legal vectors that fit, then in scalars of 8,
   4 or 2 bytes where the policy names a type for them
   (`memory_piece()`, as LLVM's `FindMemType()`; none on x86), and single
   lanes for the rest (`_load_part()`, `_store_part()`, LLVM's
   `GenWidenVectorLoads()`/`GenWidenVectorStores()`), except into a stack
   slot large enough for the whole piece. A reduction fills the padding
   with its identity (`_identity()`, as `WidenVecOp_VECREDUCE`), a shuffle
   leaves it undefined, and a constant repeats its last lane there, so
   that a splat stays a splat and a division by it keeps its packed
   multiply-high sequence rather than dividing by an undefined lane. x86
   widens `<2 x i8>` to `<4 x i8>`, `<3 x i32>` to `<4 x i32>`, and splits
   `<7 x float>` into two `<4 x float>` (test/x86/vector/vector_widen.mi).
   Casts between a widened and a split type go lane by lane, and `<N x i1>`
   and the vectors at the function boundary are as before.
8. **Promotion** (done for masks). The mask pass decides each group on
   its own, no longer keeping the masks of a whole graph `<N x i1>` because
   one of them is or because the graph would have gone lane by lane. Two
   rules stay, as cost decisions rather than graph decisions: a group of
   compares whose lanes are only extracted is promoted only beside
   another promoted group of its graph, whose compares take the same
   vectors (test/x86/vector/vector_mask_graphs.mi), and a mask whose every
   reader feeds only operations that unroll stays `<N x i1>`
   (`_lane_bound_masks()`), where a select or `cmov` per lane beats an
   integer blend per lane, as for the select whose unsigned maximum
   `llvm.experimental.cttz.elts` of more than 32 lanes expands to; with
   fewer it counts the mask's bits (cttz_elts_asm.mi).
   A shared mask read by a packed operation, such as a bitcast testing for
   any set lane, still promotes even when another reader goes lane by lane
   (cttz_shared_mask.mi).
   Lanes of other integer widths (`<4 x i24>`) still go lane by lane, as
   scalar legalization then promotes each one, and lanes over 64 bits
   scalarize as before. Since LLVM 23, libquantum's `quantum_gate2` tests
   two lanes of a compare at once through `bitcast <4 x i1> to <2 x i2>`;
   the bitcast and the compare go lane by lane (odd_lanes_legalize.mi).
9. **YMM registers** (done, differently than planned). An operation
   without a 256-bit form works on 128-bit halves, taken out of its YMM
   values and put back together (`narrow_lanes()`, `vextracti128`/
   `vinserti128`), as LLVM's x86 lowering splits such operations: lane-wise
   operations and shuffles, where every vector of 256 bits or more splits
   into whole halves. Shuffles of whole 256-bit pieces that the target can
   plan as permutes across the halves and steps within them stay whole
   (`plan_shuffle()`, doc/x86_vectors.md). Operations that unroll no
   longer count either. So
   most graphs that one shuffle or one vector GEP used to keep on 128-bit
   pieces can take YMM registers (test/x86/vector/vector_ymm_narrow.mi).
   The choice stays one per graph (`for_component()`), though, and is made
   by an estimate of the instructions (`_cost()` in the x86 policy) rather
   than by making 256-bit types legal: where the wide values only feed
   operations that work on halves, as an interleave of the bytes of two
   vectors does, taking them apart and putting them together costs more
   than 128-bit pieces throughout, which
   LLVM's per-type legality cannot see. Without AVX2 LLVM makes the 256-bit
   types legal as well and splits the integer operations; that can follow
   once selection has those AVX forms.

   Loads that extensions narrow: a plain load whose only readers are
   integer extensions gives each chunk they take a load of its own
   (`_subvector()`), from the load's state, as LLVM's DAG combiner narrows a
   load feeding an extension. The chunk loads become `pmovsx`/`pmovzx` from
   memory, where a shuffle per chunk out of the loaded register was needed
   before. A split load is rewritten as any other; a whole one goes once
   nothing reads it, and what followed it is ordered after the chunk loads
   (`_finish_narrowed()`). Volatile and atomic loads stay.
10. **Expansions on legal types** (done for reductions).
    `OperationAction.EXPAND` and `expand_vector_operations()`: a
    reduction the policy expands becomes a tree of halves before the
    graphs are formed (LLVM's `getShuffleReduction()`), each step a
    shuffle of the upper half onto the lower one and the reduction's packed
    operation, which legalization then splits or narrows as any other. A
    type the policy splits is first taken apart into its two halves, which
    the operation combines, as `SplitVecOp_VECREDUCE()` does, rather than
    shuffled within a wide vector whose upper lanes are then undefined. x86 expands products where one
    instruction multiplies the lanes, `pmullw` for words and with SSE4.1
    `pmulld` for dwords (test/x86/vector/vector_reduce_mul.mi); bytes and
    qwords multiply in long sequences, slower than a multiplication per
    lane, and stay unrolled. Power-of-two integer min/max reductions also
    expand where the target has a packed step: each shuffle is combined
    with the element-wise min/max intrinsic, which the usual type and
    operation actions legalize. An element-wise min/max the policy expands
    becomes a compare and a select (LLVM's `expandIntMINMAX()`); x86 does
    so where it has the compare but not the min/max, and calls the
    expansion before its masks become integer lanes (isel/vector_masks.py),
    so that the compare's mask does as well. An element-wise integer `abs`
    the policy expands becomes `(x ^ s) - s`, s the arithmetic shift of x
    by one less than the lane width, the last form of LLVM's
    `expandABS()`, its input frozen for its three readers; x86 does so for
    dwords without SSSE3 and for qwords without AVX-512, and selection
    turns the qword form into what LLVM's `LowerABS()` makes (doc/x86_vectors.md).
    Unsupported lane widths or
    features retain the unrolled reduction. Variable shifts without AVX2 (LLVM's shifts by
    each splat count, blended) and division by
    differing constants (per-lane magic numbers) are selection work as
    well and still unroll.
11. **Removal** (done). The scalar mode went with step 2; the docs and
    TODO.md no longer speak of a fallback, and "What went away, and what
    stayed" above says what of the graph machinery is left and why.

What is left, beyond the notes of the steps: aggregates with members that
split (step 5), lanes of odd integer widths (step 8), demanded lanes
through vector operations ("Unread pieces"), 256-bit types with
AVX alone and the outliers of the YMM cost estimate (step 9), and what the
operation table of doc/x86_vectors.md lists as unrolled for want of a
packed form in selection: qword min/max without SSE4.2, byte and word
`abs` without SSSE3 (LLVM's `smax(x, 0 - x)` and `umin(x, 0 - x)`),
unsupported reduction shapes,
variable shifts, division by differing constants, conversions of qword
integer lanes, qword compares without SSE4.1/4.2 and vector GEPs.

After type legalization, generic rewriting can replace a shifted vector
load plus a loaded scalar prefix with a consecutive load of that same legal
type, where explicit state/range proofs permit it. This changes neither
the legalization policy nor the set of bytes available to the program;
the memory-order proof is in doc/isel.md, "Consecutive windows from loaded
lanes".

The same generic stage forwards an ordinary load from a proven same-type
store in its explicit memory history. It keeps the legalized scalar/vector
type and never forwards through partial writes, unknown aliases or
synchronization. This is a memory-state rewrite, independent of the
operation/type legalization tables; see doc/isel.md, "Forwarding values
through explicit memory states".

Selection now builds adjacent byte lanes by word pairs and `pinsrw` on
SSE2, as LLVM's `LowerBUILD_VECTOR` does. This also covers insert chains
that legalization creates around an unrolled operation. Pairing ends at
shared intermediates and block boundaries; unpaired bytes keep individual
inserts. SSE4.1 retains its native byte inserts (doc/x86_vectors.md).
