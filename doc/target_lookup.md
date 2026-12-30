# Choosing the backend by the target triple

An input names its target in its header: `target triple` of LLVM text, the
`target triple` declaration of a MIR file. `mir/targets.py` turns that into
the backend, once per input, and the caller keeps what it gets.

- The architecture component picks the backend: `x86_64`, `x86_64h`,
  `amd64`, `x86` and `i386` to `i686` are x86, `aarch64` and `arm64` are
  AArch64. Every other architecture is refused with
  `UnsupportedTargetError`, naming the triple and the architecture. Input
  without a triple compiles for x86-64, as it always has.
- A backend is a package with a `target` module holding a `Target` record:
  its MIR dialect, a parse context for its MIR text, what reading a module
  leaves to it, its defaults for LLVM input without headers, and the pass
  driver's record (passes/driver.py, imported on first use), or None while
  the backend cannot compile. The lookup
  imports that module the first time an input names the architecture, so
  compiling for one target loads nothing of another, and the generic
  modules load none. A package without a `target` module yet is refused
  the same way, saying the backend cannot compile yet.
- There is no registry of targets and no selected target: what the lookup
  returns is passed along, never stored in a module global.

`cg_test.py`, and with it `llpc_backend.py`, takes the driver from the
target its input names, LLVM text or MIR alike (`driver_for_triple()`); a
target without one is refused the same way, naming the input. The command
line parses before the input is read, with no target loaded: the options of
the x86 pipeline come from `x86/options.py`, which loads nothing else, and
the options that name passes or analyses (`--stop-after`, `--run-pass`,
`--print-analysis`, ...) are checked against the target's pipeline once it
is known, with argparse's messages. An option only x86 reads, those of its
pipeline and `-x86-asm-syntax`, given for another target is refused, naming
the option and the triple: by its spelling, also with the default value
spelled out, or by a value other than its default, which is how an
abbreviation shows. `--relocation-model` is common to all targets, which
the external backend forwards from Clang for every one.

LLVM text resolves its headers through the reader's target callback
(`resolve_target`), before any definition uses an address space, so an
unsupported triple is a parse error at the header. MIR text selects its
parse context right after the target declarations (`read_mir`), before
imports, data and functions; the error names the triple's line.
