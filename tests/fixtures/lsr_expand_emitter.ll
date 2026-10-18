define i64 @arithmetic(i64 %a, i64 %b, ptr %base, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %a, %entry ], [ %next, %loop ]
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %next
}

define i64 @local_step(ptr %p, i64 %start, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %latch ]
  br label %latch
latch:
  %loaded = load i64, ptr %p
  %scaled = mul i64 %loaded, 4
  %next = add i64 %iv, %scaled
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}
