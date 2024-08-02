define i32 @foob(i32 %a, i32 %b) {
  %cond = icmp ugt i32 %a, %b
  br i1 %cond, label %e0, label %e1

e0:
  ret i32 42

e1:
  ret i32 5
}
