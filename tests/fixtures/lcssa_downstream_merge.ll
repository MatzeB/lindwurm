define i32 @f(i32 %which) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %next = add i32 %i, 1
  switch i32 %which, label %loop [i32 0, label %a i32 1, label %a i32 2, label %b]
a:
  %early = add i32 %next, 1
  br label %join
b:
  br label %join
join:
  ret i32 %next
}
