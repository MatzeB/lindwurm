define i32 @f(i32 %which, i32 %x, i32 %y, i32 %z) {
entry:
  switch i32 %which, label %right [i32 0, label %left i32 1, label %skip]
left:
  switch i32 %which, label %join [i32 2, label %join], !prof !0
right:
  br label %join
skip:
  br label %join
join:
  %varied = phi i32 [%x, %left], [%x, %left], [%y, %right], [%z, %skip], !custom !{}
  %common = phi i32 [%x, %left], [%x, %left], [%x, %right], [%z, %skip]
  ret i32 %varied
}
!0 = !{!"branch_weights", i32 3, i32 7}
