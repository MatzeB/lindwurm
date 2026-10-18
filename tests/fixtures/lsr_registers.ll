define i64 @divisible(i64 %start, i64 %step, i1 %again) {
entry:
  %a = mul i64 %start, 24
  %b = mul i64 %step, 24
  br label %loop
loop:
  %iv = phi i64 [ %a, %entry ], [ %next, %loop ]
  %mixed = add i64 %iv, 48
  %negative = sub i64 0, %mixed
  %not_divisible = add i64 %mixed, 1
  %next = add i64 %iv, %b
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %negative
}

define ptr @pointer_parts(ptr %base, i64 %offset, i1 %again) {
entry:
  %start = getelementptr i8, ptr %base, i64 7
  br label %outer
outer:
  %p = phi ptr [ %start, %entry ], [ %p_next, %latch ]
  br label %inner
inner:
  %q = phi ptr [ %p, %outer ], [ %q_next, %inner ]
  %address = getelementptr i8, ptr %q, i64 %offset
  %q_next = getelementptr i8, ptr %q, i64 8
  br i1 %again, label %inner, label %latch
latch:
  %p_next = getelementptr i8, ptr %p, i64 16
  br i1 %again, label %outer, label %exit
exit:
  ret ptr %address
}

; Exercise the CollectSubexprs depth limit without dropping the pointer base.
define ptr @deep_pointer(ptr %base, i1 %again) {
entry:
  %start = getelementptr i8, ptr %base, i64 7
  br label %level0
level0:
  %p0 = phi ptr [ %start, %entry ], [ %next0, %latch0 ]
  br label %level1
level1:
  %p1 = phi ptr [ %p0, %level0 ], [ %next1, %latch1 ]
  br label %level2
level2:
  %p2 = phi ptr [ %p1, %level1 ], [ %next2, %latch2 ]
  br label %level3
level3:
  %p3 = phi ptr [ %p2, %level2 ], [ %next3, %latch3 ]
  br label %level4
level4:
  %p4 = phi ptr [ %p3, %level3 ], [ %next4, %level4 ]
  %next4 = getelementptr i8, ptr %p4, i64 16
  br i1 %again, label %level4, label %latch3
latch3:
  %next3 = getelementptr i8, ptr %p3, i64 8
  br i1 %again, label %level3, label %latch2
latch2:
  %next2 = getelementptr i8, ptr %p2, i64 4
  br i1 %again, label %level2, label %latch1
latch1:
  %next1 = getelementptr i8, ptr %p1, i64 2
  br i1 %again, label %level1, label %latch0
latch0:
  %next0 = getelementptr i8, ptr %p0, i64 1
  br i1 %again, label %level0, label %exit
exit:
  ret ptr %p4
}
