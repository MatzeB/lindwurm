Of two phis with one description, the one that is poison in fewer cases
stays (lsr_congruent_poison.ll): the call keeps reading %b, in the reduced
loop and in a loop around it.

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
  define void @outer_poison_start(i64 %x, i64 %n, i64 %m) {
  entry:
    br label %outer
  
  outer:
    %b = phi i64 [-1, %entry], [%b.next, %latch]
    call void @use(i64 noundef %b)
    br label %inner
  
  inner:
    %i = phi i64 [0, %outer], [%i.next, %inner]
    call void @use(i64 noundef %i)
    %i.next = add i64 %i, 1
    %done = icmp eq i64 %m, %i.next
    br i1 %done, label %latch, label %inner
  
  latch:
    %b.next = add i64 %b, 1
    %stop = icmp eq i64 %b.next, %n
    br i1 %stop, label %exit, label %outer
  
  exit:
    ret void
  }
