define i64 @flagged(i8 %start, i8 %stride, i8 %scale, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ %start, %entry ], [ %next, %loop ]
  %sum = add nsw i8 %iv, 3
  %sub = sub nsw i8 %iv, 2
  %product = mul nsw i8 %iv, 4
  %symbolic = mul nuw i8 %iv, %scale
  %shift = shl nuw i8 %iv, 2
  %unsigned_const = add nuw i8 %iv, -1
  %signed = sext i8 %iv to i64
  %unsigned = zext i8 %iv to i64
  %sum_wide = sext i8 %sum to i64
  %sub_wide = sext i8 %sub to i64
  %product_wide = sext i8 %product to i64
  %symbolic_wide = zext i8 %symbolic to i64
  %shift_wide = zext i8 %shift to i64
  %constant_wide = zext i8 %unsigned_const to i64
  %wrong_flag = add nuw i8 %iv, 1
  %wrong_wide = sext i8 %wrong_flag to i64
  %next = add nuw nsw i8 %iv, %stride
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %signed
}

define i64 @bounded(i8 %n) {
entry:
  %bound = and i8 %n, 15
  br label %loop
loop:
  %iv = phi i8 [ 3, %entry ], [ %next, %loop ]
  %doubled = mul i8 %iv, 3
  %complement = xor i8 %iv, -1
  %signed = sext i8 %iv to i64
  %unsigned = zext i8 %iv to i64
  %product_wide = sext i8 %doubled to i64
  %complement_wide = sext i8 %complement to i64
  %next = add i8 %iv, 2
  %go = icmp ult i8 %next, %bound
  br i1 %go, label %loop, label %exit
exit:
  ret i64 %signed
}

define i64 @falling_bounded() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 100, %entry ], [ %next, %loop ]
  %signed = sext i8 %iv to i64
  %unsigned = zext i8 %iv to i64
  %next = sub i8 %iv, 2
  %go = icmp ugt i8 %next, 90
  br i1 %go, label %loop, label %exit
exit:
  ret i64 %signed
}

define i64 @flagged_falling(i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 100, %entry ], [ %next, %loop ]
  %unsigned = zext i8 %iv to i64
  %next = sub nuw i8 %iv, 2
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %unsigned
}

define i64 @sign_boundary() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 120, %entry ], [ %next, %loop ]
  %signed = sext i8 %iv to i64
  %unsigned = zext i8 %iv to i64
  %next = add i8 %iv, 1
  %go = icmp ult i8 %next, 140
  br i1 %go, label %loop, label %exit
exit:
  ret i64 %signed
}

define i64 @nested_extension(i1 %again) {
entry:
  br label %outer
outer:
  %i = phi i8 [ 0, %entry ], [ %i_next, %latch ]
  br label %inner
inner:
  %j = phi i8 [ 0, %outer ], [ %j_next, %inner ]
  %signed = sext i8 %i to i64
  %unsigned = zext i8 %i to i64
  %j_next = add nuw i8 %j, 1
  br i1 %again, label %inner, label %latch
latch:
  %i_next = add i8 %i, 1
  %go = icmp ult i8 %i_next, 5
  br i1 %go, label %outer, label %exit
exit:
  ret i64 %signed
}

define i64 @cast_chain(i8 %a, i64 %wide, i1 %again) {
entry:
  br label %loop
loop:
  %z = zext i8 %a to i16
  %sz = sext i16 %z to i64
  %s = sext i8 %a to i16
  %ss = sext i16 %s to i64
  %zs = zext i16 %s to i64
  %narrow = trunc i64 %wide to i8
  %restored = sext i8 %narrow to i64
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %restored
}
