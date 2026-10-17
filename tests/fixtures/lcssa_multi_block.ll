define i32 @f(i1 %done) {
entry:
 br label %header
header:
 %i = phi i32 [0, %entry], [%next, %latch]
 %next = add i32 %i, 1
 br label %latch
latch:
 br i1 %done, label %exit, label %header
exit:
 %existing = phi i32 [%next, %latch]
 %r = add i32 %next, %next
 ret i32 %r
}
