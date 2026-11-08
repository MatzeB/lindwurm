# Test suite performance

What makes `scripts/test.sh` slow or fast, what was done about it, and what
is left. The numbers are the suite's own run times, not measurements of the
compiler; those go into `doc/benchmark_log.md`.

## Where the time goes

`scripts/test.sh` runs pytest with xdist over three kinds of tests:

- **`.t` files** (prysk): each command is a new process, and each
  `cg_test.py` or `llpc` among them imports the whole backend first. A
  loop over passes or inputs pays that once per iteration: `cg.stop_after.t`
  compiles some twenty times.
- **`.mi` single-pass tests**: run in-process by `conftest.py`'s `MITest`,
  so they share one import per worker.
- **Python tests**: several build compiled libraries in module-scoped
  fixtures, with our backend and with clang, and run cases against them.

Every worker imports the backend once and collects the whole suite before it
starts.

## What was done

- **Grouping that groups.** `conftest.py` marks each module's tests with an
  `xdist_group`, so that one worker builds a module's fixtures once. Its
  hook ran after xdist's own, which reads the marks into the node ids, so
  nothing was grouped and fixtures such as the 16 s multiply library were
  built on every worker that got a test of theirs. The hook runs first now
  (`tryfirst`).
- **A cheaper instruction table.** `x86/gen/instructions.py` defined
  10,469 properties dataclasses, and `@dataclass` builds each class's
  methods with `exec` on every import, `.pyc` or not: 3.6 s of a 4.1 s
  import of `cg_test`. The classes have 80 distinct field lists; each is one
  dataclass now and an instruction's class an empty subclass of it
  (`make_instruction_defs.py`), so the import takes 0.25 s.
- **Sweeps in-process.** `test/unit/test_print_roundtrip.py` parses and
  prints every test module itself instead of starting `llvm_parse.parser` twice
  per module: 3 s instead of 46 s, the longest test of the suite then.
- **Cheaper verification.** Every compile verifies after each pass, and two
  helpers cost more than the checks: the `@contextmanager` generator that
  `ir/verify.py` entered for every operation, operand and result (now a
  small class), and `isinstance()` with runtime-checkable protocols, which
  looks members up statically on each call (`mir/protocols.py` decides
  once per type).
- **Long inputs split.** `test_mir_roundtrip.py` checks each input in up to
  four tests, each with every fourth function, so that the largest inputs
  no longer take half a minute on one worker.
- **Longest first.** xdist hands groups out by their number of tests, which
  put the long `.t` files, one test each, last. `conftest.py` keeps each
  group's seconds in the pytest cache (`llparse/group_durations`) and the
  next run orders the groups by them, longest first, which xdist keeps with
  `--no-loadscope-reorder`. Without the cache the order is the old one.

## Measurements

On a 32-core machine at `-n 16`, with other jobs running at times, which
moves the wall time by up to ten seconds. The sum of test durations is the
sum of setup, call and teardown that `--durations=0` reports; the wall
time cannot be below it divided by the workers.

| State | Wall time | Sum of durations |
|---|---|---|
| Before (884ac641) | 203 s | 2373 s |
| Grouping fixed | 135 s | 1196 s |
| Instruction table | 62 s | 666 s |
| Verification | 52–60 s | 501 s |
| Roundtrip split, longest first | 36 s | 538 s |

The split adds some setup per test; the order needs one earlier run to
fill the cache: without it the run takes 45 s.

## What is left

- **Import per process.** `import cg_test` takes 0.6 s, 0.25 s of it the
  instruction table; the `.t` files start `cg_test.py` 222 times. Building
  the opcodes on first use would save most of the table, but `x86/parse.py`
  reads the whole module for its name map, and `None` marks an unsupported
  instruction.
- **The MIR scanner** reads a character at a time in Python: about 1 µs a
  token, more than half of parsing a dump, and the roundtrip test parses one
  after every pass of every function.
- **Collection** takes 2 s per worker.
