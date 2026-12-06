A widened byte multiply clears the word's high bits. A word multiply may wrap.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc "${TESTDIR}/narrow_unsigned_product.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/narrow_unsigned_product_check.ll" -o check.s
  $ cc -w actual.s check.s -o check && ./check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/narrow_unsigned_product.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle && ./oracle
