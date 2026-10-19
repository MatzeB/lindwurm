Native-check exception: masked_memory_wide_check.ll runs the 512-bit masked
load and store of masked_memory_wide.ll, split into vmaskmovpd of 256 bits,
on doubles that end at an inaccessible page. A failed check prints its
number, and the exit status counts the failures. The assembly is
masked_memory_wide_asm.mi; the comparison runs on x86-64 Linux with AVX2
only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/masked_memory_wide_check.ll &&
  >   cg_test.py -o wide.s ${TESTDIR}/masked_memory_wide.ll &&
  >   cc -w -o wide wide.s check.s &&
  >   ./wide || echo "$? failed"
  > fi
