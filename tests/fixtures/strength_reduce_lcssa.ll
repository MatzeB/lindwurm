define i64 @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [5, %entry], [%i.next, %loop]
  %a = getelementptr i64, ptr %p, i64 %i
  %x = load i64, ptr %a
  %c = icmp slt i64 %x, 0
  %i.next = add i64 %i, 3
  br i1 %c, label %exit, label %loop
exit:
  %r = mul i64 %i.next, 7
  ret i64 %r
}
