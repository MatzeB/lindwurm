Masks `<N x i1>` as results of functions, calls and invokes have the lanes
the calling convention gives them, also where the mask is a constant or the
compare was wider. The assembly is mask_results_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v c++ > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/mask_results_check.ll &&
  >   cg_test.py -o masks.s ${TESTDIR}/mask_results.ll &&
  >   c++ -w -o masks masks.s check.s &&
  >   ./masks || echo "$? failed"
  > fi
