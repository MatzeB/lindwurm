Strength reduction and its LoopSimplify and LCSSA see natural loops only
(lsr_irreducible.ll): @cycle's two-entry cycle keeps its blocks, phis and
GEPs as they are, with no preheader, latch or exit block made for it;
@nested's inner loop is reduced inside the cycle around it; and in
@shared_header the natural loop of %head and %body is reduced although the
cycle through %side contains it, with a preheader both enter, as in llc.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_irreducible.ll
  define i64 @cycle(ptr %p, i64 %n, i1 %c) {
  entry:
    br i1 %c, label %left, label %right
  
  left:
    %i = phi i64 [0, %entry], [%j.next, %right]
    %left.address = getelementptr inbounds i32, ptr %p, i64 %i
    store i32 1, ptr %left.address, align 4
    %i.next = add nuw nsw i64 %i, 1
    %left.done = icmp eq i64 %i.next, %n
    br i1 %left.done, label %exit, label %right
  
  right:
    %j = phi i64 [0, %entry], [%i.next, %left]
    %right.address = getelementptr inbounds i32, ptr %p, i64 %j
    store i32 2, ptr %right.address, align 4
    %j.next = add nuw nsw i64 %j, 1
    %right.done = icmp eq i64 %j.next, %n
    br i1 %right.done, label %exit, label %left
  
  exit:
    %r = phi i64 [%i.next, %left], [%j.next, %right]
    ret i64 %r
  }
  define void @nested(ptr %p, i64 %n, i1 %c, ptr %more) {
  entry:
    br i1 %c, label %outer, label %back
  
  outer:
    %scevgep = getelementptr i8, ptr %p, i64 64
    br label %inner
  
  inner:
    %i = phi i64 [0, %outer], [%i.next, %inner]
    %lsr.shl = shl i64 %i, 2
    %scevgep1 = getelementptr i8, ptr %scevgep, i64 %lsr.shl
    store i32 0, ptr %scevgep1, align 4
    %i.next = add i64 %i, 1
    %done = icmp eq i64 %n, %i.next
    br i1 %done, label %inner.loopexit, label %inner
  
  inner.loopexit:
    br label %back
  
  back:
    %again = load volatile i1, ptr %more, align 1
    br i1 %again, label %outer, label %exit
  
  exit:
    ret void
  }
  define void @shared_header(ptr %p, i64 %n, i1 %c, ptr %more) {
  entry:
    br i1 %c, label %head.preheader, label %side
  
  head.preheader:
    %scevgep = getelementptr i8, ptr %p, i64 64
    br label %head
  
  head:
    %i = phi i64 [%i.next, %body], [0, %head.preheader]
    %continue = icmp ult i64 %i, %n
    br i1 %continue, label %body, label %head.loopexit
  
  body:
    %lsr.shl = shl i64 %i, 2
    %scevgep1 = getelementptr i8, ptr %scevgep, i64 %lsr.shl
    store i32 0, ptr %scevgep1, align 4
    %i.next = add i64 %i, 1
    br label %head
  
  head.loopexit:
    br label %side
  
  side:
    %again = load volatile i1, ptr %more, align 1
    br i1 %again, label %head.preheader, label %exit
  
  exit:
    ret void
  }
