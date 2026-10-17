define i32 @f(i1 %condition) {
entry:
  br label %exit
dead_a:
  %a = phi i32 [ %b, %dead_b ]
  br label %dead_b
dead_b:
  %b = add i32 %a, 1
  #dbg_value(i32 0, !0, !DIExpression(), !1)
  br i1 %condition, label %dead_a, label %exit
exit:
  ret i32 7
}
!0 = !{!"variable"}
!1 = !{!"location"}
