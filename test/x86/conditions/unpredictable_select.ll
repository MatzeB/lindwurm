; folly's sorted_vector_branch_free_bounds: a binary search whose comparison
; is `__builtin_unpredictable`, so the select stays a conditional move.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @lower_bound(ptr %base, i64 %n, i32 %key) {
entry:
  %more = icmp ugt i64 %n, 1
  br i1 %more, label %loop, label %done

loop:
  %count = phi i64 [ %rest, %loop ], [ %n, %entry ]
  %first = phi ptr [ %next, %loop ], [ %base, %entry ]
  %half = lshr i64 %count, 1
  %middle = getelementptr inbounds [4 x i8], ptr %first, i64 %half
  %probe = load i32, ptr %middle, align 4
  %less = icmp ult i32 %probe, %key
  %next = select i1 %less, ptr %middle, ptr %first, !unpredictable !0
  %rest = sub i64 %count, %half
  %again = icmp ugt i64 %rest, 1
  br i1 %again, label %loop, label %done

done:
  %found = phi ptr [ %base, %entry ], [ %next, %loop ]
  %end = ptrtoint ptr %found to i64
  %start = ptrtoint ptr %base to i64
  %bytes = sub i64 %end, %start
  %index = ashr exact i64 %bytes, 2
  %last = load i32, ptr %found, align 4
  %below = icmp ult i32 %last, %key
  %step = zext i1 %below to i64
  %result = add nsw i64 %index, %step
  ret i64 %result
}

!0 = !{}
