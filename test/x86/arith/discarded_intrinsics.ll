; Intrinsics that leave no code: optimizer facts and markers. The compare
; that only feeds llvm.assume is not computed either.

declare void @llvm.assume(i1)
declare void @llvm.experimental.noalias.scope.decl(metadata)
declare void @llvm.sideeffect()
declare void @llvm.var.annotation.p0.p0(ptr, ptr, ptr, i32, ptr)

@.str = private constant [5 x i8] c"note\00"

define i32 @facts(ptr %p, i32 %n) {
  %positive = icmp sgt i32 %n, 0
  call void @llvm.assume(i1 %positive)
  call void @llvm.assume(i1 true) [ "align"(ptr %p, i64 8), "nonnull"(ptr %p) ]
  call void @llvm.experimental.noalias.scope.decl(metadata !0)
  call void @llvm.sideeffect()
  call void @llvm.var.annotation.p0.p0(ptr %p, ptr @.str, ptr @.str, i32 1, ptr null)
  %v = load i32, ptr %p
  %r = add i32 %v, %n
  ret i32 %r
}

!0 = !{!1}
!1 = distinct !{!1, !2}
!2 = distinct !{!2}
