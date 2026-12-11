target triple = "x86_64-unknown-linux-gnu"

define void @first() {
  ret void
}

define i32 @second() {
  ret i32 7
}

!llvm.ident = !{!0, !1, !0, !2, !3}
!0 = !{!"first"}
!1 = !{!"quote\22, slash\5C, tab\09, lf\0A, cr\0D, bs\08, ff\0C, nul\00, bytes \FF\C3\A9"}
!2 = distinct !{!"first"}
!3 = !{!""}
