declare i64 @unknown()
declare ptr @unknown_ptr()
declare void @consume(i64)

define i64 @local_bases(i64 %start, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %local = call i64 @unknown()
  %base = call ptr @unknown_ptr()
  %sum = add i64 %iv, %local
  %p = getelementptr i8, ptr %base, i64 %iv
  %loaded = load i64, ptr %p, align 1
  call void @consume(i64 %sum)
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %sum
}
