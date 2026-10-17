define i32 @f(ptr %p, i64 %n, i1 %skip) {
entry:
  br i1 %skip, label %done, label %loop
done:
  ret i32 0
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %a = getelementptr i32, ptr %p, i64 %i
  %loaded = load i32, ptr %a
  %i.next = add nuw nsw i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i32 %loaded
}
