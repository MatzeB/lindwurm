define i64 @quotients(i64 %a, i64 %b, ptr %base, i1 %choose) {
entry:
  %outside = add i64 %a, 9
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %divide = udiv i64 %outside, 3
  %shift = lshr i64 %a, 4
  %window = and i64 %a, 240
  %low = and i64 %a, 255
  %top = and i64 %a, -9223372036854775808
  %all = and i64 %a, -1
  %zero = and i64 %a, 0
  %byone = udiv i64 %a, 1
  %negative_divisor = udiv i64 %a, -1
  %constant = udiv i64 -1, 3
  %constant_mask = and i64 -3, 60
  %nested = udiv i64 %shift, 7
  %mixed = mul i64 %divide, %b
  %scaled = mul i64 %iv, %window
  %address = getelementptr i8, ptr %base, i64 %scaled
  %badmask = and i64 %a, 5
  %vardiv = udiv i64 %a, %b
  %divzero = udiv i64 %a, 0
  %badshift = lshr i64 %a, 64
  %varying = lshr i64 %iv, 1
  %next = add i64 %iv, %divide
  br i1 %choose, label %loop, label %exit
exit:
  ret i64 %scaled
}

define i16 @narrow(i16 %a, i1 %choose) {
entry:
  %wide = mul i16 %a, 256
  br label %loop
loop:
  %zero = and i16 %wide, 255
  br i1 %choose, label %loop, label %exit
exit:
  ret i16 %zero
}
