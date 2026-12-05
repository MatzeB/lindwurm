Check the wrapped i32 state of a serial shift/xor and multiply loop
for the latency-sensitive and size-optimized forms.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/serial_multiply.ll" -o mix.s
  $ cg_test.py "${TESTDIR}/serial_multiply_check.ll" -o check.s
  $ cc -w mix.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/serial_multiply.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
