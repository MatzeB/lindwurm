define i64 @products(i64 %a, i64 %b, i64 %c, i64 %start, ptr %base, i1 %choose) {
entry:
  %ab = mul i64 %a, %b
  %ac = mul i64 %a, %c
  %factored = add i64 %ab, %ac
  %nested = mul i64 %factored, %a
  %simple = add i64 %a, %ab
  %stride = mul i64 %b, %c
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %scaled = mul i64 %iv, %a
  %address = getelementptr i8, ptr %base, i64 %scaled
  %load = load i64, ptr %address
  %mixed = mul i64 %load, %a
  %badstride = mul i64 %iv, %load
  %next = add i64 %iv, %stride
  %quadratic = mul i64 %iv, %next
  br i1 %choose, label %loop, label %exit
exit:
  ret i64 %scaled
}
