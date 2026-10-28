Values of whole registers that are read only as 32 bits or fewer, under
register pressure: i64 values read truncated, i32 phis, i32 arguments,
loop invariants and byte fields, copied and spilled with 32-bit moves to
4-byte slots, next to values read whole that keep 64 bits
(narrow_reads.ll). The checker calls each function with known results.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/narrow_reads.ll -o reads.s
  $ cg_test.py ${TESTDIR}/narrow_reads_check.ll -o check.s
  $ cc -w check.s reads.s -o check
  $ ./check
