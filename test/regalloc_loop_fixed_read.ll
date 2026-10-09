; A division by a constant becomes a mulx with BMI2, which reads one factor
; from RDX without writing it. The loop counter arrives in RDX: it must not
; keep that register in the loop, or it moves out of the way of the mulx and
; back on every iteration.
target triple = "x86_64-unknown-linux-gnu"

define i64 @loop_fixed_read(ptr %p, ptr %q, i64 %start, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ %start, %entry ], [ %i.next, %loop ]
  %acc = phi i64 [ 0, %entry ], [ %acc.next, %loop ]
  %pa = getelementptr i64, ptr %p, i64 %i
  %a = load i64, ptr %pa
  %d = udiv i64 %a, 10
  %qa = getelementptr i64, ptr %q, i64 %i
  store i64 %d, ptr %qa
  %acc.next = add i64 %acc, %d
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %acc.next
}

attributes #0 = { "target-features"="+bmi2" }
