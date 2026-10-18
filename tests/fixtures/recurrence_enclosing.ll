declare i64 @llvm.umax.i64(i64, i64)

define i64 @nested(i64 %start, i64 %stride, i64 %scale, i1 %again, i1 %outer_again) {
entry:
  br label %outer
outer:
  %i = phi i64 [ %start, %entry ], [ %i_next, %latch ]
  %different = phi i64 [ 11, %entry ], [ %different_next, %latch ]
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %sum = add i64 %i, %j
  %offset = add i64 %i, 7
  %difference = sub i64 %i, %different
  %product = mul i64 %i, %scale
  %truncated = trunc i64 %i to i8
  %extended = zext i8 %truncated to i64
  %quotient = udiv i64 %i, 3
  %maximum = call i64 @llvm.umax.i64(i64 %i, i64 17)
  %j_next = add i64 %j, %stride
  br i1 %again, label %inner, label %latch
latch:
  %i_next = add i64 %i, %stride
  %different_next = add i64 %different, %stride
  br i1 %outer_again, label %outer, label %exit
exit:
  ret i64 %sum
}

define ptr @three_levels(ptr %base, i64 %stride, i1 %again, i1 %middle_again, i1 %outer_again) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_latch ]
  %p = phi ptr [ %base, %entry ], [ %p_next, %outer_latch ]
  br label %middle
middle:
  %j = phi i64 [ 3, %outer ], [ %j_next, %middle_latch ]
  %q = phi ptr [ %p, %outer ], [ %q_next, %middle_latch ]
  br label %inner
inner:
  %k = phi i64 [ 0, %middle ], [ %k_next, %inner ]
  %ij = add i64 %i, %j
  %ji = add i64 %j, %i
  %ijk = add i64 %ij, %k
  %scaled = mul i64 %ij, %stride
  %address = getelementptr i8, ptr %q, i64 %ijk
  %k_next = add i64 %k, 1
  br i1 %again, label %inner, label %middle_latch
middle_latch:
  %j_next = add i64 %j, %stride
  %q_next = getelementptr i8, ptr %q, i64 8
  br i1 %middle_again, label %middle, label %outer_latch
outer_latch:
  %i_next = add i64 %i, 2
  %p_next = getelementptr i8, ptr %p, i64 16
  br i1 %outer_again, label %outer, label %exit
exit:
  ret ptr %address
}
