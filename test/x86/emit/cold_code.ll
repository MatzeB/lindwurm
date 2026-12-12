; For cold_code_asm.mi: code a profile calls cold, at most 2 runs in training
; (!13, the 99.9999% cutoff), is compiled for size (doc/cold_code.md).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Training never ran it: neither the function nor its loop is padded.
define i64 @never(ptr %p, i64 %n) !prof !20 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %q = getelementptr inbounds i64, ptr %p, i64 %i
  %v = load i64, ptr %q, align 8
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done

done:
  ret i64 %sum
}

; The same function entered often: both are.
define i64 @often(ptr %p, i64 %n) !prof !21 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %q = getelementptr inbounds i64, ptr %p, i64 %i
  %v = load i64, ptr %q, align 8
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !22

done:
  ret i64 %sum
}

; An often entered function whose loop only a cold path reaches: the loop
; runs 20 rounds, but ran fewer than 3 in training. It is not padded.
define i64 @cold_loop(ptr %p, i64 %n) !prof !21 {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %none, label %loop, !prof !23

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %sum, %loop ]
  %q = getelementptr inbounds i64, ptr %p, i64 %i
  %v = load i64, ptr %q, align 8
  %sum = add i64 %s, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done, !prof !22

done:
  ret i64 %sum

none:
  ret i64 0
}

; Three failures end in the same store and return, on paths training never
; took: they share them, where a warm path has its own copy of the return.
define i32 @failures(ptr %p, i32 %x) !prof !21 {
entry:
  %a = icmp eq i32 %x, 11
  br i1 %a, label %fail1, label %next1, !prof !24

next1:
  %b = icmp eq i32 %x, 22
  br i1 %b, label %fail2, label %next2, !prof !24

next2:
  %c = icmp sgt i32 %x, 1000
  br i1 %c, label %big, label %small, !prof !25

big:
  call void @report(i32 4)
  br label %out

small:
  call void @report(i32 3)
  br label %out

fail1:
  call void @report(i32 1)
  store i32 7, ptr %p, align 4
  br label %out

fail2:
  call void @report(i32 2)
  store i32 7, ptr %p, align 4
  br label %out

out:
  %r = phi i32 [ 0, %big ], [ 0, %small ], [ -1, %fail1 ], [ -1, %fail2 ]
  ret i32 %r
}

; A sparse switch training never ran: 8 cases in a range of 40 are fewer
; than 40%, so it gets compares, not a table of 160 bytes.
define i32 @sparse(i32 %x) !prof !20 {
entry:
  switch i32 %x, label %other [
    i32 0, label %a
    i32 6, label %b
    i32 11, label %c
    i32 17, label %d
    i32 22, label %a
    i32 28, label %b
    i32 33, label %c
    i32 39, label %d
  ]

a:
  call void @report(i32 1)
  ret i32 1

b:
  call void @report(i32 20)
  ret i32 2

c:
  call void @report(i32 300)
  ret i32 3

d:
  call void @report(i32 4000)
  ret i32 4

other:
  ret i32 0
}

; Two paths of a function training never ran meet at its return, and stay
; on one: no copy of the epilogue. The call reads its target from memory, as
; the shorter form.
define i32 @joined(ptr %hook, i32 %x) !prof !20 {
entry:
  %zero = icmp eq i32 %x, 0
  br i1 %zero, label %hooked, label %plain

hooked:
  %f = load ptr, ptr %hook, align 8
  call void %f(i32 1)
  br label %out

plain:
  call void @report(i32 20)
  br label %out

out:
  %r = phi i32 [ 1, %hooked ], [ 2, %plain ]
  ret i32 %r
}

; 100 bytes take seven moves in a warm function; here they are a call, as
; more than four are.
define void @copied(ptr %to, ptr %from) !prof !20 {
  call void @llvm.memcpy.p0.p0.i64(ptr %to, ptr %from, i64 100, i1 false)
  ret void
}

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @report(i32)

!llvm.module.flags = !{!0}
!0 = !{i32 1, !"ProfileSummary", !1}
!1 = !{!2, !3, !4, !5, !6, !7, !8, !9}
!2 = !{!"ProfileFormat", !"InstrProf"}
!3 = !{!"TotalCount", i64 20000000}
!4 = !{!"MaxCount", i64 5000000}
!5 = !{!"MaxInternalCount", i64 5000000}
!6 = !{!"MaxFunctionCount", i64 100000}
!7 = !{!"NumCounts", i64 9}
!8 = !{!"NumFunctions", i64 7}
!9 = !{!"DetailedSummary", !10}
!10 = !{!11, !12, !13}
!11 = !{i32 10000, i64 5000000, i32 1}
!12 = !{i32 990000, i64 1000000, i32 4}
!13 = !{i32 999999, i64 2, i32 9}
!20 = !{!"function_entry_count", i64 0}
!21 = !{!"function_entry_count", i64 100000}
!22 = !{!"branch_weights", i32 1900, i32 100}
!23 = !{!"branch_weights", i32 2000000000, i32 0}
!24 = !{!"branch_weights", i32 0, i32 100000}
!25 = !{!"branch_weights", i32 50000, i32 50000}
