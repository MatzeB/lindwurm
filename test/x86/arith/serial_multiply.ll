target triple = "x86_64-unknown-linux-gnu"

define i32 @serial_mix(i32 %seed, i32 %n) #0 {
entry:
  br label %loop
loop:
  %x = phi i32 [ %seed, %entry ], [ %next, %loop ]
  %i = phi i32 [ 0, %entry ], [ %inc, %loop ]
  %product = mul i32 %x, 1025
  %high = lshr i32 %product, 13
  %mixed = xor i32 %product, %high
  %next = mul i32 %mixed, 24575
  %inc = add i32 %i, 1
  %done = icmp uge i32 %inc, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %next
}

define i32 @serial_mix_small(i32 %seed, i32 %n) #1 {
entry:
  br label %loop
loop:
  %x = phi i32 [ %seed, %entry ], [ %next, %loop ]
  %i = phi i32 [ 0, %entry ], [ %inc, %loop ]
  %product = mul i32 %x, 1025
  %high = lshr i32 %product, 13
  %mixed = xor i32 %product, %high
  %next = mul i32 %mixed, 24575
  %inc = add i32 %i, 1
  %done = icmp uge i32 %inc, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %next
}

define i32 @single_mix(i32 %x) #0 {
  %product = mul i32 %x, 1025
  %high = lshr i32 %product, 13
  %mixed = xor i32 %product, %high
  %next = mul i32 %mixed, 24575
  ret i32 %next
}

attributes #0 = { "target-cpu"="x86-64" "tune-cpu"="znver5" }
attributes #1 = { optsize "target-cpu"="x86-64" "tune-cpu"="znver5" }
