Vector constants with addresses in their lanes hold them at run time.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/address_vectors_check.ll -o check.s
  $ for variant in address_vectors address_vectors_sse2; do
  >   cg_test.py --check-regalloc ${TESTDIR}/$variant.ll -o $variant.s
  >   if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >     cc -w $variant.s check.s -o check
  >     ./check
  >   fi
  > done
