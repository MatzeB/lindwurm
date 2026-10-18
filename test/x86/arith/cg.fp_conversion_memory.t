Fold scalar signed integer loads into FP conversions. Exercise all four
width pairs on unaligned inputs and outputs, including signed extremes.
The AVX upper-lane source must not introduce a loop-carried dependency.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if rg -q '\bavx\b' /proc/cpuinfo; then
  >   cg_test.py ${TESTDIR}/fp_conversion_memory.ll -o convert.s || exit 1
  >   cg_test.py ${TESTDIR}/fp_conversion_memory_check.ll -o check.s || exit 1
  >   cc -w check.s convert.s -o check || exit 1
  >   ./check || exit 1
  > fi
