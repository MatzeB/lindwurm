# Basic-block cycle attribution

Use `scripts/block_cycles.py` when a function has a cycle gap that executed
instruction counts do not explain. It works on linked x86-64 ELF images,
including PIE, with the same workload command and CPU pin as a bench.py
run. Use a quiet timing window, preserve the executable and input files,
and match offset, input, arguments and environment across builds.
Start with `nix develop .#bench` for the binutils-compatible tools. Use the
same perf binary for recording and decoding.

```sh
# Run in the workload's working directory, with absolute paths as needed.
python "$REPO/scripts/block_cycles.py" record --cpu 2 --perf "$PERF" \
  -o old.perf -- /abs/old/program args < input
python "$REPO/scripts/block_cycles.py" record --cpu 2 --perf "$PERF" \
  -o new.perf -- /abs/new/program args < input
python "$REPO/scripts/block_cycles.py" analyze --perf "$PERF" \
  --data old.perf --binary /abs/old/program --function hot_symbol \
  --layout --json old.json
python "$REPO/scripts/block_cycles.py" analyze --perf "$PERF" \
  --data new.perf --binary /abs/new/program --function hot_symbol \
  --layout --json new.json
python "$REPO/scripts/block_cycles.py" diff old.json new.json
```

The recorder validates the CPU against Linux's `cpu_core` PMU mask and
keeps perf's controller off its SMT pair when the launch affinity permits.
It uses `cpu_core/cycles/u` and `-j any,u`. `--period` controls the sampling
interval. Use multiple recordings of each build and vary the period if a
regular loop appears phase-locked to it. A report warns when perf records
loss, the kernel throttles sampling, or the capture has no timed branch
pairs. Increase the period if the kernel throttles. You can also archive
the text and pass it to `analyze --script`:

```sh
"$PERF" script -i old.perf -F pid,tid,period,ip,brstack \
  --show-mmap-events --show-task-events --show-lost-events > old.script
```

The analyzer scopes addresses to one executable and one exact symbol.
It translates runtime addresses through perf's process mmap records and
the ELF executable segments. It splits objdump instructions at direct and
observed taken targets, after transfers (including calls), at address gaps,
and at user-supplied labels. Indirect targets seen in the capture complete
the observed part of the CFG. Loop totals are inclusive over nested cyclic
regions of this recovered graph, so an unobserved indirect edge can change
the loop boundaries.

## Reading the results

- **IP cycles** sum each sample's period into the block containing its IP.
  These are sampled cycle estimates and can skid across instruction and
  block boundaries. The diff ranks by absolute change in this estimate.
- **LBR cycles** sum the cycle field of each newer branch record over its
  interval, from the older branch's target through the newer branch's
  source. The oldest entry cannot provide a complete interval. The tool
  requires both ends in the selected function and a contiguous instruction
  path without an intervening call, return or unconditional jump. A
  complete interval confined to one block goes to that block. An interval
  crossing blocks stays in the fallthrough table once, with its interval
  count and mean. Use the counts and mean together when interpreting a
  change.
- **Taken** counts branch entries seen in the sampled stacks. Cycles and
  branch entries from these stacks have incomplete coverage, and adjacent
  windows can overlap. They cannot be added to the IP estimates or treated
  as exact execution counts. Use DynamoRIO via bench.py for exact executed
  instruction counts and perf stat for elapsed user cycles. Use this tool
  to rank hypotheses and check them with fixed-layout controls.

`--labels FILE` accepts an executable virtual address in hex and one
block label per line. For labels dropped by the linker, a compatible
assembler's local-label-retention option can recover them from the exact
original assembly. Rebase object addresses using the corresponding
function symbol and verify the instruction boundaries match the linked
image. The same text format works for a map made from MIR labels.
Labels annotate reports by default. Use `diff --match-labels` only if the
labels retain their meaning across both builds. Generated numeric labels
can change meaning with block layout.

Otherwise the diff aligns unique normalized instruction streams, then
unique first known DWARF locations when both reports used `--source-lines`.
These are heuristic anchors. Paths and line information must agree to
match on source. A fallthrough comparison requires all its blocks to
align in the same order. Unmatched block totals and the hottest such
blocks stay visible, especially when two compilers split code differently.
Once you verify a changed block by reading both disassemblies, you can
provide its old and new ELF start addresses in hex on a line in a
`diff --pairs FILE` map. These pairs take precedence over automatic
alignment and are marked as manual matches.

The optional layout view shows distances between nearby hot blocks,
sampled taken branches per encoded byte, indirect jump forms and sampled
fanout, and crossings of 64-byte and 32-byte boundaries. The latter is a
candidate placement diagnostic for Intel's decoded-stream buffer. A
boundary crossing alone cannot identify an I-cache or DSB miss, and
indirect jump fanout does not prove the jump reads a table.

Perf's [branch-stack field documentation](https://github.com/torvalds/linux/blob/master/tools/perf/Documentation/perf-script.txt)
describes the timing field and its other metadata.
