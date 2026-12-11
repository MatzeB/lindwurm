A unit can mix Intel and AT&T templates, including flag outputs, naked
functions and asm goto. Validate the same IR against LLVM.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/intel_inline_asm.ll"
  $ cg_test.py --reparse-after=all "$input" -o mixed.s
  $ cg_test.py "${TESTDIR}/intel_inline_asm_check.ll" -o check.s
  $ llc -O3 -relocation-model=pic "$input" -o llvm.s
  $ for output in mixed llvm; do
  >   clang -w "$output.s" check.s -o "$output" && "./$output" || exit 1
  > done
  $ llpc_backend.py -x86-asm-syntax=intel -addrsig "$input" -o external.s
  $ clang -w -masm=intel -c external.s -o external.o
  $ clang -w external.o check.s -o external
  $ ./external
  $ head -1 external.s | sed 's/^[[:space:]]*//'
  .att_syntax prefix

File-scope assembly inherits the requested dialect. The driver also
preserves it when it resumes a captured module.

  $ module="${TESTDIR}/intel_module_asm.ll"
  $ llpc_backend.py -x86-asm-syntax=intel "$module" -o module.s
  $ cg_test.py -x86-asm-syntax=intel --capture --capture-to-end --stop-after=isel.llvm2mir.llvm2mir "$module" -o module.mi
  $ cg_test.py --asm=full module.mi -o resumed.s
  $ cmp module.s resumed.s
  $ clang -w -masm=intel module.s -o module
  $ ./module
  $ llc -O3 -relocation-model=pic -x86-asm-syntax=intel "$module" -o llvm-module.s
  $ clang -w -masm=intel llvm-module.s -o llvm-module
  $ ./llvm-module
