# The register allocation fuzzer

The verifier checks register lifetimes and constraints, and
`--check-regalloc` value flow (doc/regalloc_check.md), but both share the
compiler's model of each instruction: a clobber the model leaves out is a
clobber neither sees. A benchmark suite reaches the allocator's rare paths
only by chance. `scripts/regalloc_fuzz.py` makes functions that take those
paths, compiles them with the check, and compares what they compute with
llc's code.

    python scripts/regalloc_fuzz.py --cases 200 --jobs 8

Run it after a change to register allocation, to the edges and joins it
reconciles, or to inline assembly; a few hundred cases per generator take
some minutes.

## A case

A case is a module with one function, `i64 @f` of six `i64` arguments,
which returns a hash of everything it computed, so that every value is live
to the end. The functions it calls are defined in a runtime that llc
compiles, together with a `main` that calls `@f` with four fixed sets of
arguments and prints the results. Every loop counts down, so every case
ends.

We compile the module with `--check-regalloc`, llc with `-O2`; each is
linked with the runtime and run. The function carries `target-cpu` and
`tune-cpu` attributes, haswell and znver4 unless `--cpu` and `--tune` say
otherwise, so both compilers target the same CPU and the machine has to run
its code.

## The generators

- **asm**: inline assembly with fixed, tied, early-clobber and plain
  results and inputs, including `r|m` alongside ties and clobbers.
  Each statement writes a pattern
  into every clobber and early-clobber result, sums its inputs into R11 and
  writes each result as a constant plus that sum, so an input or a value
  live across it in a register the assembly overwrites gives a wrong sum.
  Calls before it put values in RAX.
  Indexed loads feed memory-capable inputs. Volatility, another read
  or an intervening write can keep a load separate. Some templates
  overwrite the source through a pointer before reading the input.
  A final pair of values can cross a clobber of all available general
  registers into a tied input and an untied memory-capable input.
- **joins**: a loop whose body is a DAG of blocks with branches and
  switches. Every edge exchanges values of the same type, so joins and the
  back edge need parallel copies, many of them cycles, over critical edges;
  values of up to 30 slots of mixed widths and both register files live
  through it.
- **cfg**: blocks that branch to any block but the entry, so loops are
  often irreducible and entered in several places, some through switches
  with repeated targets. Every block joins all values and counts down fuel;
  dead blocks, which no path reaches, branch into live ones.
- **calls**: nested loops and diamonds, some with an empty arm, in which
  every other statement is a call, one with stack arguments among them, and
  both register files hold values across them. Shifts and divisions take
  fixed registers.

The arithmetic between the shapes is common to all generators: integer
operations of every width, divisions by odd values, masked shifts,
floating-point operations, and conversions between all of them. A float
becomes an integer through its bits, with NaN replaced by zero: which
operand's payload a NaN keeps depends on the order of a commuted operation.

## Results

- **llc rejects**: llc fails to compile the module, or its program fails.
  Such a case says nothing about us and is counted apart.
- **Refusals**: a compile of ours that ends in a `ValueError`, a
  `NotImplementedError` or a message that says TODO or unsupported, as in
  doc/abi_fuzz.md.
- **Errors**: any other failure to compile, the check's and the verifier's
  included; a result that differs from llc's; a crash or a hang of our
  program.

The exit status is 1 if there was an error. A case follows from the
generator, `--seed`, its number and the CPUs, so `--generator G --seed S
--case N`, which the report prints for each error, repeats it. The module
of a failed case, our assembly and the log go into `--keep DIR` (the system
temporary directory's `regalloc_fuzz` by default); `--emit-only` writes the
modules without compiling. A change to a generator changes what a number
means, so a reduced case, not its number, belongs into a test.

`--compiler COMMAND` compiles with another build, as `COMMAND INPUT.ll -o
OUT.s`; add `--check-regalloc` to the command if that build has it.

`test/unit/test_regalloc_fuzz.py` runs a few fixed cases of each generator.

## What it does not cover

- Memory other than the stack: no loads or stores of the program's own.
- Vectors wider than a scalar, x87 values and selects.
- Unwinding, `setjmp` and `callbr`.
- Calling conventions: doc/abi_fuzz.md has them.
