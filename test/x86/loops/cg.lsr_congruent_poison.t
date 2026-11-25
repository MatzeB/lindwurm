Of two phis with one description, the one that is poison in fewer cases
stays (lsr_congruent_poison.ll): the call keeps reading %b.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_congruent_poison.ll
  define void @poison_start(i64 %x, i64 %n) {
  entry:
    br label %loop
  
  loop:
    %b = phi i64 [-1, %entry], [%b.next, %loop]
    call void @use(i64 noundef %b)
    %b.next = add i64 %b, 1
    %stop = icmp eq i64 %n, %b.next
    br i1 %stop, label %exit, label %loop
  
  exit:
    ret void
  }
