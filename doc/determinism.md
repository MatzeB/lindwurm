# Deterministic output

The same input and options must give the same output: the same assembly,
the same printed IR and MIR, the same names, the same decisions. Nothing a
pass does may depend on where Python put an object in memory or on the
string hash seed.

## Where order comes from

Python dictionaries keep insertion order, so a dictionary filled in a
deterministic order iterates deterministically, whatever its keys. Sets do
not: a set iterates in the order of its hash table, that is by hash value.

- **Identity hashes.** `Block`, `Operation`, `Value`, `OperationName`, LLVM
  IR values, blocks, functions and most of our other classes hash by
  identity (AGENTS.md, "Op identity"), and an identity hash is the object's
  address. Addresses change from run to run: address space randomization
  moves the arenas, and any other allocation shifts the objects after it.
  A set of such objects therefore iterates in another order on every run,
  and so does what set operations return (`a | b`, `a - b`, `a & b`,
  `dict.keys() & other`).
- **String hashes.** `PYTHONHASHSEED` is random by default, so a set of
  strings, or of enum members (which hash by name), iterates in another
  order on every run too.
- **Addresses directly.** Sorting by `id()` or `hash()` orders by address.
  Lint already rejects a raw `id()` (scripts/check_identity.py).

Integers, and tuples of them, hash by value; a set of them iterates in the
same order on every run, though not in sorted order.

## The rule

Iterating a set of identity-hashed objects, strings or enum members is fine
where the order cannot be seen: membership tests, `all()`/`any()`, sums,
building another set, and updates whose result is the same in every order.
Where the order can reach anything else (output, names, numbering, ranks,
tie-breaking, which candidate is found first, the order in which a worklist
runs, operations are created or list entries are appended), take it from a
deterministic source instead:

- walk the sequence the set was made from and test membership, for
  example the function's blocks in function order:
  `[b for b in function.basic_blocks if b in loop.blocks]`;
- keep the collection as an insertion-ordered dictionary
  (`dict.fromkeys(items)`, `dict[K, None]`) when it is built in a
  deterministic order;
- sort by a key that does not depend on addresses: a block's index, a
  position, a number, a name.

A worklist that converges to the same fixpoint in every order may run in
set order; one where the first match wins may not.

The bug that started this: strength reduction ranks the terms of its
expressions in the order in which it first describes them
(`LoopRecurrences.rank()`), and `_exit_count_computable()` described the
operands of the loop's exit tests while walking the loop's set of blocks.
With several exiting blocks the terms of a sum came out in a different
order from run to run, and the expander emits them in that order.

## Finding what depends on it

`LLPARSE_HASH_SEED=<n>` makes every identity hash of the repository's
classes a seeded mix of the address (`llvm_ir/identity.py`), so each seed
iterates every set of our objects in another order; `PYTHONHASHSEED=<n>`
does the same for strings. An entry point imports `llvm_ir.identity` before
any other module of ours, and the module patches `builtins.__build_class__`
so that each class defined afterwards gets the perturbed hash when it hashes
by identity; it also wraps `dataclasses.dataclass`, which takes the hash
back before deciding the class's own, so value-equal and frozen dataclasses
keep theirs. Code that hashes an object by identity explicitly calls
`identity_hash()`.

`scripts/determinism_check.py` compiles each input once with neither seed
(`PYTHONHASHSEED=0`) and once per seed with both set, and reports each input
whose assembly, exit status or error differs from the first; it takes every
`.ll` of test/ by default, and a sample of a corpus with `--sample K
--corpus DIR`. Options after `--` go to cg_test.py, for example
`-- --stop-after x86.strength_reduction.x86_strength_reduce` to compare the
IR after a pass, or `-d llvm_transform.strength_reduction` to compare
strength reduction's plans too. `-j N` checks N inputs at a time.
test/determinism/ checks the original case this way.

What the perturbation does not reach:
- classes defined before `llvm_ir.identity` is imported, and those of the
  standard library (functions, bound methods, `object()` sentinels);
- code that orders by `id()` (lint rejects it unless reviewed);
- dependence on the order in which objects were created or freed, other
  than through hashes.

A set of objects whose order the perturbation changes but whose iteration
never reaches the output passes the check; the check finds only what its
inputs exercise, so a review still reads the sets a change iterates.
