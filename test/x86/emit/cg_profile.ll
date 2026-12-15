; The CG Profile module flag becomes .cg_profile directives after the
; globals, as llc writes them: endpoints read through pointer casts, an
; edge with a null endpoint left out, counts unsigned.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@counter = global i32 0

declare void @external()

define internal void @hot_b() {
  ret void
}

define void @hot_a() {
  call void @hot_b()
  call void @external()
  ret void
}

define i32 @main() {
  call void @hot_a()
  ret i32 0
}

!llvm.module.flags = !{!0}
!0 = !{i32 5, !"CG Profile", !1}
!1 = distinct !{!2, !3, !4, !5, !6}
!2 = !{ptr @main, ptr @hot_a, i64 100000}
!3 = !{ptr @hot_a, ptr @hot_b, i64 -1}
!4 = !{ptr @hot_a, ptr addrspacecast (ptr addrspace(1) addrspacecast (ptr @external to ptr addrspace(1)) to ptr), i64 7}
!5 = !{ptr @main, null, i64 5}
!6 = !{null, ptr @hot_b, i64 5}
