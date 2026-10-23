Short sparse rows compute the same sums with their bounds loaded extended
and the remainder's two sums in one register.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cg_test.py -o rows.s ${TESTDIR}/short_rows.ll &&
  >   cc -w -o rows rows.s 2> /dev/null &&
  >   ./rows
  > fi
