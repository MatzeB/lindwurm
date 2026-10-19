; Python test_narrow_compare_uses_the_wide_counter at af583f584cd339bab94fe36ddfd19d3b73b85670

define i32 @f(ptr %p, ptr %q, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i32 [ 0, %entry ], [ %s.next, %loop ]
  %w = sext i32 %i to i64
  %a = getelementptr i32, ptr %p, i64 %w
  %x = load i32, ptr %a
  %b = getelementptr i64, ptr %q, i64 %w
  %y = load i64, ptr %b
  %y32 = trunc i64 %y to i32
  %t = add i32 %x, %y32
  %s.next = add i32 %s, %t
  %i.next = add nsw i32 %i, 1
  %stop = icmp eq i32 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i32 %s.next
}
