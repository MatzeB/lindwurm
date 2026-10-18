declare i16 @llvm.smax.i16(i16, i16)

define i64 @affine(i64 %start, i64 %step, i8 %n, i64 %scale) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]
  %scaled = mul i64 %iv, %scale
  %answer = sub i64 %scaled, 17
  %next = add i64 %iv, %step
  %index_next = add i8 %index, 1
  %again = icmp ult i8 %index_next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %answer
}

define i16 @complex(i8 %start, i8 %step, i8 %n, i16 %x) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ %start, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]
  %small = trunc i8 %iv to i4
  %signed = sext i4 %small to i16
  %unsigned = zext i8 %iv to i16
  %quotient = udiv i16 %unsigned, 3
  %maximum = call i16 @llvm.smax.i16(i16 %signed, i16 %x)
  %product = mul i16 %maximum, %unsigned
  %negative = mul i16 %signed, -3
  %sum = add i16 %product, %negative
  %answer = add i16 %sum, %quotient
  %next = add i8 %iv, %step
  %index_next = add i8 %index, 1
  %again = icmp ult i8 %index_next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i16 %answer
}

define ptr @address(ptr %base, i64 %start, i64 %step, i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]
  %scaled = mul i64 %iv, 5
  %offset = add i64 %scaled, 13
  %answer = getelementptr i8, ptr %base, i64 %offset
  %next = add i64 %iv, %step
  %index_next = add i8 %index, 1
  %again = icmp ult i8 %index_next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret ptr %answer
}

define i64 @nested(i64 %start, i64 %step, i8 %n, i8 %m, i64 %scale) {
entry:
  br label %outer
outer:
  %i = phi i64 [ %start, %entry ], [ %i_next, %latch ]
  %outer_index = phi i8 [ 0, %entry ], [ %outer_next, %latch ]
  br label %inner
inner:
  %j = phi i64 [ 3, %outer ], [ %j_next, %inner ]
  %inner_index = phi i8 [ 0, %outer ], [ %inner_next, %inner ]
  %sum = add i64 %i, %j
  %product = mul i64 %sum, %scale
  %negative = mul i64 %i, -3
  %answer = add i64 %product, %negative
  %j_next = add i64 %j, 2
  %inner_next = add i8 %inner_index, 1
  %inner_again = icmp ult i8 %inner_next, %m
  br i1 %inner_again, label %inner, label %latch
latch:
  %i_next = add i64 %i, %step
  %outer_next = add i8 %outer_index, 1
  %outer_again = icmp ult i8 %outer_next, %n
  br i1 %outer_again, label %outer, label %exit
exit:
  ret i64 %answer
}

define ptr @pointer_nested(ptr %base, i64 %start, i8 %n, i8 %m) {
entry:
  br label %outer
outer:
  %p = phi ptr [ %base, %entry ], [ %p_next, %latch ]
  %i = phi i64 [ %start, %entry ], [ %i_next, %latch ]
  %outer_index = phi i8 [ 0, %entry ], [ %outer_next, %latch ]
  br label %inner
inner:
  %q = phi ptr [ %p, %outer ], [ %q_next, %inner ]
  %inner_index = phi i8 [ 0, %outer ], [ %inner_next, %inner ]
  %answer = getelementptr i8, ptr %q, i64 %i
  %q_next = getelementptr i8, ptr %q, i64 8
  %inner_next = add i8 %inner_index, 1
  %inner_again = icmp ult i8 %inner_next, %m
  br i1 %inner_again, label %inner, label %latch
latch:
  %p_next = getelementptr i8, ptr %p, i64 16
  %i_next = add i64 %i, 2
  %outer_next = add i8 %outer_index, 1
  %outer_again = icmp ult i8 %outer_next, %n
  br i1 %outer_again, label %outer, label %exit
exit:
  ret ptr %answer
}
