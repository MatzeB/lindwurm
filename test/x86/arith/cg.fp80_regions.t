Stack mirrors survive shared expressions, loop arguments and joins, then
empty at calls and exits. The extended increment must survive beyond 2^63.
Both the region and balanced configurations interoperate with an LLVM oracle.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_regions_check.ll -o check.s
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_regions.ll -o regions.s
  $ cc -w regions.s check.s -o regions
  $ ./regions
  $ cg_test.py --no-fp80-stack-regions ${TESTDIR}/fp80_regions.ll -o balanced.s
  $ cc -w balanced.s check.s -o balanced
  $ ./balanced
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_regions.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
