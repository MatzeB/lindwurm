`sext i1 true` is -1 (lsr_sext_true.ll): the address steps down by 4.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_sext_true.ll | grep -E 'lsr.iv|scevgep1 ='
    %lsr.iv = phi ptr [%scevgep1, %loop], [%scevgep, %entry]
    store i32 %i, ptr %lsr.iv
    %scevgep1 = getelementptr i8, ptr %lsr.iv, i64 -4
