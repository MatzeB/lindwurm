; Loops whose exit test reads the counter from before its update. The
; preparation before selection rotates the update to the top of the loop; the
; results must stay what they were.

@.fmt = private unnamed_addr constant [28 x i8] c"%lld %d %d %d %d %lld %lld\0A\00"

declare i32 @printf(ptr, ...)

; fib2's fib(): recursion inside a counting-down loop, exit test on the old
; counter.
define i64 @fib(i64 %n) {
entry:
  %small = icmp ult i64 %n, 2
  br i1 %small, label %done, label %loop

loop:
  %i = phi i64 [ %n, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %arg = add i64 %i, -2
  %r = call i64 @fib(i64 %arg)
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

; A 32-bit counter stepping down by 3 from a variable start, read after the
; loop as well.
define i32 @steps(i32 %start) {
entry:
  br label %loop

loop:
  %i = phi i32 [ %start, %entry ], [ %i.next, %loop ]
  %acc = phi i32 [ 0, %entry ], [ %acc.next, %loop ]
  %acc.next = add i32 %acc, %i
  %i.next = sub i32 %i, 3
  %stop = icmp slt i32 %i, 4
  br i1 %stop, label %exit, label %loop

exit:
  %scaled = mul i32 %i, 1000
  %sum = add i32 %scaled, %acc.next
  ret i32 %sum
}

; A counter from INT_MIN whose start value wraps when rotated.
define i32 @wraps(i32 %n) {
entry:
  br label %loop

loop:
  %i = phi i32 [ -2147483648, %entry ], [ %i.next, %loop ]
  %count = phi i32 [ 0, %entry ], [ %count.next, %loop ]
  %count.next = add i32 %count, 1
  %i.next = add i32 %i, 1
  %stop = icmp eq i32 %i, %n
  br i1 %stop, label %exit, label %loop

exit:
  %scaled = mul i32 %count.next, 1000
  %result = add i32 %i, %scaled
  ret i32 %result
}

; A counter reaching its loop from two entering blocks.
define i64 @two_entries(i64 %a, i64 %b, i1 %c) {
entry:
  br i1 %c, label %left, label %right

left:
  br label %loop

right:
  br label %loop

loop:
  %i = phi i64 [ %a, %left ], [ %b, %right ], [ %i.next, %loop ]
  %acc = phi i64 [ 0, %left ], [ 1, %right ], [ %acc.next, %loop ]
  %acc.next = add i64 %acc, %i
  %i.next = add i64 %i, 2
  %stop = icmp ugt i64 %i, 100
  br i1 %stop, label %exit, label %loop

exit:
  ret i64 %acc.next
}

; Exits at i == n and uses n - i at 32 bits: the loop gets a counter that
; runs down to zero instead.
define i64 @left(i32 %n32, i64 %start) {
entry:
  %n = zext i32 %n32 to i64
  br label %loop

loop:
  %i = phi i64 [ %start, %entry ], [ %i.next, %loop ]
  %acc = phi i64 [ 0, %entry ], [ %acc.next, %loop ]
  %i32 = trunc i64 %i to i32
  %left = sub i32 %n32, %i32
  %wide = zext i32 %left to i64
  %term = mul i64 %wide, %i
  %acc.next = add i64 %acc, %term
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %acc.next
}

define i32 @main() {
entry:
  %f = call i64 @fib(i64 25)
  %s = call i32 @steps(i32 20)
  %w1 = call i32 @wraps(i32 -2147483646)
  %w2 = call i32 @wraps(i32 -2147483640)
  %t1 = call i64 @two_entries(i64 3, i64 0, i1 true)
  %t2 = call i64 @two_entries(i64 3, i64 0, i1 false)
  %t = add i64 %t1, %t2
  %s2 = call i32 @steps(i32 2)
  %l1 = call i64 @left(i32 20, i64 3)
  %l2 = call i64 @left(i32 1000, i64 0)
  %l = add i64 %l1, %l2
  %p = call i32 (ptr, ...) @printf(ptr @.fmt, i64 %f, i32 %s, i32 %w1, i32 %w2, i32 %s2, i64 %t, i64 %l)
  ret i32 0
}
