# The ABI fuzzer

A caller and a callee meet only at the calling convention. If both are
compiled by us and share an error, the program works; if one side relies on
something the other does not do, neither the MIR verifier nor a benchmark
suite built by one compiler sees it. `scripts/abi_fuzz.py` links our code
with llc's and compares.

    python scripts/abi_fuzz.py --cases 200 --jobs 8 --cpu haswell

## A case

A case is one function of a random signature, in two modules. The caller
fills every lane of every argument with a pattern of its own and calls; the
callee compares what arrives, lane by lane, and returns another pattern,
which the caller compares. Each reports a difference by argument and lane.
The callee also checks that the stack is aligned to 16 bytes, and in some
cases overwrites the registers it has to save. The caller also checks:

- values that live across the call, in callee-saved registers;
- the memory it passed `byval`, as some callees write to their copy;
- that the x87 stack is empty after the call.

Both modules are compiled by us and by llc, and linked in four ways: llc
with llc, llc with ours, ours with llc, ours with ours. The first is the
control. A case that fails there is not counted against us: it is an error
of LLVM or an invalid case. The summary prints each such case on its own
line, `llc alone` with the seed and case that repeat it, apart from the
errors. With llc 23.1 the control fails for `coldcc`
functions that return in XMM0, which they restore on the way out, and for
some `tailcc` signatures.

## What the cases draw from

- **Types**: integers of any width to 256 bits, `half`, `bfloat`, `float`,
  `double`, `x86_fp80`, `fp128`, pointers; vectors of common and odd elements and
  counts, also of `i1`; structs and arrays as values; `byval` and `sret`
  memory.
- **Attributes**: `signext` and `zeroext` on narrow integers, `inreg`,
  alignments of `byval`.
- **Conventions**: C, fastcc, coldcc, tailcc, preserve_most, preserve_all,
  preserve_none, x86_64_sysvcc.
- **Calls**: direct, through a pointer, invoke, `tail`, `musttail`, and
  variadic ones of each.
- **Where a value comes from**: a constant, one that only folding gives, one
  a select chooses, a load, lanes inserted one by one, a comparison, and a
  truncation that leaves other bits above a narrow value. The last matters:
  a missing extension does not show for a value that happens to be clean.

Four families share the cases: a quarter passes mostly narrow integers,
a fifth structs whose members compete for the same registers or cross in
another form (short, odd and wide vectors, masks, odd integers), and the rest
common types alone or mixed with odd ones. `--coverage` counts the narrow
arguments our callers passed by call, extension, place and kind of value.

## Results

- A **refusal**, a compile that ends in a `ValueError`,
  `NotImplementedError` or `RefusedInputError` or a message that says TODO
  or unsupported, is no
  error; the report counts refusals by message. They limit what a run
  covers: a case refused on one side is linked in two ways instead of four.
- Any other failure to compile, a wrong value, and a crash of the program
  is an error.

`--seed` and `--case N` repeat one case; its signature is the same on every
CPU but for the width of its vectors. `--keep DIR` keeps the modules of
failed cases. A change to the generator changes what a number means, so a
reduced case, not its number, belongs into a test.

`--compiler COMMAND` tests another compiler that takes `INPUT.ll -o OUT.s`
in place of ours, and `--emit-only --keep DIR` writes the modules alone.

## AArch64

`--cpu neoverse-v2` makes AArch64 Linux cases, run under QEMU with the
cross tools of `scripts/aarch64_run.py`, inside the flake's `aarch64`
shell, and never by default:

    nix develop .#aarch64 -c python scripts/abi_fuzz.py --cpu neoverse-v2 \
        --cases 1000 --jobs 8 --llc LLC_23

Their types are those the target compiles: integers to 64 bits and odd
ones among them, i128 and wider integers to i300, which take an X
register for each 64 bits begun and may end on the stack, pointers, and
structs and arrays of these, and an
`sret` struct; C and fastcc; direct calls, calls through a pointer and tail
calls. There are no variadic cases in this generator, no
x87 check and no registers to clobber.

`--cpu neoverse-v2-float` makes the same cases for the same CPU, with float
types added: half of the arguments and results are a float or double, a
homogeneous aggregate of one to four of them (structs, arrays and nested
arrays), a struct of five, which is no such aggregate, or a struct mixing
them with integers; some values the caller keeps across the call are
doubles. The callee checks every argument with a float a second time
after all other checks: kept across their calls, one that arrived on the
stack is loaded again from its incoming slot. Three in ten C cases are variadic, with `i32`, `i64`, double and
pointer arguments after the fixed ones. The callee reads them from an
AAPCS64 `va_list` as Clang does (`aapcs_va_arg()`): LLVM's own `va_arg`
takes the list for a pointer. Its `va_list` is 32 bytes. Its cases are
only made on request, since the target compiles no float yet; variadic
aggregates and `half` are left out.

`--cpu neoverse-v2-vector` adds to these D and Q vectors of integer,
float and double lanes, and vectors of those or of pointers that fill no
register (one to 32 lanes): a third of the arguments and results are a
vector, a homogeneous aggregate of one to four of them (arrays and
structs), a struct of five, or a struct mixing one with floats, integers
or a pointer; some values the caller keeps across the call are Q
vectors. Half of its variadic arguments are D or Q vectors, arrays of one
to four floats, doubles or such vectors (HFAs and HVAs as Clang passes
them), i128 or `[2 x i64]`, which `aapcs_va_arg()` reads as Clang does:
FP/SIMD registers sixteen bytes apart in the save area, an i128 from an
even general register, sixteen aligned bytes on the stack for a type so
aligned. Variadic vectors that fill no register are left out.

Each AArch64 case also checks plain boolean transfers between separately
compiled modules. The producer truncates a word with nonzero upper bits to
`i1`. The consumer declares the same argument or result as `i8` to check
the whole ABI byte, as a C caller can. An `i1` comparison on both sides
would discard the bits under test. The probe covers a register argument,
a stack argument and a return value.

Half of the `tail` cases that are not variadic jump through a pointer: the
wrapper receives the function as an extra first argument, passes it to
`abi_touch()` and then tail-calls it, so that the target crosses a call
and has to be copied to a register the epilogue leaves alone.

Each AArch64 case also passes a narrow integer in a register whose open
bits are dirty, in both directions, since AAPCS64 leaves them to the
sender and both compilers write clean W registers themselves. The sending
module declares the value as `i64`: a result the receiver declares
`zeroext` or `signext` comes extended to 32 bits with garbage above, a
plain argument with garbage above its width, an extended one again with
garbage above bit 31. The receiver reads it in three ways that need all
of X: extensions to `i64`, through `i32`, a select, a block argument and
a `freeze` (`dirty_probe()`).

`test/unit/test_abi_fuzz.py` runs a few fixed cases; longer runs are made by
hand after a change to a calling convention, to call lowering or to
argument legalization. preserve_none is not stable between versions of LLVM
(24 passes an `i8` in R12, 23 in EDI), so the oracle has to be llc 23.

## What it does not cover

- Unwinding through a frame, only invokes that return.
- Variadic structs and vectors that fill no register, and llc's own
  `va_arg` of a vector (Darwin), which only the .mi tests check.
- Swift, GHC, Windows and the other conventions we refuse.
- Darwin, whose narrow results differ, and which QEMU does not run.
