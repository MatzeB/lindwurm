define i32 @redirect(i8 %tag, i32 %x, i32 %y) {
entry:
  switch i8 %tag, label %old [ i8 0, label %new i8 1, label %old i8 2, label %old ], !prof !0, !annotation !1
old:
  %p = phi i32 [ %x, %entry ], [ %x, %entry ], [ %x, %entry ]
  ret i32 %p
new:
  %q = phi i32 [ %y, %entry ]
  ret i32 %q
  uselistorder i32 %x, { 2, 0, 1 }
}
!0 = !{!"branch_weights", i32 1, i32 2, i32 3, i32 4}
!1 = !{!"keep annotation"}
