; fib from Shootout/fib2.c. The loop needs two callee-saved registers, which
; the loop header displaces into memory. Their stores go on the edge into the
; loop, which only calls with n >= 2 take, rather than at the entry, where the
; base case would pay for them too. The frame is set up there as well
; (shrink-wrapping), and torn down before the return block both paths share,
; which gets the stack pointer as a block argument.

define i64 @fib(i64 %n) {
entry:
  %small = icmp ult i64 %n, 2
  br i1 %small, label %done, label %loop

loop:
  %k = phi i64 [ %k.next, %loop ], [ %n, %entry ]
  %sum = phi i64 [ %sum.next, %loop ], [ 0, %entry ]
  %arg = add i64 %k, -2
  %f = call i64 @fib(i64 %arg)
  %k.next = add i64 %k, -1
  %sum.next = add i64 %f, %sum
  %last = icmp ult i64 %k, 3
  br i1 %last, label %exit, label %loop

exit:
  %result = add i64 %sum.next, 1
  br label %done

done:
  %r = phi i64 [ 1, %entry ], [ %result, %exit ]
  ret i64 %r
}
