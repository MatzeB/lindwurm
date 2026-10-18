; A non-unit step can wrap before reaching a perfectly representable bound.
define void @overshoot() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %next, %latch ]
  %go = icmp ult i8 %iv, 250
  br i1 %go, label %latch, label %exit
latch:
  %next = add i8 %iv, 100
  br label %loop
exit:
  ret void
}

; The exit test on fast does not run on paths through slow.
define void @bypass(i1 %choose) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %a, %fast ], [ %b, %slow ]
  br i1 %choose, label %fast, label %slow
fast:
  %a = add i8 %iv, 1
  %go = icmp ult i8 %a, 3
  br i1 %go, label %loop, label %exit
slow:
  %b = add i8 %iv, 1
  br label %loop
exit:
  ret void
}
