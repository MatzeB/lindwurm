# Checking allocated values

Run `target/release/cg_test --check-regalloc input.ll -o /dev/null` to check a
compilation. The option also works in debug builds. To check the local
corpus from a development shell, build the release binary first, then run

```sh
find ~/dev/llparse_bench_ll -maxdepth 1 -name '*.ll' -print0 |
  xargs -0 -n1 -P10 sh -c '
    target/release/cg_test --check-regalloc --asm=full "$1" -o /dev/null ||
      { echo "failed: $1" >&2; exit 1; }
  ' sh
```

Use the same target attributes and relocation options as the original
compilation. For static relocation add `--relocation-model=static`.
A failure identifies the stage and function. For a bad read the report
compares the expected value with what the location can hold, tracing
copies, reloads and a path where a store was missing when available.

## Scope

The driver snapshots the function immediately before allocation. It checks
the result against that snapshot after `x86_allocate_registers` and again
after `hoist_edge_moves`. Keep allocation in the pipeline and avoid
reparsing between these stages. Within a context, operations, edges, blocks
and values have append-only IDs. Deletion never reassigns an ID. Reparsing
creates a different context and loses the original identities.

The [checker](../src/x86/regalloc/check.rs) follows the original register
reads and edge arguments through the allocated MIR, independently of the
allocator's own liveness, spill and register maps. A fact survives a join
only if every incoming path supports it. A new loop iteration invalidates
old copies of redefined values. Equal arguments, identical computations on
sibling edges, committed arbitrary values and rematerializations use facts
from the snapshot. A truncated copy suffices only for reads of the bits it
preserves. The x86 hooks recognize transfers, constants and replacement
operands, including the generated FMA mappings.

The MIR verifier checks register lifetimes and constraints. Both checks
reject illegal overlap with explicit inline assembly clobbers. Value flow
does not prove instruction semantics, condition changes on commutation,
upper-bit assumptions or memory behavior outside spill slots. A legal
register assignment can still read the wrong value, which is why the
extra check runs independently. Its dataflow over live values and slots
is opt-in. See [the Python specification](../python/doc/regalloc_check.md)
for the transfer rules and limits.
