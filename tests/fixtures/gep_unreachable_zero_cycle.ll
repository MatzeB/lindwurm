define void @f() {
entry:
  ret void
dead:
  %a = getelementptr i32, ptr %b, i64 0
  %b = getelementptr i32, ptr %a, i64 0
  ret void
}
