Reassembled integer fields agree byte for byte with scalar storage, including
unaligned output, shared intermediate uses and patterns that must not fold.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/integer_slices.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/integer_slices_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
