Execute scalar and vector bitreverse against an independent reference loop.
Cover every byte, lane boundaries and pseudo-random wider integers. Feature
variants exercise baseline, nibble lookup, GFNI without SSSE3, and YMM paths.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/bitreverse_check.ll -o check.s
  $ for features in '+sse2' '+ssse3' '+ssse3,+avx2' '+gfni' '+gfni,+avx' '+ssse3,+avx2,+gfni'; do
  >   case "$features" in
  >     *gfni*) rg -q '\bgfni\b' /proc/cpuinfo || continue ;;
  >   esac
  >   case "$features" in
  >     *avx2*) rg -q '\bavx2\b' /proc/cpuinfo || continue ;;
  >     *avx*) rg -q '\bavx\b' /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/+ssse3,+avx2,+gfni/$features/" ${TESTDIR}/bitreverse.ll > input.ll
  >   cg_test.py input.ll -o output.s || exit 1
  >   cc -w check.s output.s -o check || exit 1
  >   ./check || exit 1
  > done
