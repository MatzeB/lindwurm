target datalayout = "e-i64:64"
%pair = type { [4 x i32], i64 }

define void @f(ptr %p, i64 %i, i64 %j, i1 %c) {
entry:
  br label %loop
loop:
  %a = getelementptr %pair, ptr %p, i64 %i, i32 0, i64 %j
  store i32 1, ptr %a
  br i1 %c, label %exit, label %loop
exit:
  ret void
}
