define i64 @plain_add(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %a
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @plain_sub(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = sub i64 %iv, %a
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @commuted(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %a, %iv
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @chain8(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %u1 = add i64 %iv, %a
  %u2 = sub i64 %u1, %b
  %u3 = add i64 %u2, %a
  %u4 = sub i64 %u3, %b
  %u5 = add i64 %u4, %a
  %u6 = sub i64 %u5, %b
  %u7 = add i64 %u6, %a
  %next = sub i64 %u7, %b
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @chain9(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %u1 = add i64 %iv, %a
  %u2 = sub i64 %u1, %b
  %u3 = add i64 %u2, %a
  %u4 = sub i64 %u3, %b
  %u5 = add i64 %u4, %a
  %u6 = sub i64 %u5, %b
  %u7 = add i64 %u6, %a
  %u8 = sub i64 %u7, %b
  %next = add i64 %u8, %a
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @inside_step(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %step = mul i64 %a, 3
  %next = add i64 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @flagged_update(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add nsw i64 %iv, %a
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @flagged_start(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  %initial = add nsw i64 %start, %b
  br label %loop
loop:
  %iv = phi i64 [ %initial, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %a
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @flagged_step(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  %step = lshr exact i64 %a, 1
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @opaque_step(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  %step = sdiv exact i64 %a, %b
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}

define ptr @pointer(ptr %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi ptr [ %start, %entry ], [ %next, %loop ]
  %next = getelementptr i8, ptr %iv, i64 %a
  br i1 %again, label %loop, label %exit
exit:
  ret ptr %iv
}

define ptr @inbounds(ptr %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi ptr [ %start, %entry ], [ %next, %loop ]
  %next = getelementptr inbounds i8, ptr %iv, i64 %a
  br i1 %again, label %loop, label %exit
exit:
  ret ptr %iv
}

define i64 @duplicates(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %other = phi i64 [ %start, %entry ], [ %other_next, %loop ]
  %next = add i64 %iv, %a
  %other_next = add i64 %other, %a
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %other
}

define i8 @poison_counter() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 127, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]
  %next = add nsw i8 %iv, 1
  %index_next = add i8 %index, 1
  %again = icmp ult i8 %index_next, 2
  br i1 %again, label %loop, label %exit
exit:
  ret i8 -128
}

declare i64 @llvm.umax.i64(i64, i64) #0
attributes #0 = { nounwind speculatable willreturn memory(none) }
!0 = !{!"counter annotation"}
define i64 @harmless_metadata(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  %step = add i64 %a, 1, !annotation !0
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}
define i64 @call_attributes(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  %step = call i64 @llvm.umax.i64(i64 %a, i64 %b) #0
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}
define i64 @range_call(i64 %start, i64 %a, i64 %b, i1 %again) {
entry:
  %step = call range(i64 0, 128) i64 @llvm.umax.i64(i64 %a, i64 %b)
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %next = add i64 %iv, %step
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}
