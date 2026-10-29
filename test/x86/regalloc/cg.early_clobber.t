Inline assembly with early-clobber outputs writes them before it reads its
inputs: each template gives a wrong result, or faults, if the allocator put
an output in an input's register (early_clobber.ll). The checker compares
with what the templates compute.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/early_clobber.ll" > early.s
  $ cg_test.py "${TESTDIR}/early_clobber_check.ll" > check.s
  $ cc -w early.s check.s -o check
  $ ./check
