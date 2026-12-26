# MIR memory layout

How the MIR (`src/ir`, `src/mir`) is stored, what it costs, and a plan for making it smaller, by the
approach of [llvm_ir_layout.md](llvm_ir_layout.md): steps that change no output, each adding a row to
the measurements.

## Where MIR lives

- `ir::Context<T, B, O>` owns the tables of regions, blocks, operations, values, operands and edges;
  `mir::Context` is the one for MIR, one per function.
- MIR arena IDs store the zero-based index plus one in a nonzero 32-bit integer. Optional IDs
  use zero for absence. Positions are checked 32-bit integers. Hashing, display and indexing
  use the original zero-based index.
- An operation ID indexes two vectors, a 56-byte operation row and a 48-byte
  property row. Passes reading only the opcode, operands, results or parent block
  can skip the second vector. Both rows are created together and cleared on erase.
  A nonzero `OpId` leaves room for the vacant operation slot. Registry lookup,
  ordering, hashing and debug output use the original zero-based opcode index.
- The dialect supplies the usual property type `O`. MIR stores `mir::OperationProperties`
  directly. Both a boxed foreign payload and the vacant state fit in the same
  48-byte slot. A MIR payload holds the generic
  record (`GenericProps`) or the machine fields in layout order with an optional call probe.
  A machine instruction without fields uses the plain record. Larger generic records live
  out of line. The constraint slots store their length until the first constraint, then a
  boxed slice indexed by operand number.
- The module interns TBAA tags, alias scopes and the five ordered attribute lists of each generic
  call. Calls share the lists as one copy-on-write bundle. A call with empty lists needs no
  allocation for them. Operand bundles and probes remain on the individual call.
- Each value holds a shared handle to its type. A module interns types with their exact LLVM
  spelling and extension promises. The compiler thread shares common exact types through
  fixed slots initialized on first use. Constraints still own their types.
- Value names and the marker for numbered definitions live in a sparse per-function table.
  It allocates on the first name. The printer still numbers unnamed definitions in print order.
- Uncommon block properties share one optional allocation for landing pad actions, a block
  address, a jump table, an irreducible loop weight or pseudo probes.

## Baseline

Historical sizes in bytes for the release build at `236408a0`. The static assertions
after `mir::Context` in `src/mir/mod.rs` track the current sizes, including both
optional operation and property rows.

| Node | Size | Notes |
|---|---|---|
| `Operation` | 96 | and a box of 128 for its properties; the table's `Option` fits in a niche |
| `Value<mir::Type>` | 128 | 48 of them the type |
| `Operand` | 40 | the table's `Option` fits in a niche |
| `Block<BlockProperties>` | 264 | 136 of them `BlockProperties`, mostly rare fields |
| `BlockEdge` | 48 | 56 in the table, as `Option` |
| `mir::Type` | 48 | |
| `OperationProperties` | 128 | |
| `GenericProps` | 80 | and a box for the large records |
| `PropValue` (x86 fields) | 64 | `Int(i128)` sets the alignment |

sqlite3 is `sqlite3.ll` (627 functions) compiled with `cg_test`. MB are 10^6 bytes; the live heap
counts requested bytes, so it can exceed the footprint, which leaves out pages never touched.

| Step | peak footprint | full run | peak live heap | live before llvm2mir | live after llvm2mir | live blocks before / after |
|---|---|---|---|---|---|---|
| before (rusty `236408a0`) | 461 MB | 4.13 s | 487 MB | 252 MB | 461 MB | 0.79 M / 2.29 M |
| one function at a time (rusty `08ce13bd`) | 366 MB | ¹ | 417 MB | | | |
| LLVM source text freed after the parse | 347 MB | ¹ | 397 MB | | | |
| and each LLVM body stripped after its transfer | 343–346 MB | ¹ | 385 MB | | | |

"After llvm2mir" is after all functions are transferred and simplified, which is when the driver
started the MIR passes at `236408a0`; the peak of the live heap fell into that simplification. Since
functions are compiled one at a time there is no such point, and the peak of the live heap is in
register allocation.

The source text (20 MB for sqlite3) lived as long as the compile. The entry points of the driver
take the text by value: a caller that passes its `Vec<u8>`, as `cg_test` and `llpc_backend` do, has
it freed once it is parsed, and one that passes a reference keeps it. `cg_test --check` and
`--update`, which take only `.mi` files, keep a copy to compare with.

¹ Not comparable: measured on a busy machine. The first two of these rows execute the same number
of instructions (82.9 G), the third 84.0 G.

## Measuring

- Peak footprint and time: `/usr/bin/time -l target/release/cg_test sqlite3.ll >/dev/null`, built
  without `heap_stats`.
- Heap by stage: the feature `heap_stats` makes the global allocator count, and `LLPARSE_TIMING=1`
  then prints a second table after the times:

      cargo build --release --features heap_stats
      LLPARSE_TIMING=1 target/release/cg_test sqlite3.ll 2>report.txt >/dev/null

  For each stage, in the order they first ran, summed over the functions: the allocations made (a
  reallocation counts as one), the change of live blocks and live bytes, and the most bytes live
  at any time during it, those from before the stage included. The last line has the peak and what
  is live at the end. Stages can nest, and memory freed between stages is in no row, so the net
  columns do not add up to the final line. Counting costs about 10 % of the run time; take times
  from a build without it.
- `LLPARSE_HEAP_STAGE=isel.llvm2mir.llvm2mir` adds the live blocks by size after the run of that
  stage which left the most bytes: sizes up to 4096 rounded up to 8, larger ones by power of two.
- `LLPARSE_HEAP_SAMPLE=240` with it adds where the stage allocates blocks of that size: the crate's
  six innermost calls, for one allocation in 1009. It needs line tables
  (`cargo build --profile profiling --features heap_stats`). Samples are of allocations made, not
  of those still live.

## Findings

The first four were measured at `236408a0`, where all functions were transferred before the first
MIR pass ran.

- **The generic MIR is large.** For the whole module it is about 209 MB and 1.5 M blocks for 134 k
  operations (165 k values, 266 k operands, 21.5 k blocks, 33 k edges): 1.5 KB and 11 blocks per
  operation.
- **Most of it is not in the nodes.** The tables of operations, values, operands and blocks take
  about 50 MB. The rest is behind them: about 40 MB of `DataValue` trees and attribute data (the
  largest item), 20 MB of operand constraints, 17 MB of property boxes.
- **`DataValue` trees also make many of the tiny blocks.** There are 0.67 M more blocks of up to 8
  bytes after `llvm2mir` than before. `DataValue::Number` is a `String`, so each number of a TBAA
  tag is one, and the tree is built by `to_data` and then cloned whole into the record
  (`Field::from_data`). These two make 44 % of the allocations `llvm2mir` samples at 8 bytes and
  93 % of those at 112; what share of the live blocks they are is not measured.
- **Time is elsewhere.** Nodes are no hot spot in a profile. malloc and free are about 10 % of the
  samples, then hashing in maps local to a pass, and cloning, comparing and parsing string types.
  Expect a few per cent from this work, not the factor the LLVM IR work brought to `llvm2mir`.

With one function at a time (`08ce13bd`), the peak is in the register allocation of the largest
function. Sampled live heap there, without the parsed module:

- **About 124 MB belongs to that function.** 70 MB of it are the summaries of the allocator's flow
  analysis (`x86/regalloc/flow.rs`), cloned for every value live in a block where Python shares the
  objects. The function's MIR is only about 15 MB.
- **About 42 MB accumulates over the functions.** 27 MB of it are a second `ValuePrinter` over the
  whole module, made by the folding of loads from constants, and the constant plan of the first.
- **The LLVM bodies hold about 100 MB**, but the tables only grow, so stripping a body frees just
  what its rows own. Getting the rest back takes tables per function.

## Plan

A draft; sizes and savings are estimates until measured. The rules are those of the LLVM IR work:
fixed-size nodes with small payloads inline and the rest in typed side tables, 32-bit handles, use
lists kept. In the suggested order:

1. **One function at a time.** Done in `08ce13bd`: a function is transferred, compiled, emitted and
   freed before the next one, as Python's `cg_function` does. The steps below now matter for the
   working set of a function and the number of allocations, not for the peak of the module.
2. **Typed properties.** The separate context table landed in `be0f3aac7`.
   Machine fields and operand constraints keep their own storage. See the
   [storage trials](benchmark_log.md#operation-properties) for the alternatives.
3. **Interned record data.** TBAA tags, alias-scope lists, call attribute lists, sync scopes and
   `LlvmType`s in tables per module, with ids in the records. `GenericProps` can then become a tag
   with inline data, and a row of a side table for the large kinds.
4. **32-bit ids and counters**, and tombstones instead of `Option` in the tables. Expect `Operand`
   40 → 16, `Value` 128 → about 96, `Operation` 96 → about 64.
5. **Interned types.** A `TypeId` table per module. Open question: the `extension` of a scalar is no
   part of the type's identity, so the table's key has to be the full value, and equality a
   function of its own.
6. **Cold block properties** (jump table, block address, landing-pad actions, successor
   probabilities) in a side table. Low priority: there are few blocks.
7. **Machine fields.** A smaller `PropValue`, without an inline `i128`. These exist for one function
   at a time, so it is a matter of cache footprint in the register allocator and the scheduler:
   measure those passes before and after.
