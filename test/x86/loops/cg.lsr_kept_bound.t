The exit test keeps reading the bound the preheader computes, a maximum the
analysis recognizes, instead of an expansion of it without the `nuw`.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_kept_bound.ll | sed -n '/^preheader:/,/^loop.loopexit:/p'
  preheader:
    %n1 = add nuw i32 %n, 1
    %above = icmp sgt i32 %n1, 3
    %max = select i1 %above, i32 %n1, i32 3
    %bound = zext i32 %max to i64
    br label %loop
  
  loop:
    %i = phi i64 [2, %preheader], [%i.next, %loop]
    %sum = phi i32 [0, %preheader], [%sum.next, %loop]
    %lsr.shl = shl i64 %i, 2
    %scevgep = getelementptr i8, ptr %table, i64 %lsr.shl
    %x = load i32, ptr %scevgep, align 4
    %sum.next = add i32 %sum, %x
    %i.next = add i64 %i, 1
    %done = icmp eq i64 %bound, %i.next
    br i1 %done, label %loop.loopexit, label %loop
  
  loop.loopexit:
