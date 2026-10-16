%pair = type { i32, [4 x i64] }

define void @f(ptr %p, i64 %i, i1 %c) {
entry:
  br label %loop
loop:
  %a = getelementptr %pair, ptr %p, i64 %i, i32 1, i64 2
  store i64 1, ptr %a
  br i1 %c, label %exit, label %loop
exit:
  ret void
}
