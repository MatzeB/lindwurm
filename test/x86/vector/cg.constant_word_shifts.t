Independent constant word counts preserve zero and high shifts in both halves.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc "${TESTDIR}/constant_word_shifts.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/constant_word_shifts_check.ll" -o check.s
  $ cc -w actual.s check.s -o check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/constant_word_shifts.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check && ./oracle; fi
