Constant GEPs that yield vectors of pointers, with SSE2 and with AVX2,
whose 256-bit registers hold a <4 x ptr> whole.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/vector_gep_constants_check.ll -o check.s
  $ for cpu in x86-64 x86-64-v3; do
  >   case "$cpu" in
  >     x86-64-v3) grep -qw avx2 /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/\"target-cpu\"=\"x86-64\"/\"target-cpu\"=\"$cpu\"/" ${TESTDIR}/vector_gep_constants.ll > input.ll
  >   cg_test.py input.ll -o subject.s || exit 1
  >   cc -w check.s subject.s -o check || exit 1
  >   ./check || exit 1
  > done
