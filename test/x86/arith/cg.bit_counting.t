Native check: bit_counting_check.ll runs the ctlz, cttz and ctpop functions
of bit_counting.ll (baseline x86-64), bit_counting_v2.ll (POPCNT) and
bit_counting_v3.ll (LZCNT, TZCNT and POPCNT) on every width and compares
each count with one taken bit by bit. A failed check puts the function's
name, and the exit status counts the failures. The assembly is the three
*_asm.mi; the check runs on x86-64 Linux with AVX2, BMI1, LZCNT (abm) and
POPCNT.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw bmi1 /proc/cpuinfo && grep -qw abm /proc/cpuinfo && grep -qw popcnt /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/bit_counting_check.ll &&
  >   cg_test.py -o base.s ${TESTDIR}/bit_counting.ll &&
  >   cg_test.py -o v2.s ${TESTDIR}/bit_counting_v2.ll &&
  >   cg_test.py -o v3.s ${TESTDIR}/bit_counting_v3.ll &&
  >   cc -w -o bit_counting check.s base.s v2.s v3.s &&
  >   ./bit_counting || echo "$? failed"
  > fi
