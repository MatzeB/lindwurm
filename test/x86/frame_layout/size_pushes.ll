; Which callee-saved registers frame layout pushes (doc/x86_isel.md,
; "Pushing callee-saved registers"). Each function needs its frame at the
; entry for the first call, and saves three registers only on the path
; into the loop. Compiled for speed (@speed) they are pushed only where
; their stores run as often as frame setup. Compiled for size without a
; profile, every save is pushed (@size, @cold), also where most calls
; return early. With a profile (`function_entry_count`), a function
; compiled for size pushes where at most half of frame setup's weight
; returns without the stores (@size_rare_exit, not @size_common_exit);
; the `cold` attribute alone, which a profile adds itself, changes nothing
; then (@cold_profiled). A count of 0, a function training never entered,
; is a profile as well (@size_never_entered). In @shared_return the early exit and the loop
; leave through one return block too large to copy: only the early
; exit's share of it returns unsaved. @landing_pad pushes with an early
; exit and a landing pad: the unwind rows follow the pushes and pops.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @g(i64)
declare i64 @h(i64, i64, i64)
declare i32 @__gxx_personality_v0(...)
declare void @drop(ptr)

define i64 @speed(i64 %n, i64 %a, i64 %b)  {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !1

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

define i64 @size(i64 %n, i64 %a, i64 %b) optsize {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !2

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

define i64 @cold(i64 %n, i64 %a, i64 %b) cold {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !2

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

define i64 @size_rare_exit(i64 %n, i64 %a, i64 %b) optsize !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !1

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

define i64 @size_common_exit(i64 %n, i64 %a, i64 %b) optsize !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !2

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

define i64 @cold_profiled(i64 %n, i64 %a, i64 %b) cold !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !2

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

define i64 @shared_return(i64 %n, i64 %a, i64 %b) optsize !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %ret, label %loop, !prof !5

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  br label %ret

ret:
  %x = phi i64 [ %c, %entry ], [ %r, %done ]
  %m = mul i64 %x, %a
  %y = xor i64 %m, %b
  %z = shl i64 %y, 3
  %w = sub i64 %z, %x
  ret i64 %w
}

; The early exit returns more than half of the entries without a store, so
; the half rule refuses the pushes. @early_loop takes the same path through
; a loop, and @early_irreducible through an irreducible loop entered by
; either of its blocks: a path that runs a loop first counts as saved, so
; both push.
define i64 @early_straight(i64 %n, i64 %a, i64 %b) optsize !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !6

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  %d = mul i64 %c, 7
  ret i64 %d
}

define i64 @early_loop(i64 %n, i64 %a, i64 %b) optsize !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %scan, label %loop, !prof !6

scan:
  %j = phi i64 [ %c, %entry ], [ %j2, %scan ]
  %t = phi i64 [ 0, %entry ], [ %t2, %scan ]
  %t2 = add i64 %t, %j
  %j2 = add i64 %j, 1
  %neg = icmp slt i64 %j2, 0
  br i1 %neg, label %scan, label %out, !prof !7

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %t2
}

define i64 @early_irreducible(i64 %n, i64 %a, i64 %b) optsize !prof !4 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %split, label %loop, !prof !6

split:
  %odd = trunc i64 %c to i1
  br i1 %odd, label %left, label %right, !prof !8

left:
  %l = phi i64 [ %c, %split ], [ %r2, %right ]
  %l2 = add i64 %l, 3
  %lneg = icmp slt i64 %l2, 0
  br i1 %lneg, label %right, label %out, !prof !7

right:
  %r = phi i64 [ %c, %split ], [ %l2, %left ]
  %r2 = add i64 %r, 5
  %rneg = icmp slt i64 %r2, 0
  br i1 %rneg, label %left, label %out, !prof !7

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %rr = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %rr

out:
  %o = phi i64 [ %l2, %left ], [ %r2, %right ]
  ret i64 %o
}

define i64 @landing_pad(i64 %n, i64 %a, i64 %b) optsize personality ptr @__gxx_personality_v0 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !2

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %cont ]
  %s = phi i64 [ 0, %entry ], [ %sum, %cont ]
  %v = invoke i64 @g(i64 %i)
          to label %cont unwind label %pad

cont:
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

pad:
  %lp = landingpad { ptr, i32 } cleanup
  %e = extractvalue { ptr, i32 } %lp, 0
  call void @drop(ptr %e)
  resume { ptr, i32 } %lp

out:
  ret i64 %c
}

define i64 @size_never_entered(i64 %n, i64 %a, i64 %b) optsize !prof !9 {
entry:
  %c = call i64 @g(i64 %n)
  %small = icmp slt i64 %c, 0
  br i1 %small, label %out, label %loop, !prof !2

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %v = call i64 @g(i64 %i)
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !3

done:
  %r = call i64 @h(i64 %sum, i64 %a, i64 %b)
  ret i64 %r

out:
  ret i64 %c
}

!1 = !{!"branch_weights", i32 1, i32 9}
!2 = !{!"branch_weights", i32 9, i32 1}
!3 = !{!"branch_weights", i32 99, i32 1}
!4 = !{!"function_entry_count", i64 100}
!5 = !{!"branch_weights", i32 4, i32 6}
!6 = !{!"branch_weights", i32 6, i32 4}
!7 = !{!"branch_weights", i32 97, i32 3}
!8 = !{!"branch_weights", i32 1, i32 1}
!9 = !{!"function_entry_count", i64 0}
