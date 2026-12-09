AVX MINPD has second-operand tie and NaN semantics. MASKMOVDQU stores
bytes whose mask has a set high bit.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/hvh_intrinsics.ll -o intrinsics.s
  $ grep -c -w vminpd intrinsics.s
  1
  $ grep -c -w maskmovdqu intrinsics.s
  1
  $ grep -c -w vpshufb intrinsics.s
  2
  $ grep -c -w vpmulhrsw intrinsics.s
  2
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cc -w intrinsics.s -o intrinsics && ./intrinsics
  > fi
