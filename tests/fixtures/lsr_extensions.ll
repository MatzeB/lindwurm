define i16 @extensions(i8 %input, i16 %wide, i1 %again) {
entry:
  %z = zext i8 %input to i16
  %s = sext i8 %input to i16
  %truncated = trunc i16 %wide to i8
  %mask = and i16 %wide, 15
  %known = trunc i16 %mask to i8
  %product = mul i8 %known, 3
  %sum = add i8 %known, 70
  %difference = sub i8 40, %known
  %unknown_sum = add i8 %input, 7
  br label %loop
loop:
  %iv = phi i8 [ %input, %entry ], [ %next, %loop ]
  %extended = zext i8 %iv to i16
  %next = add i8 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i16 %extended
}
