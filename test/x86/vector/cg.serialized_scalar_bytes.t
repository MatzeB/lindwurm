Scalar byte serialization preserves all bytes and shared vector readers.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/serialized_scalar_bytes.ll" > bytes.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/serialized_scalar_bytes_check.ll" > check.s &&
  >   cc -w bytes.s check.s -o check && ./check || echo "$? failed"
  > fi
