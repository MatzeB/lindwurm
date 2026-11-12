; An irreducible loop entered at both of its blocks, as a profile annotates
; it: !irr_loop gives the count of entries into each header, which llvm2mir
; keeps as the block's irr_loop_weight (irr_loop_weight.mi).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @irreducible(i1 %c, i32 %n) {
entry:
  br i1 %c, label %a, label %b, !prof !0

a:
  %i = phi i32 [ 0, %entry ], [ %j1, %b ]
  %i1 = add i32 %i, 1
  %ca = icmp slt i32 %i1, %n
  br i1 %ca, label %b, label %exit, !prof !1, !irr_loop !2

b:
  %j = phi i32 [ 0, %entry ], [ %i1, %a ]
  %j1 = add i32 %j, 2
  %cb = icmp slt i32 %j1, %n
  br i1 %cb, label %a, label %exit, !prof !1, !irr_loop !3

exit:
  %r = phi i32 [ %i1, %a ], [ %j1, %b ]
  ret i32 %r
}

!0 = !{!"branch_weights", i32 1, i32 3}
!1 = !{!"branch_weights", i32 99, i32 1}
!2 = !{!"loop_header_weight", i64 100}
!3 = !{!"loop_header_weight", i64 300}
