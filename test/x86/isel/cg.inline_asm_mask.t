Mask constraints transfer bits to and from named k registers and the
writemask class. AVX-512F alone uses KMOVW even for allocator copies.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inline_asm_mask.ll" -o tested.s
  $ cg_test.py "${TESTDIR}/inline_asm_mask_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o check
  $ if grep -qw avx512bw /proc/cpuinfo; then ./check || echo "$? failed"; fi
  $ sed 's/"target-cpu"="knl"//' "${TESTDIR}/inline_asm_mask.ll" > noavx.ll
  $ cg_test.py --function foundation_only noavx.ll > noavx.out 2>&1
  [1]
  $ grep -m1 -o 'inline asm mask constraints require AVX-512F' noavx.out
  inline asm mask constraints require AVX-512F
