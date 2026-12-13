Vectors of 512 bits as arguments and results in ZMM registers, and masks in
vectors of promoted lanes, as llc passes them: llpc's and llc's callers and
callees interoperate in both directions. The assembly is zmm_abi_asm.mi. Runs
where the CPU has what Zen 4 has of AVX-512.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/zmm_abi.ll -o abi.s
  $ cg_test.py --check-regalloc ${TESTDIR}/zmm_abi_check.ll -o check.s
  $ llc -O3 -relocation-model=pic ${TESTDIR}/zmm_abi.ll -o oracle.s
  $ llc -O3 -relocation-model=pic ${TESTDIR}/zmm_abi_check.ll -o caller.s
  $ cc -w abi.s check.s -o both
  $ cc -w abi.s caller.s -o llc_caller
  $ cc -w oracle.s check.s -o llc_callee
  $ if grep -qw avx512_bf16 /proc/cpuinfo && grep -qw avx512_vbmi2 /proc/cpuinfo; then
  >   ./both && ./llc_caller && ./llc_callee
  > fi
