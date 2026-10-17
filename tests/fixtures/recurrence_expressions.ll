define i64 @f(i64 %start, i64 %stride, i64 %limit, ptr %base) {
entry:
  %outside = add i64 %start, 7
  br label %loop
loop:
  %iv = phi i64 [ %outside, %entry ], [ %next, %loop ]
  %scaled = mul i64 %iv, 4
  %offset = sub i64 %scaled, %start
  %address = getelementptr i8, ptr %base, i64 %offset
  %pointer = ptrtoint ptr %address to i64
  %difference = sub i64 %pointer, %pointer
  %narrow = trunc i64 %offset to i32
  %complement = xor i64 %offset, -1
  %first = add i64 %iv, %stride
  %next = add i64 %first, 3
  %load = load i64, ptr %address
  %varying = add i64 %load, %iv
  %stop = icmp eq i64 %next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %next
}
