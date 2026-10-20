Odd-width scalar bitreverse agrees with a bit-at-a-time oracle, including
all i13 inputs and garbage above the logical input width. Exercise the
baseline, SSSE3 lookup and GFNI paths without depending on host defaults.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/bitreverse_odd_check.ll -o check.s
  $ for features in '+sse2' '+ssse3' '+gfni'; do
  >   case "$features" in
  >     *ssse3*) grep -qw ssse3 /proc/cpuinfo || continue ;;
  >     *gfni*) grep -qw gfni /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/+sse2/$features/" ${TESTDIR}/bitreverse_odd.ll > input.ll
  >   cg_test.py input.ll -o output.s || exit 1
  >   cc -w check.s output.s -o check || exit 1
  >   ./check || exit 1
  > done
