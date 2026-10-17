define float @f(i1 %condition, float %x, float %y) {
entry:
  br i1 %condition, label %join, label %join
join:
  %result = phi nnan float [ %x, %entry ], [ %x, %entry ], !annotation !0, !custom !1
  ret float %result
  uselistorder float %x, { 1, 0 }
}
!0 = !{!"keep annotation"}
!1 = !{!"keep caller-managed metadata"}
