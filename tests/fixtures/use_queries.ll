@anchor = global i8 0
@replacement = global i8 0
@slot = global ptr @anchor
@offset = global ptr getelementptr (i8, ptr @anchor, i64 1)
@alias = alias i8, ptr @anchor
declare void @callee(ptr, ptr)
declare void @llvm.dbg.value(metadata, metadata, metadata)
define void @f() prefix ptr @anchor {
entry:
  call void @callee(ptr @anchor, ptr @anchor)
  call void @llvm.dbg.value(metadata ptr @anchor, metadata !0, metadata !DIExpression())
  #dbg_value(ptr @anchor, !0, !DIExpression(), !1)
  ret void, !annotation !2
}
!0 = !{!"variable"}
!1 = !{!"location"}
!2 = !{ptr @anchor}
