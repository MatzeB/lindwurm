Symbolic GEP indices and narrow index layouts survive the complete backend.
The checker compares pointer bits, including wrap/borrow and preserved upper
bits, without dereferencing the synthetic addresses. Ordinary memory accesses
use a real global. Segment memory instructions are covered by MIR captures.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc -o symbolic.s "${TESTDIR}/gep_symbolic.ll"
  $ cg_test.py --check-regalloc -o narrow.s "${TESTDIR}/gep_narrow_layout.ll"
  $ cg_test.py --check-regalloc -o check.s "${TESTDIR}/gep_preparation_check.ll"
  $ cc -w symbolic.s narrow.s check.s -o check
  $ ./check
