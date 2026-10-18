@g = internal global [4096 x i8] zeroinitializer
@external = external global i8

define i64 @reuse(i64 %start, i64 %limit, i64 %invariant, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %scaled = mul i64 %iv, 8
  %sum = add i64 %scaled, %invariant
  %offset = add i64 %sum, 12
  %address = getelementptr i8, ptr @g, i64 %offset
  %load = load i8, ptr %address
  %other = getelementptr i8, ptr @external, i64 %scaled
  %load_other = load i8, ptr %other
  %outside = mul i64 %iv, 3
  %next = add i64 %iv, 4
  %stop = icmp eq i64 %next, %limit
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %outside
}

define void @symbols(i64 %start, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %local_address = getelementptr i8, ptr @g, i64 %iv
  %local_load = load i8, ptr %local_address
  %external_address = getelementptr i8, ptr @external, i64 %iv
  %external_load = load i8, ptr %external_address
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
