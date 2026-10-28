Native-check exception: odd_lanes_check.ll runs the functions of
odd_lanes.ll, vectors of integer lanes no register holds, and compares
their results with the ones computed beforehand. A failed check prints its
name, and the exit status counts the failures. odd_lanes_avx.ll is the same
module with AVX2, which runs on x86-64 Linux with AVX2 only. The assembly is
odd_lanes_avx_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/odd_lanes_check.ll &&
  >   cg_test.py --check-regalloc -o lanes.s ${TESTDIR}/odd_lanes.ll &&
  >   cc -w -o lanes lanes.s check.s &&
  >   ./lanes || echo "$? failed"
  > fi

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/odd_lanes_check.ll &&
  >   cg_test.py --check-regalloc -o lanes_avx.s ${TESTDIR}/odd_lanes_avx.ll &&
  >   cc -w -o lanes_avx lanes_avx.s check.s &&
  >   ./lanes_avx || echo "$? failed"
  > fi
