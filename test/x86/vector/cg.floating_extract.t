Floating scalar lane extraction preserves payloads and does not duplicate a slice.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/floating_extract.ll -o extract.s
  >   cg_test.py --check-regalloc ${TESTDIR}/floating_extract_check.ll -o check.s
  >   cc -w extract.s check.s -o check
  >   ./check
  > fi
