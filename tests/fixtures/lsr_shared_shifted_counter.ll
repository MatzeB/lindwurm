; Python test_loop_without_preheader at af583f584cd339bab94fe36ddfd19d3b73b85670
declare i64 @g(i64)

define i64 @f(i64 %n) {
entry:
  %small = icmp ult i64 %n, 2
  br i1 %small, label %done, label %loop

loop:
  %i = phi i64 [ %n, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %arg = add i64 %i, -2
  %r = call i64 @g(i64 %arg)
  %i.next = add i64 %i, -1
  %sum.next = add i64 %r, %sum
  %last = icmp ult i64 %i, 3
  br i1 %last, label %exit, label %loop

exit:
  %result = add i64 %sum.next, 1
  br label %done

done:
  %value = phi i64 [ 1, %entry ], [ %result, %exit ]
  ret i64 %value
}
