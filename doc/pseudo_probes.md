# Pseudo probes

A sampled profile says how often addresses ran. To optimize with it, the
compiler needs counts of its blocks and calls, and a build with debug
information gets from one to the other by line numbers: lines move with every
edit, several blocks share one, and the optimizer drops or blurs them.
`-fpseudo-probe-for-profiling` numbers the blocks and calls of each function
instead, early in the middle end. The backend writes where the code of each
number went, llvm-profgen turns samples into counts per number, and the next
compilation, which numbers the same way, reads them.

This document says what the backend receives and writes, why probes are data
of blocks and calls and not operations, what becomes of them where code
changes, and how that is checked.

## What LLVM IR carries

- **Block probes** are calls
  `@llvm.pseudoprobe(i64 guid, i64 index, i32 attributes, i64 factor)`. The
  GUID is that of the function the block was written in. Its `!dbg` location
  says through which calls that function was inlined here (`inlinedAt`).
- **Call probes** are in the discriminator of the call's `!dbg` location: the
  low three bits set and others beside them. The index, the kind (direct or
  indirect call) and the attributes are packed above, in the layout of LLVM's
  `PseudoProbeDwarfDiscriminator`. The GUID is computed from the linkage name
  of the location's subprogram. The same index names the call in the inline
  stacks of what was inlined there.
- **`!llvm.pseudo_probe_desc`** lists the functions: GUID, a checksum of the
  control flow when the numbers were given, name. With ThinLTO some functions
  of a module have probes and others do not, and descriptors may be missing
  for imported ones; nothing here looks one up.

The GUID of a name is the first eight bytes of its MD5, little endian.
Suffixes that later passes append are taken off first: `.cleanup`,
`.destroy` and `.resume` of the coroutine passes, then `.llvm.<hash>` of a
local function that ThinLTO promoted. LLVM 23 does that, and the numbers
must agree between the compilers that write and read a profile.

**The distribution factor is not carried.** The middle end splits it among
copies of a block, but llc writes it nowhere: the directive has no field for
it. llvm-profgen adds up what it counts at all copies of a probe instead.

## What the assembly has

    .pseudoprobe GUID INDEX KIND ATTRIBUTES [@ CALLER-GUID:CALL-INDEX]... FUNCTION

Kind 0 is a block, 1 an indirect and 2 a direct call; the inline stack starts
with the function the code is in. The directive emits no instruction. A
block's probes stand at its start and a call's directly before the call,
since llvm-profgen finds the call by its address.

The descriptors go to `.pseudo_probe_desc`, with function sections one
section per function, in a COMDAT group named after it and its checksum, so
that the linker keeps one of each. The checksum is in the name since LLVM 23:
an inline function can have different control flow in two objects, by its
macros for example, and both descriptors are needed then. An object of an
older LLVM has the name alone, which at worst keeps a descriptor twice.

## Probes are data

LLVM models a block probe as an instruction (`PSEUDO_PROBE`) with side
effects. Then each analysis has to look past it, or it changes the code:
blocks are not empty, instruction counts grow, memory accesses get an order.
Here

- a block probe is an entry of `pseudo_probes` in the block's
  `MIBlockProperties`, and
- a call probe is the field `pseudo_probe` in the properties of the call or
  tail jump. It takes no part in comparisons, so two calls that differ in
  nothing else are equal to every pass.

There is no operation, no state and no pass that skips probes. **Probes do
not change code**: the assembly of a module without its probe lines and
descriptors is, byte for byte, that of the module with the probe calls taken
out. Code that does not have probes costs nothing: the fields stay empty.

`detach_pseudo_probes()` (`isel/pseudo_probes.py`) runs in the pipeline's
first stage, before the stack protector and strength reduction, and erases
the intrinsic's calls. What they said is kept by LLVM block and handed to
`llvm2mir`, which puts it on the blocks it makes and reads the call probes
from the locations. A capture of the LLVM IR after that stage no longer has
block probes; one of MIR has all.

MIR text has both in the directive's spelling (doc/mir_syntax.md).

## Where code changes

All decisions are in `mir/pseudo_probe.py`.

| Change | Probes |
|---|---|
| A block is joined to the one in front, or copied into it | appended, `append_block_probes()` |
| A block is copied as a block of its own | copied with its properties |
| A block is split | stay at its start, which runs as often as before |
| A block is removed | go with it |
| An empty block is forwarded | go to the block behind if nothing else leads there, else to the one in front if it leads nowhere else, else they are dropped |
| Two blocks, or the ends of two, become one | those both have stay, the others are dropped, `merge_block_probes()` |
| Two calls become one | the same, `merge_call_probes()` |
| A call is copied | copied with its properties |
| A memory intrinsic becomes a library call | the call has the intrinsic's, as the middle end may have made that of a call |
| A call becomes other instructions | dropped: no call is left to find |

**Copies in one block stay.** After unrolling, a block has the probe of the
loop's body several times. llvm-profgen counts the runs of the block for
each, which makes the sum right.

**Merged code.** One copy of the code now runs whenever one of two blocks
would have. A probe only one of them had would count the runs of both, and a
wrong count is worse than none: where a count is missing, the profile
inference (`SampleProfileInference`) completes it from the blocks around. A
probe that both had, as copies of a return block do, counts right. If a
whole block is the end of another, that other one gives up the probes it has
in common, as its runs are now counted in the shared block.

llc loses the same probes. Its probes are instructions, so a common tail
ends at one, and only the instructions behind it are shared. But the block
left in front then holds nothing except its probe, counts as empty
(`IsEmptyBlock()` of `BranchFolding.cpp` skips probes), and is removed with
it. Two equal blocks with different probes become one without any, and a
block that is as a whole the end of another loses its own. Only a probe with
instructions of its own behind it, in front of the tail, stays, as here.

The differences are in what else is merged and in the details:

- llc shares a tail wherever that saves code; here the blocks that get a
  jump have to run rarely, or, on AArch64, share a call in one loop
  (doc/block_merging.md).
- Where a whole block is the end of another and both have the same probe, we
  keep it in the shared block, which counts both. llc keeps it in the block
  in front, which misses the runs of the other.
- Up to LLVM 23, llc merges blocks and calls that differ only in their
  inline stack and then writes the probe with a call index of 0 or without
  the stack; we drop such a probe. LLVM 24 ends the tail there.

Keeping all copies apart costs code even for cold calls. A selective
rule could protect blocks with different probes where both copies are
hot. SimplifyCFG may already have merged the calls, so only counts
surviving to the backend can benefit. Measure the rebuilt program after
training with the rule (doc/benchmark_log.md, "Earlier probe and register
trials").

**Conditional tail calls.** `je callee` is the jump of one block and the tail
call of another that held nothing else. Its address stands for both, and
each way to count it is wrong: llvm-profgen would count a call probe there
for every run of the `je`, taken or not. The call's probe and those of the
removed block are dropped, as in llc, and their count is inferred from the
neighbours: the block in front runs as often as the two behind it together.

**Blocks without code.** Emission writes no probes of a block that holds no
instruction: at the same address they would count the next block.

## Verification and checks

The MIR verifier checks that blocks have block probes with an index and
calls have call probes, and that the exit block, which has no code, has none.

`scripts/probe_check.py FILE.ll...` compiles each input with its probes and
with the intrinsic's calls taken out and compares the code. With
`--llvm-bin DIR` it compares the descriptors and the set of probes with
those of llc; `-v` names the differences. Call probes and inline stacks need
locations, so inputs have to be compiled with at least `-gmlt`.

Run it after a change to a pass that adds, joins, copies or removes blocks.

To compare profiles of two compilers' binaries, sample taken branches and
not cycles (`perf record -b -e ex_ret_brn_tkn:u` on Zen): with cycles, code
with few branches is seen more often than it runs, which differs between two
binaries of the same program. Use several periods, and profile one binary
twice to know what the sampling alone makes of it.

## Limits

- ELF only, like the rest of the emission.

## Tests

- `test/x86/emit/pseudo_probes_asm.mi`: each kind in the assembly, copied,
  merged and forwarded blocks, conditional tail calls;
  `cg.pseudo_probes.t` runs the check and covers function sections.
- `test/x86/frame_layout/merge_probes.mi`: merged blocks and calls.
- `test/unit/test_pseudo_probes.py`: text, discriminators, GUIDs, joining and
  merging, the verifier.
