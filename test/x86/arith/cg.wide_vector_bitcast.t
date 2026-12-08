  $ PATH=${TESTDIR}/../../..:$PATH
  $ llvm-as ${TESTDIR}/wide_vector_bitcast.ll -o /dev/null
  $ llvm-as ${TESTDIR}/wide_vector_bitcast_check.ll -o /dev/null
  $ cg_test.py --check-regalloc ${TESTDIR}/wide_vector_bitcast.ll -o test.s
  $ cg_test.py --check-regalloc ${TESTDIR}/wide_vector_bitcast_check.ll -o check.s
  $ cc -w test.s check.s -o test
  $ llc -O3 -relocation-model=pic ${TESTDIR}/wide_vector_bitcast.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./test && ./oracle
  $ if grep -qw avx2 /proc/cpuinfo; then ./test avx && ./oracle avx; fi
