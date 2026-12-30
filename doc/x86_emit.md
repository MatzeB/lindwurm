# x86 assembly emission

The x86 emitter writes GNU-style AT&T assembly for either ELF or Mach-O. The
object format is a presentation choice: instruction selection, scheduling,
register allocation, and frame layout are shared.

Inline assembly and names can carry bytes outside UTF-8. The emitter retains
them as surrogate escapes while formatting text, and the driver writes the
original bytes when it encodes the assembly.

`cg_test.py` normally derives the format from the LLVM module target triple.
Apple Darwin and macOS triples select Mach-O; an empty or unrecognized triple
keeps the historical ELF default. `--object-format=elf` and
`--object-format=macho` override this choice, which is useful for triple-less
hand-written IR.

The generic triple helper also recognizes COFF targets. The x86 emitter rejects
COFF explicitly until its directives, symbol decoration, and relocations are
implemented.

What ELF and Mach-O assembly spell differently around the instructions
(sections, symbols, data, the module footer) is the same for every target
and lives in `asm_emit/` (doc/asm_emit.md). x86 adds the `0x90` fill of a
function's alignment padding, the `@PLT` of calls on ELF, and its
exception tables, whose section and encodings `LSDA_FORMATS` of
x86/emit.py holds per format. The emission walk itself is
object-format-neutral. For example, Mach-O output assembles with

```bash
cg_test.py input.ll -o output.s
clang --target=x86_64-apple-macos11 -c output.s -o output.o
```

`x86_emit_function()` and `cg_function()` include the format's footer by
default, so a standalone function assembles alone (doc/asm_emit.md, "Module
footer"); module writers pass `footer=False` and emit the footer once
after all functions and globals, as the command-line compiler does.

On Apple Silicon, `llpc` defaults clang to an x86-64 Apple target because the
backend is x86-64-only. An explicit option such as
`--target=x86_64-apple-macos11` overrides that default. The resulting LLVM
target triple makes `cg_test.py` emit Mach-O syntax, and clang's integrated
assembler produces the Mach-O object file.

## Naked functions

A naked function transfers directly from LLVM to generic MIR, then emits its
body without ABI materialization, a stack frame, register allocation, or
CFI. The LLVM input must have one block of inline asm calls ending in
`unreachable` or `ret`. The backend rejects IR uses of formal arguments
and inline asm operands that need register allocation or memory setup.
Assembly can name the incoming ABI registers directly and can use
integer immediate template operands. The body's state chain orders its
asm statements. `unreachable` emits no instruction. `ret` emits a bare
`retq`, with a move for an integer or null-pointer constant result.

The normal symbol, linkage, alignment and size directives apply. On ELF
the emitter honors the naked function's explicit section and COMDAT,
including linker anchors whose only IR instruction is `unreachable`.

## Function alignment

A function starts at `.p2align` of the alignment `function_alignment()`
(asm_emit/format.py) computes from its LLVM header: its preferred
alignment, `prefalign(N)`, or else the policy's `function_alignment` (16 bytes, as llc's
`X86TargetLowering` prefers, none in a function optimized for size), raised
to its minimum `align N`. That is LLVM's
`MachineFunction::getPreferredAlignment()`, and so an explicit preference
wins over `optsize`, and `prefalign(1)` asks for no padding at all. Clang 23
writes `align N prefalign(N)` for a function declared aligned (snappy's
`DecompressAllTags` is `align 32 prefalign(32)`), and `prefalign(N)` alone
for `-fpreferred-function-alignment`.

llc writes the same `.p2align` for an assembler other than its own. With its
integrated assembler it writes `.p2align` of the minimum and, when the
preferred alignment is larger, `.prefalign`, which pads only as far as the
function's size calls for: to the smaller of the preferred alignment and
the size rounded up to a power of two. GNU as and clang before 23 do not
know `.prefalign`, and we do not know encoded sizes, so a small function
gets more padding here than in llc's object files.

With a profile, a small function entered very often gets more.
`llvm2mir` marks a function `hot_entry` when its `function_entry_count`
reaches the hot count of the module's `ProfileSummary` (the smallest count
among those making up 99% of all counted executions, as LLVM's
`ProfileSummaryInfo::isHotCount()` decides). Last before emission,
`x86_align_hot_entry()` (`x86/entry_alignment.py`) counts the instructions
emission will write from the entry to the end of the last block that runs
on at least half of the entries: at most 8 raise the preferred alignment to
32 bytes, at most 16 to 64, at about four bytes each as for small loops
(doc/block_layout.md, "Loop alignment"). Such code then never crosses a
64-byte line. On Intel's recent cores each fetch block that straddles one
costs a cycle: Shootout's `Ack` runs 11 instructions per call, and where
its entry sat 48 bytes into a line, the block after its recursive call
straddled the next one and the program ran a fifth slower, 1.70G cycles
instead of 1.40G; at 52 bytes, the return target on the line start, and at
a 64-byte boundary it ran in 1.40G, and at 56 bytes, the entry block
straddling instead, in 1.67G (`doc/benchmark_log.md`). Nothing executes
the padding in front of a function, so a misjudged size costs only code
size. A preferred alignment from the front end stays, and a function
optimized for size gets none, nor does one that the profile calls cold as a
whole (doc/cold_code.md).

Not done: the same straddle can split a hot block after a call in any
function, where the return lands. llc escapes it in `Ack` only because its
return target happens to fall on a line start. Keeping such a block within
a line would take byte sizes at layout, or padding executed on the way
into the call; there is no rule for it yet.

## Conditional branch direction

Fall-through elimination takes priority: when either successor follows,
`_emit_conditional()` chooses the condition that branches to the other one.
When neither follows, the terminator's explicit successor probabilities
choose which successor the conditional branch reaches directly. If the
original not-taken edge is hotter, emission negates the condition and swaps
the targets. Only the colder path then executes the unconditional jump.
This helps multi-exit loop latches that cannot all sit next to their headers.
Equal or absent probabilities keep the original direction. Fixed conditionals
retain their instruction and direction.

Negation uses the full `CCODE`, including the floating-point parity bit,
before expanding it to hardware conditions. Successor probabilities and MIR
edges keep their original meaning; this is only an emission choice after
block layout has finished its rotations.

## Global data

`asm_emit/data.py` writes the global variables, alike for every target
(doc/asm_emit.md, "Global data"). x86 adds nothing there: pointer
authentication, which the data writer does not support, is not x86's.

## Function sections in a comdat

A function in a comdat goes into its section group, `.text.<name>` with the
`axG` flags, beside the data of the comdat, so that the linker keeps one
copy of an inline function that several objects define. Its jump tables
(`.rodata.<name>`) and exception table (`.gcc_except_table.<name>`) go into
the group too: they refer to labels in its code, and a table outside the
group of a discarded copy would refer to a discarded section. Mach-O keeps
`.weak_definition` alone.

## Jump tables

For PIC, the x86 backend emits signed 32-bit offsets relative to the table's
base. A table address is a `ConstantAddress` referring to an `MIJumpTable`
object with `RIPREL` relocation, printed as `jt(0)@RIPREL` in MIR. Numbering is
assigned from block ownership at emission. Labels include the function name, function number and table number (for example,
`.LJTI0_0_dispatch`). The full private label is quoted when necessary, preserving
punctuation without lossy name sanitization.

Dispatch materializes the base with RIP-relative `lea`, loads an entry using
`movslq (base,index,4)`, adds the base and executes `jmp *target`. Entries use
`.long destination-table_base`, resolving each outgoing slot to its final block
label after critical-edge splitting and forwarding. Tables are four-byte
aligned in ELF `.rodata` or Mach-O `__TEXT,__const`, after the function's size
boundary. Every indirect successor gets a label, even if it follows the branch
in layout; indirect branches never fall through.

With static ELF relocation, the dispatch is
`jmpq *table(,%index,8)` and the table is eight-byte aligned with
`.quad destination` entries. The memory jump consumes the table-read state.
Its address references the same block-owned table as the PIC sequence,
using the absolute displacement printed as `jt(0)`. The emitter chooses
the entry encoding from the dispatch terminator, so a MIR capture retains
the encoding. Both modes use the small code model. PIC requires table
bases within RIP-relative reach and static requires the table in the
low signed-displacement address range.

## Debug information

A module with compile units (`!llvm.dbg.cu`) gets DWARF from the
target-neutral `debuginfo/` package (doc/debug_info.md), through
`X86DebugTarget` in `x86/debug_info.py`. `x86_emit_function()` writes a
`.Lfunc_beginN` label, the `.file` directives the line table needs so far
and one `.loc` at the entry of a function with a subprogram, and records
its labels and section; the module writer then writes the debug sections
after the globals. ELF only: on Mach-O the driver writes no debug
information yet.

## Conditional tail jumps

A branch to a block that holds only a direct tail jump names the callee:
`je handler` instead of `jne .L; jmp handler`. `conditional_tails()`
(`x86/conditional_tails.py`) finds the blocks; the emitter writes the symbol
where it would write their label and leaves them out once nothing else needs
them.

**Where it helps.** The saved instruction is the small part. A `jmp` behind a
branch that is not taken is a second taken branch on the way to the callee,
with an entry of its own in the branch target buffer. In an interpreter with
many handlers and unpredictable successors that entry is mostly missing: the
decoder finds the jump and restarts the fetch, right after the misprediction
that already emptied the front end. The number of mispredictions stays the
same, each one costs less. Where everything is predicted and fits the buffers
and the op cache, the two forms take the same time.

**When.** At every optimization level and whatever the branch probabilities:
the direct form never takes more branches on any path. `jcc symbol` always
has a four-byte displacement, though, so in a function optimized for size a
tail jump that several branches share keeps its block. A condition that tests
two flags (unequal or unordered) becomes two such branches.

**Why at emission.** MIR keeps the block and its two-way branch. Passes up to
block layout move, merge and duplicate tail jumps as blocks, and a branch that
leaves the function on one side would be a new kind of terminator for all of
them. What makes the rewrite valid is a fact about the final code: no epilogue,
`vzeroupper` or zeroed register in front of the jump. For the same reason the
unwind rows cannot differ between the block and the branch; `cfi_rows()` reads
the same list of blocks as the emitter. Layout still places the blocks as if
they had code, and a line run counts its blocks without them.

A block stays for a jump table, the normal edge of an invoke, an inline
assembly's label or `blockaddress`; the branches to it name the callee all the
same. On COFF nothing changes, as Windows unwinding recognizes an epilogue by
its instructions.

**LLVM** does this in branch folding (`canMakeTailCallConditional()`), not for
conditions with two flags. It also misses the dispatch of an interpreter that
compares an argument with a handler and passes it on: the block of the equal
case sets that argument to the handler's address, so it holds more than the
jump. We never replace the argument by the constant.
