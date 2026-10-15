A target intrinsic stays whole next to a division that goes lane by lane,
which it reads put together: sixteen scalar divisions, one pmovmskb.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ export PYTHON_COLORS=0
  $ cg_test.py --function quotient_signs --stop-after=x86.isel.vector_legalize.legalize_x86_vectors ${TESTDIR}/target_intrinsics.ll > legal.mi
  $ grep -c "g.sdiv" legal.mi
  16
  $ grep -c "g.call .*%llvm.x86.sse2.pmovmskb.128" legal.mi
  1
  $ cg_test.py --function quotient_signs ${TESTDIR}/target_intrinsics.ll | grep -c "pmovmskb"
  1

Without AVX2 the 256-bit vector that the AVX2 intrinsic reads splits, and
no rule takes the intrinsic apart.

  $ cg_test.py ${TESTDIR}/target_intrinsics_rejected.ll 2>&1 | tail -1
  ValueError: Target intrinsic llvm.x86.avx2.pmovmskb takes illegal type <32 x i8>
