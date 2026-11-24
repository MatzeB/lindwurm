# llparse Rust port

A dependency-free Rust port of the target-independent foundations in
`python/{ir,mir,graph}` (the pinned submodule). See [TODO.md](TODO.md) for remaining port work
and scope boundaries, [doc/log.md](doc/log.md) for completed work and
comparison results, and [doc/rust_build.md](doc/rust_build.md) for build modes, the
verifier switch and profiling.

Enter the pinned Rust environment and run the example:

```sh
nix develop
cargo run --example graph
cargo run --example graph -- examples/count.mi
```

The first build also generates the x86 tables (`build.rs`: the LLVM TableGen dump from Nix, then the pinned Python
repository in `python/`, which needs `git submodule update --init`); see [doc/x86_tables_plan.md](doc/x86_tables_plan.md).

Use plain `nix develop`, not `nix develop path:.`: the `path:` form copies the whole
directory, including `target/` and the `python/` submodule, into the Nix store, which can fill the disk.
Plain `nix develop` in a git checkout only copies tracked files.

With no argument, [examples/graph.rs](examples/graph.rs) constructs a counting
loop through the Rust API. With a filename, it parses an existing `.mi` file.
Both paths verify the graph, print it, parse the printed text, verify again,
and check that printing a second time gives identical text. MIR goes to stdout;
dominator and loop analysis goes to stderr.
[examples/count.mi](examples/count.mi) is a complete example input.

## Ownership and modeling

One `ir::Context<T, B>` owns the region, block, operation, value, operand and
edge arenas. `T` is the dialect's value type; `B` is its block properties.
`mir::Context` specializes these for MIR. Several function bodies and nested
regions can share a context.

An operation points to its surrounding block through `BlockId`; the block
points to its surrounding region through `RegionId`. A region has an optional
containing operation, like Python's `Region.container`, and its ordered block
list. Operations have no region list or direct surrounding-region reference.
Lookups and mutations take the context explicitly rather than storing Rust
back-references into the owner.

`Operation` itself is not generic: every opcode has the same instruction
layout. Its name is an `Arc<OperationName>` (a shared owning reference), and
its properties are an owned `Box<dyn Any>`. Different opcodes can store
different property structs without changing the operation's layout:

```rust
use llparse::ir::{Context, OperationName};

struct Immediate { value: i64 }

let mut context = Context::<()>::new();
let region = context.create_region(None);
let block = context.add_block(region, "entry", ());
let op = context.add_operation(
    block, OperationName::new("constant"), Immediate { value: 42 },
);
assert_eq!(context.operation(op).properties::<Immediate>().unwrap().value, 42);
assert!(context.operation(op).properties::<String>().is_none());
```

The box frees its contents when the operation is invalidated or the context
is dropped. Downcasts are checked; no unsafe code is needed. MIR currently
uses `OperationProperties` for its generic operations, but the core IR places
no such restriction on other dialects.

Typed IDs replace Python object identity in cyclic def/use and CFG links.
IDs are local to a context and must not be mixed between contexts. They remain
stable when arenas grow and are never reused; removed operations, operands,
and edges leave tombstones. Values remain allocated until context destruction,
allowing SSA construction to remember replacements for removed arguments.
Block/operand lists are read-only through the public API; context mutation
methods maintain use lists, numbering, and both endpoints of every edge.
`None` is the unresolved operand value, replacing Python's `INVALID_VALUE`.

Regions can nest through their containing-operation reference. CFG edges and
operation movement stay within one region. MIR functions keep Python's empty
trailing pseudo-exit block for function results.

## Implemented features

| Python area | Rust implementation |
|---|---|
| `ir/ir.py`, `mutate.py` | Context-owned SSA values, operations, block arguments, explicit edges, def/use tracking, operand/result builders, replacement, removal, and operation movement |
| `ir/critical_edges.py` | Critical-edge detection and splitting, preserving outgoing slots and original edge identity; caller supplies the new block's terminator |
| `ir/ssa_construction.py` | Lazy variable reads/writes, predecessor sealing, edge population, trivial-argument removal, and cached replacement resolution |
| `ir/verify.py` | Structural links, use lists, arity, terminator placement, dominance, and optional scheduled definition order |
| `graph/dfs.py`, `dominance.py` | Iterative DFS and Lengauer–Tarjan dominators, including reachability and nearest common dominators |
| `graph/loops.py` | Iterative nested cyclic SCC decomposition, including irreducible loops |
| `graph/min_cut.py`, `demand_placement.py` | Minimum-cost two-way partition and bounded demand placement, including one-iteration loop scopes |
| MIR function/type/property model | Function properties, block alignment/flags, state types, carrier types, opaque LLVM type spellings, stack objects and contents types |
| `mir/scan.py`, `parse.py`, `print.py`, `data.py` | Target declarations, generic dialect aliases, named/numbered SSA values, forward references, explicit edges, attributes/payloads, context data, frame declarations, probabilities, comments and quoting |
| MIR verification | Core IR checks plus edge type compatibility, core scalar/control-flow arity and types, probability checks, constraints, stack references, and operation dependency cycles |
| `mir/dead_code.py`, `dead_arguments.py` | Mark/sweep DCE including dead argument cycles, and cascading unused internal argument removal |

The text reader recognizes the generic opcode spellings from the source
project. Opcode-specific verification currently covers scalar arithmetic,
comparisons/selects, constants, branches/returns, arbitrary values, state joins,
and frame setup. Other generic operations retain their attributes and receive
structural SSA checks.

The text format is llparse's `.mi` format. LLVM types inside `llvm<...>` and
carrier source parameters retain their source spelling. Integer and float
payloads also retain their exact spelling, including wide integers. Attribute
printing preserves explicitly written defaults. Frame declarations describe
symbolic target-neutral slots.

## Checks

```sh
cargo test
cargo fmt --check
cargo clippy --all-targets -- -D warnings
```

Tests cover mutations and ownership, nested regions, SSA merges and sealing,
MIR round trips and errors, dead cycles, 10,000-node graph traversals, all
four-node directed graphs for dominance against a vertex-removal oracle,
minimum cuts against exhaustive partitions, and demand placement budgets/scopes.

## LLVM IR frontend

`llvm_ir::Module` owns typed values, instructions, blocks, globals, constants,
operand slots, reverse uses, and a separate name map. `llvm_parse::parse` (also
`parse_module`) builds this linked model directly. `llvm_print::print_module`
prints from current properties and operand links; it verifies the module first.
`DataLayout` provides fixed type sizes, ABI alignment, pointer widths, and
struct offsets. Checked mutations include individual and batch operand edits,
RAUW, instruction erasure, movement, and block splitting.

```rust
use llparse::{llvm_ir::Module, llvm_parse, llvm_print};

let module: Module = llvm_parse::parse("define i32 @id(i32 %x) {\n  ret i32 %x\n}\n")?;
module.verify()?;
let text = llvm_print::print_module(&module)?;
# Ok::<(), Box<dyn std::error::Error>>(())
```

The core types are `Instruction`, `Block`, `Function`, `Global`, `Constant`, and
`IndirectSymbol`, with stable handles such as `InstructionId` and `ValueId`.
Module errors implement Rust's `Error` trait. Explicit `parse_module_unverified`
and `print_module_unverified` entry points support linked intermediate IR while
retaining handle and link checks.

The module-owned value graph is the only LLVM IR model. The former syntax
IR/parser/printer, text-based passes and syntax layout adapters have been
removed. Passes and transformation examples use native module/operand handles.
See the [LLVM IR model](doc/llvm_ir_model.md) for capabilities and remaining work.

Run the corpus driver inside the Nix shell with one or more `.ll` paths:

```sh
cargo run --example llvm_roundtrip -- path/to/input.ll
cargo run --example llvm_roundtrip -- --print path/to/input.ll
```

To compare printed Rust output against the original Python llparse printer,
run the corpus comparison with the original project's Python environment:

```sh
nix develop -c cargo build --example llvm_roundtrip
python/.venv/bin/python scripts/compare_llvm_roundtrip.py --require-python python/test
python/.venv/bin/python scripts/compare_llvm_roundtrip.py ~/dev/llvm-project/llvm/test
```

The comparison checks Rust parse/print/parse stability and compares Python's
canonical output for the input and Rust output. Files the Python parser cannot
read are counted separately.

## First codegen stage

Standalone scalar GEP preparation now runs on linked IR through
`llvm_transform::lower_scalar_geps` or `lower_scalar_geps_in_module`. It uses the
module layout to emit casts, scaling, and byte GEPs, preserving shared constants
outside the selected function. The `scalar_gep_preparation` example uses this
API. `prepare_scalar_geps_with_layout` is another name for the same native
function; the earlier syntax preparation example has been removed.

`llvm_transform::x86_strength_reduce(&mut module, function_id)` runs the migrated
native stages using the module data layout (or the x86 default). Its explicit
layout variant is `x86_strength_reduce_with_layout`. Both return an
`LsrPipelineReport`: per-loop outcomes distinguish reductions, preparation-only
results and declined preparation/LCSSA. Earlier successful edits remain if a
later stage fails. The stages include GEP lowering, loop preparation, LCSSA,
shadow counters, countdown/address rewrites, exit-test preparation, general formula application,
exit-value rewriting, temporary-PHI cleanup and DCE. Per-loop `shadow_induction` reports converted
integer-to-float reads; `formula_solution` reports choices,
provisional cost and search-limit status. `exit_preparation` reports moved/cloned
compares, maximum-bound rewrites and post-increment reads. `exit_values`
reports closed-form exit-PHI replacements.
`simplify_lsr_maximum_bounds` exposes maximum-bound preparation separately. Detailed x86 costs and remaining
exit/chain/edge preparation are incomplete; this does not establish Python
final-pass parity. Both entry points return typed `StrengthReduceError` causes.
Generated x86 instruction/register definitions are not needed for these stages.

Both `x86_strength_reduce` and `native_lsr` examples use this native API;
`--report` prints the per-loop outcomes. The `loop_preheader` and `loop_lcssa`
examples also use native loop analysis and editors. Pass regressions use native graph assertions and committed Python reference
outputs; the Rust text-based pass implementations have been removed.

Compare the supported stage against Python llparse with:

```sh
nix develop -c cargo build --example x86_strength_reduce
python/.venv/bin/python scripts/compare_x86_strength_reduce.py --ignore-local-names python/test
```

The script reports matches, unsupported inputs, and parser failures separately.
The Rust example also checks parse/print/parse after the stage.
