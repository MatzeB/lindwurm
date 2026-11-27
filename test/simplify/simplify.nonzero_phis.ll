; PHIs that feed each other around a loop: a PHI whose query is in progress
; counts as having the property, as every value it holds came in from
; outside the cycle, which the query checks, or from an earlier value of the
; cycle. @carried and @carried_power fold, which LLVM, stopping at its
; recursion limit, does not; @zero_start keeps its comparison, the `or`
; meeting the PHIs again after one of them was found possibly zero.
define i1 @carried(i32 %n) {
entry:
  br label %loop
loop:
  %a = phi i32 [1, %entry], [%b, %loop]
  %b = phi i32 [2, %entry], [%a, %loop]
  %i = phi i32 [0, %entry], [%next, %loop]
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  %r = icmp ne i32 %a, 0
  ret i1 %r
}

define i32 @carried_power(i32 %n) {
entry:
  br label %loop
loop:
  %a = phi i32 [1, %entry], [%b, %loop]
  %b = phi i32 [4, %entry], [%a, %loop]
  %i = phi i32 [0, %entry], [%next, %loop]
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  %r = call i32 @llvm.ctpop.i32(i32 %a)
  ret i32 %r
}

define i1 @zero_start(i32 %n) {
entry:
  br label %loop
loop:
  %a = phi i32 [0, %entry], [%b, %loop]
  %b = phi i32 [3, %entry], [%a, %loop]
  %i = phi i32 [0, %entry], [%next, %loop]
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  %o = or i32 %b, %a
  %r = icmp ne i32 %o, 0
  ret i1 %r
}

declare i32 @llvm.ctpop.i32(i32)
