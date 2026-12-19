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
- **One operand pool with intrusive use lists.** Operands live in a shared pool of `Use`
  records `{ value, next, prev, owner, position }`, and the uses of a value are threaded through
  the pool, as LLVM's `Use` with `Prev`/`Next`. The target was 16 bytes without the position,
  each owner holding a contiguous range; see the decisions below for why handles stay stable
  instead.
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
- **Operand handles stay stable.** The target's 16-byte `Use` keeps no position: it derives
  one from a contiguous range per owner. A range has to move when its owner grows (a PHI gains
  an incoming) or loses an operand in the middle (a switch case), and moving it gives the
  operands new handles. Passes hold operand handles across such edits, as Python holds the
  operand objects, and `rewrite_instruction` promises that slots survive by position. So a
  `Use` keeps its position and its handle (20 bytes), and only the list of an instruction's
  handles is a range of a pool, which may move without changing a handle. Ranges of `Use`
  records stay an option if the numbers justify the change of identity.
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
   - 3b-1: operands are stored as 20-byte `Use` records (`module/use_pool.rs`): the value, the
     two links, the owner packed into 32 bits (a 3-bit kind and a 29-bit row; a row that does
     not fit panics instead of wrapping) and the position in the owner. A retired operand is a
     sentinel owner, not an `Option`. `Module::operand()` and `Module::operands()` return
     `Operand` by value, a view assembled from the record.
   - 3b-2: an instruction's list of operand handles is a range of a per-module pool
     (`Payloads::operand_lists`) instead of a `Vec`. A list that changes is written anew at the
     end of the pool, so a range taken before an edit still reads the list it read then; a list
     that ends the pool grows in place, unless it started before the last `Payloads::marks`, so
     that a failed edit can truncate the pool without leaving a list that reaches past its end.
     The old copies stay unused until the module is dropped, as erased instructions do.
   - Next: a module-level undo log for the transactions that still save use lists.
4. **Constants in a table of their own.** A `Value` had room for a 96-byte `Constant`, which only
   literals and constant expressions have. It now keeps a row of `Module::constants`, and
   `Module::value` returns a `ValueRef`, the value together with that table, whose `constant()`
   borrows the row. A row belongs to one value; an erased value's row is emptied and stays unused.
   A failed edit drops the values it added through `truncate_values`, which drops their constants
   with them. The position of an argument in its `ValueKind` is 32 bits wide.
5. **Small integers inline.** An `IntegerValue` (`integer_value.rs`) is an `i64`, or a boxed
   `BigInt` for a number that does not fit one; each number has one representation, so equality
   and hashing compare it directly. Strings and symbol lists of metadata are boxed slices.
   `MetadataValue` is 24 bytes, `Constant` 64, as the bounds of a GEP's `inrange` are integers.
6. **Instruction metadata in a pool.** Each instruction owns an ordered range of attachments in
   `Payloads`. The two 32-bit indices bring `Instruction` from 64 to 48 bytes. Replacing a list
   appends a new range. A failed edit restores the old range and truncates the pool. Clones
   have separate ranges so editing a reference in one leaves the other intact.
7. **Shared call attributes.** After type binding the parser interns the ordered return, argument,
   call and group lists together, then drops the temporary pool. Group references retain their
   identity. Edits copy a shared bundle on first write. `CallProperties` is 88 bytes, down
   from 176, plus a 96-byte record and reference counts for each distinct bundle.

## Measurements

Release builds, sizes in bytes. sqlite3 is `sqlite3.ll` compiled with `cg_test`: the full run,
and with `--stop-after=isel.llvm2mir.llvm2mir`; peak memory is macOS's peak footprint.

| Step | `Instruction` | `Value` | `Operand` | `Constant` | `ValueId` | sqlite3 peak | full run | to llvm2mir |
|---|---|---|---|---|---|---|---|---|
| before (rusty `f11a2e7c`) | 272 | 160 | 56 | 96 | 16 | 567 MB | 4.67 s | 9.7–11.2 s |
| 1. 32-bit handles | 240 | 144 | 24 | 96 | 4 | 487 MB | 4.64 s | 8.2 s |
| 2. side tables for the large kinds | 80 | 144 | 24 | 96 | 4 | 472 MB | 4.25 s | 7.4 s |
| 3a. intrusive use lists | 80 | 128 | 32 | 96 | 4 | 460 MB | 4.27 s | 8.4 s¹ |
| 3b-1. 20-byte `Use` records | 80 | 128 | 20² | 96 | 4 | 457 MB | 4.28 s | 8.2 s¹ |
| 3b-2. operand lists in a pool | 64 | 128 | 20² | 96 | 4 | 452 MB | 4.31 s | 8.2 s¹ |

From step 4 on, peak footprint of sqlite3 without and with debug information, of the parse alone and
of the full run (the median of nine runs, which differ by up to 8 MB), and the instructions the full
run executes. Other work between the two tables
lowered the peak.

| Step | `Instruction` | `Value` | `MetadataValue` | parse peak | full run peak | full run |
|---|---|---|---|---|---|---|
| before (rusty `5ca34ced`) | 64 | 128 | 32 | 72 / 187 MB | 238 / 319 MB | 76.0 / 82.2 G |
| 4. constants in a table | 64 | 32 | 32 | 63 / 164 MB | 227 / 292 MB | 76.0 / 82.2 G |
| 5. small integers inline | 64 | 32 | 24 | 61 / 153 MB | 224 / 280 MB | 76.0 / 82.0 G |

² From 3b-1 the column is the stored `Use`; `Operand` is a 24-byte view returned by value.

¹ The run that stops after `llvm2mir` prints the MIR of each function, and the printer scans all
values of the module once per function. With `Value` at 128 bytes that scan is slower: padding
`Value` back to 144 bytes takes the run back to 7.4 s with nothing else changed. The full run
does not print and is not affected. Since the data printer keeps its naming of the module between
functions (after 3b-2), the run takes 1.5 s.

## What a parsed module holds

`parse_module` of sqlite3 (107,763 instructions), without and with debug information. Nearly all
allocations of the parse used to be temporary; since the reader and the builder keep their short
lists on the stack and borrow from the text, a good part of what remains stays in the module.

| | no debug information | debug information |
|---|---|---|
| allocations, before and after | 3.74 M, 0.44 M | 7.34 M, 0.82 M |
| blocks live after the parse | 143 k | 498 k |
| values; constants and metadata values among them | 101,778; 4,086 | 245,232; 147,540 |
| operands | 242,472 | 422,582 |
| metadata nodes; the values in them; integers among those | 2,407; 8,119; 0 | 156,429; 565,704; 311,629 |
| instruction metadata attachments; distinct kinds | 28,746; 10 | 130,206; 12 |
| non-empty attribute lists of calls; distinct ones | 16,450; 98 | 16,450; 98 |
| calls; distinct lists of argument attributes | 7,049; 293 | 7,049; 293 |

The kind name of every attachment is a heap block of its own. All but 4 of the metadata integers fit
an `i64`, and take none.
