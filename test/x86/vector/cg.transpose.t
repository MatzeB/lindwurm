Execute strided shuffles that take the columns of a matrix, and packed integer
abs, against scalar references: with SSE2, where abs goes lane by lane, with
SSSE3's pabs, and with AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/transpose_check.ll -o check.s
  $ for cpu in x86-64 core2 haswell; do
  >   case "$cpu" in
  >     haswell) grep -qw avx2 /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/\"target-cpu\"=\"core2\"/\"target-cpu\"=\"$cpu\"/" ${TESTDIR}/transpose.ll > input.ll
  >   cg_test.py input.ll -o output.s || exit 1
  >   cc -w check.s output.s -o check || exit 1
  >   ./check || exit 1
  > done
