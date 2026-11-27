; PHIs that feed each other: is_known_nonzero counts each PHI as a level,
; as LLVM does, and gives up at the limit; the comparison stays.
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
