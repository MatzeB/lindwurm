define i32 @records(i32 %x, ptr %p) {
entry:
  #dbg_value(i32 %later, !1, !DIExpression(), !2)
  %later = add i32 %x, 1
  #dbg_declare(ptr %p, !1, !DIExpression(DW_OP_plus_uconst, 8), !2)
  #dbg_value(!DIArgList(i32 %x, i32 %later), !1, !DIExpression(DW_OP_LLVM_arg, 0), !2)
  #dbg_label(!3, !2)
  #dbg_value(!DIArgList(i32 %x, i32 %sum), !1, !DIExpression(DW_OP_LLVM_arg, 1), !2)
  #dbg_assign(i32 7, !1, !DIExpression(), !4, ptr %p, !DIExpression(), !2)
  %sum = add i32 %later, %x
  ret i32 %sum
}
!1 = !{!"variable"}
!2 = !{!"location"}
!3 = !{!"label"}
!4 = distinct !DIAssignID()
