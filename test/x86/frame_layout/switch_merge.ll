target triple = "x86_64-unknown-linux-gnu"
@k = external global [64 x i8]
@k2 = external global [64 x i8]
declare ptr @g(i32)
declare void @use(ptr, ptr)
define void @dispatch(i32 %op, ptr %p, ptr %q) {
entry:
 switch i32 %op, label %d [
  i32 0, label %c0
  i32 1, label %c1
  i32 2, label %c2
  i32 3, label %c3
  i32 4, label %c4
  i32 5, label %c5
  i32 6, label %c6
  i32 7, label %c7
  i32 8, label %c8
  i32 9, label %c9
  i32 10, label %c10
  i32 11, label %c11
  i32 12, label %c12
  i32 13, label %c13
 ], !prof !0
c0:
 br label %exit
c1:
 br label %exit
c2:
 br label %exit
c3:
 br label %exit
c4:
 br label %exit
c5:
 br label %exit
c6:
 %v6 = call ptr @g(i32 6)
 br label %exit
c7:
 br label %exit
c8:
 br label %exit
c9:
 br label %exit
c10:
 br label %exit
c11:
 br label %exit
c12:
 br label %exit
c13:
 %v13 = call ptr @g(i32 13)
 br label %exit
d:
 br label %exit
exit:
 %r = phi ptr [ @k, %c0 ], [ @k, %c1 ], [ @k, %c2 ], [ @k, %c3 ], [ @k2, %c4 ], [ @k2, %c5 ], [ %v6, %c6 ], [ @k, %c7 ], [ @k, %c8 ], [ @k, %c9 ], [ @k, %c10 ], [ @k2, %c11 ], [ @k2, %c12 ], [ %v13, %c13 ], [ null, %d ]
 store ptr %r, ptr %p, align 8
 call void @use(ptr %p, ptr %r)
 ret void
}

!0 = !{!"branch_weights", i32 2, i32 4, i32 3, i32 6, i32 7, i32 4, i32 2, i32 3, i32 5, i32 2, i32 3, i32 3, i32 4, i32 3, i32 1}
