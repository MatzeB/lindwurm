Short in-place blends preserve every defined bit, including FP NaN payloads.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/short_blend.ll -o blend.s
  >   cg_test.py --check-regalloc ${TESTDIR}/short_blend_check.ll -o check.s
  >   cc -w blend.s check.s -o check
  >   ./check
  > fi
