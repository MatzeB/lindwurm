Embedded broadcasts against scalar arithmetic, lane by lane: NaN payloads,
quiet and signaling, and signed zeros in the broadcast scalar and in the
lanes, through every form.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/embedded_broadcasts.ll -o tested.s
  $ cg_test.py --check-regalloc ${TESTDIR}/embedded_broadcasts_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo; then
  >   cc -w -no-pie tested.s check.s -o check -lm
  >   ./check
  > fi
