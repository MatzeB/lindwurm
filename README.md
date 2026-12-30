# llparse Rust port

A Rust port of llparse (the pinned Python submodule `python/`): it compiles LLVM IR (`.ll`) to x86-64
assembly, pass by pass as Python does, with output equal to Python's at the pinned revision. See
[AGENTS.md](AGENTS.md) for the porting workflow and its checks, [TODO.md](TODO.md) for the pin, the
comparison state and remaining work,
[TODO_PYTHON.md](TODO_PYTHON.md) for findings to send to the Python repository, and
[doc/rust_build.md](doc/rust_build.md) for build modes, the verifier switch and profiling.

Enter the pinned Rust environment and compile a file:

```sh
nix develop
cargo build --release
target/release/cg_test --asm=full input.ll
```

`cg_test` is the counterpart of Python's `cg_test.py` and takes its options: `--stop-after=PASS`,
`--start-after=PASS` and `--run-pass=PASS` (pass names from `--list-passes`), `--function=NAME`,
`--print-analysis=NAME`, and `--check` for the `// RUN:` / `// CHECK` tests of `.mi` files. Debug builds
check the MIR control-flow graph after each pass and run full verification, including an independent
analysis cache audit, at seven pipeline boundaries. Both builds check generic type guarantees before selection.
Release builds keep full verification after
register allocation. Use `--verify-each` or `LLPARSE_VERIFY_EACH=1` for full checks after every pass.
[Build modes](doc/rust_build.md) describes the boundaries and `LLPARSE_VERIFY` settings.

When compiling LLVM input to assembly, both `cg_test` and `llpc_backend` discard local argument
and instruction names after parsing and verification. Use `--keep-value-names` to keep them or
`--discard-value-names` to restore the default. Symbols and block labels stay intact. MIR input,
stopping before or after a pass, printing analyses, reparsing MIR and dumping DWARF always keep
names, even with `--discard-value-names`.

The first build also generates the x86 tables (`build.rs`: the LLVM TableGen dump from Nix, then the pinned Python
repository in `python/`, which needs `git submodule update --init`); see [doc/x86_tables.md](doc/x86_tables.md).

The binaries and tests allocate with jemalloc, the default feature `jemalloc` (`src/allocator.rs`).
On systems with transparent huge pages, jemalloc requests them for both data and metadata.
Set `_RJEM_MALLOC_CONF=thp:default,metadata_thp:disabled` to restore jemalloc's own defaults.
A program that embeds the crate with an allocator of its own turns it off: `default-features = false`
on the dependency, or `--no-default-features`. A build without Cargo does not set the feature and
leaves out `src/allocator.rs` and the `tikv-jemallocator` crate.

Use plain `nix develop`, not `nix develop path:.`: the `path:` form copies the whole
directory, including `target/` and the `python/` submodule, into the Nix store, which can fill the disk.
Plain `nix develop` in a git checkout only copies tracked files.

## Ownership and modeling

One `ir::Context<T, B, O>` owns the region, block, operation, value, operand and
edge arenas. The dialect chooses the value type `T`, block properties `B`
and usual operation properties `O`.
`mir::Context` specializes these for MIR. Several function bodies and nested
regions can share a context. [The MIR memory layout](doc/mir_layout.md) has the
sizes of the nodes and how to measure what they cost.

An operation points to its surrounding block through `BlockId`; the block
points to its surrounding region through `RegionId`. A region has an optional
containing operation, like Python's `Region.container`, and its ordered block
list. Operations have no region list or direct surrounding-region reference.
Lookups and mutations take the context explicitly rather than storing Rust
back-references into the owner.

Every opcode uses the same `Operation` layout. Its `OpId` selects a registry
entry. The context stores properties in a separate table indexed by the
same `OperationId`. Each row holds an `O` directly or a box for a different
type. For example, this context stores `Immediate` directly.

```rust
use llparse::ir::{Context, OperationName};

struct Immediate { value: i64 }

let mut context = Context::<(), (), Immediate>::new();
let region = context.create_region(None);
let block = context.add_block(region, "entry", ());
let op = context.add_operation(
    block, OperationName::new("constant"), Immediate { value: 42 },
);
assert_eq!(context.properties::<Immediate>(op).unwrap().value, 42);
assert!(context.properties::<String>(op).is_none());
```

Replacing the properties, invalidating the operation or dropping the
context releases the payload. A lookup with the wrong type returns `None`.
Reading an erased operation fails. MIR uses `OperationProperties` for
both generic and machine operations.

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

## Layout

| Rust | Python | |
|---|---|---|
| `llvm_ir`, `llvm_parse`, `llvm_print` | the same | LLVM IR model, parser and printer |
| `llvm_analysis`, `llvm_transform` | `llvm_analysis/`, `llvm_transform/` | IR analyses; IR passes before selection, strength reduction among them ([doc](doc/strength_reduction_development.md)) |
| `ir`, `graph`, `mir`, `mir_parse`, `mir_print` | `ir/`, `graph/`, `mir/`, `mir_parse/`, `mir_print/` | the generic SSA IR, graph algorithms, machine IR, and the scanner, parser and printer of its `.mi` text format |
| `isel` | `isel/` | LLVM IR to generic MIR (`llvm2mir`) and the generic rewrites and legalization |
| `regalloc` | `regalloc/` | register allocation and checking, stack coloring and frame placement |
| `scheduler` | `scheduler/` | scheduling, edge moves, block layout, merging and tail duplication |
| `asm_emit` | `asm_emit/` | symbols and directives, module data, unwind rows and ELF sections |
| `x86` | `x86/`, `asm2mir/` | x86 selection, [machine passes](doc/x86_passes.md), target hooks and assembly printing |
| `debuginfo` | `debuginfo/` | DWARF for units, types, subprograms and globals; the ELF reader, dump and verifier of `--dwarf-dump` |
| `driver`, `bin/cg_test` | `cg_test.py` | the pass pipeline and its options |
| `bin/llpc_backend` | `llpc_backend.py` | the backend as Clang's external code generator (below) |

The text format is llparse's `.mi` format. LLVM types inside `llvm<...>` and
carrier source parameters retain their source spelling. Integer and float
payloads also retain their exact spelling, including wide integers. Attribute
printing preserves explicitly written defaults. Frame declarations describe
symbolic target-neutral slots.

## Clang external code generator

`llpc_backend` is the backend as the external code generator of a Clang and LLD with
`-fcodegen-executable` (Python's `llpc_backend.py`, `doc/external_backend.md` there):

```sh
nix develop -c cargo build --release --bin llpc_backend
clang --target=x86_64-unknown-linux-gnu -fcodegen-executable=$PWD/target/release/llpc_backend -c in.ll -o out.o
clang --target=x86_64-unknown-linux-gnu -flto=thin -fuse-ld=lld -fcodegen-executable=... a.o b.o -o out
```

Clang runs it on the optimized module's IR text with `-mcmodel`, `-mrelocation-model`,
`-mtls-dialect`, `-f[no-]emulated-tls` and `-S` for assembly output, and assembles the assembly
it writes when it wants an object. It compiles as `cg_test` does, with `--enable-tlsdesc` for
`-mtls-dialect=gnu2`. `-split-dwarf-file NAME` (`-gsplit-dwarf`) turns on split DWARF, as
`cg_test --split-dwarf-file=NAME`: NAME becomes the skeleton unit's `DW_AT_dwo_name`, and the
`.dwo` sections go into the same assembly, for LLVM's assembler to move into the `.dwo` file.
`-split-dwarf-output PATH` is accepted and ignored. `-function-sections`, `-data-sections` and
`-unique-section-names=false` (Clang's `-ffunction-sections`, `-fdata-sections` and
`-fno-unique-section-names`) choose llc's ELF section layout, as they do for `cg_test`
(`asm_emit/elf_sections.rs`), with `-nozero-initialized-in-bss` and `-separate-named-sections`.
`-addrsig` writes the address-significance table (`asm_emit/addrsig.rs`; its snapshot of the LLVM use
lists stays in MIR as `addrsig [...]`), `-stack-size-section` the `.stack_sizes` records and
`-stack-usage-file=PATH` the `.su` rows (`asm_emit/stack_metadata.rs`; an empty file when nothing is
emitted), `-use-ctors` puts constructors in `.ctors`/`.dtors`, and `-align-loops=N` aligns loops
to N bytes; `-function-splitting=none` is accepted. With `-x86-asm-syntax=intel` (Clang's
`-masm=intel`) the output starts with `.att_syntax prefix` and the module asm is kept in Intel
syntax. Code models other than small, relocation
models other than static and PIC, emulated TLS, the basic-block section and address-map
switches, `-partition-static-data-sections`, `-call-graph-section`, other `-x86-asm-syntax` values and any
other option are refused with exit status 1.

A failure writes no output, exits with status 1 and prints the reason on standard error after
`llpc_backend: `. Release builds verify the MIR once per function, after register allocation. A mistake
of the backend found there is reported as

```
llpc_backend: verifier failure after register allocation: @FUNCTION: PLACE: MESSAGE
```

where the message has the values and their registers. `grep 'llpc_backend: verifier failure after '`
finds exactly these; any other message is an input or option the backend refuses, or a crash
(exit status 101).

## Checks

```sh
nix develop -c cargo fmt --check
nix develop -c cargo test --release
```

The comparison against Python, the `.mi` tests and the other checks of a pin move are listed in
[AGENTS.md](AGENTS.md).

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

See the [LLVM IR model](doc/llvm_ir_model.md) for its capabilities and
[its memory layout](doc/llvm_ir_layout.md) for how a module is stored.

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
