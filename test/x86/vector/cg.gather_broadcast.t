A masked AVX2 gather through a broadcast address: its index and the start of
its destination are the same zeros, and the instruction faults unless
destination, mask and index have three registers. Building and running need
Linux, x86-64, cc and AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o gather.s ${TESTDIR}/gather_broadcast.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/gather_broadcast_check.ll &&
  >   cc -w -o gather gather.s check.s 2> /dev/null &&
  >   ./gather || echo "$? failed"
  > fi
