# Benchmarking under LTO

`scripts/bench.py` compares llpc with llc on the IR clang produces for each
translation unit. A program built with link-time optimization gives the code
generator different IR: other units' functions inlined, internalized
globals, constants propagated across units, whole-program devirtualization.
`--lto thin` and `--lto full` evaluate that case and keep the pipeline "IR
in, our backend out". LLVM runs its LTO optimization pipeline and stops
before code generation, and both backends compile the result.

## The toolchain

The root flake's LLVM 23.1.0 bench toolchain (doc/bench.md, "Toolchain")
has `clang`, `opt`, `llc`, `llvm-link`, `llvm-dis`, `llvm-lto` and
`llvm-lto2`. It has no `lld`, and the binutils linkers have no LLVM gold
plugin. So the linker-driven ways to dump post-LTO IR are not available:
`lld --save-temps`, `-plugin-opt=emit-llvm` and `-plugin-opt=save-temps`.
`llvm-lto2` drives the same LTO library the linkers use, and it needs no
linker. Adding the flake's `lld` package would only allow a cross-check of
our symbol resolution against the linker's; the recipes below do not
depend on it.

## Recipes

Each was run by hand on Ptrdist/ks (two units) and through the prototype on
ks, Olden/bh (four units, `-fcommon`), Shootout/fib2, Shootout-C++/hash2
and Adobe-C++/functionobjects (C++: `linkonce_odr`, static constructors).
llc and llpc both build and pass the reference check in every case.

Every unit is compiled with the suite's flags, `-march`, and its own flags,
as for the normal IR (doc/bench.md, "Configurations"):

```sh
clang $SUITE_FLAGS -march=native $UNIT_FLAGS -flto=thin -c unit.c -o unit.bc   # ThinLTO
clang $SUITE_FLAGS -march=native $UNIT_FLAGS -flto -c unit.c -o unit.bc        # full LTO
```

With `-flto` clang runs LLVM's pre-link pipeline instead of the whole `-O3`
pipeline and writes bitcode with a module summary.

### Symbol resolution

The LTO library needs to know what a linker would decide about every
symbol of every input (`-r=FILE,SYMBOL,FLAGS`). `llvm-lto2 dump-symtab
FILE` lists the symbols with their flags. For an executable,
`lto_resolutions()` in bench.py decides:

- **Definitions:** the first definition of a name prevails (`p`) and is
  the final one in the link (`l`). Later definitions of the same name,
  such as a `linkonce_odr` C++ function or a common symbol of another
  unit, get no flags.
- **Visibility outside:** only `main` and the allocation functions a
  program may replace (`malloc`, `free`, `calloc`, `realloc` and the
  global `operator new` and `delete`) stay visible to the objects outside
  LTO (`x`). The C library and libstdc++ call those by name. Everything
  else may be internalized, as `lld` would for an executable without
  `--export-dynamic`.
- **Undefined symbols** get no flags; the final link resolves them against
  the C runtime and the libraries.

A real linker would also mark as visible a definition that a shared library
references, and a symbol that `--export-dynamic`, a version script or an
archive member needs. The test suite's programs need none of these. A
program that defines a symbol libc calls back by name, other than the
allocation functions, would need it added to `LTO_EXPORTED`.

### ThinLTO, in process (the prototype)

```sh
llvm-lto2 run -O3 -relocation-model=pic -thinlto-threads=1 -save-temps \
  -o out unit0.bc unit1.bc ... -r=...
llvm-dis out.N.5.precodegen.bc     # N = 1 .. units, in input order
```

`-save-temps` writes each step: `.0.preopt`, `.1.promote`, `.2.internalize`,
`.3.import`, `.4.opt`, `.5.precodegen`. `out.0.*` is the regular LTO
partition, empty for ThinLTO input. `.5.precodegen.bc` is the module as the
code generator receives it. `llvm-lto2` also generates code itself
(`out.N`). Compiling `out.N.5.precodegen.bc` with `llc -O2
-relocation-model=pic -filetype=obj` gives a disassembly identical to
`out.N` for both units of ks: the dumped IR is exactly what LTO would
compile. The LTO library's code generation level defaults to `-O2`; the
bench's llc configuration compiles at `-O3`, as for normal IR.

### ThinLTO, distributed

```sh
llvm-lto2 run -thinlto-distributed-indexes -thinlto-emit-imports \
  -o ignored unit0.bc unit1.bc ... -r=...      # writes unitK.bc.thinlto.bc
clang -O3 -march=native -x ir unitK.bc -fthinlto-index=unitK.bc.thinlto.bc \
  -emit-llvm -c -o unitK.opt.bc
```

With `-emit-llvm`, clang's ThinLTO backend writes the module before code
generation and stops. The result equals the in-process module except for
the order of use lists (the predecessor lists that `llvm-dis` prints as
comments). Each unit's backend is a separate process with its own inputs:
its bitcode, its index and the bitcode of the units it imports from. That
makes it the per-unit form for caching and parallel builds (stage 3
below).

### Full LTO

```sh
llvm-lto2 run -O3 -relocation-model=pic -save-temps -o out unit0.bc ... -r=...
llvm-dis out.0.5.precodegen.bc     # the whole program, one module
```

For ks, `llc -O2` on `out.0.5.precodegen.bc` again gives a disassembly
identical to LTO's own `out.0`.

### Not used

- **`opt -passes='thinlto<O3>'` or `'lto<O3>'`** on linked or single
  modules. It runs the pipeline but not what the LTO library does around
  it: symbol resolution, internalization, promotion, importing.
  `llvm-link` and `opt` would approximate full LTO only, and without the
  internalization that makes it pay.
- **`-lto-embed-bitcode=optimized`** embeds the optimized module in the
  object file, from where it has to be extracted. `-save-temps` writes it
  directly.
- **`llvm-lto`**, the legacy driver, has `-thinlto-action=optimize`. It
  uses the old API, not the resolution-based one that `lld` and
  `llvm-lto2` share.

## In bench.py

### The prototype: `--lto {off,thin,full}`

`prepare_ir()` hands each program to `_program_lto_ir()` instead of
compiling its units separately: an llvm-test-suite program directly, an
external one through `external_variant_ir()` (see "External suites"). It compiles
the units to bitcode in a temporary directory, runs `llvm-lto2` with the
resolutions above, and stores each `.5.precodegen` module as an `ll` entry
of the shared state. The rest of the run is unchanged: llpc and llc compile
those `.ll` files, and they are linked with the program's libraries, run,
checked and timed as usual. `ir_names()` names one module per unit for
ThinLTO and one per program for full LTO. The run's JSON records `"lto"`.
The option refuses local `.ll` programs and `-c gcc`.

### Cache keys

ThinLTO's import decisions and full LTO's merge depend on every unit of the
program, so the key covers the program, not a unit. It has the normal IR
key's fields: the suite and its commit, the suite's flags, `-march` and
the CPU for `native`, the compiler wrapper's environment. It adds:

- the mode and the `llvm-lto2` options;
- the exported-symbol list;
- the compiler (clang or clang++, by the program's language) and
  `llvm-lto2`, each by resolved path and version;
- every unit's source path and flags;
- the module's index;
- the harness code of `_lto_ir`, `lto_resolutions` and `_program_lto_ir`.

An external program's key starts from `external_ir_base()` instead of the
suite and its commit: the build directory and the contents of every unit's
source and of the headers clang reads for it, as the external IR keys have
them (doc/bench.md, "Optional metadata and cache identity").

### External suites

The units of an external program are those of its executable target in
`compile_commands.json`, with the flags `_compile_commands()` keeps, so
the pre-link command of a unit is its IR command with `-flto=thin -c` or
`-flto -c` in place of `-S -emit-llvm`. All workloads of one executable
share its LTO modules. What the executable links besides its own units,
the libraries of its link step (`_link_steps()`), stays outside LTO and is
resolved at the final link, as it is without LTO. The compilerbench suites
(zstd, zlib, bzip2, xz, OpenSSL's libcrypto, CPython, the two noncommercial
game suites and SPEC CPU2006's redistributable programs) compile every
measured unit from C sources into the executable target, with no assembly
units and no libraries of their own, so LTO sees the whole program. A
suite that links an archive it builds itself would leave that archive out;
its members would have to join the link as units first. A program with a
unit that is not C or C++ source, such as an assembly file, cannot become
bitcode as a whole: `whole_program_refusal()` makes it report why, a
`SETUP` failure of that program, rather than leave the unit out.

The modules of a program are made together and published one entry each,
only once `llvm-lto2` has produced all of them. A run killed half-way
leaves no partial set behind under the final names (doc/bench.md, "Cache
keys"). The assembly, perf and profile entries are keyed by IR content
and executable identity, as before, so LTO and non-LTO IR never share
them, and two runs with the same LTO IR share everything downstream. The
default shared state applies; no separate `--state` is needed.

### Staged plan

1. **Prototype** (done): one mode per run for test-suite programs, with
   the ThinLTO in-process and full LTO recipes.
2. **Modes side by side.** `--lto off,thin` makes each program appear once
   per mode, as a named variant such as `ks+thin`, in the way `@ARG`
   variants appear (doc/bench.md, "Instruction-only runs and named
   variants"). A report then shows llpc and llc with and without LTO in one
   table. The variant suffix goes into the program's directory name, so
   the run's files do not collide.
3. **Per-unit entries.** Cache each unit's bitcode under the normal unit
   key plus the `-flto` mode, so that a changed unit recompiles alone. For
   ThinLTO use the distributed recipe: the thin link writes small index
   files, and each unit's backend becomes its own entry. Its key is the
   unit's bitcode, its index file and the bitcode of the units it imports
   from (`.imports`). This is the same content-keyed rule the external IR
   entries use. It also runs the backends in parallel (`--build-jobs`).
4. **External suites** (done, see "External suites"). Left: archives a
   suite builds from its own sources, which would join as their member
   units; no suite has one yet.
5. **Compile time and size limits.** Full LTO makes sqlite3 or JM lencod a
   single module. llpc then compiles one large file without per-unit
   parallelism. Record compile seconds per mode and cap them like the
   other timeouts.

`--pgo` composes with `--lto`: the pre-link compiles take the profile, and
`llvm-lto2` runs unchanged. The profile comes from a training build in the
same LTO mode, instrumented in the pre-link compiles and linked through
`llvm-lto2` (doc/bench_pgo.md, "Training").

## Determinism

`llvm-lto2` with one ThinLTO thread, or with several, writes the same
modules. Promoted local symbols get a `.llvm.<hash>` suffix computed from
the module, so the names are stable across runs and machines with the same
inputs. The prototype runs every step in a temporary directory with
relative names. `llvm-dis` names the module after its input file
(`; ModuleID = 'out.1.5.precodegen.bc'`), so no temporary path reaches
an entry. The distributed and in-process ThinLTO recipes differ in
use-list order. A key therefore names the recipe through the harness code,
and the two never share an entry.

## What post-LTO IR brings to the backends

The IR differs from per-unit IR in ways llpc must accept:

- **Renamed locals:** promoted locals renamed `name.llvm.<hash>`, with
  `hidden` visibility;
- **Metadata:** `!guid` attachments on every global and function;
- **Linkage:** more `internal` symbols and `dso_local` on the rest;
- **More inlining:** callees from other units inlined, and larger
  functions under full LTO;
- **Dotted labels:** block names that begin with dots, such as
  `..loopexit8_crit_edge.i`. A pass prefixes a dot to a name that
  already has one, and LLVM prints the label unquoted. The scanner reads a
  label before it reads `...`, as LLVM's lexer does (fftbench under
  ThinLTO);
- **Wide integer casts of vectors:** a vector of doubles cast to an
  integer, which a shift and a truncation take lanes from
  (`bitcast <12 x double> to i768`, n-body under full LTO). Vector
  legalization casts each floating-point lane to an integer of its width
  (doc/vector_legalization.md);
- **Single-predecessor PHIs:** the backend must reconcile their homes even
  when different successors of a branch need different values in the same
  register. The allocator keeps another successor's registers out of the
  edge code in front of that branch (doc/regalloc.md, "Edge
  reconciliation"); accepting the IR does not rely on an extra PHI
  simplification pass.

`available_externally` copies of imported functions do not reach the code
generator: the LTO backend removes them before `.5.precodegen`. The
stack-protector and similar attribute warnings apply as for normal IR.
Which programs of the default set llpc cannot compile under each mode is
in the benchmark log, 2026-11-06.
