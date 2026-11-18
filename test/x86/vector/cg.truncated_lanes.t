truncated_lanes_check.ll runs the functions of truncated_lanes.ll, for SSE2
and x86-64-v2, on a few vectors and compares each result with the lanes
computed by scalar shifts. A failed check prints its function's name, and
the exit status counts the failures. The assembly is
truncated_lanes_asm.mi; the comparison runs on x86-64 Linux with SSE4.1.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw sse4_1 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/truncated_lanes_check.ll &&
  >   cg_test.py --check-regalloc -o lanes.s ${TESTDIR}/truncated_lanes.ll &&
  >   cc -w -o lanes lanes.s check.s &&
  >   ./lanes || echo "$? failed"
  > fi
