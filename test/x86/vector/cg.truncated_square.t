Narrow squares retain the low product bits and preserve escaping wide products.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/truncated_square.ll" > square.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/truncated_square_check.ll" > check.s &&
  >   cc -w square.s check.s -o check && ./check || echo "$? failed"
  > fi
