The preheader takes no phi of the two equal starts.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_preheader_constants.ll | sed -n '/^loop.preheader:/,/^exit:/p'
  loop.preheader:
    br label %loop
  
  loop:
    %i = phi i64 [%next, %loop], [0, %loop.preheader]
    call void @use(i64 %n)
    %next = add i64 %i, 1
    %done = icmp eq i64 %n, %next
    br i1 %done, label %exit, label %loop
  
  exit:
