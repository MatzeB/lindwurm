# LLVM IR memory layout

How `src/llvm_ir` stores a module, where it is headed, and why. The work goes in steps; each
is a commit that changes no output (assembly, and the MIR after `llvm2mir` and after
`x86_select_instructions`, compared over the test inputs, the `.mi` tests and a corpus sample)
and adds a row to the measurements below. Only the LLVM IR is in scope, not MIR.

## Target design

- **Fixed-size instruction nodes.** Every instruction is one small header: opcode, inline flags
  (`nuw`/`nsw`/`exact`, fast-math bits), result type, parent block, its operand range, and the
  row of its kind's side table.
- **Small payloads inline, large kinds in typed side tables.** Calls, GEPs, landing pads and the
  other kinds with data beyond a few flags keep it in a per-module table of their own, reached
  through typed accessors instead of a `match` on a payload enum. Repetitive data is interned,
  as types already are (`TypeTable`); attribute lists are the next candidate.
- **One operand pool with intrusive use lists.** Operands live in a shared pool of 16-byte `Use`
  records `{ value, next, prev, owner }`; an instruction owns a contiguous range of it, and the
  uses of a value are threaded through the pool, as LLVM's `Use` with `Prev`/`Next`.
- **32-bit handles.** Every handle is a row number of type `Index` (`u32`). Debug builds also
  keep the module the handle belongs to.

## Decisions

- **Keep use lists.** The passes follow Python, which follows LLVM: they iterate users, replace
  all uses and ask for single uses. An IR without use lists (Cranelift, rustc MIR, naga) works
  because its passes were designed around that: forward rewriting, demand-driven placement,
  coarse use counts. Passes that do need users then rebuild them per pass, as libFirm's
  `irouts` do and as Cranelift's instruction-scheduler prototype did, with hash sets and a
  visible compile-time cost. The MLIR measurement below puts the price of *maintaining* use
  lists at about 2 ns per rewrite once allocation is cheap; the allocation is what costs.
- **Eager replace-all-uses.** Use-list order must stay as today, which is Python's. LLVM's
  `Use::set` pushes a moved use to the front of the new value's list, so a replacement moves
  each use at once. Cranelift-style aliases resolved later would give another order.
- **No free lists, no compaction, for now.** Erased rows and pool ranges stay as garbage until
  the module is dropped. Output must never depend on table order, so either can be added later.
- **Release builds give up foreign-handle detection.** A handle is 4 bytes; only debug builds
  keep the module tag that turns a handle of another module into `IrError::ForeignHandle`. In
  release builds such a handle reads the row with its number, or fails as an invalid handle when
  there is none. The tests of foreign handles are `#[cfg(debug_assertions)]`, so the debug
  `cargo test` keeps running them; `TypeRef` made the same trade.
- **Sizes are pinned.** Static assertions in `module.rs` fix the release sizes of the most
  numerous nodes, as rustc's `static_assert_size!` do; each step updates them.

## How other Rust compilers do it

| | Node | Operands | Use lists | Large kinds | Handles | Deletion |
|---|---|---|---|---|---|---|
| Cranelift | `InstructionData`, 16 B `Copy` enum | inline up to 3, else a 4 B list into a per-function pool | none; replacement aliases a value | 4 B indices into per-function tables, interned `MemFlags` | `u32` | never freed |
| rustc MIR | `StatementKind` 16 B, `Statement` 40 B | inline, places interned | none; recomputed per pass | boxed | `u32` with a niche | `Nop`, then a sweep |
| naga | `Expression` 40 B | inline 4 B handles | none | `Vec`/`Box` in rare variants | `NonMaxU32` | compaction with a handle map |
| pliron | `Operation`, about 200 B | `Vec` per op | a hash set per value | a hash map per op | slotmap key, 8 B | freed and reused |

- Cranelift and rustc keep the hot node at 16 bytes and push everything else out of line;
  Cranelift's operand pool is the pool of the target design without its use-list links.
- pliron, the one Rust IR found with use lists, keeps them in a hash set per value, and lands at
  the sizes this module had before these steps.
- LLVM added an owner pointer to every `Use` in 2020 (the "waymarking" removal): peak memory
  +1.8 %, compile time −1.1 % on CTMark. The 16-byte `Use` keeps the owner for the same reason.

Sources:
- Cranelift's reasons for aliases instead of use lists: Zulip `#cranelift` › *general*,
  26 Feb 2020,
  <https://bytecodealliance.github.io/zulip-archive/stream/217117-cranelift/topic/general.html>;
  the aegraph post, <https://cfallin.org/blog/2026/04/09/aegraph/>; the aegraph RFC,
  <https://github.com/bytecodealliance/rfcs/blob/main/accepted/cranelift-egraph.md>.
- Cranelift's scheduler prototype that rebuilt user sets:
  <https://github.com/bytecodealliance/wasmtime/issues/6260>.
- MLIR, the cost of use lists against allocation ("Specializing MLIR Data Structures",
  LLVM Dev Meeting 2025: replacing ops 114 ns, reusing storage 7.4 ns, no def-use chain 5.3 ns):
  <https://llvm.org/devmtg/2025-10/slides/technical_talks/fehr_stefanesco.pdf>.
- LLVM's waymarking removal:
  <https://lists.llvm.org/pipermail/llvm-commits/Week-of-Mon-20200413/769683.html>.
- V8 on node size with input and use pointers: <https://v8.dev/blog/leaving-the-sea-of-nodes>.
- libFirm's recomputed and maintained out edges: <https://pp.ipd.kit.edu/firm/Edge_Types.html>.
- Sizes: Cranelift 0.135.11, naga 31.0.1 and la-arena 0.3.1 measured with `size_of`; rustc's
  from its `static_assert_size!` lines; pliron's estimated from its fields.

## Steps

1. **32-bit handles.** `handle!` makes `{ slot: Index }`, plus the module tag in debug builds;
   tables grow through `Index::try_from(len).expect(..)`. Handles hash by their row only, so a
   hash map of handles has the same order in debug and release builds.
2. **Side tables for the large kinds.** `Instruction` keeps a private `Payload`
   (`module/payloads.rs`): flags, casts, compares, fences and catchswitch data inline, and for
   GEPs, aggregate indices, allocas, loads and stores, cmpxchg, atomicrmw, landing pads and calls
   a row of the kind's table in the module's `Payloads`. `Module::instruction` returns an
   `InstructionRef`, the instruction together with those tables, whose accessors
   (`call_properties()`, `gep_properties()`, ...) borrow the row; `data()` assembles an owned
   `InstructionData` for the places that match on all kinds. A row belongs to one instruction
   (`Payload` is not `Clone`); changing an instruction's data writes its row in place when the
   kind stays the same and takes a new row otherwise. A failed edit truncates the tables to
   where they were and puts a saved row back, so it leaves no trace. Attribute lists are not
   interned yet: they sit in the call rows, out of the instruction, and interning them is left
   for a later step.
3. **Intrusive use lists**, in two commits.
   - 3a: the use list of a value is threaded through its operands. `Operand` gains `next` and
     `prev` links, and `Value` keeps the ends and the length (`UseList`) where it had a
     `Vec<OperandId>`. A link is a bare row number (`Index::MAX` for none): the module tag of a
     debug handle is the list's own module. Uses are appended at the tail and unlinked where they
     are, so the order is the one the `Vec` had. `Module::uses(value)` iterates a list (in both
     directions, with an exact length) and replaces `Value::uses()`; `Value::use_count()` and
     `has_no_uses()` read the length. Unlinking a use is O(1), so `set_operands` no longer sweeps
     the old value's whole list. `set_operands`, instruction insertion and instruction rewrites
     roll back with an undo log (each unlinked use with its old neighbors, put back in reverse)
     instead of a copy of every affected list; the other transactions still save the lists they
     touch. Edits that validate before they change anything walk the lists with link checks, so a
     broken list is `IrError::BrokenLink` rather than a shorter walk.
   - 3b: the operand pool: an instruction's operands as a contiguous range of 16-byte `Use`
     records, and a module-level undo log for the remaining transactions.

## Measurements

Release builds, sizes in bytes. sqlite3 is `sqlite3.ll` compiled with `cg_test`: the full run,
and with `--stop-after=isel.llvm2mir.llvm2mir`; peak memory is macOS's peak footprint.

| Step | `Instruction` | `Value` | `Operand` | `Constant` | `ValueId` | sqlite3 peak | full run | to llvm2mir |
|---|---|---|---|---|---|---|---|---|
| before (rusty `f11a2e7c`) | 272 | 160 | 56 | 96 | 16 | 567 MB | 4.67 s | 9.7–11.2 s |
| 1. 32-bit handles | 240 | 144 | 24 | 96 | 4 | 487 MB | 4.64 s | 8.2 s |
| 2. side tables for the large kinds | 80 | 144 | 24 | 96 | 4 | 472 MB | 4.25 s | 7.4 s |
| 3a. intrusive use lists | 80 | 128 | 32 | 96 | 4 | 460 MB | 4.27 s | 8.4 s¹ |

¹ The run that stops after `llvm2mir` prints the MIR of each function, and the printer scans all
values of the module once per function. With `Value` at 128 bytes that scan is slower: padding
`Value` back to 144 bytes takes the run back to 7.4 s with nothing else changed. The full run
does not print and is not affected.
