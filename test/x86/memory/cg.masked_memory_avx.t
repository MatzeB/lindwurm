Native-check exception: masked_memory_check.ll runs the masked loads and
stores of masked_memory_avx.ll (AVX2) and masked_memory_avx1.ll (AVX) as
vmaskmov instructions. Its arrays end at an inaccessible page, so a lane
the mask turns off must not be touched; a store must leave such lanes
alone, a load must give them the pass-through value. A failed check prints
its number, and the exit status counts the failures. The assembly is
masked_memory_avx_asm.mi and masked_memory_avx1_asm.mi; the comparison
runs on x86-64 Linux with AVX2 only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/masked_memory_check.ll &&
  >   for features in avx avx1; do
  >     cg_test.py -o masked.s ${TESTDIR}/masked_memory_${features}.ll &&
  >     cc -w -o masked masked.s check.s &&
  >     ./masked || echo "$features: $? failed"
  >   done
  > fi
