; Unflagged arithmetic; the iteration counter bounds the loop independently.
define i1 @collapse(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %next, %loop ]
  %count = phi i8 [ 0, %entry ], [ %count.next, %loop ]
  %test = icmp eq i8 %iv, 0
  %next = add i8 %iv, 64
  %count.next = add i8 %count, 1
  %again = icmp ult i8 %count.next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i1 %test
}

define i8 @bounded() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %next, %loop ]
  %next = add i8 %iv, 1
  %again = icmp ult i8 %next, 32
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %iv
}

define i8 @post_boundary() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 0, %entry ], [ %next, %loop ]
  %next = add i8 %iv, 1
  %again = icmp ult i8 %next, 64
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %iv
}

define i8 @countdown() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 5, %entry ], [ %next, %loop ]
  %next = sub i8 %iv, 1
  %again = icmp ne i8 %next, 0
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %iv
}

define i8 @unknown(i8 %start, i8 %step, i1 %again, ptr %pointer) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ %start, %entry ], [ %next, %loop ]
  %next = add i8 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %iv
}

define i1 @bounded_compare(i8 %n) {
entry:
  %small = icmp ult i8 %n, 17
  br i1 %small, label %preheader, label %fallback
preheader:
  br label %loop
loop:
  %iv = phi i8 [ 0, %preheader ], [ %next, %loop ]
  %test = icmp eq i8 %iv, 7
  %next = add i8 %iv, 1
  %again = icmp ult i8 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i1 %test
fallback:
  ret i1 false
}
