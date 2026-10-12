; Where `vzeroupper` goes (x86/vzeroupper.py): in front
; of each call and return some path reaches with a dirty upper half, or on
; the edges into a loop that writes no YMM register, where the loop's calls
; would otherwise run it on every iteration.

declare void @use(i32)
declare void @sink(ptr)

; A 256-bit store before a loop of calls: once, on the way into the loop;
; the calls and the return after it are clean then.
define void @before_loop(ptr %p, i32 %n) #0 {
entry:
  store <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>, ptr %p
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  call void @use(i32 %i)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; The loop writes a YMM register itself: every call is reached dirty.
define void @dirty_loop(ptr %p, i32 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %v = load <8 x i32>, ptr %p
  %w = add <8 x i32> %v, %v
  store <8 x i32> %w, ptr %p
  call void @use(i32 %i)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; The outer loop writes one; the inner loop of calls does not: on the way
; into the inner loop.
define void @nested(ptr %p, i32 %n) #0 {
entry:
  br label %outer
outer:
  %j = phi i32 [ 0, %entry ], [ %jnext, %latch ]
  store <8 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>, ptr %p
  br label %inner
inner:
  %i = phi i32 [ 0, %outer ], [ %next, %inner ]
  call void @use(i32 %i)
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %latch, label %inner
latch:
  %jnext = add i32 %j, 1
  %jdone = icmp eq i32 %jnext, %n
  br i1 %jdone, label %exit, label %outer
exit:
  ret void
}

; A 256-bit value live across the loop's call waits in its stack slot, so
; nothing in a YMM register stops `vzeroupper` on the edge into the loop
; (`_site()` checks that); the return after the reload needs one again.
define void @live_through(ptr %p, ptr %q, i32 %n) #0 {
entry:
  %v = load <8 x i32>, ptr %p
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %latch ]
  %odd = and i32 %i, 1
  %call = icmp eq i32 %odd, 0
  br i1 %call, label %calling, label %latch
calling:
  call void @sink(ptr %q)
  br label %latch
latch:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  %w = add <8 x i32> %v, %v
  store <8 x i32> %w, ptr %q
  ret void
}

attributes #0 = { "target-features"="+avx,+avx2" }
