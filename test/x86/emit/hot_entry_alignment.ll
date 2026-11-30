; For hot_entry_alignment_asm.mi: functions a profile enters at least as
; often as its summary calls hot (!5, 1000000 at the 99% cutoff) get their
; entry aligned so that the code every entry runs stays within one 64-byte
; line, where it fits: @count, a recursion. @count_rare has the same body
; but is entered rarely; @sum_large is entered as often but its hot path
; does not fit.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @count(i32 %n) !prof !20 {
entry:
  %small = icmp slt i32 %n, 2
  br i1 %small, label %done, label %recurse, !prof !22

recurse:
  %a = add i32 %n, -1
  %r1 = call i32 @count(i32 %a)
  %b = add i32 %n, -2
  %r2 = call i32 @count(i32 %b)
  %s = add i32 %r1, %r2
  ret i32 %s

done:
  ret i32 1
}

define i32 @count_rare(i32 %n) !prof !21 {
entry:
  %small = icmp slt i32 %n, 2
  br i1 %small, label %done, label %recurse, !prof !22

recurse:
  %a = add i32 %n, -1
  %r1 = call i32 @count_rare(i32 %a)
  %b = add i32 %n, -2
  %r2 = call i32 @count_rare(i32 %b)
  %s = add i32 %r1, %r2
  ret i32 %s

done:
  ret i32 1
}

define i64 @sum_large(ptr %p) !prof !20 {
entry:
  %p1 = getelementptr inbounds i64, ptr %p, i64 1
  %p2 = getelementptr inbounds i64, ptr %p, i64 2
  %p3 = getelementptr inbounds i64, ptr %p, i64 3
  %p4 = getelementptr inbounds i64, ptr %p, i64 4
  %p5 = getelementptr inbounds i64, ptr %p, i64 5
  %p6 = getelementptr inbounds i64, ptr %p, i64 6
  %p7 = getelementptr inbounds i64, ptr %p, i64 7
  %v0 = load i64, ptr %p, align 8
  %v1 = load i64, ptr %p1, align 8
  %v2 = load i64, ptr %p2, align 8
  %v3 = load i64, ptr %p3, align 8
  %v4 = load i64, ptr %p4, align 8
  %v5 = load i64, ptr %p5, align 8
  %v6 = load i64, ptr %p6, align 8
  %v7 = load i64, ptr %p7, align 8
  %m0 = mul i64 %v0, %v1
  %m1 = mul i64 %v2, %v3
  %m2 = mul i64 %v4, %v5
  %m3 = mul i64 %v6, %v7
  %x0 = xor i64 %m0, %m1
  %x1 = xor i64 %m2, %m3
  %x2 = add i64 %x0, %x1
  %y0 = mul i64 %x2, %v0
  %y1 = mul i64 %y0, %v3
  %y2 = xor i64 %y1, %m2
  %y3 = mul i64 %y2, %v5
  store i64 %x2, ptr %p, align 8
  store i64 %x0, ptr %p1, align 8
  store i64 %x1, ptr %p2, align 8
  store i64 %y0, ptr %p3, align 8
  store i64 %y1, ptr %p4, align 8
  store i64 %y2, ptr %p5, align 8
  ret i64 %y3
}

!llvm.module.flags = !{!0}

!0 = !{i32 1, !"ProfileSummary", !1}
!1 = !{!2, !3, !4, !5, !6, !7, !8, !9, !10, !11}
!2 = !{!"ProfileFormat", !"InstrProf"}
!3 = !{!"TotalCount", i64 4000000}
!4 = !{!"MaxCount", i64 2000000}
!5 = !{!"MaxInternalCount", i64 2000000}
!6 = !{!"MaxFunctionCount", i64 2000000}
!7 = !{!"NumCounts", i64 6}
!8 = !{!"NumFunctions", i64 3}
!9 = !{!"IsPartialProfile", i64 0}
!10 = !{!"PartialProfileRatio", double 0.000000e+00}
!11 = !{!"DetailedSummary", !12}
!12 = !{!13, !14, !15}
!13 = !{i32 10000, i64 2000000, i32 1}
!14 = !{i32 990000, i64 1000000, i32 3}
!15 = !{i32 999999, i64 10, i32 6}
!20 = !{!"function_entry_count", i64 2000000}
!21 = !{!"function_entry_count", i64 10}
!22 = !{!"branch_weights", i32 1000000, i32 1000000}
