Word-to-byte truncation keeps arbitrary low bytes in lane order.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc "${TESTDIR}/truncate_words_to_bytes.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/truncate_words_to_bytes_check.ll" -o check.s
  $ cc -w actual.s check.s -o check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/truncate_words_to_bytes.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check && ./oracle; fi
