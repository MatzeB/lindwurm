The inner counter's old start goes with its phi.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_dead_start.ll | sed -n '/^outer:/,/^inner:/p'
  outer:
    %k = phi i64 [0, %entry], [%k.next, %store]
    %x = phi i32 [1, %entry], [%lsr.iv.next, %store]
    %lsr.add1 = add i32 %lsr.add, %x
    br label %inner
  
  inner:
