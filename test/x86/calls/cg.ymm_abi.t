Vectors of 256 bits as arguments and results with AVX, in YMM registers, and
vectors of 16 bytes past the eighth register on the stack, as llc passes
them: llpc's and llc's callers and callees interoperate in both directions.
A function with a YMM argument starts with dirty upper halves; a call or
return that passes one gets no vzeroupper. Runs where the CPU has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/ymm_abi.ll -o abi.s
  $ cg_test.py --check-regalloc ${TESTDIR}/ymm_abi_check.ll -o check.s
  $ llc -O3 -relocation-model=pic ${TESTDIR}/ymm_abi.ll -o oracle.s
  $ llc -O3 -relocation-model=pic ${TESTDIR}/ymm_abi_check.ll -o caller.s
  $ cc -w abi.s check.s -o both
  $ cc -w abi.s caller.s -o llc_caller
  $ cc -w oracle.s check.s -o llc_callee
  $ if grep -qw avx2 /proc/cpuinfo; then ./both && ./llc_caller && ./llc_callee; fi
