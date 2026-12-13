A nest pointer crosses every call in R10. The stack test swaps the two
stack-passed integers through a musttail call and forwards them back. The checker also
exercises inreg on a SysV stack argument and floating result.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/nest_abi.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/nest_abi_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check

  $ if command -v llc > /dev/null; then
  >   llc -O3 -relocation-model=pic -filetype=obj ${TESTDIR}/nest_abi.ll -o llvm-subject.o &&
  >   llc -O3 -relocation-model=pic -filetype=obj ${TESTDIR}/nest_abi_check.ll -o llvm-check.o &&
  >   cc -w llvm-subject.o check.s -o llvm-subject &&
  >   cc -w subject.s llvm-check.o -o llvm-check &&
  >   ./llvm-subject && ./llvm-check
  > fi

An ELF lazy resolver does not preserve the static chain. A preemptible
nest call uses the GOT directly so the first transfer also works.

  $ if [ "$(uname -s)" = Linux ]; then
  >   cc -w -shared -Wl,-z,lazy subject.s -o libnest-abi.so &&
  >   cc -w check.s -Wl,--export-dynamic -Wl,-z,lazy -Wl,-rpath,"$PWD" \
  >     -L. -lnest-abi -o lazy-check &&
  >   env -u LD_BIND_NOW ./lazy-check
  > fi
